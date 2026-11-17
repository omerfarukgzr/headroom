import HeadroomCore
import SwiftUI

/// Fan kipi seçimi; yardımcı kurulu değilse soluk durur.
struct FanKipiSecimi: View {
    @ObservedObject var d: Durum

    var body: some View {
        Bolmeli(secenekler: FanKipi.allCases, secili: d.ayarlar.fanKipi, ad: \.ad, etkin: d.fanYardimci && d.fan.varMi) {
            d.fanKipiSec($0)
        }
    }
}

/// Fan kipinin altındaki tek satır: izin yoksa "İzin ver", hata varsa hata, yoksa güvenlik notu.
struct FanNotu: View {
    @ObservedObject var d: Durum

    var body: some View {
        if !d.fan.varMi {
            Text("Bu Mac'te fan okunamıyor").font(Tema.yazi(11.5)).foregroundStyle(Tema.y2)
        } else if !d.fanYardimci {
            HStack(spacing: Tema.b2) {
                Text("Fanı ayarlamak için yönetici izni gerekir").font(Tema.yazi(11.5)).foregroundStyle(Tema.y2)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("İzin ver") { d.fanYardimciKur() }.buttonStyle(DuzDugme())
            }
        } else if let hata = d.fanHata {
            Text(hata).font(Tema.yazi(11.5)).foregroundStyle(Tema.turuncu).lineLimit(2)
        } else {
            Text("Elle kipte 90 °C'yi geçerse Otomatik'e döner").font(Tema.yazi(11.5)).foregroundStyle(Tema.y3).lineLimit(1)
        }
    }
}

/// Genel bakışın fan sütunu: hız ve kip.
struct FanOzeti: View {
    @ObservedObject var d: Durum

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Istatistik(etiket: "Fan", deger: d.fan.varMi ? "\(Metin.binlik(d.fan.hiz)) devir/dk" : "–")
            FanKipiSecimi(d: d)
            if !d.fanYardimci || d.fanHata != nil || !d.fan.varMi { FanNotu(d: d) }
        }
    }
}
