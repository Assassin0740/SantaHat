#!/usr/bin/env python3
"""gen_ui.py — 生成界面图片（金币图标 + 角色/皮肤头像）。

输出（assets/image/ui/）：
  coin.png            96x96 金币图标（矢量风渐变圆币，4x 超采样抗锯齿后缩小）
  skin_<skinId>.png   64x64 角色/皮肤头像（对应图集第 0 帧 32x32 的 2x 放大）
同时为缺失的 PNG 写入 .meta（uuid 与项目资源一致）。
用法（工程根目录）：python assets/generators/gen_ui.py
"""
import base64
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'ui')
CHAR_DIR = os.path.join(ROOT, 'assets', 'image', 'character')

# 皮肤 id -> 图集文件名（与 Settings.Skins 保持一致）
SKINS = [
    ('lazi_classic', 'Lazi.png'),
    ('lazi_ice', 'Lazi_Ice.png'),
    ('leizi_classic', 'Leizi.png'),
    ('leizi_thunder', 'Leizi_Thunder.png'),
    ('qiezi_classic', 'Qiezi.png'),
    ('qiezi_flame', 'Qiezi_Flame.png'),
    ('taozi_classic', 'Taozi.png'),
    ('taozi_mint', 'Taozi_Mint.png'),
    ('baitong_classic', 'Baitong.png'),
    ('baitong_gold', 'Baitong_Gold.png'),
    ('fantuan_classic', 'Fantuan.png'),
    ('fantuan_salmon', 'Fantuan_Salmon.png'),
    ('mogu_classic', 'Mogu.png'),
    ('mogu_starry', 'Mogu_Starry.png'),
    ('buding_classic', 'Buding.png'),
    ('buding_berry', 'Buding_Berry.png'),
    ('denglong_classic', 'Denglong.png'),
    ('xueren_classic', 'Xueren.png'),
    ('xueren_moon', 'Xueren_Moon.png'),
    # 仅换帽皮的付费款（Settings 里 path 复用基础图集，只有 hatPath 不同）
    ('denglong_blackhat', 'Denglong.png'),
    ('xueren_garden', 'Xueren.png'),
]


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def build_coin():
    """96x96 金币：外圈深金、内面亮金纵向渐变、内圈压线、左上高光圆点、中心菱形反光。"""
    S = 4
    N = 96 * S
    cx = cy = (N - 1) * 0.5
    R = N * 0.5 - 2 * S
    rim_top, rim_bot = (255, 220, 122), (200, 118, 16)
    face_top, face_bot = (255, 240, 160), (246, 174, 36)
    ring_col = (206, 132, 20)
    img = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    pix = img.load()
    for y in range(N):
        ny = (y - cy) / R
        for x in range(N):
            nx = (x - cx) / R
            r2 = nx * nx + ny * ny
            if r2 > 1.0:
                continue
            r = r2 ** 0.5
            t = (ny + 1) * 0.5  # 0 顶部 → 1 底部
            col = lerp(rim_top, rim_bot, t)
            if r <= 0.78:
                col = lerp(face_top, face_bot, t)
                if 0.62 <= r <= 0.665:
                    col = lerp(col, ring_col, 0.55)
            hx, hy, hr = -0.30, -0.32, 0.165
            if (nx - hx) ** 2 + (ny - hy) ** 2 <= hr * hr:
                col = lerp(col, (255, 255, 238), 0.82)
            if abs(nx) * 2.5 + abs(ny) <= 0.40:
                col = lerp(col, (255, 251, 214), 0.74)
            pix[x, y] = (col[0], col[1], col[2], 255)
    img = img.resize((96, 96), Image.LANCZOS)
    out = os.path.join(OUT_DIR, 'coin.png')
    img.save(out)
    ensure_meta(out)
    print('saved', out, img.size)


def build_portraits():
    for skin_id, atlas in SKINS:
        src = os.path.join(CHAR_DIR, atlas)
        im = Image.open(src).convert('RGBA')
        frame = im.crop((0, 0, 32, 32)).resize((64, 64), Image.NEAREST)
        out = os.path.join(OUT_DIR, 'skin_%s.png' % skin_id)
        frame.save(out)
        ensure_meta(out)
        print('saved', out, frame.size)


if __name__ == '__main__':
    os.makedirs(OUT_DIR, exist_ok=True)
    build_coin()
    build_portraits()
