-- ============================================================================
-- UiSkin.lua — Frosty Pixel 像素 UI 皮肤（主界面 / 菜单专用）
--
-- 贴图由 assets/generators/gen_pixel_ui.py 生成（assets/image/ui/px/）：
--   按钮   btn_<tone>_<normal|hover|pressed|disabled>.png  48x48，九宫格边距 16
--   卡片   card_light.png                                  64x64，九宫格边距 24
--   徽章   badge_gold.png / badge_blue.png                 32x32，九宫格边距 12
--   头像框 avatar_box.png                                  48x48，九宫格边距 16
--   标签   tag_gold.png / tag_blue.png                     28x28，九宫格边距 10
--
-- 像素 UI 规则：外 2px 深墨描边 → 1px 色相描边 → 1px 顶部内高光 → 平涂主体
-- → 底部 2px 阴影带 + 1px 深阴影线；切角用 2~4px 阶梯，无抗锯齿 / 无渐变。
-- 按钮三态同尺寸硬切：hover 提亮并点亮最外圈描边，pressed 面向下沉 2px 并去掉投影。
-- 本模块只提供主题表、配色与样式辅助函数；回调 / 显隐 / 状态字段一律在 Menu.lua。
-- ============================================================================

local UI = require("urhox-libs/UI")
local Theme = require("urhox-libs/UI/Core/Theme")

-- 九宫格拼缝修复：线上 urhox-libs 的 9-slice 把切片画成 9 个独立矩形，相邻边各有 50% 抗锯齿覆盖，
-- 拼缝处会透出父容器底色形成 1~2px 亮线（蓝卡上尤其明显）。这里覆盖 Widget.RenderSlicedImage，
-- 让非最右/最下侧的切片向右下多铺 1 个基准像素（图案映射不变，不拉伸内容），由后画的相邻切片覆盖接缝。
do
    local ok, Widget = pcall(require, "urhox-libs/UI/Core/Widget")
    if ok and Widget and Widget.RenderSlicedImage and not Widget.RenderSlicedImageSeamPatch then
        Widget.RenderSlicedImageSeamPatch = true
        function Widget:RenderSlicedImage(nvg, imgHandle, imgW, imgH, l, slice, radius, tint, opacity)
            local top, right, bottom, left = slice[1] or 0, slice[2] or 0, slice[3] or 0, slice[4] or 0
            local srcTop, srcRight, srcBottom, srcLeft = top, right, bottom, left
            local x, y, w, h = l.x, l.y, l.w, l.h
            local centerW = w - left - right
            local centerH = h - top - bottom
            local srcCenterW = imgW - srcLeft - srcRight
            local srcCenterH = imgH - srcTop - srcBottom
            opacity = opacity ~= nil and opacity or 1
            local tintColor = tint and nvgRGBA(tint[1], tint[2], tint[3],
                math.floor((tint[4] or 255) * opacity)) or nil

            local function drawSlice(dx, dy, dw, dh, sx, sy, sw, sh)
                if dw <= 0 or dh <= 0 or sw <= 0 or sh <= 0 then return end
                local scaleX = dw / sw
                local scaleY = dh / sh
                local ox = dx - sx * scaleX
                local oy = dy - sy * scaleY
                local imgPaint
                if tintColor then
                    imgPaint = nvgImagePatternTinted(nvg, ox, oy, imgW * scaleX, imgH * scaleY, 0, imgHandle, tintColor)
                else
                    imgPaint = nvgImagePattern(nvg, ox, oy, imgW * scaleX, imgH * scaleY, 0, imgHandle, opacity)
                end
                local extW = (dx + dw < x + w - 0.01) and math.min(1, x + w - dx - dw) or 0
                local extH = (dy + dh < y + h - 0.01) and math.min(1, y + h - dy - dh) or 0
                nvgBeginPath(nvg)
                nvgRect(nvg, dx, dy, dw + extW, dh + extH)
                nvgFillPaint(nvg, imgPaint)
                nvgFill(nvg)
            end

            drawSlice(x, y, left, top, 0, 0, srcLeft, srcTop)
            drawSlice(x + left, y, centerW, top, srcLeft, 0, srcCenterW, srcTop)
            drawSlice(x + left + centerW, y, right, top, imgW - srcRight, 0, srcRight, srcTop)
            drawSlice(x, y + top, left, centerH, 0, srcTop, srcLeft, srcCenterH)
            drawSlice(x + left, y + top, centerW, centerH, srcLeft, srcTop, srcCenterW, srcCenterH)
            drawSlice(x + left + centerW, y + top, right, centerH, imgW - srcRight, srcTop, srcRight, srcCenterH)
            drawSlice(x, y + top + centerH, left, bottom, 0, imgH - srcBottom, srcLeft, srcBottom)
            drawSlice(x + left, y + top + centerH, centerW, bottom, srcLeft, imgH - srcBottom, srcCenterW, srcBottom)
            drawSlice(x + left + centerW, y + top + centerH, right, bottom,
                imgW - srcRight, imgH - srcBottom, srcRight, srcBottom)
        end
    end
