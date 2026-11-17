import XCTest
@testable import HeadroomCore

final class TahminTests: XCTestCase {
    func testImzaHeapBayraginiVeAtamalariAtar() {
        let beklenen = "node node_modules/vue-tsc/bin/vue-tsc.js --noEmit"
        for komut in [
            "NODE_OPTIONS=--max-old-space-size=8192 node node_modules/vue-tsc/bin/vue-tsc.js --noEmit",
            "env NODE_OPTIONS=--max-old-space-size=8192 node node_modules/vue-tsc/bin/vue-tsc.js --noEmit",
            "cd frontend/admin && NODE_OPTIONS=--max-old-space-size=8192 node node_modules/vue-tsc/bin/vue-tsc.js --noEmit 2>&1 | tail -20",
            "NODE_OPTIONS=\"--max-old-space-size=4096 --trace-warnings\" node node_modules/vue-tsc/bin/vue-tsc.js --noEmit",
            "node --max-old-space-size=8192 node_modules/vue-tsc/bin/vue-tsc.js --noEmit",
            "HEADROOM_BELLEK=6G timeout 600 node node_modules/vue-tsc/bin/vue-tsc.js --noEmit 2>/dev/null",
        ] {
            XCTAssertEqual(Tahminci.imza(komut), beklenen, komut)
        }
        XCTAssertEqual(Tahminci.imza("DATABASE_URL='postgres://x y' go test -count=1 ./... | grep -v '^ok'"), "go test -count=1 ./...")
        XCTAssertEqual(Tahminci.imza("cd backend; env A=1 B=2 nice -n 10 go test ./..."), "go test ./...")
        // Farklı iş farklı imza.
        XCTAssertNotEqual(Tahminci.imza("go test ./a/..."), Tahminci.imza("go test ./b/..."))
    }

    func testBildirimVeHeapOkunur() {
        XCTAssertEqual(Tahminci.bildirim("HEADROOM_BELLEK=6G go test ./..."), 6144)
        XCTAssertEqual(Tahminci.bildirim("cd x && HEADROOM_BELLEK=1500 vitest"), 1500)
        XCTAssertEqual(Tahminci.bildirim("HEADROOM_BELLEK=512M go vet"), 512)
        // Eski ad da okunur.
        XCTAssertEqual(Tahminci.bildirim("SIRA_BELLEK=6G go test ./..."), 6144)
        XCTAssertEqual(Tahminci.bildirim("cd x && SIRA_BELLEK=1500 vitest"), 1500)
        XCTAssertEqual(Tahminci.tahmin(komut: "SIRA_BELLEK=2G go test", sinif: "agir", ayar: Ayarlar(), gecmis: []).aciklama,
                       "komuttaki SIRA_BELLEK=2048")
        XCTAssertEqual(Tahminci.tahmin(komut: "HEADROOM_BELLEK=2G go test", sinif: "agir", ayar: Ayarlar(), gecmis: []).aciklama,
                       "komuttaki HEADROOM_BELLEK=2048")
        XCTAssertNil(Tahminci.bildirim("echo go test"))
        XCTAssertEqual(Tahminci.yigin("NODE_OPTIONS='--max-old-space-size=4096' node --max-old-space-size=8192 x.js"), 8192)
        XCTAssertNil(Tahminci.yigin("node x.js"))
        // Heredoc gövdesindeki bayrak sayılmaz.
        XCTAssertNil(Tahminci.yigin("cat > n.md <<'EOF'\n--max-old-space-size=9000\nEOF"))
    }

