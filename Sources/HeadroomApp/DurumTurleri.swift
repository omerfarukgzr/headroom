import Foundation
import HeadroomCore

enum Sekme: String, CaseIterable {
    case genel, isler, gecmis

    var ad: String {
        switch self {
        case .genel: return "Genel bakış"
        case .isler: return "İşler"
        case .gecmis: return "Geçmiş"
        }
    }
}

enum AyarSekmesi: String, CaseIterable {
    case genel, sinirlar, komutlar, fan

    var ad: String {
        switch self {
        case .genel: return "Genel"
        case .sinirlar: return "Sınırlar"
        case .komutlar: return "Komutlar"
        case .fan: return "Fan"
        }
    }
}

enum GecmisDonem: String, CaseIterable {
    case bugun, dun, hafta

    var ad: String {
        switch self {
        case .bugun: return "Bugün"
        case .dun: return "Dün"
        case .hafta: return "Son 7 gün"
        }
    }
}

/// Sıraya girmeden koşan ağır iş.
struct DisSatir: Identifiable {
    var pid: Int32
    var komut: String
    var ad: String
    var proje: String
    var oturum: String
    var sinif: String?
    var bellekMB: Int
    var baslangic: Double
    var id: Int32 { pid }
}

/// Günlükteki bir iş ve ekranda görünen adları (bir kez hesaplanır; desenler pahalıdır).
struct GecmisKaydi: Identifiable {
    var kayit: GecmisIs
    var ad: String
    var proje: String
    var oturum: String
    var id: String { kayit.id }
}

/// Zaman grafiğinin tek örneği.
struct GrafikOrnegi {
    var zaman: Double
    var deger: Double
    var seviye: BaskiSeviyesi = .sakin
}
