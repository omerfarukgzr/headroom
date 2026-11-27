import XCTest
@testable import HeadroomCore

/// İki kademeli kapının kabul kararı, kendiliğinden duraklatma ve ayar geçişi.
final class KademeTests: XCTestCase {
    func durum(_ k: BaskiSeviyesi, anlik: BaskiSeviyesi? = nil, guncelleme: Double = 1000, baslangic: Double = 900)
        -> SikismaDurumu {
        var s = SikismaDurumu()
        s.kademe = k
        s.anlik = anlik ?? k
        s.guncelleme = guncelleme
        s.hizlar = VmHizlari(swapin: k == .sakin ? 300 : 3000, swapout: k == .sikisti ? 5000 : 0,
                             decomp: k == .sikisti ? 120_000 : 60_000, pencere: 10)
        if k == .sikisti { s.baslangic = baslangic }
        if k >= .zorlaniyor { s.zorlanmaBaslangic = baslangic }
        return s
    }

    func olcum(_ k: BaskiSeviyesi, oda: Int = 8000) -> KabulOlcumu {
        KabulOlcumu(odaMB: oda, ramMB: 16384, islemciKullanici: 20, sikisma: durum(k), basinc: 2)
    }

    func bilet(_ id: String, _ sinif: String = "agir", sira: Double = 0, kosuyor: Bool = false, tahmin: Int? = nil) -> Bilet {
        var b = Bilet(id: id, sinif: sinif, komut: "go test ./\(id)", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 1000 + sira)
        b.durum = kosuyor ? .kosuyor : .bekliyor
        b.tahminMB = tahmin
        b.no = Int(sira) + 1
        if kosuyor { b.baslama = 1000 + sira }
        return b
    }

    func ayrinti(_ id: String, kosan: [Bilet] = [], bekleyen: [Bilet], _ k: BaskiSeviyesi) -> KararAyrinti {
        Kuyruk.kararAyrintili(id: id, kosanlar: kosan, bekleyenler: bekleyen, ayarlar: Ayarlar(), olcum: olcum(k),
                              simdi: 1100, sonBaslatma: 0)
    }

    // MARK: Kabul

    /// Kabul (a): zorlanırken küçük iş başlar, ikinci iş birincisi bitene kadar bekler, 4 GB'lık iş bekler.
    func testZorlanirkenIslerTekTekVeKucuklerBaslar() {
        let kucuk = bilet("kucuk", tahmin: 1500)
        XCTAssertEqual(ayrinti("kucuk", bekleyen: [kucuk], .zorlaniyor).karar, .basla(acKalma: false))
        // Geçmişi olmayan iş (sınıf varsayılanı 2 048 MB) de geçer: ilk koşu öğrenilebilsin.
        XCTAssertEqual(ayrinti("yeni", bekleyen: [bilet("yeni")], .zorlaniyor).karar, .basla(acKalma: false))

        let kosan = [bilet("k1", sira: -50, kosuyor: true, tahmin: 1500)]
        let ikinci = ayrinti("iki", kosan: kosan, bekleyen: [bilet("iki", tahmin: 500)], .zorlaniyor)
        XCTAssertEqual(ikinci.tur, .zorlaniyor)
        guard case .bekle(let neden, _) = ikinci.karar else { return XCTFail() }
        XCTAssertTrue(neden.hasPrefix("bellek zorlanıyor (swapin 3 000/sn, decompress 60 000/sn), işler tek tek başlıyor; "
            + "önünde 1 iş koşuyor"), neden)
        // Sakinken aynı iş hemen başlar.
        XCTAssertEqual(ayrinti("iki", kosan: kosan, bekleyen: [bilet("iki", tahmin: 500)], .sakin).karar, .basla(acKalma: false))

        let buyuk = ayrinti("buyuk", bekleyen: [bilet("buyuk", tahmin: 4096)], .zorlaniyor)
        XCTAssertEqual(buyuk.tur, .zorlanmaBuyuk)
        guard case .bekle(let n2, _) = buyuk.karar else { return XCTFail() }
        XCTAssertTrue(n2.contains("yalnız en çok 2,0 GB isteyen işler başlıyor; bu iş 4,0 GB istiyor"), n2)
        XCTAssertEqual(ayrinti("buyuk", bekleyen: [bilet("buyuk", tahmin: 4096)], .sakin).karar, .basla(acKalma: false))
    }

