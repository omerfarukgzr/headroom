import XCTest
@testable import HeadroomCore

/// Fan: elle kip doğrulaması (yardımcı), kip koruma (uygulama), seviyeler ve ayar dosyası uyumu.
final class FanTests: XCTestCase {
    let enAz = 1199.0, enCok = 7199.0

    func karar(_ gecen: Double, kip: Double?, hedef: Double?, hiz: Double?, istenen: Double = 3000, ilkHiz: Double = 7147,
               yazilan: Int = 1) -> FanDogrulama.Karar {
        FanDogrulama.karar(FanGozlemi(gecen: gecen, kip: kip, hedef: hedef, hiz: hiz), istenen: istenen, ilkHiz: ilkHiz,
                           enAz: enAz, enCok: enCok, yazilan: yazilan)
    }

    // MARK: Doğrulama

    /// Eski yardımcının yanlış negatifi: yazdıktan hemen sonraki okuma eski değerleri gösterir. Eskiden bu tek okumayla
    /// (Ftst olmayan Mac'te) hata dönülüyordu; şimdi beklenir.
    func testHemenOkumaEskiyseBeklenir() {
        XCTAssertEqual(karar(0.2, kip: 0, hedef: 4532, hiz: 7147), .bekle)
        XCTAssertEqual(karar(0.2, kip: 1, hedef: 4532, hiz: 7147), .bekle)
    }

    func testGecikmeliGeriOkumaTutar() {
        XCTAssertEqual(karar(0.6, kip: 1, hedef: 3000, hiz: 6900), .tuttu)
        XCTAssertEqual(karar(0.6, kip: 1, hedef: 3020, hiz: nil), .tuttu, "hedef 50 devir payla")
    }

    /// Hedef geri okuması hiç tutmasa da fan elle kipte ve hedefe geldiyse yanlış negatif verilmez.
    func testHedefOkunmasaDaHizGeldiyseTutar() {
        XCTAssertEqual(karar(3, kip: 1, hedef: 0, hiz: 3044), .tuttu)
        XCTAssertEqual(karar(3, kip: 1, hedef: nil, hiz: 2970), .tuttu)
    }

    func testSaniyedeBirYenidenYazilir() {
        XCTAssertEqual(karar(1.0, kip: 0, hedef: 4532, hiz: 7147, yazilan: 1), .yenidenYaz)
        XCTAssertEqual(karar(1.4, kip: 0, hedef: 4532, hiz: 7147, yazilan: 2), .bekle)
        XCTAssertEqual(karar(2.0, kip: 0, hedef: 4532, hiz: 7147, yazilan: 2), .yenidenYaz)
    }

    func testGercektenGecmeyenFanHataVerir() {
        guard case .gecmedi(let m) = karar(8, kip: 0, hedef: 4532, hiz: 4500, yazilan: 8) else { return XCTFail() }
        XCTAssertEqual(m, "fan elle kipine geçmedi")
        XCTAssertEqual(karar(7.9, kip: 0, hedef: 4532, hiz: 4500, yazilan: 8), .bekle, "süre dolmadan karar verilmez")
    }

    func testElleAmaHedefeGelmeyenFan() {
        // Kip elle ama hız yerinden kıpırdamadı: hata.
        guard case .gecmedi(let m) = karar(8, kip: 1, hedef: 7199, hiz: 7100, yazilan: 8) else { return XCTFail() }
        XCTAssertTrue(m.contains("hedefine gelmedi"), m)
        // Süre dolduğunda hedefe doğru yolun yarısını aştıysa (7147 → 4500, hedef 3000) tuttu sayılır.
        XCTAssertEqual(karar(8, kip: 1, hedef: 0, hiz: 4500, yazilan: 8), .tuttu)
    }

    func testTamGucZatenEnCoktaykenTutar() {
        // Otomatikte fan zaten 7 147'de; Tam güç (7 199) istenir: elle kipe geçince hız payla tuttu.
        XCTAssertEqual(karar(0.4, kip: 1, hedef: 7000, hiz: 7147, istenen: 7199), .tuttu)
    }

    // MARK: Kip koruma

    func testKendiliginden_otomatigeDonunceYenidenUygular() {
        var k = FanKoruma()
        k.kullaniciUyguladi(simdi: 0)
        XCTAssertEqual(k.adim(kip: .elle, elle: true, uyguluyor: false, simdi: 10), .yok)
        XCTAssertEqual(k.adim(kip: .elle, elle: false, uyguluyor: false, simdi: 20), .yok, "30 sn dolmadan denenmez")
        XCTAssertEqual(k.adim(kip: .elle, elle: false, uyguluyor: false, simdi: 31), .uygula)
        XCTAssertEqual(k.ardisik, 1)
    }

