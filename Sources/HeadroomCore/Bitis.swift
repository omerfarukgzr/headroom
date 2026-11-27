import Darwin
import Foundation

/// İşin nasıl bittiği. Günlükte `bitis`, imza geçmişinde `bellek` alanı olarak durur.
public enum BitisTuru: String, Codable, Sendable {
    /// Çıkış kodu 0.
    case basarili
    /// Sıfırdan farklı çıkış kodu, sinyal değil.
    case hata
    /// Sinyalle bitti (ya da 128 + sinyal), ama bellek belirtisi yok: kullanıcı durdurdu, zaman aşımı vb.
    case sinyal
    /// Sinyalle bitti ve o sırada bellek sıkışması vardı ya da tepe ayak izi bütçeyi/tahmini aştı.
    case bellek
    /// Çıkış kodu gelmedi.
    case bilinmiyor
    /// Faz 3: çıkış kodu 0 ama iş bellek sıkışması sürerken bitti ve tepe ayak izi başlarkenki bütçeyi aştı. Kod
    /// boru hattının son komutuna ait olabilir (`vue-tsc … | grep`): asıl araç öldürülmüş olabilir. Başarı sayılmaz;
    /// imza geçmişine bellek kaynaklı yazılır (soğumaya girer).
    case supheli
    /// 18 Kas 2026: işin ağaç ayak izi Mac'in fiziksel kapasitesini (`Ayarlar.kapasiteMB`) aştı, gözcü işi durdurdu.
    /// Çıkış kodundan bağımsızdır. Tepesi tahmine girmez, soğumaya girmez (`Kacak`).
    case kacak
}

/// Bitiş kararının girdisi. Saf veri: testler elle kurar.
public struct BitisOlgusu: Equatable, Sendable {
    public var cikis: Int32?
    /// Kabuğun kendisi sinyalle öldüyse numarası. Yoksa 128 < cikis < 160 sinyal sayılır (kabuğun çocuğu öldü).
    public var sinyal: Int32?
    public var tepeMB: Int?
    public var tahminMB: Int
    public var butceMB: Int?
    /// Bitişte ya da son `Bitis.sikismaPayi` sn içinde bellek sıkışması (ya da kritik basınç) vardı.
    public var sikisma: Bool
    /// Gözcü işi kaçak diye durdurduysa kaydı.
    public var kacak: KacakKaydi?
    /// Aynı işin önceki koşularının tepe ayak izleri (kaçaklar hariç). Şüpheli ayrımında "her zamanki kadar" ölçüsü.
    public var oncekiTepeler: [Int]

    public init(cikis: Int32?, sinyal: Int32? = nil, tepeMB: Int?, tahminMB: Int, butceMB: Int?, sikisma: Bool,
                kacak: KacakKaydi? = nil, oncekiTepeler: [Int] = []) {
        self.oncekiTepeler = oncekiTepeler
        self.cikis = cikis
        self.sinyal = sinyal
        self.tepeMB = tepeMB
        self.tahminMB = tahminMB
        self.butceMB = butceMB
        self.sikisma = sikisma
        self.kacak = kacak
    }
}

public struct BitisKarari: Equatable, Sendable {
    public var tur: BitisTuru
    public var sinyal: Int32?
    /// Bellek kaynaklıysa olgu: "iş koşarken makinede bellek sıkışması vardı".
    public var gerekce: String?
    /// Sıkışma ya da bütçe aşımı: daha büyük heap ile de sığmaz denebilir.
    public var sigmaz = false
}

public enum Bitis {
    /// İşi dışarıdan sonlandıran sinyaller: SIGHUP, SIGINT, SIGABRT (V8 heap sınırı), SIGKILL (jetsam, kullanıcı), SIGTERM.
    static let sonlandiran: Set<Int32> = [SIGHUP, SIGINT, SIGABRT, SIGKILL, SIGTERM]
    /// İnsanın ya da terminalin gönderdiği sinyaller: tek başına tahmin aşımı bunları bellek kaynaklı saymaz.
    static let insanSinyali: Set<Int32> = [SIGHUP, SIGINT]
    /// Bitişten bu kadar saniye önce görülen sıkışma "o sırada" sayılır.
    public static let sikismaPayi = 60.0

