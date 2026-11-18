import HeadroomCore
import SwiftUI

/// Satır başındaki durum işareti (tasarımdaki .ic): koşan için dönen yay, sıradaki için numaralı halka,
/// sıraya girmeden koşan için kesik halka, biten için ✓ / ✕.
enum Isaret: Equatable {
    case kosuyor, sirada(Int), tutuluyor, disarida, bitti, hata, bellek
    /// Faz 3: duraklatılmış koşan iş, onay bekleyen çok büyük iş, hook'un reddettiği komut.
    case duraklatildi, onay, reddedildi

    static func gecmis(_ g: GecmisIs) -> Isaret {
        if g.reddedildi { return .reddedildi }
        switch Gecmis.tur(g) {
        case .none: return .kosuyor
        case .bellek, .supheli, .kacak: return .bellek
        case .hata, .sinyal: return .hata
        case .basarili, .bilinmiyor: return .bitti
        }
    }
}

struct IsIsareti: View {
    var isaret: Isaret
    /// Menü panelinde 15, listede 18.
    var boyut: CGFloat = 18

    var body: some View {
        let cizgi: CGFloat = 1.5
        Group {
            switch isaret {
            case .kosuyor:
                Donen(boyut: boyut, kalinlik: cizgi)
            case .sirada(let n):
                halka(dash: []).overlay(Text("\(n)").font(Tema.yazi(boyut * 0.6, .semibold)).foregroundStyle(Tema.y2))
            case .tutuluyor:
                halka(dash: []).overlay(Text("–").font(Tema.yazi(boyut * 0.6, .semibold)).foregroundStyle(Tema.y2))
            case .disarida:
                halka(dash: [2.4, 2])
            case .bitti:
                Text("✓").font(.system(size: boyut * 0.78, weight: .semibold)).foregroundStyle(Tema.yesil)
            case .hata:
                Text("✕").font(.system(size: boyut * 0.78, weight: .semibold)).foregroundStyle(Tema.kirmizi)
            case .bellek:
                Text("✕").font(.system(size: boyut * 0.78, weight: .semibold)).foregroundStyle(Tema.turuncu)
            case .duraklatildi:
                Circle().strokeBorder(Tema.turuncu, lineWidth: 1.5)
                    .overlay(Text("‖").font(.system(size: boyut * 0.5, weight: .bold)).foregroundStyle(Tema.turuncu))
            case .onay:
                Circle().strokeBorder(Tema.turuncu, lineWidth: 1.5)
                    .overlay(Text("!").font(Tema.yazi(boyut * 0.6, .bold)).foregroundStyle(Tema.turuncu))
            case .reddedildi:
                Text("⊘").font(.system(size: boyut * 0.82, weight: .medium)).foregroundStyle(Tema.y2)
            }
        }
        .frame(width: boyut, height: boyut)
        .accessibilityLabel(erisim)
    }

    private func halka(dash: [CGFloat]) -> some View {
        Circle().strokeBorder(Tema.y3, style: StrokeStyle(lineWidth: 1.5, dash: dash))
    }

    private var erisim: String {
        switch isaret {
        case .kosuyor: return "Koşuyor"
        case .sirada(let n): return "Sırada \(n)."
        case .tutuluyor: return "Yeri tutuluyor"
        case .disarida: return "Sıraya girmeden koşuyor"
        case .bitti: return "Bitti"
        case .hata: return "Hata ile bitti"
        case .bellek: return "Bellekten durdu"
        case .duraklatildi: return "Duraklatıldı"
        case .onay: return "Onay bekliyor"
        case .reddedildi: return "Reddedildi"
        }
    }
}

/// Koşan işin işareti: iz üstünde dönen mavi yarım yay. Hareketi azalt açıksa durur.
struct Donen: View {
    var boyut: CGFloat = 18
    var kalinlik: CGFloat = 1.5
    @State private var aci = 0.0
    @Environment(\.accessibilityReduceMotion) private var azHareket

    var body: some View {
        ZStack {
            Circle().strokeBorder(Tema.ray, lineWidth: kalinlik)
            // Tasarımda üst ve sağ kenar mavi: saat 10:30'dan 4:30'a yarım yay.
            Circle().inset(by: kalinlik / 2).trim(from: 0, to: 0.5)
                .stroke(Tema.mavi, style: StrokeStyle(lineWidth: kalinlik, lineCap: .round))
                .rotationEffect(.degrees(-135 + aci))
        }
        .frame(width: boyut, height: boyut)
        .onAppear {
            guard !azHareket else { return }
            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { aci = 360 }
        }
    }
}

/// "● Sakin": baskının durum noktası ve adı.
struct BaskiGostergesi: View {
    var seviye: BaskiSeviyesi

    var body: some View {
        HStack(spacing: 5) {
            Nokta(renk: seviye.renk, boyut: 7)
            Text(seviye.ad).foregroundStyle(seviye.renk)
        }
        .font(Tema.yazi(12)).fixedSize()
        .accessibilityElement(children: .combine)
    }
}
