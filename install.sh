#!/usr/bin/env bash
# crawler installer
#
#   ./install.sh              build from this checkout and install
#   ./install.sh --yes        don't ask questions (autostart stays off)
#   ./install.sh --no-start   install without launching
#
#   curl -fsSL https://raw.githubusercontent.com/pidoshva/crawler/main/install.sh | bash
#
# Installs Crawler.app to ~/Applications and links the `crawler` CLI into ~/.local/bin.
set -uo pipefail

REPO_URL="${CRAWLER_REPO:-https://github.com/pidoshva/crawler.git}"
APP_DIR="$HOME/Applications"
BIN_DIR="$HOME/.local/bin"
ASSUME_YES=0
START=1
for a in "$@"; do
  case "$a" in
    --yes|-y) ASSUME_YES=1 ;;
    --no-start) START=0 ;;
  esac
done

export LC_ALL="${LC_ALL:-en_US.UTF-8}"

# ── style ───────────────────────────────────────────────────────────────────
E=$'\033'
rgb() { printf '%s[38;2;%s;%s;%sm' "$E" "$1" "$2" "$3"; }
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then FANCY=1; else FANCY=0; fi
if [ "$FANCY" = 1 ]; then
  O=$(rgb 232 112 58); G=$(rgb 92 230 92); P=$(rgb 155 48 255); M=$(rgb 140 255 200)
  GR=$(rgb 110 110 120); D=$(rgb 58 58 66); T=$(rgb 216 216 222); RD=$(rgb 255 90 90)
  R="$E[0m"; B="$E[1m"
  TAG="$E[48;2;92;230;92m$E[38;2;155;48;255m$B"
else
  O=; G=; P=; M=; GR=; D=; T=; RD=; R=; B=; TAG=
fi

logo() {
  # Seven letters, each three columns wide, shaded orange → violet.
  local cols=("232 112 58" "219 99 92" "206 86 126" "194 74 160" "181 61 194" "168 54 228" "155 48 255")
  local l1=("┏━╸" "┏━┓" "┏━┓" "╻ ╻" "╻  " "┏━╸" "┏━┓")
  local l2=("┃  " "┣┳┛" "┣━┫" "┃╻┃" "┃  " "┣╸ " "┣┳┛")
  local l3=("┗━╸" "╹┗╸" "╹ ╹" "┗┻┛" "┗━╸" "┗━╸" "╹┗╸")
  local i line
  for line in l1 l2 l3; do
    printf '  '
    for i in 0 1 2 3 4 5 6; do
      eval "local piece=\"\${$line[$i]}\""
      [ "$FANCY" = 1 ] && rgb ${cols[$i]}
      printf '%s' "$piece"
    done
    printf '%s\n' "$R"
  done
}

# ── source ──────────────────────────────────────────────────────────────────
RELEASE_URL="${CRAWLER_RELEASE:-https://github.com/pidoshva/crawler/releases/latest/download/Crawler.zip}"
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
MODE=source
if [ -n "$SELF_DIR" ] && [ -f "$SELF_DIR/Package.swift" ]; then
  ROOT="$SELF_DIR"                      # running from a checkout: build it
elif [ "${CRAWLER_FROM_SOURCE:-0}" != 1 ] && curl -fsIL "$RELEASE_URL" >/dev/null 2>&1; then
  ROOT="$(mktemp -d)"                   # one-liner: grab the prebuilt app
  MODE=prebuilt
else
  ROOT="$(mktemp -d)/crawler"           # no release yet: clone and build
  NEED_CLONE=1
fi
APP_SRC="$ROOT/build/Crawler.app"
LOG="$(mktemp -t crawler-install.XXXXXX)"

# ── steps ───────────────────────────────────────────────────────────────────
LABELS=()
CMDS=()
step() { LABELS+=("$1"); CMDS+=("$2"); }

if [ "$MODE" = prebuilt ]; then
  step "downloading Crawler.app" "download_app"
else
  [ "${NEED_CLONE:-0}" = 1 ] && step "fetching source" "git clone --depth 1 '$REPO_URL' '$ROOT'"
  step "checking toolchain" "check_toolchain"
  step "compiling (release)" "swift build -c release --package-path '$ROOT'"
  step "assembling Crawler.app" "'$ROOT/scripts/bundle.sh' '$ROOT/build'"
