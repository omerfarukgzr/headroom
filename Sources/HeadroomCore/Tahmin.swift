import Darwin
import Foundation

public enum TahminKaynak: String, Codable, Sendable {
    /// Komuttaki `HEADROOM_BELLEK=<MB>` ataması.
    case bildirim
    /// Komuttaki `--max-old-space-size=N` (doğrudan ya da `NODE_OPTIONS` içinde).
    case yigin
    /// Aynı anahtarın geçmişte ölçülen tepe ayak izi × çarpan.
    case gecmis
    /// Sınıf varsayılanı (ayarlardaki `sinifBellek`).
    case sinif
}

public struct Tahmin: Equatable, Sendable {
    public var mb: Int
    public var kaynak: TahminKaynak
    public var aciklama: String
}

/// Bir işin ne kadar bellek isteyeceğini tahmin eder. Hepsi saf fonksiyon (yalnız `kok` dosya sistemine bakar).
public enum Tahminci {
    /// Geçmişten tahminde kaçak kayıtlar ve tepesi Mac'in kapasitesini (`kapasiteMB`; verilmezse bu Mac'inki) aşan
    /// kayıtlar sayılmaz: fiziksel olarak mümkün olmayan ölçüm işin ihtiyacı değildir (18 Kas 2026: 46 GB'lık sonsuz
    /// döngü tepesi aynı komutu 55,6 GB tahminle onay beklemeye kilitlemişti).
    public static func tahmin(komut: String, sinif: String, ayar: Ayarlar, gecmis: [BellekKaydi], kapasiteMB: Int? = nil) -> Tahmin {
        if let mb = bildirim(komut) {
            // Mesaj komutta yazan adı söyler (eski `SIRA_BELLEK=` yazıldıysa o).
            let ad = komut.contains("HEADROOM_BELLEK=") || !komut.contains("SIRA_BELLEK=") ? "HEADROOM_BELLEK" : "SIRA_BELLEK"
            return Tahmin(mb: max(64, mb), kaynak: .bildirim, aciklama: "komuttaki \(ad)=\(mb)")
        }
        if let mb = yigin(komut) {
            return Tahmin(mb: max(64, mb), kaynak: .yigin, aciklama: "komuttaki --max-old-space-size=\(mb)")
        }
        let kapasite = kapasiteMB ?? ayar.kapasiteMB(ramMB: Kacak.fizikselRamMB)
        let sayilir = { (k: BellekKaydi) in k.kacak != true && kapasite.map { k.tepeMB <= $0 } != false }
        let gecerli = gecmis.filter(sayilir)
        let atilan = gecmis.suffix(5).filter { !sayilir($0) }.count
        let not = atilan > 0 ? " (Mac'e sığmayan \(atilan) ölçüm sayılmadı)" : ""
        let son = gecerli.suffix(5)
        if let tepe = son.map(\.tepeMB).max(), tepe > 0 {
            let mb = max(64, Int((Double(tepe) * ayar.gecmisCarpani).rounded()))
            let carpan = String(format: "%.2g", ayar.gecmisCarpani).replacingOccurrences(of: ".", with: ",")
            return Tahmin(mb: mb, kaynak: .gecmis,
                          aciklama: "aynı komutun son \(son.count) koşusunun tepesi \(Bicim.mb(tepe)) × \(carpan)" + not)
        }
        return Tahmin(mb: ayar.sinifTahmini(sinif), kaynak: .sinif, aciklama: "\(Sinif.ad(sinif)) için varsayılan" + not)
    }

