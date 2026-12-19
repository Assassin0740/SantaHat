#!/usr/bin/env python3
"""gen_hud.py — 局内 HUD 像素风九宫格面板 / 生命格贴图。

像素 UI 规范（见交付报告来源链接）：
  * 面板是同心三层环：深色外描边 ring0 → 斜面 ring1（左上高光 / 右下暗部）→ 平涂中心。
  * 明暗在 HSV 上取阶：outline=shade(base,-0.8)，bevelLight=shade(base,+0.25)，
    bevelDark=shade(base,-0.25)，中心 flat base。
  * 九宫格切片边距 2px：四角固定，上下边 / 左右边 / 中央分别拉伸，描边不糊。
  * 全部硬边像素、无抗锯齿；尺寸落在 8/16 基准网格上。

输出（assets/image/hud/）：
  panel_surface.png  20x20 深紫蓝面板（比分牌 / 提示条 / 榜单行）
  panel_dark.png     20x20 深蓝面板（倒计时 / 横幅 / 结算卡片）
  panel_gold.png     20x20 金色单元格（计时正常 / MVP 行）
  panel_red.png      20x20 红色单元格（比分红方 / 紧急计时）
  panel_blue.png     20x20 蓝色单元格（比分蓝方）
  hp_cell.png        16x16 已损失生命格：实心红心（描边 + 左上高光 + 右下暗部 + 内高光）
  hp_cell_empty.png  16x16 空生命格：凹陷暗槽（描边 + 反向斜面）

新图自动写同名 .meta（已存在则不动）。

用法（工程根目录）：python assets/generators/gen_hud.py
"""
import base64
import colorsys
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'hud')
BORDER = 2  # 九宫格切片边距（外描边 1px + 斜面 1px）


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def shade(c, amount):
    """在 HSV 上提亮 / 压暗，保持色相；amount>0 提亮，<0 压暗（dev.to kitsmith 公式）。"""
    r, g, b = [v / 255.0 for v in c[:3]]
    h, s, v = colorsys.rgb_to_hsv(r, g, b)
    if amount >= 0:
        s = s * (1.0 - amount * 0.5)
        v = v + (1.0 - v) * amount
    else:
        s = min(s - amount * 0.15, 1.0)
        v = v * (1.0 + amount)
    nr, ng, nb = colorsys.hsv_to_rgb(h, max(0.0, min(1.0, s)), max(0.0, min(1.0, v)))
    return (round(nr * 255), round(ng * 255), round(nb * 255))


def _bevel_color(x, y, w, h, light, dark, base):
    """ring1 斜面：左上 light，右下 dark，对角并列角回退 base。"""
    tl = min(x, y) < min(w - 1 - x, h - 1 - y)
    br = min(x, y) > min(w - 1 - x, h - 1 - y)
    if tl:
        return light
    if br:
        return dark
    return base


def _paint_panel(name, fill, rim, size=20):
    """三层环面板：ring0 外描边 rim / ring1 斜面 / 中心平涂 fill。"""
    light = shade(fill, 0.35)
    dark = shade(fill, -0.28)
    img = Image.new('RGBA', (size, size), fill + (255,))
    px = img.load()
    for y in range(size):
        for x in range(size):
            d = min(x, size - 1 - x, y, size - 1 - y)
            if d == 0:
                px[x, y] = rim + (255,)
            elif d == 1:
                px[x, y] = _bevel_color(x, y, size, size, light, dark, fill) + (255,)
            else:
                px[x, y] = fill + (255,)
    out = os.path.join(OUT_DIR, name)
    img.save(out)
    ensure_meta(out)
    print('saved %s %dx%d' % (out, size, size))


# 16x16 爱心掩码（X=像素），居中于画布
_HEART_ROWS = [
    "................",
    "..XX...XX.......",
    ".XXXX.XXXX......",
    ".XXXXXXXXXX.....",
    ".XXXXXXXXXX.....",
    ".XXXXXXXXXX.....",
    "..XXXXXXXX......",
    "...XXXXXX.......",
    "....XXXX........",
    ".....XX.........",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
]


def _heart_mask():
    mask = [[False] * 16 for _ in range(16)]
    for y, row in enumerate(_HEART_ROWS):
        for x, ch in enumerate(row):
            if ch == 'X':
                mask[y][x] = True
    return mask


def _paint_heart(name, fill, outline, recessed, highlight):
    """实心 / 空爱心。recessed=True 为凹陷暗槽（上下左右斜面反转）。"""
    mask = _heart_mask()
    if recessed:
        light, dark = shade(fill, -0.18), shade(fill, 0.12)
    else:
        light, dark = shade(fill, 0.25), shade(fill, -0.25)
    img = Image.new('RGBA', (16, 16), (0, 0, 0, 0))
    px = img.load()
    for y in range(16):
        for x in range(16):
            if not mask[y][x]:
                continue
            neighbors = (
                (x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1),
            )
            on_outline = any(
                nx < 0 or ny < 0 or nx >= 16 or ny >= 16 or not mask[ny][nx]
                for nx, ny in neighbors
            )
            if on_outline:
                px[x, y] = outline + (255,)
            else:
                px[x, y] = _bevel_color(x, y, 16, 16, light, dark, fill) + (255,)
    if highlight is not None:
        # 左上 lobe 1px 内高光（像素点，不做渐变）
        for hx, hy in highlight:
            if mask[hy][hx]:
                px[hx, hy] = (255, 224, 228, 255)
    out = os.path.join(OUT_DIR, name)
    img.save(out)
    ensure_meta(out)
    print('saved %s 16x16' % out)


if __name__ == '__main__':
    os.makedirs(OUT_DIR, exist_ok=True)
    # 深紫蓝面板：surface #1B1B3A / 描边 #3A3A6A
    _paint_panel('panel_surface.png', (27, 27, 58), (58, 58, 106))
    # 深蓝面板：#14142E / 描边 #3A3A6A
    _paint_panel('panel_dark.png', (20, 20, 46), (58, 58, 106))
    # 金色单元格：#FFD93D / 描边 #B4760A
    _paint_panel('panel_gold.png', (255, 217, 61), (180, 118, 10))
    # 红色单元格：#FF3260 / 描边 #A8143C
    _paint_panel('panel_red.png', (255, 50, 96), (168, 20, 60))
    # 蓝色单元格：#1E8AFF / 描边 #0A4ABA
    _paint_panel('panel_blue.png', (30, 138, 255), (10, 74, 186))
    # 实心红心：#FF4757 / 描边 #B8323F；内高光在左上 lobe
    _paint_heart('hp_cell.png', (255, 71, 87), (184, 50, 63), False,
                  highlight=[(3, 3), (2, 4)])
    # 空生命格：暗禁用 #2A2A4A / 描边 #3A3A6A（凹陷槽，无高光）
    _paint_heart('hp_cell_empty.png', (42, 42, 74), (58, 58, 106), True, None)
