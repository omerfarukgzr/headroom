import Darwin
import Foundation
import HeadroomCore

// headroom-fan: fan hızını ayarlar. Yönetici yetkisiyle (sahibi root, setuid) çalışır ve bundan başka bir şey yapmaz.
//
//   headroom-fan oto           fanı Mac'e geri verir
//   headroom-fan rpm <devir>   fanı verilen hıza sabitler; değer fanın en az–en çok aralığına sıkıştırılır
//
// Girdi yalnız bu iki biçimdir; dosya okumaz, ortam değişkenine bakmaz.

func bitir(_ kod: Int32, _ metin: String) -> Never {
    FileHandle.standardError.write(Data((metin + "\n").utf8))
    exit(kod)
}

let arg = Array(CommandLine.arguments.dropFirst())
guard let komut = arg.first, komut == "oto" || (komut == "rpm" && arg.count == 2) else {
    bitir(2, "kullanım: headroom-fan oto | headroom-fan rpm <devir>")
}
guard geteuid() == 0 else { bitir(77, "headroom-fan: yönetici yetkisi yok (kurulum tamamlanmamış)") }
guard let smc = SMC() else { bitir(1, "headroom-fan: SMC açılamadı") }
let fan = Fan.oku(smc)
guard fan.varMi, fan.enCok > fan.enAz else { bitir(1, "headroom-fan: bu Mac'te ayarlanabilir fan bulunamadı") }

if komut == "oto" {
    let tamam = smc.yaz("F0Md", 0)
    // Elle sürmek için açılmış olabilecek test kipi de kapatılır.
    if smc.oku("Ftst") != nil { smc.yaz("Ftst", 0) }
    if !tamam { bitir(1, "headroom-fan: fan otomatiğe alınamadı") }
    print("oto")
    exit(0)
}

guard let istenen = Double(arg[1]), istenen.isFinite else { bitir(2, "headroom-fan: devir sayı olmalı") }
let hedef = max(fan.enAz, min(fan.enCok, istenen)).rounded()

/// Fanı elle kipine alıp hedefi yazar; kipin tuttuğunu geri okuyarak doğrular.
func uygula() -> Bool {
    smc.yaz("F0Md", 1)
    smc.yaz("F0Tg", hedef)
    return (smc.sayi("F0Md") ?? 0) >= 1 && abs((smc.sayi("F0Tg") ?? 0) - hedef) < 50
}

var tuttu = uygula()
if !tuttu, smc.oku("Ftst") != nil {
    // Apple Silicon'da fanı sistem sürer; elle sürebilmek için önce test kipi açılır, birkaç saniye içinde devreye girer.
    smc.yaz("Ftst", 1)
    for _ in 0..<50 where !tuttu {
        usleep(100_000)
        tuttu = uygula()
    }
}
guard tuttu else { bitir(1, "headroom-fan: fan elle kipine geçmedi (bu modelde desteklenmiyor olabilir)") }
print("rpm \(Int(hedef))")
