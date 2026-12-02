import Darwin
import Foundation

/// Kuyruk dışı ağır işi yük ölçümüyle yakalama (2 Ara 2026).
///
/// Hook yalnız Claude'un yazdığı komut satırına bakar; listede olmayan bir test ya da bir aracın içinden açılan
/// `xcodebuild` kuyruğa girmez. Yakalayıcı komutun adına değil, koşarken ne kadar işlemci yediğine bakar:
/// bir Claude Code oturumunun açtığı kabuk ağacı (Bash aracının kabuğu, `claude` sürecinin doğrudan çocuğu) hiçbir
/// koşan biletin ağacında değilse ve son `pencere` sn'de ortalama `esikCekirdek`'ten fazla çekirdek yiyorsa (son tur da
/// eşiğin üstündeyse) bilet açılır. Kısa patlamalar (`pencere`'den kısa ağaçlar) hiç değerlendirilmez.
/// Claude'un açmadığı süreçler (Docker, git'in kendi işleri, macOS, terminalde elle açılan işler) kapsam dışıdır.
public enum Yakalama {
    /// Ölçüm penceresi (sn) ve eşik (çekirdek).
    public static let pencere = 20.0
    public static let esikCekirdek = 1.5
    /// Yakalayıcının tur aralığı (sn).
    public static let turAraligi = 3.0
    /// Bash aracının kabukları.
    static let kabuklar: Set<String> = ["zsh", "bash", "sh", "dash", "fish"]
}

/// Bir sürecin yakalayıcıya gereken kısmı. Saf veri: testler elle kurar.
public struct YakalamaSureci: Sendable, Equatable {
    public var pid: Int32
    public var ppid: Int32
    /// Kısa ad (`p_comm`, yolun son parçası).
    public var ad: String
    public var baslangic: Double

    public init(pid: Int32, ppid: Int32, ad: String, baslangic: Double) {
        self.pid = pid
        self.ppid = ppid
        self.ad = ad
        self.baslangic = baslangic
    }
}

/// Ağaç kökünün kimliği: pid yeniden kullanılabilir, başlangıç zamanı da tutmalı.
public struct KokKimligi: Hashable, Sendable {
    public var pid: Int32
    public var baslangic: Double
    public init(pid: Int32, baslangic: Double) {
        self.pid = pid
        self.baslangic = baslangic
    }
}

/// Yakalanacak ağaç.
public struct YakalamaAdayi: Sendable, Equatable {
    public var kok: KokKimligi
    /// Ağacın bağlı olduğu Claude oturumunun süreci.
    public var oturumPid: Int32
    /// Son pencerenin ortalama çekirdeği.
    public var cekirdek: Double
}

/// Yakalayıcının turlar arası durumu. Her tur `tur(...)` ile beslenir; saf, testler zamanı ve sayaçları elle verir.
public struct Yakalayici: Sendable {
    struct Ornek { var zaman: Double; var ns: UInt64 }
    var gecmis: [KokKimligi: [Ornek]] = [:]
    /// Bir kez yakalanan (ya da yakalanıp bileti kapanan) kökler tekrar yakalanmaz.
    public private(set) var yakalananlar = Set<KokKimligi>()
    public var pencere: Double
    public var esik: Double

    public init(pencere: Double = Yakalama.pencere, esik: Double = Yakalama.esikCekirdek) {
        self.pencere = pencere
        self.esik = esik
    }

    /// Claude oturumlarının doğrudan çocuğu olan kabuklar: Bash aracının ağaç kökleri. Biletli ağaçlardakiler hariç.
    public static func kokler(surecler: [Int32: YakalamaSureci], oturumlar: Set<Int32>, biletli: Set<Int32>) -> [YakalamaSureci] {
        surecler.values.filter { s in
            oturumlar.contains(s.ppid) && Yakalama.kabuklar.contains(s.ad) && !biletli.contains(s.pid)
        }
    }

