import AppKit
import HeadroomCore

enum Sekme: String, CaseIterable {
    case genel, isler, gecmis

    var ad: String {
        switch self {
        case .genel: return "Genel bakış"
        case .isler: return "İşler"
        case .gecmis: return "Geçmiş"
        }
    }
}

enum AyarSekmesi: String, CaseIterable {
    case genel, sinirlar, komutlar, fan

    var ad: String {
        switch self {
        case .genel: return "Genel"
        case .sinirlar: return "Sınırlar"
        case .komutlar: return "Komutlar"
        case .fan: return "Fan"
        }
    }
}

enum GecmisDonem: String, CaseIterable {
    case bugun, dun, hafta

    var ad: String {
        switch self {
        case .bugun: return "Bugün"
        case .dun: return "Dün"
        case .hafta: return "Son 7 gün"
        }
    }
}

/// Sıraya girmeden koşan ağır iş.
struct DisSatir: Identifiable {
    var pid: Int32
    var komut: String
    var ad: String
    var proje: String
    var oturum: String
    var sinif: String?
    var bellekMB: Int
    var baslangic: Double
    var id: Int32 { pid }
}

/// Günlükteki bir iş ve ekranda görünen adları (bir kez hesaplanır; desenler pahalıdır).
struct GecmisKaydi: Identifiable {
    var kayit: GecmisIs
    var ad: String
    var proje: String
    var oturum: String
    var id: String { kayit.id }
}

/// Zaman grafiğinin tek örneği.
struct GrafikOrnegi {
    var zaman: Double
    var deger: Double
    var seviye: BaskiSeviyesi = .sakin
}

/// Ekranların gösterdiği her şey. Hafif yenileme (işlemci, bellek, fan, kuyruk) sürekli döner;
/// süreç taraması, geçmiş ve ölçüm günlüğü yalnız pencere açıkken okunur.
@MainActor
final class Durum: ObservableObject {
    @Published var sekme: Sekme = .genel
    @Published var ayarSekmesi: AyarSekmesi = .genel
    @Published var makine = Makine()
    @Published var ayarlar = Ayarlar.oku()
    @Published var gorunum = Gorunum()
    /// Bekleyen biletlerin kararı, bilet kimliğine göre.
    @Published var ayrintilar: [String: KararAyrinti] = [:]
    @Published var fan = FanDurumu()
    @Published var gruplar: [Grup] = []
    @Published var gecmis: [GecmisKaydi] = []
    /// Geçmiş ve ölçüm günlüğü ilk kez okundu mu; okunana kadar ekranlar yükleniyor hali gösterir.
    @Published var gecmisYuklendi = false
    @Published var olcumYuklendi = false
    @Published var disIsler: [DisSatir] = []
    /// `olcum.jsonl`: dakikada bir bellek hızları (son 7 gün, dosyada ne kadar varsa).
    @Published var olcumler: [OlcumKaydi] = []
    /// Son 5 dakika, 2 sn'de bir: işlemci (%), sıcaklık (°C), baskı (hızın kapanma eşiğine oranı).
    @Published var islemciGecmisi: [GrafikOrnegi] = []
    @Published var sicaklikGecmisi: [GrafikOrnegi] = []
    @Published var baskiGecmisi: [GrafikOrnegi] = []
    @Published var simdi = Date().timeIntervalSince1970
    @Published var fanYardimci = Fan.yardimciKurulu
    @Published var fanHata: String?
    @Published var gecmisDonem: GecmisDonem = .bugun
    @Published var gecmisTumu = false
    /// İşler ekranında seçili satır.
    @Published var seciliIs: String?
    /// Örnek veriyle çiziliyorsa (`--ornek`) ölçüm ve dosya okuması yapılmaz.
    var ornekKipi = false

    let kuyruk = Kuyruk()
    private let olcer = Olcer()
    private let smc = SMC()
    let tarama = DispatchQueue(label: "headroom.tarama", qos: .utility)
    private var oncekiOrnek: [Int32: Surec] = [:]
    private var oncekiZaman = 0.0
    private var taramaSuruyor = false
    private var sonBaslatma = 0.0

    // MARK: Yenileme

