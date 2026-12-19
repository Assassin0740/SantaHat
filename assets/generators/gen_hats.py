#!/usr/bin/env python3
"""gen_hats.py — 圣诞帽像素贴图生成器（经典红帽 + 9 款角色皮肤专属帽皮）。

输出（assets/image/game/，均 38x38 单帧 RGBA，对应 Settings.Textures.Hat 世界尺寸 38/45）：
  Hat.png          经典圣诞帽（红帽 + 白绒帽檐/白毛球 + 冬青叶红果徽记；所有经典皮肤共用）
  Hat_Ice.png      冰霜圣诞帽（冰蓝帽 + 雪花徽记 + 冰晶毛球）        ← 冰霜辣椒 lazi_ice
  Hat_Thunder.png  紫电圣诞帽（亮紫帽 + 金色闪电徽记 + 电光金毛球）  ← 紫电雷子 leizi_thunder
  Hat_Flame.png    赤焰圣诞帽（橙红帽 + 火苗徽记 + 焰心毛球）        ← 赤焰茄子 qiezi_flame
  Hat_Mint.png     薄荷圣诞帽（薄荷绿帽 + 桃子徽记 + 粉桃毛球）      ← 薄荷桃子 taozi_mint
  Hat_Gold.png     黄金圣诞帽（金帽 + 皇冠徽记 + 亮金毛球/闪光）     ← 黄金桶 baitong_gold
  Hat_Salmon.png   三文鱼圣诞帽（三文鱼粉帽白脂纹 + 鱼片徽记 + 紫苏叶）← 三文鱼饭团 fantuan_salmon
  Hat_Starry.png   星夜圣诞帽（靛蓝帽 + 四芒星徽记 + 散落星点 + 金毛球）← 星夜蘑菇 mogu_starry
  Hat_Berry.png    草莓圣诞帽（草莓粉帽 + 草莓徽记 + 糖籽 + 奶油毛球）  ← 草莓布丁 buding_berry
  Hat_Moon.png     月夜圣诞帽（夜蓝帽 + 金月牙徽记 + 星点 + 月金毛球）    ← 月夜雪人 xueren_moon

做法：38x38 像素网格上用程序化几何（圆/椭圆叠加）塑形同款圆润剪影：帽身（圆顶 + 贝塞尔垂尾）
+ 5 瓣云朵状白绒帽檐 + 右侧蓬松毛球；按左上光源做 4~5 阶像素明暗分层、帽檐压帽身的深色投影、
帽檐瓣间折痕、毛球分离暗边，最后 8 邻域统一补 1px 黑描边；每款换主题调色板并叠加手绘
ASCII 徽记/纹样（徽记自动加 1px 深色描边保证小尺寸可读）。不使用抗锯齿，保持像素画硬边。

尺寸与世界对齐：剪影连同描边完整落在 38x38 内（四边外圈全为描边黑），与碰撞圆直径 38px 一致。
用法（工程根目录）：python assets/generators/gen_hats.py（幂等，自动为缺失 PNG 写入 .meta）
"""
import base64
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'game')
W = H = 38
BLACK = (10, 10, 18, 255)

OUTPUTS = [
    ('classic', 'Hat.png'),
    ('ice', 'Hat_Ice.png'),
    ('thunder', 'Hat_Thunder.png'),
    ('flame', 'Hat_Flame.png'),
    ('mint', 'Hat_Mint.png'),
    ('gold', 'Hat_Gold.png'),
    ('salmon', 'Hat_Salmon.png'),
    ('starry', 'Hat_Starry.png'),
    ('berry', 'Hat_Berry.png'),
    ('moon', 'Hat_Moon.png'),
    ('black', 'Hat_Black.png'),
    ('garden', 'Hat_Garden.png'),
]


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


