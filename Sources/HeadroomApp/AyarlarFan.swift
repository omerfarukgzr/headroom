import HeadroomCore
import SwiftUI

/// Ayarlar → Fan: kip, hazır seviyelerin devri, yönetici izni (yardımcı ve sürümü).
struct FanAyarlari: View {
    @ObservedObject var d: Durum

    var body: some View {
        AyarGrubu(baslik: "Fan") {
            AyarSatiri(etiket: "Fan hızı", aciklama: kipAciklamasi, ilk: true) {
                FanKipiSecimi(d: d).frame(width: 340)
            }
            .help("Sessiz, Dengeli ve Elle kipinde sıcaklık 90 °C'yi geçerse fan Otomatik'e döner.")
            AyarSatiri(etiket: "Şu an", aciklama: nil) {
                Text(simdiki).foregroundStyle(Tema.y2)
            }
        }
        if d.fan.varMi, d.fan.enCok > d.fan.enAz {
            AyarGrubu(baslik: "Seviyeler") {
                seviye(.sessiz, ilk: true)
                seviye(.dengeli)
                seviye(.tam)
            }
        }
        AyarGrubu(baslik: "Yönetici izni") {
            AyarSatiri(etiket: "Fan yardımcısı", aciklama: izinAciklamasi, ilk: true) {
                if !d.fanYardimci {
                    Button("İzin ver") { d.fanYardimciKur() }.buttonStyle(DuzDugme())
                } else if d.fanYardimciEski {
                    Button("Yardımcıyı güncelle") { d.fanYardimciKur() }.buttonStyle(DuzDugme())
                } else {
                    Text("✓ Kurulu").foregroundStyle(Tema.yesil)
                }
            }
        }
        if d.fanYardimci, !d.fanYardimciEski, let u = d.fanUyarisi { FanUyariSatiri(uyari: u).padding(.horizontal, 12) }
    }

    /// Hazır seviyenin devri: 100'lük adımla, fanın aralığına sıkıştırılarak. Seçili kipse kısa bir beklemeden sonra uygulanır.
    private func seviye(_ kip: FanKipi, ilk: Bool = false) -> some View {
        let f = d.fan
        let varsayilan = Int(FanDevirleri.varsayilan(kip, enAz: f.enAz, enCok: f.enCok) ?? f.enAz)
        let deger = Int(d.fanDevri(kip))
        let degisti = d.ayarlar.fanDevirleri[kip] != nil && deger != varsayilan
        return AyarSatiri(etiket: kip.ad, aciklama: degisti ? "Varsayılan \(Metin.binlik(Double(varsayilan)))" : nil, ilk: ilk) {
            HStack(spacing: 8) {
                if degisti {
                    Button("Varsayılan") { d.fanSeviyeAyarla(kip, nil) }.buttonStyle(KucukDugme())
                }
                AyarSayaci(deger: deger, aralik: Int(f.enAz)...Int(f.enCok), adim: 100,
                           yazi: { "\(Metin.binlik(Double($0))) devir/dk" }) { v in
                    let yuvarlak = FanDevirleri.sikistir((Double(v) / 100).rounded() * 100, enAz: f.enAz, enCok: f.enCok)
                    d.fanSeviyeAyarla(kip, Int(yuvarlak))
                }
            }
        }
    }

    private var simdiki: String {
        guard d.fan.varMi else { return "Fan okunamıyor" }
        let s = d.fan.sicaklik > 0 ? " · \(Int(d.fan.sicaklik.rounded())) °C" : ""
        return "\(Metin.binlik(d.fan.hiz)) devir/dk\(s)"
    }

    private var izinAciklamasi: String {
        if !d.fanYardimci { return "Fan hızını değiştirmek için küçük bir yardımcı kurulur. Şifre macOS'un kendi penceresinde sorulur." }
        if d.fanYardimciEski { return "Kurulu yardımcı eski: elle kipi tuttuğu halde hata bildirebilir. Güncellemek yönetici şifresi ister." }
        return "Kurulu. Headroom kapanınca fan Mac'e geri verilir."
    }

    private var kipAciklamasi: String {
        switch d.ayarlar.fanKipi {
        case .oto: return "Mac karar verir"
        case .tam: return "En yüksek hızda döner"
        case .sessiz, .dengeli, .elle:
            return d.fanHedefi.map { "\(Metin.binlik($0)) devir/dk'da tutulur" } ?? "Seçilen hızda tutulur"
        }
    }
}
