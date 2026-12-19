-- ============================================================================
-- UiSkin.lua — PixelForge 像素风皮肤（主界面 / 菜单专用）
--
-- 形状规则：直角（borderRadius = 0）、2px 深色内描边、零模糊硬投影、像素字体。
-- 语义配色沿用游戏现有 红 / 蓝 / 绿 / 金 / 紫，不切到 PixelForge 默认青绿主色。
-- 本模块只提供主题表、配色与样式辅助函数；回调 / 显隐 / 状态字段一律在 Menu.lua。
-- ============================================================================

local UI = require("urhox-libs/UI")
local Theme = require("urhox-libs/UI/Core/Theme")

-- 按钮三层硬边（零模糊纯黑/纯白，不做柔光）：
--   1) 左上 1px 白色高光（凸起斜面）
--   2) 右下 1px 暗部（凸起斜面的暗边）
--   3) 3px 右下硬投影（悬浮厚度）
-- 顺序：最上层在前；与 HUD 贴图的「外描边 / 左上高光 / 右下暗部 / 平涂中心」同一套语言。
local PIXEL_SHADOW_BUTTON = {
    { x = -1, y = -1, blur = 0, spread = 0, color = { 255, 255, 255, 48 } },
    { x = 1, y = 1, blur = 0, spread = 0, color = { 10, 10, 26, 90 } },
    { x = 3, y = 3, blur = 0, spread = 0, color = { 10, 10, 26, 204 } },
}

-- 卡片 / 面板硬投影：4px 右下硬边
local PIXEL_SHADOW_CARD = {
    { x = 4, y = 4, blur = 0, spread = 0, color = { 10, 10, 26, 204 } },
}

-- ----------------------------------------------------------------------------
-- 按钮语义配色（flat 填色；hover 提亮、pressed 压暗；rim 比 fill 深约 20%）
-- 兼容字段：grad / hoverGrad / pressedGrad（扁平单色渐变）、shadow、rim、text。
-- ----------------------------------------------------------------------------
local function buildTone(fill, hover, pressed, text, rim)
    return {
        fill = fill,
        hover = hover,
        pressed = pressed,
        text = text,
        rim = rim,
        shadow = PIXEL_SHADOW_BUTTON,
        grad = { direction = "to-bottom", from = fill, to = fill },
        hoverGrad = { direction = "to-bottom", from = hover, to = hover },
        pressedGrad = { direction = "to-bottom", from = pressed, to = pressed },
    }
end

local TONES = {
    red    = buildTone({ 255, 58, 104, 255 }, { 255, 92, 128, 255 }, { 224, 44, 90, 255 },
        { 255, 252, 252, 255 }, { 176, 20, 62, 255 }),
    blue   = buildTone({ 40, 140, 255, 255 }, { 72, 164, 255, 255 }, { 30, 116, 220, 255 },
        { 255, 255, 255, 255 }, { 12, 76, 190, 255 }),
    green  = buildTone({ 52, 204, 86, 255 }, { 84, 222, 116, 255 }, { 40, 176, 70, 255 },
        { 255, 255, 255, 255 }, { 12, 118, 46, 255 }),
    gold   = buildTone({ 255, 166, 22, 255 }, { 255, 188, 56, 255 }, { 226, 140, 16, 255 },
        { 104, 44, 0, 255 }, { 186, 90, 0, 255 }),
    purple = buildTone({ 124, 84, 250, 255 }, { 150, 112, 252, 255 }, { 104, 66, 220, 255 },
        { 255, 252, 255, 255 }, { 64, 30, 160, 255 }),
}

-- 组件别名词 → 按钮配色（与历史 SmoothButton 入参一致）
local TONE_ALIAS = {
    primary = "red", secondary = "blue", lime = "green",
    purple = "purple", pink = "red",
}

-- ----------------------------------------------------------------------------
-- BP 选角配色：同一角色被多人重复选中时按「第几次出现」顺延颜色。
-- cardFill = 席位卡底色，avatarFill = 头像底座填色，rim = 描边，text = 文字色。
-- 兼容字段：grad（头像底座）、cardGrad（席位卡）、shadow、rim、text。
-- ----------------------------------------------------------------------------
local function buildPickTone(key, cardFill, avatarFill, rim, text)
    return {
        key = key,
        cardFill = cardFill,
        avatarFill = avatarFill,
        rim = rim,
        text = text,
        shadow = PIXEL_SHADOW_CARD,
        grad = { direction = "to-bottom", from = avatarFill, to = avatarFill },
        cardGrad = { direction = "to-bottom", from = cardFill, to = cardFill },
    }
