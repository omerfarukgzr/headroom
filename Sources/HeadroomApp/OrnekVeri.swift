import Foundation
import HeadroomCore

/// `--resim … --ornek dolu|bos|sikisma|kapali`: ekranları uydurma veriyle çizmek için. Gerçek kuyruğa ve dosyalara dokunmaz.
/// Proje, oturum adları ve komutlar genel örneklerdir.
/// Faz 3: `onay` (çok büyük iş onay bekliyor, bir iş elle duraklatılmış), `duraklatma` (sıkışmada en genç iş duraklatıldı).
/// `zorlaniyor`: bellek zorlanıyor (hafif kademe), bir iş koşuyor, öbürleri tek tek bekliyor.
enum OrnekHal: String { case dolu, bos, sikisma, kapali, onay, duraklatma, zorlaniyor }

extension Durum {
    func ornekDoldur(_ hal: OrnekHal) {
        ornekKipi = true
        let an = Date().timeIntervalSince1970
        simdi = an
        var a = Ayarlar()
        a.aralik = 0
        a.bellekTavani = 6860
        a.toplam = 4
        a.sinirlar["agir"] = 3
        a.etkin = hal != .kapali
        a.ekKomutlar = ["agir": ["deno test"]]
        if hal != .bos { a.retKurallari = [RetKurali(komut: "vue-tsc", kok: "/Users/ornek/proje/panel", mesaj: Durum.ornekRetMesaji)] }
        ayarlar = a

        let bos = hal == .bos
        makine = ornekMakine(sikisma: hal == .sikisma || hal == .duraklatma, bos: bos)
        if hal == .onay { makine.oda = UInt64(3.0 * 1_073_741_824) }
        fan = ornekFan(sicak: hal == .sikisma)
        fanYardimci = true

        var g = Gorunum()
        if !bos {
            g.kosanlar = [
                bilet("k1", "agir", "cd ~/proje/panel && go test ./domain/...", "go test", "panel", "Mac donma sorunu", an - 72,
                      kosuyor: true, tahmin: 2048, canli: 1946),
                bilet("k2", "tarayici", "npx playwright test e2e/", "Playwright", "mobil", "Ödeme akışı uçtan uca testleri",
                      an - 125, kosuyor: true, tahmin: 1536, canli: 1331, kaynak: "sinif"),
            ]
            g.bekleyenler = [
                bilet("b1", "agir", "pnpm exec vue-tsc --noEmit", "vue-tsc", "panel", "Panel tip hatalarını temizle", an - 25,
                      tahmin: 6349),
                bilet("b2", "tarayici", "npx playwright test tests/arama.spec.ts", "Playwright", "site",
                      "Site arama sonuçları sayfası neden boş geliyor, filtre ve sıralama birlikte bozuluyor", an - 14,
                      tahmin: 1229),
            ]
            var s = bilet("r1", "agir", "pnpm exec tsc -b", "tsc", "panel", "Panel tip hatalarını temizle", an - 60, tahmin: 8970)
            s.durum = .yeni
            s.sogumaSonu = an + 250
            s.bekleTuru = BeklemeTuru.soguma.rawValue
            s.bekleNeden = "aynı komut son 10 dk içinde 2 kez bellek yüzünden sonlandı; soğuma 4 dk sonra bitiyor"
            g.rezerveler = [s]
        }
        for i in g.kosanlar.indices {
            g.kosanlar[i].gozcuSurum = Duraklatma.gozcuSurumu
            g.kosanlar[i].gozcuPid = 52_000 + Int32(i)
            g.kosanlar[i].arkaPlan = true
        }
        if hal == .duraklatma {
            // En son başlayan (go test) bellek sıkışınca duraklatıldı.
            g.kosanlar[0].duraklatma = DuraklatmaKaydi(baslangic: an - 35, neden: .sikisma, gozcuPid: 52_000)
            g.kosanlar[0].duraklatmaSayisi = 1
        }
        if hal == .onay {
            g.kosanlar[1].duraklatma = DuraklatmaKaydi(baslangic: an - 50, neden: .elle, gozcuPid: 52_001)
            g.kosanlar[1].duraklatmaSayisi = 1
            g.kosanlar.removeFirst()
            g.bekleyenler[0].tahminMB = 8192
            g.bekleyenler[0].tahminAciklama = "aynı komutun son 3 koşusunun tepesi 6,8 GB × 1,2"
            g.bekleyenler[0].bekleTuru = BeklemeTuru.onay.rawValue
            g.bekleyenler[0].bekleNeden = "8,0 GB istiyor (aynı komutun son 3 koşusunun tepesi 6,8 GB × 1,2); kuyruk boşken bu Mac'te "
                + "4,3 GB çalışma odası var, iş bu makineye sığmıyor; böyle iş kendiliğinden başlamaz, kullanıcı Headroom'dan "
                + "\"Yine de başlat\" derse ya da `headroom baslat A\(g.bekleyenler[0].no ?? 0)` koşarsa kuyrukta başka iş koşmuyorken tek başına başlar"
            g.rezerveler = []
        }
        if hal == .zorlaniyor {
            // Bellek zorlanıyor: go test koşuyor, tarayıcı testi tek tek bekliyor, vue-tsc büyük olduğu için bekliyor.
            g.kosanlar.removeLast()
            var s = SikismaDurumu()
            s.guncelleme = an
            s.hizlar = VmHizlari(swapin: 2_900, swapout: 1_200, decomp: 84_000, comp: 60_000, pencere: 10)
            s.kademe = .zorlaniyor
            s.anlik = .zorlaniyor
            s.zorlanmaBaslangic = an - 90
            makine.sikisma = s
        }
        gorunum = g
        kararlariHesapla()

        disIsler = bos ? [] : [
            DisSatir(pid: 41_001, komut: "cargo build --release", ad: "cargo build", proje: "arac", oturum: "Komut satırı aracı",
                     sinif: nil, bellekMB: 2458, baslangic: an - 250),
        ]
        let gb: UInt64 = 1_048_576
        gruplar = [
            Grup(id: "c1", ad: "panel-3b", tur: .claude, cpu: 103, bellek: 3900 * gb, adet: 12, ayrinti: "", kokPid: 1),
            Grup(id: "c2", ad: "mobil-af", tur: .claude, cpu: 61, bellek: 3100 * gb, adet: 8, ayrinti: "", kokPid: 2),
            Grup(id: "c3", ad: "site-4e", tur: .claude, cpu: 12, bellek: 2400 * gb, adet: 5, ayrinti: "", kokPid: 3),
            Grup(id: "c4", ad: "arac-b7", tur: .claude, cpu: 9, bellek: 1300 * gb, adet: 4, ayrinti: "", kokPid: 4),
            Grup(id: "a1", ad: "Google Chrome", tur: .uygulama, cpu: 24, bellek: 5840 * gb, adet: 38, ayrinti: "", kokPid: 5),
            Grup(id: "a2", ad: "OrbStack", tur: .uygulama, cpu: 8, bellek: 2970 * gb, adet: 6, ayrinti: "", kokPid: 6),
            Grup(id: "a3", ad: "iTerm2", tur: .uygulama, cpu: 4, bellek: 2050 * gb, adet: 3, ayrinti: "", kokPid: 7),
        ]
        gecmis = bos ? [] : ornekGecmis(an: an)
        olcumler = ornekOlcumler(an: an, sikisma: hal == .sikisma)
        gecmisYuklendi = true
        olcumYuklendi = true
        ornekGrafikler(an: an, sikisma: hal == .sikisma)
    }

