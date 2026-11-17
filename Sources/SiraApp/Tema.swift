import AppKit
import SiraCore
import SwiftUI

/// Belirteçler onaylı tasarımdan (sira-yeni-arayuz): nötr koyu gri, tek mavi vurgu, renk yalnız durum için. Tek tema (koyu).
enum Tema {
    /// Pencere gövdesi (--win), kenar çubuğu ve sekme şeridi (--side), menü paneli.
    static let zemin = Color(hex: 0x1E1E20)
    static let yan = Color(hex: 0x272729)
    static let panel = Color(hex: 0x252527)
    /// Gruplu kutu zemini (--box) ve bütün ayraçlar (--sep).
    static let kutu = Color.white.opacity(0.045)
    static let cizgi = Color.white.opacity(0.09)
    /// Metin: birincil, ikincil, soluk.
    static let y1 = Color.white.opacity(0.88)
    static let y2 = Color.white.opacity(0.56)
    static let y3 = Color.white.opacity(0.34)
    /// Çubuk izi (--track) ve açık uygulamaların gri dolgusu (--apps).
    static let ray = Color.white.opacity(0.09)
    static let uygulama = Color(hex: 0x77777D)

    static let mavi = Color(hex: 0x0A84FF)
    static let yesil = Color(hex: 0x30D158)
    static let turuncu = Color(hex: 0xFF9F0A)
    static let kirmizi = Color(hex: 0xFF453A)

    /// Seçili satır, ayrıntı paneli, kod kutusu, düğme ve bölmeli denetim zeminleri.
    static let secim = mavi.opacity(0.22)
    static let ayrinti = Color.black.opacity(0.14)
    static let kod = Color.black.opacity(0.3)
    static let dugme = Color.white.opacity(0.09)
    static let bolmeli = Color.white.opacity(0.07)
    static let bolmeliSecili = Color.white.opacity(0.2)
    static let gezinSecili = Color.white.opacity(0.1)
    static let pencereCizgi = Color.white.opacity(0.13)

    static func yazi(_ boyut: CGFloat, _ agirlik: Font.Weight = .regular) -> Font {
        .system(size: boyut, weight: agirlik).monospacedDigit()
    }

    static func mono(_ boyut: CGFloat) -> Font { .system(size: boyut, design: .monospaced) }

    static func renk(_ s: DurumSeviyesi) -> Color {
        switch s {
        case .iyi: return yesil
        case .uyari: return turuncu
        case .kotu: return kirmizi
        case .kapali: return y3
        }
    }
}

extension BaskiSeviyesi {
    var ad: String {
        switch self {
        case .sakin: return "Sakin"
        case .zorlaniyor: return "Zorlanıyor"
        case .thrashing: return "Sıkıştı"
        }
    }

    var renk: Color {
        switch self {
        case .sakin: return Tema.yesil
        case .zorlaniyor: return Tema.turuncu
        case .thrashing: return Tema.kirmizi
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
