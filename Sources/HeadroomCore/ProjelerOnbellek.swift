import Darwin
import Foundation

/// `headroom projeler --json` çıktısı için kısa ömürlü dosya önbelleği (`projeler-onbellek.json`).
/// Hesap makine yükünde saniyelerce sürebilir; ardışık çağrılar (eklenti, uygulama) aynı sonucu görür.
/// - Önbellek `omur` saniyeden tazeyse hiç hesaplanmaz, dosya olduğu gibi döner.
/// - Bayat ise `projeler-onbellek.kilit` üstünde `flock` ile tek süreç hesaplar. Başka bir süreç hesaplıyorsa
///   beklemeden eski sonuç döner (en çok `enEski` saniyelik); hiç sonuç yoksa hesabın bitmesi beklenir.
/// Önbelleğe yazılan veri çıktının kendisidir; içindeki `zaman` hesaplandığı andır.
public enum ProjelerOnbellek {
    public static let omur: Double = 4
    /// Başka süreç hesaplarken kabul edilen en eski sonuç (sn).
    public static let enEski: Double = 300
    /// Kilidi bekleme üst sınırı (sn); aşılırsa kendisi hesaplar.
    public static let beklemeSiniri: Double = 15

    public static var yol: URL { Yollar.kok.appendingPathComponent("projeler-onbellek.json") }
    public static var kilit: URL { Yollar.kok.appendingPathComponent("projeler-onbellek.kilit") }

    /// Önbellekteki veri ve yaşı (sn); yoksa nil.
    static func oku(simdi: Double) -> (veri: Data, yas: Double)? {
        guard let oz = try? FileManager.default.attributesOfItem(atPath: yol.path),
              let t = oz[.modificationDate] as? Date, let veri = try? Data(contentsOf: yol), !veri.isEmpty else { return nil }
        return (veri, max(0, simdi - t.timeIntervalSince1970))
    }

    static func yaz(_ veri: Data) {
        try? FileManager.default.createDirectory(at: Yollar.kok, withIntermediateDirectories: true)
        try? veri.write(to: yol, options: .atomic)
    }

    /// `taze` true ise önbelleğe bakılmaz (sonuç yine yazılır).
    public static func al(taze: Bool = false, simdi: () -> Double = { Date().timeIntervalSince1970 },
                          hesapla: () -> Data) -> Data {
        if !taze, let o = oku(simdi: simdi()), o.yas < omur { return o.veri }
        try? FileManager.default.createDirectory(at: Yollar.kok, withIntermediateDirectories: true)
        let fd = open(kilit.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return hesaplaVeYaz(hesapla) }
        defer { close(fd) }

        var kilitli = flock(fd, LOCK_EX | LOCK_NB) == 0
        if !kilitli {
            // Başkası hesaplıyor: eski sonuç varsa beklemeden onu ver.
            if let o = oku(simdi: simdi()), o.yas < enEski { return o.veri }
            let son = simdi() + beklemeSiniri
            while !kilitli, simdi() < son {
                usleep(50_000)
                kilitli = flock(fd, LOCK_EX | LOCK_NB) == 0
            }
            if !kilitli { return hesaplaVeYaz(hesapla) }
        }
        defer { flock(fd, LOCK_UN) }
        // Kilidi beklerken başkası taze sonucu yazmış olabilir.
        if !taze, let o = oku(simdi: simdi()), o.yas < omur { return o.veri }
        return hesaplaVeYaz(hesapla)
    }

    private static func hesaplaVeYaz(_ hesapla: () -> Data) -> Data {
        let veri = hesapla()
        if !veri.isEmpty { yaz(veri) }
        return veri
    }
}
