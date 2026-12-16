# Procedural winter-night pixel backdrop generator (no third-party assets).
# Output: 738x415 RGB pixel-style backdrop for the 360p pixel camera.
import math
import random
from PIL import Image, ImageDraw, ImageFilter

W, H = 738, 415
S = 2
W2, H2 = W * S, H * S
rnd = random.Random(20261216)

# ---- sky gradient ----
sky_stops = [
    (0.00, (4, 10, 24)),
    (0.14, (8, 18, 40)),
    (0.30, (16, 34, 68)),
    (0.44, (38, 66, 110)),
    (0.54, (96, 132, 184)),
    (0.58, (148, 178, 220)),
    (1.00, (148, 178, 220)),
]


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def sky_color(fy):
    for i in range(len(sky_stops) - 1):
        p0, c0 = sky_stops[i]
        p1, c1 = sky_stops[i + 1]
        if p0 <= fy <= p1:
            return lerp(c0, c1, (fy - p0) / max(1e-6, p1 - p0))
    return sky_stops[-1][1]


base = Image.new("RGB", (W2, H2), (0, 0, 0))
px = base.load()
for y in range(H2):
    c = sky_color(y / H2)
    for x in range(W2):
        px[x, y] = c

draw = ImageDraw.Draw(base, "RGBA")

# ---- stars ----
for _ in range(230):
    x = rnd.randrange(0, W2)
    y = rnd.randrange(0, int(H2 * 0.42))
    b = rnd.random()
    a = int(70 + 170 * b)
    r = 1 if b < 0.75 else 2
    col = (210, 228, 255, a)
    draw.ellipse((x - r, y - r, x + r, y + r), fill=col)
    if b > 0.93:
        draw.line((x - 4, y, x + 4, y), fill=(220, 236, 255, 110), width=1)
        draw.line((x, y - 4, x, y + 4), fill=(220, 236, 255, 110), width=1)

# ---- clouds: crisp layered vector-like puffs ----
def cloud_cluster(cx, cy, scale, color, shadow=None, rim=None):
    parts = [
        (-52, 4, 26, 10), (-30, -3, 24, 13), (-6, -7, 23, 14), (20, -3, 22, 12),
        (42, 4, 22, 9), (-12, 6, 36, 10), (18, 7, 30, 9),
    ]
    if shadow:
        for dx, dy, rx, ry in parts:
            x, y = cx + dx * scale, cy + (dy + 4) * scale
            draw.ellipse(((x - rx * scale) * S, (y - ry * scale) * S,
                          (x + rx * scale) * S, (y + ry * scale) * S), fill=shadow)
    for dx, dy, rx, ry in parts:
        x, y = cx + dx * scale, cy + dy * scale
        draw.ellipse(((x - rx * scale) * S, (y - ry * scale) * S,
                      (x + rx * scale) * S, (y + ry * scale) * S), fill=color)
    if rim:
        for dx, dy, rx, ry in parts[:4]:
            x, y = cx + dx * scale, cy + (dy - 3) * scale
            draw.ellipse(((x - rx * 0.55 * scale) * S, (y - ry * 0.45 * scale) * S,
                          (x + rx * 0.55 * scale) * S, (y + ry * 0.45 * scale) * S), fill=rim)


for cx, cy, sc in [(105, 58, 1.05), (330, 32, 0.85), (470, 66, 1.0), (640, 142, 1.15)]:
    cloud_cluster(cx, cy, sc, (16, 33, 64, 255), shadow=(10, 22, 46, 255))
for cx, cy, sc in [(215, 92, 0.95), (375, 108, 1.05), (555, 54, 0.85), (690, 84, 0.8)]:
    cloud_cluster(cx, cy, sc, (24, 46, 84, 235), shadow=(15, 31, 60, 220), rim=(35, 62, 106, 220))

# ---- moon with glow and snow patches ----
mx, my, mr = 590 * S, 78 * S, 45 * S
for gr, ga in [(105, 18), (84, 26), (68, 36), (54, 48)]:
    draw.ellipse((mx - gr * S, my - gr * S, mx + gr * S, my + gr * S), fill=(86, 118, 168, ga))
draw.ellipse((mx - mr, my - mr, mx + mr, my + mr), fill=(196, 214, 238, 255))
draw.ellipse((mx - mr + 5 * S, my - mr + 2 * S, mx + mr - 5 * S, my + mr - 2 * S), fill=(228, 238, 251, 255))
# snow/ice patches inside moon (clipped by ellipse via mask)
moon_mask = Image.new("L", (W2, H2), 0)
ImageDraw.Draw(moon_mask).ellipse((mx - mr, my - mr, mx + mr, my + mr), fill=255)
patches = Image.new("RGBA", (W2, H2), (0, 0, 0, 0))
pd = ImageDraw.Draw(patches)
pd.ellipse((mx - 32 * S, my - 30 * S, mx + 12 * S, my - 12 * S), fill=(178, 199, 229, 255))
pd.ellipse((mx - 8 * S, my - 26 * S, mx + 34 * S, my - 4 * S), fill=(206, 222, 243, 255))
pd.ellipse((mx - 30 * S, my + 6 * S, mx + 4 * S, my + 26 * S), fill=(178, 199, 229, 255))
pd.ellipse((mx + 8 * S, my + 12 * S, mx + 34 * S, my + 30 * S), fill=(198, 215, 239, 255))
base.paste(patches, (0, 0), Image.composite(patches.split()[3], Image.new("L", (W2, H2), 0), moon_mask))
draw = ImageDraw.Draw(base, "RGBA")

