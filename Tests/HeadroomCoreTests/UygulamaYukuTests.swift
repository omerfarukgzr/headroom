import XCTest
@testable import HeadroomCore

/// Faz 5 (S7): uygulama büyük dosyaları yalnız değişince okur, süreçleri bir turda bir kez tarar.
final class UygulamaYukuTests: XCTestCase {
    func testDamgaDegisinceFarkliDegismeyinceAyni() throws {
        let yol = NSTemporaryDirectory() + "headroom-damga-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: yol) }
        XCTAssertNil(DosyaDamgasi.al(yol), "dosya yokken damga yok")

        try "a\n".write(toFile: yol, atomically: false, encoding: .utf8)
        let ilk = try XCTUnwrap(DosyaDamgasi.al(yol))
        XCTAssertEqual(DosyaDamgasi.al(yol), ilk, "dokunulmayan dosyanın damgası aynı kalır")

        // Satır eklemek (günlüğe yazmak) boyutu değiştirir.
        let h = try XCTUnwrap(FileHandle(forWritingAtPath: yol))
        h.seekToEndOfFile()
        h.write(Data("b\n".utf8))
        try h.close()
        XCTAssertNotEqual(DosyaDamgasi.al(yol), ilk)

        // Aynı boyda yeniden yazmak değişme anını değiştirir.
        let ikinci = try XCTUnwrap(DosyaDamgasi.al(yol))
        var zaman = [timeval(tv_sec: ikinci.saniye + 5, tv_usec: 0), timeval(tv_sec: ikinci.saniye + 5, tv_usec: 0)]
        XCTAssertEqual(utimes(yol, &zaman), 0)
        XCTAssertNotEqual(DosyaDamgasi.al(yol), ikinci)
    }

    /// Kuyruk dışı işler, verilen süreç örneğinden bulunur (uygulama aynı örneği süreç gruplarıyla paylaşır).
    func testKuyrukDisiVerilenOrnektenBulunur() {
        let mb: UInt64 = 1_048_576
        let ornek: [Int32: Surec] = [
            900_001: Surec(pid: 900_001, ppid: 1, ad: "zsh", yol: "/bin/zsh", cpuNs: 0, bellek: 5 * mb, baslangic: 1, uid: 501),
            900_002: Surec(pid: 900_002, ppid: 900_001, ad: "swift-build", yol: "/usr/bin/swift-build", cpuNs: 0,
                           bellek: 300 * mb, baslangic: 2, uid: 501),
            900_003: Surec(pid: 900_003, ppid: 900_002, ad: "swift-frontend", yol: "/usr/bin/swift-frontend", cpuNs: 0,
                           bellek: 700 * mb, baslangic: 3, uid: 501),
        ]
        let bulunan = KuyrukDisi.bul(kosanlar: [], enAzBayt: 100 * mb, surecler: ornek)
        XCTAssertEqual(bulunan.map(\.pid), [900_002])
        XCTAssertEqual(bulunan.first?.bellek, 1000 * mb, "ağacın toplam belleği")
    }
}
