#!/usr/bin/env python3
"""gen_new_chars.py — 新增原创角色图集生成器（白桶 / 饭团 / 蘑菇 / 布丁，各含经典 + 手绘皮肤）。

输出（assets/image/character/，均 1472x32，46 帧 32x32，帧区间与现有角色一致）：
  Baitong.png          经典白桶（白色垃圾桶：蓝灰盖 + 回收徽记）
  Baitong_Gold.png     黄金桶（金身 + 红宝石徽记 + 盖顶金冠 + 闪光星点）
  Fantuan.png          经典饭团（三角饭团：海苔腰封 + 腮红）
  Fantuan_Salmon.png   三文鱼饭团（三文鱼粉米身 + 三文鱼片/鱼籽/紫苏叶顶饰）
  Mogu.png             经典蘑菇（红伞白点菌盖 + 奶油菌柄 + 胸前迷你蘑菇徽记，开盖露菌褶）
  Mogu_Starry.png      星夜蘑菇（靛紫菌盖 + 星光黄斑点 + 月光蓝菌柄 + 星芒闪点）
  Buding.png           经典布丁（蛋奶梯形布丁 + 焦糖滴落 + 樱桃 + 香草花徽记）
  Buding_Berry.png     草莓布丁（草莓粉布丁 + 草莓酱滴落 + 糖粒 + 糖霜星点）

做法：分层像素骨架（身体/眼腮徽记/桶盖/左手小圆环/双脚短圆脚垫）+ 46 帧姿态表（待机/
跑/攻击/冲刺/蓄力/跑攻/跳/落/落地），逐帧合成后自动在透明外沿补 1px 黑描边；皮肤换调色板
并叠加手绘顶饰。手/脚造型沿用原有角色（Lazi/Leizi/Qiezi/Taozi）的小圆环手（4x4，2x2 内芯
带右上高光，贴左身缘 / 攻击跑攻时脱离飞出）与短圆脚垫（5x4 圆角小脚垫垫在身体底部两角，
跑动/跳落时踏步抬脚或收拢）。依赖 Pillow。用法：python assets/generators/gen_new_chars.py
生成后需重跑：gen_ui.py（头像）、gen_team_outlines.py（蓝/红阵营描边）。
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHAR_DIR = os.path.join(ROOT, 'assets', 'image', 'character')
FRAME = 32
FRAMES = 46
BLACK = (0, 0, 0, 255)


def parse(text, ox, oy, pal):
    out = {}
    lines = text.strip('\n').split('\n')
    for j, row in enumerate(lines):
        for i, ch in enumerate(row):
            if ch in '. ':
                continue
            if ch not in pal:
                raise ValueError('unknown char %r at col %d row %d' % (ch, i, j))
            x, y = ox + i, oy + j
            if 0 <= x < FRAME and 0 <= y < FRAME:
                out[(x, y)] = pal[ch]
    return out


def shift(pixels, dx, dy):
    out = {}
    for (x, y), c in pixels.items():
        nx, ny = x + dx, y + dy
        if 0 <= nx < FRAME and 0 <= ny < FRAME:
            out[(nx, ny)] = c
    return out


# ============================================================================
# 姿态表：46 帧（索引与 Settings.Animations 对应）
#   dx/dy 整体位移（dy 为身体上下浮动，双脚固定在地面）；lid/armL/armR/legs 为部件姿态
# ============================================================================
def pose_table():
    P = []

    def add(dx, dy, lid, armL, armR, legs):
        P.append({'dx': dx, 'dy': dy, 'lid': lid, 'armL': armL, 'armR': armR, 'legs': legs})

    # Idle 0-1
    add(0, 0, 'closed', 'down', 'down', 'stand')
    add(0, 1, 'closed', 'down', 'down', 'stand')

    # Run 2-12（11 帧：A,A,stand,B,B,stand,A,A,stand,B,B）
    run_legs = ['strideA', 'strideA', 'stand', 'strideB', 'strideB', 'stand',
                'strideA', 'strideA', 'stand', 'strideB', 'strideB']
    run_bob = [0, -1, -1, 0, 1, 0, -1, -1, 0, 1, 0]
    for i in range(11):
        lg = run_legs[i]
        if lg == 'strideA':
            al, ar = 'back', 'fwd'
        elif lg == 'strideB':
            al, ar = 'fwd', 'back'
        else:
            al, ar = 'down', 'down'
        add(0, run_bob[i], 'closed', al, ar, lg)

    # Attack 13-18（6 帧：抬手 → 甩臂 + 掀盖 → 收手）
    add(0, 0, 'closed', 'up', 'down', 'stand')
    add(-1, 0, 'tilt', 'swing', 'down', 'wide')
    add(-1, -1, 'open', 'swing', 'down', 'strideB')
    add(0, 0, 'tilt', 'swing', 'down', 'wide')
    add(-1, 0, 'closed', 'fwd', 'down', 'stand')
    add(0, 0, 'closed', 'down', 'down', 'stand')

    # Dash 19-21（前冲：右手向后拉长、盖微掀）
    add(0, 0, 'tilt', 'back', 'dash', 'strideA')
    add(1, -1, 'open', 'back', 'dash', 'strideB')
    add(0, 0, 'tilt', 'back', 'dash', 'strideA')

    # Set 22-24（蓄力踏步）
    add(0, 0, 'closed', 'down', 'down', 'strideA')
    add(0, 1, 'closed', 'down', 'down', 'stand')
    add(0, 0, 'closed', 'down', 'down', 'strideB')

    # RunAndAttack 25-35（11 帧：跑动循环 + 左手抬起/挥击交替）
    for i in range(11):
        lg = run_legs[i]
        if lg == 'strideB':
            al = 'swing'
        elif lg == 'strideA':
            al = 'up'
        else:
            al = 'up'
        add(0, run_bob[i], 'closed', al, 'down', lg)

    # Jump 36-38（起跳蓄力 → 腾空收腿、掀盖）
    add(0, 1, 'closed', 'down', 'down', 'wide')
    add(0, -1, 'open', 'up', 'up', 'tuck')
    add(0, -1, 'tilt', 'up', 'up', 'tuck')

    # Fall 39-41（下落：盖掀开、双手上扬）
    add(0, -1, 'open', 'up', 'up', 'tuck')
    add(0, 0, 'open', 'up', 'up', 'tuck')
    add(0, 0, 'tilt', 'up', 'up', 'wide')

    # Luodi 42-45（落地压缩 → 回弹 → 站稳）
    add(0, 1, 'open', 'down', 'down', 'wide')
    add(0, 0, 'tilt', 'down', 'down', 'wide')
    add(0, 0, 'closed', 'down', 'down', 'strideA')
    add(0, 0, 'closed', 'down', 'down', 'stand')
    assert len(P) == FRAMES, len(P)
    return P


# ============================================================================
# 手/脚部件（沿用原有角色造型：小圆环手 + 短圆脚垫）
#   HAND_SHAPE  4x4 小圆环手：黑描边 2x2 内芯（M 主色 + H 右上高光）
#   PAD_SHAPE   5x4 短圆脚垫：圆角、黑描边、2 行内芯（上排 M/H，下排 MMM）
#   颜色符号直接用 'B'（暗/主色）与 'L'（高光），在经典/黄金/三文鱼调色板里均有对应色，
#   因此同一份模板可在各皮肤间复用。
# ============================================================================
HAND_SHAPE = [
    '.##.',
    '#MH#',
    '#MM#',
    '.##.',
]
PAD_SHAPE = [
    '..##.',
    '.#MH#',
    '#MMM#',
    '####.',
]


def stamp(shape, ox, oy, m='B', h='L'):
    out = {}
    for j, row in enumerate(shape):
        for i, ch in enumerate(row):
            if ch != '.':
                out[(ox + i, oy + j)] = {'M': m, 'H': h}.get(ch, ch)
    return out


def compose(*pieces):
    """把若干 {(x,y): ch} 合成一个 (ox, oy, ascii) 部件，供 build_atlas 贴图。"""
    pix = {}
    for p in pieces:
        pix.update(p)
    xs = [x for x, _ in pix]
    ys = [y for _, y in pix]
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    lines = []
    for y in range(y0, y1 + 1):
        lines.append(''.join(pix.get((x, y), '.') for x in range(x0, x1 + 1)))
    return (x0, y0, '\n'.join(lines))


def raw_stamp(shape, ox, oy):
    """原样字符贴片（不重映射 M/H），用于带自有配色符号的手绘层。"""
    out = {}
    for j, row in enumerate(shape):
        for i, ch in enumerate(row):
            if ch not in '. ':
                out[(ox + i, oy + j)] = ch
    return out


def hand_at(ox, oy, m='B', h='L'):
    return stamp(HAND_SHAPE, ox, oy, m, h)


def pad_at(ox, oy, m='B', h='L'):
    return stamp(PAD_SHAPE, ox, oy, m, h)


def make_hand(bx, by, m='B', h='L'):
    """左手小圆环：贴在身体左侧约 (bx, by)。down 贴身；back/fwd 随跑步微摆；
    up 抬到身侧上方；swing 脱离身体飞到左侧空中（攻击/跑攻挥击帧，与原有角色一致）。"""
    return {
        'down': compose(hand_at(bx, by, m, h)),
        'back': compose(hand_at(bx - 1, by - 1, m, h)),
        'fwd': compose(hand_at(bx + 1, by + 1, m, h)),
        'up': compose(hand_at(bx, by - 4, m, h)),
        'swing': compose(hand_at(2, 14, m, h)),
    }


def make_legs(m='B', h='L'):
    """双脚短圆脚垫：stand 标准站姿（x9..13 / x19..23，y28..31）；
    strideA/B 跑动交替（一脚落地前踏、一脚收拢抬起 1px）；tuck 跳落收脚；wide 落地/蓄力宽站。"""
    return {
        'stand': compose(pad_at(9, 28, m, h), pad_at(19, 28, m, h)),
        'strideA': compose(pad_at(10, 28, m, h), pad_at(18, 27, m, h)),
        'strideB': compose(pad_at(10, 27, m, h), pad_at(18, 28, m, h)),
        'tuck': compose(pad_at(9, 26, m, h), pad_at(19, 26, m, h)),
        'wide': compose(pad_at(8, 28, m, h), pad_at(20, 28, m, h)),
    }


# ============================================================================
# 白桶（白色垃圾桶）
# ============================================================================
BIN_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 255, 255, 255),      # 桶身高光
    'L': (238, 245, 252, 255),      # 桶身亮白
    'B': (210, 224, 240, 255),      # 桶身中灰蓝
    'S': (166, 188, 214, 255),      # 桶身暗部
    'D': (116, 140, 174, 255),      # 桶身深暗
    'P': (255, 176, 192, 255),      # 腮红
    'G': (34, 176, 140, 255),       # 回收徽记青绿
    'g': (20, 118, 98, 255),        # 回收徽记暗青
    'H': (242, 249, 255, 255),      # 桶盖高光
    'C': (178, 210, 240, 255),      # 桶盖亮蓝灰
    'F': (124, 160, 204, 255),      # 桶盖暗部
    'E': (82, 116, 162, 255),       # 桶盖深暗
    'X': (40, 52, 82, 255),         # 桶口内部深色
    'x': (74, 90, 128, 255),        # 桶口内部亮边
    'N': (58, 82, 150, 255),        # 旧靴色（保留占位）
    'n': (112, 142, 206, 255),      # 旧靴高光（保留占位）
    'K': (32, 44, 88, 255),         # 旧靴暗部（保留占位）
    'k': (26, 36, 74, 255),         # 旧靴最深（保留占位）
}

BIN_BODY = [
    # 桶身（12 宽 x 18 高，右侧 4 列做圆柱暗面渐变）
    (10, 9, """
