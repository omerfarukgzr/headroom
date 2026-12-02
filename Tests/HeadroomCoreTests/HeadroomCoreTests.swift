import XCTest
@testable import HeadroomCore

final class KararTests: XCTestCase {
    let acik = Kapi(acik: true)
    let kapali = Kapi(acik: false, neden: "işlemci %97 dolu (sınır %85)")

    func bilet(_ id: String, _ sinif: String = "agir", sira: Double = 0, durum: BiletDurum = .bekliyor) -> Bilet {
        var b = Bilet(id: id, sinif: sinif, komut: "go test ./\(id)", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 1000 + sira)
        b.durum = durum
        return b
    }

    func karar(_ id: String, kosan: [Bilet] = [], bekleyen: [Bilet], ayar: Ayarlar = Ayarlar(), kapi: Kapi? = nil,
               simdi: Double = 2000, son: Double = 0) -> Karar {
        Kuyruk.karar(id: id, kosanlar: kosan, bekleyenler: bekleyen, ayarlar: ayar, kapi: kapi ?? acik,
                     simdi: simdi, sonBaslatma: son)
    }

    func testBosKuyruktaHemenBaslar() {
        XCTAssertEqual(karar("a", bekleyen: [bilet("a")]), .basla(acKalma: false))
    }

    func testSinifSiniriDoluysaBekler() {
        let kosan = [bilet("k1", durum: .kosuyor), bilet("k2", durum: .kosuyor)]
        guard case .bekle(_, let yer) = karar("a", kosan: kosan, bekleyen: [bilet("a")]) else { return XCTFail() }
        XCTAssertEqual(yer, 1)
    }

    func testTarayiciTekTek() {
        let kosan = [bilet("k1", "tarayici", durum: .kosuyor)]
        guard case .bekle = karar("a", kosan: kosan, bekleyen: [bilet("a", "tarayici")]) else { return XCTFail() }
        // Aynı anda bir ağır iş başlayabilir.
        XCTAssertEqual(karar("b", kosan: kosan, bekleyen: [bilet("a", "tarayici"), bilet("b", "agir", sira: 1)]),
                       .basla(acKalma: false))
    }

    func testOndekiBaslayabiliyorsaSiraBozulmaz() {
        let sira = [bilet("a"), bilet("b", sira: 1)]
        guard case .bekle(_, let yer) = karar("b", bekleyen: sira) else { return XCTFail() }
        XCTAssertEqual(yer, 2)
        XCTAssertEqual(karar("a", bekleyen: sira), .basla(acKalma: false))
    }

    func testToplamSinir() {
        var ayar = Ayarlar()
        ayar.toplam = 2
        let kosan = [bilet("k1", "agir", durum: .kosuyor), bilet("k2", "tarayici", durum: .kosuyor)]
        guard case .bekle = karar("a", kosan: kosan, bekleyen: [bilet("a", "vm")], ayar: ayar) else { return XCTFail() }
    }

    func testMakineDoluysaBekler() {
        guard case .bekle(let neden, _) = karar("a", bekleyen: [bilet("a")], kapi: kapali, simdi: 1100) else { return XCTFail() }
        XCTAssertTrue(neden.contains("makine dolu"))
    }

    func testAcKalmaKorumasi() {
        // Uzun süre bekledi ve kuyruktan hiçbir iş koşmuyor: makine dolu olsa da başlar.
        XCTAssertEqual(karar("a", bekleyen: [bilet("a")], kapi: kapali, simdi: 1700), .basla(acKalma: true))
        // Kuyruktan bir iş koşuyorsa koruma devreye girmez.
        let kosan = [bilet("k1", "tarayici", durum: .kosuyor)]
        guard case .bekle = karar("a", kosan: kosan, bekleyen: [bilet("a")], kapi: kapali, simdi: 1700) else { return XCTFail() }
    }

    func testIkiBaslatmaArasiAralik() {
        guard case .bekle = karar("a", bekleyen: [bilet("a")], simdi: 2000, son: 1998) else { return XCTFail() }
        XCTAssertEqual(karar("a", bekleyen: [bilet("a")], simdi: 2000, son: 1990), .basla(acKalma: false))
    }
}

final class SiniflandiriciTests: XCTestCase {
    func sinif(_ komut: String, cwd: String = "/tmp") -> String? {
        Siniflandirici.sinif(komut: komut, cwd: cwd, ayarlar: Ayarlar())
    }

