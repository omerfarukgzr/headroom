import Darwin
import Foundation
import HeadroomCore

/// `headroom al` slotu verince bıraktığı ayrık süreç. Komutu koşan kabuğun (`sahip`) bütün ağacının bellek ayak izini
/// 2 sn'de bir örnekler, bilete canlı ve tepe değeri yazar; kabuk bitince işi kapatır (günlük + imza geçmişi).
/// Kabuğun bitişini kqueue (`NOTE_EXIT | NOTE_EXITSTATUS`) ile dinler: headroom kabuğun ebeveyni olmasa da çıkış kodunu
/// ve öldüren sinyali öğrenir. Böylece içinde `exit` olan ya da sinyalle öldürülen komutun bitişi de bilinir.
/// `hazir` verilirse dinlemeye başlayınca o tanıtıcıya bir bayt yazıp kapatır (`headroom al` bunu bekler).
///
/// Faz 3: işin duraklatılmasını da gözcü yönetir. Her turda `Duraklatma.karar`'ı koşar ve yalnız kendi işine ait
/// eylemi uygular (elle istek, bellek sıkışması, sakinleşme, süre dolumu). Duraklattığı işi hiçbir zaman sahipsiz
/// bırakmaz: SIGTERM/SIGHUP/SIGINT aldığında, bilet silindiğinde ya da başka sahibe geçtiğinde önce devam ettirir.
/// SIGKILL'i yakalayamaz; o zaman başka gözcüler ve `temizle` (`Kuyruk.yetimleriDevamEttir`) devam ettirir.
/// Kendisi düşük öncelikte koşar.
///
/// 18 Kas 2026: ağaç ayak izi Mac'in fiziksel kapasitesini aşan (kaçak) işi de durdurur (`Kacak`). Sınırın altındaki iş
/// hiçbir zaman durdurulmaz.
func gozcu(id: String, sahip: Int32, hazir: Int32?) -> Int32 {
    for s in [SIGHUP, SIGINT, SIGTERM, SIGPIPE] { signal(s, SIG_IGN) }
    let kq = kqueue()
    var dinliyor = false
    var gitti = false
    if kq >= 0 {
        var ev = kevent(ident: UInt(sahip), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
                        fflags: NOTE_EXIT | UInt32(NOTE_EXITSTATUS), data: 0, udata: nil)
        dinliyor = kevent(kq, &ev, 1, nil, 0, nil) == 0
        gitti = !dinliyor && errno == ESRCH
        // Yok sayılan sinyaller de kqueue'ya düşer: gözcü kapatılırken duraklattığı işi devam ettirebilsin.
        for s in [SIGHUP, SIGINT, SIGTERM] {
            var se = kevent(ident: UInt(s), filter: Int16(EVFILT_SIGNAL), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil)
            _ = kevent(kq, &se, 1, nil, 0, nil)
        }
    }
    if let h = hazir {
        var bir: UInt8 = 1
        _ = write(h, &bir, 1)
        close(h)
    }
    // Ölçüm ve bekleme arka planda; kilitler normal öncelikte tutulur (`Oncelik.normalde`, `Kuyruk.kilitli`).
    Oncelik.arkaPlanaIn()
    let kuyruk = Kuyruk()
    guard let ilk = kuyruk.bul(id), ilk.durum == .kosuyor, ilk.sahipPid == sahip else { return 0 }
    let baslangic = ilk.sahipBaslangic
    let benimBaslangic = Surecler.bilgi(getpid())?.baslangic
    var tepe = ilk.tepeMB ?? 0
    let ramMB = Kacak.fizikselRamMB
    var sikismaGordu: Double?
    var sonYetimBakisi = 0.0
    // Faz 1 ölçümü: işin çekirdeği, Docker VM'i, kuyruk dışı en büyük yük (karar kullanmaz).
    var cekirdekIz = CekirdekIzleyici()
    var dockerIz = SurecGrubuIzleyici()
    var dockerPidler: [Int32] = []
    var disOnceki: (surecler: [Int32: Surec], zaman: Double)?
    var sonDisBakis = 0.0
    var enBuyukDis: DisYuk?
    var sonKosanlar: [Bilet] = []
    // Son bilinen duraklatma kaydı: bilet silinse de durdurulan süreçler devam ettirilebilsin.
    var kayit: DuraklatmaKaydi?
    // Kabuk kqueue kurulmadan bittiyse (ESRCH) çıkış kodu bilinmez. kqueue kurulamadıysa eski yol: canlılık yoklaması.
    var cikti: (cikis: Int32, sinyal: Int32?)?
    if gitti { return kapat(kuyruk, id: id, sahip: sahip, cikti: nil) }
    if dinliyor {
        switch bekle(kq, saniye: 0.7, &cikti) {
        case .cikti: return kapat(kuyruk, id: id, sahip: sahip, cikti: cikti)
        case .sinyal: return birak(kuyruk, id: id, sahip: sahip, baslangic: baslangic, kayit: nil)
        case .zaman: break
        }
    } else {
        usleep(700_000)
    }
    while true {
        let an = simdi()
        if !dinliyor, !Surecler.ayniSurec(sahip, baslangic: baslangic) {
            return kapat(kuyruk, id: id, sahip: sahip, cikti: nil)
        }
        let ornek = AgacOlcum.agacOrnegi(sahip)
        let mb = Int(ornek.bayt / 1_048_576)
        tepe = max(tepe, mb)
        cekirdekIz.ekle(ornek.surecler, zaman: an)
        // Bütün süreçler seyrek taranır: Docker VM süreçleri ve kuyruk dışı en büyük yük buradan.
        if an - sonDisBakis >= Duraklatma.disYukAraligi {
            sonDisBakis = an
            let hepsi = Surecler.hepsi()
            dockerPidler = hepsi.values.filter { Docker.vmSureciMi($0.ad) }.map(\.pid)
            if let o = disOnceki, let d = KuyrukDisi.enBuyukYuk(onceki: o.surecler, simdiki: hepsi, gecen: an - o.zaman,
                                                                 kosanlar: sonKosanlar, oturumlar: Oturumlar.oku()),
               d.cekirdek > (enBuyukDis?.cekirdek ?? 0) {
                enBuyukDis = d
            }
            disOnceki = (hepsi, an)
        }
        dockerIz.ekle(dockerPidler.compactMap { AgacOlcum.rusage($0)?.islemci }, zaman: an)
        // Sıkışma hızları iş koşarken de taze kalsın (yeni gelen `headroom al` beklemeden, duraklatma kararı da
        // güncel hızla verilsin); sıkışma görülürse bilete yazılır, bitişin bellek kaynaklı olup olmadığına bakılır.
        let ayar = Ayarlar.oku()
        var sikisma = MakineDeposu.oku(simdi: an)
        if let o = Olcer.vmOrnek() { sikisma = MakineDeposu.guncelle(o.ornek, ayar: ayar, ek: ["odaMB": o.odaMB]) }
        if sikisma.sikisiyor { sikismaGordu = an }
        let basinc = Olcer.basinc()
        let kacakSiniri = Kacak.sinirMB(ayar: ayar, ramMB: ramMB)
        // Gözcüsü ölmüş başka duraklatılmış iş varsa devam ettirilir. Seyrek bakılır ve önce kilitsiz bakılır:
        // olağan turda kilit içinde bütün biletler okunmaz.
        if an - sonYetimBakisi >= Duraklatma.yetimAraligi {
            sonYetimBakisi = an
            if kuyruk.yetimVar() { kuyruk.kilitli { _ = kuyruk.yetimleriDevamEttir(simdi: simdi()) } }
        }
        let durum: (devam: Bool, bekle: Double, kacak: KacakEylemi?) = kuyruk.kilitli {
            // Biletler kilit içinde bir kez okunur; kendi biletimiz de duraklatma kararının koşanları da buradan.
            let biletler = kuyruk.hepsi()
            guard var b = biletler.first(where: { $0.id == id }), b.durum == .kosuyor, b.sahipPid == sahip else {
                return (false, 0, nil)
            }
            b.canliMB = mb
            func yuvarla(_ d: Double) -> Double { (d * 100).rounded() / 100 }
            b.cekirdek = cekirdekIz.son.map(yuvarla)
            if cekirdekIz.tepe > 0 { b.tepeCekirdek = yuvarla(cekirdekIz.tepe) }
            b.islemciSn = yuvarla(cekirdekIz.islemciSn)
            b.beklemeOrani = cekirdekIz.beklemeOrani.map(yuvarla)
            if !dockerPidler.isEmpty {
                b.dockerCekirdek = dockerIz.son.map(yuvarla)
                b.dockerSn = yuvarla(dockerIz.toplamSn)
            }
            sonKosanlar = biletler.filter { $0.durum == .kosuyor }
            b.birlikte = max(b.birlikte ?? 0, sonKosanlar.filter { $0.id != id }.count)
            if let d = enBuyukDis { b.disYuk = DisYuk(ad: d.ad, cekirdek: yuvarla(d.cekirdek)) }
            b.tepeMB = max(b.tepeMB ?? 0, tepe)
            b.olcumZamani = an
            b.gozcuPid = getpid()
            b.gozcuBaslangic = benimBaslangic
            b.gozcuSurum = Duraklatma.gozcuSurumu
            if let s = sikismaGordu { b.sonSikisma = s }
            kuyruk.yaz(b)
            // Kaçak iş: ağaç Mac'in fiziksel kapasitesini aştı. Karar ve kayıt kilit altında, sinyaller kilit dışında
            // (SIGKILL'e kadar birkaç sn beklenir; öbür headroom süreçleri o sırada beklemesin).
            if let e = Kacak.karar(canliMB: mb, sinirMB: kacakSiniri, kayit: b.kacak, simdi: an), let s = kacakSiniri {
                if e == .cocuklar {
                    b.kacak = KacakKaydi(zaman: an, canliMB: mb, sinirMB: s)
                    kuyruk.gunlukYaz(olay: "kacak", bilet: b, simdi: an,
                                     ek: ["canliMB": mb, "sinirMB": s, "tahminMB": b.tahminMB ?? 0])
                } else {
                    b.kacak?.kabukDahil = true
                    kuyruk.gunlukYaz(olay: "kacak", bilet: b, simdi: an, ek: ["canliMB": mb, "sinirMB": s, "kabukDahil": true])
                }
                b.duraklatIstek = nil
                kuyruk.yaz(b)
                return (true, 1, e)
            }
            if var d = b.duraklatma {
                // Durdururken kaçan (yeni doğmuş) çocuk varsa o da durdurulur; bilinenlere yeniden sinyal gitmez.
                let yeni = Duraklatici.yenileriDurdur(sahip: sahip, baslangic: baslangic, bilinen: d.surecler)
                if !yeni.isEmpty {
                    d.surecler += yeni
                    b.duraklatma = d
                    kuyruk.yaz(b)
                }
            }
            let kosanlar = biletler.filter { $0.durum == .kosuyor }.map { $0.id == id ? b : $0 }
            let g = DuraklatmaGirdisi(kosanlar: kosanlar, sikisma: sikisma, basinc: basinc, ayar: ayar, simdi: an,
                                      bekleyenler: biletler.filter(Kuyruk.bekleyenCanli), yuk1: Makine.yuk1(),
                                      cekirdekSayisi: ProcessInfo.processInfo.activeProcessorCount)
            for e in Duraklatma.karar(g) where e.id == id {
                switch e {
                case .duraklat(_, let neden): b = kuyruk.duraklat(b, neden: neden, simdi: an, gozcu: getpid())
                case .devam(_, let neden): b = kuyruk.devamEttir(b, neden: neden, simdi: an)
                }
            }
            if b.duraklatIstek != nil {
                // Uygulanamayan istek (ör. zaten o halde) kalmasın.
                b.duraklatIstek = nil
                kuyruk.yaz(b)
            }
            kayit = b.duraklatma
            return (true, b.duraklatildi || sikisma.sikisiyor ? 1 : 2, nil)
        }
        guard durum.devam else {
            // Bilet silindi ya da başka sahibe geçti: duraklattığımız iş sahipsiz kalmasın.
            if let k = kayit { Duraklatici.surdur(sahip: sahip, baslangic: baslangic, kayitli: k.surecler) }
            return 0
        }
        if let e = durum.kacak {
            let n = Kacak.sonlandir(sahip: sahip, baslangic: baslangic, kabukDahil: e == .kabukDahil)
            kuyruk.kilitli {
                guard var b = kuyruk.bul(id), b.durum == .kosuyor, b.sahipPid == sahip, var k = b.kacak else { return }
                k.surecSayisi = (k.surecSayisi ?? 0) + n
                b.kacak = k
                kuyruk.yaz(b)
            }
        }
        if dinliyor {
            switch bekle(kq, saniye: durum.bekle, &cikti) {
            case .cikti: return kapat(kuyruk, id: id, sahip: sahip, cikti: cikti)
            case .sinyal: return birak(kuyruk, id: id, sahip: sahip, baslangic: baslangic, kayit: kayit)
            case .zaman: break
            }
        } else {
            usleep(UInt32(durum.bekle * 1_000_000))
        }
    }
}