SSSSSSSSSSSS
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
WLLLLLLLBBSD
.WLLLLLLBBS.
..WLLLLLBS..
"""),
    # 眼睛（6x6 圆角黑块）
    (13, 11, """
.####.
######
######
######
######
.####.
"""),
    # 腮红
    (11, 14, "PP"),
    (19, 14, "PP"),
    # 回收三角徽记（青绿空心三角）
    (12, 19, """
...GG...
..GGGG..
.GG..GG.
GG....GG
GGGGGGGG
"""),
]

BIN_LIDS = {
    'closed': [
        (8, 3, """
.......HH.......
......HCCF......
....HHCCCCFF....
..HHCCCCCCCCFF..
.HHCCCCCCCCCCFF.
HHCCCCCCCCCCCCFF
"""),
    ],
    'open': [
        (8, 2, """
.......HH.......
......HCCF......
....HHCCCCFF....
..HHCCCCCCCCFF..
.HHCCCCCCCCCCFF.
HHCCCCCCCCCCCCFF
"""),
        (10, 8, """
XXXXXXXXXXXXXX
xXXXXXXXXXXXXx
.XXXXXXXXXXXX.
"""),
    ],
    'tilt': [
        (9, 2, """
.......HH.......
......HCCF......
....HHCCCCFF....
..HHCCCCCCCCFF..
.HHCCCCCCCCCCFF.
HHCCCCCCCCCCCCFF
"""),
        (10, 8, """
