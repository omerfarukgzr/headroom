import Darwin
import Foundation

public struct Kapi: Equatable, Sendable {
    public var acik: Bool
    public var neden: String
    public init(acik: Bool, neden: String = "") {
        self.acik = acik
        self.neden = neden
    }
}

public enum Seviye: Sendable { case rahat, yogun, dolu }

/// Makinenin anlık durumu: işlemci, bellek, çalışma odası, sıkışma. `Olcer` üretir.
public struct Makine: Sendable {
    /// Bütün çekirdeklerin ortalama doluluğu (user + system + nice), 0–100. Yalnız gösterim; kısa sıçramalar yumuşatılmıştır.
    public var islemci = 0.0
    /// Kullanıcı payı (user + nice), 0–100. İşlemci kapısı buna bakar.
    public var islemciKullanici = 0.0
    /// Çekirdek (system) payı, 0–100. Bellek sıkışmasında şişer; kapıya girmez.
    public var islemciSistem = 0.0
    /// Çekirdek çekirdek doluluk, 0–100. Önce hızlı çekirdekler, sonra tasarruflular.
    public var cekirdekler: [Double] = []
    /// Hızlı (performans) çekirdek sayısı; `cekirdekler`in ilk bu kadarı hızlıdır.
    public var hizliSayisi = 0
    /// Uygulamaların tuttuğu bellek (uygulama + sistemin kilitlediği).
    public var uygulama: UInt64 = 0
    public var sikistirilmis: UInt64 = 0
    public var ram: UInt64 = 0
    public var swapKullanilan: UInt64 = 0
    public var swapToplam: UInt64 = 0
    public var yuk1 = 0.0
    /// Canlı çalışma odası: sıkıştırılmamış, kilitlenmemiş RAM (active + inactive + free + speculative).
    /// `kern.memorystatus_level × RAM` ile aynı sayıdır. Kuyruk dışı büyüyen iş başkalarını sıkıştırıcıya ittikçe küçülür.
    public var oda: UInt64 = 0
    /// Çekirdeğin bellek basıncı seviyesi: 1 normal, 2 uyarı, 4 kritik. Bu makinede olağan değer 2'dir.
    public var basinc = 0
    /// Sıkışma (thrashing) kapısının durumu ve son hızlar.
    public var sikisma = SikismaDurumu()

    public init() {}

    public var cekirdek: Int { max(1, cekirdekler.count) }
    public var kullanilan: UInt64 { uygulama + sikistirilmis }
    public var bos: UInt64 { ram > kullanilan ? ram - kullanilan : 0 }
    public var ramMB: Int { Int(ram / 1_048_576) }
    public var odaMB: Int {
        if let s = Makine.sahte("SAHTE_ODA") { return Int(s) }
        return Int(oda / 1_048_576)
    }
    /// Bellek doluluğu, 0–100 (uygulamalar + sıkıştırılmış). Yalnız gösterim.
    public var bellekDolu: Int {
        if let sahte = Makine.sahte("SAHTE_BELLEK") { return Int(sahte) }
        return ram > 0 ? Int((Double(kullanilan) / Double(ram) * 100).rounded()) : 0
    }

    /// `HEADROOM_<ad>` (yoksa `SIRA_<ad>`) ortam değişkeninin sayı değeri; testler makineyi böyle sahteler.
    static func sahte(_ ad: String) -> Double? {
        Ortam.deger(ad).flatMap(Double.init)
    }

    /// Tek seferlik okuma; işlemci yüzdesi için çeyrek saniye bekler.
    public static func oku() -> Makine { Olcer().oku() }

    /// Kabul kararının girdisi.
    public var kabulOlcumu: KabulOlcumu {
        KabulOlcumu(odaMB: odaMB, ramMB: ramMB, islemciKullanici: islemciKullanici, sikisma: sikisma, basinc: basinc)
    }

    /// Makinenin kendisi yeni iş alabilir mi (bellek bütçesi hariç: o işin tahminine bağlıdır, `Kuyruk.karar` bakar).
    public func kapi(_ a: Ayarlar) -> Kapi {
        if basinc >= 4 { return Kapi(acik: false, neden: "çekirdeğin bellek basıncı kritik seviyede") }
        if sikisma.sikisiyor { return Kapi(acik: false, neden: sikisma.aciklama(a, simdi: sikisma.guncelleme)) }
        if islemciKullanici >= Double(a.islemciEsigi) {
            return Kapi(acik: false, neden: "işlemcinin kullanıcı payı %\(Int(islemciKullanici.rounded())) (sınır %\(a.islemciEsigi))")
        }
        return Kapi(acik: true)
    }

