import XCTest
@testable import HeadroomCore

/// Faz 3: çok büyük iş onayı, "bu Mac'te koşmayan komutlar", yeni ayarların geriye uyumu, durum cümlesi.
final class Faz3KararTests: XCTestCase {
    func olcum(oda: Int) -> KabulOlcumu {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari(swapin: 100, decomp: 20_000, pencere: 10)
        return KabulOlcumu(odaMB: oda, ramMB: 16384, islemciKullanici: 20, sikisma: s, basinc: 2)
    }

    func bilet(_ id: String, _ komut: String, tahmin: Int, durum: BiletDurum = .bekliyor, sira: Double = 0) -> Bilet {
        var b = Bilet(id: id, sinif: "agir", komut: komut, cwd: "/p", oturum: "o", oturumKimlik: "k", simdi: 1000 + sira)
        b.durum = durum
        b.tahminMB = tahmin
        b.no = Int(sira) + 1
        if durum == .kosuyor { b.baslama = 900 }
        return b
    }

    func karar(_ id: String, kosan: [Bilet] = [], bekleyen: [Bilet], oda: Int, ayar: Ayarlar = Ayarlar()) -> KararAyrinti {
        Kuyruk.kararAyrintili(id: id, kosanlar: kosan, bekleyenler: bekleyen, ayarlar: ayar, olcum: olcum(oda: oda),
                              simdi: 1000, sonBaslatma: 0)
    }

    // MARK: Çok büyük iş

    func testCokBuyukOlcutu() {
        let a = Ayarlar()
        // 5 GB oda: 8 GB çok büyük (oran ve fark), 6 GB değil (6 < 6,25 ve fark 1 GB).
        XCTAssertTrue(a.cokBuyuk(istekMB: 8192, odaMB: 5120, ramMB: 16384))
        XCTAssertFalse(a.cokBuyuk(istekMB: 6144, odaMB: 5120, ramMB: 16384))
        // 5,5 GB oda, 6 GB iş: odayı az aşıyor.
        XCTAssertFalse(a.cokBuyuk(istekMB: 6144, odaMB: 5632, ramMB: 16384))
        // Küçük odada oran tutar (1 GB oda, 1,5 GB iş: fark 0,5 GB ama oran 1,5).
        XCTAssertTrue(a.cokBuyuk(istekMB: 1536, odaMB: 1024, ramMB: 16384))
        // Büyük odada fark tutar (10 GB oda, 12 GB iş: oran 1,2 ama fark 2 GB).
        XCTAssertTrue(a.cokBuyuk(istekMB: 12288, odaMB: 10240, ramMB: 32768))
        // Bütçeye sığan iş hiçbir zaman çok büyük değil.
        XCTAssertFalse(a.cokBuyuk(istekMB: 4000, odaMB: 5120, ramMB: 16384))
        var kapali = a
        kapali.cokBuyukOran = 0
        kapali.cokBuyukFarkMB = 0
        XCTAssertFalse(kapali.cokBuyuk(istekMB: 8192, odaMB: 5120, ramMB: 16384))
    }

    /// Kabul (a): oda 5 GB iken 8 GB'lık iş kuyruk boşken de başlamaz; onaylanınca tek başına başlar; 6 GB başlar.
    func testCokBuyukIsOnayBekler() {
        var b = bilet("b", "pnpm vue-tsc --noEmit", tahmin: 8192)
        let k = karar("b", bekleyen: [b], oda: 5120)
        XCTAssertEqual(k.tur, .onay)
        guard case .bekle(let neden, _) = k.karar else { return XCTFail() }
        XCTAssertTrue(neden.hasPrefix("8,0 GB istiyor; kuyruk boşken bu Mac'te 5,0 GB çalışma odası var, iş bu makineye sığmıyor"), neden)
        XCTAssertTrue(neden.contains("`headroom baslat A1`"), neden)
        b.onay = true
        XCTAssertEqual(karar("b", bekleyen: [b], oda: 5120).karar, .basla(acKalma: false))
        // Onaylı iş de başka iş koşarken başlamaz (tek başına kuralı).
        let kosan = bilet("k", "go test ./x", tahmin: 500, durum: .kosuyor)
        XCTAssertEqual(karar("b", kosan: [kosan], bekleyen: [b], oda: 4600).tur, .buyukIs)
        XCTAssertEqual(karar("c", bekleyen: [bilet("c", "go vet ./...", tahmin: 6144)], oda: 5120).karar, .basla(acKalma: false))
    }

