import Foundation

extension Siniflandirici {
    /// İşin adını veren desenler: desen + şablon ($1, $2 yakalanan parçalar). Komut konumunda (`onEk`) aranır.
    static let adDesenleri: [(desen: String, sablon: String)] = [
        (#"\S*?(vm-test\.sh)\b"#, "$1"),
        (#"(?:\S*/)?(tart\s+(?:run|clone))\b"#, "$1"),
        (yolOnu + #"playwright\b"#, "Playwright"),
        (yolOnu + #"puppeteer\b"#, "Puppeteer"),
        (#"(go\s+(?:test|build|vet|install))\b"#, "$1"),
        (#"node\s+(?:--?\S+\s+)*[^\s;&|()]*node_modules/[^\s;&|()]*?(vue-tsc|vitest|jest|eslint)\b"#, "$1"),
        (#"node\s+(?:--?\S+\s+)*[^\s;&|()]*node_modules/[^\s;&|()]*typescript/bin/tsc\b"#, "tsc"),
        (yolOnu + #"(gotestsum|golangci-lint|vitest|vue-tsc|tsc|jest|eslint)\b"#, "$1"),
        (#"(pytest)\b"#, "$1"),
        (#"(pnpm|npm|yarn|bun)\s+(?:run\s+)?(?:--\S+\s+)*([\w:.-]*(?:build|test|typecheck|type-check|lint|e2e)[\w:.-]*)"#, "$1 $2"),
        (#"(vite\s+build)\b"#, "$1"),
        (#"(swift\s+(?:build|test))\b"#, "$1"),
        (#"(xcodebuild)\b"#, "$1"),
        (#"(cargo\s+(?:build|test|check|clippy))\b"#, "$1"),
        (#"make\s+(?:(?:-\S+|\S+=\S+)\s+)*([\w.-]*(?:test|build|lint|check)[\w.-]*)"#, "make $1"),
        (#"(docker\s+(?:compose\s+)?build)\b"#, "$1"),
        (#"(?:(?:bash|sh|zsh)\s+)?[^\s;&|()]*?([\w-]*build[\w-]*\.sh)\b"#, "$1"),
    ]

    /// Sınıflandırmayı tutturan aracın okunur adı: birleşik komutta (`sed -i … && swift build`) ağır parça seçilir;
    /// birden çok ağır araç varsa komutta en önce geçen. Bulunamazsa nil. Saf fonksiyon.
    public static func isAdi(komut: String, ekKomutlar: [String: [String]] = [:]) -> String? {
        let tara = sadeKabuk(komut)
        let ns = tara as NSString
        let tum = NSRange(location: 0, length: ns.length)
        var enIyi: (yer: Int, ad: String)?
        func dene(_ desen: String, _ sablon: String) {
            guard let re = try? NSRegularExpression(pattern: onEk + "(?:" + desen + ")", options: [.anchorsMatchLines]),
                  let m = re.firstMatch(in: tara, range: tum) else { return }
            if let e = enIyi, e.yer <= m.range.location { return }
            let ad = re.replacementString(for: m, in: tara, offset: 0, template: sablon)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !ad.isEmpty { enIyi = (m.range.location, ad) }
        }
        for (_, komutlar) in ekKomutlar.sorted(by: { $0.key < $1.key }) {
            for k in komutlar {
                let parcalar = k.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
                if !parcalar.isEmpty { dene("(?:" + parcalar.joined(separator: #"\s+"#) + #")(?![\w-])"#, k) }
            }
        }
        for d in adDesenleri { dene(d.desen, d.sablon) }
        if let e = enIyi { return e.ad }
        if tutar(tara, #"(?:^|\s)--headless\b"#) { return "tarayıcı (--headless)" }
        if let re = try? NSRegularExpression(pattern: onEk + nodeBetik, options: [.anchorsMatchLines]),
           let m = re.firstMatch(in: tara, range: tum) {
            return "node " + (ns.substring(with: m.range(at: 1)) as NSString).lastPathComponent
        }
        return nil
    }

    /// Proje adı: depo kökünün (worktree'de ana deponun) son parçası; depoda değilse klasörün son parçası.
    public static func projeAdi(kok: String?, klasor: String) -> String {
        ((kok ?? klasor) as NSString).lastPathComponent
    }

    /// Komutun gerçekten koştuğu klasör (son `cd`, yoksa oturumun klasörü). Saf.
    public static func isKlasoru(komut: String, cwd: String) -> String {
        (calismaKlasoru(tara: sadeKabuk(komut), cwd: cwd) as NSString).standardizingPath
    }
}
