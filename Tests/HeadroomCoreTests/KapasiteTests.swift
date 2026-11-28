import XCTest
@testable import HeadroomCore

/// Ölçerek karar planı, Faz 3: çekirdek kapasitesine göre karar (S3, S5, S6).
final class KapasiteTests: XCTestCase {
    let simdi = 1000.0

    func olcum() -> KabulOlcumu {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari(swapin: 100, decomp: 20_000, pencere: 10)
        return KabulOlcumu(odaMB: 12000, ramMB: 16384, islemciKullanici: 20, sikisma: s, basinc: 2)
    }

    /// 4P + 4E Mac: kapasite 4 + 2 − 0,5 = 5,5.
    func cekirdek(dolu: Double, yuk: Double = 4, dis: DisYuk? = nil) -> CekirdekOlcumu {
        CekirdekOlcumu(hizli: 4, tasarruflu: 4, dolu: dolu, yuk1: yuk, disEnBuyuk: dis)
    }

    func bilet(_ id: String, _ sinif: String = "agir", cekirdek: Double? = nil, sure: Int? = nil, kosuyor: Bool = false,
               olculen: Double? = nil, sira: Double = 0, olusturma: Double? = nil) -> Bilet {
        var b = Bilet(id: id, sinif: sinif, komut: "komut \(id)", cwd: "/p/\(id)", oturum: "o", oturumKimlik: "k",
                      simdi: olusturma ?? simdi + sira)
        b.tahminMB = 500
        b.no = Int(sira) + 1
        b.cekirdekTahmini = cekirdek
        b.sureTahmini = sure
        if kosuyor {
            b.durum = .kosuyor
            b.baslama = simdi - 120
            b.cekirdek = olculen
            b.islemciSn = 100
        } else {
            b.durum = .bekliyor
        }
        return b
    }

    func karar(_ id: String, kosan: [Bilet] = [], bekleyen: [Bilet], c: CekirdekOlcumu?, ayar: Ayarlar = Ayarlar(),
               an: Double? = nil) -> KararAyrinti {
        Kuyruk.kararAyrintili(id: id, kosanlar: kosan, bekleyenler: bekleyen, ayarlar: ayar, olcum: olcum(),
                              simdi: an ?? simdi, sonBaslatma: 0, cekirdek: c)
    }

    func neden(_ k: KararAyrinti) -> String {
        if case .bekle(let n, _) = k.karar { return n }
        return ""
    }

    func testIyelikEki() {
        XCTAssertEqual(Bicim.iyelik("7,5"), "'i")
        XCTAssertEqual(Bicim.iyelik("7,6"), "'sı")
        XCTAssertEqual(Bicim.iyelik("2,0"), "'ı")
        XCTAssertEqual(Bicim.iyelik("3,3"), "'ü")
        XCTAssertEqual(Bicim.iyelik("1,9"), "'u")
    }

    func testKapasiteVeDefter() {
        let c = cekirdek(dolu: 3.0)
        XCTAssertEqual(KapasiteKurali.kapasite(c), 5.5)
        let k = bilet("k", cekirdek: 1.5, kosuyor: true, olculen: 2.0)
        let d = CekirdekDefteri.hesapla(kosanlar: [k], olcum: c, simdi: simdi)
        // Kuyruk dışı = 3 − 2 = 1; rezerv max(1,5; 2) = 2; boş 5,5 − 1 − 2 = 2,5.
        XCTAssertEqual(d.disYuk, 1.0, accuracy: 1e-9)
        XCTAssertEqual(d.rezerv, 2.0, accuracy: 1e-9)
        XCTAssertEqual(d.bos, 2.5, accuracy: 1e-9)
        XCTAssertEqual(d.olculenBos, 2.5, accuracy: 1e-9)
        XCTAssertNil(d.kasma)
    }

