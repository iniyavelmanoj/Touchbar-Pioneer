#!/bin/zsh
# Builds deckbar (the Touch Bar app) and DeckControl.app (the faceplate).
set -e
cd "$(dirname "$0")"
swiftc -O -target arm64-apple-macos12.0 main.swift Shared.swift -o deckbar
swiftc -O -target arm64-apple-macos12.0 Control/main.swift Shared.swift -o DeckControl.bin
rm -rf DeckControl.app && mkdir -p DeckControl.app/Contents/MacOS DeckControl.app/Contents/Resources
mv DeckControl.bin DeckControl.app/Contents/MacOS/DeckControl
cp deckbar DeckControl.app/Contents/Resources/deckbar
# icon
ICONSET=$(mktemp -d)/AppIcon.iconset; mkdir -p "$ICONSET"
DeckControl.app/Contents/MacOS/DeckControl --icon "$ICONSET/base.png"
for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$ICONSET/base.png" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  sips -z $((sz*2)) $((sz*2)) "$ICONSET/base.png" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
rm "$ICONSET/base.png"
iconutil -c icns "$ICONSET" -o DeckControl.app/Contents/Resources/AppIcon.icns
cat > DeckControl.app/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DeckControl</string>
<key>CFBundleIdentifier</key><string>local.deckcontrol</string>
<key>CFBundleExecutable</key><string>DeckControl</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>DeckControl reads and controls Music and Spotify.</string>
</dict></plist>
PL
codesign --force --deep -s - DeckControl.app >/dev/null 2>&1 || true
echo "Built. Open DeckControl.app"

if [[ "$1" == "--install" ]]; then
  DEST=/Applications; [[ -w $DEST ]] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
  pkill -x DeckControl 2>/dev/null || true
  rm -rf "$DEST/DeckControl.app"; cp -R DeckControl.app "$DEST/DeckControl.app"
  echo "Installed to $DEST/DeckControl.app"
fi
