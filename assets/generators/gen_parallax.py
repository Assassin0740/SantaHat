#!/usr/bin/env python3
"""gen_parallax.py — 多层视差背景程序化像素画（输出 assets/image/bg/）。

本次重做（只改美术，不动 Lua）：
  far_mountains.png 480x120  远山：三层山脊 + 空气透视（越远越淡越冷），雪脊受光
  mid_trees.png     480x100  中景：分层雪松树 + 有暖窗光的小木屋，底部雪坡
  near_snow.png     480x70   近景：起伏雪坡（雪脊高光 + 两层冷阴影）+ 雪顶木栅栏
  under_ground.png  480x80   地面以下：冰层分层色带 + 冰裂反光（透明底，横向无缝平铺）

规范：
  - 纯程序化生成，固定种子，幂等（重跑结果逐像素一致）。
  - 最近邻硬边、无抗锯齿、无半透明羽化、无噪点抖动；alpha 仅 0 / 255。
  - 横向无缝：轮廓全部用周期函数，对象按周期布置并环绕取模；最后锁边缘。
  - 统一光源：月亮在右上角，树冠/屋顶/雪脊受光面朝右上，背光面朝左下。
  - 描边与基地一致：深蓝灰 OUTLINE=(22,30,54)，不用纯黑。
  - sky_moon.png 由另一条链路负责，本生成器默认不再产出它（RENDER_SKY=False）。

用法（工程根目录）：
  $env:PYTHONPATH="<workspace>\\pydeps"; py -3 assets/generators/gen_parallax.py
"""
import base64
import math
import os
import random

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'bg')
PREVIEW_DIR = os.path.join(ROOT, '.tmp')

# ----------------------------------------------------------------------------
# 调色板（与 gen_bases.py 基地配色统一：雪 / 冷蓝 / 深蓝灰描边）
# ----------------------------------------------------------------------------
OUTLINE = (22, 30, 54)

# 雪：脊线高光 / 雪面 / 雪下暗部
SNOW = (248, 252, 255)
SNOW_SHADE = (204, 226, 246)
SNOW_DEEP = (160, 196, 230)

# 远山（空气透视：后层更淡更冷，前层略深）
# 每项：(受光面, 背光面, 雪脊, 雪脊暗面)
FAR_BACK = ((152, 176, 218), (118, 146, 194), (224, 238, 252), (190, 214, 242))
FAR_MID = ((116, 144, 196), (86, 112, 166), (208, 228, 250), (172, 202, 236))
FAR_FRONT = ((80, 108, 162), (54, 80, 132), (196, 222, 246), (158, 192, 230))

# 雪松
PINE_DARK = (22, 42, 58)
PINE_BODY = (36, 70, 90)
PINE_LIGHT = (56, 96, 114)
PINE_SNOW = (226, 240, 252)
PINE_SNOW_SHADE = (178, 208, 238)

# 小木屋
WOOD = (122, 82, 52)
WOOD_DARK = (84, 54, 36)
PLANK_LIGHT = (104, 68, 44)
ROOF_DARK = (60, 40, 52)
ROOF_SNOW = (240, 248, 255)
ROOF_SNOW_SHADE = (196, 220, 244)
WIN_HI = (255, 214, 130)
WIN_LO = (255, 186, 84)

# 地面以下：冰层色带
UNDER_SURFACE = (150, 190, 234)
UNDER_ICE = (92, 134, 196)
UNDER_MID = (54, 88, 146)
UNDER_DEEP = (30, 52, 100)
UNDER_DEEPER = (18, 32, 72)
UNDER_SEAM = (44, 72, 122)
UNDER_GLINT = (180, 214, 250)

# 开关：默认关闭，避免覆盖另一代理正在重画的 sky_moon.png
RENDER_SKY = False


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def save(img, name):
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, name)
    img.save(path)
    ensure_meta(path)
    print('saved %s %dx%d' % (path, img.size[0], img.size[1]))


def lock_edge(img):
    """左右边缘连续：把第 0 列逐像素复制到末列（周期布局下保证无缝）。"""
    W, H = img.size
    px = img.load()
    for y in range(H):
        px[W - 1, y] = px[0, y]


