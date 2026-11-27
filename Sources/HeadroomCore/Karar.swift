import Foundation

/// Kabul kararının makineden aldığı her şey. Saf veri: testler elle kurar.
public struct KabulOlcumu: Equatable, Sendable {
    /// Canlı çalışma odası (MB).
    public var odaMB: Int
    public var ramMB: Int
    /// İşlemcinin kullanıcı payı (user + nice), 0–100.
    public var islemciKullanici: Double
    public var sikisma: SikismaDurumu
    /// Çekirdeğin bellek basıncı: 1 normal, 2 uyarı, 4 kritik.
    public var basinc: Int
    /// Yalnız eski `karar(…kapi:)` çağrısı için: dışarıdan verilen makine kapısı (işlemci kapısının yerine geçer).
    public var disKapi: Kapi?

    public init(odaMB: Int, ramMB: Int, islemciKullanici: Double, sikisma: SikismaDurumu, basinc: Int, disKapi: Kapi? = nil) {
        self.odaMB = odaMB
        self.ramMB = ramMB
        self.islemciKullanici = islemciKullanici
        self.sikisma = sikisma
        self.basinc = basinc
        self.disKapi = disKapi
    }
}

/// Kuyruğun bellek defteri: bütçe, koşanların tuttuğu yer, kalan.
public struct BellekDurumu: Equatable, Sendable {
    public var tavanMB: Int
    public var odaMB: Int
    /// min(tavan, kuyruk boşken kalacak oda) = min(tavan, canlı oda + koşanların canlı ayak izi). Canlı oda koşanların
    /// kullandığını zaten düşmüştür; rezerv aşağıda bir daha düşüldüğü için ayak izleri geri eklenir. Böylece boş yer =
    /// canlı oda − koşanların tahminine kadar daha büyüyeceği kısım (20 Kas 2026; önceki hesap ayak izini iki kez düşüyordu).
    public var butceMB: Int
    /// Koşan işlerin rezervleri toplamı (her biri max(tahmin, canlı ayak izi)).
    public var rezervMB: Int
    public var bosMB: Int { max(0, butceMB - rezervMB) }

    public static func hesapla(kosanlar: [Bilet], ayar: Ayarlar, olcum: KabulOlcumu) -> BellekDurumu {
        let tavan = ayar.tavanMB(ramMB: olcum.ramMB)
        return BellekDurumu(tavanMB: tavan, odaMB: olcum.odaMB, butceMB: max(0, min(tavan, olcum.odaMB + kosanlar.reduce(0) { $0 + ($1.canliMB ?? 0) })),
                            rezervMB: kosanlar.reduce(0) { $0 + $1.rezervMB(ayar) })
    }
}

/// Bekleme nedeninin türü; ekran kısa etiketi bundan seçer.
public enum BeklemeTuru: String, Codable, Sendable {
    case toplamDolu, sinifDolu, buyukIsOnde, onundeki, aralik, basinc, sikisma, olculuyor, bellek, buyukIs, islemci
    /// Bellek zorlanıyor (hafif kademe): işler tek tek başlıyor, önünde koşan iş var.
    case zorlaniyor
    /// Bellek zorlanıyor: bu işin tahmini `zorlanmaEnBuyukMB`'den büyük; zorlanma geçince başlar.
    case zorlanmaBuyuk
    /// Aynı iş (`Bilet.isAnahtari`) zaten koşuyor.
    case ayniIs
    /// Aynı anahtar kısa sürede birkaç kez bellek yüzünden sonlandı; soğuma bekleniyor.
    case soguma
    /// Çok büyük iş (`Ayarlar.cokBuyuk`): kullanıcının onayını bekliyor, kendiliğinden başlamaz.
    case onay
}

public struct KararAyrinti: Equatable, Sendable {
    public var karar: Karar
    /// Bekliyorsa nedeninin türü.
    public var tur: BeklemeTuru?
    public var bellek: BellekDurumu
    /// Bu işin tahmini (MB).
    public var istekMB: Int
}

