import Darwin
import Foundation
import HeadroomCore

// MARK: baslat

/// `headroom baslat <bilet|fiş>`: soğumadaki işin soğumasını kaldırır ve çok büyük işi onaylar. Onaylanan çok büyük iş
/// kuyrukta başka iş koşmuyorken ve sıkışma yokken tek başına başlar; bellek ve yer kurallarına yine uyulur.
func baslat(_ ad: String) -> Int32 {
    let kuyruk = Kuyruk()
    guard let b = biletBul(kuyruk, ad), b.durum != .kosuyor else {
        hata("headroom: \(ad) diye bekleyen bilet yok.")
        return 1
    }
    kuyruk.sogumayiKaldir(b.id)
    kuyruk.onayla(b.id)
    let onayli = b.bekleTuru == BeklemeTuru.onay.rawValue
    print(onayli ? "headroom: \(b.fis) onaylandı; kuyrukta başka iş koşmuyorken tek başına başlar."
                 : "headroom: \(b.fis) soğumadan çıkarıldı; bellek ve yer kurallarına göre başlar.")
    return 0
}

/// Bilet kimliği ya da fiş (A41) ile.
func biletBul(_ kuyruk: Kuyruk, _ ad: String) -> Bilet? {
    kuyruk.hepsi().first { $0.id == ad || ($0.sahiplenildi && $0.fis == ad.uppercased()) }
}

// MARK: duraklat / devam

/// `headroom duraklat <fiş>` / `headroom devam <fiş>`: koşan işin bütün süreç ağacını durdurur ya da sürdürür. İsteği işin
/// gözcüsü uygular; en çok 6 sn beklenir.
func duraklatKomutu(_ ad: String, duraklat: Bool) -> Int32 {
    let kuyruk = Kuyruk()
    guard let b = biletBul(kuyruk, ad), b.durum == .kosuyor else {
        hata("headroom: \(ad) diye koşan iş yok.")
        return 1
    }
    if b.duraklatildi == duraklat {
        print("headroom: \(b.fis) zaten \(duraklat ? "duraklatılmış" : "koşuyor").")
        return 0
    }
    guard kuyruk.duraklatmaIste(b.id, duraklat: duraklat) else {
        hata("headroom: \(b.fis) bu sürümün gözcüsüyle izlenmiyor (headroom güncellenmeden önce başlamış olabilir); duraklatılamaz.")
        return 1
    }
    let bas = simdi()
    while simdi() - bas < 6 {
        usleep(200_000)
        guard let g = kuyruk.bul(b.id), g.durum == .kosuyor else {
            print("headroom: \(b.fis) bu arada bitti.")
            return 0
        }
        if g.duraklatIstek == nil {
            guard g.duraklatildi == duraklat else { break }
            let n = g.duraklatma?.surecler.count ?? 0
            print(duraklat ? "headroom: \(b.fis) duraklatıldı (\(n) süreç). Ayırdığı bellek ayrılmış sayılmaya devam eder."
                           : "headroom: \(b.fis) devam ediyor.")
            if duraklat, b.arkaPlan == false {
                print("Bu iş ön planda koşuyor; oturumun komut süresi dolarsa Claude komutu sonlandırabilir.")
            }
            return 0
        }
    }
    kuyruk.kilitli {
        if var g = kuyruk.bul(b.id), g.duraklatIstek != nil {
            g.duraklatIstek = nil
            kuyruk.yaz(g)
        }
    }
    hata("headroom: \(b.fis) için istek uygulanamadı (gözcü yanıt vermedi).")
    return 1
}
