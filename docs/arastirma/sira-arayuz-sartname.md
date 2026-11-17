# Sıra arayüz şartnamesi (17 Kas 2026)

Bu belge arayüzü kodlayacak ajan için tek kaynaktır. Kod `~/Developer/kisisel/sira/Sources/SiraApp`, belirteçler `Tema.swift`. Tasarım klasörü `~/Developer/kisisel/sira-tasarim/masaustu`. Kullanıcı seçenek görmek istemiyor, aşağıdaki kararlar kesindir. Altyapı yeniden yazıldığı için bazı veri alanlarının adı henüz belli değil. Bu alanlar `«alan»` diye yazıldı ve altyapıdaki gerçek adla eşlenecek.

## 0. Yön

Kullanıcının seçtiği yön korunuyor: yerel macOS görünümü, nötr koyu gri, tek mavi vurgu, rengi yalnız durum için kullanmak, halka gösterge, ince çubuk, sıkı satırlar ve sağa yaslı sayılar. Değişen şey yapı. Şu anki ekranlar "kart ızgarası" ile kurulu. Her şey aynı yuvarlak kutunun içinde duruyor ve bu görünüm pano/AI şablonu gibi okunuyor. Yeni yapıda iki düzen var:

1. **Liste ekranları (Kuyruk, Geçmiş):** Activity Monitor ve Finder gibi, pencere kenarından kenarına uzanan bir tablo kullanılır. Üstte sabit sütun başlıkları durur, satırlar sıkıdır, kutu ve kart yoktur. Tablonun üstünde tek satırlık bir özet şeridi bulunur.
2. **Durum ekranları (Mac durumu, Sıraya girenler):** Sistem Ayarları gibi gruplu bölümler kullanılır. Bölüm başlığı kutunun dışında durur, kutunun içinde satırlar ve ince ayraçlar vardır. Bölümler alt alta dizilir ve sayfa kayar. Yan yana kart ızgarası kullanılmaz. Tek istisna Mac durumundaki üç ölçü sütunudur, o da tek kutunun içinde dikey ayraçla bölünür.

Uygulamanın yeni merkezi **bellek bütçesi**. Kapının açık mı kapalı mı olduğu ve nedeni her ekranda aynı tek satırda görünür ("Kapı satırı", §3.1).

---

## 1. Tasarım ilkeleri (denetlenebilir)

1. **Tek vurgu rengi.** Mavi yalnız üç yerde kullanılır: seçili/etkin denetim, kuyruk işlerine ait veri (çubuk, halka, rezerv) ve kenar çubuğu simgeleri. Bunun dışında mavi bir piksel bulunmaz.
2. **Renk yalnız durum bildirir ve tek başına bildirmez.** Yeşil, turuncu ve kırmızı yalnız "sakin / zorlanıyor / thrashing", "bitti / başarısız" ve sınır aşımı için kullanılır. Her renkli işaretin yanında aynı anlamı veren bir metin ya da simge şekli bulunur (HIG: Color, "don't rely solely on color").
3. **Her sayının birimi ve bağlamı vardır.** Çıplak sayı yasaktır. Yüzde "%86" yazılır. Miktar birimiyle yazılır ve gerekirse toplamıyla verilir: "4,7 GB boş / 16 GB". Sınırla karşılaştırılan değer sınırla birlikte yazılır: "%94, sınır %90". Denetim: ekrandaki her sayıyı tek tek gez, yanında birim ya da "/ toplam" olmalı.
4. **Bütün rakamlar tabular yazılır.** Bütün metinler `.monospacedDigit()` kullanır (`Tema.yazi` bunu zaten yapıyor). Sayı sütunları sağa yaslanır. Aynı sütundaki ondalık virgüller alt alta gelir, bunun için bir ondalık basamak sabit tutulur.
5. **Açıklama cümlesi yoktur.** Bir öğenin yanında "bu ne işe yarar" diyen alt başlık ya da paragraf bulunmaz. Anlam etiket, birim ve bağlamla verilir. Gerekirse uzun açıklama `.help()` ipucuna konur. İstisna yalnız boş durumlardır, onlar da en çok tek kısa cümledir.
6. **Kart içinde kart yoktur, yan yana eşit kart dizisi yoktur.** Bir ekranda en çok bir seviye kutu bulunur. Tablolar kutu içine konmaz.
7. **4 pt ızgarası kullanılır.** Bütün boşluk, dolgu ve yükseklikler 4'ün katıdır (2 pt yalnız çubuk/halka içinde serbest). Şu anki 14, 9, 7, 23, 34 gibi değerler kaldırılır.
8. **Tek satır, tek bilgi.** Tablo satırı tek satırdır ve 28 pt yüksektir. Taşan metin kesilir (komut sonda, oturum ortada) ve tamamı ipucunda görünür. Satır yüksekliği içerikle değişmez.
9. **Hiyerarşiyi ağırlık ve opaklık kurar, renk kurmaz.** Üç metin katmanı vardır (birincil, ikincil, üçüncül). Başlıklar semibold olur, gövde regular kalır. Renkli metin yalnız durum için kullanılır.
10. **Yerel parça varsa o kullanılır.** Anahtar için `Toggle(.switch)`, sürgü için `Slider`, bölmeli denetim için `Picker(.segmented)`, ipucu için `.help`, sağ tık için `.contextMenu`, onay için `NSAlert`, Geçmiş tablosu için SwiftUI `Table`. Elle çizilen tek parçalar halka, bütçe çubuğu, zaman grafiği ve Kuyruk satırıdır.
11. **Hareket yalnız koşan işi gösterir.** Dönen işaret 1 sn'de bir tur döner. Başka geçiş animasyonu yoktur (değer değişince çubuk 0,2 sn ile kayabilir). Reduce Motion açıksa dönen işaret durur.
12. **Ekranı oturum kapatmayı öneren bir şey göstermez.** "Açık unutulanlar", "kapatmayı düşün" ya da "en çok yoran oturum" uyarısı yoktur. Kuyruk dışı işler yalnız olgu olarak listelenir.

---

## 2. Belirteçler

### 2.1 Renkler

Mümkün olan her yerde AppKit'in anlamsal rengi kullanılır (`Color(nsColor:)`). Bu renkler macOS sürümüne göre kendini ayarlar, uygulamayı "yerel" gösteren de budur. Hex değerleri tuval (yerel.css) ve karşılaştırma içindir.

| Belirteç | Şu an (Tema.swift / yerel.css) | Yeni | Karar ve neden |
|---|---|---|---|
| `zemin` (içerik) | `#1E1E1F` | `#1E1E1F` | Kalıyor. Activity Monitor'ün koyu içerik zemini de buna yakın (tahmin, ölçülmedi). |
| `yan` (kenar çubuğu) | `#29292B` | `#29292B` | Kalıyor. Kenar çubuğunun içerikten açık olması Finder ve Sistem Ayarları ile uyumlu. İstenirse `NSVisualEffectView(.sidebar)` ile vibrancy verilir, yoksa düz renk kalır. |
| `panel` (menü paneli) | `#232325` | `#29292B` + `NSVisualEffectView(.popover)` | Değişiyor. Menü paneli sistem menüsü gibi materyal kullanmalı. Düz renk yalnız yedek olarak kalır. |
| `kutu` (gruplu bölüm zemini) | beyaz %5 | beyaz %4 | Hafifçe soluyor. Kutu artık daha az yerde kullanılıyor, olduğu yerde de bağırmamalı. |
| `kutuCizgi` | beyaz %6 | beyaz %6 | Kalıyor. |
| `cizgi` (ayraç) | beyaz %9 | beyaz %8 | Az değişiyor. `separatorColor` koyu modda bu civarda (tahmin). |
| `satirZebra` | yok | beyaz %2,5 | **Yeni.** Kuyruk ve Geçmiş tablosunda tek satırların zemini, Activity Monitor'deki dönüşümlü satırlar gibi. SwiftUI `Table` bunu kendisi yapar, Kuyruk'un elle çizilen satırları aynı değeri kullanır. |
| `secim` (seçili satır) | yok | `Color(nsColor: .selectedContentBackgroundColor)` | **Yeni.** Tabloda seçili satır. |
| `y1` birincil metin | beyaz %90 | `.labelColor` (≈ beyaz %85) | Değişiyor. Sistemle aynı olsun. |
| `y2` ikincil metin | beyaz %55 | `.secondaryLabelColor` (≈ %55) | Değer aynı kalıyor, kaynak sistem oluyor. |
| `y3` üçüncül metin | beyaz %30 | `.tertiaryLabelColor` (≈ %25) | Değişiyor. |
| `ray` (çubuk/halka izi) | beyaz %10 | `.quaternaryLabelColor` (≈ %10) | Değer aynı kalıyor. |
| `mavi` tek vurgu | `#0A84FF` | `Color(nsColor: .systemBlue)` (koyu ≈ `#0091FF`) | Değişiyor. `#0A84FF` eski macOS koyu mavisi. HIG'in güncel tablosunda koyu mavi 0,145,255. Sabit hex yerine sistem rengi kullanılır. |
| `yesil` sakin/bitti | `#30D158` | `.systemGreen` (koyu `#30D158`) | Kalıyor. |
| `turuncu` zorlanıyor/sınır | `#FF9F0A` | `.systemOrange` (koyu ≈ `#FF9230`) | Kaynak sistem oluyor. |
| `kirmizi` thrashing/hata | `#FF453A` | `.systemRed` (koyu ≈ `#FF4245`) | Kaynak sistem oluyor. |
| `pembe` sıkıştırılmış | `#FF375F` | **kaldırılıyor** | Sıkıştırılmış bellek bir durum değil, bir dilim. Pembe ikinci bir vurgu gibi duruyor ve "renk yalnız durum için" kuralını bozuyor. Bellek dilimleri gri tonlarla ayrılır (§2.1.1). |
| `sari` | yerel.css'te var | **kaldırılıyor** | Kullanılmıyor. |

