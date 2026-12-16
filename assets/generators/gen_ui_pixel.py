#!/usr/bin/env python3
"""gen_ui_pixel.py — 生成界面像素图片（金币图标 + 角色/皮肤头像）。

输出（assets/image/ui/）：
  coin.png            24x24 像素金币（12x12 像素画 2x 最近邻放大）
  skin_<skinId>.png   64x64 角色/皮肤头像（对应图集第 0 帧 32x32 2x 最近邻放大）
同时为缺失的 PNG 写入 .meta（uuid 与项目资源一致）。
用法（工程根目录）：python assets/generators/gen_ui_pixel.py
"""
import base64
import json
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
]

# 12x12 像素金币：黑描边 / 金币主色 G / 高光 W / 暗面 D / 内圈暗色 O
COIN_ART = [
    "   ######   ",
    "  ##GGGG##  ",
    " #GWWGGGGD# ",
    "#GWGGGGGGDD#",
    "#GWGGGGGGDD#",
    "#GWGGOOOGDD#",
    "#GGGGOOOGDD#",
    "#GGGGOOOGDD#",
    "#GGGGGGGGDD#",
    " #GGGGGGDD# ",
    "  ##GGDD##  ",
    "   ######   ",
]
COIN_COLORS = {
    '#': (48, 30, 8, 255),
    'G': (255, 205, 58, 255),
    'W': (255, 247, 180, 255),
    'D': (208, 136, 24, 255),
    'O': (226, 164, 34, 255),
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def build_coin():
    img = Image.new('RGBA', (12, 12), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(COIN_ART):
        assert len(row) == 12, row
        for x, ch in enumerate(row):
            if ch != ' ':
                px[x, y] = COIN_COLORS[ch]
    big = img.resize((24, 24), Image.NEAREST)
    out = os.path.join(OUT_DIR, 'coin.png')
    big.save(out)
    ensure_meta(out)
    print('saved', out, big.size)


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
