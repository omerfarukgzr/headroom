import Foundation

/// Sanal bellek sayaçlarının tek okuması (`host_statistics64`, açılıştan beri toplam sayfa).
public struct VmOrnek: Codable, Equatable, Sendable {
    public var zaman: Double
    public var swapin: UInt64
    public var swapout: UInt64
    public var decomp: UInt64
    public var comp: UInt64

    public init(zaman: Double, swapin: UInt64, swapout: UInt64, decomp: UInt64, comp: UInt64) {
        self.zaman = zaman
        self.swapin = swapin
        self.swapout = swapout
        self.decomp = decomp
        self.comp = comp
    }
}

/// Saniyede sayfa. `pencere`, hızın kaç saniyelik farktan çıktığıdır.
public struct VmHizlari: Codable, Equatable, Sendable {
    public var swapin = 0.0
    public var swapout = 0.0
    public var decomp = 0.0
    public var comp = 0.0
    public var pencere = 0.0
    public init(swapin: Double = 0, swapout: Double = 0, decomp: Double = 0, comp: Double = 0, pencere: Double = 0) {
        self.swapin = swapin
        self.swapout = swapout
        self.decomp = decomp
        self.comp = comp
        self.pencere = pencere
    }

    /// En yeni örnekle, en çok `pencere` (+2 sn pay) eski en eski örnek arasındaki fark. Saf fonksiyon.
    /// Elverişli örnek yoksa (ilk okuma, uzun boşluk, sayaç sıfırlanmış) nil.
    public static func hesapla(_ ornekler: [VmOrnek], pencere: Double) -> VmHizlari? {
        guard let son = ornekler.max(by: { $0.zaman < $1.zaman }) else { return nil }
        let adaylar = ornekler.filter { son.zaman - $0.zaman >= 0.9 && son.zaman - $0.zaman <= pencere + 2 }
        guard let ilk = adaylar.min(by: { $0.zaman < $1.zaman }) else { return nil }
        let dt = son.zaman - ilk.zaman
        guard son.swapin >= ilk.swapin, son.swapout >= ilk.swapout, son.decomp >= ilk.decomp, son.comp >= ilk.comp else { return nil }
        return VmHizlari(swapin: Double(son.swapin - ilk.swapin) / dt, swapout: Double(son.swapout - ilk.swapout) / dt,
                         decomp: Double(son.decomp - ilk.decomp) / dt, comp: Double(son.comp - ilk.comp) / dt, pencere: dt)
    }
}

/// Bellek baskısının kademesi. Kapı da, ekrandaki Sakin / Zorlanıyor / Sıkıştı göstergesi de bundan okur.
public enum BaskiSeviyesi: String, Codable, Comparable, Sendable {
    case sakin
    /// Hafif kademe: işler tek tek ve yalnız küçükleri (`zorlanmaEnBuyukMB`) başlar.
    case zorlaniyor
    /// Ağır kademe: hiçbir iş başlamaz; kendiliğinden duraklatma yalnız bunda olur.
    case sikisti

    var derece: Int {
        switch self {
        case .sakin: return 0
        case .zorlaniyor: return 1
        case .sikisti: return 2
        }
    }

    public static func < (a: BaskiSeviyesi, b: BaskiSeviyesi) -> Bool { a.derece < b.derece }
}

extension Ayarlar {
    /// Tek ölçümün kademesi, histerezissiz. Saf.
    /// Ağır: (swapin > `agirSwapin` VE swapout > `agirSwapout`) YA DA decompress > `agirDecomp`.
    /// Hafif: swapin > `swapinKapat` YA DA decompress > `decompKapat`.
    public func anlikKademe(_ h: VmHizlari) -> BaskiSeviyesi {
        if (h.swapin > Double(agirSwapin) && h.swapout > Double(agirSwapout)) || h.decomp > Double(agirDecomp) { return .sikisti }
        if h.swapin > Double(swapinKapat) || h.decomp > Double(decompKapat) { return .zorlaniyor }
        return .sakin
    }
}

