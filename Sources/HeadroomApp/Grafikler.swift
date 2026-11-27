import HeadroomCore
import SwiftUI

/// Bellek baskısının son 30 dakikası (tasarımdaki alan grafiği): altı soluk yeşil, zorlanılan yer turuncu,
/// sıkışılan yer kırmızı; üst kenar yeşil çizgi. Yükseklik hızın kapanma eşiğine oranıdır, kesik çizgi eşiktir.
struct BaskiGrafigi: View {
    var ornekler: [GrafikOrnegi]
    var simdi: Double
    var aralik: Double = 1800
    @State private var imlec: CGFloat?

    var body: some View {
        let o = ornekler.filter { simdi - $0.zaman <= aralik }.sorted { $0.zaman < $1.zaman }
        VStack(spacing: 4) {
            if o.count < 2 {
                Text("Ölçüm birikiyor, birkaç dakika içinde görünür").font(Tema.yazi(12)).foregroundStyle(Tema.y3)
                    .frame(maxWidth: .infinity, minHeight: 96)
            } else {
                Canvas { ctx, boyut in ciz(ctx, boyut, o) }
                    .frame(height: 96)
                    .overlay(alignment: .topLeading) { if imlec == nil { etiket(o) } }
                    .overlay { GeometryReader { g in ipucu(o, g.size) } }
                    .uzerindeGezin($imlec)
            }
            HStack {
                Text("\(Int(aralik / 60)) dk önce")
                Spacer()
                Text("şimdi")
            }
            .font(Tema.yazi(10)).foregroundStyle(Tema.y3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Son \(Int(aralik / 60)) dakikanın bellek baskısı")
    }

    private func ust(_ o: [GrafikOrnegi]) -> Double { max(1.6, (o.map(\.deger).max() ?? 0) * 1.1) }

    /// Grafiğin üstünde etikete ayrılan şerit: en yüksek tepe bile bunun altında kalır, "22:17 sıkıştı" çizgiye binmez.
    private let etiketPayi: CGFloat = 16

    private func nokta(_ g: GrafikOrnegi, _ boyut: CGSize, _ ust: Double) -> CGPoint {
        let x = boyut.width * CGFloat(1 - (simdi - g.zaman) / aralik)
        let y = etiketPayi + (boyut.height - etiketPayi) * CGFloat(1 - min(1, g.deger / ust))
        return CGPoint(x: x, y: min(boyut.height - 1, y))
    }

    private func ciz(_ ctx: GraphicsContext, _ boyut: CGSize, _ o: [GrafikOrnegi]) {
        let ust = ust(o)
        let noktalar = o.map { nokta($0, boyut, ust) }
        let taban = boyut.height
        var cizgi = Path()
        cizgi.move(to: CGPoint(x: 0, y: taban + 0.5))
        cizgi.addLine(to: CGPoint(x: boyut.width, y: taban + 0.5))
        ctx.stroke(cizgi, with: .color(Tema.ray))
        let esik = etiketPayi + (taban - etiketPayi) * CGFloat(1 - 1 / ust)
        var kesik = Path()
        kesik.move(to: CGPoint(x: 0, y: esik))
        kesik.addLine(to: CGPoint(x: boyut.width, y: esik))
        ctx.stroke(kesik, with: .color(.white.opacity(0.06)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

        var alan = Path()
        alan.move(to: CGPoint(x: noktalar[0].x, y: taban))
        noktalar.forEach { alan.addLine(to: $0) }
        alan.addLine(to: CGPoint(x: noktalar[noktalar.count - 1].x, y: taban))
        alan.closeSubpath()
        ctx.fill(alan, with: .color(Tema.yesil.opacity(0.28)))
        // Zorlanma ve sıkışma dilimleri: ardışık iki örnek arasındaki parça, kötü olanın rengiyle.
        for i in 1..<o.count where max(o[i].seviye, o[i - 1].seviye) > .sakin {
            let s = max(o[i].seviye, o[i - 1].seviye)
            var p = Path()
            p.move(to: CGPoint(x: noktalar[i - 1].x, y: taban))
            p.addLine(to: noktalar[i - 1])
            p.addLine(to: noktalar[i])
            p.addLine(to: CGPoint(x: noktalar[i].x, y: taban))
            p.closeSubpath()
            ctx.fill(p, with: .color(s.renk.opacity(0.55)))
        }
        var kenar = Path()
        kenar.addLines(noktalar)
        ctx.stroke(kenar, with: .color(Tema.yesil), lineWidth: 1.5)
    }

    /// İmlecin altındaki ölçüm: saat, kademe ve eşiğe göre hız.
    @ViewBuilder private func ipucu(_ o: [GrafikOrnegi], _ boyut: CGSize) -> some View {
        if let x = imlec, let g = enYakin(o, zaman: simdi - aralik * Double(1 - x / max(1, boyut.width))) {
            let p = nokta(g, boyut, ust(o))
            Kilavuz(x: p.x, nokta: p, renk: g.seviye == .sakin ? Tema.yesil : g.seviye.renk,
                    metin: "\(Metin.saatYalin(g.zaman)) · \(g.seviye.gecmisAdi) · eşiğe göre \(Metin.yuzde(g.deger * 100))")
        }
    }

    /// Son zorlanmanın en yüksek noktasının üstünde "11:52 zorlandı".
    private func sonZorlanma(_ o: [GrafikOrnegi]) -> (tepe: GrafikOrnegi, kotu: BaskiSeviyesi)? {
        guard let son = o.lastIndex(where: { $0.seviye > .sakin }) else { return nil }
        var bas = son
        while bas > 0, o[bas - 1].seviye > .sakin { bas -= 1 }
        let dilim = o[bas...son]
        return (dilim.max { $0.deger < $1.deger } ?? o[son], dilim.map(\.seviye).max() ?? .zorlaniyor)
    }

    @ViewBuilder private func etiket(_ o: [GrafikOrnegi]) -> some View {
        if let z = sonZorlanma(o) {
            GeometryReader { g in
                let p = nokta(z.tepe, g.size, ust(o))
                Text("\(Metin.saatYalin(z.tepe.zaman)) \(z.kotu == .sikisti ? "sıkıştı" : "zorlandı")")
                    .font(Tema.yazi(10)).foregroundStyle(Tema.y2).fixedSize()
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    // Yanındaki daha yüksek bir tepe etiketin altından geçse bile yazı okunur kalsın.
                    .background(Tema.zemin.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                    .position(x: min(max(p.x, 48), g.size.width - 48), y: max(7, p.y - 9))
            }
        }
    }
}

/// Küçük çizgi grafiği (işlemci, sıcaklık): son 5 dakika, en düşük ile en yüksek arası.
struct Kivrim: View {
    var ornekler: [GrafikOrnegi]
    var renk: Color
    /// Ölçeğin en az aralığı: düz seyirde çizgi titremesin.
    var enAzAralik: Double = 10
    /// Üstüne gelince balonda değerin yazılışı ("%43", "72 °C").
    var bicim: (Double) -> String = { Metin.yuzde($0) }
    @State private var imlec: CGFloat?

    var body: some View {
        Canvas { ctx, boyut in
            guard ornekler.count >= 2 else { return }
            var p = Path()
            for (i, o) in ornekler.enumerated() {
                let n = nokta(o, boyut)
                if i == 0 { p.move(to: n) } else { p.addLine(to: n) }
            }
            ctx.stroke(p, with: .color(renk), lineWidth: 1.5)
        }
        .frame(height: 26)
        .overlay {
            GeometryReader { g in
                if let x = imlec, ornekler.count >= 2,
                   let o = enYakin(ornekler, zaman: bas + sure * Double(x / max(1, g.size.width))) {
                    let n = nokta(o, g.size)
                    Kilavuz(x: n.x, nokta: n, renk: renk, metin: "\(Metin.saatSaniye(o.zaman)) · \(bicim(o.deger))")
                }
            }
        }
        .uzerindeGezin($imlec)
        .accessibilityHidden(true)
    }

    private var bas: Double { ornekler.first?.zaman ?? 0 }
    private var sure: Double { max(1, (ornekler.last?.zaman ?? 1) - bas) }

    private func nokta(_ o: GrafikOrnegi, _ boyut: CGSize) -> CGPoint {
        let d = ornekler.map(\.deger)
        let alt = d.min() ?? 0
        let ust = max((d.max() ?? 0), alt + enAzAralik)
        return CGPoint(x: boyut.width * CGFloat((o.zaman - bas) / sure),
                       y: 2 + (boyut.height - 4) * CGFloat(1 - (o.deger - alt) / (ust - alt)))
    }
}

/// Zamanı verilen ana en yakın örnek.
func enYakin(_ o: [GrafikOrnegi], zaman: Double) -> GrafikOrnegi? {
    o.min { abs($0.zaman - zaman) < abs($1.zaman - zaman) }
}

extension BaskiSeviyesi {
    /// Geçmiş için kısa ad: "sakin", "zorlandı", "sıkıştı".
    var gecmisAdi: String {
        switch self {
        case .sakin: return "sakin"
        case .zorlaniyor: return "zorlandı"
        case .sikisti: return "sıkıştı"
        }
    }
}

extension View {
    /// İmleç grafiğin üstündeyken yatay konumu `imlec`e yazar, çıkınca nil yapar.
    func uzerindeGezin(_ imlec: Binding<CGFloat?>) -> some View {
        contentShape(Rectangle()).onContinuousHover(coordinateSpace: .local) { faz in
            switch faz {
            case .active(let p): imlec.wrappedValue = p.x
            case .ended: imlec.wrappedValue = nil
            }
        }
    }
}

/// Grafiğin üstüne gelince: dikey kılavuz çizgi, çizgi üstünde nokta ve üstte küçük balon.
/// Balon imlecin sağında durur, grafiğin sağ yarısında soluna geçer; böylece kenardan taşmaz.
struct Kilavuz: View {
    var x: CGFloat
    var nokta: CGPoint?
    var renk: Color
    var metin: String

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: g.size.height))
                }
                .stroke(Color.white.opacity(0.28), lineWidth: 1)
                if let n = nokta {
                    Circle().fill(renk).frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Tema.zemin, lineWidth: 1.5))
                        .position(n)
                }
                Text(metin)
                    .font(Tema.yazi(10, .medium)).foregroundStyle(Tema.y1).monospacedDigit().fixedSize()
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Tema.panel, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Tema.pencereCizgi, lineWidth: 0.5))
                    .alignmentGuide(.leading) { d in x < g.size.width / 2 ? -(x + 6) : d.width - (x - 6) }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
    }
}
