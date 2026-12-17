#!/usr/bin/env python3
"""gen_pixel_fx.py — 手绘风格像素特效图集（粒子 / 冲击环 / 爆炸星芒 / 雪雾）。

所有精灵都是硬边像素画（无抗锯齿），打包进一张 128x128 图集：
  assets/image/fx/PixelFx.png (+ .meta)

精灵以「白/灰明暗 + 黑色描边」绘制，运行时用 nvgImagePatternTinted 乘法染色：
  - 描边像素 (12,14,24) 乘任意染色后仍是深色描边
  - 白色高光乘染色 = 染色本身；L/M/D 灰阶乘染色 = 同色系阴影
  - 星光/冲击环只用纯白像素，完全由染色决定颜色

用法（工程根目录）：python assets/generators/gen_pixel_fx.py
运行后会打印可直接粘贴到 Settings.lua 的 Settings.PixelFx 表（布局由打包顺序确定，固定不变）。
"""
import base64
import math
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'fx')
OUT_PNG = os.path.join(OUT_DIR, 'PixelFx.png')
SHEET_SIZE = 128
PAD = 1

# 调色板：W 高光白 / L 亮灰蓝 / M 中灰蓝 / D 深灰蓝 / # 深色描边 / . 透明
PALETTE = {
    '.': (0, 0, 0, 0),
    '#': (12, 14, 24, 255),
    'W': (255, 255, 255, 255),
    'L': (224, 234, 250, 255),
    'M': (190, 206, 232, 255),
    'D': (142, 162, 202, 255),
}
WHITE = (255, 255, 255, 255)