    /// `HEADROOM_BELLEK=6000`, `HEADROOM_BELLEK=6G`, `HEADROOM_BELLEK=512M` → MB. Eski ad `SIRA_BELLEK=` de tanınır.
    public static func bildirim(_ komut: String) -> Int? {
        let metin = Siniflandirici.heredocsuz(komut)
        guard let re = try? NSRegularExpression(pattern: #"(?:^|[\s;&|(])(?:HEADROOM|SIRA)_BELLEK=['"]?(\d+(?:[.,]\d+)?)([KkMmGg])?"#),
              let m = re.firstMatch(in: metin, range: NSRange(location: 0, length: (metin as NSString).length)) else { return nil }
        let ns = metin as NSString
        guard let sayi = Double(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: ".")) else { return nil }
        let birim = m.range(at: 2).location == NSNotFound ? "m" : ns.substring(with: m.range(at: 2)).lowercased()
        switch birim {
        case "g": return Int(sayi * 1024)
        case "k": return max(1, Int(sayi / 1024))
        default: return Int(sayi)
        }
    }

    /// Komuttaki en büyük `--max-old-space-size` (MB). Tırnak içinde de aranır: `NODE_OPTIONS="--max-old-space-size=8192"`.
    public static func yigin(_ komut: String) -> Int? {
        let metin = Siniflandirici.heredocsuz(komut)
        guard let re = try? NSRegularExpression(pattern: #"--max-old-space-size[=\s]+(\d+)"#) else { return nil }
        let ns = metin as NSString
        return re.matches(in: metin, range: NSRange(location: 0, length: ns.length))
            .compactMap { Int(ns.substring(with: $0.range(at: 1))) }.max()
    }

    /// Normalleştirilmiş komut imzası: `cd`, ortam atamaları (NODE_OPTIONS dahil), `env`/`timeout`/`time`/`nice`,
    /// heap bayrağı, yönlendirmeler ve çıktı süzgeçleri (`| tail`, `| grep` …) atılır. Aynı işin farklı yazılışları
    /// ("daha büyük heap ile yeniden") aynı imzaya düşer.
    public static func imza(_ komut: String) -> String {
        var s = Siniflandirici.heredocsuz(komut).replacingOccurrences(of: "\n", with: " ; ")
        let ayir = #"(^\s*|[;&|(]\s*)"#
        let adimlar: [(String, String)] = [
            (ayir + #"cd\s+(?:"[^"]*"|'[^']*'|[^\s;&|]+)\s*(?:&&|;)\s*"#, "$1"),
            (#"(^|[\s;&|(])[A-Za-z_][A-Za-z0-9_]*=(?:"[^"]*"|'[^']*'|[^\s;&|]*)(?=\s|$)"#, "$1"),
            (ayir + #"(?:env|time|nohup|caffeinate|nice(?:\s+-n\s*-?\d+)?|g?timeout(?:\s+-\S+)*(?:\s+-?\S+)?\s+[\d.]+[smhd]?)\s+"#, "$1"),
            (#"--max-old-space-size[=\s]+\d+"#, ""),
            (#"\s*\d*>&\d"#, ""),
            (#"\s*\d*>\s*/dev/null"#, ""),
            (#"\|\s*(?:tail|head|grep|egrep|cat|tee|less|sort|uniq|wc|cut|sed|awk)\b[^|;&]*"#, ""),
            (#"\s+"#, " "),
            (#"(?:\s*(?:;|&&))+\s*$"#, ""),
            (#"^\s*(?:;|&&)\s*"#, ""),
        ]
        // Ortam ataması ve sarmalayıcılar zincirlenebilir (`env A=1 timeout 60 go test`); birkaç tur yeter.
        for _ in 0..<3 {
            for (desen, yerine) in adimlar { s = s.replacingOccurrences(of: desen, with: yerine, options: .regularExpression) }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// İşin çalışma klasörü kökü: komuttaki son `cd` (yoksa oturumun klasörü), git deposunun içindeyse
    /// "ana depo kökü + depodaki göreli yol". Worktree'ler ana depoya bağlanır: aynı projenin bütün
    /// worktree'leri aynı geçmişi paylaşır.
    public static func kok(komut: String, cwd: String) -> String {
        let klasor = Siniflandirici.calismaKlasoru(tara: Siniflandirici.sadeKabuk(komut), cwd: cwd)
        let fm = FileManager.default
        var yol = (klasor as NSString).standardizingPath
        var goreli: [String] = []
        while yol.count > 1 {
            let git = (yol as NSString).appendingPathComponent(".git")
            var klasorMu: ObjCBool = false
            if fm.fileExists(atPath: git, isDirectory: &klasorMu) {
                var kok = yol
                if !klasorMu.boolValue, let ic = try? String(contentsOfFile: git, encoding: .utf8),
                   let r = ic.range(of: "gitdir:") {
                    let hedef = ic[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if let w = hedef.range(of: "/.git/worktrees/") { kok = String(hedef[..<w.lowerBound]) }
                }
                return ([kok] + goreli.reversed()).joined(separator: "/")
            }
            goreli.append((yol as NSString).lastPathComponent)
            yol = (yol as NSString).deletingLastPathComponent
        }
        return (klasor as NSString).standardizingPath
    }

    public static func anahtar(komut: String, cwd: String) -> String { kok(komut: komut, cwd: cwd) + " :: " + imza(komut) }

    /// İş adı anahtarı: aynı kök + işin adı (`pnpm typecheck:native`, `go build`). Claude aynı ağır işi her seferinde
    /// başka bir birleşik satırla yazar (`> log; echo rc=$?; tail …`, öndeki `python3 - <<EOF` adımları); tam imza
    /// tutmayınca tahmin buna düşer. 17–19 Kas 2026: tam imza işlerin %10'unu tanıyordu, iş adıyla %79.
    public static func adAnahtari(anahtar: String, isAdi: String?) -> String? {
        guard let ad = isAdi?.trimmingCharacters(in: .whitespaces), !ad.isEmpty,
              let r = anahtar.range(of: " :: ") else { return nil }
        return String(anahtar[..<r.lowerBound]) + " :: ad: " + ad
    }
}

// MARK: - Geçmiş tepe ayak izleri

public struct BellekKaydi: Codable, Equatable, Sendable {
    public var tepeMB: Int
    public var sure: Int
    public var zaman: Double
    public var cikis: Int32?
    /// Bellek yüzünden sonlandı mı (`BitisTuru.bellek`); soğuma buna bakar. Eski kayıtlarda yok.
    public var bellek: Bool?
    public var fis: String?
    /// Kaçak diye durduruldu (`BitisTuru.kacak`): tepesi tahmine, bitişi soğumaya girmez.
    public var kacak: Bool?
    /// Faz 1 (eski kayıtlarda yok): ortalama ve tepe çekirdek, o sıradaki Docker çekirdeği (ortalama), birlikte koşan
    /// en çok iş sayısı (0 = tek başına).
    public var cekirdek: Double?
    public var tepeCekirdek: Double?
    public var dockerCekirdek: Double?
    public var birlikte: Int?
    /// Faz 2: koşu bu çekirdek payıyla yapıldı; tepe çekirdeği paya girmez, tek başına süreye sayılmaz.
    public var pay: Int?
    public init(tepeMB: Int, sure: Int, zaman: Double, cikis: Int32? = nil, bellek: Bool? = nil, fis: String? = nil,
                kacak: Bool? = nil, cekirdek: Double? = nil, tepeCekirdek: Double? = nil, dockerCekirdek: Double? = nil,
                birlikte: Int? = nil, pay: Int? = nil) {
        self.pay = pay
        self.cekirdek = cekirdek
        self.tepeCekirdek = tepeCekirdek
        self.dockerCekirdek = dockerCekirdek
        self.birlikte = birlikte
        self.kacak = kacak
        self.tepeMB = tepeMB
        self.sure = sure
        self.zaman = zaman
        self.cikis = cikis
        self.bellek = bellek
        self.fis = fis
    }
}

/// Anahtar başına son 5 koşunun tepe ayak izi; en çok 400 anahtar tutulur (en eski kullanılan atılır).
/// Kuyruk kilidi altında yazılır.
public enum BellekGecmisi {
    static func hepsi() -> [String: [BellekKaydi]] {
        (try? Data(contentsOf: Yollar.bellekGecmisi)).flatMap { try? JSONDecoder().decode([String: [BellekKaydi]].self, from: $0) } ?? [:]
    }

    public static func oku(anahtar: String) -> [BellekKaydi] { hepsi()[anahtar] ?? [] }

    /// Tahmin için geçmiş: tam anahtarda sayılır kayıt varsa o, yoksa iş adı anahtarı. Soğuma yalnız tam anahtara bakar.
    public static func tahminIcin(anahtar: String, isAdi: String?) -> [BellekKaydi] {
        let h = hepsi()
        return secim(tam: h[anahtar] ?? [], ad: Tahminci.adAnahtari(anahtar: anahtar, isAdi: isAdi).flatMap { h[$0] } ?? [])
    }

    /// Saf: tam anahtarda kaçak olmayan kayıt varsa onu, yoksa iş adı kayıtlarını seçer.
    public static func secim(tam: [BellekKaydi], ad: [BellekKaydi]) -> [BellekKaydi] {
        tam.contains { $0.kacak != true && $0.tepeMB > 0 } ? tam : ad
    }

    /// Bitiş ayrımı için önceki tepeler: tam anahtar ve iş adı kayıtları birlikte (aynı koşu bir kez), kaçaklar hariç.
    public static func oncekiTepeler(anahtar: String, isAdi: String?) -> [Int] {
        let h = hepsi()
        let ad = Tahminci.adAnahtari(anahtar: anahtar, isAdi: isAdi).flatMap { h[$0] } ?? []
        var gorulen = Set<String>()
        return ((h[anahtar] ?? []) + ad).filter { $0.kacak != true && $0.tepeMB > 0 }
            .filter { gorulen.insert("\($0.fis ?? "")|\($0.zaman)").inserted }.map(\.tepeMB)
    }

    /// Bu iş tek başına koştuğunda (birlikte == 0) ortanca süresi (sn); kayıt yoksa nil. Tam anahtar önce, yoksa iş adı.
    public static func tekBasinaSure(anahtar: String, isAdi: String?) -> Int? {
        let h = hepsi()
        if let s = tekBasinaOrtanca(h[anahtar] ?? []) { return s }
        return Tahminci.adAnahtari(anahtar: anahtar, isAdi: isAdi).flatMap { h[$0] }.flatMap(tekBasinaOrtanca)
    }

    /// Saf: tek başına, paysız, başarıyla (ya da bilinmeyen çıkışla) bitmiş, kaçak olmayan kayıtların ortanca süresi.
    public static func tekBasinaOrtanca(_ k: [BellekKaydi]) -> Int? {
        let s = k.filter { $0.birlikte == 0 && $0.pay == nil && $0.kacak != true && ($0.cikis ?? 0) == 0 }.map(\.sure).sorted()
        guard !s.isEmpty else { return nil }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    public static func ekle(anahtar: String, isAdi: String? = nil, kayit: BellekKaydi) {
        var h = hepsi()
        for k in [anahtar, Tahminci.adAnahtari(anahtar: anahtar, isAdi: isAdi)].compactMap({ $0 }) {
            h[k, default: []].append(kayit)
            h[k] = Array(h[k]!.suffix(5))
        }
        if h.count > 400 {
            let atilacak = h.sorted { ($0.value.last?.zaman ?? 0) < ($1.value.last?.zaman ?? 0) }.prefix(h.count - 400)
            for (k, _) in atilacak { h.removeValue(forKey: k) }
        }
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        if let veri = try? e.encode(h) { try? veri.write(to: Yollar.bellekGecmisi, options: .atomic) }
    }
}
