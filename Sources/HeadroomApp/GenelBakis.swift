import HeadroomCore
import SwiftUI

/// "En çok yer tutanlar" satırı.
struct YerTutan: Identifiable {
    var ad: String
    var not: String?
    var mb: Int
    var kuyrukIsi: Bool
    var id: String { ad + (not ?? "") }
}

extension Durum {
    /// Claude oturumları tek satırda toplanır (koşan kuyruk işleri ayrı satırdır, oturumların toplamından düşülür);
    /// uygulamalar süreç sayısıyla. En büyük beş.
    var yerTutanlar: [YerTutan] {
        var satirlar: [YerTutan] = []
        let claude = gruplar.filter { $0.tur == .claude }
        if !claude.isEmpty {
            let mb = Int(claude.reduce(UInt64(0)) { $0 + $1.bellek } / 1_048_576) - islerMB
            satirlar.append(YerTutan(ad: "Claude oturumları", not: "\(claude.count) oturum", mb: max(0, mb), kuyrukIsi: false))
        }
        for g in gruplar where g.tur != .claude {
            satirlar.append(YerTutan(ad: g.ad, not: g.adet > 1 ? "\(g.adet) süreç" : nil, mb: Int(g.bellek / 1_048_576),
                                     kuyrukIsi: false))
        }
        for k in gorunum.kosanlar {
            satirlar.append(YerTutan(ad: k.gorunenAd, not: k.gorunenProje, mb: k.canliMB ?? k.tahmin(ayarlar), kuyrukIsi: true))
        }
        return Array(satirlar.sorted { $0.mb > $1.mb }.prefix(5))
    }

    /// Son 30 dakikanın baskısı: canlı örnekler, öncesi ölçüm günlüğünden.
    var baskiSerisi: [GrafikOrnegi] {
        let ilk = baskiGecmisi.first?.zaman ?? simdi
        let eski = olcumler.filter { simdi - $0.zaman <= 1800 && $0.zaman < ilk - 30 }
            .map { GrafikOrnegi(zaman: $0.zaman, deger: $0.oran(ayarlar), seviye: $0.baski(ayarlar)) }
        return eski + baskiGecmisi
    }
}

