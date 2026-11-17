import AppKit
import HeadroomCore

/// Fan kipleri: `headroom-fan` yardımcısı üzerinden uygulanır.
extension Durum {
    func fanKipiSec(_ kip: FanKipi) {
        ayarKaydet { $0.fanKipi = kip }
        fanUygula()
    }

    /// Seçili kipi yardımcıya uygulatır. Yardımcı kurulu değilse bir şey yapmaz.
    func fanUygula() {
        guard !ornekKipi, fanYardimci, fan.varMi else { return }
        let arg: [String]
        if let hedef = ayarlar.fanKipi.hedef(enAz: fan.enAz, enCok: fan.enCok) {
            arg = ["rpm", String(Int(hedef))]
        } else {
            arg = ["oto"]
        }
        tarama.async {
            let s = Process()
            s.executableURL = URL(fileURLWithPath: Fan.yardimciYolu)
            s.arguments = arg
            let hata = Pipe()
            s.standardError = hata
            s.standardOutput = FileHandle.nullDevice
            var mesaj: String?
            do {
                try s.run()
                s.waitUntilExit()
                if s.terminationStatus != 0 {
                    mesaj = String(data: hata.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "headroom-fan: ", with: "")
                        .replacingOccurrences(of: "sira-fan: ", with: "") // eski adla kurulu yardımcı
                }
            } catch {
                mesaj = error.localizedDescription
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.fanHata = mesaj } }
        }
    }

    /// Fan elle sürülürken sıcaklık 90 °C'yi geçerse otomatiğe döner.
    func fanGuvenligi() {
        guard ayarlar.fanKipi != .oto, ayarlar.fanKipi != .tam, fan.sicaklik >= 90 else { return }
        fanKipiSec(.oto)
        fanHata = "90 °C geçti, fan Otomatik'e alındı"
    }

    /// Çıkarken fanı Mac'e geri verir; uygulama kapalıyken fan elle kipinde kalmasın.
    func fanBirak() {
        guard !ornekKipi, fanYardimci, ayarlar.fanKipi != .oto else { return }
        let s = Process()
        s.executableURL = URL(fileURLWithPath: Fan.yardimciYolu)
        s.arguments = ["oto"]
        s.standardOutput = FileHandle.nullDevice
        s.standardError = FileHandle.nullDevice
        try? s.run()
        s.waitUntilExit()
    }

    /// Fan yardımcısını kurar. macOS yönetici şifresini kendi penceresinde sorar; şifre uygulamaya gelmez.
    func fanYardimciKur() {
        guard !ornekKipi else { return }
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
        tarama.async {
            let s = Process()
            s.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            s.arguments = ["-e", betik]
            s.standardOutput = FileHandle.nullDevice
            s.standardError = FileHandle.nullDevice
            try? s.run()
            s.waitUntilExit()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.fanYardimci = Fan.yardimciKurulu
                    self.fanHata = self.fanYardimci ? nil : "Yardımcı kurulmadı"
                    if self.fanYardimci { self.fanUygula() }
                }
            }
        }
    }
}