end

local PX = "image/ui/px/"

-- 硬投影（无模糊）：按钮 3px，卡片 4px，徽章 3px
local PIXEL_SHADOW_BUTTON = {
    { x = 3, y = 3, blur = 0, spread = 0, color = { 8, 12, 34, 190 } },
}
local PIXEL_SHADOW_CARD = {
    { x = 4, y = 4, blur = 0, spread = 0, color = { 8, 14, 40, 190 } },
}
local PIXEL_SHADOW_BADGE = {
    { x = 3, y = 3, blur = 0, spread = 0, color = { 8, 14, 40, 165 } },
}

-- 九宫格边距 {上, 右, 下, 左}（源像素 = 目标基准像素）
local BUTTON_SLICE = { 16, 16, 16, 16 }
local CARD_SLICE = { 36, 36, 36, 36 }
local BADGE_SLICE = { 12, 12, 12, 12 }
local AVATAR_SLICE = { 16, 16, 16, 16 }
local TAG_SLICE = { 10, 10, 10, 10 }

-- 按下态：面下沉 2px（贴图内已下移），文本同步下沉 2px
local PRESSED_PADDING = { 2, 0, -2 }

-- ----------------------------------------------------------------------------
-- 按钮语义配色（与 gen_pixel_ui.py 的 TONES 表一致）
-- fill/hover/pressed/text/rim 兼容旧字段；img* 为三态 + 禁用贴图。
-- ----------------------------------------------------------------------------
local function buildTone(key, fill, hover, pressed, text, rim, hi)
    return {
        key = key,
        fill = fill,
        hover = hover,
        pressed = pressed,
        text = text,
        rim = rim,
        hi = hi or hover,
        shadow = PIXEL_SHADOW_BUTTON,
        slice = BUTTON_SLICE,
        imgNormal = PX .. "btn_" .. key .. "_normal.png",
        imgHover = PX .. "btn_" .. key .. "_hover.png",
        imgPressed = PX .. "btn_" .. key .. "_pressed.png",
        imgDisabled = PX .. "btn_" .. key .. "_disabled.png",
    }
end

local TONES = {
    red    = buildTone("red",    { 244, 68, 104, 255 },  { 255, 96, 128, 255 },  { 200, 40, 78, 255 },   { 255, 250, 250, 255 }, { 108, 14, 44, 255 },  { 255, 174, 188, 255 }),
    blue   = buildTone("blue",   { 52, 138, 248, 255 },  { 84, 166, 255, 255 },  { 32, 102, 214, 255 },  { 255, 255, 255, 255 }, { 12, 44, 118, 255 },  { 162, 216, 255, 255 }),
    green  = buildTone("green",  { 62, 200, 106, 255 },  { 92, 222, 132, 255 },  { 34, 148, 78, 255 },   { 255, 255, 255, 255 }, { 10, 74, 38, 255 },   { 178, 250, 198, 255 }),
    gold   = buildTone("gold",   { 255, 188, 50, 255 },  { 255, 208, 88, 255 },  { 228, 140, 26, 255 },  { 86, 38, 0, 255 },     { 132, 62, 8, 255 },   { 255, 236, 156, 255 }),
    purple = buildTone("purple", { 134, 102, 248, 255 }, { 162, 136, 255, 255 }, { 96, 62, 208, 255 },   { 255, 252, 255, 255 }, { 46, 24, 112, 255 },  { 214, 200, 255, 255 }),
    teal   = buildTone("teal",   { 38, 186, 190, 255 },  { 64, 212, 214, 255 },  { 20, 138, 146, 255 },  { 6, 46, 52, 255 },     { 8, 70, 82, 255 },    { 166, 246, 242, 255 }),
}