# ---- mountain layers: jagged peaks with attached snow caps ----
def make_ridge(seed, count, x_margin, peak_lo, peak_hi, valley_lo, valley_hi):
    r = random.Random(seed)
    pts = [(0, r.uniform(valley_lo, valley_hi))]
    span = (W - 2 * x_margin) / count
    for i in range(count):
        px_ = x_margin + span * (i + 0.5) + r.uniform(-span * 0.18, span * 0.18)
        py_ = r.uniform(peak_lo, peak_hi)
        vx_ = x_margin + span * (i + 1) + r.uniform(-span * 0.12, span * 0.12)
        vy_ = r.uniform(valley_lo, valley_hi)
        pts.append((px_, py_))
        pts.append((vx_, vy_))
    pts.append((W, r.uniform(valley_lo, valley_hi)))
    # dedupe / keep x monotonic
    clean = []
    for p in pts:
        if not clean or p[0] > clean[-1][0] + 6:
            clean.append(p)
        elif p[1] < clean[-1][1]:
            clean[-1] = p
    return clean


def fill_ridge(pts, bottom_y, fill):
    poly = [(x * S, y * S) for x, y in pts]
    poly += [(W2, bottom_y * S), (0, bottom_y * S)]
    draw.polygon(poly, fill=fill)


def draw_caps(pts, cap_fill, depth=0.46):
    # each peak gets a snow cap made from the peak and points partway down its slopes
    for i in range(1, len(pts) - 1):
        x0, y0 = pts[i]
        xl, yl = pts[i - 1]
        xr, yr = pts[i + 1]
        if y0 < yl and y0 < yr:
            lx = x0 + (xl - x0) * depth
            ly = y0 + (yl - y0) * depth
            rx = x0 + (xr - x0) * depth
            ry = y0 + (yr - y0) * depth
            mx = x0 + (xl + xr - 2 * x0) * depth * 0.35
            my = y0 + max(4.0, (ly + ry) * 0.5 - y0)
            draw.polygon([(x0 * S, y0 * S), (rx * S, ry * S), (mx * S, my * S), (lx * S, ly * S)],
                         fill=cap_fill)


far_pts = make_ridge(11, 10, 4, 148, 182, 190, 203)
fill_ridge(far_pts, 250, (74, 104, 152, 255))
draw_caps(far_pts, (112, 142, 190, 255), 0.42)

mid_pts = make_ridge(23, 9, 30, 176, 205, 207, 219)
fill_ridge(mid_pts, 255, (126, 156, 201, 255))
draw_caps(mid_pts, (182, 205, 236, 255), 0.44)

near_pts = make_ridge(37, 8, 52, 198, 218, 220, 228)
fill_ridge(near_pts, 260, (176, 200, 233, 255))
draw_caps(near_pts, (222, 234, 250, 255), 0.40)

# ---- snow field ----
snow_top = 230
snow_stops = [
    (0.00, (176, 201, 235)),
    (0.10, (164, 191, 229)),
    (0.35, (150, 178, 220)),
    (0.65, (132, 161, 208)),
    (0.88, (116, 146, 197)),
    (1.00, (104, 134, 185)),
]


def snow_color(t):
    for i in range(len(snow_stops) - 1):
        p0, c0 = snow_stops[i]
        p1, c1 = snow_stops[i + 1]
        if p0 <= t <= p1:
            return lerp(c0, c1, (t - p0) / max(1e-6, p1 - p0))
    return snow_stops[-1][1]


for y in range(snow_top, H):
    t = (y - snow_top) / max(1, (H - snow_top))
    c = snow_color(t)
    # gentle horizontal banding to suggest snow drifts
    band = 4 if (y // 9) % 2 == 0 else 0
    c = (min(255, c[0] + band), min(255, c[1] + band), min(255, c[2] + band))
    draw.rectangle((0, y * S, W2, (y + 1) * S), fill=c + (255,))

# soft mist line at horizon
draw.rectangle((0, 226 * S, W2, 234 * S), fill=(198, 216, 240, 160))

# foreground darker drifts near bottom edge
for cx, cy, rx, ry, col in [
    (80, 408, 150, 26, (96, 124, 176)),
    (320, 416, 170, 18, (102, 130, 180)),
    (560, 412, 190, 24, (98, 126, 178)),
    (700, 420, 120, 18, (92, 120, 172)),
]:
    draw.ellipse(((cx - rx) * S, (cy - ry) * S, (cx + rx) * S, (cy + ry) * S), fill=col + (255,))

# thin white snow edge along horizon
for i in range(0, W, 3):
    cap = 1 + int(1.5 + 1.5 * math.sin(i * 0.11))
    draw.rectangle((i * S, (snow_top - cap) * S, (i + 3) * S, snow_top * S), fill=(232, 241, 252, 255))

# ---- downsample + quantize to pixel bands ----
small = base.resize((W, H), Image.LANCZOS)
small = small.quantize(colors=48, method=Image.MEDIANCUT, dither=Image.NONE).convert("RGB")
small.save("assets/image/game/BackdropWinter.png", optimize=True)
small.resize((W * 2, H * 2), Image.NEAREST).save(".tmp/backdrop_proc_preview.png")
print("generated", small.size)
