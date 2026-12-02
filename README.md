# Headroom

Mac'i kilitleyen ağır işleri (test, build, Playwright, VM) merkezi bir kuyruktan geçirir; Mac'in durumunu (işlemci, bellek, fan, sıcaklık) gösterir ve fan hızını ayarlar.

Parçalar:

- **`headroom` komutu** (`~/.local/bin/headroom`): kuyruğun kendisi. Arka planda çalışan servis yoktur, durum `~/.config/headroom/` altındaki dosyalarda tutulur.
- **Hook**: Claude Code'un PreToolUse(Bash) hook'u `headroom kanca` çağırır. Komut ağır işse `headroom al <bilet> --bekle N && {⏎<komut>⏎}; headroom al <bilet> --son $?` biçiminde sarılır. Oturumun ve alt ajanların bir şey hatırlaması gerekmez.
- **Headroom.app** (`~/Applications/Headroom.app`): menü çubuğunda gösterge ve panel (durum cümlesi, bellek çubuğu, işlemci ve sıcaklık, fan denetimi, koşan ve bekleyen işler, "Headroom'u aç" ve "Ayarlar…"); ana pencere (1160×740, en küçük 1040×640) ve ayrı Ayarlar penceresi (⌘,). Ekranlar veri yapısını değil kullanıcının sorusunu gösterir. Genel bakış ve panel aynı **durum cümlesiyle** başlar ("Mac rahat, işler hemen başlıyor", "Bellek dar, bir iş yer bekliyor", turuncu "Bellek zorlanıyor, işler tek tek başlıyor", kırmızı "Bellek sıkıştı, yeni iş başlamıyor"…; `DurumCumlesi.hesapla`, saf ve testli). Kenar çubuğunda üç ekran, altta kuyruk anahtarı var:
  - **Genel bakış** (Mac şu an nasıl?): durum cümlesi ve olgu satırı; bellek çubuğu (açık uygulamalar, koşan işler, yeni işe yer, swap) ve sıradaki işin notu; en çok yer tutanlar (Claude oturumları tek satır, uygulamalar, koşan kuyruk işleri); son 30 dakikanın bellek baskısı (`olcum.jsonl` + canlı örnekler); işlemci, sıcaklık, fan kipi.
  - **İşler** (ne koşuyor, ne bekliyor, neden?): Koşuyor, Bekliyor, Sıraya girmeden koşan (kapatma düğmesi yok), Az önce biten. Satır başlığı "iş · proje", ikinci satırda oturum başlığı (sondan kırpılır, tamı ipucunda) ve süre ya da düz bir bekleme cümlesi. Sağda seçili işin ayrıntısı: durum, gereken bellek, tahminin dayanağı, yer ("go test bitince 5,1 GB olur"), oturum (başlık, kimlik, alt ajan, pid/tty/transcript), klasör, ham komut; Öne al, Sıradan çıkar, soğumadaki işte Şimdi başlat.
  - **Geçmiş** (bugün ne oldu?): özet sayılar, "Gün boyunca" (yarım saatlik dilimde koşan iş sayısı, altında bellek baskısı şeridi), komut + proje başına özet (ilk 10), "Tek tek bütün işler" listesi. Dönem: Bugün, Dün, Son 7 gün.
  - **Ayarlar** penceresi: Genel (kuyruk, girişte başlat, bellekten duran işlerin bekletilmesi), Sınırlar (bellek tavanı, ilk kez koşan işe ayrılan bellek, aynı anda en çok, işlemci; İleri: zorlanma ve sıkışma eşikleri), Komutlar (tür başına komut listesi, ekleme, komut dene), Fan (kip, Sessiz/Dengeli/Tam güç devirleri, yönetici izni ve yardımcı güncellemesi).
- **`headroom-fan`**: fan hızını değiştiren küçük yardımcı. Kullanıcı pencerede "İzin ver" deyince `/usr/local/libexec/headroom-fan` olarak, sahibi root ve setuid bitiyle kurulur. Eski adla kurulmuş `/usr/local/libexec/sira-fan` varsa ve yenisi yoksa uygulama onu kullanır (yeniden izin istemez).

Tasarım ayrı durur: `~/Developer/kisisel/sira-tasarim/masaustu` (ad değişikliğinden önceki klasör adı; tuval linki README'sinde). Renkler, 4 pt boşluk ızgarası ve ölçüler `Sources/HeadroomApp/Tema.swift` içindedir; metin ve vurgu renkleri AppKit'in anlamsal renkleridir. Görünüm yerel macOS dilindedir (nötr koyu gri, tek mavi vurgu, renk yalnız durum için; liste ekranları kenardan kenara tablo, durum ekranları Sistem Ayarları gibi gruplu bölüm; arayüz şartnamesi 17 Kas 2026). Tek tema vardır (koyu). Ekranda "gişe" ve "fiş" sözleri geçmez; bu sözler yalnız aşağıdaki işleyiş anlatımında ve `headroom durum` çıktısında kalır.

## Kuyruk nasıl çalışır

1. Hook komutu sınıflandırır: `agir` (go test, vitest, vue-tsc, build…), `tarayici` (Playwright, Puppeteer, `--headless`, tarayıcı açan `node betik.mjs`), `vm` (vm-test.sh, tart). Hafif komuta dokunmaz.
2. Ağır komut fiş alır (A41, T17, V3) ve bir bellek tahmini taşır. Tahmin sırası: komuttaki `HEADROOM_BELLEK=6G` ya da `--max-old-space-size=N` (doğrudan veya `NODE_OPTIONS` içinde); yoksa aynı işin geçmişte ölçülen tepe ayak izi × 1,2 (kaçak diye durdurulan koşular ve tepesi Mac'in kapasitesini aşan ölçümler sayılmaz, aşağıda); yoksa sınıf varsayılanı (ağır 2 GB, tarayıcı 1,5 GB, VM 4 GB). "Aynı iş" = çalışma klasörü kökü (worktree'ler ana depoya bağlanır) + normalleştirilmiş komut (`cd`, ortam atamaları, heap bayrağı, `timeout`, `2>&1`, `| tail` gibi süzgeçler atılır).
3. `headroom al` şu koşulların hepsi sağlanınca 0 ile çıkar ve komut başlar:
   - türünün gişesi (tarayıcı 1, VM 1, ağır 2) ve toplam gişe sınırı dolu değil,
   - **bellek**: koşanların rezervi (her biri tahmin ile canlı ayak izinden büyük olanı) + bu işin tahmini ≤ bütçe. Bütçe = min(tavan, canlı çalışma odası). Bütçeden büyük iş yalnız kuyrukta başka iş koşmuyorken ve sıkışma yokken tek başına başlar; yalnız Mac'in fiziksel kapasitesini (RAM × 1,5, 16 GB'ta 24 GB) aşan "çok büyük" iş kullanıcı onaylamadıkça başlamaz (aşağıda),
   - **bellek sıkışmadı**: kapı "sıkıştı" kademesinde değil; "zorlanıyor" kademesinde kuyruktan aynı anda en çok bir iş koşar ve yalnız en çok 2 GB isteyen iş başlar (aşağıda),
   - çekirdeğin bellek basıncı kritik değil,
   - işlemcinin kullanıcı payı (user + nice) sınırın altında; sistem payı sayılmaz,
   - önünde başlayabilecek başka iş yok. Belleğe sığmadığı için öndeki iş atlanabilir, ama 10 dk bekleyen büyük iş arkasındakilerin önünü keser.
