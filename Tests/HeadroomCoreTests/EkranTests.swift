import XCTest
@testable import HeadroomCore

/// Ekran cümleleri: durum cümlesi, bekleme nedenleri, Türkçe ek, yer açma, ölçüm geçmişi.
final class EkranTests: XCTestCase {
    func girdi(_ degistir: (inout DurumGirdisi) -> Void = { _ in }) -> DurumGirdisi {
        var g = DurumGirdisi()
        g.kosan = 2
        g.bosMB = 3277
        g.islemciYuzde = 40
        degistir(&g)
        return g
    }

    // MARK: Durum cümlesi

    func testRahat() {
        let c = DurumCumlesi.hesapla(girdi())
        XCTAssertEqual(c, DurumCumlesi(.iyi, "Mac rahat, işler hemen başlıyor", "2 iş koşuyor · 3,2 GB yer var"))
        XCTAssertEqual(DurumCumlesi.hesapla(girdi { $0.kosan = 0 }).olgu, "Koşan iş yok · 3,2 GB yer var")
    }

    func testBellekDar() {
        let c = DurumCumlesi.hesapla(girdi { $0.bekleyen = 2; $0.bellekBekleyen = 1; $0.bellekIstekMB = 6349 })
        XCTAssertEqual(c.seviye, .iyi, "Mac zorlanmıyorsa sırasını bekleyen iş uyarı değildir")
        XCTAssertEqual(c.baslik, "Bir iş yer açılmasını bekliyor")
        XCTAssertEqual(c.olgu, "2 iş koşuyor · 3,2 GB yer var · bekleyen iş 6,2 GB istiyor")
        XCTAssertEqual(DurumCumlesi.hesapla(girdi { $0.bellekBekleyen = 3 }).baslik, "3 iş yer açılmasını bekliyor")
    }

    func testSikisma() {
        let c = DurumCumlesi.hesapla(girdi { $0.sikisiyor = true; $0.bekleyen = 1; $0.bellekBekleyen = 1 })
        XCTAssertEqual(c, DurumCumlesi(.kotu, "Bellek sıkıştı, yeni iş başlamıyor",
                                       "2 iş koşuyor · 1 iş bekliyor · bellek sakinleşince işler başlar"))
        let sakin = DurumCumlesi.hesapla(girdi { $0.sikisiyor = true; $0.sakinKalan = 18 })
        XCTAssertEqual(sakin.olgu, "2 iş koşuyor · 18 sn sakin kalırsa işler başlar")
        XCTAssertEqual(DurumCumlesi.hesapla(girdi { $0.basincKritik = true }).seviye, .kotu)
    }

    func testKuyrukKapali() {
        let c = DurumCumlesi.hesapla(girdi { $0.etkin = false; $0.disarida = 2; $0.sikisiyor = true })
        XCTAssertEqual(c, DurumCumlesi(.kapali, "Kuyruk kapalı, işler sıraya girmeden koşuyor",
                                       "2 ağır iş sıraya girmeden koşuyor"))
    }

    func testIslemciDolu() {
        let c = DurumCumlesi.hesapla(girdi { $0.islemciYuzde = 93.4; $0.bekleyen = 1 })
        XCTAssertEqual(c, DurumCumlesi(.uyari, "İşlemci dolu, yeni iş bekliyor", "İşlemci %93, sınır %90 · 2 iş koşuyor · 1 iş bekliyor"))
    }

    func testSogumada() {
        let c = DurumCumlesi.hesapla(girdi { $0.sogumada = 1; $0.sogumaKalan = 250; $0.bekleyen = 1 })
        XCTAssertEqual(c, DurumCumlesi(.uyari, "Bellekten duran bir iş bekletiliyor",
                                       "4 dk sonra yeniden denenecek · 2 iş koşuyor · 3,2 GB yer var"))
    }

    func testSiradaNormal() {
        let c = DurumCumlesi.hesapla(girdi { $0.bekleyen = 1 })
        XCTAssertEqual(c, DurumCumlesi(.iyi, "İşler sırayla koşuyor", "2 iş koşuyor · 1 iş bekliyor · 3,2 GB yer var"))
    }

    // MARK: Bekleme cümleleri