end

local PICK_TONES = {
    buildPickTone("gold",   { 255, 244, 214, 255 }, { 255, 166, 22, 255 }, { 178, 92, 0, 255 },  { 96, 44, 0, 255 }),
    buildPickTone("blue",   { 224, 242, 255, 255 }, { 40, 140, 255, 255 }, { 12, 76, 190, 255 },  { 10, 52, 140, 255 }),
    buildPickTone("green",  { 228, 248, 228, 255 }, { 52, 204, 86, 255 }, { 12, 118, 46, 255 },  { 10, 84, 34, 255 }),
    buildPickTone("purple", { 236, 228, 255, 255 }, { 124, 84, 250, 255 }, { 64, 30, 160, 255 },  { 48, 20, 126, 255 }),
    buildPickTone("red",    { 255, 230, 236, 255 }, { 255, 58, 104, 255 }, { 176, 20, 62, 255 },  { 124, 12, 44, 255 }),
    buildPickTone("cyan",   { 224, 250, 248, 255 }, { 20, 190, 214, 255 }, { 6, 104, 130, 255 },  { 4, 72, 92, 255 }),
    buildPickTone("rose",   { 255, 232, 248, 255 }, { 226, 78, 200, 255 }, { 138, 28, 128, 255 }, { 84, 16, 80, 255 }),
    buildPickTone("orange", { 255, 238, 220, 255 }, { 246, 118, 36, 255 }, { 154, 62, 8, 255 },   { 96, 38, 4, 255 }),
}

-- 通用卡片面板：近白底 + 蓝色 2px 描边 + 4px 硬投影，直角
local CARD_STYLE = {
    fill = { 250, 252, 255, 255 },
    rim = { 42, 122, 244, 255 },
    borderWidth = 2,
    radius = 0,
    shadow = PIXEL_SHADOW_CARD,
}

-- ----------------------------------------------------------------------------
-- PixelForge 主题（在 UI.Init 处传入 options.theme）
-- 字体 family "sans" 指向像素字体；normal / bold 同文件（该字体无粗体切）。
-- ----------------------------------------------------------------------------
local function BuildTheme()
    return Theme.ExtendTheme(Theme.defaultTheme, {
        fonts = {
            {
                family = "sans",
                weights = {
                    normal = "Fonts/NanoPyongHanHei-Regular.ttf",
                    bold = "Fonts/NanoPyongHanHei-Regular.ttf",
                },
            },
        },
        colors = {
            -- 主操作沿用游戏金色；次操作蓝色；不使用 PixelForge 青绿主色
            primary = TONES.gold.fill,
            primaryHover = TONES.gold.hover,
            primaryPressed = TONES.gold.pressed,
            secondary = TONES.blue.fill,
            secondaryHover = TONES.blue.hover,
            secondaryPressed = TONES.blue.pressed,
            background = { 15, 15, 35, 255 },
            surface = { 27, 27, 58, 255 },
            surfaceHover = { 37, 37, 80, 255 },
            text = { 240, 240, 240, 255 },
            textSecondary = { 160, 160, 192, 255 },
            textDisabled = { 80, 80, 112, 255 },
            border = { 58, 58, 106, 255 },
            borderFocus = TONES.gold.fill,
            disabled = { 42, 42, 74, 255 },
            disabledText = { 80, 80, 112, 255 },
            success = TONES.green.fill,
            successHover = TONES.green.hover,
            warning = { 255, 217, 61, 255 },
            warningHover = { 255, 224, 102, 255 },
            error = TONES.red.fill,
            errorHover = TONES.red.hover,
            info = TONES.blue.fill,
            overlay = { 0, 0, 0, 180 },
        },
        radius = { sm = 0, md = 0, lg = 0, xl = 0, full = 0 },
        componentDefaults = { borderRadius = 0 },
        components = {
            Button = { borderWidth = 2, boxShadow = PIXEL_SHADOW_BUTTON },
            Card = { borderWidth = 2, boxShadow = PIXEL_SHADOW_CARD },
            Badge = { borderWidth = 1 },
            Alert = { borderWidth = 2 },
            Chip = { borderWidth = 2 },
            Avatar = { showBorder = true, shape = "square" },
            ProgressBar = { borderWidth = 2 },
            Tabs = { borderWidth = 2, tabGap = 8 },
            Menu = { borderWidth = 2 },
            Stepper = { borderWidth = 2 },
            Pagination = { buttonBorderWidth = 2 },
            Modal = {
                borderWidth = 2,
                boxShadow = { { x = 4, y = 4, blur = 0, color = { 0, 0, 0, 204 } } },
            },
            Drawer = { borderWidth = 2 },
            Toast = { borderWidth = 2 },
            Tooltip = { borderWidth = 2 },
            Popover = { borderWidth = 2 },
            Dropdown = { borderWidth = 2 },
            Checkbox = { borderWidth = 2 },
            Toggle = { borderWidth = 2 },
            Slider = { borderWidth = 1 },
            Accordion = { borderWidth = 2 },
            List = { borderWidth = 2 },
            Table = { borderWidth = 2 },
        },
    })
