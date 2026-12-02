import Darwin
import Foundation

/// Süreç ağacının bellek ayak izi ve kuyruk dışı ağır işler. `Surecler.hepsi()`'den hafiftir: yol ve işlemci okumaz.
public enum AgacOlcum {
    /// Bütün süreçlerin pid → ppid eşlemesi (tek sysctl).
    public static func ebeveynler() -> [Int32: Int32] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var boyut = 0
        guard sysctl(&mib, 3, nil, &boyut, nil, 0) == 0 else { return [:] }
        boyut += boyut / 8
        let kapasite = boyut / MemoryLayout<kinfo_proc>.stride
        var liste = [kinfo_proc](repeating: kinfo_proc(), count: kapasite)
        guard sysctl(&mib, 3, &liste, &boyut, nil, 0) == 0 else { return [:] }
        var sonuc: [Int32: Int32] = [:]
        for kp in liste.prefix(min(kapasite, boyut / MemoryLayout<kinfo_proc>.stride)) where kp.kp_proc.p_pid > 0 {
            sonuc[kp.kp_proc.p_pid] = kp.kp_eproc.e_ppid
        }
        return sonuc
    }

    /// `kok` ve bütün torunları.
    public static func torunlar(_ kok: Int32, ebeveyn: [Int32: Int32]) -> [Int32] {
        var cocuklar: [Int32: [Int32]] = [:]
        for (p, e) in ebeveyn { cocuklar[e, default: []].append(p) }
        var sonuc: [Int32] = []
        var sira = [kok]
        while let p = sira.popLast(), sonuc.count < 5000 {
            sonuc.append(p)
            sira.append(contentsOf: cocuklar[p] ?? [])
        }
        return sonuc
    }

    /// Sürecin gerçek ayak izi (`ri_phys_footprint`): sıkıştırılmış ve swap'teki kısım dahil. RSS bunu göstermez.
    public static func ayakIzi(_ pid: Int32) -> UInt64 {
        var ru = rusage_info_v4()
        let tamam = withUnsafeMutablePointer(to: &ru) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        } == 0
        return tamam ? ru.ri_phys_footprint : 0
    }

    /// Ağacın toplam ayak izi (bayt) ve süreç sayısı. Sahte değer: `HEADROOM_SAHTE_AYAKIZI` (MB).
    public static func agacAyakIzi(_ kok: Int32) -> (bayt: UInt64, adet: Int) {
        if let s = Makine.sahte("SAHTE_AYAKIZI") { return (UInt64(s * 1_048_576), 1) }
        let liste = torunlar(kok, ebeveyn: ebeveynler())
        return (liste.reduce(0) { $0 + ayakIzi($1) }, liste.count)
    }

    /// Sürecin komut satırı (`KERN_PROCARGS2`); başka kullanıcının sürecinde nil.
    public static func argumanlar(_ pid: Int32) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var boyut = 0
        guard sysctl(&mib, 3, nil, &boyut, nil, 0) == 0, boyut > 4 else { return nil }
        var tampon = [UInt8](repeating: 0, count: boyut)
        guard sysctl(&mib, 3, &tampon, &boyut, nil, 0) == 0, boyut > 4 else { return nil }
        let argc = Int(tampon.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = 4
        while i < boyut, tampon[i] != 0 { i += 1 }   // yürütülebilir yol
        while i < boyut, tampon[i] == 0 { i += 1 }
        var sonuc: [String] = []
        while sonuc.count < argc, i < boyut {
            let bas = i
            while i < boyut, tampon[i] != 0 { i += 1 }
            sonuc.append(String(decoding: tampon[bas..<i], as: UTF8.self))
            i += 1
        }
        return sonuc
    }
}

/// Kuyruktan geçmeden koşan, bilinen ağır bir iş.
public struct DisIs: Sendable, Equatable {
    public var pid: Int32
    public var ad: String
    public var komut: String
    /// Ağacının toplam ayak izi (bayt).
    public var bellek: UInt64
    public var baslangic: Double

    public init(pid: Int32, ad: String, komut: String, bellek: UInt64, baslangic: Double) {
        self.pid = pid
        self.ad = ad
        self.komut = komut
        self.bellek = bellek
        self.baslangic = baslangic
    }
}

public enum KuyrukDisi {
    static let agirAdlar: Set<String> = ["swift-build", "xcodebuild", "cargo", "rustc", "golangci-lint", "gotestsum",
                                         "vue-tsc", "tsc", "vitest", "jest", "eslint", "pytest", "tart",
                                         "flutter_tester"]
    static let nodeDeseni = #"vue-tsc|typescript/bin/tsc|/tsc\b|vitest|jest|eslint|playwright|puppeteer"#

    /// Bilinen ağır süreçlerden hiçbir koşan biletin ağacında olmayanlar. Her ağacın yalnız en üstteki ağır süreci
    /// listelenir, belleği bütün ağacın toplamıdır. Pahalıdır (bütün süreçleri gezer); `headroom durum` ve uygulama çağırır.
    public static func bul(kosanlar: [Bilet], enAzBayt: UInt64 = 0, surecler hazir: [Int32: Surec]? = nil) -> [DisIs] {
        let surecler = hazir ?? Surecler.hepsi()
        var ebeveyn: [Int32: Int32] = [:]
        for (p, s) in surecler { ebeveyn[p] = s.ppid }
        var kuyrukta = Set<Int32>()
        for b in kosanlar {
            if let p = b.sahipPid { kuyrukta.formUnion(AgacOlcum.torunlar(p, ebeveyn: ebeveyn)) }
        }
        var adaylar: [Int32: String] = [:]
        for (p, s) in surecler where !kuyrukta.contains(p) {
            if agirAdlar.contains(s.ad) || s.ad.hasSuffix(".test") {
                adaylar[p] = (AgacOlcum.argumanlar(p) ?? [s.ad]).joined(separator: " ")
            } else if s.ad == "node" || s.ad == "go", let arg = AgacOlcum.argumanlar(p) {
                let satir = arg.joined(separator: " ")
                if s.ad == "node", satir.range(of: nodeDeseni, options: .regularExpression) != nil { adaylar[p] = satir }
                if s.ad == "go", arg.count > 1, ["test", "build", "vet"].contains(arg[1]) { adaylar[p] = satir }
            }
        }
        var sonuc: [DisIs] = []
        for (p, komut) in adaylar {
            // Atalarından biri de adaysa onun altında sayılır.
            var a = ebeveyn[p] ?? 1
            var ustte = false
            var derinlik = 0
            while a > 1, derinlik < 40 {
                if adaylar[a] != nil { ustte = true; break }
                a = ebeveyn[a] ?? 1
                derinlik += 1
            }
            if ustte { continue }
            let toplam = AgacOlcum.torunlar(p, ebeveyn: ebeveyn).reduce(UInt64(0)) { $0 + (surecler[$1]?.bellek ?? 0) }
            guard toplam >= enAzBayt, let s = surecler[p] else { continue }
            sonuc.append(DisIs(pid: p, ad: s.ad, komut: komut.count > 120 ? String(komut.prefix(120)) + "…" : komut,
                               bellek: toplam, baslangic: s.baslangic))
        }
        return sonuc.sorted { $0.bellek > $1.bellek }
    }
}
