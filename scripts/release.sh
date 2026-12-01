#!/usr/bin/env bash
# Build a universal Crawler.app and zip it for a GitHub release.
#   scripts/release.sh            build build/Crawler.zip
#   scripts/release.sh --publish  also create the GitHub release (needs gh)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(sed -n 's/.*crawlerVersion = "\(.*\)".*/\1/p' "$ROOT/Sources/CrawlerKit/Config.swift")"

UNIVERSAL=1 "$ROOT/scripts/bundle.sh" "$ROOT/build" >/dev/null
rm -f "$ROOT/build/Crawler.zip"
ditto -c -k --keepParent "$ROOT/build/Crawler.app" "$ROOT/build/Crawler.zip"
lipo -archs "$ROOT/build/Crawler.app/Contents/MacOS/crawlerd"
echo "$ROOT/build/Crawler.zip"

if [ "${1:-}" = "--publish" ]; then
  gh release create "v$VERSION" "$ROOT/build/Crawler.zip" --title "crawler $VERSION" \
    --notes "Install: \`curl -fsSL https://raw.githubusercontent.com/pidoshva/crawler/main/install.sh | bash\`"
fi
