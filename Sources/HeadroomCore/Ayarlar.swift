import Foundation

/// Ortam değişkenleri `HEADROOM_` önekiyle okunur; yoksa eski ad (`SIRA_`) okunur. Eski adla açılmış kabuklar ve
/// betikler geçişten sonra da aynı çalışsın diye.
public enum Ortam {
    public static func deger(_ ad: String, ortam: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let v = ortam["HEADROOM_" + ad], !v.isEmpty { return v }
        return ortam["SIRA_" + ad]
    }
}

/// Bütün dosyalar tek klasörde durur: ayarlar, biletler, kilit ve günlük.
/// `HEADROOM_DIZIN` (eski adı `SIRA_DIZIN`) verilirse o klasör kullanılır (testler gerçek kuyruğa dokunmasın diye).
public enum Yollar {
    public static var kok: URL {
        kokCoz(ortam: ProcessInfo.processInfo.environment, ev: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Çözme sırası: ortam değişkeni → `~/.config/headroom` → (yalnız o yoksa) eski `~/.config/sira` → yeni yer.
    /// Eski klasör taşınmaz; taşımayı kurulum betiği yapar (`scripts/build.sh --install`).
    public static func kokCoz(ortam: [String: String], ev: URL) -> URL {
        if let d = Ortam.deger("DIZIN", ortam: ortam), !d.isEmpty {
            return URL(fileURLWithPath: d)
        }
        let yeni = ev.appendingPathComponent(".config/headroom")
        let eski = ev.appendingPathComponent(".config/sira")
        let fm = FileManager.default
        var klasor: ObjCBool = false
        if !fm.fileExists(atPath: yeni.path), fm.fileExists(atPath: eski.path, isDirectory: &klasor), klasor.boolValue {
            return eski
        }
        return yeni
    }
    public static var ayarlar: URL { kok.appendingPathComponent("ayarlar.json") }
    public static var biletler: URL { kok.appendingPathComponent("biletler") }
    public static var iptaller: URL { kok.appendingPathComponent("iptal") }
    /// Sahiplenilmeden kaldırılan biletler; geç gelen `headroom al` biletini buradan geri alır (1 sa tutulur).
    public static var sahipsizler: URL { kok.appendingPathComponent("sahipsiz") }
    public static var kilit: URL { kok.appendingPathComponent("kilit") }
    public static var gunluk: URL { kok.appendingPathComponent("gunluk.jsonl") }
    public static var sonBaslatma: URL { kok.appendingPathComponent("son-baslatma") }
    public static var sayac: URL { kok.appendingPathComponent("sayac.json") }
    /// Sanal bellek sayaçlarının son örnekleri ve sıkışma (thrashing) durumu; daemon olmadığı için dosyada durur.
    public static var makine: URL { kok.appendingPathComponent("makine.json") }
    public static var makineKilit: URL { kok.appendingPathComponent("makine.kilit") }
    /// Kalibrasyon için dakikada bir yazılan hızlar; küçük tutulur, dolunca döner.
    public static var olcum: URL { kok.appendingPathComponent("olcum.jsonl") }
    /// İmza başına geçmiş tepe bellek ayak izleri; tahmin buradan gelir.
    public static var bellekGecmisi: URL { kok.appendingPathComponent("bellek-gecmisi.json") }
    /// Bilet başına çekirdek payı dosyaları (`PayDosyasi`); hook'un sardığı komut `source` eder.
    public static var paylar: URL { kok.appendingPathComponent("pay") }
    public static var oturumlar: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")
    }

    public static func hazirla() {
        let fm = FileManager.default
        try? fm.createDirectory(at: biletler, withIntermediateDirectories: true)
        try? fm.createDirectory(at: iptaller, withIntermediateDirectories: true)
        try? fm.createDirectory(at: sahipsizler, withIntermediateDirectories: true)
    }
}

public struct Ayarlar: Codable, Equatable, Sendable {
    /// Kapalıysa hook hiçbir komuta dokunmaz, bekleyenler de hemen başlar.
    public var etkin = true
    /// Sınıf başına aynı anda koşabilecek iş sayısı.
    public var sinirlar: [String: Int] = ["agir": 2, "tarayici": 1, "vm": 1]
    /// Bütün sınıfların toplamı.
    public var toplam = 3
    /// İşlemcinin kullanıcı payı (user + nice, %) buna ulaşınca yeni iş başlamaz. Sistem payı sayılmaz:
    /// bellek sıkışmasında sistem payı şişer ve kapıyı yanlış nedenle kilitler; onu sıkışma kapısı ölçer.
    public var islemciEsigi = 90
    /// Eski bellek doluluğu sınırı (%). Artık karar vermez, yalnız ekranda gösterilir; asıl kapı bellek bütçesidir.
    public var bellekEsigi = 90
    /// Kuyruk işlerinin toplam bellek tavanı (MB). 0: tavan yok (RAM). Bütçe = min(tavan, canlı oda + koşanların canlı ayak izi).
    public var bellekTavani = 0
    /// Geçmişi olmayan işin sınıfa göre bellek tahmini (MB).
    public var sinifBellek: [String: Int] = ["agir": 2048, "tarayici": 1536, "vm": 4096]
    /// Geçmiş tepe ayak izinin çarpanı; tahmin = son koşuların en büyüğü × bu.
    public var gecmisCarpani = 1.2
    /// Bellek kapısı iki kademelidir (sayfa/sn, `hizPenceresi` saniyelik ortalama; `Ayarlar.anlikKademe`).
    /// Hafif ("zorlanıyor"): swapin > `swapinKapat` YA DA decompress > `decompKapat`. İşler tek tek, yalnız küçükleri başlar.
    public var swapinKapat = 2500
    public var decompKapat = 80_000
    /// Ağır ("sıkıştı"): (swapin > `agirSwapin` VE swapout > `agirSwapout`) YA DA decompress > `agirDecomp`.
    /// Hiçbir iş başlamaz; kendiliğinden duraklatma yalnız bunda.
    public var agirSwapin = 4000
    public var agirSwapout = 2000
    public var agirDecomp = 100_000
    /// Eski tek kademeli kapının açılma eşikleri. Ayar sürümü 2'den beri karar vermez; eski dosya bozulmasın diye
    /// okunur ve yazılır.
    public var swapinAc = 1250
    public var decompAc = 75_000
    /// Kademe, ölçümler o kademenin altına indikten sonra bu kadar saniye orada kalınca bir alta iner
    /// (sıkıştı → zorlanıyor → sakin). Bu sürede o kademeye yeniden çıkan bir ölçüm sayacı baştan başlatır.
    public var sakinSure = 15
    /// Hafif kademede (zorlanıyor) başlayabilecek işin en büyük tahmini (MB). Sınıf varsayılanı (2 048) geçebilsin
    /// diye 2 048: geçmişi olmayan iş de koşup öğrenilebilir.
    public var zorlanmaEnBuyukMB = 2048
    /// Hızların ortalandığı pencere (sn).
    public var hizPenceresi = 10
    /// Belleğe sığmadığı için bu kadar saniye bekleyen iş arkasındakilerin önünü keser; koşanlar bitince ona yer açılır.
    public var buyukIsOnceligi = 600
    /// Fanın kipi. `oto` dışındakiler `headroom-fan` yardımcısı kuruluysa uygulanır.
    public var fanKipi: FanKipi = .oto
    /// Sessiz, Dengeli, Tam güç ve Elle kiplerinin devirleri; boş alan varsayılanı alır (`FanDevirleri`).
    public var fanDevirleri = FanDevirleri()
    /// Sınıf başına kullanıcının eklediği komutlar, düz metin ("deno test"); komut konumunda aranır.
    public var ekKomutlar: [String: [String]] = [:]
    /// Ön plandaki komut sırada en çok bu kadar saniye bekler, sonra yerini tutup çıkar.
    public var onBekleme = 45
    /// Kuyruktan hiçbir iş koşmuyorken bir bilet bu kadar saniye beklediyse makine dolu olsa da başlar.
    public var acKalma = 300
    /// Bekleyeni kalmayan bilet sıradaki yerini bu kadar saniye tutar.
    public var rezerve = 900
    /// İki başlatma arasında bırakılan saniye; yük ortalaması geç tepki verdiği için.
    public var aralik = 5
    /// Bu kadar saattir boşta duran oturum "açık unutulmuş" sayılır.
    public var bostaSaat = 24
    /// Sınıf başına ek desenler (regex), komutun tırnak dışı kısmında aranır.
    public var ekDesenler: [String: [String]] = [:]
    /// Soğuma: aynı anahtar `sogumaPenceresi` sn içinde `sogumaSayisi` kez bellek yüzünden sonlandıysa sonraki deneme
    /// son bitişten `sogumaSuresi` sn sonraya kadar bekler. `sogumaSuresi` 0 ise soğuma yok.
    public var sogumaSayisi = 2
    public var sogumaPenceresi = 600
    public var sogumaSuresi = 300
    /// Hiçbir `headroom al`'ın sahiplenmediği bilet (başka bir hook komutu reddetti) bu kadar saniye sonra kaldırılır.
    public var sahipsizSure = 60
    /// Hook sarmanın sonuna `headroom al <bilet> --son $?` ekler: çıkış kodu kesin yazılır, bellek mesajı basılır.
    public var cikisYakala = true

