import XCTest
@testable import HeadroomCore

/// Faz 3: boru hattında asıl araç öldü ama `$?` 0 geldi ("şüpheli" bitiş).
final class Faz3BitisTests: XCTestCase {
    func sinifla(_ cikis: Int32?, tepe: Int? = 8341, butce: Int? = 5120, sikisma: Bool = true) -> BitisKarari {
        Bitis.siniflandir(BitisOlgusu(cikis: cikis, tepeMB: tepe, tahminMB: 8192, butceMB: butce, sikisma: sikisma))
    }

    /// 17 Kas 2026 olayı (A658): `vue-tsc … | grep -v`, sıkışma sürerken bitti, tepe 8,1 GB, bütçe 5 GB, `$?` 0.
    func testSikismadaBiten0Supheli() {
        let k = sinifla(0)
        XCTAssertEqual(k.tur, .supheli)
        XCTAssertTrue(k.gerekce?.contains("bütçeyi (5,0 GB) aştı") == true, k.gerekce ?? "")
        // Sıkışma yoksa ya da tepe bütçe içindeyse başarı.
        XCTAssertEqual(sinifla(0, sikisma: false).tur, .basarili)
        XCTAssertEqual(sinifla(0, tepe: 4000).tur, .basarili)
        XCTAssertEqual(sinifla(0, tepe: nil).tur, .basarili)
        XCTAssertEqual(sinifla(0, butce: nil).tur, .basarili)
        // Sinyalsiz hata hata kalır (kodun kendi hatası gizlenmez).
        XCTAssertEqual(sinifla(1).tur, .hata)
    }

    func testBoruHattiSonu() {
        XCTAssertEqual(Bitis.boruHattiSonu(#"pnpm exec vue-tsc --noEmit 2>&1 | grep -v "node_modules|x""#), "grep")
        XCTAssertEqual(Bitis.boruHattiSonu("go test ./... | tee a.log | tail -5"), "tail")
        XCTAssertEqual(Bitis.boruHattiSonu("swift build |& /usr/bin/head -3"), "head")
        XCTAssertNil(Bitis.boruHattiSonu("go test ./... || echo hata"))
        XCTAssertNil(Bitis.boruHattiSonu("echo 'a | b' && vue-tsc"))
        XCTAssertNil(Bitis.boruHattiSonu("vue-tsc --noEmit"))
    }

    func testSupheliMesaji() {
        let g = BellekMesajiGirdisi(fis: "A658", sure: 520, karar: sinifla(0), cikis: 0, tepeMB: 8341, butceMB: 5120,
                                    bosMB: 3277, odaMB: 4900, sonrakiTahminMB: 10009, soguma: nil)
        let m = Bitis.supheliMesaji(g, komut: "NODE_OPTIONS=--max-old-space-size=8192 pnpm exec vue-tsc --noEmit 2>&1 | grep -v x",
                                    ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(m.hasPrefix("headroom: A658 bellek sıkışması sürerken bitti (çıkış kodu 0, "), m)
        XCTAssertTrue(m.contains("çıkış kodu son komuta (grep) aittir"), m)
        XCTAssertTrue(m.contains("Sonuç tamamlanmış sayılmaz"), m)
        XCTAssertFalse(m.contains("koş."), m)
    }

    /// Şüpheli bitiş soğuma sayacına girer (imza geçmişine `bellek: true`).
    func testSupheliSogumayaGirer() {
        var a = Ayarlar()
        a.sogumaSayisi = 2
        let k = [BellekKaydi(tepeMB: 8341, sure: 520, zaman: 1000, cikis: 0, bellek: true),
                 BellekKaydi(tepeMB: 8200, sure: 500, zaman: 1300, cikis: 0, bellek: true)]
        XCTAssertNotNil(Bitis.soguma(k, ayar: a, simdi: 1400))
    }

    /// Koordinatörün sayıları: oda 5 GB, tahmin 8 GB → çok büyük, onay bekler.
    func testOlayinSayilariylaCokBuyuk() {
        XCTAssertFalse(Ayarlar().cokBuyuk(istekMB: 8192, odaMB: 5120, ramMB: 16384), "19 Kas 2026: Mac'e sığan iş onay beklemez")
    }

    /// 20 Kas 2026: typecheck her koşuda ~12 GB, tek başına koşup sıkışmayı kendisi üretiyor. Tepe önceki koşularla
    /// aynı aralıktaysa şüpheli değil; yarıda kalmış gibi düşükse ya da çok şişmişse yine şüpheli.
    func testOlaganTepeSupheliDegil() {
        let onceki = [12192, 12267, 12491, 12349, 12350]
        func k(_ tepe: Int, _ o: [Int] = onceki) -> BitisTuru {
            Bitis.siniflandir(BitisOlgusu(cikis: 0, tepeMB: tepe, tahminMB: 14989, butceMB: 6671, sikisma: true,
                                          oncekiTepeler: o)).tur
        }
        XCTAssertEqual(k(12350), .basarili)
        XCTAssertEqual(k(8000), .supheli)       // ortancanın %85'inin altında: yarıda kesilmiş olabilir
        XCTAssertEqual(k(17000), .supheli)      // en büyüğün 1,3 katından fazla
        XCTAssertEqual(k(12350, [12000]), .supheli)  // tek önceki koşu yetmez
        XCTAssertEqual(k(12350, []), .supheli)
        // Sinyalle biten iş bu muafiyetten etkilenmez.
        XCTAssertEqual(Bitis.siniflandir(BitisOlgusu(cikis: 137, tepeMB: 12350, tahminMB: 14989, butceMB: 6671,
                                                     sikisma: true, oncekiTepeler: onceki)).tur, .bellek)
    }
}
