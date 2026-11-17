import XCTest
@testable import HeadroomCore

/// Faz 2: aynı iş tekilleştirme, bitiş sınıflandırma, soğuma, ajana mesaj, sahipsiz biletler, projeler.
final class Faz2Tests: XCTestCase {
    func olcum() -> KabulOlcumu {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari(swapin: 100, decomp: 20_000, pencere: 10)
        return KabulOlcumu(odaMB: 9000, ramMB: 16384, islemciKullanici: 20, sikisma: s, basinc: 2)
    }

    func bilet(_ id: String, _ komut: String, cwd: String = "/p", oturum: String = "k", durum: BiletDurum = .bekliyor,
               sira: Double = 0, tahmin: Int = 1000) -> Bilet {
        var b = Bilet(id: id, sinif: "agir", komut: komut, cwd: cwd, oturum: "ad-\(oturum)", oturumKimlik: oturum, simdi: 1000 + sira)
        b.durum = durum
        b.tahminMB = tahmin
        b.no = Int(sira) + 1
        if durum == .kosuyor { b.baslama = 1000 - 180 }
        return b
    }

    func karar(_ id: String, kosan: [Bilet] = [], bekleyen: [Bilet], ayar: Ayarlar = Ayarlar()) -> KararAyrinti {
        Kuyruk.kararAyrintili(id: id, kosanlar: kosan, bekleyenler: bekleyen, ayarlar: ayar, olcum: olcum(),
                              simdi: 1000, sonBaslatma: 0)
    }

    // MARK: Aynı iş

    func testAyniIsAnahtariHeapVeOrtamiYokSayar() {
        let a = bilet("a", "pnpm vue-tsc --noEmit")
        XCTAssertEqual(a.isAnahtari, bilet("b", "NODE_OPTIONS=--max-old-space-size=8192 pnpm vue-tsc --noEmit").isAnahtari)
        XCTAssertEqual(a.isAnahtari, bilet("b", "cd /p && pnpm vue-tsc --noEmit 2>&1 | tail -20", cwd: "/baska").isAnahtari)
        // Başka worktree başka koddur: aynı iş sayılmaz.
        XCTAssertNotEqual(a.isAnahtari, bilet("b", "pnpm vue-tsc --noEmit", cwd: "/p-wt2").isAnahtari)
        XCTAssertNotEqual(a.isAnahtari, bilet("b", "pnpm vue-tsc -b").isAnahtari)
    }

    /// Kabul (a): aynı anahtarlı ikinci iş (heap bayrağı farklı) birincisi koşarken başlamaz; oturum fark etmez.
    func testAyniIsKosarkenIkincisiBekler() {
        let kosan = bilet("k", "pnpm vue-tsc --noEmit", durum: .kosuyor, sira: 533)
        for oturum in ["k", "baska"] {
            let ikinci = bilet("b", "NODE_OPTIONS=--max-old-space-size=8192 pnpm vue-tsc --noEmit", oturum: oturum, sira: 10)
            let k = karar("b", kosan: [kosan], bekleyen: [ikinci])
            XCTAssertEqual(k.tur, .ayniIs)
            guard case .bekle(let neden, _) = k.karar else { return XCTFail() }
            XCTAssertTrue(neden.hasPrefix("aynı iş zaten koşuyor: A534, 3 dakikadır"), neden)
            XCTAssertTrue(neden.contains(oturum == "k" ? "bu oturumdan" : "ad-k oturumundan"), neden)
        }
        // Koşan bitince normal kurallarla başlar.
        XCTAssertEqual(karar("b", bekleyen: [bilet("b", "pnpm vue-tsc --noEmit")]).karar, .basla(acKalma: false))
    }

    func testAyniIsiBekleyenArkasindakininOnunuKesmez() {
        let kosan = bilet("k", "go test ./x", durum: .kosuyor)
        let bekleyen = [bilet("d", "go test ./x", sira: 1), bilet("y", "go vet ./...", sira: 2)]
        XCTAssertEqual(karar("y", kosan: [kosan], bekleyen: bekleyen).karar, .basla(acKalma: false))
    }

    // MARK: Soğuma kararı