fi
step "installing" "install_files"
[ "$START" = 1 ] && step "waking it up" "wake"

check_toolchain() {
  [ "$(uname -s)" = Darwin ] || { echo "crawler is macOS only"; return 1; }
  local major; major="$(sw_vers -productVersion | cut -d. -f1)"
  [ "$major" -ge 14 ] || { echo "needs macOS 14 or newer (found $(sw_vers -productVersion))"; return 1; }
  command -v swift >/dev/null || { echo "Swift not found. Install the Command Line Tools: xcode-select --install"; return 1; }
  swift --version
}

download_app() {
  [ "$(uname -s)" = Darwin ] || { echo "crawler is macOS only"; return 1; }
  mkdir -p "$ROOT/build"
  curl -fL --progress-bar "$RELEASE_URL" -o "$ROOT/Crawler.zip"
  ditto -x -k "$ROOT/Crawler.zip" "$ROOT/build"
  [ -d "$APP_SRC" ] || { echo "download did not contain Crawler.app"; return 1; }
}

install_files() {
  mkdir -p "$APP_DIR" "$BIN_DIR"
  if [ -n "$(cat "$HOME/.config/crawler/crawlerd.pid" 2>/dev/null)" ]; then
    kill "$(cat "$HOME/.config/crawler/crawlerd.pid")" 2>/dev/null || true
    sleep 0.4
  fi
  rm -rf "$APP_DIR/Crawler.app"
  cp -R "$APP_SRC" "$APP_DIR/Crawler.app"
  ln -sf "$APP_DIR/Crawler.app/Contents/MacOS/crawler" "$BIN_DIR/crawler"
  "$BIN_DIR/crawler" version
}

wake() { "$BIN_DIR/crawler" start; }

# ── animation ───────────────────────────────────────────────────────────────
COLS=$(tput cols 2>/dev/null || echo 80)
W=$(( COLS - 10 )); [ $W -gt 62 ] && W=62; [ $W -lt 30 ] && W=30
N=${#LABELS[@]}
STATUS=()      # pending | run | ok | fail
TIMES=()
for ((i = 0; i < N; i++)); do STATUS+=("pending"); TIMES+=(""); done
PROG=0         # 0..1000
FRAME=0
SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
BLOCK=$(( N + 4 ))
DRAWN=0

track() {
  local pos=$(( PROG * (W - 8) / 1000 )) i s=""
  for ((i = 0; i < pos; i++)); do
    if (( (i + FRAME) % 11 == 0 )); then s+="${G}╌"; else s+="${GR}─"; fi
  done
  if (( (FRAME / 2) % 2 == 0 )); then s+="${O}╱╲${P}(${M}●${P})${O}╱╲"; else s+="${O}╲╱${P}(${M}●${P})${O}╲╱"; fi
  for ((i = pos + 7; i < W; i++)); do s+="${D}·"; done
  printf '  %s%s' "$s" "$R"
}

activity() {
  # The last real thing the build touched, shown as a highlight tag.
  local line
  line="$(grep -Eo '(Compiling|Linking|Write|Emitting|Planning|Building)[^[]*' "$LOG" 2>/dev/null | tail -1 | cut -c1-38)"
  [ -n "$line" ] && printf '%s' "${O}▕${G}${line}${O}▏${R}"
}

draw() {
  [ "$FANCY" = 1 ] || return 0
  [ $DRAWN = 1 ] && printf '%s[%dA' "$E" "$BLOCK"
  DRAWN=1
  printf '%s[K\n' "$E"
  track; printf '%s[K\n' "$E"
  printf '%s[K\n' "$E"
  local i
  for ((i = 0; i < N; i++)); do
    printf '%s[K' "$E"
    case "${STATUS[$i]}" in
      ok)   printf '   %s✓%s %s%-24s%s %s%s%s' "$G$B" "$R" "$T" "${LABELS[$i]}" "$R" "$D" "${TIMES[$i]}" "$R" ;;
      run)  printf '   %s%s%s %s%-24s%s %s' "$O" "${SPIN[$((FRAME % 10))]}" "$R" "$B$T" "${LABELS[$i]}" "$R" "$(activity)" ;;
      fail) printf '   %s✗%s %s%-24s%s' "$RD$B" "$R" "$RD" "${LABELS[$i]}" "$R" ;;
      *)    printf '   %s·%s %s%s%s' "$D" "$R" "$D" "${LABELS[$i]}" "$R" ;;
    esac
    printf '\n'
  done
  printf '%s[K\n' "$E"
}

