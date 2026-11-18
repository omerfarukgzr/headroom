import HeadroomCore
import SwiftUI

/// Geçmiş: özet sayılar, gün boyunca grafiği, komut başına özet; tek tek işler bir tık aşağıda.
struct GecmisEkrani: View {
    @ObservedObject var d: Durum

    var body: some View {
        let isler = d.donemIsleri
        let retler = d.donemRetleri
        VStack(alignment: .leading, spacing: 18) {
            ozet(isler, retler: retler.count)
                .redacted(reason: d.gecmisYuklendi ? [] : .placeholder)
            if !d.gecmisYuklendi {
                // Günlük arka planda okunurken: dolu haliyle aynı iskelet, içinde yükleniyor işareti.
                Kutu("Gün boyunca", not: "yükleniyor…") {
                    Yukleniyor().frame(height: 150)
                }
                Kutu("Komutlar", not: "yükleniyor…") {
                    ForEach(0..<5, id: \.self) { i in
                        if i > 0 { Ayrac() }
                        HStack(spacing: 12) {
                            Text("swift build · proje").frame(maxWidth: .infinity, alignment: .leading)
                            Text("12").frame(width: 44, alignment: .trailing)
                            Text("1 dk 10 sn").frame(width: 96, alignment: .trailing)
                            Text("12 sn").frame(width: 112, alignment: .trailing)
                            Text("1,2 GB").frame(width: 340, alignment: .leading)
                        }
                        .lineLimit(1).padding(.vertical, 8)
                    }
                    .redacted(reason: .placeholder)
                }
            } else if isler.isEmpty && retler.isEmpty {
                Text("Bu dönemde kuyruktan iş geçmedi").font(Tema.yazi(13)).foregroundStyle(Tema.y2)
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
            } else {
                Kutu("Gün boyunca", not: d.gecmisDonem == .hafta ? "her çubuk bir günde koşan iş sayısı"
                                                                 : "her çubuk yarım saatte koşan iş sayısı") {
                    GunGrafigi(dilimler: d.gunDilimleri(isler), hafta: d.gecmisDonem == .hafta)
                    Text(d.seritCumlesi).font(Tema.yazi(10)).foregroundStyle(Tema.y2).padding(.top, 2)
                }
                komutlar(isler)
                Button { d.gecmisTumu.toggle() } label: {
                    Text("Tek tek bütün işler (\(isler.count + retler.count)) \(d.gecmisTumu ? "⌃" : "›")").font(Tema.yazi(12)).foregroundStyle(Tema.mavi)
                }
                .buttonStyle(.plain)
                if d.gecmisTumu { GecmisListesi(isler: (isler + retler).sorted { $0.kayit.baslama > $1.kayit.baslama }) }
            }
        }
    }

    private func ozet(_ isler: [GecmisKaydi], retler: Int) -> some View {
        let duraklatilan = isler.filter { ($0.kayit.duraklatmaSayisi ?? 0) > 0 }.count
        let bekleme = isler.map(\.kayit.bekleme)
        let ortalama = bekleme.isEmpty ? 0 : bekleme.reduce(0, +) / Double(bekleme.count)
        let bellek = isler.filter { [.bellek, .supheli, .kacak].contains(Gecmis.tur($0.kayit)) }.count
        let yaz: (Double) -> String = { isler.isEmpty ? "–" : Metin.sure($0) }
        return HStack(alignment: .top, spacing: 36) {
            Istatistik(etiket: "Koşan iş", deger: "\(isler.count)")
            Istatistik(etiket: "Ortalama bekleme", deger: yaz(ortalama))
            Istatistik(etiket: "En uzun bekleme", deger: yaz(bekleme.max() ?? 0))
            Istatistik(etiket: "Bellekten duran iş", deger: "\(bellek)", renk: bellek > 0 ? Tema.kirmizi : Tema.y1)
            if duraklatilan > 0 { Istatistik(etiket: "Duraklatılan iş", deger: "\(duraklatilan)", renk: Tema.turuncu) }
            if retler > 0 { Istatistik(etiket: "Reddedilen komut", deger: "\(retler)") }
            Spacer(minLength: 0)
            Picker("Dönem", selection: $d.gecmisDonem) {
                ForEach(GecmisDonem.allCases, id: \.self) { Text($0.ad).tag($0) }
            }
            .pickerStyle(.menu).labelsHidden().fixedSize().controlSize(.small)
            .unredacted()
        }
    }

    // MARK: Komutlar

