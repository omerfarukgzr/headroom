import Darwin
import Foundation
import HeadroomCore

// MARK: al

enum Tur { case basladi(acKalma: Bool, buyuk: String?), yok, iptal, bekle(neden: String, yer: Int, tur: BeklemeTuru?) }

/// Bilet için slot bekler. `sahip` komutu koşacak süreçtir; o bitince slot boşalır.
/// Slot gelince ayrık bir gözcü süreç bırakır: komutun ağacının bellek ayak izini örnekler, bitince kaydeder.
/// `bekle` 0 ise süresiz bekler.
func al(id: String, bekle: Int, sahip: Int32) -> Int32 {
    let kuyruk = Kuyruk()
    let olcer = Olcer()
    let basla = simdi()
    // Bileti ilk iş sahiplen (fiş numarası): sahiplenilmemiş bileti `temizle` kaldırır. Komut çok geç başladıysa
    // (ör. izin sorusu) bilet kaldırılmış olabilir; o zaman sahipsiz klasöründen geri alınır.
    kuyruk.kilitli {
        guard var b = kuyruk.bul(id) ?? kuyruk.sahipsizdenGeriAl(id, simdi: basla), !b.sahiplenildi else { return }
        b.no = kuyruk.yeniNumara(b.sinif)
        kuyruk.yaz(b)
    }
    // Tahmin (geçmiş dosyası, git kökü) ve oturum adı (süreç ataları) kilit dışında bir kez hesaplanır.
    var hazirlik: (tahmin: Tahmin, anahtar: String, isAdi: String?, proje: String, gecmisTepe: Double?,
                   kapasite: (cekirdek: Double?, sure: Int?))?
    var oturumKaydi = OturumKaydi()
    if let b = kuyruk.bul(id) {
        let ayar = Ayarlar.oku()
        let anahtar = Tahminci.anahtar(komut: b.komut, cwd: b.cwd)
        let klasor = Siniflandirici.isKlasoru(komut: b.komut, cwd: b.cwd)
        var onbellek: [String: String?] = [:]
        let isAdi = Siniflandirici.isAdi(komut: b.komut, ekKomutlar: ayar.ekKomutlar)
        let gecmis = BellekGecmisi.tahminIcin(anahtar: anahtar, isAdi: isAdi)
        hazirlik = (Tahminci.tahmin(komut: b.komut, sinif: b.sinif, ayar: ayar, gecmis: gecmis),
                    anahtar, isAdi,
                    Siniflandirici.projeAdi(kok: Projeler.depoKoku(klasor, onbellek: &onbellek), klasor: klasor),
                    PayKurali.gecmisTepe(gecmis), KapasiteKurali.tahmin(gecmis))
        oturumKaydi = OturumBasligi.bul(pid: sahip, transcript: b.transcript)
    }
    let oturumAdi = Oturumlar.sahibi(sahip)?.ad
    var soguma: Double?
    var tur = 0
    var sonNeden = ""
    var sonYer = 0
    var onayTuru = 0
    // Bekleme kaydı: nedeni değişince günlüğe "bekliyor" yazılır; başlarken (ya da 75 ile ayrılırken) beklenen sürenin
    // nedenlere dağılımı. Kuyrukta iş koşmuyor, Mac sakin ve iş uzun süredir bekliyorsa bir kez "takildi" yazılır.
    var sonTur: String?
    var nedenSn: [String: Double] = [:]
    var oncekiAn = basla
    var takildiYazildi = false
    func dagilim() -> [String: Int] { nedenSn.mapValues { Int($0.rounded()) }.filter { $0.value > 0 } }
    // Faz 3 gölge kip: yeni kuralın son kararı (değişince günlüğe "golge" yazılır) ve ilk "başlardı" anı.
    // Kuyruk dışı en büyük yük 10 turda bir süreç taramasıyla bulunur (yalnız neden metni için).
    var sonGolge: String?
    var golgeIlkBasla: Double?
    var disOnceki: (surecler: [Int32: Surec], zaman: Double)?
    var disEnBuyuk: DisYuk?
    var sonKosanlar: [Bilet] = []
    while true {
        let ayar = Ayarlar.oku()
        let an = simdi()
        if !ayar.etkin {
            kuyruk.kilitli { kuyruk.sil(id) }
            return 0
        }
        // Soğuma imzanın geçmişinden çıkar; koşan aynı iş bitince değişebilir, 5 turda bir tazelenir.
        if let h = hazirlik, tur % 5 == 0 {
            soguma = Bitis.soguma(BellekGecmisi.oku(anahtar: h.anahtar), ayar: ayar, simdi: an)?.son
        }
        let makine = olcer.oku(ayar: ayar)
        let olcum = makine.kabulOlcumu
        let kip = ayar.kapasiteKurali
        if kip != .kapali, tur <= 1 || tur % 10 == 0 {
            let hepsi = Surecler.hepsi()
            if let o = disOnceki {
                disEnBuyuk = KuyrukDisi.enBuyukYuk(onceki: o.surecler, simdiki: hepsi, gecen: an - o.zaman,
                                                   kosanlar: sonKosanlar, oturumlar: Oturumlar.oku())
            }
            disOnceki = (hepsi, an)
        }
        let cekirdekOlcumu = kip == .kapali ? nil : CekirdekOlcumu(makine: makine, disEnBuyuk: disEnBuyuk)
        let sonuc: Tur = kuyruk.kilitli {
            kuyruk.temizle(simdi: an, ayarlar: ayar)
            if kuyruk.iptalEdildiMi(id, temizle: true) { return .iptal }
            guard var b = kuyruk.bul(id) else { return .yok }
            if b.durum == .kosuyor { return .basladi(acKalma: false, buyuk: nil) }
            let ilk = b.durum != .bekliyor || b.bekleyenPid != getpid()
            if ilk {
                if b.tahminMB == nil, let h = hazirlik {
                    b.tahminMB = h.tahmin.mb
                    b.tahminKaynak = h.tahmin.kaynak.rawValue
                    b.tahminAciklama = h.tahmin.aciklama
                    b.anahtar = h.anahtar
                }
                if let h = hazirlik {
                    if b.isAdi == nil { b.isAdi = h.isAdi }
                    if b.proje == nil { b.proje = h.proje }
                    if b.cekirdekTahmini == nil { b.cekirdekTahmini = h.kapasite.cekirdek }
                    if b.sureTahmini == nil { b.sureTahmini = h.kapasite.sure }
                }
                if b.no == nil { b.no = kuyruk.yeniNumara(b.sinif) }
                // Kısa oturum adı; alt ajan türü ayrı alanda (`ajan`), başlık `oturumBasligi`'nda.
                if let ad = oturumAdi { b.oturum = ad }
                b.oturumIsle(oturumKaydi)
            }
            var degisti = ilk
            if b.sogumaSonu != soguma {
                b.sogumaSonu = soguma
                degisti = true
            }
            b.durum = .bekliyor
            b.bekleyenPid = getpid()
            // Dosyayı her turda yazmaya gerek yok; 5 turda bir yoklama yeter.
            if degisti || tur % 5 == 0 {
                b.sonGorulme = an
                kuyruk.yaz(b)
            }
            let g = kuyruk.gorunum()
            sonKosanlar = g.kosanlar
            let sonBas = kuyruk.sonBaslatma()
            // Yeni kural (Faz 3): açıkken kararı o verir; gölgedeyken yalnız günlüğe yazılır.
            let yeniKarar = cekirdekOlcumu.map {
                Kuyruk.kararAyrintili(id: id, kosanlar: g.kosanlar, bekleyenler: g.bekleyenler, ayarlar: ayar, olcum: olcum,
                                      simdi: an, sonBaslatma: sonBas, cekirdek: $0)
            }
            let k = kip == .acik && yeniKarar != nil ? yeniKarar!
                : Kuyruk.kararAyrintili(id: id, kosanlar: g.kosanlar, bekleyenler: g.bekleyenler, ayarlar: ayar,
                                        olcum: olcum, simdi: an, sonBaslatma: sonBas)
            let golge = kip == .golge ? yeniKarar : nil
            if let y = golge, case .basla = y.karar, golgeIlkBasla == nil { golgeIlkBasla = an }
            switch k.karar {
            case .basla(let acKalma):
                b.durum = .kosuyor
                b.bekleyenPid = nil
                b.bekleNeden = nil
                b.bekleTuru = nil
                b.sahipPid = sahip
                b.sahipBaslangic = Surecler.bilgi(sahip)?.baslangic
                b.gise = Kuyruk.bosGise(sinif: b.sinif, kosanlar: g.kosanlar)
                b.baslama = an
                b.sonGorulme = an
                b.butceMB = k.bellek.butceMB
                if k.deneme { b.deneme = true }
                let payKarari = payVer(&b, ayar: ayar, makine: makine, kosanlar: g.kosanlar.filter { $0.id != b.id },
                                       gecmisTepe: hazirlik?.gecmisTepe)
                kuyruk.yaz(b)
                kuyruk.sonBaslatmaYaz(an)
                var ek: [String: Any] = [
                    "bekleme": an - basla, "kuyruktaSn": an - b.olusturma, "dagilim": dagilim(), "tahminMB": k.istekMB, "tahminKaynak": b.tahminKaynak ?? "sinif",
                    "butceMB": k.bellek.butceMB, "rezervMB": k.bellek.rezervMB, "odaMB": k.bellek.odaMB,
                ]
                if let p = payKarari {
                    ek["payDurum"] = p.durum.rawValue
                    if p.durum != .kendi {
                        ek["payBos"] = Ondalik((p.bosCekirdek * 10).rounded() / 10)
                        ek["payIstek"] = p.istek
                    }
                    if let v = p.pay { ek["pay"] = v }
                }
                if kip == .acik, let d = k.defter {
                    ek["kapasiteKurali"] = "acik"
                    if k.deneme { ek["deneme"] = true }
                    for (a, v) in d.gunluk { ek[a] = v }
                }
                if let y = golge {
                    for (a, v) in golgeAlanlari(y, ilk: golgeIlkBasla) { ek[a] = v }
                }
                kuyruk.gunlukYaz(olay: "basladi", bilet: b, simdi: an, ek: ek)
                let buyuk = k.istekMB > k.bellek.butceMB
                    ? "iş \(Bicim.mb(k.istekMB)) istiyor, bütçe \(Bicim.mb(k.bellek.butceMB)); kuyrukta başka iş olmadığı için tek başına başlıyor"
                    : nil
                return .basladi(acKalma: acKalma, buyuk: buyuk)
            case .bekle(let neden, let yer):
                if b.bekleNeden != neden || b.bekleTuru != k.tur?.rawValue {
                    b.bekleNeden = neden
                    b.bekleTuru = k.tur?.rawValue
                    kuyruk.yaz(b)
                }
                let turAdi = k.tur?.rawValue ?? "bilinmiyor"
                var durum: [String: Any] = [
                    "tur": turAdi, "neden": neden, "yer": yer, "kosan": g.kosanlar.count, "bekleyen": g.bekleyenler.count,
                    "kademe": olcum.sikisma.baski(basinc: olcum.basinc).rawValue, "odaMB": olcum.odaMB,
                    "istekMB": k.istekMB, "butceMB": k.bellek.butceMB, "bosMB": k.bellek.bosMB,
                    "beklenen": Int(an - b.olusturma),
                ]
                if kip == .acik, let d = k.defter { for (a, v) in d.gunluk { durum[a] = v } }
                if let y = golge {
                    let anahtar = golgeAnahtari(y)
                    for (a, v) in golgeAlanlari(y, ilk: golgeIlkBasla) where a != "golgeIlk" { durum[a] = v }
                    if anahtar != sonGolge {
                        // Yeni kuralın kararı değişti: "yeni kural: başlardı/beklerdi (+neden)".
                        var e: [String: Any] = ["eskiTur": turAdi, "eskiNeden": neden, "beklenen": Int(an - b.olusturma),
                                                "kosan": g.kosanlar.count, "bekleyen": g.bekleyenler.count]
                        for (a, v) in golgeAlanlari(y, ilk: nil) { e[a] = v }
                        kuyruk.gunlukYaz(olay: "golge", bilet: b, simdi: an, ek: e)
                        sonGolge = anahtar
                    }
                }
                if turAdi != sonTur {
                    kuyruk.gunlukYaz(olay: "bekliyor", bilet: b, simdi: an, ek: durum)
                    sonTur = turAdi
                }
                // Takılma: hiçbir iş koşmuyor, bellek sakin, iş kullanıcıyı beklemiyor ama 10 dk'dır başlamadı.
                if !takildiYazildi, g.kosanlar.isEmpty, an - b.olusturma > 600, olcum.sikisma.baski(basinc: olcum.basinc) == .sakin,
                   ![.onay, .soguma, .ayniIs].contains(k.tur) {
                    var ek = durum
                    ek["digerleri"] = g.bekleyenler.filter { $0.id != b.id }.map {
                        "\($0.fis) \($0.bekleTuru ?? "?") \(Int(an - $0.olusturma))sn" + ($0.bekleyenPid.map(Surecler.canli) == true ? "" : " bekleyen-yok")
                    }
                    ek["dagilim"] = dagilim()
                    kuyruk.gunlukYaz(olay: "takildi", bilet: b, simdi: an, ek: ek)
                    takildiYazildi = true
                }
                return .bekle(neden: neden, yer: yer, tur: k.tur)
            }
        }
        switch sonuc {
        case .basladi(let acKalma, let buyuk):
            gozcuBaslat(id: id, sahip: sahip)
            let bekledi = simdi() - basla
            if acKalma {
                hata("headroom: işlemci hâlâ dolu ama \(Bicim.sure(bekledi)) beklendi, iş başlatılıyor.")
            } else if bekledi >= 3 {
                hata("headroom: \(Bicim.sure(bekledi)) sırada beklendi, şimdi başlıyor.")
            }
            if let buyuk { hata("headroom: \(buyuk).") }
            if let p = kuyruk.bul(id)?.payMetni, p != "kendi payı" { hata("headroom: \(p).") }
            if kuyruk.bul(id)?.deneme == true {
                hata("headroom: kısa iş, deneme yerinde başlıyor; \(Int(KapasiteKurali.denemeSuresi)) sn'de bitmezse normal iş sayılır.")
            }
            return 0
        case .yok:
            // Bilet kaybolduysa (süresi doldu, dosya silindi) işi engellemeyiz.
            return 0
        case .iptal:
            hata("headroom: bu iş kullanıcı tarafından kuyruktan çıkarıldı, komut başlatılmadı. Yeniden denemeden önce kullanıcıya sor.")
            return SIRADA
        case .bekle(let neden, let yer, let t):
            let simdiAn = simdi()
            nedenSn[t?.rawValue ?? "bilinmiyor", default: 0] += simdiAn - oncekiAn
            oncekiAn = simdiAn
            sonNeden = neden
            sonYer = yer
            onayTuru = t == .onay ? onayTuru + 1 : 0
        }
        // Onay bekleyen iş ön planda boşuna beklemez: birkaç turda bir onay gelmediyse yerini tutup çıkar.
        let onayda = bekle > 0 && onayTuru >= 3
        if onayda || (bekle > 0 && simdi() - basla >= Double(bekle)) {
            let ayar = Ayarlar.oku()
            kuyruk.kilitli {
                guard var b = kuyruk.bul(id), b.durum != .kosuyor else { return }
                b.durum = .yeni
                b.bekleyenPid = nil
                b.sonGorulme = simdi()
                kuyruk.yaz(b)
                kuyruk.gunlukYaz(olay: "ayrildi", bilet: b, simdi: simdi(), ek: [
                    "tur": b.bekleTuru ?? "bilinmiyor", "bekleme": simdi() - basla, "dagilim": dagilim(),
                ])
            }
            if onayda {
                // Olgu cümleleri; emir kipi yok.
                hata("""
                headroom: komut başlatılmadı, kullanıcının onayını bekliyor. Bu iş \(sonNeden).
                Yer \(ayar.rezerve / 60) dk tutuluyor. Aynı komut run_in_background: true ile koşarsa onay gelene kadar sırada bekler ve onay gelince kendiliğinden başlar; ön planda koşarsa yine bu mesajla döner.
                """)
                return SIRADA
            }
            hata("""
            headroom: komut başlatılmadı, sırada bekliyor. Neden: \(sonNeden). Sıradaki yerin: \(sonYer). Yerin \(ayar.rezerve / 60) dk tutuluyor.
            Aynı komutu run_in_background: true ile yeniden koş: sırası gelince kendiliğinden başlar, bitince haber gelir. O zamana kadar başka işe devam et. Komutu parçalayarak ya da başka adla koşarak sırayı atlamaya çalışma.
            """)
            return SIRADA
        }
        tur += 1
        usleep(1_000_000)
    }
}

