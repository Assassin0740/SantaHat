#!/usr/bin/env python3
"""gen_snowball.py — 雪球贴图 SnowBall.png（192x64，三帧 64x64 图集，紧贴裁剪 10/20/34px）。

输出：assets/image/game/SnowBall.png（+ .meta 已存在则保留原 uuid，不重写）
帧位与尺寸与原图完全一致（与 SpriteCache.SnowballFrames 的切片一一对应）：
  小 10x10 @ (27, 27)   中 20x20 @ (86, 22)   大 34x34 @ (143, 15)   （图片坐标 y 自顶向下）

美术规范（与场景/角色像素画同一套光源与色板，光源左上）：
  - 左上纯白高光 W=(255,255,255)
  - 受光雪面 L=(234,244,254)   ≈ GroundPixel 的 SNOW_HI
  - 背光雪面 M=(204,226,246)   ≈ GroundPixel 的 SNOW_SHADE
  - 底部最深暗部 D=(158,194,230) ≈ GroundPixel 的 SNOW_DEEP
  - 1px 深蓝黑描边 #=(14,20,40)（与 PixelFx 描边 (12,14,24) 同族，不用纯黑硬边）
硬边无抗锯齿，运行时最近邻放大；帧内球体紧贴切片四边，保证物理碰撞直径与视觉直径一致。

用法（工程根目录）：python assets/generators/gen_snowball.py
"""
import base64
import math
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_PNG = os.path.join(ROOT, 'assets', 'image', 'game', 'SnowBall.png')
SHEET_W, SHEET_H = 192, 64

# (帧边长, 切片左上角 x, 切片左上角 y)，y 自顶向下
FRAMES = [
    (10, 27, 27),
    (20, 86, 22),
    (34, 143, 15),
]

PALETTE = {
    '.': (0, 0, 0, 0),
    '#': (14, 20, 40, 255),
    'W': (255, 255, 255, 255),
    'L': (234, 244, 254, 255),
    'M': (204, 226, 246, 255),
    'D': (158, 194, 230, 255),
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def build_ball(n):
    """在 n x n 网格内画一颗紧贴四边的雪球：1px 圆环描边 + 左上受光三段明暗。"""
    c = (n - 1) * 0.5
    r_out = c + 0.28
    inside = [[False] * n for _ in range(n)]
    for y in range(n):
        for x in range(n):
            if (x - c) ** 2 + (y - c) ** 2 <= r_out * r_out:
                inside[y][x] = True

    img = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    px = img.load()
    for y in range(n):
        for x in range(n):
            if not inside[y][x]:
                continue
            edge = False
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if nx < 0 or ny < 0 or nx >= n or ny >= n or not inside[ny][nx]:
                    edge = True
                    break
            if edge:
                px[x, y] = PALETTE['#']
                continue
            u = (x - c) / (c + 1e-6)
            v = (y - c) / (c + 1e-6)
            # 光源左上：u+v 越小越亮；整个受光/背光分界沿左上→右下对角线，形成球体体积感
            light = -(u + v) * 0.70710678
            rr = math.hypot(u, v)
            if light > 0.46:
                ch = 'W'
            elif light > -0.18:
                ch = 'L'
            elif light > -0.55 or rr < 0.72:
                ch = 'M'
            else:
                ch = 'D'
            px[x, y] = PALETTE[ch]
    return img


def main():
    sheet = Image.new('RGBA', (SHEET_W, SHEET_H), (0, 0, 0, 0))
    for n, ox, oy in FRAMES:
        sheet.paste(build_ball(n), (ox, oy))
    os.makedirs(os.path.dirname(OUT_PNG), exist_ok=True)
    sheet.save(OUT_PNG)
    ensure_meta(OUT_PNG)
    print('saved %s %dx%d' % (OUT_PNG, SHEET_W, SHEET_H))


if __name__ == '__main__':
    main()
