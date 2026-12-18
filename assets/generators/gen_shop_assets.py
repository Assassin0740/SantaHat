#!/usr/bin/env python3
"""gen_shop_assets.py — 商店/转盘像素素材。

输出（assets/image/ui/）：
  diamond.png         64x64 像素蓝钻（16x16 逻辑像素 ×4 最近邻放大）
  wheel.png           512x512 像素幸运转盘（128x128 逻辑像素 ×4），8 扇区颜色对应 Settings.Wheel.Prizes
  wheel_pointer.png   64x96  像素金红指针（16x24 逻辑像素 ×4，箭头朝下，固定在转盘正上方）
所有图硬边像素、无抗锯齿；新图自动写 .meta。
用法（工程根目录）：python assets/generators/gen_shop_assets.py
"""
import base64
import math
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'ui')


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def save_pixel(img, name, scale=4):
    big = img.resize((img.size[0] * scale, img.size[1] * scale), Image.NEAREST)
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, name)
    big.save(path)
    ensure_meta(path)
    print('saved %s %dx%d' % (path, big.size[0], big.size[1]))


def paste_ascii(img, rows, palette, ox=0, oy=0):
    px = img.load()
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch == '.' or ch == ' ':
                continue
            if ch not in palette:
                raise ValueError('bad pixel char %r' % ch)
            xx, yy = ox + x, oy + y
            if 0 <= xx < img.size[0] and 0 <= yy < img.size[1]:
                px[xx, yy] = palette[ch]


# ----------------------------------------------------------------------------
# 钻石 16x16
# ----------------------------------------------------------------------------
def build_diamond():
    pal = {
        '#': (18, 46, 104, 255),      # 深蓝描边
        'W': (255, 255, 255, 255),    # 高光白
        'L': (196, 246, 255, 255),    # 亮青
        'C': (110, 224, 255, 255),    # 青蓝主色
        'B': (56, 156, 246, 255),     # 蓝面
        'D': (34, 96, 200, 255),      # 暗蓝面
        'S': (20, 56, 140, 255),      # 底边深蓝
    }
    rows = [
        '.....####.....',
        '...##WWLL##...',
        '..#WWLLLLCC#..',
        '.#WLLLLCCCCB#.',
        '#WLLCCCCCCBBB#',
        '#WWCCCCBBBBBD#',
        '.#WCCBBBBBBD#.',
        '.#CCBBBBBBBD#.',
        '..#CBBBBBDD#..',
        '..#BBBBBDDD#..',
        '...#BBBDDD#...',
        '...#BBDDDD#...',
        '....#BDDD#....',
        '.....#DD#.....',
        '......##......',
        '..............',
    ]
    img = Image.new('RGBA', (16, 16), (0, 0, 0, 0))
    paste_ascii(img, rows, pal)
    # 一点闪烁亮点
    px = img.load()
    px[4, 4] = (255, 255, 255, 255)
    px[13, 2] = (255, 255, 255, 255)
    px[12, 3] = (255, 255, 255, 255)
    px[2, 5] = (255, 255, 255, 255)
    save_pixel(img, 'diamond.png')


# ----------------------------------------------------------------------------
# 转盘 128x128（8 扇区，自正上方起顺时针）
# ----------------------------------------------------------------------------
# 与 Settings.Wheel.Prizes 一一对应（顺序必须一致）
SECTOR_COLORS = [
    (255, 205, 80),    # 0 30 金币
    (110, 228, 255),   # 1 1 钻石
    (255, 172, 62),    # 2 60 金币
    (255, 132, 200),   # 3 角色皮肤
    (255, 226, 112),   # 4 20 金币
    (132, 198, 255),   # 5 3 钻石
    (255, 150, 48),    # 6 80 金币
    (180, 156, 255),   # 7 5 钻石
]
SECTOR_KINDS = ['coin', 'gem', 'coin', 'gift', 'coin', 'gem', 'coin', 'gem']


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c)