4. Slot alınınca `headroom al` ayrık bir gözcü süreç bırakır (`headroom gozcu`, kendi oturumunda, girdi/çıktısı /dev/null, düşük öncelik). Gözcü komutu koşan kabuğun bütün ağacının ayak izini 2 sn'de bir örnekler, bilete yazar; kabuk bitince günlüğe tepeyi, imzanın geçmişine (`bellek-gecmisi.json`) ölçümü yazar. Komutun kabuk anlamına dokunulmaz.
5. Gişenin sahibi komutu koşan kabuktur. Kabuk bitince gişe kendiliğinden boşalır.
6. Ön plandaki komut sırada en çok 45 sn bekler. Sırası gelmezse 75 koduyla çıkar, yeri 15 dk tutulur ve oturuma "aynı komutu `run_in_background: true` ile yeniden koş" denir. Arka plandaki komut süresiz bekler.
7. İşlemci dolu ama kuyruktan hiçbir iş koşmuyorsa, 5 dk bekleyen iş yine de başlatılır (aç kalma koruması). Sıkışma ya da kritik basınç varken bu koruma susar.

**Bellek kapısı (iki kademe).** Daemon yok; her `headroom` süreci (bekleyen `al`, gözcü, `durum`, uygulama) okuduğu sanal bellek sayaçlarını `makine.json`'a ekler, hız iki okuma arasından çıkar (10 sn pencere). Her ölçümün bir kademesi vardır (`Ayarlar.anlikKademe`):

| Kademe | Ölçüt (sayfa/sn) | Kuyruk |
|---|---|---|
| Sakin | aşağıdakilerin hiçbiri | normal kurallar |
| Zorlanıyor (hafif) | swapin > `swapinKapat` (2 500) YA DA decompress > `decompKapat` (80 000) | kuyruktan aynı anda en çok bir iş koşar; yalnız tahmini `zorlanmaEnBuyukMB`'yi (2 048) geçmeyen iş başlar, büyük iş arkasındakilerin önünü kesmez |
| Sıkıştı (ağır) | (swapin > `agirSwapin` (4 000) VE swapout > `agirSwapout` (2 000)) YA DA decompress > `agirDecomp` (100 000); çekirdeğin basıncı kritik (4) de sıkıştı sayılır | hiçbir iş başlamaz; kendiliğinden duraklatma yalnız burada |

Bir ölçüm kademeyi hemen yükseltir. Kademe, ölçümler o kademenin altına indikten sonra `sakinSure` (15 sn) orada kalınca bir alta iner (sıkıştı → zorlanıyor → sakin); bu sürede aynı kademeye çıkan bir ölçüm sayacı baştan başlatır, alt kademedeki ölçüm (sıkıştıyken zorlanıyor) başlatmaz. Kimse 20 sn ölçmediyse dosyadaki durum bayat sayılır. Çok büyük iş kuralı ve bellek bütçesi iki kademede de aynen geçerlidir. 2 048 MB sınırı ağır sınıfın varsayılan tahminine eşittir: geçmişi olmayan iş de zorlanırken koşup öğrenilebilir; 4 GB'lık VM varsayılanı ve öğrenilmiş büyük işler bekler.

Eşikler 17 Kas 2026'nın 258 dakikalık ölçümünden (`python3 -I scripts/esik-kontrol.py`) seçildi; zorlanma = sistem işlemci payı ≥ %45, rahat = < %30. Anlık ölçümde zorlanıyor kademesi zorlananın %74'ünü yakalar, rahatken %1,6 tetiklenir; sıkıştı kademesi zorlananın %39'unu (sistem payı ≥ %55 olanların yarısını) yakalar, rahatken %0,8 tetiklenir. Tek günlük veridir; sınırlar rahat dakikaların en yükseğinin (decompress 84 000) üstünde tutuldu. Kalibrasyon için hızlar ve kademe dakikada bir `olcum.jsonl`'a yazılır.

Eski tek kademeli kapı (sürüm 1) neden fazla kapalı kalıyordu: açılmak için swapin VE decompress'in açılma eşiğinin altında 30 sn kesintisiz kalması gerekiyordu, aradaki banda giren tek bir 10 sn'lik ölçüm sayacı sıfırlıyordu. Hız saniyede bir yeniden hesaplandığından 30 ölçümün hepsinin bandın altında kalması gerekiyordu; canlı ayardaki decompress açılma eşiği (60 000) rahat dakikaların %90'ına (59 000) eşitti. Kapanma da saniyelik ölçümle yapıldığı için rahat bir dakikada tek bir swapin sıçraması (2 700) kapıyı yeniden kapatıyordu. Sonuç: dakikalık örneklerin %19'u eşiği geçerken kapı %45'inde kapalıydı.

