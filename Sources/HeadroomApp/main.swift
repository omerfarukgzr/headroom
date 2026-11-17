import AppKit
import HeadroomCore
import SwiftUI

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let arg = CommandLine.arguments
    func deger(_ ad: String) -> String? { arg.firstIndex(of: ad).flatMap { $0 + 1 < arg.count ? arg[$0 + 1] : nil } }

    // `HeadroomApp --resim dosya.png --ekran genel|isler|gecmis|gecmis-tum|ayarlar-genel|ayarlar-sinirlar|ayarlar-komutlar|ayarlar-fan|menu
    //   [--ornek dolu|bos|sikisma|kapali] [--donem bugun|dun|hafta] [--boyut 1160x740] [--fan oto|elle|tam|hata|eski|izin|durdu]`:
    // bir ekranı pencere açmadan resme çizer ve çıkar. `--ornek` uydurma veriyle çizer; gerçek kuyruğa dokunmaz.
    // `--ornek` verilmezse `HEADROOM_DIZIN` (yoksa `SIRA_DIZIN`) klasöründen okur ve oraya yazar (temizlik, ölçüm): gerçek klasörün kopyasını ver.
    if let yol = deger("--resim") {
        app.appearance = NSAppearance(named: .darkAqua)
        let ekran = deger("--ekran") ?? "genel"
        let ornek = deger("--ornek").flatMap(OrnekHal.init(rawValue:))
        if ornek != nil {
            // Örnek kipte bütün dosyalar geçici klasöre gider.
            let gecici = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-ornek-\(getpid())")
            setenv("HEADROOM_DIZIN", gecici.path, 1)
        }
        let durum = Durum()
        if let ornek {
            durum.ornekDoldur(ornek)
            // `--yukleniyor`: pencere ilk açıldığındaki hal (geçmiş ve ölçüm günlüğü henüz okunmadı).
            if CommandLine.arguments.contains("--yukleniyor") {
                durum.gecmisYuklendi = false
                durum.olcumYuklendi = false
                durum.gruplar = []
            }
        } else {
            durum.senkronTara(ara: 1.2)
            for _ in 0..<4 {
                Thread.sleep(forTimeInterval: 0.4)
                durum.hafifYenile()
            }
        }
        if let d = deger("--donem").flatMap(GecmisDonem.init(rawValue:)) { durum.gecmisDonem = d }
        // `--fan oto|elle|tam|hata|eski|izin|durdu`: fan bölümünün halleri (yalnız `--ornek` ile).
        if ornek != nil, let f = deger("--fan") { durum.ornekFanHali(f) }
        var boyut = NSSize(width: 1160, height: 740)
        if let b = deger("--boyut")?.split(separator: "x").compactMap({ Double($0) }), b.count == 2 {
            boyut = NSSize(width: b[0], height: b[1])
        }
        let govde: NSView
        if ekran == "menu" {
            let g = NSHostingView(rootView: MenuPaneli(d: durum, pencereyiAc: {}, ayarlariAc: {}))
            boyut = g.fittingSize
            govde = g
        } else if ekran.hasPrefix("ayarlar") {
            durum.ayarSekmesi = AyarSekmesi(rawValue: String(ekran.dropFirst("ayarlar-".count))) ?? .genel
            let g = NSHostingView(rootView: AyarlarPenceresi(d: durum, kayan: false))
            boyut = g.fittingSize
            govde = g
        } else {
            durum.sekme = ekran.hasPrefix("gecmis") ? .gecmis : (Sekme(rawValue: ekran) ?? .genel)
            durum.gecmisTumu = ekran == "gecmis-tum"
            // İşler ekranında ayrıntı paneli görünsün: ilk bekleyen (yoksa ilk koşan) seçili gelir.
            if durum.sekme == .isler { durum.seciliIs = durum.varsayilanSecim }
            govde = NSHostingView(rootView: AnaPencere(d: durum))
        }
        let pencere = NSWindow(contentRect: NSRect(origin: .zero, size: boyut), styleMask: [.borderless],
                               backing: .buffered, defer: false)
        pencere.appearance = NSAppearance(named: .darkAqua)
        pencere.contentView = govde
        govde.frame = NSRect(origin: .zero, size: boyut)
        govde.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let rep = govde.bitmapImageRepForCachingDisplay(in: govde.bounds) {
            govde.cacheDisplay(in: govde.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: yol))
        }
        if ornek != nil, let d = Ortam.deger("DIZIN") { try? FileManager.default.removeItem(atPath: d) }
        exit(0)
    }

    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
