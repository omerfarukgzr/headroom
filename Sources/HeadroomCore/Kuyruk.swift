import Darwin
import Foundation

public enum Karar: Equatable, Sendable {
    case basla(acKalma: Bool)
    case bekle(neden: String, yer: Int)
}

public struct Gorunum: Sendable {
    public var kosanlar: [Bilet] = []
    /// Canlı bekleyeni olan biletler, sırayla.
    public var bekleyenler: [Bilet] = []
    /// Bekleyeni çıkmış, yeri tutulan biletler. Hiç sahiplenilmemiş biletler burada yoktur.
    public var rezerveler: [Bilet] = []
    public init() {}
}

public final class Kuyruk {
    /// `hazirla: false` klasörleri oluşturmaz (yalnız okuyan komutlar için).
    public init(hazirla: Bool = true) { if hazirla { Yollar.hazirla() } }

    // MARK: Depo

    /// Bütün okuma-karar-yazma adımları bu kilidin içinde yapılır; iki bekleyen aynı slotu alamaz.
    /// Arka plan önceliğindeki süreç (gözcü) kilidi beklerken ve tutarken normal önceliğe çıkar (`Oncelik`).
    /// Sahibi kilit dosyasına yazılır (`Kuyruk.kilitSahibi`).
    public func kilitli<T>(_ govde: () -> T) -> T {
        Oncelik.normalde {
            let fd = Kuyruk.kilitAc()
            guard fd >= 0 else { return govde() }
            flock(fd, LOCK_EX)
            Kuyruk.sahipYaz(fd)
            defer { Kuyruk.birak(fd) }
            return govde()
        }
    }

    private func dosya(_ id: String) -> URL { Yollar.biletler.appendingPathComponent("\(id).json") }

    public func hepsi() -> [Bilet] {
        let fm = FileManager.default
        guard let adlar = try? fm.contentsOfDirectory(atPath: Yollar.biletler.path) else { return [] }
        let coz = JSONDecoder()
        return adlar.filter { $0.hasSuffix(".json") }.compactMap { ad -> Bilet? in
            guard let veri = try? Data(contentsOf: Yollar.biletler.appendingPathComponent(ad)) else { return nil }
            return try? coz.decode(Bilet.self, from: veri)
        }
        .sorted { $0.sira == $1.sira ? $0.id < $1.id : $0.sira < $1.sira }
    }

    public func bul(_ id: String) -> Bilet? {
        guard let veri = try? Data(contentsOf: dosya(id)) else { return nil }
        return try? JSONDecoder().decode(Bilet.self, from: veri)
    }

    public func yaz(_ b: Bilet) {
        if let veri = try? JSONEncoder().encode(b) { try? veri.write(to: dosya(b.id), options: .atomic) }
    }

    public func sil(_ id: String) {
        try? FileManager.default.removeItem(at: dosya(id))
        PayDosyasi.sil(id)
    }

    public static func yeniKimlik() -> String {
        let ms = UInt64(Date().timeIntervalSince1970 * 1000)
        let harfler = Array("abcdefghjkmnpqrstuvwxyz23456789")
        let ek = String((0..<3).map { _ in harfler.randomElement()! })
        return String(ms % 2_176_782_336, radix: 36) + ek
    }

    /// Sınıfın bir sonraki fiş numarası. Kilit altında çağrılır.
    public func yeniNumara(_ sinif: String) -> Int {
        var sayaclar = (try? Data(contentsOf: Yollar.sayac)).flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
        let n = (sayaclar[sinif] ?? 0) % 999 + 1
        sayaclar[sinif] = n
        if let veri = try? JSONEncoder().encode(sayaclar) { try? veri.write(to: Yollar.sayac, options: .atomic) }
        return n
    }

    /// Sınıfın boş gişelerinden en küçük numaralısı.
    public static func bosGise(sinif: String, kosanlar: [Bilet]) -> Int {
        let dolu = Set(kosanlar.filter { $0.sinif == sinif }.compactMap(\.gise))
        return (1...64).first { !dolu.contains($0) } ?? 1
    }

