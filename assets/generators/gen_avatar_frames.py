#!/usr/bin/env python3
"""gen_avatar_frames.py — 手绘像素头像框（36x36 手绘稿，最近邻 2x → 72x72）。

每个部件都是逐格手绘的字符画，不是程序算出来的：
  CORNERS[id]  8x8 角饰（四角镜像拼上去）
  GEMS[id]     9x7 顶部中央宝石
  STUDS[id]    3x3 边中铆钉
  BORDER[id]   2px 边框的明暗排布

字符含义： '.' 透明  o 描边  d 暗部  m 主色  l 亮部  w 高光白
输出 assets/image/ui/frame_<id>.png + 同名 .png.meta（幂等，不覆盖已有 meta）
"""
import base64
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'ui')

N = 36            # 手绘稿边长
SCALE = 2         # 最近邻放大
SIZE = N * SCALE  # 72

PALETTE = {
    'wood': {
        'o': (58, 34, 16), 'd': (110, 70, 34), 'm': (156, 104, 56),
        'l': (196, 146, 88), 'w': (232, 198, 148),
    },
    'bronze': {
        'o': (72, 38, 16), 'd': (128, 76, 34), 'm': (182, 112, 52),
        'l': (222, 158, 92), 'w': (248, 214, 168),
    },
    'silver': {
        'o': (66, 78, 92), 'd': (132, 146, 160), 'm': (196, 208, 218),
        'l': (232, 240, 246), 'w': (255, 255, 255),
    },
    'gold': {
        'o': (92, 58, 10), 'd': (176, 122, 24), 'm': (238, 188, 68),
        'l': (255, 232, 140), 'w': (255, 252, 224),
    },
    'diamond': {
        'o': (20, 78, 108), 'd': (52, 148, 186), 'm': (112, 208, 236),
        'l': (204, 244, 255), 'w': (255, 255, 255),
    },
    'master': {
        'o': (52, 22, 84), 'd': (112, 62, 160), 'm': (172, 120, 228),
        'l': (226, 196, 255), 'w': (255, 250, 255),
    },
}

CORNERS = {
    'wood': [
        'oooooooo',
        'olmmmmmo',
        'omdmmmmo',
        'ommmmdmo',
        'ommmmmmo',
        'omdmmmmo',
        'ommmmmdo',
        'oooooooo',
    ],
    'bronze': [
        '.oooooo.',
        'olmmmmmo',
        'ommwmmmo',
        'ommwmmdo',
        'ommmmmdo',
        'ommmmdo.',
        'ommmdo..',
        '.oooo...',
    ],
    'silver': [
        '.oooooo.',
        'olmmmmo.',
        'ommlmmo.',
        'omlwmmdo',
        'omlmwmdo',
        'ommmmdo.',
        '.ommmdo.',
        '..oooo..',
    ],
    'gold': [
        'oooooooo',
        'olmmllmo',
        'omlmmlmo',
        'ommmllmo',
        'omllmmdo',
        'olmmmdo.',
        'ommmdo..',
        '.oooo...',
    ],
    'diamond': [
        '..oooo..',
        '.olmmmo.',
        'olmwmmdo',
        'omwmmdo.',
        'ommmmdo.',
        '.ommddo.',
        '..oddo..',
        '...oo...',
    ],
    'master': [
        'oooooooo',
        'owmllmmo',
        'omwlmmdo',
        'omllmmdo',
        'ommmllmo',
        'ommlmmdo',
        'ommmmdo.',
        '.ooooo..',
    ],
}

GEMS = {
    'wood': None,
    'bronze': [
        '..ooooo..',
        '.olmmmmo.',
        'olmwmmmdo',
        'omwmmmdo.',
        '.ommmdo..',
        '..omdo...',
        '...oo....',
    ],
    'silver': [
        '...ooo...',
        '..olmmd..',
        '.olmwmmd.',
        'olmwmmmdo',
        '.ommmmdo.',
        '..ommdo..',
        '...ooo...',
    ],
    'gold': [
        '...ooo...',
        '..olmmd..',
        '.olwlmmd.',
        'olwwlmmdo',
        '.olmmmdo.',
        '..ommdo..',
        '...ooo...',
    ],
    'diamond': [
        '...ooo...',
        '..olwmd..',
        '.olwwmmd.',
        'olwwmmddo',
        '.omwmddo.',
        '..omddo..',
        '...ooo...',
    ],
    'master': [
        '....o....',
        '...olo...',
        '.ooolwdo.',
        'olwwlwmdo',
        '.ooolwdo.',
        '...olo...',
        '....o....',
    ],
}