    /// İşlemci, bellek, fan, ayarlar ve kuyruk. Ucuz: birkaç sistem çağrısı ve küçük dosyalar.
    func hafifYenile() {
        guard !ornekKipi else { return }
        simdi = Date().timeIntervalSince1970
        let yeni = Ayarlar.oku()
        if yeni != ayarlar { ayarlar = yeni }
        makine = olcer.oku(ayar: ayarlar)
        if let smc { fan = Fan.oku(smc) }
        let an = simdi
        let ayar = ayarlar
        gorunum = kuyruk.kilitli {
            kuyruk.temizle(simdi: an, ayarlar: ayar)
            return kuyruk.gorunum()
        }
        sonBaslatma = kuyruk.sonBaslatma()
        kararlariHesapla()
        grafiklereEkle()
        fanGuvenligi()
    }

    /// Bekleyen her biletin kararını kuyruğun kendi karar fonksiyonuna sorar.
    func kararlariHesapla() {
        let olcum = makine.kabulOlcumu
        var sonuc: [String: KararAyrinti] = [:]
        for b in gorunum.bekleyenler {
            sonuc[b.id] = Kuyruk.kararAyrintili(id: b.id, kosanlar: gorunum.kosanlar, bekleyenler: gorunum.bekleyenler,
                                                ayarlar: ayarlar, olcum: olcum, simdi: simdi, sonBaslatma: sonBaslatma)
        }
        ayrintilar = sonuc
    }

    private func grafiklereEkle() {
        let an = simdi
        let m = makine
        islemciGecmisi.append(GrafikOrnegi(zaman: an, deger: m.islemci))
        if fan.sicaklik > 0 { sicaklikGecmisi.append(GrafikOrnegi(zaman: an, deger: fan.sicaklik)) }
        if let h = m.sikisma.hizlar {
            let o = OlcumKaydi(zaman: an, swapin: h.swapin, decomp: h.decomp, sikisma: m.sikisma.sikisiyor,
                               swapout: h.swapout, kademe: baski)
            baskiGecmisi.append(GrafikOrnegi(zaman: an, deger: o.oran(ayarlar), seviye: baski))
        }
        islemciGecmisi.removeAll { an - $0.zaman > 300 }
        sicaklikGecmisi.removeAll { an - $0.zaman > 300 }
        baskiGecmisi.removeAll { an - $0.zaman > 1800 }
    }