def build_wheel():
    N = 128
    img = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    px = img.load()
    cx = cy = (N - 1) * 0.5
    R = 58.0
    for y in range(N):
        for x in range(N):
            dx, dy = x - cx, y - cy
            d = math.hypot(dx, dy)
            if d > R + 4:
                continue
            if d > R:
                # 外圈金色粗像素描边 + 深色描边外沿
                if d > R + 3:
                    col = (24, 40, 96, 255)
                elif d > R + 1:
                    col = (255, 226, 120, 255) if (x + y) % 2 == 0 else (255, 190, 48, 255)
                else:
                    col = (206, 132, 20, 255)
                px[x, y] = col
                continue
            # 角度：0 = 正上方，顺时针 0..360
            ang = math.degrees(math.atan2(dx, -dy)) % 360.0
            seg = int(ang // 45.0) % 8
            local = ang - seg * 45.0
            base = SECTOR_COLORS[seg]
            # 扇区内轻微像素明暗：边缘深、中间亮，外圈更深
            if d > R - 8:
                col = shade(base, 0.78)
            elif local < 2.6 or local > 42.4:
                col = shade(base, 0.86)
            elif d < 20:
                col = shade(base, 0.92)
            else:
                col = base
            # 交错棋盘像素纹（经典像素风质感）
            if d > 22 and (x + y) % 2 == 0:
                col = shade(col, 1.06)
            px[x, y] = tuple(int(max(0, min(255, v))) for v in col) + (255,)

            # 分隔线（深金 2px）
            if local < 1.6 and d > 16:
                px[x, y] = (120, 78, 28, 255)

    # 每个扇区中心放像素图标（不旋转，保持像素画直立）
    def icon(kind, ox, oy, base):
        dark = (30, 40, 90, 255)
        if kind == 'coin':
            for y in range(-6, 7):
                for x in range(-6, 7):
                    if x * x + y * y <= 34:
                        c = (255, 240, 150, 255)
                        if x * x + y * y > 22:
                            c = (214, 132, 20, 255)
                        elif x + y > 3:
                            c = (255, 186, 48, 255)
                        px[ox + x, oy + y] = c
            for x in range(-2, 3):
                px[ox + x, oy - 3] = (255, 255, 230, 255)
                px[ox + x, oy + 2] = (176, 96, 8, 255)
            px[ox, oy - 4] = (255, 255, 230, 255)
            px[ox, oy + 3] = (176, 96, 8, 255)
        elif kind == 'gem':
            rows = [
                '..DDDD..',
                '.DWLLCD.',
                'DWCCCCBD',
                'DCCBBBDD',
                '.DBBDD.',
                '..DDD..',
            ]
            pal = {
                'D': dark, 'W': (255, 255, 255, 255), 'L': (200, 248, 255, 255),
                'C': (110, 224, 255, 255), 'B': (52, 150, 248, 255),
            }
            paste_ascii(img, rows, pal, ox - 3, oy - 3)
        else:  # gift / 皮肤
            for y in range(-5, 6):
                for x in range(-6, 7):
                    px[ox + x, oy + y] = (255, 246, 252, 255)
            for y in range(-5, 6):
                px[ox - 6, oy + y] = dark
                px[ox + 6, oy + y] = dark
            for x in range(-6, 7):
                px[ox + x, oy - 5] = dark
                px[ox + x, oy + 5] = dark
            for y in range(-5, 6):
                px[ox, oy + y] = (255, 64, 140, 255)
                px[ox + 1, oy + y] = (255, 64, 140, 255)
            for x in range(-6, 7):
                px[ox + x, oy - 1] = (255, 64, 140, 255)
            # 蝴蝶结
            for x in (-3, -2, 2, 3):
                px[ox + x, oy - 4] = (255, 214, 80, 255)
                px[ox + x, oy - 3] = (255, 214, 80, 255)
            px[ox, oy - 4] = (255, 240, 180, 255)
            # 可爱小星
            px[ox - 3, oy + 2] = (255, 226, 110, 255)
            px[ox + 3, oy + 2] = (255, 226, 110, 255)
            px[ox + 3, oy + 1] = (255, 226, 110, 255)

    for seg in range(8):
        ang = math.radians(seg * 45.0 + 22.5)
        r = 36.0
        ix = int(round(cx + math.sin(ang) * r))
        iy = int(round(cy - math.cos(ang) * r))
        icon(SECTOR_KINDS[seg], ix, iy, SECTOR_COLORS[seg])

    # 中心轴：金色圆盘 + 白色高光
    for y in range(N):
        for x in range(N):
            d = math.hypot(x - cx, y - cy)
            if d <= 13:
                if d > 11:
                    px[x, y] = (120, 78, 28, 255)
                elif d > 9:
                    px[x, y] = (255, 214, 96, 255)
                elif d > 6:
                    px[x, y] = (255, 246, 196, 255)
                else:
                    px[x, y] = (255, 184, 48, 255)
    # 轴心高光
    for yy in range(int(cy) - 6, int(cy) - 2):
        for xx in range(int(cx) - 5, int(cx) - 1):
            px[xx, yy] = (255, 255, 240, 255)

    save_pixel(img, 'wheel.png')


# ----------------------------------------------------------------------------
# 指针 16x24（箭头朝下）
# ----------------------------------------------------------------------------
def build_pointer():
    pal = {
        '#': (22, 30, 76, 255),
        'R': (255, 72, 96, 255),
        'r': (204, 38, 66, 255),
        'W': (255, 255, 255, 255),
        'Y': (255, 214, 96, 255),
        'y': (224, 152, 24, 255),
    }
    rows = [
        '......##......',
        '.....####.....',
        '....#YYYY#....',
        '...#YWWYYY#...',
        '...#YWRRYY#...',
        '..#YWRRRRYY#..',
        '..#WRRRRRRY#..',
        '..#RRRRRRrr#..',
        '..#RRRRRRrr#..',
        '..#RRRRRrrr#..',
        '..#RRRRRrrr#..',
        '..#RRRRRrrr#..',
        '..#RRRRrrrr#..',
        '...#RRRrrr#...',
        '...#RRRrrr#...',
        '...#RRrrrr#...',
        '....#Rrrr#....',
        '....#Rrrr#....',
        '.....#rr#.....',
        '.....#rr#.....',
        '......##......',
        '..............',
        '..............',
        '..............',
    ]
    img = Image.new('RGBA', (16, 24), (0, 0, 0, 0))
    paste_ascii(img, rows, pal)
    save_pixel(img, 'wheel_pointer.png')


def main():
    build_diamond()
    build_wheel()
    build_pointer()


if __name__ == '__main__':
    main()
