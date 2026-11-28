import Darwin
import Foundation
import HeadroomCore

/// PreToolUse(Bash) hook'u. Ağır komut için bilet açar ve komutun başına `headroom al <bilet>` koyar.
/// Hafif komutta hiçbir şey yazmaz. Her hata durumunda sessizce çıkar, komut olduğu gibi koşar.
///
/// Hook yolu en az işi yapar: ölçüm yok, bekleme yok, kilit yok, süreç ataları gezilmez. Bilet dosyası tek bir
/// atomik yazımla oluşur (kimlik tekil). Temizlik, fiş numarası, oturum adı ve bellek tahmini `headroom al`'ın ilk
/// turunda yapılır. Makine kasılmışken hook'un zaman aşımına uğrayıp komutun sarılmadan koşması böyle azalır.
func kanca() -> Int32 {
    let girdi = FileHandle.standardInput.readDataToEndOfFile()
    guard let j = try? JSONSerialization.jsonObject(with: girdi) as? [String: Any],
          (j["tool_name"] as? String) == "Bash",
          var arac = j["tool_input"] as? [String: Any],
          let komut = arac["command"] as? String, !komut.isEmpty else { return 0 }
    let ayar = Ayarlar.oku()
    guard ayar.etkin else { return 0 }
    let cwd = (j["cwd"] as? String) ?? FileManager.default.currentDirectoryPath
    // "Bu Mac'te koşmayan komutlar": eşleşen komut başlatılmaz, kullanıcının mesajı oturuma verilir.
    if let kural = Siniflandirici.retKurali(komut: komut, cwd: cwd, kurallar: ayar.retKurallari) {
        return reddet(komut: komut, cwd: cwd, kural: kural, girdi: j)
    }
    guard let sinif = Siniflandirici.sinif(komut: komut, cwd: cwd, ayarlar: ayar) else { return 0 }

    let oturumKimlik = (j["session_id"] as? String) ?? ""
    let ajan = (j["agent_type"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    let arkaPlan = (arac["run_in_background"] as? Bool) ?? false
    let kuyruk = Kuyruk()
    let an = simdi()
    let bilet: Bilet
    // Aynı komut yeniden deneniyorsa sıradaki eski yerini geri alır.
    if !oturumKimlik.isEmpty, var eski = kuyruk.gorunum().rezerveler.first(where: {
        $0.oturumKimlik == oturumKimlik && $0.komut == komut
    }) {
        eski.sonGorulme = an
        eski.arkaPlan = arkaPlan
        kuyruk.yaz(eski)
        bilet = eski
    } else {
        var yeni = Bilet(id: Kuyruk.yeniKimlik(), sinif: sinif, komut: komut, cwd: cwd,
                         oturum: (cwd as NSString).lastPathComponent, oturumKimlik: oturumKimlik, simdi: an)
        yeni.ajan = ajan
        yeni.arkaPlan = arkaPlan
        yeni.transcript = (j["transcript_path"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        kuyruk.yaz(yeni)
        bilet = yeni
    }

    var bekle = 0
    if !arkaPlan {
        // Bekleme komutun kendi süre sınırından yer; en çok üçte birini kullanırız.
        let sinirMs = (arac["timeout"] as? Double) ?? 120_000
        bekle = max(10, min(ayar.onBekleme, Int(sinirMs / 1000 / 3)))
    }
    let ben = benimYolum()
    // Yol sade ise tırnaksız yazılır; izin kuralları (Bash(…/headroom al:*)) böyle eşleşir.
    let sade = ben.range(of: #"^[A-Za-z0-9_./-]+$"#, options: .regularExpression) != nil
    let yol = sade ? ben : "'" + ben + "'"
    // Kuyruk: komutun çıkış kodu `$?` ile aynen geri verilir (izin kuralı `headroom al:*` bunu da kapsar). Komut kabuğu
    // `exit` ile bitirirse kuyruk koşmaz; o zaman kodu gözcü kqueue ile öğrenir.
    let kuyrukEki = ayar.cikisYakala ? "; \(yol) al \(bilet.id) --son $?" : ""
    // Faz 2: Go ve vitest işi slot alınca Headroom'un yazdığı pay dosyasını okur (`source`; stdout'tan eval yok). Dosya yoksa
    // (pay verilmedi, Mac boş) satır hiçbir şey yapmaz ve `$?` 0 kalır.
    var payOku = ""
    if ayar.cekirdekPayi, PayAraci.bul(komut) != nil {
        let p = PayDosyasi.yol(bilet.id).path
        let py = p.range(of: #"^[A-Za-z0-9_./-]+$"#, options: .regularExpression) != nil
            ? p : "'" + p.replacingOccurrences(of: "'", with: "'\\''") + "'"
        payOku = "[ ! -r \(py) ] || . \(py)\n"
    }
    arac["command"] = "\(yol) al \(bilet.id) --bekle \(bekle) && {\n\(payOku)\(komut)\n}\(kuyrukEki)"

    let cikti: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PreToolUse", "updatedInput": arac]]
    guard let veri = try? JSONSerialization.data(withJSONObject: cikti) else {
        kuyruk.sil(bilet.id)
        return 0
    }
    FileHandle.standardOutput.write(veri)
    return 0
}