#### 2.1.1 Bellek dilim tonları (bütçe çubuğu ve bellek halkası)

Tek renk ailesi kullanılır: mavi kuyruğa ait olanı, griler geri kalanı gösterir.

| Dilim | Renk |
|---|---|
| Kuyruk işleri (koşanların canlı kullanımı) | `mavi` |
| Kuyruk rezervi (tahmin − canlı, henüz kullanılmayan pay) | `mavi` %35 opaklık |
| Diğer uygulamalar | beyaz %45 |
| Sistem (kilitli) + sıkıştırılmış | beyaz %25 |
| Ayrılabilir (yeni işe verilebilecek yer) | iz rengi (`ray`) + 1 pt `mavi` %60 kenar |
| Güvenlik payı (hiçbir işe verilmeyen yer) | iz rengi üstünde 45° çizgili desen, beyaz %12 |

Durum rengi (turuncu/kırmızı) bu çubukta kullanılmaz. Durum, bütçe çubuğunun yanındaki baskı göstergesinde görünür.

### 2.2 Tipografi

Yazı tipi sistem yazı tipidir (SF Pro). Komutlar mono (SF Mono) yazılır. Sayılar ayrı bir "rounded" tasarım kullanmaz. README'deki "ui-rounded" kararı kodda zaten uygulanmıyor, böyle kalır. HIG macOS ölçeği: Body 13/16, Callout 12/15, Subheadline 11/14, Footnote ve Caption 10/13, Title 3 15/20. En küçük boyut 10 pt'dir.

| Rol | Boyut / ağırlık | SwiftUI | Şu an | Not |
|---|---|---|---|---|
| Pencere başlığı (araç çubuğu) | 15 semibold | `.title3.weight(.semibold)` | 15 semibold | Kalıyor. |
| Bölüm başlığı | 13 semibold | `.body.weight(.semibold)` | 13 semibold | Kalıyor. |
| Gövde, KV etiketi ve değeri | 13 regular / değer medium | `.body` | KV 12 | **Değişiyor: 13.** Durum ekranlarında satırlar Sistem Ayarları gibi 13 pt olur. |
| Tablo hücresi | 12 regular | `.callout` | 13 | **Değişiyor: 12.** Yeni Bellek sütunu ancak böyle sığar. Activity Monitor'ün sıkı tablolarına da yakın (tahmin). |
| Tablo komutu | 12 mono | `.system(size: 12, design: .monospaced)` | 12 mono | Kalıyor. |
| Tablo başlığı | 11 regular, `y2` | `.subheadline` | 11 | Kalıyor. |
| Tablo bölüm şeridi ("Koşuyor") | 11 semibold, `y2` | `.subheadline.weight(.semibold)` | 11 semibold | Kalıyor. |
| İkincil not, birim | 11 regular, `y2` | `.subheadline` | 11–12 karışık | 11'e sabitleniyor. |
| Grafik ekseni | 10 regular, `y3` | `.caption` | 10 | Kalıyor. |
| Halka ortası sayı | 18 semibold (panelde 16) | `.system(size: 18, weight: .semibold)` | 19/18 | 18'e sabitleniyor (pencere), 16 (panel). |
| Halka ortası birim | 11 medium | | 11 medium | Kalıyor. |
| Özet şeridi değeri | 13 medium | `.body.weight(.medium)` | 24 semibold (kartlar) | **Değişiyor.** 24 pt'lik dev sayı kartları kalkıyor (§3.3, §3.5). |

Bütün yazılara `.monospacedDigit()` uygulanır. `Tema.yazi(_:_:)` korunur, yalnız yukarıdaki boyutlarla çağrılır. Satır içinde boyut karıştırılmaz. Tek istisna halka ortasındaki "sayı + küçük birim" düzenidir.

### 2.3 Boşluk ızgarası

`Tema` içine şu sabitler eklenir: `b1 = 4`, `b2 = 8`, `b3 = 12`, `b4 = 16`, `b5 = 20`, `b6 = 24`.

| Yer | Değer |
|---|---|
| Pencere içerik dolgusu (durum ekranları) | yatay 24, üst 20, alt 24 |
| Liste ekranları | dolgu yok, tablo kenardan kenara; özet şeridi yatay 16 |
| Bölümler arası | 24 |
| Bölüm başlığı ile kutusu arası | 8 |
| Kutu iç yatay dolgu | 12 |
| Satır içi öğe aralığı | 8 (simge-metin), 12 (sütunlar arası) |
| Menü paneli dış dolgu | 12; bölümler arası 12 |

### 2.4 Köşe yarıçapları

| Öğe | Şu an | Yeni |
|---|---|---|
| Gruplu bölüm kutusu | 12 (Kart) / 10 (y-grup) | 10 |
| Menü panelindeki bölüm kutusu | 10 | **kutu yok** (§3.1) |
| Düğme, metin alanı, bölmeli denetim dışı | 6–7 | 6 |
| Bölmeli denetim seçili parçası | 5 | yerel `Picker` kendi çizer |
| Komut etiketi, rozet | 5 / 4 | 4 |
| Kenar çubuğu seçili satır | 6 | 6 |
| Çubuk | kapsül | kapsül (yükseklik/2) |

### 2.5 Satır ve şerit yükseklikleri

| Öğe | Şu an | Yeni |
|---|---|---|
| Araç çubuğu (başlık şeridi) | 52 | 52 |
| Kenar çubuğu satırı | 30 | 28 |
| Tablo başlık satırı | 30 | 24 |
| Tablo satırı | 34 | 28 |
| Tablo bölüm şeridi | 24 | 24 |
| Gruplu kutu satırı (KV) | 23 | 28 |
| Gruplu kutu satırı (denetimli: sürgü, sayaç) | 37–42 | 36 |
| Özet şeridi | yok (kartlar 90+) | 44 |
| Kapı satırı | yok | 32 |
| Menü paneli liste satırı | 26 | 24 |

---

## 3. Ekranlar

### 3.0 Pencere ve panel boyutu

- **Pencere: varsayılan 1160×740, en küçük 1040×640.** Şu an 980×640 (en küçük). Neden: Kuyruk tablosuna Bellek sütunu (120) ve tam bekleme nedeni (196) giriyor. 980'de komut sütununa 120 pt kalıyor, bu da `go test ./domain/...` bile sığmıyor demek. 1160'ta komut sütunu 260 pt, 1040'ta 180 pt olur. Pencere boyu ölçü bölümleri arttığı için 740. İçerik kaydığından en küçük boy 640 kalabilir.
- **Kenar çubuğu: 200** (değişmiyor), yeniden boyutlanmaz.
- **Menü paneli: genişlik 320, boy içeriğe göre 420–560.** Şu an 300×470 sabit. Neden: koşan iş satırına bellek ("5,8 GB") ekleniyor ve bütçe satırı geliyor. 300'de komut sütunu 150'ye iniyor. Boy sabit tutulursa boş kuyrukta altta boşluk kalıyor. İçerik 560'ı geçerse liste 3+3 satırla kesilir (§3.1).
- HIG menü çubuğu ekstrası için açılır menü öneriyor ("Display a menu — not a popover"). Sıra'nın paneli halka ve canlı liste gösterdiği için menüye sığmaz, popover/panel kalır. Bu bilinçli bir sapmadır.

