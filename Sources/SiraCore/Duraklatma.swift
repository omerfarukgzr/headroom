import Foundation

/// Duraklatılan süreç: pid ve başlangıç zamanı (pid yeniden kullanılmışsa sinyal gitmesin diye).
public struct DurdurulanSurec: Codable, Equatable, Sendable {
    public var pid: Int32
    public var baslangic: Double?
    public init(pid: Int32, baslangic: Double?) {
        self.pid = pid
        self.baslangic = baslangic
    }
}

public enum DuraklatmaNedeni: String, Codable, Sendable {
    /// Kullanıcı "Duraklat" dedi (`sira duraklat`, arayüz).
    case elle
    /// Bellek sıkışması; kendiliğinden.
    case sikisma
}

public enum DevamNedeni: String, Codable, Sendable {
    /// Kullanıcı "Devam ettir" dedi.
    case elle
    /// Sıkışma geçti (kapı açıldı).
    case sakinlesti
    /// Kendiliğinden duraklatma `enUzunDuraklatma`'yı doldurdu.
    case sureDoldu
    /// Kendiliğinden duraklatma ya da kuyruk kapatıldı.
    case kapatildi
    /// Duraklatan gözcü öldü, bilet silindi ya da gözcü çıkıyor.
    case gozcuYok
}

/// Biletteki duraklatma kaydı.
public struct DuraklatmaKaydi: Codable, Equatable, Sendable {
    public var baslangic: Double
    public var neden: DuraklatmaNedeni
    /// Durdurulan süreçler; devamda canlı olanlara (ağaçtan kopmuş olsalar da) SIGCONT gider.
    public var surecler: [DurdurulanSurec]
    /// Duraklatan gözcü.
    public var gozcuPid: Int32?
    public init(baslangic: Double, neden: DuraklatmaNedeni, surecler: [DurdurulanSurec] = [], gozcuPid: Int32? = nil) {
        self.baslangic = baslangic
        self.neden = neden
        self.surecler = surecler
        self.gozcuPid = gozcuPid
    }
}

public enum DuraklatmaEylemi: Equatable, Sendable {
    case duraklat(id: String, neden: DuraklatmaNedeni)
    case devam(id: String, neden: DevamNedeni)

    public var id: String {
        switch self {
        case .duraklat(let id, _), .devam(let id, _): return id
        }
    }
}

/// Duraklatma kararının girdisi. Saf veri.
public struct DuraklatmaGirdisi: Sendable {
    public var kosanlar: [Bilet]
    public var sikisma: SikismaDurumu
    public var basinc: Int
    public var ayar: Ayarlar
    public var simdi: Double
    public init(kosanlar: [Bilet], sikisma: SikismaDurumu, basinc: Int, ayar: Ayarlar, simdi: Double) {
        self.kosanlar = kosanlar
        self.sikisma = sikisma
        self.basinc = basinc
        self.ayar = ayar
        self.simdi = simdi
    }
}

public enum Duraklatma {
    /// Bu sürümün gözcüsü duraklatma isteklerini uygular. Daha eski gözcünün işi duraklatılmaz.
    public static let gozcuSurumu = 3

    /// İşi bu sürümün gözcüsü mü izliyor?
    public static func yonetilir(_ b: Bilet) -> Bool { (b.gozcuSurum ?? 0) >= gozcuSurumu && b.gozcuPid != nil }

    /// Bu iş kendiliğinden duraklatılabilir mi (koşul: sürüm, arka plan, yakın zamanda devam ettirilmemiş)?
    public static func aday(_ b: Bilet, ayar a: Ayarlar, simdi: Double) -> Bool {
        guard yonetilir(b), !b.duraklatildi, b.duraklatIstek != false else { return false }
        guard b.arkaPlan == true || (a.onPlanDuraklat && b.arkaPlan != nil) else { return false }
        if let d = b.sonDevam, simdi - d < Double(a.tekrarBekleme) { return false }
        return true
    }

