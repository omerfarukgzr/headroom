import Darwin
import Foundation
import HeadroomCore

/// `durum --json` şemasının sürümü. Alan eklemek sürümü değiştirmez; alan adı ya da anlamı değişirse artar.
/// 1: sürüm alanı olmayan ilk biçim. 2: `surum`, `nedenTuru` (rezervelerde de), `sogumaSonu`, `anahtar`, işin kimliği
/// (`oturumKimlik`, `oturumBasligi`, `oturumBaslikKaynagi`, `ajan`, `transcript`, `oturumPid`, `tty`, `isAdi`, `proje`);
/// `oturum` artık alt ajan türünü içermez.
/// 3: `kosanlar` duraklatılmış işleri de içerir (`duraklatildi`, `duraklatma`); `nedenTuru` yeni değer `onay`; yeni alanlar
/// `arkaPlan`, `onay`, `duraklatmaSayisi`, `duraklatmaSn`; üstte `duraklatilan`, `retKuraliSayisi`.
/// 4: iki kademeli kapı. `sikisma.kademe` (`sakin` | `zorlaniyor` | `sikisti`; kritik basınç da `sikisti`), `sikisma.anlik`,
/// `sikisma.kalan`, `sikisma.zorlanmaBaslangic`, `sikisma.zorlanmaSakinSiden`; `sikisma.sikisiyor` yalnız ağır kademedir
/// (eskisi gibi); `sikisma.esik` yeni eşikleri içerir; `sikisma.sakinSiden` ağırdan iniş sayacıdır; `nedenTuru` yeni
/// değerler `zorlaniyor`, `zorlanmaBuyuk`; `sikisma.hizlar.swapout` ağır kademede kullanılır.
/// 5: her biletta `kok` (çalışma kökü; `projeler --json` içindeki `kok` ile aynı fonksiyondan, `Projeler.isKoku`), `kuyrukDisi[]`
/// satırlarında `kok` (sürecin klasöründen, `Projeler.projeKoku`); kök bulunamazsa alan yazılmaz.
/// (5'e eklenen alanlar) üstte `kilit` {pid, komut, sure, aciklama}: kuyruk kilidi 2 sn'den uzun tutuluyorsa;
/// üstte `disYuk` {ad, cekirdek}; biletlerde `cekirdek`, `tepeCekirdek`, `islemciSn`, `beklemeOrani`, `dockerCekirdek`,
/// `birlikte`, `disYuk` (gözcü ölçtüyse); biletlerde `pay`, `payDurum` (`PayDurumu`), `payBos` (Faz 2, pay kararı verildiyse).
/// (Faz 3) üstte `kapasiteKurali` (`kapali` | `golge` | `acik`) ve kip kapalı değilse `cekirdekDefteri` {kapasite, dolu,
/// kuyruk, disYuk, rezerv, bos, olculenBos, yuk1, kasma?}; bekleyenlerde gölgedeyken `golge` {karar, neden?, tur?, deneme?};
/// biletlerde `cekirdekTahmini`, `sureTahmini`, `deneme`; `nedenTuru` yeni değerler `cekirdek`, `kasma`.
/// (Kuyruk dışı yakalama) üstte `yakalayici` (`açık` | `ayarda kapalı` | `koşmuyor`); biletlerde `yakalandi`;
/// `duraklatma.neden` yeni değer `kuyrukDisi`.
let DURUM_SEMA_SURUMU = 5