STUDS = {
    'wood': ['odo', 'dod', 'odo'],
    'bronze': ['olo', 'lmd', 'odo'],
    'silver': ['olo', 'lmd', 'odo'],
    'gold': ['olo', 'lwl', 'odo'],
    'diamond': ['.o.', 'olo', '.o.'],
    'master': ['.o.', 'olo', '.o.'],
}

BORDER = {
    'wood': ('o', 'm', 'd'),
    'bronze': ('o', 'm', 'd'),
    'silver': ('o', 'm', 'd'),
    'gold': ('o', 'l', 'd'),
    'diamond': ('o', 'l', 'd'),
    'master': ('o', 'l', 'd'),
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def new_canvas():
    return [['.'] * N for _ in range(N)]


def put(canvas, x, y, rows, flip_x=False, flip_y=False):
    h = len(rows)
    w = len(rows[0])
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch == '.':
                continue
            px = x + (w - 1 - i if flip_x else i)
            py = y + (h - 1 - j if flip_y else j)
            if 0 <= px < N and 0 <= py < N:
                canvas[py][px] = ch


def draw_border(canvas, fid):
    edge, hi, lo = BORDER[fid]
    for y in range(N):
        for x in range(N):
            d = min(x, y, N - 1 - x, N - 1 - y)
            if d >= 2:
                continue
            if d == 0:
                canvas[y][x] = edge
            else:
                on_top = (y == 1) or (x == 1)
                canvas[y][x] = hi if on_top else lo


def build(fid):
    canvas = new_canvas()
    draw_border(canvas, fid)

    corner = CORNERS[fid]
    put(canvas, 0, 0, corner)
    put(canvas, N - 8, 0, corner, flip_x=True)
    put(canvas, 0, N - 8, corner, flip_y=True)
    put(canvas, N - 8, N - 8, corner, flip_x=True, flip_y=True)

    gem = GEMS.get(fid)
    if gem:
        put(canvas, (N - len(gem[0])) // 2, 0, gem)

    stud = STUDS[fid]
    mid = N // 2 - 1
    put(canvas, mid, 0, stud)
    put(canvas, mid, N - 3, stud)
    put(canvas, 0, mid, stud)
    put(canvas, N - 3, mid, stud)

    pal = PALETTE[fid]
    img = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    for y in range(N):
        for x in range(N):
            ch = canvas[y][x]
            if ch == '.':
                continue
            r, g, b = pal[ch]
            for dy in range(SCALE):
                for dx in range(SCALE):
                    px[x * SCALE + dx, y * SCALE + dy] = (r, g, b, 255)

    out = os.path.join(OUT_DIR, 'frame_%s.png' % fid)
    img.save(out)
    ensure_meta(out)
    print('saved', out, img.size)
    return img


def preview(imgs, path):
    pad = 12
    w = sum(i.width for i in imgs) + pad * (len(imgs) + 1)
    h = max(i.height for i in imgs) + pad * 2
    sheet = Image.new('RGBA', (w, h), (26, 40, 78, 255))
    x = pad
    for i in imgs:
        sheet.alpha_composite(i, (x, pad))
        x += i.width + pad
    os.makedirs(os.path.dirname(path), exist_ok=True)
    sheet.save(path)
    print('preview', path, sheet.size)


if __name__ == '__main__':
    os.makedirs(OUT_DIR, exist_ok=True)
    imgs = [build(fid) for fid in PALETTE]
    preview(imgs, os.path.join(ROOT, '.tmp', 'frames_sheet.png'))
