# Sıra

Mac'i kilitleyen ağır işleri (test, build, Playwright, VM) merkezi bir kuyruktan geçirir; Mac'in durumunu (işlemci, bellek, fan, sıcaklık) gösterir ve fan hızını ayarlar.

Parçalar:

- **`sira` komutu** (`~/.local/bin/sira`): kuyruğun kendisi. Arka planda çalışan servis yoktur, durum `~/.config/sira/` altındaki dosyalarda tutulur.
- **Hook**: Claude Code'un PreToolUse(Bash) hook'u `sira kanca` çağırır. Komut ağır işse `sira al <bilet> --bekle N && {⏎<komut>⏎}; sira al <bilet> --son $?` biçiminde sarılır. Oturumun ve alt ajanların bir şey hatırlaması gerekmez.
- **Sıra.app** (`~/Applications/Sıra.app`): menü çubuğunda gösterge ve panel (durum cümlesi, bellek çubuğu, işlemci/sıcaklık/fan, fan kipi, koşan ve bekleyen işler, "Sıra'yı aç" ve "Ayarlar…"); ana pencere (1160×740, en küçük 1040×640) ve ayrı Ayarlar penceresi (⌘,). Ekranlar veri yapısını değil kullanıcının sorusunu gösterir. Genel bakış ve panel aynı **durum cümlesiyle** başlar ("Mac rahat, işler hemen başlıyor", "Bellek dar, bir iş yer bekliyor", "Bellek sıkıştı, yeni iş başlamıyor"…; `DurumCumlesi.hesapla`, saf ve testli). Kenar çubuğunda üç ekran, altta kuyruk anahtarı var:
  - **Genel bakış** (Mac şu an nasıl?): durum cümlesi ve olgu satırı; bellek çubuğu (açık uygulamalar, koşan işler, yeni işe yer, swap) ve sıradaki işin notu; en çok yer tutanlar (Claude oturumları tek satır, uygulamalar, koşan kuyruk işleri); son 30 dakikanın bellek baskısı (`olcum.jsonl` + canlı örnekler); işlemci, sıcaklık, fan kipi.
  - **İşler** (ne koşuyor, ne bekliyor, neden?): Koşuyor, Bekliyor, Sıraya girmeden koşan (kapatma düğmesi yok), Az önce biten. Satır başlığı "iş · proje", ikinci satırda oturum başlığı (sondan kırpılır, tamı ipucunda) ve süre ya da düz bir bekleme cümlesi. Sağda seçili işin ayrıntısı: durum, gereken bellek, tahminin dayanağı, yer ("go test bitince 5,1 GB olur"), oturum (başlık, kimlik, alt ajan, pid/tty/transcript), klasör, ham komut; Öne al, Sıradan çıkar, soğumadaki işte Şimdi başlat.
  - **Geçmiş** (bugün ne oldu?): özet sayılar, "Gün boyunca" (yarım saatlik dilimde koşan iş sayısı, altında bellek baskısı şeridi), komut + proje başına özet (ilk 10), "Tek tek bütün işler" listesi. Dönem: Bugün, Dün, Son 7 gün.
  - **Ayarlar** penceresi: Genel (kuyruk, girişte başlat, bellekten duran işlerin bekletilmesi), Sınırlar (bellek tavanı, ilk kez koşan işe ayrılan bellek, aynı anda en çok, işlemci; İleri: sıkışma eşikleri), Komutlar (tür başına komut listesi, ekleme, komut dene), Fan (kip, yönetici izni).
- **`sira-fan`**: fan hızını değiştiren küçük yardımcı. Kullanıcı pencerede "İzin ver" deyince `/usr/local/libexec/sira-fan` olarak, sahibi root ve setuid bitiyle kurulur.