XXXXXXXXXXXXXX
xXXXXXXXXXXXXx
.XXXXXXXXXXXX.
"""),
    ],
}

# 小圆环手贴在桶身左缘（身体左侧 x10..12 高光列，环跨 x9..12 / y19..22，避开回收徽记）
BIN_ARMS_L = make_hand(9, 19)
# 原有角色无右手块，仅保留空表（build_atlas 支持缺省 armR）
BIN_ARMS_R = {}
BIN_LEGS = make_legs()


def build_atlas(parts, pal, pose_fn, extras_fn=None, save_path=None):
    """parts: {body:[...], lids:{...}, armL:{...}, armR:{...}, legs:{...}}
    extras_fn(pose, dx, dy, lid_off) -> list of (ox, oy, text)
    """
    poses = pose_fn()
    out = Image.new('RGBA', (FRAME * FRAMES, FRAME), (0, 0, 0, 0))
    for fi, pose in enumerate(poses):
        dx, dy = pose['dx'], pose['dy']
        comp = {}

        def blit(piece, sx=0, sy=0, color_map=None):
            for (x, y), c in piece.items():
                nx, ny = x + sx, y + sy
                if 0 <= nx < FRAME and 0 <= ny < FRAME:
                    comp[(nx, ny)] = (color_map or {}).get(c, c)

        # 1) 双脚（仅随 dx 平移，不随身体浮动）
        legs_ox, legs_oy, legs_txt = parts['legs'][pose['legs']]
        blit(parse(legs_txt, legs_ox, legs_oy, pal), dx, 0)
        # 2) 身体（仅随 dx/dy 平移；眼睛/腮红/徽记随身体）
        for (bo, boy, txt) in parts['body']:
            blit(parse(txt, bo, boy, pal), dx, dy)
        # 3) 双手（左：小圆环手；右：可选，原有角色无右手，仅挥击/冲刺等姿态按需提供）
        al = parts['armL'][pose['armL']]
        blit(parse(al[2], al[0], al[1], pal), dx, dy)
        ar = parts.get('armR', {}).get(pose['armR'])
        if ar:
            blit(parse(ar[2], ar[0], ar[1], pal), dx, dy)
        # 4) 桶盖（自带内部偏移）
        lid_off = (0, 0)
        for (lo, loy, txt) in parts['lids'][pose['lid']]:
            blit(parse(txt, lo, loy, pal), dx, dy)
        # 5) 皮肤额外手绘（随身体）
        if extras_fn is not None:
            for (eo, eoy, txt, dx2, dy2, epal) in extras_fn(pose, parts['lids'][pose['lid']], (dx, dy)):
                ep = epal or pal
                blit(parse(txt, eo, eoy, ep), dx2, dy2)
        # 6) 外沿自动 1px 黑描边（先基于原始实体像素收集描边点，再统一写入，避免描边像素二次扩散）
        solid = set(comp.keys())
        outline = []
        for y in range(FRAME):
            for x in range(FRAME):
                if (x, y) in solid:
                    continue
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if (nx, ny) in solid:
                        outline.append((x, y))
                        break
        for pos in outline:
            comp[pos] = BLACK
        for (x, y), c in comp.items():
            out.putpixel((fi * FRAME + x, y), c)
    if save_path:
        out.save(save_path)
    return out


def bin_parts():
    return {
        'body': BIN_BODY,
        'lids': BIN_LIDS,
        'armL': BIN_ARMS_L,
        'legs': BIN_LEGS,
    }


def build_baitong(save=True):
    path = os.path.join(CHAR_DIR, 'Baitong.png') if save else None
    return build_atlas(bin_parts(), BIN_PAL, pose_table, None, path)


# ============================================================================
# 黄金桶（白桶手绘皮肤：金身 + 红宝石徽记 + 盖顶金冠 + 闪光）
# ============================================================================
GOLD_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 247, 200, 255),      # 金身最亮高光
    'L': (252, 226, 132, 255),      # 金身亮金
    'B': (228, 178, 68, 255),       # 金身中金
    'S': (170, 118, 34, 255),       # 金身暗金
    'D': (110, 70, 18, 255),        # 金身深暗
    'P': (255, 150, 132, 255),      # 腮红
    'G': (236, 62, 74, 255),        # 红宝石亮面
    'g': (150, 24, 44, 255),        # 红宝石暗面
    'H': (255, 250, 214, 255),      # 金盖高光
    'C': (252, 216, 112, 255),      # 金盖亮金
    'F': (206, 148, 44, 255),       # 金盖暗金
    'E': (136, 88, 22, 255),        # 金盖深暗
    'X': (48, 26, 14, 255),         # 桶口内部深棕
    'x': (96, 58, 24, 255),         # 桶口内部亮边
    'N': (88, 42, 30, 255),         # 靴子棕红
    'n': (152, 84, 54, 255),        # 靴子高光
    'K': (52, 22, 18, 255),         # 靴子暗部
    'k': (38, 14, 12, 255),         # 靴子最深
}

# 金冠 / 宝石 / 闪光（皮肤额外小调色板）
GOLD_EX_PAL = {
    'Y': (255, 240, 150, 255),      # 冠亮金
    'y': (238, 188, 56, 255),       # 冠中金
    'o': (166, 108, 24, 255),       # 冠暗金
    'R': (240, 72, 84, 255),        # 红宝石
    'r': (255, 186, 190, 255),      # 红宝石高光
    'w': (255, 255, 255, 255),      # 闪光白
    'v': (255, 248, 196, 255),      # 闪光淡金
}

GOLD_CROWN = [
    (12, 1, """
