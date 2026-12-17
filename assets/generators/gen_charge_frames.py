#!/usr/bin/env python3
"""gen_charge_frames.py — 蓄力/搓雪球帧（第 22/23/24 帧，Set 动画）的像素脚部重绘。

背景：角色贴图集 1472x32（46 帧，每帧 32x32）。第 22~24 帧原本只有表情变化、双脚完全不动，
蓄力搓雪球时看起来像站桩。这里把三帧改成「左脚踩地右脚抬起 → 双脚踩实 → 右脚踩地左脚抬起」
的循环踏步，并把裙摆/脚部轮廓沿用各自图集的原配色（经典/换色皮肤各自取色，不串色）。

用法（工程根目录）：python assets/generators/gen_charge_frames.py
脚本可重复执行（幂等）。
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHAR_DIR = os.path.join(ROOT, 'assets', 'image', 'character')

SHEETS = [
    'Lazi.png', 'Lazi_Ice.png',
    'Leizi.png', 'Leizi_Thunder.png',
    'Qiezi.png', 'Qiezi_Flame.png',
    'Taozi.png', 'Taozi_Mint.png',
]

FRAME = 32
LEG_TOP = 28          # 脚只允许画在 y>=28（y=28 是身体底边轮廓，不动）
LEG_LEFT = 5
LEG_RIGHT = 27


def sample_palette(frame):
    """从原脚部像素取轮廓/主色/高光色（各皮肤配色不同）。"""
    outline = frame.getpixel((10, 29))
    fill = frame.getpixel((11, 29))
    hl = frame.getpixel((12, 29))
    if hl == fill:
        r, g, b, a = fill
        hl = (min(255, r + 28), min(255, g + 28), min(255, b + 28), a)
    return outline, fill, hl


def clear_legs(frame):
    px = frame.load()
    for y in range(LEG_TOP + 1, FRAME):          # y=29..31
        for x in range(LEG_LEFT, LEG_RIGHT + 1):
            px[x, y] = (0, 0, 0, 0)


def put(px, x, y, col):
    if 0 <= x < FRAME and 0 <= y < FRAME:
        px[x, y] = col


def draw_boot(px, x0, y0, pal, raised=False):
    """画一只 5 像素宽的靴子：x0 为最左轮廓列，y0 为靴口起始行。"""
    outline, fill, hl = pal
    # 第 1 行：两侧轮廓 + 填充/高光
    put(px, x0 + 1, y0, outline)
    put(px, x0 + 2, y0, fill)
    put(px, x0 + 3, y0, hl)
    put(px, x0 + 4, y0, outline)
    # 第 2 行：整只靴面
    put(px, x0, y0 + 1, outline)
    put(px, x0 + 1, y0 + 1, fill)
    put(px, x0 + 2, y0 + 1, fill)
    put(px, x0 + 3, y0 + 1, fill)
    put(px, x0 + 4, y0 + 1, outline)
    if not raised:
        # 第 3 行：实心鞋底（落地的脚才有这一行）
        for i in range(4):
            put(px, x0 + i, y0 + 2, outline)


def redraw_sheet(path):
    im = Image.open(path).convert('RGBA')
    w, h = im.size
    assert w == FRAME * 46 and h == FRAME, (path, im.size)

    # 三帧脚部姿态（x0 为靴子最左轮廓列；raised=True 时有 1 行悬空）
    poses = {
        22: [  # 左脚外跨踩实，右脚抬起
            dict(x0=7, y0=29, raised=False, left=True),
            dict(x0=20, y0=29, raised=True, left=False),
        ],
        23: [  # 双脚外跨踩实（踏步中段）
            dict(x0=8, y0=29, raised=False, left=True),
            dict(x0=20, y0=29, raised=False, left=False),
        ],
        24: [  # 右脚外跨踩实，左脚抬起
            dict(x0=8, y0=29, raised=True, left=True),
            dict(x0=21, y0=29, raised=False, left=False),
        ],
    }

    for fi, boots in poses.items():
        x0 = fi * FRAME
        frame = im.crop((x0, 0, x0 + FRAME, FRAME))
        pal = sample_palette(frame)
        clear_legs(frame)
        px = frame.load()
        for b in boots:
            draw_boot(px, b['x0'], b['y0'], pal, raised=b['raised'])
        im.paste(frame, (x0, 0))

    im.save(path)
    print('updated', path)


def main():
    for name in SHEETS:
        redraw_sheet(os.path.join(CHAR_DIR, name))


if __name__ == '__main__':
    main()
