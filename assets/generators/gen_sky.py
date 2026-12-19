#!/usr/bin/env python3
"""gen_sky.py — 夜空 + 像素月亮 + 动态极光带程序化生成（输出 assets/image/bg/）。

产出：
  sky_moon.png        864x360  最远层夜空：有限色阶带 + 像素星星 + 干净大月亮。
                      极光不画进这张贴图（极光由 scripts/game/SkyFx.lua 动态绘制）。
  aurora_green.png    288x96   翠绿极光带（透明底，横向无缝平铺）
  aurora_teal.png     288x112  青蓝极光带（透明底，横向无缝平铺）
  aurora_violet.png   288x80   紫罗极光带（透明底，横向无缝平铺）

规范：
  - 纯程序化生成，不依赖外部素材；随机种子固定，幂等（重跑逐像素一致）。
  - 最近邻硬边、无抗锯齿；夜空用离散色阶带，不做模糊渐变、不加噪点抖动。
  - 极光带向上/向下渐隐用离散色阶 + 阶梯 alpha，不用 alpha 羽化。
  - 横向可无缝平铺：轮廓全部用周期正弦曲线，左右边缘强制连续。
  - 新图自动写同名 .png.meta（22 位 urlsafe base64 UUID）；已存在的 .meta 不改。

用法（工程根目录）：py -3 assets/generators/gen_sky.py
"""
import base64
import math
import os
import random

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'bg')
TMP_DIR = os.path.join(ROOT, '.tmp')

# ----------------------------------------------------------------------------
# 夜空色阶带（自上而下，扁平色阶，不做渐变）
# ----------------------------------------------------------------------------
SKY_BANDS = [
    (10, 18, 44),
    (16, 28, 60),
    (22, 38, 78),
    (30, 50, 96),
    (42, 66, 116),
    (60, 88, 140),
    (84, 116, 168),
]
SKY_STOPS = [0.0, 0.16, 0.32, 0.46, 0.60, 0.74, 0.88]

STAR_PALE = (180, 204, 244)
STAR_LIGHT = (226, 238, 255)
STAR_WHITE = (255, 255, 255)
STAR_CROSS = (140, 168, 220)

MOON_BODY = (246, 238, 200)
MOON_LIT = (255, 250, 222)
MOON_SHADE = (222, 212, 164)
CRATER_INNER = (206, 196, 150)
CRATER_RIM = (232, 222, 176)


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def save(img, name, out_dir=OUT_DIR):
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, name)
    img.save(path)
    ensure_meta(path)
    print('saved %s %dx%d' % (path, img.size[0], img.size[1]))
    return path


def lock_edge(img):
    """左右边缘连续：把第 0 列逐像素复制到末列（周期布局下保证无缝）。"""
    W, H = img.size
    px = img.load()
    for y in range(H):
        px[W - 1, y] = px[0, y]


# ----------------------------------------------------------------------------
# 夜空 + 月亮（864x360，不透明，cover 整幅；不含极光）
# ----------------------------------------------------------------------------
def build_sky():
    W, H = 864, 360
    rnd = random.Random(20261219)
    img = Image.new('RGB', (W, H), SKY_BANDS[0])
    px = img.load()

    # 离散色阶带：每行落在最近的档位上，扁平填充，不加抖动
    for y in range(H):
        fy = y / float(H)
        idx = 0
        for i, st in enumerate(SKY_STOPS):
            if fy >= st:
                idx = i
        c = SKY_BANDS[idx]
        for x in range(W):
            px[x, y] = c

    # 像素星星：只撒在夜空上部，亮星带淡十字
    for _ in range(430):
        x = rnd.randrange(2, W - 2)
        y = rnd.randrange(2, int(H * 0.62))
        b = rnd.random()
        if b < 0.68:
            c = STAR_PALE
        elif b < 0.93:
            c = STAR_LIGHT
        else:
            c = STAR_WHITE
            px[x - 1, y] = STAR_CROSS
            px[x + 1, y] = STAR_CROSS
            px[x, y - 1] = STAR_CROSS
            px[x, y + 1] = STAR_CROSS
        px[x, y] = c

    # 大月亮：圆润边缘干净，无外圈抖动光晕；左上受光，右下明暗面 + 环形山
    mx, my, mr = 655, 92, 40
    for y in range(my - mr, my + mr + 1):
        for x in range(mx - mr, mx + mr + 1):
            if x < 0 or y < 0 or x >= W or y >= H:
                continue
            d = math.hypot(x - mx, y - my)
            if d <= mr:
                lit = (mx - x) * 0.55 + (my - y) * 0.55
                if lit > 9:
                    c = MOON_LIT
                elif lit < -9:
                    c = MOON_SHADE
                else:
                    c = MOON_BODY
                px[x, y] = c

    craters = [
        (mx - 13, my - 11, 7), (mx + 11, my - 5, 5), (mx - 3, my + 12, 6),
        (mx + 15, my + 13, 4), (mx - 17, my + 7, 3),
    ]
    for cx, cy, cr in craters:
        for y in range(cy - cr, cy + cr + 1):
            for x in range(cx - cr, cx + cr + 1):
                if x < 0 or y < 0 or x >= W or y >= H:
                    continue
                d = math.hypot(x - cx, y - cy)
                if d <= cr:
                    if d > cr - 1.2:
                        px[x, y] = CRATER_RIM
                    else:
                        px[x, y] = CRATER_INNER

    save(img, 'sky_moon.png')
    return img


