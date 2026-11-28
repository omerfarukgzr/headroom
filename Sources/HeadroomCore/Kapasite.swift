import Foundation

/// Ölçerek karar planı, Faz 3: sabit iş sayısı yerine çekirdek kapasitesine göre karar.
/// - `kapali`: yeni kural hiç hesaplanmaz (eski davranış, gölge satırları yok).
/// - `golge` (varsayılan): karar eski kuralla verilir; yeni kural yalnız günlüğe ve `hr durum`'a "başlardı/beklerdi" yazar.
/// - `acik`: karar yeni kuralla verilir.
public enum KapasiteKipi: String, Codable, Sendable {
    case kapali, golge, acik
}

/// Yeni kuralın makineden aldığı çekirdek ölçüleri. Saf veri: testler elle kurar.
public struct CekirdekOlcumu: Equatable, Sendable {
    /// Hızlı (P) ve tasarruflu (E) çekirdek sayısı. Tasarruflu bilinmiyorsa 0 (hepsi hızlı sayılır).
    public var hizli: Int
    public var tasarruflu: Int
    /// Mac'te o an dolu mantıksal çekirdek (kuyruk işleri dahil; kullanıcı + sistem payı × çekirdek sayısı).
    public var dolu: Double
    /// 1 dk yük ortalaması.
    public var yuk1: Double
    /// Kuyruk dışında işlemciyi en çok kullanan grup; yalnız neden metninde kullanılır.
    public var disEnBuyuk: DisYuk?

    public init(hizli: Int, tasarruflu: Int, dolu: Double, yuk1: Double, disEnBuyuk: DisYuk? = nil) {
        self.hizli = hizli
        self.tasarruflu = tasarruflu
        self.dolu = dolu
        self.yuk1 = yuk1
        self.disEnBuyuk = disEnBuyuk
    }

    public var cekirdekSayisi: Int { max(1, hizli + tasarruflu) }

    public init(makine: Makine, disEnBuyuk: DisYuk?) {
        let n = makine.cekirdek
        let h = makine.hizliSayisi > 0 && makine.hizliSayisi <= n ? makine.hizliSayisi : n
        self.init(hizli: h, tasarruflu: n - h, dolu: makine.islemci / 100 * Double(n), yuk1: makine.yuk1, disEnBuyuk: disEnBuyuk)
    }
}

/// Eşikler. 27 Kas 18:30 – 28 Kas 13:50 arası Faz 1 ölçümlü 239 işten türetildi:
/// - İşin ortalama çekirdeği ortanca 0,94, %75'lik 1,57, %90'lık 2,63; tepe ortanca 1,83, %90'lık 5,5. Rezerv ortalamadan
///   gelir: tepeler kısa (vitest tepe %90 6,6 iken ortalama 1,5) ve aynı anda gelmez; sürekli sıkışmayı kasma ölçüsü yakalar.
/// - Geçmişi olmayan ağır iş 2 çekirdek sayılır: ağır işlerin ~%85'i ortalamada 2'nin altında.
/// - Kuyruk boşken Mac'in dolu çekirdeği ortanca 1,3, %90'lık 3,9 (mantıksal). Kapasite 4P + 4E/2 = 6, arayüz payı 0,5:
///   bu Mac'te yeni işe 5,5 çekirdek; mantıksal 8 çekirdeğin kalan ~2,5'i ekran, ses, tarayıcı ve E çekirdeklerinin
///   yavaşlığı için boş kalır.
/// - Kasma: işin çekirdek sırası beklemesi / koşma oranı (`beklemeOrani`). Tek başına koşan işlerde ortanca 0,16, %90'lık
///   1,04; bir işle birlikte koşanlarda ortanca 0,65, %90'lık 2,08 ve süre tek başına süresinin ortanca 3 katı. Eşik 1:
///   koşan iş koştuğu kadar sıra bekliyorsa yeni iş eklemek herkesi yavaşlatır. Yük ortalaması çekirdek sayısının 1,5
///   katını geçince de kasma sayılır (Faz 2 kabul ölçütüyle aynı sınır).
/// - Deneme yeri: işlerin ortanca süresi 11 sn, %75'lik 29 sn. Geçmişindeki en uzun koşusu 30 sn'yi geçmeyen ya da
///   geçmişi olmayan iş deneme yerine adaydır; 30 sn'de bitmezse normal iş sayılır.
public enum KapasiteKurali {
    public static let tasarrufluKatsayi = 0.5
    public static let arayuzPayi = 0.5
    public static let kasmaEsigi = 1.0
    /// Kasma ölçüsüne girmesi için koşan işin en az bu kadar işlemci harcamış olması (sn): yeni işin oranı gürültülü.
    public static let kasmaEnAzIslemci = 3.0
    public static let yukCarpani = 1.5
    public static let denemeSuresi = 30.0
    /// Deneme yerine başlamak için ölçülen boş çekirdek (kapasite − dolu) en az bu kadar olmalı.
    public static let denemeBosEnAz = 1.0

    /// Geçmişi olmayan işin çekirdek tahmini.
    public static func varsayilanIstek(_ sinif: String) -> Double {
        switch sinif {
        case "tarayici": return 1.5
        default: return 2.0
        }
    }

    /// Kapasite (mantıksal çekirdek cinsinden): hızlılar tam, tasarruflular yarım, eksi arayüz payı.
    public static func kapasite(_ o: CekirdekOlcumu) -> Double {
        max(1, Double(o.hizli) + Double(o.tasarruflu) * tasarrufluKatsayi - arayuzPayi)
    }