Tasarım ayrı durur: `~/Developer/kisisel/sira-tasarim/masaustu` (tuval linki README'sinde). Renkler, 4 pt boşluk ızgarası ve ölçüler `Sources/SiraApp/Tema.swift` içindedir; metin ve vurgu renkleri AppKit'in anlamsal renkleridir. Görünüm yerel macOS dilindedir (nötr koyu gri, tek mavi vurgu, renk yalnız durum için; liste ekranları kenardan kenara tablo, durum ekranları Sistem Ayarları gibi gruplu bölüm; arayüz şartnamesi 17 Kas 2026). Tek tema vardır (koyu). Ekranda "gişe" ve "fiş" sözleri geçmez; bu sözler yalnız aşağıdaki işleyiş anlatımında ve `sira durum` çıktısında kalır.

## Kuyruk nasıl çalışır

1. Hook komutu sınıflandırır: `agir` (go test, vitest, vue-tsc, build…), `tarayici` (Playwright, Puppeteer, `--headless`, tarayıcı açan `node betik.mjs`), `vm` (vm-test.sh, tart). Hafif komuta dokunmaz.
2. Ağır komut fiş alır (A41, T17, V3) ve bir bellek tahmini taşır. Tahmin sırası: komuttaki `SIRA_BELLEK=6G` ya da `--max-old-space-size=N` (doğrudan veya `NODE_OPTIONS` içinde); yoksa aynı işin geçmişte ölçülen tepe ayak izi × 1,2; yoksa sınıf varsayılanı (ağır 2 GB, tarayıcı 1,5 GB, VM 4 GB). "Aynı iş" = çalışma klasörü kökü (worktree'ler ana depoya bağlanır) + normalleştirilmiş komut (`cd`, ortam atamaları, heap bayrağı, `timeout`, `2>&1`, `| tail` gibi süzgeçler atılır).
3. `sira al` şu koşulların hepsi sağlanınca 0 ile çıkar ve komut başlar:
   - türünün gişesi (tarayıcı 1, VM 1, ağır 2) ve toplam gişe sınırı dolu değil,
   - **bellek**: koşanların rezervi (her biri tahmin ile canlı ayak izinden büyük olanı) + bu işin tahmini ≤ bütçe. Bütçe = min(tavan, canlı çalışma odası). Bütçeden büyük iş yalnız kuyrukta başka iş koşmuyorken ve sıkışma yokken tek başına başlar; odayı belirgin aşan "çok büyük" iş ise kullanıcı onaylamadıkça hiç başlamaz (aşağıda),
   - **sıkışma yok**: swapin ve decompress hızları eşiğin altında (histerezisli, aşağıda),
   - çekirdeğin bellek basıncı kritik değil,
   - işlemcinin kullanıcı payı (user + nice) sınırın altında; sistem payı sayılmaz,
   - önünde başlayabilecek başka iş yok. Belleğe sığmadığı için öndeki iş atlanabilir, ama 10 dk bekleyen büyük iş arkasındakilerin önünü keser.
4. Slot alınınca `sira al` ayrık bir gözcü süreç bırakır (`sira gozcu`, kendi oturumunda, girdi/çıktısı /dev/null, düşük öncelik). Gözcü komutu koşan kabuğun bütün ağacının ayak izini 2 sn'de bir örnekler, bilete yazar; kabuk bitince günlüğe tepeyi, imzanın geçmişine (`bellek-gecmisi.json`) ölçümü yazar. Komutun kabuk anlamına dokunulmaz.
5. Gişenin sahibi komutu koşan kabuktur. Kabuk bitince gişe kendiliğinden boşalır.
6. Ön plandaki komut sırada en çok 45 sn bekler. Sırası gelmezse 75 koduyla çıkar, yeri 15 dk tutulur ve oturuma "aynı komutu `run_in_background: true` ile yeniden koş" denir. Arka plandaki komut süresiz bekler.
7. İşlemci dolu ama kuyruktan hiçbir iş koşmuyorsa, 5 dk bekleyen iş yine de başlatılır (aç kalma koruması). Sıkışma ya da kritik basınç varken bu koruma susar.

**Sıkışma kapısı.** Daemon yok; her `sira` süreci (bekleyen `al`, gözcü, `durum`, uygulama) okuduğu sanal bellek sayaçlarını `makine.json`'a ekler, hız iki okuma arasından çıkar (10 sn pencere). swapin > 2 500/sn ya da decompress > 150 000/sn olunca kapı kapanır; açılması için ikisinin de açılma eşiğinin (1 250 / 75 000) altında 30 sn kalması gerekir. Eşikler 17 Kas 2026'da bu makinede elle bakılarak seçildi (o an sakin sayılan hal: swapin ~1 600/sn, decompress ~65 000/sn; arıza anı: swapin 4 000–18 000/sn), kalibre edilmedi. Kalibrasyon için hızlar dakikada bir `olcum.jsonl`'a yazılır.

**Aynı iş iki kez koşmaz.** "Aynı iş" = komutun gerçekten koştuğu klasör (worktree'ler ayrı; başka worktree başka koddur) + normalleştirilmiş imza (heap bayrağı ve ortam atamaları atılmış). Aynı iş koşarken gelen kopya başlamaz, "aynı iş zaten koşuyor: A534, 3 dakikadır" diye bekler; koşan bitince normal kurallarla başlar. Aynı oturumdan da başka oturumdan da gelse davranış aynıdır (ikisinde de ikinci kopya aynı dosyalar üzerinde aynı sonucu iki kat bellekle üretir); yalnız neden cümlesi "bu oturumdan" ya da "<oturum> oturumundan" der. Bu nedenle bekleyen iş arkasındakilerin önünü kesmez.

**Bitiş ve çıkış kodu.** Sarmanın sonundaki `sira al <bilet> --son $?` komutun kodunu bilete yazar ve aynen döndürür (75 ile çıkılan, bileti olmayan durumda hiçbir şey yazmaz). Komut kabuğu `exit` ile bitirirse ya da kabuk sinyalle ölürse kuyruk koşmaz; o zaman gözcü kabuğun çıkışını kqueue (`NOTE_EXIT | NOTE_EXITSTATUS`) ile görür ve kodu yine yazar. Eski biçimle sarılmış komutların kodu da böyle gelir. Hiçbiri gelmezse bitiş "bilinmiyor" kalır. Gözcü dinlemeye başlamadan `sira al` dönmez (en çok 1 sn), hemen biten komut kaçmaz.

**Bellek yüzünden sonlandı.** Sinyalle biten (SIGHUP, SIGINT, SIGABRT, SIGKILL, SIGTERM ya da 128 + bunlar) iş şu durumda bellek kaynaklı sayılır: bitişte ya da son 60 sn içinde bellek sıkışması vardı, ya da tepe ayak izi başlarkenki bütçeyi aştı, ya da (SIGKILL/SIGTERM/SIGABRT'de) tepe tahmini aştı. Sinyalsiz hata hiçbir zaman bellek sayılmaz. Günlüğe `bitis: bellek` ve gerekçe, imza geçmişine `bellek: true` yazılır; `--son` stderr'e olgu cümleleri basar (ne oldu, hata kodda değil, tepe ve şu anki yer, büyük heap'in sığmayacağı, kuyruğun ne yapacağı). **Çıkış kodu değiştirilmez**: 137 gerçeğin kendisidir, başarıya ya da 75'e çevirmek gerçek bir hatayı gizler; ajanı doğru yöne mesaj çevirir.

**Şüpheli bitiş.** Çıkış kodu 0 ama iş bellek sıkışması sürerken (bitişte ya da son 60 sn içinde) bitti ve tepe ayak izi başlarkenki bütçeyi aştıysa bitiş `supheli` yazılır, başarı sayılmaz. 17 Kas 2026: `vue-tsc --noEmit 2>&1 | grep -v …` içinde vue-tsc SIGTERM ile öldü, `grep` 0 döndü, `$?` 0 oldu ve bitiş başarı diye yazılmıştı. `--son` stderr'e olgu cümleleri basar (sıkışmada bitti, tepe, bütçe, şu anki yer; komut boru hattıysa çıkış kodunun son komuta ait olduğu; sonucun tamamlanmış sayılmadığı). Çıkış kodu ve kabuk anlamı değişmez (`pipefail` eklenmez). Sinyalsiz sıfırdan farklı kod yine `hata`dır. Şüpheli bitiş imza geçmişine bellek kaynaklı yazılır, yani soğuma sayacına girer: iş büyük olasılıkla bellek baskısında sonlandırıldı ve aynı koşullarda tekrarı aynı sıkışmayı üretir; ölçülen tepe de sonraki tahmini büyütür. Gözcünün ağaçta asıl aracın erken kaybolduğunu görmesi kanıt olarak eklenmedi (ağaçtaki süreçlerin kimliğini turlar arasında izlemek gerekir); yalnız bu ölçüt kullanılır.

**Soğuma.** Aynı anahtar 10 dk içinde art arda 2 kez bellek yüzünden sonlandıysa sonraki deneme son bitişten 5 dk sonrasına kadar bekler (sert ret değil). Kullanıcı `sira baslat <bilet|fiş>` ya da kuyruk ekranındaki "Soğumayı kaldır" ile bekletmeden sıraya koyar; bellek ve yer kurallarına yine uyulur.

**Çok büyük iş onay bekler.** Kuyruk boşken kalacak oda = canlı çalışma odası + koşan işlerin ayak izi. İş bütçeden büyükse VE (tahmin > oda × 1,25 YA DA tahmin − oda > 1,5 GB) ise "çok büyük"tür: kendiliğinden hiç başlamaz, `nedenTuru: onay` ile bekler, arkasındaki işlerin önünü kesmez. Ön planda birkaç saniye sonra 75 ile döner; ajana giden olgu cümlesi işin ne istediğini, ne kadar yer olduğunu, sığmadığını ve kullanıcı onaylarsa başlayacağını söyler. Arka planda onay gelene kadar bekler. Kullanıcı İşler ekranında "Yine de başlat" ya da `sira baslat <fiş>` derse iş bütçeden büyük iş kuralıyla (kuyrukta başka iş koşmuyorken, sıkışma yokken) tek başına başlar. Odayı az aşan iş (5,5 GB yer, 6 GB iş) bugünkü gibi tek başına başlar. İki ölçüt birlikte: küçük odada oran (1 GB yerde 1,5 GB), büyük odada mutlak fark (10 GB yerde 12 GB) tutar; ikisi de sıkıştırıcının ve swap'in taşıması gereken açığı ölçer. Oda büyüyüp iş artık çok büyük sayılmazsa normal kurallarla başlar.

**Bu Mac'te koşmayan komutlar.** Ayarlar → Komutlar ya da `sira kural ekle <komut> [--proje <klasör>] [--mesaj <metin>]`. Komut düz metindir, ek komutlarla aynı yoldan eşleşir (komut konumu; `env`, `timeout`, `npx`, `pnpm exec`, `xargs` sarmalayıcıları; `./node_modules/.bin/x` ve `node …/node_modules/x/…` biçimleri; tırnak içi sayılmaz). Proje verilirse kural yalnız o kökün altında geçerlidir; worktree'ler ana depoya bağlanır. Eşleşen komutta hook bilet açmaz; PreToolUse çıktısı (çıkış 0, neden Claude'a gösterilir):

```json
{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
  "permissionDecisionReason": "sıra: `vue-tsc` bu Mac'te koşmayacak şekilde ayarlı; komut başlatılmadı. Kullanıcının notu: …"}}
```

Günlüğe `reddedildi` olayı yazılır (`kural`, `mesaj`, iş adı, proje, oturum). Kuyruk kapalıyken kurallar da uygulanmaz. Varsayılan liste boştur.

**Duraklatma.** Koşan işin süreç ağacı (sahip kabuk ve torunları; açık Claude oturumlarının süreçleri, sira'nın kendisi ve pid 1 hiçbir zaman) SIGSTOP ile durdurulur, SIGCONT ile sürdürülür. Durdururken doğan çocuklar da yakalanır (liste büyümeyene kadar en çok 6 tur; duraklatılmışken her turda yeniler aranır). Duraklatmayı işin kendi gözcüsü yapar; her gözcü aynı saf kararı (`Duraklatma.karar`) verir ve yalnız kendi işininkini uygular.

- Elle: İşler ekranında "Duraklat" / "Devam ettir", ya da `sira duraklat <fiş>`, `sira devam <fiş>`. Elle duraklatılan iş kendiliğinden devam etmez.
- Kendiliğinden: sıkışma (ya da kritik basınç) `duraklatGecikme` (10 sn) sürmüşse ve duraklatılmamış en az iki kuyruk işi koşuyorsa adaylardan en son başlayanı duraklatılır. Aday: bu sürümün gözcüsüyle izlenen, arka planda koşan (`run_in_background`, `sira kos`), son `tekrarBekleme` (5 dk) içinde devam ettirilmemiş iş. Tek koşan iş hiçbir zaman kendiliğinden duraklatılmaz. Sıkışma sürerse `duraklatGecikme` arayla bir sonraki duraklatılır. Kapı açılınca (sıkışma kapısının kendi 30 sn histerezisiyle) duraklatılanlar `devamAraligi` (30 sn) arayla birer birer, en uzun duranı önce devam eder. Kendiliğinden devamdan sonra `tekrarBekleme` boyunca hiçbir iş kendiliğinden duraklatılmaz (devam edenin sayfaları geri okunurken sıkışma yeniden görünür; döngü olmasın). `enUzunDuraklatma` (10 dk) dolan iş sıkışma sürse de devam eder; aynı turda başka iş duraklatılmaz.
- Ön plandaki işler varsayılan olarak kendiliğinden duraklatılmaz: Claude'un Bash süresi duvar saatiyle işler, duran komut süresini doldurup sonlandırılabilir. Arka plan görevinde böyle süre yok. Duvar saati zaman aşımı olan testler (Playwright, vitest `testTimeout`) arka planda da duraklamadan etkilenebilir; bu yüzden yalnız sıkışmada ve en genç iş duraklatılır.
- Duraklatılmış iş sahipsiz kalmaz: gözcü SIGTERM/SIGHUP/SIGINT alınca, bilet silinince ya da başka sahibe geçince önce devam ettirir; kuyruk ya da kendiliğinden duraklatma kapatılınca devam eder; SIGKILL ile ölen gözcünün işini öbür gözcüler ve `temizle` (her `sira al`, `sira durum`, uygulama) devam ettirir. Durdurulan süreçler pid + başlangıç zamanıyla bilete yazılır; ağaçtan kopmuş (ebeveyni ölmüş) olanlar da sürdürülür. sira güncellenirse koşan eski gözcüler kendi işlerini yönetmeye devam eder; eski gözcülü iş duraklatılamaz.
- Duraklatılmış işin rezervi sayılmaya devam eder; iş `kosanlar` içinde `duraklatildi: true` ile görünür. Günlüğe `duraklatildi` (neden) ve `devam` (neden, süre) yazılır; `bitti` satırında `duraklatmaSayisi`, `duraklatmaSn`.
- Duraklatmadan önce önceliği düşürmek (`PRIO_DARWIN_BG`) eklenmedi: bellek tüketimini azaltmaz, thrashing'e çare değil.

**Sahipsiz bilet.** Hook bileti açtıktan sonra başka bir hook komutu reddederse hiçbir `sira al` bileti sahiplenmez (fiş numarası yoktur). Böyle bilet yeri tutulan sayılmaz, ekranda ve `durum`'da görünmez, 60 sn sonra `sahipsiz/` klasörüne taşınır (1 sa durur); komut geç başlarsa `sira al` bileti oradan geri alır.

**Kuyruk dışı işler.** Hook bir komutu kaçırsa da çalışma odası canlı ölçüldüğü için kaçak iş bütçeyi kendiliğinden daraltır. `sira durum` biletsiz koşan bilinen ağır süreçleri (vue-tsc, tsc, vitest, eslint, playwright, go test, swift-build…) "kuyruk dışı" diye gösterir.

## Komutlar

```
sira durum [--json]    makine, bellek bütçesi, sıkışma, kuyruk ve kuyruk dışı işler
sira olc               işlemci, bellek, fan ve sıcaklığın ham ölçüleri
sira kos -- <komut>    komutu kuyruktan geçirip koşar (hook dışı kullanım)
sira tahmin -- <komut> komutun sınıfı, bellek tahmini ve geçmiş anahtarı
sira iptal <bilet>     bekleyen bileti iptal eder
sira one-al <bilet>    bekleyen bileti öne alır
sira baslat <bilet>    soğumayı kaldırır, çok büyük işi onaylar (bilet kimliği ya da fiş)
sira duraklat <fiş>    koşan işin süreç ağacını duraklatır; sira devam <fiş> sürdürür
sira kural [listele|ekle|sil] [--json]  bu Mac'te koşmayan komutlar
sira projeler [--json] klasör kökü başına bellek ayak izi (yan etkisiz)
```

## Dış sözleşme

Başka araçlar sira'yı yalnız komut satırından kullanır. Aşağıdaki alanlar kararlıdır: adları ve anlamları değişmez; yeni alan eklenebilir, ad ya da anlam değişirse `surum` artar.

`sira durum --json` (`surum` 3; 3'te `kosanlar` duraklatılmış işleri de içerir, `nedenTuru` `onay` değerini alabilir):

| Alan | Anlamı |
|---|---|
| `surum` | şema sürümü |
| `etkin`, `kapiAcik`, `neden` | kuyruk açık mı, makine kapısı açık mı, kapalıysa nedeni |
| `islemci`, `islemciKullanici`, `islemciSistem`, `bellekDolu`, `basinc`, `yuk1` | makine ölçüleri |
| `bellek` | `ramMB`, `odaMB`, `tavanMB`, `butceMB`, `rezervMB`, `bosMB`, `swapMB` |
| `sikisma` | `sikisiyor`, `olculdu`, `aciklama`, `esik`, `hizlar`, `baslangic`, `sakinSiden` |
| `kosanlar`, `bekleyenler`, `rezerveler` | bilet dizileri (aşağıda) |
| `kuyrukDisi` | `pid`, `ad`, `komut`, `bellekMB`, `sure` |
| `duraklatilan`, `retKuraliSayisi` | duraklatılmış koşan iş sayısı, ret kuralı sayısı (3) |

Bilet: `id`, `fis`, `gise`, `sinif`, `oturum` (kısa oturum adı), `komut` (ham komutun ilk satırı), `durum`, `bekleme`, `kosma`, `tahminMB`, `tahminKaynak`, `tahminAciklama`, `rezervMB`, `canliMB`, `tepeMB`, `gozcuPid`, `neden`, `nedenTuru` (`ayniIs`, `soguma`, `onay`, `bellek`, `buyukIs`, `sikisma`, …), `yer`, `sogumaSonu`, `anahtar`; işin kimliği: `oturumKimlik`, `oturumBasligi` (kısaltılmamış), `oturumBaslikKaynagi` (`ad`, `ozelBaslik`, `aiBaslik`, `turetilmis`), `ajan`, `transcript`, `oturumPid`, `tty`, `isAdi` ("swift build", "vue-tsc"), `proje`. Boş alan yazılmaz. Sürüm 3 ekleri: `arkaPlan`, `onay` (kullanıcı onayladı), `duraklatildi` (koşanlarda), `duraklatma` (`baslangic`, `neden`: `elle` | `sikisma`, `sure`, `surecSayisi`), `duraklatmaSayisi`, `duraklatmaSn`.

`sira projeler --json` (`surum` 1): `zaman`, `projeler[]`: `kok` (git ana depo kökü), `ad`, `toplamMB`, `surecSayisi`, `oturumlar` (Claude oturum adları), `kuyrukIsleri` (fişler), `enBuyukler[]` (`pid`, `ad`, `mb`, `komut`). Süreç kendi klasörünün köküne, kökü yoksa en yakın atasınınkine yazılır.

Günlük (`gunluk.jsonl`) `bitti` satırı: `cikis`, `sinyal`, `bitis` (`basarili`, `hata`, `sinyal`, `bellek`, `bilinmiyor`; Faz 3: `supheli`), `bellekNeden`, `butceMB` ve işin kimliği alanları (`basladi`'da da); Faz 3'te `duraklatmaSayisi`, `duraklatmaSn`. Yeni olaylar: `reddedildi` (`kural`, `mesaj`, `kuralKoku`), `duraklatildi` (`neden`, `surecSayisi`), `devam` (`neden`: `elle`, `sakinlesti`, `sureDoldu`, `kapatildi`, `gozcuYok`; `duraklatmaNeden`, `sure`).

`sira kural --json` (`surum` 1): `kurallar[]`: `no`, `komut`, `kok`, `mesaj`.

## Ayarlar

`~/.config/sira/ayarlar.json` ya da Ayarlar penceresi (⌘,). Eksik alan varsayılanı alır.

| Alan | Varsayılan | Anlamı |
|---|---|---|
| `etkin` | true | Kapalıysa hook hiçbir komuta dokunmaz |
| `sinirlar` | agir 2, tarayici 1, vm 1 | Tür başına gişe sayısı |
| `toplam` | 3 | Aynı anda çalışan gişe sayısı |
| `islemciEsigi` | 90 | İşlemcinin kullanıcı payı (%) buna ulaşınca yeni iş başlamaz |
| `bellekEsigi` | 90 | Eski bellek yüzdesi sınırı; artık karar vermez, ekranda da yok |
| `bellekTavani` | 0 | Kuyruk işlerinin bellek tavanı (MB); 0 = RAM'in yarısı |
| `sinifBellek` | agir 2048, tarayici 1536, vm 4096 | Geçmişi olmayan işin tahmini (MB) |
| `gecmisCarpani` | 1.2 | Geçmiş tepe ayak izinin çarpanı |
| `swapinKapat` / `swapinAc` | 2500 / 1250 | Sıkışma kapısı, swapin sayfa/sn |
| `decompKapat` / `decompAc` | 150000 / 75000 | Sıkışma kapısı, decompress sayfa/sn |
| `sakinSure` | 30 | Kapının açılması için gereken sakin süre (sn) |
| `hizPenceresi` | 10 | Hızların ortalandığı pencere (sn) |
| `buyukIsOnceligi` | 600 | Belleğe sığmadan bu kadar bekleyen iş arkasındakilerin önünü keser (sn) |
| `fanKipi` | oto | oto, sessiz, dengeli, tam |
| `ekKomutlar` | {} | Tür başına kullanıcının eklediği komutlar, düz metin: `{"agir": ["deno test"]}` |
| `ekDesenler` | {} | Tür başına ek regex (ileri kullanım) |
| `onBekleme` | 45 | Ön plandaki komutun sırada bekleme süresi (sn) |
| `acKalma` | 300 | Aç kalma koruması (sn) |
| `rezerve` | 900 | Ayrılan biletin yerinin tutulma süresi (sn) |
| `aralik` | 5 | İki başlatma arasındaki süre (sn) |
| `sogumaSayisi` / `sogumaPenceresi` / `sogumaSuresi` | 2 / 600 / 300 | Soğuma: pencerede bu kadar bellek kaynaklı bitiş, bekleme süresi (sn); süre 0 = kapalı |
| `sahipsizSure` | 60 | Sahiplenilmemiş biletin kaldırılma süresi (sn) |
| `cikisYakala` | true | Sarmanın sonuna `sira al <bilet> --son $?` ekler; kapalıysa kodu yalnız gözcü yakalar, mesaj basılmaz |

| `cokBuyukOran` / `cokBuyukFarkMB` | 1.25 / 1536 | Çok büyük iş ölçütü (oda × oran YA DA oda + fark); 0 = o ölçüt kapalı |
| `retKurallari` | [] | Bu Mac'te koşmayan komutlar: `[{"komut": "vue-tsc", "kok": "/yol/proje", "mesaj": "…"}]` |
| `otomatikDuraklat` | true | Sıkışmada en son başlayan arka plan işini duraklatır |
| `duraklatGecikme` | 10 | Sıkışma bu kadar sürünce (ve iki duraklatma arasında) beklenen sn |
| `devamAraligi` | 30 | Sıkışma geçince duraklatılanların birer birer devam aralığı (sn) |
| `tekrarBekleme` | 300 | Kendiliğinden devamdan sonra kendiliğinden duraklatma yapılmayan süre (sn) |
| `enUzunDuraklatma` | 600 | Kendiliğinden duraklatılan iş en çok bu kadar durur (sn); 0 = sınırsız |
| `onPlanDuraklat` | false | Ön planda koşan işler de kendiliğinden duraklatılsın |

`~/.config/sira/gunluk.jsonl` her işin ne kadar beklediğini ve ne kadar sürdüğünü tutar; Geçmiş sekmesi bunu okur.

## Ölçüler

- **İşlemci**: çekirdek sayaçlarının iki okuma arasındaki farkı (`host_processor_info`). Kısa sıçramalar yumuşatılır.
- **Bellek doluluğu**: uygulamalar + sistemin kilitlediği + sıkıştırılmış (Etkinlik Monitörü'ndeki "Kullanılan Bellek"). Yalnız gösterim.
- **Çalışma odası**: active + inactive + free + speculative sayfa (`host_statistics64`); `kern.memorystatus_level × RAM` ile aynı sayı (17 Kas 2026'da bu makinede sağlandı: %37 ↔ 5,8 GB).
- **İşin ayak izi**: `proc_pid_rusage` → `ri_phys_footprint`, ağaçtaki bütün süreçlerin toplamı. Swap'e itilmiş kısım dahildir; RSS değildir.
- **Basınç**: `kern.memorystatus_vm_pressure_level` (1/2/4). Bu makinede olağan değer 2; yalnız 4 (kritik) kapıyı kapatır.
- **Fan ve sıcaklık**: SMC'den okunur (`F0Ac`, `F0Mn`, `F0Mx`; sıcaklık için okunabilen işlemci anahtarlarının en yükseği).

## Fan

Okumak serbesttir, yazmak yönetici yetkisi ister. `sira-fan` yalnız iki şey yapar: `oto` (fanı Mac'e geri verir) ve `rpm <devir>` (fanın en az–en çok aralığına sıkıştırarak sabitler). Uygulama:

- Sessiz ve Dengeli kipindeyken sıcaklık 90 °C'yi geçerse fanı otomatiğe alır.
- Çıkarken fanı otomatiğe alır; açılışta seçili kipi yeniden uygular.

Uygulama çökerse fan elle kipinde kalabilir; `sira-fan oto` ya da uygulamayı yeniden açıp Otomatik'i seçmek düzeltir. Kaldırmak için: `sudo rm /usr/local/libexec/sira-fan`.

## Kurulum

```
scripts/build.sh --install
```

Hook, `~/.claude/settings.json` içinde PreToolUse altında durur:

```json
{ "matcher": "Bash", "hooks": [{ "type": "command",
  "command": "[ -x \"$HOME/.local/bin/sira\" ] && \"$HOME/.local/bin/sira\" kanca || true", "timeout": 10 }] }
```

Hook her hata durumunda sessiz kalır, komut olduğu gibi koşar. Hook yolu kilit, ölçüm ve bekleme içermez (bilet tek atomik dosya yazımı; numara, oturum adı ve tahmin `sira al`'da). Makine kasılmışken süreç başlatma bile yavaşladığı için `timeout` 30 önerilir. Girişte başlatmak için menü çubuğundaki simgeye sağ tıkla.

## Test

```
swift test -j 3        # karar ve sınıflandırma birim testleri
scripts/dene.sh        # geçici klasörde uçtan uca deneme (Faz 2 ve 3 dahil), gerçek kuyruğa dokunmaz; sinyal yalnız kendi deneme süreçlerine
# Bir ekranı pencere açmadan resme çizer (genel, isler, gecmis, gecmis-tum, ayarlar-genel|sinirlar|komutlar|fan, menu).
# --ornek dolu|bos|sikisma|kapali|onay|duraklatma uydurma veriyle çizer, gerçek kuyruğa dokunmaz; --boyut 1040x640 pencere boyu.
# --ornek verilmezse SIRA_DIZIN klasörünü okur VE ona yazar: gerçek veriyle bakmak için ~/.config/sira'nın kopyasını ver.
.build/debug/SiraApp --resim /tmp/ekran.png --ekran isler --ornek dolu
scripts/ekran-cek.sh /tmp/ekranlar   # bütün ekranlar, bütün haller ve en küçük boy
```

## Sınırları

- Kuyruk yalnız komutları yönetir; açık duran oturumlara ve uygulamalara karışmaz.
- Sınıflandırma tırnak içine bakmaz: `bash -c "go test ./..."` yakalanmaz.
- Sarmalayıcının arkasındaki komut tanınır: `env A=1 go test`, `timeout 600 node betik.mjs`, `… | xargs pnpm exec eslint`, `nice -n 10 …` (15 Kas 2026'da eklendi; iki günde 33 ağır iş bu yüzden sıraya girmeden koşmuştu).
- Tarayıcı açan betik, betiğin kendisinde ya da bir kademe yerel import'unda `playwright`/`puppeteer` geçiyorsa tanınır.
- Uzun süren iki ağır iş gişeleri tutarsa üçüncüsü onlar bitene kadar bekler; gişe sayısı Ayarlar > Sınırlar'dan artırılır.
