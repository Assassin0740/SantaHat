#!/usr/bin/env python3
"""gen_hats.py — 第一代风格圣诞帽像素贴图生成器（经典红帽 + 11 款纯换色皮肤帽皮）。

输出（assets/image/game/，均 38x38 单帧 RGBA，对应 Settings.Textures.Hat 世界尺寸 38/45）：
  Hat.png          经典圣诞帽（红帽身 + 底部白绒边 + 右侧白绒球 + 黑描边；所有经典皮肤共用）
  Hat_Ice.png      冰霜圣诞帽（冰蓝纯换色）        ← 冰霜垃圾桶 lazi_ice
  Hat_Thunder.png 紫电圣诞帽（亮紫纯换色）        ← 紫电雷子 leizi_thunder
  Hat_Flame.png    赤焰圣诞帽（橙红纯换色）       ← 赤焰茄子 qiezi_flame
  Hat_Mint.png     薄荷圣诞帽（薄荷绿纯换色）     ← 薄荷桃子 taozi_mint
  Hat_Gold.png     黄金圣诞帽（金色纯换色）       ← 黄金桶 baitong_gold
  Hat_Salmon.png   三文鱼圣诞帽（三文鱼粉纯换色） ← 三文鱼饭团 fantuan_salmon
  Hat_Starry.png   星夜圣诞帽（靛蓝纯换色）       ← 星夜蘑菇 mogu_starry
  Hat_Berry.png    草莓圣诞帽（草莓粉纯换色）     ← 草莓布丁 buding_berry
  Hat_Moon.png     月夜圣诞帽（夜蓝纯换色）       ← 月夜雪人 xueren_moon
  Hat_Black.png    黑色圣诞帽（炭黑纯换色）       ← 黑帽灯笼 denglong_blackhat
  Hat_Garden.png   花园圣诞帽（嫩绿纯换色）       ← 花园雪人 xueren_garden

造型来源：git 历史第一代圣诞帽（6d7c940 32x32 / ecf1bde 38x38）——圆顶帽身 + 向右垂落的
软帽尾 + 底部云朵状白绒帽檐 + 尾端白绒球 + 1px 纯黑描边。本生成器把第一代 38x38 剪影压成
一张 38 行的字母点阵（GRID），所有帽皮共用同一张剪影：付费皮肤只换帽身/绒边/绒球配色，
逐像素 alpha 与经典款完全一致；外置闪光由 View 世界层绘制，不烘进图集。

GRID 字母图例：
  . 透明   K 黑描边
  A 帽身高光   B 帽身主色   C 帽身中影   D 帽身深影   E 帽身最深影
  F 白绒高光   G 白绒阴影   H 白绒深影（帽檐与绒球共用同一套白绒色）

不使用抗锯齿，保持像素画硬边；剪影连同描边完整落在 38x38 内，与碰撞圆直径 38px 一致。
用法（工程根目录）：python assets/generators/gen_hats.py（幂等，自动为缺失 PNG 写入 .meta）
"""
import base64
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, 'assets', 'image', 'game')
W = H = 38

OUTPUTS = [
    ('classic', 'Hat.png'),
    ('ice', 'Hat_Ice.png'),
    ('thunder', 'Hat_Thunder.png'),
    ('flame', 'Hat_Flame.png'),
    ('mint', 'Hat_Mint.png'),
    ('gold', 'Hat_Gold.png'),
    ('salmon', 'Hat_Salmon.png'),
    ('starry', 'Hat_Starry.png'),
    ('berry', 'Hat_Berry.png'),
    ('moon', 'Hat_Moon.png'),
    ('black', 'Hat_Black.png'),
    ('garden', 'Hat_Garden.png'),
]

# 第一代 38x38 剪影点阵（行高 38，列宽 38）。
GRID = [
'......................................',
'......................................',
'......................................',
'......................................',
'......................................',
'......................................',
'......................................',
'..................KKKKKK..............',
'..............KKKKAABBBBK.............',
'...........KKKABBBBBBBBBBK............',
'...........KAAABBBBBBBBBBK............',
'.........KKAABBBBBBBBBBBBBK...........',
'........KAABBBBBBBBBBBBBBBBKK.........',
'.......KAAABBBBBBBBBBBBBBBBBBK........',
'.......KABBBBBBBBDDKBBBBBBBBBK........',
'......KBBBBBBBBBBBBDKBBBBBBBBBK.......',
'......KBBBBBBBBBBBBDKBBBBBBBBBK.......',
'......KABBBBBBBBBBBBDEEBBBBBBBK.......',
'.....KABBBBBBBBBBBBBDDDKCBBBBBK.......',
'.....KABBBBBBBBBBBBBBDDDKCBBBBBK......',
'.....KBBBBBBBBBBBBBBBDDDKCBBBBBK......',
'....KABBBBBBBBBBBBBDDDDDDKCDDBBK......',
'....KABBBBBBBBBBBBBDDDDDDKCDDBBK......',
'....KABBBBBBBBBBBBBBBDDDDDKBBBBBK.....',
'....KABBBBBBBBBBBBBBBBBDDDFFKDBBFK....',
'..KKCBBBBBBBBBBBBBBBBBBDDDGFFKFFFFKK..',
'.KFFCBBBBBBBBBBBBBBBBBBDDDGGKGFFFFFFK.',
'KGFFFBBCBBBBBBBBBBBBBBBDDCGGKGFFFFFFK.',
'KGFFFBBCBBBBBBBBBBBBBBBDDCGGKGFFFFFFK.',
'KFFFFFFFGCCCCCBBBBBCDCCDCFGGKGFFFFFFK.',
'KFFFFFFFFFFFFFFFFFFFFFFFFGGGGKGFFFGGK.',
'KFFFFFFFFFFFFFFFFFFFFFFFGGGGGGKGGGKK..',
'KGFFFFFFFFFFFFFFFFFFFFFFGGGGGGFKKK....',
'.KKKFFFFFFFFFFFFFFFFFFFFFGGGGGK.......',
'....KGGGGFFFFFFFFFFFFFFGGGGGGK........',
'....KKGGGFFFFFFFFFFFFFFGGGKKKK........',
'......KKHGGGHFFFFFFGGKKKKK............',
'........KKKKKKKKKKKKK.................',
]