Y.Y.Y.Y.Y
YYYYYYYYY
yyyRrRyyy
ooooooooo
"""),
]

GOLD_SPARK_A = [
    (2, 7, """
.w.
wvw
.w.
"""),
    (28, 13, """
.w.
wvw
.w.
"""),
]
GOLD_SPARK_B = [
    (2, 12, """
w.w
.v.
w.w
"""),
    (28, 6, """
.w.
.v.
.w.
"""),
]


def gold_extras(pose, lid_pieces, d):
    out = []
    for ox, oy, txt in GOLD_CROWN:
        out.append((ox, oy, txt, d[0], d[1], GOLD_EX_PAL))
    sparks = GOLD_SPARK_A if (pose['dx'] + pose['dy']) % 2 == 0 else GOLD_SPARK_B
    for ox, oy, txt in sparks:
        out.append((ox, oy, txt, d[0], d[1], GOLD_EX_PAL))
    return out


def build_baitong_gold(save=True):
    path = os.path.join(CHAR_DIR, 'Baitong_Gold.png') if save else None
    return build_atlas(bin_parts(), GOLD_PAL, pose_table, gold_extras, path)


# ============================================================================
# 饭团（三角饭团：海苔腰封）
# ============================================================================
FAN_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 255, 248, 255),      # 米粒高光
    'L': (246, 247, 236, 255),      # 米饭亮白
    'B': (220, 228, 214, 255),      # 米饭中灰绿
    'S': (176, 192, 180, 255),      # 米饭暗部
    'D': (128, 148, 142, 255),      # 米饭深暗
    'P': (255, 168, 176, 255),      # 腮红
    'X': (0, 0, 0, 255),            # 大眼
    'N': (26, 42, 34, 255),         # 海苔深绿黑
    'n': (52, 80, 60, 255),         # 海苔亮面
    'K': (12, 24, 20, 255),         # 海苔最深
    'F': (92, 66, 46, 255),         # 酱油小靴
    'f': (140, 108, 80, 255),       # 靴子高光
    'T': (50, 34, 24, 255),         # 靴子暗部
}

FAN_BODY = [
    # 饭团主体（22 宽 x 24 高，底部海苔腰封单独一层覆盖）
    (5, 4, """
