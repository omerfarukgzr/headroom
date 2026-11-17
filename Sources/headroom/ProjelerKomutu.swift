import Foundation
import HeadroomCore

/// `projeler --json` şemasının sürümü.
/// 1: ilk biçim. 2: her projede `oturumAyrinti` (`ad`, `mb`: oturumun süreç ağacının toplam ayak izi); `enBuyukler` kök başına 5 süreç;
/// çıktı kısa ömürlü dosya önbelleğinden gelebilir (`zaman` hesaplandığı andır).
let PROJELER_SEMA_SURUMU = 2

/// `headroom projeler [--json] [--taze]`: klasör kökü başına toplam bellek ayak izi (oturumlar, sunucular, kuyruk işleri).
/// Kuyruğa ve temizliğe dokunmaz. `--json` çıktısı ayar klasöründe 4 sn tutulur (`ProjelerOnbellek`); `--taze` önbelleği atlar.
/// `HEADROOM_PROJELER_ZAMAN=1` hesaplama süresini stderr'e yazar.
func projeler(json: Bool, taze: Bool) -> Int32 {
    func hesapla() -> [ProjeOzeti] {
        let t0 = Date()
        let kosanlar = Kuyruk(hazirla: false).gorunum().kosanlar
        let t1 = Date()
        let liste = Projeler.olc(kosanlar: kosanlar)
        if ProcessInfo.processInfo.environment["HEADROOM_PROJELER_ZAMAN"] != nil {
            let s = { (a: Date, b: Date) in String(format: "%.0f ms", b.timeIntervalSince(a) * 1000) }
            FileHandle.standardError.write(Data("kuyruk \(s(t0, t1)), olcum \(s(t1, Date()))\n".utf8))
        }
        return liste
    }
    if json {
        let veri = ProjelerOnbellek.al(taze: taze) {
            let cikti: [String: Any] = [
                "surum": PROJELER_SEMA_SURUMU,
                "zaman": Int(simdi()),
                "projeler": hesapla().map(Projeler.sozluk),
            ]
            return (try? JSONSerialization.data(withJSONObject: cikti, options: [.prettyPrinted, .sortedKeys])).map { $0 + Data("\n".utf8) } ?? Data()
        }
        FileHandle.standardOutput.write(veri)
        return 0
    }
    for p in hesapla() {
        let oturum = p.oturumlar.isEmpty ? "" : "  oturum: " + p.oturumlar.joined(separator: ", ")
        print("\(Bicim.mb(p.toplamMB))  \(p.ad)  (\(p.surecSayisi) süreç)\(oturum)\n      \(p.kok)")
        for s in p.enBuyukler { print("      \(Bicim.mb(s.mb))  \(s.ad) [\(s.pid)]") }
    }
    return 0
}