    /// Yeni tur. `kokler`: değerlendirilecek ağaç kökleri; `ns`: her kökün ağacının o ana kadarki işlemci süresi
    /// (canlı süreçlerin kendi + beklenmiş çocukları). Eşiği geçen yeni kökleri döndürür ve yakalandı diye işaretler.
    public mutating func tur(kokler: [(kok: KokKimligi, oturumPid: Int32, ns: UInt64)], zaman: Double) -> [YakalamaAdayi] {
        var sonuc: [YakalamaAdayi] = []
        var canli = Set<KokKimligi>()
        for k in kokler {
            canli.insert(k.kok)
            guard !yakalananlar.contains(k.kok) else { continue }
            var g = gecmis[k.kok] ?? []
            // Süre düştüyse (ağaçtan süreç koptu) baştan başlanır: kesik ölçümle yakalanmasın.
            if let son = g.last, k.ns < son.ns { g = [] }
            g.append(Ornek(zaman: zaman, ns: k.ns))
            // Pencereden eski örneklerden yalnız pencerenin başını gösteren en yenisi kalır.
            while g.count >= 2, zaman - g[1].zaman >= pencere { g.removeFirst() }
            gecmis[k.kok] = g
            guard g.count >= 3, let ilk = g.first, zaman - ilk.zaman >= pencere else { continue }
            let son2 = g[g.count - 2]
            let ortalama = Double(k.ns - ilk.ns) / 1e9 / (zaman - ilk.zaman)
            let simdiki = zaman - son2.zaman > 0 ? Double(k.ns - son2.ns) / 1e9 / (zaman - son2.zaman) : 0
            if ortalama >= esik, simdiki >= esik {
                yakalananlar.insert(k.kok)
                gecmis[k.kok] = nil
                sonuc.append(YakalamaAdayi(kok: k.kok, oturumPid: k.oturumPid, cekirdek: (ortalama * 100).rounded() / 100))
            }
        }
        for k in gecmis.keys where !canli.contains(k) { gecmis[k] = nil }
        yakalananlar = yakalananlar.intersection(canli)
        return sonuc
    }
}

extension AgacOlcum {
    /// Bütün süreçlerin pid, ppid, kısa ad ve başlangıcı (tek sysctl; yol ve sayaç okumaz).
    public static func kisaListe() -> [Int32: YakalamaSureci] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var boyut = 0
        guard sysctl(&mib, 3, nil, &boyut, nil, 0) == 0 else { return [:] }
        boyut += boyut / 8
        let kapasite = boyut / MemoryLayout<kinfo_proc>.stride
        var liste = [kinfo_proc](repeating: kinfo_proc(), count: kapasite)
        guard sysctl(&mib, 3, &liste, &boyut, nil, 0) == 0 else { return [:] }
        var sonuc: [Int32: YakalamaSureci] = [:]
        for kp in liste.prefix(min(kapasite, boyut / MemoryLayout<kinfo_proc>.stride)) where kp.kp_proc.p_pid > 0 {
            var comm = kp.kp_proc.p_comm
            let n = MemoryLayout.size(ofValue: comm)
            let ad = withUnsafePointer(to: &comm) { $0.withMemoryRebound(to: CChar.self, capacity: n) { String(cString: $0) } }
            let t = kp.kp_proc.p_un.__p_starttime
            sonuc[kp.kp_proc.p_pid] = YakalamaSureci(pid: kp.kp_proc.p_pid, ppid: kp.kp_eproc.e_ppid,
                                                     ad: (ad as NSString).lastPathComponent,
                                                     baslangic: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
        }
        return sonuc
    }

    /// Ağacın o ana kadarki işlemci süresi (ns): canlı süreçlerin kendi + beklenmiş çocukları.
    public static func agacIslemciNs(_ kok: Int32, ebeveyn: [Int32: Int32]) -> UInt64 {
        torunlar(kok, ebeveyn: ebeveyn).reduce(UInt64(0)) { t, p in
            guard let r = rusage(p) else { return t }
            return t + r.islemci.kendiNs + r.islemci.cocukNs
        }
    }
}

