#!/usr/bin/env python3
"""gen_hud.py — 兼容入口：局内 HUD 九宫格面板 / 像素爱心贴图现由 gen_pixel_ui.py 统一生成。

合并说明：远端 57270cc 的 HUD 重绘（20x20 三层环面板 + 16x16 爱心）与主界面
Frosty Pixel 套件（36x36 分层描边面板 + 20x20 爱心）是两套并行实现；合并后统一保留
Frosty Pixel 一套，保证主界面与 HUD 的描边 / 高光 / 阴影 / 九宫格语言一致，且与
HudSkin.panelSlice=12、HudSkin.hpSize=20 的切片参数配套。

本脚本保留旧命令入口，执行等价于 `python assets/generators/gen_pixel_ui.py`
（同时重画 image/ui/px/ 与 image/hud/ 下全部贴图）：

  panel_surface.png  36x36 深紫蓝面板（比分牌 / 提示条 / 榜单行 / 血量底板）
  panel_dark.png     36x36 深蓝面板（倒计时 / 横幅 / 结算卡片）
  panel_gold.png     36x36 金色单元格（计时正常 / MVP 行）
  panel_red.png      36x36 红色单元格（比分红方 / 紧急计时）
  panel_blue.png     36x36 蓝色单元格（比分蓝方）
  heart_full.png     20x20 实心像素爱心（剩余生命，HUD 主用）
  heart_empty.png    20x20 空心像素爱心（已损失生命，HUD 主用）
  hp_cell.png        16x16 兼容血格（实心爱心缩小版，保留文件名兼容旧引用）
  hp_cell_empty.png  16x16 兼容空格（空心爱心缩小版）

用法（工程根目录）：python assets/generators/gen_hud.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_pixel_ui  # noqa: E402

if __name__ == '__main__':
    files = gen_pixel_ui.generate()
    print('generated %d sprites (via gen_pixel_ui)' % len(files))
