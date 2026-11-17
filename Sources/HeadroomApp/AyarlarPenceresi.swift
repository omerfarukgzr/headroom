import ServiceManagement
import HeadroomCore
import SwiftUI

/// Ayarlar penceresi (⌘,): üstte sekmeler (Genel, Sınırlar, Komutlar, Fan), altında "etiket solda, denetim sağda,
/// altında kısa açıklama" düzeninde gruplar.
struct AyarlarPenceresi: View {
    @ObservedObject var d: Durum
    /// Resme çizerken kaydırma yok; içerik boyu kadar çizilir.
    var kayan = true

    var body: some View {
        VStack(spacing: 0) {
            sekmeler
            Ayrac()
            if kayan {
                ScrollView { icerik }
            } else {
                icerik
            }
        }
        .frame(width: 600)
        .background(Tema.zemin)
        .foregroundStyle(Tema.y1)
        .font(Tema.yazi(13))
        .environment(\.colorScheme, .dark)
    }

    private var sekmeler: some View {
        HStack(spacing: 4) {
            ForEach(AyarSekmesi.allCases, id: \.self) { s in
                Button { d.ayarSekmesi = s } label: {
                    Text(s.ad).font(Tema.yazi(12, d.ayarSekmesi == s ? .medium : .regular))
                        .foregroundStyle(d.ayarSekmesi == s ? Tema.mavi : Tema.y2)
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(d.ayarSekmesi == s ? Tema.gezinSecili : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(d.ayarSekmesi == s ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 10).padding(.bottom, 8)
        // Pencere düğmeleri soldaki boşlukta durur.
        .padding(.horizontal, 80)
        .background(Tema.yan)
    }

    @ViewBuilder private var icerik: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch d.ayarSekmesi {
            case .genel: GenelAyarlar(d: d)
            case .sinirlar: SinirAyarlari(d: d)
            case .komutlar: KomutAyarlari(d: d)
            case .fan: FanAyarlari(d: d)
            }
        }
        .padding(EdgeInsets(top: 18, leading: 22, bottom: 22, trailing: 22))
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - Parçalar

/// Başlıklı ayar grubu (tasarımdaki h5 + .group).
struct AyarGrubu<Icerik: View>: View {
    var baslik: String
    @ViewBuilder var icerik: () -> Icerik

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(baslik).font(Tema.yazi(12, .semibold)).foregroundStyle(Tema.y2)
            VStack(alignment: .leading, spacing: 0, content: icerik)
                .background(Tema.kutu, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Tema.cizgi, lineWidth: 1))
        }
    }
}

/// Etiket ve altında kısa açıklama solda, denetim sağda. İlk satır dışındakilerin üstünde ayraç vardır.
struct AyarSatiri<Denetim: View>: View {
    var etiket: String
    var aciklama: String?
    var ilk = false
    @ViewBuilder var denetim: () -> Denetim

    var body: some View {
        VStack(spacing: 0) {
            if !ilk { Ayrac() }
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(etiket).fixedSize(horizontal: false, vertical: true)
                    if let aciklama {
                        Text(aciklama).font(Tema.yazi(11.5)).foregroundStyle(Tema.y2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                denetim()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }
}

/// Sayı kutusu ve oklar (.stp).
struct AyarSayaci: View {
    var deger: Int
    var aralik: ClosedRange<Int>
    var adim = 1
    var yazi: (Int) -> String = { "\($0)" }
    var yaz: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(yazi(deger)).fontWeight(.medium).lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 2)
                .frame(minWidth: 64, alignment: .trailing)
                .background(Tema.bolmeli, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tema.cizgi, lineWidth: 1))
            Stepper("", value: Binding(get: { deger }, set: { yaz(min(aralik.upperBound, max(aralik.lowerBound, $0))) }),
                    in: aralik, step: adim)
                .labelsHidden()
        }
    }
}

/// Sürgü (150) ve değeri.
struct AyarSurgusu: View {
    var deger: Double
    var aralik: ClosedRange<Double>
    var adim: Double
    var yazi: (Double) -> String
    var yaz: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            // step verilirse macOS sürgüye çentik çizer; yuvarlama burada yapılır.
            Slider(value: Binding(get: { min(aralik.upperBound, max(aralik.lowerBound, deger)) },
                                  set: { yaz(($0 / adim).rounded() * adim) }), in: aralik)
                .controlSize(.small).frame(width: 150).tint(Tema.mavi)
            Text(yazi(deger)).fontWeight(.medium).lineLimit(1).frame(minWidth: 64, alignment: .trailing)
        }
    }
}