class Canvas:
    def __init__(self):
        self.px = {}

    def set(self, x, y, c):
        if 0 <= x < W and 0 <= y < H:
            self.px[(x, y)] = c

    def paint(self, mask, color_fn):
        for (x, y) in mask:
            c = color_fn(x, y)
            if c is not None:
                self.px[(x, y)] = c

    def outline(self, color=BLACK):
        add = {}
        for (x, y) in list(self.px.keys()):
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    if dx == 0 and dy == 0:
                        continue
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < W and 0 <= ny < H and (nx, ny) not in self.px:
                        add[(nx, ny)] = color
        self.px.update(add)

    def to_image(self):
        im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        p = im.load()
        for (x, y), c in self.px.items():
            p[x, y] = c
        return im


def circle_mask(cx, cy, r):
    out = set()
    for y in range(max(0, int(cy - r - 1)), min(H, int(cy + r + 2))):
        for x in range(max(0, int(cx - r - 1)), min(W, int(cx + r + 2))):
            if (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2 <= r * r:
                out.add((x, y))
    return out


def ellipse_mask(cx, cy, rx, ry, clip_fn=None):
    out = set()
    for y in range(H):
        for x in range(W):
            if clip_fn and not clip_fn(x, y):
                continue
            if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                out.add((x, y))
    return out


def bezier(p0, p1, p2, t):
    u = 1 - t
    return (u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0],
            u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1])


POM_CX, POM_CY = 31.8, 27.2


def cap_mask():
    # 圆顶收窄拉高 + 向右上翘起再垂下的贝塞尔帽尾（剪影更像圣诞帽，不再是一坨圆）
    dome = ellipse_mask(15.4, 22.0, 12.2, 15.8, clip_fn=lambda x, y: y <= 30)
    tail = set()
    p0, p1, p2 = (21.0, 10.0), (30.5, 7.5), (31.2, 20.5)
    n = 40
    for i in range(n):
        t = i / (n - 1.0)
        cx, cy = bezier(p0, p1, p2, t)
        r = 6.6 * (1 - t) ** 0.8 + 2.8
        tail |= circle_mask(cx, cy, r)
    return set((x, y) for (x, y) in (dome | tail) if 2 <= y <= 30)


def brim_lobes():
    # 云朵状白绒帽檐：5 个渐小圆瓣自左向右叠成波浪边（略加厚，白边更醒目）
    return [
        (6.6, 29.8, 5.8),
        (11.8, 29.4, 6.1),
        (17.4, 29.6, 6.2),
        (22.6, 30.1, 5.7),
        (27.0, 30.7, 4.7),
    ]


def brim_mask():
    m = set()
    for c in brim_lobes():
        m |= circle_mask(*c)
    return set((x, y) for (x, y) in m if 18 <= y <= 36 and 1 <= x <= 36)


def pom_mask():
    # 蓬松毛球：中心圆 + 8 个小绒瓣（略放大，小尺寸下更圆更好认）
    cx, cy, r = POM_CX, POM_CY, 4.6
    m = circle_mask(cx, cy, r)
    for k in range(8):
        a = k * math.pi / 4 + 0.35
        m |= circle_mask(cx + math.cos(a) * 3.1, cy + math.sin(a) * 3.1, 2.1)
    return set((x, y) for (x, y) in m if 1 <= x <= 36 and 1 <= y <= 36)