    func testAgirIsler() {
        for komut in [
            "go test ./...",
            "cd backend && go test -p 2 -count=1 ./domain/... 2>&1 | tail -20",
            "CGO_ENABLED=0 go build ./cmd/admin",
            "pnpm vitest run src/foo.test.ts",
            "npx vue-tsc --noEmit",
            "pnpm build",
            "npm run test:unit",
            "pnpm run type-check",
            "swift build -c release",
            "bash scripts/build.sh --install",
            "make test",
            "cd x; time go vet ./...",
            "xcodebuild -scheme Cave build",
            "flutter test test/widget_test.dart",
            "cd mobile && flutter build ios --release --dart-define=API_ROOT=x",
            "fvm flutter analyze",
            "dart test",
        ] {
            XCTAssertEqual(sinif(komut), "agir", komut)
        }
    }

    func testHafifKomutlar() {
        for komut in [
            "ls -la",
            "git commit -m \"go test düzeltildi\"",
            "grep -rn 'vitest' src",
            "flutter pub get",
            "flutter doctor",
            "cat vitest.config.ts",
            "echo go test",
            "pnpm install",
            "pnpm dev",
            "make dev-idp",
            "git log --oneline | head",
            "cat tsconfig.json",
            "rg playwright docs/",
        ] {
            XCTAssertNil(sinif(komut), komut)
        }
    }

    func testTarayiciVeVm() {
        XCTAssertEqual(sinif("npx playwright test e2e/"), "tarayici")
        XCTAssertEqual(sinif("pnpm exec playwright test"), "tarayici")
        XCTAssertEqual(sinif("\"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome\" --headless --dump-dom x")
                       , "tarayici")
        XCTAssertEqual(sinif("chromium --headless --screenshot http://x"), "tarayici")
        XCTAssertEqual(sinif("scripts/vm-test.sh menu-chrome"), "vm")
        XCTAssertEqual(sinif("~/.local/bin/tart run cave-test"), "vm")
    }

    /// 15 Kas 2026'da oturum kayıtlarında sıraya girmeden kaçtığı görülen biçimler.
    func testSarmalayiciArkasindakiKomut() throws {
        XCTAssertEqual(sinif("cd backend && env DATABASE_URL='' REDIS_URL='' go test ./handler/..."), "agir")
        XCTAssertEqual(sinif("cd x; timeout 600 go build ./..."), "agir")
        XCTAssertEqual(sinif("git diff --name-only | xargs pnpm exec eslint --no-fix"), "agir")
        XCTAssertEqual(sinif("ls src/*.ts | xargs -n 20 npx eslint"), "agir")
        // lockf kilit dosyasıyla birlikte atlanır (17 Kas 2026: `lockf -t 2400 <kilit> … xcodebuild` kuyruğu atlamıştı).
        XCTAssertEqual(sinif("lockf -t 2400 /tmp/x.lock xcodebuild test -project A.xcodeproj"), "agir")
        XCTAssertEqual(sinif("lockf -k /tmp/x.lock swift build"), "agir")
        XCTAssertNil(sinif("lockf -t 5 /tmp/x.lock ls"))
        XCTAssertEqual(sinif("nice -n 10 go test ./..."), "agir")
        XCTAssertEqual(sinif("timeout -k 5 2m swift test"), "agir")
        XCTAssertEqual(sinif("gtimeout 90s npx playwright test"), "tarayici")

        let kok = NSTemporaryDirectory() + "headroom-sarmal-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: kok + "/pages", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: kok) }
        try "import { chromium } from 'playwright'\n".write(toFile: kok + "/pages/x.mjs", atomically: true, encoding: .utf8)
        XCTAssertEqual(sinif("timeout 590 node pages/x.mjs 2>&1 | tail -80", cwd: kok), "tarayici")
        XCTAssertEqual(sinif("time TOOL=$TOOL node pages/x.mjs", cwd: kok), "tarayici")
        XCTAssertEqual(sinif("ONLY=7 node pages/x.mjs", cwd: kok), "tarayici")

        // Sarmalayıcı var ama arkasındaki iş hafif.
        for komut in ["env | grep GO", "timeout 5 curl -s localhost:8080", "env FOO=1 ls", "find . -name '*.go' | xargs grep test",
                      "echo go test | xargs echo", "timeout 600 git fetch"] {
            XCTAssertNil(sinif(komut), komut)
        }
    }

