#!/usr/bin/env python3
"""gen_pixel_world.py — 像素风场景素材（背景夜空/月亮/远山/雪屋、像素雪地、像素雪台）。

输出（assets/image/game/）：
  BackdropPixel.png   480x270 像素夜景（月亮 + 星空 + 像素远山 + 雪松/雪屋 + 雪坡）
  GroundPixel.png     96x30 可横向无缝平铺的像素雪地（雪顶 + 冰砖 + 深色底边）
  GroundPixelDrift.png 96x30 雪堆变体（柔和圆鼓雪堆 + 底部一排小冰砖）
  GroundPixelIce.png    96x30 冰砖变体（薄雪帽 + 两排大块冰砖 + 冰裂纹）
  GroundPixelRidge.png 96x30 雪脊变体（棱角压实雪块 + 台阶状雪脊）
  PlatformPixel.png   112x30 像素雪台（雪顶 + 冰砖 + 底部小冰棱）
所有图片硬边像素、无抗锯齿，运行时最近邻过滤放大；新图自动写 .meta。
用法（工程根目录）：python assets/generators/gen_pixel_world.py
"""
import base64
import math
import os
import random

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'game')

# 与 gen_bases.py 同一套明暗（光源左上）：雪脊 + 冰砖 + 深蓝灰暗部。
SNOW = (248, 252, 255)
SNOW_HI = (232, 244, 254)
SNOW_SHADE = (204, 226, 246)
SNOW_DEEP = (160, 196, 230)
SNOW_DARK = (128, 170, 218)
BRICK = (170, 206, 236)
BRICK_LT = (218, 240, 252)
BRICK_DK = (120, 162, 204)
MORTAR = (84, 120, 166)
DEEP = (52, 84, 138)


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


