import HeadroomCore
import SwiftUI

/// İşler: solda bölümlü liste (Koşuyor, Bekliyor, Sıraya girmeden koşan, Az önce biten), sağda seçili işin ayrıntısı.
struct IslerEkrani: View {
    @ObservedObject var d: Durum

    var body: some View {
        let bolumler = d.isBolumleri
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if bolumler.isEmpty { bos }
                    ForEach(bolumler, id: \.ad) { b in
                        Text(b.ad).font(Tema.yazi(12, .semibold)).foregroundStyle(Tema.y2)
                            .padding(EdgeInsets(top: 14, leading: 20, bottom: 6, trailing: 20))
                        ForEach(b.ogeler) { o in
                            IsSatiri(d: d, oge: o, secili: d.seciliIs == o.id)
                                .onTapGesture { d.seciliIs = o.id }
                                .contextMenu { menu(o) }
                        }
                    }
                }
                .padding(.top, 6).padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity)
            if !bolumler.isEmpty { ayrinti }
        }
    }

    /// Sağdaki ayrıntı paneli (286); liste boşken hiç çizilmez.
    private var ayrinti: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Tema.cizgi).frame(width: 1)
            Group {
                if let o = d.seciliOge {
                    ScrollView { IsAyrintisi(d: d, oge: o).padding(EdgeInsets(top: 16, leading: 16, bottom: 18, trailing: 16)) }
                } else {
                    Text("Bir işe tıklayınca ayrıntısı burada açılır")
                        .font(Tema.yazi(12)).foregroundStyle(Tema.y3).multilineTextAlignment(.center)
                        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 286)
            .frame(maxHeight: .infinity)
            .background(Tema.ayrinti)
        }
    }

    private var bos: some View {
        VStack(spacing: 4) {
            Text("Kuyrukta iş yok").font(Tema.yazi(13, .medium)).foregroundStyle(Tema.y2)
            Text("Ağır bir komut koşunca burada görünür").font(Tema.yazi(12)).foregroundStyle(Tema.y3)
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }

    @ViewBuilder private func menu(_ o: IsOgesi) -> some View {
        switch o.tur {
        case .bekleyen(let b, let yer):
            if d.elleBaslatilir(b) { Button("Başlat") { d.elleBaslat(b) } }
            if yer > 1 { Button("Öne al") { d.oneAl(b) } }
            Button("Sıradan çıkar") { d.cikar(b) }
            Button("Komutu kopyala") { d.kopyala(b.komut) }
        case .tutulan(let b):
            if d.elleBaslatilir(b) { Button("Başlat") { d.elleBaslat(b) } }
            Button("Sıradan çıkar") { d.cikar(b) }
            Button("Komutu kopyala") { d.kopyala(b.komut) }
        case .kosan(let b):
            if Duraklatma.yonetilir(b) {
                Button(b.duraklatildi ? "Devam ettir" : "Duraklat") { d.duraklat(b, !b.duraklatildi) }
            }
            Button("Komutu kopyala") { d.kopyala(b.komut) }
        case .dis(let x): Button("Komutu kopyala") { d.kopyala(x.komut) }
        case .biten(let g): Button("Komutu kopyala") { d.kopyala(g.kayit.komut) }
        }
    }
}

