#!/usr/bin/env python3
"""gen_sky.py — 夜空 + 像素月亮 + 动态极光帘幕程序化生成（输出 assets/image/bg/）。

产出：
  sky_moon.png        864x360  最远层夜空：有限色阶带 + 像素星星 + 干净大月亮。
                      极光不画进这张贴图（极光由 scripts/game/SkyFx.lua 动态绘制）。
  aurora_green.png    288x96   翠绿极光帘幕（透明底，横向无缝平铺）
  aurora_teal.png     288x112  青蓝极光帘幕（透明底，横向无缝平铺）
  aurora_violet.png   288x80   紫罗极光帘幕（透明底，横向无缝平铺）

极光造型（本轮重做）：
  - 垂帘 / 射线结构：等距射线柱贯穿帘幕，柱心更亮、向下延伸更长，柱间偏暗偏薄。
  - 垂直明暗渐变：上缘亮近白，中段主色，下缘暗紫 / 暗青并阶梯消散。
  - 边缘消散：上缘 1-2px 薄纱低 alpha；下缘按阶梯 alpha 淡出；不做羽化模糊。
  - 横向无缝：上缘 / 下缘轮廓全部用整数频率周期正弦，射线等距布置，最后锁边。

规范：
  - 纯程序化生成，不依赖外部素材；随机种子固定，幂等（重跑逐像素一致）。
  - 最近邻硬边、无抗锯齿；夜空用离散色阶带，不做模糊渐变、不加噪点抖动。
  - 横向可无缝平铺：轮廓全部用周期正弦曲线，左右边缘强制连续。
  - 新图自动写同名 .png.meta；已存在的 .meta 不改。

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
# 极光帘幕（透明底，横向无缝平铺；硬边像素，阶梯 alpha 渐隐）
# ----------------------------------------------------------------------------
def build_aurora(name, W, H, top, body_h, colors, ray_col, n_rays,
                 k1, k2, a1, a2, phase, seed, ray_w=2.2):
    rnd = random.Random(seed)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    # 阶梯 alpha：中段最亮、下缘逐级消散；档位硬切，不做羽化
    alpha_steps = [255, 196, 128, 64, 0]

    # 等距射线柱（周期布置，接缝处同一根柱），柱心亮度固定随机幂等
    centers = [j * W / n_rays for j in range(n_rays)]
    ray_power = [0.60 + 0.40 * rnd.random() for _ in range(n_rays)]

    def wrapped_dist(x, c):
        d = abs(x - c) % W
        return min(d, W - d)

    for x in range(W):
        # 上缘 / 下缘轮廓：整数频率周期正弦，x=0 与 x=W 连续
        y_top = top \
            + a1 * math.sin(2 * math.pi * k1 * x / W + phase) \
            + a2 * math.sin(2 * math.pi * k2 * x / W + phase * 1.7)
        y_bot = y_top + body_h \
            + 4 * math.sin(2 * math.pi * k2 * x / W + phase * 0.9)

        # 最近射线柱：距离越近越亮、越亮向下拖得越长；柱间为暗薄褶皱
        best, bi = 1e9, 0
        for j, c in enumerate(centers):
            d = wrapped_dist(x, c)
            if d < best:
                best, bi = d, j
        ray = ray_power[bi] * max(0.0, 1.0 - best / ray_w)
        y_end = y_bot + int(ray * 12)

        for y in range(int(y_top) - 2, int(y_end) + 1):
            if y < 0 or y >= H:
                continue
            if y < y_top:
                # 上缘薄纱：1-2px 低 alpha 渐入
                up = y_top - y
                if up > 2:
                    continue
                a = 128 if up <= 1 else 64
                c = colors[0]
                px[x, y] = (c[0], c[1], c[2], a)
                continue

            t = (y - y_top) / max(1.0, y_bot - y_top)  # 0 上缘 → 1 下缘
            if t < 0.16:
                c = colors[0]
            elif t < 0.50:
                c = colors[1]
            else:
                c = colors[2]

            if ray > 0.30:
                # 射线柱：强提亮到近白高光，隔行再加一道细亮纹
                c = (int(c[0] * 0.38 + ray_col[0] * 0.62),
                     int(c[1] * 0.38 + ray_col[1] * 0.62),
                     int(c[2] * 0.38 + ray_col[2] * 0.62))
                if ray > 0.6 and y % 2 == 0:
                    c = ray_col
            elif ray < 0.12:
                # 柱间褶皱：压暗一档，变薄
                c = colors[2] if t > 0.30 else colors[1]

            # 垂直 alpha：上缘亮，下缘阶梯消散；暗褶皱早消散，亮射线多撑一级
            if t < 0.10:
                a = 255
            elif t > 0.70:
                step = min(4, int((t - 0.70) / 0.30 * 5))
                if ray < 0.12:
                    step = min(4, step + 1)
                a = alpha_steps[step]
                if ray > 0.5 and step < 3:
                    a = alpha_steps[step + 1]
            else:
                a = 255 if ray > 0.12 else 196
            px[x, y] = (c[0], c[1], c[2], a)

    lock_edge(img)
    save(img, name)
    return img


def build_auroras():
    green = build_aurora(
        'aurora_green.png', W=288, H=96, top=28, body_h=46,
        colors=[(178, 255, 218), (66, 208, 154), (26, 110, 104)],
        ray_col=(230, 255, 240), n_rays=12,
        k1=2, k2=5, a1=10, a2=4, phase=0.6, seed=1101)
    teal = build_aurora(
        'aurora_teal.png', W=288, H=112, top=36, body_h=54,
        colors=[(158, 240, 248), (58, 168, 202), (30, 92, 136)],
        ray_col=(218, 250, 255), n_rays=10,
        k1=2, k2=4, a1=12, a2=5, phase=2.2, seed=2202)
    violet = build_aurora(
        'aurora_violet.png', W=288, H=80, top=20, body_h=36,
        colors=[(212, 188, 250), (126, 100, 206), (66, 54, 132)],
        ray_col=(238, 224, 255), n_rays=14,
        k1=3, k2=6, a1=7, a2=3, phase=4.0, seed=3303)
    return green, teal, violet


# ----------------------------------------------------------------------------
# .tmp 预览：天空+月亮一张；三条极光帘幕叠在暗空上一张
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
