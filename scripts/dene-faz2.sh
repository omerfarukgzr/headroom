# Faz 2 senaryoları. dene.sh içinden okunur: aynı geçici HEADROOM_DIZIN, aynı yardımcılar (kanca, sarili, bekle, tamam, hata).

# Günlükteki son satır (olay, komut özeti ile); JSON'da "/" kaçırıldığı için grep değil jq.
olay() { jq -c --arg o "$1" --arg k "$2" 'select(.olay == $o and .komut == $k)' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1; }
bitti() { olay bitti "$1"; }
# Komutun başına ağır bir ilk satır koyup ("go test ./<ad>") hook'tan geçirir; sarıldıktan sonra o satır `true` olur.
#   kos_sarili <ad> <komutun kalanı> [zsh|bash]; çıktı $HEADROOM_DIZIN/c-<ad>
kos_sarili() {
  local k
  k=$(sarili "go test ./$1
$2" "o-$1")
  k=${k//go test .\/$1/true}
  "${3:-zsh}" -c "$k" > "$HEADROOM_DIZIN/c-$1" 2>&1
}
cikis_kodu() { bitti "go test ./$1" | jq -r '.cikis // "yok"'; }

echo "17. Sarılan komutun çıkış kodu aynen geçer ve günlüğe yazılır"
sarili 'go test ./bicim' o17 | tail -1 | grep -q '^}; .* al [a-z0-9]* --son \$?$' && tamam "sarmanın sonunda --son \$? var" || hata "kuyruk eki yok"
kos_sarili k17a '(exit 4)';                         bekle "$?" 4 "alt kabukta exit 4 → 4"
kos_sarili k17b 'echo once; exit 3; echo sonra';    bekle "$?" 3 "içinde exit 3 olan komut → 3"
grep -q sonra "$HEADROOM_DIZIN/c-k17b" && hata "exit'ten sonrası koştu" || tamam "exit'ten sonrası koşmadı"
kos_sarili k17c $'echo a\necho b\nfalse';           bekle "$?" 1 "çok satırlı, son satır false → 1"
bekle "$(tr '\n' ' ' < "$HEADROOM_DIZIN/c-k17c")" "a b " "çok satırlının çıktısı aynen"
kos_sarili k17d $'cat <<\'EOF\'\nmerhaba $HOME }\nEOF\n(exit 6)'; bekle "$?" 6 "heredoc'lu komut → 6"
grep -qF 'merhaba $HOME }' "$HEADROOM_DIZIN/c-k17d" && tamam "heredoc gövdesi aynen geldi" || hata "heredoc bozuldu: $(cat "$HEADROOM_DIZIN/c-k17d")"
kos_sarili k17e 'echo yorum # sonu yorum';          bekle "$?" 0 "sonu yorumla biten komut → 0"
kos_sarili k17f 'true | (exit 9)';                  bekle "$?" 9 "boru hattında son öğenin kodu → 9"
kos_sarili k17g 'sleep 0.3 & echo arka';            bekle "$?" 0 "& ile arka plana atan komut → 0"
kos_sarili k17h 'echo x; kill -TERM $$';            bekle "$?" 143 "kabuğu SIGTERM ile öldüren komut → 143"
kos_sarili k17i 'echo once; exit 3' bash;           bekle "$?" 3 "bash'te de exit 3 → 3"
kos_sarili k17j 'cd /; pwd';                        bekle "$(cat "$HEADROOM_DIZIN/c-k17j")" / "cd kabukta kalıyor"
# Eski sarma biçimi (kuyruk eki yok) kurulum anında koşan komutlarda: kodu gözcü kqueue ile öğrenir.
k=$(sarili $'go test ./k17k\nexit 5' o-k17k); k=${k%; *}; k=${k//go test .\/k17k/true}
zsh -c "$k" >/dev/null 2>&1;                        bekle "$?" 5 "eski biçim sarmada exit 5 → 5"
sleep 2.5; "$HR" durum >/dev/null
for p in k17a:4 k17b:3 k17c:1 k17d:6 k17e:0 k17f:9 k17h:143 k17i:3 k17k:5; do
  bekle "$(cikis_kodu "${p%%:*}")" "${p##*:}" "günlükte ${p%%:*} çıkış kodu ${p##*:}"
done
bekle "$(bitti 'go test ./k17h' | jq -r '"\(.sinyal) \(.bitis)"')" "15 sinyal" "SIGTERM sinyal olarak yazıldı, bellek sayılmadı"
bekle "$(bitti 'go test ./k17e' | jq -r .bitis)" basarili "başarı başarı olarak yazıldı"
bekle "$(bitti 'go test ./k17a' | jq -r .bitis)" hata "başarısızlık hata olarak yazıldı"
bekle "$(bitti 'go test ./k17a' | jq -r '"\(.isAdi) \(.oturumKimlik)"')" "go test o-k17a" "günlükte işin adı ve oturum kimliği"
k=$(sarili 'echo hazir && swift build 2>&1 | tail -3' o17b)
zsh -c "${k//swift build/true}" >/dev/null 2>&1
bekle "$(bitti 'echo hazir && swift build 2>&1 | tail -3' | jq -r .isAdi)" "swift build" "birleşik komutta işin adı ağır parça"

echo "18. Aynı iş (heap bayrağı farklı) birincisi koşarken başlamaz, o bitince başlar"
k=$(sarili 'go test ./ayni' o18a true)
zsh -c "${k//go test .\/ayni/sleep 6}" >/dev/null 2>&1 &
sleep 1.5
k=$(sarili 'NODE_OPTIONS=--max-old-space-size=8192 go test ./ayni' o18b)
k=${k//--bekle 40/--bekle 2}
zsh -c "${k//go test .\/ayni/echo KOSTU}" > "$HEADROOM_DIZIN/c18b" 2>&1
bekle "$?" 75 "ikinci kopya 75 ile çıktı"
grep -q KOSTU "$HEADROOM_DIZIN/c18b" && hata "ikinci kopya koştu" || tamam "ikinci kopya koşmadı"
grep -qE "Neden: aynı iş zaten koşuyor: A[0-9]+, [0-9]+ saniyedir \([^)]+ oturumundan\)" "$HEADROOM_DIZIN/c18b" \
  && tamam "neden olgu cümlesi: $(grep -oE 'aynı iş zaten koşuyor: [^;]+' "$HEADROOM_DIZIN/c18b")" || hata "neden yok: $(head -1 "$HEADROOM_DIZIN/c18b")"
k=$(sarili 'NODE_OPTIONS=--max-old-space-size=8192 go test ./ayni' o18c true)
zsh -c "${k//go test .\/ayni/echo KOSTU}" > "$HEADROOM_DIZIN/c18c" 2>&1 &
sleep 1.5
bekle "$("$HR" durum --json | jq -r '[.bekleyenler[] | select(.nedenTuru == "ayniIs")] | length')" 1 "arka plandaki kopya aynı işi bekliyor"
wait
grep -q KOSTU "$HEADROOM_DIZIN/c18c" && tamam "birincisi bitince ikincisi koştu" || hata "ikincisi koşmadı"
ilk=$(bitti 'go test ./ayni' | jq -r .zaman)
son=$(olay basladi 'NODE_OPTIONS=--max-old-space-size=8192 go test ./ayni' | jq -r .zaman)
[ -n "$ilk" ] && [ -n "$son" ] && [ "$son" -ge "$ilk" ] && tamam "ikincisi birincisi bittikten sonra başladı" || hata "sıra yanlış ($ilk, $son)"

echo "19. Bellek yüzünden sonlanan iş: kod aynen, olgu mesajı; ikincisinden sonra soğuma, elle kaldırma"
# Oda 12 GB: 9 GB tepe bütçeyi (8 GB tavan) aşar ama sonraki tahmin (10,8 GB) çok büyük sayılmaz (Faz 3 onayı devreye girmesin).
export HEADROOM_SAHTE_ODA=12000
echo 'sleep 1.6; kill -9 $$' > "$HEADROOM_DIZIN/oldur.sh"
for i in 1 2; do
  k=$(sarili 'go test ./sisen' o19)
  HEADROOM_SAHTE_AYAKIZI=9000 zsh -c "${k//go test .\/sisen/sh $HEADROOM_DIZIN/oldur.sh}" > "$HEADROOM_DIZIN/c19-$i" 2>&1
  bekle "$?" 137 "$i. deneme: çıkış kodu 137 aynen geçti"
  grep -q "bellek yüzünden sonlandı (SIGKILL, çıkış kodu 137" "$HEADROOM_DIZIN/c19-$i" && grep -q "Hata kodda değil" "$HEADROOM_DIZIN/c19-$i" \
    && tamam "$i. deneme: ajana olgu mesajı yazıldı" || hata "mesaj yok: $(cat "$HEADROOM_DIZIN/c19-$i")"
  sleep 0.5
done
grep -q "5 dk soğuma bekletir" "$HEADROOM_DIZIN/c19-2" && tamam "ikinci mesaj soğumayı söylüyor" || hata "soğuma notu yok"
bekle "$(bitti 'go test ./sisen' | jq -r '"\(.bitis) \(.sinyal)"')" "bellek 9" "günlükte bellek yüzünden sonlandı"
bekle "$(jq -r '[to_entries[] | select(.key | contains("go test ./sisen")) | .value[] | select(.bellek == true)] | length' "$HEADROOM_DIZIN/bellek-gecmisi.json")" 2 \
  "imza geçmişinde iki bellek kaydı"
k=$(sarili 'go test ./sisen' o19)
b19=$(grep -oE "al [a-z0-9]+" <<<"$k" | head -1 | cut -d' ' -f2)
zsh -c "${k//--bekle 40/--bekle 2}" > "$HEADROOM_DIZIN/c19-3" 2>&1
bekle "$?" 75 "üçüncü deneme soğumada bekledi"
grep -q "Neden: aynı komut son 10 dk içinde 2 kez bellek yüzünden sonlandı; soğuma 4 dk sonra bitiyor" "$HEADROOM_DIZIN/c19-3" \
  && tamam "soğuma nedeni yazıldı" || hata "soğuma nedeni yok: $(head -1 "$HEADROOM_DIZIN/c19-3")"
bekle "$("$HR" durum --json | jq -r ".rezerveler[] | select(.id == \"$b19\") | .nedenTuru")" soguma "durumda soğumada görünüyor"
"$HR" baslat "$b19" >/dev/null; bekle "$?" 0 "headroom baslat soğumayı kaldırdı"
k=$(sarili 'go test ./sisen' o19)
zsh -c "${k//go test .\/sisen/echo KOSTU}" > "$HEADROOM_DIZIN/c19-4" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c19-4" && tamam "elle kaldırılınca koştu" || hata "elle kaldırılınca koşmadı: $(head -1 "$HEADROOM_DIZIN/c19-4")"
export HEADROOM_SAHTE_ODA=8000

echo "20. Sahiplenilmemiş bilet rezerve görünmez, kısa sürede kalkar; geç gelen komut yine sıraya girer"
echo '{"aralik": 0, "sakinSure": 2, "sahipsizSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"
k=$(sarili 'go test ./sahipsiz' o20)
b20=$(grep -oE "al [a-z0-9]+" <<<"$k" | head -1 | cut -d' ' -f2)
bekle "$("$HR" durum --json | jq -r "[.rezerveler[] | select(.id == \"$b20\")] | length")" 0 "rezerve diye görünmüyor"
"$HR" durum | grep -q "$b20" && hata "durum metninde sahipsiz bilet var" || tamam "durum metninde sahipsiz bilet yok"
sleep 2.5; "$HR" durum >/dev/null
[ -f "$HEADROOM_DIZIN/biletler/$b20.json" ] && hata "sahipsiz bilet duruyor" || tamam "sahipsiz bilet kuyruktan kalktı"
zsh -c "${k//go test .\/sahipsiz/echo KOSTU}" > "$HEADROOM_DIZIN/c20" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c20" && [ -n "$(jq -c --arg b "$b20" 'select(.id == $b and .olay == "basladi")' "$HEADROOM_DIZIN/gunluk.jsonl")" ] \
  && tamam "geç gelen komut biletini geri alıp sıradan geçti" || hata "geç gelen komut sıradan geçmedi"
echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"

echo "21. headroom kos sinyalle biten çocukta 128 + sinyal döndürür"
"$HR" kos -- sh -c 'kill -9 $$' >/dev/null 2>&1
bekle "$?" 137 "kos: SIGKILL → 137"

echo "22. Dış sözleşme: durum ve projeler şema sürümü, projeler hızlı"
bekle "$("$HR" durum --json | jq -r .surum)" 4 "durum --json surum 4"
bas=$(perl -MTime::HiRes=time -e 'print time')
p=$("$HR" projeler --json)
bit=$(perl -MTime::HiRes=time -e 'print time')
ms=$(perl -e "print int(($bit - $bas) * 1000)")
bekle "$(jq -r .surum <<<"$p")" 1 "projeler --json surum 1"
bekle "$(jq -r '.projeler | type' <<<"$p")" array "projeler dizi"
[ "$ms" -lt 1000 ] && tamam "projeler $ms ms sürdü ($(jq -r '.projeler | length' <<<"$p") proje)" || hata "projeler yavaş: $ms ms"
