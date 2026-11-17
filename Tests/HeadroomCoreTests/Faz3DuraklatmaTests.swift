import XCTest
@testable import HeadroomCore

/// Faz 3: duraklatma kararı (saf fonksiyon). Sinyal gönderilmez.
final class Faz3DuraklatmaTests: XCTestCase {
    func kosan(_ id: String, baslama: Double, arkaPlan: Bool? = true, surum: Int? = 3) -> Bilet {
        var b = Bilet(id: id, sinif: "agir", komut: "go test ./\(id)", cwd: "/p", oturum: "o", oturumKimlik: "k", simdi: 0)
        b.durum = .kosuyor
        b.baslama = baslama
        b.no = 1
        b.arkaPlan = arkaPlan
        b.gozcuSurum = surum
        b.gozcuPid = surum == nil ? nil : 4242
        return b
    }

    /// Taze ölçüm (o anki); ağırsa anlık ölçüm de ağırdır.
    func sikisma(_ sikisiyor: Bool, baslangic: Double = 980, simdi: Double = 1000) -> SikismaDurumu {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari(swapin: sikisiyor ? 9000 : 100, swapout: sikisiyor ? 9000 : 0, decomp: 0, pencere: 10)
        s.sikisiyor = sikisiyor
        s.baslangic = sikisiyor ? baslangic : nil
        s.guncelleme = simdi
        return s
    }

    /// Kendiliğinden duraklatma açık ayar (kodda varsayılan kapalı).
    static var acik: Ayarlar {
        var a = Ayarlar()
        a.otomatikDuraklat = true
        return a
    }

    func karar(_ k: [Bilet], sikisiyor: Bool, baslangic: Double = 980, simdi: Double = 1000, basinc: Int = 2,
               ayar: Ayarlar = Faz3DuraklatmaTests.acik) -> [DuraklatmaEylemi] {
        Duraklatma.karar(DuraklatmaGirdisi(kosanlar: k, sikisma: sikisma(sikisiyor, baslangic: baslangic, simdi: simdi),
                                           basinc: basinc, ayar: ayar, simdi: simdi))
    }

    func duraklatilmis(_ b: Bilet, _ bas: Double, _ neden: DuraklatmaNedeni = .sikisma) -> Bilet {
        var d = b
        d.duraklatma = DuraklatmaKaydi(baslangic: bas, neden: neden, surecler: [DurdurulanSurec(pid: 1234, baslangic: 1)])
        return d
    }

    /// Kabul (c) kararı: sıkışmada iki koşan işten en son başlayan duraklatılır.
    func testSikismadaGencOlanDuraklatilir() {
        let eski = kosan("eski", baslama: 100), genc = kosan("genc", baslama: 500)
        XCTAssertEqual(karar([eski, genc], sikisiyor: true), [.duraklat(id: "genc", neden: .sikisma)])
        // Sıkışma henüz yeni (10 sn dolmadı): beklenir.
        XCTAssertEqual(karar([eski, genc], sikisiyor: true, baslangic: 995), [])
        // Kritik basınç beklemeden sayılır.
        XCTAssertEqual(karar([eski, genc], sikisiyor: false, basinc: 4), [.duraklat(id: "genc", neden: .sikisma)])
        // Sıkışma yoksa hiçbir şey.
        XCTAssertEqual(karar([eski, genc], sikisiyor: false), [])
    }

    func testTekKosanIsDuraklatilmaz() {
        XCTAssertEqual(karar([kosan("tek", baslama: 100)], sikisiyor: true), [])
        // İkiden biri zaten duraklatılmışsa kalan tek iş duraklatılmaz.
        let d = duraklatilmis(kosan("genc", baslama: 500), 985)
        XCTAssertEqual(karar([kosan("eski", baslama: 100), d], sikisiyor: true, simdi: 1100), [])
    }

    func testYalnizArkaPlanVeYonetilenIsler() {
        let eski = kosan("eski", baslama: 100)
        // En genç iş ön planda: duraklatılmaz; sıradaki genç arka plan işi seçilir.
        let onPlan = kosan("onplan", baslama: 900, arkaPlan: false)
        let orta = kosan("orta", baslama: 500)
        XCTAssertEqual(karar([eski, orta, onPlan], sikisiyor: true), [.duraklat(id: "orta", neden: .sikisma)])
        // Genç olan aday değilse aday olanların en genci (burada eski) duraklatılır.
        XCTAssertEqual(karar([eski, onPlan], sikisiyor: true), [.duraklat(id: "eski", neden: .sikisma)])
        var a = Faz3DuraklatmaTests.acik
        a.onPlanDuraklat = true
        XCTAssertEqual(karar([eski, onPlan], sikisiyor: true, ayar: a), [.duraklat(id: "onplan", neden: .sikisma)])
        // Eski gözcülü (sürüm yok) ya da arka plan bilgisi olmayan iş duraklatılmaz ama aktif sayılır.
        let eskiGozcu = kosan("x", baslama: 900, surum: nil)
        let bilgisiz = kosan("y", baslama: 800, arkaPlan: nil)
        XCTAssertEqual(karar([eskiGozcu, bilgisiz], sikisiyor: true, ayar: a), [])
        XCTAssertEqual(karar([eski, eskiGozcu], sikisiyor: true), [.duraklat(id: "eski", neden: .sikisma)])
    }

