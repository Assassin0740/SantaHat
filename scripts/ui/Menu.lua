-- ============================================================================
-- Menu.lua — 选角 / 暂停设置 / 玩法说明 / 模式说明 / 匹配中 / 皮肤商店 / 结算按钮
-- HUD 的 NanoVG 只画分数/计时/倒计时/结算榜单，点击类交互都放这里。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Profile = require("core.Profile")
local Sfx = require("core.Sfx")
local SafeArea = require("core.SafeArea")
local Viewport = require("core.Viewport")

local UI = require("urhox-libs/UI")
local Style = require("urhox-libs/UI/Core/Style")

-- 球球大作战风糖果配色：深海军蓝文字（在亮白/亮蓝卡片上都清晰）
local BROWN_DARK = { 20, 42, 96, 255 }
local BROWN_TEXT = { 46, 76, 138, 255 }
local BROWN_SOFT = { 96, 124, 178, 235 }

-- 按钮配色（糖果高饱和渐变 + 深色粗描边 + 底部硬投影 3D 气泡 + 顶部内高光）：
-- from=顶部亮色，to=底部主色，text=文字色，rim=描边色。
local BTN_TONES = {
    red    = { from = { 255, 132, 150, 255 }, to = { 255, 58, 104, 255 },  text = { 255, 252, 252, 255 }, rim = { 176, 20, 62, 255 } },
    blue   = { from = { 104, 224, 255, 255 }, to = { 40, 140, 255, 255 },  text = { 255, 255, 255, 255 }, rim = { 12, 76, 190, 255 } },
    green  = { from = { 164, 246, 108, 255 }, to = { 52, 204, 86, 255 },   text = { 255, 255, 255, 255 }, rim = { 12, 118, 46, 255 } },
    gold   = { from = { 255, 240, 112, 255 }, to = { 255, 166, 22, 255 },  text = { 104, 44, 0, 255 },    rim = { 186, 90, 0, 255 } },
    purple = { from = { 198, 152, 255, 255 }, to = { 124, 84, 250, 255 },  text = { 255, 252, 255, 255 }, rim = { 64, 30, 160, 255 } },
}
for _, tone in pairs(BTN_TONES) do
    tone.grad = { direction = "to-bottom", from = tone.from, to = tone.to }
    tone.hoverGrad = { direction = "to-bottom",
        from = Style.Lighten(tone.from, 0.16), to = Style.Lighten(tone.to, 0.10) }
    tone.pressedGrad = { direction = "to-bottom",
        from = Style.Darken(tone.from, 0.10), to = Style.Darken(tone.to, 0.08) }
    tone.shadow = {
        { x = 0, y = 4, blur = 0, spread = 0, color = { 8, 30, 86, 150 } },          -- 硬底边：气泡 3D 厚度
        { x = 0, y = 7, blur = 12, spread = 0, color = { 4, 18, 64, 80 } },          -- 外投影
        { x = 0, y = 3, blur = 6, spread = 0, color = { 255, 255, 255, 150 }, inset = true },   -- 顶部果冻高光
        { x = 0, y = -4, blur = 8, spread = 0, color = { 0, 18, 64, 52 }, inset = true },       -- 底部内暗边
    }
end

--- 把某个配色的渐变/描边/文字色套到按钮上（初始化与动态换色共用）
---@param btn table
---@param tone table BTN_TONES 条目
local function ApplyToneToButton(btn, tone)
    if btn == nil or btn.SetProp == nil or tone == nil then return end
    btn:SetProp("backgroundGradient", tone.grad)
    btn:SetProp("hoverBackgroundGradient", tone.hoverGrad)
    btn:SetProp("pressedBackgroundGradient", tone.pressedGrad)
    btn:SetProp("borderColor", tone.rim)
    btn:SetProp("textColor", tone.text)
    btn:SetProp("boxShadow", tone.shadow)
    btn:SetProp("borderWidth", 2.5)
end

-- 亮白蓝果冻气泡卡片：亮白→冰蓝纵向渐变 + 蓝色粗描边 + 底部厚边与外投影 + 顶部内高光
local CARD_STYLE = {
    gradient = { direction = "to-bottom",
        from = { 255, 255, 255, 255 }, to = { 222, 242, 255, 255 } },
    radius = 32,
    rim = { 42, 122, 244, 255 },
    borderWidth = 3,
    shadow = {
        { x = 0, y = 9, blur = 0, spread = 0, color = { 16, 62, 168, 190 } },
        { x = 0, y = 18, blur = 34, spread = 0, color = { 4, 16, 60, 140 } },
        { x = 0, y = 5, blur = 10, spread = 0, color = { 255, 255, 255, 220 }, inset = true },
        { x = 0, y = -8, blur = 14, spread = 0, color = { 118, 188, 255, 100 }, inset = true },
    },
}

local Menu = {}

local root_ = nil
local viewportGen_ = nil
local selectCard_ = nil
local cardsPanel_ = nil
local helpCard_ = nil
local startButton_ = nil
local compactApplied_ = nil
local ApplyDensity = nil
local safeAreaApplied_ = false
local selectPanel_ = nil
local overPanel_ = nil
local pausePanel_ = nil
local helpPanel_ = nil
local offlinePanel_ = nil
local offlineLabel_ = nil
local pauseButton_ = nil
local helpButton_ = nil
local difficultyButton_ = nil
local modeRow_ = nil
local modeButton_ = nil
local actionRow_ = nil
local shopButton_ = nil
local modeHintLabel_ = nil
local volumeSlider_ = nil
local volumeLabel_ = nil
local muteToggle_ = nil
local musicToggle_ = nil
local settingsButton_ = nil
local exitButton_ = nil
local settingsPanel_ = nil
local exitPanel_ = nil
local onToggleMusic_ = nil

-- 模式说明 / 匹配中 / 商店
local modeHelpPanel_ = nil
local modeHelpCard_ = nil
local modeHelpLabels_ = {}
local modeHelpVisible_ = false
local mmPanel_ = nil
local mmWaitLabel_ = nil
local mmHintLabel_ = nil
local mmVisible_ = false
local mmStatus_ = nil
local shopPanel_ = nil
local shopCard_ = nil
local shopColsRow_ = nil
local shopCoinsLabel_ = nil
local shopDescLabel_ = nil
local shopMsgLabel_ = nil
local shopMsg_ = ""
local shopLastResult_ = ""
local shopVisible_ = false
local skinButtons_ = {}

local onStart_ = nil
local onRestart_ = nil
local onDifficulty_ = nil
local onPause_ = nil
local onResume_ = nil
local onQuitToSelect_ = nil
local onVolume_ = nil
local onToggleMute_ = nil
local onHelpClosed_ = nil
local onModeChange_ = nil
local onMatchCancel_ = nil

local selected_ = "lazi"
local difficulty_ = nil
local charButtons_ = {}
local charPortraits_ = {}   -- charId -> 头像 Panel（按已装备皮肤刷新）
local skinPortraits_ = {}   -- skinId -> 商店皮肤缩略图外框 Panel
local coinsLabel_ = nil     -- 选角页标题栏金币徽章数字
local logoPanel_ = nil      -- 选角页左上角标题 Logo（矢量重绘图像）

local state_ = 0          -- 当前对局状态（0 选角 / 1 倒计时 / 2 对局 / 3 结算）
local paused_ = false
local helpVisible_ = false
local helpWasTutorial_ = false
local offlineText_ = ""
local volume_ = 70        -- 0..100
local muted_ = false
local musicOn_ = false
local settingsVisible_ = false
local exitVisible_ = false
local mode_ = "solo"      -- "solo" 人机对战 / "online" 联机匹配
local online_ = false     -- 联机客户端：隐藏本地暂停按钮/禁用暂停
local coins_ = 0

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

