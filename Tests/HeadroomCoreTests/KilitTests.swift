import Darwin
import XCTest
@testable import HeadroomCore

/// Faz 0 (S1): okuyanlar kuyruk kilidini beklemez, kilidin sahibi görünür, gözcü kilit içinde az iş yapar.
final class KilitTests: XCTestCase {
    var dizin = ""

    override func setUp() {
        dizin = NSTemporaryDirectory() + "headroom-kilit-\(UUID().uuidString)"
        setenv("HEADROOM_DIZIN", dizin, 1)
    }

    override func tearDown() {
        unsetenv("HEADROOM_DIZIN")
        try? FileManager.default.removeItem(atPath: dizin)
    }

    /// Başka bir açık dosya tanıtıcısıyla kilidi tutar (flock tanıtıcı başınadır: aynı süreçte de çakışır).
    func kilidiTut() -> Int32 {
        let fd = open(Yollar.kilit.path, O_CREAT | O_RDWR, 0o644)
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        return fd
    }

    func kosan(_ id: String, an: Double) -> Bilet {
        var b = Bilet(id: id, sinif: "agir", komut: "go test ./\(id)", cwd: "/", oturum: "o", oturumKimlik: "s", simdi: an)
        b.durum = .kosuyor
        b.baslama = an
        b.no = 1
        // Canlı sahip (bu süreç): temizle bu bileti kapatmaz.
        b.sahipPid = getpid()
        b.sahipBaslangic = Surecler.bilgi(getpid())?.baslangic
        return b
    }

    func testKilitDoluykenOkumaBeklemez() {
        let q = Kuyruk()
        let an = Date().timeIntervalSince1970
        q.yaz(kosan("a", an: an))
        let fd = kilidiTut()
        defer { flock(fd, LOCK_UN); close(fd) }
        let bas = Date()
        XCTAssertNil(q.kilitliDene { 1 }, "kilit doluyken beklemeden nil")
        let g = q.okumaGorunumu(simdi: an, ayarlar: Ayarlar())
        XCTAssertLessThan(Date().timeIntervalSince(bas), 0.5)
        XCTAssertEqual(g.kosanlar.map(\.id), ["a"], "kilitsiz okuma biletleri görür")
    }

    func testKilitBoskenOkumaTemizler() {
        let q = Kuyruk()
        let an = Date().timeIntervalSince1970
        var olu = kosan("olu", an: an - 10)
        olu.sahipPid = 999_999   // yok
        q.yaz(olu)
        q.yaz(kosan("canli", an: an))
        XCTAssertEqual(q.kilitliDene { 7 }, 7)
        let g = q.okumaGorunumu(simdi: an, ayarlar: Ayarlar())
        XCTAssertEqual(g.kosanlar.map(\.id), ["canli"], "kilit boşsa önce temizlenir")
        XCTAssertNil(q.bul("olu"))
    }

