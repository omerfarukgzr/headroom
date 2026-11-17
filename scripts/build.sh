#!/bin/bash
# Sıra'yı derler: `sira` komutu ve menü çubuğu uygulaması.
#   scripts/build.sh            → derle ve dist/ altına paketle
#   scripts/build.sh --install  → ayrıca ~/.local/bin/sira ve ~/Applications/Sıra.app olarak kur, uygulamayı başlat
set -euo pipefail
cd "$(dirname "$0")/.."

# .noindex: Spotlight bu klasöre bakmaz, yoksa kurulu uygulamanın yanında ikinci bir kopya görünür
APP="dist/app.noindex/Sıra.app"

# -j 3: derleme makineyi kilitlemesin
swift build -c release -j 3
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/SiraApp" "$APP/Contents/MacOS/Sira"
# Fan yardımcısı uygulamanın içinde taşınır; kullanıcı "İzin ver" deyince /usr/local/libexec altına kurulur.
cp "$BIN/sira-fan" "$APP/Contents/MacOS/sira-fan"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
cp "$BIN/sira" dist/sira
echo "Hazır: $APP ve dist/sira"

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/.local/bin" "$HOME/Applications"
  # Koşan `sira al` süreçleri eski dosyayı kullanmaya devam etsin diye yerine yazmak yerine taşıyarak değiştirilir.
  cp dist/sira "$HOME/.local/bin/sira.yeni"
  mv -f "$HOME/.local/bin/sira.yeni" "$HOME/.local/bin/sira"
  pkill -x Sira 2>/dev/null || true
  sleep 0.5
  rm -rf "$HOME/Applications/Sıra.app"
  cp -R "$APP" "$HOME/Applications/"
  # Kurulunca derleme kopyası silinir, yoksa uygulama listesinde ikinci bir Sıra görünür
  rm -rf "$APP"
  open "$HOME/Applications/Sıra.app"
  echo "Kuruldu: ~/.local/bin/sira ve ~/Applications/Sıra.app"
fi
