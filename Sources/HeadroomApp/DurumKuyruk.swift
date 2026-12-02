import HeadroomCore
import SwiftUI

extension Bilet {
    /// Satır başlığının ilk yarısı: "swift build", "vue-tsc". Eski bilette komuttan çıkarılır.
    var gorunenAd: String {
        Durum.dolu(isAdi) ?? Siniflandirici.isAdi(komut: komut) ?? Metin.kisaAd(ozet, sinif: sinif)
    }

    /// Proje: bilette yoksa işin klasörünün son parçası.
    var gorunenProje: String {
        Durum.dolu(proje) ?? (Siniflandirici.isKlasoru(komut: komut, cwd: cwd) as NSString).lastPathComponent
    }

    /// Oturum başlığı kısaltılmadan; yoksa oturum adı.
    var gorunenOturum: String { Durum.dolu(oturumBasligi) ?? oturum }
}

extension Durum {
    /// Bellek baskısı: kapı da gösterge de buna bakar (`SikismaDurumu.baski`).
    var baski: BaskiSeviyesi { makine.sikisma.baski(basinc: makine.basinc) }

    var bellekDurumu: BellekDurumu {
        BellekDurumu.hesapla(kosanlar: gorunum.kosanlar, ayar: ayarlar, olcum: makine.kabulOlcumu)
    }

    /// Koşan kuyruk işlerinin canlı ayak izi (ölçülmediyse tahmini) ve geri kalan uygulamalar (MB).
    var islerMB: Int { gorunum.kosanlar.reduce(0) { $0 + (($1.canliMB ?? 0) > 0 ? $1.canliMB! : $1.tahmin(ayarlar)) } }
    var uygulamaMB: Int { max(0, Int(makine.kullanilan / 1_048_576) - islerMB) }

    /// Kuyruk boşken kalacak çalışma odası (onay ölçütü bununla bakar; `Kuyruk.kararAyrintili` ile aynı).
    var bosOdaMB: Int { makine.kabulOlcumu.odaMB + gorunum.kosanlar.reduce(0) { $0 + ($1.canliMB ?? 0) } }

    var bekleyenSayisi: Int { gorunum.bekleyenler.count + gorunum.rezerveler.count }

    /// Baskının bir alt kademeye inmesine kalan saniye; sayaç işlemiyorsa nil.
    var sakinKalan: Int? { makine.basinc >= 4 ? nil : makine.sikisma.kalan(ayarlar, simdi: simdi) }

    func sogumada(_ b: Bilet) -> Bool { b.sogumada(simdi) }

    /// Ekranın en üstündeki cümle.
    var durumCumlesi: DurumCumlesi {
        var g = DurumGirdisi()
        g.etkin = ayarlar.etkin
        g.kosan = gorunum.kosanlar.count
        g.bekleyen = bekleyenSayisi
        g.disarida = disIsler.count
        g.bosMB = bellekDurumu.bosMB
        let bellekte = gorunum.bekleyenler.filter { Durum.bellekTuru(ayrintilar[$0.id]?.tur) }
        g.bellekBekleyen = bellekte.count
        g.bellekIstekMB = bellekte.first?.tahmin(ayarlar)
        g.sikisiyor = makine.sikisma.sikisiyor
        g.zorlaniyor = baski == .zorlaniyor
        g.zorlanmaSinirMB = ayarlar.zorlanmaEnBuyukMB
        g.basincKritik = makine.basinc >= 4
        g.sakinKalan = sakinKalan
        g.islemciYuzde = makine.islemciKullanici
        g.islemciSinir = ayarlar.islemciEsigi
        let soguyan = (gorunum.bekleyenler + gorunum.rezerveler).filter(sogumada)
        g.sogumada = soguyan.count
        g.sogumaKalan = soguyan.compactMap(\.sogumaSonu).min().map { $0 - simdi }
        let onayda = (gorunum.bekleyenler + gorunum.rezerveler).filter { beklemeTuru($0) == .onay }
        g.onayBekleyen = onayda.count
        g.onayAd = onayda.first?.gorunenAd
        g.onayIstekMB = onayda.first?.tahmin(ayarlar)
        g.onayOdaMB = onayda.isEmpty ? nil : bosOdaMB
        g.duraklatilan = gorunum.kosanlar.filter(\.duraklatildi).count
        g.otomatikDuraklatilan = gorunum.kosanlar.filter { $0.duraklatma?.neden == .sikisma }.count
        return DurumCumlesi.hesapla(g)
    }

