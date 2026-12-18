#!/usr/bin/env python3
"""gen_intro_fx.py — 开局入场演出的像素特效图集（闪烁星芒 / 拖尾星尘 / 速度线 / 落地雪尘）。

输出：assets/image/fx/IntroFx.png (+ .meta)，硬边像素、白色/灰阶，运行时用染色上色。
运行后打印可粘贴到 Settings.lua 的 Settings.IntroFx 表（坐标 y 自顶向下）。
用法（工程根目录）：python assets/generators/gen_intro_fx.py
"""
import base64
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'fx')
OUT_PNG = os.path.join(OUT_DIR, 'IntroFx.png')
SHEET_W = 64
PAD = 1

PALETTE = {
    '.': (0, 0, 0, 0),
    '#': (12, 14, 24, 255),
    'W': (255, 255, 255, 255),
    'L': (226, 236, 252, 255),
    'M': (190, 208, 236, 255),
    'D': (140, 164, 208, 255),
}

SPRITES = {
    # 4 角像素星芒 11x11（入场闪烁主星）
    'twinkle': [
        '.....#.....',
        '.....#.....',
        '....#W#....',
        '...#WWW#...',
        '###WWWWW###',
        '.#WWWWWWW#.',
        '###WWWWW###',
        '...#WWW#...',
        '....#W#....',
        '.....#.....',
        '.....#.....',
    ],
    # 8 角小闪星 13x13（落地闪亮）
    'spark8': [
        '......#......',
        '.....#W#.....',
        '..#..#W#..#..',
        '...#.#W#.#...',
        '....#WWW#....',
        '####WWWWW####',
        '....#WWW#....',
        '...#.#W#.#...',
        '..#..#W#..#..',
        '.....#W#.....',
        '......#......',
        '.............',
        '.............',
    ],
    # 像素小亮点 5x5（拖尾星尘）
    'glint': [
        '..W..',
        '.WWW.',
        'WWWWW',
        '.WWW.',
        '..W..',
    ],
    # 横向速度线 15x5（入场冲刺残影）
    'streak': [
        '............LLL',
        '..LLL......MWWW',
        'MWWWWWWWWWWWWWW',
        '..MMM......DLLL',
        '............DDD',
    ],
    # 落地像素雪尘 11x7
    'dust': [
        '...##..#...',
        '..#WW##WW#.',
        '.#WWWWWWWL#',
        '#WWWWWWWLL#',
        '#WWWLLLLDD#',
        '.#LLLDDDD#.',
        '..##..##...',
    ],
    # 像素星屑小方点 4x4（散射粒子）
    'bit': [
        '.LL.',
        'LWWL',
        'LWWL',
        '.LL.',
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
    sprites = {name: from_ascii(rows) for name, rows in SPRITES.items()}
    rects, need_h = pack(sprites, SHEET_W, PAD)
    sheet_h = 16
    while sheet_h < need_h:
        sheet_h *= 2
    sheet = Image.new('RGBA', (SHEET_W, sheet_h), (0, 0, 0, 0))
    for name, (x, y, w, h) in rects.items():
        sheet.paste(sprites[name], (x, y))
    os.makedirs(OUT_DIR, exist_ok=True)
    sheet.save(OUT_PNG)
    ensure_meta(OUT_PNG)
    print('saved %s %s' % (OUT_PNG, sheet.size))

    print('--- Settings.IntroFx ---')
    print('Settings.IntroFx = {')
    print('    path = "image/fx/IntroFx.png",')
    print('    sheetW = %d, sheetH = %d,' % (SHEET_W, sheet_h))
    print('    px = 2 / Settings.BasePpu,   -- 一个特效像素的世界尺寸（与角色像素同格）')
    print('    frames = {')
    for name in sorted(rects.keys()):
        x, y, w, h = rects[name]
        print('        %s = { x = %d, y = %d, w = %d, h = %d },' % (name, x, y, w, h))
    print('    },')
    print('}')

    tmp_dir = os.path.join(ROOT, '.tmp')
    if os.path.isdir(tmp_dir):
        bg = Image.new('RGBA', sheet.size, (34, 48, 86, 255))
        bg.alpha_composite(sheet)
        bg.resize((sheet.size[0] * 6, sheet.size[1] * 6), Image.NEAREST).save(
            os.path.join(tmp_dir, 'intro_fx_preview.png'))


if __name__ == '__main__':
    main()
