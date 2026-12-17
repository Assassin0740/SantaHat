#!/usr/bin/env python3
"""gen_skins_handdrawn.py — 三款手绘像素皮肤生成器（雷子 / 茄子 / 桃子）。

与 gen_skin_lazi_ice.py 同一套做法（非简单换色）：
1. 逐帧按整体剪影 IoU 对齐到第 0 帧坐标（处理跑动/攻击/跳跃帧的 1~2px 位移）；
2. 按源图锚点色重映射为新配色（保留原明暗层次与半透明像素），靴子区域按位置单独换色；
3. 在像素层手绘装饰（ASCII 点阵 -> 覆盖到图集；邻接透明区域的像素自动补 1px 黑描边）：
   - 紫电雷子 Leizi_Thunder：紫电身躯、头顶闪电呆毛、腹前小闪电、两侧电火花、金色电光靴；
   - 赤焰茄子 Qiezi_Flame：叶萼化作赤焰火冠（左右火舌探出）、腹侧熔岩裂纹、飘浮火星、余烬靴；
   - 薄荷桃子 Taozi_Mint：薄荷叶冠 + 顶上樱桃与小白花、腹前薄荷旋纹糖徽、巧克力脆皮靴。
输出：assets/image/character/{Leizi_Thunder,Qiezi_Flame,Taozi_Mint}.png（均为 1472x32，46 帧 32x32）。

依赖 Pillow。用法（工程根目录）：python assets/generators/gen_skins_handdrawn.py
生成后需重跑：gen_ui.py（头像）、gen_team_outlines.py（蓝/红阵营描边）。
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHAR_DIR = os.path.join(ROOT, 'assets', 'image', 'character')
FRAME = 32
FRAMES = 46
BLACK = (0, 0, 0, 255)
SKIP = '. '


def parse_art(ox, oy, text, pal):
    """把 ASCII 点阵解析为 {(x, y): rgba}；'.' 与空格表示不绘制（保留原像素）。"""
    out = {}
    lines = text.strip('\n').split('\n')
    for j, row in enumerate(lines):
        for i, ch in enumerate(row):
            if ch in SKIP:
                continue
            if ch not in pal:
                raise ValueError('unknown art char %r at (%d,%d)' % (ch, i, j))
            x, y = ox + i, oy + j
            if 0 <= x < FRAME and 0 <= y < FRAME:
                out[(x, y)] = pal[ch]
    return out


def _mask(frame):
    px = frame.load()
    return set((x, y) for y in range(FRAME) for x in range(FRAME) if px[x, y][3] > 24)


def _align(frame, m0, n0):
    """按剪影 IoU 搜索使当前帧与第 0 帧重合度最大的整体位移 (dx, dy)。"""
    m = _mask(frame)
    best, best_iou = (0, 0), -1.0
    for dx in range(-3, 4):
        for dy in range(-3, 4):
            inter = sum(1 for (x, y) in m if (x - dx, y - dy) in m0)
            iou = inter / float(len(m) + n0 - inter)
            if iou > best_iou:
                best_iou, best = iou, (dx, dy)
    return best


def nearest(rgb, anchors):
    r, g, b = rgb
    best, best_d = None, 1 << 30
    for ar, ag, ab in anchors:
        d = (r - ar) ** 2 + (g - ag) ** 2 + (b - ab) ** 2
        if d < best_d:
            best_d, best = d, (ar, ag, ab)
    return best


def render_skin(spec, save=True):
    """按 spec 生成一张皮肤图集，返回 (Image, info)。save=False 时只返回不落盘。"""
    src = Image.open(os.path.join(CHAR_DIR, spec['src'])).convert('RGBA')
    if src.size != (FRAME * FRAMES, FRAME):
        raise SystemExit('unexpected atlas size %s for %s' % (src.size, spec['src']))
    base_ramp = dict(spec['ramp'])
    base_anchors = list(base_ramp.keys())
    zones = spec.get('zones', [])

    art = {}
    for ox, oy, text, pal in spec['art']:
        for pos, rgba in parse_art(ox, oy, text, pal).items():
            if pos in art:
                raise ValueError('%s: art pixel overlap at %s' % (spec['dst'], pos))
            art[pos] = rgba

    m0 = _mask(src.crop((0, 0, FRAME, FRAME)))
    n0 = len(m0)
    out = Image.new('RGBA', src.size, (0, 0, 0, 0))
    offs = []

    for i in range(FRAMES):
        fr = src.crop((i * FRAME, 0, i * FRAME + FRAME, FRAME))
        dx, dy = _align(fr, m0, n0)
        offs.append((dx, dy))
        px = fr.load()

        # 1) 重映射到第 0 帧对齐坐标系：res[(bx,by)] = rgba
        res = {}
        for y in range(FRAME):
            for x in range(FRAME):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                bx, by = x - dx, y - dy
                rgb = (r, g, b)
                if rgb == (0, 0, 0):
                    res[(bx, by)] = (0, 0, 0, a)
                    continue
                zone = None
                for z in zones:
                    if z['match'](bx, by, rgb):
                        zone = z
                        break
                if zone is not None:
                    zr = zone['ramp']
                    rgb = nearest(rgb, list(zr.keys()))
                    nr, ng, nb = zr[rgb]
                else:
                    rgb = nearest(rgb, base_anchors)
                    nr, ng, nb = base_ramp[rgb]
                res[(bx, by)] = (nr, ng, nb, a)

        # 2) 叠加手绘点阵；邻接透明区域的装饰像素自动补 1px 黑描边
        overlay = dict(art)
        outline = set()
        for (x, y) in overlay:
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < FRAME and 0 <= ny < FRAME and (nx, ny) not in overlay and (nx, ny) not in res:
                    outline.add((nx, ny))
        for pos in outline:
            res[pos] = BLACK
        for pos, rgba in overlay.items():
            res[pos] = rgba

        # 3) 平移回当前帧并写出
        for (bx, by), rgba in res.items():
            x, y = bx + dx, by + dy
            if 0 <= x < FRAME and 0 <= y < FRAME:
                out.putpixel((i * FRAME + x, y), rgba)

    if save:
        dst = os.path.join(CHAR_DIR, spec['dst'])
        out.save(dst)
    return out, {'offs': offs, 'artPx': len(art)}


# ============================================================================
# 1) 紫电雷子 —— 雷暴电光：紫电身躯、头顶闪电呆毛、腹前小闪电、电火花、金靴
# ============================================================================
THUNDER_PAL = {
    'W': (244, 252, 255, 255),   # 电白核心
    'Y': (255, 214, 64, 255),    # 亮黄
    'y': (255, 242, 160, 255),   # 浅黄高光
    'O': (232, 148, 24, 255),    # 橙金暗部
}

_thunder_art = [
    # 头顶闪电呆毛（根部落在头顶 y6..7；四周自动描 1px 黑边）
    (12, 1, """