    /// Geçmişten işin çekirdek ve süre tahmini: kaçak olmayan son koşuların en büyük ortalama çekirdeği ve en uzun süresi.
    public static func tahmin(_ kayitlar: [BellekKaydi]) -> (cekirdek: Double?, sure: Int?) {
        let k = kayitlar.filter { $0.kacak != true }
        let c = k.compactMap(\.cekirdek).filter { $0 > 0 }.max()
        let s = k.map(\.sure).max()
        return (c.map { ($0 * 100).rounded() / 100 }, s)
    }

    /// Bilet deneme yerinde ve süresi dolmadı mı?
    public static func denemede(_ b: Bilet, simdi: Double) -> Bool {
        b.deneme == true && simdi - (b.baslama ?? simdi) < denemeSuresi
    }

    /// Deneme yerine aday mı: geçmişi kısa ya da bilinmiyor.
    public static func denemeAdayi(_ b: Bilet) -> Bool {
        guard let s = b.sureTahmini else { return true }
        return Double(s) <= denemeSuresi
    }
}

public extension Bilet {
    /// Yeni kuralda bu işin istediği çekirdek.
    var cekirdekIstegi: Double {
        let t = cekirdekTahmini ?? KapasiteKurali.varsayilanIstek(sinif)
        return pay.map { min(t, Double($0)) } ?? t
    }

    /// Koşan işin çekirdek defterinde tuttuğu yer: max(tahmin, ölçülen).
    var cekirdekRezervi: Double { max(cekirdekIstegi, cekirdek ?? 0) }
}

/// Çekirdek defteri: bellek defterinin (`BellekDurumu`) çekirdek karşılığı.
public struct CekirdekDefteri: Equatable, Sendable {
    public var cekirdekSayisi: Int
    public var kapasite: Double
    public var dolu: Double
    /// Kuyruk işlerinin ölçülen toplam çekirdeği.
    public var kuyruk: Double
    /// Kuyruk dışı yük: ölçülen toplam − kuyruk işleri.
    public var disYuk: Double
    /// Koşanların rezervi (her biri max(tahmin, ölçülen)).
    public var rezerv: Double
    public var yuk1: Double
    public var disEnBuyuk: DisYuk?
    /// Kasıyorsa okunur nedeni.
    public var kasma: String?

    /// Yeni iş için yer: kapasite − kuyruk dışı yük − koşanların rezervi.
    public var bos: Double { max(0, kapasite - disYuk - rezerv) }
    /// Ölçüme göre boş: kapasite − dolu (rezerv değil; deneme yeri buna bakar).
    public var olculenBos: Double { max(0, kapasite - dolu) }

    public static func hesapla(kosanlar: [Bilet], olcum o: CekirdekOlcumu, simdi: Double) -> CekirdekDefteri {
        let n = o.cekirdekSayisi
        let kuyruk = kosanlar.reduce(0.0) { $0 + ($1.cekirdek ?? 0) }
        let dolu = max(0, o.dolu)
        var kasma: String?
        if o.yuk1 >= KapasiteKurali.yukCarpani * Double(n) {
            kasma = "yük ortalaması \(Bicim.ondalik(o.yuk1)), \(n) çekirdeğin \(Bicim.ondalik(KapasiteKurali.yukCarpani)) katını geçti"
        } else if let en = kosanlar.filter({ ($0.islemciSn ?? 0) >= KapasiteKurali.kasmaEnAzIslemci && $0.beklemeOrani != nil })
            .max(by: { $0.beklemeOrani! < $1.beklemeOrani! }), let oran = en.beklemeOrani, oran >= KapasiteKurali.kasmaEsigi {
            kasma = "koşan \(en.fis) koştuğu sürenin %\(Int((oran * 100).rounded()))'i kadar çekirdek sırası bekliyor"
        }
        return CekirdekDefteri(cekirdekSayisi: n, kapasite: KapasiteKurali.kapasite(o), dolu: dolu, kuyruk: kuyruk,
                               disYuk: max(0, dolu - kuyruk), rezerv: kosanlar.reduce(0.0) { $0 + $1.cekirdekRezervi },
                               yuk1: o.yuk1, disEnBuyuk: o.disEnBuyuk, kasma: kasma)
    }

    /// "Mac dolu: 8 çekirdeğin 7,5'i dolu, yeni işe 0,4 çekirdek yer var (kapasite 5,5), bu iş 2,0 istiyor; kuyruk dışı en
    /// büyük yük Simulator (4,1 çekirdek)".
    public func doluNedeni(istek: Double) -> String {
        var s = "Mac dolu: \(cekirdekSayisi) çekirdeğin \(Bicim.ondalik(dolu))\(Bicim.iyelik(Bicim.ondalik(dolu))) dolu, yeni işe \(Bicim.ondalik(bos)) çekirdek "
            + "yer var (kapasite \(Bicim.ondalik(kapasite)), kuyruk dışı \(Bicim.ondalik(disYuk)), koşanlar \(Bicim.ondalik(rezerv)) tutuyor), "
            + "bu iş \(Bicim.ondalik(istek)) istiyor"
        if let d = disEnBuyuk { s += "; kuyruk dışı en büyük yük \(d.ad) (\(Bicim.cekirdek(d.cekirdek)))" }
        return s
    }

    /// Günlüğe yazılan sayılar.
    public var gunluk: [String: Any] {
        func y(_ d: Double) -> Ondalik { Ondalik((d * 10).rounded() / 10) }
        var d: [String: Any] = ["kapasite": y(kapasite), "dolu": y(dolu), "kuyrukCekirdek": y(kuyruk), "disCekirdek": y(disYuk),
                                "rezervCekirdek": y(rezerv), "bosCekirdek": y(bos), "yuk1": y(yuk1)]
        if let k = kasma { d["kasma"] = k }
        if let e = disEnBuyuk { d["disEnBuyuk"] = e.ad }
        return d
    }
}