/// Seçili işin ayrıntısı: durum, bellek, tahminin dayanağı, oturum, klasör, ham komut ve eylemler.
struct IsAyrintisi: View {
    @ObservedObject var d: Durum
    var oge: IsOgesi

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            baslik
            if let b = bekleyenBilet, d.elleBaslatilir(b) { baslatKutusu(b) }
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 6) { satirlar }
                .font(Tema.yazi(12))
            if !komut.isEmpty {
                Text(komut).font(Tema.mono(11.5)).foregroundStyle(Tema.y1).textSelection(.enabled)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 9).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tema.kod, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tema.cizgi, lineWidth: 1))
            }
            dugmeler
        }
    }

    private var bekleyenBilet: Bilet? {
        switch oge.tur {
        case .bekleyen(let b, _), .tutulan(let b): return b
        default: return nil
        }
    }

    /// Kullanıcıyı bekleyen işte en üstte: ne beklediği tek cümle, altında tam genişlik "Başlat".
    private func baslatKutusu(_ b: Bilet) -> some View {
        let soguma = d.sogumada(b)
        return VStack(alignment: .leading, spacing: 8) {
            Text(soguma ? "Bellek yüzünden iki kez düştü, bir süre kendiliğinden başlamaz"
                        : "Bu Mac'e sığmayacak kadar büyük, kendiliğinden başlamaz")
                .font(Tema.yazi(12, .medium)).foregroundStyle(Tema.y1).fixedSize(horizontal: false, vertical: true)
            Text("Başlatırsan kuyrukta başka iş kalmayınca tek başına koşar.")
                .font(Tema.yazi(11.5)).foregroundStyle(Tema.y2).fixedSize(horizontal: false, vertical: true)
            Button { d.elleBaslat(b) } label: { Text("Başlat").frame(maxWidth: .infinity) }
                .buttonStyle(AnaDugme())
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tema.turuncu.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Tema.turuncu.opacity(0.35), lineWidth: 1))
    }

    private var baslik: some View {
        let p: (String, String) = {
            switch oge.tur {
            case .kosan(let b), .bekleyen(let b, _), .tutulan(let b): return (b.gorunenAd, b.gorunenProje)
            case .dis(let x): return (x.ad, x.proje)
            case .biten(let g): return (g.ad, g.proje)
            }
        }()
        return (Text(p.0).font(Tema.yazi(15, .semibold)).foregroundColor(Tema.y1)
            + Text(p.1.isEmpty ? "" : " · \(p.1)").font(Tema.yazi(15)).foregroundColor(Tema.y2))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var komut: String {
        switch oge.tur {
        case .kosan(let b), .bekleyen(let b, _), .tutulan(let b): return b.komut
        case .dis(let x): return x.komut
        case .biten(let g): return g.kayit.komut
        }
    }

    @ViewBuilder private var satirlar: some View {
        switch oge.tur {
        case .bekleyen(let b, _), .tutulan(let b):
            satir("Durum") {
                VStack(alignment: .leading, spacing: 3) {
                    Text(durumAdi(b)).foregroundStyle(d.beklemeRenk(b) == Tema.y2 ? Tema.y1 : d.beklemeRenk(b))
                    // Bellek bekleyende sayılar Gereken ve Yer satırlarında; kısa cümle yalnız başka nedende yazılır.
                    if d.beklemeTuru(b) != .bellek {
                        // Başlık "Onay bekliyor" zaten yazılı; altında yalnız sayılar.
                        let kisa = d.beklemeKisa(b)
                        Text(kisa.hasPrefix("Onay bekliyor: ") ? Metin.buyukBasla(String(kisa.dropFirst(15))) : kisa).foregroundStyle(Tema.y2)
                    }
                    // Kullanıcıyı bekleyen işte uzun gerekçe üstteki kutuyla aynı şeyi söyler; yazılmaz.
                    if let uzun = b.bekleNeden, !uzun.isEmpty, !d.elleBaslatilir(b) {
                        Text(Metin.buyukBasla(uzun)).font(Tema.yazi(11)).foregroundStyle(Tema.y3).textSelection(.enabled)
                    }
                }
            }
            satir("Gereken", Metin.bellek(mb: b.tahmin(d.ayarlar)))
            satir("Neye göre", d.tahminGerekce(b))
            satir("Yer", yerYazi(b))
            oturum(b)
            satir("Klasör", Metin.klasor(b.cwd))
        case .kosan(let b):
            if let k = b.duraklatma {
                satir("Durum") {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Duraklatıldı, \(Metin.sure(d.simdi - k.baslangic))").foregroundStyle(Tema.turuncu)
                        Text(k.neden == .elle ? "Elle duraklatıldı, devam ettirilene kadar bekler"
                             : k.neden == .kuyrukDisi ? "Kuyruk dışı yakalandı, sırada: Mac kasıyor ve önünde bekleyen iş var; sırası gelince kaldığı yerden devam eder"
                             : "Bellek sıkıştığı için duraklatıldı, sıkışma geçince devam eder")
                            .foregroundStyle(Tema.y2)
                    }
                }
                satir("Koşuyor", Metin.sure(d.simdi - (b.baslama ?? d.simdi)))
            } else {
                satir("Durum", "Koşuyor, \(Metin.sure(d.simdi - (b.baslama ?? d.simdi)))")
            }
            if b.yakalandi == true {
                satir("Nereden", "Kuyruk dışı yakalandı: hook'tan girmedi, \(Int(Yakalama.pencere)) sn boyunca 1,5 çekirdekten fazla yedi")
            }
            if let n = b.duraklatmaSayisi, n > 0, !b.duraklatildi || n > 1 {
                satir("Duraklatma", "\(n) kez, toplam \(Metin.sure(b.duraklatmaToplam ?? 0))")
            }
            if let o = d.oncekiSure(b) { satir("Geçen sefer", "\(Metin.sure(o)) sürdü") }
            satir("Şu an", b.canliMB.map { Metin.bellek(mb: $0) } ?? "Henüz ölçülmedi")
            if let t = b.tepeMB, t > 0 { satir("En yüksek", Metin.bellek(mb: t)) }
            if let m = islemciMetni(b.cekirdek, tepe: b.tepeCekirdek, docker: b.dockerCekirdek, ortalama: false) {
                satir("İşlemci", m)
            }
            if let p = b.payMetni { satir("Pay", Metin.buyukBasla(p)) }
            satir("Ayrılan", Metin.bellek(mb: b.rezervMB(d.ayarlar)))
            satir("Neye göre", d.tahminGerekce(b))
            oturum(b)
            satir("Klasör", Metin.klasor(b.cwd))
        case .dis(let x):
            satir("Durum", x.sinif == nil ? "Kuyruk bu komutu tanımıyor" : "Sıraya girmeden başladı")
            satir("Süre", Metin.sure(d.simdi - x.baslangic))
            satir("Bellek", Metin.bellek(mb: x.bellekMB))
            satir("Oturum", x.oturum.isEmpty ? "Bilinmiyor" : x.oturum)
            satir("Süreç", "pid \(x.pid)")
        case .biten(let g):
            satir("Sonuç", g.sonucCumlesi)
            if let n = g.kayit.bellekNeden { satir("Neden", Metin.buyukBasla(n)) }
            satir("Başladı", Metin.saat(g.kayit.baslama))
            if g.kayit.bekleme >= 1 { satir("Bekledi", Metin.sure(g.kayit.bekleme)) }
            if let t = g.kayit.tepeMB, t > 0 { satir("En yüksek", Metin.bellek(mb: t)) }
            if let m = islemciMetni(g.kayit.cekirdek, tepe: g.kayit.tepeCekirdek, docker: g.kayit.dockerCekirdek, ortalama: true) {
                satir("İşlemci", m)
                if let s = g.kayit.sure { satir("Hız", Metin.buyukBasla(Gecmis.yavaslama(sure: s, tekBasina: g.kayit.tekBasinaSure))) }
            }
            satir("Oturum") { oturumMetni(g.oturum, kimlik: g.kayit.oturumKimlik, ajan: g.kayit.ajan, kayit: nil) }
        }
    }

    /// "3,2 çekirdek (tepe 7,8) + Docker 1,2"; biten işte "ortalama 2,1 çekirdek (tepe 7,8)". Ölçülmediyse nil.
    private func islemciMetni(_ c: Double?, tepe: Double?, docker: Double?, ortalama: Bool) -> String? {
        guard let c else { return nil }
        var m = (ortalama ? "ortalama " : "") + Bicim.cekirdek(c) + (tepe.map { " (tepe \(Bicim.ondalik($0)))" } ?? "")
        if let k = docker, k >= 0.1 { m += " + Docker \(Bicim.ondalik(k))" }
        return m
    }

    private func durumAdi(_ b: Bilet) -> String {
        if gorunumdeTutulan(b), !d.sogumada(b), d.beklemeTuru(b) != .onay { return "Yeri tutuluyor" }
        return BeklemeCumlesi.baslik(d.beklemeTuru(b))
    }

    private func gorunumdeTutulan(_ b: Bilet) -> Bool { d.gorunum.rezerveler.contains { $0.id == b.id } }

    /// "3,2 GB. go test bitince 5,1 GB olur."
    private func yerYazi(_ b: Bilet) -> String {
        let bos = Metin.bellek(mb: d.ayrintilar[b.id]?.bellek.bosMB ?? d.bellekDurumu.bosMB)
        guard let y = d.yerAcma(b) else { return bos }
        return "\(bos). \(y.bilet.gorunenAd) bitince \(Metin.bellek(mb: y.sonraBosMB)) olur."
    }

    private func oturum(_ b: Bilet) -> some View {
        var kayit: [String] = []
        if let p = b.oturumPid { kayit.append("pid \(p)") }
        if let t = b.tty { kayit.append(t) }
        if let t = b.transcript { kayit.append(Metin.klasor(t)) }
        return satir("Oturum") {
            oturumMetni(b.gorunenOturum, kimlik: b.oturumKimlik, ajan: b.ajan, kayit: kayit.isEmpty ? nil : kayit.joined(separator: " · "))
        }
    }

    /// Başlık; altında küçük ve seçilebilir kimlik, alt ajan türü ve kayıt alanları.
    private func oturumMetni(_ baslik: String, kimlik: String?, ajan: String?, kayit: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(baslik).fixedSize(horizontal: false, vertical: true)
            if let ajan, !ajan.isEmpty { Text("Alt ajan: \(ajan)").font(Tema.yazi(11)).foregroundStyle(Tema.y2) }
            if let kimlik, !kimlik.isEmpty {
                Text(kimlik).font(Tema.mono(10.5)).foregroundStyle(Tema.y3).textSelection(.enabled)
            }
            if let kayit { Text(kayit).font(Tema.yazi(10.5)).foregroundStyle(Tema.y3).textSelection(.enabled) }
        }
    }

    private func satir(_ ad: String, _ deger: String) -> some View {
        satir(ad) { Text(deger).fixedSize(horizontal: false, vertical: true) }
    }

    private func satir<Deger: View>(_ ad: String, @ViewBuilder _ deger: () -> Deger) -> some View {
        GridRow {
            Text(ad).foregroundStyle(Tema.y2).frame(width: 78, alignment: .leading)
            deger().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var dugmeler: some View {
        switch oge.tur {
        case .bekleyen(let b, let yer):
            HStack(spacing: 8) {
                if yer > 1 { Button("Öne al") { d.oneAl(b) }.buttonStyle(DuzDugme()) }
                Button("Sıradan çıkar") { d.cikar(b) }.buttonStyle(DuzDugme())
            }
        case .tutulan(let b):
            HStack(spacing: 8) {
                Button("Sıradan çıkar") { d.cikar(b) }.buttonStyle(DuzDugme())
            }
        case .kosan(let b):
            HStack(spacing: 8) {
                if Duraklatma.yonetilir(b) {
                    Button(b.duraklatildi ? "Devam ettir" : "Duraklat") { d.duraklat(b, !b.duraklatildi) }.buttonStyle(DuzDugme())
                }
                Button("Komutu kopyala") { d.kopyala(b.komut) }.buttonStyle(DuzDugme())
            }
        case .dis(let x): Button("Komutu kopyala") { d.kopyala(x.komut) }.buttonStyle(DuzDugme())
        case .biten(let g): Button("Komutu kopyala") { d.kopyala(g.kayit.komut) }.buttonStyle(DuzDugme())
        }
    }
}
