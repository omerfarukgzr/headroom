import HeadroomCore
import SwiftUI

/// Sınırlar: bellek, aynı anda koşan iş sayısı, işlemci; altta ileri ayarlar (bellek sıkışması eşikleri).
struct SinirAyarlari: View {
    @ObservedObject var d: Durum

    var body: some View {
        let a = d.ayarlar
        let ram = d.makine.ramMB
        AyarGrubu(baslik: "Bellek") {
            AyarSatiri(etiket: "Kuyruk işleri en çok ne kadar bellek kullansın", aciklama: "Açık uygulamalara yer kalsın diye",
                       ilk: true) {
                AyarSurgusu(deger: Double(a.tavanMB(ramMB: ram)), aralik: 1024...Double(max(2048, ram)), adim: 512,
                            yazi: { Metin.bellek(mb: Int($0)) }) { v in d.ayarKaydet { $0.bellekTavani = Int(v) } }
            }
            ilkKosu("İlk kez koşan işe ayrılan bellek", "Test ve derleme. Headroom, gerçek kullanımı ilk koşudan sonra öğrenir", "agir")
            ilkKosu("İlk kez koşan tarayıcı testine ayrılan", nil, "tarayici")
            ilkKosu("İlk kez açılan sanal makineye ayrılan", nil, "vm")
        }
        BuyukIsVeDuraklatmaAyarlari(d: d)
        AyarGrubu(baslik: "Aynı anda en çok") {
            AyarSatiri(etiket: "Bütün işler", aciklama: "Türlerin toplamı bunu geçemez", ilk: true) {
                AyarSayaci(deger: a.toplam, aralik: 1...8) { v in d.ayarKaydet { $0.toplam = v } }
            }
            sinif("Test ve derleme", nil, "agir")
            sinif("Tarayıcı testi", "Her biri ayrı bir Chrome açar", "tarayici")
            sinif("Sanal makine", nil, "vm")
        }
        AyarGrubu(baslik: "İşlemci") {
            AyarSatiri(etiket: "İşlemci bu kadar doluyken yeni iş başlamasın",
                       aciklama: "Şu an \(Metin.yuzde(d.makine.islemciKullanici))", ilk: true) {
                AyarSurgusu(deger: Double(a.islemciEsigi), aralik: 40...100, adim: 5, yazi: { "%\(Int($0))" }) { v in
                    d.ayarKaydet { $0.islemciEsigi = Int(v) }
                }
            }
        }
        AyarGrubu(baslik: "İleri: bellek zorlanıyor (işler tek tek başlar)") {
            let h = d.makine.sikisma.hizlar
            hizSatiri("Swap'ten okuma bu hızı geçerse", h?.swapin, \.swapinKapat, 10...400, 5, ilk: true)
            hizSatiri("Ya da sıkıştırılmış bellek açma bu hızı geçerse", h?.decomp, \.decompKapat, 500...8000, 100)
            AyarSatiri(etiket: "Zorlanırken başlayabilecek en büyük iş",
                       aciklama: "Daha çok isteyen iş zorlanma geçince başlar") {
                AyarSayaci(deger: a.zorlanmaEnBuyukMB, aralik: 256...16384, adim: 256, yazi: { Metin.bellek(mb: $0) }) { v in
                    d.ayarKaydet { $0.zorlanmaEnBuyukMB = v }
                }
            }
        }
        AyarGrubu(baslik: "İleri: bellek sıkıştı (yeni iş başlamaz)") {
            let h = d.makine.sikisma.hizlar
            hizSatiri("Swap'ten okuma bu hızı geçerse", h?.swapin, \.agirSwapin, 10...800, 5, ilk: true)
            hizSatiri("Aynı anda swap'e yazma da bu hızı geçerse", h?.swapout, \.agirSwapout, 5...800, 5)
            hizSatiri("Ya da sıkıştırılmış bellek açma bu hızı geçerse", h?.decomp, \.agirDecomp, 500...8000, 100)
            AyarSatiri(etiket: "Hızlar düştükten sonra ne kadar sakinlik beklensin",
                       aciklama: "Bu süre sınırın altında kalınca baskı bir kademe iner") {
                AyarSayaci(deger: a.sakinSure, aralik: 5...120, adim: 5, yazi: { "\($0) sn" }) { v in
                    d.ayarKaydet { $0.sakinSure = v }
                }
            }
        }
    }

    /// Hız eşiği satırı: kaydırıcı MB/sn gösterir, ayara sayfa/sn yazar; açıklamada şimdiki hız.
    private func hizSatiri(_ etiket: String, _ simdiki: Double?, _ alan: WritableKeyPath<Ayarlar, Int>,
                           _ aralik: ClosedRange<Double>, _ adim: Double, ilk: Bool = false) -> some View {
        AyarSatiri(etiket: etiket, aciklama: simdiki.map { "Şu an \(Metin.hiz(Metin.mbSn(sayfa: $0)))" }, ilk: ilk) {
            AyarSurgusu(deger: Metin.mbSn(sayfa: Double(d.ayarlar[keyPath: alan])).rounded(), aralik: aralik, adim: adim,
                        yazi: { Metin.hiz($0) }) { v in d.ayarKaydet { $0[keyPath: alan] = Metin.sayfa(mbSn: v) } }
        }
    }

    private func ilkKosu(_ etiket: String, _ aciklama: String?, _ s: String) -> some View {
        AyarSatiri(etiket: etiket, aciklama: aciklama) {
            AyarSayaci(deger: d.ayarlar.sinifTahmini(s), aralik: 256...16384, adim: 256, yazi: { Metin.bellek(mb: $0) }) { v in
                d.ayarKaydet { $0.sinifBellek[s] = v }
            }
        }
    }

    private func sinif(_ etiket: String, _ aciklama: String?, _ s: String) -> some View {
        AyarSatiri(etiket: etiket, aciklama: aciklama) {
            AyarSayaci(deger: d.ayarlar.sinir(s), aralik: 1...8) { v in d.ayarKaydet { $0.sinirlar[s] = v } }
        }
    }
}
