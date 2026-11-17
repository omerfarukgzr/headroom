import Darwin
import Foundation

public struct Surec: Sendable {
    public var pid: Int32
    public var ppid: Int32
    public var ad: String
    public var yol: String
    /// Sürecin başından beri harcadığı işlemci süresi (ns). Başka kullanıcının süreçlerinde 0.
    public var cpuNs: UInt64
    /// Gerçek bellek ayak izi; swap'a itilmiş kısım dahil. `ps` RSS bunu göstermez.
    public var bellek: UInt64
    public var baslangic: Double
    /// Sürecin sahibi (gerçek kullanıcı kimliği). Eski çağıranlar için varsayılan 0.
    public var uid: UInt32 = 0
}

public enum Surecler {
    public static func canli(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    /// Tek sürecin ebeveyni ve başlangıç zamanı.
    public static func bilgi(_ pid: Int32) -> (ppid: Int32, baslangic: Double)? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var kp = kinfo_proc()
        var boyut = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &kp, &boyut, nil, 0) == 0, boyut > 0, kp.kp_proc.p_pid == pid else { return nil }
        let t = kp.kp_proc.p_un.__p_starttime
        return (kp.kp_eproc.e_ppid, Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }

    /// Sürecin denetim terminali ("ttys016"); yoksa nil.
    public static func tty(_ pid: Int32) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var kp = kinfo_proc()
        var boyut = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &kp, &boyut, nil, 0) == 0, boyut > 0, kp.kp_proc.p_pid == pid else { return nil }
        let dev = kp.kp_eproc.e_tdev
        guard dev != -1, let ad = devname(dev, S_IFCHR) else { return nil }
        let s = String(cString: ad)
        return s.isEmpty || s == "??" ? nil : s
    }

    /// Süreç bitmiş ama ebeveyni henüz toplamamış mı? `kill(pid, 0)` zombide de başarılı döner.
    public static func zombi(_ pid: Int32) -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var kp = kinfo_proc()
        var boyut = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &kp, &boyut, nil, 0) == 0, boyut > 0, kp.kp_proc.p_pid == pid else { return false }
        return kp.kp_proc.p_stat == SZOMB
    }

    /// Bilet sahibi hâlâ aynı süreç mi? PID yeniden kullanılmış olabilir, başlangıç zamanı da tutmalı.
    /// Zombi sahip bitmiş sayılır.
    public static func ayniSurec(_ pid: Int32, baslangic: Double?) -> Bool {
        guard canli(pid), !zombi(pid) else { return false }
        guard let beklenen = baslangic, let b = bilgi(pid) else { return true }
        return abs(b.baslangic - beklenen) < 2
    }

    public static func atalar(_ pid: Int32) -> [Int32] {
        var sonuc: [Int32] = []
        var p = pid
        while p > 1, sonuc.count < 40, let b = bilgi(p) {
            sonuc.append(b.ppid)
            p = b.ppid
        }
        return sonuc
    }

    private static let zamanTabani: (UInt64, UInt64) = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return (UInt64(max(1, t.numer)), UInt64(max(1, t.denom)))
    }()

    public static func hepsi() -> [Int32: Surec] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var boyut = 0
        guard sysctl(&mib, 3, nil, &boyut, nil, 0) == 0 else { return [:] }
        boyut += boyut / 8
        let kapasite = boyut / MemoryLayout<kinfo_proc>.stride
        var liste = [kinfo_proc](repeating: kinfo_proc(), count: kapasite)
        guard sysctl(&mib, 3, &liste, &boyut, nil, 0) == 0 else { return [:] }
        let adet = min(kapasite, boyut / MemoryLayout<kinfo_proc>.stride)

        var sonuc: [Int32: Surec] = [:]
        sonuc.reserveCapacity(adet)
        var yolTampon = [CChar](repeating: 0, count: 4096)
        for kp in liste.prefix(adet) {
            let pid = kp.kp_proc.p_pid
            guard pid > 0 else { continue }
            var comm = kp.kp_proc.p_comm
            let commBoyut = MemoryLayout.size(ofValue: comm)
            var ad = withUnsafePointer(to: &comm) {
                $0.withMemoryRebound(to: CChar.self, capacity: commBoyut) { String(cString: $0) }
            }
            var yol = ""
            if proc_pidpath(pid, &yolTampon, UInt32(yolTampon.count)) > 0 {
                yol = String(cString: yolTampon)
                // p_comm 16 karakterde kesilir ("Google Chrome He"), tam ad yoldan gelir.
                let son = (yol as NSString).lastPathComponent
                if !son.isEmpty { ad = son }
            }
            var ru = rusage_info_v4()
            var cpu: UInt64 = 0
            var bellek: UInt64 = 0
            let tamam = withUnsafeMutablePointer(to: &ru) { p in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            } == 0
            if tamam {
                cpu = (ru.ri_user_time + ru.ri_system_time) * zamanTabani.0 / zamanTabani.1
                bellek = ru.ri_phys_footprint
            }
            let t = kp.kp_proc.p_un.__p_starttime
            sonuc[pid] = Surec(pid: pid, ppid: kp.kp_eproc.e_ppid, ad: ad, yol: yol, cpuNs: cpu, bellek: bellek,
                               baslangic: Double(t.tv_sec), uid: kp.kp_eproc.e_ucred.cr_uid)
        }
        return sonuc
    }
}