### Ortak parça: Kapı satırı

Her ekranın en üstünde (menü panelinde de) aynı satır durur. Kuyruğun şu an yeni iş başlatıp başlatmadığını ve nedenini söyler.

```
● Yeni işler başlıyor                                   Ayrılabilir 4,7 GB · Sakin
● Yeni işler bekliyor  Bellek zorlanıyor, 30 sn sakinlik bekleniyor (18 sn kaldı)
● Kuyruk kapalı  Komutlar sıraya girmeden koşuyor                            [ ◯ ]
```

- Yükseklik 32. Nokta 8 pt (yeşil = başlıyor, turuncu = bekliyor, gri `y3` = kapalı). Başlık 13 semibold. Neden 13 regular `y2`, sonda kesilir.
- Pencerede araç çubuğunun hemen altında, bütün ekranlarda aynı yerde, tam genişlikte durur. Zemini `zemin`, altında 1 pt ayraç bulunur. Kutu içine alınmaz.
- Sağ taraf yalnız "başlıyor" durumunda dolar: bütçe ve baskı özeti `y2` ile yazılır.
- Metin kalıpları §5.3'te.

### 3.1 Menü paneli (320 × 420–560)

Kutu içinde kutu kaldırılıyor. Şu an her bölüm `y-kb` ile kutuya alınmış durumda. Yeni panelde bölümler arası yalnız 1 pt ayraç ve 12 pt boşluk bulunur, sistem menüsü gibi.

```
┌──────────────────────────────────────────────┐ 320
│ ● Yeni işler başlıyor                        │ kapı satırı (32)
│──────────────────────────────────────────────│
│   ◔ 62%        ◑ 73%        ◔ 71°            │ halkalar 56 pt
│   İşlemci      Bellek       Sıcaklık         │ 11 y2
│──────────────────────────────────────────────│
│ Bellek bütçesi          4,7 GB ayrılabilir   │ 13 / 13 medium
│ ▕██████▒▒▒░░░░░░░░░▓▓▓░░░░░░░░░░░░▨▨▏        │ bütçe çubuğu 8 pt
│ Baskı  ● Sakin                swap 9,4 GB    │ 12, sağ y2
│──────────────────────────────────────────────│
│ Fan                            3 480 devir/dk│
│ [Otomatik│ Sessiz │▐Dengeli▌│ Tam güç ]       │ Picker .segmented, mini
│──────────────────────────────────────────────│
│ KOŞUYOR                              3 / 3   │ 11 semibold y2
│ ◐ go test ./domain/...      5,8 GB   1 dk 12 │ 24 pt satır
│ ◐ pnpm vitest run           2,1 GB     38 sn │
│ ◐ npx playwright test e2e/  1,4 GB   2 dk 05 │
│ SIRADA                                3 iş   │
│ 1 pnpm vue-tsc --noEmit     7,3 GB istiyor   │ bellek bekleyen: sağda neden
│ 2 node pages/kabuk.mjs      Tarayıcı yeri    │
│ 3 swift build -c release         Önünde 1 iş │
│   ve 2 iş daha                               │ yalnız >3 ise
│──────────────────────────────────────────────│
│ Kuyruk  [◯━]                   [Sıra'yı aç]  │ 36
└──────────────────────────────────────────────┘
```

- **Halkalar:** 56 pt, kalınlık 6 (şu an 72). Üç halka eşit aralıkla dizilir. İşlemci halkası sınırı aşınca turuncu olur. Bellek halkası tek dolgu kullanır (kullanılan / toplam). Rengi baskıya göre mavi, turuncu ya da kırmızı olur. Pembe dilim kalkıyor, dökümü bütçe çubuğunda. Sıcaklık 80 °C ve üstünde turuncu, 90 °C ve üstünde kırmızı olur, altında mavi kalır.
- **Bellek bütçesi:** başlık solda, "4,7 GB ayrılabilir" sağda. Altında tam genişlikte 8 pt bütçe çubuğu (§4.7). Altında baskı satırı bulunur (§4.8, küçük boy).
- **Fan:** fan yoksa bölüm gizlenir. Yardımcı kurulu değilse Picker devre dışı (%55) görünür ve altında tek satır `y2` yazar: "Fan için pencerede izin ver". Sıcaklık 90 °C'yi geçip kip otomatiğe dönünce turuncu tek satır görünür: "90 °C geçti, fan Otomatik'e alındı".
- **Kuyruk listesi** (sütunlar, panel iç genişliği 296):

  | Sütun | Genişlik | İçerik |
  |---|---|---|
  | işaret | 16 | dönen (11 pt) ya da yer numarası (15 pt) |
  | komut | esnek (≈ 150) | 11,5 mono, sonda kesilir |
  | bellek | 56, sağa yaslı | koşan: canlı "5,8 GB" `y1` / bekleyen: istek "7,3 GB" `y2` |
  | süre / neden | 64, sağa yaslı | koşan: süre `y2` / bekleyen: kısa neden `y2` |

  Bekleyen satırın sağında kısa neden durur ("Tarayıcı yeri", "Önünde 1 iş", "Bellek"). Bellek nedeniyle bekleyende bellek sütunu "7,3 GB istiyor" olur, iki sütunu birleştirerek kullanır. Tam neden `.help` ile görünür.
- En çok 3 koşan ve 3 bekleyen gösterilir. Fazlası için "ve N iş daha" satırı çıkar (11, `y2`). Kuyruk dışı ağır iş varsa listenin sonuna tek satır eklenir: "◌ Kuyruk dışı 2 ağır iş · 3,1 GB" (11, `y2`). Tıklanınca pencerede Kuyruk açılır.
- **Boş durum:** liste yerine tek satır gelir: "Kuyrukta iş yok". Kuyruk kapalıysa kapı satırı zaten söylediği için liste bölümü gizlenir.
- **Alt şerit:** "Kuyruk" etiketi, mini anahtar ve sağda "Sıra'yı aç" düğmesi (yerel `.bordered`, `.small`).

### 3.2 Mac durumu (pencere)

Gruplu bölümler alt alta dizilir. İçerik genişliği 1160 − 200 − 48 = 912.

```
┌ araç çubuğu ─────────────────────────────────────────────────────────────┐
│ Mac durumu                                            2 sn'de bir        │
├──────────────────────────────────────────────────────────────────────────┤
│ ● Yeni işler başlıyor                       Ayrılabilir 4,7 GB · Sakin   │ kapı satırı
├──────────────────────────────────────────────────────────────────────────┤
│ ┌───────────────────────┬───────────────────────┬──────────────────────┐ │
│ │ İşlemci     8 çekirdek│ Bellek          16 GB │ Fan ve sıcaklık      │ │ başlıklar kutu içinde, 13 semibold
│ │ ◔62%  Hızlı      %80  │ ◑73%  Kullanılan 11,7 │ ◔3480 Sıcaklık 71 °C │ │ halka 64 + 3 KV
│ │       Tasarruflu %44  │       Boş        4,3 GB│ dev/dk En az   1 200 │ │
│ │       Sınır      %90  │       Swap       9,4 GB│       En çok   7 200 │ │
│ │ ▁▂▃▅▇█▆▅▃▂▃▄▅ - - -   │ ▁▁▂▂▃▃▃▄▄▄▅▅ (dolu.)  │ [Oto│Ses│▐Den▌│Tam]  │ │ 5 dk grafik 48 pt / Picker
│ │ 5 dk önce       şimdi │ 5 dk önce       şimdi │ 90 °C'de Otomatik'e  │ │
│ └───────────────────────┴───────────────────────┴──────────────────────┘ │
│                                                                          │
│ Bellek bütçesi                                    4,7 GB ayrılabilir     │ bölüm başlığı
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ ▕█████▒▒▒▒▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░▨▨▨▨▏                       │ │ bütçe çubuğu 12 pt, tam genişlik
│ │ ■ Kuyruk işleri 5,8 GB  ▒ Rezerv 1,2 GB  ▓ Diğer 6,9 GB  □ Ayrılabilir 4,7 GB  ▨ Pay 1,5 GB │ açıklama satırı 11
│ ├──────────────────────────────────────────────────────────────────────┤ │
│ │ Koşan işlerin rezervi                         7,0 GB (3 iş)          │ │ KV 28
│ │ Yeni işe verilebilecek                        4,7 GB / 16 GB         │ │
│ │ Bekleyen en büyük istek                       7,3 GB · pnpm vue-tsc  │ │ yalnız bekleyen varsa
│ └──────────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│ Bellek baskısı                                            ● Sakin        │
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ ▁▁▁▁▂▂▂▃▅▇▇▅▃▂▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁            │ │ baskı grafiği 56 pt, sütun rengi = durum
│ │ 5 dk önce                                                     şimdi  │ │
│ ├──────────────────────────────────────────────────────────────────────┤ │
│ │ Swap'ten okuma                                          0 MB/sn      │ │
│ │ Sıkıştırma açma                                        12 MB/sn      │ │
│ │ Swap kullanımı                                 9,4 GB / 10 GB        │ │ + 4 pt ince çubuk
│ └──────────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│ Kuyruk dışı ağır işler                                    2 iş · 3,1 GB  │ yalnız varsa
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ Komut                     Oturum     İşlemci    Bellek      Süre     │ │ başlık 24
│ │ ◌ cargo build --release   arac-b7      %210     2,4 GB    4 dk 10 sn │ │
│ │ ◌ node scripts/e2e.mjs    site-4e       %35     0,7 GB      52 sn    │ │
│ └──────────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│ En çok yoranlar                                          son 5 saniye    │
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ Uygulama                               İşlemci          Bellek       │ │
│ │ ▢ panel-3b oturumu  go test koşuyor   ▬▬▬  %103     ▬    0,9 GB      │ │
│ │ ▢ Google Chrome  38 sekme             ▬    %24      ▬▬▬▬ 7,0 GB      │ │
│ │ … en çok 8 satır                                                     │ │
│ └──────────────────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────────────────┘
```