.....WY.
....WYY.
...WYYO.
.YYWYYO.
.....YYO
....WYY.
""", THUNDER_PAL),
    # 右侧电火花
    (25, 6, """
Y
""", THUNDER_PAL),
    # 右侧下方小火花
    (27, 10, """
y
""", THUNDER_PAL),
    # 左侧电火花
    (4, 9, """
Y
""", THUNDER_PAL),
    # 腹前小闪电（画在紫色腹部：亮黄为主 + 1px 浅黄高光 + 橙金暗面）
    (14, 20, """
..YY.
.YYY.
YYyYO
...YO
..YY.
.YO..
""", THUNDER_PAL),
]


def thunder_spec():
    return {
        'src': 'Leizi.png',
        'dst': 'Leizi_Thunder.png',
        'ramp': {
            (0, 0, 0): (0, 0, 0),
            (255, 255, 255): (242, 250, 255),   # 电白高光
            (229, 229, 229): (190, 164, 250),   # 亮紫
            (211, 211, 211): (120, 84, 212),    # 主紫
            (177, 177, 177): (90, 60, 176),     # 中紫
            (138, 138, 138): (54, 34, 118),     # 深紫
        },
        'zones': [
            {   # 靴子（第 0 帧 y>=28）：金色电光靴
                'match': lambda bx, by, rgb: by >= 28,
                'ramp': {
                    (0, 0, 0): (0, 0, 0),
                    (255, 255, 255): (255, 248, 190),
                    (229, 229, 229): (255, 244, 170),
                    (211, 211, 211): (255, 206, 56),
                    (177, 177, 177): (240, 170, 36),
                    (138, 138, 138): (214, 140, 24),
                },
            },
        ],
        'art': _thunder_art,
    }


# ============================================================================
# 2) 赤焰茄子 —— 熔岩烤茄：叶萼变赤焰火冠、腹侧熔岩裂纹、火星、余烬靴
# ============================================================================
FLAME_PAL = {
    'R': (226, 66, 32, 255),     # 烈焰红
    'O': (250, 126, 36, 255),    # 橙焰
    'Y': (255, 198, 58, 255),    # 亮黄
    'C': (255, 244, 176, 255),   # 焰心奶白
}

_flame_art = [
    # 左侧火舌（贴叶萼左缘探出）
    (4, 1, """
...Y...
..YYO..
..YCY..
.RYCYY.
.RYYYO.
..RYYO.
...OO..
""", FLAME_PAL),
    # 右侧火舌
    (16, 1, """
....Y..
...YYO.
..YCYY.
.RYYYO.
.RYYO..
..RO...
..O....
""", FLAME_PAL),
    # 左火星
    (5, 10, """
YO
OY
""", FLAME_PAL),
    # 右火星
    (25, 9, """
YO
OY
""", FLAME_PAL),
    # 右上小火星
    (26, 4, """
C
""", FLAME_PAL),
    # 腹侧熔岩裂纹（主脉锯齿状 + 右侧小分叉，亮黄 Y + 橙 O 暗面）
    (14, 19, """
