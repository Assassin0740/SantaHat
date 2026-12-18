#!/usr/bin/env python3
"""gen_new_chars.py — 新增原创角色图集生成器（白桶 / 饭团 / 蘑菇 / 布丁，各含经典 + 手绘皮肤）。

输出（assets/image/character/，均 1472x32，46 帧 32x32，帧区间与现有角色一致）：
  Baitong.png          经典白桶（白色垃圾桶：蓝灰盖 + 回收徽记）
  Baitong_Gold.png     黄金桶（金身金盖 + 红色回收徽记 + 棕红靴，纯换色）
  Fantuan.png          经典饭团（三角饭团：海苔腰封 + 腮红）
  Fantuan_Salmon.png   三文鱼饭团（三文鱼橙粉米身 + 深绿海苔 + 赤褐小靴，纯换色）
  Mogu.png             经典蘑菇（圆润红伞白点菌盖 + 奶油菌柄 + 大圆眼，开盖露菌褶）
  Mogu_Starry.png      星夜蘑菇（靛紫菌盖 + 暖金星光斑点 + 月光蓝菌柄，纯换色）
  Buding.png           经典布丁（蛋奶梯形布丁 + 焦糖滴落 + 樱桃 + 香草花徽记）
  Buding_Berry.png     草莓布丁（草莓粉布丁 + 草莓酱滴落 + 红樱桃，纯换色）

注：皮肤角色与经典角色共用同一套像素骨架与轮廓（每帧 alpha 完全一致），只替换调色板，
不叠加任何顶饰/额外像素；身侧闪光改由 View 世界层按皮肤外置绘制（闪烁且跟随角色），
避免闪光随精灵帧闪烁或遮挡身体。

做法：分层像素骨架（身体/眼腮徽记/桶盖/左手小圆环/双脚短圆脚垫）+ 46 帧姿态表（待机/
跑/攻击/冲刺/蓄力/跑攻/跳/落/落地），逐帧合成后自动在透明外沿补 1px 黑描边；皮肤只换调色板。手/脚造型沿用原有角色（Lazi/Leizi/Qiezi/Taozi）的小圆环手（4x4，2x2 内芯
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
    """左手小圆环：压在身体左缘上（沿用原画 Taozi/Lazi/Leizi/Qiezi 的画法：环右半嵌进身体轮廓、
    只向左突出约 1px，而不是整只环悬在身体外侧）。bx 取「身体轮廓左描边列 - 1」，
    手环跨 bx..bx+3（左缘 bx 比轮廓列 bx+1 突出 1px，内芯/右缘压在轮廓列与身体内）。
    down 贴身；back 上抬 1px；fwd 向右下收 1px；up 沿身侧上抬 4px；
    swing 脱离身体飞到左上肩外侧（攻击/跑攻甩击帧，与身体左缘相邻不飘远）。"""
    return {
        'down': compose(hand_at(bx, by, m, h)),
        'back': compose(hand_at(bx, by - 1, m, h)),
        'fwd': compose(hand_at(bx + 1, by + 1, m, h)),
        'up': compose(hand_at(bx, by - 4, m, h)),
        'swing': compose(hand_at(bx - 2, 16, m, h)),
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

# 小圆环手压在桶身左缘（与身体左描边 x9 重叠、只突出 1px：环跨 x8..11 / y19..22，与原画 Taozi/Lazi 一致）
BIN_ARMS_L = make_hand(8, 19)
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
        # 6) 外沿自动 1px 黑描边（先基于非黑实体像素收集描边点，再统一写入，避免描边像素二次扩散；
        #    模板自带的 '#'（小圆环手/脚垫的 1px 描边）不作为种子，避免在已有描边外再描一圈）
        solid = set(pos for pos, c in comp.items() if c != BLACK)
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
# 黄金桶（白桶换色皮肤：金身金盖 + 红色回收徽记 + 棕红靴；不叠加金冠等额外像素，身侧星芒由 View 外置绘制）
# ============================================================================
GOLD_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 252, 224, 255),      # 金身最亮高光
    'L': (255, 226, 112, 255),      # 金身亮金
    'B': (232, 176, 52, 255),       # 金身中金
    'S': (174, 112, 28, 255),       # 金身暗金
    'D': (108, 62, 18, 255),        # 金身深暗
    'P': (255, 150, 132, 255),      # 腮红
    'G': (240, 58, 66, 255),        # 红宝石亮面
    'g': (150, 22, 40, 255),        # 红宝石暗面
    'H': (255, 248, 206, 255),      # 金盖高光
    'C': (247, 204, 78, 255),       # 金盖亮金
    'F': (196, 134, 34, 255),       # 金盖暗金
    'E': (124, 76, 18, 255),        # 金盖深暗
    'X': (48, 26, 14, 255),         # 桶口内部深棕
    'x': (96, 58, 24, 255),         # 桶口内部亮边
    'N': (98, 44, 28, 255),         # 靴子棕红
    'n': (160, 86, 48, 255),        # 靴子高光
    'K': (54, 22, 16, 255),         # 靴子暗部
    'k': (36, 12, 10, 255),         # 靴子最深
}

def build_baitong_gold(save=True):
    path = os.path.join(CHAR_DIR, 'Baitong_Gold.png') if save else None
    return build_atlas(bin_parts(), GOLD_PAL, pose_table, None, path)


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

# 小圆环手压在饭团左缘（与身体左描边 x4 重叠、只突出 1px：环跨 x3..6 / y19..22）
FAN_ARMS_L = make_hand(3, 19)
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
# 三文鱼饭团（饭团换色皮肤：三文鱼粉米身 + 深绿海苔 + 赤褐小靴；不叠加鱼片/鱼籽/紫苏叶等额外像素）
# ============================================================================
SALMON_PAL = dict(FAN_PAL)
SALMON_PAL.update({
    'W': (255, 210, 196, 255),      # 三文鱼米身高光
    'L': (248, 170, 152, 255),      # 三文鱼橙粉亮面
    'B': (232, 130, 118, 255),      # 三文鱼橙粉中调
    'S': (194, 98, 96, 255),        # 三文鱼橙粉暗部
    'D': (144, 68, 78, 255),        # 三文鱼橙粉深暗
    'P': (255, 116, 122, 255),      # 腮红
    'N': (30, 62, 42, 255),         # 紫苏叶深绿
    'n': (66, 122, 74, 255),        # 紫苏叶亮绿
    'K': (16, 38, 28, 255),         # 海苔/叶最深
    'F': (120, 62, 48, 255),        # 靴子赤褐
    'f': (172, 104, 80, 255),       # 靴子高光
    'T': (70, 32, 26, 255),         # 靴子暗部
})

def build_fantuan_salmon(save=True):
    path = os.path.join(CHAR_DIR, 'Fantuan_Salmon.png') if save else None
    return build_atlas(fan_parts(), SALMON_PAL, pose_table, None, path)


# ============================================================================
# 蘑菇（红伞白点蘑菇 + 奶油菌柄，星夜蘑菇皮肤）
#   重绘：圆润饱满的穹顶菌盖（去掉原来的尖顶）+ 3 颗非对称椭圆白点 + 左上高光/右下暗部；
#   菌柄上窄下鼓（弧形收底）+ 大圆眼（去掉腮红与胸前徽记）；掀盖露菌褶；
#   左侧小圆环手 + 底部短圆脚垫。剪影为「圆伞盖 + 菌柄 + 双脚」，一眼可辨是蘑菇。
# ============================================================================
MOG_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 252, 242, 255),      # 菌柄高光
    'L': (250, 238, 214, 255),      # 菌柄亮面 / 手脚高光
    'B': (232, 208, 168, 255),      # 菌柄中调 / 手脚主色
    'S': (196, 162, 118, 255),      # 菌柄暗部
    'D': (142, 106, 72, 255),       # 菌柄深暗
    'R': (224, 68, 64, 255),        # 菌盖红
    'r': (172, 40, 52, 255),        # 菌盖暗红（右侧与盖沿暗部）
    'H': (255, 132, 118, 255),      # 菌盖亮高光（左上）
    'h': (255, 176, 162, 255),      # 菌盖柔和高光
    'C': (255, 246, 238, 255),      # 奶白圆斑
    'E': (104, 28, 40, 255),        # 菌盖底暗
    'T': (248, 214, 178, 255),      # 开盖菌褶亮
    't': (198, 152, 112, 255),      # 开盖菌褶暗
}

# 菌柄（奶油渐变，上窄下鼓 8→14→10 宽，弧形收底；y14..27）
MOG_STEM_ROWS = [
    (14, 12, 'WLLBBSSD'),
    (15, 12, 'WLLBBSSD'),
    (16, 11, 'WLLLBBSSSD'),
    (17, 11, 'WLLLBBSSSD'),
    (18, 10, 'WLLLLBBSSSSD'),
    (19, 10, 'WLLLLBBSSSSD'),
    (20, 10, 'WLLLLBBSSSSD'),
    (21, 9,  'WLLLLLBBBBSSSD'),
    (22, 9,  'WLLLLLBBBBSSSD'),
    (23, 9,  'WLLLLLBBBBSSSD'),
    (24, 9,  'WLLLLLBBBBSSSD'),
    (25, 10, 'WLLLLBBSSSSD'),
    (26, 10, 'WLLLLBBSSSSD'),
    (27, 11, 'WLLLBBSSSD'),
]
# 大圆眼（6x6 圆角黑块，位于菌柄 y17..22）
MOG_EYE = """
.####.
######
######
######
######
.####.
"""

# 菌盖穹顶（10 行，宽 11→24→21 的圆弧；上排平缓收圆，无尖顶）
MOG_DOME_ROWS = [
    (4,  10, 'HHHHRRRRRRR'),
    (5,  8,  'hHHRRRRRRRRRRRrr'),
    (6,  6,  'hHRRRRRRRRRRRRRRRRrr'),
    (7,  5,  'hHRRRRRRRRRRRRRRRRRRrr'),
    (8,  4,  'hRRRRRRRRRRRRRRRRRRRRrr'),
    (9,  4,  'RRRRRRRRRRRRRRRRRRRRRRrr'),
    (10, 4,  'RRRRRRRRRRRRRRRRRRRRRrrr'),
    (11, 4,  'RRRRRRRRRRRRRRRRRRRRrrr'),
    (12, 4,  'RRRRRRRRRRRRRRRRRRRrrrr'),
    (13, 5,  'rrrrRRRRRRRRRRRRRRrrr'),
]
# 3 颗非对称圆斑：大圆斑（左上 4x4）、中圆斑（右侧 4x3）、小圆斑（左下 3x2）
MOG_SPOT_ROWS = [
    (6,  9,  '.CC.'),
    (7,  9,  'CCCC'),
    (8,  9,  'CCCC'),
    (9,  9,  '.CC.'),
    (8,  16, '.CC.'),
    (9,  16, 'CCCC'),
    (10, 16, '.CC.'),
    (11, 11, '.C.'),
    (12, 11, 'CCC'),
]


def _stamp_rows(rows, dx=0, dy=0):
    """按 (y, x, ascii) 行表写入字符像素（带越界裁剪）。"""
    pix = {}
    for y, x, row in rows:
        for j, ch in enumerate(row):
            if ch in '. ':
                continue
            nx, ny = x + j + dx, y + dy
            if 0 <= nx < FRAME and 0 <= ny < FRAME:
                pix[(nx, ny)] = ch
    return pix


def _txt_pixels(text, ox, oy):
    pix = {}
    for j, row in enumerate(text.strip('\n').split('\n')):
        for i, ch in enumerate(row):
            if ch not in '. ':
                pix[(ox + i, oy + j)] = ch
    return pix


def _mog_cap(dx=0, dy=0):
    return compose(_stamp_rows(MOG_DOME_ROWS + MOG_SPOT_ROWS, dx, dy))


def _mog_gills_open(dx=0, dy=0):
    return compose(_stamp_rows([(12, 10, 'tTTTTTTTTTTt'), (13, 11, 'tTTTTTTTTt')], dx, dy))


def _mog_gills_peek(dx=0, dy=0):
    return compose(_stamp_rows([(13, 10, 'tTTTTTTTTTTt')], dx, dy))


# 菌盖姿态：闭盖 / 微掀（跑跳晃动）/ 掀开露菌褶（攻击、冲刺、跳跃、滑翔）
MOG_LIDS = {
    'closed': [_mog_cap(0, 0)],
    'tilt': [_mog_cap(1, -1), _mog_gills_peek(0, 0)],
    'open': [_mog_cap(0, -2), _mog_gills_open(0, 0)],
}

MOG_BODY = [compose(
    _stamp_rows(MOG_STEM_ROWS),
    _txt_pixels(MOG_EYE, 13, 17),
)]

MOG_STARRY_PAL = dict(MOG_PAL)
MOG_STARRY_PAL.update({
    'W': (240, 243, 255, 255),      # 星夜菌柄月光高光
    'L': (212, 224, 255, 255),      # 淡蓝紫亮面
    'B': (160, 176, 244, 255),      # 蓝紫中调 / 手脚主色
    'S': (110, 126, 210, 255),      # 蓝紫暗部
    'D': (68, 78, 152, 255),        # 蓝紫深暗
    'R': (58, 50, 148, 255),        # 靛紫菌盖
    'r': (32, 26, 88, 255),         # 菌盖暗紫
    'H': (128, 122, 244, 255),      # 菌盖亮紫高光
    'h': (96, 88, 210, 255),        # 菌盖柔和亮紫
    'C': (255, 232, 130, 255),      # 星光斑点（暖金）
    'E': (28, 22, 78, 255),         # 菌盖底暗
    'T': (184, 188, 255, 255),      # 开盖菌褶亮
    't': (112, 112, 212, 255),      # 开盖菌褶暗
})

# 星夜蘑菇身侧的星芒已改由 View 世界层外置绘制（原 MOG_SPARK_A/B 点阵与 MOG_STARRY_EX 调色板移除）。


def mog_parts():
    return {
        'body': MOG_BODY,
        'lids': MOG_LIDS,
        'armL': make_hand(7, 21),
        'legs': make_legs(),
    }


def build_mogu(save=True):
    path = os.path.join(CHAR_DIR, 'Mogu.png') if save else None
    return build_atlas(mog_parts(), MOG_PAL, pose_table, None, path)


def build_mogu_starry(save=True):
    path = os.path.join(CHAR_DIR, 'Mogu_Starry.png') if save else None
    return build_atlas(mog_parts(), MOG_STARRY_PAL, pose_table, None, path)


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
    'W': (255, 242, 244, 255),      # 草莓牛奶高光
    'L': (255, 206, 218, 255),      # 草莓粉亮面 / 手脚高光
    'B': (248, 164, 182, 255),      # 草莓粉暗面 / 手脚主色
    'S': (222, 118, 140, 255),      # 草莓粉深暗
    'D': (162, 72, 98, 255),        # 草莓粉最深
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

# 草莓布丁换色皮肤：草莓粉布丁 + 草莓酱滴落 + 红樱桃；不叠加糖粒等额外像素
# （身侧糖霜星芒由 View 世界层外置绘制）。


def pud_parts():
    return {
        'body': PUD_BODY,
        'lids': PUD_LIDS,
        'armL': make_hand(5, 19),
        'legs': make_legs(),
    }


def build_buding(save=True):
    path = os.path.join(CHAR_DIR, 'Buding.png') if save else None
    return build_atlas(pud_parts(), PUD_PAL, pose_table, None, path)


def build_buding_berry(save=True):
    path = os.path.join(CHAR_DIR, 'Buding_Berry.png') if save else None
    return build_atlas(pud_parts(), PUD_BERRY_PAL, pose_table, None, path)


# ============================================================================
# 灯笼（红灯笼 + 金盖金穗，碧玉灯笼皮肤）
#   圆肚红灯笼（左亮右暗弧面）+ 金色顶盖/底盖 + 底部金穗 + 6x6 大圆眼；
#   顶盖由 lids 驱动：闭盖 / 微抬（跑跳）/ 掀盖露暖光（攻击、冲刺、跳跃、滑翔）。
# ============================================================================
DENG_PAL = {
    '#': (0, 0, 0, 255),
    'H': (255, 126, 104, 255),      # 灯笼红高光
    'L': (255, 86, 72, 255),        # 灯笼红亮面 / 手脚高光
    'R': (226, 56, 52, 255),        # 灯笼红主色 / 手脚主色
    'r': (176, 34, 42, 255),        # 灯笼红暗部
    'D': (118, 22, 34, 255),        # 灯笼红最深
    'Y': (255, 236, 150, 255),      # 金盖高光
    'y': (255, 204, 84, 255),       # 金盖亮金
    'o': (208, 140, 40, 255),       # 金盖暗金
    'O': (140, 84, 24, 255),        # 金盖深金
    'T': (255, 246, 196, 255),      # 掀盖暖光亮芯
    't': (236, 178, 88, 255),       # 掀盖暖光边缘
}

_DENG_TPLS = {
    22: 'LHHLLRRRRRRRRRRRRrrrrD',
    20: 'LHHLLRRRRRRRRRRrrrrD',
    18: 'LHHLLRRRRRRRRrrrrD',
    16: 'LHHLLRRRRRRrrrrD',
    12: 'LHHLLRRRrrrD',
}


def _deng_body_rows():
    spans = [(8, 10, 12), (9, 8, 16), (10, 7, 18), (11, 6, 20)]
    spans += [(y, 5, 22) for y in range(12, 22)]
    spans += [(22, 6, 20), (23, 7, 18), (24, 8, 16), (25, 10, 12)]
    rows = []
    for y, x0, w in spans:
        tpl = _DENG_TPLS[w]
        # 灯笼竖骨：肚身中段在 x11 / x20 压一列暗红，形成竹骨分瓣
        if 10 <= y <= 23:
            chars = list(tpl)
            for rib_x in (11, 20):
                i = rib_x - x0
                if 0 <= i < w:
                    cur = chars[i]
                    if cur == 'H':
                        chars[i] = 'L'
                    elif cur == 'L':
                        chars[i] = 'R'
                    elif cur == 'R':
                        chars[i] = 'r'
            tpl = ''.join(chars)
        rows.append((y, x0, tpl))
    # 底盖（宽唇 + 收口）+ 金穗（垂在两脚之间）
    rows += [
        (26, 9,  'oyYYYYYYYYYooO'),
        (27, 11, 'oYYYYYYyoO'),
        (28, 15, 'yYY'),
        (29, 15, 'yYo'),
        (30, 15, 'yo'),
    ]
    return rows


DENG_EYE = """
.####.
######
######
######
######
.####.
"""

DENG_BODY = [compose(
    _stamp_rows(_deng_body_rows()),
    _txt_pixels(DENG_EYE, 13, 14),
)]


def _gold_row(w, left='y', tail='ooO'):
    return left + 'Y' * (w - len(left) - len(tail)) + tail


def _deng_cap(dx=0, dy=0):
    return compose(_stamp_rows([
        (3, 14, _gold_row(4, 'y', 'o')),
        (4, 12, _gold_row(8, 'y', 'oo')),
        (5, 11, _gold_row(10)),
        (6, 10, _gold_row(12)),
        (7, 9,  _gold_row(14, 'o')),
    ], dx, dy))


def _deng_glow(dx=0, dy=0):
    return compose(_stamp_rows([
        (7, 11, 'tTTTTTTTTt'),
        (8, 12, 'tTTTTTTt'),
    ], dx, dy))


DENG_LIDS = {
    'closed': [_deng_cap(0, 0)],
    'tilt': [_deng_cap(1, -1)],
    'open': [_deng_cap(0, -2), _deng_glow(0, 0)],
}

DENG_JADE_PAL = dict(DENG_PAL)
DENG_JADE_PAL.update({
    'H': (206, 255, 232, 255),      # 碧玉高光
    'L': (128, 240, 196, 255),      # 碧玉亮面 / 手脚高光
    'R': (52, 192, 146, 255),       # 碧玉主色 / 手脚主色
    'r': (26, 140, 110, 255),       # 碧玉暗部
    'D': (14, 92, 80, 255),         # 碧玉最深
    'T': (214, 255, 226, 255),      # 掀盖碧光
    't': (110, 206, 160, 255),      # 掀盖碧光边缘
})


def deng_parts():
    return {
        'body': DENG_BODY,
        'lids': DENG_LIDS,
        'armL': make_hand(3, 18, 'R', 'L'),
        'legs': make_legs('R', 'L'),
    }


def build_denglong(save=True):
    path = os.path.join(CHAR_DIR, 'Denglong.png') if save else None
    return build_atlas(deng_parts(), DENG_PAL, pose_table, None, path)


def build_denglong_jade(save=True):
    path = os.path.join(CHAR_DIR, 'Denglong_Jade.png') if save else None
    return build_atlas(deng_parts(), DENG_JADE_PAL, pose_table, None, path)


# ============================================================================
# 雪人（双雪球雪人 + 胡萝卜鼻 + 红围巾，月夜雪人皮肤）
#   上小下大两颗雪球（圆润弧形高光）+ 6x6 大圆眼 + 向右探出的胡萝卜鼻 +
#   红围巾（尾巾由 lids 驱动轻摆）+ 肚皮两颗煤球扣子。
# ============================================================================
XUE_PAL = {
    '#': (0, 0, 0, 255),
    'W': (255, 255, 255, 255),      # 雪高光
    'L': (242, 249, 255, 255),      # 雪亮面 / 手脚高光
    'B': (214, 234, 250, 255),      # 雪中调 / 手脚主色
    'S': (170, 206, 240, 255),      # 雪暗部
    'D': (118, 164, 216, 255),      # 雪最深
    'R': (246, 76, 70, 255),        # 围巾红
    'r': (186, 40, 52, 255),        # 围巾暗红
    't': (255, 138, 118, 255),      # 围巾亮面
    'C': (255, 162, 64, 255),       # 胡萝卜亮面
    'c': (224, 104, 36, 255),       # 胡萝卜暗面
    'x': (168, 64, 24, 255),        # 胡萝卜最深
}


def _snow_tpl(w):
    lw = 1 + max(1, w // 5)
    rw = max(1, w // 6) + 1
    if w <= 6:
        lw, rw = 1, 2
    left = 'W' + 'L' * (lw - 1)
    right = 'S' * (rw - 1) + 'D'
    return left + 'B' * (w - lw - rw) + right


def _xue_body_rows():
    spans = [(12, 10, 12), (13, 8, 16), (14, 6, 20)]
    spans += [(y, 5, 22) for y in range(15, 25)]
    spans += [(25, 6, 20), (26, 8, 16), (27, 10, 12)]
    return [(y, x0, _snow_tpl(w)) for y, x0, w in spans]


def _xue_head_rows():
    spans = [(3, 14, 4), (4, 12, 8), (5, 11, 10)]
    spans += [(y, 10, 12) for y in range(6, 11)]
    spans += [(11, 11, 10), (12, 12, 8), (13, 14, 4)]
    return [(y, x0, _snow_tpl(w)) for y, x0, w in spans]


XUE_EYE = """
.####.
######
######
######
######
.####.
"""

_x = _stamp_rows(_xue_body_rows() + _xue_head_rows())
_x.update(_txt_pixels(XUE_EYE, 13, 6))
# 胡萝卜鼻：从头部右缘向右探出（上亮下暗）
for _y, _ox, _row in ((8, 21, 'CCc'), (9, 21, 'CCCCc'), (10, 21, 'ccx')):
    for _i, _ch in enumerate(_row):
        _x[(_ox + _i, _y)] = _ch
# 肚皮两颗煤球扣子（2x2 黑块）
for _by in (18, 22):
    for _dx in (0, 1):
        for _dy in (0, 1):
            _x[(15 + _dx, _by + _dy)] = '#'
# 围巾绕颈两行（盖住头身接缝）
for _y, _ox, _row in (
    (12, 8, 'ttRRRRRRRRRRRRRRrr'),
    (13, 7, 'ttRRRRRRRRRRRRRRRrr'),
):
    for _i, _ch in enumerate(_row):
        _x[(_ox + _i, _y)] = _ch
XUE_BODY = [compose(_x)]


def _xue_scarf_tail(dx=0, dy=0):
    return compose(_stamp_rows([
        (14, 20, 'RRrr'),
        (15, 20, 'tRRr'),
        (16, 20, 'RRrr'),
        (17, 20, 'tRRr'),
        (18, 19, 'RRrr'),
        (19, 19, 'Rrr'),
    ], dx, dy))


XUE_LIDS = {
    'closed': [_xue_scarf_tail(0, 0)],
    'tilt': [_xue_scarf_tail(1, 0)],
    'open': [_xue_scarf_tail(1, -1)],
}

XUE_MOON_PAL = dict(XUE_PAL)
XUE_MOON_PAL.update({
    'W': (238, 242, 255, 255),      # 月夜雪高光
    'L': (204, 216, 255, 255),      # 月夜雪亮面 / 手脚高光
    'B': (162, 178, 250, 255),      # 月夜雪中调 / 手脚主色
    'S': (112, 128, 226, 255),      # 月夜雪暗部
    'D': (68, 84, 176, 255),        # 月夜雪最深
    'R': (255, 214, 96, 255),       # 金围巾
    'r': (214, 148, 52, 255),       # 金围巾暗
    't': (255, 242, 176, 255),      # 金围巾亮面
})


def xue_parts():
    return {
        'body': XUE_BODY,
        'lids': XUE_LIDS,
        'armL': make_hand(3, 18),
        'legs': make_legs(),
    }


def build_xueren(save=True):
    path = os.path.join(CHAR_DIR, 'Xueren.png') if save else None
    return build_atlas(xue_parts(), XUE_PAL, pose_table, None, path)


def build_xueren_moon(save=True):
    path = os.path.join(CHAR_DIR, 'Xueren_Moon.png') if save else None
    return build_atlas(xue_parts(), XUE_MOON_PAL, pose_table, None, path)


if __name__ == '__main__':
    for name, fn in (('Baitong', build_baitong),
                     ('Baitong_Gold', build_baitong_gold),
                     ('Fantuan', build_fantuan),
                     ('Fantuan_Salmon', build_fantuan_salmon),
                     ('Mogu', build_mogu),
                     ('Mogu_Starry', build_mogu_starry),
                     ('Buding', build_buding),
                     ('Buding_Berry', build_buding_berry),
                     ('Denglong', build_denglong),
                     ('Denglong_Jade', build_denglong_jade),
                     ('Xueren', build_xueren),
                     ('Xueren_Moon', build_xueren_moon)):
        img = fn()
        print('saved', name, img.size)
