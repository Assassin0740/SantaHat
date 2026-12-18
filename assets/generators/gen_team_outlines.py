#!/usr/bin/env python3
"""gen_team_outlines.py — 角色像素描边图集生成（蓝方蓝描边 / 红方红描边 / 本地玩家金色描边）。

原角色图集为 1472x32（46 帧，每帧 32x32），几乎每帧的脚底/侧边都紧贴 32px 帧边界，
直接原地扩 1px 描边会被裁掉。这里不改原图，而是为每张图集各生成两份描边版：
  <Name>_Blue.png  蓝方描边（1 源像素描边，颜色 #1E60FA）
  <Name>_Red.png   红方描边（1 源像素描边，颜色 #F03040）
  <Name>_Yellow.png 本地玩家描边（1 源像素描边，颜色 #FFD020，便于混战中一眼找到自己）
每帧扩展为 36x36（原 32x32 居中 + 上下左右各 2px 留白），46 帧横排 → 1656x36；
透明像素若 8 邻域内存在不透明像素则填成描边色（像素风描边，不透明像素保持不变）。
运行时按 36/32 等比放大世界尺寸，角色像素大小与站位与旧版完全一致。

用法（工程根目录）：python assets/generators/gen_team_outlines.py
脚本可重复执行（幂等）；只读取下列源图集，不会把自己的输出再当输入。
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHAR_DIR = os.path.join(ROOT, 'assets', 'image', 'character')

# 20 张角色/皮肤图集（经典 10 角色 + 10 款皮肤）
SHEETS = [
    'Lazi.png', 'Lazi_Ice.png',
    'Leizi.png', 'Leizi_Thunder.png',
    'Qiezi.png', 'Qiezi_Flame.png',
    'Taozi.png', 'Taozi_Mint.png',
    'Baitong.png', 'Baitong_Gold.png',
    'Fantuan.png', 'Fantuan_Salmon.png',
    'Mogu.png', 'Mogu_Starry.png',
    'Buding.png', 'Buding_Berry.png',
    'Denglong.png', 'Denglong_Jade.png',
    'Xueren.png', 'Xueren_Moon.png',
]

SRC_FRAME = 32
FRAMES = 46
PAD = 2
CELL = SRC_FRAME + PAD * 2   # 36
ALPHA_SOLID = 24             # 判定为不透明像素的 alpha 阈值

# 阵营描边色（RGBA）：高饱和、亮雪地与深色夜空下都压得住
OUTLINE_COLORS = {
    'Blue': (30, 96, 250, 255),
    'Red': (240, 48, 64, 255),
    'Yellow': (255, 208, 32, 255),
}


def outline_cell(src_frame, color):
    """把一帧 32x32 居中放进 36x36，并在透明外沿画 1px 像素描边。"""
    cell = Image.new('RGBA', (CELL, CELL), (0, 0, 0, 0))
    cell.paste(src_frame, (PAD, PAD))
    px = cell.load()
    solid = [[px[x, y][3] > ALPHA_SOLID for x in range(CELL)] for y in range(CELL)]
    placed = 0
    for y in range(CELL):
        for x in range(CELL):
            if solid[y][x]:
                continue
            hit = False
            for dy in (-1, 0, 1):
                ny = y + dy
                if ny < 0 or ny >= CELL:
                    continue
                for dx in (-1, 0, 1):
                    if dx == 0 and dy == 0:
                        continue
                    nx = x + dx
                    if 0 <= nx < CELL and solid[ny][nx]:
                        hit = True
                        break
                if hit:
                    break
            if hit:
                px[x, y] = color
                placed += 1
    return cell, placed


def build_outlined(src_path, color):
    src = Image.open(src_path).convert('RGBA')
    w, h = src.size
    assert w == SRC_FRAME * FRAMES and h == SRC_FRAME, (src_path, src.size)
    out = Image.new('RGBA', (CELL * FRAMES, CELL), (0, 0, 0, 0))
    outlined_px = 0
    for f in range(FRAMES):
        frame = src.crop((f * SRC_FRAME, 0, (f + 1) * SRC_FRAME, SRC_FRAME))
        cell, placed = outline_cell(frame, color)
        outlined_px += placed
        out.paste(cell, (f * CELL, 0))
    return out, outlined_px


def main():
    for name in SHEETS:
        src_path = os.path.join(CHAR_DIR, name)
        assert os.path.exists(src_path), src_path
        stem = os.path.splitext(name)[0]
        for suffix, color in OUTLINE_COLORS.items():
            out, n = build_outlined(src_path, color)
            dst = os.path.join(CHAR_DIR, '%s_%s.png' % (stem, suffix))
            out.save(dst)
            print('[outline] %s -> %s (%dx%d, outline px=%d)'
                  % (name, os.path.basename(dst), out.size[0], out.size[1], n))


if __name__ == '__main__':
    main()
