# Faz 3 senaryoları. dene.sh içinden okunur: aynı geçici HEADROOM_DIZIN, aynı yardımcılar (kanca, sarili, bekle, tamam, hata, olay).
# Sinyaller yalnız bu betiğin başlattığı deneme süreçlerine (sleep) gider: hepsi geçici HEADROOM_DIZIN'deki biletlerin ağacındadır.

kanca_klasor() { # $1 komut, $2 oturum, $3 klasör, $4 arka plan
  jq -n --arg c "$1" --arg s "$2" --arg d "$3" --argjson bg "${4:-false}" \
    '{tool_name: "Bash", session_id: $s, cwd: $d, tool_input: {command: $c, run_in_background: $bg}}' | "$HR" kanca
}
bilet_id() { grep -oE "al [a-z0-9]+" <<<"$1" | head -1 | cut -d' ' -f2; }
kosan() { "$HR" durum --json | jq -c --arg k "$1" '[.kosanlar[] | select(.komut | contains($k))][0] // {}'; }
# Tek bir sleep sürecinin durumu (T = durdurulmuş). Süre tekil seçildiği için yalnız bu betiğin süreci eşleşir.
surec_durumu() { local p; p=$(pgrep -f "^sleep $1\$" | head -1); [ -n "$p" ] && ps -o stat= -p "$p" | cut -c1 || echo yok; }
bekle_kosul() { # $1 saniye, $2… komut: doğru olana kadar
  local s=$1; shift
  for _ in $(seq $((s * 5))); do "$@" && return 0; sleep 0.2; done; return 1
}
dur_mu() { [ "$(surec_durumu "$1")" = T ]; }
dur_degil() { local d; d=$(surec_durumu "$1"); [ "$d" != T ] && [ "$d" != yok ]; }

echo "23. Çok büyük iş: oda 5 GB iken 8 GB'lık iş kuyruk boşken de başlamaz, onayla başlar; 6 GB'lık iş tek başına başlar"
export HEADROOM_SAHTE_ODA=5120
k=$(sarili 'HEADROOM_BELLEK=8G go test ./cokbuyuk' o23)
b23=$(bilet_id "$k")
bas=$(date +%s)
zsh -c "${k//go test .\/cokbuyuk/echo KOSTU}" > "$HEADROOM_DIZIN/c23" 2>&1
bekle "$?" 75 "ön planda 75 ile döndü"
[ $(( $(date +%s) - bas )) -lt 15 ] && tamam "45 sn beklemeden döndü" || hata "onay için boşuna bekledi"
grep -q KOSTU "$HEADROOM_DIZIN/c23" && hata "çok büyük iş kendiliğinden koştu" || tamam "kuyruk boşken de başlamadı"
grep -q "kullanıcının onayını bekliyor. Bu iş 8,0 GB istiyor (komuttaki HEADROOM_BELLEK=8192); kuyruk boşken bu Mac'te 5,0 GB çalışma odası var, iş bu makineye sığmıyor" "$HEADROOM_DIZIN/c23" \
  && tamam "olgu mesajı: $(head -1 "$HEADROOM_DIZIN/c23" | cut -c1-60)…" || hata "mesaj yok: $(cat "$HEADROOM_DIZIN/c23")"
