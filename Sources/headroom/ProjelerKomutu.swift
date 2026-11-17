import Foundation
import HeadroomCore

/// `projeler --json` şemasının sürümü.
let PROJELER_SEMA_SURUMU = 1

/// `headroom projeler [--json]`: klasör kökü başına toplam bellek ayak izi (oturumlar, sunucular, kuyruk işleri).
/// Yan etkisiz: kilit almaz, temizlik yapmaz, hiçbir dosyaya yazmaz.
func projeler(json: Bool) -> Int32 {
    let liste = Projeler.olc(kosanlar: Kuyruk(hazirla: false).gorunum().kosanlar)
    if json {
        let cikti: [String: Any] = [
            "surum": PROJELER_SEMA_SURUMU,
            "zaman": Int(simdi()),
            "projeler": liste.map { p -> [String: Any] in
                ["kok": p.kok, "ad": p.ad, "toplamMB": p.toplamMB, "surecSayisi": p.surecSayisi,
                 "oturumlar": p.oturumlar, "kuyrukIsleri": p.kuyrukIsleri,
                 "enBuyukler": p.enBuyukler.map { ["pid": Int($0.pid), "ad": $0.ad, "mb": $0.mb, "komut": $0.komut] }]
            },
        ]
        if let veri = try? JSONSerialization.data(withJSONObject: cikti, options: [.prettyPrinted, .sortedKeys]) {
            FileHandle.standardOutput.write(veri + Data("\n".utf8))
        }
        return 0
    }
    for p in liste {
        let oturum = p.oturumlar.isEmpty ? "" : "  oturum: " + p.oturumlar.joined(separator: ", ")
        print("\(Bicim.mb(p.toplamMB))  \(p.ad)  (\(p.surecSayisi) süreç)\(oturum)\n      \(p.kok)")
        for s in p.enBuyukler { print("      \(Bicim.mb(s.mb))  \(s.ad) [\(s.pid)]") }
    }
    return 0
}
