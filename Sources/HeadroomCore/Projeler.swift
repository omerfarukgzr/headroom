import Darwin
import Foundation

/// Bir projenin en büyük süreçlerinden biri.
public struct ProjeSureci: Equatable, Sendable {
    public var pid: Int32
    public var ad: String
    public var mb: Int
    public var komut: String
}

/// Klasör kökü (git deposu; worktree'ler ana depoya bağlı) başına toplam bellek ayak izi.
public struct ProjeOzeti: Equatable, Sendable {
    public var kok: String
    public var ad: String
    public var toplamMB: Int
    public var surecSayisi: Int
    public var enBuyukler: [ProjeSureci]
    /// O kökte çalışan Claude oturumlarının adları.
    public var oturumlar: [String]
    /// O kökte koşan kuyruk işlerinin fişleri.
    public var kuyrukIsleri: [String]
}

public enum Projeler {
    /// Sürecin çalışma klasörü (`PROC_PIDVNODEPATHINFO`); başka kullanıcının sürecinde nil.
    public static func cwd(_ pid: Int32) -> String? {
        var bilgi = proc_vnodepathinfo()
        let boyut = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &bilgi, boyut) == boyut else { return nil }
        let yol = withUnsafePointer(to: &bilgi.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return yol.isEmpty ? nil : yol
    }

    /// Klasörün bağlı olduğu git deposunun ana kökü (worktree ise ana depo). Depoda değilse nil.
    /// `onbellek` gezilen her klasörün sonucunu tutar; yüzlerce süreçte aynı klasörler bir kez gezilir.
    public static func depoKoku(_ klasor: String, onbellek: inout [String: String?]) -> String? {
        var yol = (klasor as NSString).standardizingPath
        var gezilen: [String] = []
        var sonuc: String?
        let fm = FileManager.default
        while yol.count > 1 {
            if let o = onbellek[yol] {
                sonuc = o
                break
            }
            gezilen.append(yol)
            let git = (yol as NSString).appendingPathComponent(".git")
            var klasorMu: ObjCBool = false
            if fm.fileExists(atPath: git, isDirectory: &klasorMu) {
                sonuc = yol
                if !klasorMu.boolValue, let ic = try? String(contentsOfFile: git, encoding: .utf8),
                   let r = ic.range(of: "gitdir:") {
                    let hedef = ic[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if let w = hedef.range(of: "/.git/worktrees/") {
                        sonuc = (String(hedef[..<w.lowerBound]) as NSString).standardizingPath
                    }
                }
                break
            }
            yol = (yol as NSString).deletingLastPathComponent
        }
        for g in gezilen { onbellek[g] = .some(sonuc) }
        return sonuc
    }

    /// Saf gruplama. Her süreç kendi klasörünün köküne, kökü yoksa en yakın atasının köküne yazılır (oturumun ya da
    /// sunucunun açtığı yardımcılar projeye sayılsın diye). Ev klasörü ve `/` kök sayılmaz.
    public static func grupla(surecler: [Int32: Surec], kendiKoku: [Int32: String], oturumlar: [Int32: Oturum] = [:],
                              kuyruk: [(pid: Int32, fis: String)] = [], komut: (Int32) -> String = { _ in "" },
                              enCok: Int = 3) -> [ProjeOzeti] {
        var bellek: [Int32: String?] = [:]
        func kok(_ pid: Int32, _ derinlik: Int) -> String? {
            if let k = bellek[pid] { return k }
            var sonuc = kendiKoku[pid]
            if sonuc == nil, derinlik < 40, let s = surecler[pid], s.ppid > 1, s.ppid != pid {
                sonuc = kok(s.ppid, derinlik + 1)
            }
            bellek[pid] = .some(sonuc)
            return sonuc
        }
        struct Toplam { var bayt: UInt64 = 0; var adet = 0; var surecler: [Surec] = [] }
        var toplamlar: [String: Toplam] = [:]
        for (pid, s) in surecler {
            guard let k = kok(pid, 0) else { continue }
            var t = toplamlar[k] ?? Toplam()
            t.bayt += s.bellek
            t.adet += 1
            t.surecler.append(s)
            toplamlar[k] = t
        }
        var oturumAdlari: [String: [String]] = [:]
        for (pid, o) in oturumlar { if let k = kok(pid, 0) { oturumAdlari[k, default: []].append(o.ad) } }
        var kuyrukFisleri: [String: [String]] = [:]
        for q in kuyruk { if let k = kok(q.pid, 0) { kuyrukFisleri[k, default: []].append(q.fis) } }
        return toplamlar.map { kok, t in
            let buyukler = t.surecler.sorted { $0.bellek == $1.bellek ? $0.pid < $1.pid : $0.bellek > $1.bellek }
                .prefix(enCok).map { ProjeSureci(pid: $0.pid, ad: $0.ad, mb: Int($0.bellek / 1_048_576), komut: komut($0.pid)) }
            return ProjeOzeti(kok: kok, ad: (kok as NSString).lastPathComponent, toplamMB: Int(t.bayt / 1_048_576),
                              surecSayisi: t.adet, enBuyukler: Array(buyukler), oturumlar: (oturumAdlari[kok] ?? []).sorted(),
                              kuyrukIsleri: (kuyrukFisleri[kok] ?? []).sorted())
        }
        .sorted { $0.toplamMB == $1.toplamMB ? $0.kok < $1.kok : $0.toplamMB > $1.toplamMB }
    }

    /// Makinedeki bütün süreçleri okuyup projelere böler. Yan etkisiz: hiçbir dosyaya yazmaz.
    public static func olc(kosanlar: [Bilet] = [], enCok: Int = 3) -> [ProjeOzeti] {
        let surecler = Surecler.hepsi()
        let ev = (NSHomeDirectory() as NSString).standardizingPath
        var onbellek: [String: String?] = [:]
        var kendi: [Int32: String] = [:]
        for pid in surecler.keys {
            guard let c = cwd(pid), c != "/", c != ev, let k = depoKoku(c, onbellek: &onbellek), k != ev else { continue }
            kendi[pid] = k
        }
        return grupla(surecler: surecler, kendiKoku: kendi, oturumlar: Oturumlar.oku(),
                      kuyruk: kosanlar.compactMap { b in b.sahipPid.map { ($0, b.fis) } },
                      komut: { pid in
                          let k = (AgacOlcum.argumanlar(pid) ?? []).joined(separator: " ")
                          return k.count > 120 ? String(k.prefix(120)) + "…" : k
                      }, enCok: enCok)
    }
}
