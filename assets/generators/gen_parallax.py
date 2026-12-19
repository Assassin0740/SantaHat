#!/usr/bin/env python3
"""gen_parallax.py — 多层视差背景程序化像素画（输出 assets/image/bg/）。

产出 5 张分层贴图（与现有 BackdropPixel.png / GroundPixel.png 同调色板、同硬边像素规范）：
  sky_moon.png      480x270  最远层：夜空 + 星星 + 像素月亮（cover 整幅，不横向平铺）
  far_mountains.png 480x120  远山剪影（透明底，横向无缝平铺）
  mid_trees.png     480x100  中景雪松林 + 雪屋（透明底，横向无缝平铺）
  near_snow.png     480x70   近景雪堆 + 围栏（透明底，横向无缝平铺）
  under_ground.png  480x80   地面以下「底下地图」：冰层 / 雪下暗面 / 冰面反光（透明底，横向无缝平铺）

规范：
  - 纯程序化生成，不依赖外部素材；随机种子固定，幂等（重跑结果逐像素一致）。
  - 最近邻硬边、无抗锯齿；透明底层 alpha 仅 0 / 255；1px 深色描边。
  - 横向可无缝平铺：轮廓全部用周期正弦曲线，树木/雪屋/围栏按周期布置并环绕取模。
  - 新图自动写同名 .png.meta（22 位 urlsafe base64 UUID）。

用法（工程根目录）：py -3 assets/generators/gen_parallax.py
"""
import base64
import math
import os
import random

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'bg')

# ----------------------------------------------------------------------------
# 调色板（取自现有 BackdropPixel.png / GroundPixel.png，避免撞色）
# ----------------------------------------------------------------------------
SKY_BANDS = [
    (18, 28, 62), (24, 40, 84), (32, 54, 106), (44, 72, 130),
    (60, 96, 154), (86, 126, 180),
]
SKY_STOPS = [0.0, 0.22, 0.40, 0.55, 0.68, 0.78]

FAR_A = [(36, 54, 104), (54, 78, 136), (30, 46, 92)]
FAR_B = [(48, 72, 126), (84, 114, 176), (40, 62, 114)]
FAR_C = [(72, 98, 158), (108, 140, 194), (60, 86, 142)]   # 最远一层：更淡更冷，拉开空气透视
SNOW_RIDGE = (176, 204, 240)
SNOW_RIDGE_FAR = (208, 228, 250)

PINE_DARK = (22, 46, 66)
PINE_MID = (34, 70, 92)
PINE_SNOW = (216, 236, 252)
TRUNK = (30, 38, 62)
CABIN_WALL = (104, 84, 84)
CABIN_WALL_LO = (88, 70, 76)
CABIN_ROOF = (96, 54, 66)
CABIN_SNOW = (226, 238, 252)
CABIN_WIN = (255, 214, 120)
CABIN_WIN_LO = (255, 186, 78)

SNOW_WHITE = (255, 255, 255)
SNOW_HI = (240, 249, 255)
SNOW_MID = (214, 234, 255)
SNOW_SHADE = (176, 204, 242)
FENCE_DARK = (30, 38, 62)

UNDER_DEEP = (20, 38, 80)
UNDER_MID = (40, 70, 128)
UNDER_ICE = (84, 126, 190)
UNDER_SEAM = (64, 100, 162)
UNDER_GLINT = (166, 204, 246)


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def save(img, name):
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, name)
    img.save(path)
    ensure_meta(path)
    print('saved %s %dx%d' % (path, img.size[0], img.size[1]))


def lock_edge(img):
    """左右边缘连续：把第 0 列逐像素复制到末列（周期布局下保证无缝）。"""
    W, H = img.size
    px = img.load()
    for y in range(H):
        px[W - 1, y] = px[0, y]


