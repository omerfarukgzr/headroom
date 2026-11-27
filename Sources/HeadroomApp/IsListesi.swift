import HeadroomCore
import SwiftUI

/// İşler ekranının tek satırı.
struct IsOgesi: Identifiable {
    enum Tur {
        case kosan(Bilet)
        case bekleyen(Bilet, yer: Int)
        /// Bekleyeni çıkmış, yeri tutulan (soğumadaki iş de çoğu zaman buradadır).
        case tutulan(Bilet)
        case dis(DisSatir)
        case biten(GecmisKaydi)
    }

    var id: String
    var tur: Tur

    var bilet: Bilet? {
        switch tur {
        case .kosan(let b), .bekleyen(let b, _), .tutulan(let b): return b
        case .dis, .biten: return nil
        }
    }
}

extension Durum {
    /// Az önce biten işler (son 30 dk, en çok 3).
    var azOnceBiten: [GecmisKaydi] {
        Array(gecmis.filter { g in !g.kayit.reddedildi && g.kayit.sure.map { simdi - (g.kayit.baslama + $0) < 1800 } ?? false }.prefix(3))
    }

    var isBolumleri: [(ad: String, ogeler: [IsOgesi])] {
        let g = gorunum
        var sonuc: [(String, [IsOgesi])] = []
        if !g.kosanlar.isEmpty { sonuc.append(("Koşuyor", g.kosanlar.map { IsOgesi(id: $0.id, tur: .kosan($0)) })) }
        let bekleyen = g.bekleyenler.enumerated().map { IsOgesi(id: $1.id, tur: .bekleyen($1, yer: $0 + 1)) }
            + g.rezerveler.map { IsOgesi(id: $0.id, tur: .tutulan($0)) }
        if !bekleyen.isEmpty { sonuc.append(("Bekliyor", bekleyen)) }
        if !disIsler.isEmpty { sonuc.append(("Sıraya girmeden koşan", disIsler.map { IsOgesi(id: "dis-\($0.pid)", tur: .dis($0)) })) }
        let biten = azOnceBiten
        if !biten.isEmpty { sonuc.append(("Az önce biten", biten.map { IsOgesi(id: "biten-\($0.id)", tur: .biten($0)) })) }
        return sonuc
    }

    /// Seçim yoksa ya da seçili iş artık yoksa: ilk bekleyen, yoksa ilk koşan.
    var seciliOge: IsOgesi? {
        let hepsi = isBolumleri.flatMap(\.ogeler)
        if let s = seciliIs, let o = hepsi.first(where: { $0.id == s }) { return o }
        return nil
    }

    var varsayilanSecim: String? { gorunum.bekleyenler.first?.id ?? gorunum.rezerveler.first?.id ?? gorunum.kosanlar.first?.id }
}

extension GecmisKaydi {
    /// "48 sn sürdü", "Hata ile bitti (çıkış kodu 1) · 21 sn", "Bellekten durdu · 2 dk 50 sn".
    var sonucCumlesi: String {
        let sure = Metin.sure(kayit.sure ?? 0)
        if kayit.reddedildi { return "Reddedildi: bu Mac'te koşmayacak şekilde ayarlı" }
        return temelSonuc(sure) + duraklatmaEki
    }

    /// " · 1 kez duraklatıldı (40 sn)"; duraklatılmadıysa boş.
    var duraklatmaEki: String {
        guard let n = kayit.duraklatmaSayisi, n > 0 else { return "" }
        return " · \(n) kez duraklatıldı" + (kayit.duraklatmaSn.map { " (\(Metin.sure($0)))" } ?? "")
    }

    private func temelSonuc(_ sure: String) -> String {
        switch Gecmis.tur(kayit) {
        case .none: return "Koşuyor"
        case .bellek: return "Bellekten durdu · \(sure)"
        case .supheli: return "Bellek sıkışırken bitti, sonuç şüpheli (çıkış kodu \(kayit.cikis ?? 0)) · \(sure)"
        case .kacak: return "Mac'e sığmayacak kadar şişti, durduruldu" + (kayit.tepeMB.map { " (tepe \(Bicim.mb($0)))" } ?? "") + " · \(sure)"
        case .sinyal: return "Durduruldu" + (kayit.sinyal.map { " (\(Bitis.sinyalAdi($0)))" } ?? "") + " · \(sure)"
        case .hata: return "Hata ile bitti (çıkış kodu \(kayit.cikis ?? 0)) · \(sure)"
        case .basarili, .bilinmiyor: return "\(sure) sürdü"
        }
    }

    /// Geçmiş listesindeki kısa sonuç.
    var sonucKisa: String {
        if kayit.reddedildi { return "Reddedildi" }
        let ek = (kayit.duraklatmaSayisi ?? 0) > 0 ? ", duraklatıldı" : ""
        return temelKisa + ek
    }

    private var temelKisa: String {
        switch Gecmis.tur(kayit) {
        case .none: return "Koşuyor"
        case .bellek: return "Bellekten durdu"
        case .supheli: return "Şüpheli"
        case .kacak: return "Kaçak, durduruldu"
        case .sinyal: return "Durduruldu"
        case .hata: return "Hata (\(kayit.cikis ?? 0))"
        case .basarili, .bilinmiyor: return "Bitti"
        }
    }
}

/// İşler satırı: işaret 22 · başlık ve ikinci satır esnek · 150 (ilerleme ya da bekleme süresi) · 64 bellek.
struct IsSatiri: View {
    @ObservedObject var d: Durum
    var oge: IsOgesi
    var secili: Bool

