import Darwin
import XCTest
@testable import HeadroomCore

/// Kuyruk dışı yakalama (2 Ara 2026): yük ölçümüyle yakalama, kapsam, duraklatma ve yer hesabı.
final class YakalamaTests: XCTestCase {
    let kok = KokKimligi(pid: 500, baslangic: 1)

    /// `sure` sn boyunca 3 sn arayla `cekirdek` çekirdek yiyen ağaç; ilk yakalandığı an (yoksa nil).
    func yakalanmaAni(cekirdek: Double, sure: Double, baslangicNs: UInt64 = 0) -> Double? {
        var y = Yakalayici()
        var ns = baslangicNs
        var t = 0.0
        while t <= sure {
            if !y.tur(kokler: [(kok, 100, ns)], zaman: t).isEmpty { return t }
            t += 3
            ns += UInt64(cekirdek * 3 * 1e9)
        }
        return nil
    }

    // MARK: Yakalama

    func testUzunSureCokCekirdekYiyenYakalanir() {
        // 2 çekirdek, 60 sn: 20 sn dolunca yakalanır, daha önce değil.
        let an = yakalanmaAni(cekirdek: 2, sure: 60)
        XCTAssertNotNil(an)
        XCTAssertGreaterThanOrEqual(an ?? 0, Yakalama.pencere)
        XCTAssertLessThanOrEqual(an ?? 0, Yakalama.pencere + 3)
        // Yakalanmadan önce harcanmış süre (ağaç önceden koşuyordu) pencereyi kısaltmaz.
        XCTAssertGreaterThanOrEqual(yakalanmaAni(cekirdek: 2, sure: 60, baslangicNs: 500_000_000_000) ?? 0, Yakalama.pencere)
    }

    func testEsikAltiYakalanmaz() {
        XCTAssertNil(yakalanmaAni(cekirdek: 1.2, sure: 120))
    }

    func testKisaPatlamaDokunulmaz() {
        // 3 sn'lik iş: ağaç kaybolur, hiç değerlendirilmez.
        var y = Yakalayici()
        XCTAssertTrue(y.tur(kokler: [(kok, 100, 0)], zaman: 0).isEmpty)
        XCTAssertTrue(y.tur(kokler: [(kok, 100, 24_000_000_000)], zaman: 3).isEmpty)
        XCTAssertTrue(y.tur(kokler: [], zaman: 6).isEmpty)
        XCTAssertTrue(y.gecmis.isEmpty, "biten ağacın geçmişi silinir")
        // 15 sn 4 çekirdek, sonra boşta: şu anki tur eşik altında, yakalanmaz.
        var y2 = Yakalayici()
        var ns: UInt64 = 0
        var yakalandi = false
        for i in 0...20 {
            let t = Double(i * 3)
            if t <= 15 { ns += i == 0 ? 0 : 12_000_000_000 }
            yakalandi = yakalandi || !y2.tur(kokler: [(kok, 100, ns)], zaman: t).isEmpty
        }
        XCTAssertFalse(yakalandi)
    }

    func testBirKezYakalanir() {
        var y = Yakalayici()
        var sayi = 0
        for i in 0...30 {
            sayi += y.tur(kokler: [(kok, 100, UInt64(i) * 6_000_000_000)], zaman: Double(i * 3)).count
        }
        XCTAssertEqual(sayi, 1)
    }

    func testKapsam() {
        let s: [Int32: YakalamaSureci] = [
            10: YakalamaSureci(pid: 10, ppid: 1, ad: "claude", baslangic: 0),
            11: YakalamaSureci(pid: 11, ppid: 10, ad: "zsh", baslangic: 0),     // Bash aracının kabuğu
            12: YakalamaSureci(pid: 12, ppid: 10, ad: "uv", baslangic: 0),      // MCP sunucusu: kabuk değil
            13: YakalamaSureci(pid: 13, ppid: 10, ad: "zsh", baslangic: 0),     // bileti olan kabuk
            20: YakalamaSureci(pid: 20, ppid: 1, ad: "zsh", baslangic: 0),      // launchd altında (nohup ile bırakılmış)
            21: YakalamaSureci(pid: 21, ppid: 30, ad: "zsh", baslangic: 0),     // terminalde elle açılmış
            30: YakalamaSureci(pid: 30, ppid: 1, ad: "Terminal", baslangic: 0),
            40: YakalamaSureci(pid: 40, ppid: 1, ad: "com.docker.backend", baslangic: 0),
        ]
        let kokler = Yakalayici.kokler(surecler: s, oturumlar: [10], biletli: [13])
        XCTAssertEqual(kokler.map(\.pid), [11])
    }

    func testKomutCikarma() {
        let satir = #"source /x/snapshot.sh 2>/dev/null || true && \builtin setopt NO_EQUALS 2>/dev/null || true && eval 'flutter test --coverage && echo '\''bitti'\''' < /dev/null && pwd -P >| /tmp/claude-1-cwd"#
        XCTAssertEqual(Yakalama.komut(kabukArgumanlari: ["/bin/zsh", "-c", satir]), "flutter test --coverage && echo 'bitti'")
        XCTAssertEqual(Yakalama.komut(kabukArgumanlari: ["/bin/zsh", "-c", "make all"]), "make all")
    }

