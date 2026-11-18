import XCTest
@testable import HeadroomCore

/// 18 Kas 2026 olayı: 2 GB tahminli `swift test` sonsuz döngüde 46 GB'a çıktı (16 GB RAM). Kaçak durdurma, imkânsız
/// tepenin tahmine girmemesi ve "hata kodda değil" iddiasının yalnız makul tepede söylenmesi.
final class KacakTests: XCTestCase {
    let ram = 16384

    // MARK: Sınır

    func testKapasiteVarsayilaniRAMx15() {
        let a = Ayarlar()
        XCTAssertTrue(a.kacakDurdur)
        XCTAssertEqual(a.kapasiteMB(ramMB: ram), 24576)
        XCTAssertEqual(Kacak.sinirMB(ayar: a, ramMB: ram), 24576)
        XCTAssertNil(a.kapasiteMB(ramMB: 0), "RAM bilinmiyorsa sınır yok")
        var elle = a
        elle.kacakSiniri = 30000
        XCTAssertEqual(Kacak.sinirMB(ayar: elle, ramMB: ram), 30000)
        var kapali = a
        kapali.kacakDurdur = false
        XCTAssertNil(Kacak.sinirMB(ayar: kapali, ramMB: ram))
        XCTAssertEqual(kapali.kapasiteMB(ramMB: ram), 24576, "durdurma kapalıyken de kapasite tahmin süzgecinde geçerli")
    }

