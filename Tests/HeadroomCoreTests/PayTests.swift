import XCTest
@testable import HeadroomCore

/// Faz 2 (S4): ağır işe çekirdek payı. Kural saf; Go komutu ve kendi payı tanıma; ortam dosyası; geçmiş girdisi.
final class PayTests: XCTestCase {
    // MARK: Kural

    func testMacBosken_PayYok() {
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 1.0, digerKosan: 0, gecmisTepe: 7.8)
        XCTAssertEqual(k.durum, .bos)
        XCTAssertNil(k.pay)
    }

    func testKosanIsVarken_PayBosCekirdekKadar() {
        // 8 çekirdeğin 5'i dolu, iş geçmişte 7,8 çekirdek kullanmış: pay = min(8, 3) = 3.
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 5.0, digerKosan: 1, gecmisTepe: 7.8)
        XCTAssertEqual(k.durum, .verildi)
        XCTAssertEqual(k.pay, 3)
        XCTAssertEqual(k.istek, 8)
        XCTAssertEqual(k.bosCekirdek, 3.0, accuracy: 0.001)
    }

    func testPay_IsinGecmisTepesiniAsmaz() {
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 2.5, digerKosan: 1, gecmisTepe: 2.6)
        XCTAssertEqual(k.pay, 3, "tepe 2,6 yukarı yuvarlanır; 5 boş çekirdek olsa da 3")
    }

    func testAltSinirIki() {
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 7.9, digerKosan: 2, gecmisTepe: nil)
        XCTAssertEqual(k.pay, 2)
        let tek = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 3, digerKosan: 1, gecmisTepe: 0.4)
        XCTAssertEqual(tek.pay, 2, "tek çekirdekli işe de en az 2")
    }

    func testGecmisYoksa_IstekCekirdekSayisi() {
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 4.2, digerKosan: 1, gecmisTepe: nil)
        XCTAssertEqual(k.istek, 8)
        XCTAssertEqual(k.pay, 3, "3,8 boş çekirdek aşağı yuvarlanır")
    }

    func testKuyrukDisiYukYuksekken_KosanYokSa_YinePayVerilir() {
        // Kuyrukta iş yok ama Mac'in 5 çekirdeği dışarıdan dolu (simülatör): Mac boş sayılmaz.
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 5, digerKosan: 0, gecmisTepe: nil)
        XCTAssertEqual(k.durum, .verildi)
        XCTAssertEqual(k.pay, 3)
    }

    func testPayButunCekirdeklereUlasirsa_Sinirsiz() {
        let k = PayKurali.hesapla(cekirdekSayisi: 8, doluCekirdek: 0, digerKosan: 1, gecmisTepe: nil)
        XCTAssertEqual(k.durum, .sinirsiz)
        XCTAssertNil(k.pay)
    }

    func testBosEsigi() {
        XCTAssertEqual(PayKurali.bosEsigi(cekirdekSayisi: 8), 2)
        XCTAssertEqual(PayKurali.bosEsigi(cekirdekSayisi: 4), 1.5)
    }

    func testGecmisTepe_PaylaKosanlarSayilmaz() {
        let kayitlar = [
            BellekKaydi(tepeMB: 900, sure: 30, zaman: 1, tepeCekirdek: 7.5),
            BellekKaydi(tepeMB: 900, sure: 60, zaman: 2, tepeCekirdek: 3.1, pay: 3),
            BellekKaydi(tepeMB: 900, sure: 60, zaman: 3, kacak: true, tepeCekirdek: 8),
            BellekKaydi(tepeMB: 900, sure: 30, zaman: 4, tepeCekirdek: 6.0),
        ]
        XCTAssertEqual(PayKurali.gecmisTepe(kayitlar), 7.5)
        XCTAssertNil(PayKurali.gecmisTepe([BellekKaydi(tepeMB: 1, sure: 1, zaman: 1, tepeCekirdek: 3, pay: 3)]))
        XCTAssertNil(PayKurali.gecmisTepe([BellekKaydi(tepeMB: 1, sure: 1, zaman: 1)]), "Faz 1 öncesi kayıt")
    }

    func testTekBasinaSure_PayliKosuSayilmaz() {
        let k = [BellekKaydi(tepeMB: 1, sure: 90, zaman: 1, birlikte: 0, pay: 2),
                 BellekKaydi(tepeMB: 1, sure: 20, zaman: 2, birlikte: 0)]
        XCTAssertEqual(BellekGecmisi.tekBasinaOrtanca(k), 20)
    }

    func testBellekKaydi_EskiKayitCozulur() throws {
        let eski = #"{"tepeMB":100,"sure":3,"zaman":1}"#.data(using: .utf8)!
        let k = try JSONDecoder().decode(BellekKaydi.self, from: eski)
        XCTAssertNil(k.pay)
    }

    // MARK: Go komutu

    func testGoKomutuTanima() {
        XCTAssertTrue(GoPayi.goKomutuMu("go test ./..."))
        XCTAssertTrue(GoPayi.goKomutuMu("cd backend && go test -count=1 ./..."))
        XCTAssertTrue(GoPayi.goKomutuMu("go build ./... && go vet ./..."))
        XCTAssertTrue(GoPayi.goKomutuMu("env CGO_ENABLED=0 go build -o x ."))
        XCTAssertTrue(GoPayi.goKomutuMu("timeout 600 go test ./pkg/..."))
        XCTAssertFalse(GoPayi.goKomutuMu("go install ./cmd/x"), "yalnız test/build/vet")
        XCTAssertFalse(GoPayi.goKomutuMu("pnpm test"))
        XCTAssertFalse(GoPayi.goKomutuMu("echo 'go test ./...'"), "tırnak içi sayılmaz")
        XCTAssertFalse(GoPayi.goKomutuMu("swift build"))
    }

    func testKendiPayi_Komutta() {
        XCTAssertTrue(GoPayi.kendiPayi(komut: "go test -p 4 ./...", ortam: [:]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "go test -p=2 ./...", ortam: [:]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "go test -parallel 2 ./...", ortam: [:]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "go test ./... -test.parallel=1", ortam: [:]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "GOMAXPROCS=2 go test ./...", ortam: [:]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "export GOMAXPROCS=2; go test ./...", ortam: [:]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "GOFLAGS=-mod=mod go test ./...", ortam: [:]), "GOFLAGS'a dokunmayız")
        XCTAssertFalse(GoPayi.kendiPayi(komut: "mkdir -p out && go test ./...", ortam: [:]))
        XCTAssertFalse(GoPayi.kendiPayi(komut: "go test -count=1 -run TestX ./...", ortam: [:]))
        XCTAssertFalse(GoPayi.kendiPayi(komut: "echo '-p 4' && go test ./...", ortam: [:]), "tırnak içi sayılmaz")
    }

    func testKendiPayi_Ortamda() {
        XCTAssertTrue(GoPayi.kendiPayi(komut: "go test ./...", ortam: ["GOMAXPROCS": "4"]))
        XCTAssertTrue(GoPayi.kendiPayi(komut: "go test ./...", ortam: ["GOFLAGS": "-mod=mod -p=2"]))
        XCTAssertFalse(GoPayi.kendiPayi(komut: "go test ./...", ortam: ["GOFLAGS": "-mod=mod"]))
        XCTAssertFalse(GoPayi.kendiPayi(komut: "go test ./...", ortam: ["GOMAXPROCS": ""]))
    }

    func testOrtam_VarOlanGOFLAGSKorunur() {
        XCTAssertEqual(GoPayi.ortam(pay: 4, mevcut: [:]), ["GOMAXPROCS": "2", "GOFLAGS": "-p=2", "HEADROOM_PAY": "4"])
        XCTAssertEqual(GoPayi.ortam(pay: 4, mevcut: ["GOFLAGS": "-mod=mod"])["GOFLAGS"], "-mod=mod -p=2")
    }

    /// Aynı anda en çok p test ikilisi × GOMAXPROCS çekirdek: çarpım payı geçmez, payın büyük kısmı GOMAXPROCS'ta.
    func testBolus_CarpimPayiGecmez() {
        XCTAssertTrue(GoPayi.bolus(pay: 2) == (1, 2))
        XCTAssertTrue(GoPayi.bolus(pay: 3) == (1, 3))
        XCTAssertTrue(GoPayi.bolus(pay: 4) == (2, 2))
        XCTAssertTrue(GoPayi.bolus(pay: 6) == (2, 3))
        for pay in 1...16 {
            let b = GoPayi.bolus(pay: pay)
            XCTAssertLessThanOrEqual(b.paket * b.gomaxprocs, pay)
            XCTAssertGreaterThanOrEqual(b.paket * b.gomaxprocs, pay * 2 / 3, "payın çoğu kullanılır (\(pay))")
            XCTAssertLessThanOrEqual(b.paket, b.gomaxprocs)
        }
    }

    /// Ortam dosyası gerçek kabukta `source` edilince GOMAXPROCS ve GOFLAGS doğru çıkar; var olan GOFLAGS korunur.
    func testOrtamDosyasi_KabuktaOkunur() throws {
        let dosya = FileManager.default.temporaryDirectory.appendingPathComponent("pay-\(UUID().uuidString).sh")
        try GoPayi.ortamDosyasi(pay: 4).write(to: dosya, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: dosya) }
        for kabuk in ["/bin/bash", "/bin/zsh", "/bin/sh"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: kabuk)
            p.arguments = ["-c", "GOFLAGS=-mod=mod; export GOFLAGS; [ ! -r '\(dosya.path)' ] || . '\(dosya.path)'; echo \"$GOMAXPROCS|$GOFLAGS\""]
            let boru = Pipe()
            p.standardOutput = boru
            try p.run()
            p.waitUntilExit()
            let cikti = String(data: boru.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!
            XCTAssertEqual(cikti.trimmingCharacters(in: .whitespacesAndNewlines), "2|-mod=mod -p=2", kabuk)
        }
    }

    // MARK: Ekran

    func testPayMetni() {
        var b = Bilet(id: "x", sinif: "agir", komut: "go test ./...", cwd: "/", oturum: "o", oturumKimlik: "", simdi: 0)
        XCTAssertNil(b.payMetni)
        b.payDurum = "verildi"
        b.pay = 3
        b.payBos = 3.4
        XCTAssertEqual(b.payMetni, "pay 3 çekirdek (Mac'te 3 boş çekirdek vardı)")
        b.payDurum = "kendi"
        XCTAssertEqual(b.payMetni, "kendi payı")
        b.payDurum = "bos"
        XCTAssertNil(b.payMetni)
    }

    func testEskiBiletCozulur() throws {
        let b = Bilet(id: "x", sinif: "agir", komut: "k", cwd: "/", oturum: "o", oturumKimlik: "", simdi: 0)
        var j = try JSONSerialization.jsonObject(with: JSONEncoder().encode(b)) as! [String: Any]
        j.removeValue(forKey: "pay")
        let c = try JSONDecoder().decode(Bilet.self, from: JSONSerialization.data(withJSONObject: j))
        XCTAssertNil(c.pay)
        XCTAssertNil(c.payDurum)
    }

    func testAyar_VarsayilanAcik_EskiDosyadaAcik() throws {
        XCTAssertTrue(Ayarlar().cekirdekPayi)
        let a = try JSONDecoder().decode(Ayarlar.self, from: #"{"surum":2}"#.data(using: .utf8)!)
        XCTAssertTrue(a.cekirdekPayi)
        let k = try JSONDecoder().decode(Ayarlar.self, from: #"{"surum":2,"cekirdekPayi":false}"#.data(using: .utf8)!)
        XCTAssertFalse(k.cekirdekPayi)
    }

    /// Bilet silinince pay dosyası da silinir; bileti olmayan eski pay dosyasını `temizle` kaldırır.
    func testPayDosyasi_BiletleSilinir() throws {
        let kok = FileManager.default.temporaryDirectory.appendingPathComponent("hr-pay-\(UUID().uuidString)")
        setenv("HEADROOM_DIZIN", kok.path, 1)
        defer { unsetenv("HEADROOM_DIZIN"); try? FileManager.default.removeItem(at: kok) }
        let kuyruk = Kuyruk()
        let b = Bilet(id: "pb1", sinif: "agir", komut: "go test ./...", cwd: "/", oturum: "o", oturumKimlik: "", simdi: 0)
        kuyruk.yaz(b)
        XCTAssertTrue(PayDosyasi.yaz(id: "pb1", icerik: GoPayi.ortamDosyasi(pay: 2)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: PayDosyasi.yol("pb1").path))
        kuyruk.sil("pb1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: PayDosyasi.yol("pb1").path))

        XCTAssertTrue(PayDosyasi.yaz(id: "yetim", icerik: "x"))
        PayDosyasi.yetimleriSil(biletler: [], simdi: Date().timeIntervalSince1970)
        XCTAssertTrue(FileManager.default.fileExists(atPath: PayDosyasi.yol("yetim").path), "taze dosya kalır")
        PayDosyasi.yetimleriSil(biletler: [], simdi: Date().timeIntervalSince1970 + 120)
        XCTAssertFalse(FileManager.default.fileExists(atPath: PayDosyasi.yol("yetim").path))
    }
}