# ----------------------------------------------------------------------------
# 最远层：夜空 + 月亮 + 星星（480x270，不透明，cover 整幅）
# ----------------------------------------------------------------------------
def _aurora(px, W, H):
    """极光：三条流动光带，与底图 45% 混合保持硬边像素感。"""
    bands = [
        (46, 150, (64, 206, 164), (42, 152, 196)),
        (78, 176, (96, 184, 226), (128, 124, 226)),
        (28, 118, (150, 226, 186), (64, 172, 204)),
    ]
    for y0, y1, c0, c1 in bands:
        span = float(y1 - y0)
        for x in range(W):
            wave = math.sin(2 * math.pi * 2 * x / W + y0 * 0.05) * 18 \
                + math.sin(2 * math.pi * 5 * x / W + y0 * 0.11) * 7
            top = y0 + wave
            for y in range(int(top), int(top + span)):
                if y < 0 or y >= H:
                    continue
                t = (y - top) / span
                if t < 0.16 and (x + y) % 2:
                    continue
                if t > 0.72 and (x + y) % 3:
                    continue
                c = c0 if t < 0.5 else c1
                r, g, b = px[x, y]
                px[x, y] = (int(r * 0.55 + c[0] * 0.45),
                            int(g * 0.55 + c[1] * 0.45),
                            int(b * 0.55 + c[2] * 0.45))


def _horizon_glow(px, W, H):
    """地平线辉光：底部 110 行向冷白提亮，给远山留出层次。"""
    for y in range(H - 110, H):
        if y < 0:
            continue
        t = (y - (H - 110)) / 110.0
        for x in range(W):
            if t < 0.5 and (x + y) % 2:
                continue
            r, g, b = px[x, y]
            px[x, y] = (int(r * (1 - 0.30 * t) + 150 * 0.30 * t),
                        int(g * (1 - 0.30 * t) + 186 * 0.30 * t),
                        int(b * (1 - 0.30 * t) + 236 * 0.30 * t))


def build_sky():
    W, H = 864, 360
    rnd = random.Random(20261218)
    img = Image.new('RGB', (W, H), SKY_BANDS[0])
    px = img.load()

    for y in range(H):
        fy = y / float(H)
        idx = 0
        for i, st in enumerate(SKY_STOPS):
            if fy >= st:
                idx = i
        depth = (fy - SKY_STOPS[idx]) / 0.14
        for x in range(W):
            c = SKY_BANDS[idx]
            if idx + 1 < len(SKY_BANDS) and depth > 0.68 and (x + y) % 2 == 0:
                c = SKY_BANDS[idx + 1]
            px[x, y] = c

    _horizon_glow(px, W, H)
    _aurora(px, W, H)

    for _ in range(560):
        x = rnd.randrange(2, W - 2)
        y = rnd.randrange(2, 200)
        b = rnd.random()
        if b < 0.7:
            c = (180, 204, 244)
        elif b < 0.92:
            c = (226, 238, 255)
        else:
            c = (255, 255, 255)
            px[x - 1, y] = (140, 168, 220)
            px[x + 1, y] = (140, 168, 220)
            px[x, y - 1] = (140, 168, 220)
            px[x, y + 1] = (140, 168, 220)
        px[x, y] = c

    mx, my, mr = 670, 88, 38
    for y in range(my - 56, my + 56):
        for x in range(mx - 56, mx + 56):
            if x < 0 or y < 0 or x >= W or y >= H:
                continue
            d = math.hypot(x - mx, y - my)
            if d <= mr:
                lit = (x - mx) * 0.6 + (y - my) * 0.8
                if lit < -12:
                    c = (255, 248, 214)
                elif lit > 18:
                    c = (224, 214, 168)
                else:
                    c = (244, 236, 196)
                px[x, y] = c
            elif d <= mr + 4:
                if (x + y) % 2 == 0:
                    px[x, y] = (64, 82, 132)
            elif d <= mr + 10:
                if (x * 3 + y) % 4 == 0:
                    px[x, y] = (42, 62, 112)
    craters = [
        (mx - 12, my - 10, 7), (mx + 10, my - 4, 5), (mx - 2, my + 12, 6),
        (mx + 14, my + 14, 4), (mx - 16, my + 8, 3),
    ]
    for cx, cy, cr in craters:
        for y in range(cy - cr, cy + cr + 1):
            for x in range(cx - cr, cx + cr + 1):
                d = math.hypot(x - cx, y - cy)
                if d <= cr:
                    if (x - cx) + (y - cy) < -1:
                        px[x, y] = (208, 198, 152)
                    elif d > cr - 1.2:
                        px[x, y] = (232, 222, 176)
                    else:
                        px[x, y] = (218, 208, 164)

    save(img, 'sky_moon.png')