    func testOnayBekleyenArkasindakininOnunuKesmez() {
        var buyuk = bilet("b", "pnpm vue-tsc --noEmit", tahmin: 8192)
        buyuk.olusturma = 0 // çok uzun beklemiş olsa da
        let kucuk = bilet("y", "go vet ./...", tahmin: 500, sira: 2)
        XCTAssertEqual(karar("y", bekleyen: [buyuk, kucuk], oda: 5120).karar, .basla(acKalma: false))
    }

    /// Koşan işler bitince oda büyüyecekse iş çok büyük sayılmaz, bellek bekler.
    func testKosanlarinYeriOdayaSayilir() {
        var kosan = bilet("k", "go test ./x", tahmin: 3000, durum: .kosuyor)
        kosan.canliMB = 3000
        let k = karar("b", kosan: [kosan], bekleyen: [bilet("b", "pnpm vue-tsc", tahmin: 7168)], oda: 5120)
        XCTAssertEqual(k.tur, .buyukIs)
    }

    // MARK: Bu Mac'te koşmayan komutlar

    func testRetKuraliEslesmesi() {
        let k = [RetKurali(komut: "vue-tsc", mesaj: "m")]
        for komut in ["vue-tsc --noEmit", "pnpm exec vue-tsc -b", "cd /p && npx vue-tsc", "./node_modules/.bin/vue-tsc",
                      "node node_modules/vue-tsc/bin/vue-tsc.js --noEmit", "env A=1 timeout 600 pnpm exec vue-tsc",
                      "NODE_OPTIONS=--max-old-space-size=8192 vue-tsc", "echo a && vue-tsc 2>&1 | tail -5"] {
            XCTAssertNotNil(Siniflandirici.retKurali(komut: komut, cwd: "/tmp", kurallar: k), komut)
        }
        for komut in ["echo vue-tsc", "vue-tscx", "grep 'vue-tsc' a.txt", "tsc -b", "pnpm typecheck"] {
            XCTAssertNil(Siniflandirici.retKurali(komut: komut, cwd: "/tmp", kurallar: k), komut)
        }
        // Çok kelimeli kural ve boş liste.
        XCTAssertNotNil(Siniflandirici.retKurali(komut: "pnpm   test:e2e --x", cwd: "/", kurallar: [RetKurali(komut: "pnpm test:e2e", mesaj: "")]))
        XCTAssertNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: "/", kurallar: []))
    }

    /// Kural yalnız verilen projede geçerli; worktree ana depoya bağlanır.
    func testRetKuraliProjeKoku() throws {
        let fm = FileManager.default
        let kok = fm.temporaryDirectory.appendingPathComponent("headroom-ret-\(getpid())").path
        defer { try? fm.removeItem(atPath: kok) }
        let ana = kok + "/ana", wt = kok + "/wt", baska = kok + "/baska"
        try fm.createDirectory(atPath: ana + "/.git/worktrees/wt", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: ana + "/alt", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: wt, withIntermediateDirectories: true)
        try "gitdir: \(ana)/.git/worktrees/wt\n".write(toFile: wt + "/.git", atomically: true, encoding: .utf8)
        try fm.createDirectory(atPath: baska + "/.git", withIntermediateDirectories: true)
        let k = [RetKurali(komut: "vue-tsc", kok: ana, mesaj: "m")]
        XCTAssertNotNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: ana, kurallar: k))
        XCTAssertNotNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: ana + "/alt", kurallar: k))
        XCTAssertNotNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: wt, kurallar: k), "worktree ana depoya bağlanır")
        XCTAssertNotNil(Siniflandirici.retKurali(komut: "cd \(ana) && vue-tsc", cwd: baska, kurallar: k))
        XCTAssertNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: baska, kurallar: k))
        XCTAssertNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: kok + "/anax", kurallar: k), "önek ama başka klasör")
        // Kuralın kökü worktree olarak verildiyse de ana depoya çözülür.
        XCTAssertNotNil(Siniflandirici.retKurali(komut: "vue-tsc", cwd: ana, kurallar: [RetKurali(komut: "vue-tsc", kok: wt, mesaj: "")]))
    }

    func testEkKomutlarYolVeNodeBiciminiTanir() {
        var a = Ayarlar()
        a.ekKomutlar = ["agir": ["deno test"], "tarayici": ["cypress"]]
        XCTAssertEqual(Siniflandirici.sinif(komut: "env X=1 deno test -A", cwd: "/", ayarlar: a), "agir")
        XCTAssertEqual(Siniflandirici.sinif(komut: "node node_modules/cypress/bin/cypress run", cwd: "/", ayarlar: a), "tarayici")
        XCTAssertEqual(Siniflandirici.sinif(komut: "./node_modules/.bin/cypress run", cwd: "/", ayarlar: a), "tarayici")
    }

    // MARK: Ayarlar ve durum cümlesi

    func testEskiAyarDosyasiVarsayilanAlir() throws {
        let eski = #"{"etkin": true, "toplam": 3, "ekKomutlar": {}}"#
        let a = try JSONDecoder().decode(Ayarlar.self, from: Data(eski.utf8))
        XCTAssertEqual(a.cokBuyukOran, 1.25)
        XCTAssertEqual(a.cokBuyukFarkMB, 1536)
        XCTAssertEqual(a.retKurallari, [])
        XCTAssertFalse(a.otomatikDuraklat, "sürüm 2: kalibre edilene kadar kapalı")
        XCTAssertFalse(a.onPlanDuraklat)
        let yeni = #"{"retKurallari": [{"komut": "vue-tsc", "mesaj": "PR'da koşar"}], "otomatikDuraklat": false}"#
        let b = try JSONDecoder().decode(Ayarlar.self, from: Data(yeni.utf8))
        XCTAssertEqual(b.retKurallari, [RetKurali(komut: "vue-tsc", mesaj: "PR'da koşar")])
        XCTAssertFalse(b.otomatikDuraklat)
        // Bozuk kural listesi bütün ayarları bozmaz.
        let bozuk = #"{"retKurallari": [{"x": 1}], "toplam": 5}"#
        XCTAssertEqual(try JSONDecoder().decode(Ayarlar.self, from: Data(bozuk.utf8)).toplam, 5)
    }

    func testDurumCumlesiYeniHaller() {
        var g = DurumGirdisi()
        g.kosan = 0
        g.bosMB = 5120
        g.bekleyen = 1
        g.onayBekleyen = 1
        g.onayAd = "vue-tsc"
        g.onayIstekMB = 8192
        g.onayOdaMB = 5120
        let c = DurumCumlesi.hesapla(g)
        XCTAssertEqual(c.baslik, "Bir iş onayını bekliyor")
        XCTAssertEqual(c.seviye, .uyari)
        XCTAssertTrue(c.olgu.hasPrefix("vue-tsc 8 GB istiyor, bu Mac'te 5 GB yer var") || c.olgu.hasPrefix("vue-tsc 8,0 GB istiyor"), c.olgu)

        var s = DurumGirdisi()
        s.kosan = 2
        s.sikisiyor = true
        s.duraklatilan = 1
        s.otomatikDuraklatilan = 1
        XCTAssertEqual(DurumCumlesi.hesapla(s), DurumCumlesi(.kotu, "Bellek sıkıştı, bir iş duraklatıldı",
                                                             "2 iş koşuyor · sakinleşince duraklatılan iş devam eder"))
        s.sikisiyor = false
        s.otomatikDuraklatilan = 0
        XCTAssertEqual(DurumCumlesi.hesapla(s).baslik, "Bir iş duraklatıldı")

        var b = BeklemeGirdisi()
        b.tur = .onay
        b.istekMB = 8192
        b.odaMB = 5120
        XCTAssertTrue(BeklemeCumlesi.kisa(b).hasPrefix("Onay bekliyor: "))
        XCTAssertEqual(BeklemeCumlesi.baslik(.onay), "Onay bekliyor")
    }
}
