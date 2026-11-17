import Darwin
import Foundation
import HeadroomCore

// MARK: Hook'ta ret

/// Komut "bu Mac'te koşmayan komutlar" kuralına uydu: PreToolUse çıktısı `permissionDecision: "deny"` ve
/// `permissionDecisionReason` (Claude'a gösterilir) ile komut başlatılmaz. Günlüğe "reddedildi" yazılır.
/// Bilet açılmaz; kuyruk hiçbir şey tutmaz.
func reddet(komut: String, cwd: String, kural: RetKurali, girdi j: [String: Any]) -> Int32 {
    let ayar = Ayarlar.oku()
    let klasor = Siniflandirici.isKlasoru(komut: komut, cwd: cwd)
    var onbellek: [String: String?] = [:]
    let proje = Siniflandirici.projeAdi(kok: Projeler.depoKoku(klasor, onbellek: &onbellek), klasor: klasor)
    let neden = retNedeni(kural: kural, proje: proje)
    let cikti: [String: Any] = ["hookSpecificOutput": [
        "hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": neden,
    ]]
    guard let veri = try? JSONSerialization.data(withJSONObject: cikti) else { return 0 }
    FileHandle.standardOutput.write(veri)

    // Günlük kaydı hook'u yavaşlatmasın diye en sona; hata olursa ret yine geçerli.
    let an = simdi()
    var b = Bilet(id: Kuyruk.yeniKimlik(), sinif: Siniflandirici.sinif(komut: komut, cwd: cwd, ayarlar: ayar) ?? "agir",
                  komut: komut, cwd: cwd, oturum: (cwd as NSString).lastPathComponent,
                  oturumKimlik: (j["session_id"] as? String) ?? "", simdi: an)
    b.ajan = (j["agent_type"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    b.transcript = (j["transcript_path"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    b.isAdi = Siniflandirici.isAdi(komut: komut, ekKomutlar: ayar.ekKomutlar) ?? kural.komut
    b.proje = proje
    if let o = Oturumlar.sahibi(getppid()) { b.oturum = o.ad }
    b.oturumIsle(OturumBasligi.bul(pid: getppid(), transcript: b.transcript))
    var ek: [String: Any] = ["fis": "", "kural": kural.komut, "mesaj": kural.mesaj]
    if let k = kural.kok { ek["kuralKoku"] = k }
    Yollar.hazirla()
    Kuyruk(hazirla: false).gunlukYaz(olay: "reddedildi", bilet: b, simdi: an, ek: ek)
    return 0
}

/// Claude'a gösterilen ret nedeni: kısa olgu + kullanıcının mesajı.
func retNedeni(kural: RetKurali, proje: String) -> String {
    let yer = kural.kok == nil ? "" : " (\(proje) projesinde)"
    let mesaj = kural.mesaj.trimmingCharacters(in: .whitespacesAndNewlines)
    return "headroom: `\(kural.komut)` bu Mac'te koşmayacak şekilde ayarlı\(yer); komut başlatılmadı."
        + (mesaj.isEmpty ? "" : " Kullanıcının notu: \(mesaj)")
}

// MARK: headroom kural

/// `headroom kural [listele] [--json]`, `headroom kural ekle <komut> [--proje <klasör>] [--mesaj <metin>]`, `headroom kural sil <no|komut>`.
func kural(_ arg: [String]) -> Int32 {
    var a = Ayarlar.oku()
    let alt = arg.first ?? "listele"
    var kalan = Array(arg.dropFirst())
    func secenek(_ ad: String) -> String? {
        guard let i = kalan.firstIndex(of: ad), i + 1 < kalan.count else { return nil }
        let v = kalan[i + 1]
        kalan.removeSubrange(i...(i + 1))
        return v
    }
    switch alt {
    case "listele", "--json":
        if arg.contains("--json") {
            let liste = a.retKurallari.enumerated().map { i, k -> [String: Any] in
                var d: [String: Any] = ["no": i + 1, "komut": k.komut, "mesaj": k.mesaj]
                if let v = k.kok { d["kok"] = v }
                return d
            }
            if let v = try? JSONSerialization.data(withJSONObject: ["surum": 1, "kurallar": liste], options: [.prettyPrinted, .sortedKeys]) {
                FileHandle.standardOutput.write(v + Data("\n".utf8))
            }
            return 0
        }
        if a.retKurallari.isEmpty { print("Bu Mac'te koşmayan komut yok.") }
        for (i, k) in a.retKurallari.enumerated() {
            print("\(i + 1). \(k.komut)" + (k.kok.map { "  [yalnız \($0)]" } ?? "  [her yerde]"))
            if !k.mesaj.isEmpty { print("   \(k.mesaj)") }
        }
        return 0
    case "ekle":
        let kok = secenek("--proje").map { (($0 as NSString).expandingTildeInPath as NSString).standardizingPath }
        let mesaj = secenek("--mesaj") ?? ""
        let komut = kalan.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !komut.isEmpty else {
            hata("kullanım: headroom kural ekle <komut> [--proje <klasör>] [--mesaj <metin>]")
            return 2
        }
        let k = RetKurali(komut: komut, kok: kok, mesaj: mesaj)
        a.retKurallari.removeAll { $0.id == k.id }
        a.retKurallari.append(k)
        a.kaydet()
        print("headroom: `\(komut)` bu Mac'te koşmayacak" + (kok.map { " (\($0) altında)" } ?? "") + ".")
        return 0
    case "sil":
        guard let hedef = kalan.first else { hata("kullanım: headroom kural sil <no|komut>"); return 2 }
        let once = a.retKurallari.count
        if let n = Int(hedef), n >= 1, n <= once {
            a.retKurallari.remove(at: n - 1)
        } else {
            a.retKurallari.removeAll { $0.komut == kalan.joined(separator: " ") }
        }
        guard a.retKurallari.count < once else { hata("headroom: \(hedef) diye kural yok."); return 1 }
        a.kaydet()
        print("headroom: kural silindi.")
        return 0
    default:
        hata("kullanım: headroom kural [listele|ekle|sil] …")
        return 2
    }
}