    static let ornekRetMesaji = "Tam tip kontrolü yerelde koşmaz; PR'daki testte koşar. Yerelde yalnız değişen dosyalara eslint ve ilgili vitest koş."

    private func bilet(_ id: String, _ sinif: String, _ komut: String, _ ad: String, _ proje: String, _ baslik: String,
                       _ zaman: Double, kosuyor: Bool = false, tahmin: Int, canli: Int? = nil, kaynak: String = "gecmis") -> Bilet {
        var b = Bilet(id: id, sinif: sinif, komut: komut, cwd: "/Users/ornek/proje/\(proje)", oturum: "\(proje)-3b",
                      oturumKimlik: "8f2c41d0-\(id)-4b7e-9a51-0c6e2d1f\(id)", simdi: zaman)
        b.durum = kosuyor ? .kosuyor : .bekliyor
        b.no = id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 900 + 100
        b.baslama = kosuyor ? zaman : nil
        b.tahminMB = tahmin
        b.tahminKaynak = kaynak
        b.tahminAciklama = kaynak == "gecmis" ? "aynı komutun son 3 koşusunun tepesi \(Bicim.mb(Int(Double(tahmin) / 1.2))) × 1,2" : nil
        b.canliMB = canli
        b.tepeMB = canli
        b.isAdi = ad
        b.proje = proje
        b.oturumBasligi = baslik
        b.oturumPid = 48_000 + Int32(b.no ?? 0)
        b.tty = "ttys0\(b.no.map { $0 % 30 } ?? 1)"
        if id == "b1" { b.ajan = "isci" }
        return b
    }

