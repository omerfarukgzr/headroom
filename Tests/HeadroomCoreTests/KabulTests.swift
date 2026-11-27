import XCTest
@testable import HeadroomCore

/// Bellek bütçesiyle kabul, sıkışma kapısı, bütçeden büyük işin tek başına kuralı, aç kalmanın susması.
final class KabulTests: XCTestCase {
    func sikisma(_ var_: Bool) -> SikismaDurumu {
        var s = SikismaDurumu()
        s.sikisiyor = var_
        s.hizlar = var_ ? VmHizlari(swapin: 9000, decomp: 90_000, pencere: 10) : VmHizlari(swapin: 100, decomp: 20_000, pencere: 10)
        return s
    }

    func olcum(oda: Int = 6000, sikisiyor: Bool = false, islemci: Double = 30, basinc: Int = 2) -> KabulOlcumu {
        KabulOlcumu(odaMB: oda, ramMB: 16384, islemciKullanici: islemci, sikisma: sikisma(sikisiyor), basinc: basinc)
    }

    func bilet(_ id: String, _ sinif: String = "agir", sira: Double = 0, durum: BiletDurum = .bekliyor,
               tahmin: Int? = nil, canli: Int? = nil) -> Bilet {
        var b = Bilet(id: id, sinif: sinif, komut: "go test ./\(id)", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 1000 + sira)
        b.durum = durum
        b.tahminMB = tahmin
        b.canliMB = canli
        b.no = Int(sira) + 1
        return b
    }

    func ayrinti(_ id: String, kosan: [Bilet] = [], bekleyen: [Bilet], olcum o: KabulOlcumu? = nil,
                 ayar: Ayarlar = Ayarlar(), simdi: Double = 1100) -> KararAyrinti {
        Kuyruk.kararAyrintili(id: id, kosanlar: kosan, bekleyenler: bekleyen, ayarlar: ayar, olcum: o ?? olcum(),
                              simdi: simdi, sonBaslatma: 0)
    }

    func testButceHesabi() {
        var a = Ayarlar()
        a.bellekTavani = 8192
        XCTAssertEqual(BellekDurumu.hesapla(kosanlar: [], ayar: a, olcum: olcum(oda: 6000)).butceMB, 6000)
        XCTAssertEqual(BellekDurumu.hesapla(kosanlar: [], ayar: a, olcum: olcum(oda: 9000)).butceMB, 8192)
        // Tavan 0: tavan yok, bütçe canlı oda (20 Kas 2026'ya kadar RAM'in yarısıydı).
        XCTAssertEqual(BellekDurumu.hesapla(kosanlar: [], ayar: Ayarlar(), olcum: olcum(oda: 12000)).butceMB, 12000)
        // Rezerv: her iş için max(tahmin, canlı); tahmin yoksa sınıf varsayılanı.
        let kosan = [bilet("k1", durum: .kosuyor, tahmin: 1000, canli: 3000), bilet("k2", durum: .kosuyor, tahmin: 1500, canli: 200),
                     bilet("k3", "tarayici", durum: .kosuyor)]
        let bd = BellekDurumu.hesapla(kosanlar: kosan, ayar: Ayarlar(), olcum: olcum(oda: 7000))
        XCTAssertEqual(bd.rezervMB, 3000 + 1500 + 1536)
        // Canlı oda koşanların ayak izini zaten düşmüş: bütçeye geri eklenir, boş yer = oda − kalan büyüme.
        XCTAssertEqual(bd.butceMB, 7000 + 3200)
        XCTAssertEqual(bd.bosMB, 7000 - (0 + 1300 + 1536))
    }

