#!/usr/bin/env python3
"""gen_hud.py — 局内 HUD 的 PixelForge 像素风九宫格面板贴图。

输出（assets/image/hud/）：
  panel_surface.png  20x20 深紫蓝面板（比分牌 / 提示条 / 榜单行），2px 靛蓝描边
  panel_dark.png     20x20 深蓝面板（倒计时 / 横幅 / 结算卡片），2px 靛蓝描边
  panel_gold.png     20x20 金色单元格（计时正常 / MVP 行），2px 深金描边
  panel_red.png      20x20 红色单元格（比分红方 / 紧急计时），2px 深红描边
  panel_blue.png     20x20 蓝色单元格（比分蓝方），2px 深蓝描边
  hp_cell.png        16x16 已扣血格（亮红 + 深红描边）
  hp_cell_empty.png  16x16 空血格（暗禁用色 + 靛蓝描边）

全部硬边像素、无抗锯齿；九宫格切片边距 2px。新图自动写同名 .meta（已存在则不动）。

用法（工程根目录）：python assets/generators/gen_hud.py
"""
import base64
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'hud')
BORDER = 2


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def _paint(name, fill, rim, size):
    """画一张 size×size 的九宫格底图：中央平涂 fill，四周 2px 描边 rim。"""
    img = Image.new('RGBA', (size, size), fill + (255,))
    px = img.load()
    b = BORDER
    for y in range(size):
        for x in range(size):
            if x < b or x >= size - b or y < b or y >= size - b:
                px[x, y] = rim + (255,)
    out = os.path.join(OUT_DIR, name)
    img.save(out)
    ensure_meta(out)
    print('saved %s %dx%d' % (out, size, size))


def panel(name, fill, rim):
    _paint(name, fill, rim, size=20)


def cell(name, fill, rim):
    _paint(name, fill, rim, size=16)


if __name__ == '__main__':
    os.makedirs(OUT_DIR, exist_ok=True)
    # 深紫蓝面板：surface #1B1B3A / 描边 #3A3A6A
    panel('panel_surface.png', (27, 27, 58), (58, 58, 106))
    # 深蓝面板：#14142E / 描边 #3A3A6A
    panel('panel_dark.png', (20, 20, 46), (58, 58, 106))
    # 金色单元格：#FFD93D / 描边 #B4760A
    panel('panel_gold.png', (255, 217, 61), (180, 118, 10))
    # 红色单元格：#FF3260 / 描边 #A8143C
    panel('panel_red.png', (255, 50, 96), (168, 20, 60))
    # 蓝色单元格：#1E8AFF / 描边 #0A4ABA
    panel('panel_blue.png', (30, 138, 255), (10, 74, 186))
    # 血格：亮红 #FF4757 / 深红描边 #B8323F
    cell('hp_cell.png', (255, 71, 87), (184, 50, 63))
    # 空血格：暗禁用 #2A2A4A / 描边 #3A3A6A
    cell('hp_cell_empty.png', (42, 42, 74), (58, 58, 106))
