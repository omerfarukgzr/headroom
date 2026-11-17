import HeadroomCore
import SwiftUI

/// Bellek baskısının son 30 dakikası (tasarımdaki alan grafiği): altı soluk yeşil, zorlanılan yer turuncu,
/// sıkışılan yer kırmızı; üst kenar yeşil çizgi. Yükseklik hızın kapanma eşiğine oranıdır, kesik çizgi eşiktir.
struct BaskiGrafigi: View {
    var ornekler: [GrafikOrnegi]
    var simdi: Double
    var aralik: Double = 1800

    var body: some View {
        let o = ornekler.filter { simdi - $0.zaman <= aralik }.sorted { $0.zaman < $1.zaman }
        VStack(spacing: 4) {
            if o.count < 2 {
                Text("Ölçüm birikiyor, birkaç dakika içinde görünür").font(Tema.yazi(12)).foregroundStyle(Tema.y3)
                    .frame(maxWidth: .infinity, minHeight: 96)
            } else {
                Canvas { ctx, boyut in ciz(ctx, boyut, o) }
                    .frame(height: 96)
                    .overlay(alignment: .topLeading) { etiket(o) }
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

    var body: some View {
        Canvas { ctx, boyut in
            guard ornekler.count >= 2 else { return }
            let d = ornekler.map(\.deger)
            let alt = d.min() ?? 0
            let ust = max((d.max() ?? 0), alt + enAzAralik)
            let bas = ornekler.first?.zaman ?? 0
            let sure = max(1, (ornekler.last?.zaman ?? 1) - bas)
            var p = Path()
            for (i, o) in ornekler.enumerated() {
                let n = CGPoint(x: boyut.width * CGFloat((o.zaman - bas) / sure),
                                y: 2 + (boyut.height - 4) * CGFloat(1 - (o.deger - alt) / (ust - alt)))
                if i == 0 { p.move(to: n) } else { p.addLine(to: n) }
            }
            ctx.stroke(p, with: .color(renk), lineWidth: 1.5)
        }
        .frame(height: 26)
        .accessibilityHidden(true)
    }
}