.........LLLL.........
.......WWLLLLBS.......
......WLLLLLLLBS......
.....WLLLLLLLLLBS.....
....WLLLLLLLLLLLBS....
...WLLLLLLLLLLLLLBS...
..WLLLLLLLLLLLLLLLBS..
..WLLLLLLLLLLLLLLLBS..
.WLLLLLLLLLLLLLLLLLBS.
.WLLLLLLLLLLLLLLLLLBS.
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
WLLLLLLLLLLLLLLLLLLLBS
.WLLLLLLLLLLLLLLLLLBS.
..WLLLLLLLLLLLLLLLBS..
...SWLLLLLLLLLLLLBS...
.....BLLLLLLLLLLB.....
"""),
    # 大眼（7x7 圆角）
    (12, 10, """
..###..
.#####.
#######
#######
#######
.#####.
..###..
"""),
    # 腮红
    (9, 16, "PP"),
    (21, 16, "PP"),
    # 海苔腰封（底部中间）
    (11, 20, """
..NNNNNN..
.NnnnnnnN.
NnnnnnnnnN
NnnnnnnnnN
NnnnnnnnnN
NnnnnnnnnN
NnnnnnnnnN
NNNNNNNNNN
"""),
]

FAN_LIDS = {
    'closed': [],
    'open': [],
    'tilt': [],
}

# 小圆环手贴在饭团左缘（身体 x5 起，环跨 x6..9 / y19..22，避开海苔腰封）
FAN_ARMS_L = make_hand(6, 19)
FAN_ARMS_R = {}
FAN_LEGS = make_legs()


def fan_parts():
    return {
        'body': FAN_BODY,
        'lids': FAN_LIDS,
        'armL': FAN_ARMS_L,
        'legs': FAN_LEGS,
    }


def build_fantuan(save=True):
    path = os.path.join(CHAR_DIR, 'Fantuan.png') if save else None
    return build_atlas(fan_parts(), FAN_PAL, pose_table, None, path)


# ============================================================================
# 三文鱼饭团（饭团手绘皮肤：三文鱼粉米身 + 鱼片/鱼籽/紫苏叶顶饰）
# ============================================================================
SALMON_PAL = dict(FAN_PAL)
SALMON_PAL.update({
    'W': (255, 236, 230, 255),      # 三文鱼米身高光
    'L': (252, 196, 184, 255),      # 三文鱼粉亮面
    'B': (236, 154, 142, 255),      # 三文鱼粉中调
    'S': (200, 116, 112, 255),      # 三文鱼粉暗部
    'D': (152, 80, 88, 255),        # 三文鱼粉深暗
    'P': (255, 116, 122, 255),      # 腮红
    'N': (30, 62, 42, 255),         # 紫苏叶深绿
    'n': (66, 122, 74, 255),        # 紫苏叶亮绿
    'K': (16, 38, 28, 255),         # 海苔/叶最深
    'F': (120, 62, 48, 255),        # 靴子赤褐
    'f': (172, 104, 80, 255),       # 靴子高光
    'T': (70, 32, 26, 255),         # 靴子暗部
})

SALMON_EX_PAL = {
    'A': (255, 140, 86, 255),       # 三文鱼橙
    'a': (255, 186, 136, 255),      # 三文鱼亮橙
    'O': (214, 88, 52, 255),        # 三文鱼暗橙
    'w': (255, 238, 226, 255),      # 鱼肉脂肪白纹
    'G': (98, 190, 104, 255),       # 紫苏叶亮绿
    'g': (56, 140, 76, 255),        # 紫苏叶暗绿
    'R': (255, 108, 60, 255),       # 鱼籽亮橙
    'r': (255, 176, 104, 255),      # 鱼籽高光
}

SALMON_TOPPING = [
    # 紫苏叶（垫在鱼片左后）
    (7, 2, """
..GGg.
.GGggG
Ggg.Gg
.g...g
"""),
    # 三文鱼片（横搭在饭团顶）
    (10, 1, """
