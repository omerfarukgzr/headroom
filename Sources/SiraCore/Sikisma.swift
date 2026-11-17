import Darwin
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

public enum BaskiSeviyesi: Int, Comparable, Sendable {
    case sakin, zorlaniyor, thrashing
    public static func < (a: BaskiSeviyesi, b: BaskiSeviyesi) -> Bool { a.rawValue < b.rawValue }
}

/// Bellek sıkışması (thrashing) kapısı. Histerezisli: eşiği geçince hemen kapanır, açılmak için hızların
/// daha düşük açılma eşiğinin altında `sakinSure` boyunca kalması gerekir.
public struct SikismaDurumu: Codable, Equatable, Sendable {
    public var sikisiyor = false
    /// Sıkışmanın başladığı an.
    public var baslangic: Double?
    /// Sıkışma sürerken hızların açılma eşiğinin altına indiği an; açılma sayacı buradan işler.
    public var sakinSiden: Double?
    /// Son hızlar; ölçülemediyse nil.
    public var hizlar: VmHizlari?
    public var guncelleme = 0.0
    public init() {}

    public var olculdu: Bool { hizlar != nil }

    /// Ekrandaki baskı göstergesi; ayarların eşiklerinden çıkar, kendi eşiği yoktur. Salt okunur.
    /// Thrashing: kapı kapalı ve hızlar hâlâ yüksek ya da çekirdeğin basıncı kritik. Zorlanıyor: kapı kapalı ama
    /// hızlar düşmüş (sakinlik sayacı işliyor) ya da kapı açık ama hızlar açılma eşiğinin üstünde.
    public func baski(_ a: Ayarlar, basinc: Int) -> BaskiSeviyesi {
        if basinc >= 4 { return .thrashing }
        if sikisiyor { return sakinSiden == nil ? .thrashing : .zorlaniyor }
        if let h = hizlar, h.swapin >= Double(a.swapinAc) || h.decomp >= Double(a.decompAc) { return .zorlaniyor }
        return .sakin
    }

    /// Saf fonksiyon: önceki durum + yeni hızlar → yeni durum.
    public static func ilerle(_ d: SikismaDurumu, hiz: VmHizlari, ayar: Ayarlar, simdi: Double) -> SikismaDurumu {
        var y = d
        y.hizlar = hiz
        y.guncelleme = simdi
        if hiz.swapin > Double(ayar.swapinKapat) || hiz.decomp > Double(ayar.decompKapat) {
            y.sikisiyor = true
            y.baslangic = d.sikisiyor ? (d.baslangic ?? simdi) : simdi
            y.sakinSiden = nil
        } else if d.sikisiyor {
            if hiz.swapin < Double(ayar.swapinAc) && hiz.decomp < Double(ayar.decompAc) {
                let sakin = d.sakinSiden ?? simdi
                if simdi - sakin >= Double(ayar.sakinSure) {
                    y.sikisiyor = false
                    y.baslangic = nil
                    y.sakinSiden = nil
                } else {
                    y.sakinSiden = sakin
                }
            } else {
                y.sakinSiden = nil
            }
        }
        return y
    }

    /// Ajanın ve ekranın okuyacağı olgu cümlesi.
    public func aciklama(_ a: Ayarlar, simdi: Double) -> String {
        guard let h = hizlar else { return "bellek hızları henüz ölçülmedi" }
        let hizlar = "swapin \(Bicim.binlik(h.swapin))/sn, decompress \(Bicim.binlik(h.decomp))/sn"
        guard sikisiyor else { return "bellek sıkışması yok (\(hizlar))" }
        var s = "bellek sıkışması var: \(hizlar) (sınır swapin \(Bicim.binlik(Double(a.swapinKapat))), decompress \(Bicim.binlik(Double(a.decompKapat))))"
        if let k = sakinSiden {
            s += "; hızlar \(Int(simdi - k)) sn'dir düşük, \(a.sakinSure) sn'yi doldurunca kapı açılır"
        }
        return s
    }
}

/// Örnekleri ve sıkışma durumunu dosyada tutar. Her `sira` süreci (bekleyen `al`, gözcü, `durum`, uygulama)
/// okuduğu sayacı buraya ekler; böylece daemon olmadan iki okuma arası hız bulunur.
public enum MakineDeposu {
    struct Dosya: Codable {
        var ornekler: [VmOrnek] = []
        var sikisma = SikismaDurumu()
        var sonKayit = 0.0
    }

