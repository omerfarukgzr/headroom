import Foundation

/// Ekranın en üstündeki durum cümlesinin rengi.
public enum DurumSeviyesi: Equatable, Sendable { case iyi, uyari, kotu, kapali }

/// Durum cümlesi: büyük başlık ve altındaki olgu satırı ("2 iş koşuyor · 3,2 GB yer var").
public struct DurumCumlesi: Equatable, Sendable {
    public var seviye: DurumSeviyesi
    public var baslik: String
    public var olgu: String

    public init(_ seviye: DurumSeviyesi, _ baslik: String, _ olgu: String) {
        self.seviye = seviye
        self.baslik = baslik
        self.olgu = olgu
    }
}

/// Durum cümlesinin girdisi: makine ve kuyruğun o anki hali. Saf veri; testler elle kurar.
public struct DurumGirdisi: Sendable {
    public var etkin = true
    public var kosan = 0
    public var bekleyen = 0
    /// Sıraya girmeden koşan ağır işler.
    public var disarida = 0
    public var bosMB = 0
    /// Bellek yüzünden bekleyen iş sayısı ve ilkinin isteği (MB).
    public var bellekBekleyen = 0
    public var bellekIstekMB: Int?
    /// Ağır kademe (bellek sıkıştı).
    public var sikisiyor = false
    /// Hafif kademe (bellek zorlanıyor): işler tek tek, en çok `zorlanmaSinirMB` isteyenler başlar.
    public var zorlaniyor = false
    public var zorlanmaSinirMB = 2048
    public var basincKritik = false
    /// Sıkışma bitti, sakinlik sayacında kalan saniye.
    public var sakinKalan: Int?
    public var islemciYuzde = 0.0
    public var islemciSinir = 90
    public var sogumada = 0
    /// En erken biten soğumaya kalan saniye.
    /// Onay bekleyen çok büyük işler; ilkinin adı, isteği ve kuyruk boşken kalacak oda (MB).
    public var onayBekleyen = 0
    public var onayAd: String?
    public var onayIstekMB: Int?
    public var onayOdaMB: Int?
    /// Duraklatılmış işler; kaçı bellek sıkışması yüzünden kendiliğinden.
    public var duraklatilan = 0
    public var otomatikDuraklatilan = 0
    public var sogumaKalan: Double?
    public init() {}
}

