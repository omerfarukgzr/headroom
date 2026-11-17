import AppKit
import HeadroomCore

/// Fan kipleri: `headroom-fan` yardımcısı üzerinden uygulanır.
extension Durum {
    /// `--resim` ile ekran çizilirken yardımcı hiçbir zaman çağrılmaz (örnek verisiz çizimde de).
    static let resimde = CommandLine.arguments.contains("--resim")

    var fanUyguluyor: Bool { fanSuren > 0 }

    /// Seçili kipin hedef devri; Otomatik'te nil.
    var fanHedefi: Double? { ayarlar.fanKipi.hedef(enAz: fan.enAz, enCok: fan.enCok, devirler: ayarlar.fanDevirleri) }

    /// Kipin devri (Otomatik için Elle'nin devri: sürgü oradan başlar).
    func fanDevri(_ kip: FanKipi) -> Double {
        let k = kip == .oto ? .elle : kip
        return k.hedef(enAz: fan.enAz, enCok: fan.enCok, devirler: ayarlar.fanDevirleri) ?? fan.enAz
    }

    func fanKipiSec(_ kip: FanKipi) {
        ayarKaydet { $0.fanKipi = kip }
        fanUygula()
    }

    /// Sürgü bırakıldı: kip Elle olur, devir saklanır ve uygulanır.
    func fanElleSec(_ devir: Double) {
        let v = Int(FanDevirleri.sikistir(devir, enAz: fan.enAz, enCok: fan.enCok))
        ayarKaydet {
            $0.fanKipi = .elle
            $0.fanDevirleri.elle = v
        }
        fanUygula()
    }