    // Faz 3
    /// Çok büyük iş: bütçeden büyük VE kuyruk boşken kalacak çalışma odasını belirgin aşan iş kendiliğinden
    /// başlamaz, kullanıcının onayını bekler. Belirgin = tahmin > oda × `cokBuyukOran` YA DA tahmin − oda >
    /// `cokBuyukFarkMB`. İkisi de 0 ise ölçüt kapalıdır (eski davranış: tek başına başlar).
    public var cokBuyukOran = 1.25
    public var cokBuyukFarkMB = 1536
    /// "Bu Mac'te koşmayan komutlar": hook eşleşen komutu başlatmaz, kullanıcının mesajını oturuma verir.
    public var retKurallari: [RetKurali] = []
    /// Bellek sıkışınca (ağır kademe, taze ölçümle) ve kuyruktan birden çok iş koşuyorsa en son başlayan arka plan işi
    /// duraklatılır. Gerçek koşulda kalibre edilene kadar kapalı.
    public var otomatikDuraklat = false
    /// Kendiliğinden duraklatılmayan sınıflar: tarayıcı ve sanal makine işleri duvar saatine duyarlıdır.
    public var duraklatmaMuaf = ["tarayici", "vm"]
    /// Sıkışma bu kadar saniye sürünce ilk iş duraklatılır; iki duraklatma arasında da en az bu kadar beklenir.
    public var duraklatGecikme = 10
    /// Sıkışma geçince (kapı açılınca) duraklatılan işler bu aralıkla birer birer devam ettirilir (sn).
    public var devamAraligi = 30
    /// Kendiliğinden devam ettirilen iş bu kadar saniye yeniden duraklatılmaz; bu sürede başka iş de
    /// kendiliğinden duraklatılmaz (devam edenin sayfaları geri okunurken sıkışma yeniden görünür).
    public var tekrarBekleme = 300
    /// Kendiliğinden duraklatılan iş en çok bu kadar saniye durur, sonra sıkışma sürse de devam ettirilir. 0 = sınırsız.
    public var enUzunDuraklatma = 600
    /// Kendiliğinden duraklatma ön planda koşan (Claude'un Bash süresi işleyen) işlere de uygulansın mı.
    public var onPlanDuraklat = false
    /// Kaçak iş: koşan işin ağaç ayak izi Mac'in fiziksel kapasitesini (`kapasiteMB`) aşınca gözcü işin ağacını
    /// durdurur (SIGTERM, kısa süre sonra SIGKILL). Bu sınırın altındaki iş, tahmini ne kadar aşarsa aşsın, durdurulmaz.
    public var kacakDurdur = true
    /// Mac'in fiziksel kapasitesi (MB). 0: RAM × `Ayarlar.kapasiteCarpani` (16 GB'da 24 GB). Kaçak durdurma sınırı ve
    /// tahminde yok sayılan "imkânsız" geçmiş ölçümlerin sınırı aynı sayıdır.
    public var kacakSiniri = 0
    /// Ölçerek karar planı, Faz 2: başka iş koşarken başlayan Go işine çekirdek payı verilir (`PayKurali`). Kapalıyken
    /// hook pay dosyasını okutmaz, `headroom al` yazmaz (eski davranış).
    public var cekirdekPayi = true
    /// Ölçerek karar planı, Faz 3: çekirdek kapasitesine göre karar (`KapasiteKipi`). Gölgede karar eski kuralla verilir,
    /// yeni kural yalnız günlüğe ve `hr durum`'a yazar. `kapali` eski davranışın tamamıdır.
    public var kapasiteKurali: KapasiteKipi = .golge
    /// Yeni kuralda sabit sayı yalnız güvenlik tavanıdır: sınıf başına (verilmeyen sınıf `sinirlar`'dan) ve tarayıcı
    /// dışındaki işlerin toplamı. Tarayıcı işleri toplama girmez, kendi havuzları (`sinirlar["tarayici"]`) kalır.
    public var kapasiteTavani: [String: Int] = ["agir": 5]
    public var kapasiteToplam = 6
    /// Kuyruk dışı yakalama (`Yakalama`): Claude oturumlarının kuyruk dışında uzun süre çok çekirdek yiyen ağaçları
    /// bilet açılarak kuyruğa alınır. Kapalıyken yakalayıcı bilet açmaz.
    public var yakala = true
    /// Yakalanan iş Mac kasarken ve önünde bekleyen iş varken duraklatılsın mı.
    public var yakalaDuraklat = true
    /// Ayar dosyasının biçimi. 1: sürüm alanı yok, tek kademeli kapı. 2: iki kademeli kapı.
    public var surum = Ayarlar.guncelSurum
    public static let guncelSurum = 2

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = Ayarlar()
        etkin = try c.decodeIfPresent(Bool.self, forKey: .etkin) ?? v.etkin
        sinirlar = v.sinirlar.merging(try c.decodeIfPresent([String: Int].self, forKey: .sinirlar) ?? [:]) { $1 }
        toplam = try c.decodeIfPresent(Int.self, forKey: .toplam) ?? v.toplam
        islemciEsigi = try c.decodeIfPresent(Int.self, forKey: .islemciEsigi) ?? v.islemciEsigi
        bellekEsigi = try c.decodeIfPresent(Int.self, forKey: .bellekEsigi) ?? v.bellekEsigi
        // Bilinmeyen kip (daha yeni bir sürümün yazdığı) bütün ayarları bozmasın: Otomatik'e düşer.
        fanKipi = (try? c.decodeIfPresent(FanKipi.self, forKey: .fanKipi)) ?? v.fanKipi
        fanDevirleri = (try? c.decodeIfPresent(FanDevirleri.self, forKey: .fanDevirleri)) ?? v.fanDevirleri
        ekKomutlar = try c.decodeIfPresent([String: [String]].self, forKey: .ekKomutlar) ?? v.ekKomutlar
        onBekleme = try c.decodeIfPresent(Int.self, forKey: .onBekleme) ?? v.onBekleme
        acKalma = try c.decodeIfPresent(Int.self, forKey: .acKalma) ?? v.acKalma
        rezerve = try c.decodeIfPresent(Int.self, forKey: .rezerve) ?? v.rezerve
        aralik = try c.decodeIfPresent(Int.self, forKey: .aralik) ?? v.aralik
        bostaSaat = try c.decodeIfPresent(Int.self, forKey: .bostaSaat) ?? v.bostaSaat
        ekDesenler = try c.decodeIfPresent([String: [String]].self, forKey: .ekDesenler) ?? v.ekDesenler
        bellekTavani = try c.decodeIfPresent(Int.self, forKey: .bellekTavani) ?? v.bellekTavani
        sinifBellek = v.sinifBellek.merging(try c.decodeIfPresent([String: Int].self, forKey: .sinifBellek) ?? [:]) { $1 }
        gecmisCarpani = try c.decodeIfPresent(Double.self, forKey: .gecmisCarpani) ?? v.gecmisCarpani
        swapinKapat = try c.decodeIfPresent(Int.self, forKey: .swapinKapat) ?? v.swapinKapat
        swapinAc = try c.decodeIfPresent(Int.self, forKey: .swapinAc) ?? v.swapinAc
        decompKapat = try c.decodeIfPresent(Int.self, forKey: .decompKapat) ?? v.decompKapat
        decompAc = try c.decodeIfPresent(Int.self, forKey: .decompAc) ?? v.decompAc
        sakinSure = try c.decodeIfPresent(Int.self, forKey: .sakinSure) ?? v.sakinSure
        hizPenceresi = try c.decodeIfPresent(Int.self, forKey: .hizPenceresi) ?? v.hizPenceresi
        buyukIsOnceligi = try c.decodeIfPresent(Int.self, forKey: .buyukIsOnceligi) ?? v.buyukIsOnceligi
        sogumaSayisi = try c.decodeIfPresent(Int.self, forKey: .sogumaSayisi) ?? v.sogumaSayisi
        sogumaPenceresi = try c.decodeIfPresent(Int.self, forKey: .sogumaPenceresi) ?? v.sogumaPenceresi
        sogumaSuresi = try c.decodeIfPresent(Int.self, forKey: .sogumaSuresi) ?? v.sogumaSuresi
        sahipsizSure = try c.decodeIfPresent(Int.self, forKey: .sahipsizSure) ?? v.sahipsizSure
        cikisYakala = try c.decodeIfPresent(Bool.self, forKey: .cikisYakala) ?? v.cikisYakala
        cokBuyukOran = try c.decodeIfPresent(Double.self, forKey: .cokBuyukOran) ?? v.cokBuyukOran
        cokBuyukFarkMB = try c.decodeIfPresent(Int.self, forKey: .cokBuyukFarkMB) ?? v.cokBuyukFarkMB
        retKurallari = (try? c.decodeIfPresent([RetKurali].self, forKey: .retKurallari)) ?? v.retKurallari
        otomatikDuraklat = try c.decodeIfPresent(Bool.self, forKey: .otomatikDuraklat) ?? v.otomatikDuraklat
        duraklatGecikme = try c.decodeIfPresent(Int.self, forKey: .duraklatGecikme) ?? v.duraklatGecikme
        devamAraligi = try c.decodeIfPresent(Int.self, forKey: .devamAraligi) ?? v.devamAraligi
        tekrarBekleme = try c.decodeIfPresent(Int.self, forKey: .tekrarBekleme) ?? v.tekrarBekleme
        enUzunDuraklatma = try c.decodeIfPresent(Int.self, forKey: .enUzunDuraklatma) ?? v.enUzunDuraklatma
        onPlanDuraklat = try c.decodeIfPresent(Bool.self, forKey: .onPlanDuraklat) ?? v.onPlanDuraklat
        agirSwapin = try c.decodeIfPresent(Int.self, forKey: .agirSwapin) ?? v.agirSwapin
        agirSwapout = try c.decodeIfPresent(Int.self, forKey: .agirSwapout) ?? v.agirSwapout
        agirDecomp = try c.decodeIfPresent(Int.self, forKey: .agirDecomp) ?? v.agirDecomp
        zorlanmaEnBuyukMB = try c.decodeIfPresent(Int.self, forKey: .zorlanmaEnBuyukMB) ?? v.zorlanmaEnBuyukMB
        duraklatmaMuaf = try c.decodeIfPresent([String].self, forKey: .duraklatmaMuaf) ?? v.duraklatmaMuaf
        kacakDurdur = try c.decodeIfPresent(Bool.self, forKey: .kacakDurdur) ?? v.kacakDurdur
        kacakSiniri = try c.decodeIfPresent(Int.self, forKey: .kacakSiniri) ?? v.kacakSiniri
        cekirdekPayi = try c.decodeIfPresent(Bool.self, forKey: .cekirdekPayi) ?? v.cekirdekPayi
        // Bilinmeyen kip (daha yeni sürüm) bütün ayarları bozmasın: gölgeye düşer.
        kapasiteKurali = (try? c.decodeIfPresent(KapasiteKipi.self, forKey: .kapasiteKurali)) ?? v.kapasiteKurali
        kapasiteTavani = v.kapasiteTavani.merging(try c.decodeIfPresent([String: Int].self, forKey: .kapasiteTavani) ?? [:]) { $1 }
        kapasiteToplam = try c.decodeIfPresent(Int.self, forKey: .kapasiteToplam) ?? v.kapasiteToplam
        yakala = try c.decodeIfPresent(Bool.self, forKey: .yakala) ?? v.yakala
        yakalaDuraklat = try c.decodeIfPresent(Bool.self, forKey: .yakalaDuraklat) ?? v.yakalaDuraklat
        let dosyaSurumu = try c.decodeIfPresent(Int.self, forKey: .surum) ?? 1
        if dosyaSurumu < 2 { surum1den2ye() }
        surum = Ayarlar.guncelSurum
    }

