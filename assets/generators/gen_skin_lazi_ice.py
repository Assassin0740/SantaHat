#!/usr/bin/env python3
"""gen_skin_lazi_ice.py — 像素皮肤「冰霜垃圾桶」图集生成器（纯换色换皮，不增删像素）。

输入：assets/image/character/Lazi.png（1472x32，46 帧 32x32 原始垃圾桶图集）
输出：assets/image/character/Lazi_Ice.png（同尺寸同帧序，直接覆盖使用）

做法：
1. 逐帧将主体剪影对齐到第 0 帧坐标（处理跑动/攻击/跳跃帧的整体位移）；
2. 在原像素结构内替换为冰雪配色：冰蓝杯身、雪白杯盖、冰青吸管叶片、深蓝白口靴子；
3. 不叠加任何图集外装饰像素（原冰晶王冠/雪花徽记/冰晶纽扣已移除），
   每帧轮廓（alpha）与经典垃圾桶完全一致，只改配色。

依赖 Pillow。用法（工程根目录）：python assets/generators/gen_skin_lazi_ice.py
生成后需重跑：gen_ui.py（头像）、gen_team_outlines.py（蓝/红阵营描边）。
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'assets', 'image', 'character', 'Lazi.png')
DST = os.path.join(ROOT, 'assets', 'image', 'character', 'Lazi_Ice.png')
FRAME = 32
FRAMES = 46

# 原图集调色板 → 冰霜配色（按像素颜色精确映射，保留原明暗层次）
RECOLOR = {
    (0, 0, 0, 255): (0, 0, 0, 255),
    (255, 252, 177, 255): (132, 208, 248, 255),  # 杯身主色
    (255, 252, 191, 255): (112, 190, 240, 255),
    (255, 253, 204, 255): (190, 236, 255, 255),  # 左侧高光
    (255, 252, 198, 255): (150, 220, 252, 255),
    (237, 229, 179, 255): (68, 134, 186, 255),   # 深阴影
    (237, 234, 216, 255): (200, 238, 252, 255),
    (255, 254, 210, 255): (242, 252, 255, 255),
    (209, 207, 142, 255): (86, 152, 200, 255),
    (228, 228, 228, 255): (246, 253, 255, 255),  # 杯盖亮
    (216, 216, 216, 255): (204, 230, 250, 255),  # 杯盖暗
    (106, 190, 48, 255): (72, 212, 218, 255),    # 叶片冰青
    (90, 162, 41, 255): (28, 148, 170, 255),
    (151, 198, 119, 255): (184, 248, 250, 255),
    (255, 255, 255, 255): (255, 255, 255, 255),
    (253, 255, 229, 255): (255, 255, 255, 255),
}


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
                        c = (128, 206, 240, 255)
                    else:
                        c = (40, 92, 140, 255)
                else:
                    c = RECOLOR.get(key, key)
                out.putpixel((i * FRAME + x, y), c)

    out.save(DST)
    print(f'saved {DST} {out.size}')


if __name__ == '__main__':
    build()