extension DurumCumlesi {
    /// Makine + kuyruk → tek cümle. Öncelik: kuyruk kapalı, sıkışma, onay, duraklatma, zorlanma, işlemci, bellek, soğuma,
    /// sıra, rahat.
    public static func hesapla(_ g: DurumGirdisi) -> DurumCumlesi {
        let kosan = g.kosan == 0 ? "Koşan iş yok" : "\(g.kosan) iş koşuyor"
        let bekleyen: String? = g.bekleyen > 0 ? "\(g.bekleyen) iş bekliyor" : nil
        let yer = "\(Bicim.ekran(mb: g.bosMB)) yer var"
        func olgu(_ p: String?...) -> String { p.compactMap { $0 }.joined(separator: " · ") }

        if !g.etkin {
            let dis = g.disarida > 0 ? "\(g.disarida) ağır iş sıraya girmeden koşuyor" : "Şu an sıraya girmeden koşan ağır iş yok"
            return DurumCumlesi(.kapali, "Kuyruk kapalı, işler sıraya girmeden koşuyor", dis)
        }
        if g.basincKritik || g.sikisiyor {
            let ne: String
            if g.basincKritik {
                ne = "bellek basıncı kritik"
            } else if g.otomatikDuraklatilan > 0 {
                ne = "sakinleşince duraklatılan iş devam eder"
            } else if let k = g.sakinKalan {
                ne = "\(k) sn sakin kalırsa işler başlar"
            } else {
                ne = "bellek sakinleşince işler başlar"
            }
            let baslik = g.otomatikDuraklatilan == 0 ? "Bellek sıkıştı, yeni iş başlamıyor"
                : g.otomatikDuraklatilan == 1 ? "Bellek sıkıştı, bir iş duraklatıldı" : "Bellek sıkıştı, \(g.otomatikDuraklatilan) iş duraklatıldı"
            return DurumCumlesi(.kotu, baslik, olgu(kosan, bekleyen, ne))
        }
        if g.onayBekleyen > 0 {
            let baslik = g.onayBekleyen == 1 ? "Bir iş onayını bekliyor" : "\(g.onayBekleyen) iş onayını bekliyor"
            var istek: String?
            if let m = g.onayIstekMB {
                istek = "\(g.onayAd ?? "İş") \(Bicim.ekran(mb: m)) istiyor"
                if let o = g.onayOdaMB { istek! += ", bu Mac'te \(Bicim.ekran(mb: o)) yer var" }
            }
            return DurumCumlesi(.uyari, baslik, olgu(istek, kosan))
        }
        if g.duraklatilan > 0 {
            let baslik = g.duraklatilan == 1 ? "Bir iş duraklatıldı" : "\(g.duraklatilan) iş duraklatıldı"
            let ne = g.otomatikDuraklatilan > 0 ? "bellek sakinleşti, birazdan devam eder" : "devam ettirilene kadar bekler"
            return DurumCumlesi(.uyari, baslik, olgu(kosan, ne))
        }
        if g.zorlaniyor {
            let ne = g.sakinKalan.map { "\($0) sn sakin kalırsa işler yine birlikte başlar" }
                ?? "en çok \(Bicim.ekran(mb: g.zorlanmaSinirMB)) isteyen iş başlar"
            return DurumCumlesi(.uyari, "Bellek zorlanıyor, işler tek tek başlıyor", olgu(kosan, bekleyen, ne))
        }
        if g.islemciYuzde >= Double(g.islemciSinir) {
            let baslik = g.bekleyen > 0 ? "İşlemci dolu, yeni iş bekliyor" : "İşlemci dolu, yeni iş bekler"
            return DurumCumlesi(.uyari, baslik, olgu("İşlemci %\(Int(g.islemciYuzde.rounded())), sınır %\(g.islemciSinir)",
                                                     kosan, bekleyen))
        }
        if g.bellekBekleyen > 0 {
            let kac = g.bellekBekleyen == 1 ? "Bir iş" : "\(g.bellekBekleyen) iş"
            let istek = g.bellekIstekMB.map { "bekleyen iş \(Bicim.ekran(mb: $0)) istiyor" }
            // Mac zorlanmıyor (o durum yukarıda yakalandı): iş yalnız sırasını bekliyor, uyarı rengi verilmez.
            return DurumCumlesi(.iyi, "\(kac) yer açılmasını bekliyor", olgu(kosan, yer, istek))
        }
        if g.sogumada > 0 {
            let kac = g.sogumada == 1 ? "Bellekten duran bir iş" : "Bellekten duran \(g.sogumada) iş"
            let kalan = g.sogumaKalan.map { "\(Bicim.kisaSure($0)) sonra yeniden denenecek" }
            return DurumCumlesi(.uyari, "\(kac) bekletiliyor", olgu(kalan, kosan, yer))
        }
        if g.bekleyen > 0 { return DurumCumlesi(.iyi, "İşler sırayla koşuyor", olgu(kosan, bekleyen, yer)) }
        return DurumCumlesi(.iyi, "Mac rahat, işler hemen başlıyor", olgu(kosan, yer))
    }
}

/// Bekleyen işin ekrandaki kısa nedeni. `Bilet.bekleNeden` ajan için yazılmış uzun cümledir; ekran bunu kullanır.
public struct BeklemeGirdisi: Sendable {
    public var tur: BeklemeTuru?
    public var istekMB = 0
    public var bosMB = 0
    public var butceMB = 0
    public var sinif = "agir"
    public var sinir = 1
    public var toplam = 3
    /// Aynı sınıfta koşan ilk işin projesi (sınıf doluysa "mobil'deki bitince başlar").
    public var sinifKosanProje: String?
    /// Önündeki işin adı (büyük iş önde).
    public var ondeki: String?
    public var sogumaKalan: Double?
    public var sogumaSayisi = 2
    public var islemciYuzde = 0.0
    /// Kuyruk boşken kalacak çalışma odası (onay bekleyen iş için).
    public var odaMB = 0
    public var sakinKalan: Int?
    public var zorlanmaSinirMB = 2048
    public init() {}
}