---@param onStart fun(charId: string, immediate?: boolean)
---@param onRestart fun()
---@param onDifficulty? fun(level: integer) 传入后显示单机 AI 难度切换按钮
---@param initialDifficulty? integer
---@param opts? table {
---   mode? "solo"|"online", onModeChange?, onMatchCancel?,
---   onPause?, onResume?, onQuitToSelect?, onVolume?, onToggleMute?,
---   onHelpClosed?, initialVolume?, initialMuted?, showHelp? }
function Menu.Init(onStart, onRestart, onDifficulty, initialDifficulty, opts)
    opts = opts or {}
    onStart_ = onStart
    onRestart_ = onRestart
    onDifficulty_ = onDifficulty or opts.onDifficulty
    onPause_ = opts.onPause
    onResume_ = opts.onResume
    onQuitToSelect_ = opts.onQuitToSelect
    onVolume_ = opts.onVolume
    onToggleMute_ = opts.onToggleMute
    onToggleMusic_ = opts.onToggleMusic
    onHelpClosed_ = opts.onHelpClosed
    onModeChange_ = opts.onModeChange
    onMatchCancel_ = opts.onMatchCancel

    local prof = Profile.Get()
    volume_ = opts.initialVolume or prof.volume or 70
    muted_ = opts.initialMuted
    if muted_ == nil then muted_ = prof.muted == true end
    musicOn_ = opts.initialMusicOn
    if musicOn_ == nil then musicOn_ = prof.musicOn == true end

    difficulty_ = initialDifficulty or Settings.Difficulty.Normal
    selected_ = Settings.CharacterOrder[1]
    paused_ = false
    helpVisible_ = false
    state_ = 0
    mode_ = (opts.mode == "online" or opts.online == true) and "online" or "solo"
    online_ = (mode_ == "online")
    modeHelpVisible_ = false
    mmVisible_ = false
    mmStatus_ = nil
    shopVisible_ = false
    shopMsg_ = ""
    shopLastResult_ = ""
    coins_ = Profile.GetCoins()

    UI.Init({
        fonts = {
            { family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf", bold = "Fonts/Bold.ttf" } },
        },
        scale = UI.Scale.DEFAULT,
    })

    Menu.Build()

    if opts.showHelp then
        helpWasTutorial_ = true
        Menu.ShowHelp()
    end
end

function Menu.Shutdown()
    UI.Shutdown()
    root_ = nil
    selectPanel_ = nil
    overPanel_ = nil
    pausePanel_ = nil
    helpPanel_ = nil
    offlinePanel_ = nil
    offlineLabel_ = nil
    pauseButton_ = nil
    helpButton_ = nil
    difficultyButton_ = nil
    modeRow_ = nil
    modeButton_ = nil
    actionRow_ = nil
    shopButton_ = nil
    modeHintLabel_ = nil
    volumeSlider_ = nil
    volumeLabel_ = nil
    muteToggle_ = nil
    musicToggle_ = nil
    modeHelpPanel_ = nil
    modeHelpCard_ = nil
    modeHelpLabels_ = {}
    mmPanel_ = nil
    mmWaitLabel_ = nil
    mmHintLabel_ = nil
    shopPanel_ = nil
    shopCard_ = nil
    shopColsRow_ = nil
    shopCoinsLabel_ = nil
    shopDescLabel_ = nil
    shopMsgLabel_ = nil
    skinButtons_ = {}
    charButtons_ = {}
    charPortraits_ = {}
    skinPortraits_ = {}
    coinsLabel_ = nil
    paused_ = false
    helpVisible_ = false
    modeHelpVisible_ = false
    mmVisible_ = false
    mmStatus_ = nil
    shopVisible_ = false
    settingsVisible_ = false
    exitVisible_ = false
    settingsPanel_ = nil
    exitPanel_ = nil
    settingsButton_ = nil
    exitButton_ = nil
    safeAreaApplied_ = false
    viewportGen_ = nil
    selectCard_ = nil
    cardsPanel_ = nil
    helpCard_ = nil
    startButton_ = nil
    compactApplied_ = nil
end

---@return string
function Menu.DifficultyText()
    local d = Settings.Difficulties[difficulty_] or Settings.Difficulties[Settings.Difficulty.Normal]
    return string.format(Text.difficultyMenuFormat, d.name)
end

---@return string
function Menu.ModeText()
    return mode_ == "online" and Text.modeButtonOnline or Text.modeButtonSolo
end

---@return string
function Menu.StartText()
    return mode_ == "online" and Text.startMatchButton or Text.startButton
end

local function VolumeText()
    if muted_ then
        return string.format(Text.volumeMutedFormat, volume_)
    end
    return string.format(Text.volumeFormat, volume_)
end

-- ----------------------------------------------------------------------------
-- 商店 / 模式 / 匹配 辅助
-- ----------------------------------------------------------------------------

---@param skin table
---@return string
local function SkinButtonText(skin)
    if Profile.GetEquippedSkinId(skin.charId) == skin.id then
        return Text.shopEquippedPrefix .. skin.name
    elseif Profile.IsSkinOwned(skin.id) then
        return skin.name .. " " .. Text.shopOwnedTag
    end
    return string.format(Text.shopPriceFormat, skin.name, skin.price)
end

function Menu.RefreshShopButtons()
    for skinId, btn in pairs(skinButtons_) do
        local skin = Settings.FindSkin(skinId)
        if skin ~= nil and btn ~= nil and btn.SetText ~= nil then
            btn:SetText(SkinButtonText(skin))
            local equipped = Profile.GetEquippedSkinId(skin.charId) == skinId
            local owned = Profile.IsSkinOwned(skinId)
            local tone = equipped and BTN_TONES.gold or (owned and BTN_TONES.green or BTN_TONES.blue)
            ApplyToneToButton(btn, tone)
        end
    end
end

--- 刷新金币显示（商店按钮 / 商店面板 / 皮肤按钮状态）
function Menu.RefreshCoins()
    coins_ = Profile.GetCoins()
    if coinsLabel_ then
        coinsLabel_:SetText(tostring(coins_))
    end
    if shopButton_ then
        shopButton_:SetText(string.format(Text.shopButtonFormat, coins_))
    end
    if shopCoinsLabel_ then
        shopCoinsLabel_:SetText(string.format(Text.shopCoinsFormat, coins_))
    end
    Menu.RefreshShopButtons()
    return coins_
end

--- 与点击皮肤按钮等价的入口（购买未拥有 / 装备已拥有）；返回 ok, result, message
---@param skinId string
---@return boolean ok
---@return string result "bought"|"equipped"|"insufficient"|"unknown"
---@return string message
function Menu.SkinAction(skinId)
    local skin = Settings.FindSkin(skinId)
    if skin == nil then
        shopLastResult_ = "unknown"
        shopMsg_ = Text.shopUnknownSkin
        if shopMsgLabel_ then shopMsgLabel_:SetText(shopMsg_) end
        return false, "unknown", shopMsg_
    end

    local result
    if Profile.IsSkinOwned(skinId) then
        local already = Profile.GetEquippedSkinId(skin.charId) == skinId
        if already then
            result = "equipped"
        else
            local ok = Profile.EquipSkin(skinId)
            result = ok and "equipped" or "unknown"
        end
        shopMsg_ = string.format(Text.shopEquippedFormat, skin.name)
    else
        local ok = Profile.BuySkin(skinId)
        if ok then
            Profile.EquipSkin(skinId)
            shopMsg_ = string.format(Text.shopBoughtFormat, skin.name, skin.price)
            result = "bought"
        else
            local need = math.max(0, skin.price - Profile.GetCoins())
            shopMsg_ = string.format(Text.shopInsufficientFormat, need)
            result = "insufficient"
        end
    end
    shopLastResult_ = result
    if shopMsgLabel_ then shopMsgLabel_:SetText(shopMsg_) end
    Menu.RefreshCoins()
    Menu.RefreshSelection()
    return (result == "bought" or result == "equipped"), result, shopMsg_
end

-- ----------------------------------------------------------------------------
-- 构建
-- ----------------------------------------------------------------------------

-- ----------------------------------------------------------------------------
-- 圆角渐变按钮 / 卡片 / 头像底座（NanoVG 矢量，随分辨率清晰缩放）
-- ----------------------------------------------------------------------------

local TONE_ALIAS = { primary = "red", secondary = "blue", lime = "green", purple = "purple", pink = "red" }

--- 设置入口文案：默认静音时带「静音」提示，提醒玩家可进设置打开音效/音乐
local function SettingsButtonText()
    return muted_ and Text.menuSettingsButtonMuted or Text.menuSettingsButton
end

local function RefreshSettingsButton()
    if settingsButton_ ~= nil and settingsButton_.SetText ~= nil then
        settingsButton_:SetText(SettingsButtonText())
    end
end

--- 胶囊按钮：上下渐变 + 细描边 + 彩色投影/内高光，悬停提亮、按下压暗下沉
---@param tone string "red"|"blue"|"green"|"gold"|"primary"|"secondary"|"lime"|"purple"|"pink"
---@param props table?
---@return table
local function SmoothButton(tone, props)
    props = props or {}
    local key = TONE_ALIAS[tone] or tone
    local t = BTN_TONES[key] or BTN_TONES.red
    props.backgroundGradient = t.grad
    props.hoverBackgroundGradient = t.hoverGrad
    props.pressedBackgroundGradient = t.pressedGrad
    props.borderRadius = 999
    props.borderWidth = 2.5
    props.borderColor = t.rim
    props.boxShadow = t.shadow
    props.textColor = props.textColor or t.text
    props.fontWeight = props.fontWeight or "bold"
    if props.height == nil then props.height = 48 end
    if props.width == nil and props.minWidth == nil then props.minWidth = 120 end
    if props.paddingHorizontal == nil then props.paddingHorizontal = 12 end
    return props
end

--- 奶油色圆角卡片面板
---@param props table?
---@return table
local function CardPanel(props)
    props = props or {}
    props.backgroundGradient = CARD_STYLE.gradient
    props.borderRadius = CARD_STYLE.radius
    props.borderWidth = CARD_STYLE.borderWidth
    props.borderColor = CARD_STYLE.rim
    props.boxShadow = CARD_STYLE.shadow
    return props
end

--- 圆角头像底座：暖色浅渐变 + 细描边 + 轻投影/内高光
---@param props table
---@param boxSize number 底座边长（基准像素）
local function ApplyAvatarBox(props, boxSize)
    -- 亮蓝果冻头像气泡：白→天蓝渐变 + 白色粗描边 + 蓝色 3D 底边，像球球大作战的圆形头像徽章
    props.backgroundGradient = { direction = "to-bottom",
        from = { 120, 222, 255, 255 }, to = { 44, 142, 255, 255 } }
    props.borderRadius = math.max(10, math.floor(boxSize * 0.34))
    props.borderWidth = 2.5
    props.borderColor = { 255, 255, 255, 255 }
    props.boxShadow = {
        { x = 0, y = 3, blur = 0, spread = 0, color = { 18, 74, 182, 170 } },
        { x = 0, y = 5, blur = 9, spread = 0, color = { 10, 40, 120, 80 } },
        { x = 0, y = 2, blur = 5, spread = 0, color = { 255, 255, 255, 170 }, inset = true },
    }
    return props
end

---@param imagePath string
---@param size integer
---@param bgColor table?
---@return table 带圆角底板的头像控件
local function PortraitBox(imagePath, size, bgColor)
    local boxSize = size + 12
    return UI.Panel(ApplyAvatarBox({
        width = boxSize,
        height = boxSize,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        children = {
            UI.Panel {
                width = size,
                height = size,
                borderRadius = math.max(6, math.floor(size * 0.26)),
                backgroundImage = imagePath,
                backgroundFit = "contain",
            },
        },
    }, boxSize))
end

---@param id string
---@return table 角色卡：左头像 + 右胶囊按钮
local function CharCard(id)
    local c = Settings.GetCharacter(id)
    local defaultSkin = Settings.DefaultSkinFor(id)
    local portrait = UI.Panel {
        width = 36,
        height = 36,
        borderRadius = 10,
        backgroundImage = Settings.SkinPortraitPath(defaultSkin.id),
        backgroundFit = "contain",
    }
    local box = UI.Panel(ApplyAvatarBox({
        width = 48,
        height = 48,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        children = { portrait },
    }, 48))
    local btn = UI.Button(SmoothButton("blue", {
        text = c.displayName .. " · " .. c.role,
        variant = "secondary",
        fontSize = 13,
        height = 48,
        flexGrow = 1,
        flexShrink = 1,
        flexBasis = 0,
        minWidth = 0,
        onClick = function()
            selected_ = id
            Menu.RefreshSelection()
        end,
    }))
    charButtons_[id] = btn
    charPortraits_[id] = portrait
    return UI.Panel {
        flex = 1,
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        children = { box, btn },
    }
end

--- 玩法说明正文（首局自动弹出 / 选角页可随时重看；文案在 config/Text.lua）
local HELP_LINES = Text.helpLines

function Menu.Build()
    local order = Settings.CharacterOrder
    local cardRows = {}
    for i = 1, #order, 2 do
        local rowChildren = { CharCard(order[i]) }
        if order[i + 1] ~= nil then
            rowChildren[#rowChildren + 1] = CharCard(order[i + 1])
        end
        cardRows[#cardRows + 1] = UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 10,
            children = rowChildren,
        }
    end
    cardsPanel_ = UI.Panel {
        id = "cardsPanel",
        gap = 8,
        children = cardRows,
    }

    -- 难度 + 模式同一行（两个等宽缎带按钮）
    local modeRowChildren = {}
    if onDifficulty_ ~= nil then
        difficultyButton_ = UI.Button(SmoothButton("green", {
            text = Menu.DifficultyText(),
            variant = "secondary",
            fontSize = 13,
            height = 44,
            flex = 1,
            onClick = function()
                local dorder = Settings.DifficultyOrder
                local idx = 1
                for i, d in ipairs(dorder) do
                    if d == difficulty_ then idx = i end
                end
                difficulty_ = dorder[(idx % #dorder) + 1]
                if difficultyButton_ then
                    difficultyButton_:SetText(Menu.DifficultyText())
                end
                if onDifficulty_ then onDifficulty_(difficulty_) end
            end,
        }))
        modeRowChildren[#modeRowChildren + 1] = difficultyButton_
    end
    modeButton_ = UI.Button(SmoothButton("blue", {
        text = Menu.ModeText(),
        variant = "secondary",
        fontSize = 13,
        height = 44,
        flex = 1,
        onClick = function()
            Menu.ToggleMode()
        end,
    }))
    modeRowChildren[#modeRowChildren + 1] = modeButton_
    modeRow_ = UI.Panel {
        id = "modeRow",
        flexDirection = "row",
        gap = 10,
        alignItems = "center",
        justifyContent = "center",
        children = modeRowChildren,
    }

    -- 独立入口：玩法说明 / 皮肤商店 / 设置 / 退出游戏（各自独立面板）
    helpButton_ = UI.Button(SmoothButton("purple", {
        text = Text.helpButton,
        variant = "secondary",
        fontSize = 13,
        height = 44,
        flex = 1,
        onClick = function()
            helpWasTutorial_ = false
            Menu.ShowHelp()
        end,
    }))
    shopButton_ = UI.Button(SmoothButton("gold", {
        text = string.format(Text.shopButtonFormat, Profile.GetCoins()),
        variant = "secondary",
        fontSize = 13,
        height = 44,
        flex = 1,
        onClick = function()
            Menu.ShowShop()
        end,
    }))
    settingsButton_ = UI.Button(SmoothButton("blue", {
        text = SettingsButtonText(),
        variant = "secondary",
        fontSize = 13,
        height = 44,
        flex = 1,
        onClick = function()
            Menu.ShowSettings()
        end,
    }))
    exitButton_ = UI.Button(SmoothButton("red", {
        text = Text.menuExitButton,
        variant = "secondary",
        fontSize = 13,
        height = 44,
        flex = 1,
        onClick = function()
            Menu.ShowExitConfirm()
        end,
    }))
    actionRow_ = UI.Panel {
        id = "actionRow",
        flexDirection = "row",
        gap = 8,
        alignItems = "center",
        justifyContent = "center",
        children = { helpButton_, shopButton_, settingsButton_, exitButton_ },
    }

    modeHintLabel_ = UI.Label {
        text = Text.soloModeHint,
        fontSize = 12,
        fontColor = { 255, 84, 70, 255 },
        textAlign = "center",
        whiteSpace = "normal",
        maxWidth = "100%",
        visible = false,
    }

    coinsLabel_ = UI.Label {
        text = tostring(Profile.GetCoins()),
        fontSize = 16,
        width = 64,
        height = 26,
        fontWeight = "bold",
        fontColor = BTN_TONES.gold.text,
        textAlign = "left",
    }
    local coinBadge = UI.Panel {
        id = "coinBadge",
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "flex-start",
        gap = 6,
        paddingLeft = 12,
        paddingRight = 10,
        width = 134,
        height = 44,
        flexShrink = 0,
        -- 糖果金气泡胶囊：亮黄→橙金渐变 + 深金粗描边 + 底边 3D 投影 + 顶部内高光
        backgroundGradient = { direction = "to-bottom",
            from = { 255, 244, 168, 255 }, to = { 255, 184, 38, 255 } },
        borderRadius = 999,
        borderWidth = 2.5,
        borderColor = { 186, 96, 0, 255 },
        boxShadow = {
            { x = 0, y = 4, blur = 0, spread = 0, color = { 12, 40, 96, 140 } },
            { x = 0, y = 7, blur = 12, spread = 0, color = { 4, 18, 64, 70 } },
            { x = 0, y = 3, blur = 6, spread = 0, color = { 255, 255, 255, 170 }, inset = true },
        },
        children = {
            UI.Panel {
                width = 24,
                height = 24,
                backgroundImage = Settings.UI.CoinImage,
                backgroundFit = "contain",
                flexShrink = 0,
            },
            coinsLabel_,
        },
    }
    logoPanel_ = UI.Panel {
        id = "logoTitle",
        width = 198,
        height = 82,
        backgroundImage = Settings.UI.LogoTitle,
        backgroundFit = "contain",
        flexShrink = 0,
    }
    local subtitleLabel = UI.Label {
        id = "subtitleLabel",
        text = Text.subtitle,
        fontSize = 12,
        fontWeight = "bold",
        fontColor = BROWN_TEXT,
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    local titleRow = UI.Panel {
        id = "titleRow",
        height = 84,
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        gap = 12,
        children = { logoPanel_, coinBadge },
    }

    startButton_ = UI.Button(SmoothButton("gold", {
        text = Menu.StartText(),
        variant = "primary",
        fontSize = 24,
        height = 60,
        width = "100%",
        borderWidth = 3,
        onClick = function()
            if onStart_ then onStart_(selected_, nil) end
        end,
    }))

    selectCard_ = UI.Panel(CardPanel {
        width = "96%",
        maxWidth = 820,
        padding = 22,
        gap = 10,
        alignItems = "stretch",
        children = {
            titleRow,
            subtitleLabel,
            cardsPanel_,
            modeRow_,
            startButton_,
            actionRow_,
            modeHintLabel_,
            UI.Label {
                text = Text.controlsShort,
                fontSize = 12,
                fontColor = BROWN_SOFT,
                textAlign = "center",
            },
        },
    })
    selectPanel_ = UI.Panel {
        id = "selectPanel",
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        -- 球球大作战风明亮气泡主视觉：晴空蓝渐变 + 玻璃气泡 + 星光雪丘（矢量生成图）
        backgroundImage = Settings.UI.MenuBackground,
        backgroundFit = "cover",
        backgroundColor = { 40, 146, 255, 255 },
        pointerEvents = "auto",
        children = { selectCard_ },
    }

    -- 对局中右上角暂停按钮（触屏可用，键鼠也可按 P / Esc；联机模式不显示）
    pauseButton_ = UI.Button(SmoothButton("gold", {
        id = "pauseButton",
        text = Text.pauseButton,
        variant = "secondary",
        fontSize = 16,
        height = 46,
        paddingHorizontal = 18,
        borderWidth = 3,
        position = "absolute",
        top = 12, right = 14,
        pointerEvents = "auto",
        onClick = function()
            if onPause_ then onPause_() end
        end,
    }))

    -- 结算按钮：再来一局 / 换角色
    overPanel_ = UI.Panel {
        id = "overPanel",
        visible = false,
        position = "absolute",
        left = 0, right = 0, bottom = "4%",
        alignItems = "center",
        gap = 6,
        pointerEvents = "box-none",
        children = {
            UI.Panel {
                flexDirection = "row",
                gap = 12,
                alignItems = "center",
                justifyContent = "center",
                pointerEvents = "box-none",
                children = {
                    UI.Button(SmoothButton("gold", {
                        text = Text.againButton,
                        variant = "primary",
                        fontSize = 18,
                        height = 48,
                        onClick = function()
                            if onRestart_ then onRestart_() end
                        end,
                    })),
                    UI.Button(SmoothButton("blue", {
                        text = Text.changeCharButton,
                        variant = "secondary",
                        fontSize = 18,
                        height = 48,
                        onClick = function()
                            if onQuitToSelect_ then onQuitToSelect_() end
                        end,
                    })),
                },
            },
            UI.Label {
                text = Text.quickRestartHint,
                fontSize = 13,
                                                fontColor = { 255, 244, 220, 235 },
                textAlign = "center",
            },
        },
    }

    -- 设置控件（独立设置面板 + 暂停面板入口）
    volumeLabel_ = UI.Label {
        text = VolumeText(),
        fontSize = 14,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "left",
    }
    volumeSlider_ = UI.Slider {
        min = 0,
        max = 100,
        step = 5,
        value = volume_,
        onChange = function(_, value)
            volume_ = math.floor((tonumber(value) or volume_) + 0.5)
            if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
            if onVolume_ then onVolume_(volume_) end
        end,
    }
    muteToggle_ = UI.Toggle {
        label = Text.muteLabel,
        labelTextColor = BROWN_DARK,
        value = not muted_,
        onChange = function(_, value)
            muted_ = not (value == true)
            if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
            RefreshSettingsButton()
            if onToggleMute_ then onToggleMute_(muted_) end
        end,
    }
    musicToggle_ = UI.Toggle {
        label = Text.musicLabel,
        labelTextColor = BROWN_DARK,
        value = musicOn_,
        onChange = function(_, value)
            musicOn_ = value == true
            if onToggleMusic_ then onToggleMusic_(musicOn_) end
        end,
    }

    settingsPanel_ = UI.Panel {
        id = "settingsPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 165 },
        pointerEvents = "auto",
        children = {
            UI.Panel(CardPanel {
                width = "90%",
                maxWidth = 460,
                padding = 22,
                gap = 12,
                alignItems = "stretch",
                children = {
                    UI.Label {
                        text = Text.settingsTitle,
                        fontSize = 26,
                        fontWeight = "bold",
                        fontColor = BROWN_DARK,
                        textAlign = "center",
                    },
                    volumeLabel_,
                    volumeSlider_,
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        gap = 12,
                        children = { muteToggle_, musicToggle_ },
                    },
                    UI.Button(SmoothButton("green", {
                        text = Text.settingsDone,
                        variant = "primary",
                        fontSize = 18,
                        onClick = function()
                            Menu.HideSettings()
                        end,
                    })),
                },
            }),
        },
    }

    -- 暂停面板（继续 / 设置 / 返回选角）
    pausePanel_ = UI.Panel {
        id = "pausePanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 150 },
        pointerEvents = "auto",
        children = {
            UI.Panel(CardPanel {
                width = "88%",
                maxWidth = 460,
                padding = 22,
                gap = 12,
                alignItems = "stretch",
                children = {
                    UI.Label {
                        text = Text.pausedTitle,
                        fontSize = 28,
                        fontWeight = "bold",
                        fontColor = BROWN_DARK,
                        textAlign = "center",
                    },
                    UI.Button(SmoothButton("green", {
                        text = Text.resumeButton,
                        variant = "primary",
                        fontSize = 18,
                        onClick = function()
                            if onResume_ then onResume_() end
                        end,
                    })),
                    UI.Panel {
                        flexDirection = "row",
                        gap = 10,
                        alignItems = "center",
                        children = {
                            UI.Button(SmoothButton("blue", {
                                text = Text.menuSettingsButton,
                                variant = "secondary",
                                fontSize = 17,
                                flex = 1,
                                onClick = function()
                                    Menu.ShowSettings()
                                end,
                            })),
                            UI.Button(SmoothButton("blue", {
                                text = Text.backToSelect,
                                variant = "secondary",
                                fontSize = 17,
                                flex = 1,
                                onClick = function()
                                    if onQuitToSelect_ then onQuitToSelect_() end
                                end,
                            })),
                        },
                    },
                    UI.Label {
                        text = Text.pauseHint,
                        fontSize = 12,
                        fontColor = BROWN_SOFT,
                        textAlign = "center",
                    },
                },
            }),
        },
    }

    exitPanel_ = UI.Panel {
        id = "exitPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 170 },
        pointerEvents = "auto",
        children = {
            UI.Panel(CardPanel {
                width = "88%",
                maxWidth = 440,
                padding = 24,
                gap = 14,
                alignItems = "stretch",
                children = {
                    UI.Label {
                        text = Text.exitConfirmTitle,
                        fontSize = 26,
                        fontWeight = "bold",
                        fontColor = BROWN_DARK,
                        textAlign = "center",
                    },
                    UI.Label {
                        text = Text.exitConfirmHint,
                        fontSize = 14,
                        fontColor = BROWN_TEXT,
                        textAlign = "center",
                        whiteSpace = "normal",
                        maxWidth = "100%",
                    },
                    UI.Panel {
                        flexDirection = "row",
                        gap = 10,
                        alignItems = "center",
                        children = {
                            UI.Button(SmoothButton("blue", {
                                text = Text.exitCancel,
                                variant = "secondary",
                                fontSize = 17,
                                flex = 1,
                                onClick = function()
                                    Menu.HideExitConfirm()
                                end,
                            })),
                            UI.Button(SmoothButton("red", {
                                text = Text.exitButton,
                                variant = "primary",
                                fontSize = 17,
                                flex = 1,
                                onClick = function()
                                    if engine then engine:Exit() end
                                end,
                            })),
                        },
                    },
                },
            }),
        },
    }

    -- 玩法说明 / 首次引导
    local helpChildren = {
        UI.Label {
            text = Text.helpTitle,
            fontSize = 24,
                                    fontWeight = "bold",
                fontColor = BROWN_DARK,
            textAlign = "center",
        },
    }
    for _, line in ipairs(HELP_LINES) do
        helpChildren[#helpChildren + 1] = UI.Label {
            text = line,
            fontSize = 13,
            fontColor = BROWN_TEXT,
            textAlign = "left",
            whiteSpace = "normal",
            maxWidth = "100%",
        }
    end
    helpChildren[#helpChildren + 1] = UI.Button(SmoothButton("green", {
        text = Text.gotIt,
        variant = "primary",
        fontSize = 18,
        marginTop = 4,
        onClick = function()
            Menu.HideHelp()
        end,
    }))
    helpCard_ = UI.Panel(CardPanel {
        width = "94%",
        maxWidth = 500,
        padding = 20,
        gap = 8,
        alignItems = "stretch",
        children = helpChildren,
    })
    helpPanel_ = UI.Panel {
        id = "helpPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 185 },
        pointerEvents = "auto",
        children = { helpCard_ },
    }

    -- 模式说明面板（单机/联机房规 + 局域网说明）
    local modeLines = Text.modeHelpLinesSolo
    local modeHelpChildren = {
        UI.Label {
            text = Text.modeHelpTitle,
            fontSize = 24,
                                    fontWeight = "bold",
                fontColor = BROWN_DARK,
            textAlign = "center",
        },
    }
    for i = 1, math.max(#Text.modeHelpLinesSolo, #Text.modeHelpLinesOnline) do
        local lbl = UI.Label {
            text = modeLines[i] or "",
            fontSize = 13,
            fontColor = BROWN_TEXT,
            textAlign = "left",
            whiteSpace = "normal",
            maxWidth = "100%",
            visible = modeLines[i] ~= nil,
        }
        modeHelpLabels_[i] = lbl
        modeHelpChildren[#modeHelpChildren + 1] = lbl
    end
    modeHelpChildren[#modeHelpChildren + 1] = UI.Button(SmoothButton("green", {
        text = Text.modeHelpClose,
        variant = "primary",
        fontSize = 18,
        marginTop = 4,
        onClick = function()
            Menu.HideModeHelp()
        end,
    }))
    modeHelpCard_ = UI.Panel(CardPanel {
        width = "94%",
        maxWidth = 500,
        padding = 20,
        gap = 8,
        alignItems = "stretch",
        children = modeHelpChildren,
    })
    modeHelpPanel_ = UI.Panel {
        id = "modeHelpPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 190 },
        pointerEvents = "auto",
        children = { modeHelpCard_ },
    }

    -- 匹配中面板
    mmWaitLabel_ = UI.Label {
        text = string.format(Text.matchmakingFormat, 0,
            math.floor(Settings.Matchmaking.Timeout + 0.5), 1),
        fontSize = 18,
        fontColor = BROWN_DARK,
        textAlign = "center",
    }
    mmHintLabel_ = UI.Label {
        text = string.format(Text.matchmakingHintFormat,
            math.floor(Settings.Matchmaking.Timeout + 0.5)),
        fontSize = 13,
        fontColor = BROWN_TEXT,
        textAlign = "center",
        whiteSpace = "normal",
        maxWidth = "100%",
    }
    mmPanel_ = UI.Panel {
        id = "matchmakingPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 185 },
        pointerEvents = "auto",
        children = {
            UI.Panel(CardPanel {
                width = "88%",
                maxWidth = 430,
                padding = 22,
                gap = 12,
                alignItems = "stretch",
                children = {
                    UI.Label {
                        text = Text.matchmakingTitle,
                        fontSize = 26,
                                                                        fontWeight = "bold",
                fontColor = BROWN_DARK,
                        textAlign = "center",
                    },
                    mmWaitLabel_,
                    mmHintLabel_,
                    UI.Panel {
                        flexDirection = "row",
                        gap = 10,
                        alignItems = "center",
                        justifyContent = "center",
                        children = {
                            UI.Button(SmoothButton("green", {
                                text = Text.matchmakingNow,
                                variant = "primary",
                                fontSize = 14,
                                onClick = function()
                                    if onStart_ then onStart_(selected_, true) end
                                end,
                            })),
                            UI.Button(SmoothButton("blue", {
                                text = Text.matchmakingCancel,
                                variant = "secondary",
                                fontSize = 14,
                                onClick = function()
                                    if onMatchCancel_ then onMatchCancel_() end
                                end,
                            })),
                        },
                    },
                },
            }),
        },
    }

    -- 皮肤商店面板（4 角色列 × 经典/换色两个按钮）
    shopCoinsLabel_ = UI.Label {
        text = string.format(Text.shopCoinsFormat, Profile.GetCoins()),
        fontSize = 16,
        width = 160,
        height = 28,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
    }
    shopDescLabel_ = UI.Label {
        text = string.format(Text.shopDesc,
            Settings.Economy.MatchBase, Settings.Economy.WinBonus,
            Settings.Economy.PerDeposit, Settings.Economy.PerSteal,
            Settings.Economy.PerHit),
        fontSize = 12,
        fontColor = BROWN_TEXT,
        textAlign = "left",
        whiteSpace = "normal",
        maxWidth = "100%",
    }
    local shopCols = {}
    for _, charId in ipairs(Settings.CharacterOrder) do
        local c = Settings.GetCharacter(charId)
        local colChildren = {
            UI.Label {
                text = c.displayName,
                fontSize = 15,
                                                fontWeight = "bold",
                fontColor = BROWN_DARK,
                textAlign = "center",
            },
        }
        for _, skin in ipairs(Settings.SkinsFor(charId)) do
            local box = PortraitBox(Settings.SkinPortraitPath(skin.id), 44)
            skinPortraits_[skin.id] = box
            local btn = UI.Button(SmoothButton("blue", {
                text = SkinButtonText(skin),
                variant = "secondary",
                fontSize = 12,
                height = 40,
                width = 164,
                paddingHorizontal = 4,
                onClick = function()
                    Menu.SkinAction(skin.id)
                end,
            }))
            skinButtons_[skin.id] = btn
            colChildren[#colChildren + 1] = UI.Panel {
                gap = 3,
                alignItems = "center",
                children = { box, btn },
            }
        end
        shopCols[#shopCols + 1] = UI.Panel {
            width = 168,
            gap = 5,
            alignItems = "stretch",
            children = colChildren,
        }
    end
    shopColsRow_ = UI.Panel {
        id = "shopColsRow",
        flexDirection = "row",
        gap = 6,
        alignItems = "flex-start",
        justifyContent = "center",
        children = shopCols,
    }
    shopMsgLabel_ = UI.Label {
        text = "",
        fontSize = 13,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
        whiteSpace = "normal",
        maxWidth = "100%",
    }
    shopCard_ = UI.Panel(CardPanel {
        width = "96%",
        maxWidth = 780,
        padding = 18,
        gap = 8,
        alignItems = "stretch",
        children = {
                    UI.Label {
                        text = Text.shopTitle,
                        fontSize = 26,
                                                                        fontWeight = "bold",
                fontColor = BROWN_DARK,
                        textAlign = "center",
                    },
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "center",
                        gap = 5,
                        children = {
                            UI.Panel {
                                width = 24,
                                height = 24,
                                backgroundImage = Settings.UI.CoinImage,
                                backgroundFit = "contain",
                                flexShrink = 0,
                            },
                            shopCoinsLabel_,
                        },
                    },
                    shopDescLabel_,
                    shopColsRow_,
                    shopMsgLabel_,
                    UI.Panel {
                        flexDirection = "row",
                        justifyContent = "center",
                        alignItems = "center",
                        children = {
                            UI.Button(SmoothButton("blue", {
                                text = Text.shopClose,
                                variant = "primary",
                                fontSize = 18,
                                onClick = function()
                                    Menu.HideShop()
                                end,
                            })),
                        },
                    },
        },
    })
    shopPanel_ = UI.Panel {
        id = "shopPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 190 },
        pointerEvents = "auto",
        children = { shopCard_ },
    }

    offlineLabel_ = UI.Label {
        text = Text.offlineDefault,
        fontSize = 22,
                        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
        whiteSpace = "normal",
        maxWidth = "100%",
    }
    offlinePanel_ = UI.Panel {
        id = "offlinePanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 28, 74, 190 },
        pointerEvents = "auto",
        children = {
            UI.Panel(CardPanel {
                width = "88%",
                maxWidth = 420,
                padding = 24,
                gap = 12,
                alignItems = "stretch",
                children = {
                    offlineLabel_,
                    UI.Label {
                        text = Text.offlineHint,
                        fontSize = 13,
                        fontColor = BROWN_TEXT,
                        textAlign = "center",
                        whiteSpace = "normal",
                        maxWidth = "100%",
                    },
                    UI.Button(SmoothButton("red", {
                        text = Text.exitButton,
                        variant = "primary",
                        fontSize = 18,
                        onClick = function()
                            if engine then engine:Exit() end
                        end,
                    })),
                },
            }),
        },
    }

    root_ = UI.Panel {
        id = "menuRoot",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = {
            pauseButton_, selectPanel_, overPanel_, pausePanel_,
            settingsPanel_, exitPanel_, helpPanel_, modeHelpPanel_, mmPanel_, shopPanel_, offlinePanel_,
        },
    }
    UI.SetRoot(root_)

    compactApplied_ = nil
    ApplyDensity()
    Menu.RefreshSelection()
    Menu.SetMode(mode_)
    Menu.RefreshCoins()
    Menu.SetState(state_)
    viewportGen_ = Viewport.generation
end

--- 用文本前缀标记当前选中（Button 没有 SetVariant，用 SetText 最稳）
function Menu.RefreshSelection()
    for cid, btn in pairs(charButtons_) do
        local c = Settings.GetCharacter(cid)
        local isSel = (cid == selected_)
        local prefix = isSel and "▶ " or "   "
        local desc = c.trait and (" — " .. c.trait) or ""
        btn:SetText(prefix .. c.displayName .. " · " .. c.role .. desc)
        local tone = isSel and BTN_TONES.gold or BTN_TONES.blue
        ApplyToneToButton(btn, tone)
    end
    -- 角色卡头像跟随已装备皮肤（经典/冰霜等），换肤后立即可见
    for cid, portrait in pairs(charPortraits_) do
        local skin = Settings.GetSkin(cid, Profile.GetEquippedSkinId(cid))
        if skin ~= nil and portrait.SetProp ~= nil then
            portrait:SetProp("backgroundImage", Settings.SkinPortraitPath(skin.id))
        end
    end
end

--- 矮屏（高 DPR 手机基准视口高约 480–530）收紧选角/玩法说明面板的间距与内边距，
--- 不缩小按钮高度（保持 ≥44 基准像素的触控目标），避免面板纵向溢出。
ApplyDensity = function()
    if selectCard_ == nil then return end
    local vw, vh = Viewport.Refresh()
    local compact = vh < 640
    local ins = SafeArea.UIInsets()
    local availW = vw - (ins.left or 0) - (ins.right or 0) - 24
    local maxW = math.min(820, math.max(320, availW))
    if selectCard_.SetProp then selectCard_:SetProp("maxWidth", maxW) end
    if compactApplied_ == compact then return end
    compactApplied_ = compact
    selectCard_:SetProp("padding", compact and 12 or 22)
    selectCard_:SetProp("gap", compact and 5 or 10)
    if logoPanel_ then
        logoPanel_:SetProp("width", compact and 150 or 198)
        logoPanel_:SetProp("height", compact and 62 or 82)
    end
    if cardsPanel_ then
        cardsPanel_:SetProp("gap", compact and 5 or 8)
    end
    if modeRow_ then modeRow_:SetProp("marginTop", compact and 0 or 8) end
    if helpCard_ then
        helpCard_:SetProp("padding", compact and 12 or 20)
        helpCard_:SetProp("gap", compact and 4 or 8)
    end
    if modeHelpCard_ then
        modeHelpCard_:SetProp("padding", compact and 12 or 20)
        modeHelpCard_:SetProp("gap", compact and 4 or 8)
    end
    if shopCard_ then
        shopCard_:SetProp("padding", compact and 12 or 20)
        shopCard_:SetProp("gap", compact and 4 or 8)
    end
end

--- 视口变化（转屏 / 窗口尺寸 / DPR）后重新套用安全区边距（UI 库自己会重算布局）
function Menu.SyncViewport()
    if viewportGen_ == Viewport.generation then return end
    viewportGen_ = Viewport.generation
    -- UI 库自己的 scale 重算只在 updateScreenMetrics 发现宽高变化时触发；
    -- 若本帧已有布局先按新宽度跑了 Layout（screenWidth_ 已被覆盖），scale 会停在旧值。
    -- 这里显式按 UI.Scale.DEFAULT 重新套用缩放，保持 HUD/Menu/VirtualControls 同一基准像素。
    pcall(function()
        if UI.SetScale and UI.Scale and UI.Scale.DEFAULT then
            UI.SetScale(UI.Scale.DEFAULT)
        end
        if YGConfigGetDefault and YGConfigSetPointScaleFactor then
            YGConfigSetPointScaleFactor(YGConfigGetDefault(), Viewport.scale)
        end
    end)
    ApplyDensity()
    Menu.RefreshSafeArea()
end

--- 把暂停按钮/结算按钮让进安全区（刘海/圆角/底部手势条）；桌面无安全区时与原先一致
function Menu.RefreshSafeArea()
    local ins = SafeArea.UIInsets()
    local nonzero = ins.left + ins.top + ins.right + ins.bottom > 0
    if not nonzero and not safeAreaApplied_ then return end
    safeAreaApplied_ = nonzero
    local top, right, bottom
    if nonzero then
        top, right, bottom = 12 + ins.top, 14 + ins.right, ins.bottom + 16
    else
        top, right, bottom = 12, 14, "4%"
    end
    if pauseButton_ and pauseButton_.SetProp then
        pauseButton_:SetProp("top", top)
        pauseButton_:SetProp("right", right)
    end
    if overPanel_ and overPanel_.SetProp then
        overPanel_:SetProp("bottom", bottom)
    end
end

-- ----------------------------------------------------------------------------
-- 显隐 / 状态
-- ----------------------------------------------------------------------------

local function RefreshPauseButton()
    if pauseButton_ == nil then return end
    local canPause = (state_ == 1 or state_ == 2) and not paused_ and not online_
    pauseButton_:SetVisible(canPause)
end

---@param state integer 0=选角 1=倒计时 2=对局 3=结算
function Menu.SetState(state)
    state_ = state
    Menu.RefreshSafeArea()
    if selectPanel_ then selectPanel_:SetVisible(state == 0) end
    if overPanel_ then overPanel_:SetVisible(state == 3) end
    if state ~= 1 and state ~= 2 then
        paused_ = false
        if pausePanel_ then pausePanel_:SetVisible(false) end
    end
    if state ~= 0 then
        -- 离开选角页时收起选角页上的浮层
        if modeHelpPanel_ and modeHelpVisible_ then
            modeHelpVisible_ = false
            modeHelpPanel_:SetVisible(false)
        end
        if shopPanel_ and shopVisible_ then
            shopVisible_ = false
            shopPanel_:SetVisible(false)
        end
        if mmPanel_ and mmVisible_ then
            mmVisible_ = false
            mmPanel_:SetVisible(false)
        end
    else
        Menu.RefreshCoins()
    end
    RefreshPauseButton()
end

--- 供验证脚本读取安全区布局（暂停按钮/结算按钮当前样式值）
---@return table
function Menu.GetSafeAreaLayout()
    return {
        applied = safeAreaApplied_,
        pauseTop = pauseButton_ and pauseButton_.props and pauseButton_.props.top or nil,
        pauseRight = pauseButton_ and pauseButton_.props and pauseButton_.props.right or nil,
        overBottom = overPanel_ and overPanel_.props and overPanel_.props.bottom or nil,
        pauseVisible = pauseButton_ ~= nil and pauseButton_.props ~= nil
            and pauseButton_.props.visible ~= false,
    }
end

---@param paused boolean
function Menu.SetPaused(paused)
    if online_ then
        -- 联机对局不提供本地暂停（客户端不跑模拟，暂停也会影响其他玩家）
        paused_ = false
        if pausePanel_ then pausePanel_:SetVisible(false) end
        RefreshPauseButton()
        return
    end
    paused_ = paused == true and (state_ == 1 or state_ == 2)
    Menu.RefreshSafeArea()
    if pausePanel_ then pausePanel_:SetVisible(paused_) end
    RefreshPauseButton()
end

---@return boolean
function Menu.IsPaused()
    return paused_
end

-- ----------------------------------------------------------------------------
-- 模式切换 / 模式说明
-- ----------------------------------------------------------------------------

---@param mode string "solo"|"online"
function Menu.SetMode(mode)
    mode_ = (mode == "online") and "online" or "solo"
    if modeButton_ then modeButton_:SetText(Menu.ModeText()) end
    if difficultyButton_ then difficultyButton_:SetVisible(mode_ == "solo") end
    if startButton_ then startButton_:SetText(Menu.StartText()) end
    if modeHintLabel_ then
        modeHintLabel_:SetVisible(mode_ == "online" and onModeChange_ ~= nil)
    end
end

--- 切换模式（联机客户端没有 onModeChange：点击只弹模式说明）
---@return string 切换后的模式
function Menu.ToggleMode()
    if onModeChange_ == nil then
        Menu.ShowModeHelp()
        return mode_
    end
    local nextMode = (mode_ == "solo") and "online" or "solo"
    Menu.SetMode(nextMode)
    onModeChange_(nextMode)
    return mode_
end

---@return string "solo"|"online"
function Menu.GetMode()
    return mode_
end

---@return boolean
function Menu.IsDifficultyVisible()
    return difficultyButton_ ~= nil and difficultyButton_:IsVisible()
end

---@return boolean
function Menu.IsModeHintVisible()
    return modeHintLabel_ ~= nil and modeHintLabel_:IsVisible()
end

--- 与点击“开始/开始匹配”按钮等价的入口（供自动化验证）
function Menu.ClickStart()
    if onStart_ then onStart_(selected_, nil) end
end

function Menu.ShowModeHelp()
    local lines = (mode_ == "online") and Text.modeHelpLinesOnline or Text.modeHelpLinesSolo
    for i, lbl in ipairs(modeHelpLabels_) do
        local line = lines[i]
        lbl:SetText(line or "")
        lbl:SetVisible(line ~= nil)
    end
    modeHelpVisible_ = true
    if modeHelpPanel_ then modeHelpPanel_:SetVisible(true) end
end

function Menu.HideModeHelp()
    modeHelpVisible_ = false
    if modeHelpPanel_ then modeHelpPanel_:SetVisible(false) end
end

---@return boolean
function Menu.IsModeHelpVisible()
    return modeHelpVisible_
end

-- ----------------------------------------------------------------------------
-- 匹配中面板
-- ----------------------------------------------------------------------------

---@param status table { active, waitLeft, requested, humans, timeout, maxHumans, me? }
function Menu.ShowMatchmaking(status)
    if type(status) ~= "table" then return end
    local timeout = tonumber(status.timeout) or Settings.Matchmaking.Timeout
    local waitLeft = tonumber(status.waitLeft) or 0
    mmStatus_ = {
        active = status.active ~= false,
        waitLeft = waitLeft,
        requested = tonumber(status.requested) or 0,
        humans = tonumber(status.humans) or 0,
        timeout = timeout,
        maxHumans = tonumber(status.maxHumans) or Settings.Network.MaxPlayers,
        me = tonumber(status.me) or 0,
    }
    mmVisible_ = true
    local timeoutInt = math.max(1, math.floor(timeout + 0.5))
    local waited = timeout - waitLeft
    if waited < 0 then waited = 0 end
    local waitedInt = math.floor(waited + 0.5)
    if waitedInt > timeoutInt then waitedInt = timeoutInt end
    if mmWaitLabel_ then
        mmWaitLabel_:SetText(string.format(Text.matchmakingFormat, waitedInt, timeoutInt,
            math.floor(mmStatus_.requested + 0.5)))
    end
    if mmHintLabel_ then
        mmHintLabel_:SetText(string.format(Text.matchmakingHintFormat, timeoutInt))
    end
    if mmPanel_ then mmPanel_:SetVisible(true) end
end

function Menu.HideMatchmaking()
    mmVisible_ = false
    if mmPanel_ then mmPanel_:SetVisible(false) end
end

---@return boolean
function Menu.IsMatchmakingVisible()
    return mmVisible_
end

---@return table|nil
function Menu.GetMatchmaking()
    return mmStatus_
end

-- ----------------------------------------------------------------------------
-- 皮肤商店面板
-- ----------------------------------------------------------------------------

function Menu.ShowShop()
    shopVisible_ = true
    shopMsg_ = ""
    shopLastResult_ = ""
    if shopMsgLabel_ then shopMsgLabel_:SetText("") end
    Menu.RefreshCoins()
    if shopPanel_ then shopPanel_:SetVisible(true) end
end

function Menu.ShowSettings()
    settingsVisible_ = true
    if settingsPanel_ then settingsPanel_:SetProp("visible", true) end
end

function Menu.HideSettings()
    settingsVisible_ = false
    if settingsPanel_ then settingsPanel_:SetProp("visible", false) end
end

function Menu.IsSettingsVisible()
    return settingsVisible_
end

function Menu.ShowExitConfirm()
    exitVisible_ = true
    if exitPanel_ then exitPanel_:SetProp("visible", true) end
end

function Menu.HideExitConfirm()
    exitVisible_ = false
    if exitPanel_ then exitPanel_:SetProp("visible", false) end
end

function Menu.IsExitConfirmVisible()
    return exitVisible_
end

function Menu.HideShop()
    shopVisible_ = false
    if shopPanel_ then shopPanel_:SetVisible(false) end
end

---@return boolean
function Menu.IsShopVisible()
    return shopVisible_
end

---@return table
function Menu.GetShopState()
    local skins = {}
    for _, s in ipairs(Settings.Skins) do
        skins[#skins + 1] = {
            id = s.id, charId = s.charId, name = s.name, price = s.price,
            owned = Profile.IsSkinOwned(s.id),
            equipped = Profile.GetEquippedSkinId(s.charId) == s.id,
        }
    end
    return {
        visible = shopVisible_,
        coins = Profile.GetCoins(),
        message = shopMsg_ or "",
        lastResult = shopLastResult_ or "",
        skins = skins,
    }
end

---@return integer
function Menu.GetCoinsShown()
    return coins_
end

-- ----------------------------------------------------------------------------
-- 玩法说明 / 离线 / 音量
-- ----------------------------------------------------------------------------

function Menu.ShowHelp()
    helpVisible_ = true
    if helpPanel_ then helpPanel_:SetVisible(true) end
end

function Menu.HideHelp()
    if not helpVisible_ then return end
    helpVisible_ = false
    if helpPanel_ then helpPanel_:SetVisible(false) end
    if onHelpClosed_ then onHelpClosed_(helpWasTutorial_) end
    helpWasTutorial_ = false
end

---@return boolean
function Menu.IsHelpVisible()
    return helpVisible_
end

--- 联机断线/超时/版本不一致的阻断提示（带退出路径）
---@param text string
function Menu.ShowOffline(text)
    offlineText_ = text or Text.offlineDefault
    if offlineLabel_ then offlineLabel_:SetText(offlineText_) end
    if offlinePanel_ then offlinePanel_:SetVisible(true) end
end

---@return string
function Menu.GetOfflineText()
    return offlineText_
end

function Menu.HideOffline()
    if offlinePanel_ then offlinePanel_:SetVisible(false) end
end

---@return boolean
function Menu.IsOfflineVisible()
    return offlinePanel_ ~= nil and offlinePanel_.props ~= nil and offlinePanel_.props.visible == true
end

--- 与拖动滑块等价的音量设置入口（也供自动化验证调用）
---@param volume number 0..100
function Menu.SetVolume(volume)
    local v = math.max(0, math.min(100, math.floor((tonumber(volume) or volume_) + 0.5)))
    if volumeSlider_ and volumeSlider_.GetValue and volumeSlider_:GetValue() ~= v then
        volumeSlider_:SetValue(v)  -- 触发 onChange → 更新文案与回调
    else
        volume_ = v
        if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
        if onVolume_ then onVolume_(volume_) end
    end
    return volume_
end

--- 与点击音效开关等价（也供自动化验证调用）
---@param muted boolean
function Menu.SetMuted(muted)
    muted_ = muted == true
    RefreshSettingsButton()
    if muteToggle_ and muteToggle_.GetValue and muteToggle_:GetValue() ~= (not muted_) then
        muteToggle_:SetValue(not muted_)  -- 触发 onChange → 更新文案与回调
    else
        if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
        if onToggleMute_ then onToggleMute_(muted_) end
    end
    return muted_
end

--- 调试/验证：同步控件值（不触发回调）
---@param volume number 0..100
---@param muted boolean
function Menu.SyncAudioUI(volume, muted)
    volume_ = math.max(0, math.min(100, math.floor((tonumber(volume) or volume_) + 0.5)))
    muted_ = muted == true
    if volumeSlider_ and volumeSlider_.SetValue then volumeSlider_:SetValue(volume_) end
    if muteToggle_ and muteToggle_.SetValue then muteToggle_:SetValue(not muted_) end
    if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
    RefreshSettingsButton()
end

---@return integer
function Menu.GetVolume()
    return volume_
end

---@return boolean
function Menu.IsMuted()
    return muted_
end

--- 与点击背景音乐开关等价（供自动化验证调用）
---@param enabled boolean
function Menu.SetMusicOn(enabled)
    musicOn_ = enabled == true
    if musicToggle_ and musicToggle_.GetValue and musicToggle_:GetValue() ~= musicOn_ then
        musicToggle_:SetValue(musicOn_)
    else
        if onToggleMusic_ then onToggleMusic_(musicOn_) end
    end
    return musicOn_
end

---@return boolean
function Menu.GetMusicOn()
    return musicOn_
end

---@return integer
function Menu.GetState()
    return state_
end

---@return string
function Menu.SelectedChar()
    return selected_
end

return Menu