-- 组件别名词 → 按钮配色（与历史 SmoothButton 入参一致）
local TONE_ALIAS = {
    primary = "red", secondary = "blue", lime = "green",
    purple = "purple", pink = "red",
}

-- ----------------------------------------------------------------------------
-- BP 选角配色：同一角色被多人重复选中时按「第几次出现」顺延颜色。
-- cardFill = 席位卡底色，avatarFill = 头像底座填色，rim = 描边，text = 文字色。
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
    buildPickTone("gold",   { 255, 244, 212, 255 }, { 255, 188, 50, 255 },  { 150, 74, 10, 255 },  { 86, 38, 0, 255 }),
    buildPickTone("blue",   { 226, 240, 255, 255 }, { 52, 138, 248, 255 },  { 14, 52, 132, 255 },  { 10, 44, 116, 255 }),
    buildPickTone("green",  { 228, 250, 234, 255 }, { 62, 200, 106, 255 },  { 10, 80, 40, 255 },   { 8, 66, 34, 255 }),
    buildPickTone("purple", { 238, 232, 255, 255 }, { 134, 102, 248, 255 }, { 46, 24, 112, 255 },  { 40, 18, 100, 255 }),
    buildPickTone("red",    { 255, 232, 238, 255 }, { 244, 68, 104, 255 },  { 112, 14, 44, 255 },  { 96, 10, 34, 255 }),
    buildPickTone("cyan",   { 224, 250, 248, 255 }, { 38, 186, 190, 255 },  { 8, 72, 82, 255 },    { 6, 56, 64, 255 }),
    buildPickTone("rose",   { 255, 234, 248, 255 }, { 232, 96, 204, 255 },  { 122, 24, 112, 255 }, { 72, 12, 68, 255 }),
    buildPickTone("orange", { 255, 240, 224, 255 }, { 246, 124, 44, 255 },  { 140, 56, 8, 255 },   { 84, 32, 4, 255 }),
}

-- 通用卡片面板：冰白像素卡（9-slice 贴图）+ 4px 硬投影
local CARD_STYLE = {
    image = PX .. "card_light.png",
    slice = CARD_SLICE,
    fill = { 248, 251, 255, 255 },
    rim = { 58, 118, 232, 255 },
    borderWidth = 0,
    radius = 0,
    shadow = PIXEL_SHADOW_CARD,
}

-- 雪夜主题卡片（主界面 / 选角页 / 商店）：96x96 深蓝 / 深红 / 暖金 9-slice 圣诞装饰卡 + 4px 硬投影
local NIGHT_CARD_STYLES = {
    night = PX .. "card_night.png",
    blue  = PX .. "card_blue.png",
    red   = PX .. "card_red.png",
    gold  = PX .. "card_gold.png",
}

-- 小号雪夜瓦片（48x48，九宫格边距 14）：BP 席位卡 / 底部工具条按钮
local TILE_STYLES = {
    blue   = PX .. "tile_blue.png",
    red    = PX .. "tile_red.png",
    night  = PX .. "tile_night.png",
    gold   = PX .. "tile_gold.png",
    green  = PX .. "tile_green.png",
    purple = PX .. "tile_purple.png",
}
local TILE_SLICE = { 14, 14, 14, 14 }