    /// Sinyal numarası: kabuk sinyalle öldüyse o, değilse 128 + n biçimindeki çıkış kodundan.
    public static func sinyal(cikis: Int32?, sinyal: Int32?) -> Int32? {
        if let sinyal { return sinyal }
        guard let c = cikis, c > 128, c < 160 else { return nil }
        return c - 128
    }

    /// Ölçüt:
    /// - Sinyalle bitmeyen iş bellek kaynaklı sayılmaz (çıkış kodu 0 → başarılı, değilse hata).
    /// - Sinyalle biten iş bellek kaynaklıdır: o sırada sıkışma vardıysa, ya da tepe ayak izi başlarkenki bütçeyi
    ///   aştıysa, ya da (SIGKILL/SIGTERM/SIGABRT'de) tepe ayak izi tahmini aştıysa. SIGINT ve SIGHUP insandan gelir;
    ///   onlarda yalnız sıkışma ve bütçe aşımı sayılır.
    /// - Gözcü işi kaçak diye durdurduysa çıkış kodu ne olursa olsun `kacak`.
    public static func siniflandir(_ o: BitisOlgusu) -> BitisKarari {
        if let k = o.kacak {
            return BitisKarari(tur: .kacak, sinyal: sinyal(cikis: o.cikis, sinyal: o.sinyal),
                               gerekce: "işin ağaç ayak izi \(Bicim.mb(k.canliMB)) bu Mac'in fiziksel sınırını "
                                   + "(\(Bicim.mb(k.sinirMB))) aştı, headroom işi durdurdu", sigmaz: true)
        }
        guard o.cikis != nil || o.sinyal != nil else { return BitisKarari(tur: .bilinmiyor) }
        let sig = sinyal(cikis: o.cikis, sinyal: o.sinyal)
        guard let sig, sonlandiran.contains(sig) else {
            if sig != nil { return BitisKarari(tur: .sinyal, sinyal: sig) }
            // 20 Kas 2026: büyük iş (typecheck ~12 GB) tek başına koşup sıkışmayı kendisi üretiyor; her koşu şüpheli
            // yazılıyor ve soğumaya giriyordu. Tepe önceki koşularla aynı aralıktaysa iş her zamanki işini bitirmiştir.
            if o.cikis == 0, o.sikisma, let t = o.tepeMB, let b = o.butceMB, b > 0, t > b, !olagan(tepeMB: t, onceki: o.oncekiTepeler) {
                return BitisKarari(tur: .supheli, gerekce: "iş bellek sıkışması sürerken bitti, tepe ayak izi \(Bicim.mb(t)) "
                    + "başlarkenki bütçeyi (\(Bicim.mb(b))) aştı", sigmaz: true)
            }
            return BitisKarari(tur: o.cikis == 0 ? .basarili : .hata)
        }
        var gerekce: [String] = []
        var sigmaz = false
        if o.sikisma {
            gerekce.append("iş koşarken makinede bellek sıkışması vardı")
            sigmaz = true
        }
        if let t = o.tepeMB, let b = o.butceMB, b > 0, t > b {
            gerekce.append("tepe ayak izi \(Bicim.mb(t)) başlarkenki bütçeyi (\(Bicim.mb(b))) aştı")
            sigmaz = true
        } else if !insanSinyali.contains(sig), let t = o.tepeMB, t > o.tahminMB {
            gerekce.append("tepe ayak izi \(Bicim.mb(t)) tahmini (\(Bicim.mb(o.tahminMB))) aştı")
        }
        guard !gerekce.isEmpty else { return BitisKarari(tur: .sinyal, sinyal: sig) }
        return BitisKarari(tur: .bellek, sinyal: sig, gerekce: gerekce.joined(separator: ", "), sigmaz: sigmaz)
    }