# 白绒（帽檐 + 绒球）共用色板；描边除经典款纯黑外统一用近黑。
FUR = dict(F=(253, 253, 252, 255), G=(215, 227, 238, 255), H=(182, 187, 205, 255))
SKIN_OUTLINE = (10, 10, 18, 255)

# 每款主题：帽身 5 阶 + 白绒/描边（白绒各款一致，保证纯换色观感）。
THEMES = {
    'classic': dict(
        A=(250, 138, 104, 255), B=(223, 70, 54, 255), C=(202, 40, 46, 255),
        D=(188, 48, 52, 255), E=(113, 26, 49, 255),
        K=(0, 0, 0, 255),
    ),
    'ice': dict(
        A=(220, 248, 255, 255), B=(74, 164, 232, 255), C=(52, 128, 206, 255),
        D=(42, 104, 190, 255), E=(24, 58, 126, 255),
        K=SKIN_OUTLINE,
    ),
    'thunder': dict(
        A=(230, 206, 255, 255), B=(124, 64, 220, 255), C=(100, 46, 190, 255),
        D=(82, 34, 162, 255), E=(46, 16, 104, 255),
        K=SKIN_OUTLINE,
    ),
    'flame': dict(
        A=(255, 214, 130, 255), B=(232, 82, 38, 255), C=(198, 58, 30, 255),
        D=(168, 42, 26, 255), E=(100, 22, 16, 255),
        K=SKIN_OUTLINE,
    ),
    'mint': dict(
        A=(216, 252, 234, 255), B=(72, 190, 152, 255), C=(54, 158, 130, 255),
        D=(42, 136, 114, 255), E=(24, 88, 80, 255),
        K=SKIN_OUTLINE,
    ),
    'gold': dict(
        A=(255, 250, 204, 255), B=(244, 184, 48, 255), C=(218, 150, 30, 255),
        D=(196, 126, 22, 255), E=(126, 74, 12, 255),
        K=SKIN_OUTLINE,
    ),
    'salmon': dict(
        A=(255, 234, 222, 255), B=(242, 116, 92, 255), C=(218, 88, 72, 255),
        D=(196, 72, 62, 255), E=(138, 40, 42, 255),
        K=SKIN_OUTLINE,
    ),
    'starry': dict(
        A=(146, 154, 255, 255), B=(56, 56, 160, 255), C=(44, 42, 132, 255),
        D=(36, 32, 112, 255), E=(22, 18, 74, 255),
        K=SKIN_OUTLINE,
    ),
    'berry': dict(
        A=(255, 192, 210, 255), B=(240, 84, 122, 255), C=(216, 62, 100, 255),
        D=(194, 48, 86, 255), E=(134, 24, 60, 255),
        K=SKIN_OUTLINE,
    ),
    'moon': dict(
        A=(176, 188, 255, 255), B=(68, 76, 198, 255), C=(52, 56, 168, 255),
        D=(40, 42, 144, 255), E=(22, 20, 86, 255),
        K=SKIN_OUTLINE,
    ),
    'black': dict(
        A=(116, 116, 136, 255), B=(46, 46, 60, 255), C=(36, 36, 48, 255),
        D=(30, 30, 42, 255), E=(16, 16, 26, 255),
        K=SKIN_OUTLINE,
    ),
    'garden': dict(
        A=(206, 246, 168, 255), B=(96, 182, 82, 255), C=(76, 158, 70, 255),
        D=(60, 138, 64, 255), E=(34, 94, 50, 255),
        K=SKIN_OUTLINE,
    ),
}


def ensure_meta(path):
    meta = path + '.meta'
    if os.path.exists(meta):
        return
    uid = base64.urlsafe_b64encode(os.urandom(16)).decode().rstrip('=')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write('{\n  "uuid": "%s"\n}' % uid)


def render(theme):
    P = dict(FUR)
    P.update(THEMES[theme])
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    px = im.load()
    for y, row in enumerate(GRID):
        for x, ch in enumerate(row):
            if ch == '.':
                continue
            px[x, y] = P[ch]
    return im


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for key, fname in OUTPUTS:
        im = render(key)
        out = os.path.join(OUT_DIR, fname)
        im.save(out)
        ensure_meta(out)
        print('[hats] %-10s -> %s %dx%d' % (key, fname, W, H))


if __name__ == '__main__':
    main()
