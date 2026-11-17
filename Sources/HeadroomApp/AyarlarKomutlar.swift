import HeadroomCore
import SwiftUI

/// Komutlar: hangi komut hangi türden sıraya girer (hazır liste + kullanıcının ekledikleri) ve "komut dene".
struct KomutAyarlari: View {
    @ObservedObject var d: Durum
    @State private var deneme = "pnpm vitest run src/pages"
    @State private var yeni: [String: String] = [:]

    var body: some View {
        ForEach(Sinif.hepsi, id: \.self) { tur($0) }
        RetListesi(d: d)
        AyarGrubu(baslik: "Komut dene") {
            VStack(alignment: .leading, spacing: 8) {
                KomutAlani(yerTutucu: "Bir komut yaz", metin: $deneme)
                HStack(spacing: Tema.b2) {
                    Nokta(renk: sonuc.sinif == nil ? Tema.y3 : sonuc.sinif == "ret" ? Tema.turuncu : Tema.mavi, boyut: 7)
                    Text(sonuc.metin).foregroundStyle(Tema.y2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .font(Tema.yazi(12))
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
    }

    private func tur(_ s: String) -> some View {
        let ekler = d.ayarlar.ekKomutlar[s] ?? []
        let alan = Binding(get: { yeni[s] ?? "" }, set: { yeni[s] = $0 })
        return AyarGrubu(baslik: Metin.sinif(s)) {
            VStack(alignment: .leading, spacing: 8) {
                if let a = Siniflandirici.aciklama[s] { Text(a).font(Tema.yazi(11.5)).foregroundStyle(Tema.y2) }
                Akis {
                    ForEach(Siniflandirici.gosterim[s] ?? [], id: \.self) { KomutEtiketi(metin: $0) }
                    ForEach(ekler, id: \.self) { k in
                        Button { d.ayarKaydet { $0.ekKomutlar[s]?.removeAll { $0 == k } } } label: {
                            KomutEtiketi(metin: k, silinir: true)
                        }
                        .buttonStyle(.plain).help("Listeden çıkar")
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Ayrac()
            HStack(spacing: Tema.b2) {
                KomutAlani(yerTutucu: "Komut ekle…", metin: alan) { ekle(s) }
                Button("Ekle") { ekle(s) }.buttonStyle(DuzDugme())
                    .disabled(alan.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private func ekle(_ s: String) {
        let k = (yeni[s] ?? "").split(separator: " ").joined(separator: " ")
        guard !k.isEmpty else { return }
        d.ayarKaydet { a in
            var liste = a.ekKomutlar[s] ?? []
            if !liste.contains(k) { liste.append(k) }
            a.ekKomutlar[s] = liste
        }
        yeni[s] = ""
    }

    private var sonuc: (sinif: String?, metin: String) {
        guard !deneme.trimmingCharacters(in: .whitespaces).isEmpty else { return (nil, "Bir komut yazınca hangi türden sıraya gireceği burada görünür") }
        if let k = Siniflandirici.retKurali(komut: deneme, cwd: NSHomeDirectory(), kurallar: d.ayarlar.retKurallari) {
            return ("ret", "Bu Mac'te koşmaz" + (k.mesaj.isEmpty ? "" : ": \(k.mesaj)"))
        }
        guard let s = Siniflandirici.sinif(komut: deneme, cwd: NSHomeDirectory(), ayarlar: d.ayarlar) else {
            return (nil, "Sıraya girmez, hemen koşar")
        }
        let gecmis = d.ornekKipi ? [] : BellekGecmisi.oku(anahtar: Tahminci.anahtar(komut: deneme, cwd: NSHomeDirectory()))
        let t = Tahminci.tahmin(komut: deneme, sinif: s, ayar: d.ayarlar, gecmis: gecmis)
        let bellek = t.kaynak == .sinif ? "ilk kez koşacak, \(Metin.bellek(mb: t.mb)) ayrılır"
                                         : "\(Metin.bellek(mb: t.mb)) ayrılır (\(t.aciklama))"
        return (s, "\(Metin.sinif(s)) olarak sıraya girer · \(bellek)")
    }
}

/// Öğeleri satıra sığdığı kadar dizer, sığmayanı alt satıra atar (komut etiketleri için).
struct Akis: Layout {
    var aralik: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = yerlestir(genislik: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? s.genislik, height: s.yukseklik)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let s = yerlestir(genislik: bounds.width, subviews: subviews)
        for (i, n) in s.noktalar.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + n.x, y: bounds.minY + n.y), proposal: .unspecified)
        }
    }

    private func yerlestir(genislik: CGFloat, subviews: Subviews) -> (noktalar: [CGPoint], genislik: CGFloat, yukseklik: CGFloat) {
        var noktalar: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, satir: CGFloat = 0, enGenis: CGFloat = 0
        for s in subviews {
            let b = s.sizeThatFits(.unspecified)
            if x > 0, x + b.width > genislik {
                x = 0
                y += satir + aralik
                satir = 0
            }
            noktalar.append(CGPoint(x: x, y: y))
            x += b.width + aralik
            satir = max(satir, b.height)
            enGenis = max(enGenis, x - aralik)
        }
        return (noktalar, enGenis, y + satir)
    }
}

/// Komut etiketi: mono yazı, hafif zeminli küçük kutu.
struct KomutEtiketi: View {
    var metin: String
    var silinir = false

    var body: some View {
        HStack(spacing: Tema.b1) {
            Text(metin).font(Tema.mono(11)).foregroundStyle(Tema.y1)
            if silinir { Text("✕").font(.system(size: 9, weight: .semibold)).foregroundStyle(Tema.y2) }
        }
        .padding(.horizontal, 7).frame(height: 22)
        .background(Tema.dugme, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Komut yazma alanı: koyu zeminli düz metin kutusu.
struct KomutAlani: View {
    var yerTutucu: String
    @Binding var metin: String
    var gonder: () -> Void = {}

    var body: some View {
        TextField(yerTutucu, text: $metin)
            .textFieldStyle(.plain).font(Tema.mono(12))
            .onSubmit(gonder)
            .padding(.horizontal, 8).frame(height: 26)
            .background(Tema.kod, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tema.cizgi, lineWidth: 1))
    }
}