def draw_theme(theme):
    cv = Canvas()
    P = theme
    cm = cap_mask()
    bm = brim_mask()
    pm = pom_mask()

    cx, cy = 16.0, 20.5

    def cap_color(x, y):
        # 左上对角光源 → 5 阶像素明暗带；右下近帽檐处压深色折痕
        s = ((cx - x) * 0.62 + (cy - y) * 0.78) / 19.0
        if y >= 24 and x >= 13 and (x + y) >= 38:
            return P['cap_deep']
        if s > 0.50:
            return P['cap_hi']
        if s > 0.22:
            return P['cap_light']
        if s > -0.22:
            return P['cap_base']
        if s > -0.55:
            return P['cap_dark']
        return P['cap_deep']

    cv.paint(cm, cap_color)

    # 左上帽身小块弧形高光
    for (x, y) in [(10, 15), (11, 14), (11, 15), (12, 13), (12, 14), (13, 12), (13, 13), (14, 11), (14, 12)]:
        if (x, y) in cm:
            cv.set(x, y, P['cap_hi'])

    # 可选帽身纹样（三文鱼白脂纹 / 草莓糖籽等），只画在帽身内
    pat = P.get('pattern')
    if pat:
        for (x, y) in cm:
            if (x, y) not in cv.px:
                continue
            c = pat(x, y)
            if c:
                cv.set(x, y, c)

    # 帽檐上沿在帽身投下的 1~2px 深色阴影，分开帽身与白绒
    for (x, y) in list(cv.px.keys()):
        if (x, y) in cm and (x, y) not in bm:
            if (x, y + 1) in bm or (x, y + 2) in bm:
                cv.set(x, y, P['cap_deep'])

    # 帽前主题徽记（ASCII 点阵），周围自动补 1px 深色描边保证可读
    em = P.get('emblem')
    if em:
        ox, oy = P.get('emblem_at', (7, 15))
        art = em.strip('\n').split('\n')
        em_px = {}
        for j, row in enumerate(art):
            for i, ch in enumerate(row):
                if ch in '. ':
                    continue
                em_px[(ox + i, oy + j)] = P['emblem_pal'][ch]
        oc = P.get('emblem_outline')
        if oc:
            ring = set()
            for (x, y) in em_px:
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)):
                    n = (x + dx, y + dy)
                    if n not in em_px and n in cm and n not in bm:
                        ring.add(n)
            for (x, y) in ring:
                cv.set(x, y, oc)
        for (x, y), c in em_px.items():
            if (x, y) in cm and (x, y) not in bm:
                cv.set(x, y, c)

    # 白绒帽檐：按所属圆瓣受光/背光着色，瓣间接缝压深色折痕
    lobes = brim_lobes()

    def brim_color(x, y):
        scores = []
        for idx, (lx, ly, lr) in enumerate(lobes):
            d = math.hypot(x + 0.5 - lx, y + 0.5 - ly)
            scores.append((lr - d, idx))
        scores.sort(reverse=True)
        depth, idx = scores[0]
        margin = depth - scores[1][0]
        lx, ly, lr = lobes[idx]
        if margin < 0.5 and depth > 1.0:
            return P['fur_deep']
        if y >= 33:
            return P['fur_shade']
        if (x + 0.5 - lx) * 0.5 + (y + 0.5 - ly) * 0.9 < -0.9 and depth > 2.2:
            return P['fur_hi']
        if (x + 0.5 - lx) * 0.45 + (y + 0.5 - ly) * 0.95 > 1.3:
            return P['fur_shade']
        if depth < 1.25 and (x * 0.3 + y * 0.9) > 24:
            return P['fur_shade']
        return P['fur_base']

    cv.paint(bm, brim_color)

    # 毛球：左上受光、右下压暗，左上 3px 高光
    pcx, pcy = POM_CX, POM_CY

    def pom_color(x, y):
        s = ((pcx - x - 0.5) * 0.55 + (pcy - y - 0.5) * 0.85) / 5.2
        if s > 0.42:
            return P['pom_hi']
        if s > 0.02:
            return P['pom_base']
        if s > -0.48:
            return P['pom_shade']
        return P['pom_deep']

    cv.paint(pm, pom_color)
    for (x, y) in [(pcx - 3, pcy - 2), (pcx - 2, pcy - 3), (pcx - 1, pcy - 3)]:
        x, y = int(round(x)), int(round(y))
        if (x, y) in pm:
            cv.set(x, y, P['pom_hi'])

    # 毛球与帽身/帽檐相交处的 1px 深色分离边
    ring = set()
    for (x, y) in pm:
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)):
            n = (x + dx, y + dy)
            if n not in pm and n in cv.px:
                ring.add(n)
    for (x, y) in ring:
        cv.set(x, y, P.get('pom_line', (30, 22, 44, 255)))

    # 主题额外点缀（闪光星点/电火花/鱼籽等）
    for (x, y, c) in P.get('extra', []):
        cv.set(x, y, c)

    cv.outline()
    return cv.to_image()