    func testSogumadakiIsBeklerKaldirilincaBaslar() {
        var b = bilet("s", "pnpm exec tsc -b")
        b.sogumaSonu = 1000 + 250
        let k = karar("s", bekleyen: [b])
        XCTAssertEqual(k.tur, .soguma)
        guard case .bekle(let neden, _) = k.karar else { return XCTFail() }
        XCTAssertTrue(neden.contains("2 kez bellek yüzünden sonlandı"), neden)
        XCTAssertTrue(neden.contains("headroom baslat A1"), neden)
        // Arkasındaki iş beklemez.
        XCTAssertEqual(karar("y", bekleyen: [b, bilet("y", "go vet ./...", sira: 2)]).karar, .basla(acKalma: false))
        // Elle kaldırılınca başlar; soğuma süresi geçmişse de.
        b.sogumaAtla = true
        XCTAssertEqual(karar("s", bekleyen: [b]).karar, .basla(acKalma: false))
        b.sogumaAtla = nil
        b.sogumaSonu = 999
        XCTAssertEqual(karar("s", bekleyen: [b]).karar, .basla(acKalma: false))
    }

    // MARK: Bitiş sınıflandırma

    func sinifla(_ cikis: Int32?, sinyal: Int32? = nil, tepe: Int? = 3000, tahmin: Int = 2000, butce: Int? = 6000,
                 sikisma: Bool = false) -> BitisKarari {
        Bitis.siniflandir(BitisOlgusu(cikis: cikis, sinyal: sinyal, tepeMB: tepe, tahminMB: tahmin, butceMB: butce, sikisma: sikisma))
    }

    func testBitisSiniflandirma() {
        XCTAssertEqual(sinifla(0).tur, .basarili)
        XCTAssertEqual(sinifla(1).tur, .hata)
        XCTAssertEqual(sinifla(nil).tur, .bilinmiyor)
        // Sinyalsiz hata sıkışmada da hatadır: kodun kendi hatası gizlenmez.
        XCTAssertEqual(sinifla(3, sikisma: true).tur, .hata)
        // Bugünkü olay: sıkışma sürerken öldürüldü.
        let k = sinifla(137, tepe: 7475, sikisma: true)
        XCTAssertEqual(k.tur, .bellek)
        XCTAssertEqual(k.sinyal, 9)
        XCTAssertTrue(k.sigmaz)
        XCTAssertTrue(k.gerekce?.contains("bütçeyi (5,9 GB) aştı") == true, k.gerekce ?? "")
        // Kabuğun kendisi sinyalle öldü, tepe bütçeyi aştı.
        XCTAssertEqual(sinifla(143, sinyal: 15, tepe: 6500).tur, .bellek)
        // SIGKILL, tahmin aşıldı ama bütçe aşılmadı: bellek kaynaklı, "sığmaz" denmez.
        let t = sinifla(137, tepe: 2500)
        XCTAssertEqual(t.tur, .bellek)
        XCTAssertFalse(t.sigmaz)
        // SIGKILL, tahmin içinde, sıkışma yok: yalnız sinyal.
        XCTAssertEqual(sinifla(137, tepe: 1500).tur, .sinyal)
        // SIGINT insandan gelir: tahmin aşımı tek başına bellek saymaz; sıkışma sayar.
        XCTAssertEqual(sinifla(130, tepe: 2500).tur, .sinyal)
        XCTAssertEqual(sinifla(130, tepe: 2500, sikisma: true).tur, .bellek)
        // V8 heap sınırı (SIGABRT, 134) sıkışmada bellek kaynaklı.
        XCTAssertEqual(sinifla(134, tepe: 1500, sikisma: true).tur, .bellek)
        // Tepe ölçülemediyse (gözcü aç kaldı) sıkışma yine yeter.
        XCTAssertEqual(sinifla(137, tepe: nil, sikisma: true).tur, .bellek)
        // Bilinmeyen sinyal (ör. SIGSEGV, 139) bellek sayılmaz.
        XCTAssertEqual(sinifla(139, sikisma: true).tur, .sinyal)
    }

    // MARK: Soğuma hesabı

    func kayit(_ zaman: Double, _ bellek: Bool?) -> BellekKaydi {
        BellekKaydi(tepeMB: 7000, sure: 100, zaman: zaman, cikis: 137, bellek: bellek, fis: "A\(Int(zaman))")
    }

