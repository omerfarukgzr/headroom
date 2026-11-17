import HeadroomCore
import SwiftUI

/// Komutlar → "Bu Mac'te koşmayan komutlar": her kural komut, proje (boşsa her yerde) ve oturuma gösterilecek mesaj.
/// Satır düzeni Ayarlar'ın diğer satırlarıyla aynı: solda komut etiketi ve mesaj, sağda Sil.
struct RetListesi: View {
    @ObservedObject var d: Durum
    @State private var komut = ""
    @State private var proje = ""
    @State private var mesaj = ""

    var body: some View {
        AyarGrubu(baslik: "Bu Mac'te koşmayan komutlar") {
            let kurallar = d.ayarlar.retKurallari
            if kurallar.isEmpty {
                Text("Yok. Eklenen komut sıraya girmez, oturuma mesajın verilir.")
                    .font(Tema.yazi(11.5)).foregroundStyle(Tema.y2)
                    .padding(.horizontal, 12).padding(.vertical, 10)
            }
            ForEach(Array(kurallar.enumerated()), id: \.element.id) { i, k in
                if i > 0 { Ayrac() }
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: Tema.b2) {
                            KomutEtiketi(metin: k.komut)
                            Text(k.projeAdi.map { "yalnız \($0)" } ?? "her projede").font(Tema.yazi(11.5)).foregroundStyle(Tema.y2)
                                .help(k.kok ?? "")
                        }
                        if !k.mesaj.isEmpty {
                            Text(k.mesaj).font(Tema.yazi(11.5)).foregroundStyle(Tema.y2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Sil") { d.ayarKaydet { $0.retKurallari.removeAll { $0.id == k.id } } }.buttonStyle(DuzDugme())
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
            }
            Ayrac()
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: Tema.b2) {
                    KomutAlani(yerTutucu: "Komut (ör. vue-tsc)", metin: $komut)
                    KomutAlani(yerTutucu: "Proje klasörü (boşsa her yerde)", metin: $proje)
                }
                HStack(spacing: Tema.b2) {
                    KomutAlani(yerTutucu: "Oturuma gösterilecek mesaj", metin: $mesaj) { ekle() }
                    Button("Ekle") { ekle() }.buttonStyle(DuzDugme())
                        .disabled(komut.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private func ekle() {
        let k = komut.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !k.isEmpty else { return }
        let p = proje.trimmingCharacters(in: .whitespaces)
        let kok = p.isEmpty ? nil : ((p as NSString).expandingTildeInPath as NSString).standardizingPath
        let kural = RetKurali(komut: k, kok: kok, mesaj: mesaj.trimmingCharacters(in: .whitespacesAndNewlines))
        d.ayarKaydet { a in
            a.retKurallari.removeAll { $0.id == kural.id }
            a.retKurallari.append(kural)
        }
        komut = ""
        proje = ""
        mesaj = ""
    }
}

/// Sınırlar → "Çok büyük iş" ve "Duraklatma" grupları.
struct BuyukIsVeDuraklatmaAyarlari: View {
    @ObservedObject var d: Durum

    var body: some View {
        let a = d.ayarlar
        AyarGrubu(baslik: "Çok büyük iş") {
            AyarSatiri(etiket: "Boş odayı bu kadar aşan iş onay beklesin",
                       aciklama: "Şu an kuyruk boşken \(Metin.bellek(mb: d.bosOdaMB)) yer var", ilk: true) {
                AyarSayaci(deger: a.cokBuyukFarkMB, aralik: 0...8192, adim: 256,
                           yazi: { $0 == 0 ? "Kapalı" : Metin.bellek(mb: $0) }) { v in d.ayarKaydet { $0.cokBuyukFarkMB = v } }
            }
            AyarSatiri(etiket: "Ya da boş odanın şu katından büyükse", aciklama: "Odayı az aşan iş tek başına başlar") {
                AyarSayaci(deger: Int((a.cokBuyukOran * 100).rounded()), aralik: 0...300, adim: 5,
                           yazi: { $0 == 0 ? "Kapalı" : "%\($0)" }) { v in d.ayarKaydet { $0.cokBuyukOran = Double(v) / 100 } }
            }
        }
        AyarGrubu(baslik: "Duraklatma") {
            AyarSatiri(etiket: "Bellek sıkışınca en son başlayan iş duraklatılsın",
                       aciklama: "Yalnız sıkıştı seviyesinde ve arka planda koşan işler. Tarayıcı ve sanal makine "
                           + "duraklatılmaz. Tek kalan iş hemen devam eder", ilk: true) {
                anahtar(a.otomatikDuraklat) { v in d.ayarKaydet { $0.otomatikDuraklat = v } }
            }
            AyarSatiri(etiket: "Sıkışma ne kadar sürünce", aciklama: nil) {
                AyarSayaci(deger: a.duraklatGecikme, aralik: 2...120, adim: 2, yazi: { "\($0) sn" }) { v in
                    d.ayarKaydet { $0.duraklatGecikme = v }
                }
            }
            AyarSatiri(etiket: "En uzun duraklatma", aciklama: "Dolunca iş, sıkışma sürse de devam eder") {
                AyarSayaci(deger: a.enUzunDuraklatma / 60, aralik: 0...60, yazi: { $0 == 0 ? "Sınırsız" : "\($0) dk" }) { v in
                    d.ayarKaydet { $0.enUzunDuraklatma = v * 60 }
                }
            }
            AyarSatiri(etiket: "Ön plandaki işler de duraklatılsın",
                       aciklama: "Claude'un komut süresi işlerken durursa oturum komutu sonlandırabilir") {
                anahtar(a.onPlanDuraklat) { v in d.ayarKaydet { $0.onPlanDuraklat = v } }
            }
        }
    }

    private func anahtar(_ deger: Bool, _ yaz: @escaping (Bool) -> Void) -> some View {
        Toggle("", isOn: Binding(get: { deger }, set: yaz))
            .toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Tema.mavi)
    }
}