    // MARK: Duraklatma

    func yakalanan(_ id: String = "y", sira: Double = 500) -> Bilet {
        var b = Bilet(id: id, sinif: "agir", komut: "flutter test", cwd: "/p", oturum: "o", oturumKimlik: "k", simdi: sira)
        b.durum = .kosuyor
        b.yakalandi = true
        b.baslama = 400
        b.no = 7
        b.gozcuSurum = Duraklatma.gozcuSurumu
        b.gozcuPid = 4242
        return b
    }

    func bekleyen(_ id: String = "w", sira: Double, tur: BeklemeTuru? = .kasma) -> Bilet {
        var b = Bilet(id: id, sinif: "agir", komut: "go test ./...", cwd: "/q", oturum: "o2", oturumKimlik: "k2", simdi: sira)
        b.durum = .bekliyor
        b.no = 3
        b.bekleTuru = tur?.rawValue
        return b
    }

    func duraklatilmis(_ b: Bilet, _ bas: Double) -> Bilet {
        var d = b
        d.duraklatma = DuraklatmaKaydi(baslangic: bas, neden: .kuyrukDisi, surecler: [DurdurulanSurec(pid: 1234, baslangic: 1)])
        return d
    }

    /// 8 çekirdekte eşik 12; `yuk` 20 kasıyor, 4 sakin. Varsayılan ayar: kendiliğinden (bellek) duraklatma kapalı.
    func karar(_ k: [Bilet], bekleyenler: [Bilet], yuk: Double, simdi: Double = 1000, ayar: Ayarlar = Ayarlar()) -> [DuraklatmaEylemi] {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari(swapin: 0, swapout: 0, decomp: 0, pencere: 10)
        s.guncelleme = simdi
        return Duraklatma.karar(DuraklatmaGirdisi(kosanlar: k, sikisma: s, basinc: 1, ayar: ayar, simdi: simdi,
                                                  bekleyenler: bekleyenler, yuk1: yuk, cekirdekSayisi: 8))
    }

    func testMacBoskenYakalananKesintisizKosar() {
        XCTAssertEqual(karar([yakalanan()], bekleyenler: [bekleyen(sira: 100)], yuk: 4), [])
        XCTAssertEqual(karar([yakalanan()], bekleyenler: [], yuk: 4), [])
    }

    func testMacKasarkenOndeBekleyenVarsaDuraklatilir() {
        XCTAssertEqual(karar([yakalanan()], bekleyenler: [bekleyen(sira: 100)], yuk: 20), [.duraklat(id: "y", neden: .kuyrukDisi)])
        // Kasıyor ama kimse beklemiyor ya da bekleyen ondan sonra geldi: dokunulmaz.
        XCTAssertEqual(karar([yakalanan()], bekleyenler: [], yuk: 20), [])
        XCTAssertEqual(karar([yakalanan()], bekleyenler: [bekleyen(sira: 900)], yuk: 20), [])
        // Bekleyen aynı iş / onay / soğuma yüzünden bekliyorsa yer açmak çözmez: dokunulmaz.
        for t in [BeklemeTuru.ayniIs, .onay, .soguma] {
            XCTAssertEqual(karar([yakalanan()], bekleyenler: [bekleyen(sira: 100, tur: t)], yuk: 20), [])
        }
        // Ayarla kapatılabilir.
        var a = Ayarlar()
        a.yakalaDuraklat = false
        XCTAssertEqual(karar([yakalanan()], bekleyenler: [bekleyen(sira: 100)], yuk: 20, ayar: a), [])
        // Hook'tan gelen (yakalanmamış) iş bu kuralla duraklatılmaz.
        var normal = yakalanan()
        normal.yakalandi = nil
        XCTAssertEqual(karar([normal], bekleyenler: [bekleyen(sira: 100)], yuk: 20), [])
    }

    func testSirasiGelinceDevamEder() {
        let d = duraklatilmis(yakalanan(), 990)
        // Hâlâ kasıyor, öndeki hâlâ bekliyor: duraklatılmış kalır.
        XCTAssertEqual(karar([d], bekleyenler: [bekleyen(sira: 100)], yuk: 20), [])
        // Öndeki başladı (bekleyen kalmadı): devam.
        XCTAssertEqual(karar([d], bekleyenler: [], yuk: 20), [.devam(id: "y", neden: .sakinlesti)])
        // Mac sakinledi: devam.
        XCTAssertEqual(karar([d], bekleyenler: [bekleyen(sira: 100)], yuk: 4), [.devam(id: "y", neden: .sakinlesti)])
    }

