import XCTest
@testable import HeadroomCore

/// İşin kimliği: işin okunur adı, proje adı, oturum başlığının kaynağı.
final class KimlikTests: XCTestCase {
    func testIsAdiBirlesikKomuttaAgirParcayiSecer() {
        let ornekler: [(String, String?)] = [
            ("sed -i '' 's/a/b/' x.swift && swift build 2>&1 | tail -5", "swift build"),
            ("cd /p && NODE_OPTIONS=--max-old-space-size=8192 pnpm vue-tsc --noEmit", "vue-tsc"),
            ("go test ./... -count=1", "go test"),
            ("npx playwright test e2e/", "Playwright"),
            ("pnpm exec vitest run", "vitest"),
            ("node node_modules/vue-tsc/bin/vue-tsc.js --noEmit", "vue-tsc"),
            ("node ./node_modules/typescript/bin/tsc -b", "tsc"),
            ("pnpm run build:prod", "pnpm build:prod"),
            ("make -j4 test-unit", "make test-unit"),
            ("cargo clippy --all", "cargo clippy"),
            ("./scripts/build.sh --install", "build.sh"),
            ("git status && go vet ./... && go test ./x", "go vet"),
            ("echo 'go test' > a.txt", nil),
            ("ls -la", nil),
        ]
        for (komut, beklenen) in ornekler {
            XCTAssertEqual(Siniflandirici.isAdi(komut: komut), beklenen, komut)
        }
        XCTAssertEqual(Siniflandirici.isAdi(komut: "cd x && deno test -A", ekKomutlar: ["agir": ["deno test"]]), "deno test")
    }

    func testProjeAdi() {
        XCTAssertEqual(Siniflandirici.projeAdi(kok: "/d/hay360", klasor: "/d/hay360-wt/web"), "hay360")
        XCTAssertEqual(Siniflandirici.projeAdi(kok: nil, klasor: "/tmp/deneme"), "deneme")
        XCTAssertEqual(Siniflandirici.isKlasoru(komut: "cd /a/b && go test", cwd: "/x"), "/a/b")
    }

    func oturum(_ ad: String, _ kaynak: String?) -> Oturum {
        Oturum(pid: 1, ad: ad, cwd: "/", durum: "busy", guncelleme: 0, adKaynagi: kaynak, kimlik: "s")
    }

    func testBaslikKaynakSirasi() {
        // --name ile verilen ad her şeyden önce gelir.
        let n = OturumBasligi.sec(oturum: oturum("F2026-01924 #2326", "user"), ozelBaslik: "Başka", aiBaslik: "AI")
        XCTAssertEqual(n?.baslik, "F2026-01924 #2326")
        XCTAssertEqual(n?.kaynak, .ad)
        // Türetilmiş ad varken transcript başlığı tercih edilir.
        let t = OturumBasligi.sec(oturum: oturum("omerfarukgezer-0b", "derived"), ozelBaslik: "Mac donma sorunu", aiBaslik: "X")
        XCTAssertEqual(t?.baslik, "Mac donma sorunu")
        XCTAssertEqual(t?.kaynak, .ozelBaslik)
        XCTAssertEqual(OturumBasligi.sec(oturum: oturum("o-1", "derived"), ozelBaslik: " ", aiBaslik: "AI başlık")?.kaynak, .aiBaslik)
        let d = OturumBasligi.sec(oturum: oturum("omerfarukgezer-0b", "derived"), ozelBaslik: nil, aiBaslik: nil)
        XCTAssertEqual(d?.baslik, "omerfarukgezer-0b")
        XCTAssertEqual(d?.kaynak, .turetilmis)
        XCTAssertNil(OturumBasligi.sec(oturum: nil, ozelBaslik: nil, aiBaslik: nil))
        // Uzun başlık kısaltılmaz.
        let uzun = String(repeating: "ç", count: 300)
        XCTAssertEqual(OturumBasligi.sec(oturum: nil, ozelBaslik: uzun, aiBaslik: nil)?.baslik.count, 300)
    }

    func testTranscriptBasliklariSonuncuyuAlir() {
        let metin = [
            #"{"type":"custom-title","customTitle":"Eski","sessionId":"s"}"#,
            #"{"type":"user","message":{"content":"\"custom-title\" yazısı geçen mesaj"}}"#,
            #"{"type":"ai-title","aiTitle":"AI başlık","sessionId":"s"}"#,
            #"{"type":"custom-title","customTitle":"Yeni","sessionId":"s"}"#,
            #"{"type":"assistant"}"#,
        ].joined(separator: "\n")
        let b = OturumBasligi.basliklar(metin)
        XCTAssertEqual(b.ozel, "Yeni")
        XCTAssertEqual(b.ai, "AI başlık")
    }

    func testKimlikAlanlariAyriDurur() {
        var b = Bilet(id: "x", sinif: "agir", komut: "go test", cwd: "/", oturum: "hay360-a8", oturumKimlik: "sid", simdi: 0)
        b.ajan = "general-purpose"
        var k = OturumKaydi()
        k.baslik = "F2026-01924 #2326"
        k.kaynak = .ad
        k.pid = 88515
        k.tty = "ttys016"
        b.oturumIsle(k)
        let d = Kuyruk.kimlikAlanlari(b)
        XCTAssertEqual(d["oturumBasligi"] as? String, "F2026-01924 #2326")
        XCTAssertEqual(d["oturumBaslikKaynagi"] as? String, "ad")
        XCTAssertEqual(d["ajan"] as? String, "general-purpose")
        XCTAssertEqual(d["oturumKimlik"] as? String, "sid")
        XCTAssertEqual(d["oturumPid"] as? Int, 88515)
        XCTAssertEqual(d["tty"] as? String, "ttys016")
        XCTAssertEqual(b.oturum, "hay360-a8", "ajan türü oturum adına yapıştırılmaz")
    }
}