    /// Sürüm 1 → 2 geçişi. Eski uygulama ayarı kaydederken bütün anahtarları yazdığı için dosyadaki eski varsayılanlar
    /// kullanıcının seçimi sayılmaz; yalnız eski varsayılana eşit olan değer yeni varsayılana taşınır, elle verilmiş değer
    /// kalır. `swapinKapat`/`decompKapat` artık hafif kademenin eşiğidir; `swapinAc`/`decompAc` karar vermez.
    mutating func surum1den2ye() {
        let v = Ayarlar()
        if decompKapat == 150_000 { decompKapat = v.decompKapat }
        if sakinSure == 30 { sakinSure = v.sakinSure }
        // `otomatikDuraklat` taşınmaz: dosyada açıkça true yazıyorsa kullanıcının seçimi sayılır (eksikse yeni varsayılan
        // false gelir). Kendiliğinden duraklatma artık yalnız taze sıkıştı ölçümünde ve muaf olmayan sınıfta olur.
    }

    /// Kuyruk boşken kalacak çalışma odası `odaMB` iken `istekMB`'lık iş çok büyük mü (onay ister mi)?
    /// Bütçe = min(tavan, oda); bütçeye sığan iş hiçbir zaman çok büyük değildir. Saf.
    ///
    /// 19 Kas 2026: yalnız Mac'in fiziksel kapasitesini (`kapasiteMB`) aşan iş onay ister. Öncesinde odayı aşan her iş
    /// onay bekliyordu; 12 GB'lık `pnpm typecheck:native` onaylanınca Mac sakin kaldı ve kullanıcı işini yapamadı.
    /// Kapasiteye sığan büyük iş kuyrukta yalnız kalınca ve bellek zorlanmıyorken kendiliğinden başlar.
    public func cokBuyuk(istekMB: Int, odaMB: Int, ramMB: Int) -> Bool {
        guard istekMB > min(tavanMB(ramMB: ramMB), odaMB) else { return false }
        if let kapasite = kapasiteMB(ramMB: ramMB), istekMB <= kapasite { return false }
        let oran = cokBuyukOran > 0 && Double(istekMB) > Double(odaMB) * cokBuyukOran
        let fark = cokBuyukFarkMB > 0 && istekMB - odaMB > cokBuyukFarkMB
        return oran || fark
    }

