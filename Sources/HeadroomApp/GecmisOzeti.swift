import HeadroomCore
import SwiftUI

/// Komut + proje başına özet satırı.
struct KomutOzeti: Identifiable {
    var ad: String
    var proje: String
    var kosu: Int
    var ortalamaSure: Double?
    var ortalamaBekleme: Double
    var tepeMB: Int?
    var bellektenDuran: Int
    var id: String { ad + "\u{0}" + proje }
}

/// "Gün boyunca" grafiğinin bir dilimi: o dilimde koşan iş sayısı ve en kötü bellek baskısı.
struct GunDilimi {
    var bas: Double
    var isSayisi: Int
    var baski: BaskiSeviyesi?
}

extension Durum {
    /// Seçili dönemin başı ve sonu.
    var donemAraligi: (bas: Double, son: Double) {
        let gunBasi = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: simdi)).timeIntervalSince1970
        switch gecmisDonem {
        case .bugun: return (gunBasi, simdi)
        case .dun: return (gunBasi - 86400, gunBasi)
        case .hafta: return (gunBasi - 6 * 86400, simdi)
        }
    }

    /// Seçili dönemde başlayan işler, en yenisi başta. Reddedilen komutlar burada yok (`donemRetleri`).
    var donemIsleri: [GecmisKaydi] {
        let a = donemAraligi
        return gecmis.filter { !$0.kayit.reddedildi && $0.kayit.baslama >= a.bas && $0.kayit.baslama < a.son }
    }

    /// Seçili dönemde "bu Mac'te koşmayan komutlar" kuralıyla reddedilenler.
    var donemRetleri: [GecmisKaydi] {
        let a = donemAraligi
        return gecmis.filter { $0.kayit.reddedildi && $0.kayit.baslama >= a.bas && $0.kayit.baslama < a.son }
    }

    /// En çok bellek kullanandan aza.
    func komutOzetleri(_ isler: [GecmisKaydi]) -> [KomutOzeti] {
        Dictionary(grouping: isler) { $0.ad + "\u{0}" + $0.proje }.values.map { liste in
            let sureler = liste.compactMap(\.kayit.sure)
            return KomutOzeti(ad: liste[0].ad, proje: liste[0].proje, kosu: liste.count,
                              ortalamaSure: sureler.isEmpty ? nil : sureler.reduce(0, +) / Double(sureler.count),
                              ortalamaBekleme: liste.map(\.kayit.bekleme).reduce(0, +) / Double(liste.count),
                              tepeMB: liste.compactMap(\.kayit.tepeMB).max(),
                              bellektenDuran: liste.filter { [.bellek, .supheli, .kacak].contains(Gecmis.tur($0.kayit)) }.count)
        }
        .sorted { ($0.tepeMB ?? -1, $0.kosu) > ($1.tepeMB ?? -1, $1.kosu) }
    }

    /// Dilim uzunluğu: gün için yarım saat, hafta için bir gün.
    var dilimSuresi: Double { gecmisDonem == .hafta ? 86400 : 1800 }

    /// Dönemin dilimleri: ilk işin diliminden dönemin sonuna (bugünse şu ana) kadar.
    func gunDilimleri(_ isler: [GecmisKaydi]) -> [GunDilimi] {
        let a = donemAraligi
        let dilim = dilimSuresi
        let ilk = isler.map(\.kayit.baslama).min() ?? a.bas
        let bas = gecmisDonem == .hafta ? a.bas : a.bas + ((ilk - a.bas) / dilim).rounded(.down) * dilim
        let son = gecmisDonem == .dun ? a.son : max(simdi, bas + dilim)
        var sonuc: [GunDilimi] = []
        var t = bas
        while t < son, sonuc.count < 400 {
            let bitis = t + dilim
            let sayi = isler.filter { i in
                let bitti = i.kayit.baslama + (i.kayit.sure ?? max(0, simdi - i.kayit.baslama))
                return i.kayit.baslama < bitis && bitti >= t
            }.count
            let baski = olcumler.filter { $0.zaman >= t && $0.zaman < bitis }.map { $0.baski(ayarlar) }.max()
            sonuc.append(GunDilimi(bas: t, isSayisi: sayi, baski: baski))
            t = bitis
        }
        return sonuc
    }

    /// Şeridin altındaki cümle: dönemdeki en uzun sıkışma.
    var seritCumlesi: String {
        let a = donemAraligi
        let kayitlar = olcumler.filter { $0.zaman >= a.bas && $0.zaman < a.son }
        guard !kayitlar.isEmpty else { return "Alt şerit bellek baskısı: bu dönem için ölçüm yok." }
        var parcalar: [(bas: Double, son: Double)] = []
        for k in kayitlar where k.sikisma {
            if let s = parcalar.last, k.zaman - s.son <= 180 {
                parcalar[parcalar.count - 1].son = k.zaman
            } else {
                parcalar.append((k.zaman, k.zaman))
            }
        }
        let saat: (Double) -> String = { self.gecmisDonem == .hafta ? Metin.saat($0) : Metin.saatYalin($0) }
        if let en = parcalar.max(by: { $0.son - $0.bas < $1.son - $1.bas }) {
            let ek = parcalar.count > 1 ? " Dönemde \(parcalar.count) kez sıkıştı." : ""
            let zaman = en.son - en.bas < 60 ? "\(saat(en.bas)) civarında" : "\(saat(en.bas)) ile \(saat(en.son + 60)) arasında"
            return "Alt şerit bellek baskısı: \(zaman) sıkıştı, kuyruk yeni iş başlatmadı.\(ek)"
        }
        let zor = kayitlar.filter { $0.baski(ayarlar) == .zorlaniyor }.count
        if zor > 0 { return "Alt şerit bellek baskısı: sıkışma olmadı, \(zor) dakika zorlandı." }
        return "Alt şerit bellek baskısı: dönem boyunca sakin."
    }
}

