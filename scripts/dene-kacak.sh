# Kaçak iş senaryoları (18 Kas 2026 olayı). dene.sh içinden okunur (dene-kademe.sh'den sonra: aynı yardımcılar).
# Ayak izi HEADROOM_SAHTE_AYAKIZI ile sahtelenir, sınır ayarlardan (kacakSiniri) gelir. Sinyaller yalnız bu betiğin
# başlattığı deneme süreçlerine (sleep, perl) gider: hepsi geçici HEADROOM_DIZIN'deki biletlerin ağacındadır.

unset HEADROOM_SAHTE_HIZ_DOSYASI
echo '{"aralik": 0, "sakinSure": 2, "kacakSiniri": 4000}' > "$HEADROOM_DIZIN/ayarlar.json"
gunluk_bitti() { jq -c --arg k "$1" 'select(.olay == "bitti" and .komut == $k)' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1; }

echo "40. Kaçak iş: ağaç ayak izi (5 000 MB) sınırı (4 000 MB) aşınca çocuklar SIGTERM ile durur, kabuk sürer, mesaj basılır"
k=$(sarili 'go test ./kacak40' o40)
bas=$(date +%s)
HEADROOM_SAHTE_AYAKIZI=5000 zsh -c "${k//go test .\/kacak40/sleep 30.41}" > "$HEADROOM_DIZIN/c40" 2>&1
kod=$?
sure=$(( $(date +%s) - bas ))
bekle "$kod" 143 "çıkış kodu 143 (SIGTERM) aynen geldi"
[ "$sure" -lt 10 ] && tamam "30 sn'lik iş $sure sn'de durduruldu" || hata "durdurulmadı ($sure sn)"
bekle "$(surec_durumu 30.41)" yok "sleep süreci kalmadı"
grep -q "durduruldu (SIGTERM, çıkış kodu 143): işin süreç ağacının ayak izi .* 4,9 GB'a çıktı ve bu Mac'in fiziksel olarak taşıyabileceği sınırı (3,9 GB" "$HEADROOM_DIZIN/c40" \
  && tamam "olgu mesajı: $(head -1 "$HEADROOM_DIZIN/c40" | cut -c1-90)…" || hata "mesaj yok: $(cat "$HEADROOM_DIZIN/c40")"
grep -q "Bu iş kendisi şişti (tahmin 2,0 GB, tepe 4,9 GB); hata büyük olasılıkla kodda (sonsuz döngü, sızıntı). Aynı komutu yeniden koşmak aynı sonucu verir." "$HEADROOM_DIZIN/c40" \
  && tamam "mesaj işin kendisinin şiştiğini söylüyor" || hata "şişme cümlesi yok"
grep -q "Hata kodda değil" "$HEADROOM_DIZIN/c40" && hata "mesaj hâlâ 'hata kodda değil' diyor" || tamam "'hata kodda değil' yok"
grep -qE "(koş|dene|yap)\.|[Kk]oşma\b" "$HEADROOM_DIZIN/c40" && hata "mesajda emir kipi var" || tamam "mesajda emir kipi yok"
g=$(gunluk_bitti 'go test ./kacak40')
bekle "$(jq -r '"\(.bitis) \(.cikis) \(.kacakSiniriMB)"' <<<"$g")" "kacak 143 4000" "günlükte bitiş kaçak, çıkış 143, sınır 4000"
bekle "$(jq -r 'select(.olay == "kacak" and .komut == "go test ./kacak40") | "\(.canliMB) \(.sinirMB)"' "$HEADROOM_DIZIN/gunluk.jsonl" | head -1)" "5000 4000" \
  "günlükte kaçak olayı (canlı 5000, sınır 4000)"
bekle "$(jq -r '[to_entries[] | select(.key | contains("go test ./kacak40")) | .value[] | select(.kacak == true and .bellek == null)] | length' "$HEADROOM_DIZIN/bellek-gecmisi.json")" 1 \
  "imza geçmişinde kaçak kaydı (bellek kaynaklı sayılmaz)"