    /// 19 Kas 2026 (A465): typecheck koşuyor (tahmin 14 989, canlı 12 000), Mac sakin, canlı oda 11 545. 1,4 GB'lık
    /// eslint eski hesapta (tavan 8 GB, ayak izi iki kez düşülüyordu) bekliyordu; artık başlar.
    func testSakinMacteKucukIsBuyugunYanindaBaslar() {
        // Typecheck tepesinde: ayak izi 12 000, ölçülmüş tepe 12 491 (tahmin 14 989 = 12 491 × 1,2), canlı oda 3 500.
        var tc = bilet("tc", durum: .kosuyor, tahmin: 14989, canli: 12000)
        tc.tahminKaynak = "gecmis"
        let k = ayrinti("e", kosan: [tc], bekleyen: [bilet("e", tahmin: 1408)], olcum: olcum(oda: 3500))
        XCTAssertEqual(k.karar, .basla(acKalma: false))
        XCTAssertEqual(k.bellek.bosMB, 3500 - 490)  // 14989 ÷ 1,2 = 12490
        // Typecheck yeni başlamışsa (ayak izi 1 000) daha 11,5 GB büyüyecek: eslint bekler.
        tc.canliMB = 1000
        let erken = ayrinti("e", kosan: [tc], bekleyen: [bilet("e", tahmin: 1408)], olcum: olcum(oda: 12000))
        XCTAssertEqual(erken.tur, .bellek)
    }

    func testSigarsaBaslar() {
        XCTAssertEqual(ayrinti("a", bekleyen: [bilet("a", tahmin: 2000)]).karar, .basla(acKalma: false))
    }

    /// Kabul senaryosu (a): sıkışma varken 8 GB'lık iş başlamaz; işlemci bir an düşse de, aç kalma süresi dolsa da.
    func testSikismadaBuyukIsBaslamazIslemciDusseDe() {
        let ben = [bilet("a", tahmin: 8192)]
        for islemci in [99.0, 40.0, 5.0] {
            let k = ayrinti("a", bekleyen: ben, olcum: olcum(oda: 12000, sikisiyor: true, islemci: islemci), simdi: 1000 + 3600)
            guard case .bekle(let neden, _) = k.karar else { return XCTFail("islemci \(islemci)") }
            XCTAssertEqual(k.tur, .sikisma)
            XCTAssertTrue(neden.contains("bellek sıkışması var"), neden)
        }
    }

    /// Kabul senaryosu (b): çalışma odası 4,7 GB iken 5,5 GB'lık iş (odayı az aşan; çok büyük değil), başka iş koşarken
    /// başlamaz; tek başına başlar. 7 GB'lık iş Faz 3'ten beri onay bekler (Faz3KararTests).
    func testOdaDarkenBuyukIsBaskaIsKosarkenBaslamaz() {
        let o = olcum(oda: 4813)
        let kosan = [bilet("k1", durum: .kosuyor, tahmin: 500)]
        let k = ayrinti("a", kosan: kosan, bekleyen: [bilet("a", tahmin: 5632)], olcum: o)
        guard case .bekle(let neden, _) = k.karar else { return XCTFail() }
        XCTAssertEqual(k.tur, .buyukIs)
        XCTAssertTrue(neden.hasPrefix("5,5 GB istiyor"), neden)
        XCTAssertTrue(neden.contains("bütçe 4,7 GB"), neden)
        XCTAssertTrue(neden.contains("şu an 1 iş koşuyor"), neden)
        // Kuyrukta başka iş yoksa ve sıkışma yoksa tek başına başlar.
        XCTAssertEqual(ayrinti("a", bekleyen: [bilet("a", tahmin: 5632)], olcum: o).karar, .basla(acKalma: false))
        // Ama sıkışma varken tek başına da başlamaz.
        guard case .bekle = ayrinti("a", bekleyen: [bilet("a", tahmin: 5632)], olcum: olcum(oda: 4813, sikisiyor: true)).karar
        else { return XCTFail() }
    }

    func testTahminiAsanIsRezerviniBuyutur() {
        let kosan = [bilet("k1", durum: .kosuyor, tahmin: 1000, canli: 3000)]
        // Bütçe 5000 + 3000; rezerv ayak izi 3000 (tahmin 1000 değil): 6000 > 5000 yer.
        let k = ayrinti("a", kosan: kosan, bekleyen: [bilet("a", tahmin: 6000)], olcum: olcum(oda: 5000))
        guard case .bekle(let neden, _) = k.karar else { return XCTFail() }
        XCTAssertEqual(k.tur, .bellek)
        XCTAssertTrue(neden.hasPrefix("5,9 GB istiyor, 4,9 GB yer var"), neden)
        // Aynı işin ayak izi tahmininin altındaysa tahmin tutulur: 1000 + 2500 ≤ 5000.
        let kucuk = [bilet("k1", durum: .kosuyor, tahmin: 1000, canli: 300)]
        XCTAssertEqual(ayrinti("a", kosan: kucuk, bekleyen: [bilet("a", tahmin: 2500)], olcum: olcum(oda: 5000)).karar,
                       .basla(acKalma: false))
    }