/// `headroom durum [--json]`: makine, bellek bütçesi, sıkışma, kuyruk ve kuyruk dışı ağır işler.
func durum(json: Bool) -> Int32 {
    let ayar = Ayarlar.oku()
    // Süreçler işlemci ölçümünün (0,25 sn) iki yanında örneklenir: kuyruk dışı en büyük yük bu farktan çıkar.
    let ilkSurecler = Surecler.hepsi()
    let ilkZaman = simdi()
    let makine = Olcer().oku(ayar: ayar)
    let sonSurecler = Surecler.hepsi()
    let sonZaman = simdi()
    let olcum = makine.kabulOlcumu
    let kapi = makine.kapi(ayar)
    let kuyruk = Kuyruk()
    let an = simdi()
    // Okumak için kilit beklenmez: kilit doluysa biletler kilitsiz okunur (temizlik atlanır).
    let g = kuyruk.okumaGorunumu(simdi: an, ayarlar: ayar)
    let kilitUyarisi = Kuyruk.kilitUyarisi(simdi: an)
    let bd = BellekDurumu.hesapla(kosanlar: g.kosanlar, ayar: ayar, olcum: olcum)
    let sonBaslatma = kuyruk.sonBaslatma()
    func ayrinti(_ b: Bilet) -> KararAyrinti {
        Kuyruk.kararAyrintili(id: b.id, kosanlar: g.kosanlar, bekleyenler: g.bekleyenler, ayarlar: ayar, olcum: olcum,
                              simdi: an, sonBaslatma: sonBaslatma)
    }
    // Kuyruk dışı işlerde 100 MB altı gösterilmez (testler `HEADROOM_DIS_ENAZ_MB` ile düşürür).
    let enAz = Ortam.deger("DIS_ENAZ_MB").flatMap(UInt64.init) ?? 100
    let disIsler = KuyrukDisi.bul(kosanlar: g.kosanlar, enAzBayt: enAz * 1_048_576, surecler: sonSurecler)
    let disYuk = KuyrukDisi.enBuyukYuk(onceki: ilkSurecler, simdiki: sonSurecler, gecen: sonZaman - ilkZaman,
                                       kosanlar: g.kosanlar, oturumlar: Oturumlar.oku())
    let s = makine.sikisma
    // Faz 3: yeni kural. Açıkken kararı o verir; gölgedeyken bekleyenin yanında "yeni kural olsaydı" yazar.
    let kip = ayar.kapasiteKurali
    let cekirdekOlcumu = kip == .kapali ? nil : CekirdekOlcumu(makine: makine, disEnBuyuk: disYuk)
    let defter = cekirdekOlcumu.map { CekirdekDefteri.hesapla(kosanlar: g.kosanlar, olcum: $0, simdi: an) }
    func yeniAyrinti(_ b: Bilet) -> KararAyrinti? {
        cekirdekOlcumu.map {
            Kuyruk.kararAyrintili(id: b.id, kosanlar: g.kosanlar, bekleyenler: g.bekleyenler, ayarlar: ayar, olcum: olcum,
                                  simdi: an, sonBaslatma: sonBaslatma, cekirdek: $0)
        }
    }
    func karar(_ b: Bilet) -> KararAyrinti { kip == .acik ? (yeniAyrinti(b) ?? ayrinti(b)) : ayrinti(b) }
    func golgeMetni(_ b: Bilet) -> String? {
        guard kip == .golge, let y = yeniAyrinti(b) else { return nil }
        switch y.karar {
        case .basla(let ac): return "yeni kural olsaydı: şimdi başlardı" + (y.deneme ? " (deneme yerinde)" : ac ? " (aç kalma koruması)" : "")
        case .bekle(let neden, _): return "yeni kural olsaydı: beklerdi (\(neden))"
        }
    }

    if json {
        var kokOnbellek: [String: String?] = [:]
        func sozluk(_ b: Bilet) -> [String: Any] {
            var d: [String: Any] = [
                "id": b.id, "fis": b.fis, "gise": b.gise ?? 0, "sinif": b.sinif, "oturum": b.oturum, "komut": b.ozet,
                "durum": b.durum.rawValue, "bekleme": Int(an - b.olusturma), "kosma": Int(an - (b.baslama ?? an)),
                "tahminMB": b.tahmin(ayar), "tahminKaynak": b.tahminKaynak ?? "sinif", "rezervMB": b.rezervMB(ayar),
            ]
            if let v = b.tahminAciklama { d["tahminAciklama"] = v }
            if let v = b.canliMB { d["canliMB"] = v }
            if let v = b.tepeMB { d["tepeMB"] = v }
            if let v = b.cekirdek { d["cekirdek"] = v }
            if let v = b.tepeCekirdek { d["tepeCekirdek"] = v }
            if let v = b.islemciSn { d["islemciSn"] = v }
            if let v = b.beklemeOrani { d["beklemeOrani"] = v }
            if let v = b.dockerCekirdek { d["dockerCekirdek"] = v }
            if let v = b.birlikte { d["birlikte"] = v }
            if let v = b.disYuk { d["disYuk"] = ["ad": v.ad, "cekirdek": v.cekirdek] }
            if let v = b.pay { d["pay"] = v }
            if let v = b.payDurum { d["payDurum"] = v }
            if let v = b.payBos { d["payBos"] = v }
            if let v = b.cekirdekTahmini { d["cekirdekTahmini"] = v }
            if let v = b.sureTahmini { d["sureTahmini"] = v }
            if b.deneme == true { d["deneme"] = KapasiteKurali.denemede(b, simdi: an) }
            if let v = b.gozcuPid { d["gozcuPid"] = Int(v) }
            if let v = b.bekleNeden, b.durum != .kosuyor { d["neden"] = v }
            if let v = b.bekleTuru, b.durum != .kosuyor { d["nedenTuru"] = v }
            if let v = b.sogumaSonu, v > an, b.sogumaAtla != true { d["sogumaSonu"] = Int(v) }
            if let v = b.anahtar { d["anahtar"] = v }
            if let v = b.arkaPlan { d["arkaPlan"] = v }
            if b.onay == true { d["onay"] = true }
            if let k = b.kacak { d["kacak"] = ["zaman": Int(k.zaman), "canliMB": k.canliMB, "sinirMB": k.sinirMB] }
            if b.durum == .kosuyor { d["duraklatildi"] = b.duraklatildi }
            if b.yakalandi == true { d["yakalandi"] = true }
            if let k = b.duraklatma {
                d["duraklatma"] = ["baslangic": Int(k.baslangic), "neden": k.neden.rawValue, "sure": Int(an - k.baslangic),
                                   "surecSayisi": k.surecler.count]
            }
            if let v = b.duraklatmaSayisi, v > 0 { d["duraklatmaSayisi"] = v; d["duraklatmaSn"] = Int(b.duraklatmaToplam ?? 0) }
            for (k, v) in Kuyruk.kimlikAlanlari(b) { d[k] = v }
            if let k = Projeler.isKoku(komut: b.komut, cwd: b.cwd, onbellek: &kokOnbellek) { d["kok"] = k }
            return d
        }
        let bekleyenler: [[String: Any]] = g.bekleyenler.map { b in
            var d = sozluk(b)
            let k = karar(b)
            if kip == .golge, let y = yeniAyrinti(b) {
                var gd: [String: Any] = [:]
                switch y.karar {
                case .basla:
                    gd["karar"] = "basla"
                    if y.deneme { gd["deneme"] = true }
                case .bekle(let neden, _):
                    gd["karar"] = "bekle"
                    gd["neden"] = neden
                    if let t = y.tur { gd["tur"] = t.rawValue }
                }
                d["golge"] = gd
            }
            if case .bekle(let neden, let yer) = k.karar {
                d["neden"] = neden
                d["yer"] = yer
            } else {
                d["neden"] = "başlıyor"
            }
            if let t = k.tur { d["nedenTuru"] = t.rawValue }
            return d
        }
        var sikisma: [String: Any] = ["sikisiyor": s.sikisiyor, "olculdu": s.olculdu, "aciklama": s.aciklama(ayar, simdi: an),
                                      "kademe": s.baski(basinc: makine.basinc).rawValue, "anlik": s.anlik.rawValue,
                                      "esik": ["swapinKapat": ayar.swapinKapat, "decompKapat": ayar.decompKapat,
                                               "agirSwapin": ayar.agirSwapin, "agirSwapout": ayar.agirSwapout,
                                               "agirDecomp": ayar.agirDecomp, "zorlanmaEnBuyukMB": ayar.zorlanmaEnBuyukMB,
                                               "swapinAc": ayar.swapinAc, "decompAc": ayar.decompAc,
                                               "sakinSure": ayar.sakinSure]]
        if let h = s.hizlar {
            sikisma["hizlar"] = ["swapin": Int(h.swapin), "swapout": Int(h.swapout), "decomp": Int(h.decomp),
                                 "comp": Int(h.comp), "pencere": Int(h.pencere.rounded())]
        }
        if let v = s.baslangic { sikisma["baslangic"] = Int(v) }
        if let v = s.sakinSiden { sikisma["sakinSiden"] = Int(v) }
        if let v = s.zorlanmaBaslangic { sikisma["zorlanmaBaslangic"] = Int(v) }
        if let v = s.zorlanmaSakinSiden { sikisma["zorlanmaSakinSiden"] = Int(v) }
        if let v = s.kalan(ayar, simdi: an) { sikisma["kalan"] = v }
        var cikti: [String: Any] = [
            "surum": DURUM_SEMA_SURUMU,
            "etkin": ayar.etkin, "kapiAcik": kapi.acik, "neden": kapi.neden,
            "islemci": Int(makine.islemci.rounded()), "islemciKullanici": Int(makine.islemciKullanici.rounded()),
            "islemciSistem": Int(makine.islemciSistem.rounded()), "bellekDolu": makine.bellekDolu,
            "basinc": makine.basinc, "yuk1": (makine.yuk1 * 10).rounded() / 10,
            "bellek": ["ramMB": olcum.ramMB, "odaMB": bd.odaMB, "tavanMB": bd.tavanMB, "butceMB": bd.butceMB,
                       "rezervMB": bd.rezervMB, "bosMB": bd.bosMB, "swapMB": Int(makine.swapKullanilan / 1_048_576)],
            "sikisma": sikisma,
            "duraklatilan": g.kosanlar.filter(\.duraklatildi).count, "yakalayici": Yakalama.durum(simdi: an), "retKuraliSayisi": ayar.retKurallari.count,
            "kosanlar": g.kosanlar.map(sozluk), "bekleyenler": bekleyenler, "rezerveler": g.rezerveler.map(sozluk),
            "kuyrukDisi": disIsler.map { d -> [String: Any] in
                var s: [String: Any] = ["pid": Int(d.pid), "ad": d.ad, "komut": d.komut,
                                        "bellekMB": Int(d.bellek / 1_048_576), "sure": Int(an - d.baslangic)]
                if let c = Projeler.cwd(d.pid), let k = Projeler.projeKoku(c, onbellek: &kokOnbellek) { s["kok"] = k }
                return s
            },
        ]
        if let d = disYuk { cikti["disYuk"] = ["ad": d.ad, "cekirdek": (d.cekirdek * 10).rounded() / 10] }
        cikti["kapasiteKurali"] = kip.rawValue
        if let d = defter {
            func y(_ v: Double) -> Double { (v * 10).rounded() / 10 }
            var dd: [String: Any] = ["kapasite": y(d.kapasite), "dolu": y(d.dolu), "kuyruk": y(d.kuyruk), "disYuk": y(d.disYuk),
                                     "rezerv": y(d.rezerv), "bos": y(d.bos), "olculenBos": y(d.olculenBos), "yuk1": y(d.yuk1)]
            if let k = d.kasma { dd["kasma"] = k }
            cikti["cekirdekDefteri"] = dd
        }
        // Kuyruk kilidi uzun tutuluyorsa kimde olduğu (alan yalnız o zaman yazılır).
        if let k = Kuyruk.kilitSahibi(), an - k.zaman >= KilitSahibi.uyariSuresi {
            cikti["kilit"] = ["pid": Int(k.pid), "komut": k.komut, "sure": Int(an - k.zaman), "aciklama": kilitUyarisi ?? ""]
        }
        if let veri = try? JSONSerialization.data(withJSONObject: cikti, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(veri + Data("\n".utf8))
        }
        return 0
    }

    if let k = kilitUyarisi { print("Uyarı: \(k)") }
    print("Makine: işlemci %\(Int(makine.islemci.rounded())) (kullanıcı %\(Int(makine.islemciKullanici.rounded())), "
        + "sistem %\(Int(makine.islemciSistem.rounded())); sınır kullanıcı payında %\(ayar.islemciEsigi)), "
        + "bellek %\(makine.bellekDolu) dolu, swap \(Bicim.bellek(makine.swapKullanilan)), basınç \(makine.basinc)")
    if let d = disYuk { print("Kuyruk dışı en büyük yük: \(d.ad) \(Bicim.cekirdek(d.cekirdek))") }
    print("Bellek: çalışma odası \(Bicim.mb(bd.odaMB)), tavan \(Bicim.mb(bd.tavanMB)), bütçe \(Bicim.mb(bd.butceMB)); "
        + "koşanlar \(Bicim.mb(bd.rezervMB)) tutuyor, \(Bicim.mb(bd.bosMB)) yer var")
    let baski = s.baski(basinc: makine.basinc)
    let baskiAdi = [BaskiSeviyesi.sakin: "sakin", .zorlaniyor: "zorlanıyor", .sikisti: "sıkıştı"][baski] ?? ""
    print("Bellek baskısı: \(baskiAdi); " + s.aciklama(ayar, simdi: an))
    if !ayar.etkin {
        print("Kuyruk: KAPALI (komutlar sıraya girmeden koşar)")
    } else if kapi.acik && baski == .zorlaniyor {
        print("Kuyruk: yeni iş alıyor ama tek tek; yalnız en çok \(Bicim.mb(ayar.zorlanmaEnBuyukMB)) isteyen iş başlar")
    } else {
        print("Kuyruk: " + (kapi.acik ? "yeni iş alıyor (belleğe sığan)" : "yeni iş almıyor, \(kapi.neden)"))
    }
    print("Kuyruk dışı yakalama: \(Yakalama.durum(simdi: an)) (Claude oturumunun biletsiz ağacı \(Int(Yakalama.pencere)) sn "
        + "boyunca \(Bicim.cekirdek(Yakalama.esikCekirdek))ten fazla yerse kuyruğa alınır)")
    let sinirlar = ayar.sinirlar.sorted { $0.key < $1.key }.map { "\(Sinif.ad($0.key)) \($0.value)" }.joined(separator: ", ")
    if kip == .acik {
        let tavan = ayar.sinirlar.keys.sorted().map { "\(Sinif.ad($0)) \(ayar.tavan($0))" }.joined(separator: ", ")
        print("Güvenlik tavanı (yeni kural açık): \(tavan), tarayıcı dışında toplam \(ayar.kapasiteToplam)")
    } else {
        print("Sınırlar: \(sinirlar), toplam \(ayar.toplam)")
    }
    if let d = defter {
        var c = "Çekirdek defteri (yeni kural, \(kip == .acik ? "açık" : "gölgede")): kapasite \(Bicim.ondalik(d.kapasite)), "
            + "dolu \(Bicim.ondalik(d.dolu)) (kuyruk dışı \(Bicim.ondalik(d.disYuk)), kuyruk işleri \(Bicim.ondalik(d.kuyruk))); "
            + "koşanlar \(Bicim.ondalik(d.rezerv)) tutuyor, yeni işe \(Bicim.ondalik(d.bos)) çekirdek yer var"
        if let k = d.kasma { c += "; Mac kasıyor: \(k)" }
        print(c)
    }
    func satir(_ b: Bilet, _ ek: String, _ alt: String? = nil) {
        print("  \(b.fis)  \(b.id)  [\(Sinif.ad(b.sinif))]  \(b.oturum)  \(ek)\n      \(b.ozet)")
        if let alt { print("      \(alt)") }
    }
    func tahmin(_ b: Bilet) -> String {
        "tahmin \(Bicim.mb(b.tahmin(ayar)))" + (b.tahminAciklama.map { " (\($0))" } ?? " (sınıf varsayılanı)")
    }
    print("Koşan (\(g.kosanlar.count)):")
    for b in g.kosanlar {
        var olcu = tahmin(b)
        if let c = b.canliMB { olcu += ", şu an \(Bicim.mb(c))" }
        if let t = b.tepeMB { olcu += ", tepe \(Bicim.mb(t))" }
        if let c = cekirdekSatiri(b, tekBasina: g.kosanlar.count == 1) { olcu += "\n      \(c)" }
        if let p = b.payMetni { olcu += "\n      \(p)" }
        if b.deneme == true {
            olcu += KapasiteKurali.denemede(b, simdi: an)
                ? "\n      deneme yerinde (kısa iş; \(Int(KapasiteKurali.denemeSuresi)) sn'de bitmezse normal iş sayılır)"
                : "\n      deneme yerinde başladı, \(Int(KapasiteKurali.denemeSuresi)) sn'yi geçti: normal iş sayılıyor"
        }
        if let k = b.duraklatma {
            olcu += "\n      duraklatıldı (\(duraklatmaNedeniMetni(k.neden))), \(Bicim.suredir(an - k.baslangic)); `headroom devam \(b.fis)` sürdürür"
        }
        let yakalandi = b.yakalandi == true ? "kuyruk dışı yakalandı, " : ""
        satir(b, "\(yakalandi)\(Bicim.suredir(an - (b.baslama ?? an))) koşuyor", olcu)
    }
    print("Bekleyen (\(g.bekleyenler.count)):")
    for b in g.bekleyenler {
        var alt = tahmin(b)
        if case .bekle(let neden, _) = karar(b).karar { alt += "\n      neden: \(neden)" }
        if let gm = golgeMetni(b) { alt += "\n      \(gm)" }
        satir(b, "\(Bicim.suredir(an - b.olusturma)) bekliyor", alt)
    }
    if !g.rezerveler.isEmpty {
        print("Yeri tutulan (\(g.rezerveler.count)):")
        for b in g.rezerveler { satir(b, "\(Bicim.sure(an - b.sonGorulme)) önce ayrıldı", b.bekleNeden.map { "son neden: \($0)" }) }
    }
    if !disIsler.isEmpty {
        print("Kuyruk dışı ağır işler (\(disIsler.count)):")
        for d in disIsler {
            print("  pid \(d.pid)  \(Bicim.bellek(d.bellek))  \(Bicim.suredir(an - d.baslangic)) koşuyor\n      \(d.komut)")
        }
    }
    return 0
}

