#!/usr/bin/env python3
"""Generates a realistic-looking demo library (landscape scenes in albums,
plus a few videos) for screenshots and manual testing. Needs Pillow and
ffmpeg. Usage: scripts/make-demo-library.py [OUT_DIR]"""
import math, os, random, subprocess, sys, shutil
from PIL import Image, ImageDraw, ImageFilter

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..', '.fixtures', 'demo')
random.seed(7)
shutil.rmtree(OUT, ignore_errors=True)

PALETTES = [  # sky top, sky bottom, sun, far, mid, near, water
    ((24, 44, 89), (238, 140, 92), (255, 214, 150), (92, 70, 110), (58, 46, 78), (30, 26, 44), (120, 90, 110)),   # dusk
    ((112, 171, 226), (214, 232, 246), (255, 250, 230), (136, 160, 180), (86, 122, 110), (46, 82, 62), (90, 140, 170)),  # day
    ((250, 176, 120), (255, 226, 170), (255, 245, 210), (200, 130, 100), (150, 90, 80), (90, 52, 52), (230, 160, 120)),  # sunrise
    ((14, 22, 46), (52, 72, 120), (230, 236, 250), (40, 56, 90), (26, 38, 64), (14, 20, 36), (44, 60, 100)),           # night
    ((168, 196, 212), (226, 230, 226), (250, 250, 245), (150, 170, 176), (110, 132, 128), (70, 92, 84), (150, 176, 186)),  # fog
    ((60, 120, 190), (160, 210, 230), (255, 255, 240), (170, 190, 150), (120, 150, 90), (80, 110, 60), (60, 140, 170)),   # summer
]

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def ridge(w, base, amp, rough, seed):
    rnd = random.Random(seed)
    pts, phase = [], [rnd.uniform(0, 6.28) for _ in range(4)]
    for x in range(0, w + 8, 8):
        y = base
        for k, f in enumerate([1.3, 2.9, 6.1, 13.0]):
            y -= amp / (k + 1) ** rough * math.sin(x / w * f * 3.1 + phase[k])
        pts.append((x, y))
    return pts

def scene(w, h, seed):
    rnd = random.Random(seed)
    sky_t, sky_b, sun, far, mid, near, water = PALETTES[seed % len(PALETTES)]
    img = Image.new('RGB', (w, h))
    d = ImageDraw.Draw(img)
    horizon = int(h * rnd.uniform(0.5, 0.68))
    for y in range(h):
        d.line([(0, y), (w, y)], fill=lerp(sky_t, sky_b, min(1, y / horizon)))
    # sun / moon with glow
    sx, sy, r = rnd.uniform(0.2, 0.8) * w, horizon * rnd.uniform(0.35, 0.8), min(w, h) * rnd.uniform(0.04, 0.08)
    glow = Image.new('RGB', (w, h), (0, 0, 0))
    ImageDraw.Draw(glow).ellipse([sx - r * 3, sy - r * 3, sx + r * 3, sy + r * 3], fill=lerp(sun, (0, 0, 0), 0.55))
    img = Image.blend(img, Image.composite(img, glow, Image.new('L', (w, h), 0)), 0)
    img.paste(glow.filter(ImageFilter.GaussianBlur(r * 2)), (0, 0), glow.convert('L').filter(ImageFilter.GaussianBlur(r * 2)).point(lambda v: int(v * 0.55)))
    d = ImageDraw.Draw(img)
    d.ellipse([sx - r, sy - r, sx + r, sy + r], fill=sun)
    lake = rnd.random() < 0.45
    for i, (col, base, amp) in enumerate([(far, horizon - h * 0.04, h * 0.16), (mid, horizon + h * 0.02, h * 0.11), (near, horizon + h * 0.09, h * 0.07)]):
        if lake and i == 2:
            break
        pts = ridge(w, base, amp, 1.1 + i * 0.2, seed * 10 + i)
        d.polygon(pts + [(w, h), (0, h)], fill=col)
    if lake:
        top = int(horizon + h * 0.06)
        for y in range(top, h):
            d.line([(0, y), (w, y)], fill=lerp(water, lerp(water, (10, 10, 20), 0.5), (y - top) / (h - top)))
        for _ in range(60):  # light ripples
            y = rnd.uniform(top, h); x = rnd.uniform(0, w); L = rnd.uniform(10, 60)
            d.line([(x, y), (x + L, y)], fill=lerp(water, sun, 0.35), width=2)
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    # film grain
    noise = Image.effect_noise((w, h), 14).convert('RGB')
    return Image.blend(img, noise, 0.05)

ALBUMS = {
    'Camera Roll': 30,
    'Trips/Lisbon 2026': 9,
    'Trips/Dolomites': 8,
    'Trips/Iceland': 6,
    'Family/Weekend at the lake': 7,
    'Screenshots': 0,
}
n = 0
t0 = 1793000000  # Oct 2026
files = []
for album, count in ALBUMS.items():
    path = os.path.join(OUT, album)
    os.makedirs(path, exist_ok=True)
    for i in range(count):
        n += 1
        portrait = n % 4 == 0
        w, h = (900, 1200) if portrait else (1200, 900)
        f = os.path.join(path, f'IMG_{4100 + n}.JPG')
        scene(w, h, n).save(f, quality=86)
        files.append(f)

# A few videos: slow pans over scenes (H.264), and one HEVC.
vids = os.path.join(OUT, 'Camera Roll')
for k, (src, codec) in enumerate([(files[2], 'libx264'), (files[11], 'libx264'), (files[20], 'libx265')]):
    out = os.path.join(vids, f'IMG_{4200 + k}.MOV' if codec == 'libx265' else f'IMG_{4200 + k}.MP4')
    args = ['ffmpeg', '-v', 'error', '-y', '-loop', '1', '-i', src, '-t', str(6 + k * 3),
            '-vf', "scale=1600:-2,crop=1600:900,zoompan=z='min(zoom+0.0008,1.15)':d=1:x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':s=1280x720:fps=30",
            '-pix_fmt', 'yuv420p', '-c:v', codec]
    if codec == 'libx265':
        args += ['-tag:v', 'hvc1', '-x265-params', 'log-level=error']
    args += ['-movflags', '+faststart', out]
    subprocess.run(args, check=True)
    files.append(out)

# Newest first should interleave albums, like a real camera roll.
order = list(range(len(files)))
random.shuffle(order)
for rank, idx in enumerate(order):
    t = t0 + rank * 5400 + random.randint(0, 3000)
    os.utime(files[idx], (t, t))
print(f'{len(files)} files in {OUT}')
