import Darwin
import Foundation

/// Bir sürecin işlemci sayaçları (ns). `proc_pid_rusage`'tan, ayak iziyle aynı çağrıdan gelir; ek tarama yoktur.
public struct SurecIslemci: Sendable, Equatable {
    public var pid: Int32
    /// Kendi kullanıcı + sistem süresi.
    public var kendiNs: UInt64
    /// Beklenmiş (reap edilmiş) bütün torunların kullanıcı + sistem süresi. Kabuk çocuklarını beklediği için iki örnek
    /// arasında doğup ölen kısa süreçler (test ikilileri, derleyici adımları) burada birikir.
    public var cocukNs: UInt64
    /// Koşmaya hazır olduğu süre (`ri_runnable_time`). Koştuğu süreyi de içerir (27 Kas 2026 ölçüldü: tek başına koşan
    /// döngüde 3 sn işlemci, 3 sn runnable); çekirdek beklemesi = bu − kendi süresi.
    public var hazirNs: UInt64

    public init(pid: Int32, kendiNs: UInt64, cocukNs: UInt64, hazirNs: UInt64) {
        self.pid = pid
        self.kendiNs = kendiNs
        self.cocukNs = cocukNs
        self.hazirNs = hazirNs
    }
}

/// Ağacın tek turdaki ölçüsü: ayak izi ve süreçlerin işlemci sayaçları.
public struct AgacOrnegi: Sendable {
    public var bayt: UInt64
    public var surecler: [SurecIslemci]
}

extension AgacOlcum {
    static let zamanTabani: (UInt64, UInt64) = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return (UInt64(max(1, t.numer)), UInt64(max(1, t.denom)))
    }()

    static func ns(_ tik: UInt64) -> UInt64 { tik * zamanTabani.0 / zamanTabani.1 }

    /// Tek `proc_pid_rusage` çağrısından ayak izi ve işlemci sayaçları; okunamazsa nil.
    public static func rusage(_ pid: Int32) -> (ayakIzi: UInt64, islemci: SurecIslemci)? {
        var ru = rusage_info_v4()
        let tamam = withUnsafeMutablePointer(to: &ru) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        } == 0
        guard tamam else { return nil }
        return (ru.ri_phys_footprint,
                SurecIslemci(pid: pid, kendiNs: ns(ru.ri_user_time + ru.ri_system_time),
                             cocukNs: ns(ru.ri_child_user_time + ru.ri_child_system_time), hazirNs: ns(ru.ri_runnable_time)))
    }

    /// Ağacın ayak izi ve işlemci sayaçları (gözcü turu). Sahte ayak izi verilmişse yalnız o değişir.
    public static func agacOrnegi(_ kok: Int32) -> AgacOrnegi {
        let liste = torunlar(kok, ebeveyn: ebeveynler())
        var bayt: UInt64 = 0
        var surecler: [SurecIslemci] = []
        for p in liste {
            guard let r = rusage(p) else { continue }
            bayt += r.ayakIzi
            surecler.append(r.islemci)
        }
        if let s = Makine.sahte("SAHTE_AYAKIZI") { bayt = UInt64(s * 1_048_576) }
        return AgacOrnegi(bayt: bayt, surecler: surecler)
    }
}

/// Koşan işin çekirdek kullanımı. Gözcü her turda ağacın sayaçlarını verir; işin o ana kadar harcadığı işlemci süresi,
/// canlı çekirdek, tepe ve çekirdek bekleme oranı çıkar.
///
/// Toplam: ağaçtaki her canlı sürecin "kendi + beklenmiş çocukları" toplamı (T). Bir çocuk ölüp ağaçtaki ebeveyni onu
/// beklediğinde süresi kendi hanesinden ebeveynin çocuk hanesine geçer, T sürekli kalır. T'nin düştüğü tur (ör. süreç
/// beklenmeden ağaçtan koptu) kayıp sayılır, yeni taban alınır; işin toplamı yalnız artışlardan birikir.
/// Bekleme oranı: iki turda da görülen süreçlerin çekirdek bekleme artışı (hazır − koşan) / kendi işlemci artışı.
public struct CekirdekIzleyici: Sendable {
    public private(set) var toplamNs: UInt64 = 0
    public private(set) var tepe = 0.0
    public private(set) var son: Double?
    public private(set) var bekleNs: UInt64 = 0
    public private(set) var kosmaNs: UInt64 = 0
    var oncekiT: UInt64?
    var oncekiZaman: Double?
    var oncekiSurec: [Int32: SurecIslemci] = [:]

    public init() {}

    /// İşin o ana kadarki işlemci süresi (sn).
    public var islemciSn: Double { Double(toplamNs) / 1e9 }
    /// Çekirdek bekleme / koşma; yeterli koşma yoksa nil.
    public var beklemeOrani: Double? { kosmaNs >= 50_000_000 ? Double(bekleNs) / Double(kosmaNs) : nil }