    public func sinir(_ sinif: String) -> Int { max(1, sinirlar[sinif] ?? 1) }

    /// Yeni kuralda sınıfın güvenlik tavanı.
    public func tavan(_ sinif: String) -> Int { max(1, kapasiteTavani[sinif] ?? sinir(sinif)) }

    /// Geçmişi olmayan işin tahmini (MB).
    public func sinifTahmini(_ sinif: String) -> Int { max(64, sinifBellek[sinif] ?? sinifBellek["agir"] ?? 2048) }

    /// `kacakSiniri` 0 iken kapasite = RAM × bu. İşin ayak izi (`ri_phys_footprint`) sıkıştırılmış ve swap'teki kısmı
    /// sıkıştırılmamış boyuyla sayar; 16 GB'lık Mac'te 24 GB, RAM'e bu Mac'in olağan swap'i (7–9 GB) eklenmiş kadardır.
    public static let kapasiteCarpani = 1.5

    /// Mac'in fiziksel kapasitesi (MB): kaçak durdurma sınırı, tahminde bunun üstündeki geçmiş ölçüm sayılmaz.
    /// RAM bilinmiyorsa (0) ve elle sınır yoksa nil. Saf.
    public func kapasiteMB(ramMB: Int) -> Int? {
        if kacakSiniri > 0 { return kacakSiniri }
        guard ramMB > 0 else { return nil }
        return Int((Double(ramMB) * Ayarlar.kapasiteCarpani).rounded())
    }

    /// Bellek tavanı (MB); 0 ise RAM'in yarısı.
    /// 20 Kas 2026: 0 artık tavan yok demektir (RAM kadar). Sabit RAM/2 tavanı Mac sakinken işleri bekletiyordu;
    /// asıl sınır kasma kapısıdır (kademe), bütçe canlı odadan gelir.
    public func tavanMB(ramMB: Int) -> Int { bellekTavani > 0 ? bellekTavani : max(1024, ramMB) }

    public static func oku() -> Ayarlar {
        guard let veri = try? Data(contentsOf: Yollar.ayarlar),
              let a = try? JSONDecoder().decode(Ayarlar.self, from: veri) else { return Ayarlar() }
        return a
    }

    public func kaydet() {
        Yollar.hazirla()
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let veri = try? e.encode(self) { try? veri.write(to: Yollar.ayarlar, options: .atomic) }
    }
}
