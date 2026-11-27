import Foundation
import HeadroomCore

/// Ekrandaki sayı ve ad biçimleri. `headroom` komutunun çıktısı `Bicim`'in eski biçimleriyle kalır.
enum Metin {
    /// MB → "820 MB", "1,0 GB", "7,3 GB".
    static func bellek(mb: Int) -> String { Bicim.ekran(mb: mb) }

    static func bellek(_ bayt: UInt64) -> String { bellek(mb: Int(bayt / 1_048_576)) }

    /// Toplam RAM: tamsayı GB ("16 GB").
    static func ram(_ bayt: UInt64) -> String { "\(Int((Double(bayt) / 1_073_741_824).rounded())) GB" }

    static func ondalik(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }

    /// 38 → "38 sn", 72 → "1 dk 12 sn", 840 → "14 dk", 3900 → "1 sa 5 dk"
    static func sure(_ saniye: Double) -> String { Bicim.ekranSure(saniye) }

    /// Saniyesiz: "38 sn", "4 dk", "1 sa 5 dk".
    static func kisaSure(_ saniye: Double) -> String { Bicim.kisaSure(saniye) }

    /// "25 sn'dir", "4 dk'dır", "1 sa'tir".
    static func suredir(_ saniye: Double) -> String {
        let s = kisaSure(saniye)
        if s.hasSuffix("sn") { return s + "'dir" }
        if s.hasSuffix("dk") { return s + "'dır" }
        return s + "'tir"
    }

    private static func bicimci(_ desen: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = desen
        return f
    }

    private static let saatBicimi = bicimci("HH:mm")
    private static let saniyeBicimi = bicimci("HH:mm:ss")
    private static let tarihBicimi = bicimci("d MMM HH:mm")
    private static let gunBicimi = bicimci("d MMM")

    /// Bugünse "14:32", değilse "12 Kas 14:32".
    static func saat(_ t: Double) -> String {
        let tarih = Date(timeIntervalSince1970: t)
        return Calendar.current.isDateInToday(tarih) ? saatBicimi.string(from: tarih) : tarihBicimi.string(from: tarih)
    }

    /// Her zaman "14:32".
    static func saatYalin(_ t: Double) -> String { saatBicimi.string(from: Date(timeIntervalSince1970: t)) }

    /// "14:32:05": kısa grafiklerde üstüne gelince.
    static func saatSaniye(_ t: Double) -> String { saniyeBicimi.string(from: Date(timeIntervalSince1970: t)) }

    /// "12 Kas".
    static func gun(_ t: Double) -> String { gunBicimi.string(from: Date(timeIntervalSince1970: t)) }

    /// 3480 → "3 480" (binlik ayıracı dar boşluk).
    static func binlik(_ sayi: Double) -> String {
        let n = Int(sayi.rounded())
        return n >= 1000 ? "\(n / 1000)\u{202F}\(String(format: "%03d", n % 1000))" : "\(n)"
    }

    static func yuzde(_ v: Double) -> String { "%\(Int(v.rounded()))" }

    /// MB/sn tamsayı.
    static func hiz(_ mbSn: Double) -> String { "\(binlik(max(0, mbSn))) MB/sn" }

    /// Sayfa/sn → MB/sn ve tersi.
    static func mbSn(sayfa: Double) -> Double { sayfa * Double(sayfaBoyu) / 1_048_576 }
    static func sayfa(mbSn: Double) -> Int { Int((mbSn * 1_048_576 / Double(sayfaBoyu)).rounded()) }

    static let sayfaBoyu = Int(getpagesize())

    /// Sınıfın ekrandaki adı: "Test ve derleme", "Tarayıcı testi", "Sanal makine".
    static func sinif(_ s: String) -> String {
        switch s {
        case "agir": return "Test ve derleme"
        case "tarayici": return "Tarayıcı testi"
        case "vm": return "Sanal makine"
        default: return s.isEmpty ? "–" : s.prefix(1).uppercased() + s.dropFirst()
        }
    }

    /// Ev klasörü "~" olur.
    static func klasor(_ yol: String) -> String {
        let ev = NSHomeDirectory()
        return yol.hasPrefix(ev) ? "~" + yol.dropFirst(ev.count) : yol
    }

    static func buyukBasla(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// Ad olamayacak ilk sözcükler: günlükteki eski kayıtlar 90 karakterde kesildiği için ağır parça çoğu zaman
    /// kaybolmuştur ("sed -i … && swift build" → "sed -i …"). Bunlarda işin türü yazılır.
    private static let hafif: Set<String> = ["cd", "sed", "wc", "cat", "echo", "grep", "awk", "rm", "cp", "mv", "git", "export",
                                             "python", "python3", "ls", "for", "if", "while", "head", "tail", "sleep", "printf",
                                             "find", "jq", "curl", "xargs", "source", "true", "set", "test", "env", "time"]

    /// İşin kısa adı (`isAdi` yoksa): betikse betiğin adı ("derle.sh"), araçsa ilk iki parça ("docker start");
    /// ilk sözcük hafif bir komutsa ya da ortam atamasıysa sınıfın adı ("Test ve derleme").
    static func kisaAd(_ komut: String, sinif s: String) -> String {
        var parcalar: [String] = []
        for p in komut.split(separator: " ") {
            let s = String(p)
            if ["|", "||", "&&", ";", "2>&1", ">", ">>"].contains(s) || s.hasPrefix("2>") || s.hasPrefix("-") { break }
            if parcalar.isEmpty, ["zsh", "bash", "sh"].contains(s) { continue }
            let ad = s.contains("/") ? (s as NSString).lastPathComponent : s
            if parcalar.isEmpty {
                if hafif.contains(ad) || ad.contains("=") || ad.contains("'") || ad.contains("\"") || ad.hasSuffix("…") { break }
                if [".sh", ".command", ".mjs", ".js", ".py"].contains(where: ad.hasSuffix) { return ad }
            }
            if ad.hasSuffix("…") || ad.contains("'") || ad.contains("\"") { break }
            parcalar.append(ad)
            if parcalar.count == 2 { break }
        }
        return parcalar.isEmpty ? Metin.sinif(s) : parcalar.joined(separator: " ")
    }
}
