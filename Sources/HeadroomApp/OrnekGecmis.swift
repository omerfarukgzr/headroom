import Foundation
import HeadroomCore

/// Örnek kipin geçmişi: son beş saatte ~110 iş, ölçüm günlüğü ve son beş dakikanın grafikleri. Sabit tohumla üretilir.
extension Durum {
    private struct OrnekKomut {
        var ad: String
        var proje: String
        var komut: String
        var sinif: String
        var sure: Double
        var tepe: Int
        var agirlik: Int
    }

    private static let ornekKomutlar: [OrnekKomut] = [
        OrnekKomut(ad: "vue-tsc", proje: "panel", komut: "pnpm exec vue-tsc --noEmit", sinif: "agir", sure: 261, tepe: 7475, agirlik: 2),
        OrnekKomut(ad: "pnpm build", proje: "site", komut: "pnpm build", sinif: "agir", sure: 48, tepe: 2867, agirlik: 6),
        OrnekKomut(ad: "go test", proje: "panel", komut: "go test ./domain/...", sinif: "agir", sure: 120, tepe: 2253, agirlik: 18),
        OrnekKomut(ad: "Playwright", proje: "mobil", komut: "npx playwright test e2e/", sinif: "tarayici", sure: 180, tepe: 1740, agirlik: 24),
        OrnekKomut(ad: "Playwright", proje: "site", komut: "npx playwright test tests/arama.spec.ts", sinif: "tarayici", sure: 36, tepe: 1310, agirlik: 17),
        OrnekKomut(ad: "swift build", proje: "arac", komut: "swift build -j 3", sinif: "agir", sure: 21, tepe: 614, agirlik: 23),
        OrnekKomut(ad: "go vet", proje: "panel", komut: "go vet ./...", sinif: "agir", sure: 21, tepe: 614, agirlik: 9),
        OrnekKomut(ad: "vitest", proje: "site", komut: "pnpm exec vitest run", sinif: "agir", sure: 42, tepe: 1840, agirlik: 10),
    ]

    private static let ornekOturumlar = ["Mac donma sorunu", "Ödeme akışı uçtan uca testleri", "Panel tip hatalarını temizle",
                                         "Site arama sonuçları sayfası neden boş geliyor, filtre ve sıralama birlikte bozuluyor",
                                         "Komut satırı aracı"]

