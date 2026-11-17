import Foundation

/// `olcum.jsonl`'in tek satırı: dakikada bir yazılan bellek hızları (sayfa/sn) ve sıkışma kapısı.
public struct OlcumKaydi: Equatable, Sendable {
    public var zaman: Double
    public var swapin: Double
    public var decomp: Double
    public var sikisma: Bool
    public var odaMB: Int?

    public init(zaman: Double, swapin: Double, decomp: Double, sikisma: Bool, odaMB: Int? = nil) {
        self.zaman = zaman
        self.swapin = swapin
        self.decomp = decomp
        self.sikisma = sikisma
        self.odaMB = odaMB
    }

    /// Hızın kapanma eşiğine oranı (1 = kapı kapanır); iki hızdan yüksek olanı.
    public func oran(_ a: Ayarlar) -> Double {
        max(swapin / Double(max(1, a.swapinKapat)), decomp / Double(max(1, a.decompKapat)))
    }

    /// Ekrandaki baskı: kapı kapalıysa sıkışma, hızlar açılma eşiğinin üstündeyse zorlanma.
    public func baski(_ a: Ayarlar) -> BaskiSeviyesi {
        if sikisma { return .thrashing }
        if swapin >= Double(a.swapinAc) || decomp >= Double(a.decompAc) { return .zorlaniyor }
        return .sakin
    }
}

public enum OlcumGecmisi {
    /// `baslangic`tan sonraki kayıtlar, eskiden yeniye. Dönmüş dosya (`.1`) da okunur. Yalnız okur.
    public static func oku(baslangic: Double) -> [OlcumKaydi] {
        var sonuc: [OlcumKaydi] = []
        for yol in [Yollar.olcum.path + ".1", Yollar.olcum.path] {
            guard let metin = try? String(contentsOfFile: yol, encoding: .utf8) else { continue }
            sonuc += coz(metin).filter { $0.zaman >= baslangic }
        }
        return sonuc.sorted { $0.zaman < $1.zaman }
    }

    /// Saf: JSONL metni → kayıtlar. Bozuk satır atlanır.
    public static func coz(_ metin: String) -> [OlcumKaydi] {
        metin.split(separator: "\n").compactMap { satir in
            guard let j = try? JSONSerialization.jsonObject(with: Data(satir.utf8)) as? [String: Any],
                  let z = (j["zaman"] as? NSNumber)?.doubleValue else { return nil }
            return OlcumKaydi(zaman: z, swapin: (j["swapin"] as? NSNumber)?.doubleValue ?? 0,
                              decomp: (j["decomp"] as? NSNumber)?.doubleValue ?? 0,
                              sikisma: (j["sikisma"] as? Bool) ?? false, odaMB: (j["odaMB"] as? NSNumber)?.intValue)
        }
    }
}