/// Faz 3 gölge kip: yeni kuralın kararının kısa anahtarı (değişince günlüğe yazılır).
func golgeAnahtari(_ y: KararAyrinti) -> String {
    switch y.karar {
    case .basla: return y.deneme ? "basla-deneme" : "basla"
    case .bekle: return "bekle-" + (y.tur?.rawValue ?? "?")
    }
}

/// Günlükte yeni kuralın kararı: `golge` (basla | bekle), `golgeMetin` ("yeni kural: başlardı/beklerdi (…)"), `golgeTur`,
/// `golgeDeneme`, `golgeIlk` (yeni kuralın bu işi ilk "başlatırdım" dediği an) ve çekirdek defteri.
func golgeAlanlari(_ y: KararAyrinti, ilk: Double?) -> [String: Any] {
    var e: [String: Any] = [:]
    switch y.karar {
    case .basla(let ac):
        e["golge"] = "basla"
        e["golgeMetin"] = "yeni kural: başlardı" + (y.deneme ? " (deneme yerinde)" : ac ? " (aç kalma koruması)" : "")
        if y.deneme { e["golgeDeneme"] = true }
    case .bekle(let neden, _):
        e["golge"] = "bekle"
        e["golgeMetin"] = "yeni kural: beklerdi (\(neden))"
        e["golgeTur"] = y.tur?.rawValue ?? "?"
    }
    if let i = ilk { e["golgeIlk"] = Int(i) }
    if let d = y.defter { for (a, v) in d.gunluk { e[a] = v } }
    return e
}

