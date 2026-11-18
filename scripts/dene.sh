#!/bin/bash
# headroom'u gerçek kuyruğa dokunmadan uçtan uca dener (geçici HEADROOM_DIZIN).
#   scripts/dene.sh [headroom yolu]
set -u
cd "$(dirname "$0")/.."
HR="${1:-$(swift build --show-bin-path 2>/dev/null)/headroom}"
export HEADROOM_DIZIN="$(mktemp -d)"
export HEADROOM_SAHTE_ISLEMCI=5 HEADROOM_SAHTE_BELLEK=20
# Makinenin gerçek hali sonucu değiştirmesin: çalışma odası 8 GB, sıkışma yok, basınç uyarı seviyesinde.
export HEADROOM_SAHTE_ODA=8000 HEADROOM_SAHTE_SWAPIN=0 HEADROOM_SAHTE_DECOMP=0 HEADROOM_SAHTE_BASINC=2
gecen=0; kalan=0
tamam() { echo "  ✓ $1"; gecen=$((gecen + 1)); }
hata() { echo "  ✗ $1"; kalan=$((kalan + 1)); }
bekle() { [ "$1" = "$2" ] && tamam "$3" || hata "$3 (beklenen: $2, gelen: $1)"; }

# Hook'a Claude Code'un verdiği girdiyi taklit eder, değiştirilmiş komutu yazar.
kanca() { # $1 komut, $2 oturum, $3 arka plan (true/false)
  jq -n --arg c "$1" --arg s "${2:-o1}" --argjson bg "${3:-false}" \
    '{tool_name: "Bash", session_id: $s, cwd: "/tmp", tool_input: {command: $c, run_in_background: $bg, description: "d"}}' |
    "$HR" kanca
}
sarili() { kanca "$@" | jq -r '.hookSpecificOutput.updatedInput.command'; }
say() { "$HR" durum --json | jq -r ".$1 | length"; }

echo "1. Hafif komuta dokunulmaz"
bekle "$(kanca 'ls -la' | wc -c | tr -d ' ')" 0 "ls çıktı üretmedi"

echo "2. Ağır komut sarılır, öbür alanlar korunur"
cikti=$(kanca 'go test ./...')
bekle "$(jq -r '.hookSpecificOutput.updatedInput.description' <<<"$cikti")" d "description korundu"
jq -r '.hookSpecificOutput.updatedInput.command' <<<"$cikti" | grep -q "headroom al .* --bekle 40 && {" && tamam "başına headroom al eklendi" || hata "sarma yok"
bekle "$(jq -r '.hookSpecificOutput.permissionDecision // "yok"' <<<"$cikti")" yok "izin kararı verilmedi"