..OOAAaaAAOO..
.OAAwwAAwwAAO.
OAwwAAaaAAwwAO
OAAaaAAaaAAaaO
.OOAAaaAAaaOO.
..OOOAAAAOOO..
"""),
]

SALMON_ROE = [
    (21, 6, "Rr\nr."),
    (23, 8, "rR\n.R"),
    (25, 5, ".R\nRr"),
]


def salmon_extras(pose, lid_pieces, d):
    out = []
    for ox, oy, txt in SALMON_TOPPING:
        out.append((ox, oy, txt, d[0], d[1], SALMON_EX_PAL))
    # 鱼籽随帧轻微跳动（奇数帧右移 1px）
    jx = 1 if (pose['dx'] + pose['dy']) % 2 else 0
    for ox, oy, txt in SALMON_ROE:
        out.append((ox + jx, oy, txt, d[0], d[1], SALMON_EX_PAL))
    return out


def build_fantuan_salmon(save=True):
    path = os.path.join(CHAR_DIR, 'Fantuan_Salmon.png') if save else None
    return build_atlas(fan_parts(), SALMON_PAL, pose_table, salmon_extras, path)


# ============================================================================
# 蘑菇（红伞白点蘑菇 + 奶油菌柄，星夜蘑菇皮肤）
# ============================================================================
MOG_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 252, 242, 255),      # 菌柄奶油高光
    'L': (250, 238, 214, 255),      # 菌柄奶油亮面 / 手脚高光
    'B': (232, 208, 168, 255),      # 菌柄奶油暗面 / 手脚主色
    'S': (196, 162, 118, 255),      # 菌柄深暗
    'D': (142, 106, 72, 255),       # 菌柄最深
    'P': (255, 168, 166, 255),      # 腮红
    'R': (224, 68, 64, 255),        # 菌盖红
    'r': (172, 40, 52, 255),        # 菌盖暗红
    'H': (255, 132, 118, 255),      # 菌盖高光
    'C': (255, 246, 238, 255),      # 菌盖白点 / 徽记白点
    'E': (104, 28, 40, 255),        # 菌盖底暗
    'T': (248, 214, 178, 255),      # 开盖菌褶亮
    't': (198, 152, 112, 255),      # 开盖菌褶暗
    'Y': (255, 214, 84, 255),       # 备用黄
    'G': (102, 184, 84, 255),       # 叶绿
    'g': (52, 128, 56, 255),        # 叶暗绿
}

# 菌柄（奶油渐变圆柱，x10..21；y22..26 鼓一圈 14 宽）
MOG_STEM_TXT = '\n'.join(['WLLLLLLLLBBS'] * 11)          # y11..21, 12 宽
MOG_BELLY_TXT = '\n'.join(['WLLLLLLLLLLBBS'] * 4)        # y22..25, 14 宽
MOG_BODY = [
    (10, 11, MOG_STEM_TXT),
    (9, 22, MOG_BELLY_TXT),
    (9, 26, 'WLLLLLLLLLLBBS'),
    (10, 27, 'WLLLLLLLLBBS'),
    # 大眼（6x6 圆角黑块）
    (13, 14, """
.####.
######
######
######
######
.####.
"""),
    (11, 19, "PP"),
    (19, 19, "PP"),
    # 胸前迷你蘑菇徽记（红伞白点 + 奶油柄）
    (12, 21, """
