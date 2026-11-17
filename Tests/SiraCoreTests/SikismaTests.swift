import XCTest
@testable import SiraCore

final class SikismaTests: XCTestCase {
    func ornek(_ t: Double, swapin: UInt64, decomp: UInt64 = 0) -> VmOrnek {
        VmOrnek(zaman: t, swapin: swapin, swapout: 0, decomp: decomp, comp: 0)
    }

    func testHizIkiOkumaArasindanCikar() {
        let o = [ornek(100, swapin: 0), ornek(105, swapin: 5000), ornek(110, swapin: 10000, decomp: 300_000)]
        let h = VmHizlari.hesapla(o, pencere: 10)
        XCTAssertEqual(h?.swapin, 1000)
        XCTAssertEqual(h?.decomp, 30_000)
        XCTAssertEqual(h?.pencere, 10)
        // Pencereden eski örnek kullanılmaz; en eski uygun örnek seçilir.
        let uzun = [ornek(50, swapin: 0), ornek(105, swapin: 5000), ornek(110, swapin: 10000)]
        XCTAssertEqual(VmHizlari.hesapla(uzun, pencere: 10)?.swapin, 1000)
        // Tek örnek ya da yalnız çok eski örnek: hız bilinmez.
        XCTAssertNil(VmHizlari.hesapla([ornek(110, swapin: 1)], pencere: 10))
        XCTAssertNil(VmHizlari.hesapla([ornek(10, swapin: 0), ornek(110, swapin: 10)], pencere: 10))
        // Sayaç geri gittiyse (yeniden başlatma) hız bilinmez.
        XCTAssertNil(VmHizlari.hesapla([ornek(100, swapin: 500), ornek(105, swapin: 10)], pencere: 10))
    }

    func testHisterezis() {
        let a = Ayarlar()  // swapin kapat 2500, aç 1250; sakin süre 30 sn
        var d = SikismaDurumu()
        func adim(_ t: Double, _ swapin: Double, decomp: Double = 0) {
            d = SikismaDurumu.ilerle(d, hiz: VmHizlari(swapin: swapin, decomp: decomp, pencere: 10), ayar: a, simdi: t)
        }
        adim(0, 2000)
        XCTAssertFalse(d.sikisiyor, "kapanma eşiğinin altında sıkışma başlamaz")
        adim(5, 3000)
        XCTAssertTrue(d.sikisiyor)
        XCTAssertEqual(d.baslangic, 5)
        adim(10, 2000)
        XCTAssertTrue(d.sikisiyor, "iki eşik arasında sıkışma sürer")
        XCTAssertNil(d.sakinSiden)
        adim(20, 1000)
        XCTAssertEqual(d.sakinSiden, 20)
        adim(45, 1000)
        XCTAssertTrue(d.sikisiyor, "30 sn dolmadan açılmaz")
        adim(48, 1300)
        XCTAssertNil(d.sakinSiden, "açılma eşiğinin üstüne çıkınca sayaç sıfırlanır")
        adim(50, 1000)
        adim(79, 1000)
        XCTAssertTrue(d.sikisiyor)
        adim(80, 1000)
        XCTAssertFalse(d.sikisiyor, "30 sn sakin kalınca açılır")
        XCTAssertNil(d.baslangic)
        // Decompress hızı da tek başına kapatır.
        adim(90, 0, decomp: 200_000)
        XCTAssertTrue(d.sikisiyor)
        // Sıkışma sürerken yeniden eşiği geçmek başlangıcı değiştirmez.
        adim(95, 5000)
        XCTAssertEqual(d.baslangic, 90)
    }

    func testAciklamaOlguCumlesi() {
        var d = SikismaDurumu.ilerle(SikismaDurumu(), hiz: VmHizlari(swapin: 4100, decomp: 61_000, pencere: 10), ayar: Ayarlar(), simdi: 0)
        XCTAssertEqual(d.aciklama(Ayarlar(), simdi: 0),
                       "bellek sıkışması var: swapin 4 100/sn, decompress 61 000/sn (sınır swapin 2 500, decompress 150 000)")
        d = SikismaDurumu.ilerle(d, hiz: VmHizlari(swapin: 100, pencere: 10), ayar: Ayarlar(), simdi: 10)
        XCTAssertTrue(d.aciklama(Ayarlar(), simdi: 22).hasSuffix("hızlar 12 sn'dir düşük, 30 sn'yi doldurunca kapı açılır"))
    }
}
