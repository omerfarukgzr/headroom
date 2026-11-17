import Darwin
import Foundation
import HeadroomCore

// headroom-fan: fan hızını ayarlar. Yönetici yetkisiyle (sahibi root, setuid) çalışır ve bundan başka bir şey yapmaz.
//
//   headroom-fan oto           fanı Mac'e geri verir
//   headroom-fan rpm <devir>   fanı verilen hıza sabitler; değer fanın en az–en çok aralığına sıkıştırılır
//   headroom-fan surum         yardımcının sürümünü basar (uygulama eski yardımcıyı bununla tanır; SMC'ye dokunmaz)
//
// Girdi yalnız bu üç biçimdir; dosya okumaz, ortam değişkenine bakmaz.

func bitir(_ kod: Int32, _ metin: String) -> Never {
    FileHandle.standardError.write(Data((metin + "\n").utf8))
    exit(kod)
}

let arg = Array(CommandLine.arguments.dropFirst())
guard let komut = arg.first,
      (komut == "oto" || komut == "surum") && arg.count == 1 || komut == "rpm" && arg.count == 2 else {
    bitir(2, "kullanım: headroom-fan oto | headroom-fan rpm <devir> | headroom-fan surum")
}
if komut == "surum" {
    print(Fan.yardimciSurumu)
    exit(0)
}
guard geteuid() == 0 else { bitir(77, "headroom-fan: yönetici yetkisi yok (kurulum tamamlanmamış)") }
guard let smc = SMC() else { bitir(1, "headroom-fan: SMC açılamadı") }
let fan = Fan.oku(smc)
guard fan.varMi, fan.enCok > fan.enAz else { bitir(1, "headroom-fan: bu Mac'te ayarlanabilir fan bulunamadı") }
/// Bazı Apple Silicon modellerinde fanı elle sürmeden önce açılan test kipi. M2 / macOS 27'de bu anahtar yok.
let testKipiVar = smc.oku("Ftst") != nil

/// Fanı Mac'e geri verir.
@discardableResult
func otomatigeAl() -> Bool {
    let tamam = smc.yaz("F0Md", 0)
    if testKipiVar { smc.yaz("Ftst", 0) }
    return tamam
}

if komut == "oto" {
    if !otomatigeAl() { bitir(1, "headroom-fan: fan otomatiğe alınamadı") }
    print("oto")
    exit(0)
}

guard let istenen = Double(arg[1]), istenen.isFinite else { bitir(2, "headroom-fan: devir sayı olmalı") }
let hedef = FanDevirleri.sikistir(istenen, enAz: fan.enAz, enCok: fan.enCok)

// SMC yazmayı kendi döngüsünde uygular; geri okuma birkaç yüz milisaniye (test kipiyle birkaç saniye) eski değeri
// gösterebilir. Karar `FanDogrulama`da: 200 ms'de bir okunur, saniyede bir yeniden yazılır, en çok 8 sn beklenir.
let baslangic = Date()
var yazilan = 0
func yaz() {
    // Test kipi ilk yazmada açılmaz: gerekmeyen modelde sistemin fan denetimine dokunulmasın. İlk yazma tutmazsa açılır.
    if yazilan > 0, testKipiVar { smc.yaz("Ftst", 1) }
    smc.yaz("F0Md", 1)
    smc.yaz("F0Tg", hedef)
    yazilan += 1
}

yaz()
while true {
    usleep(200_000)
    let gozlem = FanGozlemi(gecen: Date().timeIntervalSince(baslangic), kip: smc.sayi("F0Md"), hedef: smc.sayi("F0Tg"),
                            hiz: smc.sayi("F0Ac"))
    switch FanDogrulama.karar(gozlem, istenen: hedef, ilkHiz: fan.hiz, enAz: fan.enAz, enCok: fan.enCok, yazilan: yazilan) {
    case .tuttu:
        print("rpm \(Int(hedef))")
        exit(0)
    case .bekle:
        continue
    case .yenidenYaz:
        yaz()
    case .gecmedi(let neden):
        // Yarım kalmış elle kip bırakılmaz: fan Mac'e geri verilir.
        otomatigeAl()
        bitir(1, "headroom-fan: \(neden); fan Otomatik'e geri verildi")
    }
}