/// Faz 2: başlayan işe çekirdek payı. Yalnız Go (`go test/build/vet`) ve vitest (`PayAraci`), ayar açıkken; komut ya da ortam kendi
/// paralelliğini söylüyorsa dokunulmaz. Pay verilirse bilet başına ortam dosyası yazılır, hook'un sardığı komut onu
/// `source` eder; dosya yazılamazsa pay verilmemiş sayılır (komut paysız koşar). Kilit altında çağrılır.
func payVer(_ b: inout Bilet, ayar: Ayarlar, makine: Makine, kosanlar: [Bilet], gecmisTepe: Double?) -> PayKarari? {
    guard ayar.cekirdekPayi, let arac = PayAraci.bul(b.komut) else { return nil }
    let ortam = ProcessInfo.processInfo.environment
    if arac.kendiPayi(komut: b.komut, ortam: ortam, cwd: b.cwd) {
        b.payDurum = PayDurumu.kendi.rawValue
        return PayKarari(durum: .kendi, bosCekirdek: 0, istek: 0)
    }
    // Dolu çekirdek: makinenin ölçtüğü ile koşan işlerin son ölçülen çekirdeğinin toplamından büyük olanı (koşan iş
    // tam o anda paketler arasında boşta olabilir).
    let kosanlarinki = kosanlar.reduce(0.0) { $0 + ($1.cekirdek ?? 0) }
    let dolu = max(makine.islemci / 100 * Double(makine.cekirdek), kosanlarinki)
    var k = PayKurali.hesapla(cekirdekSayisi: makine.cekirdek, doluCekirdek: dolu, digerKosan: kosanlar.count,
                              gecmisTepe: gecmisTepe)
    if let p = k.pay, !PayDosyasi.yaz(id: b.id, icerik: arac.ortamDosyasi(pay: p)) {
        k = PayKarari(durum: .sinirsiz, bosCekirdek: k.bosCekirdek, istek: k.istek)
    }
    b.payDurum = k.durum.rawValue
    b.pay = k.pay
    b.payBos = (k.bosCekirdek * 10).rounded() / 10
    return k
}