    // MARK: Bekleme nedeni

    nonisolated static func bellekTuru(_ t: BeklemeTuru?) -> Bool { t == .bellek || t == .buyukIs }

    func beklemeTuru(_ b: Bilet) -> BeklemeTuru? {
        if sogumada(b) { return .soguma }
        if let t = ayrintilar[b.id]?.tur { return t }
        // Yeri tutulan işin son nedeni onaysa (ön planda 75 ile döndü) onay bekliyor sayılır.
        // Kayıttaki etiket eski kuraldan kalmış olabilir (19 Kas 2026: eski sürümün yazdığı "onay" menüde sarı
        // "onay bekliyor" gösterdi); yalnız iş bugünkü kurala göre de Mac'e sığmıyorsa onay sayılır.
        if b.bekleTuru == BeklemeTuru.onay.rawValue, b.onay != true,
           ayarlar.cokBuyuk(istekMB: b.tahmin(ayarlar), odaMB: bosOdaMB, ramMB: makine.ramMB) { return .onay }
        return nil
    }

    /// İşler satırının ikinci satırı ve ayrıntıdaki durum için kısa, düz neden.
    func beklemeKisa(_ b: Bilet) -> String {
        if gorunum.rezerveler.contains(where: { $0.id == b.id }), !sogumada(b), beklemeTuru(b) != .onay {
            let kalan = Double(ayarlar.rezerve) - (simdi - b.sonGorulme)
            return "Oturum beklemeyi bıraktı, yeri \(Metin.kisaSure(kalan)) daha tutulur"
        }
        guard ayarlar.etkin else { return "Kuyruk kapalı, hemen başlar" }
        let a = ayrintilar[b.id]
        var g = BeklemeGirdisi()
        g.tur = beklemeTuru(b)
        g.istekMB = b.tahmin(ayarlar)
        g.bosMB = a?.bellek.bosMB ?? bellekDurumu.bosMB
        g.butceMB = a?.bellek.butceMB ?? bellekDurumu.butceMB
        g.odaMB = bosOdaMB
        g.sinif = b.sinif
        g.sinir = ayarlar.sinir(b.sinif)
        g.toplam = ayarlar.toplam
        g.sinifKosanProje = gorunum.kosanlar.first { $0.sinif == b.sinif }?.gorunenProje
        if let i = gorunum.bekleyenler.firstIndex(where: { $0.id == b.id }) {
            g.ondeki = gorunum.bekleyenler[..<i].max { $0.tahmin(ayarlar) < $1.tahmin(ayarlar) }?.gorunenAd
        }
        g.sogumaKalan = b.sogumaSonu.map { $0 - simdi }
        g.sogumaSayisi = ayarlar.sogumaSayisi
        g.islemciYuzde = makine.islemciKullanici
        g.sakinKalan = sakinKalan
        g.zorlanmaSinirMB = ayarlar.zorlanmaEnBuyukMB
        return BeklemeCumlesi.kisa(g)
    }

    /// Bellek ya da soğuma yüzünden bekleyen işin nedeni turuncu yazılır.
    func beklemeRenk(_ b: Bilet) -> Color {
        switch beklemeTuru(b) {
        case .bellek, .buyukIs, .soguma, .sikisma, .basinc, .onay, .zorlaniyor, .zorlanmaBuyuk: return Tema.turuncu
        default: return Tema.y2
        }
    }

