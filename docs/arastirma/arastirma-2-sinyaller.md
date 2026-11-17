# sira: doğru sinyaller ve mekanizmalar (araştırma 2)

Tarih: 17 Kas 2026. Makine: M2 (T8112), 4 hızlı + 4 tasarruflu çekirdek, 16 GB, macOS 27.0.1 (xnu-13432.1.9), sayfa 16 KB.

Kaynak etiketleri:

- **[makine]** bu makinede komutla doğruladım (sudo yok).
- **[kaynak]** kaynak kodda okudum. XNU için `apple-oss-distributions/xnu` deposunun `main` dalı okundu; bu makinedeki çekirdek (xnu-13432) ile birebir aynı olmayabilir, fark gördüğüm yeri yazdım.
- **[doküman]** / **[blog]** resmi doküman ya da blog yazısı, bu oturumda açıp okudum.
- **[hafıza]** bildiğim ama bu oturumda açıp doğrulamadığım bilgi.
- **[doğrulanmadı]** emin değilim.

İndirdiğim kaynak dosyaları: `/private/tmp/claude-501/-Users-omerfarukgezer/afd6fa60-5025-4c01-a7f0-a7d40c8e307a/scratchpad/arastirma-2/xnu/` ve `.../arastirma-2/linux/`.

---

## 0. Araştırma sırasında makinenin hali (canlı ölçüm)

Araştırma boyunca makine zaten thrashing'deydi; bu yüzden aşağıdaki sayılar "thrashing böyle görünür" örneğidir. Sakin halin taban değerlerini ölçemedim.

| Ölçü | Değer | Not |
|---|---|---|
| `kern.memorystatus_vm_pressure_level` | 2 (warning) | critical (4) DEĞİL |
| `kern.memorystatus_level` | 28–30 | "boş yüzde" diye anılır, aslında değil (bkz. 1.2) |
| yük ortalaması (1 dk) | 251 → 30 | |
| sys CPU | %55,6 | `top -l 1` |
| boş sayfa | ~3 500–4 500 (≈ 60 MB) | `kern.vm_page_free_target` = 4000 |
| decompression | 60 000–107 000 sayfa/sn | `vm_stat -c 4 3` |
| compression | 58 000–123 000 sayfa/sn | |
| swapin | 3 900–18 100 sayfa/sn (64–297 MB/sn) | |
| swapout | 8 500–24 600 sayfa/sn (139–402 MB/sn) | |
| pagein (dosya) | 3 500–26 400 sayfa/sn | |
| swap | 15,1–15,7 GB kullanılan, 16–17 dosya × 1 GB | |
| sıkıştırıcı | 6,7–7,0 GB RAM tutuyor | |
| wired | 4,1 GB | |

Toplam anonim bellek talebi **[makine]**: RAM'deki anonim 193 433 sayfa + sıkıştırıcı deposundaki 2 884 703 sayfa (`vm.compressor.pages_compressed`) = 3 078 136 sayfa ≈ **47 GiB**. 16 GiB makinede bu **2,9 kat** taahhüt demek. Deponun 868 031 sayfası RAM'de (13,2 GiB veri 6,7 GiB yer tutuyor, oran ≈ 1,97), 1 896 034 sayfası swap'te (28,9 GiB veri 15,1 GiB yer tutuyor).

`top` çıktısı: 21 günde diske 8 836 GB yazılmış (günde ~420 GB). Swap fırtınası SSD ömrünü de yiyor.

---

## 1. macOS'te bellek sağlığını ölçmek

### 1.1 Basınç seviyesi nasıl hesaplanıyor

Sysctl: `kern.memorystatus_vm_pressure_level` (Int32). Değerler: 1 = normal, 2 = warning, 4 = critical. **[makine]** sudo'suz okunuyor. **[kaynak]** `bsd/kern/kern_memorystatus_notify.c`: yetki kontrolü yalnız macOS dışındaki hedeflerde var (`#if !XNU_TARGET_OS_OSX` → `PRIV_VM_PRESSURE`). Sysctl `CTLFLAG_MASKED` olduğu için `sysctl -a` listesinde görünmez, adıyla sorulunca gelir.

Hesap **[kaynak]** `osfmk/vm/vm_pageout.c` (`vm_pressure_response`, `VM_PRESSURE_*` fonksiyonları), `osfmk/vm/vm_page.h`, `osfmk/vm/vm_compressor_xnu.h`, `osfmk/vm/vm_compressor.c`:

```
AVAILABLE_NON_COMPRESSED_MEMORY (ANCM) = active + inactive + free + speculative
AVAILABLE_MEMORY (AM)                  = ANCM + sıkıştırıcının tuttuğu sayfa

3 GB'tan büyük Mac'te bölenler: minorcompact 20, majorcompact 25, unthrottle 35, catchup 50
COMPACT_THRESHOLD   = AM*10/20 = AM'nin %50'si
SWAP_THRESHOLD      = AM*10/25 = %40     (altına inince sıkıştırıcı swap'e yazmaya başlar)
UNTHROTTLE_THRESHOLD= AM*10/35 = %28,6
HARD_THROTTLE       = AM*9/50  = %18

normal  → warning : ANCM < %50 AM
warning → critical: sıkıştırıcı yeri bitmek üzere  YA DA  ANCM < 1,2 × %28,6 = %34,3 AM
warning → normal  : ANCM > 1,2 × %50 = %60 AM
critical→ warning : ANCM > 1,4 × %28,6 = %40 AM
```

Sadeleşmiş hali: C = sıkıştırıcının RAM'de tuttuğu yer olsun. C > ANCM olunca warning, C > 1,92 × ANCM olunca critical, C < 0,67 × ANCM olunca yeniden normal. Histerezis çekirdeğin içinde var.

**[makine]** Sağlaması: ANCM = 155 328 + 145 317 + 3 832 + 8 722 = 313 199 sayfa (4,78 GB), C = 443 453 sayfa (6,77 GB). 313 199 < %50 × 756 652 → warning. Critical eşiği 259 424 sayfa; makine critical'a ~0,8 GB uzakta.

**Sonuç:** seviye yalnız "sıkıştırıcı ne kadar şişti" oranına bakar. Hız (saniyede kaç sayfa gidip geliyor) hesaba girmez. Bu makine olağan halinde de büyük ihtimalle hep 2'de duruyor (sakin halde ölçemedim, **[doğrulanmadı]**). Yani 2 ayırt edici değil; 4 ise "kesin dur" işareti. Bugünkü arıza boyunca seviye 2 idi.

