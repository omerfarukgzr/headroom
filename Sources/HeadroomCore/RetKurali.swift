import Foundation

/// "Bu Mac'te koşmayan komut" kuralı. `komut` düz metindir, `ekKomutlar` ile aynı yoldan eşleşir
/// (`Siniflandirici.komutTutar`). `kok` verilirse kural yalnız o klasör kökünün altında geçerlidir; worktree'ler
/// ana depoya bağlanır (`Tahminci.kok`).
public struct RetKurali: Codable, Equatable, Sendable, Identifiable {
    public var komut: String
    public var kok: String?
    public var mesaj: String
    public var id: String { komut + "\u{1}" + (kok ?? "") }

    public init(komut: String, kok: String? = nil, mesaj: String) {
        self.komut = komut
        self.kok = kok.flatMap { $0.isEmpty ? nil : $0 }
        self.mesaj = mesaj
    }

    /// Kuralın proje adı (kökün son parçası); kök yoksa nil.
    public var projeAdi: String? { kok.map { ($0 as NSString).lastPathComponent } }
}

public enum Sinif {
    /// Ekrandaki sıra: gişeler bu sırayla dizilir.
    public static let hepsi = ["agir", "tarayici", "vm"]

    /// Fiş numarasının harfi: A41, T17, V3.
    public static func harf(_ s: String) -> String {
        switch s {
        case "agir": return "A"
        case "tarayici": return "T"
        case "vm": return "V"
        default: return String(s.prefix(1)).uppercased()
        }
    }

    public static func ad(_ s: String) -> String {
        switch s {
        case "agir": return "ağır iş"
        case "tarayici": return "tarayıcı"
        case "vm": return "sanal makine"
        default: return s
        }
    }
}
