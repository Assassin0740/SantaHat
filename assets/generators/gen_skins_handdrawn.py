#!/usr/bin/env python3
"""gen_skins_handdrawn.py — 三款像素皮肤生成器（雷子 / 茄子 / 桃子；纯换色换皮，不增删像素）。

做法：
1. 逐帧按整体剪影 IoU 对齐到第 0 帧坐标（处理跑动/攻击/跳跃帧的 1~2px 位移）；
2. 按源图锚点色重映射为新配色（保留原明暗层次与半透明像素），靴子区域按位置单独换色；
3. 不叠加任何图集外装饰像素（原头顶闪电呆毛/腹前小闪电/火舌/熔岩裂纹/樱桃/小白花/糖徽已移除），
   每帧轮廓（alpha）与经典角色完全一致，只改配色：
   - 紫电雷子 Leizi_Thunder：紫电身躯（淡紫电白高光/亮紫/主紫/深紫）+ 金色电光靴；
   - 赤焰茄子 Qiezi_Flame：叶萼变亮黄/赤红焰色、身体熔岩红渐变、余烬靴；
   - 薄荷桃子 Taozi_Mint：薄荷绿身体/叶冠、巧克力脆皮靴。
   身侧闪光由 View 世界层按皮肤外置绘制（闪烁并跟随角色），不烘进图集。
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

    m0 = _mask(src.crop((0, 0, FRAME, FRAME)))
    n0 = len(m0)
    out = Image.new('RGBA', src.size, (0, 0, 0, 0))
    offs = []

    for i in range(FRAMES):
        fr = src.crop((i * FRAME, 0, i * FRAME + FRAME, FRAME))
        dx, dy = _align(fr, m0, n0)
        offs.append((dx, dy))
        px = fr.load()

        # 重映射到第 0 帧对齐坐标系：res[(bx,by)] = rgba（不新增/删除像素，alpha 原样保留）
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

        # 平移回当前帧并写出
        for (bx, by), rgba in res.items():
            x, y = bx + dx, by + dy
            if 0 <= x < FRAME and 0 <= y < FRAME:
                out.putpixel((i * FRAME + x, y), rgba)

    if save:
        dst = os.path.join(CHAR_DIR, spec['dst'])
        out.save(dst)
    return out, {'offs': offs}


# ============================================================================
# 1) 紫电雷子 —— 雷暴电光：紫电身躯 + 金色电光靴（纯换色，身侧电火花由 View 外置绘制）
# ============================================================================
def thunder_spec():
    return {
        'src': 'Leizi.png',
        'dst': 'Leizi_Thunder.png',
        'ramp': {
            (0, 0, 0): (0, 0, 0),
            (255, 255, 255): (238, 235, 255),   # 淡紫电白高光（原白色边缘高光，纯金会像黄色描边）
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
    }


# ============================================================================
# 2) 赤焰茄子 —— 熔岩烤茄：叶萼变亮黄/赤红焰色、身体熔岩红、余烬靴（纯换色，火星由 View 外置绘制）
# ============================================================================
def flame_spec():
    return {
        'src': 'Qiezi.png',
        'dst': 'Qiezi_Flame.png',
        'ramp': {
            (0, 0, 0): (0, 0, 0),
            (152, 224, 64): (255, 210, 72),    # 亮绿叶 -> 亮黄焰
            (48, 143, 40): (238, 86, 34),      # 暗绿叶 -> 赤红焰
            (182, 130, 207): (255, 172, 66),   # 身体高光 -> 熔金
            (142, 87, 164): (206, 62, 38),     # 身体主色 -> 熔岩红
            (76, 15, 110): (86, 22, 40),       # 身体暗部 -> 焦炭暗红
        },
        'zones': [
            {   # 靴子（第 0 帧 y>=28）：余烬靴（橙色鞋面 + 暗红鞋底）
                'match': lambda bx, by, rgb: by >= 28,
                'ramp': {
                    (0, 0, 0): (0, 0, 0),
                    (152, 224, 64): (255, 210, 72),
                    (48, 143, 40): (238, 86, 34),
                    (182, 130, 207): (255, 204, 92),
                    (142, 87, 164): (250, 136, 42),
                    (76, 15, 110): (108, 32, 36),
                },
            },
        ],
    }


# ============================================================================
# 3) 薄荷桃子 —— 薄荷甜品：薄荷绿身体/叶冠、巧克力靴（纯换色）
# ============================================================================
def mint_spec():
    return {
        'src': 'Taozi.png',
        'dst': 'Taozi_Mint.png',
        'ramp': {
            (0, 0, 0): (0, 0, 0),
            (255, 255, 255): (255, 255, 255),
            (67, 174, 20): (20, 128, 108),      # 深绿叶 -> 深薄荷叶
            (123, 194, 92): (80, 204, 160),     # 亮绿叶 -> 薄荷亮叶
            (247, 205, 209): (232, 253, 245),   # 身体高光 -> 浅奶绿
            (242, 191, 196): (204, 248, 232),   # 身体亮面
            (237, 177, 182): (152, 232, 204),   # 身体主色 -> 薄荷绿
            (217, 156, 162): (106, 202, 174),   # 身体阴影
            (202, 152, 156): (84, 182, 154),    # 身体中阴影
            (169, 129, 132): (52, 148, 124),    # 身体暗部
            (173, 132, 135): (46, 138, 116),
            (177, 135, 138): (42, 130, 110),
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
    }


SPECS = [thunder_spec(), flame_spec(), mint_spec()]


def main():
    for spec in SPECS:
        img, info = render_skin(spec)
        moved = [(i, o) for i, o in enumerate(info['offs']) if o != (0, 0)]
        print('[handdrawn] %s -> %s (%dx%d) shifted_frames=%s'
              % (spec['src'], spec['dst'], img.size[0], img.size[1], moved))


if __name__ == '__main__':
    main()