    /// Yeni tur. İlk turda canlı çekirdek bilinmez (fark yok); toplam ilk örnekten başlar (iş yeni başladığı için
    /// ağacın o ana kadarki süresi işe aittir).
    public mutating func ekle(_ surecler: [SurecIslemci], zaman: Double) {
        let t = surecler.reduce(UInt64(0)) { $0 + $1.kendiNs + $1.cocukNs }
        if let o = oncekiT, let z = oncekiZaman {
            let fark = t >= o ? t - o : 0
            toplamNs += fark
            let gecen = zaman - z
            if gecen >= 0.2 {
                let c = Double(fark) / 1e9 / gecen
                son = c
                tepe = max(tepe, c)
            }
        } else {
            toplamNs = t
        }
        var yeni: [Int32: SurecIslemci] = [:]
        for s in surecler {
            if let e = oncekiSurec[s.pid], s.kendiNs >= e.kendiNs, s.hazirNs >= e.hazirNs {
                let kosma = s.kendiNs - e.kendiNs
                let hazir = s.hazirNs - e.hazirNs
                kosmaNs += kosma
                bekleNs += hazir > kosma ? hazir - kosma : 0
            }
            yeni[s.pid] = s
        }
        oncekiSurec = yeni
        oncekiT = t
        oncekiZaman = zaman
    }
}

/// Uzun ömürlü birkaç sürecin (OrbStack/Docker VM'i) toplam çekirdek kullanımı: iki tur arasındaki işlemci artışı.
/// Pid'i yeni görülen süreç o tur sayılmaz.
public struct SurecGrubuIzleyici: Sendable {
    var onceki: [Int32: UInt64] = [:]
    var oncekiZaman: Double?
    public private(set) var son: Double?
    /// İzlendiği süre boyunca toplam işlemci (sn).
    public private(set) var toplamSn = 0.0

    public init() {}

    public mutating func ekle(_ surecler: [SurecIslemci], zaman: Double) {
        var fark: UInt64 = 0
        var yeni: [Int32: UInt64] = [:]
        for s in surecler {
            if let e = onceki[s.pid], s.kendiNs >= e { fark += s.kendiNs - e }
            yeni[s.pid] = s.kendiNs
        }
        if let z = oncekiZaman, zaman - z >= 0.2 {
            son = Double(fark) / 1e9 / (zaman - z)
            toplamSn += Double(fark) / 1e9
        }
        onceki = yeni
        oncekiZaman = zaman
    }
}

/// Kuyruk dışı yük: işlemciyi en çok kullanan süreç grubu (uygulama, Claude oturumu, simülatör).
public struct DisYuk: Codable, Equatable, Sendable {
    public var ad: String
    public var cekirdek: Double

    public init(ad: String, cekirdek: Double) {
        self.ad = ad
        self.cekirdek = cekirdek
    }
}

public enum Docker {
    /// Container'ları koşan VM süreçleri (OrbStack, Docker Desktop, colima/qemu). Container'lar işin ağacında görünmez.
    public static func vmSureciMi(_ ad: String) -> Bool {
        ad.hasPrefix("OrbStack Helper") || ad.hasPrefix("com.docker.") || ad.hasPrefix("qemu-system")
            || ad == "Docker Desktop" || ad == "limactl"
    }

}

extension KuyrukDisi {
    /// İki süreç örneği arasında kuyruk işlerinin ağaçları dışında işlemciyi en çok kullanan grup
    /// (`Gruplama.grupla`: Claude oturumu ve başlattıkları, uygulama ve yardımcıları, simülatör). 0,1 çekirdeğin altı nil.
    public static func enBuyukYuk(onceki: [Int32: Surec], simdiki: [Int32: Surec], gecen: Double, kosanlar: [Bilet],
                                  oturumlar: [Int32: Oturum]) -> DisYuk? {
        var ebeveyn: [Int32: Int32] = [:]
        for (p, s) in simdiki { ebeveyn[p] = s.ppid }
        var kuyrukta = Set<Int32>()
        for b in kosanlar {
            if let p = b.sahipPid { kuyrukta.formUnion(AgacOlcum.torunlar(p, ebeveyn: ebeveyn)) }
        }
        let disarida = simdiki.filter { !kuyrukta.contains($0.key) }
        let gruplar = Gruplama.grupla(onceki: onceki, simdiki: disarida, gecen: gecen, oturumlar: oturumlar, makine: Makine())
        guard let g = gruplar.max(by: { $0.cpu < $1.cpu }), g.cpu >= 10 else { return nil }
        return DisYuk(ad: g.ad, cekirdek: g.cpu / 100)
    }
}

/// Günlükte ondalık kalması gereken sayı (`Kuyruk.gunlukYaz` öbür Double'ları tamsayıya çevirir).
public struct Ondalik: Sendable {
    public var deger: Double
    public init(_ d: Double) { deger = d }
}

public extension Bicim {
    /// "3,2 çekirdek".
    static func cekirdek(_ c: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return (f.string(from: NSNumber(value: c)) ?? String(format: "%.1f", c)) + " çekirdek"
    }

    /// Sayıya iyelik eki: "7,5" → "'i", "7,6" → "'sı", "2,0" → "'ı" (son okunan rakama göre).
    static func iyelik(_ sayi: String) -> String {
        guard let r = sayi.last(where: \.isNumber) else { return "'i" }
        return ["0": "'ı", "1": "'i", "2": "'si", "3": "'ü", "4": "'ü", "5": "'i", "6": "'sı", "7": "'si", "8": "'i",
                "9": "'u"][r] ?? "'i"
    }

    /// "3,2".
    static func ondalik(_ c: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f.string(from: NSNumber(value: c)) ?? String(format: "%.1f", c)
    }
}