-- ----------------------------------------------------------------------------
-- 主题（在 UI.Init 处传入 options.theme）
-- 字体 family "sans" 指向像素字体（Fusion Pixel 12px，OFL 协议）；normal / bold 同文件（该字体无粗体切）。
-- ----------------------------------------------------------------------------
local function BuildTheme()
    return Theme.ExtendTheme(Theme.defaultTheme, {
        fonts = {
            {
                family = "sans",
                weights = {
                    normal = "Fonts/FusionPixel12.ttf",
                    bold = "Fonts/FusionPixel12.ttf",
                },
            },
        },
        colors = {
            primary = TONES.gold.fill,
            primaryHover = TONES.gold.hover,
            primaryPressed = TONES.gold.pressed,
            secondary = TONES.blue.fill,
            secondaryHover = TONES.blue.hover,
            secondaryPressed = TONES.blue.pressed,
            background = { 14, 20, 44, 255 },
            surface = { 26, 38, 76, 255 },
            surfaceHover = { 36, 52, 96, 255 },
            text = { 244, 248, 255, 255 },
            textSecondary = { 170, 188, 222, 255 },
            textDisabled = { 110, 124, 160, 255 },
            border = { 58, 84, 140, 255 },
            borderFocus = TONES.gold.fill,
            disabled = { 72, 82, 116, 255 },
            disabledText = { 170, 182, 214, 255 },
            success = TONES.green.fill,
            successHover = TONES.green.hover,
            warning = { 255, 196, 64, 255 },
            warningHover = { 255, 214, 104, 255 },
            error = TONES.red.fill,
            errorHover = TONES.red.hover,
            info = TONES.blue.fill,
            overlay = { 8, 14, 34, 190 },
        },
        radius = { sm = 0, md = 0, lg = 0, xl = 0, full = 0 },
        componentDefaults = { borderRadius = 0 },
        components = {
            Button = { borderWidth = 0, boxShadow = PIXEL_SHADOW_BUTTON },
            Card = { borderWidth = 0, boxShadow = PIXEL_SHADOW_CARD },
            Badge = { borderWidth = 0 },
            Alert = { borderWidth = 2 },
            Chip = { borderWidth = 0 },
            Avatar = { showBorder = false, shape = "square" },
            ProgressBar = { borderWidth = 2 },
            Tabs = { borderWidth = 0, tabGap = 8 },
            Menu = { borderWidth = 2 },
            Stepper = { borderWidth = 2 },
            Pagination = { buttonBorderWidth = 0 },
            Modal = {
                borderWidth = 0,
                boxShadow = { { x = 4, y = 4, blur = 0, color = { 8, 14, 40, 200 } } },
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

local function ResolveTone(tone)
    if type(tone) == "table" then return tone end
    local key = TONE_ALIAS[tone] or tone
    return TONES[key] or TONES.red
end

--- 把按钮色调写入 props（9-slice 贴图 + 透明底色 + 状态硬切）
local function ApplyToneProps(props, t)
    props.backgroundColor = nil
    props.hoverBackgroundColor = nil
    props.pressedBackgroundColor = nil
    props.backgroundGradient = nil
    props.hoverBackgroundGradient = nil
    props.pressedBackgroundGradient = nil
    props.backgroundImage = t.imgNormal
    props.hoverBackgroundImage = t.imgHover
    props.pressedBackgroundImage = t.imgPressed
    props.disabledBackgroundImage = t.imgDisabled
    props.backgroundFit = "sliced"
    props.backgroundSlice = t.slice or BUTTON_SLICE
    props.borderWidth = 0
    props.borderColor = nil
    props.borderRadius = 0
    props.boxShadow = t.shadow or PIXEL_SHADOW_BUTTON
    props.pressedBoxShadow = false
    props.pressedPadding = PRESSED_PADDING
    props.textColor = props.textColor or t.text
    props.fontWeight = props.fontWeight or "bold"
    return props
end

--- 像素风按钮 props：9-slice 贴图（normal / hover / pressed / disabled 四态）
---@param tone string|table "red"|"blue"|"green"|"gold"|"purple"|"teal"|"primary"|...
---@param props table?
---@return table
local function SmoothButton(tone, props)
    props = props or {}
    local t = ResolveTone(tone)
    ApplyToneProps(props, t)
    if props.height == nil then props.height = 48 end
    if props.width == nil and props.minWidth == nil then props.minWidth = 120 end
    if props.paddingHorizontal == nil then props.paddingHorizontal = 12 end
    return props
end

--- 对已创建按钮动态切换色调（商店皮肤按钮 / 页签 / 选角卡）
---@param btn table
---@param tone string|table
local function ApplyToneToButton(btn, tone)
    if btn == nil or btn.SetProp == nil or tone == nil then return end
    local t = ResolveTone(tone)
    btn:SetProp("backgroundColor", nil)
    btn:SetProp("hoverBackgroundColor", nil)
    btn:SetProp("pressedBackgroundColor", nil)
    btn:SetProp("backgroundGradient", nil)
    btn:SetProp("hoverBackgroundGradient", nil)
    btn:SetProp("pressedBackgroundGradient", nil)
    btn:SetProp("backgroundImage", t.imgNormal)
    btn:SetProp("hoverBackgroundImage", t.imgHover)
    btn:SetProp("pressedBackgroundImage", t.imgPressed)
    btn:SetProp("disabledBackgroundImage", t.imgDisabled)
    btn:SetProp("backgroundFit", "sliced")
    btn:SetProp("backgroundSlice", t.slice or BUTTON_SLICE)
    btn:SetProp("borderWidth", 0)
    btn:SetProp("borderColor", nil)
    btn:SetProp("borderRadius", 0)
    btn:SetProp("boxShadow", t.shadow or PIXEL_SHADOW_BUTTON)
    btn:SetProp("pressedBoxShadow", false)
    btn:SetProp("pressedPadding", PRESSED_PADDING)
    btn:SetProp("textColor", t.text)
end

--- 像素风卡片面板 props：冰白像素卡 9-slice 贴图 + 4px 硬投影
---@param props table?
---@return table
local function CardPanel(props)
    props = props or {}
    props.backgroundColor = nil
    props.backgroundGradient = nil
    props.backgroundImage = CARD_STYLE.image
    props.backgroundFit = "sliced"
    props.backgroundSlice = CARD_STYLE.slice
    props.borderRadius = CARD_STYLE.radius
    props.borderWidth = CARD_STYLE.borderWidth
    props.borderColor = nil
    props.boxShadow = CARD_STYLE.shadow
    return props
end

--- 雪夜主题卡片 props：深色像素卡 9-slice（主界面主卡 / 选角页整页 / 蓝红队伍面板）
---@param kind string "night"|"blue"|"red"
---@param props table?
---@return table
local function NightCardPanel(kind, props)
    props = props or {}
    props.backgroundColor = nil
    props.backgroundGradient = nil
    props.backgroundImage = NIGHT_CARD_STYLES[kind] or NIGHT_CARD_STYLES.night
    props.backgroundFit = "sliced"
    props.backgroundSlice = CARD_SLICE
    props.borderRadius = 0
    props.borderWidth = 0
    props.borderColor = nil
    props.boxShadow = {
        { x = 4, y = 4, blur = 0, spread = 0, color = { 4, 8, 24, 200 } },
    }
    return props
end

--- 像素风头像底座 props：冰蓝 9-slice 头像框（外墨线 + 高光 + 角部雪点）
---@param props table
---@param boxSize number
---@return table
local function ApplyAvatarBox(props, boxSize)
    props = props or {}
    props.backgroundColor = nil
    props.backgroundGradient = nil
    props.backgroundImage = PX .. "avatar_box.png"
    props.backgroundFit = "sliced"
    props.backgroundSlice = AVATAR_SLICE
    props.borderRadius = 0
    props.borderWidth = 0
    props.borderColor = nil
    props.boxShadow = {
        { x = 3, y = 3, blur = 0, spread = 0, color = { 8, 14, 40, 150 } },
    }
    return props
end

--- 货币徽章 props（金币暖金 / 钻石冰蓝 9-slice 徽章贴图）
---@param kind string "coin"|"diamond"
---@param props table?
---@return table
local function BadgeProps(kind, props)
    props = props or {}
    props.backgroundColor = nil
    props.backgroundGradient = nil
    props.backgroundImage = PX .. "badge_" .. (kind == "diamond" and "blue" or "gold") .. ".png"
    props.backgroundFit = "sliced"
    props.backgroundSlice = BADGE_SLICE
    props.borderRadius = 0
    props.borderWidth = 0
    props.borderColor = nil
    props.boxShadow = PIXEL_SHADOW_BADGE
    return props
end

--- 模式标签胶囊 props（蓝 / 金 9-slice 像素标签，用于主界面模式标签）
---@param kind string "blue"|"gold"
---@param props table?
---@return table
local function TagProps(kind, props)
    props = props or {}
    props.backgroundColor = nil
    props.backgroundGradient = nil
    props.backgroundImage = PX .. "tag_" .. ((kind == "gold") and "gold" or "blue") .. ".png"
    props.backgroundFit = "sliced"
    props.backgroundSlice = TAG_SLICE
    props.borderRadius = 0
    props.borderWidth = 0
    props.borderColor = nil
    props.boxShadow = {
        { x = 2, y = 2, blur = 0, spread = 0, color = { 6, 10, 30, 160 } },
    }
    return props
end

--- 选角卡等卡片式按钮：把按钮背景切到雪夜装饰卡（gold=当前选中 / blue=未选），保留点击与三态逻辑
---@param btn table
---@param kind string "gold"|"blue"
local function ApplyCardButton(btn, kind)
    if btn == nil or btn.SetProp == nil then return end
    local img = NIGHT_CARD_STYLES[kind] or NIGHT_CARD_STYLES.blue
    btn:SetProp("backgroundColor", nil)
    btn:SetProp("hoverBackgroundColor", nil)
    btn:SetProp("pressedBackgroundColor", nil)
    btn:SetProp("backgroundGradient", nil)
    btn:SetProp("hoverBackgroundGradient", nil)
    btn:SetProp("pressedBackgroundGradient", nil)
    btn:SetProp("backgroundImage", img)
    btn:SetProp("hoverBackgroundImage", img)
    btn:SetProp("pressedBackgroundImage", img)
    btn:SetProp("disabledBackgroundImage", img)
    btn:SetProp("backgroundFit", "sliced")
    btn:SetProp("backgroundSlice", CARD_SLICE)
    btn:SetProp("borderWidth", 0)
    btn:SetProp("borderColor", nil)
    btn:SetProp("borderRadius", 0)
    btn:SetProp("boxShadow", PIXEL_SHADOW_CARD)
    btn:SetProp("pressedBoxShadow", false)
    btn:SetProp("pressedPadding", nil)
end

--- 瓦片按钮：底部工具条等小按钮切到雪夜瓦片（48x48 九宫格），保留文字与点击三态
---@param btn table
---@param kind string "blue"|"red"|"night"|"gold"|"green"|"purple"
local function ApplyTileButton(btn, kind)
    if btn == nil or btn.SetProp == nil then return end
    local img = TILE_STYLES[kind] or TILE_STYLES.night
    btn:SetProp("backgroundColor", nil)
    btn:SetProp("hoverBackgroundColor", nil)
    btn:SetProp("pressedBackgroundColor", nil)
    btn:SetProp("backgroundGradient", nil)
    btn:SetProp("hoverBackgroundGradient", nil)
    btn:SetProp("pressedBackgroundGradient", nil)
    btn:SetProp("backgroundImage", img)
    btn:SetProp("hoverBackgroundImage", img)
    btn:SetProp("pressedBackgroundImage", img)
    btn:SetProp("disabledBackgroundImage", img)
    btn:SetProp("backgroundFit", "sliced")
    btn:SetProp("backgroundSlice", TILE_SLICE)
    btn:SetProp("borderWidth", 0)
    btn:SetProp("borderColor", nil)
    btn:SetProp("borderRadius", 0)
    btn:SetProp("boxShadow", PIXEL_SHADOW_BUTTON)
    btn:SetProp("pressedBoxShadow", false)
    btn:SetProp("pressedPadding", PRESSED_PADDING)
end

return {
    TONES = TONES,
    TONE_ALIAS = TONE_ALIAS,
    PICK_TONES = PICK_TONES,
    CARD_STYLE = CARD_STYLE,
    TILE_STYLES = TILE_STYLES,
    TILE_SLICE = TILE_SLICE,
    PIXEL_SHADOW_BUTTON = PIXEL_SHADOW_BUTTON,
    PIXEL_SHADOW_CARD = PIXEL_SHADOW_CARD,
    BuildTheme = BuildTheme,
    SmoothButton = SmoothButton,
    ApplyToneToButton = ApplyToneToButton,
    ApplyCardButton = ApplyCardButton,
    ApplyTileButton = ApplyTileButton,
    CardPanel = CardPanel,
    NightCardPanel = NightCardPanel,
    ApplyAvatarBox = ApplyAvatarBox,
    BadgeProps = BadgeProps,
    TagProps = TagProps,
}