    /// 17 Kas 2026: bu biçim sıraya girmeden koştu (7,3 GB vue-tsc, makine kilitlendi).
    func testAracYollaVerilince() {
        for komut in [
            "NODE_OPTIONS=--max-old-space-size=8192 node node_modules/vue-tsc/bin/vue-tsc.js --noEmit",
            "node --max-old-space-size=8192 ./node_modules/vue-tsc/bin/vue-tsc.js --noEmit",
            "cd frontend/admin && node node_modules/typescript/bin/tsc -p .",
            "./node_modules/.bin/vue-tsc --noEmit",
            "node_modules/.bin/vitest run",
            "node ../../node_modules/vitest/vitest.mjs run",
        ] {
            XCTAssertEqual(sinif(komut), "agir", komut)
        }
        XCTAssertEqual(sinif("./node_modules/.bin/playwright test"), "tarayici")
        for komut in ["ls node_modules/.bin/vue-tsc", "cat node_modules/vitest/package.json", "node scripts/yok.js",
                      "node -e 'require(\"vitest\")'"] {
            XCTAssertNil(sinif(komut), komut)
        }
    }

    func testHeredocGovdesiSayilmaz() {
        let komut = "cat > notlar.md <<'EOF'\ngo test ./...\nnpx playwright test\nEOF\nls"
        XCTAssertNil(sinif(komut))
    }

    func testZatenSarilmisKomut() {
        XCTAssertNil(sinif("'/Users/x/.local/bin/sira' al abc --bekle 40 && {\ngo test ./...\n}"))
        XCTAssertNil(sinif("sira kos -- go test ./..."))
    }

    /// Yeni ad, takma ad ve eski ad: üçüyle de başlayan sarılı komut yeniden sarılmaz.
    func testZatenSarilmisKomutUcAdla() {
        for ad in ["headroom", "hr", "sira"] {
            XCTAssertNil(sinif("\(ad) kos -- go test ./..."), ad)
            XCTAssertNil(sinif("\(ad) kos --sinif tarayici -- node betik.mjs"), ad)
            XCTAssertNil(sinif("/Users/x/.local/bin/\(ad) al abc --bekle 40 && {\ngo test ./...\n}; /Users/x/.local/bin/\(ad) al abc --son $?"), ad)
            XCTAssertNil(sinif("'/Users/x/.local/bin/\(ad)' al abc --bekle 40 && {\ngo test ./...\n}"), ad)
        }
        // Adın parçası olan başka sözcükler sarılı sayılmaz.
        XCTAssertEqual(sinif("chr al; go test ./..."), "agir")
        XCTAssertEqual(sinif("go test ./hr/..."), "agir")
    }

    func testNodeBetigiTarayiciAciyorsa() throws {
        let kok = NSTemporaryDirectory() + "headroom-test-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: kok + "/pages", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: kok) }
        try "import { chromium } from 'playwright'\nexport const launch = () => chromium.launch()\n"
            .write(toFile: kok + "/lib.mjs", atomically: true, encoding: .utf8)
        try "import { launch } from '../lib.mjs'\nawait launch()\n"
            .write(toFile: kok + "/pages/kabuk.mjs", atomically: true, encoding: .utf8)
        try "console.log('merhaba')\n".write(toFile: kok + "/pages/duz.mjs", atomically: true, encoding: .utf8)

        XCTAssertEqual(sinif("node pages/kabuk.mjs", cwd: kok), "tarayici")
        XCTAssertEqual(sinif("cd \(kok) && node pages/kabuk.mjs 2>&1 | head -7", cwd: "/"), "tarayici")
        XCTAssertNil(sinif("node pages/duz.mjs", cwd: kok))
        XCTAssertNil(sinif("node pages/yok.mjs", cwd: kok))
    }

    func testEkKomut() {
        var ayar = Ayarlar()
        ayar.ekKomutlar = ["agir": ["deno test"]]
        XCTAssertEqual(Siniflandirici.sinif(komut: "cd x && deno  test --all", cwd: "/", ayarlar: ayar), "agir")
        XCTAssertNil(Siniflandirici.sinif(komut: "deno testing", cwd: "/", ayarlar: ayar))
        XCTAssertNil(Siniflandirici.sinif(komut: "echo deno test", cwd: "/", ayarlar: ayar))
    }