    /// Saf: tepe aynı işin önceki koşularının olağan aralığında mı? En az 2 önceki koşu gerekir; tepe ortancanın
    /// %85'inden az değil (yarıda kesilen iş genelde tepesine ulaşmaz) ve en büyüğünün 1,3 katından fazla değil.
    public static func olagan(tepeMB t: Int, onceki: [Int]) -> Bool {
        let o = onceki.filter { $0 > 0 }.sorted()
        guard o.count >= 2 else { return false }
        let ortanca = o[o.count / 2]
        return Double(t) >= Double(ortanca) * 0.85 && Double(t) <= Double(o.last!) * 1.3
    }

    public static func sinyalAdi(_ s: Int32) -> String {
        switch s {
        case SIGHUP: return "SIGHUP"
        case SIGINT: return "SIGINT"
        case SIGABRT: return "SIGABRT"
        case SIGKILL: return "SIGKILL"
        case SIGTERM: return "SIGTERM"
        default: return "sinyal \(s)"
        }
    }
}

// MARK: - Soğuma

public struct Soguma: Equatable, Sendable {
    /// Soğumanın bittiği an.
    public var son: Double
    /// Soğumayı başlatan bellek kaynaklı bitişler (en eskisi önde).
    public var bitisler: [BellekKaydi]
}

extension Bitis {
    /// Aynı anahtarın son `sogumaSayisi` bitişinin hepsi bellek kaynaklıysa ve `sogumaPenceresi` sn içinde olduysa
    /// soğuma son bitişten `sogumaSuresi` sn sonra biter. Arada başka türlü bir bitiş varsa sayaç sıfırlanır; nasıl
    /// bittiği bilinmeyen kayıtlar (eski kayıtlar, çıkış kodu gelmeyenler) sayılmaz. Saf fonksiyon.
    public static func soguma(_ kayitlar: [BellekKaydi], ayar: Ayarlar, simdi: Double) -> Soguma? {
        let n = max(1, ayar.sogumaSayisi)
        guard ayar.sogumaSuresi > 0 else { return nil }
        // Kaçak kaydı (`bellek` nil) sayılmaz: iş makineyi değil kendi kendini aştı.
        let son = Array(kayitlar.filter { $0.bellek != nil && $0.kacak != true }.sorted { $0.zaman < $1.zaman }.suffix(n))
        guard son.count == n, son.allSatisfy({ $0.bellek == true }),
              let ilk = son.first, let sonuncu = son.last,
              sonuncu.zaman - ilk.zaman <= Double(ayar.sogumaPenceresi) else { return nil }
        let bitis = sonuncu.zaman + Double(ayar.sogumaSuresi)
        return bitis > simdi ? Soguma(son: bitis, bitisler: son) : nil
    }
}

// MARK: - Ajana mesaj

public struct BellekMesajiGirdisi: Sendable {
    public var fis: String
    public var sure: Double
    public var karar: BitisKarari
    public var cikis: Int32?
    public var tepeMB: Int?
    public var butceMB: Int
    public var bosMB: Int
    public var odaMB: Int
    /// Aynı komutun sonraki denemesine ayrılacak bellek.
    public var sonrakiTahminMB: Int
    public var soguma: Soguma?
    /// Bu koşunun başlarkenki tahmini: tepe bunun çok üstündeyse "hata kodda değil" denmez (`Bitis.kendisiSisti`).
    public var tahminMB: Int?
    /// İşin başlama anı (kaçak mesajında "ne kadar sürede şişti").
    public var baslama: Double?
    /// Tahminin kaynağı (`TahminKaynak`); `sinif` ise tahmin ölçüm değildir.
    public var tahminKaynak: String?
    /// Bu Mac'in RAM'i (MB): tek başına RAM'i aşan iş kendisi şişmiştir.
    public var ramMB: Int?

