# Araştırma 3: Olgun zamanlayıcıların kaynak modeli ve çoklu AI ajan araçları

Tarih: 17 Kas 2026. Amaç: `sira`'nın "her ağır iş 1 slot" modelinin yerine ne konacağını bulmak.

Kaynak etiketleri:
- **[KOD]** kaynak kodu bu oturumda indirip okudum (dosya yolu ve satır verildi).
- **[DOKÜMAN]** resmi dokümanda yazıyor, bu oturumda okudum.
- **[BLOG/ARAMA]** blog, forum ya da arama sonucu özeti; birincil kaynaktan doğrulamadım.
- **[DOĞRULANMADI]** bu oturumda doğrulayamadım; bilgi eski bilgime ya da dolaylı kaynağa dayanıyor.

İndirilen dosyalar: `/private/tmp/claude-501/-Users-omerfarukgezer/afd6fa60-5025-4c01-a7f0-a7d40c8e307a/scratchpad/arastirma-3/` (bazel, ninja, make, cargo, diger, repolar).

---

## 1. Build sistemleri

### 1.1 Bazel (en yakın örnek)

Dosyalar (hepsi `bazelbuild/bazel` master, `src/main/java/com/google/devtools/build/lib/...`):

**Kaynak modeli: `ResourceSet`** [KOD] `actions/ResourceSet.java`
- Bir iş tek sayı değil, bir harita taşır: `Map<String, Double> resources` + `localTestCount` + `workerKey`. Sabit anahtarlar `cpu` ve `memory` (MB). Başka adlı kaynak da eklenebilir (GPU, emülatör gibi).
- `ResourceSet.createWithRamCpu(memoryMb, cpu)`, `ResourceSet.create(memoryMb, cpu, localTestCount)`.

**Makine bütçesi** [KOD] `exec/ExecutionOptions.java` satır 410–417, `actions/LocalHostComputeResources.java`
- Varsayılan: `cpu = availableProcessors`, `memory = 0.67 × fiziksel RAM`. Yani Bazel varsayılan olarak RAM'in üçte birini kendine yasaklar.
- `--local_resources=memory=HOST_RAM*.5`, `--local_resources=cpu=HOST_CPUS-1` gibi ifadelerle değişir. Master'da tek bayrak `--local_resources`; `--local_ram_resources`, `--local_cpu_resources` ve `--experimental_local_memory_estimate` master'daki `ExecutionOptions.java` içinde yok (kaldırılmış). Ne zaman kaldırıldığına bakmadım [DOĞRULANMADI].

**İş başına tahmin nereden geliyor**
- Hiçbir şey bilinmiyorsa: `AbstractAction.DEFAULT_RESOURCE_SET = createWithRamCpu(250, 1)` [KOD] `actions/AbstractAction.java:79`.
- Test boyutu → kaynak [KOD] `analysis/test/TestTargetProperties.java` satır 43–47:
  - small `create(20, 1, 1)`, medium `create(100, 1, 1)`, large `create(300, 1, 1)`, enormous `create(800, 1, 1)` (bellek MB, cpu, test sayısı).
  - Yani kullanıcı işe "tişört bedeni" verir, sistem bunu sayıya çevirir. Ayar ile bedenin değeri değiştirilebilir (`testConfiguration.getTestResources(size)`).
- Açık bildirim: `resources:<ad>:<miktar>` etiketi, ör. `resources:memory:4096`, `resources:cpu:4` [KOD] `actions/ExecutionRequirements.java` satır 162–166, 191–250. Bedenin üstüne yazar.
- Girdiye göre formül: C++ derleme için `80 + 0.7 × girdi sayısı` MB [KOD] `rules/cpp/CppCompileAction.java` satır 1365–1397. Yorumu: "C ve K öyle seçildi ki işlerin %95'inden fazlası C + K × inputs MB'tan az kullandı". Yani geçmiş ölçümden P95 çıkarılmış sabit bir formül.

**Kabul mantığı** [KOD] `actions/ResourceManager.java`
- `acquire()` (514–549): önce kalıcı yetersizlik kontrolü. İstek bütçenin tamamından büyükse ve `--allow_one_action_on_resource_unavailable` kapalıysa iş kuyruğa bile girmez, açık hata alır: "The `%s` resources are not enough to fulfill the request. To allow Bazel to bypass this limitation, please adjust the --local_resources flag..." (638–655). Yani "asla sığmaz" ile "şimdi sığmıyor" ayrılmış.
- `areResourcesAvailable()` (673–728): her kaynak için `kullanılan + istenen ≤ bütçe`. Bir kaynak sığmıyorsa iş bekler. Çok boyutlu: bellek sığar ama cpu sığmazsa yine bekler.
- İyimserlik payı: `MIN_NECESSARY_RATIO` cpu için 0.6 (195–197). Karşılaştırmada isteğin %60'ı aranır, ama defterde tamamı düşülür. Bellek için pay yok (1.0).
- En az bir iş kuralı: `allowOneActionOnResourceUnavailable` açıksa ve o kaynaktan hiç kullanılan yoksa istek bütçeyi aşsa da kabul edilir (658–669). Varsayılan `true`, yorumda "varsayılanı false'a çevirilecek" TODO'su var (`ExecutionOptions.java` 629–636).
- Sıra: `processWaitingRequests()` (592–613) bekleyen listeyi baştan sona dolaşır ve **sığan her isteği** başlatır. Yani katı FIFO değil, ilk sığan girer (first-fit). Büyük iş bekleyebilirken arkasındaki küçük iş geçer. Büyük iş için rezervasyon ya da yaşlanma yok; açlık riski var.
- Öncelik sınıfları: `LOCAL` FIFO, `DYNAMIC_*` LIFO (164–168, 537–547).

**Canlı yüke göre kabul (deneysel)** [KOD] `ResourceManager.java` 231–302, 730–771; `actions/MachineLoadProvider.java`
- `--experimental_cpu_load_scheduling`, `--experimental_memory_load_scheduling`, pencere `--experimental_cpu_load_scheduling_window_size` varsayılan 5000 ms.
- Formül: `etkin kullanım = makinenin o anki ölçümü + pencere tahmini`. Pencere tahmini, son pencerede başlatılmış işlerin `ResourceSet` toplamı. Yorum: "henüz yük ölçümüne yansımamış işlerin baskısını telafi etmek için".
- Bellek: `isMemoryAvailable()` → `pencereTahmini + şu anki sistem kullanımı + istek ≤ bütçe`.
- Ayrıca `MAX_ACTIONS_PER_CPU = 3` üst sınırı (198, 740).
- Bilinen kusur yorumu: "Bazel'in yükü ile makinedeki diğer süreçlerin yükünü ayıramıyor".
- macOS'ta bellek ölçümü `osBean.getTotalMemorySize() - getFreeMemorySize()`; Linux'taki gibi cache düzeltmesi yok (`MachineLoadProvider.java`). macOS için kaba kalır.