    func testAcKalmaSikismadaSusar() {
        let ben = [bilet("a", tahmin: 1000)]
        // İşlemci dolu, kuyruk boş, 10 dk beklemiş: sıkışma yoksa aç kalma koruması başlatır.
        XCTAssertEqual(ayrinti("a", bekleyen: ben, olcum: olcum(islemci: 99), simdi: 1700).karar, .basla(acKalma: true))
        // Sıkışma varken başlatmaz.
        let k = ayrinti("a", bekleyen: ben, olcum: olcum(sikisiyor: true, islemci: 99), simdi: 1700)
        XCTAssertEqual(k.tur, .sikisma)
        // Kritik basınçta da başlatmaz.
        XCTAssertEqual(ayrinti("a", bekleyen: ben, olcum: olcum(islemci: 99, basinc: 4), simdi: 1700).tur, .basinc)
    }

    func testIslemciKapisiKullaniciPayinaBakar() {
        var m = Makine()
        m.islemci = 98
        m.islemciKullanici = 40
        m.islemciSistem = 58
        m.sikisma = sikisma(false)
        XCTAssertTrue(m.kapi(Ayarlar()).acik)
        m.islemciKullanici = 92
        XCTAssertFalse(m.kapi(Ayarlar()).acik)
        guard case .bekle(let neden, _) = ayrinti("a", bekleyen: [bilet("a")], olcum: olcum(islemci: 92)).karar else { return XCTFail() }
        XCTAssertTrue(neden.contains("kullanıcı payı %92"), neden)
    }

    func testOlculmediyseBekler() {
        var o = olcum()
        o.sikisma = SikismaDurumu()
        XCTAssertEqual(ayrinti("a", bekleyen: [bilet("a")], olcum: o).tur, .olculuyor)
    }

    func testSigmayanOndekiIsAtlanirAmaUzunBekleyenOnuKeser() {
        let kosan = [bilet("k1", durum: .kosuyor, tahmin: 2000)]
        let o = olcum(oda: 4700)
        // Öndeki büyük iş yeni geldi: arkasındaki küçük iş belleğe sığıyor, başlar.
        let yeni = [bilet("b", sira: 50, tahmin: 5600), bilet("k", sira: 60, tahmin: 500)]
        XCTAssertEqual(ayrinti("k", kosan: kosan, bekleyen: yeni, olcum: o, simdi: 1100).karar, .basla(acKalma: false))
        // Öndeki büyük iş 10 dk'dır bekliyor: arkasındakiler başlamaz, koşanlar bitince ona yer açılır.
        let k = ayrinti("k", kosan: kosan, bekleyen: yeni, olcum: o, simdi: 1700)
        XCTAssertEqual(k.tur, .buyukIsOnde)
        guard case .bekle(let neden, let yer) = k.karar else { return XCTFail() }
        XCTAssertEqual(yer, 2)
        XCTAssertTrue(neden.hasPrefix("önündeki A51 5,5 GB istiyor"), neden)
    }

    func testSinifHavuzlariVeToplamSinirKalir() {
        let kosan = [bilet("t", "tarayici", durum: .kosuyor, tahmin: 100)]
        XCTAssertEqual(ayrinti("a", kosan: kosan, bekleyen: [bilet("a", "tarayici", tahmin: 100)]).tur, .sinifDolu)
        var a = Ayarlar()
        a.toplam = 1
        XCTAssertEqual(ayrinti("a", kosan: kosan, bekleyen: [bilet("a", tahmin: 100)], ayar: a).tur, .toplamDolu)
    }
}
