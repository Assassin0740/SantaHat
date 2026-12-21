#!/usr/bin/env python3
"""gen_menu_style.py — 球球大作战风的明亮气泡主视觉素材（菜单背景 + 标题 Logo）。

输出（assets/image/ui/）：
  menu_bg.png     1920x1080 糖果蓝渐变背景：光晕、光束、透明气泡、星光雪花、雪丘
  logo_title.png  （已弃用：标题 LOGO 改由 gen_pixel_logo.py 生成像素版「圣诞帽大作战」）

用法（工程根目录）：python assets/generators/gen_menu_style.py
"""
import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'ui')
FONT_BOLD = os.path.join(ROOT, 'assets', 'Fonts', 'Bold.ttf')


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    # 运行期真正生成 meta 的是资源工具；这里仅保证脚本可独立运行（若已存在则不动）
    import base64
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}\n' % uid)


def lerp(a, b, t):
    return a + (b - a) * t


# ---------------------------------------------------------------------------
# 菜单背景
# ---------------------------------------------------------------------------

def build_menu_bg():
    W, H = 1920, 1080
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    ty = yy / (H - 1)
    tx = xx / (W - 1)

    # 三段糖果蓝纵向渐变（顶：晴空青蓝 → 中：亮蓝 → 底：靛蓝）
    top = np.array([64, 208, 255], np.float32)
    mid = np.array([40, 146, 255], np.float32)
    bot = np.array([78, 94, 240], np.float32)
    k1 = np.clip(ty / 0.55, 0, 1)[..., None]
    k2 = np.clip((ty - 0.55) / 0.45, 0, 1)[..., None]
    img = lerp(top, mid, k1)
    img = lerp(img, bot, k2)

    # 中心上方白色柔光（聚光舞台感）
    gx, gy = W * 0.5, H * 0.16
    d = np.sqrt(((xx - gx) / 760) ** 2 + ((yy - gy) / 520) ** 2)
    glow = np.clip(1 - d, 0, 1) ** 2.0
    img = img + glow[..., None] * np.array([120, 120, 110], np.float32)

    # 右下粉紫暖光点缀 + 左下青色光点缀（糖果多巴胺色）
    d2 = np.sqrt(((xx - W * 0.92) / 520) ** 2 + ((yy - H * 0.88) / 440) ** 2)
    glow2 = np.clip(1 - d2, 0, 1) ** 2.2
    img = img + glow2[..., None] * np.array([110, 30, 90], np.float32)
    d3 = np.sqrt(((xx - W * 0.06) / 520) ** 2 + ((yy - H * 0.92) / 420) ** 2)
    glow3 = np.clip(1 - d3, 0, 1) ** 2.2
    img = img + glow3[..., None] * np.array([30, 120, 110], np.float32)

    # 顶部放射光束（中心向外扩散的柔和扇形亮带）
    ang = np.arctan2(yy - H * 0.1, xx - W * 0.5)
    rays = (np.sin(ang * 11.0 + 0.6) * 0.5 + 0.5) ** 4 * np.clip(1 - ty * 1.15, 0, 1)
    img = img + rays[..., None] * np.array([26, 34, 30], np.float32)

    img = np.clip(img, 0, 255)
    base = Image.fromarray(img.astype(np.uint8), 'RGB').convert('RGBA')

    # ---- 透明气泡（肥皂泡质感：淡蓝内透 + 亮边 + 左上高光） ----
    rnd = random.Random(20261217)
    bubbles = []
    # 角落/边缘多放，中心被面板遮住也无所谓
    spots = [
        (90, 120, 95), (300, 60, 44), (1780, 110, 110), (1650, 300, 52), (1850, 470, 34),
        (70, 430, 60), (210, 640, 36), (1820, 760, 76), (120, 900, 88), (420, 1010, 46),
        (1500, 990, 60), (1720, 950, 36), (760, 60, 30), (1180, 50, 40), (560, 140, 26),
        (1360, 150, 28), (960, 120, 34), (40, 250, 24), (1890, 230, 26), (350, 870, 24),
        (1600, 640, 22), (250, 330, 20), (1450, 410, 20), (830, 960, 22), (1120, 930, 20),
    ]
    for (cx, cy, r) in spots:
        bubbles.append((cx, cy, r))
    for _ in range(10):
        bubbles.append((rnd.uniform(40, W - 40), rnd.uniform(40, H * 0.86), rnd.uniform(10, 22)))

    for (cx, cy, r) in bubbles:
        r = int(r)
        cx, cy = int(cx), int(cy)
        x0, x1 = max(0, cx - r - 2), min(W, cx + r + 3)
        y0, y1 = max(0, cy - r - 2), min(H, cy + r + 3)
        if x1 <= x0 or y1 <= y0:
            continue
        ly, lx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        nx = (lx - cx) / r
        ny = (ly - cy) / r
        rr = np.sqrt(nx * nx + ny * ny)
        inside = rr <= 1.0
        if not inside.any():
            continue
        # 球面透光：中心几乎透明，靠边缘亮起来（菲涅尔）
        rim = np.clip((rr - 0.55) / 0.45, 0, 1) ** 1.6
        a = np.where(inside, 0.10 + 0.34 * rim, 0.0)
        col_in = np.array([190, 236, 255], np.float32)
        col_rim = np.array([255, 255, 255], np.float32)
        col = col_in + (col_rim - col_in) * rim[..., None]
        # 左上镜面高光（椭圆亮斑）
        hx, hy = nx + 0.36, ny + 0.40
        hd = np.sqrt((hx / 0.42) ** 2 + (hy / 0.28) ** 2)
        hl = np.clip(1 - hd, 0, 1) ** 1.2
        col = col + hl[..., None] * np.array([150, 150, 140], np.float32)
        a = np.clip(a + hl * 0.62, 0, 0.92)
        # 右下小反光点
        hx2, hy2 = nx - 0.42, ny - 0.46
        hd2 = np.sqrt((hx2 / 0.16) ** 2 + (hy2 / 0.10) ** 2)
        hl2 = np.clip(1 - hd2, 0, 1)
        a = np.clip(a + hl2 * 0.35, 0, 0.92)
        patch = base.crop((x0, y0, x1, y1))
        arr = np.array(patch).astype(np.float32)
        aa = (a * inside)[..., None]
        arr[..., :3] = arr[..., :3] * (1 - aa) + col * aa
        arr[..., 3] = 255
        base.paste(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), 'RGBA'), (x0, y0))

    # ---- 雪花 / 四角星闪光（矢量 polygon 叠加） ----
    spark = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(spark)

    def star4(cx, cy, r, color, inner=0.28):
        pts = []
        for i in range(8):
            a = i * math.pi / 4 - math.pi / 2
            rad = r if i % 2 == 0 else r * inner
            pts.append((cx + math.cos(a) * rad, cy + math.sin(a) * rad))
        sd.polygon(pts, fill=color)

    rnd2 = random.Random(77)
    for _ in range(56):
        cx = rnd2.uniform(20, W - 20)
        cy = rnd2.uniform(20, H * 0.9)
        r = rnd2.choice([5, 6, 7, 8, 10, 12, 14, 18])
        a = rnd2.randint(120, 230)
        star4(cx, cy, r, (255, 255, 255, a))
        if r >= 12:
            star4(cx, cy, r * 0.45, (255, 248, 210, min(255, a + 20)), inner=0.42)

    # 软辉光让星光有发光感
    glow_sp = spark.filter(ImageFilter.GaussianBlur(3.0))
    base = Image.alpha_composite(base, glow_sp)
    base = Image.alpha_composite(base, spark)

    # ---- 底部雪丘（三层圆润波浪，糖果卡通感） ----
    def hill_layer(base_img, y_base, amp, freq, phase, color, edge=None, edge_w=6):
        layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        pts = [(0, H)]
        for x in range(0, W + 16, 16):
            y = y_base + math.sin(x * freq + phase) * amp + math.sin(x * freq * 2.3 + phase * 1.7) * amp * 0.35
            pts.append((x, y))
        pts.append((W, H))
        d.polygon(pts, fill=color)
        out = Image.alpha_composite(base_img, layer)
        if edge is not None:
            ed = Image.new('RGBA', (W, H), (0, 0, 0, 0))
            de = ImageDraw.Draw(ed)
            epts = []
            for x in range(0, W + 16, 16):
                y = y_base + math.sin(x * freq + phase) * amp + math.sin(x * freq * 2.3 + phase * 1.7) * amp * 0.35
                epts.append((x, y))
            de.line(epts, fill=edge, width=edge_w, joint='curve')
            out = Image.alpha_composite(out, ed)
        return out

    base = hill_layer(base, 912, 46, 0.0042, 0.4, (140, 214, 255, 150), (220, 246, 255, 150), 5)
    base = hill_layer(base, 968, 38, 0.0056, 2.1, (198, 238, 255, 205), (255, 255, 255, 220), 6)
    base = hill_layer(base, 1022, 26, 0.0072, 4.4, (246, 252, 255, 245), (255, 255, 255, 255), 7)

    out = os.path.join(OUT_DIR, 'menu_bg.png')
    base.convert('RGB').save(out, optimize=True)
    ensure_meta(out)
    print('saved', out, base.size)


