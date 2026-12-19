# -*- coding: utf-8 -*-
"""
gen_bases.py — 双方基地（雪屋）像素画生成器

输出：
  assets/image/game/BlueBase.png    120x62
  assets/image/game/RedBase.png      120x62
  assets/image/game/BaseSkirt.png   140x18（前景压雪雪条，运行时画在基地前面）

约定（不要随意改，改了要同步 View.DrawBases 的门洞光斑偏移）：
  * 画布 120x62，世界尺寸仍是 240/45 x 124/45，每个美术像素 = 2/45 世界单位，
    与角色图集（32px 帧 → 64/45）同一像素密度。
  * 门洞中心仍在「贴图中心向场内 8px、向下 19px」= 世界偏移 (±0.36, -0.84)，代码不用改。
  * 蓝方门偏右（dir=+1，基地在地图左侧，门朝场内），红方门偏左。
  * 基地底边埋进雪里：最下面 6~8 行是厚实雪堆，底边不描黑边；外描边用深蓝灰
    (22,30,54)，与角色/新地面描边一致，避免和夜空背景糊成一片。
  * 已存在的 .meta 一律不改（uuid 保持）；BaseSkirt 为新资源，新写同名 .meta。

用法（工程根目录）：
  $env:PYTHONPATH="<workspace>\\pydeps"; py -3 assets/generators/gen_bases.py
"""
import base64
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

# 雪色（与 GroundPixel / PlatformPixel 同一套明暗，光源左上）
SNOW = (248, 252, 255)
SNOW_HI = (232, 244, 254)
SNOW_SHADE = (204, 226, 246)
SNOW_DEEP = (160, 196, 230)
SNOW_DARK = (128, 170, 218)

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


def foot_top(x):
    """墙脚雪堆的上沿（行号）：中间厚、两端向内收，不做外凸矩形。"""
    dx = abs(x - CX) / DOME_RX
    scallop = 1.7 * math.sin(x * 0.37) + 0.9 * math.sin(x * 0.11 + 0.7)
    taper = 3.2 * (dx ** 2.4)
    return 57 - taper + scallop


def _paint_foot_snow(px, snow_only=False):
    for x in range(W):
        t = dome_top(x)
        if t is None:
            continue
        yt = int(round(foot_top(x)))
        yt = max(t, min(yt, GROUND_Y))
        for y in range(yt, GROUND_Y + 1):
            if y == yt:
                c = SNOW
            elif y <= yt + 2:
                c = SNOW_HI
            elif y >= GROUND_Y - 1:
                c = SNOW_DEEP
            else:
                c = SNOW_SHADE
            px[x, y] = c + (255,)
        # 雪堆右下阴影笔触（光从左上），零散 1px，不铺满
        for y in range(yt + 3, GROUND_Y - 1):
            if (x * 3 + y * 5) % 11 == 0 and x > CX:
                px[x, y] = SNOW_DARK + (255,)
        # 雪脊左上高光点
        hx = x - 1
        if 0 <= hx < W and yt + 1 < H and px[hx, yt + 1][3] > 0:
            if (x * 7) % 5 == 0:
                px[hx, yt] = SNOW + (255,)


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

    # 6) 墙脚积雪：把冰屋埋进雪里（厚实雪堆，两端内收；底边不描黑边）
    _paint_foot_snow(px)

    # 7) 外描边：深蓝灰；底部雪堆一行不描边（被前景雪条/地面雪脊盖住）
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
            if not edge:
                continue
            # 底边整行不描；墙脚雪堆内不描（雪与地面接上，不留一圈黑边）
            if y == GROUND_Y:
                continue
            if y >= int(round(foot_top(x))):
                continue
            px[x, y] = OUTLINE + (255,)

    return img


# ----------------------------------------------------------------------------
# 前景压雪雪条 BaseSkirt.png  140x18
# 运行时画在基地前面：压住基地底边，把屋体彻底埋进雪里。
# 横向两端用离散色阶/透明度收束（不是 alpha 羽化），硬边像素。
# ----------------------------------------------------------------------------
SK_W, SK_H = 140, 18
SK_CX = SK_W / 2.0


def skirt_top(x):
    dx = abs(x - SK_CX) / (SK_W / 2.0)
    # 相对中心的余弦起伏，左右镜像对称
    scallop = 1.6 * math.cos(2 * math.pi * (x - SK_CX) / 48) \
        + 0.8 * math.cos(2 * math.pi * (x - SK_CX) / 24)
    rise = 3.0 * max(0.0, (dx - 0.72) / 0.28)
    return 5 + scallop + rise


def build_skirt():
    img = Image.new("RGBA", (SK_W, SK_H), (0, 0, 0, 0))
    px = img.load()
    # 两端阶梯收束：band 0 最靠边（只留底部一小条雪），band 2 中间整垛雪。
    # 用离散色阶/透明度收边，不做 alpha 羽化；硬边像素。
    band_rows = {0: 4, 1: 9, 2: SK_H}
    band_alpha = {0: 110, 1: 180, 2: 255}
    for x in range(SK_W):
        d = min(x, SK_W - 1 - x)
        if d < 3:
            continue  # 最外侧两阶全透明
        band = 0 if d < 6 else (1 if d < 9 else 2)
        top = int(round(skirt_top(x)))
        top = max(1, min(top, SK_H - 2))
        y0 = SK_H - band_rows[band]
        if band == 2:
            y0 = top
        alpha = band_alpha[band]
        for y in range(y0, SK_H):
            if y == y0:
                c = SNOW_HI
            elif y >= SK_H - 1:
                c = SNOW_DEEP
            else:
                c = SNOW_SHADE
            px[x, y] = c + (alpha,)
        # 雪脊左上高光（只有中间整垛雪画脊线）
        if band == 2 and (x * 7) % 6 == 0:
            px[x, top] = SNOW + (255,)
    return img


def ensure_meta(path):
    meta = path + ".meta"
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip("=")
    with open(meta, "w", encoding="utf-8", newline="\n") as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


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

    skirt = build_skirt()
    skirt_path = os.path.join(out_dir, "BaseSkirt.png")
    skirt.save(skirt_path)
    ensure_meta(skirt_path)
    made.append(skirt_path)

    # 预览：6 倍最近邻放大，蓝/红并排 + 雪条（落在工程根的 .tmp/）
    prev_dir = os.path.normpath(os.path.join(root, "..", ".tmp"))
    os.makedirs(prev_dir, exist_ok=True)
    sheet = Image.new("RGBA", (W * 6 * 2 + 30, H * 6 + SK_H * 6 + 30), (120, 150, 190, 255))
    for i, name in enumerate(("blue", "red")):
        im = build(name).resize((W * 6, H * 6), Image.NEAREST)
        sheet.paste(im, (10 + i * (W * 6 + 10), 10), im)
    sim = skirt.resize((SK_W * 6, SK_H * 6), Image.NEAREST)
    sheet.paste(sim, (10, 10 + H * 6 + 10), sim)
    sheet_path = os.path.join(prev_dir, "bases_after.png")
    sheet.save(sheet_path)
    for p in made + [sheet_path]:
        print("written:", p)


if __name__ == "__main__":
    main()