# ----------------------------------------------------------------------------
# 极光带（透明底，横向无缝平铺；硬边像素，阶梯 alpha 渐隐）
# ----------------------------------------------------------------------------
def build_aurora(name, W, H, top, body_h, colors, streak_col,
                  k1, k2, a1, a2, phase, seed):
    rnd = random.Random(seed)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    # 阶梯 alpha：上缘收淡、中段最亮、下缘渐隐，档位硬切，不做羽化
    alpha_steps = [255, 196, 128, 64, 0]

    for x in range(W):
        cy = top \
            + a1 * math.sin(2 * math.pi * k1 * x / W + phase) \
            + a2 * math.sin(2 * math.pi * k2 * x / W + phase * 1.7)
        half = body_h * (0.82 + 0.18 * math.sin(2 * math.pi * k1 * x / W + phase + 1.3))
        streak = math.sin(2 * math.pi * 3 * x / W + phase) > 0.55
        # 射线柱：部分列向上延伸一截，颜色更亮，模拟极光垂幕
        ray = 10 * max(0.0, math.sin(2 * math.pi * k1 * x / W + phase + 0.8))

        for y in range(int(cy - half - ray), int(cy + half) + 1):
            if y < 0 or y >= H:
                continue
            t = (y - (cy - half)) / (2 * half)  # 0 上缘 → 1 下缘
            if t < 0.25:
                c = colors[0]
            elif t < 0.58:
                c = colors[1]
            else:
                c = colors[2]

            if streak or y < cy - half:
                c = (int(c[0] * 0.65 + streak_col[0] * 0.35),
                     int(c[1] * 0.65 + streak_col[1] * 0.35),
                     int(c[2] * 0.65 + streak_col[2] * 0.35))

            if t < 0.22:
                a = alpha_steps[1]
            elif t > 0.70:
                step = min(len(alpha_steps) - 1, int((t - 0.70) / 0.30 * len(alpha_steps)))
                a = alpha_steps[step]
            else:
                a = 255
            px[x, y] = (c[0], c[1], c[2], a)

    lock_edge(img)
    save(img, name)
    return img


def build_auroras():
    green = build_aurora(
        'aurora_green.png', W=288, H=96, top=40, body_h=34,
        colors=[(120, 230, 180), (64, 196, 150), (38, 140, 128)],
        streak_col=(190, 255, 220), k1=2, k2=5, a1=12, a2=5, phase=0.6, seed=1101)
    teal = build_aurora(
        'aurora_teal.png', W=288, H=112, top=52, body_h=42,
        colors=[(110, 214, 226), (64, 168, 200), (40, 116, 160)],
        streak_col=(180, 240, 255), k1=2, k2=4, a1=14, a2=6, phase=2.2, seed=2202)
    violet = build_aurora(
        'aurora_violet.png', W=288, H=80, top=30, body_h=24,
        colors=[(178, 150, 232), (126, 102, 206), (84, 70, 160)],
        streak_col=(220, 200, 255), k1=3, k2=6, a1=8, a2=4, phase=4.0, seed=3303)
    return green, teal, violet


# ----------------------------------------------------------------------------
# .tmp 预览：天空+月亮一张；三条极光带叠在暗空上一张
# ----------------------------------------------------------------------------
def build_previews(sky, green, teal, violet):
    os.makedirs(TMP_DIR, exist_ok=True)

    sky_path = os.path.join(TMP_DIR, 'preview_sky.png')
    sky.save(sky_path)
    print('saved %s %dx%d' % (sky_path, sky.size[0], sky.size[1]))

    W, H = 864, 360
    canvas = Image.new('RGBA', (W, H), (10, 18, 44, 255))
    bands = [
        (violet, 96),
        (green, 150),
        (teal, 205),
    ]
    for band, y0 in bands:
        bw = W
        bh = int(band.size[1] * (bw / band.size[0]))
        resized = band.resize((bw, bh), Image.NEAREST)
        canvas.alpha_composite(resized, (0, y0))
    aurora_path = os.path.join(TMP_DIR, 'preview_aurora.png')
    canvas.save(aurora_path)
    print('saved %s %dx%d' % (aurora_path, W, H))


def main():
    sky = build_sky()
    green, teal, violet = build_auroras()
    build_previews(sky, green, teal, violet)


if __name__ == '__main__':
    main()