extension Yakalama {
    /// Bash aracının kabuk komut satırından asıl komut: `… && eval '<komut>' < /dev/null && pwd -P …`.
    /// Bulunamazsa satırın kendisi (`-c` sonrası).
    public static func komut(kabukArgumanlari a: [String]) -> String {
        let satir = a.count >= 3 && a[1] == "-c" ? a[2] : a.dropFirst().joined(separator: " ")
        if let r = satir.range(of: "eval '") {
            var sonuc = ""
            var i = r.upperBound
            while i < satir.endIndex {
                if satir[i...].hasPrefix("'\\''") {
                    sonuc.append("'")
                    i = satir.index(i, offsetBy: 4)
                    continue
                }
                if satir[i] == "'" { return sonuc }
                sonuc.append(satir[i])
                i = satir.index(after: i)
            }
            return sonuc
        }
        return satir
    }

    /// Ağaçta en çok işlemci yemiş sürecin komut satırı (kabuk komutu boş ya da okunamazsa).
    static func enYogunKomut(_ kok: Int32, ebeveyn: [Int32: Int32]) -> String? {
        let liste = AgacOlcum.torunlar(kok, ebeveyn: ebeveyn).filter { $0 != kok }
        let en = liste.max { (AgacOlcum.rusage($0)?.islemci.kendiNs ?? 0) < (AgacOlcum.rusage($1)?.islemci.kendiNs ?? 0) }
        return en.flatMap(AgacOlcum.argumanlar).map { $0.joined(separator: " ") }
    }

    /// Yakalanan ağaç için bilet: koşuyor, sahibi ağacın kökü, sırası yakalandığı an. Bellek tahmini geçmişten ya da
    /// ölçülen ayak izinden, çekirdek tahmini ölçülen ortalamadan. Saf değil (oturum dosyası, klasör, argümanlar okunur).
    public static func bilet(aday: YakalamaAdayi, ayar: Ayarlar, simdi: Double) -> Bilet {
        let ebeveyn = AgacOlcum.ebeveynler()
        let kok = aday.kok.pid
        var komut = AgacOlcum.argumanlar(kok).map { komut(kabukArgumanlari: $0) } ?? ""
        if komut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { komut = enYogunKomut(kok, ebeveyn: ebeveyn) ?? "?" }
        let cwd = Projeler.cwd(kok) ?? Oturumlar.tek(aday.oturumPid)?.cwd ?? NSHomeDirectory()
        let oturum = Oturumlar.tek(aday.oturumPid)
        var b = Bilet(id: Kuyruk.yeniKimlik(), sinif: Siniflandirici.sinif(komut: komut, cwd: cwd, ayarlar: ayar) ?? "agir",
                      komut: komut, cwd: cwd, oturum: oturum?.ad ?? "oturum \(aday.oturumPid)",
                      oturumKimlik: oturum?.kimlik ?? "", simdi: simdi)
        b.durum = .kosuyor
        b.yakalandi = true
        b.sahipPid = kok
        b.sahipBaslangic = aday.kok.baslangic
        b.baslama = aday.kok.baslangic
        b.oturumPid = aday.oturumPid
        b.oturumBasligi = oturum?.ad
        b.tty = Surecler.tty(aday.oturumPid)
        b.isAdi = Siniflandirici.isAdi(komut: komut, ekKomutlar: ayar.ekKomutlar)
            ?? komut.split(separator: " ").first.map { ($0 as NSString).lastPathComponent }
        var onbellek: [String: String?] = [:]
        b.proje = Siniflandirici.projeAdi(kok: Projeler.depoKoku(cwd, onbellek: &onbellek), klasor: cwd)
        let anahtar = Tahminci.anahtar(komut: komut, cwd: cwd)
        b.anahtar = anahtar
        let gecmis = BellekGecmisi.tahminIcin(anahtar: anahtar, isAdi: b.isAdi)
        let olculen = Int(AgacOlcum.agacAyakIzi(kok).bayt / 1_048_576)
        if gecmis.isEmpty {
            b.tahminMB = max(64, olculen)
            b.tahminKaynak = "olcum"
            b.tahminAciklama = "yakalandığında ölçülen ayak izi \(Bicim.mb(olculen))"
        } else {
            let t = Tahminci.tahmin(komut: komut, sinif: b.sinif, ayar: ayar, gecmis: gecmis)
            b.tahminMB = max(t.mb, olculen)
            b.tahminKaynak = t.kaynak.rawValue
            b.tahminAciklama = t.aciklama
        }
        let ct = KapasiteKurali.tahmin(gecmis)
        b.cekirdekTahmini = max(ct.cekirdek ?? 0, aday.cekirdek)
        b.sureTahmini = ct.sure
        b.canliMB = olculen
        b.tepeMB = olculen
        return b
    }
}