- **Üç ölçü sütunu:** tek kutu içinde üç eşit sütun bulunur ve 1 pt dikey ayraçla ayrılır. Şu an üç ayrı kart var, bu kalkıyor. Her sütunun başlığı kutunun içinde, sol üstte yazar, notu sağda `y2` ile durur. Halka 64 pt, kalınlık 6. Yanında üç KV satırı vardır.
  - İşlemci: Hızlı, Tasarruflu, Sınır. Altında 5 dk çubuk grafiği (48 pt) ve sınırda kesik çizgi bulunur. Sınırı aşan çubuk turuncu olur.
  - Bellek: Kullanılan, Boş, Swap. Altında 5 dk "kullanılan" alan grafiği (48 pt, `mavi` %60 dolgu) bulunur. Ayrıntılı döküm Bellek bütçesi bölümündedir.
  - Fan ve sıcaklık: halkada devir yazar, altına "devir/dk". KV satırları Sıcaklık, En az ve En çok. Altında Picker ve tek satır `y3` not: "90 °C'de Otomatik'e döner". Yardımcı yoksa notun yerine "Fanı ayarlamak için yönetici izni gerekir" ve sağda "İzin ver" düğmesi gelir. Fan yoksa sütunda yalnız Sıcaklık satırı ve "Fan okunamıyor" (`y2`) görünür.
- **Bellek bütçesi:** bütçe çubuğu (§4.7, 12 pt), altında renk anahtarı satırı bulunur (11 pt, kare 8 pt, her öğe "ad değer"). Altında 2–3 KV satırı vardır. Değerler altyapıdan gelir: «ayrilabilir», «rezervToplam», «guvenlikPayi». Bekleyen yoksa üçüncü satır gizlenir.
- **Bellek baskısı:** başlığın sağında durum göstergesi (§4.8). Kutuda önce baskı grafiği (§4.3, "durum renkli" biçim), sonra üç KV satırı bulunur. Thrashing ya da zorlanma durumunda kapı satırı nedeni zaten söyler. Bu bölüm ek cümle yazmaz.
- **Kuyruk dışı ağır işler:** yalnız en az bir tane varsa görünür. Sütunlar: işaret 16, Komut esnek, Oturum 100, İşlemci 64 sağa, Bellek 72 sağa, Süre 80 sağa. Satır 28. Kapatma düğmesi yoktur, ilke 12 gereği.
- **En çok yoranlar:** şu anki düzen kalır. Satır 28'e iner, en çok 8 satır gösterilir. Sütun genişlikleri İşlemci 140, Bellek 140 (çubuk 4 pt + değer 56 sağa). Ölçülürken tek satır "Ölçülüyor…" yazar.
- Şu anki "Kuyruk özeti" kartı Mac durumundan **kaldırılıyor**. Bilgisi kapı satırında ve kenar çubuğunun altındadır.

### 3.3 Kuyruk (pencere)

Tablo kenardan kenara uzanır. Kart ve dört "yer kartı" kaldırılıyor.

```
┌ araç çubuğu ─────────────────────────────────────────────────────────────────────┐
│ Kuyruk                                                3 iş koşuyor, 3 iş sırada  │
├──────────────────────────────────────────────────────────────────────────────────┤
│ ● Yeni işler bekliyor  Bellek yetmiyor: 7,3 GB istiyor, 4,1 GB yer var           │ kapı
├──────────────────────────────────────────────────────────────────────────────────┤
│ Ağır iş ▰▰ 2/2 │ Tarayıcı ▰ 1/1 │ VM ▱ 0/1 │ Toplam 3/3 │ Bellek ▕███▒▒░░▏ 4,1 GB ayrılabilir │ özet şeridi 44
├──────────────────────────────────────────────────────────────────────────────────┤
│   Komut                    Oturum    Tür       Bellek        Durum              Süre   │ başlık 24, y2 11
├──────────────────────────────────────────────────────────────────────────────────┤
│ KOŞUYOR                                                                          │ şerit 24
│ ◐ go test ./domain/...     panel-3b  Ağır iş  ▬▬▬▭ 5,8/7,0 GB Koşuyor         1 dk 12 sn │ 28
│ ◐ pnpm vitest run          site-4e   Ağır iş  ▬▭▭▭ 2,1/3,0 GB Koşuyor           38 sn │ zebra
│ ◐ npx playwright test e2e/ mobil-af  Tarayıcı ▬▬▭▭ 1,4/2,5 GB Koşuyor         2 dk 05 sn │
│ SIRADA                                                                           │
│ 1 pnpm vue-tsc --noEmit    panel-3b  Ağır iş       7,3 GB   7,3 GB istiyor, 4,1 GB yer var  25 sn  ↑ × │
│ 2 node pages/kabuk.mjs     site-4e   Tarayıcı      1,2 GB   Tarayıcı yeri dolu (1/1)   14 sn  ↑ × │
│ 3 swift build -c release   arac-b7   Ağır iş       ~2,0 GB  Önünde 1 iş var              6 sn  ↑ × │
│ – pnpm build               site-4e   Ağır iş       3,0 GB   Yeri tutuluyor, 12:40 kaldı  2 dk   × │
│ KUYRUK DIŞI                                                                      │ yalnız varsa
│ ◌ cargo build --release    arac-b7   Ağır iş       2,4 GB   Kuyruktan geçmedi      4 dk 10 sn │
│ AZ ÖNCE BİTEN                                                                    │ y2 metin
│ ✓ pnpm build               site-4e   Ağır iş  tepe 2,8 GB   Bitti                     48 sn │
│ ✕ go vet ./...             panel-3b  Ağır iş  tepe 0,6 GB   Çıkış kodu 1              21 sn │
└──────────────────────────────────────────────────────────────────────────────────┘
```

- **Özet şeridi (44):** dört yer göstergesi ve bellek bütçesi yan yana durur, aralarında 1 pt dikey ayraç bulunur. Her yer göstergesinde ad (12, `y2`), yuva kapsülleri (§4.2 yuva biçimi, 12×4) ve "2/2" (12 medium) yer alır. Bellek kısmında 120 pt bütçe çubuğu (6 pt) ve "4,1 GB ayrılabilir" yazar. Şeritte kutu yoktur. Altında 1 pt ayraç vardır.
- **Tablo sütunları** (içerik genişliği 960, yatay dolgu 16, sütun arası 12):

  | Sütun | Genişlik | Hizalama | İçerik |
  |---|---|---|---|
  | işaret | 16 | orta | §4.6 durum işareti |
  | Komut | esnek, en az 180 | sol | 12 mono, sonda kesilir, `.help(tam komut)` |
  | Oturum | 96 | sol | ortada kesilir |
  | Tür | 64 | sol | "Ağır iş", "Tarayıcı", "VM" |
  | Bellek | 120 | sağ | koşan: 36 pt mini çubuk + "5,8/7,0 GB" (canlı/tahmin). Bekleyen: istek "7,3 GB", tahmin geçmişten değil varsayılandan geliyorsa "~2,0 GB" yazılır. Biten: "tepe 2,8 GB" |
  | Durum | 196 | sol | koşan: "Koşuyor". Bekleyen: tam bekleme nedeni (§5.3). Biten: "Bitti" ya da "Çıkış kodu N" |
  | Süre | 72 | sağ | koşan: geçen süre. Bekleyen: bekleme süresi. Biten: sürdüğü süre |
  | eylem | 48 | sağ | bekleyen: ↑ (öne al, ilk satırda yok) ve × (sıradan çıkar), 20×20 düğme, `y3`, üstüne gelince `y1`. **Geleceğe yer:** koşan satırda bu sütuna duraklat/kıs düğmesi gelecek, genişlik bu yüzden 48 |