    /// Yazılırken okunan bilet: atomik yazma yüzünden ya eski ya yeni hâli görünür, hiç bozuk görünmez.
    func testYazilirkenOkunanBiletBozukGorunmez() {
        let q = Kuyruk()
        let an = Date().timeIntervalSince1970
        var b = kosan("a", an: an)
        q.yaz(b)
        let bitti = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            for i in 0..<300 {
                b.canliMB = i
                b.komut = String(repeating: "x", count: i * 10)
                q.yaz(b)
            }
            bitti.signal()
        }
        var okuma = 0
        while bitti.wait(timeout: .now()) == .timedOut {
            XCTAssertEqual(q.gorunum().kosanlar.count, 1)
            okuma += 1
        }
        XCTAssertGreaterThan(okuma, 0)
    }

    func testKilitSahibiYazilirVeSilinir() {
        let q = Kuyruk()
        XCTAssertNil(Kuyruk.kilitSahibi())
        let sahip: KilitSahibi? = q.kilitli { Kuyruk.kilitSahibi() }
        XCTAssertEqual(sahip?.pid, getpid())
        XCTAssertFalse(sahip?.komut.isEmpty ?? true)
        XCTAssertNil(Kuyruk.kilitSahibi(), "bırakılınca silinir")
        XCTAssertNil(Kuyruk.kilitUyarisi(simdi: Date().timeIntervalSince1970))
    }

    func testUzunTutulanKilitUyarisi() throws {
        let q = Kuyruk()
        let an = Date().timeIntervalSince1970
        let uyari: String? = q.kilitli {
            XCTAssertNil(Kuyruk.kilitUyarisi(simdi: an), "2 sn dolmadan uyarı yok")
            return Kuyruk.kilitUyarisi(simdi: an + 14)
        }
        XCTAssertTrue(uyari?.hasPrefix("kuyruk kilidi 14 sn'dir pid \(getpid())") ?? false, uyari ?? "nil")
        // Ölmüş sahibin kaydı (dosyada kalmış) sahip sayılmaz.
        let olu = KilitSahibi(pid: 999_999, surecBaslangic: 1, zaman: an - 40, komut: "headroom gozcu")
        try JSONEncoder().encode(olu).write(to: Yollar.kilit)
        XCTAssertNil(Kuyruk.kilitSahibi())
    }

    /// Gözcü olağan turda yetim aramak için kilit almaz; kilitsiz bakışta yetim yoksa kilit içinde bütün biletler okunmaz.
    func testYetimKilitsizBulunur() {
        let q = Kuyruk()
        let an = Date().timeIntervalSince1970
        var normal = kosan("normal", an: an)
        normal.gozcuPid = getpid()
        normal.gozcuBaslangic = Surecler.bilgi(getpid())?.baslangic
        q.yaz(normal)
        XCTAssertFalse(q.yetimVar(), "duraklatılmamış iş yetim değil")
        var bekcili = normal
        bekcili.id = "bekcili"
        bekcili.duraklatma = DuraklatmaKaydi(baslangic: an, neden: .elle, surecler: [], gozcuPid: getpid())
        q.yaz(bekcili)
        XCTAssertFalse(q.yetimVar(), "gözcüsü canlı duraklatılmış iş yetim değil")
        var yetim = bekcili
        yetim.id = "yetim"
        yetim.duraklatma = DuraklatmaKaydi(baslangic: an, neden: .elle, surecler: [], gozcuPid: 999_999)
        yetim.gozcuBaslangic = nil
        q.yaz(yetim)
        let fd = kilidiTut()
        XCTAssertTrue(q.yetimVar(), "kilit doluyken de bakılır")
        flock(fd, LOCK_UN); close(fd)
        XCTAssertGreaterThanOrEqual(Duraklatma.yetimAraligi, 10, "yetim her 2 sn'lik turda değil, seyrek aranır")
    }

    func testOncelikArkaPlanDegilkenDokunmaz() {
        XCTAssertFalse(Oncelik.arkaPlanda)
        XCTAssertEqual(Oncelik.normalde { getpriority(PRIO_PROCESS, 0) }, getpriority(PRIO_PROCESS, 0))
        XCTAssertEqual(Oncelik.derinlik, 0)
    }

    /// Makine kilidi doluyken güncelleme beklemeden dosyadaki durumu okur.
    func testMakineKilidiDoluykenBeklemez() {
        Yollar.hazirla()
        let fd = open(Yollar.makineKilit.path, O_CREAT | O_RDWR, 0o644)
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        defer { flock(fd, LOCK_UN); close(fd) }
        let bas = Date()
        let o = VmOrnek(zaman: Date().timeIntervalSince1970, swapin: 0, swapout: 0, decomp: 0, comp: 0)
        _ = MakineDeposu.guncelle(o, ayar: Ayarlar(), bekleme: 0)
        XCTAssertLessThan(Date().timeIntervalSince(bas), 0.2)
    }
}