echo "3. Sarılı komut koşar, slot tutulur ve bitince boşalır"
k=$(sarili 'go test ./... ; sleep 3; echo BITTI' o3)
k=${k//go test .\/... ;/true;}
zsh -c "$k" > "$HEADROOM_DIZIN/c3" 2>&1 &
sleep 1.5
bekle "$(say kosanlar)" 1 "koşarken 1 slot dolu"
wait
bekle "$(cat "$HEADROOM_DIZIN/c3")" BITTI "komut çıktısı aynen geldi"
bekle "$(say kosanlar)" 0 "bitince slot boşaldı"

# İki başlatma arasındaki 5 sn'lik aralık zamanlamayı bulandırmasın (ayrı birim testi var).
echo '{"aralik": 0}' > "$HEADROOM_DIZIN/ayarlar.json"
echo "4. Sınır: 2 ağır iş koşarken üçüncü bekler, biri bitince başlar"
for i in 1 2 3; do
  k=$(sarili "swift build; echo is$i" "o4-$i" true)
  k=${k//swift build;/sleep 6;}
  zsh -c "$k" > "$HEADROOM_DIZIN/c4-$i" 2>&1 &
  sleep 0.3
done
sleep 3
bekle "$(say kosanlar)" 2 "2 iş koşuyor"
bekle "$(say bekleyenler)" 1 "1 iş bekliyor"
wait
bekle "$(cat "$HEADROOM_DIZIN"/c4-* | grep -c '^is')" 3 "üçü de sonunda koştu"
grep -q "sırada beklendi" "$HEADROOM_DIZIN"/c4-3 && tamam "bekleyen iş beklediğini söyledi" || hata "bekleme notu yok"

echo "5. Tarayıcı tek tek, ağır işle aynı anda koşabilir"
k1=$(sarili 'npx playwright test; echo t1' o5a true); k1=${k1//npx playwright test;/sleep 5;}
k2=$(sarili 'npx playwright test; echo t2' o5b true); k2=${k2//npx playwright test;/sleep 5;}
k3=$(sarili 'go vet ./...; echo a1' o5c true); k3=${k3//go vet .\/...;/sleep 5;}
zsh -c "$k1" >/dev/null 2>&1 & sleep 0.3
zsh -c "$k2" >/dev/null 2>&1 & sleep 0.3
zsh -c "$k3" >/dev/null 2>&1 &
sleep 3
durum=$("$HR" durum --json)
bekle "$(jq -r '[.kosanlar[] | select(.sinif == "tarayici")] | length' <<<"$durum")" 1 "tek tarayıcı koşuyor"
bekle "$(jq -r '[.kosanlar[] | select(.sinif == "agir")] | length' <<<"$durum")" 1 "ağır iş yanında koşuyor"
bekle "$(jq -r '.bekleyenler | length' <<<"$durum")" 1 "ikinci tarayıcı bekliyor"
wait

echo "6. Makine doluysa ön plandaki komut yerini tutup çıkar, yeniden denenince aynı bileti alır"
export HEADROOM_SAHTE_ISLEMCI=99
k=$(sarili 'go test ./x' o6)
k=${k//--bekle 40/--bekle 3}
bilet1=$(grep -oE "al [a-z0-9]+" <<<"$k" | head -1 | cut -d' ' -f2)
zsh -c "${k//go test .\/x/echo KOSTU}" > "$HEADROOM_DIZIN/c6" 2>&1
bekle "$?" 75 "çıkış kodu 75"
grep -q KOSTU "$HEADROOM_DIZIN/c6" && hata "komut koşmamalıydı" || tamam "komut koşmadı"
grep -q "run_in_background" "$HEADROOM_DIZIN/c6" && tamam "arka planda yeniden koş dendi" || hata "yönlendirme yok"
bekle "$("$HR" durum --json | jq -r '[.rezerveler[] | select(.komut | contains("./x"))] | length')" 1 "yeri tutuluyor"
bilet2=$(sarili 'go test ./x' o6 | grep -oE "al [a-z0-9]+" | head -1 | cut -d' ' -f2)
bekle "$bilet2" "$bilet1" "yeniden denemede aynı bilet"
export HEADROOM_SAHTE_ISLEMCI=5
k=$(sarili 'go test ./x' o6)
zsh -c "${k//go test .\/x/echo KOSTU}" > "$HEADROOM_DIZIN/c6b" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c6b" && tamam "makine boşalınca koştu" || hata "makine boşken koşmadı"

echo "7. İptal edilen bilet komutu başlatmaz"
export HEADROOM_SAHTE_ISLEMCI=99
k=$(sarili 'go test ./y' o7 true)
bilet=$(grep -oE "al [a-z0-9]+" <<<"$k" | head -1 | cut -d' ' -f2)
zsh -c "${k//go test .\/y/echo KOSTU}" > "$HEADROOM_DIZIN/c7" 2>&1 &
sleep 2
"$HR" iptal "$bilet"
wait $!
bekle "$?" 75 "iptalde çıkış kodu 75"
grep -q KOSTU "$HEADROOM_DIZIN/c7" && hata "iptal edilen komut koştu" || tamam "iptal edilen komut koşmadı"
export HEADROOM_SAHTE_ISLEMCI=5

echo "8. Kuyruk kapalıyken hook hiçbir şeye dokunmaz"
echo '{"etkin": false}' > "$HEADROOM_DIZIN/ayarlar.json"
bekle "$(kanca 'go test ./...' | wc -c | tr -d ' ')" 0 "kapalıyken sarma yok"
echo '{"aralik": 0}' > "$HEADROOM_DIZIN/ayarlar.json"

echo "9. headroom kos komutu kuyruktan geçirip çıkış kodunu taşır"
"$HR" kos -- sh -c 'echo merhaba; exit 7' > "$HEADROOM_DIZIN/c9" 2>&1
bekle "$?" 7 "çıkış kodu taşındı"
bekle "$(cat "$HEADROOM_DIZIN/c9")" merhaba "çıktı geldi"
bekle "$(say kosanlar)" 0 "slot boşaldı"

echo "10. Bozuk girdide hook sessiz kalır"
bekle "$(echo 'bozuk' | "$HR" kanca | wc -c | tr -d ' ')" 0 "bozuk JSON'da çıktı yok"
bekle "$(echo '{"tool_name":"Read","tool_input":{"file_path":"x"}}' | "$HR" kanca | wc -c | tr -d ' ')" 0 "başka araçta çıktı yok"

echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"

echo "11. Gözcü koşan işin ayak izini ölçer; aynı komut ikinci kez gelince tahmin geçmişten gelir"
# 200 MB ayıran gerçek bir süreç; bilet "go test ./bellek" adıyla açılır.
k=$(sarili 'go test ./bellek' o11 true)
echo '$x = "a" x (200*1024*1024); sleep 6;' > "$HEADROOM_DIZIN/bellek.pl"
zsh -c "${k//go test .\/bellek/perl $HEADROOM_DIZIN/bellek.pl}" >/dev/null 2>&1 &
sleep 4.5
canli=$("$HR" durum --json | jq -r '[.kosanlar[] | select(.komut | contains("./bellek"))][0].canliMB // 0')
[ "$canli" -ge 150 ] && tamam "koşarken canlı ayak izi ölçüldü ($canli MB)" || hata "canlı ayak izi yok ($canli MB)"
wait
"$HR" durum >/dev/null  # gözcü 2 sn'lik uykudaysa işi temizlik kapatır
tepe=$(grep '"olay":"bitti"' "$HEADROOM_DIZIN/gunluk.jsonl" | grep './bellek' | tail -1 | jq -r '.tepeMB // 0')
[ "$tepe" -ge 150 ] && tamam "bitince tepe günlüğe yazıldı ($tepe MB)" || hata "günlükte tepe yok ($tepe)"
bekle "$(jq -r 'keys | map(select(contains("go test ./bellek"))) | length' "$HEADROOM_DIZIN/bellek-gecmisi.json")" 1 "imza geçmişine eklendi"
grep -q '\[gecmis\]' <<<"$("$HR" tahmin --cwd /tmp -- 'go test ./bellek 2>&1 | tail -5')" \
  && tamam "headroom tahmin geçmişi gösteriyor" || hata "headroom tahmin geçmişi göstermiyor"
export HEADROOM_SAHTE_ISLEMCI=99
k=$(sarili 'go test ./bellek' o11b)
zsh -c "${k//--bekle 40/--bekle 2}" >/dev/null 2>&1
r=$("$HR" durum --json | jq -r '[.rezerveler[] | select(.komut | contains("./bellek"))][0]')
bekle "$(jq -r .tahminKaynak <<<"$r")" gecmis "ikinci biletin tahmini geçmişten"
t=$(jq -r .tahminMB <<<"$r")
[ "$t" -ge $((tepe * 11 / 10)) ] && tamam "tahmin = tepe × 1,2 ($t MB)" || hata "tahmin tepeye göre yanlış ($t, tepe $tepe)"
export HEADROOM_SAHTE_ISLEMCI=5

echo "12. Sıkışma varken iş başlamaz, işlemci düşük olsa da; hızlar düşünce sakin süreden sonra başlar"
export HEADROOM_SAHTE_SWAPIN=9000 HEADROOM_SAHTE_SWAPOUT=9000
k=$(sarili 'go test ./sikis' o12)
zsh -c "${k//--bekle 40/--bekle 2}" > "$HEADROOM_DIZIN/c12" 2>&1
bekle "$?" 75 "sıkışmada çıkış kodu 75"
grep -q "bellek sıkışması var" "$HEADROOM_DIZIN/c12" && tamam "neden sıkışma olarak söylendi" || hata "sıkışma nedeni yok: $(head -1 "$HEADROOM_DIZIN/c12")"
bekle "$("$HR" durum --json | jq -r .sikisma.sikisiyor)" true "durum sıkışmayı gösteriyor"
export HEADROOM_SAHTE_SWAPIN=0 HEADROOM_SAHTE_SWAPOUT=0
k=$(sarili 'go test ./sikis' o12)
bas=$(date +%s)
zsh -c "${k//go test .\/sikis/echo KOSTU}" > "$HEADROOM_DIZIN/c12b" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c12b" && tamam "sıkışma geçince koştu" || hata "sıkışma geçince koşmadı"
[ $(( $(date +%s) - bas )) -ge 2 ] && tamam "açılmak için sakin süre beklendi" || hata "histerezis beklenmedi"

echo "13. Çalışma odası 4,7 GB: 5,5 GB'lık iş (odayı az aşan) başka iş koşarken başlamaz, tek başına başlar"
export HEADROOM_SAHTE_ODA=4813
k=$(sarili 'HEADROOM_BELLEK=500 go test ./kucuk' o13a true)
zsh -c "${k//go test .\/kucuk/sleep 5}" >/dev/null 2>&1 &
sleep 1.5
k=$(sarili 'HEADROOM_BELLEK=5632 go test ./buyuk' o13b)
zsh -c "${k//--bekle 40/--bekle 2}" > "$HEADROOM_DIZIN/c13" 2>&1
bekle "$?" 75 "başka iş koşarken büyük iş başlamadı"
grep -q "5,5 GB istiyor (komuttaki HEADROOM_BELLEK=5632), bütçe 4,7 GB" "$HEADROOM_DIZIN/c13" && tamam "neden bütçeyle söylendi" \
  || hata "bütçe nedeni yok: $(head -1 "$HEADROOM_DIZIN/c13")"
wait
k=$(sarili 'HEADROOM_BELLEK=5632 go test ./buyuk' o13b)
zsh -c "${k//go test .\/buyuk/echo KOSTU}" > "$HEADROOM_DIZIN/c13b" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c13b" && tamam "kuyruk boşalınca tek başına koştu" || hata "tek başına koşmadı"
grep -q "tek başına başlıyor" "$HEADROOM_DIZIN/c13b" && tamam "tek başına başladığını söyledi" || hata "tek başına notu yok"
export HEADROOM_SAHTE_ODA=8000

echo "14. Eski biçimli biletler (kurulum anında koşan ve bekleyen) okunur"
an=$(date +%s)
echo "{\"id\":\"eskikosan\",\"sinif\":\"agir\",\"komut\":\"go test ./eski\",\"cwd\":\"/tmp\",\"oturum\":\"o\",\"oturumKimlik\":\"s\",\"durum\":\"kosuyor\",\"olusturma\":$an,\"sira\":$an,\"sonGorulme\":$an,\"sahipPid\":$$,\"baslama\":$an,\"no\":7,\"gise\":1}" > "$HEADROOM_DIZIN/biletler/eskikosan.json"
echo "{\"id\":\"eskibekle\",\"sinif\":\"tarayici\",\"komut\":\"npx playwright test\",\"cwd\":\"/tmp\",\"oturum\":\"o\",\"oturumKimlik\":\"s\",\"durum\":\"yeni\",\"olusturma\":$an,\"sira\":$an,\"sonGorulme\":$an,\"no\":8}" > "$HEADROOM_DIZIN/biletler/eskibekle.json"
d=$("$HR" durum --json)
bekle "$(jq -r '.kosanlar[] | select(.id == "eskikosan") | .rezervMB' <<<"$d")" 2048 "eski koşan bilet sınıf varsayılanıyla sayıldı"
bekle "$(jq -r '.rezerveler[] | select(.id == "eskibekle") | .tahminMB' <<<"$d")" 1536 "eski bekleyen bilet okundu"
bekle "$(jq -r .bellek.rezervMB <<<"$d")" 2048 "bütçe defteri eski bileti içeriyor"
rm -f "$HEADROOM_DIZIN/biletler/eskikosan.json" "$HEADROOM_DIZIN/biletler/eskibekle.json"

echo "15. Kuyruk dışı koşan bilinen ağır süreç durumda görünür"
cp /bin/sleep "$HEADROOM_DIZIN/vitest" && codesign -f -s - "$HEADROOM_DIZIN/vitest" 2>/dev/null
"$HEADROOM_DIZIN/vitest" 8 &
dis=$!
sleep 0.5
bekle "$(HEADROOM_DIS_ENAZ_MB=0 "$HR" durum --json | jq -r "[.kuyrukDisi[] | select(.pid == $dis)] | length")" 1 "biletsiz vitest kuyruk dışı listelendi"
kill $dis 2>/dev/null; wait $dis 2>/dev/null

echo "16. Hook hızlı: ölçüm ve bekleme yok"
bas=$(perl -MTime::HiRes=time -e 'print time')
kanca 'go test ./hiz' o16 >/dev/null
bit=$(perl -MTime::HiRes=time -e 'print time')
ms=$(perl -e "print int(($bit - $bas) * 1000)")
[ "$ms" -lt 1000 ] && tamam "kanca $ms ms sürdü" || hata "kanca yavaş: $ms ms"

echo "16b. Eski ad (sira) ve takma ad (hr): aynı ikili, aynı davranış"
ADLAR="$HEADROOM_DIZIN/adlar"; mkdir -p "$ADLAR"
# Kurulumdaki gibi: headroom gerçek dosya, sira ve hr ona giden göreli bağ.
cp "$HR" "$ADLAR/headroom"; ln -sf headroom "$ADLAR/sira"; ln -sf headroom "$ADLAR/hr"
GERCEK="$ADLAR/headroom"
durum_ozeti() { "$1" durum --json | jq -c '{surum, k: (.kosanlar | length), b: (.bekleyenler | length), oda: .bellek.odaMB}'; }
ilk=$(durum_ozeti "$HR")
for ad in headroom sira hr; do
  bekle "$(durum_ozeti "$ADLAR/$ad")" "$ilk" "$ad durum çıktısı headroom ile aynı"
  k=$(jq -n --arg c "go test ./ad-$ad" '{tool_name: "Bash", session_id: "o17", cwd: "/tmp", tool_input: {command: $c, run_in_background: true}}' |
      "$ADLAR/$ad" kanca | jq -r '.hookSpecificOutput.updatedInput.command' | head -1)
  case "$k" in "$GERCEK al "*) tamam "$ad kanca sarmayı headroom yoluyla yazdı" ;; *) hata "$ad kanca sarması: $k" ;; esac
  rm -f "$HEADROOM_DIZIN/biletler/$(awk '{print $3}' <<<"$k").json"
done
for c in 'hr kos -- go test ./...' 'headroom kos -- go test ./...' 'sira kos -- go test ./...' \
         '/x/.local/bin/sira al abc --bekle 40 && { go test ./...; }' "'/x/bin/hr' al abc --son 0"; do
  bekle "$(kanca "$c" o17b | wc -c | tr -d ' ')" 0 "yeniden sarılmadı: $c"
done
# Geçişten önce açılmış kabuktaki eski biçim: `…/sira al <bilet> --bekle N && { … }; …/sira al <bilet> --son $?`
k=$(sarili 'go test ./eskibicim' o17c true)
b=$(awk 'NR==1 {print $3}' <<<"$k")
eski="'$ADLAR/sira' al $b --bekle 0 && {
sh -c 'echo ESKI; exit 3'
}; '$ADLAR/sira' al $b --son \$?"
zsh -c "$eski" > "$HEADROOM_DIZIN/c17" 2>&1; kod=$?
bekle "$kod" 3 "eski biçimli sarma çıkış kodunu aynen döndürdü"
grep -q ESKI "$HEADROOM_DIZIN/c17" && tamam "eski biçimli sarmada komut koştu" || hata "eski biçimli sarma komutu koşmadı"
bekle "$(jq -r --arg b "$b" 'select(.olay == "bitti" and .id == $b) | .cikis' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)" 3 "bitiş günlüğe 3 ile yazıldı"
bekle "$(say kosanlar)" 0 "eski biçimli iş bitince slot boşaldı"
# Eski ortam değişkenleri: yeni adı yoksa SIRA_* okunur, ikisi varsa HEADROOM_* kazanır.
ESKIDIZIN="$(mktemp -d)"
jq -n '{tool_name: "Bash", session_id: "o17d", cwd: "/tmp", tool_input: {command: "go test ./eskidizin", run_in_background: true}}' |
  env -u HEADROOM_DIZIN SIRA_DIZIN="$ESKIDIZIN" "$HR" kanca >/dev/null
bekle "$(ls "$ESKIDIZIN/biletler" | wc -l | tr -d ' ')" 1 "SIRA_DIZIN tek başına verilince bilet oraya yazıldı"
bekle "$(SIRA_DIZIN="$ESKIDIZIN" "$HR" durum --json | jq -r '.rezerveler | length')" "$(say rezerveler)" "HEADROOM_DIZIN, SIRA_DIZIN'den önce gelir"
rm -rf "$ESKIDIZIN"
bekle "$(env -u HEADROOM_SAHTE_ODA SIRA_SAHTE_ODA=4321 "$HR" durum --json | jq -r .bellek.odaMB)" 4321 "SIRA_SAHTE_ODA okunuyor"
bekle "$(SIRA_SAHTE_ODA=4321 "$HR" durum --json | jq -r .bellek.odaMB)" 8000 "HEADROOM_SAHTE_ODA önce gelir"

. scripts/dene-faz2.sh
. scripts/dene-faz3.sh
. scripts/dene-kademe.sh
. scripts/dene-kacak.sh

sleep 2.5  # gözcüler çıksın
rm -rf "$HEADROOM_DIZIN"
echo
echo "Geçen: $gecen, kalan: $kalan"
[ "$kalan" = 0 ]