# ---------------------------------------------------------------------------
# 标题 Logo
# ---------------------------------------------------------------------------

def build_logo():
    text = '雪帽大作战'
    font_size = 108
    font = ImageFont.truetype(FONT_BOLD, font_size)
    tmp = Image.new('L', (10, 10), 0)
    td = ImageDraw.Draw(tmp)
    bbox = td.textbbox((0, 0), text, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    pad_x = 36
    pad_top = 104     # 给圣诞帽留出空间
    pad_bottom = 40
    W, H = tw + pad_x * 2 + 10, th + pad_top + pad_bottom + 10

    mask = Image.new('L', (W, H), 0)
    md = ImageDraw.Draw(mask)
    ox = pad_x - bbox[0] + 6
    oy = pad_top - bbox[1]
    md.text((ox, oy), text, font=font, fill=255)

    # 圆润外描边（深海军蓝）：高斯模糊 + 阈值硬化近似圆盘膨胀
    outline_r = 9
    m_arr = np.array(mask).astype(np.float32) / 255.0
    blur = mask.filter(ImageFilter.GaussianBlur(outline_r * 0.72))
    b_arr = np.array(blur).astype(np.float32) / 255.0
    outline_mask = np.clip(b_arr * 2.6, 0, 1)
    outline_mask = np.maximum(outline_mask, m_arr)
    om_img = Image.fromarray((np.clip((outline_mask - 0.28) * 6.0, 0, 1) * 255).astype(np.uint8), 'L')
    om_img = om_img.filter(ImageFilter.GaussianBlur(0.8))
    rim_arr = np.array(om_img).astype(np.float32) / 255.0

    # 立体厚度（向下挤出 7px）：暖棕金
    extrude = np.zeros((H, W, 4), np.float32)
    e_rgb = np.array([146, 78, 16], np.float32)
    for dyy in range(1, 8):
        shifted = np.roll(rim_arr, dyy, axis=0)
        shifted[:dyy, :] = 0
        a = shifted[..., None]
        extrude[..., :3] = extrude[..., :3] * (1 - a) + e_rgb * a
        extrude[..., 3] = np.clip(extrude[..., 3] + a[..., 0] * 255, 0, 255)
    extrude_img = Image.fromarray(np.clip(extrude, 0, 255).astype(np.uint8), 'RGBA')

    # 主描边（深海军蓝）
    rim_np = np.zeros((H, W, 4), np.float32)
    rim_np[..., :3] = np.array([16, 38, 104], np.float32)
    rim_np[..., 3] = rim_arr * 255
    rim = Image.fromarray(rim_np.astype(np.uint8), 'RGBA')

    # 文字填充：冰雪白 → 奶油黄 → 暖金 渐变 + 顶部内高光
    yy = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    ys, ye = oy / H, (oy + th) / H
    t = np.clip((yy - ys) / max(1e-5, ye - ys), 0, 1)
    c0 = np.array([255, 255, 255], np.float32)
    c1 = np.array([255, 246, 186], np.float32)
    c2 = np.array([255, 186, 60], np.float32)
    k1 = np.clip(t / 0.52, 0, 1)[..., None]
    k2 = np.clip((t - 0.52) / 0.48, 0, 1)[..., None]
    grad = (c0 + (c1 - c0) * k1)
    grad = grad + (c2 - grad) * k2
    grad = np.broadcast_to(grad, (H, W, 3)).copy()
    fill = np.zeros((H, W, 4), np.float32)
    fill[..., :3] = np.clip(grad, 0, 255)
    fill[..., 3] = m_arr * 255
    fill_img = Image.fromarray(fill.astype(np.uint8), 'RGBA')

    # 白色内描边高光线（沿字形边缘内侧提亮）
    m_small = mask.filter(ImageFilter.MinFilter(5))
    il = np.clip(np.array(mask).astype(np.float32) - np.array(m_small).astype(np.float32), 0, 255) / 255.0
    il_rgba = np.zeros((H, W, 4), np.float32)
    il_rgba[..., :3] = 255
    il_rgba[..., 3] = il * 150
    inner_line = Image.fromarray(il_rgba.astype(np.uint8), 'RGBA')

    # 深色投影（向下偏移 + 模糊）
    sh_arr = np.zeros((H, W, 4), np.float32)
    sh_arr[..., :3] = np.array([8, 22, 64], np.float32)
    sh_arr[..., 3] = np.roll(rim_arr, 12, axis=0) * 130
    sh_arr[:12, :, 3] = 0
    shadow = Image.fromarray(sh_arr.astype(np.uint8), 'RGBA').filter(ImageFilter.GaussianBlur(7))

    canvas = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    canvas = Image.alpha_composite(canvas, shadow)
    canvas = Image.alpha_composite(canvas, extrude_img)
    canvas = Image.alpha_composite(canvas, rim)
    canvas = Image.alpha_composite(canvas, fill_img)
    canvas = Image.alpha_composite(canvas, inner_line)

    # ---- 小圣诞帽：斜戴在「帽」字上方，红帽身 + 白绒檐 + 白绒球 + 深蓝描边 ----
    hat = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hat)
    hx, hy = int(ox + tw * 0.30), int(oy + 2)
    body_pts = [
        (hx - 26, hy - 1), (hx + 10, hy - 8), (hx + 38, hy - 30), (hx + 54, hy - 48),
        (hx + 28, hy - 2), (hx + 21, hy + 7), (hx - 22, hy + 9),
    ]
    hd.polygon(body_pts, fill=(232, 44, 62, 255))
    hd.polygon([(hx - 4, hy - 3), (hx + 16, hy - 9), (hx + 36, hy - 27), (hx + 46, hy - 40),
                (hx + 30, hy - 20), (hx + 8, hy - 5)], fill=(255, 112, 122, 200))
    hd.ellipse([hx - 40, hy - 5, hx + 38, hy + 21], fill=(255, 255, 255, 255))
    hd.ellipse([hx - 32, hy + 2, hx + 30, hy + 18], fill=(226, 240, 255, 255))
    px, py = hx + 56, hy - 49
    hd.ellipse([px - 15, py - 15, px + 15, py + 15], fill=(255, 255, 255, 255))
    hd.ellipse([px - 10, py - 10, px + 3, py + 1], fill=(255, 255, 255, 255))

    # 帽子整体圆盘描边（深蓝）
    hat_blur = hat.filter(ImageFilter.GaussianBlur(3.2))
    hb = np.array(hat_blur).astype(np.float32)
    hb_mask = np.clip((hb[..., 3] / 255.0) * 2.6, 0, 1)
    hat_rim_np = np.zeros((H, W, 4), np.float32)
    hat_rim_np[..., :3] = np.array([16, 38, 104], np.float32)
    hat_rim_np[..., 3] = np.clip((hb_mask - 0.24) * 5.5, 0, 1) * 255
    hat_rim_img = Image.fromarray(hat_rim_np.astype(np.uint8), 'RGBA')
    canvas = Image.alpha_composite(canvas, hat_rim_img)
    canvas = Image.alpha_composite(canvas, hat)

    # 周围小雪花
    sd2 = ImageDraw.Draw(canvas)
    for (sx_, sy_, sr_) in [(ox - 6, oy + 16, 7), (ox + tw + 14, oy + th * 0.55, 8),
                            (ox + tw * 0.62, oy - 10, 5), (ox + tw + 8, oy + 4, 5),
                            (ox - 12, oy + th * 0.80, 5)]:
        pts = []
        for i in range(8):
            a = i * math.pi / 4
            rad = sr_ if i % 2 == 0 else sr_ * 0.3
            pts.append((sx_ + math.cos(a) * rad, sy_ + math.sin(a) * rad))
        sd2.polygon(pts, fill=(255, 255, 255, 235))

    bbox2 = canvas.getbbox()
    if bbox2:
        canvas = canvas.crop((max(0, bbox2[0] - 4), max(0, bbox2[1] - 4),
                              min(W, bbox2[2] + 4), min(H, bbox2[3] + 4)))

    out = os.path.join(OUT_DIR, 'logo_title.png')
    canvas.save(out, optimize=True)
    ensure_meta(out)
    print('saved', out, canvas.size)


if __name__ == '__main__':
    os.makedirs(OUT_DIR, exist_ok=True)
    build_menu_bg()
    # 标题 LOGO 已改由 gen_pixel_logo.py 生成像素风「圣诞帽大作战」，这里不再覆盖 logo_title.png
    print('skip build_logo (use gen_pixel_logo.py)')