    /// Kabul (c): 10 dk içinde iki bellek kaynaklı bitişten sonra üçüncü deneme soğuma bekler.
    func testSogumaHesabi() {
        let a = Ayarlar()
        let iki = [kayit(1000, true), kayit(1400, true)]
        let s = Bitis.soguma(iki, ayar: a, simdi: 1500)
        XCTAssertEqual(s?.son, 1700)
        XCTAssertEqual(s?.bitisler.count, 2)
        XCTAssertNil(Bitis.soguma(iki, ayar: a, simdi: 1700))
        XCTAssertNil(Bitis.soguma([kayit(1000, true)], ayar: a, simdi: 1100), "tek bitiş yetmez")
        XCTAssertNil(Bitis.soguma([kayit(1000, true), kayit(1700, true)], ayar: a, simdi: 1800), "10 dk'dan seyrek")
        XCTAssertNil(Bitis.soguma([kayit(1000, true), kayit(1200, false), kayit(1400, true)], ayar: a, simdi: 1500),
                     "arada başarılı koşu sayacı sıfırlar")
        XCTAssertNotNil(Bitis.soguma([kayit(1000, true), kayit(1200, nil), kayit(1400, true)], ayar: a, simdi: 1500),
                        "nasıl bittiği bilinmeyen kayıt sayılmaz")
        var kapali = a
        kapali.sogumaSuresi = 0
        XCTAssertNil(Bitis.soguma(iki, ayar: kapali, simdi: 1500))
    }

    // MARK: Mesaj