    /// Zorlanmada büyük iş arkasındaki küçük işin önünü kesmez; çok büyük iş kuralı aynen geçerli.
    func testZorlanmadaBuyukIsOnunuKesmez() {
        let siradakiler = [bilet("buyuk", sira: 0, tahmin: 4096), bilet("kucuk", sira: 10, tahmin: 800)]
        XCTAssertEqual(ayrinti("kucuk", bekleyen: siradakiler, .zorlaniyor).karar, .basla(acKalma: false))
        XCTAssertEqual(ayrinti("kucuk", bekleyen: siradakiler, .sakin).tur, .onundeki)
        // Odayı belirgin aşan iş zorlanmada da önce onay bekler.
        let o = KabulOlcumu(odaMB: 3000, ramMB: 16384, islemciKullanici: 20, sikisma: durum(.zorlaniyor), basinc: 2)
        let k = Kuyruk.kararAyrintili(id: "dev", kosanlar: [], bekleyenler: [bilet("dev", tahmin: 30000)], ayarlar: Ayarlar(),
                                      olcum: o, simdi: 1100, sonBaslatma: 0)
        XCTAssertEqual(k.tur, .onay)
    }

    /// Kabul (b): sıkıştı kademesinde hiçbir iş başlamaz; kritik basınç da sıkıştı sayılır.
    func testSikistiKademesindeHicbirIsBaslamaz() {
        for t in [100, 2048, 4096] {
            XCTAssertEqual(ayrinti("a", bekleyen: [bilet("a", tahmin: t)], .sikisti).tur, .sikisma, "\(t) MB")
        }
        XCTAssertEqual(SikismaDurumu().baski(basinc: 4), .sikisti)
        XCTAssertEqual(durum(.zorlaniyor).baski(basinc: 2), .zorlaniyor)
    }

    // MARK: Kendiliğinden duraklatma

    func kosan(_ id: String, _ sinif: String = "agir", baslama: Double) -> Bilet {
        var b = bilet(id, sinif, kosuyor: true)
        b.baslama = baslama
        b.arkaPlan = true
        b.gozcuSurum = Duraklatma.gozcuSurumu
        b.gozcuPid = 4242
        return b
    }

    func duraklat(_ k: [Bilet], _ s: SikismaDurumu, otomatik: Bool = true, simdi: Double = 1000) -> [DuraklatmaEylemi] {
        var a = Ayarlar()
        a.otomatikDuraklat = otomatik
        return Duraklatma.karar(DuraklatmaGirdisi(kosanlar: k, sikisma: s, basinc: 2, ayar: a, simdi: simdi))
    }

    /// Kabul (d): hafifte hiç duraklatma olmaz, ağırda (taze ölçümle) olur.
    func testDuraklatmaYalnizTazeAgirda() {
        let isler = [kosan("eski", baslama: 100), kosan("genc", baslama: 500)]
        XCTAssertEqual(duraklat(isler, durum(.zorlaniyor)), [])
        XCTAssertEqual(duraklat(isler, durum(.sikisti)), [.duraklat(id: "genc", neden: .sikisma)])
        // Kademe yapışkan ağır ama o anki ölçüm hafif: duraklatılmaz.
        XCTAssertEqual(duraklat(isler, durum(.sikisti, anlik: .zorlaniyor)), [])
        // Ölçüm bayat (gözcü ölçemedi): duraklatılmaz.
        XCTAssertEqual(duraklat(isler, durum(.sikisti, guncelleme: 990)), [])
        // Kodda varsayılan kapalı.
        XCTAssertFalse(Ayarlar().otomatikDuraklat)
        XCTAssertEqual(duraklat(isler, durum(.sikisti), otomatik: false), [])
    }

