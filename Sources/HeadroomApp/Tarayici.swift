import Foundation
import HeadroomCore

/// Uygulamanın bütün ölçüm ve dosya okuması. Durumu (önceki işlemci tikleri, önceki süreç örneği, dosya damgaları)
/// yalnız `sira` kuyruğunda kullanılır; ana thread'e yalnız `Sonuc` döner, ana thread hiç dosya okumaz, kilit beklemez.
final class Tarayici: @unchecked Sendable {
    /// Ne kadar okunacağı. Kimse bakmıyorken yalnız menü çubuğu simgesinin ihtiyacı (`simge`), panel açıkken
    /// kuyruk dışı işler de (`panel`), pencere açıkken süreç grupları, geçmiş ve ölçüm günlüğü de (`tam`).
    enum Kapsam: Int, Comparable {
        case simge, panel, tam
        static func < (a: Kapsam, b: Kapsam) -> Bool { a.rawValue < b.rawValue }
    }

    struct Sonuc {
        var an: Double
        var ayarlar: Ayarlar
        var makine: Makine
        var fan: FanDurumu?
        var gorunum: Gorunum
        var sonBaslatma: Double
        /// `nil`: bu turda hesaplanmadı ya da dosya değişmediği için yeniden okunmadı; ekrandaki değer kalır.
        var gruplar: [Grup]?
        var disIsler: [DisSatir]?
        var gecmis: [GecmisKaydi]?
        var olcumler: [OlcumKaydi]?
    }

    let sira = DispatchQueue(label: "headroom.tarama", qos: .utility)
    let kuyruk = Kuyruk()
    private let olcer: Olcer = {
        let o = Olcer()
        o.depoKilitBekleme = 0
        return o
    }()
    private let smc = SMC()
    private var onceki: [Int32: Surec] = [:]
    private var oncekiZaman = 0.0
    private var ayarlar = Ayarlar()
    private var ayarDamgasi: [DosyaDamgasi?]?
    private var gecmisDamgasi: [DosyaDamgasi?]?
    private var olcumDamgasi: [DosyaDamgasi?]?

    /// Süreç grupları işlemci yüzdesini iki örnek arasındaki farktan çıkarır. Önceki örnek bundan eskiyse
    /// (pencere uzun süre kapalı kaldı) saatlerin ortalaması gösterilmesin diye kısa arayla yeni bir çift alınır.
    static let ornekEskime = 10.0
    static let ciftAraligi = 0.5

    var fanVar: Bool { smc != nil }

    /// `sira` üzerinde koşar (yalnız `--resim` kipinde ana thread'den doğrudan çağrılır).
    func oku(_ kapsam: Kapsam, tamGecmis: Bool = false) -> Sonuc {
        let damga = DosyaDamgasi.al([Yollar.ayarlar.path])
        if damga != ayarDamgasi {
            ayarlar = Ayarlar.oku()
            ayarDamgasi = damga
        }
        let an = Date().timeIntervalSince1970
        let makine = olcer.oku(ayar: ayarlar)
        let fan = smc.map { Fan.oku($0) }
        // Kilit doluysa biletler kilitsiz okunur, temizlik sonraki tura kalır.
        let gorunum = kuyruk.okumaGorunumu(simdi: an, ayarlar: ayarlar)
        var s = Sonuc(an: an, ayarlar: ayarlar, makine: makine, fan: fan, gorunum: gorunum, sonBaslatma: kuyruk.sonBaslatma())
        guard kapsam >= .panel else { return s }

        // Tek süreç taraması: hem süreç grupları hem kuyruk dışı işler aynı örnekten çıkar.
        var ornek = Surecler.hepsi()
        var zaman = Date().timeIntervalSince1970
        if kapsam == .tam, onceki.isEmpty || zaman - oncekiZaman > Tarayici.ornekEskime {
            onceki = ornek
            oncekiZaman = zaman
            Thread.sleep(forTimeInterval: Tarayici.ciftAraligi)
            ornek = Surecler.hepsi()
            zaman = Date().timeIntervalSince1970
        }
        if kapsam == .tam {
            s.gruplar = Gruplama.grupla(onceki: onceki, simdiki: ornek, gecen: zaman - oncekiZaman,
                                        oturumlar: Oturumlar.oku(), makine: makine)
        }
        onceki = ornek
        oncekiZaman = zaman
        s.disIsler = Tarayici.disSatirlari(kosanlar: gorunum.kosanlar, ayar: ayarlar, surecler: ornek)
        guard kapsam == .tam else { return s }

        // Geçmiş ve ölçüm günlüğü büyük dosyalardır (MB'larca JSON satırı): yalnız değiştiklerinde yeniden okunur.
        let gd = DosyaDamgasi.al([Yollar.gunluk.path, Yollar.ayarlar.path])
        if tamGecmis || gd != gecmisDamgasi {
            s.gecmis = Tarayici.gecmisOku(ayarlar)
            gecmisDamgasi = gd
        }
        let od = DosyaDamgasi.al([Yollar.olcum.path + ".1", Yollar.olcum.path])
        if tamGecmis || od != olcumDamgasi {
            s.olcumler = OlcumGecmisi.oku(baslangic: an - 8 * 86400)
            olcumDamgasi = od
        }
        return s
    }

    // MARK: Okumalar

    /// Günlük + her işin görünen adı, projesi ve oturumu.
    static func gecmisOku(_ ayar: Ayarlar) -> [GecmisKaydi] {
        Gecmis.oku(enCok: 4000, pay: 2_000_000).map { g in
            GecmisKaydi(kayit: g, ad: g.isAdi ?? Siniflandirici.isAdi(komut: g.komut, ekKomutlar: ayar.ekKomutlar) ?? Metin.kisaAd(g.komut, sinif: g.sinif),
                        proje: g.proje ?? "", oturum: dolu(g.oturumBasligi) ?? g.oturum)
        }
    }

    static func dolu(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// Kuyruğun yakalamadığı ağır işler: adı, projesi (sürecin klasöründen) ve oturumu. `surecler` verilmezse
    /// süreçler burada taranır.
    static func disSatirlari(kosanlar: [Bilet], ayar: Ayarlar, surecler: [Int32: Surec]? = nil) -> [DisSatir] {
        var onbellek: [String: String?] = [:]
        return KuyrukDisi.bul(kosanlar: kosanlar, enAzBayt: 100 * 1_048_576, surecler: surecler).map { d in
            let klasor = Projeler.cwd(d.pid)
            let proje = klasor.map { Siniflandirici.projeAdi(kok: Projeler.depoKoku($0, onbellek: &onbellek), klasor: $0) } ?? ""
            return DisSatir(pid: d.pid, komut: d.komut,
                            ad: Siniflandirici.isAdi(komut: d.komut, ekKomutlar: ayar.ekKomutlar) ?? d.ad,
                            proje: proje, oturum: OturumBasligi.bul(pid: d.pid, transcript: nil).baslik ?? "",
                            sinif: Siniflandirici.sinif(komut: d.komut, cwd: klasor ?? "/", ayarlar: ayar),
                            bellekMB: Int(d.bellek / 1_048_576), baslangic: d.baslangic)
        }
    }
}
