# -*- coding: utf-8 -*-
"""
gen_bases.py — 双方基地（冰屋）像素画生成器

输出：
  assets/image/game/BlueBase.png   120x62
  assets/image/game/RedBase.png    120x62

约定（不要随意改，改了要同步 View.DrawBases 的门洞光斑偏移）：
  * 画布 120x62，世界尺寸仍是 240/45 x 124/45，所以每个美术像素 = 2/45 世界单位，
    与角色图集（32px 帧 → 64/45）同一像素密度；原先 60x31 是 4/45，比角色粗一倍，看着像贴上去的。
  * 门洞中心仍在「贴图中心向场内 8px、向下 19px」= 世界偏移 (±0.36, -0.84)，代码不用改。
  * 蓝方门偏右（dir=+1，基地在地图左侧，门朝场内），红方门偏左。
  * 只写 PNG，不动 .meta（uuid 保持不变）。

用法（工程根目录）：
  $env:PYTHONPATH="<workspace>\\pydeps"; py -3 assets/generators/gen_bases.py
"""
import math
import os

from PIL import Image

W, H = 120, 62
CX = 60
GROUND_Y = H - 1
DOME_RX, DOME_RY = 57.0, 50.0
DOME_CY = 62.0

OUTLINE = (22, 30, 54)

# 砖块配色：base / light / dark / mortar
PALETTES = {
    "blue": {
        "brick": (170, 206, 236),
        "light": (218, 240, 252),
        "dark": (120, 162, 204),
        "mortar": (84, 120, 166),
        "flag": (58, 132, 240),
        "flag_dark": (32, 86, 186),
        "trim": (96, 150, 210),
    },
    "red": {
        "brick": (226, 122, 112),
        "light": (250, 178, 160),
        "dark": (178, 80, 82),
        "mortar": (128, 54, 62),
        "flag": (240, 72, 68),
        "flag_dark": (176, 38, 48),
        "trim": (198, 96, 96),
    },
}

SNOW = (248, 252, 255)
SNOW_SHADE = (204, 226, 246)
SNOW_DEEP = (160, 196, 230)

WOOD = (132, 86, 52)
WOOD_DARK = (88, 54, 34)
WARM_TOP = (168, 78, 30)
WARM_BOTTOM = (255, 206, 116)
WINDOW_FRAME = (70, 48, 40)


def dome_top(x):
    dx = (x - CX) / DOME_RX
    if abs(dx) >= 1.0:
        return None
    return DOME_CY - DOME_RY * math.sqrt(1.0 - dx * dx)


def inside_dome(x, y):
    if y > GROUND_Y:
        return False
    t = dome_top(x)
    return t is not None and y >= t


def brick_color(pal, x, y):
    row = y // 9
    off = (row % 2) * 9
    bx = (x + off) % 18
    by = y % 9
    if by == 0 or bx == 0:
        return pal["mortar"]
    if by == 1:
        base = pal["light"]
    elif by == 8:
        base = pal["dark"]
    else:
        base = pal["brick"]
    # 光从左上打：越靠右下越沉，穹顶自上而下也略微压暗
    f = max(0.0, min(1.0, (y - 12) / 50.0)) * 0.6 + max(0.0, min(1.0, (x - CX) / 60.0)) * 0.4
    if by == 1:
        f *= 0.5
    return tuple(int(base[i] * (1.0 - 0.20 * f) + pal["dark"][i] * 0.20 * f) for i in range(3))


def snow_bottom(x):
    t = dome_top(x)
    if t is None:
        return None
    dx = abs(x - CX) / DOME_RX
    thick = 8.5 - 5.5 * (dx ** 1.4)
    scallop = 1.4 * math.sin(x * 0.85) + 0.9 * math.sin(x * 0.31 + 1.3)
    return t + thick + scallop


