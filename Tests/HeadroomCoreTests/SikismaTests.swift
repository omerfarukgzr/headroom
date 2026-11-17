import XCTest
@testable import HeadroomCore

/// İki kademeli bellek kapısı (`SikismaDurumu.ilerle`). Diziler 17 Kas 2026'da bu Mac'te ölçülmüş gerçek hızlardır
/// (swapin, swapout, decompress; sayfa/sn, 10 sn'lik pencere).
final class SikismaTests: XCTestCase {
    typealias Olcum = (swapin: Double, swapout: Double, decomp: Double)

    func ornek(_ t: Double, swapin: UInt64, decomp: UInt64 = 0) -> VmOrnek {
        VmOrnek(zaman: t, swapin: swapin, swapout: 0, decomp: decomp, comp: 0)
    }

    /// Diziyi `adim` sn arayla işler; her ölçümden sonraki kademeyi döndürür.
    func isle(_ d: inout SikismaDurumu, _ dizi: [Olcum], bas: Double, adim: Double = 1, ayar: Ayarlar = Ayarlar())
        -> [BaskiSeviyesi] {
        dizi.enumerated().map { i, o in
            d = SikismaDurumu.ilerle(d, hiz: VmHizlari(swapin: o.swapin, swapout: o.swapout, decomp: o.decomp, pencere: 10),
                                     ayar: ayar, simdi: bas + Double(i) * adim)
            return d.kademe
        }
    }

    func gecisSayisi(_ k: [BaskiSeviyesi]) -> Int { zip(k, k.dropFirst()).filter { $0 != $1 }.count }

    /// olcum.jsonl 17:28–17:37: sistem payı %15–28, Mac rahat. Eski kapı bu dakikalarda kapalıydı.
    static let rahat: [Olcum] = [(531, 0, 40034), (557, 0, 42376), (552, 0, 51846), (1333, 0, 44659), (325, 0, 48127),
                                 (286, 0, 49561)]
    /// olcum.jsonl 17:02–17:09: sistem payı %50–59, gerçek sıkışma.
    static let zorlanan: [Olcum] = [(7658, 4220, 103_842), (7188, 9703, 100_027), (12462, 12649, 115_809),
                                    (5067, 9999, 97008), (14492, 14850, 114_446)]
    /// olcum.jsonl 15:27–15:38: sıkışma arada hafife inen dakikalarla.
    static let inisli: [Olcum] = [(8648, 10487, 69284), (8469, 8418, 89866), (2683, 4523, 77629), (2372, 2818, 106_014)]
    /// makine.json, 17:37 civarı saniye saniye: swapin 2 500'ü 10 sn kadar aşıp iniyor; ağır sınıra hiç varmıyor.
    static let sicramali: [Olcum] = [
        (326, 617, 59112), (319, 565, 56565), (357, 707, 58063), (531, 1169, 57571), (1205, 2454, 48173),
        (1187, 1901, 49059), (1195, 1900, 56433), (1199, 2715, 60386), (1001, 2885, 63805), (245, 1654, 59618),
        (277, 1657, 57904), (718, 1657, 56290), (710, 1170, 58853), (725, 3008, 54124), (720, 4225, 61153),
        (731, 4593, 60911), (860, 5018, 60857), (1116, 5839, 57689), (2647, 3355, 58335), (2487, 3025, 57877),
        (2795, 3956, 57114), (3314, 4448, 58469), (3621, 4587, 61271), (3331, 4169, 59576), (3133, 4134, 62685),
        (2878, 3941, 63644), (2921, 3057, 67874), (2679, 2782, 67645), (1380, 3031, 64994), (1278, 2760, 61784),
        (1197, 2781, 61553),
    ]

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