    func testBellekMesajiOlguCumlesi() {
        let k = sinifla(137, tepe: 7475, sikisma: true)
        let g = BellekMesajiGirdisi(fis: "A534", sure: 1680, karar: k, cikis: 137, tepeMB: 7475, butceMB: 6000, bosMB: 4100,
                                    odaMB: 4100, sonrakiTahminMB: 8970, soguma: nil)
        let m = Bitis.bellekMesaji(g, ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(m.hasPrefix("headroom: A534 bellek yüzünden sonlandı (SIGKILL, çıkış kodu 137, 28 dk sonra). Hata kodda değil:"), m)
        XCTAssertTrue(m.contains("Tepe ayak izi 7,3 GB"), m)
        XCTAssertTrue(m.contains("şu an 4,0 GB yer var"), m)
        XCTAssertTrue(m.contains("daha büyük heap ile de bu belleğe sığmaz"), m)
        XCTAssertTrue(m.contains("8,8 GB ayırır"), m)
        XCTAssertFalse(m.contains("ASLA"))
        let s = Soguma(son: 300, bitisler: [kayit(-200, true), kayit(0, true)])
        var g2 = g
        g2.soguma = s
        let m2 = Bitis.bellekMesaji(g2, ayar: Ayarlar(), simdi: 0)
        XCTAssertTrue(m2.contains("5 dk soğuma bekletir"), m2)
        XCTAssertTrue(m2.contains("headroom baslat"), m2)
    }

    // MARK: Geriye uyum

    func testEskiBiletVeAyarlarCozulur() throws {
        let eski = #"{"id":"e","sinif":"agir","komut":"go test","cwd":"/","oturum":"o","oturumKimlik":"s","durum":"yeni","olusturma":1,"sira":1,"sonGorulme":1}"#
        let b = try JSONDecoder().decode(Bilet.self, from: Data(eski.utf8))
        XCTAssertFalse(b.sahiplenildi)
        XCTAssertNil(b.sogumaSonu)
        let a = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"toplam": 4}"#.utf8))
        XCTAssertEqual(a.toplam, 4)
        XCTAssertEqual(a.sogumaSayisi, 2)
        XCTAssertEqual(a.sogumaPenceresi, 600)
        XCTAssertEqual(a.sogumaSuresi, 300)
        XCTAssertEqual(a.sahipsizSure, 60)
        XCTAssertTrue(a.cikisYakala)
        let k = try JSONDecoder().decode(BellekKaydi.self, from: Data(#"{"tepeMB":10,"sure":1,"zaman":2}"#.utf8))
        XCTAssertNil(k.bellek)
    }

    // MARK: Sahipsiz biletler

    /// Kabul (d): sahiplenilmemiş bilet rezerve görünmez; süre dolunca kaldırılır, geç gelen `headroom al` geri alır.
    func testSahipsizBiletRezerveGorunmez() throws {
        let dizin = NSTemporaryDirectory() + "headroom-test-\(UUID().uuidString)"
        setenv("HEADROOM_DIZIN", dizin, 1)
        defer {
            unsetenv("HEADROOM_DIZIN")
            try? FileManager.default.removeItem(atPath: dizin)
        }
        let q = Kuyruk()
        let an = Date().timeIntervalSince1970
        var sahipsiz = Bilet(id: "sahipsiz", sinif: "agir", komut: "go test ./a", cwd: "/", oturum: "o", oturumKimlik: "s", simdi: an - 30)
        sahipsiz.durum = .yeni
        var tutulan = Bilet(id: "tutulan", sinif: "agir", komut: "go test ./b", cwd: "/", oturum: "o", oturumKimlik: "s", simdi: an - 30)
        tutulan.no = 7
        q.yaz(sahipsiz)
        q.yaz(tutulan)
        XCTAssertEqual(q.gorunum().rezerveler.map(\.id), ["tutulan"])
        q.temizle(simdi: an, ayarlar: Ayarlar())
        XCTAssertNotNil(q.bul("sahipsiz"), "60 sn dolmadan kaldırılmaz")
        q.temizle(simdi: an + 40, ayarlar: Ayarlar())
        XCTAssertNil(q.bul("sahipsiz"))
        XCTAssertNotNil(q.bul("tutulan"), "sahiplenilmiş bilet 15 dk tutulur")
        XCTAssertEqual(q.sahipsizdenGeriAl("sahipsiz", simdi: an + 50)?.id, "sahipsiz")
        XCTAssertNotNil(q.bul("sahipsiz"))
        XCTAssertNil(q.sahipsizdenGeriAl("yok", simdi: an))
    }

    // MARK: Projeler

    func surec(_ pid: Int32, _ ppid: Int32, _ ad: String, _ mb: UInt64) -> Surec {
        Surec(pid: pid, ppid: ppid, ad: ad, yol: "", cpuNs: 0, bellek: mb * 1_048_576, baslangic: 0)
    }

    func testProjelerGruplama() {
        let s: [Int32: Surec] = [
            10: surec(10, 1, "claude", 500), 11: surec(11, 10, "zsh", 5), 12: surec(12, 11, "node", 3000),
            20: surec(20, 1, "node", 800), 30: surec(30, 1, "WindowServer", 400), 31: surec(31, 10, "vite", 200),
        ]
        // 12 kendi klasöründe değil (ör. /tmp): atasının (10) köküne yazılır. 31 başka depoda.
        let kokler: [Int32: String] = [10: "/d/hay360", 20: "/d/site", 31: "/d/site"]
        let o = Oturum(pid: 10, ad: "hay360-3b", cwd: "/d/hay360", durum: "busy", guncelleme: 0)
        let p = Projeler.grupla(surecler: s, kendiKoku: kokler, oturumlar: [10: o], kuyruk: [(12, "A7")], enCok: 2)
        XCTAssertEqual(p.map(\.ad), ["hay360", "site"])
        XCTAssertEqual(p[0].toplamMB, 3505)
        XCTAssertEqual(p[0].surecSayisi, 3)
        XCTAssertEqual(p[0].enBuyukler.map(\.pid), [12, 10])
        XCTAssertEqual(p[0].oturumlar, ["hay360-3b"])
        XCTAssertEqual(p[0].kuyrukIsleri, ["A7"])
        XCTAssertEqual(p[1].toplamMB, 1000)
        XCTAssertFalse(p.contains { $0.enBuyukler.contains { $0.ad == "WindowServer" } })
    }

    func testDepoKokuWorktreeyiAnaDepoyaBaglar() throws {
        let fm = FileManager.default
        let k = NSTemporaryDirectory() + "headroom-depo-\(UUID().uuidString)"
        defer { try? fm.removeItem(atPath: k) }
        try fm.createDirectory(atPath: k + "/ana/.git/worktrees/wt1", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: k + "/wt1/web", withIntermediateDirectories: true)
        try "gitdir: \(k)/ana/.git/worktrees/wt1\n".write(toFile: k + "/wt1/.git", atomically: true, encoding: .utf8)
        var o: [String: String?] = [:]
        XCTAssertEqual(Projeler.depoKoku(k + "/wt1/web", onbellek: &o), (k + "/ana" as NSString).standardizingPath)
        XCTAssertEqual(Projeler.depoKoku(k + "/ana", onbellek: &o), (k + "/ana" as NSString).standardizingPath)
        XCTAssertNil(Projeler.depoKoku(k, onbellek: &o))
    }
}
