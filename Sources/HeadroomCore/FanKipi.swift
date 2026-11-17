import Foundation

/// Fanın kipi. `oto` dışındakiler `headroom-fan` yardımcısıyla uygulanır.
public enum FanKipi: String, Codable, CaseIterable, Sendable {
    case oto, sessiz, dengeli, tam, elle

    public var ad: String {
        switch self {
        case .oto: return "Otomatik"
        case .sessiz: return "Sessiz"
        case .dengeli: return "Dengeli"
        case .tam: return "Tam güç"
        case .elle: return "Elle"
        }
    }

    /// Hazır seviyeler (devri Ayarlar → Fan'da değişir).
    public static let seviyeler: [FanKipi] = [.sessiz, .dengeli, .tam]

    /// 90 °C kuralı: bu kiplerdeyken sıcaklık 90 °C'yi geçerse fan Otomatik'e alınır. Tam güç zaten en yüksek hızdır.
    public var sicaklikKurali: Bool { self == .sessiz || self == .dengeli || self == .elle }

    /// Bu kipin istediği hız (fanın aralığına sıkıştırılmış); `oto` için nil (Mac karar verir).
    public func hedef(enAz: Double, enCok: Double, devirler: FanDevirleri = FanDevirleri()) -> Double? {
        devirler.devir(self, enAz: enAz, enCok: enCok)
    }
}

/// Kullanıcının seçtiği devirler. Boş alan varsayılanı alır; varsayılanlar fanın en az–en çok aralığından hesaplanır
/// (Sessiz en az, Dengeli aralığın %38'i, Tam güç en çok, Elle Dengeli ile aynı). Eski ayar dosyasında bu alan yoktur.
public struct FanDevirleri: Codable, Equatable, Sendable {
    public var sessiz: Int?
    public var dengeli: Int?
    public var tam: Int?
    public var elle: Int?

    public init(sessiz: Int? = nil, dengeli: Int? = nil, tam: Int? = nil, elle: Int? = nil) {
        self.sessiz = sessiz
        self.dengeli = dengeli
        self.tam = tam
        self.elle = elle
    }

    public static func varsayilan(_ kip: FanKipi, enAz: Double, enCok: Double) -> Double? {
        switch kip {
        case .oto: return nil
        case .sessiz: return enAz
        case .dengeli, .elle: return ((enAz + (enCok - enAz) * 0.38) / 100).rounded() * 100
        case .tam: return enCok
        }
    }

    public subscript(_ kip: FanKipi) -> Int? {
        get {
            switch kip {
            case .oto: return nil
            case .sessiz: return sessiz
            case .dengeli: return dengeli
            case .tam: return tam
            case .elle: return elle
            }
        }
        set {
            switch kip {
            case .oto: break
            case .sessiz: sessiz = newValue
            case .dengeli: dengeli = newValue
            case .tam: tam = newValue
            case .elle: elle = newValue
            }
        }
    }

    /// Kipin devri: kullanıcının değeri, yoksa varsayılan; en az–en çok aralığına sıkıştırılır.
    public func devir(_ kip: FanKipi, enAz: Double, enCok: Double) -> Double? {
        guard let v = self[kip].map(Double.init) ?? FanDevirleri.varsayilan(kip, enAz: enAz, enCok: enCok) else { return nil }
        return FanDevirleri.sikistir(v, enAz: enAz, enCok: enCok)
    }

    public static func sikistir(_ v: Double, enAz: Double, enCok: Double) -> Double {
        guard enCok > enAz else { return v.rounded() }
        return max(enAz, min(enCok, v)).rounded()
    }
}
