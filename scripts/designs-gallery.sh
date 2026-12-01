#!/usr/bin/env bash
# Render docs/designs.png: the five designs side by side. Needs python3 with Pillow.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D="$ROOT/build/Crawler.app/Contents/MacOS/crawlerd"
TMP="$(mktemp -d)"
for d in wire hexapod circuit hud sentinel; do
  "$D" --render "$TMP/$d.png" --seconds 5.5 --width 600 --height 520 --scale 2 --no-text \
    --set:design "$d" --set:threads off --set:ghosts on --set:palette classic
done
python3 - "$TMP" "$ROOT/docs/designs.png" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont
tmp, out = sys.argv[1], sys.argv[2]
names = ['wire', 'hexapod', 'circuit', 'hud', 'sentinel']
blurb = {'wire': 'the reference look', 'hexapod': 'hex plates · pistons', 'circuit': 'PCB chip · traces · vias',
         'hud': 'crosshairs · telemetry', 'sentinel': 'radar sweep · reticle'}
W, H = 560, 560
g = Image.new('RGB', (W * 5, H + 90), (8, 8, 11))
dr = ImageDraw.Draw(g)
f = ImageFont.truetype('/System/Library/Fonts/Menlo.ttc', 30)
f2 = ImageFont.truetype('/System/Library/Fonts/Menlo.ttc', 22)
for i, d in enumerate(names):
    im = Image.open(f'{tmp}/{d}.png').convert('RGB')
    bb = im.convert('L').point(lambda v: 255 if v > 40 else 0).getbbox()
    cx, cy = (bb[0] + bb[2]) // 2, (bb[1] + bb[3]) // 2
    g.paste(im.crop((cx - 280, cy - 260, cx + 280, cy + 300)), (i * W, 0))
    tw = dr.textlength(d, font=f); x = i * W + (W - tw) / 2
    dr.rectangle((x - 10, H + 12, x + tw + 10, H + 52), fill=(92, 230, 92))
    dr.text((x, H + 14), d, font=f, fill=(155, 48, 255))
    bw = dr.textlength(blurb[d], font=f2)
    dr.text((i * W + (W - bw) / 2, H + 58), blurb[d], font=f2, fill=(120, 120, 130))
g.resize((g.width // 2, g.height // 2), Image.LANCZOS).save(out, optimize=True)
PY
rm -rf "$TMP"
echo "$ROOT/docs/designs.png"
