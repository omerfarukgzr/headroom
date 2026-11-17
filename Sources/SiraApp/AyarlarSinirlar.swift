import SiraCore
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
            ilkKosu("İlk kez koşan işe ayrılan bellek", "Test ve derleme. Sıra, gerçek kullanımı ilk koşudan sonra öğrenir", "agir")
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
        AyarGrubu(baslik: "İleri") {
            let h = d.makine.sikisma.hizlar
            AyarSatiri(etiket: "Swap'ten okuma bu hızı geçerse bellek sıkıştı sayılsın",
                       aciklama: simdi(h.map { Metin.mbSn(sayfa: $0.swapin) }), ilk: true) {
                AyarSurgusu(deger: Metin.mbSn(sayfa: Double(a.swapinKapat)).rounded(), aralik: 10...400, adim: 5,
                            yazi: { Metin.hiz($0) }) { v in
                    d.ayarKaydet { $0.swapinKapat = Metin.sayfa(mbSn: v); $0.swapinAc = Metin.sayfa(mbSn: v / 2) }
                }
            }
            AyarSatiri(etiket: "Sıkıştırılmış bellek açma bu hızı geçerse bellek sıkıştı sayılsın",
                       aciklama: simdi(h.map { Metin.mbSn(sayfa: $0.decomp) })) {
                AyarSurgusu(deger: Metin.mbSn(sayfa: Double(a.decompKapat)).rounded(), aralik: 500...8000, adim: 100,
                            yazi: { Metin.hiz($0) }) { v in
                    d.ayarKaydet { $0.decompKapat = Metin.sayfa(mbSn: v); $0.decompAc = Metin.sayfa(mbSn: v / 2) }
                }
            }
            AyarSatiri(etiket: "Sıkışma bitince işler ne kadar sakinlik beklesin",
                       aciklama: "Hızlar bu süre boyunca yarısının altında kalınca yeni iş başlar") {
                AyarSayaci(deger: a.sakinSure, aralik: 10...120, adim: 5, yazi: { "\($0) sn" }) { v in
                    d.ayarKaydet { $0.sakinSure = v }
                }
            }
        }
    }

    /// "Şu an 12 MB/sn. Yarısının altına inince yeniden başlar."
    private func simdi(_ mbSn: Double?) -> String {
        (mbSn.map { "Şu an \(Metin.hiz($0)). " } ?? "") + "Yarısının altına inince işler yeniden başlar"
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
