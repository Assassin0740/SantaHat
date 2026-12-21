#!/usr/bin/env python3
"""gen_help_controls.py — 「3 秒上手」玩法说明的操作插画（像素键帽 / 鼠标 / 虚拟摇杆与按钮）。

输出目录 assets/image/ui/controls/（游戏内按 3x 最近邻显示，1 美术像素 = 3 屏幕像素）：
  keys_wasd.png       W 上 / A S D 下 的 WASD 键帽组（桌面：移动；13x13 键帽 + 5x7 单倍字形）
  key_space.png       空格长键帽（桌面：跳跃）
  mouse.png           鼠标（左键金色高亮；桌面：按住蓄力 / 松手投掷，鼠标方向瞄准）
  stick_move.png      左侧虚拟摇杆（移动端：移动）
  stick_aim.png       右侧虚拟摇杆（旋钮偏右上 + 瞄准点，移动端：瞄准）
  btn_jump.png        跳跃圆键（上箭头，移动端：跳跃）
  btn_throw.png       雪球圆键（雪球图标，移动端：按住蓄力 / 松手投掷）

风格与 gen_pixel_ui.py / gen_pixel_logo.py 一致：硬边像素、INK 描边、平涂明暗、0 抗锯齿。
新图自动写同名 .meta（已存在则不动）。

用法（工程根目录）：python assets/generators/gen_help_controls.py [--sheet]
  --sheet  额外输出预览拼图到 .tmp/help_controls_sheet.png
"""
import base64
import math
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'ui', 'controls')
SCALE = 3

# 调色板
INK = (20, 18, 44, 255)
KEY_FILL = (236, 244, 255, 255)
KEY_HI = (255, 255, 255, 255)
KEY_SHADE = (176, 204, 240, 255)
KEY_DEEP = (118, 154, 214, 255)
KEY_TEXT = (28, 40, 96, 255)

BLUE = (52, 138, 248, 255)
BLUE_D = (20, 70, 166, 255)
BLUE_L = (162, 216, 255, 255)
BLUE_XL = (222, 240, 255, 255)

GOLD_FILL = (255, 196, 64, 255)
GOLD_HI = (255, 236, 156, 255)
GOLD_SHADE = (214, 132, 24, 255)

GREEN_FILL = (62, 200, 106, 255)
GREEN_HI = (178, 250, 198, 255)
GREEN_SHADE = (30, 140, 72, 255)
GREEN_DEEP = (14, 92, 48, 255)

STICK_FILL = (34, 68, 140, 232)
STICK_RING = (22, 48, 108, 240)
STICK_INNER = (26, 58, 122, 236)
KNOB_FILL = (84, 166, 255, 255)
KNOB_HI = (196, 230, 255, 255)
KNOB_SHADE = (34, 94, 212, 255)
WHITE = (255, 255, 255, 255)

# 5x7 像素字形（1 = 笔画）；键帽 13x13 内单倍居中，字比键帽显小、不抢键帽
GLYPHS = {
    'W': ["10001", "10001", "10001", "10101", "10101", "10101", "01010"],
    'A': ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    'S': ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    'D': ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}\n' % uid)


def new_canvas(w, h):
    return [[(0, 0, 0, 0) for _ in range(w)] for _ in range(h)]


def put(cv, x, y, c):
    if 0 <= y < len(cv) and 0 <= x < len(cv[0]):
        cv[y][x] = c


def draw_glyph(cv, gx, gy, glyph, c):
    for ry, row in enumerate(GLYPHS[glyph]):
        for rx, ch in enumerate(row):
            if ch == '1':
                put(cv, gx + rx, gy + ry, c)