    public func seviye(_ a: Ayarlar) -> Seviye {
        if !kapi(a).acik { return .dolu }
        if islemciKullanici >= Double(a.islemciEsigi) * 0.7 || (ram > 0 && odaMB * 4 < ramMB) { return .yogun }
        return .rahat
    }
}

/// İşlemci yüzdesi iki okuma arasındaki farktan çıkar; bu yüzden ölçen nesne önceki okumayı tutar.
public final class Olcer {
    private var onceki: [[UInt32]] = []
    private var yumusak: (toplam: Double, kullanici: Double, sistem: Double)?
    private let hizli: Int
    private let tasarruflu: Int
    /// Okunan sanal bellek sayaçlarını ortak depoya yazıp sıkışma durumunu ilerletir.
    public var depoyaYaz = true
    /// Makine kilidi için en çok bekleme (sn). Uygulamanın ana thread'i 0 verir: kilit doluysa dosyadaki durumu okur.
    public var depoKilitBekleme = MakineDeposu.kilitBekleme

    public init() {
        hizli = Int(Olcer.sayi("hw.perflevel0.logicalcpu") ?? 0)
        tasarruflu = Int(Olcer.sayi("hw.perflevel1.logicalcpu") ?? 0)
    }

    public func oku(ayar: Ayarlar? = nil) -> Makine {
        var m = Makine()
        if onceki.isEmpty {
            onceki = Olcer.tikler()
            usleep(250_000)
        }
        let simdi = Olcer.tikler()
        var yuzdeler: [Double] = []
        var dolu = 0.0, kullanici = 0.0, sistem = 0.0, toplam = 0.0
        for (i, c) in simdi.enumerated() where i < onceki.count {
            let e = onceki[i]
            let k = Double(c[0] &- e[0]) + Double(c[3] &- e[3])
            let s = Double(c[1] &- e[1])
            let hepsi = k + s + Double(c[2] &- e[2])
            yuzdeler.append(hepsi > 0 ? (k + s) / hepsi * 100 : 0)
            dolu += k + s
            kullanici += k
            sistem += s
            toplam += hepsi
        }
        onceki = simdi
        let anlik = toplam > 0 ? (dolu / toplam * 100, kullanici / toplam * 100, sistem / toplam * 100) : (0, 0, 0)
        // Tek saniyelik sıçrama kapıyı kapatmasın: önceki değerle harmanlanır.
        let y = yumusak.map { ($0.toplam * 0.5 + anlik.0 * 0.5, $0.kullanici * 0.5 + anlik.1 * 0.5, $0.sistem * 0.5 + anlik.2 * 0.5) }
            ?? anlik
        yumusak = y
        let sahte = Makine.sahte("SAHTE_ISLEMCI")
        m.islemci = sahte ?? y.0
        m.islemciKullanici = sahte ?? y.1
        m.islemciSistem = sahte.map { _ in 0 } ?? y.2
        // Apple Silicon'da çekirdek dizisi tasarruflularla başlar; ekranda hızlılar önde gösterilir.
        if hizli > 0, hizli + tasarruflu == yuzdeler.count {
            m.cekirdekler = Array(yuzdeler[tasarruflu...]) + Array(yuzdeler[..<tasarruflu])
            m.hizliSayisi = hizli
        } else {
            m.cekirdekler = yuzdeler
            m.hizliSayisi = yuzdeler.count
        }

        m.ram = UInt64(Olcer.sayi("hw.memsize") ?? 0)
        let an = Date().timeIntervalSince1970
        var vm: VmOrnek?
        if let st = Olcer.vmIstatistik() {
            let sayfa = UInt64(vm_kernel_page_size)
            let ic = UInt64(st.internal_page_count)
            let bosaltilabilir = UInt64(st.purgeable_count)
            m.uygulama = ((ic > bosaltilabilir ? ic - bosaltilabilir : 0) + UInt64(st.wire_count)) * sayfa
            m.sikistirilmis = UInt64(st.compressor_page_count) * sayfa
            m.oda = (UInt64(st.active_count) + UInt64(st.inactive_count) + UInt64(st.free_count)
                + UInt64(st.speculative_count)) * sayfa
            vm = VmOrnek(zaman: an, swapin: st.swapins, swapout: st.swapouts, decomp: st.decompressions, comp: st.compressions)
        }
        var swap = xsw_usage()
        var boyut = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &boyut, nil, 0) == 0 {
            m.swapKullanilan = swap.xsu_used
            m.swapToplam = swap.xsu_total
        }
        var yuk = [Double](repeating: 0, count: 3)
        if getloadavg(&yuk, 3) >= 1 { m.yuk1 = yuk[0] }
        if let y = Makine.sahte("SAHTE_YUK") { m.yuk1 = y }
        m.basinc = Makine.sahte("SAHTE_BASINC").map { Int($0) } ?? Int(Olcer.sayi32("kern.memorystatus_vm_pressure_level") ?? 0)
        if let vm {
            let a = ayar ?? Ayarlar.oku()
            m.sikisma = depoyaYaz
                ? MakineDeposu.guncelle(vm, ayar: a, ek: ["odaMB": m.odaMB, "basinc": m.basinc,
                                                         "kullanici": Int(m.islemciKullanici.rounded()),
                                                         "sistem": Int(m.islemciSistem.rounded())],
                                          bekleme: depoKilitBekleme)
                : MakineDeposu.oku(simdi: an)
        }
        return m
    }

    /// İşlemci ölçmeden yalnız sanal bellek sayaçları ve çalışma odası (gözcü süreç bunu kullanır; beklemesi yoktur).
    public static func vmOrnek() -> (ornek: VmOrnek, odaMB: Int)? {
        guard let st = vmIstatistik() else { return nil }
        let oda = (UInt64(st.active_count) + UInt64(st.inactive_count) + UInt64(st.free_count) + UInt64(st.speculative_count))
            * UInt64(vm_kernel_page_size)
        return (VmOrnek(zaman: Date().timeIntervalSince1970, swapin: st.swapins, swapout: st.swapouts,
                        decomp: st.decompressions, comp: st.compressions), Int(oda / 1_048_576))
    }

    /// Çekirdeğin bellek basıncı (1/2/4); sahte değer `HEADROOM_SAHTE_BASINC`.
    public static func basinc() -> Int {
        Makine.sahte("SAHTE_BASINC").map { Int($0) } ?? Int(sayi32("kern.memorystatus_vm_pressure_level") ?? 0)
    }

    /// İşlemci ölçmeden çalışma odası (MB) ve RAM; sahte değer `HEADROOM_SAHTE_ODA` (testler).
    public static func hizliKabulOlcumu() -> KabulOlcumu {
        let ram = Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)
        let oda = Makine.sahte("SAHTE_ODA").map { Int($0) } ?? vmOrnek()?.odaMB ?? 0
        return KabulOlcumu(odaMB: oda, ramMB: ram, islemciKullanici: 0, sikisma: SikismaDurumu(), basinc: 1)
    }

    static func vmIstatistik() -> vm_statistics64? {
        var st = vm_statistics64()
        var adet = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let tamam = withUnsafeMutablePointer(to: &st) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(adet)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &adet)
            }
        } == KERN_SUCCESS
        return tamam ? st : nil
    }

    /// Çekirdek başına [kullanıcı, sistem, boşta, düşük öncelik] sayaçları.
    static func tikler() -> [[UInt32]] {
        var adet: natural_t = 0
        var bilgi: processor_info_array_t?
        var bilgiAdet: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &adet, &bilgi, &bilgiAdet) == KERN_SUCCESS,
              let b = bilgi else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: b)),
                          vm_size_t(Int(bilgiAdet) * MemoryLayout<integer_t>.stride))
        }
        var sonuc: [[UInt32]] = []
        for i in 0..<Int(adet) {
            let t = Int(CPU_STATE_MAX) * i
            sonuc.append([UInt32(bitPattern: b[t + Int(CPU_STATE_USER)]), UInt32(bitPattern: b[t + Int(CPU_STATE_SYSTEM)]),
                          UInt32(bitPattern: b[t + Int(CPU_STATE_IDLE)]), UInt32(bitPattern: b[t + Int(CPU_STATE_NICE)])])
        }
        return sonuc
    }

    static func sayi(_ ad: String) -> Int64? {
        var deger: Int64 = 0
        var boyut = MemoryLayout<Int64>.size
        return sysctlbyname(ad, &deger, &boyut, nil, 0) == 0 ? deger : nil
    }

    static func sayi32(_ ad: String) -> Int32? {
        var deger: Int32 = 0
        var boyut = MemoryLayout<Int32>.size
        return sysctlbyname(ad, &deger, &boyut, nil, 0) == 0 ? deger : nil
    }
}
