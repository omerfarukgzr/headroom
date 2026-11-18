import Foundation

/// Faz 3: "şüpheli" bitiş (`BitisTuru.supheli`). Çıkış kodu 0 ama iş bellek sıkışması sürerken bitti ve tepe ayak izi
/// başlarkenki bütçeyi aştı. 17 Kas 2026 olayı: `vue-tsc --noEmit 2>&1 | grep -v …` içinde vue-tsc SIGTERM ile öldü,
/// `grep` 0 döndü, `$?` 0 oldu; bitiş başarı diye yazıldı, ajana hiçbir şey gitmedi. Kabuk anlamına dokunulmaz
/// (`pipefail` eklenmez), çıkış kodu değiştirilmez; yalnız kayıt ve ajana giden olgu cümlesi değişir.
extension Bitis {
    /// Komut boru hattı içeriyorsa son öğesinin komut adı (`grep`, `tail`); içermiyorsa nil. Tırnak içi ve heredoc
    /// sayılmaz, `||` boru değildir. Saf.
    public static func boruHattiSonu(_ komut: String) -> String? {
        let tara = Siniflandirici.sadeKabuk(komut)
        guard let re = try? NSRegularExpression(pattern: #"(?<!\|)\|(?!\|)&?\s*([^\s|;&()]+)"#) else { return nil }
        let ns = tara as NSString
        guard let son = re.matches(in: tara, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        return (ns.substring(with: son.range(at: 1)) as NSString).lastPathComponent
    }

    /// Şüpheli bitişte stderr'e yazılan olgu cümleleri. Emir kipi yok. Saf.
    public static func supheliMesaji(_ g: BellekMesajiGirdisi, komut: String, ayar: Ayarlar, simdi: Double) -> String {
        var satirlar = [
            "headroom: \(g.fis) bellek sıkışması sürerken bitti (çıkış kodu \(g.cikis.map(String.init) ?? "?"), \(Bicim.sure(g.sure)) sonra). "
                + "Tepe ayak izi \(g.tepeMB.map(Bicim.mb) ?? "ölçülemedi"), başlarkenki bütçe \(Bicim.mb(g.butceMB)); "
                + "şu an \(Bicim.mb(g.bosMB)) yer var (çalışma odası \(Bicim.mb(g.odaMB))).",
        ]
        // Tepe tahminin çok üstündeyse sıkışmayı iş kendisi üretmiştir (18 Kas 2026: A255, A260).
        if kendisiSisti(g) {
            satirlar.append(sismeCumlesi(tahminMB: g.tahminMB, tepeMB: g.tepeMB))
        }
        if let son = boruHattiSonu(komut) {
            satirlar.append("Komut bir boru hattı: çıkış kodu son komuta (\(son)) aittir ve asıl aracın nasıl bittiğini göstermez; "
                + "asıl araç bellek baskısında sonlandırılmış olabilir.")
        } else {
            satirlar.append("Çıkış kodu 0, ama iş bu bellek baskısında sonlandırılmış ya da yarım kalmış olabilir.")
        }
        satirlar.append("Sonuç tamamlanmış sayılmaz; çıktı yarım olabilir. Kuyruk bu koşuyu bellek kaynaklı sayar, "
            + "aynı komutun sonraki denemesine \(Bicim.mb(g.sonrakiTahminMB)) ayırır.")
        if let s = g.soguma {
            satirlar.append("Aynı komut son \(Bicim.sure(Double(ayar.sogumaPenceresi))) içinde \(s.bitisler.count) kez bellek yüzünden "
                + "bitti; sonraki deneme \(Bicim.sure(s.son - simdi)) soğuma bekler. Kullanıcı `headroom baslat <bilet>` ile kaldırabilir.")
        }
        return satirlar.joined(separator: "\n")
    }
}