    private func komutlar(_ isler: [GecmisKaydi]) -> some View {
        let satirlar = d.komutOzetleri(isler)
        let enCok = max(1, satirlar.compactMap(\.tepeMB).max() ?? 1)
        return Kutu("Komutlar", not: "en çok bellek kullanandan aza") {
            HStack(spacing: 12) {
                Text("Komut").frame(maxWidth: .infinity, alignment: .leading)
                Text("Koşu").frame(width: 44, alignment: .trailing)
                Text("Ortalama süre").frame(width: 96, alignment: .trailing)
                Text("Ortalama bekleme").frame(width: 112, alignment: .trailing)
                Text("En yüksek bellek").frame(width: 340, alignment: .leading)
            }
            .font(Tema.yazi(12, .medium)).foregroundStyle(Tema.y2).lineLimit(1).padding(.bottom, 7)
            Ayrac()
            ForEach(Array(satirlar.prefix(10).enumerated()), id: \.element.id) { i, s in
                if i > 0 { Ayrac() }
                HStack(spacing: 12) {
                    IsBasligi(ad: s.ad, proje: s.proje, agirlik: .semibold).frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(s.kosu)").frame(width: 44, alignment: .trailing)
                    Text(s.ortalamaSure.map(Metin.sure) ?? "–").frame(width: 96, alignment: .trailing)
                    Text(s.ortalamaBekleme < 1 ? "–" : Metin.sure(s.ortalamaBekleme)).frame(width: 112, alignment: .trailing)
                    HStack(spacing: 10) {
                        MiniCubuk(oran: Double(s.tepeMB ?? 0) / Double(enCok),
                                  renk: s.bellektenDuran > 0 ? Tema.turuncu : Tema.uygulama).frame(width: 110)
                        Text(s.tepeMB.map { Metin.bellek(mb: $0) } ?? "–").fixedSize()
                        if s.bellektenDuran > 0 {
                            Text("· \(s.bellektenDuran) kez bellekten durdu").foregroundStyle(Tema.kirmizi).lineLimit(1)
                        }
                    }
                    .frame(width: 340, alignment: .leading)
                }
                .lineLimit(1).padding(.vertical, 8)
            }
            if satirlar.count > 10 {
                Ayrac()
                Text("ve \(satirlar.count - 10) komut daha; hepsi aşağıdaki tek tek listede")
                    .font(Tema.yazi(12)).foregroundStyle(Tema.y2).padding(.top, 8)
            }
        }
    }
}

/// Dönemdeki bütün işler, tek tek: işaret, iş, oturum başlığı, başladı, bekledi, sürdü, en yüksek bellek, sonuç.
struct GecmisListesi: View {
    var isler: [GecmisKaydi]

    var body: some View {
        let bugunDegil = isler.contains { !Calendar.current.isDateInToday(Date(timeIntervalSince1970: $0.kayit.baslama)) }
        Kutu {
            satir(isaret: nil, ad: Text("İş"), oturum: "Oturum", basladi: "Başladı", bekledi: "Bekledi", surdu: "Sürdü",
                  tepe: "En yüksek", sonuc: "Sonuç", genis: bugunDegil)
                .font(Tema.yazi(12, .medium)).foregroundStyle(Tema.y2).padding(.bottom, 7)
            Ayrac()
            LazyVStack(spacing: 0) {
                ForEach(Array(isler.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Ayrac() }
                    let k = g.kayit
                    satir(isaret: Isaret.gecmis(k), ad: Text(g.ad).fontWeight(.medium) + Text(g.proje.isEmpty ? "" : " · \(g.proje)").foregroundColor(Tema.y2),
                          oturum: g.oturum, basladi: Metin.saat(k.baslama), bekledi: k.bekleme < 1 ? "–" : Metin.sure(k.bekleme),
                          surdu: k.reddedildi ? "–" : (k.sure.map(Metin.sure) ?? "koşuyor"), tepe: k.tepeMB.flatMap { $0 > 0 ? Metin.bellek(mb: $0) : nil } ?? "–",
                          sonuc: g.sonucKisa, genis: bugunDegil)
                        .font(Tema.yazi(12)).padding(.vertical, 6)
                        .help(k.reddedildi ? k.komut + (k.retMesaji.map { "\n\n" + $0 } ?? "") : k.komut)
                }
            }
        }
    }

    private func satir(isaret: Isaret?, ad baslik: Text, oturum: String, basladi: String, bekledi: String, surdu: String,
                       tepe: String, sonuc: String, genis: Bool) -> some View {
        HStack(spacing: 12) {
            Group { if let isaret { IsIsareti(isaret: isaret, boyut: 14) } else { Color.clear } }.frame(width: 16, height: 14)
            baslik.lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            Text(oturum).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).help(oturum)
            Text(basladi).frame(width: genis ? 92 : 44, alignment: .trailing)
            Text(bekledi).frame(width: 72, alignment: .trailing)
            Text(surdu).frame(width: 72, alignment: .trailing)
            Text(tepe).frame(width: 64, alignment: .trailing)
            Text(sonuc).foregroundStyle(Tema.y2).frame(width: 150, alignment: .leading)
        }
        .lineLimit(1)
    }
}
