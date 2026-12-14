"""Resonance launcher icon: neon meter bars on near-black (108dp adaptive canvas)."""
import os, sys
from PIL import Image, ImageDraw, ImageFilter

RES = sys.argv[1]
BG = (0x0A, 0x0A, 0x0D)
RED = (0xFF, 0x2A, 0x55)
YEL = (0xE8, 0xFF, 0x00)
CYAN = (0x00, 0xE5, 0xFF)

BAR_W, GAP, X0, BOTTOM = 7.0, 3.0, 30.5, 75.0
SEG, SEG_GAP = 4.5, 1.5
COUNTS = [3, 5, 7, 4, 6]
CAPS = [5, 6, None, 6, 7]

def shapes():
    """(colour, x, y, w, h) rects in dp."""
    out = []
    for i, n in enumerate(COUNTS):
        x = X0 + i * (BAR_W + GAP)
        for s in range(n):
            y = BOTTOM - (s + 1) * (SEG + SEG_GAP) + SEG_GAP
            out.append((YEL if (n == max(COUNTS) and s == n - 1) else RED, x, y, BAR_W, SEG))
        if CAPS[i]:
            y = BOTTOM - CAPS[i] * (SEG + SEG_GAP) + SEG_GAP + SEG - 2
            out.append((CYAN, x, y, BAR_W, 2.0))
    return out

def hexc(c): return '#FF%02X%02X%02X' % c

# Adaptive foreground + monochrome vectors.
def vector(mono):
    paths = []
    for c, x, y, w, h in shapes():
        col = '#FFFFFFFF' if mono else hexc(c)
        paths.append(f'    <path android:fillColor="{col}" android:pathData="M{x:g},{y:g}h{w:g}v{h:g}h{-w:g}z"/>')
    return ('<?xml version="1.0" encoding="utf-8"?>\n'
            '<!-- Resonance launcher icon: neon meter bars. Generated; see README. -->\n'
            '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
            '    android:width="108dp" android:height="108dp"\n'
            '    android:viewportWidth="108" android:viewportHeight="108">\n'
            + '\n'.join(paths) + '\n</vector>\n')

os.makedirs(f'{RES}/drawable', exist_ok=True)
open(f'{RES}/drawable/ic_launcher_foreground.xml', 'w').write(vector(False))
open(f'{RES}/drawable/ic_launcher_monochrome.xml', 'w').write(vector(True))
os.makedirs(f'{RES}/mipmap-anydpi-v26', exist_ok=True)
open(f'{RES}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@drawable/ic_launcher_foreground"/>\n'
    '    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>\n'
    '</adaptive-icon>\n')
open(f'{RES}/values/ic_launcher_background.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    f'    <color name="ic_launcher_background">#{BG[0]:02X}{BG[1]:02X}{BG[2]:02X}</color>\n</resources>\n')

# Legacy PNGs (Android 7 and older): the central 72dp of the canvas, cut corners.
def png(px, path):
    k = 8  # supersample
    S = px * k
    scale = S / 72.0
    off = 18.0
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cut = S * 0.16
    d.polygon([(cut, 0), (S, 0), (S, S - cut), (S - cut, S), (0, S), (0, cut)], fill=BG + (255,))
    glow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for c, x, y, w, h in shapes():
        r = [(x - off) * scale, (y - off) * scale, (x - off + w) * scale, (y - off + h) * scale]
        gd.rectangle(r, fill=c + (110,))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.03))
    mask = img.split()[3]
    img = Image.alpha_composite(img, Image.composite(glow, Image.new('RGBA', (S, S)), mask))
    d = ImageDraw.Draw(img)
    for c, x, y, w, h in shapes():
        d.rectangle([(x - off) * scale, (y - off) * scale, (x - off + w) * scale, (y - off + h) * scale], fill=c + (255,))
    img.resize((px, px), Image.LANCZOS).save(path)

for dens, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    png(px, f'{RES}/mipmap-{dens}/ic_launcher.png')
png(512, sys.argv[2])
