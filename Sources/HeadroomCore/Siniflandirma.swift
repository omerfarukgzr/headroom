import Foundation

/// Bir kabuk komutunun ağır iş olup olmadığına ve hangi sınıfa girdiğine karar verir.
/// Yalnız kabuğun gerçekten çalıştıracağı kısma bakar: tırnak içi metin ve heredoc gövdesi sayılmaz.
public enum Siniflandirici {
    /// Ortam atamaları: `A=1 B=2 komut`.
    static let atama = #"(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)*"#

    /// Komutu başka bir komutun arkasına saklayan sarmalayıcılar. `timeout` süresiyle birlikte atlanır.
    /// `lockf [-kns] [-t sn] <kilit dosyası> komut`: seçenekleri ve kilit dosyasıyla birlikte atlanır.
    static let sarmalayici = #"(?:time|nice|nohup|caffeinate|command|env|xargs|npx|bunx|pnpm\s+exec|pnpm\s+dlx|npm\s+exec|yarn|pnpm|lockf(?:\s+-t\s+\d+|\s+-[kns]+)*\s+\S+|g?timeout\s+(?:-\S+\s+)*(?:[\d.]+[smhd]?\s+)?[\d.]+[smhd]?)"#

    /// Komut konumu: satır başı ya da `;`, `&&`, `|`, `(` sonrası; ortam atamaları ve sarmalayıcılar atlanır.
    /// Sarmalayıcının seçenekleri (`-n 10` gibi sayı alanlar dahil) ve ardından gelen atamalar da atlanır:
    /// `env A=1 go test`, `timeout 600 node betik.mjs`, `… | xargs pnpm exec eslint`.
    static let onEk = #"(?:^|[;&|(\n])\s*"# + atama + "(?:" + sarmalayici + #"\s+(?:-\S+\s+(?:\d+\s+)?)*"# + atama + ")*"

    /// Aracın yolla çağrılması: `./node_modules/.bin/vue-tsc`, `/x/bin/eslint`.
    static let yolOnu = #"(?:[^\s;&|()'"]*/)?"#

    /// Sıra önemli: ilk tutan sınıf kazanır.
    static let araclar: [(sinif: String, desenler: [String])] = [
        ("vm", [
            #"\S*vm-test\.sh\b"#,
            #"(?:\S*/)?tart\s+(?:run|clone)\b"#,
        ]),
        ("tarayici", [
            yolOnu + #"playwright\b"#,
            yolOnu + #"puppeteer\b"#,
        ]),
        ("agir", [
            #"go\s+(?:test|build|vet|install)\b"#,
            yolOnu + #"gotestsum\b"#,
            yolOnu + #"golangci-lint\b"#,
            yolOnu + #"vitest\b"#,
            yolOnu + #"vue-tsc\b"#,
            yolOnu + #"tsc\b"#,
            yolOnu + #"jest\b"#,
            yolOnu + #"eslint\b"#,
            #"pytest\b"#,
            // `node node_modules/vue-tsc/bin/vue-tsc.js`: araç node'a yol olarak verilmiş (17 Kas 2026'da bu biçim
            // sıraya girmeden koştu ve makineyi kilitledi).
            #"node\s+(?:--?\S+\s+)*[^\s;&|()]*node_modules/[^\s;&|()]*(?:vue-tsc|typescript/bin/tsc|vitest|jest|eslint)\b"#,
            #"(?:pnpm|npm|yarn|bun)\s+(?:run\s+)?(?:--\S+\s+)*[\w:.-]*(?:build|test|typecheck|type-check|lint|e2e)[\w:.-]*"#,
            #"vite\s+build\b"#,
            #"swift\s+(?:build|test)\b"#,
            #"xcodebuild\b"#,
            // `flutter build ios` xcodebuild'i kendi içinden açar; hook yalnız üstteki komutu görür (2 Ara 2026'da
            // flutter test + build kuyruğa girmeden koştu, yük 45'e çıktı).
            yolOnu + #"(?:fvm\s+)?(?:flutter|dart)\s+(?:(?:-\S+)\s+)*(?:test|build|analyze|drive|integration_test)\b"#,
            #"cargo\s+(?:build|test|check|clippy)\b"#,
            #"make\s+(?:(?:-\S+|\S+=\S+)\s+)*[\w.-]*(?:test|build|lint|check)[\w.-]*"#,
            #"docker\s+(?:compose\s+)?build\b"#,
            #"(?:(?:bash|sh|zsh)\s+)?\S*build[\w-]*\.sh\b"#,
        ]),
    ]