    /// Koşan işler + bellek → yapılacak duraklat/devam eylemleri. Saf; her gözcü aynı girdiyle aynı kararı verir ve
    /// yalnız kendi işine ait eylemi uygular.
    /// - Kullanıcının isteği önce gelir (elle duraklat / devam).
    /// - Kuyruk kapalıysa bütün duraklatılmışlar, kendiliğinden duraklatma kapalıysa kendiliğinden duraklatılanlar
    ///   devam eder.
    /// - Kendiliğinden duraklatılan iş `enUzunDuraklatma` dolunca devam eder (sıkışma sürse de).
    /// - Sıkışma yokken (kapının kendi histerezisiyle açılmış) kendiliğinden duraklatılanlar `devamAraligi` arayla,
    ///   en uzun duranı önce, birer birer devam eder.
    /// - Sıkışma (ya da kritik basınç) `duraklatGecikme` sn sürmüşse ve duraklatılmamış en az iki iş koşuyorsa,
    ///   adaylardan en son başlayanı duraklatılır. Son duraklatmadan beri `duraklatGecikme`, son kendiliğinden
    ///   devamdan beri `tekrarBekleme` geçmemişse beklenir. Tek koşan iş hiçbir zaman kendiliğinden duraklatılmaz.
    public static func karar(_ g: DuraklatmaGirdisi) -> [DuraklatmaEylemi] {
        let a = g.ayar
        let t = g.simdi
        let kosan = g.kosanlar.filter(yonetilir)
        var eylemler: [DuraklatmaEylemi] = []
        var islenen = Set<String>()
        func ekle(_ e: DuraklatmaEylemi) {
            guard !islenen.contains(e.id) else { return }
            islenen.insert(e.id)
            eylemler.append(e)
        }

        for b in kosan {
            if b.duraklatIstek == true, !b.duraklatildi { ekle(.duraklat(id: b.id, neden: .elle)) }
            if b.duraklatIstek == false, b.duraklatildi { ekle(.devam(id: b.id, neden: .elle)) }
        }
        let otomatikler = kosan.filter { $0.duraklatma?.neden == .sikisma && !islenen.contains($0.id) }
        if !a.etkin {
            for b in kosan where b.duraklatildi { ekle(.devam(id: b.id, neden: .kapatildi)) }
            return eylemler
        }
        if !a.otomatikDuraklat {
            for b in otomatikler { ekle(.devam(id: b.id, neden: .kapatildi)) }
            return eylemler
        }
        for b in otomatikler {
            if a.enUzunDuraklatma > 0, let d = b.duraklatma, t - d.baslangic >= Double(a.enUzunDuraklatma) {
                ekle(.devam(id: b.id, neden: .sureDoldu))
            }
        }

        let sikisiyor = g.sikisma.sikisiyor || g.basinc >= 4
        let sonOtoDevam = g.kosanlar.filter { $0.sonDevamNeden != DevamNedeni.elle.rawValue }.compactMap(\.sonDevam).max()
        if !sikisiyor {
            let bekleyen = otomatikler.filter { !islenen.contains($0.id) }
            if let ilk = bekleyen.min(by: { ($0.duraklatma?.baslangic ?? 0) < ($1.duraklatma?.baslangic ?? 0) }),
               t - (sonOtoDevam ?? 0) >= Double(a.devamAraligi) {
                ekle(.devam(id: ilk.id, neden: .sakinlesti))
            }
            return eylemler
        }

        // Aynı turda hem devam hem duraklatma olmaz (süresi dolan işin yerine hemen başkası durmasın).
        if eylemler.contains(where: { if case .devam = $0 { return true } else { return false } }) { return eylemler }
        let sure = g.basinc >= 4 ? Double(a.duraklatGecikme) : t - (g.sikisma.baslangic ?? t)
        guard sure >= Double(a.duraklatGecikme) else { return eylemler }
        let sonDuraklatma = g.kosanlar.compactMap { $0.duraklatma?.neden == .sikisma ? $0.duraklatma?.baslangic : nil }.max()
        if let s = sonDuraklatma, t - s < Double(a.duraklatGecikme) { return eylemler }
        if let d = sonOtoDevam, t - d < Double(a.tekrarBekleme) { return eylemler }
        // Duraklatılmamış (bu turda devam edecekler dahil, duraklatılacaklar hariç) işler.
        let aktif = g.kosanlar.filter { b in
            if case .duraklat? = eylemler.first(where: { $0.id == b.id }) { return false }
            if case .devam? = eylemler.first(where: { $0.id == b.id }) { return true }
            return !b.duraklatildi
        }
        guard aktif.count >= 2 else { return eylemler }
        let adaylar = aktif.filter { !islenen.contains($0.id) && aday($0, ayar: a, simdi: t) }
        if let genc = adaylar.max(by: { ($0.baslama ?? 0, $0.id) < ($1.baslama ?? 0, $1.id) }) {
            ekle(.duraklat(id: genc.id, neden: .sikisma))
        }
        return eylemler
    }
}
