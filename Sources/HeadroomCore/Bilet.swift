import Foundation

public enum BiletDurum: String, Codable, Sendable {
    /// Hook oluşturdu, komut henüz sıraya gelmedi (ya da bekleyeni çıktı, yeri tutuluyor).
    case yeni
    /// Bir `headroom al` süreci bu bilet için bekliyor.
    case bekliyor
    /// Slotu aldı, komut koşuyor.
    case kosuyor
}

/// Kuyruktaki tek iş. Yeni alanların hepsi isteğe bağlıdır: eski sürümün yazdığı bilet dosyası da çözülür.
public struct Bilet: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var sinif: String
    public var komut: String
    public var cwd: String
    /// Görünen oturum adı (ör. hay360-3b).
    public var oturum: String
    public var oturumKimlik: String
    public var durum: BiletDurum
    public var olusturma: Double
    /// Kuyruktaki sıra anahtarı; küçük olan önde. "Öne al" bunu düşürür.
    public var sira: Double
    public var bekleyenPid: Int32?
    public var sonGorulme: Double
    /// Komutu koşan kabuk. Bu süreç bitince slot kendiliğinden boşalır.
    public var sahipPid: Int32?
    public var sahipBaslangic: Double?
    public var baslama: Double?
    /// Sınıf içindeki sıra numarası; fiş numarası bundan oluşur (A41). `headroom al` ilk turunda verir.
    public var no: Int?
    /// Koşarken oturduğu gişe, sınıf içinde 1'den başlar.
    public var gise: Int?

    /// Hook'u çağıran alt ajanın türü (varsa).
    public var ajan: String?
    /// Bellek tahmini (MB) ve nereden geldiği (`TahminKaynak`); `headroom al` ilk turda doldurur.
    public var tahminMB: Int?
    public var tahminKaynak: String?
    /// Tahminin okunur gerekçesi: "komuttaki --max-old-space-size=8192", "son 3 koşunun tepesi 6,1 GB × 1,2".
    public var tahminAciklama: String?
    /// Geçmiş anahtarı: çalışma klasörü kökü + normalleştirilmiş komut imzası.
    public var anahtar: String?
    /// Koşarken gözcünün ölçtüğü süreç ağacı ayak izi (MB): son örnek ve tepe.
    public var canliMB: Int?
    public var tepeMB: Int?
    public var olcumZamani: Double?
    /// Koşan işin ayak izini örnekleyen gözcü süreç.
    public var gozcuPid: Int32?
    /// Biliniyorsa komutun çıkış kodu. Sinyalle biten kabukta 128 + sinyal.
    public var cikis: Int32?
    /// Bekleyen biletin son bekleme nedeni (olgu cümlesi) ve türü (`BeklemeTuru`).
    public var bekleNeden: String?
    public var bekleTuru: String?

    // Faz 2
    /// İş başlarken bütçe (MB); bitişin bellek kaynaklı olup olmadığına bakılırken kullanılır.
    public var butceMB: Int?
    /// İş koşarken gözcünün bellek sıkışması gördüğü son an.
    public var sonSikisma: Double?
    /// Kabuk ya da komut sinyalle bittiyse sinyal numarası.
    public var sinyal: Int32?
    /// Aynı anahtarın soğuması bu ana kadar sürer; `headroom al` geçmişten hesaplar.
    public var sogumaSonu: Double?
    /// Kullanıcı soğumayı kaldırdı (`headroom baslat`); bellek ve yer kurallarına yine uyulur.
    public var sogumaAtla: Bool?

    // İşin kimliği (Faz 2 eki)
    /// Oturumun başlığı, kısaltılmadan (`OturumBasligi.sec`); kaynağı `BaslikKaynagi`. Alt ajan türü ayrı (`ajan`).
    public var oturumBasligi: String?
    public var oturumBaslikKaynagi: String?
    /// Hook girdisindeki `transcript_path`.
    public var transcript: String?
    /// Claude oturumunun süreç kimliği ve terminali.
    public var oturumPid: Int32?
    public var tty: String?
    /// İşin okunur adı ("swift build", "vue-tsc", "Playwright"; `Siniflandirici.isAdi`) ve proje adı
    /// (çalışma klasörünün depo kökünün son parçası; worktree'de ana depo).
    public var isAdi: String?
    public var proje: String?

    // Faz 3
    /// Komut Claude'un Bash aracında arka planda mı koşuyor (`run_in_background`); `headroom kos` için true.
    /// Eski biletlerde yok: kendiliğinden duraklatılmazlar.
    public var arkaPlan: Bool?
    /// Kullanıcı çok büyük işi onayladı ("Başlat", `headroom baslat`): tek başına kuralıyla başlar.
    public var onay: Bool?
    /// Gözcünün sürümü (`Duraklatma.gozcuSurumu`) ve başlangıç zamanı. Sürümü eski ya da olmayan gözcü işi
    /// duraklatamaz; böyle iş duraklatılmaz.
    public var gozcuSurum: Int?
    public var gozcuBaslangic: Double?
    /// Duraklatılmışsa ne zamandan beri, neden, hangi süreçler.
    public var duraklatma: DuraklatmaKaydi?
    /// Kullanıcının isteği: true duraklat, false devam ettir. Gözcü uygulayıp siler.
    public var duraklatIstek: Bool?
    /// Son devam ettirilme anı ve nedeni (`DevamNedeni`); art arda duraklatmayı önler.
    public var sonDevam: Double?
    public var sonDevamNeden: String?
    /// Bu koşudaki duraklatma sayısı ve toplam süresi (sn).
    public var duraklatmaSayisi: Int?
    public var duraklatmaToplam: Double?
    /// Gözcü işi kaçak diye durdurdu (ağaç ayak izi Mac'in kapasitesini aştı); bitiş `kacak` olur.
    public var kacak: KacakKaydi?

    // Ölçerek karar planı, Faz 1: çekirdek ölçümü (karar bunları kullanmaz).
    /// Ağacın son turdaki ve en yüksek çekirdek kullanımı (1 = tam bir çekirdek).
    public var cekirdek: Double?
    public var tepeCekirdek: Double?
    /// İşin o ana kadar harcadığı işlemci süresi (sn; bitmiş çocuklar dahil).
    public var islemciSn: Double?
    /// Çekirdek bekleme / koşma oranı (`ri_runnable_time`); 1 = koştuğu kadar sıra bekledi.
    public var beklemeOrani: Double?
    /// O sırada Docker/OrbStack VM'inin çekirdeği (son tur) ve iş boyunca harcadığı işlemci (sn). Makine geneli:
    /// iş tek başına koştuysa ona yazılabilir.
    public var dockerCekirdek: Double?
    public var dockerSn: Double?
    /// İş koşarken aynı anda koşan öbür kuyruk işlerinin en çok sayısı (0 = tek başına koştu).
    public var birlikte: Int?
    /// İş boyunca görülen en büyük kuyruk dışı yük.
    public var disYuk: DisYuk?

    // Ölçerek karar planı, Faz 2: çekirdek payı.
    /// Başlarken verilen pay (çekirdek; yalnız `payDurum == verildi`), pay kararının türü (`PayDurumu`) ve o anki boş
    /// çekirdek. Pay verilemeyen araçta (Go dışı) hepsi nil.
    public var pay: Int?
    public var payDurum: String?
    public var payBos: Double?

    // Ölçerek karar planı, Faz 3: kapasite kuralı.
    /// Geçmişten işin çekirdek tahmini (son koşuların en büyük ortalaması) ve en uzun süresi (sn); `headroom al` ilk turda
    /// doldurur. Geçmiş yoksa nil (sınıf varsayılanı, deneme yerine aday).
    public var cekirdekTahmini: Double?
    public var sureTahmini: Int?
    /// Yeni kural (açık kipte) işi deneme yerinde başlattı; `KapasiteKurali.denemeSuresi` dolunca normal iş sayılır.
    public var deneme: Bool?

    // Kuyruk dışı yakalama (2 Ara 2026)
    /// Hook'tan girmedi: bir Claude oturumunun kabuk ağacı kuyruk dışında uzun süre çok çekirdek yediği için yakalayıcı
    /// açtı (`Yakalama`). Sahibi ağacın kökü (Bash aracının kabuğu), sırası yakalandığı an.
    public var yakalandi: Bool?

    public var fis: String { Sinif.harf(sinif) + (no.map(String.init) ?? "?") }

    public var duraklatildi: Bool { duraklatma != nil }

    /// İş yer hesabında (sayı sınırı, çekirdek defteri) yer tutuyor mu? Sırasını beklemek için duraklatılmış yakalanan iş
    /// tutmaz: önündeki iş onun yerine başlasın diye duraklatıldı. Belleği yerinde durduğu için bellek defterinde kalır.
    public var yerTutar: Bool { !(yakalandi == true && duraklatma?.neden == .kuyrukDisi) }

    public init(id: String, sinif: String, komut: String, cwd: String, oturum: String, oturumKimlik: String,
                simdi: Double) {
        self.id = id
        self.sinif = sinif
        self.komut = komut
        self.cwd = cwd
        self.oturum = oturum
        self.oturumKimlik = oturumKimlik
        self.durum = .yeni
        self.olusturma = simdi
        self.sira = simdi
        self.sonGorulme = simdi
    }

    /// Hook açtı ama hiçbir `headroom al` sahiplenmedi (fiş numarası `headroom al`'ın ilk turunda verilir).
    /// Başka bir hook komutu reddettiyse bilet böyle kalır; yeri tutulan bilet sayılmaz.
    public var sahiplenildi: Bool { no != nil }

    /// "Aynı iş" kimliği: komutun gerçekten koştuğu klasör (worktree'ler ayrı kalır) + normalleştirilmiş imza.
    /// Saf: dosya sistemine bakmaz, eski biletlerde de hesaplanır. Heap bayrağı ve ortam atamaları imzada yoktur.
    public var isAnahtari: String {
        let klasor = Siniflandirici.calismaKlasoru(tara: Siniflandirici.sadeKabuk(komut), cwd: cwd)
        return (klasor as NSString).standardizingPath + " :: " + Tahminci.imza(komut)
    }

    /// Komutun tek satırlık kısa hali. Baştaki `cd <klasör> &&` atılır: oturumlar hep onunla başlar ve
    /// ekranda işin ne olduğunu gizler.
    public var ozet: String {
        var tek = komut.split(whereSeparator: \.isNewline).first.map(String.init) ?? komut
        while let r = tek.range(of: #"^\s*cd\s+(?:"[^"]*"|'[^']*'|\S+)\s*(?:&&|;)\s*"#, options: .regularExpression) {
            let kalan = String(tek[r.upperBound...])
            if kalan.trimmingCharacters(in: .whitespaces).isEmpty { break }
            tek = kalan
        }
        return tek.count > 90 ? String(tek.prefix(90)) + "…" : tek
    }

    /// Tahmin yoksa sınıf varsayılanı.
    public func tahmin(_ a: Ayarlar) -> Int { tahminMB ?? a.sinifTahmini(sinif) }

    /// Bu işin bütçeden tuttuğu yer (MB): beklenen tepe ile canlı ayak izinden büyük olanı. Tahmini aşan iş rezervini
    /// büyütür. Tahmin geçmişten geldiyse beklenen tepe ölçülmüş tepedir (tahmin ÷ `gecmisCarpani`): pay yeni işi
    /// başlatırken alınır, koşan işi ikinci kez şişirmez (20 Kas 2026: typecheck 12,5 GB ölçülüyor, 15 GB tutuyordu).
    public func rezervMB(_ a: Ayarlar) -> Int {
        let t = tahmin(a)
        let beklenen = tahminKaynak == "gecmis" && a.gecmisCarpani > 1 ? Int(Double(t) / a.gecmisCarpani) : t
        return max(beklenen, canliMB ?? 0)
    }

    /// Soğumada mı (kullanıcı kaldırmadıysa)?
    public func sogumada(_ simdi: Double) -> Bool { sogumaAtla != true && (sogumaSonu ?? 0) > simdi }
}
