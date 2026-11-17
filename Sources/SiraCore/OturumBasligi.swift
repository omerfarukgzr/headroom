import Foundation

/// Oturum başlığının nereden geldiği. Günlükte ve `durum --json`'da `oturumBaslikKaynagi` olarak durur.
public enum BaslikKaynagi: String, Codable, Sendable {
    /// `claude --name <ad>` ya da kullanıcının verdiği ad (`~/.claude/sessions/<pid>.json`, `nameSource` "derived" değil).
    case ad
    /// Transcript'teki son `custom-title` girdisi.
    case ozelBaslik
    /// Transcript'teki son `ai-title` girdisi (Claude Code'un özetlediği başlık).
    case aiBaslik
    /// Klasörden türetilmiş ad ("omerfarukgezer-0b"; `nameSource` "derived").
    case turetilmis
}

/// İşin geldiği Claude oturumunu tanıtan bilgiler. Hepsi yalnız okunur; hiçbir yere yazılmaz.
public enum OturumBasligi {
    /// Saf seçim: kullanıcının verdiği ad > özel başlık > AI başlığı > türetilmiş ad. Boş metinler atlanır.
    public static func sec(oturum: Oturum?, ozelBaslik: String?, aiBaslik: String?) -> (baslik: String, kaynak: BaslikKaynagi)? {
        func dolu(_ s: String?) -> String? {
            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        if let o = oturum, o.adKaynagi != "derived", let a = dolu(o.ad), !a.hasPrefix("oturum ") { return (a, .ad) }
        if let b = dolu(ozelBaslik) { return (b, .ozelBaslik) }
        if let b = dolu(aiBaslik) { return (b, .aiBaslik) }
        if let a = dolu(oturum?.ad) { return (a, .turetilmis) }
        return nil
    }

    /// Transcript dosyasının son `pay` baytındaki son `custom-title` ve `ai-title` değerleri.
    /// Dosya büyük olabilir (MB'larca); yalnız sonu okunur.
    public static func transcriptBasliklari(_ yol: String, pay: UInt64 = 512 * 1024) -> (ozel: String?, ai: String?) {
        guard let h = FileHandle(forReadingAtPath: yol) else { return (nil, nil) }
        defer { try? h.close() }
        let boyut = h.seekToEndOfFile()
        h.seek(toFileOffset: boyut > pay ? boyut - pay : 0)
        return basliklar(String(decoding: h.readDataToEndOfFile(), as: UTF8.self))
    }

    /// Saf: JSONL metnindeki son özel ve AI başlığı.
    public static func basliklar(_ metin: String) -> (ozel: String?, ai: String?) {
        var ozel: String?
        var ai: String?
        for satir in metin.split(separator: "\n").reversed() {
            if ozel != nil && ai != nil { break }
            let ozelMi = ozel == nil && satir.contains("\"custom-title\"")
            let aiMi = ai == nil && satir.contains("\"ai-title\"")
            guard ozelMi || aiMi,
                  let j = try? JSONSerialization.jsonObject(with: Data(satir.utf8)) as? [String: Any] else { continue }
            if ozelMi, j["type"] as? String == "custom-title" { ozel = j["customTitle"] as? String }
            if aiMi, j["type"] as? String == "ai-title" { ai = j["aiTitle"] as? String }
        }
        return (ozel, ai)
    }

    /// Komutu koşan sürecin (`pid`) bağlı olduğu oturumun başlığı, kaynağı, süreç kimliği ve tty'si.
    public static func bul(pid: Int32, transcript: String?) -> OturumKaydi {
        let o = Oturumlar.sahibi(pid)
        let t: (ozel: String?, ai: String?) = transcript.map { transcriptBasliklari($0) } ?? (nil, nil)
        var k = OturumKaydi()
        if let s = sec(oturum: o, ozelBaslik: t.ozel, aiBaslik: t.ai) {
            k.baslik = s.baslik
            k.kaynak = s.kaynak
        }
        k.pid = o?.pid
        k.tty = o.flatMap { Surecler.tty($0.pid) }
        k.kimlik = o?.kimlik
        return k
    }
}

public struct OturumKaydi: Equatable, Sendable {
    public var baslik: String?
    public var kaynak: BaslikKaynagi?
    public var pid: Int32?
    public var tty: String?
    public var kimlik: String?
    public init() {}
}

extension Bilet {
    /// Oturum kaydını bilete işler (başlık değiştiyse yenisi yazılır; kimlik ve pid yalnız boşsa).
    public mutating func oturumIsle(_ k: OturumKaydi) {
        if let b = k.baslik {
            oturumBasligi = b
            oturumBaslikKaynagi = k.kaynak?.rawValue
        }
        if oturumPid == nil { oturumPid = k.pid }
        if tty == nil { tty = k.tty }
        if oturumKimlik.isEmpty, let i = k.kimlik { oturumKimlik = i }
    }
}
