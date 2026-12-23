#!/usr/bin/env python3
"""gen_char_detail.py — 角色像素细节与明暗层次增强（对 32x32x46 帧图集逐帧后处理）。

在不改变动画轮廓/帧对齐/碰撞的前提下，为每个角色帧补充：
  1. 眼睛高光：黑色大眼内部加 2px 白色高光 + 1px 冷色反光，眼神更灵动；
  2. 腮红：眼睛两侧下缘的柔和粉晕（与肤色混合，不突兀）；
  3. 体积明暗：受光面（左上内缘）提亮、背光面（右下内缘）压暗，下摆加棋盘抖动暗纹；
  4. 像素雪点：轮廓内右上各撒 1~2 颗冷白高光点。
只处理基础角色图集（1472x32）；描边版（_Blue/_Red/_Yellow，1656x36）由
gen_team_outlines.py 基于本脚本结果重新生成。可重复执行（每次基于当前图重新计算，
使用原图备份文件 .bak 保证幂等：若备份存在则先恢复再处理）。

用法（工程根目录）：python assets/generators/gen_char_detail.py
"""
import os
import shutil
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHAR_DIR = os.path.join(ROOT, 'assets', 'image', 'character')
BACKUP_DIR = os.path.join(ROOT, '.tmp', 'char_base_backup')
FRAME = 32
FRAMES = 46

# 19 张基础角色/皮肤图集（32x32/帧）
SHEETS = [
    'Lazi.png', 'Lazi_Ice.png',
    'Leizi.png', 'Leizi_Thunder.png',
    'Qiezi.png', 'Qiezi_Flame.png',
    'Taozi.png', 'Taozi_Mint.png',
    'Baitong.png', 'Baitong_Gold.png',
    'Fantuan.png', 'Fantuan_Salmon.png',
    'Mogu.png', 'Mogu_Starry.png',
    'Buding.png', 'Buding_Berry.png',
    'Denglong.png',
    'Xueren.png', 'Xueren_Moon.png',
]


def clamp(v):
    return 0 if v < 0 else (255 if v > 255 else int(v))


def blend(c, target, k):
    return (clamp(c[0] + (target[0] - c[0]) * k),
            clamp(c[1] + (target[1] - c[1]) * k),
            clamp(c[2] + (target[2] - c[2]) * k), 255)


def lum(c):
    return c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11


def is_dark(c):
    return max(c[0], c[1], c[2]) < 78