# ---------------------------------------------------------------------------
# 徽记点阵（透明处 '.'，配色由各主题 emblem_pal 提供）
# ---------------------------------------------------------------------------
HOLLY = """
.NNN.....NNN.
NNNNN...NNNNN
NNnNNN.NNNnNN
.NNnNNNNNnNN.
..NNnNNNnNN..
...NNNBBNN...
..BBWWBBBW...
.BBWB.BBBB...
..BB...BB....
"""
STARFL = """
.....W.....
.....W.....
..W..W..W..
...WWWWW...
....CWC....
WWWWCCCWWWW
....CWC....
...WWWWW...
..W..W..W..
.....W.....
.....W.....
"""
LIGHTNING = """
.....YYY.
....YYY..
...YYY...
..YYYYY..
.....YYY.
....YYY..
...YYY...
..YYY....
.YYY.....
.YY......
.Y.......
"""
FLAME = """
....O.....
...OO.....
..OOO.O...
..OYOOOO..
.OOYWYOO..
.OYYWWYYO.
.OYYWWYYO.
..OYYYYO..
...OYYO...
....OO....
"""
PEACH = """
.....LL...
....LLL...
...PPPP...
..PPPPPP..
.PPWPPPP..
.PWPPPPPP.
.PPPPPPPP.
..PPPPPP..
...PPPP...
....PP....
"""
CROWN = """
Y....Y....Y
YY..YYY..YY
YYYYYYYYYYY
YYYYYYYYYYY
YYYRYYYRYYY
YYYYYYYYYYY
.YYYYYYYYY.
"""
SALMON = """
..OOOOOOO..
.OOOOOOOOO.
.OWWOWWOWO.
OOOOOOOOOOO
.OWWOWWOWO.
.OOOOOOOOO.
..OOOOOOO..
"""
STARRY = """
.....Y.....
.....Y.....
....YYY....
....YWY....
.Y..YWY..Y.
YYYYWWWYYYY
.Y..YWY..Y.
....YWY....
....YYY....
.....Y.....
.....Y.....
"""
STRAWB = """
...GGG...
..GGGGG..
.PPPPPPP.
PPWPPPPPP
PYPPPPYPP
PPPPPPPPP
PYPPPPYPP
.PPPPPPP.
.PPYPPYP.
..PPPPP..
...PPP...
"""

MOON = """
...YYYY..
..YYWYY..
.YYWY....
.YWY.....
.YWY.....
.YWY.....
.YWY.....
..YYWY...
...YYYY..
"""

BELL = """
..YYYYY..
.YYWYYYY.
.YYYYYYY.
.YYYYYYY.
.YYYYYYY.
..YYYYY..
...LLL...
"""

FLOWER = """
.PP...PP.
PPPP.PPPP
.PPPPPPP.
..PPWPP..
.PPPPPPP.
PPPP.PPPP
.PP...PP.
...GGG...
...GGG...
"""