/// Koşan işin çekirdek satırı: "3,2 çekirdek (tepe 7,8) + Docker 1,2 · çekirdek sırası beklemesi %40".
/// Docker VM'i makine genelidir: iş tek başına koşmuyorsa "öbür işlerle ortak" denir.
func cekirdekSatiri(_ b: Bilet, tekBasina: Bool) -> String? {
    guard let c = b.cekirdek else { return nil }
    var s = Bicim.cekirdek(c)
    if let t = b.tepeCekirdek { s += " (tepe \(Bicim.ondalik(t)))" }
    if let d = b.dockerCekirdek, d >= 0.1 { s += " + Docker \(Bicim.ondalik(d))" + (tekBasina ? "" : " (öbür işlerle ortak)") }
    if let o = b.beklemeOrani, o >= 0.1 { s += " · çekirdek sırası beklemesi %\(Int((o * 100).rounded()))" }
    return s
}

/// Duraklatmanın nedeni, kısa: "elle", "bellek sıkıştı", "Mac kasıyor, önünde bekleyen iş var".
func duraklatmaNedeniMetni(_ n: DuraklatmaNedeni) -> String {
    switch n {
    case .elle: return "elle"
    case .sikisma: return "bellek sıkıştı"
    case .kuyrukDisi: return "kuyruk dışı yakalandı, sırada: Mac kasıyor ve önünde bekleyen iş var"
    }
}