    func testEnUzunBeklemeDolunca() {
        let a = Ayarlar()
        let d = duraklatilmis(yakalanan(), 1000 - Double(a.enUzunDuraklatma))
        XCTAssertEqual(karar([d], bekleyenler: [bekleyen(sira: 100)], yuk: 20), [.devam(id: "y", neden: .sureDoldu)])
        // Kendiliğinden devamdan sonra `tekrarBekleme` dolmadan yeniden duraklatılmaz.
        var b = yakalanan()
        b.sonDevam = 990
        b.sonDevamNeden = DevamNedeni.sureDoldu.rawValue
        XCTAssertEqual(karar([b], bekleyenler: [bekleyen(sira: 100)], yuk: 20), [])
        XCTAssertEqual(karar([b], bekleyenler: [bekleyen(sira: 100)], yuk: 20, simdi: 990 + Double(a.tekrarBekleme)),
                       [.duraklat(id: "y", neden: .kuyrukDisi)], "")
    }

    func testKuyrukKapaninDevamEder() {
        var a = Ayarlar()
        a.etkin = false
        XCTAssertEqual(karar([duraklatilmis(yakalanan(), 990)], bekleyenler: [bekleyen(sira: 100)], yuk: 20, ayar: a),
                       [.devam(id: "y", neden: .kapatildi)])
        var b = Ayarlar()
        b.yakalaDuraklat = false
        XCTAssertEqual(karar([duraklatilmis(yakalanan(), 990)], bekleyenler: [bekleyen(sira: 100)], yuk: 20, ayar: b),
                       [.devam(id: "y", neden: .kapatildi)])
    }

    // MARK: Yer hesabı

    func kararSonucu(kosanlar: [Bilet], ayar: Ayarlar) -> KararAyrinti {
        var s = SikismaDurumu()
        s.hizlar = VmHizlari(swapin: 0, swapout: 0, decomp: 0, pencere: 10)
        let olcum = KabulOlcumu(odaMB: 12000, ramMB: 16000, islemciKullanici: 10, sikisma: s, basinc: 1)
        var w = bekleyen(sira: 100)
        w.tahminMB = 1000
        return Kuyruk.kararAyrintili(id: w.id, kosanlar: kosanlar, bekleyenler: [w], ayarlar: ayar, olcum: olcum,
                                     simdi: 2000, sonBaslatma: 0)
    }

    func testYakalananKosanIsGibiSayilir() {
        var a = Ayarlar()
        a.toplam = 1
        var y = yakalanan()
        y.tahminMB = 500
        y.canliMB = 500
        // Koşan yakalanan iş yer tutar: tek yer dolu.
        XCTAssertEqual(kararSonucu(kosanlar: [y], ayar: a).tur, .toplamDolu)
        // Sırasını beklemek için duraklatılınca yeri bırakır, bekleyen başlar; belleği bellek defterinde kalır.
        let d = duraklatilmis(y, 1990)
        let k = kararSonucu(kosanlar: [d], ayar: a)
        XCTAssertEqual(k.karar, .basla(acKalma: false))
        XCTAssertEqual(k.bellek.rezervMB, 500)
        // Elle duraklatılmış yakalanan iş yerini tutmaya devam eder.
        var elle = y
        elle.duraklatma = DuraklatmaKaydi(baslangic: 1990, neden: .elle)
        XCTAssertEqual(kararSonucu(kosanlar: [elle], ayar: a).tur, .toplamDolu)
    }

    // MARK: Gerçek süreç

    /// Yakalanan ağacın kökü duraklatılıp sürdürülür (gerçek SIGSTOP/SIGCONT, kendi açtığımız `sleep`).
    func testGercekAgacDuraklatilipSurdurulur() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 30"]
        try p.run()
        defer { p.terminate() }
        usleep(200_000)
        let pid = p.processIdentifier
        let bas = Surecler.bilgi(pid)?.baslangic
        func durmus(_ q: Int32) -> Bool {
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, q]
            var kp = kinfo_proc()
            var boyut = MemoryLayout<kinfo_proc>.stride
            guard sysctl(&mib, 4, &kp, &boyut, nil, 0) == 0 else { return false }
            return kp.kp_proc.p_stat == SSTOP
        }
        let kayit = Duraklatici.durdur(sahip: pid, baslangic: bas)
        XCTAssertFalse(kayit.isEmpty)
        usleep(100_000)
        XCTAssertTrue(kayit.allSatisfy { durmus($0.pid) })
        Duraklatici.surdur(sahip: pid, baslangic: bas, kayitli: kayit)
        usleep(100_000)
        XCTAssertTrue(kayit.allSatisfy { !durmus($0.pid) })
    }

    func testGercekAgacIslemciSuresi() throws {
        // Kendi açtığımız döngü yarım saniyede işlemci harcar; ağaç ölçümü bunu görür.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "i=0; while [ $i -lt 2000000 ]; do i=$((i+1)); done"]
        try p.run()
        defer { p.terminate() }
        let ebeveyn = AgacOlcum.ebeveynler()
        let ilk = AgacOlcum.agacIslemciNs(p.processIdentifier, ebeveyn: ebeveyn)
        usleep(500_000)
        let son = AgacOlcum.agacIslemciNs(p.processIdentifier, ebeveyn: AgacOlcum.ebeveynler())
        XCTAssertGreaterThan(son, ilk + 100_000_000)
        XCTAssertTrue(Yakalama.kabuklar.contains(AgacOlcum.kisaListe()[p.processIdentifier]?.ad ?? ""), "/bin/sh kabuk sayılır")
    }
}
