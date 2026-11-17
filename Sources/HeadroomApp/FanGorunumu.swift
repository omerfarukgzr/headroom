import HeadroomCore
import SwiftUI

/// Fan denetimi: genel bakışın fan sütunu ve menü panelinde aynı bileşen (`siki` panelde).
///
///     Fan                         Elle · 3 000 hedef
///     3 480 devir/dk
///     1 199 ━━━━━━━━━━│─────────── 7 199     şu anki devir dolu, hedef ince mavi işaret
///     [Otomatik|Sessiz|Dengeli|Tam güç|Elle]
///     ───────●──────────  3 000              Otomatik değilken; bırakınca Elle olur ve uygulanır
///     ⚠ Yardımcının yeni sürümü var   [Güncelle]   yalnız gerçek bir durum varken
struct FanDenetimi: View {
    @ObservedObject var d: Durum
    var siki = false
    /// Sürüklenirken sürgünün değeri; bırakılınca uygulanır ve nil olur (yardımcı her adımda çağrılmaz).
    @State private var surgu: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: siki ? 8 : 10) {
            if d.fan.varMi {
                ust
                FanCubugu(fan: d.fan, hedef: d.fanHedefi, siki: siki)
                FanKipiSecimi(d: d, siki: siki)
                if d.ayarlar.fanKipi != .oto, d.fanYardimci { surguSatiri }
                if let u = d.fanUyarisi { FanUyariSatiri(uyari: u) }
            } else {
                Text("Fan").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
                Text("Bu Mac'te fan okunamıyor").font(Tema.yazi(11.5)).foregroundStyle(Tema.y3)
            }
        }
        .help("Sessiz, Dengeli ve Elle kipinde sıcaklık 90 °C'yi geçerse fan Otomatik'e döner. Seviyelerin devri Ayarlar → Fan'da.")
    }

    /// Etiket, durum ve büyük sayı. Panelde sayı etiketin yanında, daha küçük.
    @ViewBuilder private var ust: some View {
        if siki {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Fan").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
                BuyukSayi(metin: "\(Metin.binlik(d.fan.hiz)) devir/dk", boyut: 16)
                Spacer(minLength: 4)
                durum
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Fan").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
                    Spacer(minLength: 4)
                    durum
                }
                BuyukSayi(metin: "\(Metin.binlik(d.fan.hiz)) devir/dk")
            }
        }
    }

    /// "Otomatik" ya da "Elle · 3 000 hedef"; yardımcı koşarken "uygulanıyor".
    private var durum: some View {
        let kip = d.ayarlar.fanKipi
        var metin = kip.ad
        if let h = d.fanHedefi { metin += " · \(Metin.binlik(h)) hedef" }
        if d.fanUyguluyor { metin += " · uygulanıyor" }
        return Text(metin).font(Tema.yazi(11.5)).foregroundStyle(Tema.y2).lineLimit(1)
    }

    private var surguSatiri: some View {
        let f = d.fan
        let deger = surgu ?? d.fanDevri(d.ayarlar.fanKipi)
        return HStack(spacing: 10) {
            Slider(value: Binding(get: { deger }, set: { surgu = FanDevirleri.sikistir(($0 / 100).rounded() * 100, enAz: f.enAz, enCok: f.enCok) }),
                   in: f.enAz...max(f.enAz + 1, f.enCok),
                   onEditingChanged: { suruyor in
                       if !suruyor, let v = surgu {
                           d.fanElleSec(v)
                           surgu = nil
                       }
                   })
            .controlSize(.small).tint(Tema.mavi)
            .accessibilityLabel("Fan hedef devri")
            Text(Metin.binlik(deger)).font(Tema.yazi(12, .medium)).foregroundStyle(surgu == nil ? Tema.y1 : Tema.mavi)
                .lineLimit(1).frame(width: 40, alignment: .trailing)
        }
    }
}

/// Şu anki devir (dolu kısım) ve hedef devir (ince mavi işaret), fanın en az–en çok aralığında; uçlarında sınırlar.
struct FanCubugu: View {
    var fan: FanDurumu
    var hedef: Double?
    var siki = false

    var body: some View {
        let yukseklik: CGFloat = siki ? 4 : 5
        HStack(spacing: 8) {
            sinir(fan.enAz)
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Tema.ray).frame(height: yukseklik)
                    Capsule().fill(Tema.uygulama).frame(width: max(yukseklik, w * fan.oran), height: yukseklik)
                    if let hedef {
                        RoundedRectangle(cornerRadius: 1).fill(Tema.mavi).frame(width: 2, height: yukseklik + 6)
                            .offset(x: min(w - 2, max(0, w * oran(hedef) - 1)))
                    }
                }
                .frame(height: g.size.height)
            }
            .frame(height: yukseklik + 6)
            sinir(fan.enCok)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fan \(Metin.binlik(fan.hiz)) devir/dk" + (hedef.map { ", hedef \(Metin.binlik($0))" } ?? ""))
    }

    private func oran(_ v: Double) -> Double {
        guard fan.enCok > fan.enAz else { return 0 }
        return max(0, min(1, (v - fan.enAz) / (fan.enCok - fan.enAz)))
    }

    private func sinir(_ v: Double) -> some View {
        Text(Metin.binlik(v)).font(Tema.yazi(10.5)).foregroundStyle(Tema.y3).lineLimit(1).fixedSize()
    }
}