// MARK: - Claude oturumları

public struct Oturum: Identifiable, Sendable {
    public var pid: Int32
    public var ad: String
    public var cwd: String
    public var durum: String
    /// Son etkinlik (epoch saniye).
    public var guncelleme: Double
    /// Adın kaynağı (`nameSource`): "user" (`claude --name`, yeniden adlandırma), "derived" (klasörden türetilmiş).
    public var adKaynagi: String? = nil
    /// Oturum kimliği (`sessionId`).
    public var kimlik: String? = nil
    public var id: Int32 { pid }

    public var klasor: String { (cwd as NSString).lastPathComponent }
}

public enum Oturumlar {
    /// Açık Claude oturumları, PID'e göre. Kaynak: ~/.claude/sessions/<pid>.json
    public static func oku() -> [Int32: Oturum] {
        var sonuc: [Int32: Oturum] = [:]
        let fm = FileManager.default
        guard let dosyalar = try? fm.contentsOfDirectory(atPath: Yollar.oturumlar.path) else { return [:] }
        for dosya in dosyalar where dosya.hasSuffix(".json") {
            guard let pid = Int32(dosya.dropLast(5)), Surecler.canli(pid),
                  let o = tek(pid) else { continue }
            sonuc[pid] = o
        }
        return sonuc
    }

    public static func tek(_ pid: Int32) -> Oturum? {
        let yol = Yollar.oturumlar.appendingPathComponent("\(pid).json")
        guard let veri = try? Data(contentsOf: yol),
              let j = try? JSONSerialization.jsonObject(with: veri) as? [String: Any] else { return nil }
        let ms = (j["updatedAt"] as? Double) ?? (j["startedAt"] as? Double) ?? 0
        return Oturum(pid: pid,
                      ad: (j["name"] as? String) ?? "oturum \(pid)",
                      cwd: (j["cwd"] as? String) ?? "",
                      durum: (j["status"] as? String) ?? "?",
                      guncelleme: ms / 1000,
                      adKaynagi: j["nameSource"] as? String,
                      kimlik: j["sessionId"] as? String)
    }

    /// Verilen sürecin bağlı olduğu Claude oturumu (kendisi ya da atalarından biri).
    public static func sahibi(_ pid: Int32) -> Oturum? {
        for p in [pid] + Surecler.atalar(pid) {
            if FileManager.default.fileExists(atPath: Yollar.oturumlar.appendingPathComponent("\(p).json").path),
               let o = tek(p) { return o }
        }
        return nil
    }
}

// MARK: - Kim yoruyor

public enum GrupTuru: Sendable { case claude, simulator, uygulama, diger }

/// Aynı sahibe bağlı süreçlerin toplamı: bir Claude oturumu ve başlattığı her şey, bir uygulama
/// ve yardımcıları, iOS Simülatörü.
public struct Grup: Identifiable, Sendable {
    public var id: String
    public var ad: String
    public var tur: GrupTuru
    /// Tek çekirdek = 100.
    public var cpu: Double
    public var bellek: UInt64
    public var adet: Int
    public var ayrinti: String
    public var kokPid: Int32

    public init(id: String, ad: String, tur: GrupTuru, cpu: Double, bellek: UInt64, adet: Int, ayrinti: String, kokPid: Int32) {
        self.id = id
        self.ad = ad
        self.tur = tur
        self.cpu = cpu
        self.bellek = bellek
        self.adet = adet
        self.ayrinti = ayrinti
        self.kokPid = kokPid
    }
}

