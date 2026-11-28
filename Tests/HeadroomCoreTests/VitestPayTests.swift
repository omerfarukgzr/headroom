import XCTest
@testable import HeadroomCore

/// Ölçerek karar planı, Faz 2 devamı (S4): vitest'e `VITEST_MAX_WORKERS` payı.
final class VitestPayTests: XCTestCase {
    func testVitestKomutuTanima() {
        for k in ["pnpm exec vitest run src/x", "npx vitest run", "./node_modules/.bin/vitest run", "cd panel && pnpm vitest run a.spec.ts",
                  "vitest", "pnpm exec vitest run src/a 2>&1 | tail -15"] {
            XCTAssertTrue(VitestPayi.vitestKomutuMu(k), k)
            XCTAssertEqual(PayAraci.bul(k), .vitest, k)
        }
        for k in ["cat vitest.config.ts", "echo 'pnpm exec vitest run'", "pnpm test", "grep -r vitest src", "go test ./..."] {
            XCTAssertFalse(VitestPayi.vitestKomutuMu(k), k)
        }
        XCTAssertEqual(PayAraci.bul("go test ./..."), .go)
        XCTAssertNil(PayAraci.bul("pnpm test"))
    }

    func testKendiPayi_KomuttaVeOrtamda() {
        for k in ["pnpm exec vitest run --maxWorkers 2", "vitest run --maxWorkers=2", "vitest run --max-workers=1",
                  "vitest run --no-file-parallelism", "vitest run --fileParallelism=false", "vitest run --pool forks",
                  "vitest run --poolOptions.threads.singleThread", "vitest run --config other.config.ts", "vitest run -c x.ts",
                  "vitest run --root panel", "VITEST_MAX_WORKERS=3 pnpm exec vitest run", "vitest run --project unit"] {
            XCTAssertTrue(VitestPayi.kendiPayi(komut: k, ortam: [:]), k)
        }
        XCTAssertFalse(VitestPayi.kendiPayi(komut: "pnpm exec vitest run src/pages --reporter=dot", ortam: [:]))
        XCTAssertTrue(VitestPayi.kendiPayi(komut: "vitest run", ortam: ["VITEST_MAX_WORKERS": "4"]))
        XCTAssertFalse(VitestPayi.kendiPayi(komut: "vitest run", ortam: ["VITEST_MAX_WORKERS": ""]))
    }

    /// Sahte dosya sistemi: yol → içerik; değeri nil olan dosya var ama okunamıyor.
    func oku(_ dosyalar: [String: String?]) -> (String) -> String?? {
        { yol in dosyalar[yol] }
    }

    func testAyarDosyasi() {
        let k = "/p"
        // Ayar dosyası yok: vitest varsayılan paralellikle koşar, pay verilebilir.
        XCTAssertFalse(VitestPayi.ayarKendiPayi(klasor: k, oku: oku([:])))
        // Paralellikle ilgisi olmayan ayar.
        let sade = "import { defineConfig } from 'vitest/config'\nexport default defineConfig({ test: { environment: 'jsdom' } })"
        XCTAssertFalse(VitestPayi.ayarKendiPayi(klasor: k, oku: oku(["/p/vitest.config.ts": sade])))
        // Paralelliği kendisi kısan ayar: dokunulmaz (değişken fileParallelism: false'u da ezerdi).
        for anahtar in ["fileParallelism: false", "maxWorkers: 2", "pool: 'forks'", "poolOptions: { forks: { singleFork: true } }",
                        "projects: ['a', 'b']"] {
            let metin = "export default defineConfig({ test: { \(anahtar) } })"
            XCTAssertTrue(VitestPayi.ayarKendiPayi(klasor: k, oku: oku(["/p/vite.config.mts": metin])), anahtar)
        }
        // Var ama okunamıyor: bilinmiyor, dokunulmaz.
        XCTAssertTrue(VitestPayi.ayarKendiPayi(klasor: k, oku: oku(["/p/vitest.config.ts": String?.none])))
        // vitest.config, vite.config'den önce gelir (vitest de böyle seçer).
        XCTAssertFalse(VitestPayi.ayarKendiPayi(klasor: k, oku: oku(["/p/vitest.config.ts": sade,
                                                                     "/p/vite.config.ts": "test: { pool: 'forks' }"])))
    }

    func testAyarDosyasi_GoreliIceAlma() {
        let ana = "import ortak from './vitest.ortak'\nexport default mergeConfig(ortak, {})"
        XCTAssertTrue(VitestPayi.ayarKendiPayi(klasor: "/p", oku: oku(["/p/vitest.config.ts": ana,
                                                                       "/p/vitest.ortak.ts": "export default { test: { maxWorkers: 1 } }"])))
        XCTAssertFalse(VitestPayi.ayarKendiPayi(klasor: "/p", oku: oku(["/p/vitest.config.ts": ana,
                                                                        "/p/vitest.ortak.ts": "export default { test: { globals: true } }"])))
        // İçe alınan dosya bulunamıyor: bilinmiyor.
        XCTAssertTrue(VitestPayi.ayarKendiPayi(klasor: "/p", oku: oku(["/p/vitest.config.ts": ana])))
        // Paket içe alma (göreli değil) bakılmaz.
        XCTAssertFalse(VitestPayi.ayarKendiPayi(klasor: "/p", oku: oku(["/p/vitest.config.ts": "import vue from '@vitejs/plugin-vue'\nexport default {}"])))
    }

    func testOrtamDosyasi_KabuktaOkunur() throws {
        let dosya = FileManager.default.temporaryDirectory.appendingPathComponent("vpay-\(UUID().uuidString).sh")
        try PayAraci.vitest.ortamDosyasi(pay: 3).write(to: dosya, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: dosya) }
        for kabuk in ["/bin/bash", "/bin/zsh", "/bin/sh"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: kabuk)
            p.arguments = ["-c", "[ ! -r '\(dosya.path)' ] || . '\(dosya.path)'; sh -c 'echo \"$VITEST_MAX_WORKERS|$HEADROOM_PAY\"'"]
            let boru = Pipe()
            p.standardOutput = boru
            try p.run()
            p.waitUntilExit()
            let cikti = String(data: boru.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!
            XCTAssertEqual(cikti.trimmingCharacters(in: .whitespacesAndNewlines), "3|3", kabuk)
        }
        XCTAssertEqual(PayAraci.vitest.ortam(pay: 2, mevcut: [:])["VITEST_MAX_WORKERS"], "2")
    }
}
