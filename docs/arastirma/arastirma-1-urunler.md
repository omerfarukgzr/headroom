# Araştırma 1: Var olan ürünler ve açık kaynak araçlar

Tarih: 17 Kas 2026. Kapsam: tek makinede iş kuyruğu / yük sınırlayıcı araçlar, macOS ürünleri, doğrudan muadiller.

Kaynak işaretleri:
- **[KOD]** kaynak dosyayı indirip kendim okudum (yol ve satır verildi).
- **[KOD-özet]** kaynak dosya WebFetch ile okundu, özetleyici model aktardı (satırı ben görmedim).
- **[DOK]** üreticinin dokümanı / README / sürüm notu.
- **[ARAMA]** yalnız arama sonucunun özeti, sayfayı açmadım.
- **[BİLGİ]** kendi bilgim, bu oturumda doğrulanmadı.

Okunan kaynakların yerel kopyaları: `/private/tmp/claude-501/-Users-omerfarukgezer/afd6fa60-5025-4c01-a7f0-a7d40c8e307a/scratchpad/arastirma-1/` (pueue, parallel-yeni, nq, ts, heavy-queue, claude-bulkhead, agentgc, bounded, apppolice, cpulimit, at, stats).

---

## 0. Kısa sonuç

1. Klasik kuyruk araçlarının (pueue, task-spooler, nq) hiçbiri makinenin durumuna bakmıyor. Yalnız slot sayar. sira'nın bugünkü açığı bunlarda da var.
2. Makine durumuna bakan tek olgun araç GNU parallel (ve yanındaki `niceload`). Bellek, swap ve yük için hem "başlatma" hem "koşarken durdur/öldür" mantığı var. sira için en değerli kod bu.
3. Doğrudan muadil VAR ve hepsi son 6 haftada çıkmış: `claude-bulkhead`, `heavy-queue`, `agentgc`, `bounded_run.py`. En gelişmişi `claude-bulkhead`: işe GB biçiyor, RAM bütçesiyle kabul ediyor. Hiçbirinde yerel macOS uygulaması, swap hızı ölçümü, koşan işi duraklatma ya da geçmişten bellek öğrenme yok.
4. macOS'te satılan ürünler (App Tamer, iStat Menus, Sensei, TG Pro) ya izliyor ya tek süreci kısıyor. İş kuyruğu yapan ürün bulamadım.

---

## 1. Tek makinede kuyruk / yük sınırlayıcı araçlar

### 1.1 GNU parallel (sürüm 20261022) — en değerli kaynak

Kaynak: `parallel-20261022/src/parallel` (17 687 satır Perl), ftpmirror.gnu.org/parallel/parallel-latest.tar.bz2. [KOD]

**Mimari:** Daemon yok. `parallel` sürecinin kendisi işlerin ebeveyni ve gözetmeni. Ana döngü (satır 7880–7945) çocukları toplar, bitmiş iş yoksa uykuyu 1,1 katına çıkarır (en çok 1 sn), her turda bellek/limit denetimlerini koşar.

**Kabul kararı** (`start_more_jobs`, satır 4735–4830). Slot boşsa sırayla şunlara bakar, biri tutmazsa o turda iş başlatmaz:
- `--delay`: son başlatmadan bu yana geçen süre (satır 4781–4785).
- `--load`: `loadavg_too_high()` (4786).
- `--noswap`: `swapping()` (4790).
- `--limit`: kullanıcının betiği (4794).
- `--memfree` / `--memsuspend`: `memfree() < $Global::memlimit` (4798–4803). `memlimit = memsuspend + memfree` (satır 2900).

**`--load` nasıl ölçülüyor** (satır 9080–9210). 1 dakikalık yük ortalamasını KULLANMIYOR. `ps ax -o state,command` çıktısında durumu D, O ya da R olan süreçleri sayıyor, bir eksiltiyor. Koddaki gerekçe (9082–9086): "it is the server load this instant and not averaged over several minutes. This is needed so GNU Parallel will at most start one job that will push the load over the limit." Ölçüm arka planda dosyaya yazılıyor, okuyan eski değeri kullanıyor. Değer bilinmiyorsa "yük yüksek" sayılıyor.

**`--noswap` nasıl ölçülüyor** (satır 8851–8906, betik 8909 sonrası). Swap'in doluluğuna değil HIZINA bakıyor: macOS'te `vm_stat -c 2 1 | tail -n1` ile bir saniyelik fark satırını alıp `$21*$22` (swapins × swapouts) hesaplıyor. Çarpım sıfırdan büyükse, yani aynı saniyede hem içeri hem dışarı swap varsa makine "swapping" sayılıyor. Sonuç dosyada 10 sn önbelleklenir, arka planda tazelenir. Değer henüz yoksa `swapping()` doğru döner (8853–8855: `not defined $swapping or $swapping`), yani bilinmeyen durumda kapı kapalı.

**`--memfree` nasıl ölçülüyor** (satır 8663–8770). macOS için: `vm_stat` çıktısından `(Pages free + Pages inactive) × sayfa boyutu` (8760–8767). Sıkıştırılmış belleği ve swap'i saymıyor; kaba bir ölçü.

**Koşarken müdahale — `--memfree`** (satır 7901–7902 ve 8031–8062). Boş bellek sınırın %50'sinin altına inerse en GENÇ işi öldürür (`kill_youngster_if_not_enough_mem($opt::memfree*0.5)`), `killreason = "mem"` yazar. `should_be_retried` (12618–12621) bellek yüzünden öldürülen işi koşulsuz kuyruğa geri koyar. Yani yeniden denemeyi çağıran değil zamanlayıcı yapar, komut değişmeden.

**Koşarken müdahale — `--memsuspend`** (satır 7985–8029). Boş bellek `2 × sınır` altına inerse bütün işlere SIGSTOP atar, sonra en eskilerden `int(1/(2 - boş/sınır))` kadarını devam ettirir (boş = sınır ise 1 iş, 1,5×sınır ise 2 iş, 1,75×sınır ise 4 iş). Bellek düzelince her turda bir işi devam ettirir. Sinyal süreç grubuna gider: `kill "STOP", -pid` (11159–11181).