..RRRR..
.RCRRCR.
RRRRRRRR
rrrrrrrr
..WLLB..
..BBBB..
"""),
]

# 菌盖（24 宽穹顶，x4..27；白色斑点叠加）
MOG_DOME = [
    '..........RRRR..........',
    '........RRRRRRRR........',
    '......RRHHRRRRRRrr......',
    '.....RRHHHRRRRRRRrr.....',
    '....RRHHHRRRRRRRRRrr....',
    '...RRHHHRRRRRRRRRRRrr...',
    '..RRHHHRRRRRRRRRRRRRrr..',
    '.RRHHHRRRRRRRRRRRRRRRrr.',
    'RRHHHRRRRRRRRRRRRRRRRRrr',
    'rrrrrrrrrrrrrrrrrrrrrrrr',
]
MOG_SPOT_A = ['.CC.', 'CCCC', 'CCCC', '.CC.']
MOG_SPOT_B = ['.CC.', 'CCCC', '.CC.']
MOG_SPOT_C = ['CC', 'CC']


def _mog_cap(ox, oy, gills=False):
    pieces = [
        raw_stamp(MOG_DOME, ox, oy),
        raw_stamp(MOG_SPOT_A, ox + 7, oy + 3),
        raw_stamp(MOG_SPOT_B, ox + 13, oy + 4),
        raw_stamp(MOG_SPOT_C, ox + 9, oy + 7),
    ]
    if gills:
        pieces.append(raw_stamp([
            'TTTTTTTTTTTTTTTT',
            'tttttttttttttttt',
        ], ox + 4, oy + 10))
    return compose(*pieces)


MOG_LIDS = {
    'closed': [_mog_cap(4, 2)],
    'open': [_mog_cap(4, 0, gills=True)],
    'tilt': [_mog_cap(6, 4)],
}

MOG_STARRY_PAL = dict(MOG_PAL)
MOG_STARRY_PAL.update({
    'W': (236, 240, 255, 255),      # 星夜菌柄月光高光
    'L': (208, 220, 255, 255),      # 淡蓝紫亮面
    'B': (158, 174, 240, 255),      # 蓝紫中调 / 手脚主色
    'S': (110, 126, 206, 255),      # 蓝紫暗部
    'D': (68, 78, 152, 255),        # 蓝紫深暗
    'P': (255, 170, 214, 255),      # 腮红
    'R': (64, 56, 148, 255),        # 靛紫菌盖
    'r': (36, 30, 92, 255),         # 菌盖暗紫
    'H': (122, 118, 236, 255),      # 菌盖亮紫
    'C': (255, 240, 164, 255),      # 星光斑点（暖黄）
    'E': (32, 26, 84, 255),         # 菌盖底暗
    'T': (176, 180, 255, 255),      # 开盖菌褶亮
    't': (108, 108, 204, 255),      # 开盖菌褶暗
    'Y': (255, 244, 190, 255),      # 徽记亮黄
    'G': (128, 226, 196, 255),      # 荧光叶绿
    'g': (64, 152, 148, 255),       # 荧光暗绿
})

MOG_STARRY_EX = {
    'y': (255, 238, 150, 255),      # 星芒淡金
    'w': (255, 255, 255, 255),      # 星芯白
    'b': (150, 224, 255, 255),      # 星芒冰蓝
}
MOG_SPARK_PLUS = ['.y.', 'ywy', '.y.']
MOG_SPARK_COOL = ['.b.', 'bwb', '.b.']
MOG_SPARK_X = ['y.y', '.w.', 'y.y']
MOG_SPARK_A = [(2, 5, MOG_SPARK_PLUS), (28, 9, MOG_SPARK_COOL), (27, 23, MOG_SPARK_PLUS)]
MOG_SPARK_B = [(1, 11, MOG_SPARK_COOL), (28, 4, MOG_SPARK_PLUS), (3, 24, MOG_SPARK_X)]


def mog_starry_extras(pose, lid_pieces, d):
    out = []
    sparks = MOG_SPARK_A if (pose['dx'] + pose['dy']) % 2 == 0 else MOG_SPARK_B
    for ox, oy, shape in sparks:
        out.append((ox, oy, '\n'.join(shape), d[0], d[1], MOG_STARRY_EX))
    return out


def mog_parts():
    return {
        'body': MOG_BODY,
        'lids': MOG_LIDS,
        'armL': make_hand(9, 20),
        'legs': make_legs(),
    }


def build_mogu(save=True):
    path = os.path.join(CHAR_DIR, 'Mogu.png') if save else None
    return build_atlas(mog_parts(), MOG_PAL, pose_table, None, path)


def build_mogu_starry(save=True):
    path = os.path.join(CHAR_DIR, 'Mogu_Starry.png') if save else None
    return build_atlas(mog_parts(), MOG_STARRY_PAL, pose_table, mog_starry_extras, path)


# ============================================================================
# 布丁（焦糖布丁 + 樱桃，草莓布丁皮肤）
# ============================================================================
PUD_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 252, 236, 255),      # 蛋奶高光
    'L': (255, 238, 178, 255),      # 蛋奶亮面 / 手脚高光
    'B': (250, 212, 124, 255),      # 蛋奶暗面 / 手脚主色
    'S': (224, 172, 82, 255),       # 蛋奶深暗
    'D': (168, 116, 48, 255),       # 蛋奶最深
    'P': (255, 160, 156, 255),      # 腮红
    'C': (196, 112, 44, 255),       # 焦糖主色
    'c': (140, 74, 26, 255),        # 焦糖暗色
    'H': (244, 176, 86, 255),       # 焦糖高光
    'E': (92, 46, 16, 255),         # 焦糖最深
    'R': (224, 48, 62, 255),        # 樱桃红
    'r': (156, 26, 46, 255),        # 樱桃暗
    'h': (255, 150, 156, 255),      # 樱桃高光
    'Y': (255, 214, 84, 255),       # 花蕊黄
    'G': (96, 178, 86, 255),        # 叶绿
    'g': (48, 120, 56, 255),        # 叶暗
}

# 布丁蛋奶体（梯形圆底：14→16→18 宽，底收 16→12）
PUD_BODY = [
    (9, 10, '\n'.join(['WLLLLLLLLLLBBS'] * 3)),          # y10..12, 14 宽
    (8, 13, '\n'.join(['WLLLLLLLLLLLLBBS'] * 3)),        # y13..15, 16 宽
    (7, 16, '\n'.join(['WLLLLLLLLLLLLLLBBS'] * 10)),     # y16..25, 18 宽
    (8, 26, 'WLLLLLLLLLLLLBBS'),                         # y26, 16 宽
    (10, 27, 'WLLLLLLLLBBS'),                            # y27, 12 宽
    # 大眼（6x6 圆角黑块）
    (13, 15, """