def draw_keycap(cv, ox, oy, w=13, h=13, glyph=None, spacebar=False):
    """像素键帽：13x13 美术像素（空格键横向加宽为 43x13），切角 + INK 描边 + 顶面高光 + 前唇阴影。"""
    for y in range(h):
        for x in range(w):
            if (x in (0, w - 1)) and (y in (0, h - 1)):
                continue  # 切角
            if x in (0, w - 1) or y in (0, h - 1):
                put(cv, ox + x, oy + y, INK)
                continue
            if y >= h - 2:
                c = KEY_DEEP          # 前唇底边深阴影
            elif y >= h - 4:
                c = KEY_SHADE         # 前唇阴影带
            elif x == 1 or y == 1:
                c = KEY_HI            # 顶面高光
            elif x == w - 2:
                c = KEY_SHADE         # 右侧面
            else:
                c = KEY_FILL
            put(cv, ox + x, oy + y, c)
    if glyph:
        # 5x7 字形居中在键帽顶面（13x13 → x 4..8, y 2..8）
        gx = ox + 1 + ((w - 2) - 5) // 2
        gy = oy + 2
        draw_glyph(cv, gx, gy, glyph, KEY_TEXT)
    if spacebar:
        # 空格符号「␣」：左右短竖臂 + 底部双行横杠（23x7）
        sw, sh = 23, 7
        sx = ox + (w - sw) // 2
        sy = oy + 3
        for y in range(sh):
            for x in range(sw):
                if y >= sh - 2:
                    put(cv, sx + x, sy + y, KEY_TEXT)
                elif x <= 1 or x >= sw - 2:
                    put(cv, sx + x, sy + y, KEY_TEXT)


def draw_key13(glyph):
    cv = new_canvas(13, 13)
    draw_keycap(cv, 0, 0, 13, 13, glyph=glyph)
    return cv


def draw_keys_wasd():
    """W 上 / A S D 下，键间距 2 美术像素（43x28 → 129x84）。"""
    cv = new_canvas(43, 28)
    layout = (('W', 15, 0), ('A', 0, 15), ('S', 15, 15), ('D', 30, 15))
    for glyph, gx, gy in layout:
        key = draw_key13(glyph)
        for y in range(13):
            for x in range(13):
                if key[y][x][3] > 0:
                    put(cv, gx + x, gy + y, key[y][x])
    return cv


def draw_space():
    cv = new_canvas(43, 13)
    draw_keycap(cv, 0, 0, 43, 13, spacebar=True)
    return cv


def draw_mouse():
    """22x28 像素鼠标（→ 66x84）：左键金色高亮 = 按住蓄力，掌托冷白。"""
    w, h = 22, 28
    cv = new_canvas(w, h)
    # 内部 3..18 / 4..24
    for y in range(4, 25):
        for x in range(3, 19):
            if y <= 13:
                if x == 10 or x == 11:
                    # 中缝：滚轮 6..9 行浅蓝灰，其余深墨
                    c = KEY_SHADE if 6 <= y <= 9 else INK
                elif x <= 9:
                    # 左键（按住蓄力）：金色高亮
                    if x == 3 or y == 4:
                        c = GOLD_HI
                    elif x == 9 or y >= 12:
                        c = GOLD_SHADE
                    else:
                        c = GOLD_FILL
                else:
                    # 右键：冷白
                    if x == 12 or y == 4:
                        c = KEY_HI
                    elif x == 18 or y >= 12:
                        c = KEY_SHADE
                    else:
                        c = KEY_FILL
            elif y == 14:
                c = INK
            else:
                if x == 3 or y == 15:
                    c = KEY_HI
                elif x == 18 or y == 24:
                    c = KEY_SHADE
                else:
                    c = KEY_FILL
            put(cv, x, y, c)
    # 外描边（切四角）
    for y in range(3, 26):
        for x in range(2, 20):
            if (x in (2, 19)) and (y in (3, 25)):
                continue
            if x in (2, 19) or y in (3, 25):
                put(cv, x, y, INK)
    return cv


def draw_stick(aim=False):
    """28x28 虚拟摇杆；aim=True 时旋钮偏右上并带两颗瞄准点。"""
    size = 28
    cv = new_canvas(size, size)
    c = (size - 1) / 2.0
    R = 12.4
    kx, ky = (c + 2.0, c - 2.0) if aim else (c, c)
    KR = 5.2
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - c, y - c)
            if d <= R:
                if d > R - 0.9:
                    col = INK
                elif d > R - 2.0:
                    col = STICK_RING
                elif d > R - 5.2:
                    col = STICK_FILL
                else:
                    col = STICK_INNER
                put(cv, x, y, col)
    # 四向小点标记（蓝色亮色）
    for (mx, my) in ((c, 4.4), (c, size - 5.4), (4.4, c), (size - 5.4, c)):
        for y in range(size):
            for x in range(size):
                if math.hypot(x - mx, y - my) <= 1.3:
                    put(cv, x, y, BLUE_L)
    # 摇杆旋钮
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - kx, y - ky)
            if d <= KR:
                if d > KR - 1.0:
                    col = INK
                elif math.hypot(x - (kx - 1.7), y - (ky - 1.7)) <= 2.3:
                    col = KNOB_HI
                elif (x - kx) + (y - ky) > 2.6:
                    col = KNOB_SHADE
                else:
                    col = KNOB_FILL
                put(cv, x, y, col)
    if aim:
        # 两颗白色瞄准点沿右上方向
        for (px_, py_) in ((20, 7), (21, 6)):
            put(cv, px_, py_, WHITE)
        put(cv, 21, 7, BLUE_L)
        put(cv, 20, 6, BLUE_L)
    return cv


