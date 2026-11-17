import Foundation
import IOKit

/// Mac'in sistem yönetim denetleyicisi (SMC): fan hızı ve sıcaklık buradan okunur.
/// Okumak serbesttir; yazmak (fan hızını değiştirmek) yönetici yetkisi ister, onu `headroom-fan` yardımcısı yapar.
public final class SMC {
    private struct Veri {
        typealias Baytlar = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                             UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
        struct Surum { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
        struct Sinir { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
        struct Bilgi { var boyut: UInt32 = 0; var tur: UInt32 = 0; var ozellik: UInt8 = 0 }
        var key: UInt32 = 0
        var vers = Surum()
        var pLimit = Sinir()
        var bilgi = Bilgi()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Baytlar = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private var baglanti: io_connect_t = 0

    public init?() {
        let servis = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard servis != 0 else { return nil }
        defer { IOObjectRelease(servis) }
        guard IOServiceOpen(servis, mach_task_self_, 0, &baglanti) == kIOReturnSuccess else { return nil }
    }

    deinit { if baglanti != 0 { IOServiceClose(baglanti) } }

    private static func kod(_ s: String) -> UInt32 {
        s.utf8.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    private func cagir(_ girdi: inout Veri) -> Veri? {
        var cikti = Veri()
        var boyut = MemoryLayout<Veri>.stride
        let r = IOConnectCallStructMethod(baglanti, 2, &girdi, MemoryLayout<Veri>.stride, &cikti, &boyut)
        guard r == kIOReturnSuccess, cikti.result == 0 else { return nil }
        return cikti
    }

    private func bilgi(_ anahtar: String) -> Veri.Bilgi? {
        var g = Veri()
        g.key = SMC.kod(anahtar)
        g.data8 = 9
        guard let c = cagir(&g), c.bilgi.boyut > 0 else { return nil }
        return c.bilgi
    }

    /// Anahtarın ham baytları ve tür kodu.
    public func oku(_ anahtar: String) -> (tur: String, baytlar: [UInt8])? {
        guard let b = bilgi(anahtar) else { return nil }
        var g = Veri()
        g.key = SMC.kod(anahtar)
        g.bilgi.boyut = b.boyut
        g.data8 = 5
        guard let c = cagir(&g) else { return nil }
        let hepsi = withUnsafeBytes(of: c.bytes) { Array($0) }
        let tur = String(bytes: [UInt8(b.tur >> 24 & 0xff), UInt8(b.tur >> 16 & 0xff), UInt8(b.tur >> 8 & 0xff), UInt8(b.tur & 0xff)],
                         encoding: .ascii) ?? ""
        return (tur, Array(hepsi.prefix(Int(min(b.boyut, 32)))))
    }

    public func sayi(_ anahtar: String) -> Double? {
        guard let (tur, b) = oku(anahtar), !b.isEmpty else { return nil }
        switch tur {
        case "flt ":
            guard b.count >= 4 else { return nil }
            return Double(Float(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
        case "ui8 ": return Double(b[0])
        case "ui16": return b.count >= 2 ? Double(UInt16(b[0]) << 8 | UInt16(b[1])) : nil
        case "ui32": return b.count >= 4 ? Double(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3])) : nil
        case "sp78": return b.count >= 2 ? Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) / 256 : nil
        case "fpe2": return b.count >= 2 ? Double(UInt16(b[0]) << 8 | UInt16(b[1])) / 4 : nil
        default: return nil
        }
    }

    /// Anahtara değer yazar; türüne göre kodlar. Yönetici yetkisi olmadan başarısız olur.
    @discardableResult
    public func yaz(_ anahtar: String, _ deger: Double) -> Bool {
        guard let b = bilgi(anahtar), let (tur, _) = oku(anahtar) else { return false }
        var baytlar = [UInt8](repeating: 0, count: 32)
        switch tur {
        case "flt ":
            let bit = Float(deger).bitPattern
            baytlar[0] = UInt8(bit & 0xff); baytlar[1] = UInt8(bit >> 8 & 0xff)
            baytlar[2] = UInt8(bit >> 16 & 0xff); baytlar[3] = UInt8(bit >> 24 & 0xff)
        case "ui8 ": baytlar[0] = UInt8(max(0, min(255, deger)))
        case "ui16":
            let v = UInt16(max(0, min(65535, deger)))
            baytlar[0] = UInt8(v >> 8); baytlar[1] = UInt8(v & 0xff)
        case "fpe2":
            let v = UInt16(max(0, min(16383, deger))) << 2
            baytlar[0] = UInt8(v >> 8); baytlar[1] = UInt8(v & 0xff)
        default: return false
        }
        var g = Veri()
        g.key = SMC.kod(anahtar)
        g.bilgi.boyut = b.boyut
        g.data8 = 6
        withUnsafeMutableBytes(of: &g.bytes) { hedef in
            for i in 0..<32 { hedef[i] = baytlar[i] }
        }
        return cagir(&g) != nil
    }
}

public struct FanDurumu: Sendable, Equatable {
    public var varMi = false
    /// Şu anki hız (devir/dk).
    public var hiz = 0.0
    public var enAz = 0.0
    public var enCok = 0.0
    /// Fan elle mi sürülüyor (1) yoksa Mac mi karar veriyor (0).
    public var elle = false
    /// İşlemci sıcaklığı (°C); okunamazsa 0.
    public var sicaklik = 0.0

