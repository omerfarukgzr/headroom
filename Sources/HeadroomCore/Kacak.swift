import Darwin
import Foundation

/// Kaçak iş: koşan işin ağaç ayak izi Mac'in fiziksel kapasitesini aştı. 18 Kas 2026 olayı: `swift test --filter …`
/// içindeki bir testte sonsuz döngü vardı; ağaç ayak izi 2,5 dk içinde 46 GB'a çıktı (16 GB RAM, ~7 GB swap). Gözcü
/// ölçtü ama hiçbir şey yapmadı; Mac kilitlendi, işi sonunda Claude Code öldürdü. Ardından 46 GB imza geçmişine tepe
/// diye yazıldı ve aynı komut 55,6 GB tahminle onay bekler oldu.
///
/// Kural: yalnız Mac'e fiziksel olarak sığamayacak iş durdurulur. Sınırın altındaki iş tahmini ne kadar aşarsa aşsın,
/// makine ne kadar kasarsa kassın durdurulmaz (gerçek büyük iş yarıda kesilmez).
public struct KacakKaydi: Codable, Equatable, Sendable {
    /// İlk kez sınırın üstünde görüldüğü an.
    public var zaman: Double
    /// O andaki ağaç ayak izi ve sınır (MB).
    public var canliMB: Int
    public var sinirMB: Int
    /// Sinyal gönderilen süreç sayısı.
    public var surecSayisi: Int?
    /// İkinci aşamada sahip kabuk da durduruldu.
    public var kabukDahil: Bool?

    public init(zaman: Double, canliMB: Int, sinirMB: Int, surecSayisi: Int? = nil, kabukDahil: Bool? = nil) {
        self.zaman = zaman
        self.canliMB = canliMB
        self.sinirMB = sinirMB
        self.surecSayisi = surecSayisi
        self.kabukDahil = kabukDahil
    }
}

/// Gözcünün bu turda yapacağı.
public enum KacakEylemi: Equatable, Sendable {
    /// Sahip kabuğun altındaki süreçler durdurulur: kabuk sürer, `headroom al --son $?` ajana mesajı basar.
    case cocuklar
    /// Çocuklar durdurulduktan `Kacak.kabukGecikme` sn sonra ağaç hâlâ sınırın üstündeyse kabuk da durdurulur.
    case kabukDahil
}

public enum Kacak {
    /// SIGTERM'den sonra SIGKILL'e kadar beklenen sn.
    public static let sonlandirmaBekleme = 5.0
    /// Çocuklar durdurulduktan sonra ağaç hâlâ sınırın üstündeyse kabuğun da durdurulması için geçmesi gereken sn.
    public static let kabukGecikme = 10.0

    /// Bu Mac'in RAM'i (MB). Sahte değer: `HEADROOM_SAHTE_RAM` (MB).
    public static var fizikselRamMB: Int {
        if let s = Makine.sahte("SAHTE_RAM") { return Int(s) }
        return Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)
    }

    /// Kaçak durdurma sınırı (MB); durdurma kapalıysa ya da kapasite bilinmiyorsa nil. Saf.
    public static func sinirMB(ayar: Ayarlar, ramMB: Int) -> Int? {
        guard ayar.kacakDurdur else { return nil }
        return ayar.kapasiteMB(ramMB: ramMB)
    }

    /// Gözcünün kararı. `canliMB` işin şu anki ağaç ayak izi, `kayit` bu koşuda daha önce verilmiş kaçak kararı.
    /// Sınırın altındaysa (eşit dahil) hiçbir şey yapılmaz. Saf.
    public static func karar(canliMB: Int, sinirMB: Int?, kayit: KacakKaydi?, simdi: Double) -> KacakEylemi? {
        guard let s = sinirMB, canliMB > s else { return nil }
        guard let k = kayit else { return .cocuklar }
        if k.kabukDahil != true, simdi - k.zaman >= kabukGecikme { return .kabukDahil }
        return nil
    }

    /// İşin ağacını sonlandırır: SIGTERM (duraklatılmışsa ardından SIGCONT, sinyal teslim olsun), `bekleme` sn içinde
    /// bitmeyenlere SIGKILL. Hedef `Duraklatici.agac`'tır: açık Claude oturumlarının süreçleri, headroom'un kendisi ve
    /// pid 1 hiçbir zaman hedef olmaz. `kabukDahil` false ise sahip kabuk hedef dışıdır (ağaçta başka süreç yoksa o da
    /// hedeflenir). Sinyal gönderilen süreç sayısını döndürür. `HEADROOM_SINYAL_YOK=1` ise yalnız sayar.
    @discardableResult
    public static func sonlandir(sahip: Int32, baslangic: Double?, kabukDahil: Bool, bekleme: Double = sonlandirmaBekleme) -> Int {
        guard let agac = Duraklatici.agac(sahip: sahip, baslangic: baslangic) else { return 0 }
        var hedef = agac.filter { kabukDahil || $0 != sahip }
        if hedef.isEmpty, agac.contains(sahip) { hedef = [sahip] }
        let kimlik = hedef.map { (pid: $0, baslangic: Surecler.bilgi($0)?.baslangic) }
        guard !Duraklatici.sinyalYok else { return kimlik.count }
        // Önce yapraklar: ebeveyn önce ölürse çocuklar launchd'ye geçer, yine de listede oldukları için sinyal alırlar.
        for k in kimlik.reversed() {
            kill(k.pid, SIGTERM)
            kill(k.pid, SIGCONT)
        }
        let son = Date().timeIntervalSince1970 + bekleme
        while Date().timeIntervalSince1970 < son {
            if !kimlik.contains(where: { Surecler.ayniSurec($0.pid, baslangic: $0.baslangic) }) { break }
            usleep(200_000)
        }
        for k in kimlik where Surecler.ayniSurec(k.pid, baslangic: k.baslangic) { kill(k.pid, SIGKILL) }
        return kimlik.count
    }
}

