#!/bin/bash
# Headroom'u derler: `headroom` komutu ve menü çubuğu uygulaması.
#   scripts/build.sh            → derle ve dist/ altına paketle
#   scripts/build.sh --install  → ayrıca kur (scripts/kur.sh): ~/.local/bin/headroom (+ hr, sira bağları),
#                                 ~/Applications/Headroom.app, ayar klasörü geçişi; uygulamayı başlatır
set -euo pipefail
cd "$(dirname "$0")/.."

# .noindex: Spotlight bu klasöre bakmaz, yoksa kurulu uygulamanın yanında ikinci bir kopya görünür
APP="dist/app.noindex/Headroom.app"

# -j 3: derleme makineyi kilitlemesin
swift build -c release -j 3
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP" "dist/app.noindex/Sıra.app" dist/sira
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/HeadroomApp" "$APP/Contents/MacOS/Headroom"
# Fan yardımcısı uygulamanın içinde taşınır; kullanıcı "İzin ver" deyince /usr/local/libexec altına kurulur.
cp "$BIN/headroom-fan" "$APP/Contents/MacOS/headroom-fan"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
cp "$BIN/headroom" dist/headroom
echo "Hazır: $APP ve dist/headroom"

if [ "${1:-}" = "--install" ]; then
  scripts/kur.sh
fi