    public func sonBaslatma() -> Double {
        guard let s = try? String(contentsOf: Yollar.sonBaslatma, encoding: .utf8) else { return 0 }
        return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    public func sonBaslatmaYaz(_ t: Double) {
        try? String(t).write(to: Yollar.sonBaslatma, atomically: true, encoding: .utf8)
    }

    public static func bekleyenCanli(_ b: Bilet) -> Bool {
        b.durum == .bekliyor && b.bekleyenPid.map(Surecler.canli) == true
    }

    /// Biten işlerin slotunu boşaltır, süresi dolan rezerveleri siler, sahiplenilmemiş biletleri kaldırır.
    /// Kilit altında çağrılır.
    public func temizle(simdi: Double, ayarlar: Ayarlar) {
        yetimleriDevamEttir(simdi: simdi)
        let biletler = hepsi()
        PayDosyasi.yetimleriSil(biletler: Set(biletler.map(\.id)), simdi: simdi)
        for b in biletler {
            switch b.durum {
            case .kosuyor:
                if let pid = b.sahipPid, Surecler.ayniSurec(pid, baslangic: b.sahipBaslangic) { continue }
                bitir(b, simdi: simdi)
            case .yeni, .bekliyor:
                if Kuyruk.bekleyenCanli(b) { continue }
                if !b.sahiplenildi {
                    if simdi - b.olusturma > Double(ayarlar.sahipsizSure) { sahipsizeTasi(b, simdi: simdi) }
                } else if simdi - b.sonGorulme > Double(ayarlar.rezerve) {
                    sil(b.id)
                }
            }
        }
    }

    // MARK: Sahipsiz biletler

    /// Hiçbir `headroom al`'ın sahiplenmediği bileti kuyruktan kaldırır. Dosya bir saat `sahipsiz/` altında durur:
    /// komut çok geç başlarsa (ör. izin sorusu uzun sürdü) `headroom al` bileti oradan geri alır.
    func sahipsizeTasi(_ b: Bilet, simdi: Double) {
        let fm = FileManager.default
        let hedef = Yollar.sahipsizler.appendingPathComponent("\(b.id).json")
        try? fm.removeItem(at: hedef)
        if (try? fm.moveItem(at: dosya(b.id), to: hedef)) == nil { sil(b.id) }
        for ad in (try? fm.contentsOfDirectory(atPath: Yollar.sahipsizler.path)) ?? [] {
            let yol = Yollar.sahipsizler.appendingPathComponent(ad)
            let t = ((try? fm.attributesOfItem(atPath: yol.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            if simdi - t > 3600 { try? fm.removeItem(at: yol) }
        }
    }

    /// Kaldırılmış sahipsiz bileti kuyruğa geri koyar (yeni sıra anahtarıyla). Kilit altında çağrılır.
    public func sahipsizdenGeriAl(_ id: String, simdi: Double) -> Bilet? {
        let yol = Yollar.sahipsizler.appendingPathComponent("\(id).json")
        guard let veri = try? Data(contentsOf: yol), var b = try? JSONDecoder().decode(Bilet.self, from: veri) else { return nil }
        try? FileManager.default.removeItem(at: yol)
        b.sira = simdi
        b.sonGorulme = simdi
        yaz(b)
        return b
    }

    // MARK: Bitiş

    /// Koşan işi kapatır: bitişi sınıflandırır (`Bitis.siniflandir`), günlüğe "bitti" (süre, tepe bellek, tahmin,
    /// çıkış kodu, bitiş türü) yazar, imzanın geçmişine ekler, bileti siler. Kilit altında çağrılır; gözcü,
    /// `headroom al --son`, `headroom kos` ve `temizle` aynı yolu kullanır (ilk gelen kapatır).
    @discardableResult
    public func bitir(_ b: Bilet, simdi: Double) -> BitisKarari {
        let sure = simdi - (b.baslama ?? simdi)
        let sikisma = MakineDeposu.oku(simdi: simdi).sikisiyor
            || (b.sonSikisma.map { simdi - $0 <= Bitis.sikismaPayi } ?? false)
        let tahmin = b.tahminMB ?? Ayarlar.oku().sinifTahmini(b.sinif)
        let karar = Bitis.siniflandir(BitisOlgusu(cikis: b.cikis, sinyal: b.sinyal, tepeMB: b.tepeMB, tahminMB: tahmin,
                                                  butceMB: b.butceMB, sikisma: sikisma, kacak: b.kacak,
                                                  oncekiTepeler: b.anahtar.map { BellekGecmisi.oncekiTepeler(anahtar: $0, isAdi: b.isAdi) } ?? []))
        var ek: [String: Any] = ["sure": sure, "bitis": karar.tur.rawValue]
        if let t = b.tepeMB { ek["tepeMB"] = t }
        if let t = b.tahminMB { ek["tahminMB"] = t }
        if let k = b.tahminKaynak { ek["tahminKaynak"] = k }
        if let c = b.cikis { ek["cikis"] = Int(c) }
        if let s = karar.sinyal { ek["sinyal"] = Int(s) }
        if let g = karar.gerekce { ek["bellekNeden"] = g }
        if let v = b.butceMB { ek["butceMB"] = v }
        if let p = b.pay { ek["pay"] = p }
        if let k = b.kacak {
            ek["kacakMB"] = k.canliMB
            ek["kacakSiniriMB"] = k.sinirMB
        }
        // Duraklatılmışken biten işin (sahip öldü) ağaçtan kopmuş durdurulmuş çocukları kalmasın.
        var toplam = b.duraklatmaToplam ?? 0
        if let d = b.duraklatma {
            Duraklatici.surdur(sahip: nil, baslangic: nil, kayitli: d.surecler)
            toplam += max(0, simdi - d.baslangic)
        }
        if let n = b.duraklatmaSayisi, n > 0 {
            ek["duraklatmaSayisi"] = n
            ek["duraklatmaSn"] = toplam
        }
        // Faz 1: çekirdek ölçüsü (karar kullanmaz). Ortalama = işlemci süresi / duvar saati.
        let olcu = Kuyruk.cekirdekOzeti(b, sure: sure)
        for (k, v) in olcu.gunluk { ek[k] = v }
        if let anahtar = b.anahtar, let t = BellekGecmisi.tekBasinaSure(anahtar: anahtar, isAdi: b.isAdi) {
            ek["tekBasinaSure"] = t
        }
        gunlukYaz(olay: "bitti", bilet: b, simdi: simdi, ek: ek)
        let tepe = b.tepeMB ?? 0
        if let anahtar = b.anahtar, tepe > 0 || [.bellek, .supheli, .kacak].contains(karar.tur) {
            // Kaçak kaydı yazılır (geçmişte görünsün) ama `bellek` nil'dir ve `kacak` taşır: tahmine ve soğumaya girmez.
            let bellek: Bool? = [.bilinmiyor, .kacak].contains(karar.tur) ? nil : (karar.tur == .bellek || karar.tur == .supheli)
            BellekGecmisi.ekle(anahtar: anahtar, isAdi: b.isAdi, kayit: BellekKaydi(tepeMB: tepe, sure: Int(sure), zaman: simdi,
                                                                    cikis: b.cikis, bellek: bellek, fis: b.fis,
                                                                    kacak: karar.tur == .kacak ? true : nil,
                                                                    cekirdek: olcu.ortalama, tepeCekirdek: b.tepeCekirdek,
                                                                    dockerCekirdek: olcu.docker, birlikte: b.birlikte, pay: b.pay))
        }
        sil(b.id)
        return karar
    }

    /// Bitişte yazılacak çekirdek alanları: ortalama, tepe, işlemci süresi, bekleme oranı, Docker ortalaması,
    /// birlikte koşan iş sayısı, en büyük kuyruk dışı yük. Ölçülmemiş alan yazılmaz.
    static func cekirdekOzeti(_ b: Bilet, sure: Double) -> (gunluk: [String: Any], ortalama: Double?, docker: Double?) {
        func yuvarla(_ d: Double) -> Double { (d * 100).rounded() / 100 }
        var g: [String: Any] = [:]
        let ortalama = b.islemciSn.flatMap { sure >= 1 ? yuvarla($0 / sure) : nil }
        let docker = b.dockerSn.flatMap { sure >= 1 ? yuvarla($0 / sure) : nil }
        if let v = ortalama { g["cekirdek"] = Ondalik(v) }
        if let v = b.tepeCekirdek { g["tepeCekirdek"] = Ondalik(yuvarla(v)) }
        if let v = b.islemciSn { g["islemciSn"] = Ondalik(yuvarla(v)) }
        if let v = b.beklemeOrani { g["beklemeOrani"] = Ondalik(yuvarla(v)) }
        if let v = docker { g["dockerCekirdek"] = Ondalik(v) }
        if let v = b.birlikte { g["birlikte"] = v }
        if let d = b.disYuk { g["disYuk"] = ["ad": d.ad, "cekirdek": yuvarla(d.cekirdek)] }
        return (g, ortalama, docker)
    }

    public func gorunum() -> Gorunum {
        var g = Gorunum()
        for b in hepsi() {
            if b.durum == .kosuyor {
                g.kosanlar.append(b)
            } else if Kuyruk.bekleyenCanli(b) {
                g.bekleyenler.append(b)
            } else if b.sahiplenildi {
                g.rezerveler.append(b)
            }
        }
        return g
    }

    // MARK: Kullanıcı işlemleri

    /// Bekleyen bileti iptal eder; bekleyen `headroom al` bunu görüp çıkar.
    public func iptal(_ id: String) {
        kilitli {
            FileManager.default.createFile(atPath: Yollar.iptaller.appendingPathComponent(id).path, contents: nil)
            sil(id)
        }
    }

    public func iptalEdildiMi(_ id: String, temizle: Bool) -> Bool {
        let yol = Yollar.iptaller.appendingPathComponent(id).path
        guard FileManager.default.fileExists(atPath: yol) else { return false }
        if temizle { try? FileManager.default.removeItem(atPath: yol) }
        return true
    }

    public func oneAl(_ id: String) {
        kilitli {
            guard var b = bul(id), b.durum != .kosuyor else { return }
            let enOn = hepsi().filter { $0.durum != .kosuyor }.map(\.sira).min() ?? b.sira
            b.sira = enOn - 1
            yaz(b)
        }
    }

    /// Soğumadaki biletin soğumasını kaldırır (`headroom baslat`). Bellek ve yer kurallarına yine uyulur.
    /// Bilet bulunamadıysa ya da koşuyorsa false.
    @discardableResult
    public func sogumayiKaldir(_ id: String) -> Bool {
        kilitli {
            guard var b = bul(id), b.durum != .kosuyor else { return false }
            b.sogumaAtla = true
            yaz(b)
            return true
        }
    }

    /// Çok büyük işi onaylar ("Başlat", `headroom baslat`): iş kuyrukta başka iş koşmuyorken ve sıkışma yokken
    /// tek başına başlar. Bilet bulunamadıysa ya da koşuyorsa false.
    @discardableResult
    public func onayla(_ id: String) -> Bool {
        kilitli {
            guard var b = bul(id), b.durum != .kosuyor else { return false }
            b.onay = true
            yaz(b)
            return true
        }
    }

    // MARK: Günlük

    /// İşin hangi oturumdan geldiği ve ne olduğu; günlükte ve `durum --json`'da aynı adlarla durur. Yalnız dolu alanlar.
    public static func kimlikAlanlari(_ b: Bilet) -> [String: Any] {
        var d: [String: Any] = [:]
        if !b.oturumKimlik.isEmpty { d["oturumKimlik"] = b.oturumKimlik }
        if let v = b.oturumBasligi { d["oturumBasligi"] = v }
        if let v = b.oturumBaslikKaynagi { d["oturumBaslikKaynagi"] = v }
        if let v = b.ajan { d["ajan"] = v }
        if let v = b.transcript { d["transcript"] = v }
        if let v = b.oturumPid { d["oturumPid"] = Int(v) }
        if let v = b.tty { d["tty"] = v }
        if let v = b.isAdi { d["isAdi"] = v }
        if let v = b.proje { d["proje"] = v }
        return d
    }

    public func gunlukYaz(olay: String, bilet: Bilet, simdi: Double, ek: [String: Any] = [:]) {
        var kayit: [String: Any] = ["zaman": Int(simdi), "olay": olay, "id": bilet.id, "sinif": bilet.sinif,
                                    "oturum": bilet.oturum, "komut": bilet.ozet, "fis": bilet.fis]
        for (k, v) in Kuyruk.kimlikAlanlari(bilet) { kayit[k] = v }
        for (k, v) in ek { kayit[k] = (v as? Ondalik)?.deger ?? (v as? Double).map { Int($0) } ?? v }
        guard let veri = try? JSONSerialization.data(withJSONObject: kayit, options: [.sortedKeys]) else { return }
        MakineDeposu.satirEkle(veri, yol: Yollar.gunluk.path, sinir: Kuyruk.gunlukSiniri)
    }

    /// Günlük bu boyutu geçince `.1` olarak döner. Yoğun günde ~2,7 MB birikiyor (26-27 Kas 2026: 1 MB 9 saatte doldu);
    /// döndükten hemen sonra da en az 7 gün kalsın diye 24 MB. Uygulama yalnız sonunu okur.
    public static let gunlukSiniri = 24_000_000
}