// MARK: - İşin kendisi mi şişti?

extension Bitis {
    /// Bu bitişten sonra `--son` stderr'e olgu cümleleri basar mı.
    public static func mesajVerir(_ t: BitisTuru) -> Bool { t == .bellek || t == .supheli || t == .kacak }

    /// Tepe tahminin bu kadar katını VE bu kadar MB fazlasını geçince "iş kendisi şişti" sayılır.
    public static let sismeOrani = 4.0
    public static let sismeFarkMB = 4096

    /// İşin tepesi tahminin çok üstünde mi (ya da kaçak mı)? Öyleyse "hata kodda değil" demek yanlıştır: iş
    /// makinenin değil kendi şişmesinin kurbanıdır. Saf.
    /// - Tahmin ölçüme ya da bildirime dayanıyorsa (geçmiş: önceki koşuların tepesi × 1,2; `HEADROOM_BELLEK`; heap
    ///   bayrağı): tepe tahminin `sismeOrani` katını VE `sismeFarkMB` fazlasını geçince.
    /// - Tahmin sınıf varsayılanıysa (iş ilk kez koşuyor) oran bir şey söylemez: gerçek büyük iş de 2 GB varsayılanı
    ///   kat kat aşar. Bu durumda yalnız iş tek başına Mac'in RAM'ini aştıysa.
    public static func kendisiSisti(tahminMB: Int?, tepeMB: Int?, kacak: Bool, tahminOlculmus: Bool = true, ramMB: Int = 0) -> Bool {
        if kacak { return true }
        guard let tepe = tepeMB else { return false }
        if ramMB > 0, tepe > ramMB { return true }
        guard tahminOlculmus, let tahmin = tahminMB, tahmin > 0 else { return false }
        return Double(tepe) >= Double(tahmin) * sismeOrani && tepe - tahmin >= sismeFarkMB
    }

    /// Girdiden: tahmin sınıf varsayılanı değilse ölçülmüş sayılır.
    static func kendisiSisti(_ g: BellekMesajiGirdisi) -> Bool {
        kendisiSisti(tahminMB: g.tahminMB, tepeMB: g.tepeMB, kacak: false,
                     tahminOlculmus: g.tahminKaynak != nil && g.tahminKaynak != TahminKaynak.sinif.rawValue, ramMB: g.ramMB ?? 0)
    }

    /// "Bu iş kendisi şişti (tahmin X, tepe Y); …" olgu cümlesi.
    static func sismeCumlesi(tahminMB: Int?, tepeMB: Int?) -> String {
        let t = tahminMB.map(Bicim.mb) ?? "bilinmiyor"
        let p = tepeMB.map(Bicim.mb) ?? "ölçülemedi"
        return "Bu iş kendisi şişti (tahmin \(t), tepe \(p)); hata büyük olasılıkla kodda (sonsuz döngü, sızıntı). "
            + "Aynı komutu yeniden koşmak aynı sonucu verir."
    }

    /// Kaçak iş durdurulduktan sonra stderr'e yazılan olgu cümleleri. Emir kipi yok. Saf.
    public static func kacakMesaji(_ g: BellekMesajiGirdisi, kacak k: KacakKaydi, ramMB: Int) -> String {
        var nasil: [String] = []
        if let s = g.karar.sinyal { nasil.append(sinyalAdi(s)) }
        if let c = g.cikis { nasil.append("çıkış kodu \(c)") }
        let ek = nasil.isEmpty ? "" : " (\(nasil.joined(separator: ", ")))"
        return [
            "headroom: \(g.fis) durduruldu\(ek): işin süreç ağacının ayak izi \(Bicim.sure(k.zaman - (g.baslama ?? k.zaman))) içinde "
                + "\(Bicim.mb(k.canliMB))'a çıktı ve bu Mac'in fiziksel olarak taşıyabileceği sınırı (\(Bicim.mb(k.sinirMB)); "
                + "RAM \(Bicim.mb(ramMB))) aştı. Mac kilitlenmesin diye headroom işin ağacını durdurdu.",
            sismeCumlesi(tahminMB: g.tahminMB, tepeMB: g.tepeMB),
            "Daha büyük heap ya da daha çok bellek bunu çözmez. Kuyruk bu ölçümü tahmine katmaz; aynı komutun sonraki "
                + "denemesine \(Bicim.mb(g.sonrakiTahminMB)) ayırır, sonraki deneme de sınırı aşarsa yine durdurulur.",
        ].joined(separator: "\n")
    }
}
