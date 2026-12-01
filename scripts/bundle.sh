#!/usr/bin/env bash
# Build release binaries and assemble build/Crawler.app (+ build/crawler CLI).
# Usage: scripts/bundle.sh [output-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build}"
VERSION="$(sed -n 's/.*crawlerVersion = "\(.*\)".*/\1/p' "$ROOT/Sources/CrawlerKit/Config.swift")"

# UNIVERSAL=1 builds for Apple Silicon and Intel (used for releases).
ARCHS=()
[ "${UNIVERSAL:-0}" = 1 ] && ARCHS=(--arch arm64 --arch x86_64)
swift build -c release --package-path "$ROOT" "${ARCHS[@]+"${ARCHS[@]}"}"
BIN="$(swift build -c release --package-path "$ROOT" "${ARCHS[@]+"${ARCHS[@]}"}" --show-bin-path)"

APP="$OUT/Crawler.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/crawlerd" "$APP/Contents/MacOS/crawlerd"
cp "$BIN/crawler" "$OUT/crawler"
cp "$BIN/crawler" "$APP/Contents/MacOS/crawler"
sed "s/__VERSION__/$VERSION/g" "$ROOT/scripts/Info.plist" > "$APP/Contents/Info.plist"

# App icon: the crawler renders its own portrait.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
"$APP/Contents/MacOS/crawlerd" --render "$ICONSET/icon_512x512@2x.png" --icon --no-text \
  --width 512 --height 512 --scale 2 --seconds 0.35 \
  --set:size 1.45 --set:mode stay --set:design wire --set:palette classic --set:ghosts on --set:threads off
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  [ "$s" != 512 ] && sips -z $d $d "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"

# Sign with a stable local certificate so the Screen Recording permission survives rebuilds.
# Falls back to an ad-hoc signature (permission then has to be re-granted after each update).
if IDENTITY="$("$ROOT/scripts/signing.sh" 2>/dev/null)"; then
  codesign --force --sign "$IDENTITY" --keychain "$HOME/Library/Keychains/crawler-signing.keychain-db" \
    --identifier dev.crawler.app "$APP/Contents/MacOS/crawler" "$APP"
else
  echo "warning: no local signing identity, using ad-hoc signature" >&2
  codesign --force --sign - --identifier dev.crawler.app "$APP"
fi

echo "$APP"