....YO.
...YO..
....YO.
...YO..
..YO.YO
...YO..
..YO...
""", FLAME_PAL),
]


def flame_spec():
    return {
        'src': 'Qiezi.png',
        'dst': 'Qiezi_Flame.png',
        'ramp': {
            (0, 0, 0): (0, 0, 0),
            (152, 224, 64): (255, 200, 64),    # 亮绿叶 -> 亮黄焰
            (48, 143, 40): (226, 72, 32),      # 暗绿叶 -> 赤红焰
            (182, 130, 207): (255, 158, 62),   # 身体高光 -> 熔金
            (142, 87, 164): (192, 58, 40),     # 身体主色 -> 熔岩红
            (76, 15, 110): (92, 24, 42),       # 身体暗部 -> 焦炭暗红
        },
        'zones': [
            {   # 靴子（第 0 帧 y>=28）：余烬靴（橙色鞋面 + 暗红鞋底）
                'match': lambda bx, by, rgb: by >= 28,
                'ramp': {
                    (0, 0, 0): (0, 0, 0),
                    (152, 224, 64): (255, 200, 64),
                    (48, 143, 40): (226, 72, 32),
                    (182, 130, 207): (255, 196, 84),
                    (142, 87, 164): (250, 132, 40),
                    (76, 15, 110): (112, 34, 34),
                },
            },
        ],
        'art': _flame_art,
    }


# ============================================================================
# 3) 薄荷桃子 —— 薄荷甜品：薄荷叶冠 + 樱桃 + 小白花、腹前旋纹糖徽、巧克力靴
# ============================================================================
MINT_PAL = {
    'W': (255, 255, 255, 255),   # 花瓣白
    'w': (206, 234, 226, 255),   # 花瓣暗
    'y': (255, 204, 64, 255),    # 花心黄
    'R': (228, 44, 62, 255),     # 樱桃红 / 糖纹红
    'r': (255, 138, 138, 255),   # 樱桃高光
    'd': (164, 26, 52, 255),     # 樱桃暗
    'T': (24, 96, 86, 255),      # 糖果徽记深青描边
}

_mint_art = [
    # 樱桃（叶冠左上，4x4 芯 + 自动描边）
    (13, 1, """
.rR.
rRRd
RRdd
.dd.
""", MINT_PAL),
    # 小白花（叶冠右上，五瓣花纹：上下凹口 + 青色花心）
    (20, 1, """
..W.W..
.WWWWw.
WWWyWww
.WWWww.
..w.w..
""", MINT_PAL),
    # 腹前薄荷旋纹糖徽（6x6，白底红纹 + 深青描边）
    (15, 20, """
.TTTT.
TWWRRT
TWRRWT
TRRWWT
TRWWRT
.TTTT.
""", MINT_PAL),
]


def mint_spec():
    return {
        'src': 'Taozi.png',
        'dst': 'Taozi_Mint.png',
        'ramp': {
            (0, 0, 0): (0, 0, 0),
            (255, 255, 255): (255, 255, 255),
            (67, 174, 20): (26, 132, 106),      # 深绿叶 -> 深薄荷叶
            (123, 194, 92): (92, 206, 156),     # 亮绿叶 -> 薄荷亮叶
            (247, 205, 209): (222, 252, 240),   # 身体高光 -> 浅奶绿
            (242, 191, 196): (190, 244, 222),   # 身体亮面
            (237, 177, 182): (132, 224, 188),   # 身体主色 -> 薄荷绿
            (217, 156, 162): (92, 192, 158),    # 身体阴影
            (202, 152, 156): (76, 172, 140),    # 身体中阴影
            (169, 129, 132): (44, 132, 110),    # 身体暗部
            (173, 132, 135): (40, 122, 102),
            (177, 135, 138): (38, 116, 98),
            (217, 195, 197): (214, 244, 234),   # 靴子高光
        },
        'zones': [
            {   # 靴子（第 0 帧 y>=28）：巧克力脆皮
                'match': lambda bx, by, rgb: by >= 28,
                'ramp': {
                    (0, 0, 0): (0, 0, 0),
                    (255, 255, 255): (236, 200, 164),
                    (217, 195, 197): (204, 156, 114),
                    (247, 205, 209): (176, 116, 76),
                    (242, 191, 196): (146, 92, 60),
                    (237, 177, 182): (116, 70, 46),
                    (217, 156, 162): (92, 52, 36),
                    (202, 152, 156): (82, 46, 32),
                    (169, 129, 132): (66, 36, 26),
                    (173, 132, 135): (62, 34, 24),
                    (177, 135, 138): (60, 32, 24),
                },
            },
        ],
        'art': _mint_art,
    }


SPECS = [thunder_spec(), flame_spec(), mint_spec()]


def main():
    for spec in SPECS:
        img, info = render_skin(spec)
        moved = [(i, o) for i, o in enumerate(info['offs']) if o != (0, 0)]
        print('[handdrawn] %s -> %s (%dx%d) art=%dpx shifted_frames=%s'
              % (spec['src'], spec['dst'], img.size[0], img.size[1], info['artPx'], moved))


if __name__ == '__main__':
    main()
