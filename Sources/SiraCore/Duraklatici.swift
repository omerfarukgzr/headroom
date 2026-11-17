import Darwin
import Foundation

/// Koşan işin süreç ağacına SIGSTOP / SIGCONT. Yalnız biletin sahip kabuğu ve torunları hedeflenir: sahip hâlâ
/// aynı süreç olmalı (pid + başlangıç), pid 1, bu süreç ve açık Claude oturumlarının süreçleri hiçbir zaman
/// hedef olmaz. Kuyruk dışı işlere ve kullanıcının başka süreçlerine sinyal gitmez.
public enum Duraklatici {
    /// Testler gerçek sinyal yerine yalnız kayıt ister: `SIRA_SINYAL_YOK=1`.
    static var sinyalYok: Bool { ProcessInfo.processInfo.environment["SIRA_SINYAL_YOK"] == "1" }

    /// Sinyal gönderilebilecek ağaç; sahip artık o süreç değilse nil. Ebeveynler çocuklardan önce gelir.
    public static func agac(sahip: Int32, baslangic: Double?) -> [Int32]? {
        guard sahip > 1, Surecler.ayniSurec(sahip, baslangic: baslangic) else { return nil }
        let korunan = korunanlar()
        return AgacOlcum.torunlar(sahip, ebeveyn: AgacOlcum.ebeveynler()).filter { $0 > 1 && !korunan.contains($0) }
    }

    /// Bu süreç ve atası olan Claude oturumları ile açık bütün Claude oturumlarının süreçleri.
    static func korunanlar() -> Set<Int32> {
        var s = Set(Oturumlar.oku().keys)
        s.insert(getpid())
        s.formUnion(Surecler.atalar(getpid()))
        return s
    }

    /// Ağacı durdurur. Durdururken doğan çocuklar da yakalansın diye liste büyümeyene kadar (en çok 6 tur) gezilir.
    /// `onceki` zaten durdurulmuş süreçler; dönüş hepsinin birleşimi. Sahip yoksa boş.
    public static func durdur(sahip: Int32, baslangic: Double?, onceki: [DurdurulanSurec] = []) -> [DurdurulanSurec] {
        var kayit = onceki
        var bilinen = Set(onceki.map(\.pid))
        for _ in 0..<6 {
            guard let agac = agac(sahip: sahip, baslangic: baslangic) else { break }
            let yeni = agac.filter { !bilinen.contains($0) }
            guard !yeni.isEmpty else { break }
            for p in yeni where !sinyalYok { kill(p, SIGSTOP) }
            for p in yeni {
                bilinen.insert(p)
                kayit.append(DurdurulanSurec(pid: p, baslangic: Surecler.bilgi(p)?.baslangic))
            }
            usleep(20_000)
        }
        return kayit
    }

    /// Duraklatılmış ağaçta kayıtlı olmayan (sonradan doğmuş) süreçleri durdurur; kayda eklenecekleri döndürür.
    /// Bilinenlere sinyal gitmez: kullanıcı birini elle sürdürdüyse onunla çekişilmez.
    public static func yenileriDurdur(sahip: Int32, baslangic: Double?, bilinen: [DurdurulanSurec]) -> [DurdurulanSurec] {
        let eski = Set(bilinen.map(\.pid))
        guard let agac = agac(sahip: sahip, baslangic: baslangic), agac.contains(where: { !eski.contains($0) }) else { return [] }
        return Array(durdur(sahip: sahip, baslangic: baslangic, onceki: bilinen).dropFirst(bilinen.count))
    }

    /// Ağacı (ve kayıtlı süreçlerden hâlâ aynı olanları, ağaçtan kopmuş olsalar da) devam ettirir; önce çocuklar.
    /// Sahip ölmüş olsa da kayıtlılara gider: ebeveyni ölen durdurulmuş çocuk launchd'ye geçer ve sahipsiz kalmamalı.
    public static func surdur(sahip: Int32?, baslangic: Double?, kayitli: [DurdurulanSurec]) {
        var hedef: [Int32] = []
        if let s = sahip, let agac = agac(sahip: s, baslangic: baslangic) { hedef = agac }
        let korunan = korunanlar()
        for k in kayitli where !hedef.contains(k.pid) && k.pid > 1 && !korunan.contains(k.pid) {
            if Surecler.ayniSurec(k.pid, baslangic: k.baslangic) { hedef.append(k.pid) }
        }
        guard !sinyalYok else { return }
        for p in hedef.reversed() { kill(p, SIGCONT) }
    }
}