end

-- ----------------------------------------------------------------------------
-- 样式辅助（供 Menu.lua 本地函数委托调用）
-- ----------------------------------------------------------------------------

--- 像素风按钮 props：直角 + 2px 深色描边 + 硬投影，flat 填色三态
---@param tone string
---@param props table?
---@return table
local function SmoothButton(tone, props)
    props = props or {}
    local key = TONE_ALIAS[tone] or tone
    local t = TONES[key] or TONES.red
    props.backgroundColor = t.fill
    props.hoverBackgroundColor = t.hover
    props.pressedBackgroundColor = t.pressed
    props.borderRadius = 0
    props.borderWidth = 2
    props.borderColor = t.rim
    props.boxShadow = t.shadow
    props.textColor = props.textColor or t.text
    props.fontWeight = props.fontWeight or "bold"
    -- 清掉历史渐变键，避免旧果冻渐变残留
    props.backgroundGradient = nil
    props.hoverBackgroundGradient = nil
    props.pressedBackgroundGradient = nil
    if props.height == nil then props.height = 48 end
    if props.width == nil and props.minWidth == nil then props.minWidth = 120 end
    if props.paddingHorizontal == nil then props.paddingHorizontal = 12 end
    return props
end

--- 像素风卡片面板 props
---@param props table?
---@return table
local function CardPanel(props)
    props = props or {}
    props.backgroundColor = CARD_STYLE.fill
    props.borderRadius = CARD_STYLE.radius
    props.borderWidth = CARD_STYLE.borderWidth
    props.borderColor = CARD_STYLE.rim
    props.boxShadow = CARD_STYLE.shadow
    props.backgroundGradient = nil
    return props
end

--- 像素风头像底座 props：直角方块 + 2px 白描边 + 硬投影
---@param props table
---@param boxSize number
---@return table
local function ApplyAvatarBox(props, boxSize)
    props = props or {}
    props.backgroundColor = { 40, 140, 255, 255 }
    props.borderRadius = 0
    props.borderWidth = 2
    props.borderColor = { 255, 255, 255, 255 }
    props.boxShadow = {
        { x = 3, y = 3, blur = 0, spread = 0, color = { 18, 74, 182, 170 } },
    }
    props.backgroundGradient = nil
    return props
end

--- 货币徽章 props（金币暖黄 / 钻石冰蓝，flat 填色 + 直角 + 硬投影）
---@param kind string "coin"|"diamond"
---@param props table?
---@return table
local function BadgeProps(kind, props)
    props = props or {}
    local fill, rim
    if kind == "diamond" then
        fill, rim = { 72, 170, 255, 255 }, { 18, 86, 190, 255 }
    else
        fill, rim = { 255, 184, 38, 255 }, { 186, 96, 0, 255 }
    end
    props.backgroundColor = fill
    props.borderRadius = 0
    props.borderWidth = 2
    props.borderColor = rim
    props.boxShadow = {
        { x = 3, y = 3, blur = 0, spread = 0, color = { 12, 40, 96, 140 } },
    }
    props.backgroundGradient = nil
    return props
end

return {
    TONES = TONES,
    TONE_ALIAS = TONE_ALIAS,
    PICK_TONES = PICK_TONES,
    CARD_STYLE = CARD_STYLE,
    PIXEL_SHADOW_BUTTON = PIXEL_SHADOW_BUTTON,
    PIXEL_SHADOW_CARD = PIXEL_SHADOW_CARD,
    BuildTheme = BuildTheme,
    SmoothButton = SmoothButton,
    CardPanel = CardPanel,
    ApplyAvatarBox = ApplyAvatarBox,
    BadgeProps = BadgeProps,
}