    func testTahminSirasi() {
        let a = Ayarlar()
        let gecmis = [BellekKaydi(tepeMB: 3000, sure: 60, zaman: 1), BellekKaydi(tepeMB: 5000, sure: 90, zaman: 2)]
        // (a) açık bildirim her şeyden önce gelir; HEADROOM_BELLEK heap bayrağından önce.
        XCTAssertEqual(Tahminci.tahmin(komut: "HEADROOM_BELLEK=6G node --max-old-space-size=8192 x.js", sinif: "agir", ayar: a, gecmis: gecmis).kaynak, .bildirim)
        let y = Tahminci.tahmin(komut: "node --max-old-space-size=8192 x.js", sinif: "agir", ayar: a, gecmis: gecmis)
        XCTAssertEqual(y.mb, 8192)
        XCTAssertEqual(y.kaynak, .yigin)
        // (b) geçmiş: son koşuların en büyüğü × 1,2.
        let g = Tahminci.tahmin(komut: "go test ./...", sinif: "agir", ayar: a, gecmis: gecmis)
        XCTAssertEqual(g.mb, 6000)
        XCTAssertEqual(g.kaynak, .gecmis)
        XCTAssertEqual(g.aciklama, "aynı komutun son 2 koşusunun tepesi 4,9 GB × 1,2")
        // (c) sınıf varsayılanı.
        XCTAssertEqual(Tahminci.tahmin(komut: "go test ./...", sinif: "agir", ayar: a, gecmis: []).mb, 2048)
        XCTAssertEqual(Tahminci.tahmin(komut: "npx playwright test", sinif: "tarayici", ayar: a, gecmis: []).mb, 1536)
        // Yalnız son 5 koşuya bakılır.
        let eski = [BellekKaydi(tepeMB: 9000, sure: 1, zaman: 0)] + (1...5).map { BellekKaydi(tepeMB: 1000, sure: 1, zaman: Double($0)) }
        XCTAssertEqual(Tahminci.tahmin(komut: "x", sinif: "agir", ayar: a, gecmis: eski).mb, 1200)
    }

    func testKokWorktreeAnaDepoyaBaglanir() throws {
        let kok = (NSTemporaryDirectory() as NSString).appendingPathComponent("headroom-kok-\(UUID().uuidString)")
        let fm = FileManager.default
        defer { try? fm.removeItem(atPath: kok) }
        let ana = kok + "/ana"
        let wt = ana + "/.claude/worktrees/hd-1"
        try fm.createDirectory(atPath: ana + "/.git/worktrees/hd-1", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: ana + "/frontend/admin", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: wt + "/frontend/admin", withIntermediateDirectories: true)
        try "gitdir: \(ana)/.git/worktrees/hd-1\n".write(toFile: wt + "/.git", atomically: true, encoding: .utf8)
        let anaKok = Tahminci.kok(komut: "vue-tsc", cwd: ana + "/frontend/admin")
        XCTAssertTrue(anaKok.hasSuffix("/ana/frontend/admin"), anaKok)
        XCTAssertEqual(Tahminci.kok(komut: "vue-tsc", cwd: wt + "/frontend/admin"), anaKok)
        XCTAssertEqual(Tahminci.kok(komut: "cd frontend/admin && vue-tsc", cwd: wt), anaKok)
        XCTAssertEqual(Tahminci.anahtar(komut: "cd frontend/admin && NODE_OPTIONS=--max-old-space-size=8192 vue-tsc", cwd: wt),
                       Tahminci.anahtar(komut: "vue-tsc", cwd: ana + "/frontend/admin"))
    }
}

final class AgacOlcumTests: XCTestCase {
    func testAgacVeAyakIzi() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["5"]
        try p.run()
        defer { p.terminate() }
        let ben = getpid()
        XCTAssertTrue(AgacOlcum.torunlar(ben, ebeveyn: AgacOlcum.ebeveynler()).contains(p.processIdentifier))
        XCTAssertGreaterThan(AgacOlcum.ayakIzi(ben), 1_000_000)
        XCTAssertGreaterThan(AgacOlcum.agacAyakIzi(ben).bayt, AgacOlcum.ayakIzi(ben))
        XCTAssertEqual(AgacOlcum.argumanlar(p.processIdentifier), ["/bin/sleep", "5"])
    }
}