echo "41. Aynı komut düzeltilip yeniden gelince kaçak tepe tahmine girmez: sınıf varsayılanıyla (2 GB) başlar, onay beklemez"
k=$(sarili 'go test ./kacak40' o41)
zsh -c "${k//go test .\/kacak40/echo DUZELDI}" > "$HEADROOM_DIZIN/c41" 2>&1
bekle "$?" 0 "ikinci koşu bitti"
grep -q DUZELDI "$HEADROOM_DIZIN/c41" && tamam "kendiliğinden koştu" || hata "koşmadı: $(cat "$HEADROOM_DIZIN/c41")"
b=$(jq -c 'select(.olay == "basladi" and .komut == "go test ./kacak40")' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)
bekle "$(jq -r '"\(.tahminKaynak) \(.tahminMB)"' <<<"$b")" "sinif 2048" "tahmin sınıf varsayılanı (kaçak tepe sayılmadı)"

echo "42. Eski biçimli imkânsız kayıt (kacak alanı yok, tepe 46 GB, bellek: true) tahmine girmez"
jq '(to_entries | map(if (.key | contains("go test ./kacak40")) then .value = [{"tepeMB": 46436, "sure": 147, "zaman": 1795015637, "cikis": 143, "bellek": true, "fis": "A257"}] else . end) | from_entries)' \
  "$HEADROOM_DIZIN/bellek-gecmisi.json" > "$HEADROOM_DIZIN/bg.json" && mv "$HEADROOM_DIZIN/bg.json" "$HEADROOM_DIZIN/bellek-gecmisi.json"
echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"   # varsayılan sınır: bu Mac'in RAM'i × 1,5
k=$(sarili 'go test ./kacak40' o42)
HEADROOM_SAHTE_ODA=6788 zsh -c "${k//go test .\/kacak40/echo KOSTU}" > "$HEADROOM_DIZIN/c42" 2>&1
grep -q KOSTU "$HEADROOM_DIZIN/c42" && tamam "6,6 GB odada onay beklemeden koştu" || hata "koşmadı: $(cat "$HEADROOM_DIZIN/c42")"
b=$(jq -c 'select(.olay == "basladi" and .komut == "go test ./kacak40")' "$HEADROOM_DIZIN/gunluk.jsonl" | tail -1)
bekle "$(jq -r '"\(.tahminKaynak) \(.tahminMB)"' <<<"$b")" "sinif 2048" "tahmin sınıf varsayılanı (46 GB'lık eski kayıt sayılmadı)"
echo '{"aralik": 0, "sakinSure": 2, "kacakSiniri": 4000}' > "$HEADROOM_DIZIN/ayarlar.json"

echo "43. SIGTERM'i yok sayan kaçak süreç kısa süre sonra SIGKILL ile durur"
echo '$SIG{TERM} = "IGNORE"; sleep 30;' > "$HEADROOM_DIZIN/inatci.pl"
k=$(sarili 'go test ./inatci43' o43)
bas=$(date +%s)
HEADROOM_SAHTE_AYAKIZI=5000 zsh -c "${k//go test .\/inatci43/perl $HEADROOM_DIZIN/inatci.pl}" > "$HEADROOM_DIZIN/c43" 2>&1
kod=$?
sure=$(( $(date +%s) - bas ))
bekle "$kod" 137 "çıkış kodu 137 (SIGKILL)"
[ "$sure" -ge 4 ] && [ "$sure" -lt 15 ] && tamam "SIGTERM'den ~5 sn sonra SIGKILL ($sure sn)" || hata "süre beklenmedik: $sure sn"
bekle "$(jq -r '.bitis' <<<"$(gunluk_bitti 'go test ./inatci43')")" kacak "günlükte bitiş kaçak"

echo "44. Sınırın altındaki iş (3 900 MB, tahminin ~2 katı) durdurulmaz"
k=$(sarili 'go test ./alti44' o44)
HEADROOM_SAHTE_AYAKIZI=3900 zsh -c "${k//go test .\/alti44/sleep 4.44; echo TAMAM}" > "$HEADROOM_DIZIN/c44" 2>&1
bekle "$?" 0 "çıkış kodu 0"
grep -q TAMAM "$HEADROOM_DIZIN/c44" && tamam "iş sonuna kadar koştu" || hata "iş kesildi: $(cat "$HEADROOM_DIZIN/c44")"
bekle "$(jq -r '"\(.bitis) \(.tepeMB)"' <<<"$(gunluk_bitti 'go test ./alti44')")" "basarili 3900" "günlükte başarılı, tepe 3900"
echo '{"aralik": 0, "sakinSure": 2}' > "$HEADROOM_DIZIN/ayarlar.json"
