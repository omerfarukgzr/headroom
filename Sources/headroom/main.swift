import Darwin
import Foundation
import HeadroomCore

// headroom: ağır işleri (test, build, tarayıcı, VM) merkezi kuyruktan geçirir.
//
//   headroom kanca            Claude Code PreToolUse hook'u; ağır Bash komutunun başına `headroom al` ekler
//   headroom al <bilet>       bilet için slot bekler; slot gelince gözcü bırakıp 0 ile çıkar, komut devam eder
//   headroom kos -- <komut>   komutu kuyruktan geçirip kendisi koşar (hook dışı kullanım)
//   headroom durum [--json]   makine, bellek bütçesi ve kuyruk durumu
//   headroom tahmin -- <komut> komutun bellek tahmini ve geçmiş anahtarı
//   headroom iptal <bilet>    bekleyen bileti iptal eder
//   headroom one-al <bilet>   bekleyen bileti en öne alır
//   headroom baslat <bilet>   soğumayı kaldırır, çok büyük işi onaylar
//   headroom duraklat|devam <fiş>  koşan işi duraklatır ya da devam ettirir
//   headroom kural [listele|ekle|sil]  bu Mac'te koşmayan komutlar
//   headroom projeler [--json] klasör kökü başına bellek ayak izi
//   headroom al <bilet> --son <kod>  hook sarmasının kuyruğu: çıkış kodunu yazar, aynen döndürür
//   headroom yakala [--tek]   (launchd) kuyruk dışı ağır işleri yük ölçümüyle yakalar
//   headroom gozcu <bilet> <pid> [--hazir fd]  (iç kullanım) koşan işin ayak izini örnekler, bitişini dinler

var arg = Array(CommandLine.arguments.dropFirst())
let komut = arg.isEmpty ? "durum" : arg.removeFirst()

