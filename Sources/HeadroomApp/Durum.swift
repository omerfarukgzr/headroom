import AppKit
import HeadroomCore

/// Ekranların gösterdiği her şey. Okuma `Tarayici`'da, arka planda yapılır; kapsamını ve sıklığını `AppDelegate`
/// neyin ekranda olduğuna göre seçer.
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
    /// Kurulu yardımcı bu uygulamanınkinden eski mi (`Fan.kuruluSurum`); açılışta ve kurulumdan sonra bakılır.
    @Published var fanYardimciEski = false
    /// Koşan ya da sırada bekleyen yardımcı çağrısı sayısı (elle kipin tutması 8 sn'ye kadar beklenir).
    @Published var fanSuren = 0
    /// Seçili kipi koruma: fan kendiliğinden otomatiğe dönerse yeniden uygular (`FanKoruma`).
    @Published var fanKoruma = FanKoruma()
    @Published var gecmisDonem: GecmisDonem = .bugun
    @Published var gecmisTumu = false
    /// İşler ekranında seçili satır.
    @Published var seciliIs: String?
    /// Örnek veriyle çiziliyorsa (`--ornek`) ölçüm ve dosya okuması yapılmaz.
    var ornekKipi = false

    /// Ölçüm ve dosya okuması arka planda (`Tarayici.sira`); ana thread yalnız sonucu yayımlar.
    let tarayici = Tarayici()
    var kuyruk: Kuyruk { tarayici.kuyruk }
    /// Yardımcı çağrılarını sırayla, süreç taramasını bekletmeden koşar.
    let fanSirasi = DispatchQueue(label: "headroom.fan", qos: .userInitiated)
    /// Ayarlardaki devir değişince kip kısa bir beklemeden sonra bir kez uygulanır.
    var fanBekleyen: DispatchWorkItem?
    /// Sırada ya da koşmakta olan tur; yeni istek bundan genişse koşan tur bitince bir tur daha yapılır.
    private var suren: Tarayici.Kapsam?
    private var bekleyen: Tarayici.Kapsam?
    private var sonBaslatma = 0.0
    private var ayarYazimi = 0

    // MARK: Yenileme

    /// Arka planda okur, sonucu ana thread'de yayımlar. Bir tur sürerken gelen istek kaybolmaz: tur bitince
    /// istenen en geniş kapsamla bir kez daha okunur. `bitti` sonuç yayımlanınca çağrılır.
    func yenile(_ kapsam: Tarayici.Kapsam, bitti: (() -> Void)? = nil) {
        guard !ornekKipi else { return }
        if suren != nil {
            bekleyen = max(bekleyen ?? kapsam, kapsam)
            if let bitti { sonrakiBitti.append(bitti) }
            return
        }
        suren = kapsam
        let t = tarayici
        t.sira.async {
            let s = t.oku(kapsam)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.uygula(s)
                    self.suren = nil
                    bitti?()
                    if let b = self.bekleyen {
                        self.bekleyen = nil
                        let bekleyenler = self.sonrakiBitti
                        self.sonrakiBitti = []
                        self.yenile(b) { bekleyenler.forEach { $0() } }
                    }
                }
            }
        }
    }
    private var sonrakiBitti: [() -> Void] = []

    /// Kullanıcı işlemini (kuyruğa yazan, kilit alan) arka planda yapar, ardından ekranı tazeler.
    func arkada(_ is_: @escaping (Kuyruk) -> Void) {
        let t = tarayici
        t.sira.async { is_(t.kuyruk) }
        yenile(.simge)
    }

    /// İşlemci, bellek, fan, ayarlar ve kuyruk; ana thread'de, hemen (yalnız `--resim` kipi).
    func hafifYenile() {
        guard !ornekKipi else { return }
        uygula(tarayici.oku(.simge))
    }

    private func uygula(_ s: Tarayici.Sonuc) {
        simdi = s.an
        if ayarYazimi == 0, s.ayarlar != ayarlar { ayarlar = s.ayarlar }
        makine = s.makine
        if let f = s.fan, f != fan { fan = f }
        gorunum = s.gorunum
        sonBaslatma = s.sonBaslatma
        if let g = s.gruplar, !g.isEmpty { gruplar = g }
        if let d = s.disIsler { disIsler = d }
        if let g = s.gecmis {
            gecmis = g
            gecmisYuklendi = true
        }
        if let o = s.olcumler {
            olcumler = o
            olcumYuklendi = true
        }
        kararlariHesapla()
        grafiklereEkle()
        fanGuvenligi()
        fanKoru()
    }

    /// Bekleyen her biletin kararını kuyruğun kendi karar fonksiyonuna sorar.
    func kararlariHesapla() {
        let olcum = makine.kabulOlcumu
        var sonuc: [String: KararAyrinti] = [:]
        for b in gorunum.bekleyenler {
            sonuc[b.id] = Kuyruk.kararAyrintili(id: b.id, kosanlar: gorunum.kosanlar, bekleyenler: gorunum.bekleyenler,
                                                ayarlar: ayarlar, olcum: olcum, simdi: simdi, sonBaslatma: sonBaslatma)
        }
        if sonuc != ayrintilar { ayrintilar = sonuc }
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

    nonisolated static func dolu(_ s: String?) -> String? { Tarayici.dolu(s) }

    /// İki örneği arka arkaya alıp sonucu hemen yazar (yalnız `--resim` kipi için).
    func senkronTara(ara: Double) {
        hafifYenile()
        Thread.sleep(forTimeInterval: ara)
        uygula(tarayici.oku(.tam, tamGecmis: true))
    }

    func ayarKaydet(_ degistir: (inout Ayarlar) -> Void) {
        var a = ayarlar
        degistir(&a)
        ayarlar = a
        guard !ornekKipi else { return }
        kararlariHesapla()
        // Dosyaya arka planda yazılır. Yazım bitene kadar gelen turlar eski dosyayı okumuş olabilir; ekrandaki yeni
        // ayar onlarla geri alınmasın.
        ayarYazimi += 1
        tarayici.sira.async {
            a.kaydet()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.ayarYazimi -= 1 } }
        }
    }

    // MARK: Kullanıcı işlemleri

    func oneAl(_ b: Bilet) {
        guard !ornekKipi else { return }
        let id = b.id
        arkada { $0.oneAl(id) }
    }

    /// Soğumadaki işi soğumadan çıkarır; bellek ve yer kurallarına göre başlar.
    func sogumayiKaldir(_ b: Bilet) {
        guard !ornekKipi else { return }
        let id = b.id
        arkada { $0.sogumayiKaldir(id) }
    }

    /// Çok büyük işi onaylar ("Başlat"): kuyrukta başka iş koşmuyorken ve sıkışma yokken tek başına başlar.
    func onayla(_ b: Bilet) {
        guard !ornekKipi else { return }
        let id = b.id
        arkada { $0.onayla(id) }
    }

    /// İş kendiliğinden başlamayıp kullanıcıyı mı bekliyor (soğumada ya da Mac'e sığmadığı için onayda)?
    func elleBaslatilir(_ b: Bilet) -> Bool { sogumada(b) || beklemeTuru(b) == .onay }

    /// Kullanıcıyı bekleyen ilk iş (genel bakış ve menü başlığındaki "Başlat" için).
    var elleBekleyen: Bilet? { (gorunum.bekleyenler + gorunum.rezerveler).first(where: elleBaslatilir) }

    /// Ekrandaki tek "Başlat" düğmesi: soğumadaysa soğumayı kaldırır, onay bekliyorsa onaylar.
    func elleBaslat(_ b: Bilet) {
        if sogumada(b) { sogumayiKaldir(b) } else { onayla(b) }
    }

    /// Koşan işi duraklatır ya da devam ettirir; isteği işin gözcüsü 1–2 sn içinde uygular.
    func duraklat(_ b: Bilet, _ duraklat: Bool) {
        guard !ornekKipi else { return }
        let id = b.id
        arkada { $0.duraklatmaIste(id, duraklat: duraklat) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { MainActor.assumeIsolated { self.yenile(.simge) } }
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
        let id = b.id
        arkada { $0.iptal(id) }
    }

    func kopyala(_ metin: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(metin, forType: .string)
    }
}