    /// Kabul (d): tarayıcı ve sanal makine işleri duraklatılmaz (liste ayarlanabilir).
    func testTarayiciVeVmDuraklatilmaz() {
        let isler = [kosan("eski", baslama: 100), kosan("motor", "tarayici", baslama: 500), kosan("vm", "vm", baslama: 600)]
        XCTAssertEqual(duraklat(isler, durum(.sikisti)), [.duraklat(id: "eski", neden: .sikisma)])
        XCTAssertEqual(duraklat(Array(isler.dropFirst()), durum(.sikisti)), [])
    }

    /// Kabul (d): duraklatılan iş kuyrukta tek kalırsa hemen devam eder; sıkışma sürse de, devam aralığı dolmasa da.
    func testTekKalanIsHemenDevamEder() {
        var genc = kosan("genc", baslama: 500)
        genc.duraklatma = DuraklatmaKaydi(baslangic: 990, neden: .sikisma, surecler: [DurdurulanSurec(pid: 1, baslangic: 1)])
        XCTAssertEqual(duraklat([genc], durum(.sikisti)), [.devam(id: "genc", neden: .tekKaldi)])
        // Yanında koşan iş varken sıkışmada durur.
        XCTAssertEqual(duraklat([kosan("eski", baslama: 100), genc], durum(.sikisti)), [])
        // Elle duraklatılmış iş tek kalsa da kendiliğinden devam etmez.
        var elle = genc
        elle.duraklatma?.neden = .elle
        XCTAssertEqual(duraklat([elle], durum(.sikisti)), [])
        // Hafif kademede kendiliğinden duraklatılan iş sakinleşmiş sayılır.
        XCTAssertEqual(duraklat([kosan("eski", baslama: 100), genc], durum(.zorlaniyor)), [.devam(id: "genc", neden: .sakinlesti)])
    }

    // MARK: Ayar geçişi

    /// Kabul (e): eski (sürümsüz) ayar dosyası sorunsuz okunur; eski varsayılanlar yenisine taşınır, elle verilen kalır.
    func testEskiAyarDosyasiGecisi() throws {
        // Canlı dosyanın biçimi (elle ayarlanmış decompKapat 80 000, decompAc 60 000, otomatikDuraklat kapalı).
        let canli = #"{"decompAc": 60000, "decompKapat": 80000, "otomatikDuraklat": false, "sakinSure": 30, "swapinAc": 1250, "swapinKapat": 2500, "toplam": 3, "fanKipi": "oto"}"#
        let a = try JSONDecoder().decode(Ayarlar.self, from: Data(canli.utf8))
        XCTAssertEqual(a.surum, 2)
        XCTAssertEqual(a.swapinKapat, 2500)
        XCTAssertEqual(a.decompKapat, 80_000)
        XCTAssertEqual(a.sakinSure, 15, "eski varsayılan 30 yeni varsayılana taşındı")
        XCTAssertEqual([a.agirSwapin, a.agirSwapout, a.agirDecomp], [4000, 2000, 100_000])
        XCTAssertEqual(a.zorlanmaEnBuyukMB, 2048)
        XCTAssertEqual(a.duraklatmaMuaf, ["tarayici", "vm"])
        XCTAssertFalse(a.otomatikDuraklat)
        // Eski uygulamanın yazdığı varsayılanlar.
        let eski = #"{"decompKapat": 150000, "otomatikDuraklat": true, "sakinSure": 45}"#
        let b = try JSONDecoder().decode(Ayarlar.self, from: Data(eski.utf8))
        XCTAssertEqual(b.decompKapat, 80_000)
        XCTAssertTrue(b.otomatikDuraklat, "açıkça yazılmış seçim kalır")
        XCTAssertFalse(try JSONDecoder().decode(Ayarlar.self, from: Data("{}".utf8)).otomatikDuraklat, "eksikse kapalı")
        XCTAssertEqual(b.sakinSure, 45, "elle verilen değer kalır")
        // Sürüm 2 dosyasında değerler olduğu gibi kalır; kaydedip açınca aynı.
        var c = Ayarlar()
        c.otomatikDuraklat = true
        c.sakinSure = 30
        c.decompKapat = 150_000
        let geri = try JSONDecoder().decode(Ayarlar.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(geri, c)
    }
}
