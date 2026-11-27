import AppKit
import ServiceManagement
import HeadroomCore
import SwiftUI

/// Menü çubuğundaki gösterge. Rengi Mac'in durumunu, yanındaki sayı sırada bekleyen iş sayısını gösterir.
/// Sol tık sade paneli açar, paneldeki düğme ana pencereyi; sağ tık menüyü.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let durum = Durum()
    private let popover = NSPopover()
    private var pencere: NSWindow?
    private var ayarPenceresi: NSWindow?
    private var zamanlayici: Timer?
    private var disIzleyici: Any?
    private var tik = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(tikla)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading

        let govde = NSHostingController(rootView: MenuPaneli(d: durum, pencereyiAc: { [weak self] in self?.pencereyiAc() },
                                                             ayarlariAc: { [weak self] in self?.ayarlariAc() }))
        govde.sizingOptions = [.preferredContentSize]
        popover.contentViewController = govde
        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)

        anaMenuyuKur()
        yenile(zorla: true)
        // Seçili kip ilk ölçümde `fanKoru` ile uygulanır; burada yalnız kurulu yardımcının sürümüne bakılır.
        durum.fanSurumuDenetle()
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.yenile(zorla: false) }
        }
        // Uyanmalar başka işlerle birleşebilsin (enerji).
        zamanlayici?.tolerance = 0.5
        if CommandLine.arguments.contains("--pencere") { pencereyiAc() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        durum.fanBirak()
    }

    /// Bir şey ekrandayken 2 saniyede bir okur. Hiçbir şey ekranda değilken 10 saniyede bir ve yalnız menü çubuğu
    /// simgesinin ihtiyacı kadar (renk, bekleyen sayısı): süreç taraması ve dosya okuması yapılmaz.
    private func yenile(zorla: Bool) {
        tik += 1
        let pencereAcik = pencere?.isVisible == true || ayarPenceresi?.isVisible == true
        guard zorla || pencereAcik || popover.isShown || tik % AppDelegate.gizliTur == 0 else { return }
        // Pencere açıkken süreç grupları, geçmiş ve ölçüm günlüğü; yalnız panel açıkken kuyruk dışı işler de okunur.
        let kapsam: Tarayici.Kapsam = pencereAcik ? .tam : popover.isShown ? .panel : .simge
        durum.yenile(kapsam) { [weak self] in self?.simgeyiGuncelle() }
    }

    /// Ekranda bir şey yokken kaç turda bir (2 sn'lik) okunur.
    static let gizliTur = 5

    private func simgeyiGuncelle() {
        let ad: String
        let renk: NSColor?
        // Simge durum cümlesiyle aynı renkte: uyarı turuncu, sıkışma kırmızı.
        switch durum.durumCumlesi.seviye {
        case .iyi, .kapali: ad = "gauge.with.dots.needle.33percent"; renk = nil
        case .uyari: ad = "gauge.with.dots.needle.67percent"; renk = .systemOrange
        case .kotu: ad = "gauge.with.dots.needle.100percent"; renk = .systemRed
        }
        // Menü çubuğu düğmesi contentTintColor'ı dikkate almaz (simge siyah kalır). Rahatken şablon simge
        // çubuğun kendi rengini alır; yoğun ve doluyken renk simgenin içine işlenir.
        var ayar = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let etkin = durum.ayarlar.etkin
        if etkin, let renk { ayar = ayar.applying(.init(paletteColors: [renk])) }
        let resim = (NSImage(systemSymbolName: etkin ? ad : "gauge.with.dots.needle.0percent", accessibilityDescription: "Headroom")
            ?? NSImage(systemSymbolName: "gauge.medium", accessibilityDescription: "Headroom"))?
            .withSymbolConfiguration(ayar)
        resim?.isTemplate = !etkin || renk == nil
        item.button?.image = resim
        item.button?.appearsDisabled = !etkin
        let bekleyen = durum.gorunum.bekleyenler.count
        item.button?.title = bekleyen > 0 ? " \(bekleyen)" : ""
        item.button?.toolTip = durum.durumCumlesi.baslik
    }

    @objc private func tikla() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            menuyuGoster()
        } else if popover.isShown {
            popover.performClose(nil)
        } else if let dugme = item.button {
            popover.show(relativeTo: dugme.bounds, of: dugme, preferredEdge: .minY)
            // Panel görünür olduktan sonra okunur: kuyruk dışı işler de hemen gelir. O ana kadar son okunan gösterilir.
            yenile(zorla: true)
            // Uygulamayı öne almak, arkada duran ana pencereyi (ya da Ayarlar'ı) da öne getirir. Bir pencere açıkken
            // panel yalnız kendisi açılır; uygulama öne alınmaz.
            let pencereAcik = pencere?.isVisible == true || ayarPenceresi?.isVisible == true
            if !pencereAcik { NSApp.activate(ignoringOtherApps: true) }
            popover.contentViewController?.view.window?.makeKey()
            disTiklamayiIzle()
        }
    }

    /// Uygulama öne alınmadığında başka bir uygulamaya tıklamak paneli kendiliğinden kapatmaz; dışarıdaki tıklamayı
    /// izleyip panel kapatılır. Panel kapanınca izleyici kaldırılır.
    private func disTiklamayiIzle() {
        guard disIzleyici == nil else { return }
        disIzleyici = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let izleyici = disIzleyici {
            NSEvent.removeMonitor(izleyici)
            disIzleyici = nil
        }
    }

    // MARK: Ana pencere

    @objc func pencereyiAc() {
        popover.performClose(nil)
        if pencere == nil {
            let p = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1160, height: 740),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            p.title = "Headroom"
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isMovableByWindowBackground = true
            p.isReleasedWhenClosed = false
            p.appearance = NSAppearance(named: .darkAqua)
            p.backgroundColor = NSColor(srgbRed: 0x29 / 255, green: 0x29 / 255, blue: 0x2B / 255, alpha: 1)
            // Boş bir araç çubuğu başlık alanını yükseltir; pencere düğmeleri kenar çubuğunun üstünde, başlıkla aynı hizada durur.
            let cubuk = NSToolbar(identifier: "headroom")
            cubuk.showsBaselineSeparator = false
            p.toolbar = cubuk
            p.toolbarStyle = .unified
            // İçerik araç çubuğu bölgesinin altından değil pencerenin tepesinden başlar: 52 pt başlık satırı araç çubuğuyla
            // üst üste gelir, ışıklar kenar çubuğunun 46 pt boşluğunda durur. Başlık satırında tıklanan denetim yoktur.
            let govde = NSHostingView(rootView: AnaPencere(d: durum))
            govde.safeAreaRegions = []
            p.contentView = govde
            p.contentMinSize = NSSize(width: 1040, height: 640)
            p.setFrameAutosaveName("HeadroomAnaPencere")
            if p.frame.origin == .zero { p.center() }
            p.delegate = self
            pencere = p
        }
        // Pencere açıkken uygulama Dock'ta ve ⌘Tab'da görünür; kapanınca yeniden yalnız menü çubuğunda kalır.
        NSApp.setActivationPolicy(.regular)
        // Önce pencere görünür olur, sonra ölçülür: görünür pencere tam taramayı (geçmiş, ölçüm günlüğü, süreçler) hemen başlatır.
        pencere?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        yenile(zorla: true)
    }

    func windowWillClose(_ notification: Notification) {
        let kapanan = notification.object as? NSWindow
        let acikKaldi = [pencere, ayarPenceresi].contains { $0 != nil && $0 !== kapanan && $0?.isVisible == true }
        if !acikKaldi { NSApp.setActivationPolicy(.accessory) }
    }

    // MARK: Ayarlar penceresi

    @objc func ayarlariAc() {
        popover.performClose(nil)
        if ayarPenceresi == nil {
            let p = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            p.title = "Ayarlar"
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isReleasedWhenClosed = false
            p.appearance = NSAppearance(named: .darkAqua)
            // Başlık şeridi sekme satırıyla aynı renkte (Tema.yan). Ayarlar güvenli alanı yok saymaz: sekmeler (tıklanan denetim)
            // başlık şeridinin altında başlar; içerik o alana sığar, taşıp şeridin altına girmez.
            p.backgroundColor = NSColor(srgbRed: 0x27 / 255, green: 0x27 / 255, blue: 0x29 / 255, alpha: 1)
            p.contentView = NSHostingView(rootView: AyarlarPenceresi(d: durum).frame(maxHeight: .infinity, alignment: .top))
            p.setFrameAutosaveName("HeadroomAyarlar")
            if p.frame.origin == .zero { p.center() }
            p.delegate = self
            ayarPenceresi = p
        }
        NSApp.setActivationPolicy(.regular)
        ayarPenceresi?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        yenile(zorla: true)
    }

    /// Pencere açıkken görünen uygulama menüsü: Ayarlar… (⌘,), Headroom'u aç, Kapat (⌘W), Çık (⌘Q).
    private func anaMenuyuKur() {
        let ana = NSMenu()
        let uygulama = NSMenu(title: "Headroom")
        uygulama.addItem(withTitle: "Ayarlar…", action: #selector(ayarlariAc), keyEquivalent: ",").target = self
        uygulama.addItem(withTitle: "Headroom'u aç", action: #selector(pencereyiAc), keyEquivalent: "0").target = self
        uygulama.addItem(.separator())
        uygulama.addItem(withTitle: "Pencereyi kapat", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        uygulama.addItem(withTitle: "Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let ust = NSMenuItem()
        ust.submenu = uygulama
        ana.addItem(ust)
        // Metin alanlarında kopyala/yapıştır çalışsın.
        let duzen = NSMenu(title: "Düzen")
        duzen.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        duzen.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        duzen.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        duzen.addItem(withTitle: "Tümünü seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let duzenOge = NSMenuItem()
        duzenOge.submenu = duzen
        ana.addItem(duzenOge)
        NSApp.mainMenu = ana
    }

    // MARK: Sağ tık menüsü

    private func menuyuGoster() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Headroom'u aç", action: #selector(pencereyiAc), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Ayarlar…", action: #selector(ayarlariAc), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let kuyruk = menu.addItem(withTitle: "Kuyruk açık", action: #selector(kuyruguAcKapat), keyEquivalent: "")
        kuyruk.target = self
        kuyruk.state = durum.ayarlar.etkin ? .on : .off
        let giris = menu.addItem(withTitle: "Girişte başlat", action: #selector(giriseEkle), keyEquivalent: "")
        giris.target = self
        giris.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // Menü bir kez gösterilip bırakılır, yoksa sol tık da menüyü açar.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func kuyruguAcKapat() {
        durum.ayarKaydet { $0.etkin.toggle() }
        simgeyiGuncelle()
    }

    @objc private func giriseEkle() {
        let servis = SMAppService.mainApp
        do {
            if servis.status == .enabled { try servis.unregister() } else { try servis.register() }
        } catch {
            NSLog("Headroom: girişte başlat ayarlanamadı: \(error)")
        }
    }
}