**sira için çıkarım:** Bazel'in tam modeli sira'ya oturuyor: (a) çok boyutlu istek, (b) beden + açık etiket + formül ile tahmin, (c) defter (taahhüt) + canlı ölçüm + "yeni başlayanların payı" penceresi, (d) "asla sığmaz" için ayrı ve açıklayıcı hata, (e) "boş makinede en az bir iş" kuralı.

### 1.2 Ninja

- `-l N` yük ortalaması sınırı [KOD] `src/real_command_runner.cc` 60–88 (`RealCommandRunner::CanRunMore`): `kapasite = min(parallelism - koşan, max_load_average - GetLoadAverage())`. Kapasite 0 ve hiçbir şey koşmuyorsa 1 yapılır ("Ensure that we make progress").
- `pool` [KOD] `src/state.h` 32–90, `src/state.cc` 26–52: adlı havuz, `depth` kapasite. Havuz, zamanlanmış işlerin **ağırlık toplamını** tutar; `current_use_ + edge->weight() > depth_` ise iş havuzun gecikme kümesine girer. Ağırlık altyapısı var ama `Edge::weight()` şu an hep 1 döner (`src/graph.h:242`). Yerleşik `console` havuzu derinlik 1.
- Doküman örneği: `pool link_pool depth = 4` [DOKÜMAN] `doc/manual.asciidoc` 859–930. Tipik kullanım: bağlama (link) adımları çok bellek yediği için ayrı havuzda 1–4 ile sınırlanır.
- Ninja artık GNU make jobserver'ına hem istemci hem sunucu olabiliyor (`--jobserver-pool`, `enable_jobserver_pool = 1`) [KOD] `src/jobserver.h`, [DOKÜMAN] manual 194–240, 1045.

**Çıkarım:** havuz = sayılabilir adlı kaynak. sira'nın `tarayici: 1`, `vm: 1` sınırları zaten havuz. "Ağır iş 2" ise havuz değil, bellek/cpu bütçesi olmalı. Ağırlıklı havuz fikri (iş 1 değil w birim tutar) ucuz bir ara adım.

### 1.3 GNU make

- `-l` [KOD] `src/job.c` 2034–2160 (`load_too_high`):
  - Linux'ta `/proc/loadavg`'in "şu an koşan süreç sayısı" alanına bakar (1 dk ortalamasına değil).
  - Diğer sistemlerde (macOS) `getloadavg` + düzeltme: `tahmin = yük + 0.25 × (bu saniyede başlattığım iş + 0.25 × geçen saniyedekiler)`. Yani yük ortalaması geç tepki verdiği için kendi yeni başlattıklarını üstüne ekler. Bazel'in pencere tahminiyle aynı fikir.
  - Çağrıldığı yer (1597): `job_slots_used > 0 && load_too_high()`. Hiç iş koşmuyorsa yüke bakmaz; en az bir iş kuralı.