public enum BeklemeCumlesi {
    /// İşler satırının ikinci satırı: "Bellek bekliyor: 6,2 GB gerekiyor, 3,2 GB yer var".
    public static func kisa(_ g: BeklemeGirdisi) -> String {
        let istek = Bicim.ekran(mb: g.istekMB)
        switch g.tur {
        case .none: return "Sırası geldi, başlıyor"
        case .bellek: return "Bellek bekliyor: \(istek) gerekiyor, \(Bicim.ekran(mb: g.bosMB)) yer var"
        case .buyukIs:
            return "Bellek bekliyor: \(istek) gerekiyor, kuyrukta başka iş kalmayınca tek başına başlar"
        case .sinifDolu:
            let bitince = g.sinifKosanProje.map { "\(Ek.bulunma($0)) bitince başlar" } ?? "biri bitince başlar"
            if g.sinir <= 1 { return "\(cogul(g.sinif)) tek tek koşar, \(bitince)" }
            return "Aynı anda \(g.sinir) \(tekil(g.sinif)) koşar, biri bitince başlar"
        case .toplamDolu: return "Aynı anda en çok \(g.toplam) iş koşar, biri bitince başlar"
        case .buyukIsOnde: return "Öndeki büyük işe" + (g.ondeki.map { " (\($0))" } ?? "") + " yer açılıyor"
        case .onundeki: return "Önündeki iş başlayınca sırası gelir"
        case .aralik: return "Az önce bir iş başladı, birkaç saniye içinde başlar"
        case .basinc: return "Bellek basıncı kritik, bellek rahatlayınca başlar"
        case .sikisma:
            if let k = g.sakinKalan { return "Bellek sıkıştı, \(k) sn sakin kalırsa başlar" }
            return "Bellek sıkıştı, bellek sakinleşince başlar"
        case .zorlaniyor: return "Bellek zorlanıyor, işler tek tek başlıyor; koşan iş bitince başlar"
        case .zorlanmaBuyuk:
            return "Bellek zorlanıyor, \(istek) gerekiyor; şimdilik en çok \(Bicim.ekran(mb: g.zorlanmaSinirMB)) isteyen iş başlıyor"
        case .olculuyor: return "Bellek ölçülüyor, birazdan başlar"
        case .islemci: return "İşlemci dolu (%\(Int(g.islemciYuzde.rounded()))), boşalınca başlar"
        case .cekirdek: return "Mac'in çekirdekleri dolu, yer açılınca başlar"
        case .kasma: return "Mac kasıyor, işler sıra bekliyor; rahatlayınca başlar"
        case .ayniIs: return "Aynı iş zaten koşuyor, o bitince başlar"
        case .onay: return "Onay bekliyor: \(istek) istiyor, bu Mac'te \(Bicim.ekran(mb: g.odaMB)) yer var"
        case .soguma:
            let kalan = g.sogumaKalan.map { "\(Bicim.kisaSure($0)) sonra yeniden denenecek" } ?? "biraz sonra yeniden denenecek"
            return "\(sayiYazi(g.sogumaSayisi)) kez bellekten durdu, \(kalan)"
        }
    }

    /// Ayrıntı panelindeki "Durum" değeri.
    public static func baslik(_ tur: BeklemeTuru?) -> String {
        switch tur {
        case .none: return "Başlıyor"
        case .bellek, .buyukIs: return "Bellek bekliyor"
        case .sinifDolu, .toplamDolu, .onundeki, .buyukIsOnde, .aralik: return "Sırada"
        case .basinc, .sikisma: return "Bellek sakinleşsin diye bekliyor"
        case .zorlaniyor, .zorlanmaBuyuk: return "Bellek zorlanıyor, sırada"
        case .olculuyor: return "Ölçülüyor"
        case .islemci, .cekirdek, .kasma: return "İşlemci bekliyor"
        case .ayniIs: return "Aynı işin bitmesini bekliyor"
        case .soguma: return "Bekletiliyor"
        case .onay: return "Onay bekliyor"
        }
    }

