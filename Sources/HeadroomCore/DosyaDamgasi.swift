import Foundation

/// Dosyanın boyutu ve son değişme anı (`stat`). İçeriği okumaktan çok ucuzdur: büyük bir dosyanın yeniden okunup
/// okunmayacağına bununla karar verilir (uygulama geçmişi ve ölçüm günlüğünü yalnız değişince okur).
public struct DosyaDamgasi: Equatable, Sendable {
    public var boyut: Int64
    public var saniye: Int
    public var nano: Int

    /// Dosya yoksa ya da okunamıyorsa `nil`.
    public static func al(_ yol: String) -> DosyaDamgasi? {
        var st = stat()
        guard stat(yol, &st) == 0 else { return nil }
        return DosyaDamgasi(boyut: Int64(st.st_size), saniye: st.st_mtimespec.tv_sec, nano: st.st_mtimespec.tv_nsec)
    }

    public static func al(_ yollar: [String]) -> [DosyaDamgasi?] { yollar.map { al($0) } }
}