/// Bellek kapısı, iki kademeli. Bir ölçüm kademeyi hemen yükseltir. Kademe, ölçümler o kademenin altına indikten sonra
/// `sakinSure` sn orada kalınca bir alta iner (ağır → hafif → sakin); bu sürede o kademeye yeniden çıkan bir ölçüm
/// sayacı baştan başlatır. Alt kademedeki ölçümler (ör. ağırdayken hafif ölçüm) ağırın sayacını durdurmaz.
public struct SikismaDurumu: Equatable, Sendable {
    public var kademe: BaskiSeviyesi = .sakin
    /// Son ölçümün kendi kademesi (histerezissiz). Kendiliğinden duraklatma buna da bakar.
    public var anlik: BaskiSeviyesi = .sakin
    /// Ağır kademenin başladığı an.
    public var baslangic: Double?
    /// Ağırdayken ölçümün ağırın altına indiği an; ağırdan iniş sayacı buradan işler.
    public var sakinSiden: Double?
    /// Hafif (ya da ağır) kademenin başladığı an.
    public var zorlanmaBaslangic: Double?
    /// Hafif ya da ağırdayken ölçümün hafifin de altına indiği an; sakine iniş sayacı buradan işler.
    public var zorlanmaSakinSiden: Double?
    /// Son hızlar; ölçülemediyse nil.
    public var hizlar: VmHizlari?
    public var guncelleme = 0.0
    public init() {}

    public var olculdu: Bool { hizlar != nil }

    /// Ağır kademe (eski tek kademeli kapının "sıkışıyor" bayrağı). Yazılınca anlık ölçüm de aynı kademe sayılır (testler).
    public var sikisiyor: Bool {
        get { kademe == .sikisti }
        set {
            kademe = newValue ? .sikisti : .sakin
            anlik = kademe
        }
    }

    /// Ekrandaki ve kapıdaki baskı: çekirdeğin basıncı kritikse (4) sıkıştı, değilse kademe.
    public func baski(basinc: Int) -> BaskiSeviyesi { basinc >= 4 ? .sikisti : kademe }

    /// Kademenin düşmesine kalan saniye; sayaç işlemiyorsa nil.
    public func kalan(_ a: Ayarlar, simdi: Double) -> Int? {
        let bas: Double?
        switch kademe {
        case .sikisti: bas = sakinSiden
        case .zorlaniyor: bas = zorlanmaSakinSiden
        case .sakin: bas = nil
        }
        return bas.map { max(0, a.sakinSure - Int(simdi - $0)) }
    }

    /// Saf fonksiyon: önceki durum + yeni hızlar → yeni durum.
    public static func ilerle(_ d: SikismaDurumu, hiz: VmHizlari, ayar: Ayarlar, simdi: Double) -> SikismaDurumu {
        var y = d
        y.hizlar = hiz
        y.guncelleme = simdi
        let a = ayar.anlikKademe(hiz)
        y.anlik = a
        let bekle = Double(ayar.sakinSure)

        var agir = d.kademe == .sikisti
        if a == .sikisti {
            if !agir { y.baslangic = simdi }
            agir = true
            y.sakinSiden = nil
        } else if agir {
            let s = d.sakinSiden ?? simdi
            if simdi - s >= bekle {
                agir = false
                y.baslangic = nil
                y.sakinSiden = nil
            } else {
                y.sakinSiden = s
            }
        }

        var zor = d.kademe >= .zorlaniyor
        if a >= .zorlaniyor {
            if !zor { y.zorlanmaBaslangic = simdi }
            zor = true
            y.zorlanmaSakinSiden = nil
        } else if zor {
            let s = d.zorlanmaSakinSiden ?? simdi
            if simdi - s >= bekle && !agir {
                zor = false
            } else {
                y.zorlanmaSakinSiden = s
            }
        }
        if !zor {
            y.zorlanmaBaslangic = nil
            y.zorlanmaSakinSiden = nil
        }
        y.kademe = agir ? .sikisti : (zor ? .zorlaniyor : .sakin)
        return y
    }

