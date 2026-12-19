#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""季伯清道夫图标 —— CI 版，直接生成 Assets.xcassets/AppIcon.appiconset
设计：深海军蓝→青绿渐变圆角底 + 象牙白扫帚 + 金色星芒 + 「季伯」白字
"""
import os, math, random, json
from PIL import Image, ImageDraw, ImageFont, ImageFilter

random.seed(20261219)
S = 2048
ICONSET = "JiboCleaner/Assets.xcassets/AppIcon.appiconset"
os.makedirs(ICONSET, exist_ok=True)

FONT_CANDIDATES = [
    "/System/Library/Fonts/Supplemental/Songti.ttc",
    "/System/Library/Fonts/STHeiti Medium.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/usr/share/fonts/noto/NotoSansCJK-Bold.ttc",
]
FONT = next((c for c in FONT_CANDIDATES if os.path.exists(c)), None)
if FONT is None:
    raise SystemExit("找不到中文字体")

C_TOP, C_MID, C_BOT = (10, 37, 64), (14, 76, 92), (18, 165, 148)
C_BROOM, C_BROOM2 = (255, 244, 227), (226, 205, 178)
C_GOLD, C_BRASS, C_TEXT = (255, 209, 102), (214, 158, 84), (255, 255, 255)

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def make_bg(size):
    small = 128
    img = Image.new("RGB", (small, small))
    px = img.load()
    for y in range(small):
        for x in range(small):
            t = (x / (small - 1) * 0.42 + y / (small - 1) * 0.58)
            c = lerp(C_TOP, C_MID, t / 0.5) if t < 0.5 else lerp(C_MID, C_BOT, (t - 0.5) / 0.5)
            px[x, y] = c
    return img.resize((size, size), Image.BICUBIC)

img = make_bg(S)

glow = Image.new("L", (S, S), 0)
ImageDraw.Draw(glow).ellipse([-S*0.3, -S*0.4, S*0.8, S*0.5], fill=90)
glow = glow.filter(ImageFilter.GaussianBlur(S*0.13))
img = Image.composite(Image.new("RGB", (S, S), (255, 255, 255)), img, glow)
img = img.convert("RGBA")

# ---- 扫帚 ----
X1, Y1 = 1500, 250
X2, Y2 = 1120, 830
HW = 88
DX, DY = X2 - X1, Y2 - Y1
LN = math.hypot(DX, DY)
NX, NY = -DY / LN, DX / LN

HX, HY = 1120, 830
HEAD_TOP_W = 130
p_top_l = (HX - HEAD_TOP_W * 0.42, HY - 26)
p_top_r = (HX + HEAD_TOP_W * 0.58, HY + 22)
p_bot_r = (HX - 88, HY + 330)
p_bot_l = (HX - 330, HY + 250)

sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(sh)
sd.line([(X1 + 20, Y1 + 26), (X2 + 20, Y2 + 26)], fill=(0, 0, 0, 120), width=HW)
sd.polygon([p_top_l, p_top_r, p_bot_r, p_bot_l], fill=(0, 0, 0, 115))
sh = sh.filter(ImageFilter.GaussianBlur(30))
img.alpha_composite(sh)

hd = ImageDraw.Draw(img, "RGBA")
hd.polygon([p_top_l, p_top_r, p_bot_r, p_bot_l], fill=C_BROOM)
N = 11
for i in range(N):
    t = i / (N - 1)
    sx = p_top_l[0] + (p_top_r[0] - p_top_l[0]) * t
    sy = p_top_l[1] + (p_top_r[1] - p_top_l[1]) * t
    ex = p_bot_l[0] + (p_bot_r[0] - p_bot_l[0]) * t + random.uniform(-22, 22)
    ey = p_bot_l[1] + (p_bot_r[1] - p_bot_l[1]) * t + random.uniform(-16, 26)
    hd.line([(sx, sy), (ex, ey)], fill=(0, 0, 0, 34), width=6)

handle = Image.new("RGBA", (S, S), (0, 0, 0, 0))
yd = ImageDraw.Draw(handle)
yd.line([(X1, Y1), (X2, Y2)], fill=C_BROOM, width=HW)
for p in ((X1, Y1), (X2, Y2)):
    r = HW / 2
    yd.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=C_BROOM)
for k, off in enumerate([-HW * 0.28, -HW * 0.06, HW * 0.18]):
    yd.line([(X1 + NX * off, Y1 + NY * off), (X2 + NX * off, Y2 + NY * off)],
            fill=(255, 255, 255, 88 - k * 26), width=9)
yd.line([(X1 + NX * HW * 0.44, Y1 + NY * HW * 0.44),
         (X2 + NX * HW * 0.44, Y2 + NY * HW * 0.44)],
        fill=(0, 0, 0, 30), width=7)
img.alpha_composite(handle)

d = ImageDraw.Draw(img, "RGBA")
d.line([(p_top_l[0] - 8, p_top_l[1] - 10), (p_top_r[0] + 8, p_top_r[1] + 10)],
       fill=C_BRASS, width=44)
d.line([(p_top_l[0] - 2, p_top_l[1] - 18), (p_top_r[0] + 14, p_top_r[1] + 2)],
       fill=(255, 226, 170, 190), width=10)

def sparkle(draw, cx, cy, r, color, alpha=255):
    pts = []
    for i in range(8):
        a = math.pi * 2 * i / 8 - math.pi / 2
        rad = r if i % 2 == 0 else r * 0.26
        pts.append((cx + math.cos(a) * rad, cy + math.sin(a) * rad))
    draw.polygon(pts, fill=color + (alpha,))

for (cx, cy, r, a) in [(1700, 480, 88, 240), (1810, 700, 48, 200), (1760, 900, 30, 150),
                       (430, 430, 62, 190), (300, 640, 34, 140), (520, 760, 20, 110)]:
    sparkle(d, cx, cy, r, C_GOLD, a)
for (cx, cy, r, a) in [(250, 980, 14, 100), (180, 1120, 10, 80), (400, 1160, 8, 70),
                       (1720, 1110, 11, 90), (1610, 1230, 7, 60)]:
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255, a))

def load_font(size):
    for idx in (0, 1, 2, 3, 4, 5):
        try:
            return ImageFont.truetype(FONT, size, index=idx)
        except Exception:
            continue
    return ImageFont.truetype(FONT, size)

f = load_font(470)
TXT, TXT_CY = "季伯", 1640
bbox = ImageDraw.Draw(Image.new("RGB", (10, 10))).textbbox((0, 0), TXT, font=f)
tw = bbox[2] - bbox[0]
tx = (S - tw) / 2 - bbox[0]
ty = TXT_CY - (bbox[3] - bbox[1]) / 2 - bbox[1]

for blur, al in [(34, 165), (12, 130)]:
    tsh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(tsh).text((tx, ty + 22), TXT, font=f, fill=(0, 0, 0, al))
    img.alpha_composite(tsh.filter(ImageFilter.GaussianBlur(blur)))

ImageDraw.Draw(img, "RGBA").text((tx, ty), TXT, font=f, fill=C_TEXT)

def squircle(size, rr=0.2237):
    m = Image.new("L", (size * 2, size * 2), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size * 2 - 1, size * 2 - 1],
                                        radius=int(size * 2 * rr), fill=255)
    return m.resize((size, size), Image.LANCZOS)

img.putalpha(squircle(S))
big = img.resize((1024, 1024), Image.LANCZOS)

NEED = [
    ("iphone", "20x20", "2x", 40), ("iphone", "20x20", "3x", 60),
    ("iphone", "29x29", "2x", 58), ("iphone", "29x29", "3x", 87),
    ("iphone", "40x40", "2x", 80), ("iphone", "40x40", "3x", 120),
    ("iphone", "60x60", "2x", 120), ("iphone", "60x60", "3x", 180),
    ("ipad", "20x20", "1x", 20), ("ipad", "20x20", "2x", 40),
    ("ipad", "29x29", "1x", 29), ("ipad", "29x29", "2x", 58),
    ("ipad", "40x40", "1x", 40), ("ipad", "40x40", "2x", 80),
    ("ipad", "76x76", "1x", 76), ("ipad", "76x76", "2x", 152),
    ("ipad", "83.5x83.5", "2x", 167),
    ("ios-marketing", "1024x1024", "1x", 1024),
]

for fn in os.listdir(ICONSET):
    if fn.endswith(".png"):
        os.remove(os.path.join(ICONSET, fn))

images, made = [], {}
for idiom, size, scale, px in NEED:
    name = "icon-%d.png" % px
    if px not in made:
        im = big.resize((px, px), Image.LANCZOS)
        flat = Image.new("RGB", (px, px), (10, 37, 64))
        flat.paste(im, (0, 0), im)
        flat.save(os.path.join(ICONSET, name), "PNG", optimize=True)
        made[px] = name
    images.append({"idiom": idiom, "size": size, "scale": scale, "filename": made[px]})

with open(os.path.join(ICONSET, "Contents.json"), "w") as fh:
    json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, fh, indent=2)

with open("JiboCleaner/Assets.xcassets/Contents.json", "w") as fh:
    json.dump({"info": {"author": "xcode", "version": 1}}, fh, indent=2)

print("图标生成完成：%d 个尺寸，%d 项映射" % (len(made), len(images)))
for px in sorted(made):
    print("  %-14s %8d B" % (made[px], os.path.getsize(os.path.join(ICONSET, made[px]))))