private enum Uyanis { case cikti, sinyal, zaman }

/// kqueue'da kabuğun çıkışını ya da gözcüye gelen sinyali en çok `saniye` bekler. Durum `wait` biçimindedir.
private func bekle(_ kq: Int32, saniye: Double, _ cikti: inout (cikis: Int32, sinyal: Int32?)?) -> Uyanis {
    var ev = kevent()
    var ts = timespec(tv_sec: Int(saniye), tv_nsec: Int((saniye - Double(Int(saniye))) * 1e9))
    let n = kevent(kq, nil, 0, &ev, 1, &ts)
    guard n == 1 else { return .zaman }
    if ev.filter == Int16(EVFILT_SIGNAL) { return .sinyal }
    guard ev.fflags & NOTE_EXIT != 0 else { return .zaman }
    let durum = Int32(truncatingIfNeeded: ev.data)
    let sinyal = durum & 0x7f
    if sinyal == 0 {
        cikti = ((durum >> 8) & 0xff, nil)
    } else if sinyal != 0x7f {
        cikti = (128 + sinyal, sinyal)
    }
    return .cikti
}

/// Gözcü kapatılıyor (SIGTERM, SIGHUP, SIGINT): duraklattığı işi devam ettirip çıkar. İş izlenmeden koşmaya devam eder.
private func birak(_ kuyruk: Kuyruk, id: String, sahip: Int32, baslangic: Double?, kayit: DuraklatmaKaydi?) -> Int32 {
    let yazildi: Bool = kuyruk.kilitli {
        guard let b = kuyruk.bul(id), b.durum == .kosuyor, b.sahipPid == sahip, b.duraklatildi else { return false }
        kuyruk.devamEttir(b, neden: .gozcuYok, simdi: simdi())
        return true
    }
    if !yazildi, let k = kayit { Duraklatici.surdur(sahip: sahip, baslangic: baslangic, kayitli: k.surecler) }
    return 0
}

/// Kabuk bitti: çıkış kodunu bilete yazar (`headroom al --son` daha önce yazmadıysa) ve işi kapatır.
private func kapat(_ kuyruk: Kuyruk, id: String, sahip: Int32, cikti: (cikis: Int32, sinyal: Int32?)?) -> Int32 {
    if let o = Olcer.vmOrnek() { MakineDeposu.guncelle(o.ornek, ayar: Ayarlar.oku(), ek: ["odaMB": o.odaMB]) }
    let baslik = kuyruk.bul(id).map(bitisBasligi)
    kuyruk.kilitli {
        guard var b = kuyruk.bul(id), b.durum == .kosuyor, b.sahipPid == sahip else { return }
        if let k = baslik { b.oturumIsle(k) }
        if b.cikis == nil, let c = cikti {
            b.cikis = c.cikis
            b.sinyal = c.sinyal
        }
        kuyruk.bitir(b, simdi: simdi())
    }
    return 0
}