# ----------------------------------------------------------------------------
# 背景夜空 480x270
# ----------------------------------------------------------------------------
def build_backdrop():
    W, H = 480, 270
    rnd = random.Random(20261218)
    img = Image.new('RGB', (W, H), (8, 12, 32))
    px = img.load()

    # 夜空：4 档色带 + 抖动像素过渡（不使用平滑渐变）
    bands = [
        (8, 12, 32), (12, 20, 50), (18, 32, 74), (28, 52, 102),
        (44, 78, 132), (64, 104, 160),
    ]
    stops = [0.0, 0.22, 0.40, 0.55, 0.68, 0.78]
    for y in range(H):
        fy = y / float(H)
        idx = 0
        for i in range(len(stops)):
            if fy >= stops[i]:
                idx = i
        edge = stops[idx]
        depth = (fy - edge) / 0.14
        for x in range(W):
            c = bands[idx]
            if idx + 1 < len(bands) and depth > 0.68:
                # 棋盘抖动过渡到下一档色带（经典像素渐变）
                if (x + y) % 2 == 0:
                    c = bands[idx + 1]
            px[x, y] = c

    # 极光带：青绿像素斜带（自左上向右上飘）
    aurora = [(24, 92, 96), (36, 118, 112), (54, 146, 132)]
    for x in range(W):
        base = 34 + int(10 * math.sin(x * 0.018)) + int(4 * math.sin(x * 0.05 + 1.2))
        for dy in range(10):
            y = base + dy
            if y < 0 or y >= H:
                continue
            if dy < 3 and (x * 7 + dy * 3) % 5 == 0:
                continue
            c = aurora[min(2, dy // 4)]
            r0, g0, b0 = px[x, y]
            # 与夜空混合（像素级混合后量化成 3 档）
            r = (r0 + c[0]) // 2 if dy < 7 else (r0 + c[0] * 2) // 3
            g = (g0 + c[1]) // 2 if dy < 7 else (g0 + c[1] * 2) // 3
            b = (b0 + c[2]) // 2 if dy < 7 else (b0 + c[2] * 2) // 3
            px[x, y] = (r, g, b)

    # 星星：1px/2px 硬像素 + 少量十字星芒
    for _ in range(230):
        x = rnd.randrange(2, W - 2)
        y = rnd.randrange(2, 150)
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

    # 像素月亮（右上）：圆形硬边 + 光晕环 + 陨石坑
    mx, my, mr = 372, 64, 34
    for y in range(my - 56, my + 56):
        for x in range(mx - 56, mx + 56):
            if x < 0 or y < 0 or x >= W or y >= H:
                continue
            d = math.hypot(x - mx, y - my)
            if d <= mr:
                # 月面基础色 + 左上高光 / 右下阴影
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

    # 远山（三层像素山脉）：越远越偏蓝紫、越浅
    def mountain_layer(base_y, amp, step, seed, colors, snow=None):
        r = random.Random(seed)
        heights = []
        x = 0
        while x < W:
            h = amp * (0.35 + 0.65 * r.random())
            heights.append((x, base_y - int(h), step))
            x += step
        # 逐段三角形山脊
        for i in range(len(heights) - 1):
            x0, y0, _ = heights[i]
            x1, y1, _ = heights[i + 1]
            for xx in range(x0, min(x1, W)):
                t = (xx - x0) / float(max(1, x1 - x0))
                yy = int(y0 + (y1 - y0) * t)
                # 像素台阶感：每 3px 才抬升一次
                yy = base_y - ((base_y - yy) // 3) * 3
                for y in range(yy, H):
                    # 山脊顶部 5px 亮一档（受月光）
                    if y < yy + 5:
                        c = colors[1]
                    elif y < yy + 14:
                        c = colors[0]
                    else:
                        c = colors[0] if (x0 // step) % 2 == 0 else colors[2] if len(colors) > 2 else colors[0]
                    px[xx, y] = c
                    if snow is not None and y < yy + 3 and (xx % 2 == 0):
                        px[xx, y] = snow

    mountain_layer(196, 96, 46, 11, [(36, 54, 104), (54, 78, 136), (30, 46, 92)])
    mountain_layer(212, 74, 34, 23, [(48, 72, 126), (84, 114, 176), (40, 62, 114)], snow=(176, 204, 240))
    mountain_layer(224, 46, 26, 37, [(66, 96, 150), (116, 148, 204), (52, 78, 132)], snow=(214, 232, 252))

    # 远处雪松林剪影（像素针叶树）
    def pine(cx, base_y, h, dark, mid, snow):
        for row in range(h):
            yy = base_y - h + row
            half = int((row / float(h)) * (h * 0.32)) + 1
            w = half if row < h - 2 else max(1, half - 1)
            for dx in range(-w, w + 1):
                xx = cx + dx
                if 0 <= xx < W and 0 <= yy < H:
                    if (dx + row) % 3 == 0 and row < h * 0.7:
                        px[xx, yy] = mid
                    else:
                        px[xx, yy] = dark
                    if row in (1, 5, 9, 13) and abs(dx) <= max(0, w - 1) and (row // 4) % 2 == 0:
                        px[xx, yy] = snow
        for yy in range(base_y - 3, base_y + 2):
            if 0 <= yy < H:
                px[cx, yy] = (30, 38, 62)
                px[cx + 1, yy] = (24, 32, 54)

    pines = [
        (20, 226, 34), (46, 228, 26), (80, 224, 30), (112, 228, 22),
        (146, 226, 32), (182, 228, 24), (214, 225, 28), (250, 228, 20),
        (286, 226, 30), (322, 228, 24), (356, 225, 28), (398, 228, 22),
        (430, 226, 32), (462, 224, 28),
    ]
    for cx, by, h in pines:
        if 300 < cx < 450:
            continue  # 月亮下方留空给雪屋
        pine(cx, by, h, (22, 46, 66), (34, 70, 92), (216, 236, 252))

    # 中景雪屋（月光下的小木屋 + 暖黄窗灯）
    def cabin(x, y, w, h, roof_snow=True):
        # 墙体
        for yy in range(y - h, y):
            for xx in range(x, x + w):
                if 0 <= xx < W and 0 <= yy < H:
                    if (yy - (y - h)) % 4 == 3:
                        px[xx, yy] = (74, 62, 70)
                    else:
                        px[xx, yy] = (104, 84, 84) if yy < y - h * 0.5 else (88, 70, 76)
        # 屋顶三角
        rh = max(8, w // 3)
        for row in range(rh):
            yy = y - h - row
            half = int((w * 0.62) * (row / float(rh))) + 2
            cx = x + w // 2
            for xx in range(cx - half, cx + half + 1):
                if 0 <= xx < W and 0 <= yy < H:
                    if roof_snow and row >= rh - 4:
                        px[xx, yy] = (226, 238, 252)
                    elif row == rh - 1:
                        px[xx, yy] = (54, 42, 62)
                    else:
                        px[xx, yy] = (96, 54, 66)
        # 窗灯
        for i in range(0, w, 9):
            wx = x + 3 + i
            if wx + 3 < x + w:
                for yy in range(y - h + 4, y - h + 8):
                    for xx in range(wx, wx + 4):
                        if 0 <= xx < W and 0 <= yy < H:
                            px[xx, yy] = (255, 214, 120) if (xx + yy) % 2 == 0 else (255, 186, 78)

    cabin(316, 236, 30, 22)
    cabin(352, 232, 24, 18)
    cabin(388, 238, 34, 24)
    # 烟囱（雪顶）
    for yy in range(212, 226):
        px[396, yy] = (120, 96, 96)
        px[397, yy] = (96, 76, 84)
        px[398, yy] = (72, 58, 70)
    # 烟囱烟（像素白团）
    for sx, sy, sr in ((400, 206, 4), (407, 197, 5), (416, 189, 4), (424, 180, 3)):
        for y in range(sy - sr, sy + sr + 1):
            for x in range(sx - sr, sx + sr + 1):
                if math.hypot(x - sx, y - sy) <= sr and (x + y) % 2 == 0:
                    px[x, y] = (168, 188, 222)

    # 近景雪坡：3 档冷白雪地（像素台阶坡线）
    def snow_hill(base_y, amp, freq, phase, top_c, body_c, shade_c):
        for x in range(W):
            yy = base_y + int(amp * math.sin(x * freq + phase)) + int(amp * 0.4 * math.sin(x * freq * 2.3 + 1.0))
            for y in range(yy, H):
                dy = y - yy
                if dy < 4:
                    c = top_c
                elif dy < 12:
                    c = body_c if (x // 3 + y // 3) % 2 == 0 else shade_c
                else:
                    c = shade_c if (x + y) % 5 != 0 else body_c
                px[x, y] = c

    snow_hill(232, 6, 0.018, 0.4, (216, 232, 252), (180, 206, 240), (150, 182, 226))
    snow_hill(244, 8, 0.012, 2.2, (236, 245, 255), (198, 220, 248), (168, 196, 236))
    snow_hill(258, 5, 0.022, 1.1, (248, 252, 255), (216, 234, 252), (188, 212, 244))

    # ================= 光影层次增强（月晕 / 窗口暖光 / 月光洒地 / 雪尘） =================
    # 1) 月晕：围绕月亮的抖动冷光圈（越远越稀）
    for y in range(my - 72, min(H, my + 72)):
        for x in range(mx - 72, min(W, mx + 72)):
            d = math.hypot(x - mx, y - my)
            if mr + 10 < d <= mr + 36:
                r0, g0, b0 = px[x, y]
                k = (mr + 36 - d) / 26.0
                if ((x * 3 + y * 5) % 9) / 9.0 < k * 0.6:
                    px[x, y] = (min(255, r0 + 14), min(255, g0 + 18), min(255, b0 + 24))
    # 2) 窗口暖光晕 + 雪地暖光泒（木屋灯光温暖照亮周围）
    cabins = ((316, 236, 30, 22), (352, 232, 24, 18), (388, 238, 34, 24))
    for (cx0, cy0, cw0, ch0) in cabins:
        for i in range(0, cw0, 9):
            wx = cx0 + 3 + i
            if wx + 3 >= cx0 + cw0:
                continue
            cxw, cyw = wx + 2, cy0 - ch0 + 6
            for y in range(cyw - 13, cyw + 14):
                for x in range(cxw - 13, cxw + 14):
                    if x < 0 or y < 0 or x >= W or y >= H:
                        continue
                    if wx <= x <= wx + 3 and cy0 - ch0 + 4 <= y <= cy0 - ch0 + 7:
                        continue
                    d = math.hypot((x - cxw) * 0.85, (y - cyw) * 1.0)
                    if 4 < d <= 14:
                        k = (14 - d) / 10.0
                        if ((x + y * 2) % 8) / 8.0 < k * 0.85:
                            r0, g0, b0 = px[x, y]
                            px[x, y] = (min(255, int(r0 + 26 * k)), min(255, int(g0 + 14 * k)), max(0, int(b0 - 8 * k)))
        # 屋檐下雪地暖光泒（只染白雪像素，保持冷暖对比）
        for y in range(238, 252):
            for x in range(cx0 - 10, cx0 + cw0 + 10):
                if x < 0 or y < 0 or x >= W or y >= H:
                    continue
                r0, g0, b0 = px[x, y]
                if r0 > 190 and g0 > 205 and b0 > 228:
                    dxn = abs(x - (cx0 + cw0 * 0.5)) / (cw0 * 0.9 + 12.0)
                    dyn = abs(y - 242) / 12.0
                    if dxn * dxn + dyn * dyn <= 1.0 and (x + y) % 2 == 0:
                        px[x, y] = (min(255, r0), min(255, int(g0 - 8)), max(0, int(b0 - 34)))
    # 3) 雪坡月光提亮带（近景坡顶横向冷光高光）
    for x in range(W):
        if x % 3 == 0:
            for y in range(236, 250):
                r0, g0, b0 = px[x, y]
                if r0 > 200 and g0 > 218 and b0 > 242 and y % 2 == 0:
                    px[x, y] = (255, 255, 255)
    # 4) 漂雪：前景雪氘（1px/2px 冷白点，上疏下密）
    for _ in range(150):
        x = rnd.randrange(0, W)
        y = rnd.randrange(96, H - 6)
        if rnd.random() < 0.62:
            px[x, y] = (238, 246, 255)
        else:
            px[x, y] = (198, 220, 248)
            if x + 1 < W and rnd.random() < 0.5:
                px[x + 1, y] = (214, 232, 252)
    # 5) 星空四角星芒（增加夜空层次）
    for (sx, sy) in ((58, 28), (150, 62), (228, 22), (286, 86), (330, 40), (430, 110), (98, 118), (268, 132)):
        px[sx, sy] = (255, 255, 255)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            xx, yy = sx + dx, sy + dy
            if 0 <= xx < W and 0 <= yy < H:
                px[xx, yy] = (176, 206, 244)
    # 6) 迂远山脊月光轮廓（凸显山体层次）
    for x in range(W):
        for y in range(88, 196):
            r0, g0, b0 = px[x, y]
            if g0 > 90 and b0 > 150 and (g0 - r0) > 18:
                if y + 3 < H:
                    r1, g1, b1 = px[x, y + 3]
                else:
                    r1 = g1 = b1 = 0
                if g1 < g0 - 10 and (x + y) % 4 == 0:
                    px[x, y] = (min(255, r0 + 16), min(255, g0 + 18), min(255, b0 + 16))

    # 前景雪地高光点（像素闪点）
    for _ in range(160):
        x = rnd.randrange(0, W)
        y = rnd.randrange(238, H)
        if rnd.random() < 0.6:
            px[x, y] = (255, 255, 255)
        else:
            px[x, y] = (176, 204, 240)

    save(img, 'BackdropPixel.png')


# ----------------------------------------------------------------------------
# 像素雪地 96x30（横向无缝平铺）
# ----------------------------------------------------------------------------
def build_ground():
    W, H = 96, 30
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    rnd = random.Random(77)

    # 顶部雪脊：32px 周期 profile（32 整除 96），首尾列强制等高，保证横向无缝平铺
    K = 32
    prof = []
    for j in range(K):
        v = 3 + int(round(1.5 * math.cos(2 * math.pi * j / K)
                          + 1.0 * math.cos(2 * math.pi * j / 16 + 1.3)))
        prof.append(v)
    prof[K - 1] = prof[0]

    def ridge(x):
        return prof[x % K]

    # 冰砖：两排错缝，砖宽 16（整除 96），第二排错 8
    brick_rows = ((8, 9), (17, 10))
    for row, (y0, bh) in enumerate(brick_rows):
        off = 8 if row == 1 else 0
        for bx in range(-1, 7):
            x0 = (bx * 16 + off) % W
            for k in range(16):
                xx = (x0 + k) % W
                for yy in range(y0, min(y0 + bh, H)):
                    if k == 0:
                        c = MORTAR
                    elif k == 1:
                        c = BRICK_DK
                    elif yy == y0:
                        c = MORTAR
                    elif yy == y0 + 1:
                        c = BRICK_LT
                    elif yy == y0 + bh - 1:
                        c = BRICK_DK
                    else:
                        c = BRICK
                    # 砖面左上高光 / 右下阴影笔触（光从左上）
                    if k in (2, 3) and yy == y0 + 2:
                        c = BRICK_LT
                    elif k >= 13 and yy >= y0 + bh - 2:
                        c = BRICK_DK
                    px[xx, yy] = c + (255,)

    # 雪脊压在砖墙上沿（与基地墙脚雪堆同一套色阶）
    for x in range(W):
        t = ridge(x)
        for y in range(t, min(t + 6, H)):
            dy = y - t
            if dy == 0:
                c = SNOW
            elif dy <= 2:
                c = SNOW_HI
            elif dy <= 4:
                c = SNOW_SHADE
            else:
                c = SNOW_DEEP
            px[x, y] = c + (255,)

    # 底部深蓝收边（不是近黑；x%6 周期整除 96，卷绕不翻边）
    for x in range(W):
        px[x, H - 1] = DEEP + (255,)
        px[x, H - 2] = MORTAR + (255,) if x % 6 < 3 else DEEP + (255,)
        px[x, H - 3] = BRICK_DK + (255,)

    # 零散雪点（确定性抖动）
    for _ in range(22):
        x = rnd.randrange(0, W)
        y = rnd.randrange(9, H - 4)
        px[x, y] = SNOW_HI + (255,) if rnd.random() < 0.3 else BRICK_LT + (255,)

    save(img, 'GroundPixel.png')


# ----------------------------------------------------------------------------
# 地面雪多变体 96x30（横向无缝）：雪堆 / 冰砖 / 雪脊
# 三套变体供 View 错位叠放，避免同一张图反复平铺的重复观感。
# 无缝规则：雪脊轮廓周期 32（整除 96）且首尾等高；砖/块局部坐标 k=(x-1)%p，
# 左右边界列都落在砖面；底部收边统一；最后 seal() 强制左右列 alpha+颜色一致。
# ----------------------------------------------------------------------------
def _profile(seed, amp, phase, base=2, sharp=False, lo=1, hi=5):
    """顶边轮廓：32px 周期（整除 96），首尾等高保证横向无缝。

    每列首不透明行落在 [lo, hi]（默认 1~5），中位数 ≤3；雪面整体抬到
    贴图顶部，避免角色站在碰撞顶面上时贴图雪面悬空、混铺出现台阶。
    """
    K = 32
    prof = []
    for j in range(K):
        v = base + int(round(amp * math.cos(2 * math.pi * j / K + phase)
                             + amp * 0.5 * math.cos(2 * math.pi * j / 16 + 1.3)))
        if sharp:
            v = base + ((v - base) // 2) * 2
        prof.append(max(lo, min(hi, v)))
    prof[K - 1] = prof[0]
    return prof


def _brick_face(k, y, y0, bh):
    if k == 0:
        return MORTAR
    if k == 1:
        return BRICK_DK
    if y == y0:
        return MORTAR
    if y == y0 + 1:
        return BRICK_LT
    if y == y0 + bh - 1:
        return BRICK_DK
    if k in (2, 3) and y == y0 + 2:
        return BRICK_LT
    if k in (13, 14) and y >= y0 + bh - 2:
        return BRICK_DK
    return BRICK


def _ground_bottom_edge(px, W, H):
    for x in range(W):
        px[x, H - 1] = DEEP + (255,)
        px[x, H - 2] = MORTAR + (255,)
        px[x, H - 3] = BRICK_DK + (255,)


def _seal(px, W, H):
    for y in range(H):
        px[W - 1, y] = px[0, y]


def build_ground_drift():
    """雪堆：柔和起伏圆鼓雪堆，下部压实干雪，底部嵌一排小冰砖。"""
    W, H = 96, 30
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    prof = _profile(77, 1.5, 0.4, base=2)

    for x in range(W):
        t = prof[x % 32]
        for y in range(t, H):
            dy = y - t
            if dy == 0:
                c = SNOW
            elif dy <= 2:
                c = SNOW_HI
            elif dy <= 5:
                c = SNOW_SHADE
            else:
                c = SNOW_DEEP
            px[x, y] = c + (255,)

    # 底部一排小冰砖（砖宽 16，整除 96；边界列均为砖面）
    y0, bh = H - 8, 6
    for x in range(W):
        k = (x - 1) % 16
        for yy in range(y0, min(y0 + bh, H)):
            px[x, yy] = _brick_face(k, yy, y0, bh) + (255,)

    _ground_bottom_edge(px, W, H)

    rnd = random.Random(101)
    for _ in range(18):
        x = rnd.randrange(2, W - 2)
        y = rnd.randrange(8, H - 4)
        px[x, y] = SNOW_HI + (255,) if rnd.random() < 0.4 else BRICK_LT + (255,)

    _seal(px, W, H)
    save(img, 'GroundPixelDrift.png')


def build_ground_ice():
    """冰砖：薄雪帽 + 两排大块冰砖主体，错缝，砖内冰裂纹。"""
    W, H = 96, 30
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    prof = _profile(203, 0.7, 1.1, base=2)

    for x in range(W):
        t = prof[x % 32]
        for y in range(t, min(t + 3, H)):
            dy = y - t
            c = SNOW if dy == 0 else SNOW_HI if dy == 1 else SNOW_SHADE
            px[x, y] = c + (255,)

    brick_rows = ((4, 11), (15, 11))
    for row, (y0, bh) in enumerate(brick_rows):
        off = 1 if row == 0 else 9
        for x in range(W):
            k = (x - off) % 16
            for yy in range(y0, min(y0 + bh, H)):
                px[x, yy] = _brick_face(k, yy, y0, bh) + (255,)
        # 砖内裂纹（周期 16，落在砖心，不碰边界列）
        for bx in range(off, W, 16):
            cx = (bx + 8) % W
            for k in range(3):
                yy = y0 + 3 + k * 2
                if yy < y0 + bh - 1:
                    px[cx, yy] = MORTAR + (255,)
            px[(cx - 3) % W, y0 + bh - 3] = BRICK_DK + (255,)
            px[(cx + 3) % W, y0 + bh - 4] = BRICK_DK + (255,)

    _ground_bottom_edge(px, W, H)
    _seal(px, W, H)
    save(img, 'GroundPixelIce.png')


def build_ground_ridge():
    """雪脊：棱角压实雪块，台阶状雪脊，块间竖缝，几乎无砖。"""
    W, H = 96, 30
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    prof = _profile(305, 1.5, 2.0, base=2)
    block_w = 12

    for x in range(W):
        t = prof[x % 32]
        k = (x - 1) % block_w
        for y in range(t, H):
            dy = y - t
            if dy == 0:
                c = SNOW
            elif dy <= 2:
                c = SNOW_HI
            elif dy <= 6:
                c = SNOW_SHADE
            else:
                c = SNOW_DEEP
            if k == 0:
                c = MORTAR
            elif k == 1:
                c = BRICK_DK
            px[x, y] = c + (255,)

    # 雪脊鼓包（周期 32，居中 x=16/48/80，边界 0/96 落在两包之间）：
    # 只在块心抬 1~2 行，封顶 5，不深凹进贴图下部。
    for m in range(3):
        cx = 16 + m * 32
        for dx in range(-5, 6):
            xx = (cx + dx) % W
            h = int(round(2.0 * math.sqrt(max(0, 1 - (dx / 5.0) ** 2))))
            base = prof[xx % 32]
            for kk in range(h):
                yy = base - kk
                if 0 <= yy < H and yy <= 5:
                    px[xx, yy] = SNOW_HI + (255,) if kk == h - 1 else SNOW + (255,)

    # 中部压实腰线
    wy = 18
    for x in range(W):
        k = (x - 1) % block_w
        if px[x, wy][3] > 0 and k not in (0, 1):
            px[x, wy] = SNOW_DEEP + (255,)

    _ground_bottom_edge(px, W, H)

    rnd = random.Random(207)
    for _ in range(16):
        x = rnd.randrange(2, W - 2)
        y = rnd.randrange(9, H - 4)
        px[x, y] = SNOW_HI + (255,) if rnd.random() < 0.4 else SNOW_DEEP + (255,)

    _seal(px, W, H)
    save(img, 'GroundPixelRidge.png')


def build_ground_variants():
    build_ground_drift()
    build_ground_ice()
    build_ground_ridge()


# ----------------------------------------------------------------------------
# 像素雪台 112x30
# ----------------------------------------------------------------------------
def build_platform():
    W, H = 112, 30
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    CX = W // 2

    # 雪台圆角轮廓（左右台阶收边）
    def half_w(y):
        if y < 4:
            return 46 - (4 - y) * 3
        if y > 23:
            return max(36, 46 - (y - 23) * 3)
        return 46

    for y in range(H):
        hw = half_w(y)
        for x in range(CX - hw, CX + hw):
            if x < 0 or x >= W:
                continue
            if y < 3:
                c = SNOW
            elif y < 5:
                c = SNOW_HI
            elif y < 8:
                c = SNOW_SHADE if (x // 4 + y) % 2 == 0 else SNOW_HI
            elif y < 10:
                c = SNOW_DEEP
            elif y < 23:
                c = BRICK
            elif y < 26:
                c = BRICK_DK
            else:
                c = DEEP
            px[x, y] = c + (255,)

    # 顶部雪鼓包
    for cx in (16, 38, 56, 74, 96):
        for dx in range(-7, 8):
            if abs(dx) <= 6:
                yy = 2 - int(math.sqrt(max(0, 12 - dx * dx)) // 2)
                xx = cx + dx
                if 0 <= xx < W and 0 <= yy < H:
                    px[xx, yy] = SNOW + (255,)
                    if 0 <= yy + 1 < H:
                        px[xx, yy + 1] = SNOW_HI + (255,)

    # 冰砖错缝（裁在轮廓内）
    for row, y0 in enumerate((11, 17)):
        for x in range(CX - 40, CX + 40):
            if 0 <= x < W:
                px[x, y0] = MORTAR + (255,) if (x + row * 3) % 5 != 0 else BRICK_DK + (255,)
                if y0 + 1 < H:
                    px[x, y0 + 1] = BRICK_LT + (255,) if (x % 12) in (1, 2, 3) else BRICK + (255,)
        for bx in range(14 + row * 8, W - 14, 16):
            for yy in range(y0 + 1, min(25, y0 + 6)):
                if 0 <= bx < W:
                    px[bx, yy] = MORTAR + (255,)
                    px[bx + 1, yy] = BRICK_DK + (255,)

    # 垂下的像素小冰棱（3 根）
    for ix, il in ((28, 4), (56, 5), (84, 4)):
        for k in range(il):
            w = max(0, 2 - k // 2)
            for dx in range(-w, w + 1):
                xx = ix + dx
                yy = H - il + k
                if 0 <= xx < W and 0 <= yy < H:
                    px[xx, yy] = SNOW_HI + (255,) if dx == 0 else SNOW_DEEP + (255,)

    save(img, 'PlatformPixel.png')


def main():
    build_backdrop()
    build_ground()
    build_ground_variants()
    build_platform()

    # 平铺预览：地面主图 + 3 张雪变体横向 4 连 + 平台（落在工程根 .tmp/）
    g = Image.open(os.path.join(OUT_DIR, 'GroundPixel.png'))
    variants = [Image.open(os.path.join(OUT_DIR, n)) for n in
                ('GroundPixelDrift.png', 'GroundPixelIce.png', 'GroundPixelRidge.png')]
    p = Image.open(os.path.join(OUT_DIR, 'PlatformPixel.png'))
    scale = 4
    gw, gh = g.size
    pw, ph = p.size
    sheet = Image.new('RGBA', (gw * 4 * scale + 20,
                               gh * scale * 4 + ph * scale + 40),
                       (120, 150, 190, 255))
    rows = [g] + variants
    for ri, tile in enumerate(rows):
        for i in range(4):
            gz = tile.resize((gw * scale, gh * scale), Image.NEAREST)
            sheet.paste(gz, (10 + i * gw * scale, 10 + ri * (gh * scale + 10)), gz)
    pz = p.resize((pw * scale, ph * scale), Image.NEAREST)
    sheet.paste(pz, ((sheet.width - pw * scale) // 2, 10 + 4 * (gh * scale + 10)), pz)
    prev = os.path.normpath(os.path.join(ROOT, '.tmp', 'ground_platform_preview.png'))
    os.makedirs(os.path.dirname(prev), exist_ok=True)
    sheet.save(prev)
    print('written:', prev)


if __name__ == '__main__':
    main()