- Jobserver protokolü [DOKÜMAN] `doc/make.texi` 12600–12742 ("Sharing Job Slots with GNU make", "POSIX Jobserver Interaction"):
  - Üst make bir boru (4.4'ten beri adlı boru, `--jobserver-auth=fifo:PATH`) açar, içine her boş slot için 1 baytlık jeton koyar. Yol `MAKEFLAGS` ortam değişkeniyle çocuklara geçer.
  - Slot almak = borudan 1 bayt okumak, bırakmak = aynı baytı geri yazmak.
  - **Örtük slot:** "make'in başlattığı her komutun, başlamadan önce ayrılmış bir örtük slotu vardır." Araç jobserver'a hiç sormadan 1 iş koşabilir; fazlası için jeton okur. Örtük slot geri yazılmaz.
  - Hata halinde bile jetonlar geri yazılmalı (SIGINT dahil), yoksa slot build sonuna kadar kaybolur.
- **sira'nın iç içe komutları için model:** bilet sahibi kabuk, çocuklarına `SIRA_BILET=<id>` ortam değişkenini miras bırakır. Çocuk süreçten gelen `sira al` bunu görürse yeni bilet açmaz, ebeveynin örtük slotunu kullanır. Çocuk ek paralellik istiyorsa (ör. betik içinde ikinci bir test) ek pay ister. Böylece `build.sh` içinden çağrılan `go test` kendi ebeveynini beklerken kilitlenmez (şimdiki koruma yalnız metinde `sira al` arıyor).
- Ek fırsat: sira kendi jobserver borusunu açıp `MAKEFLAGS=--jobserver-auth=fifo:...` ihraç ederse make, cargo ve ninja (jobserver destekli sürüm) makine çapında toplam iş parçacığı sınırına uyar. Go, vitest, tsc bu protokolü bilmez; onlar için ayrı ortam değişkeni gerekir (bkz. 1.7). Denenmedi [DOĞRULANMADI].

### 1.4 Cargo

- [KOD] `src/cargo/core/compiler/job_queue/mod.rs` (0.80.0 etiketi; master'da dosya yolu değişmiş, 404 aldım) modül yorumu:
  - Cargo ve rustc tek jobserver'ı paylaşır; jobserver ortamdan (make'ten) gelir ya da Cargo kendisi açar. "Toplam jeton sayısı her zaman N ile sınırlı olmalı."
  - "1 cargo → N rustc": Cargo, rustc'nin iç paralelliğini (LLVM iş parçacıkları) bilmez, onlar da aynı jobserver'dan jeton ister.
  - Zamanlama: "The current scheduling algorithm is not really polished." Maliyet sabit yer tutucu. Yorumdaki fikir: "build zamanlarını bir yere kaydedip sonraki build'de geçmişe bakarak PGO benzeri önceliklendirme". Yani geçmişten tahmin Cargo'da da yapılmamış, yalnız niyet.
- [KOD] `rust-lang/jobserver-rs` `src/lib.rs`: "özünde süreçler arası bir semafor". Bellek kavramı yok.

### 1.5 Gradle

- [DOKÜMAN] docs.gradle.org/current/userguide/build_environment.html:
  - `org.gradle.workers.max` varsayılan: işlemci sayısı.
  - `org.gradle.parallel` varsayılan false.
  - `org.gradle.jvmargs` varsayılan `-Xmx512m -XX:MaxMetaspaceSize=384m` (daemon'ın kendi yığını).
  - `org.gradle.priority` = low | normal: daemon ve başlattığı süreçlerin zamanlama önceliği.
  - Daemon boşta 3 saat sonra kapanır.
- Bellek farkındalığı: bu sayfada yok. Gradle'ın daemon sağlık izlemesi ve worker süreçlerinin bellek ayarı (`forkOptions.memoryMaximumSize`) hakkında bu oturumda okuma yapmadım [DOĞRULANMADI].
- Çıkarım: `org.gradle.priority=low` fikri sira'da karşılığı olan bir şey: kuyruktan geçen işi düşük öncelikle (nice / taskpolicy) başlatmak. Bunun macOS ayrıntısı öbür ajanın konusu.

### 1.6 Buck2

- Resmi doküman sayfasını bulamadım (denediğim adres 404). Tek bulgu üçüncü taraf bir PR açıklaması [BLOG/ARAMA] github.com/amutable-systems/tine/pull/282: resource control açılınca daemon systemd scope'una, her eylem kendi cgroup'una girer; bellek baskısında "en yeni eylemleri dondurup baskı düşünce çözen" bir askıya alma seçeneği anlatılıyor. Ayar adları ve davranış **[DOĞRULANMADI]**. Linux cgroup'a dayanıyor, macOS'ta karşılığı yok.
- Fikir olarak değerli: baskı anında öldürmek yerine **en yeni işi dondurmak** (macOS'ta SIGSTOP/SIGCONT). Dondurulan işin belleği sıkıştırılıp swap'a gidebilir, yani bedeli var; öldürmekten ucuz mu, ölçmek gerekir.

### 1.7 Turborepo, Nx, Jest, Vitest

- Turborepo [DOKÜMAN] turborepo.dev/docs/reference/run: `--concurrency` varsayılan 10; tam sayı ya da `50%` gibi yüzde (mantıksal işlemci sayısına göre). Bellek kavramı yok.
- Nx [DOKÜMAN] nx.dev/docs/reference/nx-json: `parallel` "aynı anda koşan en çok hedef sayısı". Sayfa varsayılanı yazmıyor (3 diye biliyorum [DOĞRULANMADI]). Bellek farkındalığı yok.
- Jest [DOKÜMAN] jestjs.io/docs/configuration:
  - `maxWorkers`: tek koşuda çekirdek − 1, watch kipinde çekirdeklerin yarısı ("makineni kilitlemesin diye"). Yüzde kabul eder (`'50%'`).
  - `workerIdleMemoryLimit` (varsayılan tanımsız): işçi bir test dosyasını bitirince belleğine bakılır, sınırı aştıysa işçi öldürülüp yeniden başlatılır. Değer: ≤1 ise sistem belleğinin oranı, >1 ise bayt, ya da `50%`, `65MB`, `1GiB`.
- Vitest [DOKÜMAN] vitest.dev/config/vmmemorylimit: `vmMemoryLimit` varsayılan `1 / maxWorkers` (sistem belleği işçilere eşit bölünür); yalnız `vmForks`/`vmThreads` havuzlarında; aşılınca işçi geri dönüştürülür. "Varsayılana güvenmek yerine elle vermek daha iyi."
- Çıkarım: bu araçların hepsi kendi içinde "çekirdek sayısı kadar işçi" varsayar. 27 oturumlu makinede her biri 7 işçi açarsa toplam hesap bozulur. sira bilet verirken işe **cpu payı** da biçip bunu araca ortam değişkeni/bayrakla iletebilir: `GOMAXPROCS`, `go test -p`, `--maxWorkers`, `NODE_OPTIONS=--max-old-space-size`. Hangi değişkenin hangi araçta geçerli olduğunu tek tek doğrulamadım [DOĞRULANMADI].
- Bellek bildirimi için hazır sinyal: komut satırındaki `--max-old-space-size=N` ya da `NODE_OPTIONS`. Bugünkü arızada ajan heap'i büyüterek yeniden koştu; bu değer komutta açıkça yazıyor. sira bunu iş bellek isteğinin **alt sınırı** olarak okuyabilir (Bazel'in `resources:memory:N` etiketinin karşılığı).

---

## 2. Küme ve CI zamanlayıcıları

### 2.1 Kubernetes

- requests / limits: zamanlayıcı düğüme `requests` toplamına göre yerleştirir (bin-packing), çalışma anında `limits` uygulanır. İstek = taahhüt, sınır = tavan. [DOĞRULANMADI bu oturumda, genel bilgi]
- Düğüm baskısı tahliyesi [DOKÜMAN] kubernetes.io/docs/concepts/scheduling-eviction/node-pressure-eviction/:
  - Sinyal: `memory.available`; varsayılan sert eşik `memory.available<100Mi`.
  - Yumuşak eşik + bekleme süresi, sert eşik + anında kapatma (0 sn).
  - Tahliye sırası: (1) kullanımı isteğini aşıyor mu, (2) pod önceliği, (3) kullanımın isteğe oranı. "İsteğini aşan BestEffort/Burstable önce; isteğinin altında kalan Guaranteed/Burstable en son."
  - Salınım koruması: `eviction-pressure-transition-period` varsayılan 5 dk; baskı durumu bu süre dolmadan "geçti" sayılmaz.
  - `evictionMinimumReclaim`: eşiğin altına inince durmaz, belirli miktar geri kazanana kadar devam eder.
  - OOM puanı: Guaranteed −997, BestEffort 1000, Burstable isteğin makine belleğine oranından.
- VPA (Vertical Pod Autoscaler) — **geçmişten istek tahmini** [KOD] `kubernetes/autoscaler` `vertical-pod-autoscaler/pkg/recommender/`:
  - `config/config.go` 127–136: `SafetyMarginFraction 0.15`, `PodMinMemoryMb 250`, `TargetCPUPercentile 0.9`, `TargetMemoryPercentile 0.9`, alt sınır P50, üst sınır P95.
  - `logic/recommender.go` 132–148: hedef = yüzdelik kestirici + güvenlik payı.
  - `model/aggregations_config.go` 66–81: bellek için 24 saatlik aralıklarda **tepe** kullanım örneği, 8 aralık; histogram kovası her adımda %5 büyür; örnek ağırlığı 24 saat yarı ömürle söner; `DefaultOOMBumpUpRatio 1.2`, `DefaultOOMMinBumpUp 100 MiB`.
  - `model/container.go` 205–228 `RecordOOM`: OOM olunca gerçek ölçüm yerine yapay örnek eklenir: `max(istek, tepe) × 1.2` ya da `+100 MiB`, hangisi büyükse. Yorum: ardışık OOM'larda önerinin kontrolsüz büyümemesi için bir önceki OOM tepesi hesaba katılmaz.
- **sira için tarif:** her `(proje kökü, normalleştirilmiş komut)` anahtarı için tepe bellek (süreç ağacı ayak izi) örneklerini günlüğe yaz; tahmin = sönen ağırlıklı P90 × 1.15; iş bellekten öldüyse yapay örnek `tepe × 1.2`. Hiç örnek yoksa sınıf bedeni.

### 2.2 Nomad

- [DOKÜMAN] developer.hashicorp.com/nomad/docs/job-specification/resources: varsayılan `cpu = 100` MHz, `memory = 300` MB. `memory` sert sınırdır; `memory_max` verilirse `memory` rezervasyon, `memory_max` sert sınır olur (bellek aşırı taahhüdü). "Çekişme sürerse Nomad aşırı taahhütlü işleri öldürüp başka istemciye yeniden zamanlayabilir."
- Çıkarım: iki sayı fikri. **rezervasyon** (tipik, P50–P90) kabul hesabında, **tavan** (en kötü) baskı anında kurban seçiminde kullanılır.

### 2.3 Slurm

- Çok etkenli öncelik [DOKÜMAN] slurm.schedmd.com/priority_multifactor.html: öncelik = ağırlıklı toplam (yaş, fairshare, iş büyüklüğü, bölüm, QOS) − nice.
  - Yaş: işin kuyrukta beklediği süre; `PriorityMaxAge`'de (varsayılan 7 gün) 1.0'a doyar.
  - Fairshare: 0–1 arası; az hizmet almış hesap öne geçer. Geçmiş kullanım `PriorityDecayHalfLife` (varsayılan 7 gün) ile söner.
  - İş büyüklüğü: `PriorityFavorSmall=YES` küçük işi öne alır.
- Backfill [DOKÜMAN] slurm.schedmd.com/sched_config.html: "Düşük öncelikli iş, daha yüksek öncelikli hiçbir işin beklenen başlangıcını geciktirmiyorsa başlatılır." Başlayamayan yüksek öncelikli iş için kaynak **rezerve** edilir. "Backfill'in iyi çalışması için makul doğrulukta süre sınırları önemlidir." `bf_max_job_user`: kullanıcı başına backfill sınırı.
- **sira için:** Bazel'in first-fit'i büyük işi aç bırakabilir. Slurm çözümü: en öndeki sığmayan iş için "en erken başlangıç" hesapla (koşan işlerin geçmiş süresinden, sira'da `Gecmis.oncekiSure` zaten var), arkadaki küçük işi yalnız o ana kadar bitecekse öne al. Süre tahmini yoksa basit kural: büyük iş N kez atlandıysa ya da T sn beklediyse kapıyı kapat, yalnız koşanlar bitsin (drain).

### 2.4 HTCondor

- [DOKÜMAN] htcondor.readthedocs.io/en/latest/man-pages/htcondor-jdl.html:
  - `request_memory`: işin MB cinsinden bellek isteği; verilmezse `JOB_DEFAULT_REQUESTMEMORY`.
  - `retry_request_memory = 4 GB`: iş çok bellek kullandığı için slottan atılırsa **hold'a alınmak yerine** isteği listedeki bir sonraki değere çıkarılıp yeniden koşturulur; listenin sonundaysa hold.
  - `retry_request_memory_increase` + `retry_request_memory_max`: her atılmada istek belirli miktar artar, tavana gelince hold.
  - `max_retries`, `retry_until`: yeniden deneme sayısı sınırı ve durdurma koşulu.
  - `allowed_job_duration` / `allowed_execute_duration`: süreyi aşan iş hold'a girer (hold kodu 46/47).
  - `concurrency_limits` bölümü okuduğum kısımda kesildi [DOĞRULANMADI].
- **sira için en önemli fikir: HOLD durumu.** Yeniden deneme zamanlayıcının elindedir, işin sahibinin değil. Bellek yüzünden ölen iş (a) sınırlı sayıda ve artan istekle zamanlayıcı tarafından yeniden denenir, (b) tavan aşılınca "tutuluyor" durumuna geçer ve insan onayı bekler. Ajanın "daha büyük heap ile hemen yeniden koş" refleksi tam bunun tersi; sira bunu aynı anahtar için hold/devre kesici ile karşılamalı.

### 2.5 GitHub Actions / Buildkite

- [DOKÜMAN] docs.github.com "Control workflow concurrency":
  - Eşzamanlılık grubu herhangi bir dize/ifade. "Bir grupta aynı anda en çok bir koşan iş olabilir."
  - Varsayılan: yeni iş kuyruğa girince aynı gruptaki **bekleyen** eski iş iptal edilir (en çok 1 bekleyen). `queue: max` ile 100'e kadar bekleyen.
  - `cancel-in-progress: true`: koşan eski iş de iptal edilir; ifade olabilir (ör. yalnız main dışı dallarda).
- Buildkite `concurrency_group` aynı fikir; bu oturumda okumadım [DOĞRULANMADI].
- **sira için:** anahtar = `(çalışma ağacı, normalleştirilmiş komut)`. Aynı anahtarla yeni bilet gelince: bekleyen eski bilet düşürülür (en yenisi kalır); koşan varsa yeni iş ona **bağlanır** (bitmesini bekler) ya da kullanıcı ayarına göre eskisi iptal edilir. Ajan aynı testi iki kez tetiklediğinde ikinci kopya makineyi yormaz.

### 2.6 Ayıklanan fikirler tablosu

| Fikir | Kaynak | sira'daki karşılığı |
|---|---|---|
| Çok boyutlu istek (bellek, cpu, adlı kaynak) | Bazel ResourceSet [KOD] | bilet: `bellekMB`, `cpu`, `havuzlar` |
| Bütçe = RAM × 0.67, taahhüt defteri | Bazel [KOD] | `bellekButcesi`, koşanların tahmin toplamı |
| Beden + açık etiket + formül | Bazel test size, `resources:memory:N` [KOD] | sınıf bedeni, `--max-old-space-size` okuma, `SIRA_BELLEK=` |
| Geçmişten tahmin: sönen P90 × 1.15, OOM'da × 1.2 | VPA [KOD] | günlükten anahtar başına tepe bellek |
| Canlı ölçüm + yeni başlayanların payı | Bazel pencere, make `load_too_high` [KOD] | `aralik` yerine "son 5–30 sn'de başlayanların tahmini" |
| Boş makinede en az bir iş | Bazel, Ninja, make [KOD] | şimdiki `acKalma`'nın yerine net kural |
| "Asla sığmaz" için ayrı, açıklayıcı ret | Bazel `NOT_ENOUGH_LOCAL_RESOURCE` [KOD] | hook'ta `deny` + neden |
| Adlı havuz (derinlik, ağırlık) | Ninja pool [KOD], agent-task-queue kapasiteleri [KOD] | tarayıcı, VM, emülatör, DB portu |
| İç içe işler için örtük slot + jeton | make jobserver [DOKÜMAN] | `SIRA_BILET` mirası |
| Backfill + rezervasyon | Slurm [DOKÜMAN] | küçük iş öne, büyük iş aç kalmadan |
| Yaşlanma + adil paylaşım (sönen kullanım) | Slurm [DOKÜMAN] | oturum başına GB·sn defteri |
| Rezervasyon ve tavan ayrı | Nomad `memory`/`memory_max`, K8s requests/limits [DOKÜMAN] | tahmin (P90) ve tavan (en kötü) |
| Kurban seçimi: isteğini en çok aşan, düşük öncelikli | K8s eviction [DOKÜMAN] | baskıda hangi iş durdurulur |
| Histerezis (5 dk), asgari geri kazanım | K8s [DOKÜMAN] | kapı açılıp kapanırken titreme olmaz |
| Zamanlayıcının yönettiği yeniden deneme + HOLD | HTCondor [DOKÜMAN] | devre kesici, "tutuluyor" durumu |
| Eşzamanlılık grubu, eskiyi iptal | GitHub Actions [DOKÜMAN] | tekilleştirme |
| Öldürmek yerine dondurmak | Buck2 [DOĞRULANMADI] | SIGSTOP/SIGCONT denemesi |
| Kuyruk beklemesi zaman aşımına sayılmaz | agent-task-queue [KOD] | süre sayacı çalışınca başlar |

---

## 3. Çoklu AI kodlama ajanı araçları

Özet: baktığım araçların hiçbiri bellek bütçesiyle kabul yapmıyor. Çoğu yalnız dosya yalıtımı (worktree) ve port ayrımı sağlıyor. Kaynak çakışmasını gerçekten hedefleyen iki küçük araç var, ikisi de tek kilit/FIFO modeli.

### 3.1 Doğrudan bu soruna yazılmış araçlar

**block/agent-task-queue** [KOD] (shallow clone; `README.md`, `task_queue.py`, `queue_core.py`)
- MCP sunucusu (Python, FastMCP) + SQLite (`/tmp/agent-task-queue/queue.db`). Ajan `Bash` yerine `run_task` aracını çağırır.
- Model: `queue_name` başına FIFO, kapasite 1. `--queue-capacity=gradle=2 --queue-capacity=gradle/emu-5557=1` ile hiyerarşik kapasite: üst kapsam alt kuyrukların toplamını sınırlar (Ninja havuzu gibi).
- **Bellek/CPU farkındalığı yok.** `get_memory_mb()` yalnız sunucunun kendi RSS'ini metrik için ölçer (`task_queue.py:319`).
- Ajanla konuşma tasarımı (en değerli kısım):
  - `run_task` en geç 30 sn'de döner; iş bitmediyse bir **tutamaç** döndürür: `RUNNING task_id=42 queue=... position=... process_alive=true last_output=2.1s_ago` + yeni çıktı + sabit cümle: **"Task continues in the background. Do not rerun it. Call task_status(task_id=42, output_offset=1234) for the next update, or cancel_task(task_id=42) to stop it."** (`task_queue.py:590–595`).
  - "Kuyrukta bekleme zaman aşımı yok. `timeout_seconds` yalnız çalışma başlayınca sayar." Varsayılan 1200 sn; 120 dk'yı geçen iş öldürülür.
  - "`run_task`/`task_status` beklemesini kesmek komutu öldürmez; yalnız `cancel_task` durdurur."
  - Zombi koruması: sonraki iş ölü ebeveyni PID'den anlar, yetim çocuğu öldürür, kilidi temizler. NDJSON metrik günlüğü.
- README'deki "Neden CLI değil MCP" bölümü: ilk deneme dosya tabanlı bir CLI sarmalayıcıydı; "ölümcül kusur: AI araçlarının yerleşik kabuk zaman aşımı (30–120 sn). İş kuyrukta bundan uzun beklerse ajan vazgeçiyordu."
- Zayıf yanı: ajanın aracı kullanması CLAUDE.md talimatına ve `Bash(gradle:*)` izinlerinin silinmesine bağlı (`examples/claude-code/SETUP.md`). Ajan Bash'ten koşarsa kuyruk atlanır. sira'nın hook'la zorla sarması bundan sağlam.

**koenvg/agent-flock** [BLOG/ARAMA] dev.to/koenvg/when-worktrees-share-ram-gba (yazıyı okudum, kodu okumadım)
- Sorun birebir aynı: iki worktree'de iki ajan birkaç dakika arayla tip kontrolü başlatıyor, makine swap'a giriyor. "Worktrees do not know anything about memory."
- Çözüm: işletim sisteminin dosya kilidini kullanan küçük CLI; kilit worktree dışında. "Süreç çıkınca kilidi OS bırakır, daemon yok, bayat kilit zamanlayıcısı yok." npm betiklerine sarmalayıcı eklenir.
- Yazarın kabul ettiği sınırlar: ajan `tsc`'yi doğrudan çağırırsa kilit atlanır; "kilit yalnız çakışmayı önler, bellek tavanı koymaz, tek süreç yine RAM'i bitirebilir"; `--max-old-space-size` yalnız V8 eski alanını sınırlar, RSS'i değil.
- Yani sira'nın bugünkü arızası bu modelin bilinen ve yazılmış sınırı.

### 3.2 Genel orkestratörler

**Orca (stablyai/orca)** [KOD] shallow clone
- Kaynak izleme var ama yalnız gösterim ve tanı için: `src/main/memory/host-memory.ts` toplam/boş/kullanılabilir bellek ve 1 dk yük ortalamasını toplar (macOS'ta `memory_pressure` çıktısındaki "System-wide memory free percentage" satırını okur); durum çubuğunda oturum başına kaynak ağacı ve öldürme penceresi var (`src/renderer/src/components/status-bar/resources/popover/`).
- `memoryUsagePercent`, `availableMemory`, `loadAverage1m` alanlarını tanı/çökme raporu/durum çubuğu dışında kullanan kod bulamadım (grep). Yani belleğe göre kabul yok.
- Eşzamanlılık sınırı: orkestrasyon koordinatöründe `maxConcurrent` (`src/main/runtime/orchestration/coordinator/coordinator.ts:21,54,231`), aynı anda dağıtılan görev sayısı. Ajanların koştuğu kabuk komutlarını sınırlamaz.
- Sonuç grep'e dayanıyor; dosyaların tamamını okumadım.

**Claude Squad (smtg-ai/claude-squad)** [KOD] `app/app.go:24`: `const GlobalInstanceLimit = 10`. Tek sınır örnek sayısı. Kaynak izleme, kuyruk, semafor yok (grep).

**Crystal (stravu/crystal)** [KOD]
- `main/src/services/taskQueue.ts:77–82`: oturum oluşturma kuyruğu, eşzamanlılık Linux'ta 1, diğerlerinde 5. Gerekçe yorumu: "Linux'ta PTY ve dosya tanımlayıcı sınırları daha sıkı". Bellek değil.
- `main/src/services/gitStatusManager.ts:38`: `MAX_CONCURRENT_OPERATIONS = 3` ("CPU kullanımını sınırlamak için"), yalnız git status.
- Ajan komutları için kaynak sınırı yok.

**vibe-kanban (BloopAI/vibe-kanban)** [KOD] `crates/` altında `Semaphore`, `max_concurrent`, `sysinfo`, `available_memory` araması boş döndü. Bulunan tek "kuyruk" `queued_message` (oturuma sıradaki mesaj). Kaynak yönetimi yok (grep'e dayalı).

**Conductor** [DOKÜMAN] conductor.build/llms-full.txt (ilk 100 bin karakteri okundu, kalan 244 bin okunmadı): belgelenen tek kaynak mekanizması workspace başına port aralığı (`CONDUCTOR_PORT`). Bellek/CPU sınırı, workspace sayısı sınırı, betik kuyruğu yok. Kalan kısım [DOĞRULANMADI].

**Cursor background agents** [BLOG/ARAMA]: arka plan ajanları buluta taşınmış ("Cloud Agents"); arama özetinde "yerel ajanlar bir tavana çarpıyor, makinenin kaynakları için yarışıyor" cümlesi geçiyor. Yani çözüm yerel zamanlama değil, işi başka makineye taşımak. Birincil kaynağı okumadım.

**OpenHands, Devin benzeri yerel orkestratörler** [DOĞRULANMADI]: OpenHands yapılandırma dosyasını çekemedim (404), arama sonuç vermedi.

### 3.3 Claude Code'un kendisi

- [DOKÜMAN] code.claude.com/docs/en/tools-reference.md "Memory limit on Linux and WSL": `CLAUDE_CODE_TOOL_MEMORY_LIMIT=4G` oturumun bütün Bash komutlarını tek bir bellek cgroup'una koyar. **Yalnız Linux/WSL.** macOS'ta karşılığı yok. Ayrıca "komutlar tavanın altında kalamazsa çekirdek bir komutu öldürür ve sonuçta tavanın adı geçmez" deniyor; yani ajan nedenini bilmez. Oturum başına, makine çapında değil.
- Eşzamanlı Bash ya da alt ajan sayısı için yerleşik sınır bulamadım. `maxParallelAgents` isteyen özellik talebi var [BLOG/ARAMA] claudeissues.com/issue/15487 (GitHub aynası, asıl issue'yu açmadım).
- Topluluk raporları [BLOG/ARAMA] (hepsi claudeissues.com aynasından, tek tek doğrulamadım): 16 GB Mac'te ~10 oturumun ~30 GB bellek baskısı yaptığı (63318), paralel alt ajanların çekirdek OOM'una yol açtığı (70523), 17 sn'de 3000 paralel bash süreci (62193). Önerilen çareler: oturum sayısını elle sınırlamak, CLAUDE.md'ye "sırayla çalıştır" yazmak, Celery'de eşzamanlılığı 1 yapmak. Bellek bütçeli bir zamanlayıcı öneren yok.

### 3.4 Sonuç

Sorun yaygın ve biliniyor; çözümler ya "ajan sayısını sınırla" ya da "ağır komutu tek kilide sok". Bellek isteğine göre kabul yapan, geçmişten öğrenen, ajanın yeniden deneme davranışını yöneten bir araç bulamadım. sira'nın hook'la zorla sarma + dosya tabanlı sahiplik tasarımı, bulduğum en yakın iki araçtan (agent-task-queue, agent-flock) zaten bir adım ileride. Eksik olan kaynak modeli ve ajanla konuşma.

---

## 4. Ajanla konuşan kuyruk tasarımı

### 4.1 Claude Code hook alanları

Kaynak: [DOKÜMAN] code.claude.com/docs/en/hooks.md (tamamını indirdim: `arastirma-3/diger/hooks.md`) ve tools-reference.md.

**PreToolUse girdisi (Bash):** `tool_input.command`, `description`, `timeout` (ms), `run_in_background`; ortak alanlar `session_id`, `cwd`, `permission_mode`, `transcript_path`, `tool_use_id`, alt ajan içinde `agent_id` ve `agent_type`.
- `agent_id`/`agent_type` sayesinde sira biletin ana oturumdan mı alt ajandan mı geldiğini bilir (adil paylaşım ve mesaj dili için).

**PreToolUse çıktısı (`hookSpecificOutput`):**
- `permissionDecision`: `allow` | `deny` | `ask` | `defer`. `defer` yalnız `-p` kipinde. Birden çok hook varsa öncelik `deny > defer > ask > allow`.
- `permissionDecisionReason`: `deny` için **Claude'a gösterilir**; `ask` için kullanıcıya; `allow` için yalnız debug günlüğüne.
- `updatedInput`: aracın girdisini **bütünüyle** değiştirir, değişmeyen alanlar da yazılmalı. Doküman: "Claude Code, izin kurallarını ve Bash komutunun otomatik arka plana alınma uygunluğunu hook'un döndürdüğü girdiye göre değerlendirir."
  - Bundan çıkan: hook yalnız `command`'ı değil `run_in_background` ve `timeout` alanlarını da değiştirebilir. Yani sira, kuyruk uzunken komutu **kendisi** arka plana alabilir; ajana "aynı komutu arka planda yeniden koş" dedirtmeye gerek kalmaz. Doküman bunu açıkça örneklemiyor, denemedim [DOĞRULANMADI].
  - Auto kipte `permissionDecision` vermeden `updatedInput` dönünce çağrı reddedilebiliyor ("a hook changed this call's input after auto mode reviewed it"); ama doküman, ayar dosyasındaki `command` türü hook'ların Bash çağrısını bu ret olmadan değiştirebildiğini söylüyor.
  - Bilinen hata raporları [BLOG/ARAMA]: `updatedInput`'un birleştirmek yerine bütünü değiştirmesi (27034, 30770), birden çok PreToolUse hook'unda çalışmaması (15897), bir masaüstü sürümünde Bash için yok sayılması (79321). Bu makinede `port-guard` ve `sira kanca` aynı Bash çağrısında birlikte çalışıyor; sürüm yükseltmelerinde sınanmalı.
- `additionalContext`: Claude'un bağlamına, **araç sonucunun yanına** sistem hatırlatması olarak eklenir; arayüzde görünmez. 10 000 karakter sınırı.
  - Dokümanın uyarısı: "Metni emir kipinde sistem talimatı gibi değil, olgu cümlesi olarak yazın. ... Bant dışı sistem komutu gibi yazılmış metin Claude'un prompt injection savunmasını tetikleyebilir ve Claude metni bağlam saymak yerine size gösterir." Yani "ASLA yeniden koşma!" yerine "Bu komut sira kuyruğunda 3. sırada bekliyor; bellek boşalınca kendiliğinden başlar" yazılmalı.
- Çıkış kodu 2: `deny` ile aynı yoldan gider; stderr ret nedeni olarak Claude'a gösterilir. Çıkış 0'da stderr'i Claude görmez. Diğer kodlar engellemez.
- Zaman aşımı: PreToolUse'da süresi dolan hook çağrıyı **engellemez** (`onFailure: "block"` verilmedikçe). sira'nın şimdiki "hata olursa sessiz kal, komut olduğu gibi koşsun" tercihiyle uyumlu, ama makine kasılmışken hook 10 sn'de yetişemezse ağır komut kuyruksuz koşar. Bu, en kötü anda korumanın düşmesi demek.

**PostToolUse:** `decision: "block"` + `reason` (araç sonucunun yanına eklenir), `additionalContext`, `updatedToolOutput` (Bash için `{stdout, stderr, interrupted, isImage}` biçiminde; Claude'un gördüğü çıktıyı değiştirir). Girdide `duration_ms` var.

**PostToolUseFailure:** araç hata ile bitince çalışır. Girdi: `error` (ilk satır `Exit code N`, sonra çıktı), `is_interrupt`, `duration_ms`. Çıktı: `additionalContext` ("hatanın yanına eklenir").
- **Bugünkü arızanın ilacı burada.** sira bir işi bellek baskısında durdurduysa ya da iş 137/143 ile öldüyse, bu hook biletin kaydına bakıp hatanın yanına olgu cümlesi ekler (aşağıda örnek).

**Diğerleri:**
- `SessionStart` ve `SubagentStart`: `additionalContext` konuşmanın başına eklenir. Kullanıcının CLAUDE.md'sindeki "alt ajanlara da yaz" kuralı `SubagentStart` hook'uyla otomatikleşir: her alt ajan kuyruk kurallarını kendiliğinden alır.
- `asyncRewake: true`: hook arka planda koşar, 2 ile çıkarsa stderr'i sistem hatırlatması olarak gösterilir ve oturum **boştayken bile uyandırılır**. "Sıran geldi / işin bitti / işin durduruldu" bildirimi için aday. Denenmedi [DOĞRULANMADI].
- Arka plan komutları [DOKÜMAN] tools-reference.md:
  - Ön plan komutu zaman aşımına (varsayılan 2 dk, tavan 10 dk) ulaşınca **öldürülmez, arka plana taşınır** (`sleep` ile başlamıyorsa). Sonuç metni: "Command did not complete within its 120s timeout and was moved to the background" + görev kimliği + çıktı dosyası.
  - İstisna: ön plandaki bir alt ajanın taşınan komutu, alt ajan bitince durur. `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` bunu kapatır.
  - Yerel etkileşimli oturumda arka plan komutunun süre sınırı yok; `-p`/SDK oturumlarında 30 dk (en çok 2 saat).
  - Çıkarım: agent-task-queue'nun "CLI sarmalayıcı zaman aşımına takılır" itirazı Claude Code'da artık büyük ölçüde geçersiz. `sira al` ön planda süresiz bekleyebilir; Claude Code 2 dk'da kendisi arka plana alır. sira'nın 45 sn + çıkış 75 + "yeniden koş" dansı, ajanın işbirliğine dayandığı için daha kırılgan.
  - Hata çıktısı Claude'a en çok ~10 000 karakter satır içi gider; ilk satırlar önemlidir.

### 4.2 Bugünkü arızanın anatomisi

1. İş öldürülünce ajan `Exit code 137` (ya da V8'in "JavaScript heap out of memory") görür. Bunun bilinen tek anlamı "bellek yetmedi", bilinen tek çaresi "heap'i büyüt". Ajan mantıklı davrandı; ona eksik bilgi verildi.
2. sira'nın biletinde "bu iş neden bitti" bilgisi yok (`temizle()` yalnız "bitti" yazıyor); bu yüzden ne ajana ne de bir sonraki kabule aktarılacak bilgi var.
3. Yeniden gelen komut yeni bilet sayıldı; "az önce ölen işin daha büyük hali" olduğu anlaşılmadı.

### 4.3 Öneri: durumlar, çıkış kodları, mesajlar

**İlke (agent-task-queue ve HTCondor'dan):** yeniden denemeyi kuyruk yönetir, ajan değil. Ajana her durumda üç şey söylenir: ne oldu (olgu), bunun kod hatası olup olmadığı, şimdi ne olacak. Hepsi ilk satırlarda, sabit kalıpla.

Çıkış kodları (sysexits geleneği; şimdiki 75 = `EX_TEMPFAIL` zaten doğru):

| Kod | Anlam | Ajandan beklenen |
|---|---|---|
| 0 | sıra geldi, komut koştu | komutun kendi sonucu |
| 75 | sıra gelmedi, bilet saklı | hiçbir şey; bilet kendiliğinden ilerler (aşağıya bak) |
| 69 (`EX_UNAVAILABLE`) | kaynak yok: iş bütçeye asla sığmaz ya da devre kesici açık | komutu değiştirmeden yeniden deneme; kullanıcıya bildir |
| 70 (`EX_SOFTWARE`) yerine özel kod, ör. 86 | iş sira tarafından bellek baskısında durduruldu | bekle; sira yeniden kuyruğa aldı |

Önemli: sira bir işi kendisi durdurduğunda ajan 137 görmemeli. Sarmalayıcı (`sira al … && { … }` yerine `sira kos -- …` biçiminde süreci sira'nın sahiplenmesi) çocuğun ölümünü yakalayıp kendi kodunu ve mesajını basmalı. Şimdiki "slotun sahibi kabuk" tasarımında bunu yapacak süreç yok; bu mimari bir karar.

**Mesaj kalıpları (olgu cümlesi, emir değil):**

Kabul öncesi, sığmayan iş (PreToolUse `deny` + `permissionDecisionReason`):
> sira: bu komut başlatılmadı. İstenen bellek 7,3 GB (komuttaki --max-old-space-size=7300), bu makinede ağır işler için bütçe 6 GB ve şu an 4,1 GB'ı dolu. Bu bir kod hatası değil. Heap'i büyütmek isteği büyütür ve kabulü zorlaştırır. Seçenekler: (1) aynı komut heap bayrağı olmadan 4 GB ile sıraya girebilir, (2) kapsam daraltılabilir (tek paket), (3) kullanıcı `sira izin <anahtar>` ile tek seferlik izin verebilir.

Kuyruğa alındı, arka plana geçti (PreToolUse `updatedInput` ile `run_in_background: true` + `additionalContext`):
> sira: komut A41 biletiyle kuyruğa alındı, önünde 2 iş var, tahmini bekleme 3 dk. Komut arka planda bekliyor ve sırası gelince kendiliğinden başlar; bittiğinde bildirim gelir. Aynı komutu ikinci kez başlatmak yeni bir kuyruk kaydı açmaz, mevcut A41'e bağlanır.

İş bellekten öldü ya da sira durdurdu (PostToolUseFailure `additionalContext`):
> sira: A41 (vue-tsc) 2 dk 10 sn sonra bellek baskısı nedeniyle durduruldu; tepe bellek 6,8 GB, makinede swap doluydu. Hata kodda değil, makinenin o anki yükünde. sira bu işi 5,5 GB tahminiyle yeniden kuyruğa aldı (2. deneme, en çok 2). Daha büyük heap ile yeniden başlatılan aynı komut 10 dk boyunca kabul edilmez. Sonuç geldiğinde bildirilecek.

Devre kesici açık (PreToolUse `deny`):
> sira: bu komut son 10 dk içinde 2 kez bellek nedeniyle durdu (A41, A44). Üçüncü deneme otomatik başlatılmıyor; iş "tutuluyor" durumunda. Kullanıcının kararı gerekiyor: `sira birak A44`.

Tekilleştirme (PreToolUse, `updatedInput` ile komutu `sira bekle A41` yap):
> sira: aynı komut bu çalışma ağacında zaten koşuyor (A41, 40 sn önce başladı). Yeni kopya başlatılmadı; bu çağrı A41'in sonucunu bekliyor ve onun çıktısını döndürecek.

**Uygulama notları:**
- Mesajın ilk satırı makine okuyabilir de olsun: `sira: durum=tutuluyor bilet=A44 neden=bellek deneme=2/2`. Ajan da PostToolUse hook'u da aynı satırı okur.
- `permissionDecision: "allow"` kullanma: izin istemini atlar. sira yalnız `updatedInput` (+ gerekirse `additionalContext`) dönsün; yalnız ret için `deny`.
- Aynı bilgi `SessionStart`/`SubagentStart` `additionalContext`'iyle kısaca baştan verilsin: "Bu makinede ağır komutlar sira kuyruğundan geçer; 75 ve 86 kodları hata değildir."
- Kullanıcı görsün istenen uyarılar için ortak alan `systemMessage` var (kullanıcıya gösterilir).

### 4.4 Yeniden deneme fırtınasını kesmek

- Anahtar: `(git kökü ya da cwd, normalleştirilmiş komut)`. Normalleştirme: baştaki `cd … &&`, ortam atamaları, `NODE_OPTIONS`, `--max-old-space-size=…`, `timeout N`, `-j N` atılır. Böylece "aynı iş, daha büyük heap" aynı anahtara düşer.
- Kayıt: her bitişte neden yazılır (`cikis`, `sinyal`, `sira_durdurdu`, `tepeBellek`, `sure`). `temizle()` şu an bunu bilemiyor; çıkış kodunu yakalamak için sarmalayıcının `&& { … }` yerine komutu kendisinin koşması ya da `; sira bitir <bilet> $?` eklenmesi gerekir.
- Kural (HTCondor `retry_request_memory_max` + `max_retries`): bellek nedenli ölümden sonra aynı anahtar için tahmin `tepe × 1.2`'ye çıkar; en çok N deneme; aralar üstel bekleme (ör. 1, 4, 15 dk); sonra HOLD.
- Kural (GitHub Actions): aynı anahtarla koşan varken gelen yeni istek ona bağlanır.

---

## 5. sira için önerilen kaynak modeli (özet tasarım)

**Bilet = istek vektörü:** `{bellekMB (tahmin), bellekTavanMB, cpu, havuzlar: [tarayici, vm, …], anahtar, oturum, oncelik}`.

**Tahmin sırası (ilk bulunan):**
1. Açık bildirim: `SIRA_BELLEK=6G` ortam ataması ya da komuttaki `--max-old-space-size` / `NODE_OPTIONS` (alt sınır; RSS için ×1.3 gibi bir çarpan gerekir, ölçülmeli).
2. Geçmiş: aynı anahtarın tepe bellek örneklerinden sönen ağırlıklı P90 × 1.15 (VPA). Bellekten ölüm sonrası yapay örnek ×1.2.
3. Araç + proje geçmişi: aynı aracın bu projedeki diğer komutları.
4. Sınıf bedeni (Bazel test size gibi tablo): ör. `go vet` S, `go test` M, `vitest` L, `vue-tsc`/`tsc` XL, tarayıcı L, VM 4 GB sabit. Değerler bu makinede ölçülerek doldurulmalı.

**Bütçe:** `bellekButcesi = fizikselRAM × oran − kuyruk dışı taban kullanım`. 27 oturum açıkken taban zaten yüksek; sabit oran yerine canlı ölçülen "kullanılabilir bellek" esas alınmalı (ölçüm sinyali öbür ajanın konusu). CPU bütçesi: çekirdek sayısı.

**Kabul (hepsi sağlanmalı):**
1. Havuzlar: her adlı havuzda yer var.
2. Taahhüt: `Σ koşanların tahmini + benim tahminim ≤ bellekButcesi` (Bazel defteri).
3. Canlı: `ölçülen kullanım + son pencerede başlayanların henüz yansımamış tahmini + benim tahminim ≤ eşik` (Bazel penceresi, make düzeltmesi). Şimdiki `aralik: 5 sn` bunun kaba hali.
4. Swap/baskı kapısı: baskı durumunda yeni iş yok; histerezisle açılır (K8s 5 dk fikri, süre ölçülmeli).
5. Sıra: öncelik = yaş + adil paylaşım (oturumun son dönemdeki GB·sn kullanımı, yarı ömürle sönen) + küçük iş lehine pay. Küçük iş öndeki büyüğü ancak onu geciktirmiyorsa geçer (Slurm backfill); büyük iş K kez atlandıysa kapı yalnız ona ayrılır.
6. Asla sığmayan iş: kuyruğa alınmaz, açıklamalı ret (Bazel). "Boş makinede tek başına koşabilir" istisnası yalnız swap boşsa.

**Çalışma anı:** tepe bellek ölçülür ve yazılır. Tahminini çok aşan iş baskı anında ilk kurban (K8s). Önce dondurma (SIGSTOP) denenebilir, sonra durdurma. Durdurulan iş HOLD/yeniden kuyruk mantığına girer.

**Mimari sonuç:** bu modelin çoğu daemon'sız dosya tabanlı yapıda da kurulabilir (defter biletlerde, karar kilit altında). Ama iki şey bir sahibe ihtiyaç duyar: (a) koşan işin tepe belleğini örneklemek, (b) baskıda iş durdurup nedenini kaydetmek. Bunu ya `sira kos` sarmalayıcısının kendisi (her iş için bir gözcü süreç) ya da Sıra.app yapar. Karar kullanıcıya ait.

---

## 6. Doğrulanamayanlar (toplu)

- Buck2 resource control: resmi doküman bulunamadı; yalnız üçüncü taraf PR açıklaması.
- Bazel `--experimental_local_memory_estimate`, `--local_ram_resources`, `--local_cpu_resources`: master kaynağında yok; hangi sürümde kalktığına bakılmadı.
- Gradle worker süreç belleği ve daemon sağlık izlemesi: okunmadı.
- Nx `parallel` varsayılanı: sayfada yazmıyor.
- HTCondor `concurrency_limits`, Buildkite `concurrency_group`: okunmadı.
- Kubernetes requests/limits genel anlatımı: bu oturumda sayfası okunmadı (eviction sayfası okundu).
- Conductor: dokümanın ilk üçte biri okundu. Cursor: yalnız arama özeti. OpenHands, Devin: bakılamadı.
- Orca, vibe-kanban, Claude Squad, Crystal sonuçları anahtar kelime aramasına dayanıyor; "yok" demek "bu kelimelerle bulamadım" demek.
- claudeissues.com üzerindeki issue özetleri GitHub'daki asıllarıyla karşılaştırılmadı.
- `updatedInput` ile `run_in_background: true` yapmak, `asyncRewake` ile uyandırmak, sira jobserver borusunu `MAKEFLAGS` ile ihraç etmek: dokümandan çıkarım, denenmedi.
- Araçlara cpu payı iletme değişkenleri (`GOMAXPROCS`, `--maxWorkers` vb.): tek tek doğrulanmadı.
- `--max-old-space-size` değerinden RSS tahmini için çarpan: ölçülmedi.
- macOS'ta SIGSTOP ile dondurmanın bellek baskısını gerçekten azaltıp azaltmadığı: ölçülmedi.