public enum Gruplama {
    static func uygulamaAdi(_ yol: String) -> String? {
        for parca in yol.split(separator: "/") where parca.hasSuffix(".app") {
            return String(parca.dropLast(4))
        }
        return nil
    }

    static func tarayiciMi(_ s: Surec) -> Bool {
        if s.ad.contains("Helper") { return false }
        return s.ad == "Google Chrome" || s.ad == "Chromium" || s.ad == "Google Chrome for Testing"
            || s.ad.hasPrefix("chrome-headless-shell") || s.ad == "chrome"
    }

    /// İki örnek arasındaki işlemci farkından yüzde çıkarır ve süreçleri sahibine göre toplar.
    public static func grupla(onceki: [Int32: Surec], simdiki: [Int32: Surec], gecen: Double,
                              oturumlar: [Int32: Oturum], makine: Makine) -> [Grup] {
        struct Kok { var id: String; var ad: String; var tur: GrupTuru; var pid: Int32 }
        var bellek: [Int32: Kok] = [:]

        func kok(_ pid: Int32, _ derinlik: Int) -> Kok {
            if let k = bellek[pid] { return k }
            guard let s = simdiki[pid] else { return Kok(id: "pid-\(pid)", ad: "?", tur: .diger, pid: pid) }
            let sonuc: Kok
            if let o = oturumlar[pid] {
                sonuc = Kok(id: "claude-\(pid)", ad: o.ad, tur: .claude, pid: pid)
            } else if s.ad == "launchd_sim" {
                sonuc = Kok(id: "simulator", ad: "iOS Simülatörü", tur: .simulator, pid: pid)
            } else if s.ppid <= 1 || derinlik > 40 || simdiki[s.ppid] == nil {
                if let app = uygulamaAdi(s.yol) {
                    sonuc = Kok(id: "app-\(app)", ad: app, tur: .uygulama, pid: pid)
                } else {
                    sonuc = Kok(id: "ad-\(s.ad)", ad: s.ad, tur: .diger, pid: pid)
                }
            } else {
                sonuc = kok(s.ppid, derinlik + 1)
            }
            bellek[pid] = sonuc
            return sonuc
        }

        struct Toplam {
            var kok: Kok
            var cpu = 0.0
            var bellek: UInt64 = 0
            var adet = 0
            var tarayici = 0
            var enYogun: (ad: String, cpu: Double)?
        }
        var toplamlar: [String: Toplam] = [:]
        let sure = max(0.2, gecen) * 1_000_000_000

        for (pid, s) in simdiki {
            let k = kok(pid, 0)
            var t = toplamlar[k.id] ?? Toplam(kok: k)
            var yuzde = 0.0
            if let e = onceki[pid], s.cpuNs >= e.cpuNs, e.baslangic == s.baslangic {
                yuzde = Double(s.cpuNs - e.cpuNs) / sure * 100
            }
            t.cpu += yuzde
            t.bellek += s.bellek
            t.adet += 1
            if tarayiciMi(s) { t.tarayici += 1 }
            if pid != k.pid, yuzde > (t.enYogun?.cpu ?? 5) { t.enYogun = (s.ad, yuzde) }
            toplamlar[k.id] = t
        }

        let ram = Double(max(1, makine.ram))
        let cekirdek = Double(max(1, makine.cekirdek)) * 100
        return toplamlar.values.map { t in
            var parcalar: [String] = []
            switch t.kok.tur {
            case .claude:
                if let o = oturumlar[t.kok.pid], !o.klasor.isEmpty, !o.ad.hasPrefix(o.klasor) { parcalar.append(o.klasor) }
                if t.tarayici > 0 { parcalar.append("\(t.tarayici) tarayıcı") }
                if let e = t.enYogun, !e.ad.contains("Helper") { parcalar.append(e.ad) }
                if parcalar.isEmpty { parcalar.append("Claude oturumu") }
            default:
                parcalar.append("\(t.adet) süreç")
            }
            return Grup(id: t.kok.id, ad: t.kok.ad, tur: t.kok.tur, cpu: t.cpu, bellek: t.bellek, adet: t.adet,
                        ayrinti: parcalar.joined(separator: " · "), kokPid: t.kok.pid)
        }
        .sorted { ($0.cpu / cekirdek + Double($0.bellek) / ram) > ($1.cpu / cekirdek + Double($1.bellek) / ram) }
    }
}
