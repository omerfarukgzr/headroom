import Darwin
import Foundation

/// Örnekleri ve sıkışma durumunu dosyada tutar. Her `headroom` süreci (bekleyen `al`, gözcü, `durum`, uygulama)
/// okuduğu sayacı buraya ekler; böylece daemon olmadan iki okuma arası hız bulunur.
public enum MakineDeposu {
    struct Dosya: Codable {
        var ornekler: [VmOrnek] = []
        var sikisma = SikismaDurumu()
        var sonKayit = 0.0
    }

    /// Bu kadar saniyedir kimse ölçmediyse dosyadaki durum bayattır: `guncelle` sıfırdan başlar, `oku` ölçülmemiş sayar.
    /// Ölçen süreç yokken eski bir "sıkıştı" kapıyı tutmasın diye kısa tutulur; her bekleyen `al` ve gözcü 1–2 sn'de bir ölçer.
    public static let bayatlik = 20.0

    /// Sahte hızlar (testler): `HEADROOM_SAHTE_SWAPIN`, `HEADROOM_SAHTE_DECOMP`, `HEADROOM_SAHTE_SWAPOUT`.
    /// `HEADROOM_SAHTE_HIZ_DOSYASI` verilmiş ve dosya varsa ondan ("swapin decomp [swapout]"); koşan süreçte de değiştirilebilir.
    static var sahteHiz: VmHizlari? {
        if let yol = Ortam.deger("SAHTE_HIZ_DOSYASI"), let metin = try? String(contentsOfFile: yol, encoding: .utf8) {
            let p = metin.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
            if !p.isEmpty {
                return VmHizlari(swapin: p[0], swapout: p.count > 2 ? p[2] : 0, decomp: p.count > 1 ? p[1] : 0, pencere: 10)
            }
        }
        let s = Ortam.deger("SAHTE_SWAPIN").flatMap(Double.init)
        let d = Ortam.deger("SAHTE_DECOMP").flatMap(Double.init)
        let w = Ortam.deger("SAHTE_SWAPOUT").flatMap(Double.init)
        guard s != nil || d != nil || w != nil else { return nil }
        return VmHizlari(swapin: s ?? 0, swapout: w ?? 0, decomp: d ?? 0, pencere: 10)
    }

    /// Yeni örneği ekler, hızı ve histerezisi ilerletir, durumu döndürür. Kendi kilidi vardır; kuyruk kilidinden bağımsızdır.
    /// `ek`, kalibrasyon satırına eklenecek alanlardır (çalışma odası, işlemci).
    /// Kilit bu kadar saniyede alınamazsa örnek eklenmez, dosyadaki durum okunur: kilidi tutan süreç zaten taze bir
    /// örnek yazıyordur. Böylece `durum` ve uygulamanın ana thread'i bu kilitte takılmaz.
    public static let kilitBekleme = 0.5

    @discardableResult
    public static func guncelle(_ ornek: VmOrnek, ayar: Ayarlar, ek: [String: Any] = [:],
                                bekleme: Double = kilitBekleme) -> SikismaDurumu {
        Oncelik.normalde { guncelleKilitli(ornek, ayar: ayar, ek: ek, bekleme: bekleme) }
    }

    private static func guncelleKilitli(_ ornek: VmOrnek, ayar: Ayarlar, ek: [String: Any], bekleme: Double) -> SikismaDurumu {
        Yollar.hazirla()
        let fd = open(Yollar.makineKilit.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        if fd >= 0 {
            var deneme = 0
            while flock(fd, LOCK_EX | LOCK_NB) != 0 {
                deneme += 1
                if Double(deneme) * 0.01 >= bekleme {
                    close(fd)
                    return oku(simdi: ornek.zaman)
                }
                usleep(10_000)
            }
        }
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
        // Uzun süredir kimse ölçmediyse eski durum bayattır; sıfırdan başlanır.
        if simdi - d.sikisma.guncelleme > bayatlik { d.sikisma = SikismaDurumu() }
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

    /// Dosyadaki son durum, ölçmeden. Bayatsa ölçülmemiş sayılır.
    public static func oku(simdi: Double) -> SikismaDurumu {
        guard let d = (try? Data(contentsOf: Yollar.makine)).flatMap({ try? JSONDecoder().decode(Dosya.self, from: $0) }),
              simdi - d.sikisma.guncelleme <= bayatlik else { return SikismaDurumu() }
        return d.sikisma
    }

    static func kalibrasyonYaz(hiz: VmHizlari, sikisma: SikismaDurumu, simdi: Double, ek: [String: Any]) {
        var kayit: [String: Any] = ["zaman": Int(simdi), "swapin": Int(hiz.swapin), "swapout": Int(hiz.swapout),
                                    "decomp": Int(hiz.decomp), "comp": Int(hiz.comp), "pencere": Int(hiz.pencere.rounded()),
                                    "sikisma": sikisma.sikisiyor, "kademe": sikisma.kademe.rawValue,
                                    "anlik": sikisma.anlik.rawValue]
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