    func testHizSiniriVeUcBasarisizliktaDurur() {
        var k = FanKoruma()
        k.kullaniciUyguladi(simdi: 0)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 30), .uygula)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 45), .yok)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 60), .uygula)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 90), .uygula)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 120), .durdur)
        XCTAssertTrue(k.durdu)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 500), .yok, "durduktan sonra dokunmaz")
        k.kullaniciUyguladi(simdi: 600)
        XCTAssertFalse(k.durdu)
        XCTAssertEqual(k.adim(kip: .tam, elle: false, uyguluyor: false, simdi: 630), .uygula, "kullanıcı yeniden seçince başlar")
    }

    func testUygulanirkenVeOtomatiktekenDokunmaz() {
        var k = FanKoruma()
        XCTAssertEqual(k.adim(kip: .oto, elle: false, uyguluyor: false, simdi: 100), .yok)
        XCTAssertEqual(k.adim(kip: .sessiz, elle: false, uyguluyor: true, simdi: 100), .yok)
    }

    func testFanTutunduktanSonraSayacSifirlanir() {
        var k = FanKoruma()
        k.kullaniciUyguladi(simdi: 0)
        _ = k.adim(kip: .dengeli, elle: false, uyguluyor: false, simdi: 30)
        _ = k.adim(kip: .dengeli, elle: false, uyguluyor: false, simdi: 60)
        XCTAssertEqual(k.ardisik, 2)
        XCTAssertEqual(k.adim(kip: .dengeli, elle: true, uyguluyor: false, simdi: 100), .yok)
        XCTAssertEqual(k.ardisik, 2, "120 sn dolmadan sıfırlanmaz")
        _ = k.adim(kip: .dengeli, elle: true, uyguluyor: false, simdi: 180)
        XCTAssertEqual(k.ardisik, 0)
    }

    // MARK: Seviyeler ve ayarlar

    func testVarsayilanSeviyelerEskiDegerlerle() {
        XCTAssertNil(FanKipi.oto.hedef(enAz: enAz, enCok: enCok))
        XCTAssertEqual(FanKipi.sessiz.hedef(enAz: enAz, enCok: enCok), 1199)
        XCTAssertEqual(FanKipi.dengeli.hedef(enAz: enAz, enCok: enCok), 3500)
        XCTAssertEqual(FanKipi.tam.hedef(enAz: enAz, enCok: enCok), 7199)
        XCTAssertEqual(FanKipi.elle.hedef(enAz: enAz, enCok: enCok), 3500)
    }

    func testKullaniciDevriAraligaSikistirilir() {
        let d = FanDevirleri(sessiz: 500, dengeli: 2800, tam: 9000, elle: 3000)
        XCTAssertEqual(FanKipi.sessiz.hedef(enAz: enAz, enCok: enCok, devirler: d), 1199)
        XCTAssertEqual(FanKipi.dengeli.hedef(enAz: enAz, enCok: enCok, devirler: d), 2800)
        XCTAssertEqual(FanKipi.tam.hedef(enAz: enAz, enCok: enCok, devirler: d), 7199)
        XCTAssertEqual(FanKipi.elle.hedef(enAz: enAz, enCok: enCok, devirler: d), 3000)
    }

    func testSicaklikKuraliTamGuceUygulanmaz() {
        XCTAssertEqual(FanKipi.allCases.filter(\.sicaklikKurali), [.sessiz, .dengeli, .elle])
    }

    func testEskiAyarDosyasiOkunur() throws {
        let eski = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"fanKipi":"tam","toplam":3}"#.utf8))
        XCTAssertEqual(eski.fanKipi, .tam)
        XCTAssertEqual(eski.fanDevirleri, FanDevirleri())
        XCTAssertEqual(eski.toplam, 3)
        let yeni = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"fanKipi":"elle","fanDevirleri":{"elle":3000,"tam":6500}}"#.utf8))
        XCTAssertEqual(yeni.fanKipi, .elle)
        XCTAssertEqual(yeni.fanDevirleri, FanDevirleri(tam: 6500, elle: 3000))
        // Bilinmeyen kip öbür ayarları bozmaz.
        let bilinmeyen = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"fanKipi":"turbo","toplam":5}"#.utf8))
        XCTAssertEqual(bilinmeyen.fanKipi, .oto)
        XCTAssertEqual(bilinmeyen.toplam, 5)
    }

    func testAyarGidipGelir() throws {
        var a = Ayarlar()
        a.fanKipi = .elle
        a.fanDevirleri.elle = 2400
        let b = try JSONDecoder().decode(Ayarlar.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(b.fanKipi, .elle)
        XCTAssertEqual(b.fanDevirleri.elle, 2400)
    }
}
