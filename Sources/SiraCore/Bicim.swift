import Foundation

public enum Bicim {
    public static func sure(_ saniye: Double) -> String {
        let s = Int(max(0, saniye))
        if s < 60 { return "\(s) sn" }
        if s < 3600 { return "\(s / 60) dk" }
        if s < 86400 { return "\(s / 3600) sa" }
        return "\(s / 86400) gün"
    }

    /// "40 saniyedir", "3 gündür" gibi; ardından "bekliyor", "koşuyor" gelir.
    public static func suredir(_ saniye: Double) -> String {
        let s = Int(max(0, saniye))
        if s < 60 { return "\(s) saniyedir" }
        if s < 3600 { return "\(s / 60) dakikadır" }
        if s < 86400 { return "\(s / 3600) saattir" }
        return "\(s / 86400) gündür"
    }

    public static func bellek(_ bayt: UInt64) -> String {
        let mb = Double(bayt) / 1_048_576
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024).replacingOccurrences(of: ".", with: ",") }
        return String(format: "%.0f MB", mb)
    }

    /// MB cinsinden bellek: 7475 → "7,3 GB", 300 → "300 MB".
    public static func mb(_ mb: Int) -> String { bellek(UInt64(max(0, mb)) * 1_048_576) }

    /// Ekrandaki bellek: 1000 MB'ın altı tamsayı MB, üstü tek ondalık GB ("820 MB", "7,3 GB"; "1022 MB" çıkmaz).
    public static func ekran(mb: Int) -> String {
        let m = max(0, mb)
        if m < 1000 { return "\(m) MB" }
        return String(format: "%.1f", Double(m) / 1024).replacingOccurrences(of: ".", with: ",") + " GB"
    }

    /// Ekrandaki süre: 38 → "38 sn", 72 → "1 dk 12 sn", 840 → "14 dk", 3900 → "1 sa 5 dk".
    public static func ekranSure(_ saniye: Double) -> String {
        let s = Int(max(0, saniye.rounded()))
        if s < 60 { return "\(s) sn" }
        if s < 600 { return "\(s / 60) dk \(String(format: "%02d", s % 60)) sn" }
        return kisaSure(saniye)
    }

    /// Saniyesiz süre: "38 sn", "4 dk", "1 sa 5 dk".
    public static func kisaSure(_ saniye: Double) -> String {
        let s = Int(max(0, saniye.rounded()))
        if s < 60 { return "\(s) sn" }
        if s < 3600 { return "\(s / 60) dk" }
        return (s % 3600) / 60 == 0 ? "\(s / 3600) sa" : "\(s / 3600) sa \((s % 3600) / 60) dk"
    }

    /// 2840 → "2 840"
    public static func binlik(_ sayi: Double) -> String {
        let n = Int(sayi.rounded())
        return n >= 1000 ? "\(n / 1000) \(String(format: "%03d", n % 1000))" : "\(n)"
    }
}