- **Bellek hücresi renkleri:** canlı kullanım tahmini %100'ü geçerse mini çubuk ve sayı turuncu olur ve `.help` "Tahmini aştı: 7,6 / 7,0 GB" yazar. Başka renk yoktur.
- **Satır davranışı:** tek tık satırı seçer (`secim` zemini). Çift tık ya da Return tam komutu, oturum klasörünü (`cwd`) ve bellek geçmişini (tahmin, canlı, tepe) gösteren yerel bir popover açar. `.contextMenu` şunları içerir: "Öne al", "Sıradan çıkar", "Komutu kopyala". Sıradan çıkarma `NSAlert` ile onay ister (şu anki gibi).
- **Bölüm şeritleri:** Koşuyor, Sırada, Kuyruk dışı, Az önce biten. Boş bölüm gösterilmez. "Az önce biten" en çok 3 satır gösterir ve satırları `y2` metinle yazılır.
- **Boş durum:** başlık satırının altında, 80 pt yükseklikte, ortada tek satır `y2` yazar: "Kuyrukta iş yok". Şu anki ikinci cümle ("Bir oturum ağır bir komut koşunca burada görünür.") kaldırılıyor.
- **Uyarı satırı** (şu an tablonun üstünde turuncu noktalı satır) kaldırılıyor. Yerini kapı satırı alıyor.
- **Geleceğe yer: uzak makine.** Oturum ile Tür arasına 88 pt'lik "Makine" sütunu gelecek. En az 2 makine olduğunda görünür, yoksa gizli kalır. 1160 genişlikte Komut sütunu 180'in altına düşerse Tür sütunu gizlenir ve tür, işaret simgesinin `.help` ipucuna geçer.

### 3.4 Sıraya girenler (pencere)

Üç tür kartı ile iki alt kart kaldırılıyor. Yerine Sistem Ayarları düzeninde gruplu bölümler geliyor.

```
│ Ağır iş                                                                  │ bölüm başlığı
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ Aynı anda en çok                                      [ − 2 + ]      │ │ 36
│ │──────────────────────────────────────────────────────────────────────│ │
│ │ [go test] [vitest] [vue-tsc] [swift build] [pnpm build] [deno test ×]│ │ Akış, etiket 22 pt
│ │ [ Komut ekle…                                              ]  Ekle   │ │ alan 24
│ └──────────────────────────────────────────────────────────────────────┘ │
│ Tarayıcı  (aynı düzen)                                                   │
│ VM        (aynı düzen)                                                   │
│                                                                          │
│ Sınırlar                                                                 │
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ Toplam iş                                             [ − 3 + ]      │ │
│ │ İşlemci sınırı      ───────●──────────   %90   şu an %62             │ │ sürgü
│ │ Bellek güvenlik payı ─────●───────────   1,5 GB                      │ │ yeni («guvenlikPayi»)
│ │ Sakinlik süresi      ───●─────────────   30 sn                       │ │ yeni («sakinlikSuresi»)
│ │ Tahmini olmayan iş   ────●────────────   2,0 GB                      │ │ yeni («varsayilanTahmin»)
│ └──────────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│ Komut dene                                                               │
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │ [ pnpm vitest run src/pages                                   ]      │ │ 28
│ │ ● Ağır iş olarak sıraya girer · tahmin 3,0 GB (son 12 koşu)          │ │ tek satır
│ └──────────────────────────────────────────────────────────────────────┘ │
```

- Bölümler alt alta dizilir. İçerik en fazla 720 pt genişlikte olur ve sola yaslanır (Sistem Ayarları gibi). Satırlar arasında 1 pt ayraç bulunur.
- Tür açıklama metinleri (`Siniflandirici.aciklama`) ekrandan **kalkıyor**, bölüm başlığının `.help` ipucuna taşınıyor.
- Sürgü satırı düzeni: etiket 160 sol, `Slider` esnek, değer 64 sağa (13 medium), "şu an …" 96 `y2`. Bellek sınırı (%) yerini güvenlik payına bırakıyor. Altyapı yüzdeyi tutmaya devam ederse o satır kalır, adı "Bellek sınırı" olur.
- Komut dene sonucu tek satır olur: nokta, sonuç ve varsa tahmin. Şu anki ikinci açıklama satırları ("Boş yer varsa hemen başlar…") kalkıyor. "Sıraya girmeyenler" etiket listesi kalkıyor, giriş alanının `.help` ipucuna taşınıyor.

### 3.5 Geçmiş (pencere)

SwiftUI `Table` kullanılır (sıralanabilir başlıklar, sütun genişletme ve dönüşümlü satırlar kendiliğinden gelir). Dört özet kartı kalkıyor.

```
┌ araç çubuğu ─────────────────────────────────────────────────────────────────────┐
│ Geçmiş                                   [ İşler │ Komutlar ]   [Bugün ▾]        │ Picker .segmented + Menu
├──────────────────────────────────────────────────────────────────────────────────┤
│ ● Yeni işler başlıyor                                                            │ kapı
├──────────────────────────────────────────────────────────────────────────────────┤
│ 42 iş  │  Ortalama bekleme 18 sn  │  En uzun bekleme 3 dk 10 sn  │  Toplam süre 1 sa 12 dk │ özet şeridi 44
├──────────────────────────────────────────────────────────────────────────────────┤
│   Komut                  Oturum    Tür       Başladı  Bekledi   Sürdü     Tepe bellek │
│ ✓ go test ./domain/...   panel-3b  Ağır iş    14:32     25 sn  1 dk 40 sn   6,1 GB │
│ ✓ pnpm vitest run        site-4e   Ağır iş    14:30        –      48 sn     2,3 GB │
│ ✕ go vet ./...           panel-3b  Ağır iş    14:28     4 sn      21 sn     0,6 GB │
```

- **İşler görünümü sütunları:** işaret 16 · Komut esnek (en az 200) · Oturum 96 · Tür 64 · Başladı 64 sağa ("14:32", bugün değilse "12 Kas 14:32" ve genişlik 96) · Bekledi 72 sağa (beklemediyse "–" `y3`) · Sürdü 80 sağa (koşuyorsa dönen işaret ve "koşuyor") · Tepe bellek 80 sağa.
- **Komutlar görünümü** (yeni, "komut başına" istek için): aynı komut özeti (`ozet`) bir satırda toplanır. Sütunlar: Komut esnek · Koşu 56 sağa ("12") · Ortalama süre 88 sağa · En uzun 88 sağa · Ortalama bekleme 88 sağa · Tepe bellek 80 sağa (bütün koşuların en yükseği) · Tahmin 72 sağa (kuyruğun şu anki tahmini, `y2`). Varsayılan sıralama Tepe bellek'e göre azalandır.
- **Dönem menüsü:** Bugün, Son 7 gün, Hepsi. Varsayılan Bugün.
- **Özet şeridi:** "değer etiket" çiftleri yazılır, aralarında dikey ayraç bulunur. Değer 13 medium `y1`, etiket 13 `y2`. Dönem menüsüne göre hesaplanır.
- Bugün/Daha önce bölüm şeritleri kalkıyor. Dönem menüsü ve tarih sütunu bu işi görüyor.
- **Boş durum:** "Bu dönemde kuyruktan iş geçmedi" (tek satır, ortada, `y2`).

### 3.6 Kenar çubuğu ve araç çubuğu (ortak)