def build(name):
    pal = PALETTES[name]
    dirn = 1 if name == "blue" else -1
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()

    # 1) 穹顶砖墙
    for y in range(H):
        for x in range(W):
            if inside_dome(x, y):
                px[x, y] = brick_color(pal, x, y) + (255,)

    # 2) 屋顶积雪 + 冰凌
    for x in range(W):
        t = dome_top(x)
        if t is None:
            continue
        sb = snow_bottom(x)
        if sb is None:
            continue
        top = int(math.ceil(t))
        bot = int(math.floor(sb))
        for y in range(top, min(bot, GROUND_Y) + 1):
            if y >= H:
                continue
            if y >= bot - 1:
                c = SNOW_SHADE
            elif y <= top + 1:
                c = SNOW
            else:
                c = SNOW
            px[x, y] = c + (255,)
        # 冰凌：每隔一段垂一根
        if x % 9 == 4 and bot + 4 < H:
            length = 3 + (x * 7) % 4
            for i in range(length):
                yy = bot + 1 + i
                if yy >= H:
                    break
                if i < length - 1:
                    px[x, yy] = SNOW + (255,)
                else:
                    px[x, yy] = SNOW_SHADE + (255,)

    # 3) 门洞：实木门框 + 屋内暖光（中心 = 贴图中心向场内 8px、向下 19px）
    door_cx = CX + dirn * 8
    door_top = 40
    door_r = 8
    for y in range(door_top, GROUND_Y + 1):
        for x in range(door_cx - door_r - 3, door_cx + door_r + 4):
            if x < 0 or x >= W:
                continue
            if y >= door_top + door_r:
                d = abs(x - door_cx)
            else:
                dy = (door_top + door_r) - y
                d = math.sqrt(dy * dy + (x - door_cx) ** 2)
            if d <= door_r - 1:
                k = (y - door_top) / float(GROUND_Y - door_top)
                c = tuple(int(WARM_TOP[i] * (1 - k) + WARM_BOTTOM[i] * k) for i in range(3))
                px[x, y] = c + (255,)
            elif d <= door_r:
                px[x, y] = WOOD + (255,)
            elif d <= door_r + 1:
                px[x, y] = WOOD_DARK + (255,)

    # 4) 小窗：暖光 + 木框（不做十字窗棂，避免看起来像木箱）
    for wx in (CX - 30, CX + 30):
        wy = 31
        for y in range(wy, wy + 8):
            for x in range(wx - 3, wx + 4):
                if x < 0 or x >= W or y >= H:
                    continue
                if abs(x - wx) == 3 or y in (wy, wy + 7):
                    px[x, y] = WINDOW_FRAME + (255,)
                else:
                    k = (y - wy) / 7.0
                    c = tuple(int(WARM_TOP[i] * (1 - k) + WARM_BOTTOM[i] * k) for i in range(3))
                    px[x, y] = c + (255,)

    # 5) 阵营旗：屋顶正中一根旗杆 + 三角旗（朝场内）
    pole_x = CX
    pole_bottom = int(math.ceil(dome_top(pole_x)))
    for y in range(max(0, pole_bottom - 12), pole_bottom + 1):
        for x in (pole_x, pole_x + 1):
            if 0 <= x < W:
                px[x, y] = WOOD_DARK + (255,)
    flag_top = max(0, pole_bottom - 12)
    for i in range(7):
        for j in range(13):
            x = pole_x + (2 + j) * dirn
            y = flag_top + i
            if not (0 <= x < W and 0 <= y < H):
                continue
            # 三角旗：越靠外越窄
            if j <= 12 - abs(i - 3) * 2:
                px[x, y] = (pal["flag"] if (i % 3 != 0) else pal["flag_dark"]) + (255,)

    # 6) 墙脚积雪：把冰屋和地面接起来（整条实心雪堆，只铺在穹顶宽度内，不做抖动）
    for x in range(3, W - 3):
        top = 55 + int(1.5 + 1.5 * math.sin(x * 0.37) + 1.0 * math.sin(x * 0.11 + 0.7))
        for y in range(top, GROUND_Y + 1):
            if y >= H:
                continue
            if y == top:
                px[x, y] = SNOW + (255,)
            elif y >= GROUND_Y - 1:
                px[x, y] = SNOW_DEEP + (255,)
            else:
                px[x, y] = SNOW_SHADE + (255,)

    # 7) 外描边：与角色一致的深色描边
    solid = [[px[x, y][3] > 0 for x in range(W)] for y in range(H)]
    for y in range(H):
        for x in range(W):
            if not solid[y][x]:
                continue
            edge = False
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if nx < 0 or nx >= W or ny < 0 or ny >= H or not solid[ny][nx]:
                    edge = True
                    break
            if edge:
                px[x, y] = OUTLINE + (255,)

    return img


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "image", "game")
    os.makedirs(out_dir, exist_ok=True)
    made = []
    for name, fname in (("blue", "BlueBase.png"), ("red", "RedBase.png")):
        img = build(name)
        path = os.path.join(out_dir, fname)
        img.save(path)
        made.append(path)

    # 预览：6 倍最近邻放大，方便肉眼比对（落在工程根的 .tmp/）
    prev_dir = os.path.normpath(os.path.join(root, "..", ".tmp"))
    os.makedirs(prev_dir, exist_ok=True)
    sheet = Image.new("RGBA", (W * 6 * 2 + 30, H * 6 + 20), (120, 150, 190, 255))
    for i, name in enumerate(("blue", "red")):
        im = build(name).resize((W * 6, H * 6), Image.NEAREST)
        sheet.paste(im, (10 + i * (W * 6 + 10), 10), im)
    sheet_path = os.path.join(prev_dir, "bases_after.png")
    sheet.save(sheet_path)
    for p in made + [sheet_path]:
        print("written:", p)


if __name__ == "__main__":
    main()