# ----------------------------------------------------------------------------
# 远山（480x120，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def _ridge_height(x, W, k, phase, amp, width_factor):
    """周期锐峰剖面：返回 0..amp 的峰高。k 个峰均匀分布在一个平铺周期内。"""
    h = 0.0
    half_w = W / (2.0 * k) * width_factor
    for i in range(k):
        c = (i + phase) * W / k
        u = abs(x - c) / half_w
        if u < 1.0:
            h = max(h, amp * (1.0 - u) ** 1.35)
    return h


def _ridge(px, W, H, base_y, amp, k, phase, width_factor, pal):
    lit, shadow, snow, snow_shade = pal
    for x in range(W):
        h = _ridge_height(x, W, k, phase, amp, width_factor)
        y_top = base_y - int(round(h))
        # 最近峰心：判断受光面（峰右侧，朝右上的月亮）还是背光面
        nearest, best = None, 1e9
        for i in range(k):
            c = (i + phase) * W / k
            d = abs(x - c)
            if d < best:
                best, nearest = d, c
        lit_side = x >= nearest
        for y in range(y_top, H):
            dy = y - y_top
            if lit_side:
                if dy < 3:
                    c = snow
                elif dy < 6:
                    c = snow_shade
                else:
                    c = lit
            else:
                c = snow_shade if dy < 2 else shadow
            px[x, y] = (c[0], c[1], c[2], 255)


def build_far_mountains():
    W, H = 480, 120
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    # 三层山脊（空气透视）：最远层淡冷峰低，最近层略深峰尖
    _ridge(px, W, H, base_y=52, amp=24, k=2, phase=0.20, width_factor=0.60, pal=FAR_BACK)
    _ridge(px, W, H, base_y=74, amp=30, k=3, phase=0.00, width_factor=0.62, pal=FAR_MID)
    _ridge(px, W, H, base_y=96, amp=26, k=4, phase=0.50, width_factor=0.58, pal=FAR_FRONT)
    lock_edge(img)
    save(img, 'far_mountains.png')


