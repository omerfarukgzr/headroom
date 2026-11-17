# İki kademeli bellek kapısı senaryoları. dene.sh içinden okunur (dene-faz3.sh'den sonra: aynı yardımcılar).
# Sinyaller yalnız bu betiğin başlattığı deneme süreçlerine (sleep) gider. Sahte hız dosyası: "swapin decomp swapout".

export HEADROOM_SAHTE_HIZ_DOSYASI="$HEADROOM_DIZIN/hiz"
hiz() { echo "$1" > "$HEADROOM_SAHTE_HIZ_DOSYASI"; }
kademe() { "$HR" durum --json | jq -r .sikisma.kademe; }
neden_turu() { "$HR" durum --json | jq -r --arg k "$1" '[.bekleyenler[] | select(.komut | contains($k))][0].nedenTuru // "yok"'; }

echo "30. Bellek zorlanıyor: küçük iş başlar, ikincisi birincisi bitene kadar bekler, 4 GB'lık iş bekler"
echo '{"aralik": 0, "sakinSure": 2, "otomatikDuraklat": true, "duraklatGecikme": 2}' > "$HEADROOM_DIZIN/ayarlar.json"
# Önceki senaryonun sıkıştı kademesi ölçülmüş sakinlikle (sakinSure 2 sn) iner.
hiz "0 0 0"; "$HR" durum >/dev/null; sleep 2.2; "$HR" durum >/dev/null
bekle "$(kademe)" sakin "önceki sıkışma ölçülen sakinlikle indi"
hiz "3000 0 0"
k=$(sarili 'go test ./bir30' o30a true); zsh -c "${k//go test .\/bir30/sleep 6.51}" >/dev/null 2>&1 &
p1=$!
bekle_kosul 15 dur_degil 6.51 || sleep 1.5
bekle "$(kademe)" zorlaniyor "durum --json kademe zorlanıyor"
bekle "$("$HR" durum --json | jq -r '"\(.surum) \(.sikisma.sikisiyor)"')" "4 false" "şema 4, sikisiyor (ağır) false"
dur_degil 6.51 && tamam "küçük iş zorlanırken başladı" || hata "küçük iş başlamadı"
"$HR" durum | grep -q "Kuyruk: yeni iş alıyor ama tek tek" && tamam "headroom durum tek tek diyor" || hata "durum metni yok"
k=$(sarili 'go test ./iki30' o30b true); zsh -c "${k//go test .\/iki30/echo IKI}" > "$HEADROOM_DIZIN/c30b" 2>&1 &
p2=$!
sleep 0.5
k=$(sarili 'HEADROOM_BELLEK=4G go test ./buyuk30' o30c true); zsh -c "${k//go test .\/buyuk30/echo BUYUK}" > "$HEADROOM_DIZIN/c30c" 2>&1 &
p3=$!
sleep 2
bekle "$(neden_turu iki30)" zorlaniyor "ikinci iş tek tek bekliyor"
n=$("$HR" durum --json | jq -r '[.bekleyenler[] | select(.komut | contains("iki30"))][0].neden')
grep -q "işler tek tek başlıyor; önünde 1 iş koşuyor" <<<"$n" && tamam "neden: $n" || hata "neden yanlış: $n"
wait $p1 $p2
grep -q IKI "$HEADROOM_DIZIN/c30b" && tamam "birincisi bitince ikincisi koştu" || hata "ikinci iş koşmadı"
sleep 1.5
bekle "$(neden_turu buyuk30)" zorlanmaBuyuk "4 GB'lık iş kuyruk boşken de bekliyor (zorlanmada büyük)"
grep -q BUYUK "$HEADROOM_DIZIN/c30c" && hata "4 GB'lık iş zorlanırken koştu" || tamam "4 GB'lık iş koşmadı"
hiz "0 0 0"
wait $p3
grep -q BUYUK "$HEADROOM_DIZIN/c30c" && tamam "zorlanma geçince 4 GB'lık iş koştu" || hata "4 GB'lık iş koşmadı"

echo "31. Zorlanırken duraklatma olmaz; sıkışınca tarayıcı işi duraklatılmaz, yanındaki ağır iş durur, tek kalınca hemen devam eder"
k=$(sarili 'go test ./agir31' o31a true); zsh -c "${k//go test .\/agir31/sleep 22.61}" >/dev/null 2>&1 &
pa=$!
bekle_kosul 15 dur_degil 22.61 || sleep 1.5
k=$(sarili 'npx playwright test e2e31' o31b true); zsh -c "${k//npx playwright test e2e31/sleep 14.62}" >/dev/null 2>&1 &
pb=$!
bekle_kosul 15 dur_degil 14.62 || sleep 1.5
hiz "3000 0 0"
sleep 4
dur_degil 22.61 && dur_degil 14.62 && tamam "zorlanırken iki iş de koşuyor (duraklatma yok)" || hata "zorlanırken duraklatıldı"
hiz "9000 0 9000"
bekle_kosul 10 dur_mu 22.61 && tamam "sıkışınca ağır iş durdu" || hata "ağır iş durmadı ($(surec_durumu 22.61))"
dur_degil 14.62 && tamam "tarayıcı işi duraklatılmadı" || hata "tarayıcı işi durdu"
wait $pb
bekle_kosul 4 dur_degil 22.61 && tamam "tek kalan iş sıkışma sürerken hemen devam etti" || hata "tek iş duraklatılmış kaldı"
bekle "$(jq -r 'select(.olay == "devam" and .komut == "go test ./agir31") | .neden' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)" tekKaldi \
  "günlükte devam nedeni tekKaldi"
hiz "0 0 0"
wait $pa
bekle "$?" 0 "ağır iş normal bitti"

unset HEADROOM_SAHTE_HIZ_DOSYASI
echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"