# 手绘小精灵（ASCII 像素画，每行等宽）
HAND_DRAWN = {
    # 无描边飘雪颗粒 6x6（环境飘雪专用：深色夜空与亮雪地上都干净，不带黑描边）
    'snow': [
        '..WW..',
        '.WWWW.',
        'WWWWWW',
        'WWWWLW',
        '.WLLW.',
        '..LL..',
    ],
    # 雪粒圆点 6x6：左上亮、右下灰蓝阴影
    'dot': [
        '..##..',
        '.#WW#.',
        '#WWWL#',
        '#WWLL#',
        '.#LD#.',
        '..##..',
    ],
    # 雪块 7x7：不规则方雪块，左上白高光 + 右下深阴影
    'chunk': [
        '..###..',
        '.#WWW#.',
        '#WWWWL#',
        '#WWWLL#',
        '#WWLLD#',
        '.#LLD#.',
        '..###..',
    ],
    # 六角雪晶 9x9：十字 + 对角雪花臂，内圈 L 色做冰蓝勾线
    'flake': [
        '....W....',
        '.L..W..L.',
        '..L.W.L..',
        '...LWL...',
        'WWLLWLLWW',
        '...LWL...',
        '..L.W.L..',
        '.L..W..L.',
        '....W....',
    ],
    # 四角星芒 9x9（闪亮冰晶 / 金粉星点，纯白由染色决定颜色）
    'star': [
        '....W....',
        '....W....',
        '..W.W.W..',
        '...WWW...',
        'WWWWWWWWW',
        '...WWW...',
        '..W.W.W..',
        '....W....',
        '....W....',
    ],
    # 雪雾团 11x8：落地 / 炸开时蓬松的小雪云
    'puff': [
        '...####....',
        '..#WWWW#...',
        '.#WWWWWL#..',
        '#WWWWWWWL#.',
        '#WWWWWWLLD#',
        '#WWWLLLLDD#',
        '.#LLLDDDD#.',
        '..#######..',
    ],
    # 菱形小亮点 5x5（雪球拖尾 / 环绕小雪粒）
    'spark': [
        '..W..',
        '.WWW.',
        'WWWWW',
        '.WWW.',
        '..W..',
    ],
    # 远景小雪花 3x3
    'grain': [
        '.W.',
        'WWW',
        '.W.',
    ],
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def from_ascii(rows):
    w = len(rows[0])
    for i, row in enumerate(rows):
        if len(row) != w:
            raise ValueError('row %d width %d != %d' % (i, len(row), w))
    img = Image.new('RGBA', (w, len(rows)), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch not in PALETTE:
                raise ValueError('unknown palette char %r' % ch)
            px[x, y] = PALETTE[ch]
    return img


def make_ring(n):
    """1 像素粗的像素圆环（中点圆算法，8 对称，纯白由染色上色）。"""
    img = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    px = img.load()
    c = n // 2
    radius = c
    x, y = radius, 0
    err = 1 - radius
    while x >= y:
        for sx, sy in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            px[c + sx * x, c + sy * y] = WHITE
            px[c + sx * y, c + sy * x] = WHITE
        y += 1
        if err < 0:
            err += 2 * y + 1
        else:
            x -= 1
            err += 2 * (y - x) + 1
    return img


def make_burst(n, spikes=5):
    """爆炸星芒：亮白内核 + 长短交替的尖刺 + 外缘棋盘抖动（像素颗粒感）。

    以「从中心看的角度」决定每条刺的伸展长度，再把亮度按半径分档（白 → 灰蓝），
    乘法染色后得到对应阵营/冰蓝/金色的像素爆炸光。
    """
    img = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    px = img.load()
    c = (n - 1) * 0.5
    R = c
    for y in range(n):
        for x in range(n):
            dx, dy = x - c, y - c
            r = math.hypot(dx, dy)
            if r > R + 0.25:
                continue
            ang = math.atan2(dy, dx)
            # 主刺（长）与间刺（短）交替，形成漫画爆炸轮廓
            main = abs(math.cos(ang * spikes)) ** 2.4
            sub = abs(math.cos(ang * spikes + math.pi * 0.5)) ** 6.0
            reach = R * (0.30 + 0.62 * main + 0.22 * sub)
            # 外缘棋盘抖动：隔像素内收一点，边缘更像手绘像素爆闪
            if (x + y) & 1:
                reach *= 0.93
            if r > reach or r > R + 0.25:
                continue
            q = r / max(reach, 1e-6)
            if q < 0.34:
                col = (255, 255, 255, 255)
            elif q < 0.62:
                col = (244, 247, 255, 255)
            elif q < 0.84:
                col = (208, 220, 242, 255)
            else:
                col = (168, 186, 222, 255)
            px[x, y] = col
    return img


def build_sprites():
    sprites = {}
    for name, rows in HAND_DRAWN.items():
        sprites[name] = from_ascii(rows)
    # 冲击环：按屏幕尺寸分档选帧，像素格始终约 5~9 屏幕像素
    for i, n in enumerate((7, 11, 17, 25, 37, 53)):
        sprites['ring%d' % i] = make_ring(n)
    # 爆炸星芒：同样按尺寸分档
    for i, n in enumerate((9, 15, 25, 41, 65)):
        sprites['burst%d' % i] = make_burst(n)
    return sprites


def pack(sprites, sheet_w, pad=1):
    order = sorted(sprites.items(), key=lambda kv: (-kv[1].height, -kv[1].width, kv[0]))
    x, y, row_h = pad, pad, 0
    rects = {}
    for name, im in order:
        w, h = im.size
        if x + w + pad > sheet_w:
            x = pad
            y += row_h + pad
            row_h = 0
        rects[name] = (x, y, w, h)
        x += w + pad
        if h > row_h:
            row_h = h
    total_h = y + row_h + pad
    return rects, total_h


def main():
    sprites = build_sprites()
    rects, need_h = pack(sprites, SHEET_SIZE, PAD)
    sheet_h = SHEET_SIZE
    while sheet_h < need_h:
        sheet_h *= 2
    sheet = Image.new('RGBA', (SHEET_SIZE, sheet_h), (0, 0, 0, 0))
    for name, (x, y, w, h) in rects.items():
        sheet.paste(sprites[name], (x, y))
    os.makedirs(OUT_DIR, exist_ok=True)
    sheet.save(OUT_PNG)
    ensure_meta(OUT_PNG)
    print('saved %s %s' % (OUT_PNG, sheet.size))

    # 打印可直接粘贴的 Lua 表（坐标 y 自顶向下，运行时由 SpriteCache.DrawFx 换算）
    print('--- Settings.PixelFx ---')
    print('Settings.PixelFx = {')
    print('    path = "image/fx/PixelFx.png",')
    print('    sheetW = %d, sheetH = %d,' % (SHEET_SIZE, sheet_h))
    print('    px = 2 / Settings.BasePpu,   -- 一个特效像素的世界尺寸（与角色像素同格）')
    print('    particleBase = 0.105,        -- 粒子 size 基准（Burst 默认尺寸）')
    print('    frames = {')
    names = sorted(rects.keys())
    line = '        '
    for name in names:
        x, y, w, h = rects[name]
        piece = '%s = { x = %d, y = %d, w = %d, h = %d }, ' % (name, x, y, w, h)
        if len(line) + len(piece) > 108:
            print(line.rstrip())
            line = '        '
        line += piece
    if line.strip():
        print(line.rstrip())
    print('    },')
    print('}')

    # 额外输出 4 倍放大预览到 .tmp（仅供人工检查，不参与打包）
    tmp_dir = os.path.join(ROOT, '.tmp')
    if os.path.isdir(tmp_dir):
        bg = Image.new('RGBA', sheet.size, (34, 48, 86, 255))
        bg.alpha_composite(sheet)
        bg.resize((sheet.size[0] * 4, sheet.size[1] * 4), Image.NEAREST).save(
            os.path.join(tmp_dir, 'pixel_fx_preview.png'))


if __name__ == '__main__':
    main()