# 每款主题：帽身 5 阶 / 帽檐 5 阶 / 毛球 5 阶 + 徽记点阵与配色
THEMES = {
    'classic': dict(
        cap_hi=(255, 140, 122), cap_light=(248, 98, 80), cap_base=(223, 70, 54),
        cap_dark=(176, 44, 48), cap_deep=(112, 26, 42),
        fur_hi=(255, 255, 255), fur_base=(252, 252, 250), fur_shade=(204, 222, 240), fur_deep=(168, 198, 228),
        pom_hi=(255, 255, 255), pom_base=(252, 252, 250), pom_shade=(204, 222, 240), pom_deep=(168, 198, 228),
        emblem=HOLLY, emblem_at=(7, 11), emblem_outline=(84, 22, 30, 255),
        emblem_pal={'N': (84, 174, 94, 255), 'n': (44, 118, 66, 255), 'B': (228, 46, 58, 255), 'W': (255, 150, 150, 255)},
    ),
    'ice': dict(
        cap_hi=(220, 248, 255), cap_light=(140, 216, 250), cap_base=(74, 164, 232),
        cap_dark=(42, 104, 190), cap_deep=(24, 58, 126),
        fur_hi=(255, 255, 255), fur_base=(244, 251, 255), fur_shade=(188, 224, 246), fur_deep=(154, 202, 234),
        pom_hi=(255, 255, 255), pom_base=(224, 246, 255), pom_shade=(162, 214, 246), pom_deep=(102, 168, 222),
        emblem=STARFL, emblem_at=(8, 12), emblem_outline=(26, 72, 140, 255),
        emblem_pal={'W': (255, 255, 255, 255), 'C': (196, 240, 255, 255)},
        extra=[(25, 13, (236, 250, 255, 255)), (26, 14, (236, 250, 255, 255)), (6, 22, (236, 250, 255, 255)), (21, 18, (214, 244, 255, 255))],
    ),
    'thunder': dict(
        cap_hi=(230, 206, 255), cap_light=(178, 126, 252), cap_base=(124, 64, 220),
        cap_dark=(82, 34, 162), cap_deep=(46, 16, 104),
        fur_hi=(255, 255, 255), fur_base=(246, 240, 255), fur_shade=(204, 188, 240), fur_deep=(176, 158, 228),
        pom_hi=(255, 255, 214), pom_base=(255, 226, 98), pom_shade=(238, 176, 44), pom_deep=(178, 108, 24),
        emblem=LIGHTNING, emblem_at=(13, 11), emblem_outline=(34, 12, 78, 255),
        emblem_pal={'Y': (255, 234, 104, 255)},
        extra=[(7, 11, (255, 242, 150, 255)), (8, 11, (255, 242, 150, 255)), (8, 10, (255, 242, 150, 255)),
               (21, 16, (255, 242, 150, 255)), (22, 16, (255, 242, 150, 255)), (22, 15, (255, 242, 150, 255)),
               (9, 17, (214, 176, 255, 255)), (20, 10, (214, 176, 255, 255))],
    ),
    'flame': dict(
        cap_hi=(255, 214, 130), cap_light=(255, 150, 62), cap_base=(232, 82, 38),
        cap_dark=(168, 42, 26), cap_deep=(100, 22, 16),
        fur_hi=(255, 255, 255), fur_base=(255, 246, 232), fur_shade=(246, 206, 170), fur_deep=(226, 172, 132),
        pom_hi=(255, 246, 184), pom_base=(255, 190, 74), pom_shade=(236, 110, 40), pom_deep=(168, 52, 24),
        emblem=FLAME, emblem_at=(11, 10), emblem_outline=(96, 22, 14, 255),
        emblem_pal={'O': (255, 122, 40, 255), 'Y': (255, 214, 88, 255), 'W': (255, 250, 214, 255)},
        extra=[(8, 17, (255, 214, 88, 255)), (24, 13, (255, 214, 88, 255)), (25, 12, (255, 150, 60, 255)),
               (23, 19, (255, 190, 74, 255))],
    ),
    'mint': dict(
        cap_hi=(216, 252, 234), cap_light=(136, 234, 196), cap_base=(72, 190, 152),
        cap_dark=(42, 136, 114), cap_deep=(24, 88, 80),
        fur_hi=(255, 255, 255), fur_base=(246, 255, 250), fur_shade=(194, 234, 216), fur_deep=(164, 214, 194),
        pom_hi=(255, 255, 255), pom_base=(255, 228, 228), pom_shade=(248, 178, 186), pom_deep=(196, 112, 130),
        emblem=PEACH, emblem_at=(11, 11), emblem_outline=(30, 98, 84, 255),
        emblem_pal={'P': (255, 160, 166, 255), 'W': (255, 234, 232, 255), 'L': (112, 216, 170, 255)},
        extra=[(24, 14, (122, 220, 180, 255)), (25, 13, (122, 220, 180, 255)), (8, 20, (110, 214, 168, 255))],
    ),
    'gold': dict(
        cap_hi=(255, 250, 204), cap_light=(255, 226, 110), cap_base=(244, 184, 48),
        cap_dark=(196, 126, 22), cap_deep=(126, 74, 12),
        fur_hi=(255, 255, 255), fur_base=(255, 252, 238), fur_shade=(234, 216, 168), fur_deep=(212, 190, 142),
        pom_hi=(255, 254, 224), pom_base=(255, 224, 96), pom_shade=(226, 158, 34), pom_deep=(154, 92, 14),
        emblem=CROWN, emblem_at=(11, 13), emblem_outline=(104, 60, 12, 255),
        emblem_pal={'Y': (255, 246, 168, 255), 'R': (224, 52, 58, 255)},
        extra=[(6, 11, (255, 254, 222, 255)), (7, 10, (255, 254, 222, 255)), (6, 12, (255, 244, 170, 255)),
               (25, 13, (255, 254, 222, 255)), (24, 12, (255, 244, 170, 255)), (22, 19, (255, 248, 196, 255))],
    ),
    'salmon': dict(
        cap_hi=(255, 234, 222), cap_light=(255, 166, 140), cap_base=(242, 116, 92),
        cap_dark=(196, 72, 62), cap_deep=(138, 40, 42),
        fur_hi=(255, 255, 255), fur_base=(255, 250, 244), fur_shade=(232, 218, 206), fur_deep=(208, 190, 178),
        pom_hi=(255, 255, 255), pom_base=(255, 242, 236), pom_shade=(246, 196, 186), pom_deep=(204, 134, 126),
        emblem=SALMON, emblem_at=(10, 13), emblem_outline=(128, 36, 34, 255),
        emblem_pal={'O': (255, 158, 112, 255), 'W': (255, 244, 230, 255)},
        pattern=lambda x, y: (255, 240, 228, 255) if ((x + y * 2) % 11 in (0, 1) and y <= 24 and 4 <= x <= 26) else None,
        extra=[(8, 20, (96, 170, 92, 255)), (9, 20, (64, 128, 66, 255)), (9, 19, (126, 196, 116, 255)),
               (25, 12, (255, 240, 228, 255))],
    ),
    'starry': dict(
        cap_hi=(146, 154, 255), cap_light=(90, 96, 220), cap_base=(56, 56, 160),
        cap_dark=(36, 32, 112), cap_deep=(22, 18, 74),
        fur_hi=(255, 255, 255), fur_base=(244, 245, 255), fur_shade=(194, 200, 240), fur_deep=(164, 170, 224),
        pom_hi=(255, 252, 218), pom_base=(255, 228, 118), pom_shade=(230, 172, 56), pom_deep=(166, 104, 30),
        emblem=STARRY, emblem_at=(8, 12), emblem_outline=(18, 14, 60, 255),
        emblem_pal={'Y': (255, 228, 104, 255), 'W': (255, 254, 232, 255)},
        extra=[(24, 11, (255, 236, 140, 255)), (25, 11, (255, 254, 232, 255)), (24, 12, (255, 254, 232, 255)),
               (6, 20, (255, 236, 140, 255)), (7, 21, (255, 254, 232, 255)), (21, 18, (255, 236, 140, 255)),
               (22, 18, (255, 254, 232, 255)), (21, 19, (255, 254, 232, 255)), (11, 10, (255, 236, 140, 255))],
    ),
    'berry': dict(
        cap_hi=(255, 192, 210), cap_light=(255, 130, 160), cap_base=(240, 84, 122),
        cap_dark=(194, 48, 86), cap_deep=(134, 24, 60),
        fur_hi=(255, 255, 255), fur_base=(255, 248, 228), fur_shade=(244, 216, 176), fur_deep=(224, 192, 148),
        pom_hi=(255, 255, 255), pom_base=(255, 244, 224), pom_shade=(244, 208, 160), pom_deep=(202, 148, 98),
        emblem=STRAWB, emblem_at=(11, 11), emblem_outline=(110, 18, 44, 255),
        emblem_pal={'P': (244, 62, 92, 255), 'W': (255, 178, 196, 255), 'G': (88, 174, 98, 255), 'Y': (255, 236, 136, 255)},
        pattern=lambda x, y: (255, 234, 154, 255) if ((x * 3 + y * 7) % 13 == 0 and 4 <= x <= 27 and 5 <= y <= 24) else None,
        extra=[(7, 12, (255, 236, 136, 255)), (24, 14, (255, 236, 136, 255)), (25, 15, (255, 248, 220, 255)),
               (22, 20, (255, 236, 136, 255))],
    ),
    'moon': dict(
        cap_hi=(176, 188, 255), cap_light=(112, 126, 240), cap_base=(68, 76, 198),
        cap_dark=(40, 42, 144), cap_deep=(22, 20, 86),
        fur_hi=(255, 255, 255), fur_base=(244, 246, 255), fur_shade=(194, 202, 246), fur_deep=(162, 172, 232),
        pom_hi=(255, 252, 214), pom_base=(255, 230, 128), pom_shade=(232, 178, 64), pom_deep=(168, 108, 30),
        emblem=MOON, emblem_at=(13, 11), emblem_outline=(18, 16, 70, 255),
        emblem_pal={'Y': (255, 232, 136, 255), 'W': (255, 250, 214, 255)},
        extra=[(24, 12, (255, 236, 150, 255)), (25, 12, (255, 250, 214, 255)), (24, 13, (255, 250, 214, 255)),
               (6, 20, (255, 236, 150, 255)), (7, 21, (255, 250, 214, 255)), (21, 18, (204, 220, 255, 255)),
               (9, 17, (204, 220, 255, 255))],
    ),
    # 黑色圣诞帽：炭黑帽身 + 白绒帽檐/白毛球（强对比），金色小铃铛徽记
    'black': dict(
        cap_hi=(116, 116, 136), cap_light=(76, 76, 96), cap_base=(46, 46, 60),
        cap_dark=(30, 30, 42), cap_deep=(16, 16, 26),
        fur_hi=(255, 255, 255), fur_base=(250, 250, 252), fur_shade=(206, 212, 232), fur_deep=(168, 178, 208),
        pom_hi=(255, 255, 255), pom_base=(250, 250, 252), pom_shade=(206, 212, 232), pom_deep=(168, 178, 208),
        emblem=BELL, emblem_at=(10, 12), emblem_outline=(14, 14, 22, 255),
        emblem_pal={'Y': (255, 214, 92, 255), 'W': (255, 250, 214, 255), 'L': (226, 168, 44, 255)},
        extra=[(7, 12, (150, 150, 176, 255)), (24, 13, (150, 150, 176, 255)), (8, 20, (120, 120, 146, 255))],
    ),
    # 花园系圣诞帽：嫩绿帽身 + 粉色花瓣毛球 + 五瓣小花徽记
    'garden': dict(
        cap_hi=(206, 246, 168), cap_light=(148, 220, 116), cap_base=(96, 182, 82),
        cap_dark=(60, 138, 64), cap_deep=(34, 94, 50),
        fur_hi=(255, 255, 255), fur_base=(252, 255, 246), fur_shade=(206, 234, 200), fur_deep=(170, 212, 170),
        pom_hi=(255, 250, 252), pom_base=(255, 196, 214), pom_shade=(244, 150, 178), pom_deep=(198, 98, 132),
        emblem=FLOWER, emblem_at=(8, 10), emblem_outline=(30, 84, 44, 255),
        emblem_pal={'P': (255, 150, 186, 255), 'W': (255, 240, 150, 255), 'G': (86, 168, 86, 255)},
        extra=[(6, 13, (255, 236, 150, 255)), (25, 12, (255, 236, 150, 255)), (22, 20, (255, 214, 226, 255))],
    ),
}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for key, fname in OUTPUTS:
        im = draw_theme(THEMES[key])
        out = os.path.join(OUT_DIR, fname)
        im.save(out)
        ensure_meta(out)
        print('[hats] %-14s -> %s %dx%d' % (key, fname, W, H))


if __name__ == '__main__':
    main()