    /// Komut konumuna bağlı olmayan desenler.
    static let hamDesenler: [(sinif: String, desen: String)] = [
        ("tarayici", #"(?:^|\s)--headless\b"#),
    ]

    /// Ekranda gösterilen komut adları (desenlerin okunur hali).
    public static let gosterim: [String: [String]] = [
        "agir": ["go test", "go build", "go vet", "vitest", "vue-tsc", "tsc", "jest", "eslint", "pytest", "pnpm build",
                 "pnpm test", "pnpm lint", "vite build", "swift build", "xcodebuild", "flutter test", "flutter build", "cargo build", "make test",
                 "docker build", "build.sh"],
        "tarayici": ["playwright", "puppeteer", "--headless", "node betik.mjs"],
        "vm": ["vm-test.sh", "tart run"],
    ]

    public static let aciklama: [String: String] = [
        "agir": "Test ve derleme. İşlemciyi ve belleği en çok bunlar yer.",
        "tarayici": "Görünmez tarayıcı açan işler. Her biri ayrı bir Chrome başlatır.",
        "vm": "Sanal Mac'te koşan ekran testleri. Tek başına 4 GB bellek alır.",
    ]

    static let nodeBetik = #"node\s+(?:--?\S+\s+)*([^\s;&|)]+\.(?:mjs|cjs|js|ts))"#

    public static func sinif(komut: String, cwd: String, ayarlar: Ayarlar) -> String? {
        // Zaten kuyruktan geçen komut ikinci kez sarılmaz. `sira` eski ad, `hr` takma ad; üçü de aynı ikili.
        if komut.range(of: #"(?:^|[\s/])(?:headroom|hr|sira)['"]?\s+(?:al|kos)\b"#, options: .regularExpression) != nil { return nil }
        let tara = sadeKabuk(komut)

        for (sinif, desenler) in ayarlar.ekDesenler.sorted(by: { $0.key < $1.key }) {
            for d in desenler where tutar(tara, d) { return sinif }
        }
        for (sinif, komutlar) in ayarlar.ekKomutlar.sorted(by: { $0.key < $1.key }) {
            for k in komutlar where komutTutar(tara: tara, kalip: k) { return sinif }
        }
        for (sinif, desenler) in araclar {
            for d in desenler where tutar(tara, onEk + "(?:" + d + ")") { return sinif }
            if sinif == "tarayici" {
                for h in hamDesenler where h.sinif == sinif && tutar(tara, h.desen) { return sinif }
                if nodeTarayiciAciyor(tara: tara, komut: komut, cwd: cwd) { return sinif }
            }
        }
        return nil
    }

    /// Kullanıcının düz metin yazdığı komutun desenleri (`onEk` hariç). Kelimeler arası boşluk esnek, son kelimeden
    /// sonra kelime sınırı. İlk kelime yolla çağrılabilir (`./node_modules/.bin/vue-tsc`) ya da node'a yol olarak
    /// verilebilir (`node node_modules/vue-tsc/bin/vue-tsc.js --noEmit`). Boş metinde boş dizi.
    static func komutDesenleri(_ kalip: String) -> [String] {
        let parcalar = kalip.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard let ilk = parcalar.first else { return [] }
        let kalan = parcalar.dropFirst().map { #"\s+"# + $0 }.joined()
        var desenler = [yolOnu + ilk + kalan + #"(?![\w-])"#]
        if ilk != "node" {
            desenler.append(#"node\s+(?:--?\S+\s+)*[^\s;&|()]*node_modules/(?:[^\s;&|()]*/)?"# + ilk
                + #"(?![\w-])[^\s;&|()]*"# + kalan + #"(?![\w-])"#)
        }
        return desenler
    }

    /// Düz metin komut, komutun çalışacak kısmında (tırnak ve heredoc dışı) komut konumunda geçiyor mu?
    /// Sarmalayıcılar (`env`, `timeout`, `pnpm exec`, `npx`, `xargs` …) atlanır. `tara` = `sadeKabuk(komut)`.
    static func komutTutar(tara: String, kalip: String) -> Bool {
        komutDesenleri(kalip).contains { tutar(tara, onEk + "(?:" + $0 + ")") }
    }

    /// Ham komut için `komutTutar`.
    public static func komutTutar(komut: String, kalip: String) -> Bool {
        komutTutar(tara: sadeKabuk(komut), kalip: kalip)
    }

    /// Komuta uyan ilk ret kuralı. Kökü olan kural yalnız işin klasör kökü (`Tahminci.kok`; worktree ana depoya
    /// bağlanır) kuralın kökü ya da altındaysa geçerlidir. Kuralın kökü de aynı yoldan çözülür.
    public static func retKurali(komut: String, cwd: String, kurallar: [RetKurali]) -> RetKurali? {
        guard !kurallar.isEmpty else { return nil }
        let tara = sadeKabuk(komut)
        var isKoku: String?
        for k in kurallar where komutTutar(tara: tara, kalip: k.komut) {
            guard let kok = k.kok else { return k }
            if isKoku == nil { isKoku = Tahminci.kok(komut: komut, cwd: cwd) }
            let kuralKoku = Tahminci.kok(komut: "", cwd: (kok as NSString).expandingTildeInPath)
            if let i = isKoku, i == kuralKoku || i.hasPrefix(kuralKoku.hasSuffix("/") ? kuralKoku : kuralKoku + "/") { return k }
        }
        return nil
    }

    /// Heredoc gövdelerini ve tırnak içlerini atar.
    static func sadeKabuk(_ komut: String) -> String {
        var metin = heredocsuz(komut)
        for desen in [#"'[^']*'"#, #""(?:[^"\\]|\\.)*""#] {
            metin = metin.replacingOccurrences(of: desen, with: "''", options: .regularExpression)
        }
        return metin
    }

    /// Yalnız heredoc gövdelerini atar; tırnaklar kalır.
    static func heredocsuz(_ komut: String) -> String {
        var satirlar: [String] = []
        var bitis: String?
        let heredoc = try? NSRegularExpression(pattern: #"<<-?\s*['"]?([A-Za-z_][A-Za-z0-9_]*)['"]?"#)
        for satir in komut.components(separatedBy: "\n") {
            if let b = bitis {
                if satir.trimmingCharacters(in: .whitespaces) == b { bitis = nil }
                continue
            }
            satirlar.append(satir)
            let ns = satir as NSString
            if let m = heredoc?.firstMatch(in: satir, range: NSRange(location: 0, length: ns.length)) {
                bitis = ns.substring(with: m.range(at: 1))
            }
        }
        return satirlar.joined(separator: "\n")
    }

    static func tutar(_ metin: String, _ desen: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: desen, options: [.anchorsMatchLines]) else { return false }
        return re.firstMatch(in: metin, range: NSRange(location: 0, length: (metin as NSString).length)) != nil
    }

    /// `node betik.mjs` tarayıcı açıyor mu? Betiğe ve bir kademe yerel import'larına bakar.
    static func nodeTarayiciAciyor(tara: String, komut: String, cwd: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: onEk + nodeBetik, options: [.anchorsMatchLines]) else { return false }
        let ns = tara as NSString
        let eslesmeler = re.matches(in: tara, range: NSRange(location: 0, length: ns.length))
        guard !eslesmeler.isEmpty else { return false }
        let klasor = calismaKlasoru(tara: tara, cwd: cwd)
        for m in eslesmeler {
            let betik = cozumle(ns.substring(with: m.range(at: 1)), klasor)
            guard let icerik = oku(betik) else { continue }
            if tarayiciIzi(icerik) { return true }
            for yerel in yerelImportlar(icerik) {
                let yol = cozumle(yerel, (betik as NSString).deletingLastPathComponent)
                for aday in [yol, yol + ".mjs", yol + ".js", yol + ".ts"] {
                    if let ic = oku(aday), tarayiciIzi(ic) { return true }
                }
            }
        }
        return false
    }

    static func tarayiciIzi(_ icerik: String) -> Bool {
        icerik.range(of: #"playwright|puppeteer|chrome-launcher|selenium-webdriver"#, options: .regularExpression) != nil
    }

    static func yerelImportlar(_ icerik: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"(?:from|import|require\()\s*['"](\.{1,2}/[^'"]+)['"]"#) else { return [] }
        let ns = icerik as NSString
        return re.matches(in: icerik, range: NSRange(location: 0, length: ns.length)).prefix(20).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    static func oku(_ yol: String) -> String? {
        guard let ozellik = try? FileManager.default.attributesOfItem(atPath: yol),
              let boyut = ozellik[.size] as? Int, boyut < 400_000 else { return nil }
        return try? String(contentsOfFile: yol, encoding: .utf8)
    }

    static func cozumle(_ yol: String, _ klasor: String) -> String {
        let acik = (yol as NSString).expandingTildeInPath
        if acik.hasPrefix("/") { return acik }
        return ((klasor as NSString).appendingPathComponent(acik) as NSString).standardizingPath
    }

    /// Komuttaki son `cd <klasör>`, yoksa oturumun klasörü.
    static func calismaKlasoru(tara: String, cwd: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"(?:^|[;&|(\n])\s*cd\s+([^\s;&|)]+)"#, options: [.anchorsMatchLines]) else { return cwd }
        let ns = tara as NSString
        guard let son = re.matches(in: tara, range: NSRange(location: 0, length: ns.length)).last else { return cwd }
        return cozumle(ns.substring(with: son.range(at: 1)), cwd)
    }
}
