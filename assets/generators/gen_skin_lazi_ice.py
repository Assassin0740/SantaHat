#!/usr/bin/env python3
"""gen_skin_lazi_ice.py — 手绘像素皮肤「冰霜辣椒」图集生成器。

输入：assets/image/character/Lazi.png（1472x32，46 帧 32x32 原始辣椒图集）
输出：assets/image/character/Lazi_Ice.png（同尺寸同帧序，直接覆盖使用）

做法（非简单换色）：
1. 逐帧将主体剪影对齐到第 0 帧坐标（处理跑动/攻击/跳跃帧的整体位移）；
2. 替换为冰雪配色：冰蓝杯身、雪白杯盖、冰青叶片、深蓝靴子；
3. 在像素层手绘装饰：顶部三峰冰晶王冠（白高光 + 冰蓝暗面 + 自动描边）、
   右侧冰蓝雪花徽记、杯身下部冰晶纽扣、靴口白色绒毛；
4. 装饰只画在杯盖/杯身区域，不覆盖右侧吸管叶片；全部帧保持 1px 黑描边风格。

依赖 Pillow。用法（工程根目录）：python assets/generators/gen_skin_lazi_ice.py
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'assets', 'image', 'character', 'Lazi.png')
DST = os.path.join(ROOT, 'assets', 'image', 'character', 'Lazi_Ice.png')
FRAME = 32
FRAMES = 46

# 手绘装饰用色
PAL_DRAW = {
    'W': (255, 255, 255, 255),   # 高光白
    'L': (223, 246, 255, 255),   # 冰晶亮面
    'M': (143, 216, 248, 255),   # 冰晶中间色
    'D': (75, 159, 208, 255),    # 冰晶暗面
    'C': (127, 232, 255, 255),   # 雪花青
    'K': (0, 0, 0, 255),         # 描边黑
}

# 原图集调色板 → 冰霜配色（按像素颜色精确映射，保留原明暗层次）
RECOLOR = {
    (0, 0, 0, 255): (0, 0, 0, 255),
    (255, 252, 177, 255): (124, 199, 245, 255),  # 杯身主色
    (255, 252, 191, 255): (107, 182, 232, 255),
    (255, 253, 204, 255): (166, 221, 251, 255),  # 左侧高光
    (255, 252, 198, 255): (138, 208, 248, 255),
    (237, 229, 179, 255): (78, 139, 181, 255),   # 深阴影
    (237, 234, 216, 255): (183, 226, 247, 255),
    (255, 254, 210, 255): (234, 248, 255, 255),
    (209, 207, 142, 255): (93, 147, 186, 255),
    (228, 228, 228, 255): (238, 249, 255, 255),  # 杯盖亮
    (216, 216, 216, 255): (207, 230, 245, 255),  # 杯盖暗
    (106, 190, 48, 255): (70, 201, 207, 255),    # 叶片冰青
    (90, 162, 41, 255): (35, 153, 166, 255),
    (151, 198, 119, 255): (156, 239, 240, 255),
    (255, 255, 255, 255): (255, 255, 255, 255),
    (253, 255, 229, 255): (255, 255, 255, 255),
}

# 手绘装饰坐标以第 0 帧 32x32 局部坐标为准，逐帧按主体位移平移
ART = {}


def _put(points):
    for x, y, ch in points:
        ART[(x, y)] = ch


# 三峰冰晶王冠：中间高晶柱 + 左/右小冰晶
_put([
    (13, 0, 'W'),
    (12, 1, 'L'), (13, 1, 'W'), (14, 1, 'M'),
    (11, 2, 'L'), (12, 2, 'W'), (13, 2, 'W'), (14, 2, 'M'), (15, 2, 'D'),
    (11, 3, 'L'), (12, 3, 'W'), (13, 3, 'W'), (14, 3, 'M'), (15, 3, 'D'),
    (10, 4, 'L'), (11, 4, 'L'), (12, 4, 'W'), (13, 4, 'W'), (14, 4, 'M'), (15, 4, 'D'), (16, 4, 'D'),
    (10, 5, 'M'), (11, 5, 'W'), (12, 5, 'W'), (13, 5, 'W'), (14, 5, 'M'), (15, 5, 'M'), (16, 5, 'D'),
    (10, 6, 'M'), (11, 6, 'M'), (12, 6, 'W'), (13, 6, 'M'), (14, 6, 'M'), (15, 6, 'D'), (16, 6, 'D'),
    # 左侧小冰晶
    (8, 2, 'W'),
    (7, 3, 'L'), (8, 3, 'W'), (9, 3, 'M'),
    (7, 4, 'L'), (8, 4, 'W'), (9, 4, 'M'),
    (6, 5, 'L'), (7, 5, 'W'), (8, 5, 'M'), (9, 5, 'D'),
    (7, 6, 'L'), (8, 6, 'M'), (9, 6, 'D'),
    # 右侧小冰晶
    (17, 2, 'W'),
    (16, 3, 'L'), (17, 3, 'W'), (18, 3, 'M'),
    (16, 4, 'L'), (17, 4, 'W'), (18, 4, 'M'),
    (16, 5, 'M'), (17, 5, 'M'), (18, 5, 'D'),
    (16, 6, 'D'), (17, 6, 'D'),
])
# 杯身右侧雪花徽记
_put([
    (21, 13, 'C'),
    (20, 14, 'W'), (21, 14, 'W'), (22, 14, 'C'),
    (21, 15, 'W'),
])
# 杯身下部冰晶纽扣
_put([
    (16, 24, 'W'),
    (15, 25, 'C'), (16, 25, 'W'), (17, 25, 'C'),
    (16, 26, 'W'),
])


def _mask(frame):
    px = frame.load()
    return set((x, y) for y in range(FRAME) for x in range(FRAME) if px[x, y][3] > 0)


def _align(frame, ref_mask):
    """搜索使当前帧剪影与参考帧重叠最大的整体位移 (dx, dy)。"""
    m = _mask(frame)
    best, best_score = (0, 0), -1
    for dx in range(-3, 4):
        for dy in range(-3, 4):
            score = sum(1 for (x, y) in m if (x - dx, y - dy) in ref_mask)
            if score > best_score:
                best_score, best = score, (dx, dy)
    return best


def build():
    base = Image.open(SRC).convert('RGBA')
    if base.size != (FRAME * FRAMES, FRAME):
        raise SystemExit(f'unexpected atlas size {base.size}')
    ref_mask = _mask(base.crop((0, 0, FRAME, FRAME)))
    out = Image.new('RGBA', base.size, (0, 0, 0, 0))

    for i in range(FRAMES):
        fr = base.crop((i * FRAME, 0, i * FRAME + FRAME, FRAME))
        dx, dy = _align(fr, ref_mask)
        px = fr.load()
        res = {}
        for y in range(FRAME):
            for x in range(FRAME):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                key = (r, g, b, a)
                by = y - dy
                if by >= 28 and key != (0, 0, 0, 255):
                    # 靴子：靴口白色绒毛 + 深蓝靴面 / 冰亮鞋尖
                    if by == 29:
                        c = (234, 248, 255, 255)
                    elif key == (255, 254, 210, 255):
                        c = (124, 196, 234, 255)
                    else:
                        c = (42, 96, 136, 255)
                else:
                    c = RECOLOR.get(key, key)
                res[(x, y)] = c

        overlay = {}
        for (bx, by), ch in ART.items():
            x, y = bx + dx, by + dy
            if not (0 <= x < FRAME and 0 <= y < FRAME):
                continue
            if by <= 10 and bx >= 19:
                continue  # 不遮挡右侧叶片/吸管
            overlay[(x, y)] = PAL_DRAW[ch]
        # 新绘制像素若邻接透明区域，自动补 1px 黑描边（与角色原风格一致）
        outline = set()
        for (x, y) in overlay:
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < FRAME and 0 <= ny < FRAME and (nx, ny) not in overlay and (nx, ny) not in res:
                    outline.add((nx, ny))
        for (x, y) in outline:
            res[(x, y)] = PAL_DRAW['K']
        for (x, y), c in overlay.items():
            res[(x, y)] = c

        for (x, y), c in res.items():
            out.putpixel((i * FRAME + x, y), c)

    out.save(DST)
    print(f'saved {DST} {out.size}')


if __name__ == '__main__':
    build()
