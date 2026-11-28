import Darwin
import Foundation
import HeadroomCore

// MARK: al --son

/// Hook sarmasının kuyruğu: `headroom al <bilet> --son $?`. Komutun çıkış kodunu bilete yazar, işi kapatır, iş bellek
/// yüzünden sonlandıysa stderr'e olgu cümlelerini basar ve aldığı kodu aynen döndürür. Bilet bu kabuğun koşan işi
/// değilse (sıra gelmedi, 75 ile çıkıldı; bilet kayboldu; gözcü kapattı) hiçbir şey yazmadan kodu döndürür.
func son(id: String, kod: Int32) -> Int32 {
    let kuyruk = Kuyruk()
    // Sahip komutu koşan kabuktur. Kabuk son komutu `exec` ile koşarsa (`zsh -c '…; headroom al X --son $?'`) bu süreç
    // kabuğun kendisidir; değilse çocuğudur.
    guard let ilk = kuyruk.bul(id), ilk.durum == .kosuyor, let sahip = ilk.sahipPid,
          sahip == getppid() || sahip == getpid() else { return kod }
    if let o = Olcer.vmOrnek() { MakineDeposu.guncelle(o.ornek, ayar: Ayarlar.oku(), ek: ["odaMB": o.odaMB]) }
    let baslik = bitisBasligi(ilk)
    let an = simdi()
    let sonuc: (bilet: Bilet, karar: BitisKarari)? = kuyruk.kilitli {
        guard var b = kuyruk.bul(id), b.durum == .kosuyor, b.sahipPid == sahip else { return nil }
        b.cikis = kod
        b.sinyal = nil
        b.oturumIsle(baslik)
        return (b, kuyruk.bitir(b, simdi: an))
    }
    if let s = sonuc, Bitis.mesajVerir(s.karar.tur) { bellekMesajiYaz(s.bilet, s.karar, simdi: an) }
    return kod
}

/// Bitişteki oturum başlığı (iş koşarken değişmiş olabilir). Kabuk bitmiş olabilir; oturumun kendi süreci aranır.
func bitisBasligi(_ b: Bilet) -> OturumKaydi {
    guard let pid = b.oturumPid ?? b.sahipPid else { return OturumKaydi() }
    return OturumBasligi.bul(pid: pid, transcript: b.transcript)
}

/// İş bellek yüzünden sonlandı: ne olduğu, tepe bellek, şu anki yer ve kuyruğun ne yapacağı.
func bellekMesajiYaz(_ b: Bilet, _ k: BitisKarari, simdi an: Double) {
    let ayar = Ayarlar.oku()
    let kuyruk = Kuyruk()
    let olcum = Olcer.hizliKabulOlcumu()
    let bd = BellekDurumu.hesapla(kosanlar: kuyruk.gorunum().kosanlar, ayar: ayar, olcum: olcum)
    let gecmis = b.anahtar.map { BellekGecmisi.oku(anahtar: $0) } ?? []
    let tahminGecmisi = b.anahtar.map { BellekGecmisi.tahminIcin(anahtar: $0, isAdi: b.isAdi) } ?? []
    let sonraki = Tahminci.tahmin(komut: b.komut, sinif: b.sinif, ayar: ayar, gecmis: tahminGecmisi).mb
    let g = BellekMesajiGirdisi(fis: b.fis, sure: an - (b.baslama ?? an), karar: k, cikis: b.cikis, tepeMB: b.tepeMB,
                                butceMB: bd.butceMB, bosMB: bd.bosMB, odaMB: bd.odaMB, sonrakiTahminMB: sonraki,
                                soguma: Bitis.soguma(gecmis, ayar: ayar, simdi: an), tahminMB: b.tahminMB,
                                baslama: b.baslama, tahminKaynak: b.tahminKaynak, ramMB: Kacak.fizikselRamMB)
    switch k.tur {
    case .kacak where b.kacak != nil: hata(Bitis.kacakMesaji(g, kacak: b.kacak!, ramMB: Kacak.fizikselRamMB))
    case .supheli: hata(Bitis.supheliMesaji(g, komut: b.komut, ayar: ayar, simdi: an))
    default: hata(Bitis.bellekMesaji(g, ayar: ayar, simdi: an))
    }
}

// MARK: kos

func kos(_ argumanlar: [String]) -> Int32 {
    var sinif = "agir"
    var kalan = argumanlar
    if kalan.first == "--sinif", kalan.count >= 2 {
        sinif = kalan[1]
        kalan.removeFirst(2)
    }
    if kalan.first == "--" { kalan.removeFirst() }
    guard !kalan.isEmpty else {
        hata("kullanım: headroom kos [--sinif agir|tarayici|vm] -- <komut> [argümanlar]")
        return 2
    }
    let kuyruk = Kuyruk()
    let cwd = FileManager.default.currentDirectoryPath
    var bilet = Bilet(id: Kuyruk.yeniKimlik(), sinif: sinif, komut: kalan.joined(separator: " "), cwd: cwd,
                      oturum: (cwd as NSString).lastPathComponent, oturumKimlik: "", simdi: simdi())
    // Komut satırındaki işin Claude tarafında süre sınırı yok: arka plan sayılır, kendiliğinden duraklatılabilir.
    bilet.arkaPlan = true
    kuyruk.yaz(bilet)
    let kod = al(id: bilet.id, bekle: 0, sahip: getpid())
    guard kod == 0 else { return kod }

    let surec = Process()
    surec.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    surec.arguments = kalan
    // Faz 2: çekirdek payı (hook yolunda pay dosyası `source` edilir; burada ortam doğrudan verilir).
    if let p = kuyruk.bul(bilet.id)?.pay, let arac = PayAraci.bul(bilet.komut) {
        let mevcut = ProcessInfo.processInfo.environment
        surec.environment = mevcut.merging(arac.ortam(pay: p, mevcut: mevcut)) { $1 }
    }
    do { try surec.run() } catch {
        hata("headroom: komut başlatılamadı: \(error.localizedDescription)")
        kuyruk.kilitli { if let b = kuyruk.bul(bilet.id) { kuyruk.bitir(b, simdi: simdi()) } }
        return 127
    }
    signal(SIGINT, SIG_IGN)
    surec.waitUntilExit()
    // Sinyalle biten çocukta kabuk geleneği: 128 + sinyal.
    let sinyalle = surec.terminationReason == .uncaughtSignal
    let cikis = sinyalle ? 128 + surec.terminationStatus : surec.terminationStatus
    if let o = Olcer.vmOrnek() { MakineDeposu.guncelle(o.ornek, ayar: Ayarlar.oku(), ek: ["odaMB": o.odaMB]) }
    let an = simdi()
    let sonuc: (bilet: Bilet, karar: BitisKarari)? = kuyruk.kilitli {
        guard var b = kuyruk.bul(bilet.id) else { return nil }
        b.cikis = cikis
        b.sinyal = sinyalle ? surec.terminationStatus : nil
        return (b, kuyruk.bitir(b, simdi: an))
    }
    if let s = sonuc, Bitis.mesajVerir(s.karar.tur) { bellekMesajiYaz(s.bilet, s.karar, simdi: an) }
    return cikis
}