    private func ornekMakine(sikisma: Bool, bos: Bool) -> Makine {
        var m = Makine()
        let gb: UInt64 = 1_073_741_824
        m.ram = 16 * gb
        m.islemci = bos ? 18 : (sikisma ? 71 : 42)
        m.islemciKullanici = bos ? 14 : (sikisma ? 48 : 36)
        m.islemciSistem = m.islemci - m.islemciKullanici
        m.cekirdekler = [84, 80, 78, 76, 46, 44, 42, 40]
        m.hizliSayisi = 4
        m.uygulama = UInt64((bos ? 7.4 : 12.2) * Double(gb))
        m.sikistirilmis = UInt64((sikisma ? 2.4 : 0.6) * Double(gb))
        m.swapKullanilan = UInt64((sikisma ? 12.6 : 10.3) * Double(gb))
        m.swapToplam = 14 * gb
        m.oda = UInt64((bos ? 9.0 : 11.0) * Double(gb))
        m.basinc = 2
        var s = SikismaDurumu()
        s.guncelleme = simdi
        if sikisma {
            s.sikisiyor = true
            s.baslangic = simdi - 40
            s.hizlar = VmHizlari(swapin: 6200, swapout: 3100, decomp: 210_000, comp: 90_000, pencere: 10)
        } else {
            s.hizlar = VmHizlari(swapin: bos ? 0 : 120, swapout: 40, decomp: bos ? 800 : 9_000, comp: 4_000, pencere: 10)
        }
        m.sikisma = s
        return m
    }

    private func ornekFan(sicak: Bool) -> FanDurumu {
        var f = FanDurumu()
        f.varMi = true
        f.hiz = sicak ? 5_820 : 3_480
        f.enAz = 1_199
        f.enCok = 7_199
        f.sicaklik = sicak ? 86 : 71
        return f
    }

    /// `--fan oto|elle|tam|hata|eski|izin|durdu`: fan bölümünün halleri (örnek veriyle).
    func ornekFanHali(_ hal: String) {
        switch hal {
        case "elle":
            ayarlar.fanKipi = .elle
            ayarlar.fanDevirleri.elle = 3_000
            fan.elle = true
            fan.hiz = 3_012
        case "tam":
            ayarlar.fanKipi = .tam
            fan.elle = true
            fan.hiz = 7_147
        case "hata":
            ayarlar.fanKipi = .tam
            fan.hiz = 4_532
            fanHata = "fan elle kipine geçmedi; fan Otomatik'e geri verildi"
        case "eski":
            ayarlar.fanKipi = .tam
            fan.elle = true
            fan.hiz = 7_147
            fanYardimciEski = true
            fanHata = "fan elle kipine geçmedi (bu modelde desteklenmiyor olabilir)"
        case "izin":
            fanYardimci = false
        case "durdu":
            ayarlar.fanKipi = .dengeli
            fan.hiz = 2_480
            fanKoruma.durdu = true
        default:
            ayarlar.fanKipi = .oto
        }
    }
}