switch komut {
case "kanca":
    exit(kanca())
case "al", "son":
    guard let id = arg.first else {
        hata("kullanım: headroom al <bilet> [--bekle saniye] | headroom al <bilet> --son <kod>")
        exit(2)
    }
    // Hook sarmasının kuyruğu: çıkış kodunu yazar ve aynen döndürür. Kod okunamazsa 1 (başarıya dönmesin).
    if komut == "son" || arg.contains("--son") {
        let i = arg.firstIndex(of: "--son").map { $0 + 1 } ?? 1
        exit(son(id: id, kod: i < arg.count ? Int32(arg[i]) ?? 1 : 1))
    }
    var bekle = 0
    if let i = arg.firstIndex(of: "--bekle"), i + 1 < arg.count { bekle = Int(arg[i + 1]) ?? 0 }
    // Sahip, bu komutu çağıran kabuktur: komutun geri kalanını o koşar.
    exit(al(id: id, bekle: bekle, sahip: getppid()))
case "kos":
    exit(kos(arg))
case "gozcu":
    guard arg.count >= 2, let pid = Int32(arg[1]) else { exit(2) }
    let hazir = arg.firstIndex(of: "--hazir").flatMap { $0 + 1 < arg.count ? Int32(arg[$0 + 1]) : nil }
    exit(gozcu(id: arg[0], sahip: pid, hazir: hazir))
case "durum":
    exit(durum(json: arg.contains("--json")))
case "yakala":
    exit(yakala(arg))
case "projeler":
    exit(projeler(json: arg.contains("--json"), taze: arg.contains("--taze")))
case "baslat":
    guard let id = arg.first else { hata("kullanım: headroom baslat <bilet|fiş>"); exit(2) }
    exit(baslat(id))
case "duraklat", "devam":
    guard let id = arg.first else { hata("kullanım: headroom \(komut) <bilet|fiş>"); exit(2) }
    exit(duraklatKomutu(id, duraklat: komut == "duraklat"))
case "kural", "kurallar":
    exit(kural(arg))
case "tahmin":
    // Bir komutun sınıfı, bellek tahmini ve geçmiş anahtarı; hiçbir şey yazmaz.
    var cwd = FileManager.default.currentDirectoryPath
    if let i = arg.firstIndex(of: "--cwd"), i + 1 < arg.count {
        cwd = arg[i + 1]
        arg.removeSubrange(i...(i + 1))
    }
    if arg.first == "--" { arg.removeFirst() }
    let k = arg.joined(separator: " ")
    let ayar = Ayarlar.oku()
    let sinif = Siniflandirici.sinif(komut: k, cwd: cwd, ayarlar: ayar)
    let anahtar = Tahminci.anahtar(komut: k, cwd: cwd)
    let t = Tahminci.tahmin(komut: k, sinif: sinif ?? "agir", ayar: ayar, gecmis: BellekGecmisi.tahminIcin(anahtar: anahtar,
                                         isAdi: Siniflandirici.isAdi(komut: k, ekKomutlar: ayar.ekKomutlar)))
    print("sınıf: \(sinif.map(Sinif.ad) ?? "hafif (kuyruğa girmez)")")
    print("anahtar: \(anahtar)")
    print("tahmin: \(Bicim.mb(t.mb)) (\(t.aciklama)) [\(t.kaynak.rawValue)]")
    exit(0)
case "olc":
    // Makinenin ve fanın ham ölçüleri; ekrandaki sayıların kaynağı.
    let m = Makine.oku()
    print("işlemci %\(Int(m.islemci.rounded())) (kullanıcı %\(Int(m.islemciKullanici.rounded())), sistem %\(Int(m.islemciSistem.rounded())))  çekirdekler: "
        + m.cekirdekler.map { String(Int($0.rounded())) }.joined(separator: " ") + "  (ilk \(m.hizliSayisi) hızlı)")
    print("bellek %\(m.bellekDolu) dolu: uygulamalar \(Bicim.bellek(m.uygulama)), sıkıştırılmış \(Bicim.bellek(m.sikistirilmis)), boş \(Bicim.bellek(m.bos)), swap \(Bicim.bellek(m.swapKullanilan))")
    print("çalışma odası \(Bicim.mb(m.odaMB)), basınç \(m.basinc), " + m.sikisma.aciklama(Ayarlar.oku(), simdi: Date().timeIntervalSince1970))
    if let smc = SMC() {
        let f = Fan.oku(smc)
        print(f.varMi ? "fan \(Int(f.hiz)) devir/dk (en az \(Int(f.enAz)), en çok \(Int(f.enCok))), \(f.elle ? "elle" : "otomatik")" : "fan yok ya da okunamadı")
        print(f.sicaklik > 0 ? String(format: "işlemci sıcaklığı %.0f °C", f.sicaklik) : "sıcaklık okunamadı")
        print("fan yardımcısı: " + (Fan.yardimciKurulu ? "kurulu" : "kurulu değil"))
    } else {
        print("SMC açılamadı")
    }
    exit(0)
case "iptal":
    guard let id = arg.first else { hata("kullanım: headroom iptal <bilet>"); exit(2) }
    Kuyruk().iptal(id)
    exit(0)
case "one-al":
    guard let id = arg.first else { hata("kullanım: headroom one-al <bilet>"); exit(2) }
    Kuyruk().oneAl(id)
    exit(0)
default:
    print("""
    headroom: ağır işleri merkezi kuyruktan geçirir. Takma adı `hr`; eski adı `sira` da aynı programa gider.
      headroom durum [--json]       makine, bellek bütçesi ve kuyruk durumu
      headroom kos -- <komut>       komutu kuyruktan geçirip koşar
      headroom tahmin -- <komut>    komutun bellek tahmini (ölçülmüş geçmişten ya da varsayılandan)
      headroom iptal <bilet>        bekleyen bileti iptal eder
      headroom one-al <bilet>       bekleyen bileti öne alır
      headroom baslat <bilet|fiş>   soğumayı kaldırır, çok büyük işi onaylar
      headroom duraklat <fiş>       koşan işin süreç ağacını duraklatır (SIGSTOP)
      headroom devam <fiş>          duraklatılan işi devam ettirir (SIGCONT)
      headroom kural [listele|ekle|sil]  bu Mac'te koşmayan komutlar (ekle <komut> [--proje klasör] [--mesaj metin])
      headroom projeler [--json] [--taze]  klasör kökü başına bellek ayak izi
      headroom kanca                Claude Code PreToolUse hook'u (elle çağrılmaz)
      headroom al <bilet>           slot bekler (hook'un eklediği komut); --son <kod> çıkış kodunu yazar
    Bellek tahmini komutta bildirilebilir: HEADROOM_BELLEK=6G <komut>.
    Ayarlar: ~/.config/headroom/ayarlar.json ya da menü çubuğundaki Headroom uygulaması.
    """)
    exit(komut == "yardim" || komut == "--help" || komut == "-h" ? 0 : 2)
}