**`--limit`** (satır 7947–7969, 8840–8847). Kullanıcı betiğinin çıkış kodu: 0 = başlat, sıfır dışı = başlatma, 2 = en genç işi öldür. Kabul kararını dışarıya açan eklenti noktası.

**`sem` / Semaphore paketi** (satır 16839–17071). Daemon'suz sayan semafor: `$PARALLEL_HOME/semaphores/id-<ad>/` klasöründe her sahip `pid@host` adında bir hard link. Slot sayısı `nlinks` ile okunur, sayma + bağlama `flock` altında atomik yapılır (`atomic_link_if_count_less_than`, 16967–16987). Ölü sahipler `kill 0, pid` ile temizlenir (`remove_dead_locks`, 16883–16898). Zaman aşımında ya semaforu çalar ya çıkar (`--semaphoretimeout` artı/eksi). sira'nın bugünkü dosya + PID canlılık modeliyle aynı sınıfta.

### 1.2 niceload (GNU parallel ile gelir)

Kaynak: `parallel-20261022/src/niceload` (1173 satır). [KOD]

Tek bir komutu ya da var olan PID'leri sarar. İki ayrı eşik takımı var: **başlatma eşiği** ve **koşma eşiği** (`--start-load`/`--run-load`, `--start-mem`/`--run-mem`, `--start-noswap`/`--run-noswap`, `--start-io`/`--run-io`; satır 283–312).

Ana döngü (satır 117–138): başlatma eşiği aşılıyken komutu hiç başlatmaz. Koşarken koşma eşiği aşılırsa SIGSTOP atar. `--hard` kipinde eşik altına inene kadar durdurulmuş tutar; `--soft` kipinde bir süre durdurur, sonra 1 sn koşturur, yeniden ölçer.

Aşım "ne kadar" diye sayıya çevrilir (satır 785–870): bellek için `max(1, sınır/boş) − 1`, yük için `yük − sınır`, swap için `log(swapin×swapout)`. Durdurma süresi bu sayıyla orantılıdır (`--factor`). Yani eşik ikili değil, aşım büyüdükçe iş daha uzun bekletilir.

macOS sensörleri (satır 1033–1127): yük `sysctl vm.loadavg`, swap `vm_stat 1` çıktısında `pageins × pageouts`, bellek `free + speculative` sayfalar.

### 1.3 pueue (Nukesor/pueue, commit 4e53025, 27 Eki 2026; 6431 yıldız)

Kaynak: github.com/Nukesor/pueue. [KOD]

**Mimari:** `pueued` daemon + `pueue` istemcisi, Unix soket (TLS ile TCP de olur). Durum daemon'un belleğinde `Arc<Mutex<InternalState>>`, her değişiklikte `state.json`'a yazılır: önce `state.json.partial`, sonra `rename` (`pueue/src/daemon/internal_state/state.rs`, `save`). Tek daemon güvencesi PID dosyası + `process_exists` ile (`daemon/pid.rs`).

**Ana döngü** (`daemon/task_handler.rs` satır 41–63): 300 ms'de bir kilit altında sırayla callback denetimi, biten işler, gecikmeli işleri kuyruğa alma, bağımlılığı düşen işleri işaretleme, `spawn_new`.

**Kabul kararı** (`daemon/process_handler/spawn.rs` satır 36–108, `get_next_task_id`): iş `Queued` olmalı, grubu `Running` olmalı, grubun koşan çocuk sayısı `parallel_tasks` altında olmalı (0 = sınırsız), bütün bağımlılıkları `Done/Success` olmalı. Adaylar öncelik (büyük önce), sonra id (küçük önce) ile sıralanır. **İşlemci, bellek, yük, swap hiç okunmuyor.**

**Grup modeli:** her grubun kendi `parallel_tasks` sayısı ve durumu (Running/Paused/Reset) var. İş bir gruba aittir. Koşan işe `PUEUE_GROUP` ve `PUEUE_WORKER_ID` ortam değişkenleri verilir (spawn.rs 155–159); worker id, grubun boş "gişe" numarasıdır.

**Duraklatma** (`process_handler/pause.rs`, `process_helper/unix.rs` 28–35): `ProcessAction::Pause` = SIGSTOP, `Resume` = SIGCONT. İş süreç grubu lideri olarak başlatılır (`ProcessGroup::leader()`, spawn.rs 183–186), sinyal gruba gider. Grup ya da tek iş duraklatılabilir; `wait` seçeneğiyle koşanlar bitene kadar beklenip yalnız yenileri durdurulur.

**Hata davranışı:** `pause_group_on_failure` / `pause_all_on_failure` ayarı (state.rs `pause_on_failure`). Kullanıcı bir grubu öldürürse ve grupta bekleyen iş varsa grup duraklatılır (`kill.rs` `should_pause_group`).

**Çökme sonrası** (`restore_state`, state.rs): `Running`/`Paused` işler `Done/Killed` yapılır; içinde `Queued` iş olan gruplar "istenmeyen çalıştırmayı önlemek için" duraklatılır.

**Biten işi anlama** (`process_handler/finish.rs`): her turda çocuklara `try_wait()`. Daemon ebeveyn olduğu için PID canlılık tahmini gerekmiyor.

**Diğer:** `callback` şablonu (iş bitince komut koşar; `daemon/callbacks.rs`), `--after` bağımlılık, `--priority`, `--delay`, `stash`, `pueue wait`, `pueue follow`, iş başına log dosyası.

### 1.4 task-spooler (ts / tsp)

