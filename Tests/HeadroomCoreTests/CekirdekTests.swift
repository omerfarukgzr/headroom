import XCTest
@testable import HeadroomCore

/// Faz 1 (S2): işin çekirdek ölçümü, geçmiş kaydı, geri uyum. Karar değişmez.
final class CekirdekTests: XCTestCase {
    let sn: UInt64 = 1_000_000_000

    func s(_ pid: Int32, _ kendi: Double, cocuk: Double = 0, hazir: Double? = nil) -> SurecIslemci {
        SurecIslemci(pid: pid, kendiNs: UInt64(kendi * 1e9), cocukNs: UInt64(cocuk * 1e9),
                     hazirNs: UInt64((hazir ?? kendi) * 1e9))
    }

    func testCanliVeTepeCekirdek() {
        var iz = CekirdekIzleyici()
        iz.ekle([s(1, 0.1)], zaman: 0)
        XCTAssertNil(iz.son, "ilk turda fark yok")
        iz.ekle([s(1, 0.1), s(2, 6.0)], zaman: 2)      // 2 sn'de 6 sn işlemci: 3 çekirdek
        XCTAssertEqual(iz.son!, 3.0, accuracy: 0.01)
        iz.ekle([s(1, 0.1), s(2, 8.0)], zaman: 4)      // 1 çekirdek
        XCTAssertEqual(iz.son!, 1.0, accuracy: 0.01)
        XCTAssertEqual(iz.tepe, 3.0, accuracy: 0.01)
        XCTAssertEqual(iz.islemciSn, 8.1, accuracy: 0.01)
    }

    /// İki tur arasında doğup ölen (kabuğun beklediği) çocuğun süresi kabuğun çocuk hanesinden sayılır; ağaçta önceden
    /// görülmüş çocuk ölünce süresi ikinci kez sayılmaz.
    func testBitenCocukIkiKezSayilmaz() {
        var iz = CekirdekIzleyici()
        iz.ekle([s(1, 0), s(2, 4)], zaman: 0)
        iz.ekle([s(1, 0), s(2, 6)], zaman: 2)
        // 2 öldü (toplam 7 sn), kabuk bekledi; arada 3 doğup öldü (1 sn).
        iz.ekle([s(1, 0, cocuk: 8)], zaman: 4)
        XCTAssertEqual(iz.islemciSn, 8, accuracy: 0.01)
        XCTAssertEqual(iz.son!, 1.0, accuracy: 0.01)
    }

    /// Beklenmeden ağaçtan kopan süreç toplamı düşürmez; yeni tabandan devam edilir.
    func testKopanSurecToplamiDusurmez() {
        var iz = CekirdekIzleyici()
        iz.ekle([s(1, 1), s(2, 5)], zaman: 0)
        iz.ekle([s(1, 1)], zaman: 2)
        XCTAssertEqual(iz.son!, 0, accuracy: 0.01)
        XCTAssertEqual(iz.islemciSn, 6, accuracy: 0.01)
        iz.ekle([s(1, 3)], zaman: 4)
        XCTAssertEqual(iz.islemciSn, 8, accuracy: 0.01)
    }

    /// `ri_runnable_time` koşma süresini de içerir: bekleme = hazır − koşan.
    func testBeklemeOrani() {
        var iz = CekirdekIzleyici()
        iz.ekle([s(1, 0, hazir: 0)], zaman: 0)
        iz.ekle([s(1, 2, hazir: 2)], zaman: 2)
        XCTAssertEqual(iz.beklemeOrani!, 0, accuracy: 0.001, "hiç sıra beklemedi")
        iz.ekle([s(1, 4, hazir: 6)], zaman: 4)         // 2 sn koştu, 4 sn hazırdı: 2 sn bekledi; toplam 2 / 4
        XCTAssertEqual(iz.beklemeOrani!, 0.5, accuracy: 0.001)
        XCTAssertNil(CekirdekIzleyici().beklemeOrani)
    }

    func testDockerIzleyici() {
        var d = SurecGrubuIzleyici()
        d.ekle([s(10, 100)], zaman: 0)
        d.ekle([s(10, 102.4), s(11, 50)], zaman: 2)    // yeni pid ilk turda sayılmaz
        XCTAssertEqual(d.son!, 1.2, accuracy: 0.01)
        XCTAssertEqual(d.toplamSn, 2.4, accuracy: 0.01)
    }

    func testDockerSurecAdlari() {
        XCTAssertTrue(Docker.vmSureciMi("OrbStack Helper"))
        XCTAssertTrue(Docker.vmSureciMi("com.docker.virtualization"))
        XCTAssertFalse(Docker.vmSureciMi("docker"))
        XCTAssertFalse(Docker.vmSureciMi("zsh"))
    }