/// Gözcüyü ayrık bir süreç olarak başlatır: yeni oturum (setsid), girdi/çıktı /dev/null, başka tanıtıcı yok.
/// Böylece Claude Code'un komut çıktısını bekleyen borusunu tutmaz, komutun kabuğuna da dokunmaz.
/// Gözcü kabuğun çıkışını (kqueue) dinlemeye başlayınca 3 numaralı borudan haber verir; en çok 1 sn beklenir.
/// Böylece hemen biten komutun (ör. `exit 3`) çıkış kodu da kaçmaz.
func gozcuBaslat(id: String, sahip: Int32) {
    let yol = benimYolum()
    var boru: [Int32] = [-1, -1]
    let boruVar = pipe(&boru) == 0
    var oz: posix_spawnattr_t?
    posix_spawnattr_init(&oz)
    defer { posix_spawnattr_destroy(&oz) }
    posix_spawnattr_setflags(&oz, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
    var fa: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0)
    if boruVar { posix_spawn_file_actions_adddup2(&fa, boru[1], 3) }
    let argumanlar = [yol, "gozcu", id, String(sahip)] + (boruVar ? ["--hazir", "3"] : [])
    var c: [UnsafeMutablePointer<CChar>?] = argumanlar.map { strdup($0) } + [nil]
    defer { for p in c { free(p) } }
    var pid: pid_t = 0
    let tamam = posix_spawn(&pid, yol, &fa, &oz, &c, environ) == 0
    guard boruVar else { return }
    close(boru[1])
    if tamam {
        var p = pollfd(fd: boru[0], events: Int16(POLLIN), revents: 0)
        _ = poll(&p, 1, 1000)
    }
    close(boru[0])
}