- Kenar çubuğu satırları: simge 16 (SF Symbol, `mavi`), ad 13, sağda sayı rozeti 11 `y2`. Rozet yalnız Kuyruk satırında bulunur ve bekleyen sayısını gösterir. Simgeler: Mac durumu `gauge.with.dots.needle.33percent`, Kuyruk `list.bullet`, Sıraya girenler `line.3.horizontal.decrease`, Geçmiş `clock`. (Tel kafeslerde "KOŞUYOR", "SIRADA" gibi büyük harfle yazılan şeritler yalnız okunurluk içindir. Gerçek metin cümle düzeninde yazılır: "Koşuyor", "Sırada", "Kuyruk dışı", "Az önce biten".) **Geleceğe yer:** birden çok makine olunca listenin altında "Makineler" başlığı (11 semibold `y2`) ve makine satırları gelecek.
- Kenar çubuğunun altındaki "Kuyruk açık / 3 koşuyor, 3 sırada" ve anahtar **kalıyor**. Ancak HIG kritik denetimi kenar çubuğunun altına koymamayı öneriyor (pencere alt kenarı ekran dışında kalabilir). Anahtar menü panelinde de bulunduğu için bu kabul edilebilir.
- Araç çubuğu notu (sağdaki `y2` metin) kısa tutulur: Mac durumu "2 sn'de bir", Kuyruk "3 iş koşuyor, 3 iş sırada", Sıraya girenler boş (şu anki uzun cümle kalkıyor), Geçmiş'te not yerine Picker ve Menu durur.

---

## 4. Bileşenler

### 4.1 Halka gösterge (`Halka`)
- Boy: pencerede 64, menü panelinde 56. Kalınlık 6. İz `ray`. Tek parçada uç yuvarlak (`.round`) olur. Şu anki çok parçalı kullanım (bellek mavi+pembe) kalkıyor ve halka her zaman tek parça oluyor.
- Ortada sayı 18/16 semibold ve birim 11 medium bulunur. Fan halkasında sayı 14 semibold, altına "devir/dk" 10 `y2` yazılır.
- Dolgu rengi durumdan gelir: normal `mavi`, sınır/zorlanma `turuncu`, kritik `kirmizi`. Değer değişince 0,2 sn `easeOut` ile kayar.
- Erişilebilirlik: `.accessibilityElement(children: .ignore)` ve etiket "İşlemci %62, sınır %90".

### 4.2 Çubuk (`Ray`) ve yuva (`Yuva`)
- Çubuk: yükseklik 4 (tablo hücresi), 6 (özet şeridi), 8 (panel bütçe), 12 (pencere bütçe). Kapsül şeklindedir, iz `ray`, dolgu `mavi`. Sınır çentiği 2×(h+4) pt, beyaz %60. Dolu oran %2'nin altındaysa dolgu çizilmez (şu anki "en az h kadar" kuralı kalkıyor, çünkü %0'ı dolu gibi gösteriyor).
- Yuva: kapsül 12×4 (özet şeridi) ya da 16×6 (Mac durumu). Aralık 3, dolu `mavi`, boş `ray`.

