import XCTest
@testable import HeadroomCore

/// Dış sözleşme eki: `kok` iki çıktıda aynı, `oturumAyrinti`, kök başına 5 süreç, `projeler` önbelleği.
final class ProjelerSozlesmeTests: XCTestCase {
    func surec(_ pid: Int32, _ ppid: Int32, _ ad: String, _ mb: UInt64) -> Surec {
        Surec(pid: pid, ppid: ppid, ad: ad, yol: "", cpuNs: 0, bellek: mb * 1_048_576, baslangic: 0)
    }

    func testIsKokuWorktreeyiAnaDepoyaBaglarVeProjeKokuyleAyniDir() throws {
        let fm = FileManager.default
        let k = NSTemporaryDirectory() + "headroom-kok-\(UUID().uuidString)"
        defer { try? fm.removeItem(atPath: k) }
        try fm.createDirectory(atPath: k + "/ana/.git/worktrees/wt1", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: k + "/wt1/web", withIntermediateDirectories: true)
        try "gitdir: \(k)/ana/.git/worktrees/wt1\n".write(toFile: k + "/wt1/.git", atomically: true, encoding: .utf8)
        let ana = (k + "/ana" as NSString).standardizingPath
        var o: [String: String?] = [:]
        // Süreç tarafı (cwd) ile bilet tarafı (cd'li komut) aynı kökü verir.
        let surecTarafi = Projeler.projeKoku(k + "/wt1/web", onbellek: &o)
        XCTAssertEqual(surecTarafi, ana)
        XCTAssertEqual(Projeler.isKoku(komut: "cd \(k)/wt1/web && swift build", cwd: "/", onbellek: &o), ana)
        XCTAssertEqual(Projeler.isKoku(komut: "swift build", cwd: k + "/wt1", onbellek: &o), ana)
        // Son cd kazanır; göreli yol "kök + göreli" değil, yalnız kök olur (projeler çıktısı gibi).
        XCTAssertEqual(Projeler.isKoku(komut: "cd /tmp && cd \(k)/ana/.git/.. && ls", cwd: "/", onbellek: &o), ana)
        // Depo dışı klasör ve `/`: kök yok.
        XCTAssertNil(Projeler.isKoku(komut: "ls", cwd: k, onbellek: &o))
        XCTAssertNil(Projeler.projeKoku("/", onbellek: &o))
    }

    func testOturumAyrintiAgacinToplaminiVerir() {
        let s: [Int32: Surec] = [
            10: surec(10, 1, "claude", 500), 11: surec(11, 10, "zsh", 5), 12: surec(12, 11, "node", 3000),
            13: surec(13, 12, "esbuild", 100), 20: surec(20, 1, "claude", 700), 30: surec(30, 1, "node", 50),
        ]
        let kokler: [Int32: String] = [10: "/d/a", 20: "/d/a", 30: "/d/b"]
        let a = Oturum(pid: 10, ad: "a-1", cwd: "/d/a", durum: "busy", guncelleme: 0)
        let b = Oturum(pid: 20, ad: "a-2", cwd: "/d/a", durum: "idle", guncelleme: 0)
        let p = Projeler.grupla(surecler: s, kendiKoku: kokler, oturumlar: [10: a, 20: b])
        XCTAssertEqual(p[0].oturumAyrinti, [OturumAyrinti(ad: "a-1", mb: 3605), OturumAyrinti(ad: "a-2", mb: 700)])
        XCTAssertEqual(p[0].oturumlar, ["a-1", "a-2"])
        XCTAssertEqual(p[1].oturumAyrinti, [])
        let d = Projeler.sozluk(p[0])
        let ayr = d["oturumAyrinti"] as? [[String: Any]]
        XCTAssertEqual(ayr?.first?["ad"] as? String, "a-1")
        XCTAssertEqual(ayr?.first?["mb"] as? Int, 3605)
        XCTAssertEqual(Set(d.keys), ["kok", "ad", "toplamMB", "surecSayisi", "oturumlar", "oturumAyrinti", "kuyrukIsleri", "enBuyukler"])
    }

    func testEnBuyuklerVarsayilanBes() {
        var s: [Int32: Surec] = [:]
        var kokler: [Int32: String] = [:]
        for i in 1...8 { s[Int32(i)] = surec(Int32(i), 1, "p\(i)", UInt64(100 * i)); kokler[Int32(i)] = "/d/x" }
        let p = Projeler.grupla(surecler: s, kendiKoku: kokler)
        XCTAssertEqual(p[0].enBuyukler.map(\.pid), [8, 7, 6, 5, 4])
        XCTAssertEqual(p[0].surecSayisi, 8)
    }

    func testOnbellekTazeyiTekrarHesaplamazTazeBayragiAtlar() {
        let klasor = NSTemporaryDirectory() + "headroom-onbellek-\(UUID().uuidString)"
        setenv("HEADROOM_DIZIN", klasor, 1)
        defer { unsetenv("HEADROOM_DIZIN"); try? FileManager.default.removeItem(atPath: klasor) }
        var sayac = 0
        var an = 1_000_000.0
        func al(taze: Bool = false) -> String {
            let v = ProjelerOnbellek.al(taze: taze, simdi: { an }) { sayac += 1; return Data("sonuc\(sayac)".utf8) }
            return String(decoding: v, as: UTF8.self)
        }
        XCTAssertEqual(al(), "sonuc1")
        XCTAssertEqual(al(), "sonuc1")
        XCTAssertEqual(sayac, 1)
        XCTAssertEqual(al(taze: true), "sonuc2")
        // Dosyanın yaşı gerçek saatten okunur; sahte saati ileri alınca bayat sayılır.
        an = Date().timeIntervalSince1970 + 60
        XCTAssertEqual(al(), "sonuc3")
    }

    func testOnbellekBaskasiHesaplarkenEskiSonucuBeklemedenVerir() {
        let klasor = NSTemporaryDirectory() + "headroom-onbellek-\(UUID().uuidString)"
        setenv("HEADROOM_DIZIN", klasor, 1)
        defer { unsetenv("HEADROOM_DIZIN"); try? FileManager.default.removeItem(atPath: klasor) }
        ProjelerOnbellek.yaz(Data("eski".utf8))
        let fd = open(ProjelerOnbellek.kilit.path, O_CREAT | O_RDWR, 0o644)
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        defer { close(fd) }
        var hesaplandi = false
        let sahteSimdi = Date().timeIntervalSince1970 + 30   // dosya bayat
        let v = ProjelerOnbellek.al(simdi: { sahteSimdi }) { hesaplandi = true; return Data("yeni".utf8) }
        XCTAssertEqual(String(decoding: v, as: UTF8.self), "eski")
        XCTAssertFalse(hesaplandi)
    }
}