"Sıkıştırıcı yeri bitmek üzere" **[kaynak]**: `vm_compressor_low_on_space()` = sıkıştırılmış sayfa ya da segment sayısı sınırın %98'ini geçti. **[makine]** `vm.compressor.segment.total` 370 492 / `vm.compressor.segment.limit` 838 860 (%44); `vm.compressor.pages_compressed` 2,88 M / `vm.compressor.pages_compressed_limit` 13,4 M (%21). Bu oran %98'e varınca çekirdek "uygulama belleği bitti" yoluna girer.

Olay olarak dinlemek: `DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical])`. Apple DTS de bunu öneriyor, `vm.memory_pressure` ve `kern.memorystatus_level` için "aradığın bu değil" diyor **[doküman]** https://developer.apple.com/forums/thread/802656. sira'da daemon olmadığı için `sira al` bekleme döngüsünde sysctl'i yoklamak yeterli; Sıra.app olay kaynağını kullanabilir.

### 1.2 `kern.memorystatus_level` ve `memory_pressure` komutu

**[kaynak]** `vm_pressure_response()`: `memorystatus_level = available_memory * 100 / toplam_sayfa`. macOS'te `available_memory` = ANCM (`vm_pageout.c`: `memorystatus_update_available_page_count(AVAILABLE_NON_COMPRESSED_MEMORY)`, `#if !CONFIG_JETSAM`).

**[makine]** 313 199 / 1 048 576 = %29,9 → sysctl 30 gösterdi. `memory_pressure` komutunun "System-wide memory free percentage: 30%" satırı da aynı sayı (**[kaynak]** `system_cmds/memory_pressure/memory_pressure.c`).

Yani bu "boş bellek" değil: active ve inactive sayfalar da içinde. Doğru adı "sıkıştırılmamış, wired olmayan RAM payı". Thrashing sırasında %30 görünmesi bundan. Tek başına karar için kullanılmaz ama "çalışma odası" (bayt olarak ANCM) hesabında işe yarar.

### 1.3 Activity Monitor'ün grafiği