    func testEkDesen() {
        var ayar = Ayarlar()
        ayar.ekDesenler = ["agir": [#"ozel-arac\b"#]]
        XCTAssertEqual(Siniflandirici.sinif(komut: "ozel-arac calis", cwd: "/", ayarlar: ayar), "agir")
    }
}

final class BiletTests: XCTestCase {
    func ozet(_ komut: String) -> String {
        Bilet(id: "x", sinif: "agir", komut: komut, cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 0).ozet
    }

    func testOzetBastakiCdyiAtar() {
        XCTAssertEqual(ozet("cd /tmp/proje && go test ./..."), "go test ./...")
        XCTAssertEqual(ozet("cd \"/tmp/bir proje\" && cd alt; pnpm vitest run"), "pnpm vitest run")
        XCTAssertEqual(ozet("go test ./...\nikinci satır"), "go test ./...")
        XCTAssertEqual(ozet("cd /tmp/proje && "), "cd /tmp/proje && ")
    }

    /// Kabul senaryosu (d): kurulum anında koşan/bekleyen eski biçimli bilet çözülür, rezervi sınıf varsayılanıdır.
    func testEskiBicimliBiletCozulur() throws {
        let eski = #"""
        {"id":"kga36ixsv","sinif":"agir","komut":"vue-tsc --noEmit","cwd":"/tmp","oturum":"hay360-1f","oturumKimlik":"s",
         "durum":"kosuyor","olusturma":1794905313,"sira":1794905313,"sonGorulme":1794905389,"sahipPid":41905,
         "sahipBaslangic":1794905313.5,"baslama":1794905389,"no":534,"gise":1}
        """#
        let b = try JSONDecoder().decode(Bilet.self, from: Data(eski.utf8))
        XCTAssertEqual(b.fis, "A534")
        XCTAssertEqual(b.durum, .kosuyor)
        XCTAssertNil(b.tahminMB)
        XCTAssertNil(b.gozcuPid)
        XCTAssertEqual(b.rezervMB(Ayarlar()), 2048)
        // Yeni alanlarla yazılıp yeniden okunur.
        var y = b
        y.tahminMB = 7300
        y.canliMB = 7500
        let geri = try JSONDecoder().decode(Bilet.self, from: JSONEncoder().encode(y))
        XCTAssertEqual(geri, y)
        XCTAssertEqual(geri.rezervMB(Ayarlar()), 7500)
    }

    func testFisNumarasi() {
        var b = Bilet(id: "x", sinif: "tarayici", komut: "k", cwd: "/", oturum: "o", oturumKimlik: "k", simdi: 0)
        XCTAssertEqual(b.fis, "T?")
        b.no = 17
        XCTAssertEqual(b.fis, "T17")
    }
}

final class AyarlarTests: XCTestCase {
    func testEksikAlanlarVarsayilanAlir() throws {
        let veri = Data(#"{"toplam": 5, "sinirlar": {"agir": 4}}"#.utf8)
        let a = try JSONDecoder().decode(Ayarlar.self, from: veri)
        XCTAssertEqual(a.toplam, 5)
        XCTAssertEqual(a.sinir("agir"), 4)
        XCTAssertEqual(a.sinir("tarayici"), 1)
        XCTAssertEqual(a.islemciEsigi, 90)
        XCTAssertEqual(a.fanKipi, .oto)
        XCTAssertTrue(a.etkin)
    }

    /// Kabul senaryosu (d): bugünkü gerçek ayarlar.json (yeni alanların hiçbiri yok) açılır, yeniler varsayılan alır.
    func testEskiAyarlarDosyasi() throws {
        let veri = Data(#"""
        {"acKalma":300,"aralik":5,"bellekEsigi":90,"bostaSaat":24,"ekDesenler":{},"ekKomutlar":{},"etkin":true,
         "fanKipi":"oto","islemciEsigi":90,"onBekleme":45,"rezerve":900,"sinirlar":{"agir":2,"tarayici":1,"vm":1},"toplam":3}
        """#.utf8)
        let a = try JSONDecoder().decode(Ayarlar.self, from: veri)
        XCTAssertEqual(a.bellekTavani, 0)
        XCTAssertEqual(a.tavanMB(ramMB: 16384), 16384)
        XCTAssertEqual(a.sinifTahmini("agir"), 2048)
        XCTAssertEqual(a.sinifTahmini("vm"), 4096)
        XCTAssertEqual(a.swapinKapat, 2500)
        XCTAssertEqual(a.sakinSure, 15)
        XCTAssertEqual(a.decompKapat, 80_000)
        // Kısmi sınıf belleği varsayılanlarla birleşir.
        let k = try JSONDecoder().decode(Ayarlar.self, from: Data(#"{"sinifBellek": {"agir": 3000}}"#.utf8))
        XCTAssertEqual(k.sinifTahmini("agir"), 3000)
        XCTAssertEqual(k.sinifTahmini("tarayici"), 1536)
        // Kaydedilip yeniden açılınca aynı kalır.
        XCTAssertEqual(try JSONDecoder().decode(Ayarlar.self, from: JSONEncoder().encode(k)), k)
    }
}