    /// Eski kural: iki ağır iş koşarken üçüncüsü "sınır dolu" bekler. Yeni kural: Mac'te yer varsa başlar.
    func testEskiSinirdaBekleyenYeniKuraldaBaslar() {
        let a = bilet("a", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        let b = bilet("b", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        let yeni = bilet("y", cekirdek: 1.5, sure: 120)
        XCTAssertEqual(karar("y", kosan: [a, b], bekleyen: [yeni], c: nil).tur, .sinifDolu)
        let k = karar("y", kosan: [a, b], bekleyen: [yeni], c: cekirdek(dolu: 3.0))
        XCTAssertEqual(k.karar, .basla(acKalma: false))
        XCTAssertFalse(k.deneme)
    }

    /// S3: 2 dk'lık vitest koşarken 3 sn'lik archtest gelir; defter (tahminler) dolu ama Mac'te ölçülen boş çekirdek var:
    /// deneme yerinde başlar.
    func testS3KisaIsDenemeYerindeBaslar() {
        let vitest = bilet("v", cekirdek: 4.0, kosuyor: true, olculen: 2.5)
        let arch = bilet("a", cekirdek: 1.0, sure: 3)
        // dolu 3,5: kuyruk dışı 1, rezerv 4 → defterde 0,5 boş; ölçülen boş 2.
        let k = karar("a", kosan: [vitest], bekleyen: [arch], c: cekirdek(dolu: 3.5))
        XCTAssertEqual(k.karar, .basla(acKalma: false))
        XCTAssertTrue(k.deneme)
        // Geçmişi uzun iş deneme yerine giremez: Mac dolu bekler.
        let uzun = bilet("u", cekirdek: 1.0, sure: 200)
        let u = karar("u", kosan: [vitest], bekleyen: [uzun], c: cekirdek(dolu: 3.5))
        XCTAssertEqual(u.tur, .cekirdek)
        // Geçmişi bilinmeyen iş adaydır.
        let bilinmeyen = bilet("b")
        XCTAssertTrue(karar("b", kosan: [vitest], bekleyen: [bilinmeyen], c: cekirdek(dolu: 3.5)).deneme)
    }

    /// S3 uç durum: tek deneme yeri var; deneme yerindeki iş 30 sn'yi geçince normal iş sayılır, yer yeniden açılır.
    func testS3DenemeYeriTektirVeOtuzSaniyedeNormaleDoner() {
        let vitest = bilet("v", cekirdek: 4.0, kosuyor: true, olculen: 2.5)
        var deneyen = bilet("d", cekirdek: 0.5, sure: 5, kosuyor: true, olculen: 0.5)
        deneyen.deneme = true
        deneyen.baslama = simdi - 10
        let ikinci = bilet("i", cekirdek: 0.5, sure: 5)
        let k = karar("i", kosan: [vitest, deneyen], bekleyen: [ikinci], c: cekirdek(dolu: 4.0))
        XCTAssertEqual(k.tur, .cekirdek)
        XCTAssertFalse(k.deneme)
        // 30 sn geçti: deneyen normal iş (rezervi deftere girer), deneme yeri boşaldı.
        deneyen.baslama = simdi - 31
        XCTAssertFalse(KapasiteKurali.denemede(deneyen, simdi: simdi))
        XCTAssertTrue(karar("i", kosan: [vitest, deneyen], bekleyen: [ikinci], c: cekirdek(dolu: 4.0)).deneme)
    }

    /// S3 uç durum: Mac gerçekten dolu. Kısa iş de bekler, neden "Mac dolu" (sınır değil).
    func testS3MacGercektenDoluysaKisaIsDeBekler() {
        let vitest = bilet("v", cekirdek: 4.0, kosuyor: true, olculen: 4.0)
        let arch = bilet("a", cekirdek: 1.0, sure: 3)
        let k = karar("a", kosan: [vitest], bekleyen: [arch], c: cekirdek(dolu: 7.5))
        XCTAssertEqual(k.tur, .cekirdek)
        XCTAssertTrue(neden(k).hasPrefix("Mac dolu: 8 çekirdeğin 7,5'i dolu"), neden(k))
        XCTAssertFalse(neden(k).contains("sınır"), neden(k))
    }

    /// S5: kuyruk dışı yük (simülatör) Mac'i dolduruyor; kuyrukta iş yokken de yeni iş bekler, neden en büyük yükü söyler.
    func testS5KuyrukDisiYukDoluykenBekler() {
        let is1 = bilet("x", cekirdek: 2.0, sure: 90)
        let c = cekirdek(dolu: 7.5, dis: DisYuk(ad: "Simulator", cekirdek: 4.1))
        let k = karar("x", bekleyen: [is1], c: c)
        XCTAssertEqual(k.tur, .cekirdek)
        let n = neden(k)
        XCTAssertTrue(n.hasPrefix("Mac dolu: 8 çekirdeğin 7,5'i dolu"), n)
        XCTAssertTrue(n.contains("kuyruk dışı en büyük yük Simulator (4,1 çekirdek)"), n)
        XCTAssertEqual(k.defter?.disYuk ?? 0, 7.5, accuracy: 1e-9)
        // Aynı durumda eski kural (işlemci kullanıcı payı %20) başlatırdı.
        XCTAssertEqual(karar("x", bekleyen: [is1], c: nil).karar, .basla(acKalma: false))
    }

    /// S5 uç durum: kuyruk dışı yük hiç bitmiyor. Kuyruktan iş koşmuyorken 5 dk bekleyen iş yine başlar (aç kalma).
    func testS5AcKalmaKorumasi() {
        let is1 = bilet("x", cekirdek: 2.0, sure: 90, olusturma: simdi - 301)
        let c = cekirdek(dolu: 7.5, dis: DisYuk(ad: "Simulator", cekirdek: 4.1))
        XCTAssertEqual(karar("x", bekleyen: [is1], c: c).karar, .basla(acKalma: true))
        // Kuyrukta iş koşuyorsa aç kalma devreye girmez.
        let kosan = bilet("k", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        XCTAssertEqual(karar("x", kosan: [kosan], bekleyen: [is1], c: c).tur, .cekirdek)
    }

    /// Kasma: koşan iş koştuğu kadar çekirdek sırası bekliyorsa ya da yük ortalaması 1,5 × çekirdek ise yeni iş bekler.
    func testKasmaVarkenBekler() {
        var k1 = bilet("k", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        k1.beklemeOrani = 1.4
        let yeni = bilet("y", cekirdek: 1.0, sure: 3)
        let k = karar("y", kosan: [k1], bekleyen: [yeni], c: cekirdek(dolu: 2.0))
        XCTAssertEqual(k.tur, .kasma)
        XCTAssertTrue(neden(k).contains("%140"), neden(k))
        // Az işlemci harcamış işin oranı sayılmaz (gürültü).
        k1.islemciSn = 1
        XCTAssertEqual(karar("y", kosan: [k1], bekleyen: [yeni], c: cekirdek(dolu: 2.0)).karar, .basla(acKalma: false))
        let y = karar("y", bekleyen: [yeni], c: cekirdek(dolu: 2.0, yuk: 12.5))
        XCTAssertEqual(y.tur, .kasma)
        XCTAssertTrue(neden(y).contains("yük ortalaması 12,5"), neden(y))
    }

    /// Sabit sayı güvenlik tavanıdır: ağır iş 5. Tavan doluyken kısa iş deneme yerine girebilir, uzun iş bekler.
    func testGuvenlikTavani() {
        let kosan = (0..<5).map { bilet("k\($0)", cekirdek: 0.3, kosuyor: true, olculen: 0.3) }
        let uzun = bilet("u", cekirdek: 0.3, sure: 300)
        let k = karar("u", kosan: kosan, bekleyen: [uzun], c: cekirdek(dolu: 2.0))
        XCTAssertEqual(k.tur, .sinifDolu)
        XCTAssertTrue(neden(k).contains("güvenlik tavanı dolu (5)"), neden(k))
        let kisa = bilet("s", cekirdek: 0.3, sure: 4)
        XCTAssertTrue(karar("s", kosan: kosan, bekleyen: [kisa], c: cekirdek(dolu: 2.0)).deneme)
    }

    /// Tarayıcı işleri toplam sayıya girmez ama kendi havuzu (1) kalır.
    func testTarayiciToplamaGirmezHavuzuKalir() {
        var a = Ayarlar()
        a.kapasiteToplam = 2
        let agir = [bilet("a1", cekirdek: 0.5, kosuyor: true, olculen: 0.5), bilet("a2", cekirdek: 0.5, kosuyor: true, olculen: 0.5)]
        let tar = bilet("t", "tarayici", cekirdek: 1.0, sure: 60)
        XCTAssertEqual(karar("t", kosan: agir, bekleyen: [tar], c: cekirdek(dolu: 2.0), ayar: a).karar, .basla(acKalma: false))
        let uzun = bilet("u", cekirdek: 0.5, sure: 300)
        XCTAssertEqual(karar("u", kosan: agir, bekleyen: [uzun], c: cekirdek(dolu: 2.0), ayar: a).tur, .toplamDolu)
        // Koşan tarayıcı işi ağır işin toplamını doldurmaz; tarayıcı havuzu doluyken ikinci tarayıcı işi bekler.
        let kosanTar = bilet("kt", "tarayici", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        let tek = [agir[0], kosanTar]
        XCTAssertEqual(karar("u", kosan: tek, bekleyen: [uzun], c: cekirdek(dolu: 2.0), ayar: a).karar, .basla(acKalma: false))
        let tar2 = bilet("t2", "tarayici", cekirdek: 1.0, sure: 60)
        XCTAssertEqual(karar("t2", kosan: tek, bekleyen: [tar2], c: cekirdek(dolu: 2.0), ayar: a).tur, .sinifDolu)
    }

    /// Kuyrukta iş yokken büyük iş (geçmiş ortalaması kapasiteden büyük) Mac makulse tek başına başlar.
    func testBuyukIsTekBasinaBaslar() {
        let buyuk = bilet("b", cekirdek: 6.0, sure: 300)
        XCTAssertEqual(karar("b", bekleyen: [buyuk], c: cekirdek(dolu: 1.5)).karar, .basla(acKalma: false))
        // Kuyrukta başka iş koşarken defter yetmez.
        let kosan = bilet("k", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        XCTAssertEqual(karar("b", kosan: [kosan], bekleyen: [buyuk], c: cekirdek(dolu: 2.5)).tur, .cekirdek)
    }

    /// Bellek kuralları yeni kuralda da aynıdır: sığmayan iş deneme yerine giremez.
    func testBellekKurallariAyni() {
        let kosan = bilet("k", cekirdek: 1.0, kosuyor: true, olculen: 1.0)
        var b = bilet("b", cekirdek: 1.0, sure: 3)
        b.tahminMB = 13000
        let k = karar("b", kosan: [kosan], bekleyen: [b], c: cekirdek(dolu: 2.0))
        XCTAssertEqual(k.tur, .buyukIs)
    }

    /// Önündeki iş çekirdek bekliyorsa arkadaki küçük iş önünü kesmez.
    func testOndekiCekirdekBeklerkenKucukIsGecer() {
        let kosan = bilet("k", cekirdek: 2.0, kosuyor: true, olculen: 2.0)
        let buyuk = bilet("b", cekirdek: 4.0, sure: 300, sira: 0)
        let kucuk = bilet("s", cekirdek: 1.0, sure: 300, sira: 1)
        let c = cekirdek(dolu: 3.0)
        XCTAssertEqual(karar("b", kosan: [kosan], bekleyen: [buyuk, kucuk], c: c).tur, .cekirdek)
        XCTAssertEqual(karar("s", kosan: [kosan], bekleyen: [buyuk, kucuk], c: c).karar, .basla(acKalma: false))
    }

    func testPayliIsinIstegiPayiGecmez() {
        var b = bilet("b", cekirdek: 5.0, kosuyor: true, olculen: 1.0)
        b.pay = 2
        XCTAssertEqual(b.cekirdekIstegi, 2)
        XCTAssertEqual(b.cekirdekRezervi, 2)
    }

    func testGecmistenTahmin() {
        let k = [BellekKaydi(tepeMB: 100, sure: 12, zaman: 1, cekirdek: 1.2),
                 BellekKaydi(tepeMB: 100, sure: 40, zaman: 2, cekirdek: 2.345),
                 BellekKaydi(tepeMB: 100, sure: 900, zaman: 3, kacak: true, cekirdek: 7)]
        let t = KapasiteKurali.tahmin(k)
        XCTAssertEqual(t.cekirdek, 2.35)
        XCTAssertEqual(t.sure, 40)
        XCTAssertNil(KapasiteKurali.tahmin([]).cekirdek)
        XCTAssertNil(KapasiteKurali.tahmin([]).sure)
    }

    func testAyarKipiGeriUyumlu() throws {
        let eski = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"toplam": 3}"#.utf8))
        XCTAssertEqual(eski.kapasiteKurali, .golge)
        XCTAssertEqual(eski.tavan("agir"), 5)
        XCTAssertEqual(eski.tavan("tarayici"), 1)
        XCTAssertEqual(eski.kapasiteToplam, 6)
        for kip in ["kapali", "golge", "acik"] {
            let a = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"kapasiteKurali": "\#(kip)"}"#.utf8))
            XCTAssertEqual(a.kapasiteKurali.rawValue, kip)
        }
        let bilinmeyen = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"kapasiteKurali": "yarim", "toplam": 4}"#.utf8))
        XCTAssertEqual(bilinmeyen.kapasiteKurali, .golge)
        XCTAssertEqual(bilinmeyen.toplam, 4)
        // Yazıp okununca kip korunur.
        var a = Ayarlar()
        a.kapasiteKurali = .acik
        let geri = try JSONDecoder().decode(Ayarlar.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(geri.kapasiteKurali, .acik)
    }
}
