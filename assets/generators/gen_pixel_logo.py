#!/usr/bin/env python3
"""gen_pixel_logo.py — 像素风标题 LOGO「圣诞帽大作战」（纯像素格绘制，无抗锯齿/无平滑渐变）。

做法：用游戏内像素字体 NanoPyongHanHei 在原生小字号栅格化成位图点阵，再按整数倍放大成
硬边像素格；描边 / 高光 / 明暗色带 / 立体投影 / 像素圣诞帽 / 像素雪花全部按「格」绘制。
输出：assets/image/ui/logo_title.png

用法（工程根目录）：python assets/generators/gen_pixel_logo.py
"""
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'ui')
FONT_PIXEL = os.path.join(ROOT, 'assets', 'Fonts', 'NanoPyongHanHei-Regular.ttf')
TEXT = '圣诞帽大作战'
CELL = 7          # 一个美术像素 = 7x7 输出像素
FONT_PX = 16      # 像素字体原生字号（位图点阵）

OUTLINE = (10, 22, 66, 255)
OUTLINE_HI = (44, 88, 170, 255)
WHITE = (255, 255, 255, 255)
CREAM = (255, 243, 180, 255)
GOLD = (255, 196, 64, 255)
GOLD_DARK = (236, 150, 36, 255)
SHADOW = (6, 14, 44, 255)
RED = (228, 46, 66, 255)
RED_LIGHT = (255, 116, 124, 255)
RED_DARK = (176, 28, 52, 255)
BRIM = (255, 255, 255, 255)
BRIM_SHADE = (204, 226, 250, 255)

# 像素圣诞帽（含自身 1 格深蓝描边）：白绒球在右上，红帽身斜垂，白绒檐在左下
HAT = [
    "..................kk......",
    ".................kkkk.....",
    "................kwwwwk....",
    "...............kwwwwwwk...",
    "..............kwwwwwwwwk..",
    "..............kkkrrrkkkk..",
    ".............kllrrrrk.....",
    "............kllrrrrrk.....",
    "...........kllrrrrrrrk....",
    "..........kllrrrrrrrdk....",
    ".........kllrrrrrrrrdk....",
    "........kllrrrrrrrrdk.....",
    ".......kllrrrrrrrrdk......",
    "......kllrrrrrrrrdk.......",
    ".....kllrrrrrrrrdk........",
    "....kllrrrrrrrrdk.........",
    "...kkllrrrrrrrdkk.........",
    "..kwwwwrrrrrddkk..........",
    ".kwwwwwwwkkkk.............",
    "kwwwwwwwwwwk..............",
    "kswwwwwwwwwsk.............",
    ".kssssssssssk.............",
    "..kkkkkkkkkkk.............",
]
HAT_COLORS = {
    'k': OUTLINE, 'r': RED, 'l': RED_LIGHT, 'd': RED_DARK,
    'w': BRIM, 's': BRIM_SHADE,
}

# 像素十字雪花（7x7）
STAR = [
    "...k...",
    "...w...",
    "..kwk..",
    "kwwwwwk",
    "..kwk..",
    "...w...",
    "...k...",
]
STAR_COLORS = {'k': (140, 206, 255, 255), 'w': (255, 255, 255, 255)}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    import base64
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}\n' % uid)


def render_text_mask(text, font_px):
    font = ImageFont.truetype(FONT_PIXEL, font_px)
    probe = Image.new('L', (10, 10), 0)
    d = ImageDraw.Draw(probe)
    bbox = d.textbbox((0, 0), text, font=font)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    img = Image.new('L', (w, h), 0)
    ImageDraw.Draw(img).text((-bbox[0], -bbox[1]), text, font=font, fill=255)
    px = img.load()
    return [[1 if px[x, y] > 127 else 0 for x in range(w)] for y in range(h)], w, h


def dilate(grid, w, h, r=1):
    out = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if not grid[y][x]:
                continue
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    if abs(dx) + abs(dy) > r + 1:
                        continue
                    xx, yy = x + dx, y + dy
                    if 0 <= xx < w and 0 <= yy < h:
                        out[yy][xx] = 1
    return out