    func ornekGecmis(an: Double) -> [GecmisKaydi] {
        var tohum: UInt64 = 42
        func rastgele(_ n: Int) -> Int {
            tohum = tohum &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((tohum >> 33) % UInt64(max(1, n)))
        }
        let toplamAgirlik = Durum.ornekKomutlar.reduce(0) { $0 + $1.agirlik }
        var sonuc: [GecmisKaydi] = []
        var t = an - 5 * 3600
        var sayi = 0
        while t < an - 200 {
            var r = rastgele(toplamAgirlik)
            let k = Durum.ornekKomutlar.first { r -= $0.agirlik; return r < 0 } ?? Durum.ornekKomutlar[0]
            let sure = k.sure * (0.7 + Double(rastgele(60)) / 100)
            let bekleme = rastgele(4) == 0 ? Double(rastgele(240)) : Double(rastgele(6))
            var g = GecmisIs(id: "g\(sayi)", sinif: k.sinif, oturum: "\(k.proje)-3b", komut: k.komut, baslama: t, bekleme: bekleme,
                             sure: sure, tahminMB: k.tepe, tepeMB: Int(Double(k.tepe) * (0.8 + Double(rastgele(20)) / 100)), cikis: 0)
            if k.ad == "go vet", rastgele(3) == 0 { g.cikis = 1; g.bitis = .hata }
            sonuc.append(GecmisKaydi(kayit: g, ad: k.ad, proje: k.proje,
                                     oturum: Durum.ornekOturumlar[(k.proje.count + sayi % 2) % Durum.ornekOturumlar.count]))
            sayi += 1
            t += Double(60 + rastgele(240))
        }
        // Az önce biten iki iş ve bellekten duran iki vue-tsc.
        func son(_ id: String, _ k: Int, _ bas: Double, _ sure: Double, _ tepe: Int, _ cikis: Int32, _ bitis: BitisTuru?) {
            let o = Durum.ornekKomutlar[k]
            var g = GecmisIs(id: id, sinif: o.sinif, oturum: "\(o.proje)-3b", komut: o.komut, baslama: an - bas, bekleme: 3,
                             sure: sure, tahminMB: o.tepe, tepeMB: tepe, cikis: cikis, bitis: bitis)
            if bitis == .bellek {
                g.sinyal = 9
                g.bellekNeden = "iş koşarken makinede bellek sıkışması vardı, en yüksek ayak izi 7,3 GB başlarkenki bütçeyi (6,0 GB) aştı"
            }
            sonuc.append(GecmisKaydi(kayit: g, ad: o.ad, proje: o.proje, oturum: Durum.ornekOturumlar[2]))
        }
        son("s1", 1, 300, 48, 2867, 0, .basarili)
        son("s2", 6, 420, 21, 614, 1, .hata)
        son("s3", 0, 2 * 3600, 170, 7475, 137, .bellek)
        son("s4", 0, 2 * 3600 - 400, 190, 7270, 137, .bellek)
        // Faz 3: bellek sıkıştığında bir kez duraklatılmış iş ve "bu Mac'te koşmayan komut" kuralına takılan vue-tsc.
        var d = GecmisIs(id: "s5", sinif: "agir", oturum: "panel-3b", komut: "go test ./domain/...", baslama: an - 3600 - 200,
                         bekleme: 2, sure: 164, tahminMB: 2253, tepeMB: 2140, cikis: 0, bitis: .basarili)
        d.duraklatmaSayisi = 1
        d.duraklatmaSn = 48
        sonuc.append(GecmisKaydi(kayit: d, ad: "go test", proje: "panel", oturum: Durum.ornekOturumlar[0]))
        var r = GecmisIs(id: "s6", sinif: "agir", oturum: "panel-3b", komut: "pnpm exec vue-tsc --noEmit", baslama: an - 900,
                         bekleme: 0, sure: 0)
        r.reddedildi = true
        r.retKurali = "vue-tsc"
        r.retMesaji = Durum.ornekRetMesaji
        sonuc.append(GecmisKaydi(kayit: r, ad: "vue-tsc", proje: "panel", oturum: Durum.ornekOturumlar[2]))
        return sonuc.sorted { $0.kayit.baslama > $1.kayit.baslama }
    }

    /// Dakikada bir ölçüm: iki saat önce 40 dakikalık sıkışma, 20 dakika önce kısa bir zorlanma.
    func ornekOlcumler(an: Double, sikisma: Bool) -> [OlcumKaydi] {
        var sonuc: [OlcumKaydi] = []
        for dk in stride(from: 300, through: 1, by: -1) {
            let z = an - Double(dk) * 60
            let dalga = 1 + sin(Double(dk) / 7)
            var swapin = 120 * dalga
            var sikis = false
            if dk <= 130 && dk >= 90 {
                swapin = (dk <= 125 && dk >= 95) ? 3400 : 1500
                sikis = dk <= 125 && dk >= 95
            }
            if dk <= 22 && dk >= 18 { swapin = 1700 + Double(22 - dk) * 120 }
            if sikisma && dk <= 3 { swapin = 6200; sikis = true }
            sonuc.append(OlcumKaydi(zaman: z, swapin: swapin, decomp: swapin * 20, sikisma: sikis))
        }
        return sonuc
    }

    /// Son beş dakikanın canlı grafikleri, 5 sn'de bir.
    func ornekGrafikler(an: Double, sikisma: Bool) {
        islemciGecmisi = []
        sicaklikGecmisi = []
        baskiGecmisi = []
        for i in 0..<60 {
            let t = an - Double(59 - i) * 5
            let x = Double(i)
            islemciGecmisi.append(GrafikOrnegi(zaman: t, deger: min(100, max(4, 40 + 18 * sin(x / 6) + (i > 30 && i < 36 ? 25 : 0)))))
            sicaklikGecmisi.append(GrafikOrnegi(zaman: t, deger: 68 + 4 * sin(x / 9) + (sikisma ? 15 : 0)))
            let sikis = sikisma && i > 44
            let o = OlcumKaydi(zaman: t, swapin: sikis ? 6200 : 150 + 60 * sin(x / 3), decomp: sikis ? 210_000 : 4000, sikisma: sikis)
            baskiGecmisi.append(GrafikOrnegi(zaman: t, deger: o.oran(ayarlar), seviye: o.baski(ayarlar)))
        }
    }
}