    /// Ayarlar → Fan'da bir seviyenin devri değişti; o kip seçiliyse kısa bir beklemeden sonra bir kez uygulanır.
    func fanSeviyeAyarla(_ kip: FanKipi, _ devir: Int?) {
        ayarKaydet { $0.fanDevirleri[kip] = devir }
        guard ayarlar.fanKipi == kip else { return }
        fanBekleyen?.cancel()
        let is_ = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.fanUygula() } }
        fanBekleyen = is_
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: is_)
    }

    /// Seçili kipi yardımcıya uygulatır. Yardımcı kurulu değilse bir şey yapmaz.
    /// `kullanici`: kullanıcının seçimi (koruma sayacı sıfırlanır); korumanın denemesinde false.
    /// `basarida`: yardımcı başarıyla dönünce gösterilecek bilgi (ör. 90 °C notu); yoksa satır temizlenir.
    func fanUygula(kullanici: Bool = true, basarida: String? = nil) {
        guard !ornekKipi, !Durum.resimde, fanYardimci, fan.varMi else { return }
        fanBekleyen?.cancel()
        if kullanici { fanKoruma.kullaniciUyguladi(simdi: Date().timeIntervalSince1970) }
        let arg = fanHedefi.map { ["rpm", String(Int($0))] } ?? ["oto"]
        fanSuren += 1
        fanSirasi.async {
            let mesaj = Durum.yardimciKos(arg)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.fanSuren -= 1
                    self.fanHata = mesaj ?? basarida
                }
            }
        }
    }

    /// Yardımcıyı koşar; başarılıysa nil, değilse ekranda gösterilecek neden.
    nonisolated static func yardimciKos(_ arg: [String]) -> String? {
        let s = Process()
        s.executableURL = URL(fileURLWithPath: Fan.yardimciYolu)
        s.arguments = arg
        let hata = Pipe()
        s.standardError = hata
        s.standardOutput = FileHandle.nullDevice
        do {
            try s.run()
            s.waitUntilExit()
        } catch {
            return error.localizedDescription
        }
        guard s.terminationStatus != 0 else { return nil }
        let metin = String(data: hata.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return metin.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "headroom-fan: ", with: "")
            .replacingOccurrences(of: "sira-fan: ", with: "") // eski adla kurulu yardımcı
    }

    /// Fan elle sürülürken (Sessiz, Dengeli, Elle) sıcaklık 90 °C'yi geçerse otomatiğe döner. Tam güç'e uygulanmaz.
    func fanGuvenligi() {
        guard ayarlar.fanKipi.sicaklikKurali, fan.sicaklik >= 90 else { return }
        let not = "90 °C geçti, fan Otomatik'e alındı"
        ayarKaydet { $0.fanKipi = .oto }
        fanHata = not
        fanUygula(basarida: not)
    }

    /// Seçili kip elle bir kipse ve fan kendiliğinden otomatiğe döndüyse yeniden uygular (`FanKoruma`: en çok 30 sn'de
    /// bir, art arda 3 denemeden sonra durur). Açılıştaki ilk uygulama da buradan yapılır.
    func fanKoru() {
        guard !ornekKipi, !Durum.resimde, fanYardimci, fan.varMi, ayarlar.fanKipi != .oto else { return }
        // Uygulama fan elle kipindeyken kapanmış olabilir: açılışta seçili kip bir kez uygulanır.
        guard fanKoruma.sonDeneme != nil else { return fanUygula() }
        var k = fanKoruma
        let karar = k.adim(kip: ayarlar.fanKipi, elle: fan.elle, uyguluyor: fanUyguluyor, simdi: simdi)
        if k != fanKoruma { fanKoruma = k }
        if karar == .uygula { fanUygula(kullanici: false) }
    }

    /// Çıkarken fanı Mac'e geri verir; uygulama kapalıyken fan elle kipinde kalmasın.
    func fanBirak() {
        guard !ornekKipi, !Durum.resimde, fanYardimci, ayarlar.fanKipi != .oto else { return }
        _ = Durum.yardimciKos(["oto"])
    }

    /// Kurulu yardımcının sürümüne bakar; eskiyse ekranda "Yardımcıyı güncelle" görünür.
    func fanSurumuDenetle() {
        guard !ornekKipi, !Durum.resimde, fanYardimci else { return }
        fanSirasi.async {
            let surum = Fan.kuruluSurum()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.fanYardimciEski = surum.map { $0 < Fan.yardimciSurumu } ?? false }
            }
        }
    }

    /// Fan yardımcısını kurar ya da günceller. macOS yönetici şifresini kendi penceresinde sorar; şifre uygulamaya gelmez.
    func fanYardimciKur() {
        guard !ornekKipi, !Durum.resimde else { return }
        guard let kaynak = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("headroom-fan").path,
              FileManager.default.fileExists(atPath: kaynak) else {
            fanHata = "Yardımcı dosyası uygulamanın içinde bulunamadı"
            return
        }
        let hedef = Fan.kurulumYolu
        let klasor = (hedef as NSString).deletingLastPathComponent
        func tirnak(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let betik = """
        do shell script "/bin/mkdir -p " & quoted form of \(tirnak(klasor)) & " && /bin/cp " & quoted form of \(tirnak(kaynak)) & " " & quoted form of \(tirnak(hedef)) & " && /usr/sbin/chown root:wheel " & quoted form of \(tirnak(hedef)) & " && /bin/chmod 4755 " & quoted form of \(tirnak(hedef)) with prompt "Headroom, fan hızını ayarlayabilmek için küçük bir yardımcı kuracak." with administrator privileges
        """
        fanSirasi.async {
            let s = Process()
            s.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            s.arguments = ["-e", betik]
            s.standardOutput = FileHandle.nullDevice
            s.standardError = FileHandle.nullDevice
            try? s.run()
            s.waitUntilExit()
            let surum = Fan.kuruluSurum()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.fanYardimci = Fan.yardimciKurulu
                    self.fanYardimciEski = surum.map { $0 < Fan.yardimciSurumu } ?? false
                    self.fanHata = self.fanYardimci ? nil : "Yardımcı kurulmadı"
                    if self.fanYardimci { self.fanUygula() }
                }
            }
        }
    }
}