grep -qE "(koş|dene|yap)\.|[Kk]oşma\b" "$HEADROOM_DIZIN/c23" && hata "mesajda emir kipi var" || tamam "mesajda emir kipi yok"
bekle "$("$HR" durum --json | jq -r ".rezerveler[] | select(.id == \"$b23\") | .nedenTuru")" onay "yeri tutuluyor, nedeni onay"
k=$(sarili 'HEADROOM_BELLEK=8G go test ./cokbuyuk' o23 true)
bekle "$(bilet_id "$k")" "$b23" "arka planda yeniden denemede aynı bilet"
zsh -c "${k//go test .\/cokbuyuk/echo KOSTU}" > "$HEADROOM_DIZIN/c23b" 2>&1 &
p23=$!
sleep 3
bekle "$("$HR" durum --json | jq -r "[.bekleyenler[] | select(.id == \"$b23\" and .nedenTuru == \"onay\")] | length")" 1 "arka planda onay bekliyor"
k=$(sarili 'go vet ./kucuk23' o23c)
zsh -c "${k//go vet .\/kucuk23/echo KUCUK}" > "$HEADROOM_DIZIN/c23c" 2>&1
grep -q KUCUK "$HEADROOM_DIZIN/c23c" && tamam "arkasındaki küçük iş beklemeden koştu" || hata "küçük iş bekledi: $(head -1 "$HEADROOM_DIZIN/c23c")"
grep -q KOSTU "$HEADROOM_DIZIN/c23b" && hata "onaysız koştu" || tamam "3 sn sonra hâlâ başlamadı"
"$HR" baslat "$b23" | grep -q "onaylandı" && tamam "headroom baslat onayladı" || hata "baslat onay demedi"
wait $p23
grep -q KOSTU "$HEADROOM_DIZIN/c23b" && tamam "onaydan sonra koştu" || hata "onaydan sonra koşmadı"
grep -q "tek başına başlıyor" "$HEADROOM_DIZIN/c23b" && tamam "tek başına başladığını söyledi" || hata "tek başına notu yok"
k=$(sarili 'HEADROOM_BELLEK=6G go test ./alti' o23d)
zsh -c "${k//go test .\/alti/echo KOSTU}" > "$HEADROOM_DIZIN/c23d" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c23d" && grep -q "tek başına başlıyor" "$HEADROOM_DIZIN/c23d" && tamam "6 GB'lık iş (odayı az aşan) tek başına başladı" \
  || hata "6 GB başlamadı: $(cat "$HEADROOM_DIZIN/c23d")"
export HEADROOM_SAHTE_ODA=8000

echo "24. Bu Mac'te koşmayan komutlar: hook reddeder, mesaj görünür, başka komut etkilenmez, kural projeye bağlanabilir"
mesaj="Tam tip kontrolü yerelde koşmaz; PR'daki testte koşar. Yerelde yalnız değişen dosyalara eslint ve ilgili vitest koş."
"$HR" kural ekle vue-tsc --mesaj "$mesaj" >/dev/null
bekle "$("$HR" kural --json | jq -r '.kurallar[0].komut')" vue-tsc "kural eklendi"
c=$(kanca 'cd /tmp && pnpm exec vue-tsc --noEmit 2>&1 | tail -20' o24)
bekle "$(jq -r .hookSpecificOutput.permissionDecision <<<"$c")" deny "permissionDecision deny"
bekle "$(jq -r .hookSpecificOutput.hookEventName <<<"$c")" PreToolUse "hookEventName PreToolUse"
neden=$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$c")
grep -qF "bu Mac'te koşmayacak şekilde ayarlı" <<<"$neden" && grep -qF "$mesaj" <<<"$neden" && tamam "neden: $neden" || hata "neden yanlış: $neden"
bekle "$(jq -r '.hookSpecificOutput.updatedInput // "yok"' <<<"$c")" yok "komut sarılmadı"
c=$(kanca 'node node_modules/vue-tsc/bin/vue-tsc.js --noEmit' o24)
bekle "$(jq -r .hookSpecificOutput.permissionDecision <<<"$c")" deny "node …/node_modules/vue-tsc biçimi de reddedildi"
sarili 'go test ./baska24' o24 | grep -q "al .* --bekle" && tamam "listede olmayan komut normal sarıldı" || hata "başka komut etkilendi"
bekle "$(kanca 'echo vue-tsc' o24 | wc -c | tr -d ' ')" 0 "komut konumunda olmayan vue-tsc etkilenmedi"
r=$(jq -c 'select(.olay == "reddedildi")' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)
bekle "$(jq -r '"\(.kural) \(.isAdi) \(.oturumKimlik)"' <<<"$r")" "vue-tsc vue-tsc o24" "günlükte reddedildi olayı (kural, iş adı, oturum)"
"$HR" kural sil 1 >/dev/null
mkdir -p "$HEADROOM_DIZIN/projeA/.git" "$HEADROOM_DIZIN/projeA/alt" "$HEADROOM_DIZIN/projeB/.git"
"$HR" kural ekle vue-tsc --proje "$HEADROOM_DIZIN/projeA" --mesaj "yalnız A" >/dev/null
bekle "$(kanca_klasor 'vue-tsc --noEmit' o24 "$HEADROOM_DIZIN/projeA/alt" | jq -r .hookSpecificOutput.permissionDecision)" deny "kural projeA'da geçerli"
bekle "$(kanca_klasor 'vue-tsc --noEmit' o24 "$HEADROOM_DIZIN/projeB" | jq -r '.hookSpecificOutput.permissionDecision // "yok"')" yok "projeB'de geçerli değil"
kanca_klasor 'vue-tsc --noEmit' o24 "$HEADROOM_DIZIN/projeB" | jq -r .hookSpecificOutput.updatedInput.command | grep -q "al .* --bekle" \
  && tamam "projeB'de normal sıraya girdi" || hata "projeB'de sarılmadı"
"$HR" kural sil 1 >/dev/null
bekle "$("$HR" kural --json | jq -r '.kurallar | length')" 0 "kural silindi"
# Sahiplenilmemiş biletler sonraki senaryolarda yer tutmasın.
rm -f "$HEADROOM_DIZIN"/biletler/*.json

echo "25. Sahte sıkışmada iki koşan işten genç olan duraklar (T), sıkışma geçince devam eder, kodu doğru yazılır"
echo '{"aralik": 0, "sakinSure": 2, "duraklatGecikme": 2, "devamAraligi": 1, "tekrarBekleme": 1000, "otomatikDuraklat": true}' > "$HEADROOM_DIZIN/ayarlar.json"
export HEADROOM_SAHTE_HIZ_DOSYASI="$HEADROOM_DIZIN/hiz"
echo "0 0" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
k=$(sarili 'go test ./eski25' o25a true); zsh -c "${k//go test .\/eski25/sleep 24.11}" >/dev/null 2>&1 &
pa=$!
bekle_kosul 15 dur_degil 24.11 || sleep 1.5
k=$(sarili 'go test ./genc25' o25b true); zsh -c "${k//go test .\/genc25/sleep 12.12; exit 3}" >/dev/null 2>&1 &
pb=$!
bekle_kosul 15 dur_degil 12.12 || sleep 1.5
bas=$(date +%s)
echo "9000 0 9000" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
bekle_kosul 10 dur_mu 12.12 && tamam "genç iş durdu (süreç durumu T, $(( $(date +%s) - bas )) sn)" || hata "genç iş durmadı ($(surec_durumu 12.12))"
dur_degil 24.11 && tamam "eski iş koşmaya devam ediyor ($(surec_durumu 24.11))" || hata "eski iş de durdu"
bekle "$(kosan genc25 | jq -r '"\(.duraklatildi) \(.duraklatma.neden)"')" "true sikisma" "durumda duraklatıldı, neden sıkışma"
bekle "$("$HR" durum --json | jq -r .duraklatilan)" 1 "durum --json duraklatilan 1"
sleep 3
bekle "$(surec_durumu 12.12)" T "sıkışma sürerken duruyor"
echo "0 0" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
bekle_kosul 10 dur_degil 12.12 && tamam "sıkışma geçince devam etti ($(surec_durumu 12.12))" || hata "devam etmedi"
wait $pb
bekle "$?" 3 "genç işin çıkış kodu 3 aynen geçti"
sleep 0.5
g=$(jq -c 'select(.olay == "bitti" and .komut == "go test ./genc25")' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)
bekle "$(jq -r '"\(.cikis) \(.bitis) \(.duraklatmaSayisi)"' <<<"$g")" "3 hata 1" "günlükte çıkış 3, hata, 1 duraklatma"
[ "$(jq -r '.duraklatmaSn // 0' <<<"$g")" -ge 3 ] && tamam "duraklatma süresi yazıldı ($(jq -r .duraklatmaSn <<<"$g") sn)" || hata "süre yok: $g"
bekle "$(jq -r 'select(.olay == "devam" and .komut == "go test ./genc25") | .neden' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)" sakinlesti "günlükte devam nedeni sakinleşti"
wait $pa

echo "26. Duraklatan gözcü öldürülünce iş devam ettirilir (SIGKILL: öbür gözcü, SIGTERM: kendisi)"
for sinyal in KILL TERM; do
  sure=$([ $sinyal = KILL ] && echo 11.21 || echo 11.22)
  k=$(sarili "go test ./eski26$sinyal" "o26a$sinyal" true); zsh -c "${k//go test .\/eski26$sinyal/sleep 24.2$([ $sinyal = KILL ] && echo 1 || echo 2)}" >/dev/null 2>&1 &
  pa=$!
  bekle_kosul 15 dur_degil 24.2$([ $sinyal = KILL ] && echo 1 || echo 2) || sleep 1.5
  k=$(sarili "go test ./genc26$sinyal" "o26b$sinyal" true); zsh -c "${k//go test .\/genc26$sinyal/sleep $sure}" >/dev/null 2>&1 &
  pb=$!
  bekle_kosul 15 dur_degil $sure || sleep 1.5
  echo "9000 0 9000" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
  bekle_kosul 10 dur_mu $sure && tamam "$sinyal: genç iş durdu" || hata "$sinyal: genç iş durmadı"
  gp=$(kosan "genc26$sinyal" | jq -r '.gozcuPid // empty')
  [ -n "$gp" ] && kill -$sinyal "$gp"
  bekle_kosul 8 dur_degil $sure && tamam "$sinyal: gözcü ($gp) ölünce devam etti, sıkışma sürerken" || hata "$sinyal: iş durmuş kaldı"
  bekle "$(jq -r "select(.olay == \"devam\" and .komut == \"go test ./genc26$sinyal\") | .neden" "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)" gozcuYok "$sinyal: günlükte devam nedeni gözcü yok"
  echo "0 0" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
  wait $pb
  bekle "$?" 0 "$sinyal: iş normal bitti"
  wait $pa
done

echo "27. Elle duraklat / devam"
k=$(sarili 'go test ./elle27' o27 true); zsh -c "${k//go test .\/elle27/sleep 9.31}" >/dev/null 2>&1 &
p=$!
sleep 1.5
fis=$(kosan elle27 | jq -r .fis)
"$HR" duraklat "$fis" | grep -q "duraklatıldı" && tamam "headroom duraklat $fis" || hata "duraklat demedi"
bekle "$(surec_durumu 9.31)" T "elle duraklatılan iş durdu"
sleep 3
bekle "$(surec_durumu 9.31)" T "sıkışma yokken de kendiliğinden devam etmedi"
c=$("$HR" devam "$fis" 2>&1); grep -q "devam ediyor" <<<"$c" && tamam "headroom devam $fis" || hata "devam demedi: $c"
dur_degil 9.31 && tamam "devam etti" || hata "devam etmedi"
wait $p
bekle "$?" 0 "elle duraklatılan iş normal bitti"
"$HR" duraklat A999 2>/dev/null; bekle "$?" 1 "olmayan işte 1"
echo "28. Duraklatılmış iş sahipsiz kalmaz: bilet silinince ve kuyruk kapatılınca devam eder"
for yol in sil kapat; do
  sure=$([ $yol = sil ] && echo 8.41 || echo 8.42)
  k=$(sarili "go test ./sahip28$yol" o28 true); zsh -c "${k//go test .\/sahip28$yol/sleep $sure}" >/dev/null 2>&1 &
  p=$!
  sleep 1.5
  b=$(kosan "sahip28$yol")
  "$HR" duraklat "$(jq -r .fis <<<"$b")" >/dev/null
  bekle "$(surec_durumu $sure)" T "$yol: duraklatıldı"
  if [ $yol = sil ]; then rm -f "$HEADROOM_DIZIN/biletler/$(jq -r .id <<<"$b").json"; else echo '{"etkin": false}' > "$HEADROOM_DIZIN/ayarlar.json"; fi
  bekle_kosul 6 dur_degil $sure && tamam "$yol: devam ettirildi" || hata "$yol: durmuş kaldı"
  wait $p
  echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"
done
echo "29. Boru hattında asıl araç sıkışmada öldü, \$? 0: başarı sayılmaz (şüpheli), olgu mesajı, kod aynen 0"
echo 'sleep 4; kill 15, $$;' > "$HEADROOM_DIZIN/oz.pl"
echo "0 0" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
k=$(sarili 'go test ./boru29 | cat' o29)
HEADROOM_SAHTE_AYAKIZI=9000 zsh -c "${k//go test .\/boru29/perl $HEADROOM_DIZIN/oz.pl}" > "$HEADROOM_DIZIN/c29" 2>&1 &
p=$!
sleep 1.5
echo "9000 0 9000" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
wait $p
bekle "$?" 0 "çıkış kodu değiştirilmedi (0)"
grep -q "bellek sıkışması sürerken bitti (çıkış kodu 0" "$HEADROOM_DIZIN/c29" && grep -q "son komuta (cat) aittir" "$HEADROOM_DIZIN/c29" \
  && grep -q "Sonuç tamamlanmış sayılmaz" "$HEADROOM_DIZIN/c29" && tamam "olgu mesajı: $(head -1 "$HEADROOM_DIZIN/c29" | cut -c1-70)…" \
  || hata "mesaj yok: $(cat "$HEADROOM_DIZIN/c29")"
bekle "$(jq -r 'select(.olay == "bitti" and .komut == "go test ./boru29 | cat") | "\(.bitis) \(.cikis)"' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)" "supheli 0" \
  "günlükte şüpheli, çıkış 0"
bekle "$(jq -r '[to_entries[] | select(.key | contains("go test ./boru29")) | .value[] | select(.bellek == true)] | length' "$HEADROOM_DIZIN/bellek-gecmisi.json")" 1 \
  "imza geçmişinde bellek kaynaklı (soğuma sayacına girer)"
echo "0 0" > "$HEADROOM_SAHTE_HIZ_DOSYASI"
sleep 2.5
unset HEADROOM_SAHTE_HIZ_DOSYASI
echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"