Apple formülü yayımlamıyor. Renk büyük ihtimalle `memorystatus_vm_pressure_level` (yeşil/sarı/kırmızı), yükseklik `100 − kern.memorystatus_level` diye anlatılır: **[doğrulanmadı]** (topluluk iddiası; MenuMeters'da grafikle birebir tutmadığını söyleyen var: https://github.com/yujitach/MenuMeters/issues/47).

### 1.4 `vm.memory_pressure`, `vm.page_free_wanted`

- `vm.memory_pressure` **[kaynak]** `vm_pageout.c` `record_memory_pressure()`: son bir saniyede pageout taramasının boşalttığı sayfa sayısı. Düşük seviye bir sayaç, "basınç" değil.
- `vm.page_free_wanted` **[kaynak]** `mach_vm_ctl_page_free_wanted()`: `free_target − free_count`. Bekleyen thread sayısı DEĞİL. **[makine]** 102 + 3898 = 4000, 442 + 3558 = 4000. macOS boş sayfayı zaten hedefin hemen üstünde tuttuğu için zayıf bir işaret.

### 1.5 Hız sayaçları (asıl thrashing sinyali)

`host_statistics64(HOST_VM_INFO64)` → `vm_statistics64` alanları (**[kaynak]** `osfmk/mach/vm_statistics.h`), hepsi açılıştan beri toplam, sudo gerekmez, sira `Makine.swift` bu çağrıyı zaten yapıyor:

- `decompressions`, `compressions`: sıkıştırıcıdan çıkan/giren sayfa.
- `swapins`, `swapouts`: swap dosyasından okunan/yazılan sayfa (**[kaynak]** `vm_compressor_backing_store.c`: segment boyutu `>> PAGE_SHIFT` eklenir, yani birim sayfa).
- `pageins`: dosyadan okunan sayfa. `pageouts`: dosyaya yazılan kirli sayfa.
- `compressor_page_count`: sıkıştırıcının RAM'de tuttuğu sayfa.
- `total_uncompressed_pages_in_compressor`: **[makine]** bu çekirdekte RAM'deki sıkıştırılmış veriyi sayıyor (868 006 ≈ `vm.compressor.pages_compressed_incore` 868 031). `main` dalındaki kod `c_segment_pages_compressed` yazıyor; makine farklı davranıyor. Swap'tekiler için `vm.compressor.pages_swapped` (ya da `swapped_count`) okunmalı.

İki okuma arasındaki fark / süre = hız. Aynı sayılar komut satırından `vm_stat -c N saniye` ile gelir.

Çekirdeğin kendi "sıkıştırıcı thrashing" ölçütü **[kaynak]** `vm_compressor.c` `compute_swapout_target_age()`; sabitler **[makine]** `vm.compressor_thrashing_threshold_per_10msecs` = 50, `vm.compressor_thrashing_min_per_10msecs` = 20, `vm.compressor_eval_period_in_msecs` = 250, `vm.compressor_sample_min_in_msecs` = 500, `vm.compressor_sample_max_in_msecs` = 10000:

- 250 ms'lik değerlendirme penceresinde hem compression hem decompression en az 20/10 ms (2 000/sn) olmalı,
- örnek penceresinde (0,5–10 sn) decompression 50/10 ms'i (5 000 sayfa/sn) geçmeli,
- ayrıca decompress edilen sayfaların yaşından bir "çalışma kümesi" tahmini yapılır.

Bugün ölçülen decompression hızı bu eşiğin **12–21 katı**.

Önemli: **[kaynak]** `compressor_needs_to_swap()` içinde `#if (XNU_TARGET_OS_OSX && __arm64__) /* Thrashing detection disabled. */`. Apple Silicon Mac'te çekirdek bu tespiti swap kararında kullanmıyor. **[makine]** `vm.compressor.swapper.wakeups.thrashing_detected` = 0 (21 gündür açık makinede). `vm.compressor_swapout_target_age` bir okumada 1 255 876, birkaç dakika sonra aynı thrashing sürerken 0 idi; **güvenilir değil, kullanma**.

Diğer faydalı sayaçlar **[makine]** (hepsi sudo'suz):

- `vm.compressor.swapper.swapins_total`, `swapouts_total`: segment bazında toplamlar.
- `vm.compressor.swapper.swapouts_under_30s` (= `vm.compressor_swapouts_under_30s`): **[kaynak]** yaşlandırma kuyruğuna gireli 30 sn olmadan swap'e yazılan segment sayısı. "Taze veri diske gidiyor" demek, çalışma kümesi sığmıyor. Makinede 26,7 M (60 sn altı 2,5 M, 300 sn altı 3,5 M): tarihsel swapout'ların çoğu 30 sn'den genç. Hızı (fark/süre) güçlü bir thrashing belirtisi olabilir; eşiği kalibre edilmeli.
- `vm.compressor.pages_compressed`, `pages_compressed_incore`, `pages_swapped`, `pages_swap`, `vm.compressor_bytes_used`.
- `vm.compressor.swapper.swapfile_cnt` (16), `swapfile_size_max` (1 GB), `swapfile_limit` (100), `allocated_bytes`, `used_bytes`.

### 1.6 Swap

`vm.swapusage` → `xsw_usage` (sira okuyor). **[makine]** `/System/Volumes/VM` altında 17 adet 1 GB'lık `swapfile`, birim 46 GB boş. Swap dosyaları 1 GB'lık adımlarla büyür, sınır 100 dosya. Bu yüzden **"swap yüzde kaç dolu" anlamsız**: toplam, kullanılanı takip eder ("15,8/17,4 GB" hep dolu görünür). Anlamlı olanlar:

1. mutlak kullanılan bayt (ör. RAM'e oranı),
2. büyüme hızı (swapout sayfa/sn),
3. diskteki boş yer ve dosya sınırı.

**[kaynak]** `vm_swap_low_on_space()`: boş swap segmenti azalmış ve yeni dosya açılamıyorsa (disk doldu ya da dosya sınırı) true döner; bu durum sistem sağlığını "sağlıksız" yapar (`kern_memorystatus_policy.c` `memstat_is_system_healthy`, macOS dalı: zone map, sıkıştırıcı, swap, basınç warning/critical).

### 1.7 Jetsam (macOS'te)

**[kaynak]** `kern_memorystatus_notify.c`: macOS'te basınç normal değilken çekirdek yalnız "idle exitable" süreçleri öldürür (saniyede bir, en çok 100). "Sustained pressure" öldürmesi de aynı boşta bandına bakar; **[makine]** `kern.memorystatus.kill_on_sustained_pressure_count` = 0, pencere 600 sn. Kullanıcının terminalden koşan node/go süreçlerine dokunmaz. Yani macOS thrashing'i kendisi çözmez; son çare "uygulama belleği bitti" penceresidir. Yük kontrolü sira'ya kalıyor.

Ek **[kaynak]** `vm_wants_task_throttled()`: swap açıkken sıkıştırıcı yeri bitmek üzereyse ya da ANCM < %18 AM ise, sıkıştırılmış sayfaların dörtte birinden fazlası tek bir sürece aitse çekirdek o süreci yavaşlatır. Geç devreye giren bir emniyet.

### 1.8 Hangi sayaç hangi soruya cevap verir

**"Şu an thrashing var mı?"** En güvenilir: swapin hızı + decompression hızı, 10–30 sn'lik yumuşatılmış ortalama. Destekleyen: sys CPU payı yüksek, `swapouts_under_30s` hızı. Basınç seviyesi, bellek yüzdesi, swap yüzdesi, yük ortalaması bunu söylemez.

**"7 GB'lık yeni iş güvenli mi?"** Tek bir sayaç buna cevap vermiyor. Gerekenler birlikte:

1. o an thrashing yok (yukarıdaki hızlar sakin),
2. basınç seviyesi critical değil, sıkıştırıcı/swap sınırlarına uzak,
3. çalışan sira işlerinin daha büyüyecek payı + yeni işin tahmini, "çalışma odası"na sığıyor. Çalışma odası = ANCM bayt (= `memorystatus_level` × RAM). Bugün 4,7 GB idi; 7,3 GB'lık iş buna sığmaz, sıkıştırıcının 7 GB'ını swap'e itmek gerekir. Oda esnek ama swapout hızında genişler.

### 1.9 Swift okuma örnekleri

```swift
import Darwin

func sysctlSayi(_ ad: String) -> UInt64? {          // Int32 ve UInt64 sysctl'lerin ikisini de okur
    var v: UInt64 = 0
    var n = MemoryLayout<UInt64>.size
    return sysctlbyname(ad, &v, &n, nil, 0) == 0 ? v : nil
}
let seviye   = sysctlSayi("kern.memorystatus_vm_pressure_level")   // 1, 2, 4
let oda      = sysctlSayi("kern.memorystatus_level")                // ANCM yüzdesi
let genc     = sysctlSayi("vm.compressor.swapper.swapouts_under_30s")
let segment  = sysctlSayi("vm.compressor.segment.total")
let segSinir = sysctlSayi("vm.compressor.segment.limit")
let depo     = sysctlSayi("vm.compressor.pages_compressed")         // RAM + swap, sayfa
let swapte   = sysctlSayi("vm.compressor.pages_swapped")

// Hızlar: Makine.swift'teki host_statistics64 çağrısından gelen st ile
// st.swapins, st.swapouts, st.decompressions, st.compressions, st.pageins
// (önceki okuma - şimdiki) / geçen saniye
```

Sysctl'ler ayrı ayrı okunduğu için aralarında küçük tutarsızlık olur; hız için tek `host_statistics64` çağrısı kullanmak daha temiz. sira daemonsuz olduğu için önceki okumayı dosyada tutmak ya da `sira al` döngüsünün içinde iki okuma arasını beklemek gerekir.

---

## 2. Linux'taki karşılıklar

### 2.1 PSI

**[doküman]** `Documentation/accounting/psi.rst`. `/proc/pressure/{cpu,memory,io}`; `some` = en az bir işin kaynağı beklediği zaman payı, `full` = boşta olmayan bütün işlerin aynı anda beklediği zaman payı ("bu durumda uzun kalan iş yükü thrashing sayılır"). 10, 60, 300 sn ortalamaları ve toplam bekleme süresi var. Eşik tetikleyicisi: "500 ms pencerede 100 ms bekleme" gibi.

macOS'te karşılığı yok: çekirdek "bellek yüzünden beklenen süre"yi dışarı vermiyor **[kaynak]** (aradığım dosyalarda böyle bir sysctl/API görmedim). En yakın vekil swapin + decompression hızı ve sys CPU payıdır. PSI'dan alınacak ders: karar miktara (yüzde dolu) değil, **kayba** (bekleme, geri okuma) bakmalı, ve kısa + uzun pencere birlikte kullanılmalı.

### 2.2 earlyoom

**[kaynak]** https://github.com/rfjakob/earlyoom `main.c`, `kill.c`.

- Koşul: `MemAvailable ≤ %10` **ve** `SwapFree ≤ %10` → SIGTERM; ikisi de ≤ %5 → SIGKILL. İkisinin birden dolması aranır.
- Öldürmeden önce bir kez daha ölçer ("memory situation has recovered while selecting victim").
- Uyku süresi uyarlanır: sınıra uzaklık / en hızlı dolma hızı (bellek 6 000 MiB/sn, swap 800 MiB/sn), 100–1000 ms arası.
- Kurban: en yüksek `oom_score` (ya da `--sort-by-rss` ile en büyük RSS); `--prefer` / `--avoid` regex'leri puanı kaydırır.
- Süre şartı ve hız ölçümü yok; basit ve kaba.

### 2.3 nohang

**[kaynak]** https://github.com/hakavlad/nohang `conf/nohang/nohang.conf.in` varsayılanları:

- uyarı: bellek < %20, swap < %25; yumuşak eylem (SIGTERM): bellek < %5 ve swap < %10; sert (SIGKILL): bellek < %2 ve swap < %4.
- PSI (varsayılan kapalı): `full_avg10`; uyarı 10, yumuşak 40, sert 90; `psi_excess_duration = 30` sn; `psi_post_action_delay = 15` sn.
- zram: zram'in RAM'de tuttuğu yer RAM'in %45'ini geçince uyarı, %55 yumuşak, %60 sert.
- `min_post_warning_delay = 60`, `post_soft_action_delay = 3`, `victim_cache_time = 10`.

macOS'e uyan fikir: zram eşiği = sıkıştırıcının RAM payı. Bu makinede sıkıştırıcı 6,7–7,0 GB = RAM'in %42–44'ü, yani nohang'in uyarı eşiğinin hemen altında, sürekli.

### 2.4 systemd-oomd

**[kaynak]** https://github.com/systemd/systemd `src/oom/oomd-manager.{c,h}`, `oomd-util.c`, `man/oomd.conf.xml`.

- İki ayrı kural. Swap: bellek ve swap'in ikisi de `SwapUsedLimit` (%90) üstünde → en çok swap kullanan cgroup öldürülür (toplam swap'in %5'inden az kullananlar aday olmaz). 0,15 sn'de bir bakılır.
- Basınç: cgroup'un `memory.pressure` avg10 değeri `DefaultMemoryPressureLimit` (%60) üstünde **30 sn kesintisiz** kalırsa. Sayaç, eşiğin altına inildiği an sıfırlanır.
- Ek şart: son 30 sn içinde reclaim (pgscan) olmuş olmalı. Koddaki açıklama: basınç yüksek ama reclaim yoksa öldürmek fayda etmez.
- Kurban: pgscan hızı en yüksek cgroup (en çok geri kazanım yaptıran).
- Eylemden sonra 15 sn hiçbir şey yapmaz: "sayaçlar gecikmeli, bayat değer okuyup öldürme fırtınasına girmeyelim".
- `user.oomd_avoid` / `user.oomd_omit` ile koruma.

### 2.5 Facebook oomd

**[doküman]** https://github.com/facebookincubator/oomd `docs/core_plugins.md`. Kurallar eklentilerden kurulur: `pressure_rising_beyond` (1 dk basınç eşiğin üstünde `duration` kadar kaldı **ve** 10 sn'lik değer de üstte **ve** hızla düşmüyor), `pressure_above`, `memory_reclaim` (son `duration` içinde reclaim oldu mu), `swap_free` (boş swap yüzdesi eşiğin altında ve swapout hızı en az `swapout_bps_threshold`).

### 2.6 zram

Çekirdek dokümanını çekemedim (istek sınırı). **[hafıza]** zram yalnız sayaç verir (`mm_stat`: özgün boyut, sıkıştırılmış boyut, kullanılan bellek); thrashing tespiti yoktur, karar nohang/oomd gibi araçlara kalır. macOS sıkıştırıcısı zram + disk swap'in birleşik halidir.

### 2.7 macOS'e uyarlama özeti

| Linux fikri | sira'daki karşılığı |
|---|---|
| PSI `full avg10` | swapin + decompression hızının 10–30 sn ortalaması |
| "eşik + süre" (oomd 30 sn, nohang 30 sn) | hız eşiğin üstünde N sn kesintisiz kalınca thrashing say |
| eylem sonrası bekleme (oomd/nohang 15 sn) | iş başlattıktan/duraklattıktan sonra sayaçlar oturana kadar yeni karar verme |
| "reclaim yoksa öldürme" | swapout/compression yoksa ve yalnız swapin varsa sistem toparlanıyordur, müdahale etme |
| kurban = en çok reclaim yaptıran | duraklatılacak iş = ayak izi en hızlı büyüyen ya da en büyük sira işi |
| avoid/omit | elle başlatılmış ya da "dokunma" işaretli işler duraklatılmaz |
| bellek VE swap birlikte | tek sayaçla karar verme; hız + seviye + bütçe birlikte |
| eylemden önce yeniden ölç | duraklatmadan önce ikinci okuma |

Fark: bu araçlar öldürür. sira'nın elinde daha yumuşak iki araç var: yeni işi almamak ve SIGSTOP.

---

## 3. İşi kısmanın / yumuşatmanın macOS yolları

### 3.1 Arka plan politikası

- `taskpolicy -b komut` → `setpriority(PRIO_DARWIN_PROCESS, 0, PRIO_DARWIN_BG)` **[kaynak]** `system_cmds/taskpolicy/taskpolicy.c`.
- **[makine]** `taskpolicy -b -p PID` çalışan, aynı kullanıcıya ait sürece sudo'suz uygulandı: `ps` önceliği 31 → 4. `taskpolicy -B -p PID` geri aldı (4 → 31).
- **[makine]** Çocuklar devralıyor: `taskpolicy -b sh -c '... perl ...'` içinde perl de öncelik 4'te. `man taskpolicy` da "All children … also inherit" diyor.
- **[makine]** `taskpolicy -c utility` → öncelik 20, `-c background` → öncelik 4.
- Etkisi **[blog]** Howard Oakley: `-b` sürecin bütün thread'lerini yalnız tasarruflu çekirdeklere indirir; `-B` yalnız yüksek QoS'lu thread'leri geri alır, kendini QoS 9'a almış thread hızlı çekirdeğe çıkarılamaz ("fren var, gaz yok"). Tasarruflu çekirdekte aynı anda en çok 4 arka plan thread'i koşar, boş hızlı çekirdeğe taşmaz.
  - https://eclecticlight.co/2022/10/20/making-the-most-of-apple-silicon-power-5-user-control/
  - https://eclecticlight.co/2025/05/09/what-is-quality-of-service-and-how-does-it-matter/
  - https://eclecticlight.co/2024/12/17/tune-for-performance-core-types/
  - App Tamer aynı çağrıyı kullanıyor, alt süreçler ayarı devralıyor: https://www.stclairsoft.com/blog/2022/01/21/app-tamer-experimentation-running-apps-on-m1-efficiency-cores/
  - Okuduğum yazılarda "kaç kat yavaşlar" sayısı yoktu. **[doğrulanmadı]**
- G/Ç kısma **[blog]** https://eclecticlight.co/2026/03/28/explainer-i-o-throttling/ ve **[makine]** `debug.lowpri_throttle_enabled` = 1, `debug.lowpri_throttle_tier3_window_msecs` = 500, `..._io_period_msecs` = 200, `..._io_period_ssd_msecs` = 25, `debug.lowpri_throttle_max_iosize` = 131072. Anlamı: son 500 ms içinde daha öncelikli bir G/Ç olduysa arka plan thread'i her G/Ç'de 25 ms (SSD) uyutulur.
- **Bellek tüketimini azaltmaz.** Arka plana alınan iş aynı belleği ister, yalnız daha uzun süre tutar. Thrashing'e karşı çare değil; kullanıcının ön plandaki işini (klavye, Claude oturumları) korumak için işe yarar. İşlemci eşiği sorununu da çözer: sira işleri tasarruflu çekirdekte kalınca hızlı çekirdekler ön plana kalır.
- Belirli çekirdeğe sabitleme (affinity) macOS'te yok; tek yol QoS. **[blog]** (Oakley yorumlarda: Apple Silicon'da çekirdek ayırmanın yolu yok.)

### 3.2 `nice`

Öncelik düşürür, çekirdek türünü değiştirmez (Oakley: renice çekirdek dağılımını etkilemiyor **[blog]**). Makine tıkalıyken etkisi küçük. sira'nın amacı için `taskpolicy -b` daha anlamlı.

### 3.3 SIGSTOP / SIGCONT

- **[makine]** Aynı kullanıcının sürecinde sudo'suz çalışıyor (`ps` durumu T, sonra S).
- Belleği boşaltmaz; duran sürecin sayfaları dokunulmadığı için sıkıştırılıp swap'e gider ve geri istenmez. Diğer işler biter. Devam ettirince sayfalar geri okunur (swapin patlaması).
- Bütün ağaç durdurulmalı: süreç grubu varsa `killpg`, yoksa torunları gezip tek tek. Gezerken yeni çocuk doğabilir; liste sabitlenene kadar tekrar etmek gerekir.
- Riskler: duvar saati zaman aşımı olan testler (Playwright, vitest `testTimeout`) duraklama süresini de sayar ve düşer; açık ağ bağlantıları kopabilir; **Claude Code'un ön plandaki Bash komutu kendi zaman aşımına uğrar**. Bu yüzden duraklatma yalnız arka planda (`run_in_background`) koşan işlerde güvenli. **[doğrulanmadı]** (mantık yürütme, denemedim.)
- Klasik işletim sistemi yük kontrolü tam olarak budur: thrashing'de bir süreci bütünüyle dışarı al (bkz. 5).

### 3.4 Süreç başına bellek sınırı

- **`RLIMIT_AS` / `ulimit -v` çalışmıyor.** **[makine]** `ulimit -v 4194304` → "setrlimit failed: invalid argument". Sebep **[kaynak]** `kern_resource.c`: `vm_map_set_size_limit()` mevcut kullanımdan küçük sınırı reddeder; **[makine]** arm64'te boş bir zsh'in sanal boyutu 466 GB (`ps -o vsz`). Ayarlanabilse de sanal adres alanını sınırlar, node/Go büyük sanal alan ayırdığı için işe yaramaz.
- `RLIMIT_RSS` **[kaynak]** `bsd/sys/resource.h`: `#define RLIMIT_RSS RLIMIT_AS`, yalnız takma ad. zsh'te `ulimit -m` yok **[makine]**.
- `RLIMIT_DATA` **[kaynak]** `vm_map_set_data_limit()` çağırıyor. Denemedim. **[doğrulanmadı]**
- **`taskpolicy -m <MiB>` sudo'suz çalışıyor, ama yalnız doğrudan başlatılan süreçte.** **[makine]**:
  - `taskpolicy -m 30 perl -e '80 MB ayır'` → çıkış 137 (SIGKILL). Sınır uygulandı.
  - `taskpolicy -m 30 env perl …` (exec) → perl yaşadı. Sınır exec'te düşüyor.
  - `taskpolicy -m 30 sh -c 'perl …; echo'` (fork) → perl yaşadı. Çocuk devralmıyor.
  - Mekanizma **[kaynak]** `posix_spawnattr_setjetsam_ext(…, MEMLIMIT_ACTIVE_FATAL | MEMLIMIT_INACTIVE_FATAL, …)` → `kern_exec.c` `memorystatus_set_memlimits()` → sınır aşılınca `memorystatus_on_ledger_footprint_exceeded()` süreci öldürür (`JETSAM_REASON_MEMORY_PERPROCESSLIMIT`).
  - Pratikte: `pnpm exec vue-tsc` zinciri sh → node → node diye gittiği için sarmalayıcıya koymak işe yaramaz; node ikilisinin kendisi bu çağrıyla başlatılmalı. Özel (private) API, `spawn_private.h`. Üstelik öldürür, yavaşlatmaz. Emniyet sigortası olarak düşünülebilir, ana mekanizma olamaz.
- `memorystatus_control()` **[kaynak]** `kern_memorystatus.c`: root ya da `com.apple.private.memorystatus` yetkisi ister (`EPERM`). `MEMORYSTATUS_CMD_SET_JETSAM_TASK_LIMIT` zaten yalnız `CONFIG_JETSAM` (iOS) derlemesinde var. Çalışan sürece sudo'suz sınır koymanın yolu yok.
- `proc_rlimit_control` **[kaynak]** `resource.h`: `RLIMIT_WAKEUPS_MONITOR`, `RLIMIT_CPU_USAGE_MONITOR`, `RLIMIT_THREAD_CPULIMITS`, `RLIMIT_FOOTPRINT_INTERVAL`. Bellek sınırı koyan bir çeşidi yok. İzin durumuna bakmadım. **[doğrulanmadı]**
- `taskpolicy -P kill|throttle|suspend` (`posix_spawnattr_setpcontrol_np`): "kaynak tükenince sistemin uygulayacağı eylem". **[kaynak]** `kern_exec.c` `p_pcaction` alanına yazılıyor. Ne zaman tetiklendiğini izlemedim. **[doğrulanmadı]**

### 3.5 Çalışma zamanı düğmeleri (izin gerekmez, en etkili olanlar)

- **Node** **[doküman]** https://nodejs.org/api/cli.html: `--max-old-space-size=MiB` V8'in eski kuşak yığınını sınırlar; sınıra yaklaştıkça GC'ye daha çok zaman harcar. Doküman örneği: "2 GiB'lık makinede 1536 ver ki swap'e düşmesin". `NODE_OPTIONS` içinde verilebilir, komut satırı `NODE_OPTIONS`'ı ezer. Yeni: `--max-old-space-size-percentage=N` (sistem belleğinin yüzdesi).
  - Varsayılan yığın sınırını doküman vermiyor. **[hafıza]** 64-bit'te fiziksel belleğe bağlı, 16 GB'ta ~4 GB civarı. 7,3 GB'a çıkan `vue-tsc` büyük ihtimalle projede ya da ortamda yükseltilmiş bir `--max-old-space-size` ile koşuyor. **[doğrulanmadı]**, kontrol etmeye değer.
  - Sınırı aşan node "JavaScript heap out of memory" ile çöker; thrashing yerine hızlı ve anlaşılır bir hata.
- **Go** **[doküman]** https://go.dev/doc/gc-guide: `GOMEMLIMIT` yumuşak sınır, garanti değil. Sınıra dayanınca GC sürekli çalışır; bunu önlemek için GC'nin işlemci payı ~%50 ile sınırlı, sınır aşılabilir. Rehber: "ortamı kontrol etmiyorsan kullanma", "%5–10 pay bırak". `go test` için asıl düğme süreç sayısı: `-p N` (aynı anda derlenen/koşan paket) ve `GOMAXPROCS` **[hafıza]**. `go test ./...` belleği paket başına bir test ikilisi + derleyici süreçlerinden gelir.
- **vitest / Playwright / swift** **[hafıza]**: işçi sayısı düğmeleri (`--maxWorkers`, `--workers`, `-j`). Tam adlarını bu oturumda doğrulamadım. **[doğrulanmadı]**
- sira bunları ortam değişkeniyle (`NODE_OPTIONS`, `GOMAXPROCS`, `GOFLAGS=-p=…`) enjekte edebilir; komutu değiştirmeden çalışır.

### 3.6 Özet tablo

| Yol | İzin | Belleğe etkisi | Durum |
|---|---|---|---|
| `taskpolicy -b` / `PRIO_DARWIN_BG` | yok | yok (yalnız CPU + G/Ç) | [makine] çalışıyor, çocuklar devralıyor |
| `taskpolicy -c utility/background` | yok | yok | [makine] çalışıyor |
| `nice` | yok | yok | çalışır, etkisi küçük |
| SIGSTOP/SIGCONT | yok | dolaylı (sayfalar swap'e iner) | [makine] çalışıyor |
| `taskpolicy -m` | yok | sert sınır, öldürür | [makine] yalnız doğrudan süreç |
| `ulimit -v` / `RLIMIT_AS` | yok | — | [makine] çalışmıyor (EINVAL) |
| `memorystatus_control` | root | sert sınır | [kaynak] EPERM |
| `--max-old-space-size`, `GOMEMLIMIT`, işçi sayısı | yok | doğrudan | [doküman] |

---

## 4. Süreç ağacının gerçek bellek maliyeti

### 4.1 Hangi sayı

- `phys_footprint` **[kaynak]** `osfmk/kern/task.c`: (internal − alternate_accounting) + (internal_compressed − …) + iokit_mapped + purgeable_nonvolatile + purgeable_nonvolatile_compressed + page_table. Yani sürecin anonim belleği, **sıkıştırılmış ve swap'e gitmiş kısmı dahil**. Activity Monitor'ün "Bellek" sütunu budur.
- RSS yalnız o an RAM'de duran sayfalardır. Bugünkü olayda `vue-tsc`'nin RSS'i 200–400 MB'a düşmüştü, ayak izi 7,3 GB idi. Tahmin için RSS kullanılamaz.
- `footprint` komutu (`man footprint`) aynı muhasebeyi bölge bölge döker; başka kullanıcının süreci için root ister. Ağır, sürekli örnekleme için uygun değil.

### 4.2 API

`proc_pid_rusage(pid, RUSAGE_INFO_V4, &ru)` → `rusage_info_v4` **[kaynak]** `bsd/sys/resource.h`:

- `ri_phys_footprint`: şu anki ayak izi.
- `ri_lifetime_max_phys_footprint`: sürecin ömür boyu tepe ayak izi.
- `ri_interval_max_phys_footprint`: aralık tepesi (**[kaynak]** `ledger_track_maximum(…, 60)`, 60 sn'lik pencere).
- `ri_resident_size`, `ri_pageins`, `ri_diskio_bytesread/byteswritten`, `ri_user_time`, `ri_system_time`.
- `ri_child_*` alanları yalnız süre, uyanma ve pagein toplar; **çocukların belleği yok**.

İzin **[kaynak]** `bsd/kern/proc_info.c` `proc_security_policy(…, CHECK_SAME_USER)`: aynı kullanıcının süreçleri için yetki gerekmez. sira `Surecler.swift` zaten `ri_phys_footprint` okuyor, yani çalıştığı belli.

### 4.3 Bitmiş sürecin tepesi

**[kaynak]** `shell_cmds/time/time.c` (`/usr/bin/time -l`): çocuk bitince, `wait4` çağırmadan **önce** `proc_pid_rusage(pid, RUSAGE_INFO_V4, …)` okuyor ve `ri_lifetime_max_phys_footprint`'i "peak memory footprint" diye basıyor. Yani zombi süreçten tepe değer okunabiliyor, ama yalnız ebeveyni yapabilir.

`wait4`'ün `ru_maxrss` alanı **[kaynak]** `kern_resource.c`: tepe RSS'tir (`resident_size_max`), ayak izi değil; çocuklarda toplanmaz, en büyüğü alınır (`ruadd`).

### 4.4 Ağaç için yöntem

sira komutun ebeveyni değil (`sira al <bilet> && { … }` ile kabuk koşuyor), o yüzden zombi yöntemi doğrudan uymuyor. Seçenekler:

1. **Örnekleme (önerim):** bilet sahibi kabuğun (`sahipPid`) bütün torunlarını gez, `ri_phys_footprint`'lerini topla, birkaç saniyede bir tekrar et, en büyüğü tut. Tek `Surecler.hepsi()` geçişi yetiyor. Daemon olmadığı için örneklemeyi kim yapacak sorusu var: Sıra.app açıkken o; değilken o sırada bekleyen `sira al` süreçleri; ya da `sira al` çıkarken arkada küçük bir izleyici bırakır.
2. **Ağaçtaki her sürecin `ri_lifetime_max_phys_footprint` toplamı:** üst sınır verir (süreçler aynı anda tepe yapmaz), kısa ömürlü süreçleri kaçırmaz ama süreç öldükten sonra okunamaz. Örneklemeyle birlikte "o ana kadar görülen her pid'in en büyük değeri" tutulabilir.
3. `sira kos -- komut` yolunda sira ebeveyn olur; doğrudan çocuğun tepesini zombi yöntemiyle kesin alır. Torunlar için yine örnekleme gerekir.

Çift sayım: paylaşılan bellek (ör. `fork` sonrası yazılmamış sayfalar) her süreçte ayrı sayılabilir; node işçileri ve Go test ikilileri için fark küçüktür. `footprint` komutu bunu ayıklar ama pahalı.

Koalisyon (`coalition_info`) launchd işleri ve uygulamalar içindir, kabuktan doğan ağaç için işe yaramaz. **[doğrulanmadı]** (ayrıntısına bakmadım.)

### 4.5 Tahmin

Anahtar: (proje klasörü, sınıflandırılmış komut imzası). Kayıt: son N koşunun ağaç tepe ayak izi ve süresi (`gunluk.jsonl`'a `tepeBellek` alanı).

Tahmin değeri: son koşuların en büyüğü × güvenlik payı (ör. 1,15–1,25). Google Autopilot aynı şeyi yapıyor: kayan pencere + üstel yumuşatma + güvenlik payı; elle verilen sınırlarda boşluk %46 iken %23'e, ciddi OOM yaşayan iş sayısı onda bire inmiş **[doküman]** https://research.google/pubs/autopilot-workload-autoscaling-at-google-scale/ (özetten; pencere ayrıntılarını makalenin kendisinden okumadım).

Geçmişi olmayan komut: sınıf varsayılanı (ör. `agir` 2 GB, `tarayici` 1,5 GB, `vm` VM'in ayrılan belleği) ve ilk koşuda ölçüm. Tahmin aşıldığında (çalışırken ayak izi tahmini geçerse) rezervasyon anında büyütülmeli.

---

## 5. Kabul kontrolü: teori ve pratik

### 5.1 Teori

- Thrashing ve çalışma kümesi: Denning, "Thrashing: its causes and prevention" (AFIPS 1968) ve "The working set model for program behavior" (CACM 1968). Ana fikir: çoklu programlama derecesi artınca verim önce yükselir, çalışma kümelerinin toplamı belleği aşınca çöker; çare bellek ayırma değil **yük kontrolü**: bekleyen işi, çalışma kümesine yer açılana kadar etkinleştirme. **[hafıza]** (makaleleri bu oturumda açmadım; arama sonuçlarındaki özetler aynı şeyi söylüyor.)
- Uyarlanır yük kontrolü: Heiss & Wagner, "Adaptive Load Control in Transaction Processing Systems", VLDB 1991, s. 47–54, https://www.vldb.org/conf/1991/P047.PDF. Eşzamanlılık üst sınırını son ölçümlere göre ayarlanan bir "en iyi nokta arama" problemi olarak ele alır; sabit sınır yerine ölçüp ayarla. **[doküman]** (arama özetinden; ayrıntısını okumadım.)
- Thrashing'de birini koru: Jiang & Zhang, "TPF: a dynamic system thrashing protection facility" (Software: Practice and Experience, 2002) ve Linux "swap token": thrashing tespit edilince tek bir sürece kısa süre sayfa çalınmama ayrıcalığı verilir, o bitsin diye. Linux'ta düşük yükte zarar verdiği için sonradan kaldırıldı. **[doküman]** https://linux-mm.org/SwapTokenTuning , https://web.cse.ohio-state.edu/~zhang.574/swaptoken-PE-05.html (arama özetinden).
- BSD ve Solaris'te yük kontrolü thrashing'de bütün bir süreci swap'e atmaktır; SIGSTOP bunun kullanıcı alanındaki karşılığı. **[doküman]** (arama özetinden.)
- PSI'ın gerekçesi **[doküman]** `psi.rst`: "doğru bir çekişme ölçüsü olmadan ya donanımı az kullanırsın ya da zar atarsın"; ölçü olunca "yük atma, düşük öncelikli toplu işi duraklatma ya da öldürme" yapılabilir.

### 5.2 Yük ortalaması macOS'te neden yanıltıcı

**[kaynak]** `osfmk/kern/sched_average.c` `compute_averages()`: `sched_nrun = sched_run_buckets[TH_BUCKET_RUN] − 1`; yani o an **koşmaya hazır bütün thread'lerin** sayısı, çekirdek thread'leri ve arka plan QoS'lular dahil, üstel ortalama. G/Ç bekleyenler sayılmaz (Linux'tan farkı; Gregg: Linux kesintisiz uykudakileri de sayar **[blog]** https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html).

Sonuç: thrashing'de sayfa hatası içinde decompress yapan thread'ler "hazır" sayıldığı için yük fırlar (bugün 251), ama bunun "işlemci yetmiyor" mu "bellek yetmiyor" mu olduğunu ayırmaz. 27 oturumlu makinede sakin halde de yüksektir. Kabul kararına girmemeli; en fazla ekranda gösterilir.

İşlemci yüzdesi için de aynı tuzak: sira `user + system + nice` topluyor. Thrashing'de `system` payı şişer (bugün %55–68) ve kapıyı kilitler. `host_processor_info` bu üçünü ayrı veriyor; kapı için `user + nice`, thrashing belirtisi için `system` ayrı okunmalı.

### 5.3 Pratik tasarım (önerim)

Üç katman, hepsi birden sağlanınca iş başlar.

**A. Bellek rezervasyonu (asıl kapı).** Her koşan işin rezervi = max(tahmin, şu anki ağaç ayak izi). Yeni iş için:

```
toplam rezerv + yeni işin tahmini ≤ bütçe
```

Bütçe iki şeyin küçüğü olmalı: kullanıcının verdiği sabit tavan (ör. `bellekButcesi`, 16 GB makinede başlangıç için 6–8 GB) ve o anki çalışma odası payı. Tahmini bütçeden büyük iş (bugünkü 7,3 GB gibi) hiç başlayamaz olmasın diye kural: **büyük iş tek başına koşar** (başka sira işi yokken ve thrashing yokken), ve günlüğe/ekrana "bu iş makineye sığmıyor" uyarısı düşer.

**B. Thrashing kapısı (hız).** Swapin ve decompression hızının yumuşatılmış ortalaması eşiğin üstündeyse yeni iş alınmaz. Histerezis: kapatma eşiği > açma eşiği, ve açmak için eşiğin altında bir süre (ör. 20–30 sn) kalma şartı. oomd'nin 30 sn + 15 sn düzeni buna örnek.

Başlangıç eşikleri (kalibrasyon şart, sakin taban ölçülmedi):

- kapat: swapin > ~1 000 sayfa/sn (16 MB/sn) **ya da** decompression > ~20 000 sayfa/sn, 10 sn boyunca. (Çekirdeğin kendi eşiği 5 000 decompression/sn; bu makinede sakin halde de aşılıyor olabilir.)
- aç: ikisi de kapatma eşiğinin yarısının altında, 30 sn boyunca.

Önce sira bu hızları birkaç gün `gunluk.jsonl`'a yazsın, eşik gerçek dağılımdan seçilsin.

**C. Sert sınırlar.** Basınç seviyesi 4 (critical) → kesin alma. Sıkıştırıcı segmentleri sınırın ~%85'ini geçtiyse ya da swap biriminde birkaç GB'tan az yer kaldıysa → alma.

**Soğuma.** İş başladıktan sonra belleği dolana kadar sayaçlar sakin görünür. Şimdiki `aralik` = 5 sn bunun için kısa. Rezervasyon bu açığı kapatır (iş başladığı an tahmini kadar yer tutulur); yine de büyük işten sonra 20–30 sn beklemek mantıklı.

**Thrashing başladıysa.** Sıra: (1) yeni iş alma, (2) koşanlar bitsin diye bekle, (3) N sn'de düzelmiyorsa en genç ya da en hızlı büyüyen **arka plan** sira işini SIGSTOP ile duraklat, en eski işi bitir (swap token mantığı), sonra SIGCONT. Öldürmek en son çare ve kullanıcıya sorulmalı. Aç kalma koruması (`acKalma`) thrashing sırasında iş başlatmamalı; bugünkü durumda 5 dk sonra "yine de başlat" kuralı ateşe benzin döker.

**İşlemci.** Yüzde eşiği bu makinede ayırt etmiyor. Eşzamanlılık sınırı (gişe) zaten var; işlemci için ek kapı yerine sira işlerini `taskpolicy -b` ya da `-c utility` ile koşturmak daha doğru sonuç verir. Kapı kalacaksa yalnız `user + nice` payına ve hızlı çekirdeklere bakmalı.

Ek kaynaklar: Netflix `concurrency-limits` (gecikmeye bakıp eşzamanlılık sınırını TCP tıkanıklık kontrolü gibi ayarlar, https://github.com/Netflix/concurrency-limits), Google SRE kitabı "Handling Overload" bölümü. **[hafıza]**

---

## 6. Isı ve güç

- `ProcessInfo.processInfo.thermalState`: `.nominal`, `.fair`, `.serious`, `.critical`; değişim bildirimi `ProcessInfo.thermalStateDidChangeNotification`. İzin gerekmez. **[doküman]** Apple: yüksek durumda uygulama kaynak kullanımını azaltmalı; sistemin her seviyede tam olarak ne yaptığı yazmıyor.
- Darwin bildirimi: `com.apple.system.thermalpressurelevel`. **[makine]** `notifyutil -g com.apple.system.thermalpressurelevel` → 0. Seviyeler **[makine]** SDK başlığı `libkern/OSThermalNotification.h`: Nominal 0, Moderate, Heavy, Trapping, Sleeping (macOS sıralaması). Swift'ten `notify_register_check` + `notify_get_state`.
- `pmset -g therm`: **[makine]** bu makinede "No thermal warning level has been recorded / No CPU power status has been recorded". Apple Silicon'da CPU hız sınırı buradan gelmiyor.
- `kern.cpu_speed_limit`, `machdep.xcpm.*`: **[makine]** yok (Intel'e özgü). Isı ile ilgili sysctl bulamadım.
- `kern.sched_recommended_cores`: **[makine]** 255 (8 çekirdeğin hepsi önerili). Çekirdek park edilirse bit düşer diye bilinir. **[doğrulanmadı]**
- `powermetrics --samplers thermal` "thermal pressure" verir ama root ister. **[hafıza]**
- sira zaten SMC'den sıcaklık ve fan okuyor.

Kabul kararına girmeli mi: ikincil bir girdi olarak evet, birincil olarak hayır. Fanlı M2'de ısı kısması hızlı çekirdek frekansını düşürür, işi durdurmaz; bugünkü arızayla ilgisi yok. Mantıklı kullanım: `thermalState ≥ .serious` iken toplam gişeyi bir azalt ya da yeni ağır işi beklet; duraklatma/öldürme yapma. Sayaç ucuz ve izinsiz olduğu için eklemek kolay, ama bellek kapısından önce gelmemeli.

---

## 7. Doğrulayamadıklarım (toplu)

1. Sakin haldeki taban hızlar (swapin, decompression) ve basınç seviyesinin olağan değeri. Araştırma boyunca makine thrashing'deydi.
2. Önerdiğim eşik sayıları; ölçüm verisinden kalibre edilmeli.
3. Activity Monitor grafiğinin formülü.
4. `taskpolicy -b` ile işin kaç kat yavaşladığı (ölçümlü sayı bulamadım).
5. SIGSTOP'un vitest/Playwright/Claude Bash zaman aşımlarıyla gerçek davranışı (denemedim).
6. Node'un 16 GB'taki varsayılan yığın sınırı ve `vue-tsc`'nin neden 7,3 GB'a çıktığı.
7. vitest/Playwright işçi sayısı bayraklarının güncel adları.
8. `RLIMIT_DATA`, `proc_rlimit_control`, `taskpolicy -P` davranışı.
9. XNU `main` dalı ile bu makinedeki çekirdek arasındaki farklar. Bir fark gördüm (`total_uncompressed_pages_in_compressor`), `vm.compressor_swapout_target_age`'in kim tarafından güncellendiğini çözemedim.
10. Akademik kaynakların (Denning, Heiss & Wagner, TPF, Autopilot) ayrıntıları; yalnız özet/arama sonucu düzeyinde baktım.
11. zram dokümanı (indirilemedi).
