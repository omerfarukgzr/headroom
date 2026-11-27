import Foundation

/// Günlükten okunan tek iş: ne zaman başladı, ne kadar bekledi, ne kadar sürdü.
public struct GecmisIs: Identifiable, Sendable {
    public var id: String
    public var fis: String
    public var sinif: String
    public var oturum: String
    public var komut: String
    public var baslama: Double
    public var bekleme: Double
    /// Bittiyse süresi; hâlâ koşuyorsa nil.
    public var sure: Double?
    /// Başlarken verilen bellek tahmini ve bitince ölçülen tepe ayak izi (MB); eski kayıtlarda yok.
    public var tahminMB: Int?
    public var tepeMB: Int?
    /// Biliniyorsa çıkış kodu (`headroom kos` yazar; hook yolunda bilinmez).
    public var cikis: Int32?
    /// Nasıl bitti (`BitisTuru`); eski kayıtlarda yok.
    public var bitis: BitisTuru?
    public var sinyal: Int32?
    /// Bellek kaynaklıysa gerekçe.
    public var bellekNeden: String?
    /// İşin kimliği (`Kuyruk.kimlikAlanlari`); eski kayıtlarda yok. Bitişteki değer başlangıçtakinin üstüne yazılır.
    public var oturumKimlik: String?
    public var oturumBasligi: String?
    public var ajan: String?
    public var isAdi: String?
    public var proje: String?
    /// Faz 3: bu koşuda kaç kez ve toplam kaç saniye duraklatıldı.
    public var duraklatmaSayisi: Int?
    public var duraklatmaSn: Double?
    /// Faz 1: ortalama ve tepe çekirdek, o sıradaki Docker çekirdeği, birlikte koşan en çok iş, bu iş tek başına
    /// koşarken ortanca süresi (bitişten önceki geçmişten). Eski kayıtlarda yok.
    public var cekirdek: Double?
    public var tepeCekirdek: Double?
    public var dockerCekirdek: Double?
    public var birlikte: Int?
    public var tekBasinaSure: Double?
    /// Hook komutu "bu Mac'te koşmayan komutlar" kuralıyla reddetti: kural komutu ve kullanıcının mesajı.
    /// Böyle kayıt koşmamıştır; süre ve bekleme 0'dır, sayımlara girmez.
    public var reddedildi = false
    public var retKurali: String?
    public var retMesaji: String?

    public init(id: String, fis: String = "", sinif: String, oturum: String, komut: String, baslama: Double,
                bekleme: Double, sure: Double?, tahminMB: Int? = nil, tepeMB: Int? = nil, cikis: Int32? = nil,
                bitis: BitisTuru? = nil, sinyal: Int32? = nil, bellekNeden: String? = nil) {
        self.bitis = bitis
        self.sinyal = sinyal
        self.bellekNeden = bellekNeden
        self.id = id
        self.fis = fis
        self.sinif = sinif
        self.oturum = oturum
        self.komut = komut
        self.baslama = baslama
        self.bekleme = bekleme
        self.sure = sure
        self.tahminMB = tahminMB
        self.tepeMB = tepeMB
        self.cikis = cikis
    }
}