    /// Süreçleri tarar: sahibine göre gruplar, sıraya girmeden koşan işler ve (`tam` ise) geçmiş ile ölçüm günlüğü.
    func agirYenile(tam: Bool = true) {
        guard !ornekKipi, !taramaSuruyor else { return }
        taramaSuruyor = true
        let onceki = oncekiOrnek
        let oncekiZaman = self.oncekiZaman
        let makine = self.makine
        let kosanlar = gorunum.kosanlar
        let ayar = ayarlar
        tarama.async {
            let an = Date().timeIntervalSince1970
            let ornek = Surecler.hepsi()
            let gruplar = !tam || onceki.isEmpty ? [] : Gruplama.grupla(onceki: onceki, simdiki: ornek, gecen: an - oncekiZaman,
                                                                         oturumlar: Oturumlar.oku(), makine: makine)
            let dis = Durum.disSatirlari(kosanlar: kosanlar, ayar: ayar)
            let gecmis = tam ? Durum.gecmisOku(ayar) : nil
            let olcum = tam ? OlcumGecmisi.oku(baslangic: an - 8 * 86400) : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.oncekiOrnek = ornek
                    self.oncekiZaman = an
                    if !gruplar.isEmpty { self.gruplar = gruplar }
                    if let gecmis {
                        self.gecmis = gecmis
                        self.gecmisYuklendi = true
                    }
                    if let olcum {
                        self.olcumler = olcum
                        self.olcumYuklendi = true
                    }
                    self.disIsler = dis
                    self.taramaSuruyor = false
                }
            }
        }
    }

    /// Günlük + her işin görünen adı, projesi ve oturumu.
    nonisolated static func gecmisOku(_ ayar: Ayarlar) -> [GecmisKaydi] {
        Gecmis.oku(enCok: 4000, pay: 2_000_000).map { g in
            GecmisKaydi(kayit: g, ad: g.isAdi ?? Siniflandirici.isAdi(komut: g.komut, ekKomutlar: ayar.ekKomutlar) ?? Metin.kisaAd(g.komut, sinif: g.sinif),
                        proje: g.proje ?? "", oturum: Durum.dolu(g.oturumBasligi) ?? g.oturum)
        }
    }

    nonisolated static func dolu(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// Kuyruğun yakalamadığı ağır işler: adı, projesi (sürecin klasöründen) ve oturumu.
    nonisolated static func disSatirlari(kosanlar: [Bilet], ayar: Ayarlar) -> [DisSatir] {
        var onbellek: [String: String?] = [:]
        return KuyrukDisi.bul(kosanlar: kosanlar, enAzBayt: 100 * 1_048_576).map { d in
            let klasor = Projeler.cwd(d.pid)
            let proje = klasor.map { Siniflandirici.projeAdi(kok: Projeler.depoKoku($0, onbellek: &onbellek), klasor: $0) } ?? ""
            return DisSatir(pid: d.pid, komut: d.komut,
                            ad: Siniflandirici.isAdi(komut: d.komut, ekKomutlar: ayar.ekKomutlar) ?? d.ad,
                            proje: proje, oturum: OturumBasligi.bul(pid: d.pid, transcript: nil).baslik ?? "",
                            sinif: Siniflandirici.sinif(komut: d.komut, cwd: klasor ?? "/", ayarlar: ayar),
                            bellekMB: Int(d.bellek / 1_048_576), baslangic: d.baslangic)
        }
    }

    /// İki örneği arka arkaya alıp sonucu hemen yazar (yalnız `--resim` kipi için).
    func senkronTara(ara: Double) {
        hafifYenile()
        let ilk = Surecler.hepsi()
        Thread.sleep(forTimeInterval: ara)
        hafifYenile()
        let ornek = Surecler.hepsi()
        gruplar = Gruplama.grupla(onceki: ilk, simdiki: ornek, gecen: ara, oturumlar: Oturumlar.oku(), makine: makine)
        disIsler = Durum.disSatirlari(kosanlar: gorunum.kosanlar, ayar: ayarlar)
        gecmis = Durum.gecmisOku(ayarlar)
        olcumler = OlcumGecmisi.oku(baslangic: simdi - 8 * 86400)
        gecmisYuklendi = true
        olcumYuklendi = true
    }

    func ayarKaydet(_ degistir: (inout Ayarlar) -> Void) {
        var a = ayarlar
        degistir(&a)
        ayarlar = a
        guard !ornekKipi else { return }
        a.kaydet()
        kararlariHesapla()
    }

    // MARK: Kullanıcı işlemleri

    func oneAl(_ b: Bilet) {
        guard !ornekKipi else { return }
        kuyruk.oneAl(b.id)
        hafifYenile()
    }

    /// Soğumadaki işi soğumadan çıkarır; bellek ve yer kurallarına göre başlar.
    func sogumayiKaldir(_ b: Bilet) {
        guard !ornekKipi else { return }
        kuyruk.sogumayiKaldir(b.id)
        hafifYenile()
    }

    /// Çok büyük işi onaylar ("Yine de başlat"): kuyrukta başka iş koşmuyorken ve sıkışma yokken tek başına başlar.
    func onayla(_ b: Bilet) {
        guard !ornekKipi else { return }
        kuyruk.onayla(b.id)
        hafifYenile()
    }

    /// Koşan işi duraklatır ya da devam ettirir; isteği işin gözcüsü 1–2 sn içinde uygular.
    func duraklat(_ b: Bilet, _ duraklat: Bool) {
        guard !ornekKipi else { return }
        kuyruk.duraklatmaIste(b.id, duraklat: duraklat)
        hafifYenile()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { MainActor.assumeIsolated { self.hafifYenile() } }
    }

    func cikar(_ b: Bilet) {
        let uyari = NSAlert()
        uyari.messageText = "Bu iş sıradan çıkarılsın mı?"
        uyari.informativeText = "\(b.gorunenAd) · \(b.gorunenProje)\n\nKomut başlatılmaz, oturuma sıradan çıkarıldığı söylenir."
        uyari.alertStyle = .warning
        uyari.addButton(withTitle: "Sıradan çıkar")
        uyari.addButton(withTitle: "Vazgeç")
        NSApp.activate(ignoringOtherApps: true)
        guard uyari.runModal() == .alertFirstButtonReturn, !ornekKipi else { return }
        kuyruk.iptal(b.id)
        hafifYenile()
    }

    func kopyala(_ metin: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(metin, forType: .string)
    }
}