    static func cogul(_ sinif: String) -> String {
        switch sinif {
        case "tarayici": return "Tarayıcı testleri"
        case "vm": return "Sanal makineler"
        default: return "Test ve derlemeler"
        }
    }

    static func tekil(_ sinif: String) -> String {
        switch sinif {
        case "tarayici": return "tarayıcı testi"
        case "vm": return "sanal makine"
        default: return "test ve derleme"
        }
    }

    static func sayiYazi(_ n: Int) -> String {
        let adlar = [1: "Bir", 2: "İki", 3: "Üç", 4: "Dört", 5: "Beş", 6: "Altı", 7: "Yedi", 8: "Sekiz", 9: "Dokuz", 10: "On"]
        return adlar[n] ?? "\(n)"
    }
}

/// Türkçe ek: kesme işaretli bulunma eki + "ki" ("mobil'deki", "sira'daki", "app'teki").
public enum Ek {
    public static func bulunma(_ ad: String) -> String {
        let kucuk = ad.lowercased(with: Locale(identifier: "tr_TR"))
        let rakamlar: [Character: (unlu: Character, son: Character)] = [
            "0": ("ı", "r"), "1": ("i", "r"), "2": ("i", "i"), "3": ("ü", "ç"), "4": ("ö", "t"),
            "5": ("e", "ş"), "6": ("ı", "ı"), "7": ("i", "i"), "8": ("i", "z"), "9": ("u", "z"),
        ]
        let kalin: Set<Character> = ["a", "ı", "o", "u"]
        let unluler: Set<Character> = ["a", "ı", "o", "u", "e", "i", "ö", "ü"]
        let sert: Set<Character> = ["p", "ç", "t", "k", "f", "h", "s", "ş"]
        var son: Character = "a"
        var unlu: Character = "a"
        if let r = kucuk.last.flatMap({ rakamlar[$0] }) {
            son = r.son
            unlu = r.unlu
        } else {
            son = kucuk.last ?? "a"
            unlu = kucuk.last(where: { unluler.contains($0) }) ?? "e"
        }
        let d = sert.contains(son) ? "t" : "d"
        return "\(ad)'\(d)\(kalin.contains(unlu) ? "aki" : "eki")"
    }
}

/// Bekleyen işe yer açacak koşan iş ve o bitince kalacak yer.
public struct YerAcma: Equatable, Sendable {
    public var bilet: Bilet
    public var sonraBosMB: Int

    /// İlk bitecek koşan iş: kalan süresi bilinenlerin en kısası; hiçbirinin bilinmiyorsa ve tek iş koşuyorsa o.
    /// O iş bitince bütçe = en küçüğü(tavan, çalışma odası + işin canlı ayak izi), rezerv işin rezervi kadar azalır.
    /// Hesaplanamıyorsa nil.
    public static func hesapla(kosanlar: [Bilet], bellek: BellekDurumu, ayar: Ayarlar,
                               kalanSure: (Bilet) -> Double?) -> YerAcma? {
        let bilinen = kosanlar.compactMap { k in kalanSure(k).map { (k, $0) } }
        let secilen: Bilet?
        if let enKisa = bilinen.min(by: { $0.1 < $1.1 }) {
            secilen = enKisa.0
        } else {
            secilen = kosanlar.count == 1 ? kosanlar[0] : nil
        }
        guard let k = secilen else { return nil }
        // Bütçe zaten koşanların ayak izini içerir; k bitince ayak izi odaya döner, toplam değişmez.
        let butce = bellek.butceMB
        let rezerv = max(0, bellek.rezervMB - k.rezervMB(ayar))
        return YerAcma(bilet: k, sonraBosMB: max(0, butce - rezerv))
    }
}