    func testSakinlesinceBirerBirerDevam() {
        let a = duraklatilmis(kosan("a", baslama: 500), 900)
        let b = duraklatilmis(kosan("b", baslama: 600), 950)
        let eski = kosan("eski", baslama: 100)
        // Sıkışma sürerken devam yok.
        XCTAssertEqual(karar([eski, a, b], sikisiyor: true, simdi: 1000), [])
        // Kapı açıldı: en uzun duran önce, tek tek.
        XCTAssertEqual(karar([eski, a, b], sikisiyor: false, simdi: 1000), [.devam(id: "a", neden: .sakinlesti)])
        var aDevam = kosan("a", baslama: 500)
        aDevam.sonDevam = 1000
        aDevam.sonDevamNeden = DevamNedeni.sakinlesti.rawValue
        XCTAssertEqual(karar([eski, aDevam, b], sikisiyor: false, simdi: 1010), [], "devam aralığı dolmadı")
        XCTAssertEqual(karar([eski, aDevam, b], sikisiyor: false, simdi: 1031), [.devam(id: "b", neden: .sakinlesti)])
    }

    /// Art arda duraklat-devam döngüsü: devamdan sonra `tekrarBekleme` boyunca kimse kendiliğinden duraklatılmaz.
    func testDevamdanSonraTekrarBekleme() {
        let eski = kosan("eski", baslama: 100)
        var genc = kosan("genc", baslama: 500)
        genc.sonDevam = 990
        genc.sonDevamNeden = DevamNedeni.sakinlesti.rawValue
        XCTAssertEqual(karar([eski, genc], sikisiyor: true, baslangic: 900, simdi: 1000), [])
        XCTAssertEqual(karar([eski, genc], sikisiyor: true, baslangic: 900, simdi: 1291), [.duraklat(id: "genc", neden: .sikisma)])
        // Elle devam ettirilen iş de korunur ama başka işin duraklatılmasını engellemez.
        genc.sonDevamNeden = DevamNedeni.elle.rawValue
        let orta = kosan("orta", baslama: 300)
        XCTAssertEqual(karar([eski, orta, genc], sikisiyor: true, baslangic: 900, simdi: 1000), [.duraklat(id: "orta", neden: .sikisma)])
    }

    func testIkinciDuraklatmaIcinGecikme() {
        let eski = kosan("eski", baslama: 100), orta = kosan("orta", baslama: 300)
        let genc = duraklatilmis(kosan("genc", baslama: 500), 995)
        XCTAssertEqual(karar([eski, orta, genc], sikisiyor: true, baslangic: 900, simdi: 1000), [])
        XCTAssertEqual(karar([eski, orta, genc], sikisiyor: true, baslangic: 900, simdi: 1006), [.duraklat(id: "orta", neden: .sikisma)])
    }

    func testEnUzunDuraklatmaDolunca() {
        let d = duraklatilmis(kosan("genc", baslama: 500), 300)
        let k = karar([kosan("eski", baslama: 100), d], sikisiyor: true, baslangic: 200, simdi: 901)
        XCTAssertEqual(k, [.devam(id: "genc", neden: .sureDoldu)])
        var a = Faz3DuraklatmaTests.acik
        a.enUzunDuraklatma = 0
        XCTAssertEqual(karar([kosan("eski", baslama: 100), d], sikisiyor: true, baslangic: 200, simdi: 5000, ayar: a), [])
    }

    func testElleIstekler() {
        var b = kosan("b", baslama: 100)
        b.duraklatIstek = true
        XCTAssertEqual(karar([b], sikisiyor: false), [.duraklat(id: "b", neden: .elle)])
        var d = duraklatilmis(kosan("d", baslama: 100), 900, .elle)
        // Elle duraklatılan iş sıkışma geçince kendiliğinden devam etmez.
        XCTAssertEqual(karar([d], sikisiyor: false), [])
        d.duraklatIstek = false
        XCTAssertEqual(karar([d], sikisiyor: true), [.devam(id: "d", neden: .elle)])
        // Elle duraklatılan iş süre dolunca da durur.
        let uzun = duraklatilmis(kosan("u", baslama: 100), 0, .elle)
        XCTAssertEqual(karar([uzun], sikisiyor: false, simdi: 100_000), [])
    }

    func testKapatilincaDevam() {
        let oto = duraklatilmis(kosan("o", baslama: 500), 990)
        let elle = duraklatilmis(kosan("e", baslama: 400), 990, .elle)
        var a = Faz3DuraklatmaTests.acik
        a.otomatikDuraklat = false
        XCTAssertEqual(karar([oto, elle, kosan("x", baslama: 1)], sikisiyor: true, ayar: a), [.devam(id: "o", neden: .kapatildi)])
        a.etkin = false
        XCTAssertEqual(Set(karar([oto, elle], sikisiyor: true, ayar: a).map(\.id)), ["o", "e"])
    }
}