    func testAnlikKademe() {
        let a = Ayarlar()
        XCTAssertEqual(a.anlikKademe(VmHizlari(swapin: 2400, decomp: 79000)), .sakin)
        XCTAssertEqual(a.anlikKademe(VmHizlari(swapin: 2600)), .zorlaniyor)
        XCTAssertEqual(a.anlikKademe(VmHizlari(decomp: 81000)), .zorlaniyor)
        // swapin tek başına ağır değildir; swapout da yüksek olmalı.
        XCTAssertEqual(a.anlikKademe(VmHizlari(swapin: 9000, swapout: 1000)), .zorlaniyor)
        XCTAssertEqual(a.anlikKademe(VmHizlari(swapin: 4100, swapout: 2100)), .sikisti)
        XCTAssertEqual(a.anlikKademe(VmHizlari(decomp: 100_001)), .sikisti)
        // Bugünkü rahat dakikaların hepsi sakin.
        XCTAssertEqual(Set(Self.rahat.map { a.anlikKademe(VmHizlari(swapin: $0.0, swapout: $0.1, decomp: $0.2)) }), [.sakin])
    }

    /// Kabul (c): 17:28'deki gibi rahat ölçümler gelince ağır kapı 20 sn içinde açılır (sakinSure 15).
    func testRahatOlcumdeKapi20SnIcindeAcilir() {
        var d = SikismaDurumu()
        _ = isle(&d, Self.zorlanan, bas: 0, adim: 5)
        XCTAssertEqual(d.kademe, .sikisti)
        let son = 20.0
        let k = isle(&d, Array(repeating: Self.rahat[0], count: 25), bas: son + 1)
        let acilis = k.firstIndex(of: .sakin).map { Double($0) + 1 }
        XCTAssertNotNil(acilis)
        XCTAssertLessThanOrEqual(acilis!, 20, "son sıkışma ölçümünden sonra en geç 20 sn")
        XCTAssertEqual(acilis, 16, "ilk rahat ölçümden 15 sn sonra")
        XCTAssertFalse(k.contains(.zorlaniyor), "rahat ölçümler hafif kademeye de takılmaz")
        // Gerçek rahat dakikalar sırayla gelse de aynı.
        var e = SikismaDurumu()
        _ = isle(&e, Self.zorlanan, bas: 0, adim: 5)
        let dakikalar = isle(&e, Self.rahat, bas: 21, adim: 4)
        XCTAssertEqual(dakikalar.last, .sakin)
    }

    /// Zorlanma sürerken (arada hafife inen dakikalar olsa da) kapı açılıp kapanmaz.
    func testZorlanmaSurerkenTitremez() {
        var d = SikismaDurumu()
        let k = isle(&d, Self.zorlanan + Self.inisli + Self.zorlanan, bas: 0, adim: 5)
        XCTAssertEqual(Set(k), [.sikisti])
        XCTAssertEqual(d.baslangic, 0, "başlangıç değişmez")
    }

    /// Sıçramalı gerçek dizi: hiçbir an ağır değildir; swapin 2 500'ü aşınca hafif olur, kapı (ağır) hep açıktır.
    /// Hafif kademe sıçrama boyunca tek parça kalır, sonra 15 sn sakinlikle düşer; titremez.
    func testSicramaliDizi() {
        var d = SikismaDurumu()
        let k = isle(&d, Self.sicramali + Array(repeating: Self.sicramali[0], count: 16), bas: 0)
        XCTAssertFalse(k.contains(.sikisti))
        XCTAssertTrue(k.contains(.zorlaniyor))
        XCTAssertEqual(gecisSayisi(k), 2, "sakin → zorlanıyor → sakin, arada gidip gelme yok")
        XCTAssertEqual(k.last, .sakin)
    }

    /// Eski kapının hatası: açılma bandına (ör. decompress 60–80 bin) giren tek ölçüm sayacı sıfırlardı.
    /// Artık yalnız aynı kademeye çıkan ölçüm sıfırlar; alt kademedeki ölçüm ağırın inişini durdurmaz.
    func testBantIcindekiOlcumSayaciSifirlamaz() {
        var d = SikismaDurumu()
        _ = isle(&d, [Self.zorlanan[0]], bas: 0)
        var k = isle(&d, Array(repeating: (557, 0, 42376), count: 8), bas: 1)
        k += isle(&d, [(2600, 0, 70000)], bas: 9)  // hafif ölçüm: ağırın sayacı işlemeye devam eder
        k += isle(&d, Array(repeating: (557, 0, 42376), count: 10), bas: 10)
        XCTAssertEqual(k[15], .zorlaniyor, "ilk sakin ölçümden 15 sn sonra ağırdan hafife iner")
        XCTAssertEqual(k.last, .zorlaniyor, "hafifin sayacı hafif ölçümle (9. sn) baştan başladı")
        _ = isle(&d, Array(repeating: (557, 0, 42376), count: 6), bas: 20)
        XCTAssertEqual(d.kademe, .sakin)
        // Ağıra yeniden çıkan ölçüm ağırın sayacını sıfırlar.
        _ = isle(&d, [Self.zorlanan[0]], bas: 30)
        _ = isle(&d, Array(repeating: (557, 0, 42376), count: 10), bas: 31)
        _ = isle(&d, [Self.zorlanan[0]], bas: 41)
        XCTAssertNil(d.sakinSiden)
        XCTAssertEqual(d.baslangic, 30)
        XCTAssertEqual(isle(&d, Array(repeating: (557, 0, 42376), count: 15), bas: 42).last, .sikisti)
    }