// MARK: - Genel

struct GenelAyarlar: View {
    @ObservedObject var d: Durum
    @State private var giris = SMAppService.mainApp.status == .enabled

    var body: some View {
        AyarGrubu(baslik: "Kuyruk") {
            AyarSatiri(etiket: "Ağır komutlar sıraya girsin", aciklama: "Kapalıyken test ve derlemeler beklemeden hemen koşar",
                       ilk: true) {
                KuyrukAnahtari(d: d)
            }
            AyarSatiri(etiket: "Mac açılınca Headroom da başlasın", aciklama: "Menü çubuğunda durur, pencere açılmaz") {
                Toggle("Girişte başlat", isOn: Binding(get: { giris }, set: { v in girisAyarla(v) }))
                    .toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Tema.mavi)
            }
        }
        AyarGrubu(baslik: "Bellekten duran işler") {
            AyarSatiri(etiket: "Aynı iş kaç kez bellekten durursa bekletilsin",
                       aciklama: "Son \(d.ayarlar.sogumaPenceresi / 60) dakika içinde sayılır", ilk: true) {
                AyarSayaci(deger: d.ayarlar.sogumaSayisi, aralik: 1...5) { v in d.ayarKaydet { $0.sogumaSayisi = v } }
            }
            AyarSatiri(etiket: "Ne kadar bekletilsin", aciklama: "0 olursa bekletilmez, hemen yeniden denenir") {
                AyarSayaci(deger: d.ayarlar.sogumaSuresi / 60, aralik: 0...30, yazi: { "\($0) dk" }) { v in
                    d.ayarKaydet { $0.sogumaSuresi = v * 60 }
                }
            }
        }
    }

    private func girisAyarla(_ ac: Bool) {
        guard !d.ornekKipi else { return }
        let servis = SMAppService.mainApp
        do {
            if ac { try servis.register() } else { try servis.unregister() }
        } catch {
            NSLog("Headroom: girişte başlat ayarlanamadı: \(error)")
        }
        giris = servis.status == .enabled
    }
}

// MARK: - Fan

struct FanAyarlari: View {
    @ObservedObject var d: Durum

    var body: some View {
        AyarGrubu(baslik: "Fan") {
            AyarSatiri(etiket: "Fan hızı", aciklama: kipAciklamasi, ilk: true) {
                FanKipiSecimi(d: d).frame(width: 300)
            }
            AyarSatiri(etiket: "Şu an", aciklama: nil) {
                Text(simdiki).foregroundStyle(Tema.y2)
            }
            AyarSatiri(etiket: "Yönetici izni", aciklama: d.fanYardimci
                ? "Fan yardımcısı kurulu. Headroom kapanınca fan Mac'e geri verilir."
                : "Fan hızını değiştirmek için küçük bir yardımcı kurulur. Şifre macOS'un kendi penceresinde sorulur.") {
                if d.fanYardimci {
                    Text("✓ Kurulu").foregroundStyle(Tema.yesil)
                } else {
                    Button("İzin ver") { d.fanYardimciKur() }.buttonStyle(DuzDugme())
                }
            }
        }
        if let hata = d.fanHata { Text(hata).font(Tema.yazi(12)).foregroundStyle(Tema.turuncu) }
    }

    private var simdiki: String {
        guard d.fan.varMi else { return "Fan okunamıyor" }
        let s = d.fan.sicaklik > 0 ? " · \(Int(d.fan.sicaklik.rounded())) °C" : ""
        return "\(Metin.binlik(d.fan.hiz)) devir/dk\(s)"
    }

    private var kipAciklamasi: String {
        switch d.ayarlar.fanKipi {
        case .oto: return "Mac karar verir"
        case .sessiz: return "En düşük hızda tutulur; 90 °C'yi geçerse Otomatik'e döner"
        case .dengeli: return "Orta hızda tutulur; 90 °C'yi geçerse Otomatik'e döner"
        case .tam: return "En yüksek hızda döner"
        }
    }
}