Kaynak: justanhduc/task-spooler (GPU'lu çatal, 449 yıldız, son push Mar 2024), `jobs.c`, `server.c`. [KOD] Özgün sürüm (Lluís Batlle i Rossell) okunmadı.

**Mimari:** ilk kullanımda kendini çatallayan sunucu süreci, `$TMPDIR` altında Unix soket. Durum yalnız sunucunun belleğinde; sunucu ölürse kuyruk gider.

**Kabul kararı** (`jobs.c` `next_run_job`, satır 819–925): `free_slots = max_slots − busy_slots`. Kuyruk sırayla gezilir; iş bağımlılıkları bitmişse ve `free_slots >= p->num_slots` ise başlar. Sığmayan iş atlanır, arkasındaki küçük iş başlayabilir.

**Ağırlıklı slot:** iş kaç slot istediğini söyler (`-N`), toplam `-S` / `TS_SLOTS` ile ayarlanır. Tek sayaçla "bu iş iki iş yerine geçer" denebiliyor.

**GPU çatalındaki değerli ayrıntı** (satır 846–888): boş GPU'yu sistemden sorar ama "sistemin hâlâ boş gösterdiği, başka işe verilmiş" GPU'ları kendi kaydıyla eler (`isInUse`, `broadcastUsedGpus`). Yani "ölçülen boş kaynak − az önce söz verdiğim kaynak" hesabı.

**Temizlik:** istemci bağlantısı koparsa `clean_after_client_disappeared` → `s_removejob` (`server.c` 318–360). İş sunucunun değil istemcinin çocuğudur; sunucu işin bittiğini soketten öğrenir.

**Yok:** makine sinyali (GPU dışında), duraklatma, öncelik (yalnız `-u` öne alma ve iki işi yer değiştirme).

### 1.5 nq (leahneukirchen/nq, 3135 yıldız)

Kaynak: `nq.c` (425 satır). [KOD]

Daemon yok, durum dosyası yok. Her iş `$NQDIR` içinde `,ZAMAN.PID` adlı bir çıktı dosyasıdır ve bu dosyada `flock(LOCK_EX)` tutar (satır 300–316). Yeni iş, kendinden eski bütün kilitli dosyalara `flock(LOCK_SH)` ile bekler (360–405), sonra `exec` eder (419–421).

Kilit, işin stdout/stderr'ine kopyalanmış dosya tanıtıcısında durur (331–335). İş ve o tanıtıcıyı miras alan bütün çocukları ölünce çekirdek kilidi bırakır. PID denetimi, TTL, temizlik kodu yok.

Yalnız tek sıra (1 slot). Öncelik, grup, makine sinyali yok.

### 1.6 batch / at / atrun

Kaynak: FreeBSD `libexec/atrun/atrun.c` (macOS'in `at` paketi bundan türemiştir; Apple kopyasını indiremedim, 404). [KOD — FreeBSD]

`LOADAVG_MX` 1,5 (satır 83–84). `-l` verilmemişse sınır `1,5 × çekirdek sayısı` (503–507). Her çağrıda en çok BİR batch işi koşar, o da `getloadavg() < sınır` ise (564–567). Kuyruk `/var/at/jobs` altında dosyalar. Tek sinyal 1 dakikalık yük ortalaması.

macOS'te `atrun`'ın launchd işi varsayılan kapalıdır [BİLGİ, doğrulanmadı].

### 1.7 cpulimit (opsengine/cpulimit)

Kaynak: `src/cpulimit.c`. [KOD]

100 ms'lik dilim (`TIME_SLOT 100000`, satır 72). Her dilimde süreci `twork` kadar koşturur, sonra SIGSTOP, `tsleep` kadar bekler, SIGCONT (271–300). Çalışma oranı ölçülen işlemci kullanımına göre her turda düzeltilir (246–256). Bellekle ilgisi yok.

### 1.8 Kısa notlar

- **macOS `lockf(1)`**: sistemle gelir, bir komutu dosya kilidi altında koşar (tek slot). [BİLGİ]
- **Linux tarafı** (earlyoom, nohang, systemd-oomd, Ananicy, cgroup `MemoryMax`): macOS'te karşılığı yok; `bounded_run.py` Linux'ta `systemd-run --user --scope -p MemoryMax=… -p MemorySwapMax=0` kullanıyor (aşağıda). [KOD]
- **Process Lasso (Windows, Bitsum)**: bu sınıfın en olgun ticari ürünü. ProBalance (yük altında öncelik düşürme), Watchdog kuralı ("süreç X MB'ı Y saniye aşarsa sonlandır / yeniden başlat / komut koş / kaydet"), süreç adına göre örnek sayısı sınırı, "Keep Running". [ARAMA — Bitsum dokümanı özetinden]

---

## 2. Doğrudan muadiller: birden çok AI ajanının ağır işlerini sıraya koyan araçlar

Hepsi Ekim–Kasım 2026'da çıkmış, küçük projeler. Dördünün de kodunu okudum.

### 2.1 claude-bulkhead (dooly6276/claude-bulkhead) — en gelişmişi

JS, MIT, 35 yıldız, ilk commit 13 Eki 2026, son push 14 Kas 2026. Bağımlılıksız Node hook'ları. Claude Code dışında Codex, Cursor, Gemini, Copilot, opencode için de hook dosyaları var. [KOD]

Kapsamı sira'dan geniş: kill-guard (ortak süreçleri öldürmeyi engeller), port-guard, disk-guard, checkout-guard, secrets-guard, orphan-reaper (oturum bitince yetim süreçleri toplar), wait-guard (uzun `sleep` ve `tail -f`'i engeller), uzak makinede koşma (`bulkhead remote run`), `bulkhead top` ve statusline.

**Bellek ölçümü** (`src/memory.js`): macOS'te `sysctl -n kern.memorystatus_level kern.memorystatus_vm_pressure_level`. `memorystatus_level` "sistemin boş saydığı bellek yüzdesi" diye kullanılıyor; koddaki not: `vm_stat` tahmini 48 GB'lık Mac'te 7,7 GB boş gösterirken `memory_pressure` %62 boş diyordu. Baskı düzeyi 1 normal, 2 uyarı, 4 kritik. Okunamazsa "her şey boş" sayar, yani kapı açık kalır.

**Kabul kararı** (`src/slots.js` `admit`, satır 33–49). İş kaç GB isteyeceğini bildirir (`--gb=N`):
- Hiç slot tutulmuyorsa: boş RAM `minFreeGb` üstündeyse başlar (varsayılan `min(3, RAM×%15)`).
- **RAM 24 GB'tan azsa: aynı anda tek ağır iş** (`SMALL_MACHINE_GB = 24`, "this machine has N GB; one heavy job at a time"). 16 GB'lık Mac bu kurala girer.
- En çok 8 slot.
- `kalan = boş − (150 sn'den genç işlerin bildirdiği GB toplamı) − bu işin GB'ı`. `kalan < floorGb` ise bekler (varsayılan taban `min(5, RAM×%25)`). Genç işlerin tam boyutla sayılmasının gerekçesi kodda: "they have not reached their peak yet" (`SETTLE_MS = 150 sn`).
- Windows'ta commit yüzdesi de sınır.

**Bellek tahmini** (`src/auto-queue.js` satır 9–22): araç başına sabit tablo (vitest 3, tsc 2, playwright 4, xcodebuild 6, swift 4, go 3 … varsayılan 3 GB), ayardan değiştirilebilir (`memoryGuard.estimatesGb`). Geçmişten öğrenme yok. Not: tablodaki `tsc: 2` bugünkü 7,3 GB'lık vue-tsc'yi yakalayamazdı.

**Sıra** (`slots.js` `waiterAhead`, `take`): bekleyenler `queue/<pid>.json` dosyaları. "Şu an sığabilecek en eski bekleyen" önce gider; sığmayan büyük iş arkasındaki küçükleri tutmaz.

**Slot sahipliği:** `slots/slot-N.json` içinde `pid` (sarmalayıcının PID'i), `gb`, `at`. Bayat denetimi `process.kill(pid, 0)` + 12 saat yaş sınırı (`staleReason`). Kilit `mkdir` ile, 30 sn'den eski kilit `rename` ile kırılır.

**Sarmalayıcı** (`src/slot-cli.js`): `bulkhead-slot run --gb=N --wait=DK -- <komut>` slotu alır, komutu KENDİ ÇOCUĞU olarak koşar, çıkışta slotu bırakır. Beklerken 30 sn'de bir stderr'e "#2 in line, 8 GB held by 2 jobs, 6.1 GB free" yazar ki ajan işin asılmadığını görsün. Süre dolarsa 3 koduyla çıkar.

**Hook'un iki kipi** (`src/memory-guard.js`):
- Varsayılan: RAM azsa ya da baskı ≥ 2 ise ağır komutu ENGELLER ve ajana ne yapacağını yazar: bekle, daha az işçi kullan (`--maxWorkers=2`), ya da `bulkhead-slot run --gb=N -- …` ile sıraya gir.
- `autoQueue: true`: komutu `updatedInput` ile sarmalayıcıya yeniden yazar, ajana `additionalContext` ile haber verir. `run_in_background`, `&` ile arka plana atılan ve uzun yaşayan (dev server, emulator) komutlara dokunmaz.

**Alt ajan kapısı** (`src/subagent-guard.js`, `src/pressure.js`): baskı kritikken (macOS düzey 4) yeni alt ajan başlatmayı engeller; ölçüm 5 sn önbelleklenir.

**Slot dosyalarını koruma:** ajan `slot-N.json` dosyalarına elle yazmaya/silmeye kalkarsa hook engeller ("Hand-editing slot files is how a forgotten background loop kept a slot for hours").

**Eksikleri:** swap hızı ölçümü yok (macOS'te swap hiç okunmuyor), koşan işi duraklatma/öldürme yok, işin gerçek tepe belleği ölçülmüyor, GUI yok.

### 2.2 heavy-queue (Prains/heavy-queue)

Python, MIT, 0 yıldız, 4 Eki 2026. Tek dosya `bin/heavy-queue` (163 satır). [KOD]

**Farklı tasarım kararı: komutu yeniden yazmıyor, hook'un içinde bekliyor.** `PreToolUse` hook'unun zaman aşımı 3600 sn (`hooks/hooks.json`); `acquire` slot boşalana kadar hook içinde 1 sn'de bir yoklar. README'deki gerekçeler: izin kuralları komutla birebir eşleşmeye devam eder; bekleme Bash aracının 10 dakikalık süresinden düşmez.

**Slot bırakma:** `PostToolUse`, `PostToolUseFailure`, `Stop`, `SubagentStop` hook'ları `release` çağırır. Kira dosyası `<oturum>.<ajan>.<tool_use_id>.lease`. Bırakılmayan kira için TTL 900 sn. Aynı ajanın eski kirası yeni `acquire`'da silinir ("An agent runs its heavy commands one at a time").

**Arka plan komutu:** `PostToolUse` yanıtındaki `backgroundTaskId`'den çıktı dosyasını bulur (`/tmp/claude-*/*/*/tasks/<id>.output`), `lsof -t` ile o dosyayı açık tutan süreçleri alır, kirayı `bg.<pid>-<pid>….lease` diye yeniden adlandırır; süreçlerden biri yaşadıkça kira yaşar.

**Kabul:** `len(canlı) < SLOTS and (canlı yok or boş_bellek >= MIN_FREE)`. Slot = çekirdek/4. Bellek `kern.memorystatus_level` (varsayılan en az %25). Koddaki not: "Slots count commands, not memory: two typechecks of 10 GB each still fit in two slots." ve "Memory only frees up when a running heavy command ends, so with none running don't wait."

**Eksikleri (README "Limits"):** FIFO yok, 1 saatten uzun beklemede komut slotsuz koşar, yarıda kesilen turda kira TTL'e kadar kalır.

### 2.3 agentgc (JohnWayneeee/agentgc)

Rust, MIT, 0 yıldız, 4 Kas 2026. `src/run.rs`, `src/lock.rs`. [KOD]

"No daemon. Slots are advisory file locks; the OS frees them when the holder dies." Her slot `<dir>/<havuz>/<kaynak>.<i>.lock` dosyasında `flock`; yanında `.info` (pid, komut, cwd, başlangıç) yalnız gösterim için.

- **Adlandırılmış kaynaklar:** `--resource` birden çok kez verilebilir, hepsi sıralı adla alınır (kilitlenme olmasın diye). Örnek: aynı veritabanını kullanan testler için ayrı kaynak.
- **`--min-interval`:** bir kaynakta iki başlatma arasında en az süre (hız sınırlı servisler için), kısa bir "gate" kilidiyle sıraya konur.
- **İç içe çağrı:** çocuğa `AGENTGC_HELD=<havuz>:<kaynak>` verilir; iç içe `agentgc run` aynı kaynağı ikinci kez beklemez.
- **Zaman aşımı:** `--timeout`, `--on-timeout fail|run`. Çıkış kodu 75 (sira ile aynı kod).
- `CI` ortam değişkeni varsa kuyruğu atlar.
- Hook yalnız yalın komutu yeniden yazar (`cargo test` → `agentgc run -- cargo test`); boru, `&&`, yönlendirme, tırnak içeren komuta dokunmaz. [DOK — dev.to yazısı]

**Kabul:** yalnız slot sayısı (çekirdek/4). Bellek, yük yok. Sıra adil değil ("the queue is not fair").

Ayrıca worktree/derleme artığı temizliği (`clean.rs`), süreç gözetmeni (`sup.rs`), port/DB adı taraması var.

### 2.4 bounded_run.py (sourcehawk/feature-dev-workflow, PR #47, birleştirildi)

Python, 887 satır + 1842 satır test. Hook yok; bir skill ajana "ağır komutu bununla koş" diyor. [KOD]

**Bellek slotu:** bir slot 2048 MiB (`SLOT_MIB`). Kuyruğa verilmeyen pay `max(2048, RAM/4)` (`default_reserve_mib`). Slot sayısı `(RAM − pay) / 2048`. İş `--memory 6G` der, `ceil(bütçe/slot)` slot alır (`slots_needed`). 16 GB'ta: pay 4 GB, 6 slot; 7,3 GB'lık iş 4 slot alır.

**Slot = çekirdeğin tuttuğu kilit:** `slot-NNN.lock` dosyalarında `flock`, tanıtıcı kapanınca biter (`Reservation.release`). PR metni: "The lock goes away when the wrapper stops for any reason, so no stale state exists and no cleanup is necessary." Hepsini alma işlemi `reserve.lock` altında atomik (`try_reserve`); alamazsa aldıklarını bırakır, rastgele gecikmeyle yeniden dener.

**Slot + ölçüm birlikte:** slotları aldıktan sonra ayrıca boş belleğin bütçeye yetmesini bekler (`wait_for_memory`, en çok 300 sn; süre dolarsa UYARI yazıp başlatır). macOS ölçümü `vm_stat` free + inactive + speculative.

**Tepe ölçümü ve öneri:** koşarken 1 sn'de bir `ps -A -o pgid= -o rss=` ile süreç grubunun RSS toplamını örnekler (`PeakTracker`, `group_rss_mib`), bitince `ru_maxrss` ile birleştirir, "budget 6144 MiB, peak 5210 MiB" yazar. `--measure` ile "suggested budget" verir: `tepe × 1,5` (kesin ölçümde 1,25), 256 MiB'a yuvarlanır.

**Sert sınır yalnız Linux'ta:** `systemd-run --user --scope -p MemoryMax=… -p MemorySwapMax=0`; aşan iş 137 ile ölür. macOS için PR metni: "the queue and the wait for free memory are the full protection, and the measured peak is approximate."

**`--exclusive AD`:** depo başına adlandırılmış tek kişilik kilit.

### 2.5 Diğerleri

- **cc-semaphore (patakuti):** yalnız oturumların koşuyor/bekliyor/boşta durumunu gösterir, sınırlamaz. [ARAMA]
- **"Claude Code Merge Queue":** derleme ve birleştirmeyi FIFO kilitle sıraya koyduğu yazıyor. Sayfasını açmadım. [ARAMA, doğrulanmadı]
- Çoklu ajan yöneticileri (Open Orchestrator, SwarmGit, wt-tools vb.): worktree ve oturum yönetiyor, kaynak kapısı görmedim. [ARAMA] Bu sınıf öbür ajanın payında.

### 2.6 Muadillerde olmayan, sira'da olan ya da olabilecek şeyler

- Yerel macOS menü çubuğu/pencere uygulaması, fan ve sıcaklık (hiçbirinde yok; bulkhead'de terminal `top` ve statusline var).
- Swap hızı / thrashing tespiti (hiçbirinde yok).
- Koşan işi duraklatma ya da öldürüp yeniden kuyruğa alma (hiçbirinde yok; yalnız GNU parallel/niceload'da var).
- Komutun geçmişteki tepe belleğini kendiliğinden öğrenme (bounded_run elle `--measure`, bulkhead sabit tablo).
- Sınıf başına ayrı sınır (tarayıcı 1, VM 1): bulkhead'de tek RAM bütçesi, agentgc'de adlandırılmış kaynakla yapılabilir.

---

## 3. macOS ürünleri

### 3.1 App Tamer (St. Clair Software, ücretli, kapalı kaynak)

**Ne yapıyor** [DOK — stclairsoft.com/AppTamer/help/pages/managing.html]:
- "Slow down this app if it uses more than x%" (arka planda işlemci tavanı).
- "Stop this app completely" (arka planda tamamen durdurur, öne gelince uyandırır).
- "Run this app on the CPU's efficiency cores" (Apple Silicon); Intel'de "Run this app as a low-priority process": "reduce its priority, both in terms of CPU usage and disk and network I/O".
- Öncelik kaydırıcısı: "equivalent to the unix 'nice' command".
- Belirli süre arka planda kalan uygulamayı gizleme / kapatma.
- İşlemci kullanımı uyarısı; 2.6.2'de "runaway process" sonlandırma [ARAMA].
- Yönetici parolasıyla kurulan bir yardımcı uygulama [DOK — FAQ].

**Nasıl kısıyor:**
- FAQ: "App Tamer completely stops processes, they do not respond to macOS' checks to see if they're running." [DOK] Durdurulan uygulamanın "Yanıt Vermiyor" görünmesi SIGSTOP davranışıyla uyumlu.
- 2.8.4 sürüm notu: "When it launches, App Tamer will restart processes that have been stopped by other apps or tools … This allows you to stop processes in Terminal or using other process management apps without interference." [DOK] Terminal'den "durdurulan" süreçle aynı durumu paylaşması yine SIGSTOP/SIGCONT'u gösteriyor.
- **Üretici SIGSTOP/SIGCONT adını hiçbir sayfada anmıyor.** Apple geliştirici forumunda bir yazar bunu "güçlü şüphe" diye yazmış [ARAMA]. Sonuç: SIGSTOP/SIGCONT döngüsü çok olası ama **doğrulanmadı**.
- Verimlilik çekirdeği özelliğinin `taskpolicy`'nin kullandığı `setpriority` API'siyle yapıldığı bir Japonca özet sitesinde geçiyor [ARAMA]; üreticinin açtığım blog yazısında API adı yok. **Doğrulanmadı.** Howard Oakley (eclecticlight.co): App Tamer ve `taskpolicy` iş parçacıklarını yalnız düşürebilir (E çekirdeğe), yükseltemez [ARAMA].

**sira için değeri:** "ön plandaki işi koru, arka plandakini kıs" fikri ve E çekirdeğe indirme. Bellek için bir şey yapmıyor.

### 3.2 AppPolice (açık kaynak, eski; Intel derlemesi)

Kaynak: AppPolice/AppPolice `AppPolice/C/proc_cpulim.c`. [KOD]

App Tamer'ın "yavaşlat" özelliğinin açık kaynak karşılığı. 30 ms'lik zamanlama aralığı (satır 49). Her aralıkta `proc_pidinfo(pid, PROC_PIDTASKINFO)` ile işlemci süresini okur (286), uyku süresini `sleep_time += work_time × (yük − sınır) / max(yük, sınır)` ile düzeltir (318), `kill(pid, SIGSTOP)` (362), `nanosleep`, `kill(pid, SIGCONT)` (390). Yani SIGSTOP/SIGCONT görev döngüsü.

### 3.3 Stats (exelban/stats, açık kaynak, MIT, 43 466 yıldız)

- **Bellek** (`Modules/RAM/readers.swift`) [KOD-özet]: `host_statistics64(HOST_VM_INFO64)`; `kern.memorystatus_vm_pressure_level` (2 = uyarı, 4 = kritik); `kern.memorystatus_level` (baskı yüzdesi = 100 − değer); `vm.swapusage`. Kullanılan = active + inactive + speculative + wired + compressed − purgeable − external.
- **Süreç listesi** [KOD-özet]: `/usr/bin/top -l 1 -o mem -stats pid,command,mem` çıktısını ayrıştırıyor; alt süreçleri sorumlu sürece bağlamak için `responsibility_get_pid_responsible_for_pid` (dlsym ile).
- **Fan** (`SMC/Helper/main.swift`) [KOD]: yetkili yardımcı bir XPC servisi (`NSXPCListener(machServiceName: "eu.exelban.Stats.SMC.Helper")`), `setFanMode` / `setFanSpeed` / `resetFanControl`. Bağlanan sürecin kod imzasını denetliyor (`codeSigningMatches(auditToken:)`). sira'nın setuid `sira-fan` ikilisine göre daha dar bir yüzey.
- RAM ve CPU modüllerinde eşik bildirimi dosyaları var (`notifications.swift`); içini okumadım.

**sira için değeri:** ölçüm kodunun başvuru kaynağı, baskı düzeyini ve `memorystatus_level`'ı gösterme, yardımcı süreç güvenliği.

### 3.4 iStat Menus 7 (Bjango, ücretli)

Bellek menüsünde baskı, kullanım, süreçler ve swap gösteriyor; "Rules" sekmesiyle CPU, bellek, disk, ağ, sensör, pil olayları için geçici ya da kalıcı bildirim kuruluyor [ARAMA + DOK başlığı bjango.com/help/istatmenus7/rules]. Hangi API'yi kullandığı açık değil. Süreç kısma ya da kuyruk yok.

**sira için değeri:** kural tabanlı bildirim ("bellek baskısı uyarıya geçti", "swap X GB'ı aştı").

### 3.5 Sensei (Cindori)

Pano, menü çubuğu izleyicisi (CPU, GPU, pil, depolama), sıcaklık ve fan hızı izleme, temizlik, kaldırıcı, TRIM [DOK — cindori.com/sensei]. Süreç kısma, kuyruk ya da bellek baskısına tepki sayfada yok.

### 3.6 TG Pro (Tunabelly)

"Auto Boost": kural başına sıcaklık eşiği + fan hızı; elle ve "Max" kipi; sıcaklık bildirimi ve e-posta uyarısı; CSV günlük; Apple Silicon çekirdek sıcaklıkları; fan/sensör/pil tanılama [DOK — tunabellysoftware.com/tgpro]. Süreç kısma yok.

**sira için değeri:** fan için tek kip yerine kural listesi; ölçümleri CSV'ye yazma.

### 3.7 Macs Fan Control, Turbo Boost Switcher, "memory cleaner" araçları

Bu oturumda sayfalarını açmadım, hepsi [BİLGİ, doğrulanmadı]:
- Macs Fan Control: sensöre bağlı ya da sabit fan hızı. sira'nın fan kipleriyle aynı iş.
- Turbo Boost Switcher: Intel'de Turbo Boost'u kapatır; Apple Silicon'da karşılığı yok.
- "Memory cleaner" türü araçlar: dosya önbelleğini boşaltır (`purge` benzeri). Swap dolu ve sıkıştırıcı doluyken işe yaramaz; sira için alınacak bir şey görmüyorum.

### 3.8 Sistemle gelen araçlar [BİLGİ; ayrıntısı öbür ajanın payında]

`taskpolicy -b` (arka plan QoS, E çekirdek), `nice`/`renice`, `memory_pressure`, `vm_stat`, `lockf`.

---

## 4. Karşılaştırma tablosu

| Araç | Durum nerede | Kabul sinyali | Slot sahipliği / temizlik | Öncelik, grup, bağımlılık | Duraklatma |
|---|---|---|---|---|---|
| GNU parallel | ebeveyn süreç | slot + anlık yük + swap hızı + boş bellek + özel betik | ebeveyn çocukları toplar | yok | var: SIGSTOP (memsuspend), öldür + yeniden kuyruk (memfree) |
| niceload | sarmalayıcı süreç | başlatma ve koşma eşikleri (yük, bellek, swap, IO) | sarmalayıcı | yok | var: sert/yumuşak SIGSTOP |
| sem (parallel) | dosya (hard link) | yalnız sayı | PID canlılık, zaman aşımında çalma | yok | yok |
| pueue | daemon + state.json | yalnız grup slotu | daemon ebeveyn, `try_wait` | öncelik, grup, bağımlılık | var: elle, SIGSTOP gruba |
| task-spooler | sunucu belleği | ağırlıklı slot (+GPU) | istemci soketi kopunca | bağımlılık, öne alma | yok |
| nq | dosya + flock | sıra (1 slot) | çekirdek kilidi bırakır | yok | yok |
| batch/atrun | dosya | 1 dk yük ortalaması < 1,5×çekirdek | — | kuyruk harfi | yok |
| claude-bulkhead | dosya (slot/queue json) | bildirilen GB + boş RAM tabanı + yerleşme süresi + baskı düzeyi; <24 GB'ta tek iş | PID canlılık + 12 sa | "sığan en eski" | yok |
| heavy-queue | dosya (lease) | slot + boş bellek yüzdesi | PostToolUse + TTL + lsof | yok (FIFO değil) | yok |
| agentgc | dosya + flock | yalnız slot, adlı kaynak, en az aralık | çekirdek kilidi bırakır | yok | yok |
| bounded_run.py | dosya + flock | bellek slotu (2 GiB) + boş bellek beklemesi | çekirdek kilidi bırakır | adlı tekil kilit | yok (Linux'ta sert sınır) |
| App Tamer | uygulama | — (kuyruk değil) | — | — | var: durdur / yavaşlat / E çekirdek |
| sira (bugün) | dosya (bilet json) | sınıf slotu + CPU% + bellek% | PID + başlangıç zamanı | öne alma, sınıf | yok |

---

## 5. sira için çıkan fikirler (ayrıntılı)

1. **İşe bellek biç, RAM bütçesiyle kabul et.** Kaynak: claude-bulkhead `slots.js admit`, bounded_run `slots_needed`, task-spooler `num_slots`. Kural: `boş − genç işlerin biçilen belleği − bu iş ≥ taban`. 16 GB'ta bulkhead'in "24 GB altı tek ağır iş" kuralı da doğrudan uygulanabilir.
2. **Yerleşme süresi.** Yeni başlayan iş tepe belleğine ulaşmadan ölçüm "boş" gösterir. bulkhead 150 sn boyunca biçilen değeri ölçümden düşüyor; task-spooler GPU çatalı aynı şeyi "söz verilmiş ama henüz dolmamış kaynak" kaydıyla yapıyor. sira'nın 5 sn'lik `aralik`'ı bunun çok zayıf hali.
3. **Tepe belleği ölç, komut başına öğren.** Kaynak: bounded_run `PeakTracker` (süreç grubu RSS örneklemesi + `ru_maxrss`, öneri = tepe × 1,5). sira'da `gunluk.jsonl` zaten süre tutuyor; yanına tepe bellek yazılırsa bulkhead'in sabit tablosundan iyi bir tahmin çıkar. Bunun için sira'nın komutu çocuk olarak koşan bir sarmalayıcı olması gerekir (bkz. 7).
4. **Swap doluluğuna değil swap hızına ve baskı düzeyine bak.** Kaynak: GNU parallel `--noswap` (bir saniyede swapins × swapouts > 0), niceload'un log ölçeği; bulkhead ve Stats `kern.memorystatus_vm_pressure_level`. Ölçüm okunamıyorsa parallel kapıyı kapalı tutuyor, bulkhead açık tutuyor; sira bilinçli seçmeli.
5. **Yumuşatılmış CPU% yerine anlık koşabilir süreç sayısı.** Kaynak: parallel `loadavg` (ps durumundan sayım, gerekçesi kodda). Thrashing'de CPU eşiğinin kendini kilitlemesi sorununa cevap: sistem zamanı yüksekken CPU%'yi kapı olarak kullanmak yerine baskı/swap sinyaline geçmek.
6. **Yalnız kabul değil, koşarken müdahale.** Kaynak: parallel `--memsuspend` (hepsini durdur, en eskileri kademeli devam ettir), `--memfree` (en genci öldür, komutu değiştirmeden kuyruğa geri koy), niceload sert/yumuşak kip. "Öldürülen işi ajan daha büyük heap ile yeniden başlatıyor" sorununa parallel'in cevabı: yeniden denemeyi zamanlayıcı yapar. sira'da karşılığı: ayrı çıkış kodu + ajana net ileti (bulkhead'in engelleme iletisi gibi: "bekle, daha az işçi kullan, aynı komutla sıraya gir") ve komuttaki heap bayrağını biçilen belleğe yansıtmak. Uyarı: SIGSTOP belleği boşaltmaz, yalnız çekişmeyi keser; durdurulan iş Bash aracının süresini yemeye devam eder.
7. **Sarmalayıcı = ebeveyn.** bulkhead-slot, agentgc, bounded_run ve parallel komutu kendi çocuğu olarak koşuyor. sira'nın `sira al && { … }` düzeninde sira komut başlamadan çıkıyor; işin PID'ini, süreç grubunu, tepe belleğini ve çıkış kodunu bilen kimse kalmıyor. Ölçme, duraklatma, öldürme ve günlük için gözetmen şart; bu daemon olmadan da olur.
8. **Slotu çekirdek tutsun.** Kaynak: nq, agentgc `lock.rs`, bounded_run. `flock` tanıtıcı kapanınca biter; bayat kayıt, PID yeniden kullanımı, TTL derdi yok. Gösterim için yanına `.info` dosyası (agentgc). bulkhead'in notu da önemli: ajanların slot dosyalarını elle "temizlemesi" gerçek bir arıza kaynağı, hook ile engellenmiş.
9. **Bekleme hook'ta mı, komutta mı.** heavy-queue hook içinde bekliyor: komut değişmiyor, izin kuralları bozulmuyor, bekleme Bash süresinden düşmüyor. Bedeli: slotu bırakmak için PostToolUse/Stop'a ve TTL'e muhtaç, arka plan işini `lsof` ile izliyor. sira'nın yeniden yazma yolu sahipliği sağlam tutuyor. İkisi birleştirilebilir.
10. **Ajana görünürlük.** bulkhead beklerken 30 sn'de bir sıra ve boş bellek satırı basıyor; kritik baskıda yeni alt ajanı engelliyor; uzun `sleep`'i engelliyor.
11. **Geniş uygulama olacaksa pueue'dan alınacaklar:** grup başına paralellik ve durum, öncelik, bağımlılık, grubu duraklatma, hata olunca grubu durdurma, çökme sonrası "koşanlar öldü sayılır, kuyruk duraklatılır" kuralı, iş bitince callback, atomik `state.json`.
12. **Adlandırılmış kaynak ve iç içe çağrı.** agentgc: birden çok kaynak sıralı adla alınır; çocuğa `AGENTGC_HELD` verilir, iç içe çağrı kilitlenmez. sira'da `sira kos` içinden başka ağır komut çağrılırsa aynı sorun çıkar.
13. **Fan yardımcısı.** Stats XPC servisi + çağıranın kod imzası denetimi; setuid ikiliden daha dar.

---

## 6. Doğrulanamayanlar

- App Tamer'ın SIGSTOP/SIGCONT kullandığı: üretici yazmıyor; davranış ve sürüm notları uyumlu, kesin değil.
- App Tamer'ın E çekirdek özelliğinin hangi API ile yapıldığı (`setpriority`/`PRIO_DARWIN_BG` iddiası yalnız arama özetinde).
- Apple'ın kendi `atrun` kaynağı (FreeBSD kopyasını okudum); macOS'te varsayılan kapalı olduğu.
- Stats'ın RAM okuyucusunu ham dosyadan değil özetleyici üzerinden okudum; satır numarası veremiyorum.
- iStat Menus, Macs Fan Control, Turbo Boost Switcher, memory cleaner araçlarının iç işleyişi ve API'leri.
- Process Lasso ayrıntıları ve "Claude Code Merge Queue": yalnız arama özeti.
- task-spooler'ın özgün (çatalsız) sürümü okunmadı; `-N` ağırlıklı slotun özgün sürümde de olduğu doğrulanmadı.
- `kern.memorystatus_level`'ın bugünkü arıza anında ne göstereceği (swap doluyken): bulkhead ve heavy-queue buna güveniyor ama ben ölçmedim; öbür ajanın konusu.
- Muadil projelerin hiçbirini koşmadım; yalnız kod okudum. Yıldız sayıları ve tarihler GitHub API'sinden, 17 Kas 2026.

---

## 7. Kaynak listesi

- GNU parallel 20261022: https://ftpmirror.gnu.org/parallel/parallel-latest.tar.bz2 (`src/parallel`, `src/niceload`)
- pueue: https://github.com/Nukesor/pueue (commit 4e53025)
- task-spooler (çatal): https://github.com/justanhduc/task-spooler
- nq: https://github.com/leahneukirchen/nq
- atrun (FreeBSD): https://github.com/freebsd/freebsd-src/blob/main/libexec/atrun/atrun.c
- cpulimit: https://github.com/opsengine/cpulimit
- AppPolice: https://github.com/AppPolice/AppPolice
- Stats: https://github.com/exelban/stats
- claude-bulkhead: https://github.com/dooly6276/claude-bulkhead (commit 366f4a4)
- heavy-queue: https://github.com/Prains/heavy-queue (commit 0cf7588)
- agentgc: https://github.com/JohnWayneeee/agentgc (commit 8882c31), https://dev.to/ghost_wayne/queue-heavy-builds-for-parallel-claude-code-agents-3832
- bounded_run.py: https://github.com/sourcehawk/feature-dev-workflow/pull/47
- App Tamer: https://stclairsoft.com/AppTamer/help/pages/managing.html , https://stclairsoft.com/AppTamer/faq.html , https://stclairsoft.com/AppTamer/release.html
- TG Pro: https://www.tunabellysoftware.com/tgpro/
- Sensei: https://cindori.com/sensei
- iStat Menus kuralları: https://bjango.com/help/istatmenus7/rules/
- eclecticlight (QoS, E çekirdek): https://eclecticlight.co/2025/05/09/what-is-quality-of-service-and-how-does-it-matter/
- Process Lasso: https://bitsum.com/server/features/