/// Fan kipi seçimi: Otomatik · Sessiz · Dengeli · Tam güç · Elle. Yardımcı kurulu değilse soluk durur.
struct FanKipiSecimi: View {
    @ObservedObject var d: Durum
    var siki = false

    var body: some View {
        Bolmeli(secenekler: FanKipi.allCases, secili: d.ayarlar.fanKipi, ad: \.ad, etkin: d.fanYardimci && d.fan.varMi,
                yazi: siki ? 11 : 12) {
            d.fanKipiSec($0)
        }
    }
}

/// Fan bölümünün tek satırlık uyarısı: simge, kısa metin (tamamı ipucunda), gerekiyorsa sağda eylem.
struct FanUyarisi {
    var simge: String
    var metin: String
    var ayrinti: String?
    var renk: Color
    var eylem: String?
    var yap: (() -> Void)?
}

struct FanUyariSatiri: View {
    var uyari: FanUyarisi

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: uyari.simge).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(uyari.renk)
            Text(uyari.metin).font(Tema.yazi(11.5)).foregroundStyle(Tema.y2).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if let eylem = uyari.eylem, let yap = uyari.yap {
                Button(eylem, action: yap).buttonStyle(KucukDugme())
            }
        }
        .help(uyari.ayrinti ?? uyari.metin)
    }
}

/// Uyarı satırındaki küçük düğme (DuzDugme'nin sıkı hali).
struct KucukDugme: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Tema.yazi(11)).foregroundStyle(Tema.y1).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(configuration.isPressed ? Tema.bolmeliSecili : Tema.dugme, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Tema.cizgi, lineWidth: 1))
    }
}

extension Durum {
    /// Fan bölümünde gösterilecek tek uyarı; yalnız gerçek bir durum varken. Öncelik: izin, eski yardımcı,
    /// korumanın durması, son hata.
    var fanUyarisi: FanUyarisi? {
        let uyari = "exclamationmark.triangle.fill"
        if !fanYardimci {
            return FanUyarisi(simge: "lock.fill", metin: "Fanı ayarlamak için izin gerekir",
                              ayrinti: "Küçük bir yardımcı kurulur. Şifre macOS'un kendi penceresinde sorulur.",
                              renk: Tema.y3, eylem: "İzin ver", yap: { self.fanYardimciKur() })
        }
        if fanYardimciEski {
            return FanUyarisi(simge: "arrow.down.circle.fill", metin: "Yardımcının yeni sürümü var",
                              ayrinti: "Kurulu fan yardımcısı eski: elle kipi tuttuğu halde hata bildirebilir. Güncellemek yönetici şifresi ister.",
                              renk: Tema.mavi, eylem: "Güncelle", yap: { self.fanYardimciKur() })
        }
        if fanKoruma.durdu {
            return FanUyarisi(simge: uyari, metin: "Fan Otomatik'e dönüyor",
                              ayrinti: "Seçili kip \(FanKoruma.enCokDeneme) kez yeniden uygulandı ama fan her seferinde Otomatik'e döndü. Mac fanı geri alıyor olabilir.",
                              renk: Tema.turuncu, eylem: "Yeniden dene", yap: { self.fanUygula() })
        }
        if let hata = fanHata {
            let bilgi = hata.hasPrefix("90 °C")
            return FanUyarisi(simge: bilgi ? "thermometer.high" : uyari, metin: Durum.kisaFanHatasi(hata), ayrinti: hata,
                              renk: Tema.turuncu, eylem: bilgi || ayarlar.fanKipi == .oto ? nil : "Yeniden dene",
                              yap: { self.fanUygula() })
        }
        return nil
    }

    /// Yardımcının uzun hata cümlesinin tek satırlık hali; tamamı ipucunda kalır.
    nonisolated static func kisaFanHatasi(_ s: String) -> String {
        if s.contains("elle kipine geçmedi") { return "Fan elle kipe geçmedi" }
        if s.contains("hedefine gelmedi") { return "Fan hedef devre gelmedi" }
        if s.contains("yönetici yetkisi yok") { return "Yardımcının izni yok" }
        let ilk = s.split(separator: ";").first.map(String.init) ?? s
        return ilk.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + ilk.dropFirst()
    }
}