/// Genel bakış: durum cümlesi, belleğin nereye gittiği, en çok yer tutanlar ve baskı; altta işlemci, sıcaklık, fan.
struct GenelBakis: View {
    @ObservedObject var d: Durum

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                DurumBasligi(cumle: d.durumCumlesi).frame(maxWidth: .infinity, alignment: .leading)
                if let b = d.elleBekleyen {
                    Button("\(b.gorunenAd) başlat") { d.elleBaslat(b) }.buttonStyle(AnaDugme()).padding(.top, 4)
                }
            }
            bellek
            HStack(alignment: .top, spacing: 18) {
                yerTutanlar.frame(maxWidth: .infinity)
                Kutu(baslik: "Bellek baskısı", sag: { BaskiGostergesi(seviye: d.baski) }) {
                    // Yüklenirken grafik aynı yeri tutar ama görünmez (kendi "ölçüm birikiyor" yazısı da), üstünde işaret durur.
                    BaskiGrafigi(ornekler: d.olcumYuklendi ? d.baskiSerisi : [], simdi: d.simdi)
                        .opacity(d.olcumYuklendi ? 1 : 0)
                        .overlay { if !d.olcumYuklendi { Yukleniyor() } }
                }
                .frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            Kutu {
                OranliSatir(oranlar: [1, 1, 1.5], aralik: 18) {
                    islemci
                    sicaklik
                    FanDenetimi(d: d)
                }
            }
        }
    }

    // MARK: Bellek

    private var bellek: some View {
        let ram = d.makine.ramMB
        let bos = d.bellekDurumu.bosMB
        return Kutu("Bellek", not: Metin.ram(d.makine.ram)) {
            BellekCubugu(uygulamaMB: d.uygulamaMB, islerMB: d.islerMB, ramMB: ram)
            HStack(spacing: 22) {
                anahtar(Tema.uygulama, "Açık uygulamalar", d.uygulamaMB)
                anahtar(Tema.mavi, "Koşan işler", d.islerMB)
                anahtar(Tema.ray, "Yeni işe yer", bos)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text("Swap").foregroundStyle(Tema.y2)
                    Text(Metin.bellek(d.makine.swapKullanilan)).fontWeight(.medium)
                }
            }
            .font(Tema.yazi(12)).lineLimit(1).padding(.top, 10)
            VStack(alignment: .leading, spacing: 0) {
                Ayrac().padding(.bottom, 10)
                HStack(spacing: Tema.b2) {
                    Nokta(renk: bellekNotu.renk, boyut: 7)
                    Text(bellekNotu.metin).foregroundStyle(Tema.y2).lineLimit(2)
                }
            }
            .padding(.top, 12)
        }
    }

    private func anahtar(_ renk: Color, _ ad: String, _ mb: Int) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(renk).frame(width: 9, height: 9)
            Text(ad).foregroundStyle(Tema.y2)
            Text(Metin.bellek(mb: mb)).fontWeight(.medium)
        }
        .fixedSize()
    }

    /// Çubuğun altındaki not: sıradaki işin isteği ve ne zaman başlayacağı.
    private var bellekNotu: (metin: String, renk: Color) {
        guard let b = d.gorunum.bekleyenler.first else {
            return ("Bekleyen iş yok. Yeni iş \(Metin.bellek(mb: d.bellekDurumu.bosMB)) belleğe kadar hemen başlar.",
                    d.ayarlar.etkin ? Tema.yesil : Tema.y3)
        }
        let istek = Metin.bellek(mb: b.tahmin(d.ayarlar))
        switch d.beklemeTuru(b) {
        case .bellek:
            if let y = d.yerAcma(b), y.sonraBosMB >= b.tahmin(d.ayarlar) {
                return ("Sıradaki \(b.gorunenAd) \(istek) istiyor. \(y.bilet.gorunenAd) bitince başlar.", Tema.turuncu)
            }
            return ("Sıradaki \(b.gorunenAd) \(istek) istiyor. Koşan işlerden biri bitince başlar.", Tema.turuncu)
        case .buyukIs:
            return ("Sıradaki \(b.gorunenAd) \(istek) istiyor. Kuyrukta başka iş kalmayınca tek başına başlar.", Tema.turuncu)
        default:
            return ("Sıradaki \(b.gorunenAd): \(d.beklemeKisa(b).lowercasedFirst).", d.beklemeRenk(b))
        }
    }

    // MARK: Yer tutanlar

    private var yerTutanlar: some View {
        let satirlar = d.yerTutanlar
        let enCok = max(1, satirlar.first?.mb ?? 1)
        // Süreç taraması pencere açıldıktan bir iki saniye sonra gelir. O ana kadar kart, dolu haliyle aynı boyda
        // beş yer tutucu satır gösterir; veri gelince kart büyüyüp altındakileri itmez.
        // Süreç taraması (iki örnek) gelene kadar: kuyruk işleri tek başına gösterilip sonra liste zıplamasın.
        let yukleniyor = d.gruplar.isEmpty
        let gosterilen = yukleniyor ? GenelBakis.yerTutucular : satirlar
        return Kutu("En çok yer tutanlar", not: yukleniyor ? "ölçülüyor…" : "bellek") {
            ForEach(Array(gosterilen.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Ayrac() }
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Text(s.ad).lineLimit(1).layoutPriority(1)
                        if let n = s.not { Text(n).font(Tema.yazi(12)).foregroundStyle(Tema.y3).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    MiniCubuk(oran: yukleniyor ? 0 : Double(s.mb) / Double(enCok),
                              renk: s.kuyrukIsi ? Tema.mavi : Tema.uygulama).frame(width: 96)
                    Text(Metin.bellek(mb: s.mb)).frame(width: 58, alignment: .trailing)
                }
                .padding(.top, i == 0 ? 0 : 7).padding(.bottom, 7)
                .redacted(reason: yukleniyor ? .placeholder : [])
            }
        }
    }

    /// Yüklenirken çizilen beş satır; metinleri görünmez, yalnız uzunlukları yer tutucunun genişliğini verir.
    private static let yerTutucular: [YerTutan] = [
        ("Claude oturumları", "30 oturum"), ("Google Chrome", "40 süreç"), ("iOS Simülatörü", "168 süreç"),
        ("OrbStack", "2 süreç"), ("iTerm", "52 süreç"),
    ].map { YerTutan(ad: $0.0, not: $0.1, mb: 2400, kuyrukIsi: false) }

    // MARK: İşlemci ve sıcaklık

    private var islemci: some View {
        VStack(alignment: .leading, spacing: 4) {
            Istatistik(etiket: "İşlemci", deger: Metin.yuzde(d.makine.islemci))
            Kivrim(ornekler: d.islemciGecmisi, renk: Tema.mavi)
        }
    }

    private var sicaklik: some View {
        let s = d.fan.sicaklik
        return VStack(alignment: .leading, spacing: 4) {
            Istatistik(etiket: "Sıcaklık", deger: s > 0 ? "\(Int(s.rounded())) °C" : "–",
                       renk: s >= 90 ? Tema.kirmizi : (s >= 80 ? Tema.turuncu : Tema.y1))
            Kivrim(ornekler: d.sicaklikGecmisi, renk: Tema.uygulama, enAzAralik: 6) { "\(Int($0.rounded())) °C" }
        }
    }
}

extension String {
    /// İlk harfi küçültür ("Bellek bekliyor" → "bellek bekliyor"); cümle içine alınırken.
    var lowercasedFirst: String { prefix(1).lowercased(with: Locale(identifier: "tr_TR")) + dropFirst() }
}

/// Durum cümlesi: renkli nokta, büyük başlık, altında olgu satırı. Menü panelinde küçük boyutla.
struct DurumBasligi: View {
    var cumle: DurumCumlesi
    var boyut: CGFloat = 20

    var body: some View {
        let kucuk = boyut < 18
        HStack(alignment: .top, spacing: kucuk ? 10 : 12) {
            Nokta(renk: Tema.renk(cumle.seviye), boyut: kucuk ? 8 : 10).padding(.top, kucuk ? 5 : 8)
            VStack(alignment: .leading, spacing: kucuk ? 1 : 2) {
                Text(cumle.baslik).font(Tema.yazi(boyut, .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(cumle.olgu).font(Tema.yazi(kucuk ? 12 : 13)).foregroundStyle(Tema.y2).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Çocukları verilen oranlarla yan yana dizer (tasarımdaki 1fr 1fr 1.5fr).
struct OranliSatir: Layout {
    var oranlar: [CGFloat]
    var aralik: CGFloat

    private func genislikler(_ toplam: CGFloat, _ adet: Int) -> [CGFloat] {
        let o = (0..<adet).map { $0 < oranlar.count ? oranlar[$0] : 1 }
        let net = max(0, toplam - aralik * CGFloat(max(0, adet - 1)))
        let birim = net / max(1, o.reduce(0, +))
        return o.map { $0 * birim }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 600
        let g = genislikler(w, subviews.count)
        let h = subviews.enumerated().map { $1.sizeThatFits(ProposedViewSize(width: g[$0], height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let g = genislikler(bounds.width, subviews.count)
        var x = bounds.minX
        for (i, s) in subviews.enumerated() {
            s.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: g[i], height: bounds.height))
            x += g[i] + aralik
        }
    }
}
