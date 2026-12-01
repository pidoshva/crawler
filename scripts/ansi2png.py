"""Render a captured terminal frame (ANSI truecolor) to a PNG, for the README.
Usage: python3 scripts/ansi2png.py frame.txt out.png [cols rows]"""
import re, sys
from PIL import Image, ImageDraw, ImageFont

src, out = sys.argv[1], sys.argv[2]
cols = int(sys.argv[3]) if len(sys.argv) > 3 else 120
rows = int(sys.argv[4]) if len(sys.argv) > 4 else 34
text = open(src, encoding='utf-8', errors='replace', newline='').read()

CW, CH, SIZE = 17, 34, 28
mono = ImageFont.truetype('/System/Library/Fonts/Menlo.ttc', SIZE)
bold = ImageFont.truetype('/System/Library/Fonts/Menlo.ttc', SIZE, index=1)
BG = (13, 13, 17)
pad = 36
img = Image.new('RGB', (cols * CW + 2 * pad, rows * CH + 2 * pad + 44), BG)
d = ImageDraw.Draw(img)
# window chrome
d.rounded_rectangle((0, 0, img.width - 1, img.height - 1), 22, fill=BG, outline=(45, 45, 55), width=2)
for i, c in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
    d.ellipse((24 + i * 30, 18, 40 + i * 30, 34), fill=c)

fg, bgc, isbold = (216, 216, 222), None, False
x = y = 0
for tok in re.split(r'(\x1b\[[0-9;?]*[A-Za-z])', text):
    if tok.startswith('\x1b['):
        if tok.endswith('m'):
            p = [int(v) for v in tok[2:-1].split(';') if v] or [0]
            i = 0
            while i < len(p):
                if p[i] == 0: fg, bgc, isbold = (216, 216, 222), None, False
                elif p[i] == 1: isbold = True
                elif p[i] == 38 and p[i + 1] == 2: fg = tuple(p[i + 2:i + 5]); i += 4
                elif p[i] == 48 and p[i + 1] == 2: bgc = tuple(p[i + 2:i + 5]); i += 4
                i += 1
        continue
    for ch in tok:
        if ch == '\r': x = 0; continue
        if ch == '\n': y += 1; x = 0; continue
        if y >= rows or x >= cols: x += 1; continue
        px, py = pad + x * CW, pad + 44 + y * CH
        if bgc: d.rectangle((px, py, px + CW, py + CH), fill=bgc)
        if 0x2800 < ord(ch) <= 0x28FF:
            # Draw braille dots ourselves: crisp and the right size.
            bits = ord(ch) - 0x2800
            layout = [(0, 0, 0x01), (0, 1, 0x02), (0, 2, 0x04), (1, 0, 0x08), (1, 1, 0x10), (1, 2, 0x20), (0, 3, 0x40), (1, 3, 0x80)]
            for cx, cy, bit in layout:
                if bits & bit:
                    ox, oy = px + 4 + cx * 8, py + 4 + cy * 8
                    d.ellipse((ox, oy, ox + 5, oy + 5), fill=fg)
        elif ch != ' ':
            d.text((px, py + 2), ch, font=bold if isbold else mono, fill=fg)
        x += 1
img = img.resize((img.width // 2, img.height // 2), Image.LANCZOS)
img.save(out, optimize=True)