    /// Ajanın ve ekranın okuyacağı olgu cümlesi.
    public func aciklama(_ a: Ayarlar, simdi: Double) -> String {
        guard let h = hizlar else { return "bellek hızları henüz ölçülmedi" }
        let hizlar = "swapin \(Bicim.binlik(h.swapin))/sn, swapout \(Bicim.binlik(h.swapout))/sn, decompress \(Bicim.binlik(h.decomp))/sn"
        let sayac = kalan(a, simdi: simdi).map { k -> String in
            let gecen = a.sakinSure - k
            return "; hızlar \(gecen) sn'dir sınırın altında, \(a.sakinSure) sn'yi doldurunca seviye düşer"
        } ?? ""
        switch kademe {
        case .sakin:
            return "bellek sıkışması yok (\(hizlar))"
        case .zorlaniyor:
            return "bellek zorlanıyor: \(hizlar) (zorlanma sınırı swapin \(Bicim.binlik(Double(a.swapinKapat))) ya da decompress "
                + "\(Bicim.binlik(Double(a.decompKapat)))); işler tek tek başlıyor, en çok \(Bicim.mb(a.zorlanmaEnBuyukMB)) "
                + "isteyenler" + sayac
        case .sikisti:
            return "bellek sıkışması var: \(hizlar) (sıkışma sınırı swapin \(Bicim.binlik(Double(a.agirSwapin))) ile swapout "
                + "\(Bicim.binlik(Double(a.agirSwapout))) birlikte ya da decompress \(Bicim.binlik(Double(a.agirDecomp)))); "
                + "yeni iş başlamıyor" + sayac
        }
    }
}

extension SikismaDurumu: Codable {
    enum CodingKeys: String, CodingKey {
        case kademe, anlik, baslangic, sakinSiden, zorlanmaBaslangic, zorlanmaSakinSiden, hizlar, guncelleme, sikisiyor
    }

    /// Eski biçim (yalnız `sikisiyor`) de okunur: sıkışıyorsa ağır kademe sayılır.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let eski = try c.decodeIfPresent(Bool.self, forKey: .sikisiyor) ?? false
        kademe = (try? c.decodeIfPresent(BaskiSeviyesi.self, forKey: .kademe)) ?? (eski ? .sikisti : .sakin)
        anlik = (try? c.decodeIfPresent(BaskiSeviyesi.self, forKey: .anlik)) ?? kademe
        baslangic = try c.decodeIfPresent(Double.self, forKey: .baslangic)
        sakinSiden = try c.decodeIfPresent(Double.self, forKey: .sakinSiden)
        zorlanmaBaslangic = try c.decodeIfPresent(Double.self, forKey: .zorlanmaBaslangic)
        zorlanmaSakinSiden = try c.decodeIfPresent(Double.self, forKey: .zorlanmaSakinSiden)
        hizlar = try c.decodeIfPresent(VmHizlari.self, forKey: .hizlar)
        guncelleme = try c.decodeIfPresent(Double.self, forKey: .guncelleme) ?? 0
    }

    /// `sikisiyor` de yazılır: eski sürümün okuyucuları (kurulum anında koşan gözcü) ağır kademeyi görsün.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kademe, forKey: .kademe)
        try c.encode(anlik, forKey: .anlik)
        try c.encode(sikisiyor, forKey: .sikisiyor)
        try c.encodeIfPresent(baslangic, forKey: .baslangic)
        try c.encodeIfPresent(sakinSiden, forKey: .sakinSiden)
        try c.encodeIfPresent(zorlanmaBaslangic, forKey: .zorlanmaBaslangic)
        try c.encodeIfPresent(zorlanmaSakinSiden, forKey: .zorlanmaSakinSiden)
        try c.encodeIfPresent(hizlar, forKey: .hizlar)
        try c.encode(guncelleme, forKey: .guncelleme)
    }
}