def blit(target, src, colors, ox, oy):
    H = len(target)
    W = len(target[0])
    for y, row in enumerate(src):
        for x, ch in enumerate(row):
            if ch in colors and 0 <= ox + x < W and 0 <= oy + y < H:
                target[oy + y][ox + x] = colors[ch]


def build_logo():
    grid, tw, th = render_text_mask(TEXT, FONT_PX)
    pad_l, pad_r, pad_t, pad_b = 8, 8, 28, 8
    W = tw + pad_l + pad_r
    H = th + pad_t + pad_b

    text_grid = [[0] * W for _ in range(H)]
    for y in range(th):
        for x in range(tw):
            if grid[y][x]:
                text_grid[pad_t + y][pad_l + x] = 1

    # 帽子戴在「帽」字上方（第 3 个字），帽檐贴着字顶不遮字
    hat_x = pad_l + 30
    hat_y = pad_t - len(HAT) + 1
    solid = [[text_grid[y][x] for x in range(W)] for y in range(H)]
    for y, row in enumerate(HAT):
        for x, ch in enumerate(row):
            if ch != '.' and 0 <= hat_x + x < W and 0 <= hat_y + y < H:
                solid[hat_y + y][hat_x + x] = 1
    # 文字本体占格不加外描边（自身已有字形），只给文字+帽子整体外沿补 1 格描边
    rim = dilate(solid, W, H, 1)
    for y in range(H):
        for x in range(W):
            if text_grid[y][x]:
                rim[y][x] = 0

    canvas = [[None] * W for _ in range(H)]
    # 右下 1 格硬投影
    for y in range(H):
        for x in range(W):
            if y >= 1 and x >= 1 and rim[y - 1][x - 1] and not rim[y][x] and not solid[y][x]:
                canvas[y][x] = SHADOW
    for y in range(H):
        for x in range(W):
            if rim[y][x]:
                c = OUTLINE
                if (y > 0 and not rim[y - 1][x] and not solid[y - 1][x]) or \
                   (x > 0 and not rim[y][x - 1] and not solid[y][x - 1]):
                    c = OUTLINE_HI
                canvas[y][x] = c

    rows = [y for y in range(H) if any(text_grid[y])]
    y0, y1 = rows[0], rows[-1]
    span = max(1, y1 - y0)

    for y in range(H):
        for x in range(W):
            if not text_grid[y][x]:
                continue
            t = (y - y0) / span
            if t < 0.30:
                c = WHITE
            elif t < 0.55:
                c = CREAM
            elif t < 0.86:
                c = GOLD
            else:
                c = GOLD_DARK
            if y == y0:
                c = WHITE
            elif y == y1:
                c = GOLD_DARK
            if x == 0 or not text_grid[y][x - 1]:
                if c == GOLD:
                    c = CREAM
            canvas[y][x] = c

    blit(canvas, HAT, HAT_COLORS, hat_x, hat_y)

    # 像素雪花：右上 / 右侧 / 左下 / 右下
    stars = [(W - 10, 2, True), (W - 9, pad_t + th - 7, False),
             (2, pad_t + 3, False), (W - 4, pad_t + th - 2, False)]
    for sx, sy, big in stars:
        src = STAR if big else [r[1:-1] for r in STAR[1:-1]]
        blit(canvas, src, STAR_COLORS, sx, sy)

    out = Image.new('RGBA', (W * CELL, H * CELL), (0, 0, 0, 0))
    px = out.load()
    for y in range(H):
        for x in range(W):
            c = canvas[y][x]
            if c is None:
                continue
            for dy in range(CELL):
                for dx in range(CELL):
                    px[x * CELL + dx, y * CELL + dy] = c
    path = os.path.join(OUT_DIR, 'logo_title.png')
    out.save(path, optimize=True)
    ensure_meta(path)
    print('saved', path, out.size)


if __name__ == '__main__':
    os.makedirs(OUT_DIR, exist_ok=True)
    build_logo()