    func testTekBasinaOrtanca() {
        func k(_ sure: Int, _ birlikte: Int?, cikis: Int32? = 0) -> BellekKaydi {
            BellekKaydi(tepeMB: 10, sure: sure, zaman: 0, cikis: cikis, birlikte: birlikte)
        }
        XCTAssertNil(BellekGecmisi.tekBasinaOrtanca([k(19, nil), k(50, 1)]), "eski ve kalabalık kayıt sayılmaz")
        XCTAssertEqual(BellekGecmisi.tekBasinaOrtanca([k(19, 0), k(54, 2), k(21, 0), k(17, 0)]), 19)
        XCTAssertEqual(BellekGecmisi.tekBasinaOrtanca([k(18, 0), k(20, 0)]), 19)
        XCTAssertNil(BellekGecmisi.tekBasinaOrtanca([k(3, 0, cikis: 1)]), "hatayla biten sayılmaz")
    }

    /// Eski kayıtlar ve biletler yeni alanlar olmadan okunur; yeni alanlar yazılıp geri okunur.
    func testGeriUyum() throws {
        let eski = try JSONDecoder().decode(BellekKaydi.self, from: Data(#"{"tepeMB":10,"sure":1,"zaman":2}"#.utf8))
        XCTAssertNil(eski.cekirdek)
        XCTAssertNil(eski.birlikte)
        let yeni = BellekKaydi(tepeMB: 10, sure: 19, zaman: 2, cekirdek: 2.1, tepeCekirdek: 7.8, dockerCekirdek: 1.2, birlikte: 0)
        XCTAssertEqual(try JSONDecoder().decode(BellekKaydi.self, from: JSONEncoder().encode(yeni)), yeni)
        var b = Bilet(id: "x", sinif: "agir", komut: "go test", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 0)
        let eskiBilet = try JSONEncoder().encode(b)
        XCTAssertNil(try JSONDecoder().decode(Bilet.self, from: eskiBilet).cekirdek)
        b.cekirdek = 3.2
        b.disYuk = DisYuk(ad: "Simulator", cekirdek: 4.1)
        XCTAssertEqual(try JSONDecoder().decode(Bilet.self, from: JSONEncoder().encode(b)), b)
    }

    func testBitisOzeti() {
        var b = Bilet(id: "x", sinif: "agir", komut: "go test", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 0)
        XCTAssertTrue(Kuyruk.cekirdekOzeti(b, sure: 10).gunluk.isEmpty, "ölçülmemiş iş: alan yok")
        b.islemciSn = 42
        b.tepeCekirdek = 7.8
        b.dockerSn = 12
        b.birlikte = 0
        let o = Kuyruk.cekirdekOzeti(b, sure: 20)
        XCTAssertEqual(o.ortalama!, 2.1, accuracy: 0.001)
        XCTAssertEqual(o.docker!, 0.6, accuracy: 0.001)
        XCTAssertEqual((o.gunluk["cekirdek"] as? Ondalik)?.deger ?? 0, 2.1, accuracy: 0.001)
        XCTAssertEqual(o.gunluk["birlikte"] as? Int, 0)
    }

    /// Günlükte çekirdek ondalık kalır (öbür Double alanlar eskisi gibi tamsayı); günlük en az 7 gün tutar.
    func testGunlukOndalikVeSinir() throws {
        let dizin = NSTemporaryDirectory() + "headroom-cekirdek-\(UUID().uuidString)"
        setenv("HEADROOM_DIZIN", dizin, 1)
        defer {
            unsetenv("HEADROOM_DIZIN")
            try? FileManager.default.removeItem(atPath: dizin)
        }
        let q = Kuyruk()
        let b = Bilet(id: "x", sinif: "agir", komut: "go test", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 0)
        q.gunlukYaz(olay: "bitti", bilet: b, simdi: 100, ek: ["sure": 19.7, "cekirdek": Ondalik(3.25)])
        let satir = try String(contentsOf: Yollar.gunluk, encoding: .utf8)
        let j = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(satir.utf8)) as? [String: Any])
        XCTAssertEqual(j["sure"] as? Int, 19)
        XCTAssertEqual(j["cekirdek"] as? Double, 3.25)
        // 26-27 Kas yoğun günü: 1 MB / 9 sa. Dönmeden hemen sonra kalan kısım (sınır kadar) 7 günü tutmalı.
        XCTAssertGreaterThanOrEqual(Double(Kuyruk.gunlukSiniri), 1_000_000.0 / 9 * 24 * 7)
    }

    func testCekirdekBicimi() {
        XCTAssertEqual(Bicim.cekirdek(3.24), "3,2 çekirdek")
        XCTAssertEqual(Bicim.ondalik(7.8), "7,8")
    }
}

final class YavaslamaTests: XCTestCase {
    func testYavaslamaCumlesi() {
        XCTAssertEqual(Gecmis.yavaslama(sure: 54, tekBasina: 19), "tek başına 19 sn sürerdi, bu sefer 54 sn (2,8 kat yavaş)")
        XCTAssertEqual(Gecmis.yavaslama(sure: 20, tekBasina: 19), "tek başına 19 sn sürerdi, bu sefer 20 sn")
        XCTAssertEqual(Gecmis.yavaslama(sure: 20, tekBasina: nil), "tek başına süresi henüz bilinmiyor")
    }
}