    public init(fis: String, sure: Double, karar: BitisKarari, cikis: Int32?, tepeMB: Int?, butceMB: Int, bosMB: Int,
                odaMB: Int, sonrakiTahminMB: Int, soguma: Soguma?, tahminMB: Int? = nil, baslama: Double? = nil,
                tahminKaynak: String? = nil, ramMB: Int? = nil) {
        self.tahminKaynak = tahminKaynak
        self.ramMB = ramMB
        self.tahminMB = tahminMB
        self.baslama = baslama
        self.fis = fis
        self.sure = sure
        self.karar = karar
        self.cikis = cikis
        self.tepeMB = tepeMB
        self.butceMB = butceMB
        self.bosMB = bosMB
        self.odaMB = odaMB
        self.sonrakiTahminMB = sonrakiTahminMB
        self.soguma = soguma
    }
}

extension Bitis {
    /// Bellek yüzünden biten işten sonra stderr'e yazılan olgu cümleleri. Emir kipi yok. Saf fonksiyon.
    public static func bellekMesaji(_ g: BellekMesajiGirdisi, ayar: Ayarlar, simdi: Double) -> String {
        var nasil: [String] = []
        if let s = g.karar.sinyal { nasil.append(sinyalAdi(s)) }
        if let c = g.cikis { nasil.append("çıkış kodu \(c)") }
        // "Hata kodda değil" yalnız işin tepesi makulken söylenir; tahmini çok aşan iş kendisi şişmiştir (18 Kas 2026:
        // 2 GB tahminli test 46 GB'a çıktı, ajan "hata kodda değil"e güvenip bekledi).
        let sisti = kendisiSisti(g)
        var satirlar = [
            "headroom: \(g.fis) bellek yüzünden sonlandı (\(nasil.joined(separator: ", ")), \(Bicim.sure(g.sure)) sonra). "
                + (sisti ? "Olan: \(g.karar.gerekce ?? "makinede bellek yetmedi"). " + sismeCumlesi(tahminMB: g.tahminMB, tepeMB: g.tepeMB)
                         : "Hata kodda değil: \(g.karar.gerekce ?? "makinede bellek yetmedi")."),
            "Tepe ayak izi \(g.tepeMB.map(Bicim.mb) ?? "ölçülemedi"); kuyruk işlerinin bütçesi \(Bicim.mb(g.butceMB)), "
                + "şu an \(Bicim.mb(g.bosMB)) yer var (çalışma odası \(Bicim.mb(g.odaMB))).",
            g.karar.sigmaz
                ? "Daha büyük heap (--max-old-space-size) ayak izini küçültmez, büyütür; aynı komut daha büyük heap ile de bu belleğe sığmaz."
                : "Daha büyük heap (--max-old-space-size) ayak izini küçültmez, büyütür.",
        ]
        if let s = g.soguma {
            satirlar.append("Aynı komut son \(Bicim.sure(Double(ayar.sogumaPenceresi))) içinde \(s.bitisler.count) kez "
                + "bellek yüzünden bitti; kuyruk sonraki denemeyi \(Bicim.sure(s.son - simdi)) soğuma bekletir, "
                + "sonra \(Bicim.mb(g.sonrakiTahminMB)) ayırıp bellek boşalınca başlatır. Kullanıcı `headroom baslat <bilet>` ile soğumayı kaldırabilir.")
        } else {
            satirlar.append("Kuyruk aynı komutun sonraki denemesine \(Bicim.mb(g.sonrakiTahminMB)) ayırır ve bellek boşalınca başlatır; "
                + "aynı iş koşarken gelen ikinci kopya başlamaz, bekler.")
        }
        return satirlar.joined(separator: "\n")
    }
}