### 4.3 Zaman grafiği (`IslemciGrafigi` genelleşir → `ZamanGrafigi`)
- Pencere 5 dk, örnek aralığı 5 sn, 60 sütun, sütun arası 1 pt. Yükseklik 48 (ölçü sütunu) ya da 56 (baskı). Eksen yazıları altında 4 pt aralıkla durur ("5 dk önce", "şimdi", 10 `y3`).
- Üç biçim vardır:
  1. **Sınırlı çubuk** (işlemci): sütun `mavi`, sınırı aşan `turuncu`. Sınır çizgisi 1 pt kesik [4,3] beyaz %36 ile çizilir, sol üstünde "sınır %90" 10 `y2` yazar.
  2. **Alan** (bellek kullanılan): üst kenar 1,5 pt `mavi`, dolgu `mavi` %25. Y ekseni 0–toplam RAM.
  3. **Durum renkli** (baskı): sütun yüksekliği baskı ölçüsünü (swap'ten okuma + açma hızı, MB/sn, log ölçek) gösterir. Sütun rengi o anki durumdur (yeşil/turuncu/kırmızı). Bu düzen Activity Monitor'deki Bellek Baskısı grafiğinin dilidir.
- Etkileşim: üstüne gelince dikey 1 pt çizgi ve küçük ipucu çıkar ("14:31:20 · 42 MB/sn"). İsteğe bağlıdır, ilk sürümde yapılmayabilir.
- Veri yoksa iz bırakılmaz. Boş alan zemin rengindedir, "veri yok" yazılmaz.

### 4.4 Tablo satırı (`KuyrukSatiri`)
- Yükseklik 28, yatay dolgu 16, sütun arası 12. Tek satırlar `satirZebra` ile boyanır. Seçili satır `secim` olur ve metni beyaz %100'e çıkar. Üstüne gelince eylem düğmeleri `y3`'ten `y1`'e geçer, satır zemini değişmez.
- Başlık satırı da aynı yapıyı kullanır, 24 pt yüksektir. Metni 11 `y2`. Sayı sütunlarının başlığı da sağa yaslıdır.
- Bölüm şeridi 24 pt. Metin 11 semibold `y2`, büyük harf değil, cümle düzeninde yazılır ("Koşuyor"). Zemin beyaz %3, üst ve alt 1 pt ayraç.
- Geçmiş'te SwiftUI `Table` kullanıldığı için bu ölçüler `Table`'ın kendi ölçüsüne bırakılır. Yalnız `.tableStyle(.inset(alternatesRowBackgrounds: true))` ve hücre fontu 12 verilir.

### 4.5 Gruplu bölüm (`Kart` yerine `Bolum`)
- Başlık kutunun dışında, üstte durur: 13 semibold. Sağında isteğe bağlı değer ya da durum (13 `y2`). Başlık ile kutu arası 8.
- Kutu: `kutu` zemin, 1 pt `kutuCizgi` kenar, yarıçap 10, iç yatay dolgu 12. Satırlar 28 pt, aralarında 1 pt ayraç bulunur ve ayraç soldan 12 pt içeriden başlar.
- `Kart` bileşeni kaldırılır ya da yalnız Mac durumu üçlü sütunu için kalır. Gölge yoktur.

### 4.6 Durum işareti
| Durum | İşaret | Renk |
|---|---|---|
| Koşuyor | dönen yarım halka 12 pt, 1,5 pt | `mavi` |
| Sırada | yer numarası, 16 pt daire, 10 pt rakam | zemin beyaz %10, rakam `y2` |
| Yeri tutuluyor | "–" yer numarası | aynı |
| Kuyruk dışı | `circle.dashed` 12 pt | `y2` |
| Bitti | `checkmark` 11 semibold | `yesil` |
| Başarısız (çıkış kodu ≠ 0) | `xmark` 11 semibold | `kirmizi` |
| Duraklatıldı (gelecek) | `pause.fill` 10 | `y2` |

Satırdaki durum metni işaretle aynı şeyi söyler. Renk tek başına bırakılmaz.

### 4.7 Bellek bütçesi çubuğu (yığılmış, yeni)
- Toplam genişlik = RAM. Dilimler soldan sağa sabit sırayla dizilir: Kuyruk işleri (canlı) · Rezerv · Diğer uygulamalar · Sistem + sıkıştırılmış · Ayrılabilir · Güvenlik payı. Renkler §2.1.1'de.
- Dilimler arasında 1 pt boşluk bulunur (zemin rengi). Uçlar kapsül şeklindedir, iç kenarlar düzdür.
- Ayrılabilir dilim boş görünür (iz + ince mavi kenar). Kullanıcının asıl baktığı değer budur. Değeri her zaman çubuğun yanında ya da üstünde yazar.
- Bekleyen en büyük istek varsa çubuğun üstünde, ayrılabilir dilimin başından itibaren istek kadar genişlikte 2 pt'lik kesik bir çizgi çizilir. İstek ayrılabilir yeri aşıyorsa çizgi turuncu olur ve taşan kısım görünür. Bu çizgi "7,3 GB istiyor, 4,1 GB yer var" cümlesinin görsel karşılığıdır.
- Boylar: pencere 12, panel 8, özet şeridi 6 (renk anahtarı yalnız pencerede bulunur).
- `.help` her dilim için "Kuyruk işleri 5,8 GB" yazar. Erişilebilirlik etiketi "Bellek bütçesi: 4,7 GB ayrılabilir, 16 GB toplam".

### 4.8 Baskı (thrashing) göstergesi (yeni)
- Durum: nokta 8 pt ve etiket 13 medium yan yana durur. Üç değeri vardır: **Sakin** (`yesil`), **Zorlanıyor** (`turuncu`), **Thrashing** (`kirmizi`). Sınırlar altyapıdan gelir («baskiDurumu»). Arayüz kendi eşiğini hesaplamaz.
- Büyük biçim (Mac durumu): bölüm başlığının sağında gösterge, kutuda durum renkli grafik (§4.3) ve üç KV satırı ("Swap'ten okuma", "Sıkıştırma açma", "Swap kullanımı").
- Küçük biçim (panel, kapı satırı sağı): "● Sakin" ve yanında `y2` ile "swap 9,4 GB".
- Durum değişince nokta rengi anında değişir, yanıp sönme yoktur. Zorlanıyor/Thrashing'den Sakin'e dönerken sakinlik sayacı kapı satırında görünür ("18 sn kaldı").

### 4.9 Bölmeli denetim (`Bolmeli`)
- Yerel `Picker(.segmented)` kullanılır, elle çizilen `Bolmeli` kaldırılır. Pencerede `.controlSize(.regular)`, panelde `.small`. Fan kipleri: Otomatik, Sessiz, Dengeli, Tam güç. Yetki yoksa `.disabled(true)` olur, opaklık sistemindir.

### 4.10 Düğme, sayaç, anahtar
- `KucukDugme` yerine yerel `.buttonStyle(.bordered)` ve `.controlSize(.small)` kullanılır. `Sayac` yerine yerel `Stepper` ve yanında değer metni gelir. `KuyrukAnahtari` olduğu gibi kalır (yerel switch).

---

## 5. Metin kuralları

### 5.1 Sayı biçimleri
| Tür | Kural | Örnek |
|---|---|---|
| Bellek | < 1 GB ise MB tamsayı; 1–99,9 GB tek ondalık; toplam RAM tamsayı | "820 MB", "7,3 GB", "16 GB" |
| Bellek oranı | canlı/tahmin tek birim | "5,8/7,0 GB" (boşluksuz eğik çizgi, tabloda) |
| Bağlamlı miktar | değer + " / " + toplam | "4,7 GB / 16 GB" |
| Tahmin geçmişsiz | başına "~" | "~2,0 GB" |
| Yüzde | Türkçe önek, tamsayı | "%86" |
| Sınırla | "%94, sınır %90" | |
| Hız | MB/sn tamsayı; < 1 ise "0 MB/sn" | "42 MB/sn" |
| Süre | < 60 sn: "38 sn"; < 10 dk: "1 dk 12 sn" (saniye 2 hane); < 1 sa: "14 dk"; ≥ 1 sa: "1 sa 5 dk" | |
| Kısa süre (panel, dar alan) | saniyesiz | "1 dk 12" değil "1 dk" |
| Geri sayım | dk:sn | "12:40 kaldı" |
| Saat | bugün "14:32", değilse "12 Kas 14:32" | |
| Devir | binlik ayıracı dar boşluk (U+202F) | "3 480 devir/dk" |
| Sıcaklık | tamsayı + " °C"; halkada "71°" | |
| Yok / ölçülemedi | "–" (en dash), `y3` | |

Ondalık ayıracı her yerde virgüldür. `Bicim` yardımcısı bu tabloya göre güncellenir.

### 5.2 Etiketler (tam metin)
- Kenar çubuğu: "Mac durumu", "Kuyruk", "Sıraya girenler", "Geçmiş".
- Bölüm başlıkları: "İşlemci", "Bellek", "Fan ve sıcaklık", "Bellek bütçesi", "Bellek baskısı", "Kuyruk dışı ağır işler", "En çok yoranlar", "Ağır iş", "Tarayıcı", "VM", "Sınırlar", "Komut dene".
- KV: "Hızlı", "Tasarruflu", "Sınır", "Kullanılan", "Boş", "Swap", "Sıcaklık", "En az", "En çok", "Koşan işlerin rezervi", "Yeni işe verilebilecek", "Bekleyen en büyük istek", "Swap'ten okuma", "Sıkıştırma açma", "Swap kullanımı", "Toplam iş", "İşlemci sınırı", "Bellek güvenlik payı", "Sakinlik süresi", "Tahmini olmayan iş", "Aynı anda en çok".
- Bütçe anahtarı: "Kuyruk işleri", "Rezerv", "Diğer", "Ayrılabilir", "Pay".
- Tablo başlıkları: "Komut", "Oturum", "Tür", "Bellek", "Durum", "Süre", "Başladı", "Bekledi", "Sürdü", "Tepe bellek", "Koşu", "Ortalama süre", "En uzun", "Ortalama bekleme", "Tahmin", "İşlemci", "Uygulama".
- Bölüm şeritleri: "Koşuyor", "Sırada", "Kuyruk dışı", "Az önce biten".
- Baskı: "Sakin", "Zorlanıyor", "Thrashing".
- Tür adları: "Ağır iş", "Tarayıcı", "VM". Şu an yer yer geçen "Sanal makine" her yerde "VM" olur.

### 5.3 Kapı satırı ve bekleme nedeni kalıpları
Kapı satırı (başlık + neden):
- "Yeni işler başlıyor"
- "Yeni işler bekliyor" + "Bellek yetmiyor: {istek} istiyor, {yer} yer var"
- "Yeni işler bekliyor" + "Bellek zorlanıyor, {n} sn sakinlik bekleniyor ({k} sn kaldı)"
- "Yeni işler bekliyor" + "Thrashing, bellek sakinleşene kadar yeni iş yok"
- "Yeni işler bekliyor" + "İşlemci %{x}, sınır %{s}"
- "Yeni işler bekliyor" + "Bütün yerler dolu ({k}/{t})"
- "Kuyruk kapalı" + "Komutlar sıraya girmeden koşuyor"

Satır bazında bekleme nedeni (Durum sütunu):
- "{istek} istiyor, {yer} yer var" → "7,3 GB istiyor, 4,1 GB yer var"
- "Bellek zorlanıyor, {n} sn sakinlik bekleniyor"
- "{Tür} yeri dolu ({k}/{t})" → "Tarayıcı yeri dolu (1/1)"
- "Toplam yer dolu ({k}/{t})"
- "Önünde {n} iş var"
- "İşlemci %{x}, sınır %{s}"
- "Başlıyor"
- "Yeri tutuluyor, {dk:sn} kaldı"
- (kuyruk dışı) "Kuyruktan geçmedi"

Menü paneli kısa biçimleri: "Bellek", "Bellek zorlanıyor", "{Tür} yeri", "Toplam yer", "Önünde {n} iş", "İşlemci".

Kurallar: cümle büyük harfle başlar ve nokta almaz. "Lütfen", "şu an", "maalesef" gibi dolgu sözcükler kullanılmaz. Ünlem kullanılmaz. Neden her zaman olgudur ve öneri içermez ("kapatın", "bekleyin" yok).

### 5.4 Boş durumlar ve ipuçları
- Boş: "Kuyrukta iş yok", "Bu dönemde kuyruktan iş geçmedi", "Ölçülüyor…", "Fan okunamıyor". Tek satır, ikinci cümle yok.
- İpucu (`.help`): tam komut, tam neden, tür açıklaması. Uzun açıklamanın tek yeri burasıdır.

---

## 6. Yapılmayacaklar (bu uygulamaya özel)

1. Gradyan dolgu, parıltı, glow. Gradyanlı halka da yasak, HIG'in sıcaklık gradyanı önerisi uygulanmaz.
2. Mor, turkuaz, neon yeşil. Pembe de artık yok. Mavi dışında hiçbir renk durum dışında kullanılmaz.
3. Kart içinde kart. Tabloyu kutuya koymak. Yan yana dört eşit "sayı kartı" (şu anki Kuyruk ve Geçmiş üst sırası).
4. 24 pt ve üstü "dev sayı" kutuları. En büyük sayı halka ortasındaki 18 pt'dir.
5. Simge + başlık + açıklama üçlüsünü her bölümde tekrarlamak. Bölüm başlıklarında simge yok.
6. Açıklama alt başlıkları: "işler beklemeden başlıyor", "hepsi birlikte en çok 3 iş", "Listede olan komut sıraya girer, olmayan hemen koşar" gibi metinler kalkıyor.
7. Emoji. Durum için yalnız SF Symbol ve nokta kullanılır.
8. Gölge. Tek istisna yerel denetimlerin kendi gölgesidir.
9. 12 pt'den büyük köşe yarıçapı (menü panelinin sistem çerçevesi hariç).
10. Tabular olmayan rakam, sola yaslı sayı sütunu, aynı sütunda farklı ondalık sayısı.
11. Anlamsız rozet: "Yeni", "Beta", "AI". Sayı rozeti yalnız kenar çubuğundaki bekleyen sayısıdır.
12. Benzetme: gişe, fiş, bilet sözcüğü ekranda geçmez. Bilet numarası (A41) da arayüzde gösterilmez.
13. Oturum kapatmayı öneren her şey: "Açık unutulanlar", "en çok yoran oturumu kapat", kuyruk dışı işe "durdur" düğmesi.
14. Yanıp sönen ya da nabız atan durum noktası. Kayan ya da sayan animasyonlu rakamlar.
15. Her şeyi ortalamak. Metin sola, sayı sağa yaslanır. Yalnız boş durum ortalanır.
16. Ekranı doldurmak için uydurulmuş veri. Ölçülemeyen değer "–" olarak gösterilir.

---

## 7. Kodlayan ajan için uygulama notları

- `Tema.swift`'e anlamsal renkler, `satirZebra`, `secim` ve boşluk sabitleri eklenir. `pembe` silinir ve kullanıldığı her yer (`MacEkrani` bellek halkası, `MenuPaneli`) düzeltilir.
- Yeni bileşenler: `KapiSatiri`, `OzetSeridi`, `Bolum`, `ButceCubugu`, `BaskiGostergesi`, `ZamanGrafigi` (`IslemciGrafigi` bunun bir biçimi olur).
- `Durum`'a yeni veri girer: bütçe («ayrilabilir», «rezervToplam», «guvenlikPayi»), baskı («baskiDurumu», «swapOkumaHizi», «acmaHizi», son 5 dk geçmişi), iş başına («tahmin», «canli», «tepe»), kuyruk dışı işler listesi, geçmişte «tepeBellek» ve «cikisKodu». Altyapı bunları vermeden ekran çizilecekse sahte veri yalnız `SIRA_SAHTE_*` ortam değişkeniyle açılır, varsayılan kapalıdır.
- Mevcut `--resim` kipi ekranları pencere açmadan çizebiliyor. Doğrulama bu kip ile yapılır ve her ekranın dört hali çizilir: dolu, boş, kuyruk kapalı, thrashing.
- Denetim listesi (teslimden önce): ekranda pembe yok; `Kart` iç içe değil; bütün sayı sütunları sağa yaslı; her sayının birimi var; tablo satırı 28; boşluk değerleri 4'ün katı; 1040 genişlikte Kuyruk'ta komut sütunu ≥ 180; panel 320 genişlikte bellek sütunu kesilmiyor.

---

## 8. Kaynaklar

| Kaynak | Ne aldım |
|---|---|
| Apple HIG, Typography: https://developer.apple.com/design/human-interface-guidelines/typography | macOS yazı ölçeği (Body 13/16, Callout 12/15, Subheadline 11/14, Caption 10/13, Title 3 15/20), en küçük boyut 10 pt. §2.2 buradan. |
| Apple HIG, Color: https://developer.apple.com/design/human-interface-guidelines/color | Sistem renklerinin güncel koyu değerleri (mavi 0,145,255; yeşil 48,209,88; turuncu 255,146,48; kırmızı 255,66,69), label/secondary/tertiary/quaternary rolleri, "rengi tek başına kullanma", "aynı rengi farklı anlamda kullanma", "sabit hex yerine sistem rengi". |
| Apple HIG, Sidebars: https://developer.apple.com/design/human-interface-guidelines/sidebars | Kenar çubuğu simgeleri vurgu rengini alır; kritik denetimi kenar çubuğunun altına koyma uyarısı. Satır ölçüleri sayfada yok, 28 pt tahmindir. |
| Apple HIG, The menu bar: https://developer.apple.com/design/human-interface-guidelines/the-menu-bar | Menü çubuğu 24 pt; ekstralar şablon simge; "popover değil menü göster" önerisi (bilinçli sapma §3.0). |
| Apple HIG, Gauges: https://developer.apple.com/design/human-interface-guidelines/gauges | Gauge/level indicator ayrımı, "değeri ve iki ucu kısa etiketle"; gradyan önerisini almadım. |
| Apple HIG, Charting data: https://developer.apple.com/design/human-interface-guidelines/charting-data | Grafiği sade tut, aynı veride aynı grafik türü ve renk, küçük grafik "göz atmalık" önizleme olarak. |
| Activity Monitor kullanım kılavuzu, Bellek: https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac | Bellek kalemlerinin adları ve tanımları (App Memory, Wired, Compressed, Swap Used). Baskı grafiğinin renk anlamı sayfada yazmıyor, yeşil/sarı/kırmızı düzeni genel bilgidir. |
| Eclectic Light, Activity Monitor Memory: https://eclecticlight.co/2022/08/10/getting-more-from-activity-monitor-memory/ | Swap'in yavaş olduğu ve az kullanılması gerektiği; asıl sorunun yoğun sayfalama olduğu. Thrashing göstergesini kullanım miktarına değil hıza (MB/sn) bağlama kararı buradan. |
| Eclectic Light, swap takibi: https://eclecticlight.co/2022/12/02/tracking-swap-space-is-it-wearing-out-your-ssd/ | swapin/swapout sayaçlarının adlandırma karışıklığı. Altyapı hangi sayacı "swap'ten okuma" diye vereceğini netleştirmeli. |
| Stats (exelban), RAM popup kodu: https://github.com/exelban/stats (Modules/RAM/popup.swift, Kit/constants.swift) | Popup genişliği 264, kenar 8, satır 22, süreç satırı 22, yarıçap 6, ayraç başlığı 30; RAM popup sırası: halka + baskı göstergesi, geçmiş grafiği, Ayrıntılar (Used, App, Wired, Compressed, Free, Swap, Pressure), Top processes (8). Baskı göstergesi yeşil/sarı/kırmızı üç eşit dilim. Stats'ın renkli dilimlerini (pembe compressed) almadım. |
| iStat Menus 7 ürün sayfası: https://bjango.com/mac/istatmenus/ ve MacRumors: https://www.macrumors.com/2024/07/31/istat-menus-7-0-brings-new-features | Bellek menüsünün içeriği: kullanım, geçmiş, baskı, sıkıştırılmış, swap, en çok kullanan uygulamalar. Gerçek piksel ölçüleri bulunamadı, iStat ölçüleri **tahmin**. |
| Linear, UI yeniden tasarımı: https://linear.app/now/how-we-redesigned-the-linear-ui | Nötr taban + tek vurgu + kontrast üçlüsüyle tema kurmak, vurgu renginin nötrlere sızmasını kısmak, kenar çubuğu ve başlıklarda gürültüyü azaltıp hizayı sıkılaştırmak. Satır yüksekliği sayısı bulunamadı. |
| Buildkite kuyruk metrikleri: https://buildkite.com/docs/clusters/queue-metrics | Bekleme süresini koşma süresinden ayrı göstermek; işin durumunu "durum değişiminden beri geçen süre" ile vermek. Kuyruk tablosundaki ayrı Süre/Bekledi sütunları buradan. |
| GitHub Primer, renk kullanımı: https://primer.style/product/getting-started/foundations/color-usage/ | Durum rolleri (success, attention = "kuyrukta/çalışan", danger, done); nötr zeminler. Turuncunun "bekliyor", yeşilin "bitti" için kullanımı bununla uyumlu. |
| Kosta Canatselis, "Spot the slop": https://world.hey.com/kostac/spot-the-slop-a-ui-designer-s-guide-to-fixing-ai-defaults-4c448c9c | AI varsayılanları: anlamsız gradyan, her şeyin aynı dolgu/yarıçap/yükseklikte olması, eksik boş/hata durumları, her şeyi aynı anda göstermek. §6 buradan beslendi. |
| AI görünümü üzerine diğer yazılar (arama sonucu, tam okunmadı): https://www.thefountaininstitute.com/blog/signs-vibe-coded-ui, https://uxdesign.cc/ai-design-isnt-ugly-it-s-fluent-and-that-s-the-problem-131b2f4eb78c | Mor-mavi gradyan, ikon başlıklı üç eşit kart, kart içinde kart, emoji simge, her şeyi ortalamak. |

**Doğrulayamadıklarım (tahmin):**
- iStat Menus, Sensei, TG Pro, Macs Fan Control ve CleanMyMac'in gerçek piksel ölçüleri. Ekran görüntülerine bakılamadı (tarayıcı açılmadı). Bu ürünlerden alınan yalnız içerik düzeni.
- Activity Monitor tablo satır yüksekliği ve font boyutu (12–13 pt sanıyorum), koyu zemin rengi, `separatorColor` ve label renklerinin koyu moddaki tam opaklıkları (≈ %85 / %55 / %25 / %10).
- Kenar çubuğu orta boy satır yüksekliği (28 pt) ve birleşik araç çubuğu yüksekliği (52 pt).
- Xcode rapor gezgini, Xcode Cloud, GitHub Actions koşu listesi ve OrbStack kaynak görünümü bu araştırmada açılmadı. Bunlara dair söylediklerim genel bilgidir.
- Activity Monitor baskı grafiğinin yeşil/sarı/kırmızı anlamı Apple sayfasında yazmıyor, yaygın bilgidir.
