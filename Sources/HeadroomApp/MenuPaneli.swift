import HeadroomCore
import SwiftUI

/// Menü çubuğundaki simgeye tıklayınca açılan panel (320): durum cümlesi, bellek çubuğu, işlemci ve sıcaklık,
/// fan denetimi (genel bakışınkinin sıkı hali), koşan ve bekleyen işler; altta "Headroom'u aç" ve "Ayarlar…".
struct MenuPaneli: View {
    @ObservedObject var d: Durum
    var pencereyiAc: () -> Void
    var ayarlariAc: () -> Void

    var body: some View {
        let cumle = d.durumCumlesi
        VStack(alignment: .leading, spacing: 12) {
            DurumBasligi(cumle: cumle.seviye == .kapali ? cumle
                            : DurumCumlesi(cumle.seviye, cumle.baslik, "\(Metin.bellek(mb: d.bellekDurumu.bosMB)) yer var"),
                         boyut: 14)
            BellekCubugu(uygulamaMB: d.uygulamaMB, islerMB: d.islerMB, ramMB: d.makine.ramMB, yukseklik: 10, yaricap: 4)
            HStack(alignment: .top, spacing: 8) {
                Istatistik(etiket: "İşlemci", deger: Metin.yuzde(d.makine.islemci), boyut: 16).frame(maxWidth: .infinity, alignment: .leading)
                Istatistik(etiket: "Sıcaklık", deger: d.fan.sicaklik > 0 ? "\(Int(d.fan.sicaklik.rounded())) °C" : "–", boyut: 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Ayrac()
            // Fan, pencerenin genel bakışındaki bileşenin sıkı hali; devir sayısı burada.
            FanDenetimi(d: d, siki: true)
            if d.ayarlar.etkin, !(d.gorunum.kosanlar.isEmpty && d.gorunum.bekleyenler.isEmpty && d.gorunum.rezerveler.isEmpty) {
                Ayrac()
                isler
            }
            Ayrac()
            HStack {
                Button("Headroom'u aç", action: pencereyiAc).buttonStyle(DuzDugme())
                Spacer()
                Button("Ayarlar…", action: ayarlariAc).buttonStyle(DuzDugme())
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(Tema.panel)
        .foregroundStyle(Tema.y1)
        .font(Tema.yazi(13))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var isler: some View {
        let kosan = d.gorunum.kosanlar
        let bekleyen = d.gorunum.bekleyenler + d.gorunum.rezerveler
        if !kosan.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                etiket("Koşuyor")
                ForEach(kosan.prefix(3)) { b in
                    if b.duraklatildi {
                        satir(.duraklatildi, b, Text("duraklatıldı").foregroundColor(Tema.turuncu))
                    } else {
                        satir(.kosuyor, b, Text(Metin.bellek(mb: (b.canliMB ?? 0) > 0 ? b.canliMB! : b.tahmin(d.ayarlar))))
                    }
                }
                if kosan.count > 3 { dahaFazla(kosan.count - 3) }
            }
        }
        if !bekleyen.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                etiket("Bekliyor")
                ForEach(Array(bekleyen.prefix(3).enumerated()), id: \.element.id) { i, b in
                    let tutulan = i >= d.gorunum.bekleyenler.count
                    let onay = d.beklemeTuru(b) == .onay
                    satir(onay ? .onay : tutulan ? .tutuluyor : .sirada(i + 1), b) {
                        if d.elleBaslatilir(b) {
                            Button("Başlat") { d.elleBaslat(b) }.buttonStyle(AnaDugme(kucuk: true))
                        } else {
                            Text(tutulan && !d.sogumada(b) && !onay ? "yeri tutuluyor" : d.menuNedeni(b))
                                .foregroundColor(d.beklemeRenk(b) == Tema.turuncu ? Tema.turuncu : Tema.y2)
                        }
                    }
                }
                if bekleyen.count > 3 { dahaFazla(bekleyen.count - 3) }
            }
        }
    }

    private func etiket(_ ad: String) -> some View {
        Text(ad).font(Tema.yazi(11.5, .semibold)).foregroundStyle(Tema.y2).padding(.bottom, 2)
    }

    private func dahaFazla(_ n: Int) -> some View {
        Text("ve \(n) iş daha").font(Tema.yazi(12)).foregroundStyle(Tema.y2).padding(.leading, 27).padding(.vertical, 4)
    }

    /// işaret 18 · "go test · panel" esnek · sağda bellek ya da neden; altında hangi oturumun başlattığı.
    private func satir(_ isaret: Isaret, _ b: Bilet, _ sag: Text) -> some View {
        satir(isaret, b) { sag }
    }

    private func satir<Sag: View>(_ isaret: Isaret, _ b: Bilet, @ViewBuilder _ sag: () -> Sag) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            IsIsareti(isaret: isaret, boyut: 15).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                IsBasligi(ad: b.gorunenAd, proje: b.gorunenProje, agirlik: .medium)
                if !altSatir(b).isEmpty {
                    Text(altSatir(b)).font(Tema.yazi(11.5)).foregroundStyle(Tema.y2)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            sag().font(Tema.yazi(12)).foregroundStyle(Tema.y2).lineLimit(1).fixedSize()
        }
        .padding(.vertical, 4)
        .help(ipucu(b))
    }

    /// "hd-pr-akisi · 1 dk 12 sn": oturum başlığı, koşuyorsa geçen süre.
    private func altSatir(_ b: Bilet) -> String {
        var parca = [b.gorunenOturum].filter { !$0.isEmpty }
        if let bas = b.baslama { parca.append(Metin.kisaSure(d.simdi - bas)) }
        return parca.joined(separator: " · ")
    }

    /// Üstüne gelince: oturum, terminal, komutun tamamı ve tahmin.
    private func ipucu(_ b: Bilet) -> String {
        var s = [b.gorunenOturum + (Durum.dolu(b.tty).map { " · \($0)" } ?? "")]
        if let k = Durum.dolu(b.ozet) { s.append(k) }
        s.append("Tahmin \(Metin.bellek(mb: b.tahmin(d.ayarlar)))")
        return s.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
