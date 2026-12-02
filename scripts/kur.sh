#!/bin/bash
# dist/ altındaki derlemeyi kurar (scripts/build.sh --install çağırır; derlemez).
#   1. ayar klasörü geçişi: ~/.config/sira → ~/.config/headroom, eski yolda ona giden bağ kalır
#   2. ~/.local/bin/headroom (taşıyarak değiştirilir), hr ve sira → headroom bağları
#   3. kuyruk dışı yakalayıcı: ~/Library/LaunchAgents/com.headroom.yakalayici.plist (`headroom yakala`)
#   4. ~/Applications/Headroom.app (eski Sıra.app kaldırılır), uygulama başlatılır
# İkinci kez koşunca 1. adım bir şey yapmaz; öbür adımlar dosyaları yeniler.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="dist/app.noindex/Headroom.app"
[ -x dist/headroom ] && [ -d "$APP" ] || { echo "kur: önce scripts/build.sh koş (dist/headroom ve $APP yok)" >&2; exit 1; }

KONFIG="$HOME/.config"
YERBIN="$HOME/.local/bin"
mkdir -p "$KONFIG" "$YERBIN" "$HOME/Applications"

# Eski ve yeni uygulama kapatılır; eski uygulama kapanırken fanı Mac'e geri verir.
pkill -x Sira 2>/dev/null || true
pkill -x Headroom 2>/dev/null || true
sleep 0.5

# 1. Ayar klasörü. Yeniden adlandırma ve bağ tek süreçte peş peşe yapılır: eski ikiliyle koşan gözcüler ve bekleyen
# `sira al` süreçleri aradaki boşlukta eski yolu boş bulup yeni bir klasör açmasın. Bağ varsa ya da ad doluysa
# os.symlink hata verir, sessizce üstüne yazılmaz.
if [ ! -e "$KONFIG/headroom" ] && [ ! -L "$KONFIG/headroom" ] && [ -d "$KONFIG/sira" ] && [ ! -L "$KONFIG/sira" ]; then
  /usr/bin/python3 -c '
import os, sys
k = sys.argv[1]
os.rename(os.path.join(k, "sira"), os.path.join(k, "headroom"))
os.symlink("headroom", os.path.join(k, "sira"))
' "$KONFIG"
  echo "Ayar klasörü taşındı: ~/.config/sira → ~/.config/headroom (eski yol ona giden bağ)"
elif [ -d "$KONFIG/headroom" ] && [ -d "$KONFIG/sira" ] && [ ! -L "$KONFIG/sira" ]; then
  echo "kur: UYARI ~/.config/headroom ve ~/.config/sira ikisi de gerçek klasör; ikisine de dokunulmadı." >&2
  echo "     Yeni sürüm ~/.config/headroom'u, eski sürüm ~/.config/sira'yı kullanır. Birini elle birleştir." >&2
fi

# 2. Komut. Koşan `headroom al` / `sira al` süreçleri eski dosyayı (eski inode) kullanmaya devam etsin diye
# yerine yazılmaz, taşınarak değiştirilir.
cp dist/headroom "$YERBIN/.headroom.yeni"
mv -f "$YERBIN/.headroom.yeni" "$YERBIN/headroom"
# hr takma ad, sira eski ad: ikisi de headroom'a giden göreli bağ. Var olan gerçek `sira` dosyası da bağla
# değiştirilir (taşıyarak; koşan eski süreçler eski inode'la sürer).
for ad in hr sira; do
  hedef="$YERBIN/$ad"
  if [ -L "$hedef" ] && [ "$(readlink "$hedef")" = "headroom" ]; then continue; fi
  if [ -d "$hedef" ] && [ ! -L "$hedef" ]; then echo "kur: $hedef bir klasör, bağ kurulmadı" >&2; continue; fi
  ln -sfn headroom "$YERBIN/.$ad.yeni"
  mv -fh "$YERBIN/.$ad.yeni" "$hedef"
done

# 3. Kuyruk dışı yakalayıcı (launchd): uygulama kapalıyken de koşar. Yeni ikiliyle yeniden başlatılır.
AJAN="$HOME/Library/LaunchAgents/com.headroom.yakalayici.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$AJAN" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.headroom.yakalayici</string>
  <key>ProgramArguments</key><array><string>$YERBIN/headroom</string><string>yakala</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>ProcessType</key><string>Background</string>
  <key>StandardErrorPath</key><string>$KONFIG/headroom/yakalayici.log</string>
</dict>
</plist>
PLIST
launchctl bootout "gui/$(id -u)/com.headroom.yakalayici" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AJAN"

# 4. Uygulama
rm -rf "$HOME/Applications/Sıra.app" "$HOME/Applications/Headroom.app"
cp -R "$APP" "$HOME/Applications/"
# Kurulunca derleme kopyası silinir, yoksa uygulama listesinde ikinci bir Headroom görünür
rm -rf "$APP"
open "$HOME/Applications/Headroom.app"
echo "Kuruldu: ~/.local/bin/headroom (hr, sira) ve ~/Applications/Headroom.app"
