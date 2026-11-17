#!/bin/bash
# Ekranları pencere açmadan resme çizer.
#   scripts/ekran-cek.sh <çıktı klasörü> [hal…]      (hal: dolu bos sikisma kapali onay duraklatma zorlaniyor; varsayılan hepsi)
# Uydurma veriyle (--ornek) çizer, gerçek kuyruğa dokunulmaz. Önce `swift build` koşmuş olmalı.
# Ayrıca en küçük pencere boyunda (1040x640) dolu hal, uzun sayfalar ve ayarların bütün sekmeleri çizilir.
# Gerçek verinin kopyasıyla çizmek için: HEADROOM_DIZIN=<kopya> .build/debug/HeadroomApp --resim x.png --ekran genel
set -u
cd "$(dirname "$0")/.."
CIKTI="${1:?çıktı klasörü ver}"
shift
HALLER="${*:-dolu bos sikisma kapali onay duraklatma zorlaniyor}"
mkdir -p "$CIKTI"
B=.build/debug/HeadroomApp
export HEADROOM_DIZIN="$(mktemp -d)"
for h in $HALLER; do
  for e in genel isler gecmis menu; do
    "$B" --resim "$CIKTI/$e-$h.png" --ekran "$e" --ornek "$h"
  done
done
for e in genel isler gecmis; do
  "$B" --resim "$CIKTI/$e-dolu-enkucuk.png" --ekran "$e" --ornek dolu --boyut 1040x640
done
"$B" --resim "$CIKTI/genel-dolu-uzun.png" --ekran genel --ornek dolu --boyut 1160x900
"$B" --resim "$CIKTI/gecmis-tum-dolu.png" --ekran gecmis-tum --ornek dolu --boyut 1160x2600
for s in genel sinirlar komutlar fan; do
  "$B" --resim "$CIKTI/ayarlar-$s.png" --ekran "ayarlar-$s" --ornek dolu
done
rm -rf "$HEADROOM_DIZIN"
ls "$CIKTI"
