import Foundation

/// Yardımcının yazdıktan sonra SMC'den geri okuduğu üç değer.
public struct FanGozlemi: Equatable, Sendable {
    /// İlk yazmadan bu yana geçen saniye.
    public var gecen: Double
    /// `F0Md`: 0 otomatik, 1 elle.
    public var kip: Double?
    /// `F0Tg`: hedef devir.
    public var hedef: Double?
    /// `F0Ac`: şu anki devir.
    public var hiz: Double?

    public init(gecen: Double, kip: Double?, hedef: Double?, hiz: Double?) {
        self.gecen = gecen
        self.kip = kip
        self.hedef = hedef
        self.hiz = hiz
    }
}

/// Elle kipin tutup tutmadığına karar verir. Saf; `headroom-fan` bunu her geri okumada sorar.
///
/// Apple Silicon'da SMC yazmayı hemen değil, kendi döngüsünde uygular: yazdıktan hemen sonra `F0Md` ya da `F0Tg` eski
/// değeri gösterebilir. Bu yüzden tek okumayla karar verilmez; `sure` saniye boyunca bakılır, saniyede bir yeniden
/// yazılır (bazı modellerde önce açılan `Ftst` kipin devreye girmesini birkaç saniye geciktirir).
public enum FanDogrulama {
    public enum Karar: Equatable, Sendable {
        /// Kip elle ve hedef (ya da hız) istenene geldi.
        case tuttu
        /// Biraz daha beklenir.
        case bekle
        /// Değerler yeniden yazılır, sonra beklenir.
        case yenidenYaz
        /// Süre doldu; gerçekten geçmedi.
        case gecmedi(String)
    }

    /// En uzun bekleme (sn).
    public static let sure = 8.0
    /// Hedef geri okumasının sapma payı (devir).
    public static let hedefPayi = 50.0

    /// Hızın hedefe "geldi" sayılacağı pay: aralığın %4'ü, en az 150 devir.
    public static func hizPayi(enAz: Double, enCok: Double) -> Double { max(150, (enCok - enAz) * 0.04) }

    /// - Parameters:
    ///   - ilkHiz: yazmadan önceki devir; süre dolunca fanın hedefe doğru gidip gitmediğine bakmak için.
    ///   - yazilan: şimdiye kadar kaç kez yazıldı (ilk yazma dahil, en az 1).
    public static func karar(_ g: FanGozlemi, istenen: Double, ilkHiz: Double, enAz: Double, enCok: Double,
                             yazilan: Int) -> Karar {
        let elle = (g.kip ?? 0) >= 1
        let pay = hizPayi(enAz: enAz, enCok: enCok)
        let hedefTamam = g.hedef.map { abs($0 - istenen) < hedefPayi } ?? false
        let hizTamam = g.hiz.map { abs($0 - istenen) <= pay } ?? false
        if elle && (hedefTamam || hizTamam) { return .tuttu }
        if g.gecen >= sure {
            guard elle else { return .gecmedi("fan elle kipine geçmedi") }
            // Kip elle ama hedef geri okunamadı: fan hedefe doğru belirgin yol aldıysa (aradaki farkın yarısı) tuttu sayılır.
            if let hiz = g.hiz, abs(ilkHiz - istenen) > pay, abs(hiz - istenen) <= abs(ilkHiz - istenen) * 0.5 {
                return .tuttu
            }
            let simdi = g.hiz.map { ", şu an \(Bicim.binlik($0))" } ?? ""
            return .gecmedi("fan \(Bicim.binlik(istenen)) devir/dk hedefine gelmedi\(simdi)")
        }
        // Saniyede bir yeniden yazılır: ilk yazma 0. sn'de, sonrakiler 1, 2, 3… sn'de.
        if g.gecen >= Double(max(1, yazilan)) { return .yenidenYaz }
        return .bekle
    }
}

/// Seçili kipi koruma: kullanıcı elle bir kip seçtiyse ve fan kendiliğinden otomatiğe dönerse kip yeniden uygulanır.
/// Hız sınırlı: iki deneme arası en az `aralik` sn; fan art arda `enCokDeneme` kez tutmazsa durur ve bunu gösterir.
/// Fan bir denemeden sonra `saglamSure` sn elle kalırsa sayaç sıfırlanır. Saf (zaman dışarıdan gelir).
public struct FanKoruma: Equatable, Sendable {
    public enum Karar: Equatable, Sendable {
        case yok
        case uygula
        /// Bu turda durdu: kullanıcıya gösterilir, kullanıcı yeniden seçene kadar dokunulmaz.
        case durdur
    }

    public static let aralik = 30.0
    public static let enCokDeneme = 3
    public static let saglamSure = 120.0

    /// Son uygulama (kullanıcının seçimi ya da korumanın denemesi).
    public var sonDeneme: Double?
    /// Art arda kaç kez yeniden uygulandı.
    public var ardisik = 0
    public var durdu = false

    public init() {}

    /// Kullanıcı kipi seçti ya da yeniden denedi: sayaç sıfırlanır, koruma yeniden başlar.
    public mutating func kullaniciUyguladi(simdi: Double) {
        self = FanKoruma()
        sonDeneme = simdi
    }

    /// Her ölçümde çağrılır. `uyguluyor`: yardımcı şu an koşuyor (sonucu beklenir).
    public mutating func adim(kip: FanKipi, elle: Bool, uyguluyor: Bool, simdi: Double) -> Karar {
        guard kip != .oto, !durdu, !uyguluyor else { return .yok }
        if elle {
            if ardisik > 0, let s = sonDeneme, simdi - s >= FanKoruma.saglamSure { ardisik = 0 }
            return .yok
        }
        if let s = sonDeneme, simdi - s < FanKoruma.aralik { return .yok }
        if ardisik >= FanKoruma.enCokDeneme {
            durdu = true
            return .durdur
        }
        ardisik += 1
        sonDeneme = simdi
        return .uygula
    }
}