cleanup() { [ "$FANCY" = 1 ] && printf '%s[?25h%s' "$E" "$R"; }
trap cleanup EXIT
trap 'cleanup; exit 130' INT

# ── run ─────────────────────────────────────────────────────────────────────
echo
logo
printf '  %sa procedural spider for your desktop%s\n' "$GR" "$R"
[ "$FANCY" = 1 ] && printf '%s[?25l' "$E"

export -f check_toolchain download_app install_files wake 2>/dev/null || true
export ROOT APP_DIR BIN_DIR APP_SRC RELEASE_URL

for ((i = 0; i < N; i++)); do
  STATUS[$i]=run
  start=$(date +%s)
  target=$(( (i + 1) * 1000 / N ))
  ( eval "${CMDS[$i]}" ) >>"$LOG" 2>&1 &
  pid=$!
  if [ "$FANCY" = 0 ]; then printf '  • %s…\n' "${LABELS[$i]}"; fi
  while kill -0 "$pid" 2>/dev/null; do
    PROG=$(( PROG + (target * 92 / 100 - PROG) / 14 ))
    FRAME=$(( FRAME + 1 ))
    draw
    sleep 0.08
  done
  wait "$pid"; rc=$?
  TIMES[$i]="$(( $(date +%s) - start ))s"
  if [ $rc -ne 0 ]; then
    STATUS[$i]=fail; draw
    printf '\n  %s%s failed.%s last lines of %s:\n\n' "$RD$B" "${LABELS[$i]}" "$R" "$LOG"
    tail -15 "$LOG" | sed 's/^/    /'
    echo
    exit 1
  fi
  STATUS[$i]=ok
  while [ $PROG -lt $target ]; do PROG=$(( PROG + 40 )); [ $PROG -gt $target ] && PROG=$target; FRAME=$((FRAME + 1)); draw; sleep 0.02; done
done
FRAME=$((FRAME + 1)); draw

# ── finale ──────────────────────────────────────────────────────────────────
CLI="$BIN_DIR/crawler"
echo
ART=()
while IFS= read -r l; do ART+=("$l"); done < <("$CLI" art 2>/dev/null)
INFO=(
  "${TAG} installed ${R}"
  ""
  "${GR}app  ${T}~/Applications/Crawler.app${R}"
  "${GR}cli  ${T}~/.local/bin/crawler${R}"
  ""
  "${O}crawler${R}              ${GR}control panel${R}"
  "${O}crawler designs${R}      ${GR}see all five looks${R}"
  "${O}crawler permissions${R}  ${GR}let it read words on screen${R}"
  "${O}crawler help${R}         ${GR}everything else${R}"
)
rows=${#ART[@]}; [ ${#INFO[@]} -gt $rows ] && rows=${#INFO[@]}
for ((i = 0; i < rows; i++)); do
  printf '%s   %s\n' "${ART[$i]:-}" "${INFO[$i]:-}"
done
echo

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) printf '  %s!%s add %s~/.local/bin%s to your PATH:  %secho '"'"'export PATH="$HOME/.local/bin:$PATH"'"'"' >> ~/.zshrc%s\n\n' "$O$B" "$R" "$T" "$R" "$G" "$R" ;;
esac

if [ "$ASSUME_YES" = 0 ] && [ -t 0 ]; then
  printf '  %sStart crawler at login?%s %s[y/N]%s ' "$T" "$R" "$D" "$R"
  read -r ans
  case "$ans" in y|Y|yes) "$CLI" autostart on ;; esac
fi
printf '  %sIt highlights real words it walks over. That needs Screen Recording:%s %scrawler permissions%s\n\n' "$GR" "$R" "$G" "$R"
rm -f "$LOG"