    func testAgirdanSakineDogrudanIner() {
        var d = SikismaDurumu()
        _ = isle(&d, [Self.zorlanan[0]], bas: 0)
        XCTAssertEqual(d.zorlanmaBaslangic, 0)
        let k = isle(&d, Array(repeating: Self.rahat[0], count: 16), bas: 1)
        XCTAssertEqual(k.last, .sakin, "hafif ölçüm olmadıysa iki sayaç birlikte dolar")
        XCTAssertNil(d.zorlanmaBaslangic)
        XCTAssertNil(d.zorlanmaSakinSiden)
    }

    func testEskiDurumDosyasiOkunur() throws {
        let eski = #"{"sikisiyor":true,"baslangic":100,"sakinSiden":120,"guncelleme":130,"hizlar":{"swapin":9000,"swapout":0,"decomp":0,"comp":0,"pencere":10}}"#
        let d = try JSONDecoder().decode(SikismaDurumu.self, from: Data(eski.utf8))
        XCTAssertEqual(d.kademe, .sikisti)
        XCTAssertTrue(d.sikisiyor)
        XCTAssertEqual(d.sakinSiden, 120)
        // Yazılan dosyada eski okuyucular için `sikisiyor` da var.
        let yeni = try JSONSerialization.jsonObject(with: JSONEncoder().encode(d)) as? [String: Any]
        XCTAssertEqual(yeni?["sikisiyor"] as? Bool, true)
        XCTAssertEqual(yeni?["kademe"] as? String, "sikisti")
        XCTAssertEqual(try JSONDecoder().decode(SikismaDurumu.self, from: JSONEncoder().encode(d)), d)
    }

    func testAciklamaOlguCumlesi() {
        let a = Ayarlar()
        var d = SikismaDurumu.ilerle(SikismaDurumu(), hiz: VmHizlari(swapin: 4100, swapout: 2500, decomp: 61_000, pencere: 10),
                                     ayar: a, simdi: 0)
        XCTAssertEqual(d.aciklama(a, simdi: 0),
                       "bellek sıkışması var: swapin 4 100/sn, swapout 2 500/sn, decompress 61 000/sn (sıkışma sınırı swapin "
                       + "4 000 ile swapout 2 000 birlikte ya da decompress 100 000); yeni iş başlamıyor")
        d = SikismaDurumu.ilerle(d, hiz: VmHizlari(swapin: 100, pencere: 10), ayar: a, simdi: 10)
        XCTAssertTrue(d.aciklama(a, simdi: 22).hasSuffix("hızlar 12 sn'dir sınırın altında, 15 sn'yi doldurunca seviye düşer"),
                      d.aciklama(a, simdi: 22))
        XCTAssertEqual(d.kalan(a, simdi: 22), 3)
        let z = SikismaDurumu.ilerle(SikismaDurumu(), hiz: VmHizlari(swapin: 2600, pencere: 10), ayar: a, simdi: 0)
        XCTAssertTrue(z.aciklama(a, simdi: 0).hasPrefix("bellek zorlanıyor: swapin 2 600/sn"), z.aciklama(a, simdi: 0))
        XCTAssertTrue(z.aciklama(a, simdi: 0).hasSuffix("işler tek tek başlıyor, en çok 2,0 GB isteyenler"), z.aciklama(a, simdi: 0))
    }
}