/// Gün boyunca: dilim başına koşan iş sayısı (mavi çubuk), altında bellek baskısı şeridi.
struct GunGrafigi: View {
    var dilimler: [GunDilimi]
    var hafta: Bool
    @State private var imlec: CGFloat?

    /// Canvas ile üstüne gelme katmanının ortak ölçüleri.
    private let sol: CGFloat = 34
    private let grafik: CGFloat = 76
    private let ustBosluk: CGFloat = 8

    var body: some View {
        let enCok = max(2, dilimler.map(\.isSayisi).max() ?? 0)
        let ust = Double(((enCok + 1) / 2) * 2)
        Canvas { ctx, boyut in
            let w = boyut.width - sol
            let n = CGFloat(max(1, dilimler.count))
            let adim = w / n
            for (i, deger) in [ust, ust / 2, 0].enumerated() {
                let y = ustBosluk + grafik * CGFloat(i) / 2
                var p = Path()
                p.move(to: CGPoint(x: sol, y: y))
                p.addLine(to: CGPoint(x: boyut.width, y: y))
                ctx.stroke(p, with: .color(.white.opacity(0.07)))
                ctx.draw(Text("\(Int(deger))").font(Tema.yazi(10)).foregroundColor(Tema.y3),
                         at: CGPoint(x: sol - 6, y: y), anchor: .trailing)
            }
            for (i, d) in dilimler.enumerated() {
                let x = sol + CGFloat(i) * adim
                let h = grafik * CGFloat(Double(d.isSayisi) / ust)
                if d.isSayisi > 0 {
                    let kutu = CGRect(x: x + adim * 0.14, y: ustBosluk + grafik - h, width: max(1, adim * 0.72), height: h)
                    ctx.fill(Path(roundedRect: kutu, cornerRadius: min(2, kutu.width / 2)), with: .color(Tema.mavi))
                }
                let serit = CGRect(x: x, y: ustBosluk + grafik + 12, width: adim + 0.5, height: 8)
                let renk: Color = d.baski.map { $0 == .sakin ? Tema.yesil.opacity(0.7) : $0.renk } ?? Tema.ray
                ctx.fill(Path(serit), with: .color(renk))
            }
            // Etiketler en az 56 pt aralıkla.
            let sik = max(1, Int((56 / adim).rounded(.up)))
            for (i, d) in dilimler.enumerated() where i % sik == 0 {
                let metin = hafta ? Metin.gun(d.bas) : Metin.saatYalin(d.bas)
                ctx.draw(Text(metin).font(Tema.yazi(10)).foregroundColor(Tema.y3),
                         at: CGPoint(x: sol + (CGFloat(i) + 0.5) * adim, y: ustBosluk + grafik + 34), anchor: .center)
            }
        }
        .frame(height: 126)
        .overlay { GeometryReader { g in ipucu(g.size) } }
        .uzerindeGezin($imlec)
        .accessibilityLabel(hafta ? "Gün başına koşan iş sayısı ve bellek baskısı" : "Yarım saatlik dilimlerde koşan iş sayısı ve bellek baskısı")
    }

    /// İmlecin altındaki dilim: soluk vurgu, ortasında kılavuz ve "14:00–14:30 · 3 iş · sakin".
    @ViewBuilder private func ipucu(_ boyut: CGSize) -> some View {
        let adim = (boyut.width - sol) / CGFloat(max(1, dilimler.count))
        if let x = imlec, x >= sol, !dilimler.isEmpty {
            let i = min(dilimler.count - 1, Int((x - sol) / adim))
            let d = dilimler[i]
            let sure = dilimler.count > 1 ? dilimler[1].bas - dilimler[0].bas : (hafta ? 86400 : 1800)
            let zaman = hafta ? Metin.gun(d.bas) : "\(Metin.saatYalin(d.bas))–\(Metin.saatYalin(d.bas + sure))"
            let baski = d.baski?.gecmisAdi ?? "ölçüm yok"
            let orta = sol + (CGFloat(i) + 0.5) * adim
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white.opacity(0.05))
                    .frame(width: adim, height: grafik + 20)
                    .offset(x: sol + CGFloat(i) * adim, y: ustBosluk)
                Kilavuz(x: orta, nokta: nil, renk: Tema.mavi, metin: "\(zaman) · \(d.isSayisi) iş · \(baski)")
                    .frame(height: ustBosluk + grafik + 20)
            }
            .frame(width: boyut.width, height: boyut.height, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }
}
