-- ============================================================================
-- HudSkin.lua — 局内 HUD 的 PixelForge 像素风皮肤配置
-- 颜色 / 描边 / 硬投影 / 触控尺寸 / 字号 / 九宫格贴图路径
--
-- 字体说明：family "sans" 与共享 UI.Init 主题保持一致；HUD 侧不改主题，
-- 只在 Hud.lua 里按此表取字体与配色。若主题注册表中缺省 "sans"，
-- Hud.lua 会兜底把 Fonts/NanoPyongHanHei-Regular.ttf 登记到该 family。
-- ============================================================================

local HudSkin = {}

-- 字体（主题 fonts 声明 family "sans" -> Fonts/NanoPyongHanHei-Regular.ttf）
HudSkin.fontFamily = "sans"
HudSkin.fontPath = "Fonts/NanoPyongHanHei-Regular.ttf"

-- PixelForge 配色 token {r, g, b, a}
HudSkin.color = {
    background    = { 15, 15, 35, 255 },
    surface       = { 27, 27, 58, 255 },
    surfaceHover  = { 37, 37, 80, 255 },
    panelDark     = { 20, 20, 46, 255 },
    text          = { 240, 240, 240, 255 },
    textSecondary = { 160, 160, 192, 255 },
    border        = { 58, 58, 106, 255 },
    primary       = { 33, 189, 174, 255 },
    primaryDark   = { 25, 168, 153, 255 },
    secondary     = { 108, 92, 231, 255 },
    secondaryDark = { 74, 61, 176, 255 },
    danger        = { 255, 71, 87, 255 },
    dangerDark    = { 184, 50, 63, 255 },
    warning       = { 255, 217, 61, 255 },
    warningDark   = { 180, 118, 10, 255 },
    info          = { 69, 170, 242, 255 },
    success       = { 80, 200, 120, 255 },
    overlay       = { 0, 0, 0, 180 },
    shadow        = { 10, 10, 26, 204 },
    -- 阵营单元格平涂（沿用原 HUD 蓝 / 红亮部）
    blueFill      = { 30, 138, 255, 255 },
    blueRim       = { 10, 74, 186, 255 },
    redFill       = { 255, 50, 96, 255 },
    redRim        = { 168, 20, 60, 255 },
    hpFill        = { 255, 71, 87, 255 },
    hpEmpty       = { 42, 42, 74, 255 },
    hpTrack       = { 27, 27, 58, 255 },
}

-- 描边宽度（px）：2px 深色内描边（回退平涂用）
HudSkin.borderWidth = 2
-- 九宫格面板切片边距（px）：panel_*.png 为 36x36，四角 12x12 固定、边与中央拉伸
HudSkin.panelSlice = 12
-- 生命爱心（20x20 像素爱心，2px 逻辑格）
HudSkin.hpSize = 20
HudSkin.hpGap = 5

-- 硬投影（无模糊）：按钮 / 单元格 3px，卡片 / 面板 4px
HudSkin.shadowBtn = { x = 3, y = 3 }
HudSkin.shadowCard = { x = 4, y = 4 }

-- 移动端触控基准尺寸（基础像素）
HudSkin.touchMin = 44
HudSkin.touchRecommended = 48
HudSkin.gap = 8

-- 字号（px；nvgScale 自动换算）
HudSkin.fontSize = {
    score       = 30,
    timer       = 25,
    timerSudden = 20,
    hp          = 15,
    hint        = 16,
    tutorial    = 17,
    notice      = 16,
    banner      = 48,
    title       = 50,
    scoreBig    = 27,
    winLose     = 22,
    reason      = 15,
    myStats     = 16,
    leaderHead  = 15,
    leaderName  = 16,
    rankBadge   = 13,
    career      = 14,
    coin        = 16,
    diamond     = 14,
}

-- 九宫格贴图（相对 assets/；gen_pixel_ui.py 生成，gen_hud.py 为兼容入口）
-- hp/hpEmpty = 16x16 兼容血格（已换像素爱心）；heart/heartEmpty = 20x20 主用像素爱心
HudSkin.images = {
    surface  = "image/hud/panel_surface.png",
    dark     = "image/hud/panel_dark.png",
    gold     = "image/hud/panel_gold.png",
    red      = "image/hud/panel_red.png",
    blue     = "image/hud/panel_blue.png",
    hp       = "image/hud/hp_cell.png",
    hpEmpty  = "image/hud/hp_cell_empty.png",
    heart      = "image/hud/heart_full.png",
    heartEmpty = "image/hud/heart_empty.png",
}

return HudSkin