    public init() {}

    /// Hızın en az–en çok aralığındaki yeri, 0–1.
    public var oran: Double {
        guard enCok > enAz else { return 0 }
        return max(0, min(1, (hiz - enAz) / (enCok - enAz)))
    }
}

public enum Fan {
    /// İşlemci sıcaklığı anahtarları; model modele değişir, okunabilenlerin en yükseği alınır.
    static let sicaklikAnahtarlari = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j", "Tp0n", "Tp0T",
                                      "Tp1h", "Tp1t", "Tp1p", "Tp1l", "Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09",
                                      "Tf0A", "Tf0B", "TC0P", "TC0E", "TC0F"]

    public static func oku(_ smc: SMC) -> FanDurumu {
        var d = FanDurumu()
        if let adet = smc.sayi("FNum"), adet >= 1, let hiz = smc.sayi("F0Ac") {
            d.varMi = true
            d.hiz = hiz
            d.enAz = smc.sayi("F0Mn") ?? 0
            d.enCok = smc.sayi("F0Mx") ?? 0
            d.elle = (smc.sayi("F0Md") ?? 0) >= 1
        }
        d.sicaklik = sicaklikAnahtarlari.compactMap { smc.sayi($0) }.filter { $0 > 10 && $0 < 125 }.max() ?? 0
        return d
    }

    /// "İzin ver" yardımcıyı buraya kurar.
    public static let kurulumYolu = "/usr/local/libexec/headroom-fan"
    /// Eski adla kurulmuş yardımcı. Yeni ad kurulu değilse bu kullanılır; yeniden yönetici onayı gerekmez.
    public static let eskiYol = "/usr/local/libexec/sira-fan"

    /// Kullanılacak yardımcı: önce yeni ad, kurulu değilse eski ad; ikisi de yoksa yeni ad.
    public static var yardimciYolu: String {
        if yetkili(kurulumYolu) { return kurulumYolu }
        if yetkili(eskiYol) { return eskiYol }
        return kurulumYolu
    }

    /// Yardımcı kurulu mu ve yönetici yetkisiyle çalışacak mı (sahibi root, setuid biti açık)?
    public static var yardimciKurulu: Bool { yetkili(kurulumYolu) || yetkili(eskiYol) }

    /// Bu uygulamayla gelen yardımcının sürümü; `headroom-fan surum` bunu basar. Yardımcının davranışı değişince artar.
    /// 1: ilk sürüm (`surum` alt komutu yok). 2: elle kipi gecikmeli doğrulanır, `Ftst` olmayan Mac'te de beklenir.
    public static let yardimciSurumu = 2

    /// Kurulu yardımcının sürümü: `surum` alt komutunu tanımayan (eski) yardımcı için 1, çalıştırılamazsa nil.
    /// Eski adla kurulu `sira-fan` her zaman 1'dir.
    public static func kuruluSurum(_ yol: String = yardimciYolu) -> Int? {
        guard yetkili(yol) else { return nil }
        if yol == eskiYol { return 1 }
        let s = Process()
        s.executableURL = URL(fileURLWithPath: yol)
        s.arguments = ["surum"]
        let cikti = Pipe()
        s.standardOutput = cikti
        s.standardError = FileHandle.nullDevice
        guard (try? s.run()) != nil else { return nil }
        s.waitUntilExit()
        let metin = String(data: cikti.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return s.terminationStatus == 0 ? Int(metin.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1 : 1
    }

    static func yetkili(_ yol: String) -> Bool {
        guard let oz = try? FileManager.default.attributesOfItem(atPath: yol),
              (oz[.ownerAccountID] as? NSNumber)?.intValue == 0,
              let izin = (oz[.posixPermissions] as? NSNumber)?.intValue else { return false }
        return izin & 0o4000 != 0
    }
}