extension Kuyruk {
    /// `id` biletinin şimdi başlayıp başlayamayacağına karar verir. Saf fonksiyon, testleri var.
    /// - Toplam ve sınıf sınırı (tarayıcı 1, VM 1 havuzları) dolmuşsa bekler.
    /// - Bellek: koşanların rezervi + bu işin tahmini ≤ bütçe olmalı. Bütçeden büyük iş yalnız kuyruktan başka iş
    ///   koşmuyorken ve sıkışma yokken başlar.
    /// - Önünde başlayabilecek bir bilet varsa onu bekler; önündeki yalnız sınıfı dolu ya da belleğe sığmadığı için
    ///   bekliyorsa atlanır. Ama belleğe sığmayı `buyukIsOnceligi` sn'dir bekleyen iş arkasındakilerin önünü keser.
    /// - Bellek sıkışması (ağır kademe) ya da kritik basınç varken hiçbir iş başlamaz; aç kalma koruması da susar.
    /// - Bellek zorlanıyorsa (hafif kademe) kuyruktan aynı anda en çok bir iş koşar ve yalnız tahmini
    ///   `zorlanmaEnBuyukMB`'yi geçmeyen iş başlar. Büyük iş arkasındakilerin önünü kesmez.
    /// - İşlemcinin kullanıcı payı sınırdaysa bekler; kuyruktan hiçbir iş koşmuyorken `acKalma` dolduysa yine başlar.
    /// - Aynı iş (`isAnahtari`) koşarken başlamaz; koşan bitince normal kurallarla başlar. Oturum fark etmez.
    /// - Soğumadaki iş (`sogumaSonu`, kullanıcı kaldırmadıysa) başlamaz.
    /// - Çok büyük iş (`Ayarlar.cokBuyuk`, kuyruk boşken kalacak odaya göre) kullanıcı onaylamadıkça başlamaz;
    ///   onaylanınca bütçeden büyük iş kuralıyla (tek başına, sıkışma yokken) başlar. Bu üç nedenle bekleyen iş
    ///   arkasındakilerin önünü kesmez.
    public static func kararAyrintili(id: String, kosanlar: [Bilet], bekleyenler: [Bilet], ayarlar a: Ayarlar,
                                      olcum: KabulOlcumu, simdi: Double, sonBaslatma: Double) -> KararAyrinti {
        let bd = BellekDurumu.hesapla(kosanlar: kosanlar, ayar: a, olcum: olcum)
        guard let idx = bekleyenler.firstIndex(where: { $0.id == id }) else {
            return KararAyrinti(karar: .basla(acKalma: false), tur: nil, bellek: bd, istekMB: 0)
        }
        var kosanIsler: [String: Bilet] = [:]
        for k in kosanlar where kosanIsler[k.isAnahtari] == nil { kosanIsler[k.isAnahtari] = k }
        /// Aynı iş koşuyor ya da soğumada: kendi nedeniyle bekler, öndeki iş sayılmaz.
        // Kuyruk boşken kalacak çalışma oda: canlı oda + koşanların ayak izi.
        let bosOda = olcum.odaMB + kosanlar.reduce(0) { $0 + ($1.canliMB ?? 0) }
        func onayBekler(_ b: Bilet) -> Bool { b.onay != true && a.cokBuyuk(istekMB: b.tahmin(a), odaMB: bosOda, ramMB: olcum.ramMB) }
        let zorlaniyor = olcum.sikisma.baski(basinc: olcum.basinc) == .zorlaniyor
        func zorlanmadaBuyuk(_ b: Bilet) -> Bool { zorlaniyor && b.tahmin(a) > a.zorlanmaEnBuyukMB }
        /// Aynı iş koşuyor, soğumada, onay bekliyor ya da zorlanmada büyük: kendi nedeniyle bekler, öndeki iş sayılmaz.
        func engelli(_ b: Bilet) -> Bool {
            kosanIsler[b.isAnahtari] != nil || b.sogumada(simdi) || onayBekler(b) || zorlanmadaBuyuk(b)
        }
        let ben = bekleyenler[idx]
        let yer = idx + 1
        let istek = ben.tahmin(a)
        func bekle(_ tur: BeklemeTuru, _ neden: String) -> KararAyrinti {
            KararAyrinti(karar: .bekle(neden: neden, yer: yer), tur: tur, bellek: bd, istekMB: istek)
        }
        func basla(_ acKalma: Bool) -> KararAyrinti {
            KararAyrinti(karar: .basla(acKalma: acKalma), tur: nil, bellek: bd, istekMB: istek)
        }

        var say: [String: Int] = [:]
        for k in kosanlar { say[k.sinif, default: 0] += 1 }
        let toplam = kosanlar.count
        func yerVar(_ b: Bilet) -> Bool { toplam < a.toplam && say[b.sinif, default: 0] < a.sinir(b.sinif) }
        func sigar(_ b: Bilet) -> Bool {
            let t = b.tahmin(a)
            return t <= bd.bosMB || (t > bd.butceMB && toplam == 0)
        }
        let islemciDolu = olcum.disKapi.map { !$0.acik } ?? (olcum.islemciKullanici >= Double(a.islemciEsigi))
        let islemciNeden = olcum.disKapi?.neden
            ?? "işlemcinin kullanıcı payı %\(Int(olcum.islemciKullanici.rounded())) (sınır %\(a.islemciEsigi))"
        // Makinenin kendisi kapalıysa nedeni (bellek bütçesi hariç).
        var makineNeden: String? {
            if olcum.basinc >= 4 { return "çekirdeğin bellek basıncı kritik seviyede" }
            if olcum.sikisma.sikisiyor { return olcum.sikisma.aciklama(a, simdi: simdi) }
            if islemciDolu { return islemciNeden }
            return nil
        }

        if let k = kosanIsler[ben.isAnahtari] {
            let kim = !ben.oturumKimlik.isEmpty && k.oturumKimlik == ben.oturumKimlik ? "bu oturumdan" : "\(k.oturum) oturumundan"
            return bekle(.ayniIs, "aynı iş zaten koşuyor: \(k.fis), \(Bicim.suredir(simdi - (k.baslama ?? simdi))) (\(kim)); "
                + "o bitince bu iş normal kurallarla başlar")
        }
        if ben.sogumada(simdi), let son = ben.sogumaSonu {
            return bekle(.soguma, "aynı komut son \(Bicim.sure(Double(a.sogumaPenceresi))) içinde \(a.sogumaSayisi) kez bellek "
                + "yüzünden sonlandı; soğuma \(Bicim.sure(son - simdi)) sonra bitiyor, kullanıcı `headroom baslat \(ben.fis)` ile kaldırabilir")
        }
        if onayBekler(ben) {
            let gerekce = ben.tahminAciklama.map { " (\($0))" } ?? ""
            return bekle(.onay, "\(Bicim.mb(istek)) istiyor\(gerekce); kuyruk boşken bu Mac'te \(Bicim.mb(bosOda)) çalışma odası "
                + "var, iş bu makineye sığmıyor; böyle iş kendiliğinden başlamaz, kullanıcı Headroom'dan \"Başlat\" derse "
                + "ya da `headroom baslat \(ben.fis)` koşarsa kuyrukta başka iş koşmuyorken tek başına başlar")
        }
        if toplam >= a.toplam {
            return bekle(.toplamDolu, "aynı anda en çok \(a.toplam) iş koşuyor, hepsi dolu")
        }
        if !yerVar(ben) {
            return bekle(.sinifDolu, "\(Sinif.ad(ben.sinif)) sınırı dolu (\(a.sinir(ben.sinif)))")
        }
        if zorlaniyor {
            let hiz = olcum.sikisma.hizlar.map {
                " (swapin \(Bicim.binlik($0.swapin))/sn, decompress \(Bicim.binlik($0.decomp))/sn)"
            } ?? ""
            if toplam >= 1 {
                return bekle(.zorlaniyor, "bellek zorlanıyor\(hiz), işler tek tek başlıyor; önünde \(toplam) iş koşuyor, "
                    + "o bitince bu iş başlar")
            }
            if zorlanmadaBuyuk(ben) {
                let gerekce = ben.tahminAciklama.map { " (\($0))" } ?? ""
                return bekle(.zorlanmaBuyuk, "bellek zorlanıyor\(hiz), yalnız en çok \(Bicim.mb(a.zorlanmaEnBuyukMB)) isteyen "
                    + "işler başlıyor; bu iş \(Bicim.mb(istek)) istiyor\(gerekce), zorlanma geçince başlar")
            }
        }
        if let buyuk = bekleyenler[..<idx].first(where: {
            !engelli($0) && yerVar($0) && !sigar($0) && simdi - $0.olusturma >= Double(a.buyukIsOnceligi)
        }) {
            return bekle(.buyukIsOnde, "önündeki \(buyuk.fis) \(Bicim.mb(buyuk.tahmin(a))) istiyor ve \(Bicim.sure(simdi - buyuk.olusturma)) bekliyor; "
                + "ona yer açılsın diye arkasındaki işler başlamıyor")
        }
        if bekleyenler[..<idx].contains(where: { !engelli($0) && yerVar($0) && sigar($0) }) {
            // Öndeki iş de makine yüzünden bekliyorsa asıl neden odur.
            return bekle(.onundeki, makineNeden.map { "makine dolu: \($0)" } ?? "önündeki iş başlıyor")
        }
        if simdi - sonBaslatma < Double(a.aralik) {
            return bekle(.aralik, "az önce başka bir iş başladı")
        }
        if olcum.basinc >= 4 {
            return bekle(.basinc, "çekirdeğin bellek basıncı kritik seviyede")
        }
        if olcum.sikisma.sikisiyor {
            return bekle(.sikisma, olcum.sikisma.aciklama(a, simdi: simdi))
        }
        if !olcum.sikisma.olculdu {
            return bekle(.olculuyor, "bellek hızları ölçülüyor")
        }
        if !sigar(ben) {
            let gerekce = ben.tahminAciklama.map { " (\($0))" } ?? ""
            if istek > bd.butceMB {
                return bekle(.buyukIs, "\(Bicim.mb(istek)) istiyor\(gerekce), bütçe \(Bicim.mb(bd.butceMB)) "
                    + "(çalışma odası \(Bicim.mb(bd.odaMB)), tavan \(Bicim.mb(bd.tavanMB))); bütçeden büyük iş "
                    + "kuyrukta başka iş koşmuyorken tek başına başlar, şu an \(toplam) iş koşuyor")
            }
            return bekle(.bellek, "\(Bicim.mb(istek)) istiyor\(gerekce), \(Bicim.mb(bd.bosMB)) yer var "
                + "(bütçe \(Bicim.mb(bd.butceMB)), koşan \(toplam) iş \(Bicim.mb(bd.rezervMB)) tutuyor)")
        }
        if islemciDolu {
            if toplam == 0, simdi - ben.olusturma >= Double(a.acKalma) { return basla(true) }
            return bekle(.islemci, "makine dolu: \(islemciNeden)")
        }
        return basla(false)
    }

    public static func karar(id: String, kosanlar: [Bilet], bekleyenler: [Bilet], ayarlar: Ayarlar, olcum: KabulOlcumu,
                             simdi: Double, sonBaslatma: Double) -> Karar {
        kararAyrintili(id: id, kosanlar: kosanlar, bekleyenler: bekleyenler, ayarlar: ayarlar, olcum: olcum,
                       simdi: simdi, sonBaslatma: sonBaslatma).karar
    }

    /// Eski çağrı biçimi (bellek bütçesi bilinmez, yalnız makine kapısı). Uygulama yeni biçime geçene kadar durur.
    public static func karar(id: String, kosanlar: [Bilet], bekleyenler: [Bilet], ayarlar: Ayarlar, kapi: Kapi,
                             simdi: Double, sonBaslatma: Double) -> Karar {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari()
        let olcum = KabulOlcumu(odaMB: 1 << 40, ramMB: 1 << 41, islemciKullanici: 0, sikisma: s, basinc: 1, disKapi: kapi)
        return karar(id: id, kosanlar: kosanlar, bekleyenler: bekleyenler, ayarlar: ayarlar, olcum: olcum,
                     simdi: simdi, sonBaslatma: sonBaslatma)
    }
}
