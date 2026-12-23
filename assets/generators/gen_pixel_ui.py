#!/usr/bin/env python3
"""gen_pixel_ui.py — 像素 UI 套件（Frosty Pixel）：9-slice 按钮 / 卡片 / 徽章 / 头像框 / 标签。

设计规范（对照像素 UI 参考与规范整理）：
  * 1px 网格、0 抗锯齿、0 渐变、0 圆角（用 2~4px 阶梯切角做出“像素圆角”）；
  * 分层描边：外 2px 深墨描边 → 1px 色相描边（rim）→ 1px 顶部内高光 → 平涂主体 → 底部 2px 阴影带 + 1px 深阴影线；
  * 按钮三态同尺寸硬切：hover 提亮并点亮最外一圈描边，pressed 整面向下沉 2px、去掉顶部高光（配合 pressedPadding 文本下沉）；
  * 9-slice：四角 1:1 不缩放、四边/中央可拉伸；中央与边带只放纯色/水平竖直线条，保证拉伸无接缝；
  * 限定调色板：夜空靛蓝 + 冰白 + 暖金 + 珊瑚红 + 松石蓝 + 紫罗兰。

输出目录 assets/image/ui/px/ 与 assets/image/hud/（HUD 面板与爱心血格）。
新图自动写同名 .meta（已存在则不动）。

用法（工程根目录）：python assets/generators/gen_pixel_ui.py [--sheet]
  --sheet  额外输出一张 4x 预览拼图到 .tmp/ui_kit_sheet.png 供目视检查
"""
import base64
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
UI_DIR = os.path.join(ROOT, 'assets', 'image', 'ui', 'px')
HUD_DIR = os.path.join(ROOT, 'assets', 'image', 'hud')

INK = (20, 18, 44)

# ---------------------------------------------------------------------------
# 调色板（每色 7 阶：ink / rim / deep / shade / fill / hover / hi）
# ---------------------------------------------------------------------------
TONES = {
    'gold': {
        'ink': (34, 22, 44), 'rim': (132, 62, 8), 'deep': (166, 84, 12),
        'shade': (228, 140, 26), 'fill': (255, 188, 50), 'hover': (255, 208, 88),
        'hi': (255, 236, 156), 'bright': (255, 248, 208), 'text': (86, 38, 0),
    },
    'blue': {
        'ink': (14, 18, 52), 'rim': (12, 44, 118), 'deep': (20, 70, 166),
        'shade': (32, 102, 214), 'fill': (52, 138, 248), 'hover': (84, 166, 255),
        'hi': (162, 216, 255), 'bright': (214, 238, 255), 'text': (255, 255, 255),
    },
    'red': {
        'ink': (38, 12, 36), 'rim': (108, 14, 44), 'deep': (150, 24, 58),
        'shade': (200, 40, 78), 'fill': (244, 68, 104), 'hover': (255, 96, 128),
        'hi': (255, 174, 188), 'bright': (255, 226, 230), 'text': (255, 250, 250),
    },
    'green': {
        'ink': (12, 26, 40), 'rim': (10, 74, 38), 'deep': (18, 104, 54),
        'shade': (34, 148, 78), 'fill': (62, 200, 106), 'hover': (92, 222, 132),
        'hi': (178, 250, 198), 'bright': (226, 255, 234), 'text': (255, 255, 255),
    },
    'purple': {
        'ink': (28, 14, 58), 'rim': (46, 24, 112), 'deep': (68, 40, 158),
        'shade': (96, 62, 208), 'fill': (134, 102, 248), 'hover': (162, 136, 255),
        'hi': (214, 200, 255), 'bright': (240, 232, 255), 'text': (255, 252, 255),
    },
    'teal': {
        'ink': (10, 26, 46), 'rim': (8, 70, 82), 'deep': (12, 100, 112),
        'shade': (20, 138, 146), 'fill': (38, 186, 190), 'hover': (64, 212, 214),
        'hi': (166, 246, 242), 'bright': (220, 255, 252), 'text': (6, 46, 52),
    },
    'gray': {
        'ink': (22, 24, 48), 'rim': (60, 68, 106), 'deep': (82, 92, 134),
        'shade': (100, 112, 156), 'fill': (122, 136, 180), 'hover': (142, 156, 198),
        'hi': (176, 190, 226), 'bright': (206, 218, 246), 'text': (232, 240, 255),
    },
}

DISABLED = {
    'ink': (30, 32, 58), 'rim': (66, 74, 108), 'deep': (78, 86, 120),
    'shade': (92, 102, 138), 'fill': (108, 120, 156), 'hover': (108, 120, 156),
    'hi': (140, 152, 186), 'bright': (160, 172, 204), 'text': (188, 198, 224),
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}\n' % uid)


def save(img, folder, name):
    out = os.path.join(folder, name)
    img.save(out)
    ensure_meta(out)
    return out


# ---------------------------------------------------------------------------
# 像素形状工具
# ---------------------------------------------------------------------------

def make_mask(w, h, r, oy=0):
    """像素切角矩形：四角 r 阶阶梯切角，整体可下移 oy 像素（按下态）。"""
    m = [[False] * w for _ in range(h)]
    for y in range(h):
        yy = y - oy
        if yy < 0 or yy >= h:
            continue
        for x in range(w):
            cx = min(x, w - 1 - x)
            cy = min(yy, h - 1 - yy)
            if cx < r and cy < r and (r - cx) + (r - cy) > r + 1:
                continue
            m[y][x] = True
    return m


