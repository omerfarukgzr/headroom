import Darwin
import Foundation

/// Gözcü düşük öncelikte (`PRIO_DARWIN_BG`) koşar. Bu öncelikteki süreç makine sıkışınca hem az işlemci alır hem de
/// disk erişimi kısılır; herkesin beklediği bir kilidi böyle tutmak priority inversion'dır (27 Kas 2026: load 150'de
/// `hr durum` kuyruk kilidini 15–25 sn bekledi). Kilit tutulurken süreç normal önceliğe çıkar, bırakınca geri iner.
public enum Oncelik {
    nonisolated(unsafe) static var arkaPlanda = false
    nonisolated(unsafe) static var derinlik = 0

    /// Süreci arka plan önceliğine indirir (gözcü). Ölçüm ve bekleme bu öncelikte kalır.
    public static func arkaPlanaIn() {
        arkaPlanda = true
        setpriority(PRIO_DARWIN_PROCESS, 0, PRIO_DARWIN_BG)
    }

    /// `govde`yi normal öncelikte koşar; süreç arka planda değilse hiçbir şey yapmaz. İç içe çağrılabilir.
    public static func normalde<T>(_ govde: () -> T) -> T {
        guard arkaPlanda else { return govde() }
        if derinlik == 0 { setpriority(PRIO_DARWIN_PROCESS, 0, 0) }
        derinlik += 1
        defer {
            derinlik -= 1
            if derinlik == 0 { setpriority(PRIO_DARWIN_PROCESS, 0, PRIO_DARWIN_BG) }
        }
        return govde()
    }
}

/// Kuyruk kilidini tutan süreç. Kilit dosyasının içine yazılır (kilit alınınca), bırakılmadan önce silinir;
/// `hr durum` kilit uzun tutulunca kimin elinde olduğunu buradan söyler.
public struct KilitSahibi: Codable, Equatable, Sendable {
    public var pid: Int32
    /// Sürecin başlangıcı (pid yeniden kullanılmışsa sahip sayılmaz).
    public var surecBaslangic: Double?
    /// Kilidin alındığı an.
    public var zaman: Double
    public var komut: String

    public init(pid: Int32, surecBaslangic: Double?, zaman: Double, komut: String) {
        self.pid = pid
        self.surecBaslangic = surecBaslangic
        self.zaman = zaman
        self.komut = komut
    }

    /// Bu süreç: `headroom gozcu …`, `headroom al …` ya da uygulama.
    static let ben: (pid: Int32, baslangic: Double?, komut: String) = {
        let arg = CommandLine.arguments
        let ad = arg.first.map { ($0 as NSString).lastPathComponent } ?? "?"
        let komut = ([ad] + arg.dropFirst().prefix(3)).joined(separator: " ")
        return (getpid(), Surecler.bilgi(getpid())?.baslangic, komut.count > 80 ? String(komut.prefix(80)) + "…" : komut)
    }()

    /// Kilit bu kadar saniyeden uzun tutuluyorsa `durum` söyler.
    public static let uyariSuresi = 2.0
}

extension Kuyruk {
    /// Kilit dosyasındaki sahip; kilit boştaysa, sahip ölmüşse ya da dosya okunamıyorsa nil. Kilit almaz.
    public static func kilitSahibi() -> KilitSahibi? {
        guard let veri = try? Data(contentsOf: Yollar.kilit), !veri.isEmpty,
              let s = try? JSONDecoder().decode(KilitSahibi.self, from: veri),
              Surecler.ayniSurec(s.pid, baslangic: s.surecBaslangic) else { return nil }
        return s
    }

    /// Kilit `uyariSuresi`'nden uzun tutuluyorsa "kuyruk kilidi 14 sn'dir pid 123 (headroom gozcu …) elinde".
    public static func kilitUyarisi(simdi: Double) -> String? {
        guard let s = kilitSahibi(), simdi - s.zaman >= KilitSahibi.uyariSuresi else { return nil }
        let ben = s.pid == getpid() ? " (bu süreç)" : ""
        return "kuyruk kilidi \(Int((simdi - s.zaman).rounded())) sn'dir pid \(s.pid)\(ben) elinde: \(s.komut)"
    }

    static func kilitAc() -> Int32 { open(Yollar.kilit.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644) }

    /// Kilit alındı: sahibi dosyaya yazılır. Dosya küçük; `pwrite` tek seferde yazar.
    static func sahipYaz(_ fd: Int32) {
        let ben = KilitSahibi.ben
        let s = KilitSahibi(pid: ben.pid, surecBaslangic: ben.baslangic, zaman: Date().timeIntervalSince1970, komut: ben.komut)
        guard let veri = try? JSONEncoder().encode(s) else { return }
        ftruncate(fd, 0)
        _ = veri.withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, 0) }
    }

    static func birak(_ fd: Int32) {
        ftruncate(fd, 0)
        flock(fd, LOCK_UN)
        close(fd)
    }

    /// Kilit boştaysa alıp `govde`yi koşar; biri tutuyorsa beklemeden nil döner. Yalnız okuyan yollar (`durum`,
    /// uygulama) bunu kullanır: kilit doluysa temizliği atlayıp biletleri kilitsiz okurlar (`gorunum()`).
    public func kilitliDene<T>(_ govde: () -> T) -> T? {
        Oncelik.normalde {
            let fd = Kuyruk.kilitAc()
            guard fd >= 0 else { return govde() }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
                close(fd)
                return nil
            }
            Kuyruk.sahipYaz(fd)
            defer { Kuyruk.birak(fd) }
            return govde()
        }
    }

    /// Okuma için anlık görüntü: kilit boştaysa önce temizler (biten işler kapanır), doluysa beklemeden kilitsiz okur.
    /// Biletler atomik yazıldığı için her dosya ya eski ya yeni hâliyle okunur; en kötü ihtimalle bir tur eski görünür.
    public func okumaGorunumu(simdi: Double, ayarlar: Ayarlar) -> Gorunum {
        kilitliDene {
            temizle(simdi: simdi, ayarlar: ayarlar)
            return gorunum()
        } ?? gorunum()
    }

    /// Gözcüsü ölmüş duraklatılmış iş (yetim): `yetimleriDevamEttir` bunu devam ettirir.
    static func yetimMi(_ b: Bilet) -> Bool {
        guard b.durum == .kosuyor, b.duraklatildi else { return false }
        let gozcu = b.duraklatma?.gozcuPid ?? b.gozcuPid
        if let g = gozcu, Surecler.ayniSurec(g, baslangic: b.gozcuBaslangic) { return false }
        return true
    }

    /// Kilit almadan yetim var mı diye bakar. Gözcü kilidi yalnız varsa alır; olağan turda kilit içinde bütün biletler
    /// okunmaz.
    public func yetimVar() -> Bool { hepsi().contains(where: Kuyruk.yetimMi) }
}