def draw_round_button(kind):
    """18x18 圆形像素按钮：kind='jump' 绿色上箭头 / 'throw' 蓝色雪球。"""
    size = 18
    cv = new_canvas(size, size)
    c = (size - 1) / 2.0
    R = 8.3
    if kind == 'jump':
        fill, hi, shade, deep = GREEN_FILL, GREEN_HI, GREEN_SHADE, GREEN_DEEP
    else:
        fill, hi, shade, deep = BLUE, BLUE_L, BLUE_D, (12, 46, 124, 255)
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - c, y - c)
            if d <= R:
                if d > R - 1.0:
                    col = INK
                elif d > R - 2.0:
                    col = deep
                elif (x - c) + (y - c) < -4.2:
                    col = hi
                elif (x - c) + (y - c) > 4.6:
                    col = shade
                else:
                    col = fill
                put(cv, x, y, col)
    if kind == 'jump':
        # 向上箭头（先画深绿投影再画白色）
        arrow = [(8, 4), (9, 4), (7, 5), (8, 5), (9, 5), (10, 5),
                 (6, 6), (7, 6), (8, 6), (9, 6), (10, 6), (11, 6),
                 (5, 7), (6, 7), (7, 7), (8, 7), (9, 7), (10, 7), (11, 7), (12, 7),
                 (8, 8), (9, 8), (8, 9), (9, 9), (8, 10), (9, 10), (8, 11), (9, 11)]
        for (x, y) in arrow:
            put(cv, x, y + 1, GREEN_DEEP)
        for (x, y) in arrow:
            put(cv, x, y, WHITE)
    else:
        # 雪球：白色圆 + 蓝色底阴 + INK 描边 + 左上高光
        sc = (8.5, 8.5)
        for y in range(size):
            for x in range(size):
                d = math.hypot(x - sc[0], y - sc[1])
                if d <= 4.6:
                    if d > 3.5:
                        col = INK
                    elif (x - sc[0]) + (y - sc[1]) > 2.0:
                        col = BLUE_L
                    else:
                        col = WHITE
                    put(cv, x, y, col)
        for (x, y) in ((6, 6), (7, 6), (6, 7)):
            put(cv, x, y, WHITE)
    return cv


def upscale(cv, k=SCALE):
    h = len(cv)
    w = len(cv[0])
    im = Image.new('RGBA', (w, h))
    px = im.load()
    for y in range(h):
        for x in range(w):
            px[x, y] = cv[y][x]
    return im.resize((w * k, h * k), Image.NEAREST)


def save(img, name):
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, name)
    img.save(out)
    ensure_meta(out)
    return out


def main():
    sheet = '--sheet' in sys.argv
    outputs = {
        'keys_wasd.png': draw_keys_wasd(),
        'key_space.png': draw_space(),
        'mouse.png': draw_mouse(),
        'stick_move.png': draw_stick(aim=False),
        'stick_aim.png': draw_stick(aim=True),
        'btn_jump.png': draw_round_button('jump'),
        'btn_throw.png': draw_round_button('throw'),
    }
    for name, cv_ in outputs.items():
        im = upscale(cv_)
        p = save(im, name)
        print('wrote', os.path.relpath(p, ROOT), im.size)

    if sheet:
        tmp = os.path.join(ROOT, '.tmp')
        os.makedirs(tmp, exist_ok=True)
        ims = [(n, upscale(cv_, 2)) for n, cv_ in outputs.items()]
        W = sum(im.width + 12 for _, im in ims) + 12
        H = max(im.height for _, im in ims) + 24
        bg = Image.new('RGBA', (W, H), (226, 238, 255, 255))
        x = 12
        for _, im in ims:
            bg.alpha_composite(im, (x, 12))
            x += im.width + 12
        bg = bg.resize((W * 2, H * 2), Image.NEAREST)
        out = os.path.join(tmp, 'help_controls_sheet.png')
        bg.convert('RGB').save(out)
        print('sheet ->', out)


if __name__ == '__main__':
    main()