**Aynı iş iki kez koşmaz.** "Aynı iş" = komutun gerçekten koştuğu klasör (worktree'ler ayrı; başka worktree başka koddur) + normalleştirilmiş imza (heap bayrağı ve ortam atamaları atılmış). Aynı iş koşarken gelen kopya başlamaz, "aynı iş zaten koşuyor: A534, 3 dakikadır" diye bekler; koşan bitince normal kurallarla başlar. Aynı oturumdan da başka oturumdan da gelse davranış aynıdır (ikisinde de ikinci kopya aynı dosyalar üzerinde aynı sonucu iki kat bellekle üretir); yalnız neden cümlesi "bu oturumdan" ya da "<oturum> oturumundan" der. Bu nedenle bekleyen iş arkasındakilerin önünü kesmez.

**Bitiş ve çıkış kodu.** Sarmanın sonundaki `headroom al <bilet> --son $?` komutun kodunu bilete yazar ve aynen döndürür (75 ile çıkılan, bileti olmayan durumda hiçbir şey yazmaz). Komut kabuğu `exit` ile bitirirse ya da kabuk sinyalle ölürse kuyruk koşmaz; o zaman gözcü kabuğun çıkışını kqueue (`NOTE_EXIT | NOTE_EXITSTATUS`) ile görür ve kodu yine yazar. Eski biçimle sarılmış komutların kodu da böyle gelir. Hiçbiri gelmezse bitiş "bilinmiyor" kalır. Gözcü dinlemeye başlamadan `headroom al` dönmez (en çok 1 sn), hemen biten komut kaçmaz.

**Bellek yüzünden sonlandı.** Sinyalle biten (SIGHUP, SIGINT, SIGABRT, SIGKILL, SIGTERM ya da 128 + bunlar) iş şu durumda bellek kaynaklı sayılır: bitişte ya da son 60 sn içinde bellek sıkışması vardı, ya da tepe ayak izi başlarkenki bütçeyi aştı, ya da (SIGKILL/SIGTERM/SIGABRT'de) tepe tahmini aştı. Sinyalsiz hata hiçbir zaman bellek sayılmaz. Günlüğe `bitis: bellek` ve gerekçe, imza geçmişine `bellek: true` yazılır; `--son` stderr'e olgu cümleleri basar (ne oldu, tepe ve şu anki yer, büyük heap'in sığmayacağı, kuyruğun ne yapacağı). "Hata kodda değil" yalnız işin tepesi makulken söylenir. İş kendisi şişti sayılırsa (`Bitis.kendisiSisti`): tahmin ölçüme ya da bildirime dayanıyorken (geçmiş = önceki koşuların tepesi × 1,2, `HEADROOM_BELLEK`, heap bayrağı) tepe tahminin 4 katını VE 4 GB fazlasını geçtiyse, ya da tahminden bağımsız olarak iş tek başına Mac'in RAM'ini aştıysa. Tahmin sınıf varsayılanıyken (iş ilk kez koşuyor) oran kullanılmaz: gerçek büyük iş de 2 GB'lık varsayılanı kat kat aşar (dene senaryo 19: ilk koşuda 9 GB). Bu durumda cümle "Bu iş kendisi şişti (tahmin X, tepe Y); hata büyük olasılıkla kodda (sonsuz döngü, sızıntı). Aynı komutu yeniden koşmak aynı sonucu verir." olur. 18 Kas 2026: 2 GB tahminli `swift test` sonsuz döngüde 46 GB'a çıktı, mesaj "hata kodda değil" dedi, ajan buna güvenip bekledi; oysa hata koddaydı. **Çıkış kodu değiştirilmez**: 137 gerçeğin kendisidir, başarıya ya da 75'e çevirmek gerçek bir hatayı gizler; ajanı doğru yöne mesaj çevirir.

**Şüpheli bitiş.** Çıkış kodu 0 ama iş bellek sıkışması sürerken (bitişte ya da son 60 sn içinde) bitti ve tepe ayak izi başlarkenki bütçeyi aştıysa bitiş `supheli` yazılır, başarı sayılmaz. 17 Kas 2026: `vue-tsc --noEmit 2>&1 | grep -v …` içinde vue-tsc SIGTERM ile öldü, `grep` 0 döndü, `$?` 0 oldu ve bitiş başarı diye yazılmıştı. `--son` stderr'e olgu cümleleri basar (sıkışmada bitti, tepe, bütçe, şu anki yer; tepe tahminin çok üstündeyse yukarıdaki "kendisi şişti" cümlesi; komut boru hattıysa çıkış kodunun son komuta ait olduğu; sonucun tamamlanmış sayılmadığı). Çıkış kodu ve kabuk anlamı değişmez (`pipefail` eklenmez). Sinyalsiz sıfırdan farklı kod yine `hata`dır. Şüpheli bitiş imza geçmişine bellek kaynaklı yazılır, yani soğuma sayacına girer: iş büyük olasılıkla bellek baskısında sonlandırıldı ve aynı koşullarda tekrarı aynı sıkışmayı üretir; ölçülen tepe de sonraki tahmini büyütür. Gözcünün ağaçta asıl aracın erken kaybolduğunu görmesi kanıt olarak eklenmedi (ağaçtaki süreçlerin kimliğini turlar arasında izlemek gerekir); yalnız bu ölçüt kullanılır. İstisna (20 Kas 2026): tepe aynı işin önceki koşularının olağan aralığındaysa (en az 2 önceki koşu; tepe ortancanın %85'inden az değil, en büyüğün 1,3 katından fazla değil) bitiş `basarili` yazılır ve soğumaya girmez. Sebep: `pnpm typecheck:native` gibi 16 GB'lık Mac'te ~12 GB kullanan iş tek başına koşup sıkışmayı kendisi üretiyor, her koşusu şüpheli yazılıyor ve soğuma yüzünden elle başlatma istiyordu. Yarıda kesilen iş genelde olağan tepesine ulaşmaz.

**Kaçak iş durdurulur.** Gözcü her turda (2 sn) işin ağaç ayak izini ölçer. Ayak izi Mac'in fiziksel kapasitesini (`kacakSiniri`; 0 = RAM × 1,5, bu Mac'te 24 GB) aşarsa işi durdurur: önce sahip kabuğun altındaki süreçlere SIGTERM (duraklatılmışsa ardından SIGCONT), 5 sn içinde bitmeyenlere SIGKILL. Kabuk sürdüğü için sarmanın sonundaki `--son $?` çalışır ve ajana olgu cümlelerini basar. 10 sn sonra ağaç hâlâ sınırın üstündeyse (şişen kabuğun kendisiyse) kabuk da aynı yolla durdurulur. Hedef listesi duraklatmanınkiyle aynıdır: açık Claude oturumlarının süreçleri, headroom'un kendisi ve pid 1 hiçbir zaman. Bitiş çıkış kodundan bağımsız olarak `kacak` yazılır; günlüğe ayrıca `kacak` olayı (`canliMB`, `sinirMB`), `bitti` satırına `kacakMB`, `kacakSiniriMB` gelir; bilette `kacak` kaydı durur. Çıkış kodu değiştirilmez (143 ya da 137). Kaçak koşunun tepesi imza geçmişine `kacak: true` ve `bellek` alanı olmadan yazılır: tahmine girmez, soğumaya girmez, aynı komut düzeltilip yeniden gelince varsayılan ya da öbür ölçümlerle normal sıraya girer. Tahmin ayrıca tepesi kapasiteyi aşan eski kayıtları da yok sayar ("Mac'e sığmayan N ölçüm sayılmadı"): fiziksel olarak mümkün olmayan ölçüm ihtiyaç değildir.

- **Sınırın altındaki hiçbir iş durdurulmaz**, tahmini ne kadar aşarsa aşsın, makine ne kadar kasarsa kassın (kullanıcının kararı: gerçek büyük iş yarıda kesilmez, yalnız Mac'e sığamayacak iş kesilir). Kasan makineyi sıkışma kapısı ve duraklatma yönetir.
- Neden RAM × 1,5: ayak izi (`ri_phys_footprint`) sıkıştırılmış ve swap'teki kısmı sıkıştırılmamış boyuyla sayar, yani RAM'i aşabilir. 16 GB'lık bu Mac'in swap'i olağan çalışmada 7–9 GB'tır; RAM + swap ≈ 24 GB'tır. Bu Mac'te ölçülmüş en büyük gerçek iş 11,8 GB'tır (17 Kas 2026'ya kadarki imza geçmişi; öbürleri 3,1 GB'ın altında), sınır bunun iki katı. Sistem ve açık uygulamalar da 6–8 GB tuttuğu için 24 GB'ı geçen iş tek başına RAM'in ve swap'in toplamını ister; böyle iş biter bitmez değil, Mac kilitlenene kadar şişer.
- 18 Kas 2026 olayı (A255, A257, A260): `swift test --filter …` içindeki bir testte sonsuz döngü vardı; ağaç ayak izi 2,5 dk içinde 46 GB'a çıktı. Gözcü ölçtü ama hiçbir şey yapmadı; Mac kilitlendi, işi sonunda Claude Code "bellek kritik" diye öldürdü. 46 GB tepe geçmişe yazıldı, aynı komut 55,6 GB tahminle "onay bekliyor"da kaldı ve test düzeltilse de kendiliğinden hiç başlamayacaktı. Bugün bu iş 24 GB'ı geçtiği turda (~1 dk) durdurulur.
- `--son` stderr mesajı: işin ağacı ne kadar sürede kaç GB'a çıktı, sınır ve RAM, "Bu iş kendisi şişti (…); hata büyük olasılıkla kodda", daha çok belleğin çözmeyeceği, kuyruğun bu ölçümü tahmine katmadığı ve sonraki denemeye ne ayıracağı.
- Kapatmak için `kacakDurdur: false`. Ölçüm gözcünün mevcut döngüsündedir; yeni süreç yoktur.

**Soğuma.** Aynı anahtar 10 dk içinde art arda 2 kez bellek yüzünden sonlandıysa sonraki deneme son bitişten 5 dk sonrasına kadar bekler (sert ret değil). Kullanıcı `headroom baslat <bilet|fiş>` ya da kuyruk ekranındaki "Soğumayı kaldır" ile bekletmeden sıraya koyar; bellek ve yer kurallarına yine uyulur.

**Çok büyük iş onay bekler.** Yalnız tahmini Mac'in fiziksel kapasitesini (`kapasiteMB`: RAM × 1,5, 16 GB'ta 24 GB; kaçak sınırıyla aynı) aşan iş "çok büyük"tür: kendiliğinden başlamaz, `nedenTuru: onay` ile bekler, arkasındaki işlerin önünü kesmez. Kullanıcı mavi "Başlat" düğmesine basarsa (İşler listesinde satırın sağında, işin ayrıntısında en üstte, genel bakışta başlığın yanında, menü panelinde satırda; soğumadaki iş için de aynı düğme) ya da `headroom baslat <fiş>` koşarsa iş kuyrukta başka iş koşmuyorken, sıkışma yokken tek başına başlar. Kapasiteye sığan büyük iş onay beklemez: kuyrukta yalnız kalınca ve bellek zorlanmıyorken kendiliğinden başlar. (19 Kas 2026'ya kadar odayı belirgin aşan her iş onay bekliyordu; 12 GB'lık `pnpm typecheck:native` onaylanınca Mac "sakin" kaldı, onay yalnız kullanıcıyı bekletiyordu.) `cokBuyukOran` / `cokBuyukFarkMB` kapasiteyi aşan iş için ek ölçüttür, ikisi de 0 ise onay hiç istenmez.

**Hafıza iki anahtarla tutulur.** Her bitişte tepe hem tam anahtara (kök + normalleştirilmiş birleşik komut) hem iş adı anahtarına (kök + `isAdi`, ör. `… :: ad: pnpm typecheck:native`) yazılır. Tahmin önce tam anahtara bakar, orada sayılır kayıt yoksa iş adına düşer; soğuma yalnız tam anahtara bakar. Sebep: Claude aynı ağır işi her seferinde başka bir satırla yazar (`> log; echo rc=$?; tail …`), 17–19 Kas 2026'da tam anahtar işlerin yalnız %10'unu tanıyordu, iş adıyla %79.

**Bu Mac'te koşmayan komutlar.** Ayarlar → Komutlar ya da `headroom kural ekle <komut> [--proje <klasör>] [--mesaj <metin>]`. Komut düz metindir, ek komutlarla aynı yoldan eşleşir (komut konumu; `env`, `timeout`, `npx`, `pnpm exec`, `xargs` sarmalayıcıları; `./node_modules/.bin/x` ve `node …/node_modules/x/…` biçimleri; tırnak içi sayılmaz). Proje verilirse kural yalnız o kökün altında geçerlidir; worktree'ler ana depoya bağlanır. Eşleşen komutta hook bilet açmaz; PreToolUse çıktısı (çıkış 0, neden Claude'a gösterilir):

```json
{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
  "permissionDecisionReason": "headroom: `vue-tsc` bu Mac'te koşmayacak şekilde ayarlı; komut başlatılmadı. Kullanıcının notu: …"}}
```

Günlüğe `reddedildi` olayı yazılır (`kural`, `mesaj`, iş adı, proje, oturum). Kuyruk kapalıyken kurallar da uygulanmaz. Varsayılan liste boştur.

**Duraklatma.** Koşan işin süreç ağacı (sahip kabuk ve torunları; açık Claude oturumlarının süreçleri, headroom'un kendisi ve pid 1 hiçbir zaman) SIGSTOP ile durdurulur, SIGCONT ile sürdürülür. Durdururken doğan çocuklar da yakalanır (liste büyümeyene kadar en çok 6 tur; duraklatılmışken her turda yeniler aranır). Duraklatmayı işin kendi gözcüsü yapar; her gözcü aynı saf kararı (`Duraklatma.karar`) verir ve yalnız kendi işininkini uygular.

- Elle: İşler ekranında "Duraklat" / "Devam ettir", ya da `headroom duraklat <fiş>`, `headroom devam <fiş>`. Elle duraklatılan iş kendiliğinden devam etmez.
- Kendiliğinden (varsayılan kapalı, `otomatikDuraklat`; gerçek koşulda kalibre edilene kadar isteğe bağlı): yalnız sıkıştı kademesinde ve o anki ölçüm de sıkıştıysa (en çok 5 sn eski; yapışkan kademe yetmez), ya da basınç kritikse. Sıkıştı `duraklatGecikme` (10 sn) sürmüşse ve duraklatılmamış en az iki kuyruk işi koşuyorsa adaylardan en son başlayanı duraklatılır. Aday: bu sürümün gözcüsüyle izlenen, `duraklatmaMuaf` (tarayıcı, VM) dışında bir sınıftan, arka planda koşan (`run_in_background`, `headroom kos`), son `tekrarBekleme` (5 dk) içinde devam ettirilmemiş iş. Tek koşan iş hiçbir zaman kendiliğinden duraklatılmaz; duraklatılmış iş kuyrukta duraklatılmamış başka iş kalmayınca hemen devam eder (`devam` nedeni `tekKaldi`), sıkışma sürse de. Zorlanıyor kademesinde duraklatma olmaz. Sıkışma sürerse `duraklatGecikme` arayla bir sonraki duraklatılır. Kademe sıkıştıdan inince duraklatılanlar `devamAraligi` (30 sn) arayla birer birer, en uzun duranı önce devam eder. Kendiliğinden devamdan sonra `tekrarBekleme` boyunca hiçbir iş kendiliğinden duraklatılmaz (devam edenin sayfaları geri okunurken sıkışma yeniden görünür; döngü olmasın). `enUzunDuraklatma` (10 dk) dolan iş sıkışma sürse de devam eder; aynı turda başka iş duraklatılmaz.
- Ön plandaki işler varsayılan olarak kendiliğinden duraklatılmaz: Claude'un Bash süresi duvar saatiyle işler, duran komut süresini doldurup sonlandırılabilir. Arka plan görevinde böyle süre yok. Duvar saati zaman aşımı olan testler (Playwright, vitest `testTimeout`) arka planda da duraklamadan etkilenebilir; bu yüzden yalnız sıkışmada ve en genç iş duraklatılır.
- Duraklatılmış iş sahipsiz kalmaz: gözcü SIGTERM/SIGHUP/SIGINT alınca, bilet silinince ya da başka sahibe geçince önce devam ettirir; kuyruk ya da kendiliğinden duraklatma kapatılınca devam eder; SIGKILL ile ölen gözcünün işini öbür gözcüler ve `temizle` (her `headroom al`, `headroom durum`, uygulama) devam ettirir. Durdurulan süreçler pid + başlangıç zamanıyla bilete yazılır; ağaçtan kopmuş (ebeveyni ölmüş) olanlar da sürdürülür. sira güncellenirse koşan eski gözcüler kendi işlerini yönetmeye devam eder; eski gözcülü iş duraklatılamaz.
- Duraklatılmış işin rezervi sayılmaya devam eder; iş `kosanlar` içinde `duraklatildi: true` ile görünür. Günlüğe `duraklatildi` (neden) ve `devam` (neden, süre) yazılır; `bitti` satırında `duraklatmaSayisi`, `duraklatmaSn`.
- Duraklatmadan önce önceliği düşürmek (`PRIO_DARWIN_BG`) eklenmedi: bellek tüketimini azaltmaz, thrashing'e çare değil.

**Sahipsiz bilet.** Hook bileti açtıktan sonra başka bir hook komutu reddederse hiçbir `headroom al` bileti sahiplenmez (fiş numarası yoktur). Böyle bilet yeri tutulan sayılmaz, ekranda ve `durum`'da görünmez, 60 sn sonra `sahipsiz/` klasörüne taşınır (1 sa durur); komut geç başlarsa `headroom al` bileti oradan geri alır.

**Kuyruk dışı işler.** Hook bir komutu kaçırsa da çalışma odası canlı ölçüldüğü için kaçak iş bütçeyi kendiliğinden daraltır. `headroom durum` biletsiz koşan bilinen ağır süreçleri (vue-tsc, tsc, vitest, eslint, playwright, go test, swift-build…) "kuyruk dışı" diye gösterir.

**Kuyruk dışı yakalama** (2 Ara 2026). Hook yalnız Claude'un yazdığı komut satırına bakar; listede olmayan bir test ya da bir aracın içinden açılan `xcodebuild` kuyruğa girmez. Bunun için yakalayıcı komutun adına değil, koşarken ne kadar işlemci yediğine bakar:
- Yakalayıcı ayrı bir süreçtir: `headroom yakala`, launchd ile (`~/Library/LaunchAgents/com.headroom.yakalayici.plist`, kurulum yükler). Uygulama kapalıyken de koşar; tek kopya koşar, 3 sn'de bir tur atar. Durumu `hr durum`'da "Kuyruk dışı yakalama: açık" satırıdır; günlüğü `~/.config/headroom/yakalayici.log`.
- Bir Claude Code oturumunun Bash aracının kabuğu (`claude` sürecinin doğrudan çocuğu olan zsh/bash/sh) hiçbir biletin ağacında değilse ve ağacı son 20 sn'de ortalama 1,5 çekirdekten fazla yiyorsa (son tur da eşiğin üstündeyse) bilet açılır: koşuyor, `yakalandi: true`, sahibi kabuk, sırası yakalandığı an. Günlüğe `yakalandi` yazılır. 20 sn'den kısa patlamalar hiç değerlendirilmez.
- Kapsam dışı: Claude'un açmadığı her şey (Docker/OrbStack, git'in kendi işleri, macOS, terminalde elle ya da `nohup` ile launchd altına bırakılmış işler) ve Claude'un MCP sunucuları (kabuk değiller). Bunlara bilet açılmaz, sinyal gitmez.
- Yakalanan işe hook'tan gelen işle aynı gözcü bağlanır (`headroom gozcu`): ölçer, bitince bileti kapatır, tepe bellek ve çekirdek `bellek-gecmisi.json`'a yazılır; aynı komut sonra hook'tan gelirse tahminle gelir. Bellek tahmini geçmişten ya da yakalandığı andaki ayak izinden, çekirdek tahmini ölçülen ortalamadan.
- Yakalanan iş yeni işlerin yer hesabında koşan iş gibi sayılır (sayı sınırı, bellek ve çekirdek defteri).
- Duraklatma (`yakalaDuraklat`, varsayılan açık; `otomatikDuraklat`'tan bağımsız): Mac kasıyorsa (1 dk yük ortalaması çekirdek sayısının 1,5 katını geçti, `hr durum`'un "Mac kasıyor" eşiği) ve kuyrukta ondan önce gelen bir iş bekliyorsa yakalanan iş duraklatılır (neden `kuyrukDisi`; ekranda "kuyruk dışı yakalandı, sırada"). Aynı iş, soğuma ya da onay yüzünden bekleyen iş sayılmaz. Duraklatılmışken yer tutmaz (belleği bellek defterinde kalır), öndeki iş başlayabilir. Mac kasmayınca ya da önünde bekleyen kalmayınca devam eder (`sakinlesti`); `enUzunDuraklatma` dolunca zorla devam eder (`sureDoldu`), sonra `tekrarBekleme` boyunca yeniden duraklatılmaz.
- Ayar: `yakala` (varsayılan açık) kapatılırsa yakalayıcı bilet açmaz.

## Komutlar

```
headroom durum [--json]    makine, bellek bütçesi, sıkışma, kuyruk ve kuyruk dışı işler
headroom olc               işlemci, bellek, fan ve sıcaklığın ham ölçüleri
headroom kos -- <komut>    komutu kuyruktan geçirip koşar (hook dışı kullanım)
headroom tahmin -- <komut> komutun sınıfı, bellek tahmini ve geçmiş anahtarı
headroom iptal <bilet>     bekleyen bileti iptal eder
headroom one-al <bilet>    bekleyen bileti öne alır
headroom baslat <bilet>    soğumayı kaldırır, çok büyük işi onaylar (bilet kimliği ya da fiş)
headroom duraklat <fiş>    koşan işin süreç ağacını duraklatır; headroom devam <fiş> sürdürür
headroom kural [listele|ekle|sil] [--json]  bu Mac'te koşmayan komutlar
headroom projeler [--json] klasör kökü başına bellek ayak izi (yan etkisiz)
headroom yakala [--tek]    (launchd) kuyruk dışı ağır işleri yük ölçümüyle yakalar
```

## Dış sözleşme

Başka araçlar headroom'u yalnız komut satırından kullanır. Aşağıdaki alanlar kararlıdır: adları ve anlamları değişmez; yeni alan eklenebilir, ad ya da anlam değişirse `surum` artar.

`headroom durum --json` (`surum` 5; 3'te `kosanlar` duraklatılmış işleri de içerir, `nedenTuru` `onay` değerini alabilir; 4'te iki kademeli kapı: `sikisma.kademe`, `nedenTuru` `zorlaniyor` ve `zorlanmaBuyuk`; 5'te biletlerde ve `kuyrukDisi` satırlarında `kok`):

| Alan | Anlamı |
|---|---|
| `surum` | şema sürümü |
| `etkin`, `kapiAcik`, `neden` | kuyruk açık mı, makine kapısı açık mı, kapalıysa nedeni |
| `islemci`, `islemciKullanici`, `islemciSistem`, `bellekDolu`, `basinc`, `yuk1` | makine ölçüleri |
| `bellek` | `ramMB`, `odaMB`, `tavanMB`, `butceMB`, `rezervMB`, `bosMB`, `swapMB` |
| `sikisma` | `sikisiyor` (yalnız sıkıştı kademesi, eskisi gibi), `olculdu`, `aciklama`, `esik`, `hizlar` (`swapin`, `swapout`, `decomp`, `comp`, `pencere`), `baslangic` (sıkıştının başlangıcı), `sakinSiden` (sıkıştıdan iniş sayacı) |
| `sikisma.kademe` | 4: `sakin` \| `zorlaniyor` \| `sikisti` (kritik basınç da `sikisti`); ekrandaki Sakin / Zorlanıyor / Sıkıştı ile aynı kaynak |
| `sikisma.anlik`, `sikisma.kalan` | 4: son ölçümün kendi kademesi; kademenin inmesine kalan sn |
| `sikisma.zorlanmaBaslangic`, `sikisma.zorlanmaSakinSiden` | 4: zorlanıyor (ya da üstü) kademesinin başlangıcı, sakine iniş sayacı |
| `sikisma.esik` | `swapinKapat`, `decompKapat` (zorlanıyor), `agirSwapin`, `agirSwapout`, `agirDecomp` (sıkıştı), `zorlanmaEnBuyukMB`, `sakinSure`; `swapinAc`, `decompAc` (eski, karar vermez) |
| `kosanlar`, `bekleyenler`, `rezerveler` | bilet dizileri (aşağıda) |
| `kuyrukDisi` | `pid`, `ad`, `komut`, `bellekMB`, `sure`, `kok` (5: sürecin klasöründen; kök yoksa yazılmaz) |
| `duraklatilan`, `retKuraliSayisi` | duraklatılmış koşan iş sayısı, ret kuralı sayısı (3) |

Bilet: `id`, `fis`, `gise`, `sinif`, `oturum` (kısa oturum adı), `komut` (ham komutun ilk satırı), `durum`, `bekleme`, `kosma`, `tahminMB`, `tahminKaynak`, `tahminAciklama`, `rezervMB`, `canliMB`, `tepeMB`, `gozcuPid`, `neden`, `nedenTuru` (`ayniIs`, `soguma`, `onay`, `bellek`, `buyukIs`, `sikisma`, `zorlaniyor`, `zorlanmaBuyuk`, …), `yer`, `sogumaSonu`, `anahtar`; işin kimliği: `oturumKimlik`, `oturumBasligi` (kısaltılmamış), `oturumBaslikKaynagi` (`ad`, `ozelBaslik`, `aiBaslik`, `turetilmis`), `ajan`, `transcript`, `oturumPid`, `tty`, `isAdi` ("swift build", "vue-tsc"), `proje`; 5: `kok` (çalışma kökü: komuttaki son `cd`, yoksa oturumun klasörü; git ana depo kökü, worktree'ler ana depoya bağlanır; `projeler --json`'daki `kok` ile aynı fonksiyondan gelir, depo dışıysa yazılmaz). Boş alan yazılmaz. Sürüm 3 ekleri: `arkaPlan`, `onay` (kullanıcı onayladı), `duraklatildi` (koşanlarda), `duraklatma` (`baslangic`, `neden`: `elle` | `sikisma`, `sure`, `surecSayisi`), `duraklatmaSayisi`, `duraklatmaSn`. 18 Kas 2026 eki: `kacak` (`zaman`, `canliMB`, `sinirMB`; gözcü işi kaçak diye durdurdu). 2 Ara 2026 eki: `yakalandi` (kuyruk dışı yakalandı), `duraklatma.neden` yeni değer `kuyrukDisi`; üstte `yakalayici` (`açık` | `ayarda kapalı` | `koşmuyor`).

`headroom projeler --json [--taze]` (`surum` 2): `zaman`, `projeler[]`: `kok` (git ana depo kökü), `ad`, `toplamMB`, `surecSayisi`, `oturumlar` (Claude oturum adları), `oturumAyrinti[]` (2: `ad`, `mb`; oturumun süreç ağacının toplam ayak izi, büyükten küçüğe), `kuyrukIsleri` (fişler), `enBuyukler[]` (`pid`, `ad`, `mb`, `komut`; kök başına en çok 5, 2'den beri). Süreç kendi klasörünün köküne, kökü yoksa en yakın atasınınkine yazılır. Çıktı `~/.config/headroom/projeler-onbellek.json` içinde 4 sn tutulur: ardışık çağrılar anında döner, `zaman` hesaplandığı andır; başka bir `headroom` hesaplıyorsa beklenmeden en çok 5 dk eski sonuç döner. `--taze` önbelleği atlar.

Günlük (`gunluk.jsonl`) `bitti` satırı: `cikis`, `sinyal`, `bitis` (`basarili`, `hata`, `sinyal`, `bellek`, `bilinmiyor`; Faz 3: `supheli`; 18 Kas 2026: `kacak`), `bellekNeden`, `butceMB` ve işin kimliği alanları (`basladi`'da da); Faz 3'te `duraklatmaSayisi`, `duraklatmaSn`; kaçakta `kacakMB`, `kacakSiniriMB`. Yeni olaylar: `kacak` (`canliMB`, `sinirMB`, `tahminMB`; kabuk da durdurulduysa `kabukDahil`), `reddedildi` (`kural`, `mesaj`, `kuralKoku`), `duraklatildi` (`neden`, `surecSayisi`), `devam` (`neden`: `elle`, `sakinlesti`, `sureDoldu`, `kapatildi`, `gozcuYok`, `tekKaldi`; `duraklatmaNeden`, `sure`). 2 Ara 2026: `yakalandi` (`cekirdek` yakalandığı penceredeki ortalama, `canliMB`, `tahminMB`, `tahminKaynak`, `kosmaSn` yakalanana kadar koştuğu süre); `duraklatildi`/`devam` `neden`/`duraklatmaNeden` `kuyrukDisi` olabilir. `olcum.jsonl` satırı: `zaman`, `swapin`, `swapout`, `decomp`, `comp`, `pencere`, `sikisma` (sıkıştı kademesi; sürüm 1 satırlarında tek kademeli kapı), `kademe`, `anlik`, `odaMB`, `basinc`, `kullanici`, `sistem`.

`headroom kural --json` (`surum` 1): `kurallar[]`: `no`, `komut`, `kok`, `mesaj`.

## Ayarlar

`~/.config/headroom/ayarlar.json` ya da Ayarlar penceresi (⌘,). Eksik alan varsayılanı alır. Dosya `surum` taşır (2); sürümsüz (1) dosya okunurken eski uygulamanın yazdığı eski varsayılanlar yenisine taşınır, elle verilen değer kalır: `decompKapat` 150 000 → 80 000, `sakinSure` 30 → 15. `otomatikDuraklat` taşınmaz (dosyada yazılı değer kalır; eksikse false).

| Alan | Varsayılan | Anlamı |
|---|---|---|
| `etkin` | true | Kapalıysa hook hiçbir komuta dokunmaz |
| `sinirlar` | agir 2, tarayici 1, vm 1 | Tür başına gişe sayısı |
| `toplam` | 3 | Aynı anda çalışan gişe sayısı |
| `islemciEsigi` | 90 | İşlemcinin kullanıcı payı (%) buna ulaşınca yeni iş başlamaz |
| `bellekEsigi` | 90 | Eski bellek yüzdesi sınırı; artık karar vermez, ekranda da yok |
| `bellekTavani` | 0 | Kuyruk işlerinin bellek tavanı (MB); 0 = tavan yok (20 Kas 2026'ya kadar RAM'in yarısıydı). Bütçe = canlı oda + koşanların canlı ayak izi; boş yer = bütçe − koşanların max(tahmin, ayak izi) |
| `sinifBellek` | agir 2048, tarayici 1536, vm 4096 | Geçmişi olmayan işin tahmini (MB) |
| `gecmisCarpani` | 1.2 | Geçmiş tepe ayak izinin çarpanı |
| `swapinKapat` / `decompKapat` | 2500 / 80000 | Zorlanıyor (hafif) kademesi: swapin YA DA decompress bunu geçerse (sayfa/sn) |
| `agirSwapin` / `agirSwapout` / `agirDecomp` | 4000 / 2000 / 100000 | Sıkıştı (ağır) kademesi: (swapin VE swapout) YA DA decompress bunu geçerse |
| `zorlanmaEnBuyukMB` | 2048 | Zorlanıyor kademesinde başlayabilecek işin en büyük tahmini (MB) |
| `swapinAc` / `decompAc` | 1250 / 75000 | Eski tek kademeli kapının açılma eşikleri; sürüm 2'den beri karar vermez, okunur ve yazılır |
| `sakinSure` | 15 | Ölçümler kademenin altına indikten sonra kademenin inmesi için geçmesi gereken sn |
| `hizPenceresi` | 10 | Hızların ortalandığı pencere (sn) |
| `buyukIsOnceligi` | 600 | Belleğe sığmadan bu kadar bekleyen iş arkasındakilerin önünü keser (sn) |
| `fanKipi` | oto | oto, sessiz, dengeli, tam, elle |
| `fanDevirleri` | {} | `sessiz`, `dengeli`, `tam`, `elle` (devir/dk); boş alan varsayılanı alır |
| `ekKomutlar` | {} | Tür başına kullanıcının eklediği komutlar, düz metin: `{"agir": ["deno test"]}` |
| `ekDesenler` | {} | Tür başına ek regex (ileri kullanım) |
| `onBekleme` | 45 | Ön plandaki komutun sırada bekleme süresi (sn) |
| `acKalma` | 300 | Aç kalma koruması (sn) |
| `rezerve` | 900 | Ayrılan biletin yerinin tutulma süresi (sn) |
| `aralik` | 5 | İki başlatma arasındaki süre (sn) |
| `sogumaSayisi` / `sogumaPenceresi` / `sogumaSuresi` | 2 / 600 / 300 | Soğuma: pencerede bu kadar bellek kaynaklı bitiş, bekleme süresi (sn); süre 0 = kapalı |
| `sahipsizSure` | 60 | Sahiplenilmemiş biletin kaldırılma süresi (sn) |
| `cikisYakala` | true | Sarmanın sonuna `headroom al <bilet> --son $?` ekler; kapalıysa kodu yalnız gözcü yakalar, mesaj basılmaz |

| `cokBuyukOran` / `cokBuyukFarkMB` | 1.25 / 1536 | Mac kapasitesini aşan işte ek onay ölçütü (oda × oran YA DA oda + fark); ikisi 0 = onay hiç istenmez |
| `retKurallari` | [] | Bu Mac'te koşmayan komutlar: `[{"komut": "vue-tsc", "kok": "/yol/proje", "mesaj": "…"}]` |
| `otomatikDuraklat` | false | Sıkıştı kademesinde (taze ölçümle) en son başlayan arka plan işini duraklatır |
| `duraklatmaMuaf` | ["tarayici", "vm"] | Kendiliğinden duraklatılmayan sınıflar (duvar saatine duyarlı) |
| `surum` | 2 | Ayar dosyasının biçimi |
| `duraklatGecikme` | 10 | Sıkışma bu kadar sürünce (ve iki duraklatma arasında) beklenen sn |
| `devamAraligi` | 30 | Sıkışma geçince duraklatılanların birer birer devam aralığı (sn) |
| `tekrarBekleme` | 300 | Kendiliğinden devamdan sonra kendiliğinden duraklatma yapılmayan süre (sn) |
| `enUzunDuraklatma` | 600 | Kendiliğinden duraklatılan iş en çok bu kadar durur (sn); 0 = sınırsız |
| `onPlanDuraklat` | false | Ön planda koşan işler de kendiliğinden duraklatılsın |
| `kacakDurdur` | true | Ağaç ayak izi Mac'in kapasitesini aşan işi gözcü durdurur (kaçak iş) |
| `kacakSiniri` | 0 | Mac'in fiziksel kapasitesi (MB); 0 = RAM × 1,5 (16 GB'da 24 GB). Kaçak sınırı ve tahminde yok sayılan geçmiş ölçümlerin sınırı |

`~/.config/headroom/gunluk.jsonl` her işin ne kadar beklediğini ve ne kadar sürdüğünü tutar; Geçmiş sekmesi bunu okur.

## Ölçüler

- **İşlemci**: çekirdek sayaçlarının iki okuma arasındaki farkı (`host_processor_info`). Kısa sıçramalar yumuşatılır.
- **Bellek doluluğu**: uygulamalar + sistemin kilitlediği + sıkıştırılmış (Etkinlik Monitörü'ndeki "Kullanılan Bellek"). Yalnız gösterim.
- **Çalışma odası**: active + inactive + free + speculative sayfa (`host_statistics64`); `kern.memorystatus_level × RAM` ile aynı sayı (17 Kas 2026'da bu makinede sağlandı: %37 ↔ 5,8 GB).
- **İşin ayak izi**: `proc_pid_rusage` → `ri_phys_footprint`, ağaçtaki bütün süreçlerin toplamı. Swap'e itilmiş kısım dahildir; RSS değildir.
- **Basınç**: `kern.memorystatus_vm_pressure_level` (1/2/4). Bu makinede olağan değer 2; yalnız 4 (kritik) kapıyı kapatır.
- **Fan ve sıcaklık**: SMC'den okunur (`F0Ac`, `F0Mn`, `F0Mx`; sıcaklık için okunabilen işlemci anahtarlarının en yükseği).

## Fan

Okumak serbesttir, yazmak yönetici yetkisi ister. `headroom-fan` yalnız şunları yapar: `oto` (fanı Mac'e geri verir), `rpm <devir>` (fanın en az–en çok aralığına sıkıştırarak sabitler) ve `surum` (sürümünü basar; SMC'ye dokunmaz).

`rpm` yazdıktan sonra kipin tuttuğunu 200 ms'de bir geri okuyarak doğrular (`FanDogrulama`, saf ve testli): SMC yazmayı kendi döngüsünde uygular, hemen sonraki okuma eski değeri gösterebilir. `F0Md` elle ve `F0Tg` hedefte (ya da `F0Ac` hedefe gelmiş) ise tuttu sayılır; saniyede bir yeniden yazılır, en çok 8 sn beklenir. Tutmazsa fan Otomatik'e geri verilir ve hata döner. `Ftst` (test kipi) olan modellerde ikinci yazmadan itibaren açılır; M2 / macOS 27'de bu anahtar yoktur. Eski yardımcı (sürüm 1) tek okumayla karar verdiği için fan elle kipe geçtiği halde "elle kipine geçmedi" diyebiliyordu; uygulama eski yardımcıyı `surum` ile tanır (eski ad `sira-fan` her zaman eskidir) ve "Yardımcıyı güncelle" gösterir.

Kipler: Otomatik, Sessiz, Dengeli, Tam güç, Elle. Hazır seviyelerin devri Ayarlar → Fan'da değişir (`fanDevirleri`; boşsa Sessiz en az, Dengeli aralığın %38'i, Tam güç en çok). Genel bakıştaki ve menü panelindeki sürgü bırakılınca kip Elle olur ve o devir uygulanır. Uygulama:

- Sessiz, Dengeli ve Elle kipindeyken sıcaklık 90 °C'yi geçerse fanı otomatiğe alır (Tam güç'e uygulanmaz).
- Kipi korur: elle bir kip seçiliyken fan kendiliğinden otomatiğe dönerse en çok 30 sn'de bir yeniden uygular; art arda 3 denemede tutmazsa durur ve bunu gösterir (`FanKoruma`, saf ve testli).
- Çıkarken fanı otomatiğe alır; açılışta seçili kipi yeniden uygular. `--resim` ile çizerken yardımcıyı hiç çağırmaz.

Uygulama çökerse fan elle kipinde kalabilir; `headroom-fan oto` ya da uygulamayı yeniden açıp Otomatik'i seçmek düzeltir. Kaldırmak için: `sudo rm /usr/local/libexec/headroom-fan` (eski adla kurulduysa `/usr/local/libexec/sira-fan`).

## Kurulum

```
scripts/build.sh --install
```

Hook, `~/.claude/settings.json` içinde PreToolUse altında durur:

```json
{ "matcher": "Bash", "hooks": [{ "type": "command",
  "command": "[ -x \"$HOME/.local/bin/headroom\" ] && \"$HOME/.local/bin/headroom\" kanca || true", "timeout": 10 }] }
```

Sarılmış komut izin sorusu çıkarmasın diye izin listesinde `Bash(/Users/<kullanıcı>/.local/bin/headroom al:*)` bulunur (yol, hook'un yazdığı yolla birebir aynıdır).

Hook her hata durumunda sessiz kalır, komut olduğu gibi koşar. Hook yolu kilit, ölçüm ve bekleme içermez (bilet tek atomik dosya yazımı; numara, oturum adı ve tahmin `headroom al`'da). Makine kasılmışken süreç başlatma bile yavaşladığı için `timeout` 30 önerilir. Girişte başlatmak için menü çubuğundaki simgeye sağ tıkla.

## Eski ad (Sıra)

Araç önce `sira` adıyla kullanıldı. Geçişte bozulmasın diye eski adlar okunmaya devam eder:

- `~/.local/bin/sira` ve `~/.local/bin/hr`, `headroom`'a giden bağdır. İkili hangi adla çağrılırsa çağrılsın aynı çalışır; hook yeni sarmayı her zaman `headroom` yoluyla yazar. Geçişten önce açılmış kabuklardaki `…/sira al <bilet> … --son $?` sarması aynen biter.
- Zaten sarılı komut tanıma `headroom`, `hr` ve `sira` adlarının üçünü de tanır (`hr kos -- …` yeniden sarılmaz).
- Ortam değişkenleri `HEADROOM_` önekiyle okunur, yoksa eski `SIRA_` öneki: `HEADROOM_DIZIN`/`SIRA_DIZIN`, `HEADROOM_SAHTE_*`/`SIRA_SAHTE_*`, `HEADROOM_SINYAL_YOK`, `HEADROOM_DIS_ENAZ_MB`. Komuttaki bellek bildirimi `HEADROOM_BELLEK=` ya da `SIRA_BELLEK=`.
- Ayar klasörü: ortam değişkeni → `~/.config/headroom` → (yalnız o yoksa) `~/.config/sira` → yoksa `~/.config/headroom` oluşturulur. İkili klasörü taşımaz; `scripts/build.sh --install` (`scripts/kur.sh`) `~/.config/sira` gerçek klasörse onu `~/.config/headroom` yapar ve eski yola ona giden bir bağ bırakır. İkinci koşuda bir şey yapmaz.
- Fan yardımcısı: önce `/usr/local/libexec/headroom-fan`, yoksa `/usr/local/libexec/sira-fan`.

## Test

```
swift test -j 3        # karar ve sınıflandırma birim testleri
scripts/dene.sh        # geçici klasörde uçtan uca deneme (Faz 2 ve 3 dahil), gerçek kuyruğa dokunmaz; sinyal yalnız kendi deneme süreçlerine
# Bir ekranı pencere açmadan resme çizer (genel, isler, gecmis, gecmis-tum, ayarlar-genel|sinirlar|komutlar|fan, menu).
# --ornek dolu|bos|sikisma|kapali|onay|duraklatma|zorlaniyor uydurma veriyle çizer, gerçek kuyruğa dokunmaz; --boyut 1040x640 pencere boyu.
# --ornek verilmezse HEADROOM_DIZIN klasörünü okur VE ona yazar: gerçek veriyle bakmak için ~/.config/headroom'un kopyasını ver.
.build/debug/HeadroomApp --resim /tmp/ekran.png --ekran isler --ornek dolu
scripts/ekran-cek.sh /tmp/ekranlar   # bütün ekranlar, bütün haller ve en küçük boy
```

## Sınırları

- Kuyruk yalnız komutları yönetir; açık duran oturumlara ve uygulamalara karışmaz.
- Sınıflandırma tırnak içine bakmaz: `bash -c "go test ./..."` yakalanmaz.
- Sarmalayıcının arkasındaki komut tanınır: `env A=1 go test`, `timeout 600 node betik.mjs`, `… | xargs pnpm exec eslint`, `nice -n 10 …` (15 Kas 2026'da eklendi; iki günde 33 ağır iş bu yüzden sıraya girmeden koşmuştu).
- Tarayıcı açan betik, betiğin kendisinde ya da bir kademe yerel import'unda `playwright`/`puppeteer` geçiyorsa tanınır.
- Uzun süren iki ağır iş gişeleri tutarsa üçüncüsü onlar bitene kadar bekler; gişe sayısı Ayarlar > Sınırlar'dan artırılır.