extension Kuyruk {
    /// Yakalanan bileti kuyruğa koşan iş olarak yazar: fiş numarası, gişe, günlüğe `yakalandi`. Kilit altında çağrılır.
    /// Kök zaten bir biletin ağacındaysa (bu arada hook'tan girdiyse) yazmaz, nil döner.
    public func yakalananiYaz(_ yeni: Bilet, cekirdek: Double, simdi: Double) -> Bilet? {
        guard let kok = yeni.sahipPid, Surecler.ayniSurec(kok, baslangic: yeni.sahipBaslangic) else { return nil }
        let kosanlar = hepsi().filter { $0.durum == .kosuyor }
        let ebeveyn = AgacOlcum.ebeveynler()
        for k in kosanlar {
            if let p = k.sahipPid, AgacOlcum.torunlar(p, ebeveyn: ebeveyn).contains(kok) { return nil }
        }
        var b = yeni
        b.no = yeniNumara(b.sinif)
        b.gise = Kuyruk.bosGise(sinif: b.sinif, kosanlar: kosanlar)
        b.sonGorulme = simdi
        yaz(b)
        gunlukYaz(olay: "yakalandi", bilet: b, simdi: simdi, ek: [
            "cekirdek": Ondalik(cekirdek), "canliMB": b.canliMB ?? 0, "tahminMB": b.tahminMB ?? 0,
            "tahminKaynak": b.tahminKaynak ?? "", "kosmaSn": simdi - (b.baslama ?? simdi),
        ])
        return b
    }
}

extension Makine {
    /// 1 dk yük ortalaması (tek çağrı); sahte değer `HEADROOM_SAHTE_YUK`.
    public static func yuk1() -> Double {
        if let y = sahte("SAHTE_YUK") { return y }
        var yuk = [Double](repeating: 0, count: 3)
        return getloadavg(&yuk, 3) >= 1 ? yuk[0] : 0
    }
}

extension Yakalama {
    public static var kilitYolu: URL { Yollar.kok.appendingPathComponent("yakalayici.kilit") }
    public static var canlilikYolu: URL { Yollar.kok.appendingPathComponent("yakalayici.json") }

    /// Yakalayıcının son turu: pid, zaman, açık mı (ayar).
    public static func canlilikYaz(simdi: Double, acik: Bool) {
        let d: [String: Any] = ["pid": Int(getpid()), "zaman": Int(simdi), "acik": acik]
        if let v = try? JSONSerialization.data(withJSONObject: d) { try? v.write(to: canlilikYolu, options: .atomic) }
    }

    /// Yakalayıcının durumu: "açık", "ayarda kapalı" ya da "koşmuyor" (son tur 30 sn'den eski ya da hiç yok).
    public static func durum(simdi: Double) -> String {
        guard let v = try? Data(contentsOf: canlilikYolu),
              let j = try? JSONSerialization.jsonObject(with: v) as? [String: Any],
              let z = j["zaman"] as? Double, simdi - z <= 30,
              let p = (j["pid"] as? Int).map(Int32.init), Surecler.canli(p) else { return "koşmuyor" }
        return (j["acik"] as? Bool) == false ? "ayarda kapalı" : "açık"
    }
}