# ----------------------------------------------------------------------------
# 远山剪影（480x120，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def _ridge(px, W, H, base_y, amp, k, phase, colors, snow_cap):
    for x in range(W):
        y = base_y - int(round(amp * math.sin(2 * math.pi * k * x / W + phase)))
        for yy in range(y, H):
            if yy < y + 3:
                c = snow_cap
            elif yy < y + 12:
                c = colors[1]
            else:
                c = colors[0]
            px[x, yy] = (c[0], c[1], c[2], 255)


def build_far_mountains():
    W, H = 480, 120
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    _ridge(px, W, H, base_y=66, amp=24, k=1, phase=2.4, colors=FAR_C, snow_cap=SNOW_RIDGE_FAR)
    _ridge(px, W, H, base_y=88, amp=30, k=2, phase=0.4, colors=FAR_A, snow_cap=SNOW_RIDGE)
    _ridge(px, W, H, base_y=112, amp=18, k=3, phase=1.8, colors=FAR_B, snow_cap=SNOW_RIDGE)
    lock_edge(img)
    save(img, 'far_mountains.png')


# ----------------------------------------------------------------------------
# 中景雪松林 + 雪屋（480x100，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def _pine(px, W, H, cx, base_y, h):
    dark, mid, snow = PINE_DARK, PINE_MID, PINE_SNOW
    for row in range(h):
        yy = base_y - h + row
        half = int((row / float(h)) * (h * 0.32)) + 1
        for dx in range(-half, half + 1):
            xx = (cx + dx) % W
            if 0 <= yy < H:
                if (dx + row) % 3 == 0 and row < h * 0.7:
                    px[xx, yy] = (*mid, 255)
                else:
                    px[xx, yy] = (*dark, 255)
                if row in (1, 5, 9, 13) and abs(dx) <= max(0, half - 1) and (row // 4) % 2 == 0:
                    px[xx, yy] = (*snow, 255)
    for yy in range(base_y - 3, base_y + 2):
        if 0 <= yy < H:
            px[cx % W, yy] = (*TRUNK, 255)
            px[(cx + 1) % W, yy] = (*TRUNK, 255)


def _cabin(px, W, H, x, y, w, h):
    for yy in range(y - h, y):
        for xx in range(x, x + w):
            wx = xx % W
            if 0 <= yy < H:
                if (yy - (y - h)) % 4 == 3:
                    px[wx, yy] = (*CABIN_WALL_LO, 255)
                else:
                    px[wx, yy] = (*(CABIN_WALL if yy < y - h * 0.5 else CABIN_WALL_LO), 255)
    rh = max(8, w // 3)
    for row in range(rh):
        yy = y - h - row
        half = int((w * 0.62) * (row / float(rh))) + 2
        cx = x + w // 2
        for xx in range(cx - half, cx + half + 1):
            wx = xx % W
            if 0 <= yy < H:
                if row >= rh - 4:
                    px[wx, yy] = (*CABIN_SNOW, 255)
                elif row == rh - 1:
                    px[wx, yy] = (54, 42, 62, 255)
                else:
                    px[wx, yy] = (*CABIN_ROOF, 255)
    for i in range(0, w, 9):
        wx = x + 3 + i
        if wx + 3 < x + w:
            for yy in range(y - h + 4, y - h + 8):
                for xx in range(wx, wx + 4):
                    if 0 <= yy < H:
                        px[xx % W, yy] = (*(CABIN_WIN if (xx + yy) % 2 == 0 else CABIN_WIN_LO), 255)


def build_mid_trees():
    W, H = 480, 100
    rnd = random.Random(777)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    pine_xs = [20, 64, 108, 252, 296, 392, 436]
    for cx in pine_xs:
        h = 26 + rnd.randrange(0, 9)
        _pine(px, W, H, cx, base_y=96, h=h)

    _cabin(px, W, H, 156, 96, 34, 22)
    _cabin(px, W, H, 336, 94, 28, 18)

    lock_edge(img)
    save(img, 'mid_trees.png')


# ----------------------------------------------------------------------------
# 近景雪堆 + 围栏（480x70，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def build_near_snow():
    W, H = 480, 70
    rnd = random.Random(4242)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    for x in range(W):
        yy = 62 + int(6 * math.sin(2 * math.pi * 3 * x / W + 0.4)) \
             + int(2 * math.sin(2 * math.pi * 6 * x / W + 1.1))
        for y in range(yy, H):
            dy = y - yy
            if dy < 2:
                c = SNOW_WHITE
            elif dy < 5:
                c = SNOW_HI if (x // 3 + y // 3) % 2 == 0 else SNOW_WHITE
            elif dy < 10:
                c = SNOW_MID if (x // 4 + y) % 2 == 0 else SNOW_SHADE
            else:
                c = SNOW_SHADE if (x + y) % 5 != 0 else SNOW_MID
            px[x, y] = (*c, 255)

    for k in range(6):
        fx = 40 + k * 80
        for yy in range(18, 62):
            for dx in range(0, 4):
                xx = (fx + dx) % W
                if yy == 18:
                    px[xx, yy] = (*SNOW_WHITE, 255)
                else:
                    px[xx, yy] = (*FENCE_DARK, 255)
        for yy in (30, 44):
            for xx in range(fx, fx + 76):
                wx = xx % W
                px[wx, yy] = (*FENCE_DARK, 255)
                px[wx, yy - 1] = (*SNOW_HI, 255)

    for _ in range(60):
        x = rnd.randrange(0, W)
        y = rnd.randrange(60, H)
        px[x, y] = (*(SNOW_WHITE if rnd.random() < 0.6 else SNOW_SHADE), 255)

    lock_edge(img)
    save(img, 'near_snow.png')


# ----------------------------------------------------------------------------
# 底下地图：冰层 / 雪下暗面 / 冰面反光（480x80，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def build_under_ground():
    W, H = 480, 80
    rnd = random.Random(9090)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    top = 14
    for x in range(W):
        for y in range(top, H):
            t = (y - top) / float(H - top)
            if t < 0.35:
                c = UNDER_ICE
            elif t < 0.7:
                c = UNDER_MID
            else:
                c = UNDER_DEEP
            if ((x // 16) % 2 == 0) and (y - top) % 9 == 0:
                c = UNDER_SEAM
            px[x, y] = (*c, 255)

    for _ in range(28):
        x = rnd.randrange(0, W)
        y0 = top + rnd.randrange(0, 20)
        ln = rnd.randrange(6, 18)
        for k in range(ln):
            yy = y0 + k
            if yy < H:
                px[x, yy] = (*UNDER_GLINT, 255)

    for x in range(W):
        px[x, H - 1] = (*UNDER_DEEP, 255)
        px[x, H - 2] = (*UNDER_SEAM, 255)

    lock_edge(img)
    save(img, 'under_ground.png')


def main():
    build_sky()
    build_far_mountains()
    build_mid_trees()
    build_near_snow()
    build_under_ground()


if __name__ == '__main__':
    main()
