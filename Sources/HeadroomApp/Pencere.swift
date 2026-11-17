import HeadroomCore
import SwiftUI

extension Sekme {
    var simge: String {
        switch self {
        case .genel: return "gauge.with.needle"
        case .isler: return "list.bullet"
        case .gecmis: return "clock"
        }
    }
}

/// Ana pencere: solda kenar çubuğu (Genel bakış, İşler, Geçmiş; altta kuyruk anahtarı), sağda başlık şeridi ve ekran.
struct AnaPencere: View {
    @ObservedObject var d: Durum

    var body: some View {
        HStack(spacing: 0) {
            kenarCubugu
            Rectangle().fill(Color.black.opacity(0.4)).frame(width: 1)
            VStack(spacing: 0) {
                baslik
                Ayrac()
                switch d.sekme {
                case .genel: kayan { GenelBakis(d: d) }
                case .isler: IslerEkrani(d: d)
                case .gecmis: kayan { GecmisEkrani(d: d) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Tema.zemin)
        }
        .frame(minWidth: 1040, minHeight: 640)
        .background(Tema.yan)
        .foregroundStyle(Tema.y1)
        .font(Tema.yazi(13))
        .environment(\.colorScheme, .dark)
        // Gerçek pencerede başlık satırı araç çubuğu bölgesine oturur (AppDelegate: safeAreaRegions = []).
        .ignoresSafeArea(.container, edges: .top)
    }

    private func kayan<Icerik: View>(@ViewBuilder _ icerik: () -> Icerik) -> some View {
        ScrollView {
            icerik()
                .padding(EdgeInsets(top: 18, leading: 20, bottom: 22, trailing: 20))
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var kenarCubugu: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Pencere düğmelerinin (kapat, küçült, büyüt) yeri.
            Color.clear.frame(height: 46)
            ForEach(Sekme.allCases, id: \.self) { s in
                Button { d.sekme = s } label: {
                    HStack(spacing: Tema.b2) {
                        Image(systemName: s.simge).font(.system(size: 13)).foregroundStyle(Tema.mavi).frame(width: 16)
                        Text(s.ad).font(Tema.yazi(13)).lineLimit(1)
                        Spacer(minLength: 0)
                        if s == .isler, isSayisi > 0 {
                            Text("\(isSayisi)").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(d.sekme == s ? Tema.gezinSecili : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(d.sekme == s ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Ayrac()
            HStack(spacing: Tema.b2) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.ayarlar.etkin ? "Kuyruk açık" : "Kuyruk kapalı").font(Tema.yazi(13, .medium)).foregroundStyle(Tema.y1)
                    Text(kuyrukAlti).font(Tema.yazi(12)).foregroundStyle(Tema.y2).lineLimit(1).minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                KuyrukAnahtari(d: d)
            }
            .padding(EdgeInsets(top: 10, leading: 8, bottom: 0, trailing: 2))
        }
        .padding(EdgeInsets(top: 0, leading: 10, bottom: 12, trailing: 10))
        .frame(width: 196)
    }

    /// Kenar çubuğundaki İşler sayısı: koşan + bekleyen.
    private var isSayisi: Int { d.gorunum.kosanlar.count + d.bekleyenSayisi }

    private var kuyrukAlti: String {
        guard d.ayarlar.etkin else { return "İşler sıraya girmiyor" }
        return "\(d.gorunum.kosanlar.count) koşuyor, \(d.bekleyenSayisi) bekliyor"
    }

    private var baslik: some View {
        HStack(spacing: 10) {
            Text(d.sekme.ad).font(Tema.yazi(15, .semibold))
            Spacer()
            switch d.sekme {
            case .genel:
                Text("2 saniyede bir yenilenir").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
            case .isler:
                HStack(spacing: Tema.b2) {
                    Nokta(renk: Tema.renk(d.durumCumlesi.seviye), boyut: 8)
                    Text("\(Metin.bellek(mb: d.bellekDurumu.bosMB)) yer var").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
                }
            case .gecmis:
                // Başlık satırı araç çubuğu bölgesinde: burada tıklanan denetim yok, dönem seçici özet satırında.
                Text(d.gecmisDonem.ad).font(Tema.yazi(12)).foregroundStyle(Tema.y2)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
    }
}