def enhance_frame(fr):
    px = fr.load()
    W = H = FRAME
    # \u4e0d\u900f\u660e\u906e\u7f69
    op = [[px[x, y][3] > 24 for x in range(W)] for y in range(H)]
    body = [[(1 <= x < W - 1 and 1 <= y < H - 1) and op[y][x] and op[y - 1][x] and op[y + 1][x]
             and op[y][x - 1] and op[y][x + 1]
             for x in range(W)] for y in range(H)]

    # 1) \u773c\u775b\uff1a\u5185\u90e8\u8fd1\u9ed1\u8054\u901a\u5757\uff08\u6700\u5927\u4e14\u9762\u79ef>=8\uff09
    seen = [[False] * W for _ in range(H)]
    comps = []
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if not body[y][x] or seen[y][x] or not is_dark(px[x, y]):
                continue
            stack = [(x, y)]
            seen[y][x] = True
            comp = []
            while stack:
                cx, cy = stack.pop()
                comp.append((cx, cy))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 1 <= nx < W - 1 and 1 <= ny < H - 1 and not seen[ny][nx] \
                            and body[ny][nx] and is_dark(px[nx, ny]):
                        seen[ny][nx] = True
                        stack.append((nx, ny))
            if len(comp) >= 8:
                comps.append(comp)
    comps.sort(key=len, reverse=True)

    # 2) \u5148\u505a\u4f53\u79ef\u660e\u6697\uff08\u4e0d\u78b0\u773c\u775b/\u63cf\u8fb9\uff09
    eye_set = set()
    for comp in comps[:1]:
        eye_set.update(comp)
    for y in range(H):
        for x in range(W):
            if not body[y][x] or (x, y) in eye_set:
                continue
            c = px[x, y]
            if c[3] <= 24 or is_dark(c) or max(c[0], c[1], c[2]) < 40:
                continue
            if c[0] > 240 and c[1] > 240 and c[2] > 240:
                continue  # \u4fdd\u7559\u5df2\u6709\u767d\u9ad8\u5149
            # \u53d7\u5149/\u80cc\u5149\u5185\u7f18
            top_lit = (not op[y - 1][x]) or (not op[y][x - 1])
            bot_shade = (not op[y + 1][x]) or (not op[y][x + 1])
            if top_lit and not bot_shade and lum(c) < 225:
                px[x, y] = blend(c, (255, 255, 255), 0.12)
            elif bot_shade and not top_lit and lum(c) > 55:
                px[x, y] = blend(c, (25, 30, 66), 0.14)
            elif (x + y) % 2 == 0 and y > 16 and lum(c) > 70:
                px[x, y] = blend(c, (24, 30, 66), 0.07)

    # 3) \u773c\u775b\u9ad8\u5149 + \u53cd\u5149
    for comp in comps[:1]:
        xs = [p[0] for p in comp]
        ys = [p[1] for p in comp]
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        ew, eh = x1 - x0 + 1, y1 - y0 + 1
        # \u9009\u773c\u5185\u5de6\u4e0a\u6700\u9760\u5185\u7684\u50cf\u7d20\u4f5c\u9ad8\u5149\u951a\u70b9
        cands = sorted(comp, key=lambda p: (p[0] - x0) + (p[1] - y0))
        hx, hy = None, None
        for (cx, cy) in cands:
            if (cx + 1, cy) in eye_set and (cx, cy + 1) in eye_set and (cx + 1, cy + 1) in eye_set:
                hx, hy = cx, cy
                break
        if hx is None:
            hx, hy = cands[0]
        # 2x2 \u767d\u9ad8\u5149 + \u4e00\u70b9\u51b7\u84dd\u53cd\u5149
        for (dx, dy), col in (((0, 0), (255, 255, 255)), ((1, 0), (226, 240, 255)),
                              ((0, 1), (200, 226, 255)), ((1, 1), (150, 190, 244))):
            tx, ty = hx + dx, hy + dy
            if tx < W and ty < H:
                px[tx, ty] = (col[0], col[1], col[2], 255)
        # \u53f3\u4e0b\u5c0f\u53cd\u5149\u70b9
        rx, ry = x0 + max(1, ew - 2), y0 + max(1, eh - 2)
        if (rx, ry) in eye_set:
            px[rx, ry] = (96, 132, 208, 255)

    # 4) \u816e\u7ea2\uff1a\u773c\u775b\u4e24\u4fa7\u4e0b\u7f18\u7684\u808c\u80a4\u50cf\u7d20\u6df7\u5165\u7c89\u6655
    if comps:
        comp = comps[0]
        xs = [p[0] for p in comp]
        ys = [p[1] for p in comp]
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        ecx = (x0 + x1) * 0.5
        ecy = (y0 + y1) * 0.5
        ey_h = y1 - y0 + 1
        for side in (-1, 1):
            gx = int(round(ecx + side * (max(2, (x1 - x0) // 2) + 2)))
            gy = int(round(ecy + ey_h * 0.35))
            placed = 0
            for rad in range(0, 3):
                for dy in range(-rad, rad + 1):
                    for dx in range(-rad, rad + 1):
                        if placed >= 2:
                            break
                        tx, ty = gx + dx, gy + dy
                        if not (1 <= tx < W - 1 and 1 <= ty < H - 1):
                            continue
                        if not body[ty][tx] or (tx, ty) in eye_set:
                            continue
                        c = px[tx, ty]
                        if c[3] <= 24 or is_dark(c) or (c[0] > 240 and c[1] > 240 and c[2] > 240):
                            continue
                        # \u53ea\u7ed9\u201c\u80a4\u8272/\u4f53\u8272\u201d\u4e0a\u816e\u7ea2\uff1a\u907f\u5f00\u7eff\u53f6/\u5e3d\u5b50\u7b49\u9970\u54c1\u8272
                        if c[1] > c[0] + 25 or c[2] > c[0] + 40:
                            continue
                        px[tx, ty] = blend(c, (255, 128, 148), 0.42 if placed == 0 else 0.3)
                        placed += 1


def process_sheet(name):
    os.makedirs(BACKUP_DIR, exist_ok=True)
    dst = os.path.join(CHAR_DIR, name)
    bak = os.path.join(BACKUP_DIR, name)
    if not os.path.exists(bak):
        shutil.copy2(dst, bak)
    src = Image.open(bak).convert('RGBA')
    if src.size != (FRAME * FRAMES, FRAME):
        print('skip unexpected size', name, src.size)
        return
    out = src.copy()
    for i in range(FRAMES):
        fr = src.crop((i * FRAME, 0, (i + 1) * FRAME, FRAME))
        enhance_frame(fr)
        out.paste(fr, (i * FRAME, 0))
    out.save(dst)
    print('enhanced', name)


def main():
    for nm in SHEETS:
        process_sheet(nm)


if __name__ == '__main__':
    main()