extension Kuyruk {
    /// Duraklatılmış işin gözcüsü öldüyse (ya da hiç gözcüsü yoksa) işi devam ettirir. Kilit altında çağrılır;
    /// `temizle` ve her gözcü her turda çağırır. Devam ettirilen biletleri döndürür.
    @discardableResult
    public func yetimleriDevamEttir(simdi: Double) -> [Bilet] {
        var sonuc: [Bilet] = []
        for b in hepsi() where b.durum == .kosuyor && b.duraklatildi {
            let gozcu = b.duraklatma?.gozcuPid ?? b.gozcuPid
            if let g = gozcu, Surecler.ayniSurec(g, baslangic: b.gozcuBaslangic) { continue }
            sonuc.append(devamEttir(b, neden: .gozcuYok, simdi: simdi))
        }
        return sonuc
    }

    /// İşi durdurur, bilete ve günlüğe yazar. Kilit altında çağrılır.
    @discardableResult
    public func duraklat(_ eski: Bilet, neden: DuraklatmaNedeni, simdi: Double, gozcu: Int32) -> Bilet {
        var b = eski
        guard let sahip = b.sahipPid else { return b }
        let surecler = Duraklatici.durdur(sahip: sahip, baslangic: b.sahipBaslangic)
        b.duraklatIstek = nil
        guard !surecler.isEmpty else {
            yaz(b)
            return b
        }
        b.duraklatma = DuraklatmaKaydi(baslangic: simdi, neden: neden, surecler: surecler, gozcuPid: gozcu)
        b.duraklatmaSayisi = (b.duraklatmaSayisi ?? 0) + 1
        yaz(b)
        var ek: [String: Any] = ["neden": neden.rawValue, "surecSayisi": surecler.count]
        if let c = b.canliMB { ek["canliMB"] = c }
        gunlukYaz(olay: "duraklatildi", bilet: b, simdi: simdi, ek: ek)
        return b
    }

    /// Duraklatılmış işin ağacını sürer, kaydı siler, günlüğe süresiyle yazar. Kilit altında çağrılır.
    @discardableResult
    public func devamEttir(_ eski: Bilet, neden: DevamNedeni, simdi: Double) -> Bilet {
        var b = eski
        b.duraklatIstek = nil
        guard let d = b.duraklatma else {
            yaz(b)
            return b
        }
        Duraklatici.surdur(sahip: b.sahipPid, baslangic: b.sahipBaslangic, kayitli: d.surecler)
        let sure = max(0, simdi - d.baslangic)
        b.duraklatma = nil
        b.duraklatmaToplam = (b.duraklatmaToplam ?? 0) + sure
        b.sonDevam = simdi
        b.sonDevamNeden = neden.rawValue
        yaz(b)
        gunlukYaz(olay: "devam", bilet: b, simdi: simdi,
                  ek: ["neden": neden.rawValue, "duraklatmaNeden": d.neden.rawValue, "sure": sure])
        return b
    }

    /// Kullanıcının isteği (`sira duraklat|devam`, arayüz). Gözcü 2 sn içinde uygular. Bilet koşmuyorsa, gözcüsü bu
    /// sürümden değilse ya da istek zaten geçerliyse false.
    @discardableResult
    public func duraklatmaIste(_ id: String, duraklat: Bool) -> Bool {
        kilitli {
            guard var b = bul(id), b.durum == .kosuyor, Duraklatma.yonetilir(b), b.duraklatildi != duraklat else { return false }
            b.duraklatIstek = duraklat
            yaz(b)
            return true
        }
    }
}