    func testBeklemeCumleleri() {
        var g = BeklemeGirdisi()
        g.tur = .bellek
        g.istekMB = 6349
        g.bosMB = 3277
        XCTAssertEqual(BeklemeCumlesi.kisa(g), "Bellek bekliyor: 6,2 GB gerekiyor, 3,2 GB yer var")
        g.tur = .sinifDolu
        g.sinif = "tarayici"
        g.sinifKosanProje = "mobil"
        XCTAssertEqual(BeklemeCumlesi.kisa(g), "Tarayıcı testleri tek tek koşar, mobil'deki bitince başlar")
        g.sinif = "agir"
        g.sinir = 2
        XCTAssertEqual(BeklemeCumlesi.kisa(g), "Aynı anda 2 test ve derleme koşar, biri bitince başlar")
        g.tur = .ayniIs
        XCTAssertEqual(BeklemeCumlesi.kisa(g), "Aynı iş zaten koşuyor, o bitince başlar")
        g.tur = .soguma
        g.sogumaKalan = 240
        XCTAssertEqual(BeklemeCumlesi.kisa(g), "İki kez bellekten durdu, 4 dk sonra yeniden denenecek")
        XCTAssertEqual(BeklemeCumlesi.baslik(.bellek), "Bellek bekliyor")
    }

    func testBulunmaEki() {
        XCTAssertEqual(Ek.bulunma("mobil"), "mobil'deki")
        XCTAssertEqual(Ek.bulunma("sira"), "sira'daki")
        XCTAssertEqual(Ek.bulunma("site"), "site'deki")
        XCTAssertEqual(Ek.bulunma("cave-git"), "cave-git'teki")
        XCTAssertEqual(Ek.bulunma("risale-online2"), "risale-online2'deki")
        XCTAssertEqual(Ek.bulunma("klip"), "klip'teki")
    }

    // MARK: Yer açma

    func testYerAcma() {
        var a = Bilet(id: "a", sinif: "agir", komut: "go test", cwd: "/p", oturum: "o", oturumKimlik: "o", simdi: 0)
        a.tahminMB = 2048
        a.canliMB = 1900
        var b = a
        b.id = "b"
        b.tahminMB = 1300
        b.canliMB = 1300
        // Bütçe = canlı oda + koşanların ayak izi (6000 + 1900 + 1300).
        let bd = BellekDurumu(tavanMB: 16384, odaMB: 6000, butceMB: 9200, rezervMB: 2048 + 1300)
        let y = YerAcma.hesapla(kosanlar: [a, b], bellek: bd, ayar: Ayarlar()) { $0.id == "a" ? 50 : 120 }
        XCTAssertEqual(y?.bilet.id, "a")
        // a bitince bütçe değişmez (ayak izi odaya döner); rezerv 1300 kalır.
        XCTAssertEqual(y?.sonraBosMB, 7900)
        XCTAssertNil(YerAcma.hesapla(kosanlar: [a, b], bellek: bd, ayar: Ayarlar()) { _ in nil })
        XCTAssertEqual(YerAcma.hesapla(kosanlar: [b], bellek: bd, ayar: Ayarlar()) { _ in nil }?.bilet.id, "b")
    }

    // MARK: Ölçüm geçmişi

    func testOlcumCoz() {
        let metin = """
        {"zaman":100,"swapin":3000,"decomp":10,"sikisma":true,"odaMB":4000}
        bozuk
        {"zaman":160,"swapin":2600,"decomp":0,"sikisma":false}
        {"zaman":220,"swapin":10,"decomp":10,"sikisma":false}
        """
        let k = OlcumGecmisi.coz(metin)
        XCTAssertEqual(k.count, 3)
        let a = Ayarlar()
        XCTAssertEqual(k.map { $0.baski(a) }, [.sikisti, .zorlaniyor, .sakin])
        XCTAssertEqual(k[0].oran(a), 1.2, accuracy: 0.001)
        XCTAssertEqual(k[0].odaMB, 4000)
    }

    func testEkranBicimi() {
        XCTAssertEqual(Bicim.ekran(mb: 820), "820 MB")
        XCTAssertEqual(Bicim.ekran(mb: 1022), "1,0 GB")
        XCTAssertEqual(Bicim.ekranSure(72), "1 dk 12 sn")
        XCTAssertEqual(Bicim.ekranSure(125), "2 dk 05 sn")
        XCTAssertEqual(Bicim.ekranSure(3900), "1 sa 5 dk")
    }
}
