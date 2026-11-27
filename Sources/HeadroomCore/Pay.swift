import Foundation

/// Ölçerek karar planı, Faz 2: ağır işe çekirdek payı. Başka iş koşarken başlayan iş Mac'in bütün çekirdeklerine
/// yayılmasın diye başlarken kaç çekirdek kullanacağı söylenir (şimdilik yalnız Go). Koşan işin payı değişmez.
public enum PayDurumu: String, Codable, Sendable {
    /// Pay verildi (`Bilet.pay`).
    case verildi
    /// Komut ya da ortam kendi paralelliğini söylüyor (`-p`, `-parallel`, `GOMAXPROCS`); dokunulmadı.
    case kendi
    /// Mac boştu: koşan başka iş yok, kuyruk dışı yük düşük. İş tam hızla koşar.
    case bos
    /// Hesaplanan pay Mac'in bütün çekirdekleri kadar: sınır koymanın anlamı yok.
    case sinirsiz
}

public struct PayKarari: Equatable, Sendable {
    public var durum: PayDurumu
    /// Yalnız `.verildi` iken dolu.
    public var pay: Int?
    /// Karar anında Mac'teki boş çekirdek (yuvarlanmamış).
    public var bosCekirdek: Double
    /// İşin istediği: geçmişte (paysız koşularda) ölçülen tepe çekirdek, yoksa çekirdek sayısı.
    public var istek: Int

    public init(durum: PayDurumu, pay: Int? = nil, bosCekirdek: Double, istek: Int) {
        self.durum = durum
        self.pay = pay
        self.bosCekirdek = bosCekirdek
        self.istek = istek
    }
}

public enum PayKurali {
    /// Payın alt sınırı: daha azı Go'da paket derlemesini ve test ikilisini sıraya dizer, iş gereksiz uzar.
    public static let altSinir = 2

    /// Mac boş sayılırken kuyruk dışı yükün üst sınırı (çekirdek): çekirdek sayısının dörtte biri, en az 1,5.
    /// Açık Claude oturumları, tarayıcı ve OrbStack boştayken birlikte ~1 çekirdek tutuyor (27 Kas 2026 ölçümü).
    public static func bosEsigi(cekirdekSayisi: Int) -> Double { max(1.5, Double(cekirdekSayisi) * 0.25) }

    /// pay = min(işin istediği, Mac'teki boş çekirdek), alt sınır 2. Mac boşsa ya da pay bütün çekirdeklere ulaşıyorsa
    /// pay verilmez.
    /// - doluCekirdek: Mac'te o an dolu çekirdek (kuyruk işleri dahil).
    /// - digerKosan: o an koşan öbür kuyruk işleri.
    /// - gecmisTepe: aynı işin paysız koşularında ölçülen tepe çekirdek; yoksa nil.
    public static func hesapla(cekirdekSayisi: Int, doluCekirdek: Double, digerKosan: Int, gecmisTepe: Double?) -> PayKarari {
        let n = max(1, cekirdekSayisi)
        let dolu = max(0, doluCekirdek)
        let bos = max(0, Double(n) - dolu)
        let istek = gecmisTepe.map { min(n, max(1, Int($0.rounded(.up)))) } ?? n
        if digerKosan == 0 && dolu < bosEsigi(cekirdekSayisi: n) {
            return PayKarari(durum: .bos, bosCekirdek: bos, istek: istek)
        }
        let pay = max(altSinir, min(istek, Int(bos.rounded(.down))))
        if pay >= n { return PayKarari(durum: .sinirsiz, bosCekirdek: bos, istek: istek) }
        return PayKarari(durum: .verildi, pay: pay, bosCekirdek: bos, istek: istek)
    }

    /// Geçmiş kayıtlardan payın girdisi: payla koşmamış, kaçak olmayan son koşuların en yüksek tepe çekirdeği.
    /// Payla koşan işin tepesi payına yakın olur; onu saymak payı her koşuda biraz daha küçültürdü.
    public static func gecmisTepe(_ kayitlar: [BellekKaydi]) -> Double? {
        kayitlar.filter { $0.pay == nil && $0.kacak != true }.compactMap(\.tepeCekirdek).filter { $0 > 0 }.max()
    }
}

/// Go araçlarına pay: `GOFLAGS=-p` (aynı anda derlenen/koşan paket sayısı) ve `GOMAXPROCS` (her sürecin, test
/// ikilisinin de, kullanabileceği çekirdek; `-parallel` ve derleyicinin `-c` varsayılanı da buradan). Komut metnine
/// dokunulmaz; kullanıcının yazdığı bayrak her zaman kazanır.
///
/// Aynı anda en çok `-p` test ikilisi koşar, her biri `GOMAXPROCS` kadar çekirdek kullanır: toplam p × GOMAXPROCS.
/// İkisine birden pay verilirse iş pay² çekirdeğe yayılır (27 Kas 2026 ölçüldü: pay 2 → `-p=2 GOMAXPROCS=2` ile
/// sürekli ~4 çekirdek). Bu yüzden pay ikiye bölünür, çarpım payı geçmez: p = ⌊√pay⌋, GOMAXPROCS = ⌊pay / p⌋.
/// pay 2 → 1×2, 3 → 1×3, 4 → 2×2, 6 → 2×3. GOMAXPROCS'un büyük tarafta kalması tek paketin `t.Parallel` testlerini
/// ve tek paketlik komutu (`go test ./pkg`) korur.
public enum GoPayi {
    /// Payın `-p` ve `GOMAXPROCS` bölüşümü; çarpım payı geçmez.
    public static func bolus(pay: Int) -> (paket: Int, gomaxprocs: Int) {
        let n = max(1, pay)
        let p = max(1, Int(Double(n).squareRoot()))
        return (p, max(1, n / p))
    }