public enum Gecmis {
    /// Son işler, en yenisi başta. Günlüğün son kısmını okur.
    /// `pay`: dosyanın sonundan okunacak bayt. Bugünün özeti için uygulama daha geniş okur.
    public static func oku(enCok: Int = 300, pay: UInt64 = 200_000) -> [GecmisIs] {
        guard let h = FileHandle(forReadingAtPath: Yollar.gunluk.path) else { return [] }
        defer { try? h.close() }
        let boyut = h.seekToEndOfFile()
        h.seek(toFileOffset: boyut > pay ? boyut - pay : 0)
        guard let metin = String(data: h.readDataToEndOfFile(), encoding: .utf8) else { return [] }
        var isler: [String: GecmisIs] = [:]
        var sira: [String] = []
        for satir in metin.split(separator: "\n") {
            guard let j = try? JSONSerialization.jsonObject(with: Data(satir.utf8)) as? [String: Any],
                  let id = j["id"] as? String, let olay = j["olay"] as? String else { continue }
            let zaman = (j["zaman"] as? Double) ?? 0
            func kimlik(_ i: inout GecmisIs) {
                if let v = j["oturumKimlik"] as? String { i.oturumKimlik = v }
                if let v = j["oturumBasligi"] as? String { i.oturumBasligi = v }
                if let v = j["ajan"] as? String { i.ajan = v }
                if let v = j["isAdi"] as? String { i.isAdi = v }
                if let v = j["proje"] as? String { i.proje = v }
            }
            if olay == "basladi" {
                isler[id] = GecmisIs(id: id, fis: (j["fis"] as? String) ?? "", sinif: (j["sinif"] as? String) ?? "",
                                     oturum: (j["oturum"] as? String) ?? "", komut: (j["komut"] as? String) ?? "",
                                     baslama: zaman, bekleme: (j["bekleme"] as? Double) ?? 0, sure: nil,
                                     tahminMB: j["tahminMB"] as? Int, tepeMB: nil)
                kimlik(&isler[id]!)
                sira.append(id)
            } else if olay == "reddedildi" {
                var r = GecmisIs(id: id, sinif: (j["sinif"] as? String) ?? "", oturum: (j["oturum"] as? String) ?? "",
                                 komut: (j["komut"] as? String) ?? "", baslama: zaman, bekleme: 0, sure: 0)
                r.reddedildi = true
                r.retKurali = j["kural"] as? String
                r.retMesaji = j["mesaj"] as? String
                kimlik(&r)
                isler[id] = r
                sira.append(id)
            } else if olay == "bitti", var i = isler[id] {
                i.sure = (j["sure"] as? Double) ?? 0
                i.tepeMB = j["tepeMB"] as? Int
                i.cikis = (j["cikis"] as? Int).map { Int32(truncatingIfNeeded: $0) }
                i.bitis = (j["bitis"] as? String).flatMap(BitisTuru.init(rawValue:))
                i.sinyal = (j["sinyal"] as? Int).map { Int32(truncatingIfNeeded: $0) }
                i.bellekNeden = j["bellekNeden"] as? String
                i.duraklatmaSayisi = j["duraklatmaSayisi"] as? Int
                i.duraklatmaSn = (j["duraklatmaSn"] as? Double) ?? (j["duraklatmaSn"] as? Int).map(Double.init)
                i.cekirdek = j["cekirdek"] as? Double
                i.tepeCekirdek = j["tepeCekirdek"] as? Double
                i.dockerCekirdek = j["dockerCekirdek"] as? Double
                i.birlikte = j["birlikte"] as? Int
                i.tekBasinaSure = j["tekBasinaSure"] as? Double
                kimlik(&i)
                isler[id] = i
            }
        }
        return sira.reversed().prefix(enCok).compactMap { isler[$0] }
    }

    /// "tek başına 19 sn sürerdi, bu sefer 54 sn (2,8 kat yavaş)". Tek başına süresi bilinmiyorsa onu söyler.
    public static func yavaslama(sure: Double, tekBasina: Double?) -> String {
        guard let t = tekBasina, t >= 1 else { return "tek başına süresi henüz bilinmiyor" }
        var c = "tek başına \(Bicim.sure(t)) sürerdi, bu sefer \(Bicim.sure(sure))"
        let oran = sure / t
        if oran >= 1.2 { c += " (\(Bicim.ondalik(oran)) kat yavaş)" }
        return c
    }

    /// Kaydın bitiş türü; eski kayıtlarda çıkış kodundan çıkarılır.
    public static func tur(_ i: GecmisIs) -> BitisTuru? {
        if let b = i.bitis { return b }
        guard i.sure != nil else { return nil }
        guard let c = i.cikis else { return .bilinmiyor }
        return c == 0 ? .basarili : .hata
    }

    /// Aynı komutun son bitmiş koşusunun süresi; ilerleme çubuğu bundan tahmin edilir.
    public static func oncekiSure(komut: String, isler: [GecmisIs]) -> Double? {
        isler.first { $0.komut == komut && ($0.sure ?? 0) > 1 }?.sure
    }
}