# ----------------------------------------------------------------------------
# 中景雪松林 + 小木屋（480x100，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def _pine(px, W, H, cx, base_y, h, tier_w):
    n = 5
    tier_h = max(5, h // n)
    for t in range(n):
        top = base_y - h + t * tier_h
        bottom = top + tier_h - 1
        half_top = 2 + t * tier_w
        half_bot = 1 + t * tier_w * 0.72
        for r, yy in enumerate(range(top, bottom + 1)):
            if yy < 0 or yy >= H:
                continue
            f = r / float(max(1, tier_h - 1))
            half = half_top + (half_bot - half_top) * f
            for dx in range(-int(round(half)), int(round(half)) + 1):
                xx = (cx + dx) % W
                if dx <= -int(round(half)):
                    c = OUTLINE
                elif dx <= -int(round(half)) + 1:
                    c = PINE_DARK
                elif dx >= int(round(half)) - 1:
                    c = PINE_LIGHT
                else:
                    c = PINE_BODY
                # 积雪：朝右上的枝梢覆雪，背光面只留雪影
                if dx >= int(round(half)) - 2 and f < 0.45:
                    c = PINE_SNOW
                elif dx <= -int(round(half)) + 1 and f > 0.6:
                    c = PINE_SNOW_SHADE
                px[xx, yy] = (c[0], c[1], c[2], 255)
    # 树干
    for yy in range(base_y - 3, base_y + 1):
        if 0 <= yy < H:
            px[cx % W, yy] = WOOD_DARK + (255,)
            px[(cx + 1) % W, yy] = WOOD_DARK + (255,)


def _cabin(px, W, H, x, base_y, w, wall_h):
    cx = x + w // 2
    wall_top = base_y - wall_h
    # 墙体（木板横缝 + 左侧背光木色）
    for yy in range(wall_top, base_y):
        for xx in range(x, x + w):
            wx = xx % W
            if yy < 0 or yy >= H:
                continue
            if xx <= x + 1:
                c = WOOD_DARK
            elif xx >= x + w - 2:
                c = PLANK_LIGHT
            else:
                c = WOOD
            if (yy - wall_top) % 4 == 3:
                c = WOOD_DARK
            px[wx, yy] = c + (255,)
    # 屋顶：积雪双坡（檐口出挑 2px）
    roof_top = wall_top - 9
    eave = w + 4
    for r, yy in enumerate(range(roof_top, wall_top)):
        if yy < 0 or yy >= H:
            continue
        half = int(round(eave / 2.0 * (0.35 + 0.65 * r / 8.0)))
        for xx in range(cx - half, cx + half + 1):
            wx = xx % W
            if r < 2:
                c = ROOF_SNOW
            elif xx <= cx - half + 1 or xx >= cx + half - 1:
                c = ROOF_DARK
            else:
                c = ROOF_SNOW_SHADE
            px[wx, yy] = c + (255,)
    # 烟囱（屋顶右侧，雪帽）
    chim_x = cx + 7
    for yy in range(roof_top - 4, roof_top + 4):
        if 0 <= yy < H:
            px[chim_x % W, yy] = WOOD_DARK + (255,)
            px[(chim_x + 1) % W, yy] = WOOD_DARK + (255,)
    px[chim_x % W, roof_top - 4] = ROOF_SNOW + (255,)
    px[(chim_x + 1) % W, roof_top - 4] = ROOF_SNOW + (255,)
    # 窗：木框 + 屋内暖光（上亮下暖）
    win_w, win_h = 6, 7
    wx0 = cx - win_w // 2
    wy0 = wall_top + 5
    for yy in range(wy0, wy0 + win_h):
        for xx in range(wx0, wx0 + win_w):
            wx = xx % W
            if yy < 0 or yy >= H:
                continue
            if xx in (wx0, wx0 + win_w - 1) or yy in (wy0, wy0 + win_h - 1):
                c = WOOD_DARK
            elif yy == wy0 + 1:
                c = WIN_HI
            else:
                c = WIN_LO
            px[wx, yy] = c + (255,)


def _ground_band(px, W, H, base_y):
    """中景底部雪坡：把树和小屋接到地面。"""
    for x in range(W):
        top = base_y - 6 + int(round(1.5 * math.sin(2 * math.pi * 3 * x / W + 0.7)))
        for y in range(top, H):
            dy = y - top
            if dy < 2:
                c = SNOW
            elif dy < 5:
                c = SNOW_SHADE
            else:
                c = SNOW_DEEP
            px[x, y] = c + (255,)


def build_mid_trees():
    W, H = 480, 100
    rnd = random.Random(777)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    _ground_band(px, W, H, base_y=97)

    # 雪松：左右各成组，避开边缘保证平铺
    pines = [
        (16, 40, 5), (52, 35, 4), (86, 42, 5),
        (236, 37, 4), (272, 41, 5),
        (390, 36, 4), (426, 42, 5),
    ]
    for cx, h, tw in pines:
        _pine(px, W, H, cx, base_y=97, h=h + rnd.randrange(0, 3), tier_w=tw)

    # 两座小木屋（暖窗光点缀）
    _cabin(px, W, H, 148, base_y=97, w=32, wall_h=19)
    _cabin(px, W, H, 322, base_y=95, w=26, wall_h=16)

    lock_edge(img)
    save(img, 'mid_trees.png')


# ----------------------------------------------------------------------------
# 近景雪坡 + 雪顶木栅栏（480x70，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def _snow_slope(px, W, H):
    for x in range(W):
        y_top = 54 + int(round(5 * math.sin(2 * math.pi * 3 * x / W + 0.4))) \
            + int(round(2 * math.sin(2 * math.pi * 7 * x / W + 1.3)))
        for y in range(y_top, H):
            dy = y - y_top
            if dy < 2:
                c = SNOW
            elif dy < 5:
                c = SNOW_SHADE
            elif dy < 10:
                c = SNOW_DEEP
            else:
                c = SNOW_DEEP
            px[x, y] = c + (255,)


def _fence(px, W, H):
    post_xs = [56 + k * 80 for k in range(6)]
    post_h = 22
    post_top = 54 - post_h
    for fx in post_xs:
        # 立柱（雪帽 + 木色柱身）
        for yy in range(post_top, 54):
            for dx in range(4):
                xx = (fx + dx) % W
                if yy < 0 or yy >= H:
                    continue
                if yy == post_top:
                    c = SNOW
                elif yy == post_top + 1:
                    c = SNOW_SHADE
                else:
                    c = WOOD_DARK
                px[xx, yy] = c + (255,)
    # 两道横栏（栏顶压雪）
    for rail_y in (post_top + 9, post_top + 17):
        for k in range(6):
            fx = post_xs[k]
            nx = post_xs[(k + 1) % 6]
            start = fx + 4
            end = nx - 4 if k < 5 else nx + 4
            for xx in range(start, end):
                wx = xx % W
                if 0 <= rail_y < H:
                    px[wx, rail_y] = WOOD_DARK + (255,)
                if 0 <= rail_y - 1 < H:
                    px[wx, rail_y - 1] = SNOW_SHADE + (255,)


def build_near_snow():
    W, H = 480, 70
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()
    _snow_slope(px, W, H)
    _fence(px, W, H)
    lock_edge(img)
    save(img, 'near_snow.png')


# ----------------------------------------------------------------------------
# 地面以下：冰层 / 雪下暗面 / 冰裂反光（480x80，透明底，无缝平铺）
# ----------------------------------------------------------------------------
def build_under_ground():
    W, H = 480, 80
    rnd = random.Random(9090)
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = img.load()

    top = 14  # 顶部留透明带：不盖住地面本体（沿用旧贴图的留白）
    bands = [
        (top, top + 8, UNDER_SURFACE),
        (top + 9, top + 28, UNDER_ICE),
        (top + 29, top + 50, UNDER_MID),
        (top + 51, H - 10, UNDER_DEEP),
        (H - 9, H - 1, UNDER_DEEPER),
    ]
    for x in range(W):
        for y in range(top, H):
            c = UNDER_DEEP
            for a, b, bc in bands:
                if a <= y <= b:
                    c = bc
                    break
            px[x, y] = c + (255,)

    # 干净的分层接缝（1px 色带，不做噪点抖动）
    for sy in (top + 8, top + 28, top + 50, H - 10):
        for x in range(W):
            px[x, sy] = UNDER_SEAM + (255,)

    # 冰裂 / 竖向反光：固定随机种子，幂等
    for _ in range(26):
        x = rnd.randrange(0, W)
        y0 = top + rnd.randrange(0, 22)
        ln = rnd.randrange(5, 16)
        for k in range(ln):
            yy = y0 + k
            if 0 <= yy < H:
                px[x, yy] = UNDER_GLINT + (255,)

    # 零星冰面高光点
    for _ in range(18):
        x = rnd.randrange(0, W)
        y = top + rnd.randrange(0, 26)
        px[x, y] = UNDER_GLINT + (255,)

    # 底边压暗
    for x in range(W):
        px[x, H - 1] = UNDER_DEEPER + (255,)

    lock_edge(img)
    save(img, 'under_ground.png')


# ----------------------------------------------------------------------------
# 预览：四层叠起来的 3 倍最近邻放大图（含两连平铺，便于核对无缝）
# ----------------------------------------------------------------------------
def build_preview():
    z = 3
    layers = [
        ('far_mountains.png', 120),
        ('mid_trees.png', 100),
        ('near_snow.png', 70),
        ('under_ground.png', 80),
    ]
    imgs = []
    for name, _ in layers:
        imgs.append(Image.open(os.path.join(OUT_DIR, name)).convert('RGBA'))

    ground = 120 * z  # 上层三层底边对齐的「地面线」
    W = 480 * 2 * z
    H = ground + 80 * z
    sheet = Image.new('RGBA', (W, H), (46, 62, 104, 255))

    def paste_layer(img, bottom, top=None):
        big = img.resize((img.size[0] * z, img.size[1] * z), Image.NEAREST)
        for tile in range(2):
            sheet.paste(big, (tile * img.size[0] * z, bottom - img.size[1] * z), big)

    # 后 → 前：远山 / 中景 / 近景，底边对齐地面线
    paste_layer(imgs[0], ground)
    paste_layer(imgs[1], ground)
    paste_layer(imgs[2], ground)
    # 地下层：贴在地面线以下
    big = imgs[3].resize((imgs[3].size[0] * z, imgs[3].size[1] * z), Image.NEAREST)
    for tile in range(2):
        sheet.paste(big, (tile * imgs[3].size[0] * z, ground), big)

    os.makedirs(PREVIEW_DIR, exist_ok=True)
    path = os.path.join(PREVIEW_DIR, 'parallax_after.png')
    sheet.save(path)
    print('saved preview %s' % path)


def main():
    # 天空/月亮由独立链路负责；RENDER_SKY 默认 False，本生成器不会写出 sky_moon.png
    build_far_mountains()
    build_mid_trees()
    build_near_snow()
    build_under_ground()
    build_preview()


if __name__ == '__main__':
    main()
