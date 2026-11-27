import HeadroomCore
import SwiftUI

/// İnce yatay ayraç (--sep).
struct Ayrac: View {
    var body: some View { Rectangle().fill(Tema.cizgi).frame(height: 1) }
}

/// Gruplu kutu: üstte kalın başlık ve sağda ikincil not, altında içerik (tasarımdaki .group / .gh / .gp).
struct Kutu<Sag: View, Icerik: View>: View {
    var baslik: String?
    @ViewBuilder var sag: () -> Sag
    @ViewBuilder var icerik: () -> Icerik

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let baslik {
                HStack(alignment: .firstTextBaseline, spacing: Tema.b2) {
                    Text(baslik).font(Tema.yazi(13, .semibold)).lineLimit(1)
                    Spacer(minLength: Tema.b3)
                    sag().font(Tema.yazi(12)).foregroundStyle(Tema.y2).lineLimit(1)
                }
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 0, trailing: 14))
            }
            VStack(alignment: .leading, spacing: 0, content: icerik)
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tema.kutu, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Tema.cizgi, lineWidth: 1))
    }
}

extension Kutu where Sag == EmptyView {
    init(_ baslik: String? = nil, @ViewBuilder icerik: @escaping () -> Icerik) {
        self.init(baslik: baslik, sag: { EmptyView() }, icerik: icerik)
    }
}

extension Kutu where Sag == Text {
    init(_ baslik: String, not: String, @ViewBuilder icerik: @escaping () -> Icerik) {
        self.init(baslik: baslik, sag: { Text(not) }, icerik: icerik)
    }
}

/// 4 pt ızgara.
extension Tema {
    static let b1: CGFloat = 4
    static let b2: CGFloat = 8
    static let b3: CGFloat = 12
    static let b4: CGFloat = 16
    static let b5: CGFloat = 20
}

/// Durum noktası.
struct Nokta: View {
    var renk: Color
    var boyut: CGFloat = 10

    var body: some View { Circle().fill(renk).frame(width: boyut, height: boyut) }
}

/// Büyük sayı, birimleri küçük: "3 dk 47 sn", "%42", "71 °C", "7,3 GB". Rakam içeren parça büyük yazılır.
struct BuyukSayi: View {
    var metin: String
    var boyut: CGFloat = 22
    var renk: Color = Tema.y1

    var body: some View {
        let parcalar = metin.split(separator: " ").map(String.init)
        parcalar.enumerated().reduce(Text("")) { t, e in
            let sayi = e.element.contains(where: \.isNumber)
            let bosluk = e.offset == 0 ? "" : (sayi ? " " : "\u{2009}")
            return t + Text(bosluk + e.element)
                .font(sayi ? Tema.yazi(boyut, .semibold) : Tema.yazi(12))
                .foregroundColor(sayi ? renk : Tema.y2)
        }
        .lineLimit(1)
    }
}

/// Etiket ve altında büyük sayı (tasarımdaki .stat).
struct Istatistik: View {
    var etiket: String
    var deger: String
    var boyut: CGFloat = 22
    var renk: Color = Tema.y1

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etiket).font(Tema.yazi(12)).foregroundStyle(Tema.y2).lineLimit(1)
            BuyukSayi(metin: deger, boyut: boyut, renk: renk)
        }
    }
}

/// İnce dolan çubuk (.mini, 4 pt).
struct MiniCubuk: View {
    var oran: Double
    var renk: Color = Tema.uygulama
    var yukseklik: CGFloat = 4

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Tema.ray)
                Capsule().fill(renk).frame(width: max(0, g.size.width * min(1, max(0, oran))))
            }
        }
        .frame(height: yukseklik)
        .accessibilityHidden(true)
    }
}

/// Bölmeli seçim (.seg): yumuşak zemin, seçili bölme açık gri.
struct Bolmeli<T: Hashable>: View {
    var secenekler: [T]
    var secili: T
    var ad: (T) -> String
    var etkin = true
    /// Yazı boyu; dar yerde (menü paneli) küçülür.
    var yazi: CGFloat = 12
    var sec: (T) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(secenekler, id: \.self) { s in
                Button { sec(s) } label: {
                    Text(ad(s)).font(Tema.yazi(yazi, s == secili ? .medium : .regular))
                        .foregroundStyle(s == secili ? Tema.y1 : Tema.y2).lineLimit(1)
                        .frame(maxWidth: .infinity).padding(.vertical, 3).padding(.horizontal, yazi < 12 ? 1 : 4)
                        .background(s == secili ? Tema.bolmeliSecili : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(s == secili ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Tema.bolmeli, in: RoundedRectangle(cornerRadius: 7))
        .disabled(!etkin)
        .opacity(etkin ? 1 : 0.5)
    }
}

/// Düz düğme (.btn): ince çerçeve, hafif zemin.
struct DuzDugme: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Tema.yazi(12)).foregroundStyle(Tema.y1).lineLimit(1)
            .padding(.horizontal, 11).padding(.vertical, 4)
            .background(configuration.isPressed ? Tema.bolmeliSecili : Tema.dugme, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tema.cizgi, lineWidth: 1))
    }
}

/// Kullanıcının yapması gereken tek eylem (ör. bekleyen işi "Başlat"): dolu mavi. Ekranda aynı anda bir tane olur.
struct AnaDugme: ButtonStyle {
    var kucuk = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Tema.yazi(kucuk ? 11.5 : 12, .semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, kucuk ? 10 : 12).padding(.vertical, kucuk ? 3 : 5)
            .background(Tema.mavi.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: kucuk ? 5 : 6))
    }
}

/// Kuyruğu açıp kapatan anahtar.
struct KuyrukAnahtari: View {
    @ObservedObject var d: Durum

    var body: some View {
        Toggle("Kuyruk açık", isOn: Binding(get: { d.ayarlar.etkin }, set: { v in d.ayarKaydet { $0.etkin = v } }))
            .toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Tema.mavi)
    }
}

/// Bellek çubuğu: açık uygulamalar gri, koşan işler mavi, kalanı iz (yeni işe yer).
struct BellekCubugu: View {
    var uygulamaMB: Int
    var islerMB: Int
    var ramMB: Int
    var yukseklik: CGFloat = 18
    var yaricap: CGFloat = 5

    var body: some View {
        GeometryReader { g in
            let w = g.size.width / CGFloat(max(1, ramMB))
            let u = min(g.size.width, CGFloat(uygulamaMB) * w)
            HStack(spacing: 0) {
                Tema.uygulama.frame(width: u)
                Tema.mavi.frame(width: min(g.size.width - u, CGFloat(islerMB) * w))
                Spacer(minLength: 0)
            }
        }
        .frame(height: yukseklik)
        .background(Tema.ray)
        .clipShape(RoundedRectangle(cornerRadius: yaricap))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bellek: açık uygulamalar \(Metin.bellek(mb: uygulamaMB)), koşan işler \(Metin.bellek(mb: islerMB))")
    }
}