def erode(mask, w, h):
    out = [[False] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if not mask[y][x]:
                continue
            if x == 0 or y == 0 or x == w - 1 or y == h - 1:
                continue
            if mask[y - 1][x] and mask[y + 1][x] and mask[y][x - 1] and mask[y][x + 1]:
                out[y][x] = True
    return out


def erode_n(mask, w, h, n):
    cur = mask
    for _ in range(n):
        cur = erode(cur, w, h)
    return cur


def edge_dirs(mask, w, h):
    """每个像素在 mask 内到上/下/左/右边缘的距离（0=紧贴该侧边缘，非 mask 像素为 -1）。"""
    up = [[-1] * w for _ in range(h)]
    down = [[-1] * w for _ in range(h)]
    left = [[-1] * w for _ in range(h)]
    right = [[-1] * w for _ in range(h)]
    for y in range(h):
        run = -1
        for x in range(w):
            if mask[y][x]:
                run += 1
                left[y][x] = run
            else:
                run = -1
        run = -1
        for x in range(w - 1, -1, -1):
            if mask[y][x]:
                run += 1
                right[y][x] = run
            else:
                run = -1
    for x in range(w):
        run = -1
        for y in range(h):
            if mask[y][x]:
                run += 1
                up[y][x] = run
            else:
                run = -1
        run = -1
        for y in range(h - 1, -1, -1):
            if mask[y][x]:
                run += 1
                down[y][x] = run
            else:
                run = -1
    return up, down, left, right


def setpx(px, x, y, col):
    try:
        px[x, y] = (col[0], col[1], col[2], 255)
    except IndexError:
        pass


# ---------------------------------------------------------------------------
# 按钮：48x48，九宫格边距 16
# ---------------------------------------------------------------------------
BTN_SIZE = 48
BTN_SLICE = 16


def build_button(tone, state):
    """state: normal / hover / pressed / disabled"""
    w = h = BTN_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    t = DISABLED if state == 'disabled' else tone
    oy = 2 if state == 'pressed' else 0
    r = 3
    sil = make_mask(w, h, r, oy)
    e1 = erode_n(sil, w, h, 1)
    e2 = erode_n(sil, w, h, 2)
    e3 = erode_n(sil, w, h, 3)
    body = e3
    up, down, left, right = edge_dirs(body, w, h)

    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                # 外 2px 墨线；hover 点亮最外一圈
                if state == 'hover' and not e1[y][x]:
                    setpx(px, x, y, t['bright'] if tone['fill'][0] + tone['fill'][1] < 420 else t['hi'])
                elif state == 'disabled':
                    setpx(px, x, y, DISABLED['ink'] if not e1[y][x] else DISABLED['rim'])
                else:
                    setpx(px, x, y, t['ink'] if not e1[y][x] else t['ink'])
                continue
            if not body[y][x]:
                # 1px 色相描边（按下态压暗为 deep）
                setpx(px, x, y, t['shade'] if state == 'pressed' else t['rim'])
                continue
            # 主体
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if state == 'pressed':
                if du == 0:
                    col = t['rim']
                elif dd == 0:
                    col = t['deep']
                elif dd == 1:
                    col = t['shade']
                else:
                    col = t['shade'] if du >= 2 else t['deep']
            else:
                if du == 0:
                    col = t['hi']
                elif dd <= 1:
                    col = t['shade']
                elif dd == 2:
                    col = t['deep'] if state != 'hover' else t['shade']
                elif dl == 0 and du <= 2:
                    col = t['hi']
                elif dr == 0 and dd <= 2:
                    col = t['shade']
                elif state == 'hover' and dl == 0:
                    col = t['hi']
                else:
                    col = t['hover'] if state == 'hover' else t['fill']
            setpx(px, x, y, col)
    # 顶部角落 2px 高光点（正常/悬停）
    if state in ('normal', 'hover'):
        setpx(px, 4, 4 + oy, t['bright'])
        setpx(px, 5, 4 + oy, t['bright'])
    return img


# ---------------------------------------------------------------------------
# 卡片与雪夜主题卡：96x96，九宫格边距 36（更宽的角区用于圣诞像素装饰）
# 规则：深墨外描边 2px -> rim 1px -> 顶部高光/积雪 -> 内框线 -> 平涂底
#       角区：顶部积雪 + 冰凌 + 冬青叶/红浆果 + 金色四角星 + 雪堆；中央拉伸区保持平涂
# ---------------------------------------------------------------------------
CARD_SIZE = 96
CARD_SLICE = 36
CARD_RADIUS = 6

_ORNAMENT = {
    'holly_d': (14, 88, 56), 'holly_m': (38, 160, 96), 'holly_l': (136, 228, 160),
    'berry_d': (152, 20, 54), 'berry': (238, 56, 86), 'berry_hi': (255, 190, 202),
    'gold_d': (164, 92, 16), 'gold': (255, 206, 78), 'gold_hi': (255, 246, 196),
    'white': (255, 255, 255),
}

STAR7 = [
    "...gg...",
    "..gGGg..",
    ".gGHHGg.",
    "gGHWWHGg",
    "gGHWWHGg",
    ".gGHHGg.",
    "..gGGg..",
    "...gg...",
]


def _raster_poly(pts, size):
    """整数多边形像素集合（无抗锯齿）。"""
    from PIL import ImageDraw
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    px = m.load()
    return set((x, y) for y in range(size) for x in range(size) if px[x, y] > 0)


def _paint_sprites(px, w, h, body, local, grid, ox, oy, flip_x=False, flip_y=False, colors=None):
    """把 36x36 的局部装饰层按角镜像贴到卡片上（仅 body 内像素）。"""
    cols = colors or {}
    for (name, pix) in grid.items():
        col = cols.get(name)
        if col is None:
            continue
        for (x, y) in pix:
            dx = (36 - 1 - x) if flip_x else x
            dy = (36 - 1 - y) if flip_y else y
            gx, gy = ox + dx, oy + dy
            if 0 <= gx < w and 0 <= gy < h and body[gy][gx]:
                px[gx, gy] = (col[0], col[1], col[2], 255)


def _decor_layers():
    """构建 36x36 西北角装饰的若干图层（按名字存像素集合，绘制顺序由调用方控制）。"""
    O = _ORNAMENT
    snow = set()
    snow_sh = set()
    # 顶部雪檐（角部加厚，中央位置另由 build 绘制整条雪线）
    for y, x0, x1 in ((3, 3, 35), (4, 4, 34), (5, 5, 31), (6, 6, 27), (7, 7, 22), (8, 8, 17), (9, 9, 13), (10, 11, 11)):
        for x in range(x0, x1 + 1):
            snow.add((x, y))
    for (x, ln) in ((7, 4), (12, 3), (16, 5), (21, 2), (25, 4), (29, 3)):
        for k in range(ln):
            snow.add((x, 6 + k))
        snow_sh.add((x, 6 + ln))
    # 雪檐下阴影
    for (x, y) in list(snow):
        for (dx, dy) in ((0, 1), (1, 1)):
            q = (x + dx, y + dy)
            if 0 <= q[0] < 36 and 0 <= q[1] < 36 and q not in snow:
                snow_sh.add(q)
    # 冬青叶（两片尖叶，沿对角线展开）
    leafA = _raster_poly([(9, 19), (12, 15), (19, 11), (27, 9), (34, 9), (31, 14), (26, 18), (19, 21), (13, 23), (10, 22)], 36)
    leafB = _raster_poly([(9, 20), (12, 18), (18, 20), (25, 23), (33, 28), (30, 32), (23, 32), (16, 29), (11, 24)], 36)
    holly_edge, holly_fill, holly_hi = set(), set(), set()
    for leaf, axis in ((leafA, [(10, 20), (33, 10)]), (leafB, [(10, 21), (32, 30)])):
        for (x, y) in leaf:
            nb = sum(1 for ddx, ddy in ((1, 0), (-1, 0), (0, 1), (0, -1)) if (x + ddx, y + ddy) not in leaf)
            if nb:
                holly_edge.add((x, y))
            else:
                holly_fill.add((x, y))
        # 叶脉高光：沿主轴附近
        (x0, y0), (x1, y1) = axis
        for t in range(1, 12):
            xx = x0 + (x1 - x0) * t / 12.0
            yy = y0 + (y1 - y0) * t / 12.0
            for dy in (-1, 0):
                q = (int(round(xx)), int(round(yy)) + dy)
                if q in leaf and q not in holly_edge:
                    holly_hi.add(q)
    # 浆果三颗（4x4 切角圆果 + 高光）
    berries = set()
    berry_hi = set()
    for (bx, by) in ((10, 24), (16, 28), (22, 24)):
        for dx, dy in ((1, 0), (2, 0), (0, 1), (3, 1), (0, 2), (3, 2), (1, 3), (2, 3),
                       (1, 1), (2, 1), (1, 2), (2, 2)):
            berries.add((bx + dx, by + dy))
        berry_hi.add((bx + 1, by + 1))
        berry_hi.add((bx + 1, by + 2))
    # 金色四角星（8x8 像素星）
    star = set()
    star_hi = set()
    star_d = set()
    for gy, line in enumerate(STAR7):
        for gx, ch in enumerate(line):
            if ch == '.':
                continue
            q = (26 + gx, 26 + gy)
            if ch == 'g':
                star_d.add(q)
            elif ch == 'G':
                star.add(q)
            else:
                star_hi.add(q)
    layers = {
        'snow': snow, 'snow_sh': snow_sh,
        'holly_edge': holly_edge, 'holly_fill': holly_fill, 'holly_hi': holly_hi,
        'berry': berries, 'berry_hi': berry_hi,
        'gold_d': star_d, 'gold': star, 'gold_hi': star_hi,
    }
    return layers


_DECOR = _decor_layers()
# 绘制顺序：雪 -> 冬青 -> 浆果 -> 金星
_DRAW_ORDER = ('holly_edge', 'holly_fill', 'holly_hi', 'berry', 'berry_hi',
               'gold_d', 'gold', 'gold_hi', 'snow', 'snow_sh')


def _card_paint(px, w, h, p, body, up, down, left, right, upS, leftS):
    """通用卡片底：墨边 + rim + 高光 + 内框线 + 平涂/阴影带。"""
    for y in range(h):
        for x in range(w):
            if not body[y][x]:
                continue
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if du == 0:
                col = p['hi']
            elif du == 1:
                col = _mix(p['hi'], p['fill'], 0.55)
            elif dd == 0:
                col = p['shade2']
            elif dd == 1:
                col = p['shade1']
            elif dl == 0:
                col = p['side']
            elif dr == 0:
                col = p['shade1']
            elif du == 6 or dl == 6 or dd == 6 or dr == 6:
                col = p['frame'] if (du == 6 or dl == 6) else p['shade2']
            elif du == 7 or dl == 7:
                col = _mix(p['fill'], p['hi'], 0.35)
            else:
                col = p['fill']
            setpx(px, x, y, col)


def _card_ornament(px, w, h, p, body):
    """叠加 96px 卡片装饰：整条顶部积雪 + 四角圣诞装饰（冬青/浆果/金星/雪堆）。"""
    O = _ORNAMENT
    snow = p.get('snow', (232, 244, 255))
    snow_sh = p.get('snow_sh', (158, 198, 240))
    cols = {
        'holly_edge': O['holly_d'], 'holly_fill': O['holly_m'], 'holly_hi': O['holly_l'],
        'berry': O['berry'], 'berry_hi': O['berry_hi'],
        'gold_d': O['gold_d'], 'gold': O['gold'], 'gold_hi': O['gold_hi'],
        'snow': snow, 'snow_sh': snow_sh,
    }
    for name in _DRAW_ORDER:
        _paint_sprites(px, w, h, body, None, {name: _DECOR[name]}, 0, 0, False, False, cols)
    # 右上角：水平镜像（仅雪与金星的镜像；冬青镜像后在右上角也自然）
    _paint_sprites(px, w, h, body, None, _DECOR, w - 36, 0, True, False, cols)
    # 左下 / 右下：垂直镜像（雪堆在底角，金星在下角；冬青翻转过来像垂枝）
    _paint_sprites(px, w, h, body, None, {k: _DECOR[k] for k in ('snow', 'snow_sh', 'gold_d', 'gold', 'gold_hi')}, 0, h - 36, False, True, cols)
    _paint_sprites(px, w, h, body, None, {k: _DECOR[k] for k in ('snow', 'snow_sh', 'gold_d', 'gold', 'gold_hi')}, w - 36, h - 36, True, True, cols)
    # 底边中央雪线（横向纯色，拉伸安全）
    for x in range(w):
        for y in range(h - 1, -1, -1):
            if body[y][x]:
                px[x, y] = (snow_sh[0], snow_sh[1], snow_sh[2], 255)
                # 上一行若是 body 也刷成雪
                if y - 1 >= 0 and body[y - 1][x]:
                    px[x, y - 1] = (snow[0], snow[1], snow[2], 255)
                break


def build_decor_card(pal, r=CARD_RADIUS):
    w = h = CARD_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    sil = make_mask(w, h, r, 0)
    e2 = erode_n(sil, w, h, 2)
    e3 = erode_n(sil, w, h, 3)
    body = e3
    up, down, left, right = edge_dirs(body, w, h)
    upS, downS, leftS, rightS = edge_dirs(sil, w, h)
    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                setpx(px, x, y, pal['ink'])
                continue
            if not body[y][x]:
                lit = (upS[y][x] <= 3 or leftS[y][x] <= 3)
                setpx(px, x, y, pal['rim_hi'] if lit else pal['rim'])
    _card_paint(px, w, h, pal, body, up, down, left, right, upS, leftS)
    # 整条顶部积雪（九宫格横向拉伸仍为同色横线）
    for x in range(w):
        for y in range(h):
            if body[y][x]:
                if y <= 4:
                    px[x, y] = ((pal.get('snow') or (232, 244, 255))[0], (pal.get('snow') or (232, 244, 255))[1], (pal.get('snow') or (232, 244, 255))[2], 255)
                break
    _card_ornament(px, w, h, pal, body)
    return img


CREAM_PAL = {
    'ink': (36, 20, 28), 'rim': (176, 38, 54), 'rim_hi': (255, 190, 146),
    'fill': (252, 246, 232), 'side': (244, 232, 208), 'hi': (255, 255, 246),
    'shade1': (236, 218, 186), 'shade2': (202, 172, 136), 'frame': (210, 146, 106),
    'stud': (198, 52, 62), 'stud_hi': (255, 222, 204),
    'snow': (246, 252, 255), 'snow_sh': (176, 206, 236),
}


def build_card():
    """暖白圣诞卡片（96x96，九宫格边距 36）：奶油底 + 红描边 + 冬青/浆果/金星/积雪。"""
    return build_decor_card(CREAM_PAL)


# ---------------------------------------------------------------------------
# 小号雪夜卡片（BP 席位卡 / 小面板）：48x48，九宫格边距 14
# 深色底 + 顶部积雪线 + 角部铆钉/雪点 + 硬投影由容器设置
# ---------------------------------------------------------------------------
TILE_SIZE = 48
TILE_SLICE = 14

TILE_PALETTES = {
    'blue': {
        'ink': (6, 10, 28), 'rim': (44, 112, 236), 'rim_hi': (146, 206, 255),
        'fill': (26, 48, 104), 'side': (20, 38, 86), 'hi': (86, 142, 238),
        'shade1': (16, 32, 76), 'shade2': (8, 18, 48), 'frame': (54, 92, 184),
        'stud': (190, 226, 255), 'stud_hi': (245, 252, 255),
        'snow': (232, 246, 255), 'snow_sh': (150, 190, 236),
    },
    'red': {
        'ink': (12, 8, 26), 'rim': (166, 56, 100), 'rim_hi': (255, 162, 188),
        'fill': (66, 30, 66), 'side': (52, 22, 54), 'hi': (140, 74, 120),
        'shade1': (46, 18, 48), 'shade2': (28, 10, 32), 'frame': (116, 52, 96),
        'stud': (255, 214, 150), 'stud_hi': (255, 248, 220),
        'snow': (255, 234, 242), 'snow_sh': (220, 154, 182),
    },
    'night': {
        'ink': (6, 10, 28), 'rim': (72, 120, 220), 'rim_hi': (168, 218, 255),
        'fill': (24, 36, 78), 'side': (18, 28, 62), 'hi': (74, 112, 188),
        'shade1': (16, 26, 58), 'shade2': (10, 16, 40), 'frame': (52, 80, 148),
        'stud': (255, 206, 96), 'stud_hi': (255, 244, 190),
        'snow': (234, 246, 255), 'snow_sh': (156, 194, 238),
    },
    'gold': {
        'ink': (44, 20, 8), 'rim': (176, 96, 18), 'rim_hi': (255, 234, 160),
        'fill': (255, 190, 58), 'side': (236, 152, 32), 'hi': (255, 238, 160),
        'shade1': (226, 142, 30), 'shade2': (168, 92, 14), 'frame': (206, 120, 24),
        'stud': (136, 62, 8), 'stud_hi': (255, 250, 214),
        'snow': (255, 252, 238), 'snow_sh': (238, 204, 142),
    },
    'green': {
        'ink': (8, 20, 14), 'rim': (30, 120, 64), 'rim_hi': (150, 236, 170),
        'fill': (28, 78, 46), 'side': (20, 60, 36), 'hi': (76, 170, 104),
        'shade1': (18, 56, 34), 'shade2': (10, 34, 20), 'frame': (46, 110, 72),
        'stud': (214, 255, 220), 'stud_hi': (245, 255, 246),
        'snow': (236, 255, 240), 'snow_sh': (150, 224, 176),
    },
    'purple': {
        'ink': (18, 10, 34), 'rim': (76, 52, 170), 'rim_hi': (196, 176, 255),
        'fill': (56, 40, 126), 'side': (44, 30, 100), 'hi': (124, 100, 218),
        'shade1': (34, 24, 84), 'shade2': (22, 14, 54), 'frame': (78, 62, 150),
        'stud': (232, 220, 255), 'stud_hi': (250, 246, 255),
        'snow': (240, 238, 255), 'snow_sh': (184, 174, 240),
    },
}


def build_tile(kind):
    p = TILE_PALETTES[kind]
    w = h = TILE_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    r = 4
    sil = make_mask(w, h, r, 0)
    e2 = erode_n(sil, w, h, 2)
    e3 = erode_n(sil, w, h, 3)
    body = e3
    up, down, left, right = edge_dirs(body, w, h)
    upS, downS, leftS, rightS = edge_dirs(sil, w, h)
    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                setpx(px, x, y, p['ink'])
                continue
            if not body[y][x]:
                lit = (upS[y][x] <= 2 or leftS[y][x] <= 2)
                setpx(px, x, y, p['rim_hi'] if lit else p['rim'])
                continue
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if du == 0:
                col = p['snow']
            elif du == 1:
                col = p['snow_sh'] if (x < 10 or x >= w - 10) else p['hi']
            elif dd == 0:
                col = p['shade2']
            elif dd == 1:
                col = p['shade1']
            elif dl == 0:
                col = p['side']
            elif dr == 0:
                col = p['shade1']
            else:
                col = p['fill']
            setpx(px, x, y, col)
    # \u56db\u89d2 2x2 \u94c6\u9489\uff08\u4f4d\u4e8e 14px \u89d2\u5207\u7247\u5185\uff09
    for (cx, cy) in ((5, 5), (w - 7, 5), (5, h - 7), (w - 7, h - 7)):
        setpx(px, cx, cy, p['stud']); setpx(px, cx + 1, cy, p['stud'])
        setpx(px, cx, cy + 1, p['stud']); setpx(px, cx + 1, cy + 1, p['stud'])
        setpx(px, cx, cy, p['stud_hi'])
    # \u89d2\u90e8\u96ea\u70b9
    for (sx, sy) in ((9, 4), (10, 5), (w - 10, 4), (w - 11, 5), (5, 9), (w - 6, 9), (9, h - 5), (w - 10, h - 5)):
        setpx(px, sx, sy, p['snow'])
    return img


# ---------------------------------------------------------------------------
# 徽章：32x32，九宫格边距 12
# ---------------------------------------------------------------------------
BADGE_SIZE = 32
BADGE_SLICE = 12


def build_badge(tone):
    w = h = BADGE_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    r = 3
    t = tone
    sil = make_mask(w, h, r, 0)
    e2 = erode_n(sil, w, h, 2)
    e3 = erode_n(sil, w, h, 3)
    body = e3
    up, down, left, right = edge_dirs(body, w, h)
    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                setpx(px, x, y, t['ink'])
                continue
            if not body[y][x]:
                setpx(px, x, y, t['rim'])
                continue
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if du == 0:
                col = t['hi']
            elif dd == 0:
                col = t['shade']
            elif dd == 1:
                col = t['shade']
            elif dd == 2:
                col = t['deep']
            elif dl == 0 and du <= 2:
                col = t['hi']
            elif dr == 0 and dd <= 2:
                col = t['shade']
            else:
                col = t['fill']
            setpx(px, x, y, col)
    # 左上角 2px 亮点
    setpx(px, 5, 4, t['bright'])
    setpx(px, 6, 4, t['bright'])
    return img


# ---------------------------------------------------------------------------
# 头像框：48x48，九宫格边距 16（冰蓝底 + 角部雪点，始终在角内，拉伸不重复）
# ---------------------------------------------------------------------------
AVATAR_SIZE = 48
AVATAR_SLICE = 16


def build_avatar_box():
    w = h = AVATAR_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    r = 3
    ink = (14, 20, 56)
    rim = (16, 56, 140)
    hi = (168, 216, 255)
    top_bg = (98, 170, 252)
    mid_bg = (62, 138, 242)
    bot_bg = (44, 112, 226)
    deep_bg = (30, 86, 196)

    sil = make_mask(w, h, r, 0)
    e2 = erode_n(sil, w, h, 2)
    e3 = erode_n(sil, w, h, 3)
    body = e3
    up, down, left, right = edge_dirs(body, w, h)
    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                setpx(px, x, y, ink)
                continue
            if not body[y][x]:
                setpx(px, x, y, (28, 86, 196) if up[y][x] != 0 or left[y][x] != 0 else rim)
                continue
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if du == 0:
                col = hi
            elif du <= 4:
                col = top_bg if du >= 2 else (132, 194, 255)
            elif dd == 0:
                col = deep_bg
            elif dd <= 1:
                col = bot_bg
            elif dl == 0 and du <= 8:
                col = (128, 190, 255)
            elif dr == 0 and dd <= 8:
                col = (40, 104, 218)
            elif dl == 0:
                col = (52, 124, 236)
            elif dr == 0:
                col = (46, 114, 230)
            else:
                col = mid_bg
            setpx(px, x, y, col)
    # 角部雪点（仅落在 16px 切片角区域内）
    for (sx, sy) in ((7, 8), (10, 6), (8, 11), (w - 9, 8), (w - 12, 6), (7, h - 9), (w - 9, h - 9), (w - 11, h - 7)):
        setpx(px, sx, sy, (196, 228, 255))
    return img


# ---------------------------------------------------------------------------
# 标签（模式胶囊）：28x28，九宫格边距 10
# ---------------------------------------------------------------------------
TAG_SIZE = 28
TAG_SLICE = 10


def build_tag(tone):
    t = tone
    w = h = TAG_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    r = 3
    sil = make_mask(w, h, r, 0)
    e2 = erode_n(sil, w, h, 2)
    body = erode_n(sil, w, h, 3)
    up, down, left, right = edge_dirs(body, w, h)
    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                setpx(px, x, y, t['ink'])
                continue
            if not body[y][x]:
                setpx(px, x, y, t['rim'])
                continue
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if du == 0:
                col = t['hi']
            elif dd <= 1:
                col = t['shade']
            elif dl == 0 and du <= 1:
                col = t['hi']
            else:
                col = t['fill']
            setpx(px, x, y, col)
    return img


# ---------------------------------------------------------------------------
# HUD 面板：48x48，九宫格边距 16（粗描边 + 内高光 + 底部阴影带 + 内框线 + 角钉）
# ---------------------------------------------------------------------------
PANEL_SIZE = 48
PANEL_SLICE = 16


def _mix(a, b, k):
    return tuple(int(round(a[i] * (1 - k) + b[i] * k)) for i in range(3))


def build_panel(t, r=6, stud=None):
    w = h = PANEL_SIZE
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    sil = make_mask(w, h, r, 0)
    e2 = erode_n(sil, w, h, 2)
    e3 = erode_n(sil, w, h, 3)
    body = e3
    up, down, left, right = edge_dirs(body, w, h)
    upS, downS, leftS, rightS = edge_dirs(sil, w, h)
    fill = t.get('surface', t['fill'])
    frame_hi = _mix(fill, t['hi'], 0.45)
    frame_lo = _mix(fill, t['deep'], 0.55)
    rim_top = _mix(t['rim'], t['hi'], 0.45)
    for y in range(h):
        for x in range(w):
            if not sil[y][x]:
                continue
            if not e2[y][x]:
                setpx(px, x, y, t['ink'])
                continue
            if not body[y][x]:
                lit = (upS[y][x] <= 3 or leftS[y][x] <= 3)
                setpx(px, x, y, rim_top if lit else t['rim'])
                continue
            du, dd, dl, dr = up[y][x], down[y][x], left[y][x], right[y][x]
            if du == 0:
                col = t['hi']
            elif du == 1:
                col = rim_top
            elif dd == 0:
                col = t['deep']
            elif dd <= 2:
                col = t['shade']
            elif dl == 0:
                col = t['hi'] if du <= 3 else t['fill']
            elif dr == 0:
                col = t['shade']
            elif du == 3 or dl == 3:
                col = frame_hi
            elif dd == 3 or dr == 3:
                col = frame_lo
            else:
                col = fill
            setpx(px, x, y, col)
    if stud is not None:
        stud_hi = _mix(stud, (255, 255, 255), 0.55)
        for (cx, cy) in ((7, 7), (w - 9, 7), (7, h - 9), (w - 9, h - 9)):
            setpx(px, cx, cy, stud)
            setpx(px, cx + 1, cy, stud)
            setpx(px, cx, cy + 1, stud)
            setpx(px, cx + 1, cy + 1, stud)
            setpx(px, cx, cy, stud_hi)
        # 顶部两角各落 2 粒像素雪点（位于 16px 角切片内，拉伸不重复）
        for (sx, sy) in ((11, 6), (12, 9), (w - 12, 6), (w - 13, 9)):
            setpx(px, sx, sy, (232, 244, 255))
    return img


HUD_PALETTES = {
    # 深蓝主面板（比分牌 / 横幅 / 结算卡片）
    'dark': {
        'ink': (8, 12, 32), 'rim': (58, 94, 172), 'hi': (112, 152, 226),
        'surface': (20, 32, 68), 'fill': (20, 32, 68), 'shade': (14, 22, 50), 'deep': (10, 16, 40),
    },
    # 紫蓝次面板（提示条 / 榜单行）
    'surface': {
        'ink': (8, 10, 30), 'rim': (56, 76, 142), 'hi': (96, 124, 192),
        'surface': (27, 40, 82), 'fill': (27, 40, 82), 'shade': (19, 28, 62), 'deep': (13, 20, 48),
    },
    'gold': {
        'ink': (46, 24, 6), 'rim': (146, 72, 8), 'hi': (255, 246, 190),
        'surface': (255, 196, 64), 'fill': (255, 196, 64), 'shade': (228, 140, 26), 'deep': (176, 92, 12),
    },
    'red': {
        'ink': (48, 8, 22), 'rim': (132, 16, 48), 'hi': (255, 160, 174),
        'surface': (246, 66, 102), 'fill': (246, 66, 102), 'shade': (196, 36, 74), 'deep': (146, 22, 52),
    },
    'blue': {
        'ink': (8, 20, 62), 'rim': (14, 52, 132), 'hi': (162, 216, 255),
        'surface': (52, 138, 248), 'fill': (52, 138, 248), 'shade': (30, 102, 212), 'deep': (20, 74, 168),
    },
}


# ---------------------------------------------------------------------------
# 爱心血格：20x20（10x10 逻辑格 ×2，粗像素）
# ---------------------------------------------------------------------------
HEART_CELL = 2
HEART_GRID = [
    "0110110",
    "1111111",
    "1111111",
    "1111111",
    "0111110",
    "0011100",
    "0001000",
]


def _dilate(cells):
    out = set()
    for (c, r) in cells:
        for dc, dr in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            out.add((c + dc, r + dr))
    return out


def build_heart(full):
    rows = HEART_GRID
    cells = set()
    for r, line in enumerate(rows):
        for c, ch in enumerate(line):
            if ch == '1':
                cells.add((c, r))
    # 居中到 10x10 逻辑格
    off_c, off_r = 1, 1
    cells = {(c + off_c, r + off_r) for (c, r) in cells}
    outline = _dilate(cells) - cells
    gw = gh = 10
    S = HEART_CELL
    img = Image.new('RGBA', (gw * S, gh * S), (0, 0, 0, 0))
    px = img.load()
    if full:
        ink = (44, 10, 28)
        body = (244, 68, 100)
        hi = (255, 186, 198)
        shade = (194, 34, 68)
        deep = (150, 22, 54)
    else:
        ink = (14, 18, 46)
        body = (38, 52, 96)
        hi = (62, 82, 134)
        shade = (28, 38, 74)
        deep = (22, 30, 60)

    def cell_color(c, r):
        if (c, r) in outline:
            return ink
        if (c, r) not in cells:
            return None
        # 高光：左上两瓣的内侧
        if full:
            if (c, r) in ((1, 2), (2, 1), (2, 2), (5, 2), (6, 1)):
                return hi
            if (c, r) in ((7, 5), (8, 5), (5, 6), (6, 6), (7, 6), (4, 5), (3, 6)):
                return shade
            if (c, r) in ((5, 7), (6, 7), (7, 7)):
                return deep
            return body
        else:
            if (c, r) in ((1, 2), (2, 1), (2, 2)):
                return hi
            if (c, r) in ((7, 5), (8, 5), (5, 6), (6, 6), (7, 6)):
                return deep
            if (c, r) in ((3, 5), (4, 6), (5, 5)):
                return shade
            return body

    for r in range(gh):
        for c in range(gw):
            col = cell_color(c, r)
            if col is None:
                continue
            for dy in range(S):
                for dx in range(S):
                    setpx(px, c * S + dx, r * S + dy, col)
    # 收紧到实际包围盒并居中到 20x20
    bbox = img.getbbox()
    if bbox is not None:
        cropped = img.crop(bbox)
        out = Image.new('RGBA', (gw * S, gh * S), (0, 0, 0, 0))
        out.paste(cropped, ((gw * S - cropped.width) // 2, (gh * S - cropped.height) // 2))
        return out
    return img


# ---------------------------------------------------------------------------
# 雪夜主题卡片（主界面 / 选角页 / 商店）：96x96，九宫格边距 36
# 深蓝/深红/暖金底 + 冰蓝或暖金描边 + 内框线 + 圣诞角落装饰
# ---------------------------------------------------------------------------
CARD_PALETTES = {
    'night': {
        'ink': (6, 10, 28), 'rim': (72, 120, 220), 'rim_hi': (168, 218, 255),
        'fill': (24, 36, 78), 'side': (18, 28, 62), 'hi': (74, 112, 188),
        'shade1': (16, 26, 58), 'shade2': (10, 16, 40), 'frame': (52, 80, 148),
        'stud': (255, 206, 96), 'stud_hi': (255, 244, 190),
        'snow': (234, 246, 255), 'snow_sh': (156, 194, 238),
    },
    'blue': {
        'ink': (6, 10, 28), 'rim': (40, 104, 230), 'rim_hi': (140, 200, 255),
        'fill': (20, 42, 98), 'side': (16, 34, 82), 'hi': (78, 134, 238),
        'shade1': (14, 30, 72), 'shade2': (8, 18, 50), 'frame': (48, 86, 178),
        'stud': (190, 226, 255), 'stud_hi': (245, 252, 255),
        'snow': (236, 247, 255), 'snow_sh': (156, 194, 238),
    },
    'red': {
        'ink': (12, 8, 26), 'rim': (160, 54, 96), 'rim_hi': (255, 158, 184),
        'fill': (60, 26, 60), 'side': (48, 20, 50), 'hi': (132, 68, 112),
        'shade1': (42, 18, 46), 'shade2': (28, 10, 32), 'frame': (112, 50, 92),
        'stud': (255, 214, 150), 'stud_hi': (255, 248, 220),
        'snow': (255, 236, 244), 'snow_sh': (224, 158, 186),
    },
    'gold': {
        'ink': (44, 20, 8), 'rim': (176, 96, 18), 'rim_hi': (255, 234, 160),
        'fill': (255, 190, 58), 'side': (236, 152, 32), 'hi': (255, 238, 160),
        'shade1': (226, 142, 30), 'shade2': (168, 92, 14), 'frame': (206, 120, 24),
        'stud': (136, 62, 8), 'stud_hi': (255, 250, 214),
        'snow': (255, 252, 238), 'snow_sh': (238, 204, 142),
    },
}


def build_card_night(pal_key):
    p = CARD_PALETTES[pal_key]
    img = build_decor_card(p, r=CARD_RADIUS)
    px = img.load()
    # 四角铆钉高光（保留像素铆钉元素）
    for (cx, cy) in ((6, 6), (CARD_SIZE - 8, 6), (6, CARD_SIZE - 8), (CARD_SIZE - 8, CARD_SIZE - 8)):
        setpx(px, cx, cy, p['stud'])
        setpx(px, cx + 1, cy, p['stud'])
        setpx(px, cx, cy + 1, p['stud'])
        setpx(px, cx, cy, p['stud_hi'])
    return img


# ---------------------------------------------------------------------------
# 生成全部资源
# ---------------------------------------------------------------------------

def generate():
    os.makedirs(UI_DIR, exist_ok=True)
    os.makedirs(HUD_DIR, exist_ok=True)
    made = []

    for key, tone in TONES.items():
        for state in ('normal', 'hover', 'pressed'):
            made.append(save(build_button(tone, state), UI_DIR, 'btn_%s_%s.png' % (key, state)))
        made.append(save(build_button(DISABLED, 'disabled'), UI_DIR, 'btn_%s_disabled.png' % key))

    made.append(save(build_card(), UI_DIR, 'card_light.png'))
    for k in ('blue', 'red', 'night', 'gold', 'green', 'purple'):
        made.append(save(build_tile(k), UI_DIR, 'tile_%s.png' % k))
    for key in ('night', 'blue', 'red', 'gold'):
        made.append(save(build_card_night(key), UI_DIR, 'card_%s.png' % key))
    made.append(save(build_badge(TONES['gold']), UI_DIR, 'badge_gold.png'))
    made.append(save(build_badge(TONES['blue']), UI_DIR, 'badge_blue.png'))
    made.append(save(build_avatar_box(), UI_DIR, 'avatar_box.png'))
    made.append(save(build_tag(TONES['blue']), UI_DIR, 'tag_blue.png'))
    made.append(save(build_tag(TONES['gold']), UI_DIR, 'tag_gold.png'))

    for key, pal in HUD_PALETTES.items():
        stud = (150, 196, 255) if key in ('dark', 'surface') else (255, 250, 220)
        made.append(save(build_panel(pal, r=6, stud=stud), HUD_DIR, 'panel_%s.png' % key))
    made.append(save(build_heart(True), HUD_DIR, 'heart_full.png'))
    made.append(save(build_heart(False), HUD_DIR, 'heart_empty.png'))
    # 旧的 16x16 血格同步换成像素爱心（保留文件名兼容旧引用）
    save(build_heart(True).resize((16, 16), Image.NEAREST), HUD_DIR, 'hp_cell.png')
    save(build_heart(False).resize((16, 16), Image.NEAREST), HUD_DIR, 'hp_cell_empty.png')
    return made


def build_sheet():
    """把套件按 4x 放大拼成一张检查图（.tmp/ui_kit_sheet.png）。"""
    S = 4
    pad = 16
    btn_states = ('normal', 'hover', 'pressed', 'disabled')
    btn_w, btn_h = 140, BTN_SIZE
    cols = 4
    row_h = btn_h * S + 28
    head_h = 30
    W = pad + cols * (btn_w * S + pad) + 150
    H = head_h + len(TONES) * row_h + pad + 120 + CARD_SIZE * S + pad + 40 + 140 + pad
    sheet = Image.new('RGB', (W, H), (34, 78, 150))
    # 按钮矩阵（拉伸到 140 宽检查九宫格无缝）
    y = head_h
    for key in TONES:
        x = pad
        for state in btn_states:
            im = Image.open(os.path.join(UI_DIR, 'btn_%s_%s.png' % (key, state))).convert('RGBA')
            # 用 9-slice 方式手动拼成 140x48
            tile = Image.new('RGBA', (btn_w, BTN_SIZE), (0, 0, 0, 0))
            sl = BTN_SLICE
            tile.paste(im.crop((0, 0, sl, sl)), (0, 0))
            tile.paste(im.crop((im.width - sl, 0, im.width, sl)), (btn_w - sl, 0))
            tile.paste(im.crop((0, im.height - sl, sl, im.height)), (0, BTN_SIZE - sl))
            tile.paste(im.crop((im.width - sl, im.height - sl, im.width, im.height)), (btn_w - sl, BTN_SIZE - sl))
            tile.paste(im.crop((sl, 0, im.width - sl, sl)).resize((btn_w - 2 * sl, sl)), (sl, 0))
            tile.paste(im.crop((sl, im.height - sl, im.width - sl, im.height)).resize((btn_w - 2 * sl, sl)), (sl, BTN_SIZE - sl))
            tile.paste(im.crop((0, sl, sl, im.height - sl)).resize((sl, BTN_SIZE - 2 * sl)), (0, sl))
            tile.paste(im.crop((im.width - sl, sl, im.width, im.height - sl)).resize((sl, BTN_SIZE - 2 * sl)), (btn_w - sl, sl))
            tile.paste(im.crop((sl, sl, im.width - sl, im.height - sl)).resize((btn_w - 2 * sl, BTN_SIZE - 2 * sl)), (sl, sl))
            sheet.paste(tile.resize((btn_w * S, btn_h * S), Image.NEAREST), (x, y), tile.resize((btn_w * S, btn_h * S), Image.NEAREST))
            x += btn_w * S + pad
        y += row_h
    # 卡片
    card = Image.open(os.path.join(UI_DIR, 'card_light.png')).convert('RGBA')
    sheet.paste(card.resize((CARD_SIZE * S, CARD_SIZE * S), Image.NEAREST), (pad, y), card.resize((CARD_SIZE * S, CARD_SIZE * S), Image.NEAREST))
    bx = pad + CARD_SIZE * S + pad
    for nm in ('badge_gold', 'badge_blue', 'avatar_box', 'tag_blue'):
        im = Image.open(os.path.join(UI_DIR, nm + '.png')).convert('RGBA')
        big = im.resize((im.width * S, im.height * S), Image.NEAREST)
        sheet.paste(big, (bx, y), big)
        bx += im.width * S + pad
    y += CARD_SIZE * S + pad
    for nm in ('panel_dark', 'panel_surface', 'panel_gold', 'panel_red', 'panel_blue', 'heart_full', 'heart_empty'):
        im = Image.open(os.path.join(HUD_DIR, nm + '.png')).convert('RGBA')
        big = im.resize((im.width * S, im.height * S), Image.NEAREST)
        sheet.paste(big, (bx if False else pad + (('panel_dark', 'panel_surface', 'panel_gold', 'panel_red', 'panel_blue', 'heart_full', 'heart_empty').index(nm)) * 160, y), big)
    out = os.path.join(ROOT, '.tmp', 'ui_kit_sheet.png')
    os.makedirs(os.path.dirname(out), exist_ok=True)
    sheet.save(out)
    print('sheet', out, sheet.size)


if __name__ == '__main__':
    files = generate()
    print('generated %d sprites' % len(files))
    if '--sheet' in sys.argv:
        build_sheet()