    /// Sahte hızlar (testler): `SIRA_SAHTE_SWAPIN`, `SIRA_SAHTE_DECOMP`.
    /// `SIRA_SAHTE_HIZ_DOSYASI` verilmiş ve dosya varsa ondan ("swapin decomp"); koşan süreçte de değiştirilebilir.
    static var sahteHiz: VmHizlari? {
        let o = ProcessInfo.processInfo.environment
        if let yol = o["SIRA_SAHTE_HIZ_DOSYASI"], let metin = try? String(contentsOfFile: yol, encoding: .utf8) {
            let p = metin.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
            if !p.isEmpty { return VmHizlari(swapin: p[0], decomp: p.count > 1 ? p[1] : 0, pencere: 10) }
        }
        let s = o["SIRA_SAHTE_SWAPIN"].flatMap(Double.init)
        let d = o["SIRA_SAHTE_DECOMP"].flatMap(Double.init)
        guard s != nil || d != nil else { return nil }
        return VmHizlari(swapin: s ?? 0, decomp: d ?? 0, pencere: 10)
    }

    /// Yeni örneği ekler, hızı ve histerezisi ilerletir, durumu döndürür. Kendi kilidi vardır; kuyruk kilidinden bağımsızdır.
    /// `ek`, kalibrasyon satırına eklenecek alanlardır (çalışma odası, işlemci).
    @discardableResult
    public static func guncelle(_ ornek: VmOrnek, ayar: Ayarlar, ek: [String: Any] = [:]) -> SikismaDurumu {
        Yollar.hazirla()
        let fd = open(Yollar.makineKilit.path, O_CREAT | O_RDWR, 0o644)
        if fd >= 0 { flock(fd, LOCK_EX) }
        defer {
            if fd >= 0 {
                flock(fd, LOCK_UN)
                close(fd)
            }
        }
        var d = (try? Data(contentsOf: Yollar.makine)).flatMap { try? JSONDecoder().decode(Dosya.self, from: $0) } ?? Dosya()
        let simdi = ornek.zaman
        if (d.ornekler.last?.zaman ?? 0) <= simdi - 0.9 { d.ornekler.append(ornek) }
        d.ornekler.removeAll { simdi - $0.zaman > 60 || $0.zaman > simdi + 5 }
        // Bir dakikadır kimse ölçmediyse eski durum bayattır; sıfırdan başlanır.
        if simdi - d.sikisma.guncelleme > 60 { d.sikisma = SikismaDurumu() }
        if let hiz = sahteHiz ?? VmHizlari.hesapla(d.ornekler, pencere: Double(ayar.hizPenceresi)) {
            d.sikisma = SikismaDurumu.ilerle(d.sikisma, hiz: hiz, ayar: ayar, simdi: simdi)
            if simdi - d.sonKayit >= 60 {
                d.sonKayit = simdi
                kalibrasyonYaz(hiz: hiz, sikisma: d.sikisma, simdi: simdi, ek: ek)
            }
        }
        if let veri = try? JSONEncoder().encode(d) { try? veri.write(to: Yollar.makine, options: .atomic) }
        return d.sikisma
    }

    /// Dosyadaki son durum, ölçmeden. Bayatsa (1 dk) ölçülmemiş sayılır.
    public static func oku(simdi: Double) -> SikismaDurumu {
        guard let d = (try? Data(contentsOf: Yollar.makine)).flatMap({ try? JSONDecoder().decode(Dosya.self, from: $0) }),
              simdi - d.sikisma.guncelleme <= 60 else { return SikismaDurumu() }
        return d.sikisma
    }

    static func kalibrasyonYaz(hiz: VmHizlari, sikisma: SikismaDurumu, simdi: Double, ek: [String: Any]) {
        var kayit: [String: Any] = ["zaman": Int(simdi), "swapin": Int(hiz.swapin), "swapout": Int(hiz.swapout),
                                    "decomp": Int(hiz.decomp), "comp": Int(hiz.comp), "pencere": Int(hiz.pencere.rounded()),
                                    "sikisma": sikisma.sikisiyor]
        for (k, v) in ek { kayit[k] = v }
        guard let veri = try? JSONSerialization.data(withJSONObject: kayit, options: [.sortedKeys]) else { return }
        satirEkle(veri, yol: Yollar.olcum.path, sinir: 300_000)
    }

    /// Dosyaya tek satır ekler; dosya sınırı geçince `.1` olarak döner.
    static func satirEkle(_ veri: Data, yol: String, sinir: Int) {
        let fm = FileManager.default
        if let boyut = (try? fm.attributesOfItem(atPath: yol))?[.size] as? Int, boyut > sinir {
            try? fm.removeItem(atPath: yol + ".1")
            try? fm.moveItem(atPath: yol, toPath: yol + ".1")
        }
        if !fm.fileExists(atPath: yol) { fm.createFile(atPath: yol, contents: nil) }
        if let h = FileHandle(forWritingAtPath: yol) {
            h.seekToEndOfFile()
            h.write(veri + Data("\n".utf8))
            try? h.close()
        }
    }
}