.####.
######
######
######
######
.####.
"""),
    (11, 20, "PP"),
    (19, 20, "PP"),
    # 胸前香草花徽记
    (14, 23, """
.W.W.
WWWWW
.WYW.
"""),
]

PUD_CAP_DOME = [
    '......CCCCCC......',        # y5
    '....CCHHCCCCcc....',        # y6
    '..CCHHCCCCCCCCcc..',        # y7
    '.CCHHCCCCCCCCCCcc.',        # y8
    'CCHHCCCCCCCCCCCCcc',        # y9
    'CHHCCCCCCCCCCCCCcc',        # y10
    'CCCCCCCCCCCCCCCCCC',        # y11
]
PUD_CHERRY = [
    '.hRR.',
    'hRRRr',
    'hRRrr',
    '.rrr.',
]


def _pud_lid(dx, dy):
    pieces = [
        raw_stamp(PUD_CAP_DOME, 7 + dx, 5 + dy),
        raw_stamp(PUD_CHERRY, 14 + dx, 2 + dy),
        raw_stamp(['gG'], 16 + dx, 1 + dy),              # 樱桃梗/小叶
        raw_stamp(['CC', 'CC', 'cc'], 10 + dx, 12 + dy),  # 左滴落
        raw_stamp(['CCC', 'CCc'], 15 + dx, 12 + dy),      # 中滴落
        raw_stamp(['CC', 'CC', 'CC', 'cc'], 21 + dx, 12 + dy),  # 右长滴落
    ]
    return compose(*pieces)


PUD_LIDS = {
    'closed': [_pud_lid(0, 0)],
    'open': [_pud_lid(0, -1)],
    'tilt': [_pud_lid(2, 0)],
}

PUD_BERRY_PAL = dict(PUD_PAL)
PUD_BERRY_PAL.update({
    'W': (255, 250, 246, 255),      # 草莓牛奶高光
    'L': (255, 224, 228, 255),      # 草莓粉亮面 / 手脚高光
    'B': (250, 182, 192, 255),      # 草莓粉暗面 / 手脚主色
    'S': (226, 132, 150, 255),      # 草莓粉深暗
    'D': (170, 84, 106, 255),       # 草莓粉最深
    'P': (255, 120, 140, 255),      # 腮红
    'C': (232, 64, 86, 255),        # 草莓酱主色
    'c': (166, 28, 52, 255),        # 草莓酱暗色
    'H': (255, 150, 160, 255),      # 草莓酱高光
    'E': (110, 16, 36, 255),        # 草莓酱最深
    'R': (232, 44, 66, 255),        # 草莓红
    'r': (160, 20, 44, 255),        # 草莓暗
    'h': (255, 168, 176, 255),      # 草莓高光
    'Y': (255, 228, 120, 255),      # 花蕊黄
    'G': (108, 196, 104, 255),      # 叶绿
    'g': (52, 132, 64, 255),        # 叶暗
})

PUD_BERRY_EX = {
    'w': (255, 244, 246, 255),      # 糖霜白
    'y': (255, 226, 136, 255),      # 奶油黄
    'p': (255, 170, 196, 255),      # 糖珠粉
}
PUD_BERRY_SPARK = ['.w.', 'wyw', '.w.']


def pud_berry_extras(pose, lid_pieces, d):
    out = []
    odd = (pose['dx'] + pose['dy']) % 2
    if odd == 0:
        sprink = [(12, 24, 'y'), (13, 25, 'w'), (20, 24, 'p'), (21, 23, 'y')]
        sparks = [(2, 5), (28, 10)]
    else:
        sprink = [(12, 25, 'p'), (13, 24, 'y'), (20, 23, 'w'), (21, 24, 'p')]
        sparks = [(1, 11), (28, 4)]
    for ox, oy, ch in sprink:
        out.append((ox, oy, ch, d[0], d[1], PUD_BERRY_EX))
    for ox, oy in sparks:
        out.append((ox, oy, '\n'.join(PUD_BERRY_SPARK), d[0], d[1], PUD_BERRY_EX))
    return out


def pud_parts():
    return {
        'body': PUD_BODY,
        'lids': PUD_LIDS,
        'armL': make_hand(7, 19),
        'legs': make_legs(),
    }


def build_buding(save=True):
    path = os.path.join(CHAR_DIR, 'Buding.png') if save else None
    return build_atlas(pud_parts(), PUD_PAL, pose_table, None, path)


def build_buding_berry(save=True):
    path = os.path.join(CHAR_DIR, 'Buding_Berry.png') if save else None
    return build_atlas(pud_parts(), PUD_BERRY_PAL, pose_table, pud_berry_extras, path)


if __name__ == '__main__':
    for name, fn in (('Baitong', build_baitong),
                     ('Baitong_Gold', build_baitong_gold),
                     ('Fantuan', build_fantuan),
                     ('Fantuan_Salmon', build_fantuan_salmon),
                     ('Mogu', build_mogu),
                     ('Mogu_Starry', build_mogu_starry),
                     ('Buding', build_buding),
                     ('Buding_Berry', build_buding_berry)):
        img = fn()
        print('saved', name, img.size)