    var body: some View {
        HStack(spacing: 12) {
            IsIsareti(isaret: isaret).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                IsBasligi(ad: parcalar.ad, proje: parcalar.proje)
                ikinciSatir.font(Tema.yazi(12)).foregroundStyle(Tema.y2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ucuncu.frame(width: 150, alignment: .trailing)
            bellek.frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(secili ? Tema.secim : Color.clear)
        .contentShape(Rectangle())
    }

    private var isaret: Isaret {
        switch oge.tur {
        case .kosan(let b): return b.duraklatildi ? .duraklatildi : .kosuyor
        case .bekleyen(let b, let yer): return d.beklemeTuru(b) == .onay ? .onay : .sirada(yer)
        case .tutulan(let b): return d.beklemeTuru(b) == .onay ? .onay : .tutuluyor
        case .dis: return .disarida
        case .biten(let g): return Isaret.gecmis(g.kayit)
        }
    }

    private var parcalar: (ad: String, proje: String) {
        switch oge.tur {
        case .kosan(let b), .bekleyen(let b, _), .tutulan(let b): return (b.gorunenAd, b.gorunenProje)
        case .dis(let x): return (x.ad, x.proje)
        case .biten(let g): return (g.ad, g.proje)
        }
    }

    /// Oturum başlığı sondan kırpılır; arkasındaki süre bilgisi hep görünür. Bekleyen işte önce neden gelir.
    @ViewBuilder private var ikinciSatir: some View {
        switch oge.tur {
        case .kosan(let b) where b.duraklatildi:
            HStack(spacing: 0) {
                Text(d.duraklatmaKisa(b)).foregroundStyle(Tema.turuncu).layoutPriority(1)
                Text(" · " + b.gorunenOturum).truncationMode(.tail).help(b.gorunenOturum)
            }
        case .kosan(let b):
            let gecen = d.simdi - (b.baslama ?? d.simdi)
            let onceki = d.oncekiSure(b).map { " · geçen sefer \(Metin.kisaSure($0)) sürdü" } ?? ""
            oturumlu(b.gorunenOturum, Metin.sure(gecen) + onceki)
        case .bekleyen(let b, _), .tutulan(let b):
            HStack(spacing: 0) {
                Text(d.beklemeKisa(b)).foregroundStyle(d.beklemeRenk(b)).layoutPriority(1)
                Text(" · " + b.gorunenOturum).truncationMode(.tail).help(b.gorunenOturum)
            }
        case .dis(let x):
            let neden = x.sinif == nil ? "kuyruk bu komutu tanımıyor" : "sıraya girmeden başladı"
            oturumlu(x.oturum, Metin.sure(d.simdi - x.baslangic) + " · " + neden)
        case .biten(let g):
            oturumlu(g.oturum, g.sonucCumlesi)
        }
    }

    private func oturumlu(_ oturum: String, _ geri: String) -> some View {
        HStack(spacing: 0) {
            if !oturum.isEmpty {
                Text(oturum).truncationMode(.tail).help(oturum)
                Text(" · ").fixedSize()
            }
            Text(geri).layoutPriority(1)
        }
    }

    @ViewBuilder private var ucuncu: some View {
        switch oge.tur {
        case .kosan(let b) where b.duraklatildi:
            Text(Metin.suredir(d.simdi - (b.baslama ?? d.simdi))).font(Tema.yazi(13)).foregroundStyle(Tema.y2)
        case .kosan(let b):
            if let onceki = d.oncekiSure(b), let bas = b.baslama {
                MiniCubuk(oran: (d.simdi - bas) / max(1, onceki), renk: Tema.mavi)
            }
        case .bekleyen(let b, _), .tutulan(let b):
            if d.elleBaslatilir(b) {
                Button("Başlat") { d.elleBaslat(b) }.buttonStyle(AnaDugme(kucuk: true))
                    .help("Bu iş kendiliğinden başlamaz, senin başlatmanı bekliyor")
            } else {
                Text(Metin.suredir(d.simdi - b.olusturma)).font(Tema.yazi(13)).foregroundStyle(Tema.y2)
            }
        case .dis, .biten:
            EmptyView()
        }
    }

    @ViewBuilder private var bellek: some View {
        switch oge.tur {
        case .kosan(let b):
            if let c = b.canliMB, c > 0 { BellekDegeri(mb: c) } else { BellekDegeri(mb: b.tahmin(d.ayarlar), not: "tahmin") }
        case .bekleyen(let b, _), .tutulan(let b): BellekDegeri(mb: b.tahmin(d.ayarlar), not: "tahmin")
        case .dis(let x): BellekDegeri(mb: x.bellekMB)
        case .biten(let g):
            if let t = g.kayit.tepeMB, t > 0 { BellekDegeri(mb: t, not: "en yüksek") } else { Text("–").foregroundStyle(Tema.y3) }
        }
    }
}

/// "go test · panel": ad kalın, proje ikincil.
struct IsBasligi: View {
    var ad: String
    var proje: String
    var boyut: CGFloat = 13
    var agirlik: Font.Weight = .semibold

    var body: some View {
        (Text(ad).font(Tema.yazi(boyut, agirlik)).foregroundColor(Tema.y1)
            + Text(proje.isEmpty ? "" : " · \(proje)").font(Tema.yazi(boyut)).foregroundColor(Tema.y2))
            .lineLimit(1).truncationMode(.tail)
    }
}

/// Sağa yaslı bellek, altında küçük not ("tahmin", "en yüksek").
struct BellekDegeri: View {
    var mb: Int
    var not: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(Metin.bellek(mb: mb)).font(Tema.yazi(13)).lineLimit(1)
            if let not { Text(not).font(Tema.yazi(11)).foregroundStyle(Tema.y2).lineLimit(1) }
        }
    }
}
