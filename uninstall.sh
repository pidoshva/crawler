#!/usr/bin/env bash
# Remove crawler: the app, the CLI link, the login item and ~/.config/crawler.
set -uo pipefail
if command -v crawler >/dev/null 2>&1; then
  exec crawler uninstall
fi
pid="$(cat "$HOME/.config/crawler/crawlerd.pid" 2>/dev/null)" && kill "$pid" 2>/dev/null
rm -rf "$HOME/Applications/Crawler.app" "$HOME/.local/bin/crawler" "$HOME/.config/crawler" \
       "$HOME/Library/LaunchAgents/dev.crawler.agent.plist"
echo "crawler removed"
