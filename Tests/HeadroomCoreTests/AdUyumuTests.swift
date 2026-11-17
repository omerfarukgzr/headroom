import XCTest
@testable import HeadroomCore

/// Sıra → Headroom ad değişikliğinde eski adların okunmaya devam ettiğini gösterir.
final class AdUyumuTests: XCTestCase {
    func testOrtamYeniAdOnceEskiAdSonra() {
        XCTAssertEqual(Ortam.deger("DIZIN", ortam: ["HEADROOM_DIZIN": "/yeni", "SIRA_DIZIN": "/eski"]), "/yeni")
        XCTAssertEqual(Ortam.deger("DIZIN", ortam: ["SIRA_DIZIN": "/eski"]), "/eski")
        XCTAssertEqual(Ortam.deger("DIZIN", ortam: ["HEADROOM_DIZIN": "", "SIRA_DIZIN": "/eski"]), "/eski")
        XCTAssertEqual(Ortam.deger("SAHTE_ODA", ortam: ["SIRA_SAHTE_ODA": "1234"]), "1234")
        XCTAssertEqual(Ortam.deger("SINYAL_YOK", ortam: ["HEADROOM_SINYAL_YOK": "1"]), "1")
        XCTAssertNil(Ortam.deger("DIZIN", ortam: [:]))
    }

    func testSahteDegerEskiAdla() {
        setenv("SIRA_SAHTE_ODA", "4321", 1)
        defer { unsetenv("SIRA_SAHTE_ODA"); unsetenv("HEADROOM_SAHTE_ODA") }
        XCTAssertEqual(Makine.sahte("SAHTE_ODA"), 4321)
        setenv("HEADROOM_SAHTE_ODA", "8000", 1)
        XCTAssertEqual(Makine.sahte("SAHTE_ODA"), 8000)
    }

    /// Çözme sırası: ortam → ~/.config/headroom → (yalnız o yoksa) ~/.config/sira → ~/.config/headroom.
    func testKlasorCozmeSirasi() throws {
        let fm = FileManager.default
        let ev = fm.temporaryDirectory.appendingPathComponent("headroom-ev-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: ev) }
        let konfig = ev.appendingPathComponent(".config")
        let yeni = konfig.appendingPathComponent("headroom").path
        let eski = konfig.appendingPathComponent("sira").path
        func coz(_ ortam: [String: String] = [:]) -> String { Yollar.kokCoz(ortam: ortam, ev: ev).path }

        // Hiçbiri yok: yeni yer (oluşturmayı ilk yazan yapar).
        XCTAssertEqual(coz(), yeni)
        // Yalnız eski klasör var: taşımadan onu kullanır.
        try fm.createDirectory(atPath: eski, withIntermediateDirectories: true)
        XCTAssertEqual(coz(), eski)
        XCTAssertTrue(fm.fileExists(atPath: eski))
        XCTAssertFalse(fm.fileExists(atPath: yeni))
        // Ortam değişkeni her şeyden önce gelir; eski adı da okunur.
        XCTAssertEqual(coz(["SIRA_DIZIN": "/x/eski"]), "/x/eski")
        XCTAssertEqual(coz(["HEADROOM_DIZIN": "/x/yeni", "SIRA_DIZIN": "/x/eski"]), "/x/yeni")
        // İkisi de var: yeni kazanır.
        try fm.createDirectory(atPath: yeni, withIntermediateDirectories: true)
        XCTAssertEqual(coz(), yeni)
        // Geçişten sonraki hal: eski yol yeni klasöre giden bağ.
        try fm.removeItem(atPath: eski)
        try fm.createSymbolicLink(atPath: eski, withDestinationPath: "headroom")
        XCTAssertEqual(coz(), yeni)
        // Yeni klasör yok, eski ad bir dosya: eski kullanılmaz.
        try fm.removeItem(atPath: eski)
        try fm.removeItem(atPath: yeni)
        try Data().write(to: URL(fileURLWithPath: eski))
        XCTAssertEqual(coz(), yeni)
    }

    func testFanYardimcisiYollari() {
        XCTAssertEqual(Fan.kurulumYolu, "/usr/local/libexec/headroom-fan")
        XCTAssertEqual(Fan.eskiYol, "/usr/local/libexec/sira-fan")
        XCTAssertFalse(Fan.yetkili("/yok/boyle/bir/dosya"))
    }
}
