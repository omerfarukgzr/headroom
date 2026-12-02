import Darwin
import Foundation
import HeadroomCore

/// `headroom yakala`: kuyruk dışı ağır işleri yük ölçümüyle yakalayan sürekli süreç (`Yakalama`).
///
/// Neden ayrı süreç (launchd, `~/Library/LaunchAgents/com.headroom.yakalayici.plist`): yakalama uygulama kapalıyken de
/// sürmeli. Menü çubuğu uygulaması kullanıcı kapatınca ya da güncellenirken durur; gözcüler yalnız kuyrukta iş varken
/// yaşar. Yakalanan işin ölçümü, duraklatılması ve kapanışı var olan gözcüye bırakılır (`headroom gozcu`): yakalayıcı
/// yalnız bilet açar ve gözcüyü başlatır, böylece hook'tan gelen işle aynı yoldan geçer.
///
/// Tek kopya koşar (kilit dosyası); ikinci kopya hemen 0 ile çıkar. Her turda `yakalayici.json`'a canlılık yazar,
/// `headroom durum` bundan yakalayıcının açık olup olmadığını gösterir.
func yakala(_ arg: [String]) -> Int32 {
    let fd = open(Yakalama.kilitYolu.path, O_CREAT | O_RDWR, 0o644)
    guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        hata("headroom yakala: başka bir yakalayıcı zaten koşuyor")
        return 0
    }
    setpriority(PRIO_PROCESS, 0, 5)
    for s in [SIGHUP, SIGPIPE] { signal(s, SIG_IGN) }
    let tekTur = arg.contains("--tek")
    let kuyruk = Kuyruk()
    var y = Yakalayici()
    while true {
        let an = simdi()
        let ayar = Ayarlar.oku()
        Yakalama.canlilikYaz(simdi: an, acik: ayar.etkin && ayar.yakala)
        if ayar.etkin && ayar.yakala {
            for b in yakalaTuru(&y, kuyruk: kuyruk, ayar: ayar, simdi: an) {
                gozcuBaslat(id: b.id, sahip: b.sahipPid ?? 0)
                hata("headroom yakala: \(b.fis) yakalandı: \(b.ozet) (\(b.oturum))")
            }
        }
        if tekTur { return 0 }
        usleep(UInt32(Yakalama.turAraligi * 1_000_000))
    }
}

/// Tek tur: Claude oturumlarının biletsiz kabuk ağaçlarını ölçer, eşiği geçenlere bilet açar.
func yakalaTuru(_ y: inout Yakalayici, kuyruk: Kuyruk, ayar: Ayarlar, simdi an: Double) -> [Bilet] {
    let surecler = AgacOlcum.kisaListe()
    var ebeveyn: [Int32: Int32] = [:]
    for (p, s) in surecler { ebeveyn[p] = s.ppid }
    let oturumlar = Set(Oturumlar.oku().keys)
    var biletli = Set<Int32>()
    for b in kuyruk.hepsi() {
        for p in [b.sahipPid, b.bekleyenPid].compactMap({ $0 }) { biletli.formUnion(AgacOlcum.torunlar(p, ebeveyn: ebeveyn)) }
    }
    let kokler = Yakalayici.kokler(surecler: surecler, oturumlar: oturumlar, biletli: biletli).map {
        (kok: KokKimligi(pid: $0.pid, baslangic: $0.baslangic), oturumPid: $0.ppid,
         ns: AgacOlcum.agacIslemciNs($0.pid, ebeveyn: ebeveyn))
    }
    var sonuc: [Bilet] = []
    for aday in y.tur(kokler: kokler, zaman: an) {
        let yeni = Yakalama.bilet(aday: aday, ayar: ayar, simdi: an)
        if let b = kuyruk.kilitli({ kuyruk.yakalananiYaz(yeni, cekirdek: aday.cekirdek, simdi: an) }) { sonuc.append(b) }
    }
    return sonuc
}