    /// Duraklatılmış koşan işin ikinci satırı: "Duraklatıldı · bellek sıkıştı · 1 dk".
    func duraklatmaKisa(_ b: Bilet) -> String {
        guard let k = b.duraklatma else { return "" }
        if k.neden == .kuyrukDisi { return "Kuyruk dışı yakalandı, sırada · \(Metin.kisaSure(simdi - k.baslangic))" }
        return "Duraklatıldı · \(k.neden == .elle ? "elle" : "bellek sıkıştı") · \(Metin.kisaSure(simdi - k.baslangic))"
    }

    /// Menü panelindeki tek kelimelik neden.
    func menuNedeni(_ b: Bilet) -> String {
        switch beklemeTuru(b) {
        case .bellek, .buyukIs: return "bellek bekliyor"
        case .soguma: return b.sogumaSonu.map { "\(Metin.kisaSure($0 - simdi)) sonra" } ?? "bekletiliyor"
        case .sikisma, .basinc: return "bellek sıkıştı"
        case .zorlaniyor, .zorlanmaBuyuk: return "bellek zorlanıyor"
        case .islemci: return "işlemci dolu"
        case .ayniIs: return "aynı iş koşuyor"
        case .onay: return "onay bekliyor"
        default: return "sırada"
        }
    }

    // MARK: Süreler

    /// Aynı komutun son bitmiş koşusunun süresi (`Gecmis.oncekiSure` ile aynı kural, ekrandaki kayıtlar üstünde).
    func oncekiSure(_ b: Bilet) -> Double? {
        gecmis.first { $0.kayit.komut == b.ozet && ($0.kayit.sure ?? 0) > 1 }?.kayit.sure
    }

    /// Koşan işin tahmini kalan süresi: geçen seferin süresi − geçen süre; bilinmiyorsa nil.
    func kalanSure(_ k: Bilet) -> Double? {
        guard let onceki = oncekiSure(k), let bas = k.baslama else { return nil }
        return max(0, onceki - (simdi - bas))
    }

    /// Bellek bekleyen işe yer açacak ilk koşan iş ve o bitince kalacak yer.
    func yerAcma(_ b: Bilet) -> YerAcma? {
        guard Durum.bellekTuru(beklemeTuru(b)) else { return nil }
        return YerAcma.hesapla(kosanlar: gorunum.kosanlar, bellek: bellekDurumu, ayar: ayarlar, kalanSure: kalanSure)
    }

    /// Tahminin neye dayandığı, düz cümle.
    func tahminGerekce(_ b: Bilet) -> String {
        switch b.tahminKaynak.flatMap(TahminKaynak.init(rawValue:)) {
        case .gecmis:
            // "aynı komutun son 3 koşusunun tepesi 5,2 GB × 1,2"
            if let a = b.tahminAciklama,
               let r = a.range(of: #"son (\d+) koşusunun tepesi (.+) × "#, options: .regularExpression) {
                let parca = a[r].replacingOccurrences(of: "son ", with: "").replacingOccurrences(of: " × ", with: "")
                let bolum = parca.components(separatedBy: " koşusunun tepesi ")
                let pay = Int(((ayarlar.gecmisCarpani - 1) * 100).rounded())
                if bolum.count == 2 { return "Son \(bolum[0]) koşunun en yükseği \(bolum[1]), yüzde \(pay) pay eklendi" }
            }
            return "Aynı komutun önceki koşularından"
        case .yigin: return "Komutta yazan Node bellek sınırı (--max-old-space-size)"
        case .bildirim: return "Komutta yazan HEADROOM_BELLEK değeri"
        case .sinif, .none: return "İlk kez koşuyor, \(Metin.sinif(b.sinif).lowercased()) için ayrılan bellek"
        }
    }
}