    func testAyarDosyasindanOkunur() throws {
        let a = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"kacakDurdur": false, "kacakSiniri": 20000}"#.utf8))
        XCTAssertFalse(a.kacakDurdur)
        XCTAssertEqual(a.kacakSiniri, 20000)
        let bos = try JSONDecoder().decode(Ayarlar.self, from: Data("{}".utf8))
        XCTAssertTrue(bos.kacakDurdur)
        XCTAssertEqual(bos.kacakSiniri, 0)
    }

    // MARK: Karar

    func testSinirAltindakiIsDurdurulmaz() {
        // Tahminin 10 katı ama sınırın altında: gerçek büyük iş yarıda kesilmez.
        XCTAssertNil(Kacak.karar(canliMB: 20480, sinirMB: 24576, kayit: nil, simdi: 0))
        XCTAssertNil(Kacak.karar(canliMB: 24576, sinirMB: 24576, kayit: nil, simdi: 0), "eşit: aşmadı")
        XCTAssertNil(Kacak.karar(canliMB: 99999, sinirMB: nil, kayit: nil, simdi: 0), "durdurma kapalı")
    }

    func testSinirUstundeOnceCocuklarSonraKabuk() {
        XCTAssertEqual(Kacak.karar(canliMB: 24577, sinirMB: 24576, kayit: nil, simdi: 100), .cocuklar)
        let k = KacakKaydi(zaman: 100, canliMB: 30000, sinirMB: 24576)
        XCTAssertNil(Kacak.karar(canliMB: 30000, sinirMB: 24576, kayit: k, simdi: 105), "kabuk için 10 sn beklenir")
        XCTAssertEqual(Kacak.karar(canliMB: 30000, sinirMB: 24576, kayit: k, simdi: 110), .kabukDahil)
        XCTAssertNil(Kacak.karar(canliMB: 1000, sinirMB: 24576, kayit: k, simdi: 120), "çocuklar ölünce ağaç küçüldü")
        var iki = k
        iki.kabukDahil = true
        XCTAssertNil(Kacak.karar(canliMB: 30000, sinirMB: 24576, kayit: iki, simdi: 200), "kabuk bir kez")
    }

    // MARK: Bitiş

    func testKacakBitisiCikisKodundanBagimsiz() {
        let k = KacakKaydi(zaman: 100, canliMB: 25000, sinirMB: 24576)
        for (cikis, sinyal) in [(Int32(143), Int32?.none), (0, nil), (137, 9)] as [(Int32, Int32?)] {
            let karar = Bitis.siniflandir(BitisOlgusu(cikis: cikis, sinyal: sinyal, tepeMB: 25000, tahminMB: 2048, butceMB: 6788,
                                                      sikisma: false, kacak: k))
            XCTAssertEqual(karar.tur, .kacak, "çıkış \(cikis)")
            XCTAssertTrue(karar.sigmaz)
            XCTAssertTrue(karar.gerekce?.contains("fiziksel sınırını (24,0 GB) aştı") == true, karar.gerekce ?? "")
        }
        // Kod gelmese de kaçak.
        XCTAssertEqual(Bitis.siniflandir(BitisOlgusu(cikis: nil, tepeMB: 25000, tahminMB: 2048, butceMB: nil, sikisma: false,
                                                     kacak: k)).tur, .kacak)
        XCTAssertTrue(Bitis.mesajVerir(.kacak))
    }

    // MARK: Tahmin

    func testKacakTepeTahmineGirmez() {
        let g = [BellekKaydi(tepeMB: 2500, sure: 40, zaman: 1, bellek: false),
                 BellekKaydi(tepeMB: 20000, sure: 60, zaman: 2, bellek: nil, kacak: true)]
        let t = Tahminci.tahmin(komut: "swift test", sinif: "agir", ayar: Ayarlar(), gecmis: g, kapasiteMB: 24576)
        XCTAssertEqual(t.kaynak, .gecmis)
        XCTAssertEqual(t.mb, 3000)
        XCTAssertTrue(t.aciklama.contains("1 ölçüm sayılmadı"), t.aciklama)
    }

    /// Bugünkü gerçek kayıtlar (A255 42,8 GB şüpheli, A257 45,3 GB bellek): eski biçimde, `kacak` alanı yok.
    func testEskiImkansizKayitYokSayilir() {
        let g = [BellekKaydi(tepeMB: 42831, sure: 151, zaman: 1795015226, cikis: 0, bellek: true, fis: "A255"),
                 BellekKaydi(tepeMB: 46436, sure: 147, zaman: 1795015637, cikis: 143, bellek: true, fis: "A257")]
        let t = Tahminci.tahmin(komut: "swift test --filter X", sinif: "agir", ayar: Ayarlar(), gecmis: g, kapasiteMB: 24576)
        XCTAssertEqual(t.kaynak, .sinif)
        XCTAssertEqual(t.mb, 2048)
        XCTAssertTrue(t.aciklama.contains("2 ölçüm sayılmadı"), t.aciklama)
        // Sonuç: kuyruk boşken 6,6 GB odada onay beklemez.
        XCTAssertFalse(Ayarlar().cokBuyuk(istekMB: t.mb, odaMB: 6788, ramMB: ram))
        // Kapasite içindeki büyük ölçüm sayılır (gerçek 11,8 GB'lık iş).
        let b = Tahminci.tahmin(komut: "x", sinif: "agir", ayar: Ayarlar(),
                                gecmis: [BellekKaydi(tepeMB: 11819, sure: 300, zaman: 1)], kapasiteMB: 24576)
        XCTAssertEqual(b.kaynak, .gecmis)
        XCTAssertEqual(b.mb, 14183)
    }

    func testKacakSogumayaGirmez() {
        var a = Ayarlar()
        a.sogumaSayisi = 2
        let k = [BellekKaydi(tepeMB: 25000, sure: 60, zaman: 1000, cikis: 143, bellek: nil, kacak: true),
                 BellekKaydi(tepeMB: 25000, sure: 60, zaman: 1200, cikis: 143, bellek: nil, kacak: true)]
        XCTAssertNil(Bitis.soguma(k, ayar: a, simdi: 1300))
    }

    // MARK: Mesaj

    func girdi(_ karar: BitisKarari, tahmin: Int?, tepe: Int, cikis: Int32 = 143, kaynak: String = "sinif") -> BellekMesajiGirdisi {
        BellekMesajiGirdisi(fis: "A257", sure: 147, karar: karar, cikis: cikis, tepeMB: tepe, butceMB: 8192, bosMB: 6000,
                            odaMB: 6000, sonrakiTahminMB: 2048, soguma: nil, tahminMB: tahmin, baslama: 1000,
                            tahminKaynak: kaynak, ramMB: ram)
    }

    func testKendisiSistiOlcutu() {
        // Ölçülmüş tahmin (geçmiş, bildirim): oran + fark.
        XCTAssertTrue(Bitis.kendisiSisti(tahminMB: 3000, tepeMB: 14000, kacak: false))
        XCTAssertTrue(Bitis.kendisiSisti(tahminMB: 2048, tepeMB: 2100, kacak: true))
        XCTAssertFalse(Bitis.kendisiSisti(tahminMB: 8192, tepeMB: 8341, kacak: false), "tahmine yakın")
        XCTAssertFalse(Bitis.kendisiSisti(tahminMB: 2048, tepeMB: 6000, kacak: false), "3 kat ama fark 4 GB'tan az")
        XCTAssertFalse(Bitis.kendisiSisti(tahminMB: 6000, tepeMB: 18000, kacak: false), "fark büyük ama 4 kat değil")
        XCTAssertFalse(Bitis.kendisiSisti(tahminMB: nil, tepeMB: 46436, kacak: false))
        // Sınıf varsayılanı (ilk koşu): oran bir şey söylemez, yalnız RAM'i aşan iş.
        XCTAssertFalse(Bitis.kendisiSisti(tahminMB: 2048, tepeMB: 9000, kacak: false, tahminOlculmus: false, ramMB: ram),
                       "geçmişi olmayan gerçek büyük iş (dene senaryo 19)")
        XCTAssertTrue(Bitis.kendisiSisti(tahminMB: 2048, tepeMB: 46436, kacak: false, tahminOlculmus: false, ramMB: ram),
                      "18 Kas: tek başına RAM'i aştı")
        XCTAssertTrue(Bitis.kendisiSisti(tahminMB: nil, tepeMB: 16385, kacak: false, tahminOlculmus: false, ramMB: ram))
    }

    /// Geçmişi olmayan 9 GB'lık iş: "hata kodda değil" kalır.
    func testIlkKosudakiBuyukIsHataKoddaDegil() {
        let k = Bitis.siniflandir(BitisOlgusu(cikis: 137, tepeMB: 9000, tahminMB: 2048, butceMB: 8192, sikisma: false))
        let m = Bitis.bellekMesaji(girdi(k, tahmin: 2048, tepe: 9000, cikis: 137), ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(m.contains("Hata kodda değil: "), m)
        let gecmisli = Bitis.bellekMesaji(girdi(k, tahmin: 2048, tepe: 9000, cikis: 137, kaynak: "gecmis"), ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(gecmisli.contains("Bu iş kendisi şişti (tahmin 2,0 GB, tepe 8,8 GB)"), gecmisli)
    }

    /// A257'nin sayıları: "hata kodda değil" denmez, iş kendisi şişti denir.
    func testBellekMesajiSismeyiSoyler() {
        let k = Bitis.siniflandir(BitisOlgusu(cikis: 143, tepeMB: 46436, tahminMB: 2048, butceMB: 8192, sikisma: true))
        XCTAssertEqual(k.tur, .bellek)
        let m = Bitis.bellekMesaji(girdi(k, tahmin: 2048, tepe: 46436), ayar: Ayarlar(), simdi: 0)
        XCTAssertFalse(m.contains("Hata kodda değil"), m)
        XCTAssertTrue(m.contains("Bu iş kendisi şişti (tahmin 2,0 GB, tepe 45,3 GB); hata büyük olasılıkla kodda (sonsuz döngü, sızıntı)."), m)
        XCTAssertTrue(m.contains("Aynı komutu yeniden koşmak aynı sonucu verir."), m)
        // Tepesi makul iş: eski cümle kalır.
        let makul = Bitis.siniflandir(BitisOlgusu(cikis: 137, tepeMB: 7475, tahminMB: 6000, butceMB: 6000, sikisma: true))
        let m2 = Bitis.bellekMesaji(girdi(makul, tahmin: 6000, tepe: 7475, cikis: 137, kaynak: "gecmis"), ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(m2.contains("Hata kodda değil: "), m2)
        XCTAssertFalse(m2.contains("kendisi şişti"), m2)
    }

    /// A255/A260: şüpheli bitişte de şişme söylenir.
    func testSupheliMesajiSismeyiSoyler() {
        let k = Bitis.siniflandir(BitisOlgusu(cikis: 0, tepeMB: 42831, tahminMB: 2048, butceMB: 6788, sikisma: true))
        XCTAssertEqual(k.tur, .supheli)
        let m = Bitis.supheliMesaji(girdi(k, tahmin: 2048, tepe: 42831, cikis: 0), komut: "swift test --filter X",
                                    ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(m.contains("Bu iş kendisi şişti (tahmin 2,0 GB, tepe 41,8 GB)"), m)
        let makul = Bitis.supheliMesaji(girdi(k, tahmin: 8192, tepe: 8341, cikis: 0, kaynak: "gecmis"), komut: "x", ayar: Ayarlar(), simdi: 0)
        XCTAssertFalse(makul.contains("kendisi şişti"), makul)
    }

    func testKacakMesaji() {
        let kayit = KacakKaydi(zaman: 1080, canliMB: 25000, sinirMB: 24576)
        let k = Bitis.siniflandir(BitisOlgusu(cikis: 143, tepeMB: 25000, tahminMB: 2048, butceMB: 8192, sikisma: false, kacak: kayit))
        let m = Bitis.kacakMesaji(girdi(k, tahmin: 2048, tepe: 25000), kacak: kayit, ramMB: ram)
        XCTAssertTrue(m.hasPrefix("headroom: A257 durduruldu (SIGTERM, çıkış kodu 143): işin süreç ağacının ayak izi 1 dk içinde 24,4 GB'a çıktı"), m)
        XCTAssertTrue(m.contains("sınırı (24,0 GB; RAM 16,0 GB) aştı"), m)
        XCTAssertTrue(m.contains("Bu iş kendisi şişti (tahmin 2,0 GB, tepe 24,4 GB); hata büyük olasılıkla kodda"), m)
        XCTAssertTrue(m.contains("Kuyruk bu ölçümü tahmine katmaz; aynı komutun sonraki denemesine 2,0 GB ayırır"), m)
        XCTAssertFalse(m.contains("Hata kodda değil"), m)
        XCTAssertNil(m.range(of: #"(koş|dene|yap)\.|[Kk]oşma\b"#, options: .regularExpression), "emir kipi yok: \(m)")
    }
}