    static let komutDeseni = Siniflandirici.onEk + #"go\s+(?:test|build|vet)\b"#
    /// Komutta kendi paralellik ayarı: `-p 4`, `-p=4`, `-parallel 2`, `-test.parallel=2`, `GOMAXPROCS=…`, `GOFLAGS=…`.
    static let kendiDesenleri = [
        #"(?:^|\s)-p(?:=|\s+)\d"#,
        #"(?:^|\s)--?(?:test\.)?parallel(?:=|\s+)\d"#,
        #"(?:^|[\s;&|(])(?:export\s+)?GOMAXPROCS="#,
        #"(?:^|[\s;&|(])(?:export\s+)?GOFLAGS="#,
    ]

    /// Komut (tırnak ve heredoc dışında) komut konumunda `go test`, `go build` ya da `go vet` çağırıyor mu?
    public static func goKomutuMu(_ komut: String) -> Bool {
        Siniflandirici.tutar(Siniflandirici.sadeKabuk(komut), komutDeseni)
    }

    /// Komut ya da ortam paralelliği kendisi belirliyor mu? Öyleyse pay verilmez.
    public static func kendiPayi(komut: String, ortam: [String: String]) -> Bool {
        if let g = ortam["GOMAXPROCS"], !g.isEmpty { return true }
        if let f = ortam["GOFLAGS"], f.range(of: #"(?:^|\s)-(?:p|parallel|test\.parallel)="#, options: .regularExpression) != nil {
            return true
        }
        let tara = Siniflandirici.sadeKabuk(komut)
        return kendiDesenleri.contains { Siniflandirici.tutar(tara, $0) }
    }

    /// Payın ortam değişkenleri; var olan `GOFLAGS` korunur.
    public static func ortam(pay: Int, mevcut: [String: String]) -> [String: String] {
        let b = bolus(pay: pay)
        let flags = mevcut["GOFLAGS"].flatMap { $0.isEmpty ? nil : $0 }.map { $0 + " -p=\(b.paket)" } ?? "-p=\(b.paket)"
        return ["GOMAXPROCS": String(b.gomaxprocs), "GOFLAGS": flags, "HEADROOM_PAY": String(pay)]
    }

    /// Hook'un sardığı komutun `source` ettiği dosyanın içeriği. Yalnız sabit atamalar: bash ve zsh'ta aynı çalışır,
    /// var olan `GOFLAGS` kabuğun kendisinde genişletilir.
    public static func ortamDosyasi(pay: Int) -> String {
        let b = bolus(pay: pay)
        return """
        # headroom çekirdek payı: \(pay) = \(b.paket) paket × \(b.gomaxprocs) çekirdek
        export GOMAXPROCS=\(b.gomaxprocs)
        export GOFLAGS="${GOFLAGS:+$GOFLAGS }-p=\(b.paket)"
        export HEADROOM_PAY=\(pay)

        """
    }
}

/// Bilet başına pay dosyası: `<kök>/pay/<bilet>.sh`. `headroom al` slot verince yazar, bilet silinince silinir.
public enum PayDosyasi {
    public static func yol(_ id: String) -> URL { Yollar.paylar.appendingPathComponent("\(id).sh") }

    public static func yaz(id: String, icerik: String) -> Bool {
        try? FileManager.default.createDirectory(at: Yollar.paylar, withIntermediateDirectories: true)
        return (try? icerik.write(to: yol(id), atomically: true, encoding: .utf8)) != nil
    }

    public static func sil(_ id: String) { try? FileManager.default.removeItem(at: yol(id)) }

    /// Bileti kalmamış ve 60 sn'den eski pay dosyalarını siler (kilit altında, `temizle`).
    static func yetimleriSil(biletler: Set<String>, simdi: Double) {
        let fm = FileManager.default
        guard let adlar = try? fm.contentsOfDirectory(atPath: Yollar.paylar.path) else { return }
        for ad in adlar where ad.hasSuffix(".sh") && !biletler.contains(String(ad.dropLast(3))) {
            let y = Yollar.paylar.appendingPathComponent(ad)
            let t = ((try? fm.attributesOfItem(atPath: y.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            if simdi - t > 60 { try? fm.removeItem(at: y) }
        }
    }
}

public extension Bilet {
    /// Koşan iş satırındaki pay metni: "pay 3 çekirdek (Mac'te 3 boş çekirdek vardı)", "kendi payı"; yoksa nil.
    var payMetni: String? {
        switch payDurum.flatMap(PayDurumu.init(rawValue:)) {
        case .verildi:
            guard let p = pay else { return nil }
            var s = "pay \(p) çekirdek"
            if let b = payBos { s += " (Mac'te \(Int(b.rounded(.down))) boş çekirdek vardı)" }
            return s
        case .kendi: return "kendi payı"
        default: return nil
        }
    }
}
