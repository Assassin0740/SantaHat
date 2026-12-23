-- ============================================================================
-- Menu.lua — 精简主界面 / BP 选角（只选不Ban）/ 暂停设置 / 玩法说明 / 模式说明 /
-- 匹配中 / 皮肤商店 / 结算按钮
-- 流程：主界面「AI 对战」直接开局（当前角色 + 当前难度，随机补齐队友/对手）；
-- 主界面「选角与模式」→ BP 选角（双方 3v3 席位、可重复选、重复角色变颜色、
-- 自己的席位顶部带箭头）→ 确认选择 → 开局。
-- HUD 的 NanoVG 只画分数/计时/倒计时/结算榜单，点击类交互都放这里。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Profile = require("core.Profile")
local Sfx = require("core.Sfx")
local SafeArea = require("core.SafeArea")
local Viewport = require("core.Viewport")
require("core.PixelFilter")   -- 像素贴图最近邻过滤补丁（立绘/键帽/摇杆等 UI 贴图清晰）

local UI = require("urhox-libs/UI")

-- 深海军蓝文字（在亮白/亮蓝卡片上都清晰）
local BROWN_DARK = { 20, 42, 96, 255 }
local BROWN_TEXT = { 46, 76, 138, 255 }
local BROWN_SOFT = { 68, 98, 158, 245 }

-- 按钮 / 选角 / 卡片像素配色（直角 + 2px 深色描边 + 零模糊硬投影，详见 config.UiSkin）
local BTN_TONES = require("config.UiSkin").TONES
local PICK_TONES = require("config.UiSkin").PICK_TONES

-- 角色基础色索引（按 CharacterOrder 错开），与“第几次被选中”相加后对配色数取模
local CHAR_BASE_TONE = {}
for i, cid in ipairs(Settings.CharacterOrder) do
    CHAR_BASE_TONE[cid] = i - 1
end

--- 计算某角色第 occ 次（0 起）被选中时使用的 BP 席位配色
---@param charId string
---@param occ integer
---@return table
local function PickToneFor(charId, occ)
    local base = CHAR_BASE_TONE[charId] or 0
    local idx = ((base + (occ or 0)) % #PICK_TONES) + 1
    return PICK_TONES[idx]
end

--- 把某个配色的 flat 填色/描边/文字色/硬投影套到按钮上（初始化与动态换色共用）
---@param btn table
---@param tone table BTN_TONES 条目
local function ApplyToneToButton(btn, tone)
    if btn == nil or btn.SetProp == nil or tone == nil then return end
    require("config.UiSkin").ApplyToneToButton(btn, tone)
end

-- 通用卡片面板像素样式见 config.UiSkin.CARD_STYLE

local Menu = {}

-- 广告位 UI 状态（ads.Ads 模块由并行代理实现；模块缺失时所有入口隐藏且不报错）
-- mod: nil 未加载 / table 模块 / false 已确认不可用；inFlight: 本次请求是否进行中
Menu._ads = {
    mod = nil,
    inFlight = false,
    lastAt = 0,
    coinsBtn = nil,
    ticketBtn = nil,
    diamondBtn = nil,
    remainLabelSkin = nil,
    remainLabelWheel = nil,
    skinRow = nil,
    wheelRow = nil,
}

local root_ = nil
local viewportGen_ = nil
local homePanel_ = nil
local homeCard_ = nil
local homeLogo_ = nil
local homeAvatarBox_ = nil
local homePortrait_ = nil
local homeNameLabel_ = nil
local homeCharLabel_ = nil
local homeCoinBadge_ = nil
local homeCoinsLabel_ = nil
local homeDiamondLabel_ = nil
local homeDiamondBadge_ = nil
local homeCurrencyRow_ = nil
local homeModeTag_ = nil
local secondaryButtons_ = {}
local bpPanel_ = nil
local bpCard_ = nil
local bpTagLabel_ = nil
local bpPickRow_ = nil       -- 角色选角卡换行网格容器（5 列 × 2 行，窄屏自动减列；布局快照存 Menu._bpPickLayout）
local bpSlots_ = {}          -- [1..6] BP 席位展示卡（1=蓝1 你、2..3 蓝方队友、4..6 红方）
local bpSlotGroups_ = {}     -- camp -> 席位列表容器
local bpTeamLabels_ = {}     -- camp -> 队伍标题 Label
local pickCards_ = {}        -- charId -> 选角卡控件集合
local pickCardList_ = {}     -- 选角卡数组（ApplyDensity 用）
local confirmButton_ = nil
local backButton_ = nil
local helpCard_ = nil
local helpTitleLabel_ = nil     -- 玩法说明标题（紧凑屏缩字号）
local helpLineLabels_ = {}      -- 玩法说明正文各行（紧凑屏缩字号，避免 10 角色文案在矮屏纵向溢出）
local helpOkButton_ = nil       -- 玩法说明「知道了」按钮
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
local rankButton_ = nil
local homeLevelInfo_ = nil   -- 等级徽章 + 经验条控件表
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
-- 好友房状态统一挂在 Menu._ui.fr（避免主 chunk 顶层局部变量超过 Lua 200 上限）
local shopPanel_ = nil
local shopCard_ = nil
local shopHeader_ = nil
local shopCoinsLabel_ = nil
local shopDiamondsLabel_ = nil
local shopMsgLabel_ = nil
local shopTitleLabel_ = nil
local shopCoinIcon_ = nil
local shopDiamondIcon_ = nil
local shopCloseButton_ = nil
local shopTabRow_ = nil
local shopTabButtons_ = {}
local shopTab_ = "skins"        -- "skins" 皮肤列表 / "wheel" 幸运转盘
local shopSkinPage_ = nil
local shopWheelPage_ = nil
local shopHintLabel_ = nil
local shopScroll_ = nil
local shopGrid_ = nil
-- 角色商店分区头部/网格与启动页状态挂在 Menu._ui 上（避免文件顶层局部变量超过 Lua 200 上限）
Menu._ui = {
    shopOwnedHeader = nil,   -- 分区标题「已拥有 · N」
    shopOwnedGrid = nil,     -- 已拥有卡片 4 列网格
    shopUnownedHeader = nil, -- 分区标题「未拥有 · N」
    shopUnownedGrid = nil,   -- 未拥有卡片 4 列网格
    splashPanel = nil,       -- 启动页全屏面板
    splashLogo = nil,        -- 白坠工作室 LOGO
    splashVisible = false,
    splashT = 0,
    splashDuration = 1.50,   -- 入场 + 停留 + 退场 总时长（自动退场）
    splashEnter = 0.48,
    splashHold = 0.62,
    splashExit = 0.40,
    splashPhase = "done",    -- "in" | "hold" | "out" | "done"
    splashPanelOpacity = 0,
    splashLogoOpacity = 0,
    splashLogoScale = 1,
    splashLogoTranslateY = 0,
    helpDesktopRow = nil,    -- 3 秒上手：桌面键鼠操作插画行
    helpMobileRow = nil,     -- 3 秒上手：移动端摇杆/按钮操作插画行
    helpControlsBox = nil,   -- 操作插画外框
    helpDesktopItems = nil,  -- { { img, cap, art }, ... }
    helpMobileItems = nil,
    helpHeadingLabel = nil,  -- 「操作」小标题
    helpCaptionLabels = nil, -- 所有操作插画下方的说明 Label（紧凑屏缩字号）
    helpGoalLabel = nil,     -- 帮助面板当前页正文（分页：目标/抢帽/入库）
    helpPageTitleLabel = nil, -- 帮助面板当前页标题
    helpPageIndicatorLabel = nil, -- 帮助面板页码（1 / 3）
    helpPrevButton = nil,    -- 帮助面板「上一页」按钮（第 1 页隐藏）
    helpNextButton = nil,    -- 帮助面板「下一页」按钮（最后一页变成「新手教程」）
    helpPageIndex = 1,       -- 帮助面板当前页码（1..pageCount）
    helpPages = nil,         -- 帮助面板分页内容 { { title, text }, ... }
    homeControlsLabel = nil, -- 主界面短操作提示（按平台切换键鼠/摇杆文案）
    homeSubtitleLabel = nil, -- 主界面副标题（旧版模式规则行，保留字段供验证读取）
    pickEntryButton = nil,   -- 旧版主界面「选角与模式」按钮（已移除，保留字段供验证读取）
    homeModeButtons = nil,   -- 主界面四个模式按钮（从上到下：乱斗 / 单挑 / AI 对战 / 排位赛）
    homeModeTitle = nil,     -- 主界面模式列表标题
    homeLogo = nil,          -- 主界面顶部游戏 LOGO（圣诞帽大作战）
    helpButtonRow = nil,     -- 玩法说明底部主按钮行（首次未进新手教程时隐藏「知道了」）
    framePreviewPortraits = nil, -- 设置页头像框预览里的头像底图
    frameLabels = nil,       -- 设置页头像框预览名称 Label（按装备状态变色）
    bpPickScroll = nil,      -- BP 角色选角卡纵向滚动容器（中间区域，内容超出时上下滑动）
    fr = { visible = false, state = nil, roomList = {}, callbacks = nil, joinInput = "", dedicated = false, homeEntry = false },
}
local shopCards_ = {}           -- 每个皮肤一张大卡：{ skinId, charId, skin, card, nameLabel, roleLabel, tierLabel, box, inner, btn }
local shopMsg_ = ""
local shopLastResult_ = ""
local shopVisible_ = false
local skinButtons_ = {}
-- 转盘控件与状态
local wheelStage_ = nil
local wheelImage_ = nil
local wheelPointer_ = nil
local wheelSpinButton_ = nil
local wheelSpin10Button_ = nil
local wheelResultLabel_ = nil
local wheelLegendLabel_ = nil
local wheelCostLabel_ = nil
local wheelRot_ = 0
local wheelAnim_ = nil        -- 进行中的转盘动画 { t, from, to, res, prize }
local wheelAnimStarts_ = 0    -- 动画启动次数（供验证断言「十连只转一次」）
local wheelMsg_ = ""
local wheelLastResult_ = nil
local shopCoinPill_ = nil        -- 商店标题栏金币胶囊
local shopDiamondPill_ = nil     -- 商店标题栏钻石胶囊
local bpCoinBadge_ = nil         -- BP 标题栏金币徽章
local bpDiamondLabel_ = nil      -- BP 标题栏钻石数字
local bpDiamondBadge_ = nil      -- BP 标题栏钻石徽章
local bpCurrencyRow_ = nil       -- BP 标题栏货币行
local shopLayout_ = nil          -- 最近一次商店布局计算值（供测试读取）
local lastDensity_ = nil         -- 最近一次密度档位 { compact, mobile }（供测试读取）
local mobileOverride_ = nil      -- 测试钩子：强制手机(true)/电脑(false) 布局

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
local onLocalMode_ = nil    -- 联机客户端：点模式按钮切到本地模式（人机/单挑/乱斗）
local onMatchCancel_ = nil

local selected_ = "lazi"
local difficulty_ = nil
local charButtons_ = {}
local charPortraits_ = {}   -- charId -> 头像 Panel（按已装备皮肤刷新）
local skinPortraits_ = {}   -- skinId -> 商店皮肤缩略图外框 Panel
local skinPortraitInners_ = {} -- skinId -> 商店皮肤缩略图内层 Panel（头像本体）
local coinsLabel_ = nil     -- BP 标题栏金币徽章数字

local state_ = 0          -- 当前对局状态（0 选角 / 1 倒计时 / 2 对局 / 3 结算）
local screen_ = "home"    -- state==0 时的子界面："home" 精简主界面 / "bp" BP 选角界面
local bpPicks_ = {}       -- [1..6] 角色 id：1=蓝1(你) 2=蓝2 3=蓝3 4=红1 5=红2 6=红3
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
local diamonds_ = 0
local IsNativeMobile_ = nil  -- 运行时判定是否手机平台（Android/iOS/HarmonyOS）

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
    onLocalMode_ = opts.onLocalMode
    onMatchCancel_ = opts.onMatchCancel
    Menu._ui.fr = {
        visible = false, state = nil, roomList = {},
        callbacks = opts.onFriendRoom, joinInput = "",
        dedicated = false, homeEntry = (opts.friendRoomHomeEntry == true),
    }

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
    screen_ = "home"
    bpPicks_ = {}
    mode_ = (opts.mode == "online" or opts.online == true) and "online"
        or (opts.mode == "duel" and "duel")
        or (opts.mode == "brawl" and "brawl") or "solo"
    online_ = (mode_ == "online")
    modeHelpVisible_ = false
    mmVisible_ = false
    mmStatus_ = nil
    shopVisible_ = false
    shopMsg_ = ""
    shopLastResult_ = ""
    shopTab_ = "skins"
    wheelMsg_ = ""
    wheelLastResult_ = nil
    wheelRot_ = 0
    wheelAnim_ = nil
    wheelAnimStarts_ = 0
    coins_ = Profile.GetCoins()
    diamonds_ = Profile.GetDiamonds()

    UI.Init({
        theme = require("config.UiSkin").BuildTheme(),
        scale = UI.Scale.DEFAULT,
    })

    Menu.Build()
    Menu.ShowSplash()

    -- 赛季结算奖励补发：跨赛季期间没来得及结算的，启动时按旧赛季最终段位发一次。
    -- Profile.ClaimSeasonReward 幂等（键 = 赛季号 + 段位），重复调用不会重复发奖。
    local function claimSeason()
        pcall(function()
            local r = Profile.ClaimSeasonReward()
            if r ~= nil and r.granted then
                coins_ = Profile.GetCoins()
                diamonds_ = Profile.GetDiamonds()
                pcall(function() Menu.RefreshCoins() end)
            end
        end)
    end
    claimSeason()

    -- 启动即从 TapTap 云端拉回存档：删游戏重装后同一账号能把积分 / 生涯读回来
    pcall(function()
        local CloudRank = require("core.CloudRank")
        CloudRank.Pull(function(ok, info)
            if ok and info ~= nil and info.restored then
                coins_ = Profile.GetCoins()
                diamonds_ = Profile.GetDiamonds()
                pcall(function() Menu.RefreshHome() end)
                pcall(function() Menu.RefreshCoins() end)
            end
            -- 云端存档覆盖本地后再补一次（幂等），避免用旧存档的段位结算
            claimSeason()
        end)
    end)

    if opts.showHelp then
        helpWasTutorial_ = true
        Menu.ShowHelp()
    end
end

function Menu.Shutdown()
    UI.Shutdown()
    root_ = nil
    Menu.board = nil
    Menu.mobileFit = nil
    Menu._ads.mod = nil
    Menu._ads.inFlight = false
    Menu._ads.lastAt = 0
    Menu._ads.coinsBtn = nil
    Menu._ads.ticketBtn = nil
    Menu._ads.diamondBtn = nil
    Menu._ads.remainLabelSkin = nil
    Menu._ads.remainLabelWheel = nil
    Menu._ads.skinRow = nil
    Menu._ads.wheelRow = nil
    selectPanel_ = nil
    overPanel_ = nil
    pausePanel_ = nil
    helpPanel_ = nil
    helpTitleLabel_ = nil
    helpLineLabels_ = {}
    helpOkButton_ = nil
    offlinePanel_ = nil
    offlineLabel_ = nil
    if Menu._ui.fr ~= nil then
        Menu._ui.fr.panel = nil
        Menu._ui.fr.callbacks = nil
        Menu._ui.fr.visible = false
        Menu._ui.fr.state = nil
        Menu._ui.fr.roomList = {}
    end
    pauseButton_ = nil
    helpButton_ = nil
    difficultyButton_ = nil
    modeRow_ = nil
    modeButton_ = nil
    actionRow_ = nil
    shopButton_ = nil
    rankButton_ = nil
    homeLevelInfo_ = nil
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
    shopHeader_ = nil
    shopCoinsLabel_ = nil
    shopDiamondsLabel_ = nil
    shopMsgLabel_ = nil
    shopTitleLabel_ = nil
    shopCoinIcon_ = nil
    shopDiamondIcon_ = nil
    shopCloseButton_ = nil
    shopTabRow_ = nil
    shopTabButtons_ = {}
    shopSkinPage_ = nil
    shopWheelPage_ = nil
    shopHintLabel_ = nil
    shopScroll_ = nil
    shopGrid_ = nil
    Menu._ui.shopOwnedHeader = nil
    Menu._ui.shopOwnedGrid = nil
    Menu._ui.shopUnownedHeader = nil
    Menu._ui.shopUnownedGrid = nil
    shopCards_ = {}
    shopCoinPill_ = nil
    shopDiamondPill_ = nil
    wheelStage_ = nil
    wheelImage_ = nil
    wheelPointer_ = nil
    wheelSpinButton_ = nil
    wheelSpin10Button_ = nil
    wheelResultLabel_ = nil
    wheelLegendLabel_ = nil
    wheelCostLabel_ = nil
    homeCoinsLabel_ = nil
    homeDiamondLabel_ = nil
    homeCoinBadge_ = nil
    homeDiamondBadge_ = nil
    homeCurrencyRow_ = nil
    bpCoinBadge_ = nil
    bpDiamondLabel_ = nil
    bpDiamondBadge_ = nil
    bpCurrencyRow_ = nil
    Menu._ui.splashPanel = nil
    Menu._ui.splashLogo = nil
    Menu._ui.splashVisible = false
    Menu._ui.splashT = 0
    Menu._ui.helpDesktopRow = nil
    Menu._ui.helpMobileRow = nil
    Menu._ui.helpControlsBox = nil
    Menu._ui.helpDesktopItems = nil
    Menu._ui.helpMobileItems = nil
    Menu._ui.helpHeadingLabel = nil
    Menu._ui.helpCaptionLabels = nil
    Menu._ui.helpGoalLabel = nil
    Menu._ui.helpPageTitleLabel = nil
    Menu._ui.helpPageIndicatorLabel = nil
    Menu._ui.helpPrevButton = nil
    Menu._ui.helpNextButton = nil
    Menu._ui.helpPages = nil
    Menu._ui.helpPageIndex = 1
    Menu._ui.homeControlsLabel = nil
    Menu._ui.homeSubtitleLabel = nil
    Menu._ui.pickEntryButton = nil
    Menu._ui.homeModeButtons = nil
    Menu._ui.homeModeTitle = nil
    Menu._ui.homeLogo = nil
    Menu._ui.helpButtonRow = nil
    Menu._ui.framePreviewPortraits = nil
    Menu._ui.frameLabels = nil
    Menu._ui.bpPickScroll = nil
    Menu._ui.bpPickPanel = nil
    Menu._ui.bpBodyRow = nil
    shopLayout_ = nil
    lastDensity_ = nil
    shopTab_ = "skins"
    wheelMsg_ = ""
    wheelLastResult_ = nil
    wheelRot_ = 0
    skinButtons_ = {}
    charButtons_ = {}
    charPortraits_ = {}
    skinPortraits_ = {}
    skinPortraitInners_ = {}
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
    homePanel_ = nil
    homeCard_ = nil
    homeLogo_ = nil
    homeAvatarBox_ = nil
    homePortrait_ = nil
    homeNameLabel_ = nil
    homeCharLabel_ = nil
    homeCoinBadge_ = nil
    homeCoinsLabel_ = nil
    homeModeTag_ = nil
    secondaryButtons_ = {}
    bpPanel_ = nil
    bpCard_ = nil
    bpTagLabel_ = nil
    bpPickRow_ = nil
    Menu._bpPickLayout = nil
    bpSlots_ = {}
    bpSlotGroups_ = {}
    bpTeamLabels_ = {}
    pickCards_ = {}
    pickCardList_ = {}
    confirmButton_ = nil
    backButton_ = nil
    screen_ = "home"
    bpPicks_ = {}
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
    if mode_ == "online" then return Text.modeButtonOnline end
    if mode_ == "ranked" then return Text.modeButtonRanked end
    if mode_ == "duel" then return Text.modeButtonDuel end
    if mode_ == "brawl" then return Text.modeButtonBrawl end
    return Text.modeButtonSolo
end

---@return string
function Menu.StartText()
    if mode_ == "online" then return Text.startMatchButton end
    if mode_ == "ranked" then return Text.startRankedButton end
    if mode_ == "duel" then return Text.startDuelButton end
    if mode_ == "brawl" then return Text.startBrawlButton end
    return Text.startButton
end

---@return string BP 选角确认按钮文案（随模式变化）
function Menu.ConfirmText()
    return mode_ == "online" and Text.bpConfirmOnline or Text.bpConfirm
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

--- 皮肤档位标签文案：经典款显示「经典 · 免费」，付费款显示档位名（普通/稀有/史诗/传说）
---@param skin table
---@return string
function Menu.SkinTierText(skin)
    if skin == nil then return "" end
    if (skin.price or 0) <= 0 then
        return Text.tierClassic .. "（" .. Text.skinFreeTag .. "）"
    end
    local tier = Settings.SkinTier(skin.tier)
    return tier.name or ""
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
    Menu.RefreshShopSections()
end

--- 角色商店按「已拥有 / 未拥有」分区：把卡片挪到对应 4 列网格并刷新分区标题计数
--- （购买 / 转盘抽到皮肤 / 切换装备后都会经 RefreshShopButtons → RefreshCoins 自动调用）
function Menu.RefreshShopSections()
    if shopCards_ == nil or Menu._ui.shopOwnedGrid == nil or Menu._ui.shopUnownedGrid == nil then return end
    local ownedN, unownedN = 0, 0
    for _, entry in ipairs(shopCards_) do
        local owned = Profile.IsSkinOwned(entry.skinId)
        local target = owned and Menu._ui.shopOwnedGrid or Menu._ui.shopUnownedGrid
        if entry.card ~= nil and entry.card.parent ~= target then
            target:AddChild(entry.card)
        end
        entry.owned = owned
        if owned then ownedN = ownedN + 1 else unownedN = unownedN + 1 end
    end
    if Menu._ui.shopOwnedHeader ~= nil then
        Menu._ui.shopOwnedHeader:SetText(string.format(Text.shopSectionFormat, Text.shopSectionOwned, ownedN))
        Menu._ui.shopOwnedHeader:SetVisible(ownedN > 0)
    end
    if Menu._ui.shopOwnedGrid ~= nil then Menu._ui.shopOwnedGrid:SetVisible(ownedN > 0) end
    if Menu._ui.shopUnownedHeader ~= nil then
        Menu._ui.shopUnownedHeader:SetText(string.format(Text.shopSectionFormat, Text.shopSectionUnowned, unownedN))
        Menu._ui.shopUnownedHeader:SetVisible(unownedN > 0)
    end
    if Menu._ui.shopUnownedGrid ~= nil then Menu._ui.shopUnownedGrid:SetVisible(unownedN > 0) end
end

-- ----------------------------------------------------------------------------
-- 激励视频广告接线（ads.Ads 模块由并行代理按契约提供；这里只做 UI 状态与回调）
-- ----------------------------------------------------------------------------

--- 懒加载 ads.Ads 模块；模块缺失/报错时返回 nil（入口隐藏，不抛错）
---@return table|nil
function Menu._adsModule()
    local state = Menu._ads
    if state.mod == nil then
        local ok, mod = pcall(function() return require("ads.Ads") end)
        if ok and type(mod) == "table" then
            if type(mod.Init) == "function" then pcall(mod.Init) end
            state.mod = mod
        else
            state.mod = false
        end
    end
    return state.mod == false and nil or state.mod
end

--- 广告整体是否可用：配置开关 + 模块 IsEnabled() 双重判断
---@return boolean
function Menu._adsEnabled()
    local mod = Menu._adsModule()
    if mod == nil then return false end
    local cfg = require("config.Ads")
    if cfg.Enabled == false then return false end
    if type(mod.IsEnabled) == "function" and mod.IsEnabled() == false then return false end
    return true
end

--- 今日剩余可看次数（所有广告位合计；跨日刷新由 ads.Ads 内部负责）
---@return integer
function Menu._adsRemaining()
    local mod = Menu._adsModule()
    local cfg = require("config.Ads")
    local limit = tonumber(cfg.DailyLimit) or 10
    if mod and type(mod.Remaining) == "function" then
        local r = tonumber(mod.Remaining())
        if r ~= nil then return math.max(0, math.floor(r)) end
    end
    local used = 0
    if mod and type(mod.Used) == "function" then used = tonumber(mod.Used()) or 0 end
    return math.max(0, limit - used)
end

--- 单个广告位可否观看；返回 can, reason
---@param placement string
---@return boolean, string|nil
function Menu._adsCanWatch(placement)
    local mod = Menu._adsModule()
    if mod == nil then return false, Text.adsUnavailable end
    if type(mod.CanWatch) == "function" then
        local ok, reason = mod.CanWatch(placement)
        return ok == true, reason
    end
    return true, nil
end

--- 广告位按钮文案 / 奖励文案 / 配色 / 数量配置
---@param placement string
---@return table
function Menu._adsEntry(placement)
    local cfg = require("config.Ads")
    local p = cfg.Placement(placement) or {}
    local amount = tonumber(p.amount) or 0
    if placement == "coins" then
        return {
            text = string.format(Text.adsCoinsButton, amount),
            rewardFmt = Text.adsRewardCoinsFormat,
            tone = "gold",
            amount = amount,
        }
    elseif placement == "wheel" then
        return {
            text = Text.adsWheelButton,
            rewardFmt = Text.adsRewardTicketFormat,
            tone = "green",
            amount = amount,
        }
    end
    return {
        text = string.format(Text.adsDiamondButton, amount),
        rewardFmt = Text.adsRewardDiamondsFormat,
        tone = "blue",
        amount = amount,
    }
end

--- 写入商店消息条（皮肤/转盘/广告共用一条提示）
---@param msg string
function Menu._setShopMessage(msg)
    shopMsg_ = msg or ""
    if shopMsgLabel_ then shopMsgLabel_:SetText(shopMsg_) end
end

--- 禁用/恢复广告按钮（与转盘按钮同一套原生点击拦截 + 视觉压暗）
---@param btn table
---@param enabled boolean
function Menu._setAdButtonEnabled(btn, enabled)
    if btn == nil then return end
    if btn.SetProp then
        btn:SetProp("enabled", enabled ~= false)
        btn:SetProp("interactive", enabled ~= false)
        btn:SetProp("pointerEvents", enabled ~= false and "auto" or "none")
        btn:SetProp("opacity", enabled ~= false and 1 or 0.45)
    end
    if btn.SetDisabled then btn:SetDisabled(enabled ~= true) end
end

--- 刷新全部广告入口：可见性 / 播放中禁用 / 次数用尽禁用 / 剩余次数文案
function Menu._refreshAdsEntries()
    local state = Menu._ads
    local enabled = Menu._adsEnabled()
    if state.skinRow then state.skinRow:SetVisible(enabled) end
    if state.wheelRow then state.wheelRow:SetVisible(enabled) end
    if not enabled then return end

    local remaining = Menu._adsRemaining()
    local limit = tonumber((require("config.Ads").DailyLimit)) or 10
    local exhausted = remaining <= 0
    local inFlight = state.inFlight

    for _, btn in ipairs({ state.coinsBtn, state.ticketBtn, state.diamondBtn }) do
        if btn ~= nil then
            if inFlight then
                Menu._setAdButtonEnabled(btn, false)
                btn:SetText(Text.adsPlaying)
            elseif exhausted then
                Menu._setAdButtonEnabled(btn, false)
            else
                Menu._setAdButtonEnabled(btn, true)
            end
        end
    end

    local remainText = exhausted
        and string.format(Text.adsLimitReached, limit)
        or string.format(Text.adsRemainingFormat, remaining, limit)
    if state.remainLabelSkin then state.remainLabelSkin:SetText(remainText) end
    if state.remainLabelWheel then state.remainLabelWheel:SetText(remainText) end
end

--- 安全读取转盘券数量（Profile.WheelTickets 由并行代理落地；缺失按 0 处理）
---@return integer
function Menu._wheelTicketCount()
    local ok, n = pcall(function() return Profile.WheelTickets() end)
    if ok and type(n) == "number" then return math.max(0, math.floor(n)) end
    return 0
end

--- 安全消耗一张转盘券；返回是否扣取成功
---@return boolean
function Menu._consumeTicket()
    local ok, res = pcall(function() return Profile.ConsumeWheelTicket() end)
    return ok and res == true
end

--- 观看激励视频广告：防连点 + 进行中禁用 + 一次性完成状态，成功后刷新余额显示
---@param placement string
function Menu._watchAd(placement)
    local state = Menu._ads
    local mod = Menu._adsModule()
    if mod == nil then
        Menu._setShopMessage(Text.adsUnavailable)
        Menu._refreshAdsEntries()
        return
    end
    if state.inFlight then return end

    local cfg = require("config.Ads")
    local now = os.clock()
    local debounce = tonumber(cfg.Debounce) or 0.6
    if now - state.lastAt < debounce then return end

    local can, reason = Menu._adsCanWatch(placement)
    if not can then
        Menu._setShopMessage((reason and reason ~= "") and reason or Text.adsLimitReached)
        Menu._refreshAdsEntries()
        return
    end

    local entry = Menu._adsEntry(placement)
    state.inFlight = true
    state.lastAt = now
    Menu._refreshAdsEntries()

    local done = false
    local function finishReward(payload)
        if done then return end
        done = true
        state.inFlight = false
        -- 奖励由 ads.Ads 模块内部落账，这里只刷新余额显示与提示文案
        Menu.RefreshCoins()
        local amt = payload and (payload.amount or payload.coins or payload.diamonds or payload.tickets) or entry.amount
        Menu._setShopMessage(string.format(entry.rewardFmt, amt))
        Menu._refreshAdsEntries()
    end
    local function finishFail()
        if done then return end
        done = true
        state.inFlight = false
        Menu._setShopMessage(Text.adsFailed)
        Menu._refreshAdsEntries()
    end

    local accepted = false
    pcall(function()
        accepted = mod.Watch(placement, { onReward = finishReward, onFail = finishFail })
    end)
    if accepted == false then
        finishFail()
    end
end

--- 刷新转盘按钮文案：有券优先显示免费抽券；无券走原有钻石消耗文案
local function RefreshWheelButtons()
    local tickets = Menu._wheelTicketCount()
    if wheelSpinButton_ and wheelSpinButton_.SetText then
        if tickets > 0 then
            wheelSpinButton_:SetText(string.format(Text.adsSpinFreeFormat, tickets))
        else
            wheelSpinButton_:SetText(string.format(Text.shopWheelSpinFormat, Settings.Wheel.Cost))
        end
    end
    if wheelSpin10Button_ and wheelSpin10Button_.SetText then
        wheelSpin10Button_:SetText(string.format(Text.shopWheelSpin10Format, Settings.Wheel.Cost10))
    end
end

--- 刷新金币 / 钻石显示（商店按钮 / 商店面板 / 首页与 BP 徽章 / 皮肤按钮 / 转盘按钮）
function Menu.RefreshCoins()
    coins_ = Profile.GetCoins()
    diamonds_ = Profile.GetDiamonds()
    if coinsLabel_ then
        coinsLabel_:SetText(tostring(coins_))
    end
    if homeCoinsLabel_ then
        homeCoinsLabel_:SetText(tostring(coins_))
    end
    if bpDiamondLabel_ then
        bpDiamondLabel_:SetText(tostring(diamonds_))
    end
    if homeDiamondLabel_ then
        homeDiamondLabel_:SetText(tostring(diamonds_))
    end
    if shopButton_ then
        shopButton_:SetText(string.format(Text.shopButtonFormat, coins_))
    end
    if shopCoinsLabel_ then
        shopCoinsLabel_:SetText(string.format(Text.shopCoinsFormat, coins_))
    end
    if shopDiamondsLabel_ then
        shopDiamondsLabel_:SetText(string.format(Text.shopDiamondsFormat, diamonds_))
    end
    if wheelCostLabel_ then
        wheelCostLabel_:SetText(string.format(Text.shopDiamondsFormat, diamonds_))
    end
    RefreshWheelButtons()
    Menu.RefreshShopButtons()
    Menu._refreshAdsEntries()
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
        Sfx.Play(result == "equipped" and "ui_click" or "ui_error")
    else
        local ok = Profile.BuySkin(skinId)
        if ok then
            Profile.EquipSkin(skinId)
            shopMsg_ = string.format(Text.shopBoughtFormat, skin.name, skin.price)
            result = "bought"
            Sfx.Play("ui_buy")
        else
            local need = math.max(0, skin.price - Profile.GetCoins())
            shopMsg_ = string.format(Text.shopInsufficientFormat, need)
            result = "insufficient"
            Sfx.Play("ui_error")
        end
    end
    shopLastResult_ = result
    if shopMsgLabel_ then shopMsgLabel_:SetText(shopMsg_) end
    Menu.RefreshCoins()
    Menu.RefreshSelection()
    return (result == "bought" or result == "equipped"), result, shopMsg_
end

--- 幸运转盘抽奖（与点击转盘按钮等价；供 UI 与自动化验证调用）
---@param count? integer 1 单抽 / 10 十连
---@return boolean ok
---@return string result "ok"|"insufficient"
---@return string message
--- 转盘是否正在转动（按钮禁用 / 连点拦截）；结果数据在抽奖时已立即落账，仅 UI 表现延后
---@return boolean
function Menu.IsWheelBusy()
    return wheelAnim_ ~= nil
end

--- 计算目标旋转角：把中奖扇区中心转到顶部，且比当前再多转 MinTurns 整圈（旋转角递减，顺时针）
---@param rot number 当前旋转角
---@param targetAngle number 中奖扇区中心角
---@return number
local function WheelTargetRotation(rot, targetAngle)
    local base = -targetAngle
    local turns = Settings.Wheel.MinTurns or 3
    local m = math.floor((rot - 360 * turns - base) / 360)
    return base + 360 * m
end

--- 生成抽奖结果文案：十连给「汇总 + 逐奖列表」；单抽给单个奖品
---@param res table SpinWheel 返回结果
---@return string
local function WheelBuildMessage(res)
    local main = res.prize
    if res.count == 10 then
        local skins, coinsWon, diamondsWon = 0, 0, 0
        for _, r in ipairs(res.results) do
            if r.skinId ~= nil then skins = skins + 1 end
            coinsWon = coinsWon + (r.coins or 0)
            diamondsWon = diamondsWon + (r.diamonds or 0)
        end
        local parts = {}
        for _, r in ipairs(res.results) do parts[#parts + 1] = r.label end
        return string.format(Text.shopWheel10Format, skins, coinsWon, diamondsWon)
            .. "\n" .. table.concat(parts, "、")
    elseif main.kind == "skin" and main.skinId ~= nil then
        return string.format(Text.shopWheelSkinFormat, main.skinName or "?")
    elseif main.kind == "coins" then
        return string.format(Text.shopWheelCoinsFormat, main.coins or 0)
    elseif main.kind == "diamonds" then
        return string.format(Text.shopWheelDiamondsFormat, main.diamonds or 0)
    else
        return main.label or ""
    end
end

--- 转动期间禁用 / 恢复两个抽奖按钮：原生点击拦截 + 视觉压暗
---@param enabled boolean
local function WheelSetButtonsEnabled(enabled)
    for _, btn in ipairs({ wheelSpinButton_, wheelSpin10Button_ }) do
        if btn ~= nil then
            if btn.SetProp then
                btn:SetProp("enabled", enabled ~= false)
                btn:SetProp("interactive", enabled ~= false)
                btn:SetProp("pointerEvents", enabled ~= false and "auto" or "none")
                btn:SetProp("opacity", enabled ~= false and 1 or 0.45)
            end
        end
    end
end

--- 转盘每帧推进：加速 → 匀速 → 减速缓动，停稳后指针回弹并揭晓结果
---@param dt number 秒
function Menu.Update(dt)
    local d = tonumber(dt) or 0
    -- 启动页：入场（淡入+上浮+回弹缩放）→ 停留（轻微呼吸）→ 退场（上移放大淡出，露出主菜单）
    if Menu._ui.splashVisible then
        Menu.UpdateSplash(d)
    end
    local a = wheelAnim_
    if a == nil then return end
    a.t = a.t + d
    local duration = Settings.Wheel.AnimationDuration or 2.6
    local k = a.t / duration
    if k >= 1 then k = 1 end
    local A, B, P1, P2 = 0.2, 0.65, 0.2, 0.75
    local p
    if k <= 0 then
        p = 0
    elseif k >= 1 then
        p = 1
    elseif k <= A then
        local u = k / A
        p = P1 * u * u
    elseif k <= B then
        p = P1 + (k - A) / (B - A) * (P2 - P1)
    else
        local u = (k - B) / (1 - B)
        p = P2 + (1 - P2) * (1 - (1 - u) * (1 - u))
    end
    wheelRot_ = a.from + (a.to - a.from) * p
    if wheelImage_ then wheelImage_:SetProp("rotate", wheelRot_) end
    local wobble = 0
    if k > 0.55 and k < 1 then
        local wobbleDeg = Settings.Wheel.PointerWobble or 6
        local seg = (a.prize and a.prize.segment) or 0
        wobble = math.sin((k - 0.55) / 0.45 * math.pi * (#Settings.Wheel.Prizes + seg))
            * (1 - k) * wobbleDeg
    end
    if wheelPointer_ then wheelPointer_:SetProp("rotate", wobble) end
    if k >= 1 then
        wheelAnim_ = nil
        wheelRot_ = a.to
        if wheelImage_ then wheelImage_:SetProp("rotate", wheelRot_) end
        if wheelPointer_ then wheelPointer_:SetProp("rotate", 0) end
        wheelMsg_ = WheelBuildMessage(a.res)
        Sfx.Play("ui_reward")
        if wheelResultLabel_ then wheelResultLabel_:SetText(wheelMsg_) end
        if shopMsgLabel_ then shopMsgLabel_:SetText(wheelMsg_) end
        WheelSetButtonsEnabled(true)
    end
end

--- 幸运转盘抽奖（与点击转盘按钮等价；供 UI 与自动化验证调用）
---@param count? integer 1 单抽 / 10 十连
---@return boolean ok
---@return string result "ok"|"insufficient"|"busy"
---@return string message
function Menu.SpinWheel(count)
    if wheelAnim_ ~= nil then
        return false, "busy", "转盘转动中"
    end
    -- 单抽有券时优先消耗券（免费抽）；券扣取失败不扣钻石，回退钻石路径也不先扣
    local free = false
    if count == 1 and Menu._wheelTicketCount() > 0 then
        if Menu._consumeTicket() then
            free = true
        end
    end
    local res, reason = Profile.SpinWheel(count, free)
    if res == nil then
        Sfx.Play("ui_error")
        local cost = (count == 10) and Settings.Wheel.Cost10 or Settings.Wheel.Cost
        local need = math.max(0, cost - Profile.GetDiamonds())
        wheelMsg_ = string.format(Text.shopInsufficientDiamondsFormat, need)
        shopLastResult_ = "insufficient_diamonds"
        if wheelResultLabel_ then wheelResultLabel_:SetText(wheelMsg_) end
        Menu.RefreshCoins()
        return false, "insufficient", wheelMsg_
    end
    local main = res.prize
    wheelLastResult_ = res
    shopLastResult_ = "wheel_ok"
    local toRot = WheelTargetRotation(wheelRot_, main.angle or 0)
    Sfx.Play("ui_switch")
    WheelSetButtonsEnabled(false)
    wheelAnimStarts_ = wheelAnimStarts_ + 1
    wheelAnim_ = { t = 0, from = wheelRot_, to = toRot, res = res, prize = main }
    wheelMsg_ = WheelBuildMessage(res)
    Menu.RefreshCoins()
    Menu.RefreshSelection()
    return true, "ok", wheelMsg_
end

--- 切换商店列表（"skins" 皮肤列表 / "wheel" 幸运转盘）
---@param tab string
function Menu.SetShopTab(tab)
    local t = (tab == "wheel") and "wheel" or "skins"
    if shopVisible_ and shopTab_ ~= t then Sfx.Play("ui_switch") end
    shopTab_ = t
    shopMsg_ = ""
    shopLastResult_ = ""
    if shopMsgLabel_ then shopMsgLabel_:SetText("") end
    if shopSkinPage_ then shopSkinPage_:SetVisible(t == "skins") end
    if shopWheelPage_ then shopWheelPage_:SetVisible(t == "wheel") end
    for key, btn in pairs(shopTabButtons_) do
        ApplyToneToButton(btn, key == t and BTN_TONES.gold or BTN_TONES.blue)
    end
    if wheelResultLabel_ then wheelResultLabel_:SetText(wheelMsg_) end
    return shopTab_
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
    return require("config.UiSkin").SmoothButton(tone, props)
end

--- 像素风卡片面板 props
---@param props table?
---@return table
local function CardPanel(props)
    return require("config.UiSkin").CardPanel(props)
end

--- 像素风头像底座 props：直角方块 + 2px 白描边 + 硬投影
---@param props table
---@param boxSize number 底座边长（基准像素）
local function ApplyAvatarBox(props, boxSize)
    return require("config.UiSkin").ApplyAvatarBox(props, boxSize)
end

---@param imagePath string
---@param size integer
---@param bgColor table?
---@return table 带直角底板的头像控件
local function PortraitBox(imagePath, size, bgColor)
    local boxSize = size + 12
    local inner = UI.Panel {
        width = size,
        height = size,
        borderRadius = 0,
        backgroundImage = imagePath,
        backgroundFit = "contain",
    }
    local box = UI.Panel(ApplyAvatarBox({
        width = boxSize,
        height = boxSize,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        children = { inner },
    }, boxSize))
    return box, inner
end

--- 金币徽章（主界面右上角与 BP 标题栏共用外观）：暖黄 flat 填色 + 深金 2px 描边 + 硬投影
---@param label table 显示金币数字的 Label（调用方保留引用以便 RefreshCoins 更新）
---@return table
local function CoinBadge(label)
    local icon = UI.Panel {
        width = 22,
        height = 22,
        backgroundImage = Settings.UI.CoinImage,
        backgroundFit = "contain",
        flexShrink = 0,
    }
    local badge = UI.Panel(require("config.UiSkin").BadgeProps("coin", {
        id = "coinBadge",
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "flex-start",
        gap = 6,
        paddingLeft = 10,
        paddingRight = 10,
        width = 126,
        minWidth = 126,
        height = 40,
        flexShrink = 0,
        children = { icon, label },
    }))
    badge.icon_ = icon
    return badge
end

--- 通用货币徽章（金币暖黄 / 钻石冰蓝；主界面、BP 标题栏、商店共用）
---@param imagePath string
---@param label table
---@param kind string "coin"|"diamond"
---@param props? table 覆盖尺寸
---@return table
local function CurrencyBadge(imagePath, label, kind, props)
    props = props or {}
    local iconSize = props.iconSize or 22
    local w = props.width
    local icon = UI.Panel {
        width = iconSize,
        height = iconSize,
        backgroundImage = imagePath,
        backgroundFit = "contain",
        flexShrink = 0,
    }
    local badge = UI.Panel(require("config.UiSkin").BadgeProps(kind, {
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "flex-start",
        gap = props.gap or 6,
        paddingLeft = props.paddingLeft or 10,
        paddingRight = props.paddingRight or 10,
        width = w,
        minWidth = w,
        height = props.height or 40,
        flexShrink = 0,
        children = { icon, label },
    }))
    badge.icon_ = icon
    return badge
end

--- 钻石徽章（主界面右上角与 BP 标题栏用）
local function DiamondBadge(label)
    return CurrencyBadge(Settings.UI.DiamondImage, label, "diamond", { width = 126, height = 40 })
end

--- 选角卡：头像 + 角色名 + 定位 + 特性（选中金 / 未选蓝，点击即选择角色）
--- 内容拆成 content（可切横向/纵向）与 textCol（名字/定位/特性），由换行网格按视口切换：
--- 大视口竖向立绘卡（王者式英雄格），矮屏横向紧凑卡（头像左、名字/定位右）
---@param id string
---@return table
local function PickCard(id)
    local c = Settings.GetCharacter(id)
    local defaultSkin = Settings.DefaultSkinFor(id)
    local portrait = UI.Panel {
        width = 30,
        height = 30,
        borderRadius = 0,
        backgroundImage = Settings.SkinPortraitPath(defaultSkin.id),
        backgroundFit = "contain",
    }
    local avatarBox = UI.Panel(ApplyAvatarBox({
        width = 42,
        height = 42,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        children = { portrait },
    }, 42))
    local nameLabel = UI.Label {
        text = c.displayName,
        fontSize = 15,
        fontWeight = "bold",
        fontColor = { 255, 255, 255, 255 },
        textAlign = "center",
        whiteSpace = "nowrap",
    }
    local roleLabel = UI.Label {
        text = c.role,
        fontSize = 12,
        fontWeight = "bold",
        fontColor = { 232, 246, 255, 255 },
        textAlign = "center",
        whiteSpace = "nowrap",
    }
    local traitLabel = UI.Label {
        text = c.trait,
        fontSize = 10,
        fontColor = { 220, 240, 255, 255 },
        textAlign = "center",
        whiteSpace = "nowrap",
    }
    local textCol = UI.Panel {
        pointerEvents = "none",
        flexDirection = "column",
        alignItems = "center",
        justifyContent = "center",
        gap = 1,
        children = { nameLabel, roleLabel, traitLabel },
    }
    local content = UI.Panel {
        pointerEvents = "none",
        flexDirection = "column",
        alignItems = "center",
        justifyContent = "center",
        gap = 2,
        children = { avatarBox, textCol },
    }
    local btn = UI.Button(SmoothButton("blue", {
        id = "bpPickCard_" .. id,
        variant = "secondary",
        width = 156,
        height = 124,
        flexGrow = 0,
        flexShrink = 0,
        padding = 4,
        paddingHorizontal = 4,
        alignItems = "center",
        justifyContent = "center",
        onClick = function()
            Sfx.Play("ui_select")
            selected_ = id
            bpPicks_[1] = id
            Menu.RefreshSelection()
        end,
        children = { content },
    }))
    local card = {
        btn = btn, content = content, textCol = textCol,
        avatarBox = avatarBox, portrait = portrait,
        nameLabel = nameLabel, roleLabel = roleLabel, traitLabel = traitLabel,
    }
    charButtons_[id] = btn
    charPortraits_[id] = portrait
    pickCards_[id] = card
    pickCardList_[#pickCardList_ + 1] = card
    return btn
end

--- 选角卡选中态配色：金=当前选择，蓝=未选
---@param card table PickCard 返回的控件集合
---@param isSelected boolean
local function ApplyPickCardTone(card, isSelected)
    if card == nil then return end
    local tone = isSelected and BTN_TONES.gold or BTN_TONES.blue
    require("config.UiSkin").ApplyCardButton(card.btn, isSelected and "gold" or "blue")
    if isSelected then
        card.nameLabel:SetFontColor({ 104, 44, 0, 255 })
        card.roleLabel:SetFontColor({ 132, 66, 4, 255 })
        card.traitLabel:SetFontColor({ 148, 86, 20, 255 })
    else
        card.nameLabel:SetFontColor({ 248, 252, 255, 255 })
        card.roleLabel:SetFontColor({ 188, 222, 255, 255 })
        card.traitLabel:SetFontColor({ 158, 194, 240, 255 })
    end
end

--- BP 席位展示卡（蓝方 1-3 / 红方 4-6）；1 号位是你的席位，顶部悬浮「▼ 你」箭头
---@param index integer 1..6
---@return table
local function SlotCard(index)
    local camp = index <= 3 and "blue" or "red"
    local isYou = (index == 1)
    local portrait = UI.Panel {
        width = 30,
        height = 30,
        borderRadius = 0,
        backgroundImage = Settings.SkinPortraitPath(Settings.DefaultSkinFor("lazi").id),
        backgroundFit = "contain",
    }
    local avatarBox = UI.Panel {
        width = 42,
        height = 42,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        borderRadius = 0,
        borderWidth = 2,
        borderColor = { 255, 255, 255, 255 },
        backgroundColor = PICK_TONES[1].avatarFill,
        boxShadow = {
            { x = 3, y = 3, blur = 0, spread = 0, color = { 18, 74, 182, 170 } },
        },
        children = { portrait },
    }
    local nameLabel = UI.Label {
        text = "",
        fontSize = 15,
        fontWeight = "bold",
        fontColor = { 248, 252, 255, 255 },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    local roleLabel = UI.Label {
        text = "",
        fontSize = 12,
        fontWeight = "bold",
        fontColor = { 184, 214, 250, 255 },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    local slotTile = require("config.UiSkin")
    local card = UI.Panel {
        id = "bpSlot" .. index,
        flexDirection = "row",
        alignItems = "center",
        gap = 7,
        height = 62,
        paddingHorizontal = 8,
        borderRadius = 0,
        backgroundImage = (camp == "blue") and slotTile.TILE_STYLES.blue or slotTile.TILE_STYLES.red,
        backgroundFit = "sliced",
        backgroundSlice = slotTile.TILE_SLICE,
        boxShadow = PICK_TONES[1].shadow,
        children = {
            avatarBox,
            UI.Panel {
                flex = 1,
                minWidth = 0,
                justifyContent = "center",
                pointerEvents = "none",
                children = { nameLabel, roleLabel },
            },
        },
    }
    local slot = {
        index = index, camp = camp, isYou = isYou,
        card = card, avatarBox = avatarBox, portrait = portrait,
        nameLabel = nameLabel, roleLabel = roleLabel,
    }
    if isYou then
        slot.arrow = UI.Panel {
            id = "bpYouArrow",
            position = "absolute",
            top = -29,
            left = 0,
            right = 0,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "none",
            children = {
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "center",
                    paddingHorizontal = 8,
                    height = 28,
                    borderRadius = 0,
                    borderWidth = 2,
                    borderColor = { 176, 92, 0, 255 },
                    backgroundColor = { 255, 180, 32, 255 },
                    boxShadow = {
                        { x = 3, y = 3, blur = 0, spread = 0, color = { 120, 60, 0, 150 } },
                    },
                    children = {
                        UI.Label {
                            text = "▼ " .. Text.bpYou,
                            fontSize = 12,
                            fontWeight = "bold",
                            fontColor = { 104, 44, 0, 255 },
                            textAlign = "center",
                            whiteSpace = "nowrap",
                        },
                    },
                },
            },
        }
        card:AddChild(slot.arrow)
    end
    return slot
end

--- 一方队伍面板：队伍标题 + 3 个席位卡（蓝方在左、红方在右）
---@param camp string "blue"|"red"
---@param titleText string
---@param indices integer[]
---@return table
local function TeamGroup(camp, titleText, indices)
    local isBlue = (camp == "blue")
    local label = UI.Label {
        text = titleText,
        fontSize = 14,
        fontWeight = "bold",
        fontColor = isBlue and { 140, 210, 255, 255 } or { 255, 164, 180, 255 },
        textAlign = "center",
        paddingTop = 6,
        paddingHorizontal = 4,
    }
    local slotContainer = UI.Panel {
        id = "bpSlots_" .. camp,
        flexDirection = "column",
        gap = 6,
        paddingTop = 26,
        alignItems = "stretch",
    }
    for _, idx in ipairs(indices) do
        local slot = SlotCard(idx)
        bpSlots_[idx] = slot
        slotContainer:AddChild(slot.card)
    end
    bpTeamLabels_[camp] = label
    bpSlotGroups_[camp] = slotContainer
    local panel = UI.Panel(require("config.UiSkin").NightCardPanel(isBlue and "blue" or "red", {
        id = "bpTeam_" .. camp,
        width = 172,
        flexGrow = 0,
        flexShrink = 0,
        minWidth = 0,
        justifyContent = "flex-start",
        gap = 6,
        padding = 8,
        children = { label, slotContainer },
    }))
    slotContainer.teamRoot = panel
    return panel
end

--- 刷新 BP 选角界面：双方 6 席角色、已装备皮肤头像、重复选角配色（同角色第 2 次起换色）
local function RefreshBP()
    if #bpSlots_ == 0 then return end
    bpPicks_[1] = selected_
    local occ = {}
    for i = 1, 6 do
        local slot = bpSlots_[i]
        local charId = bpPicks_[i]
        if type(charId) ~= "string" then
            charId = Settings.CharacterOrder[1]
            bpPicks_[i] = charId
        end
        local c = Settings.GetCharacter(charId)
        local n = occ[charId] or 0
        local tone = PickToneFor(charId, n)
        occ[charId] = n + 1
        slot.charId = charId
        slot.toneKey = tone.key
        slot.nameLabel:SetText(c.displayName)
        slot.roleLabel:SetText(c.role)
        slot.nameLabel:SetFontColor({ 248, 252, 255, 255 })
        slot.roleLabel:SetFontColor((slot.camp == "blue") and { 164, 212, 255, 255 } or { 255, 190, 204, 255 })
        slot.card:SetProp("backgroundImage", (slot.camp == "blue") and require("config.UiSkin").TILE_STYLES.blue or require("config.UiSkin").TILE_STYLES.red)
        slot.card:SetProp("backgroundFit", "sliced")
        slot.card:SetProp("backgroundSlice", require("config.UiSkin").TILE_SLICE)
        slot.card:SetProp("boxShadow", tone.shadow)
        slot.card:SetProp("backgroundGradient", nil)
        slot.avatarBox:SetProp("backgroundColor", tone.avatarFill)
        slot.avatarBox:SetProp("backgroundGradient", nil)
        local skinId = Profile.GetEquippedSkinId(charId)
        slot.portrait:SetProp("backgroundImage", Settings.SkinPortraitPath(skinId))
    end
end

--- 刷新主界面玩家信息：当前角色名 / 已装备皮肤头像 / 模式标签（人机 AI 难度或联机）
local function RefreshHomeInfo()
    local c = Settings.GetCharacter(selected_)
    if homeCharLabel_ ~= nil and c ~= nil then
        homeCharLabel_:SetText(string.format(Text.homeCharFormat, c.displayName))
    end
    if homeLevelInfo_ ~= nil then
        local lvl = Profile.GetLevel()
        local exp = Profile.GetExp()
        local need = Profile.GetExpToNext()
        homeLevelInfo_.badge:SetText("Lv." .. tostring(lvl))
        homeLevelInfo_.expLabel:SetText(tostring(exp) .. "/" .. tostring(need))
        local ratio = need > 0 and math.min(1, exp / need) or 0
        homeLevelInfo_.expFill:SetProp("width", string.format("%d%%", math.floor(ratio * 100)))
    end
    local skinImg = Settings.SkinPortraitPath(Profile.GetEquippedSkinId(selected_))
    if homePortrait_ ~= nil then
        homePortrait_:SetProp("backgroundImage", skinImg)
    end
    -- 设置页头像框预览里的头像底图跟随当前角色已装备皮肤
    for _, p in ipairs(Menu._ui.framePreviewPortraits or {}) do
        p:SetProp("backgroundImage", skinImg)
    end
    -- 主界面四个模式按钮：高亮当前模式
    Menu.RefreshHomeModeButtons()
end

--- 供异步回调（云存档拉回等）刷主界面信息
function Menu.RefreshHome()
    RefreshHomeInfo()
end

--- 左上角头像点击：按角色顺序循环切换「已拥有的皮肤头像」，
--- 切到哪个角色就同时把该角色设为当前角色并装备其皮肤（主界面头像/角色名/选角默认同步刷新）
---@return string|nil 切换后的皮肤 id（只有一个可选头像时返回 nil）
function Menu.CycleHomeAvatar()
    local options = {}
    for _, charId in ipairs(Settings.CharacterOrder) do
        for _, skin in ipairs(Settings.SkinsFor(charId)) do
            if Profile.IsSkinOwned(skin.id) then
                options[#options + 1] = { charId = charId, skin = skin }
            end
        end
    end
    if #options <= 1 then return nil end
    local curIdx = 1
    for i, o in ipairs(options) do
        if o.charId == selected_ and Profile.GetEquippedSkinId(selected_) == o.skin.id then
            curIdx = i
            break
        end
    end
    local nextOpt = options[curIdx % #options + 1]
    Sfx.Play("ui_select")
    selected_ = nextOpt.charId
    Profile.EquipSkin(nextOpt.skin.id)
    bpPicks_[1] = selected_
    Menu.RefreshSelection()
    Menu.RefreshShopButtons()
    return nextOpt.skin.id
end

--- 启动页每帧推进：in → hold → out → done；只写样式属性（不改布局）
---@param dt number
function Menu.UpdateSplash(dt)
    local u = Menu._ui
    if not u.splashVisible then return end
    local enter, hold, exit = u.splashEnter, u.splashHold, u.splashExit
    u.splashT = u.splashT + dt
    local t = u.splashT
    local panelA, logoA, scale, ty = 1, 1, 1, 0
    if u.splashPhase == "in" then
        -- 底板先快速压暗；LOGO 淡入 + 自下方上浮 + 轻微回弹放大（easeOutBack）
        panelA = math.min(1, t / 0.18)
        local k = math.min(1, math.max(0, t / enter))
        local e = 1 - (1 - k) ^ 3
        local y = k - 1
        local back = 1 + 2.70158 * y * y * y + 1.70158 * y * y
        logoA = math.min(1, k * 1.9)
        scale = 0.82 + 0.18 * back
        ty = (1 - e) * 26
        if t >= enter then u.splashPhase = "hold" end
    elseif u.splashPhase == "hold" then
        local h = (t - enter) / hold
        if h >= 1 then
            u.splashPhase = "out"
            h = 1
        end
        local pulse = math.sin(math.max(0, math.min(1, h)) * math.pi)
        scale = 1 + 0.025 * pulse
        ty = -2.5 * pulse
    end
    if u.splashPhase == "out" then
        local uu = (t - enter - hold) / exit
        if uu < 0 then uu = 0 end
        if uu >= 1 then
            u.splashPanelOpacity, u.splashLogoOpacity, u.splashLogoScale, u.splashLogoTranslateY = 0, 0, 1, 0
            Menu.HideSplash(true)
            return
        end
        -- 底板缓出淡出露出主菜单；LOGO 加速上移 + 放大 + 先淡出
        panelA = (1 - uu) * (1 - uu)
        logoA = 1 - math.min(1, uu * 1.9)
        scale = 1 + 0.12 * uu
        ty = -24 * uu * uu
    end
    u.splashPanelOpacity, u.splashLogoOpacity, u.splashLogoScale, u.splashLogoTranslateY = panelA, logoA, scale, ty
    if u.splashPanel ~= nil then u.splashPanel:SetProp("opacity", panelA) end
    if u.splashLogo ~= nil then
        u.splashLogo:SetProp("opacity", logoA)
        u.splashLogo:SetProp("scale", scale)
        u.splashLogo:SetProp("translateY", ty)
    end
end

--- 启动页控制：HideSplash() 播退场动画（退场中再调或 HideSplash(true) 立刻关闭）
---@param immediate? boolean
function Menu.HideSplash(immediate)
    local u = Menu._ui
    if not u.splashVisible then return end
    if immediate ~= true and u.splashPhase ~= "out" then
        u.splashPhase = "out"
        u.splashT = u.splashEnter + u.splashHold
        return
    end
    u.splashVisible = false
    u.splashPhase = "done"
    u.splashT = math.max(u.splashT, u.splashDuration)
    if u.splashPanel ~= nil then u.splashPanel:SetVisible(false) end
end

function Menu.ShowSplash()
    local u = Menu._ui
    u.splashT = 0
    u.splashVisible = true
    u.splashPhase = "in"
    u.splashPanelOpacity, u.splashLogoOpacity, u.splashLogoScale, u.splashLogoTranslateY = 0, 0, 0.82, 26
    if u.splashPanel ~= nil then
        u.splashPanel:SetVisible(true)
        u.splashPanel:SetProp("opacity", 0)
    end
    if u.splashLogo ~= nil then
        u.splashLogo:SetProp("opacity", 0)
        u.splashLogo:SetProp("scale", 0.82)
        u.splashLogo:SetProp("translateY", 26)
    end
end

---@return boolean
function Menu.IsSplashVisible()
    return Menu._ui.splashVisible == true
end

---@return table
function Menu.GetSplashState()
    local u = Menu._ui
    local function wprop(w, k, d)
        if w ~= nil and w.props ~= nil and type(w.props[k]) == "number" then return w.props[k] end
        return d
    end
    return {
        visible = u.splashVisible == true,
        elapsed = u.splashT,
        duration = u.splashDuration,
        logoPath = Settings.UI.SplashLogo,
        phase = u.splashPhase,
        enter = u.splashEnter,
        hold = u.splashHold,
        exit = u.splashExit,
        panelVisible = u.splashPanel ~= nil and u.splashPanel.props ~= nil and u.splashPanel.props.visible == true,
        panelOpacity = wprop(u.splashPanel, "opacity", u.splashPanelOpacity),
        logoOpacity = wprop(u.splashLogo, "opacity", u.splashLogoOpacity),
        logoScale = wprop(u.splashLogo, "scale", u.splashLogoScale),
        logoTranslateY = wprop(u.splashLogo, "translateY", u.splashLogoTranslateY),
    }
end

--- 单挑 1v1 只显示双方 1 号位（蓝 1 你 / 红 1 对手），3v3 显示全部 6 席
local function RefreshBPSlotVisibility()
    local duel = (mode_ == "duel")
    for i = 1, 6 do
        local slot = bpSlots_[i]
        if slot ~= nil and slot.card ~= nil and slot.card.SetVisible ~= nil then
            slot.card:SetVisible((not duel) or i == 1 or i == 4)
        end
    end
end

--- 切换 state==0 的子界面（"home" 主界面 / "bp" BP 选角）
---@param name string
local function ApplyScreen(name)
    screen_ = (name == "bp") and "bp" or "home"
    if homePanel_ then homePanel_:SetVisible(screen_ == "home") end
    if bpPanel_ then bpPanel_:SetVisible(screen_ == "bp") end
    local pickScroll = Menu._ui.bpPickScroll
    if screen_ == "bp" then
        RefreshBPSlotVisibility()
        RefreshBP()
        if pickScroll ~= nil then
            -- 仅在可见时启用 flexGrow 填满中间列（隐藏态零高会触发 ScrollView 警告）
            pickScroll:SetProp("flexGrow", 1)
            pickScroll:SetProp("flexBasis", 0)
            if pickScroll.SetScrollDirect ~= nil then pickScroll:SetScrollDirect(0, 0) end
        end
    elseif pickScroll ~= nil then
        pickScroll:SetProp("flexGrow", 0)
        pickScroll:SetProp("flexBasis", 56)
    end
end

--- 随机生成 BP 中队友与对手的选角（可重复；用独立随机源，不消耗对局确定性随机种子）
local function RollBPPicks()
    local order = Settings.CharacterOrder
    bpPicks_[1] = selected_
    for i = 2, 6 do
        bpPicks_[i] = order[math.random(1, #order)]
    end
end

--- 玩法说明正文（首局自动弹出 / 选角页可随时重看；文案在 config/Text.lua）
local HELP_LINES = Text.helpLines

function Menu.Build()
    pickCards_ = {}
    pickCardList_ = {}
    bpSlots_ = {}
    bpSlotGroups_ = {}
    bpTeamLabels_ = {}
    secondaryButtons_ = {}

    local order = Settings.CharacterOrder

    -- ===================== BP 选角界面（只选不Ban） =====================
    -- 中间英雄列表（参考王者）：蓝方席位在左、红方席位在右，中间一列上下滑动选角色
    local pickChildren = {}
    for _, id in ipairs(order) do
        pickChildren[#pickChildren + 1] = PickCard(id)
    end
    bpPickRow_ = UI.Panel {
        id = "bpPickRow",
        width = "100%",
        flexDirection = "row",
        flexWrap = "wrap",
        justifyContent = "center",
        alignItems = "flex-start",
        alignContent = "flex-start",
        gap = 6,
        rowGap = 6,
        children = pickChildren,
    }
    -- 中间角色滚动容器：高度由中间列 flexGrow 填满两侧席位面板的高，内容超出时上下滑动
    local bpPickScroll = UI.ScrollView {
        id = "bpPickScroll",
        width = "100%",
        height = 56,
        minHeight = 56,
        flexShrink = 0,
        scrollY = true,
        scrollX = false,
        showScrollbar = true,
        bounces = true,
        children = { bpPickRow_ },
    }
    Menu._ui.bpPickScroll = bpPickScroll

    local bpPickHeader_ = UI.Panel {
        id = "bpPickHeader",
        flexShrink = 0,
        flexDirection = "column",
        alignItems = "center",
        justifyContent = "center",
        gap = 1,
        paddingHorizontal = 2,
        children = {
            UI.Label {
                text = Text.bpPickTitle,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = { 255, 226, 140, 255 },
                textAlign = "center",
                whiteSpace = "nowrap",
            },
            UI.Label {
                text = Text.bpPickHint,
                fontSize = 10,
                fontWeight = "bold",
                fontColor = { 160, 196, 242, 255 },
                textAlign = "center",
                whiteSpace = "normal",
                maxWidth = "100%",
            },
        },
    }
    -- 中间选角列：标题 + 上下滑动的角色卡网格（2 列，随中间列宽度自适应减为 1 列）
    local bpPickPanel = UI.Panel(require("config.UiSkin").NightCardPanel("blue", {
        id = "bpPickPanel",
        flexGrow = 1,
        flexBasis = 0,
        minWidth = 0,
        flexDirection = "column",
        alignItems = "stretch",
        gap = 4,
        padding = 6,
        children = { bpPickHeader_, bpPickScroll },
    }))
    Menu._ui.bpPickPanel = bpPickPanel

    -- 主体三栏铺满剩余高度：蓝方席位（左） / 角色滑动列表（中，占主要宽度） / 红方席位（右）
    local bpBodyRow = UI.Panel {
        id = "bpBodyRow",
        flexGrow = 1,
        flexBasis = 0,
        minHeight = 0,
        flexDirection = "row",
        alignItems = "stretch",
        gap = 10,
        children = {
            TeamGroup("blue", Text.bpBlueTeam, { 1, 2, 3 }),
            bpPickPanel,
            TeamGroup("red", Text.bpRedTeam, { 4, 5, 6 }),
        },
    }
    Menu._ui.bpBodyRow = bpBodyRow

    -- 底部：返回主界面 / AI 难度 / 模式 / 确认选择（开始对局）
    backButton_ = UI.Button(SmoothButton("blue", {
        id = "bpBackButton",
        text = Text.bpBack,
        variant = "secondary",
        fontSize = 13,
        height = 48,
        paddingHorizontal = 14,
        minWidth = 0,
        onClick = function()
            Menu.BackToHome()
        end,
    }))
    if onDifficulty_ ~= nil then
        difficultyButton_ = UI.Button(SmoothButton("green", {
            text = Menu.DifficultyText(),
            variant = "secondary",
            fontSize = 12,
            height = 48,
            flex = 1,
            minWidth = 0,
            paddingHorizontal = 6,
            onClick = function()
                local dorder = Settings.DifficultyOrder
                local idx = 1
                for i, d in ipairs(dorder) do
                    if d == difficulty_ then idx = i end
                end
                Sfx.Play("ui_select")
                difficulty_ = dorder[(idx % #dorder) + 1]
                if difficultyButton_ then
                    difficultyButton_:SetText(Menu.DifficultyText())
                end
                RefreshHomeInfo()
                if onDifficulty_ then onDifficulty_(difficulty_) end
            end,
        }))
    end
    modeButton_ = UI.Button(SmoothButton("blue", {
        text = Menu.ModeText(),
        variant = "secondary",
        fontSize = 12,
        height = 48,
        flex = 1,
        minWidth = 0,
        paddingHorizontal = 6,
        onClick = function()
            Menu.ToggleMode()
        end,
    }))
    confirmButton_ = UI.Button(SmoothButton("gold", {
        id = "bpConfirmButton",
        text = Menu.ConfirmText(),
        variant = "primary",
        fontSize = 18,
        height = 56,
        flex = 1.5,
        minWidth = 0,
        paddingHorizontal = 8,
        borderWidth = 3,
        onClick = function()
            Menu.ConfirmPick()
        end,
    }))
    local footerChildren = { backButton_ }
    if difficultyButton_ ~= nil then footerChildren[#footerChildren + 1] = difficultyButton_ end
    footerChildren[#footerChildren + 1] = modeButton_
    footerChildren[#footerChildren + 1] = confirmButton_
    -- 底部按钮统一换成雪夜瓦片（与整页像素卡片同套框架：顶部积雪 / 四角铆钉 / 墨线描边）
    local footerSkin = require("config.UiSkin")
    footerSkin.ApplyTileButton(backButton_, "blue")
    if difficultyButton_ ~= nil then footerSkin.ApplyTileButton(difficultyButton_, "green") end
    footerSkin.ApplyTileButton(modeButton_, "blue")
    footerSkin.ApplyTileButton(confirmButton_, "gold")
    local bpFooterRow_ = UI.Panel {
        id = "bpFooter",
        flexShrink = 0,
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        children = footerChildren,
    }

    modeHintLabel_ = UI.Label {
        flexShrink = 0,
        text = Text.soloModeHint,
        fontSize = 12,
        fontColor = { 255, 84, 70, 255 },
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
        visible = false,
    }

    coinsLabel_ = UI.Label {
        text = tostring(Profile.GetCoins()),
        fontSize = 16,
        width = 60,
        height = 26,
        fontWeight = "bold",
        fontColor = BTN_TONES.gold.text,
        textAlign = "left",
    }
    bpCoinBadge_ = CoinBadge(coinsLabel_)
    bpDiamondLabel_ = UI.Label {
        text = tostring(Profile.GetDiamonds()),
        fontSize = 16,
        width = 60,
        height = 26,
        fontWeight = "bold",
        fontColor = { 12, 48, 120, 255 },
        textAlign = "left",
    }
    bpDiamondBadge_ = DiamondBadge(bpDiamondLabel_)
    bpCurrencyRow_ = UI.Panel {
        id = "bpCurrencyRow",
        flexDirection = "row",
        alignItems = "center",
        gap = 6,
        flexShrink = 0,
        children = { bpCoinBadge_, bpDiamondBadge_ },
    }
    bpTagLabel_ = UI.Label {
        text = Text.bpTag,
        fontSize = 11,
        fontWeight = "bold",
        fontColor = { 104, 44, 0, 255 },
        textAlign = "center",
        whiteSpace = "nowrap",
        paddingHorizontal = 10,
        paddingVertical = 3,
        borderRadius = 0,
        backgroundColor = { 255, 204, 70, 255 },
        borderWidth = 2,
        borderColor = { 200, 120, 20, 255 },
    }
    local bpHeader_ = UI.Panel {
        id = "bpHeader",
        flexShrink = 0,
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        gap = 8,
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                flex = 1,
                minWidth = 0,
                children = {
                    UI.Label {
                        text = Text.bpTitle,
                        fontSize = 22,
                        fontWeight = "bold",
                        fontColor = { 236, 244, 255, 255 },
                        textAlign = "left",
                        whiteSpace = "nowrap",
                    },
                    bpTagLabel_,
                },
            },
            bpCurrencyRow_,
        },
    }
    bpCard_ = UI.Panel(require("config.UiSkin").NightCardPanel("night", {
        id = "bpCard",
        width = "100%",
        height = "100%",
        padding = 18,
        gap = 8,
        alignItems = "stretch",
        children = { bpHeader_, bpBodyRow, modeHintLabel_, bpFooterRow_ },
    }))
    -- 选角页铺满全屏的独立界面（参考王者 BP：不露出实时对局，无独立背景图/卡片浮层）
    bpPanel_ = UI.Panel {
        id = "bpPanel",
        visible = false,
        width = "100%",
        height = "100%",
        pointerEvents = "auto",
        backgroundColor = { 10, 18, 44, 255 },
        backgroundImage = Settings.Textures.BackdropPixel,
        backgroundFit = "cover",
        children = { bpCard_ },
    }

    -- ===================== 球球大作战风主界面（实时 AI 演示对局铺满背景，UI 悬浮其上） =====================
    -- 左上角：可点击玩家头像 + 昵称 + 当前角色（球球大作战主界面左上角的玩家信息）
    -- 头像：蓝底像素头像盒内直接放立绘（不再把木质头像框压在立绘上遮挡角色）；
    -- 点击头像循环切换已拥有的皮肤头像（Menu.CycleHomeAvatar），右下角挂「换」字角标提示可点。
    homeLevelInfo_ = homeLevelInfo_ or {}
    homeLevelInfo_.frame = nil
    homePortrait_ = UI.Panel {
        id = "homePortrait",
        width = 38,
        height = 38,
        borderRadius = 0,
        backgroundImage = Settings.SkinPortraitPath(Profile.GetEquippedSkinId(selected_)),
        backgroundFit = "contain",
        pointerEvents = "none",
    }
    local homeAvatarSwap = UI.Panel {
        id = "homeAvatarSwap",
        position = "absolute",
        right = -3,
        bottom = -3,
        width = 20,
        height = 20,
        borderRadius = 0,
        alignItems = "center",
        justifyContent = "center",
        backgroundColor = { 255, 214, 110, 255 },
        borderWidth = 2,
        borderColor = { 10, 22, 66, 255 },
        pointerEvents = "none",
        children = {
            UI.Label {
                text = "换",
                fontSize = 10,
                height = 14,
                fontWeight = "bold",
                fontColor = { 84, 40, 0, 255 },
                textAlign = "center",
                whiteSpace = "nowrap",
                pointerEvents = "none",
            },
        },
    }
    homeAvatarBox_ = UI.Panel(ApplyAvatarBox({
        id = "homeAvatarBox",
        width = 52,
        height = 52,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        allowOverflow = true,
        pointerEvents = "auto",
        onClick = function() Menu.CycleHomeAvatar() end,
        children = { homePortrait_, homeAvatarSwap },
    }, 52))
    homeNameLabel_ = UI.Label {
        id = "homeName",
        text = Text.homeNickname,
        fontSize = 20,
        fontWeight = "bold",
        fontColor = { 255, 255, 255, 255 },
        textStroke = { width = 3, color = { 8, 26, 72, 235 } },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    homeCharLabel_ = UI.Label {
        id = "homeChar",
        text = "",
        fontSize = 12,
        fontWeight = "bold",
        fontColor = { 255, 238, 150, 255 },
        textStroke = { width = 2, color = { 8, 26, 72, 235 } },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    -- 等级徽章 + 经验条（本地留存，不发联机同步字段）
    homeLevelInfo_ = homeLevelInfo_ or {}
    local levelBadge = UI.Label {
        id = "homeLevelBadge",
        text = "",
        fontSize = 13,
        fontWeight = "bold",
        fontColor = { 255, 246, 200, 255 },
        textStroke = { width = 2, color = { 8, 26, 72, 235 } },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    local expFill = UI.Panel {
        height = "100%",
        backgroundColor = { 255, 170, 40, 255 },
        borderRadius = 0,
    }
    local expBar = UI.Panel {
        width = 110,
        height = 8,
        borderRadius = 0,
        borderWidth = 2,
        borderColor = { 255, 255, 255, 220 },
        backgroundColor = { 18, 40, 88, 220 },
        children = { expFill },
    }
    local expLabel = UI.Label {
        id = "homeExpLabel",
        text = "",
        fontSize = 10,
        fontColor = { 232, 244, 255, 255 },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    local levelColumn = UI.Panel {
        flexDirection = "column",
        alignItems = "flex-start",
        justifyContent = "center",
        gap = 3,
        flexShrink = 1,
        minWidth = 0,
        pointerEvents = "none",
        children = { levelBadge, expBar, expLabel },
    }
    homeLevelInfo_.badge = levelBadge
    homeLevelInfo_.expBar = expBar
    homeLevelInfo_.expFill = expFill
    homeLevelInfo_.expLabel = expLabel
    homeLevelInfo_.column = levelColumn
    homeCoinsLabel_ = UI.Label {
        text = tostring(Profile.GetCoins()),
        fontSize = 16,
        width = 60,
        height = 26,
        fontWeight = "bold",
        fontColor = BTN_TONES.gold.text,
        textAlign = "left",
    }
    homeDiamondLabel_ = UI.Label {
        text = tostring(Profile.GetDiamonds()),
        fontSize = 16,
        width = 60,
        height = 26,
        fontWeight = "bold",
        fontColor = { 12, 48, 120, 255 },
        textAlign = "left",
    }
    homeCoinBadge_ = CoinBadge(homeCoinsLabel_)
    homeDiamondBadge_ = DiamondBadge(homeDiamondLabel_)
    homeCurrencyRow_ = UI.Panel {
        id = "homeCurrencyRow",
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        flexShrink = 0,
        pointerEvents = "none",
        children = { homeCoinBadge_, homeDiamondBadge_ },
    }
    local homeTopBar_ = UI.Panel {
        id = "homeTopBar",
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        gap = 10,
        width = "100%",
        pointerEvents = "box-none",
        children = {
            UI.Panel {
                id = "homeProfile",
                flexDirection = "row",
                alignItems = "center",
                gap = 10,
                flexShrink = 1,
                minWidth = 0,
                pointerEvents = "box-none",
                children = {
                    homeAvatarBox_,
                    UI.Panel {
                        justifyContent = "center",
                        flexShrink = 1,
                        minWidth = 0,
                        pointerEvents = "none",
                        children = { homeNameLabel_, homeCharLabel_ },
                    },
                    homeLevelInfo_.column,
                },
            },
            homeCurrencyRow_,
        },
    }

    -- 中央主卡：四个模式按钮从上到下：乱斗 / 单挑 / AI 对战 / 排位赛（点击进入对应模式）
    homeLogo_ = nil
    Menu._ui.homeControlsLabel = nil
    Menu._ui.homeLogo = UI.Panel {
        id = "homeLogo",
        width = 336,
        maxWidth = "100%",
        height = 156,
        backgroundImage = Settings.UI.LogoTitle,
        backgroundFit = "contain",
        pointerEvents = "none",
    }
    Menu._ui.homeModeTitle = UI.Label {
        id = "homeModeTitle",
        text = Text.homeModeTitle,
        fontSize = 14,
        fontWeight = "bold",
        fontColor = { 160, 196, 242, 255 },
        textAlign = "center",
        whiteSpace = "nowrap",
    }
    Menu._ui.homeModeButtons = {}
    for _, def in ipairs({
        { id = "brawl",  text = Text.homeModeBtnBrawl,  tone = "purple" },
        { id = "duel",   text = Text.homeModeBtnDuel,   tone = "green" },
        { id = "solo",   text = Text.homeModeBtnSolo,   tone = "blue" },
        { id = "ranked", text = Text.homeModeBtnRanked, tone = "gold" },
    }) do
        local btn = UI.Button(SmoothButton(def.tone, {
            id = "homeModeButton_" .. def.id,
            text = def.text,
            fontSize = 22,
            height = 54,
            width = "86%",
            maxWidth = 340,
            onClick = function()
                Menu.ClickHomeMode(def.id)
            end,
        }))
        Menu._ui.homeModeButtons[#Menu._ui.homeModeButtons + 1] = {
            id = def.id, text = def.text, tone = def.tone, btn = btn,
        }
    end
    local homeModeBtnChildren = { Menu._ui.homeLogo, Menu._ui.homeModeTitle }
    for _, item in ipairs(Menu._ui.homeModeButtons) do
        homeModeBtnChildren[#homeModeBtnChildren + 1] = item.btn
    end
    -- 服内 4 位房入口默认收起：跨进程邀请统一走平台原生好友房（lobby_runtime）；
    -- 面板本身保留给专属好友服的赛前准备界面使用。
    if Menu._ui.fr ~= nil and Menu._ui.fr.callbacks ~= nil and Menu._ui.fr.homeEntry then
        Menu._ui.friendRoomEntryButton = UI.Button(SmoothButton("gold", {
            id = "homeFriendRoomButton",
            text = Text.homeModeBtnFriend,
            fontSize = 18,
            height = 44,
            width = "86%",
            maxWidth = 340,
            onClick = function()
                Menu.ToggleFriendRoom()
            end,
        }))
        homeModeBtnChildren[#homeModeBtnChildren + 1] = Menu._ui.friendRoomEntryButton
    else
        Menu._ui.friendRoomEntryButton = nil
    end
    homeCard_ = UI.Panel(require("config.UiSkin").NightCardPanel("night", {
        id = "homeCard",
        width = "86%",
        maxWidth = 440,
        paddingVertical = 22,
        paddingHorizontal = 24,
        gap = 12,
        alignItems = "center",
        children = homeModeBtnChildren,
    }))
    local homeCenter_ = UI.Panel {
        id = "homeCenter",
        flex = 1,
        width = "100%",
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "box-none",
        children = { homeCard_ },
    }

    -- 底部悬浮快捷坞：玩法说明 / 商店（魔法屋位）/ 排行榜 / 设置 / 退出
    helpButton_ = UI.Button(SmoothButton("purple", {
        text = Text.helpButton,
        variant = "secondary",
        fontSize = 13,
        height = 44,
        paddingHorizontal = 16,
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
        paddingHorizontal = 16,
        onClick = function()
            Menu.ShowShop()
        end,
    }))
    settingsButton_ = UI.Button(SmoothButton("blue", {
        text = SettingsButtonText(),
        variant = "secondary",
        fontSize = 13,
        height = 44,
        paddingHorizontal = 16,
        onClick = function()
            Menu.ShowSettings()
        end,
    }))
    exitButton_ = UI.Button(SmoothButton("red", {
        text = Text.menuExitButton,
        variant = "secondary",
        fontSize = 13,
        height = 44,
        paddingHorizontal = 16,
        onClick = function()
            Menu.ShowExitConfirm()
        end,
    }))
    -- 排行榜入口：只打开全服天梯榜，不再改动当前对战模式（主按钮始终是直接可玩的 AI 对战）
    rankButton_ = UI.Button(SmoothButton("purple", {
        id = "homeBoardButton",
        text = Text.leaderboardButton,
        variant = "secondary",
        fontSize = 13,
        height = 44,
        paddingHorizontal = 16,
        onClick = function()
            Menu.ShowLeaderboard()
        end,
    }))
    secondaryButtons_ = { helpButton_, shopButton_, rankButton_, settingsButton_, exitButton_ }
    actionRow_ = UI.Panel {
        id = "actionRow",
        flexDirection = "row",
        gap = 8,
        alignItems = "center",
        justifyContent = "center",
        padding = 7,
        borderRadius = 0,
        backgroundColor = { 8, 24, 64, 112 },
        borderWidth = 2,
        borderColor = { 255, 255, 255, 70 },
        boxShadow = {
            { x = 4, y = 4, blur = 0, spread = 0, color = { 2, 10, 36, 140 } },
        },
        children = secondaryButtons_,
    }
    homePanel_ = UI.Panel {
        id = "homePanel",
        width = "100%",
        height = "100%",
        flexDirection = "column",
        justifyContent = "space-between",
        alignItems = "center",
        paddingTop = 12,
        paddingBottom = 14,
        paddingLeft = 16,
        paddingRight = 16,
        pointerEvents = "box-none",
        children = { homeTopBar_, homeCenter_, actionRow_ },
    }

    selectPanel_ = UI.Panel {
        id = "selectPanel",
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        -- 透明底：主界面 / BP 悬浮在实时 AI 演示对局（View 全屏绘制）之上；
        -- 只叠一层极淡的深蓝渐变暗角压住高光，战斗画面完整可见
        backgroundGradient = { direction = "to-bottom",
            from = { 4, 12, 34, 72 }, to = { 4, 12, 34, 24 } },
        pointerEvents = "auto",
        children = { homePanel_, bpPanel_ },
    }

    -- 对局中右上角暂停按钮（触屏可用，键鼠也可按 P / Esc；联机模式不显示）
    pauseButton_ = UI.Button(SmoothButton("gold", {
        id = "pauseButton",
        text = Text.pauseButton,
        variant = "secondary",
        fontSize = 16,
        height = 48,
        paddingHorizontal = 18,
        borderWidth = 2,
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
        height = 44,
        value = not muted_,
        onChange = function(_, value)
            muted_ = not (value == true)
            Sfx.Play("ui_toggle")
            if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
            RefreshSettingsButton()
            if onToggleMute_ then onToggleMute_(muted_) end
        end,
    }
    musicToggle_ = UI.Toggle {
        label = Text.musicLabel,
        labelTextColor = BROWN_DARK,
        height = 44,
        value = musicOn_,
        onChange = function(_, value)
            musicOn_ = value == true
            Sfx.Play("ui_toggle")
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
                    UI.Label {
                        text = "头像框（点击切换）",
                        fontSize = 13,
                        fontWeight = "bold",
                        fontColor = BROWN_TEXT,
                        textAlign = "left",
                    },
    UI.Panel {
        flexDirection = "row",
        flexWrap = "wrap",
        allowOverflow = true,
        gap = 8,
        justifyContent = "center",
        alignItems = "flex-start",
        children = (function()
            local items = {}
            homeLevelInfo_ = homeLevelInfo_ or {}
            homeLevelInfo_.frameButtons = {}
            homeLevelInfo_.frameLabels = {}
            Menu._ui.framePreviewPortraits = {}
            Menu._ui.frameLabels = {}
            local equipped = Profile.GetEquippedFrame()
            local skinImg = Settings.SkinPortraitPath(Profile.GetEquippedSkinId(selected_))
            for _, f in ipairs(Settings.AvatarFrames) do
                local portrait = UI.Panel {
                    width = 40,
                    height = 40,
                    borderRadius = 0,
                    backgroundImage = skinImg,
                    backgroundFit = "contain",
                    pointerEvents = "none",
                }
                Menu._ui.framePreviewPortraits[#Menu._ui.framePreviewPortraits + 1] = portrait
                local frameOverlay = UI.Panel {
                    position = "absolute",
                    left = 0,
                    top = 0,
                    width = "100%",
                    height = "100%",
                    borderRadius = 0,
                    backgroundImage = f.path,
                    backgroundFit = "contain",
                    pointerEvents = "none",
                }
                local avatarBox = UI.Panel(ApplyAvatarBox({
                    width = 50,
                    height = 50,
                    borderRadius = 0,
                    alignItems = "center",
                    justifyContent = "center",
                    children = { portrait, frameOverlay },
                }, 50))
                local selected = f.id == equipped
                local btn = UI.Panel {
                    id = "frameButton_" .. f.id,
                    width = 60,
                    height = 60,
                    borderRadius = 0,
                    padding = 3,
                    borderWidth = 2,
                    borderColor = selected and { 255, 224, 120, 255 } or { 70, 110, 180, 200 },
                    alignItems = "center",
                    justifyContent = "center",
                    boxShadow = {
                        { x = 2, y = 2, blur = 0, spread = 0, color = { 8, 14, 40, 150 } },
                    },
                    pointerEvents = "auto",
                    onClick = function()
                        Menu.EquipFrame(f.id)
                    end,
                    children = { avatarBox },
                }
                local nameLabel = UI.Label {
                    text = f.name,
                    fontSize = 10,
                    fontWeight = "bold",
                    fontColor = selected and { 150, 78, 10, 255 } or BROWN_SOFT,
                    textAlign = "center",
                    whiteSpace = "nowrap",
                    width = 60,
                }
                homeLevelInfo_.frameButtons[f.id] = btn
                homeLevelInfo_.frameLabels[f.id] = nameLabel
                Menu._ui.frameLabels[f.id] = nameLabel
                items[#items + 1] = UI.Panel {
                    flexDirection = "column",
                    alignItems = "center",
                    gap = 2,
                    children = { btn, nameLabel },
                }
            end
            return items
        end)(),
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
                        lineHeight = 1.45,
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

    -- 玩法说明 / 首次引导：目标 + 平台专属操作插画（桌面=像素键帽/鼠标，移动端=虚拟摇杆/按钮）+ 技巧
    helpLineLabels_ = {}
    helpTitleLabel_ = UI.Label {
        text = Text.helpTitle,
        fontSize = 28,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
    }
    -- 单个操作插画项：上方像素插画（居中在等高 artBox 内保持各列说明对齐）+ 下方说明文字
    -- 说明文字必须给显式列宽（capW）：只写 maxWidth 时多行 Label 会自行撑宽/压窄父列，
    -- 结果把一句话折成每行几个字；固定列宽后按列宽自然换行（鼠标说明固定两行）。
    local function HelpControlItem(img, w, h, caption, boxH, capW)
        capW = capW or 168
        local art = UI.Panel {
            width = w,
            height = h,
            backgroundImage = img,
            backgroundFit = "contain",
            pointerEvents = "none",
            flexShrink = 0,
        }
        local artBox = UI.Panel {
            width = w,
            height = boxH,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "none",
            flexShrink = 0,
            children = { art },
        }
        local cap = UI.Label {
            text = caption,
            fontSize = 14,
            fontWeight = "bold",
            fontColor = BROWN_TEXT,
            textAlign = "center",
            whiteSpace = "normal",
            lineHeight = 1.3,
            width = capW,
            maxWidth = capW,
        }
        local col = UI.Panel {
            width = capW,
            flexDirection = "column",
            alignItems = "center",
            gap = 4,
            flexShrink = 0,
            pointerEvents = "none",
            children = { artBox, cap },
        }
        return col, cap, art
    end
    local helpArtBoxH = 84
    local helpCapW = 200
    local helpCapWMobile = 176
    local helpDesktopSpec = {
        { img = "image/ui/controls/keys_wasd.png", w = 129, h = 84, cap = Text.helpDesktopMove },
        { img = "image/ui/controls/key_space.png", w = 129, h = 39, cap = Text.helpDesktopJump },
        { img = "image/ui/controls/mouse.png", w = 66, h = 84, cap = Text.helpDesktopAttack },
    }
    local helpMobileSpec = {
        { img = "image/ui/controls/stick_move.png", w = 84, h = 84, cap = Text.helpMobileMove },
        { img = "image/ui/controls/stick_aim.png", w = 84, h = 84, cap = Text.helpMobileAim },
        { img = "image/ui/controls/btn_jump.png", w = 54, h = 54, cap = Text.helpMobileJump },
        { img = "image/ui/controls/btn_throw.png", w = 54, h = 54, cap = Text.helpMobileAttack },
    }
    local helpDesktopCols, helpMobileCols = {}, {}
    local helpDesktopItems, helpMobileItems, helpCaptionLabels = {}, {}, {}
    for _, it in ipairs(helpDesktopSpec) do
        local col, cap, art = HelpControlItem(it.img, it.w, it.h, it.cap, helpArtBoxH, helpCapW)
        helpDesktopCols[#helpDesktopCols + 1] = col
        helpDesktopItems[#helpDesktopItems + 1] = { img = it.img, cap = it.cap, art = art, label = cap }
        helpCaptionLabels[#helpCaptionLabels + 1] = cap
    end
    for _, it in ipairs(helpMobileSpec) do
        local col, cap, art = HelpControlItem(it.img, it.w, it.h, it.cap, helpArtBoxH, helpCapWMobile)
        helpMobileCols[#helpMobileCols + 1] = col
        helpMobileItems[#helpMobileItems + 1] = { img = it.img, cap = it.cap, art = art, label = cap }
        helpCaptionLabels[#helpCaptionLabels + 1] = cap
    end
    local helpDesktopRow = UI.Panel {
        id = "helpControlsDesktop",
        flexDirection = "row",
        justifyContent = "space-evenly",
        alignItems = "flex-start",
        gap = 8,
        width = "100%",
        children = helpDesktopCols,
    }
    local helpMobileRow = UI.Panel {
        id = "helpControlsMobile",
        visible = false,
        flexDirection = "row",
        justifyContent = "space-evenly",
        alignItems = "flex-start",
        gap = 4,
        width = "100%",
        children = helpMobileCols,
    }
    local helpHeadingLabel = UI.Label {
        text = Text.helpControlsHeading,
        fontSize = 14,
        fontWeight = "bold",
        fontColor = BROWN_SOFT,
        textAlign = "left",
        width = "100%",
    }
    local helpControlsBox = UI.Panel {
        id = "helpControlsBox",
        width = "100%",
        flexDirection = "column",
        gap = 6,
        paddingVertical = 8,
        paddingHorizontal = 6,
        backgroundColor = { 214, 232, 255, 255 },
        borderColor = { 96, 132, 200, 255 },
        borderWidth = 2,
        borderRadius = 0,
        children = { helpDesktopRow, helpMobileRow },
    }
    Menu._ui.helpDesktopRow = helpDesktopRow
    Menu._ui.helpMobileRow = helpMobileRow
    Menu._ui.helpControlsBox = helpControlsBox
    Menu._ui.helpDesktopItems = helpDesktopItems
    Menu._ui.helpMobileItems = helpMobileItems
    Menu._ui.helpHeadingLabel = helpHeadingLabel
    Menu._ui.helpCaptionLabels = helpCaptionLabels
    local helpGoalLabel = UI.Label {
        id = "helpGoalLabel",
        text = Text.helpPageGoal,
        fontSize = 16,
        fontColor = BROWN_TEXT,
        textAlign = "left",
        whiteSpace = "normal",
        lineHeight = 1.45,
        width = "100%",
    }
    helpLineLabels_[#helpLineLabels_ + 1] = helpGoalLabel
    -- 上方目标/抢帽/入库拆成分页（翻页看，不再一次性堆满文字）
    local helpPageTitleLabel = UI.Label {
        id = "helpPageTitleLabel",
        text = Text.helpPageTitleGoal,
        fontSize = 14,
        fontWeight = "bold",
        fontColor = BROWN_SOFT,
        textAlign = "left",
    }
    local helpPageIndicatorLabel = UI.Label {
        id = "helpPageIndicatorLabel",
        text = string.format(Text.helpPageFormat, 1, 3),
        fontSize = 13,
        fontWeight = "bold",
        fontColor = BROWN_SOFT,
        textAlign = "right",
    }
    local helpPageHeaderRow = UI.Panel {
        id = "helpPageHeaderRow",
        flexDirection = "row",
        justifyContent = "space-between",
        alignItems = "center",
        width = "100%",
        gap = 8,
        children = { helpPageTitleLabel, helpPageIndicatorLabel },
    }
    local helpPageBox = UI.Panel {
        id = "helpPageBox",
        width = "100%",
        flexDirection = "column",
        gap = 4,
        paddingVertical = 10,
        paddingHorizontal = 14,
        backgroundColor = { 255, 249, 226, 255 },
        borderColor = { 206, 174, 100, 255 },
        borderWidth = 2,
        borderRadius = 0,
        children = { helpPageHeaderRow, helpGoalLabel },
    }
    Menu._ui.helpGoalLabel = helpGoalLabel
    Menu._ui.helpPageTitleLabel = helpPageTitleLabel
    Menu._ui.helpPageIndicatorLabel = helpPageIndicatorLabel
    Menu._ui.helpPages = {
        { title = Text.helpPageTitleGoal, text = Text.helpPageGoal },
        { title = Text.helpPageTitleSteal, text = Text.helpPageSteal },
        { title = Text.helpPageTitleHome, text = Text.helpPageHome },
    }
    -- 翻页按钮：上一页（第 1 页隐藏）/ 下一页（最后一页变成绿色「新手教程」直接进新手关卡）
    Menu._ui.helpPrevButton = UI.Button(SmoothButton("blue", {
        id = "helpPrevButton",
        text = Text.helpPrev,
        variant = "secondary",
        fontSize = 15,
        height = 42,
        flex = 1,
        onClick = function()
            Menu.HelpPrevPage()
        end,
    }))
    Menu._ui.helpNextButton = UI.Button(SmoothButton("green", {
        id = "helpNextButton",
        text = Text.helpNext,
        variant = "primary",
        fontSize = 15,
        height = 42,
        flex = 1,
        onClick = function()
            Menu.HelpNextPage()
        end,
    }))
    local helpPageNavRow = UI.Panel {
        id = "helpPageNavRow",
        flexDirection = "row",
        gap = 10,
        alignItems = "center",
        justifyContent = "center",
        width = "100%",
        children = { Menu._ui.helpPrevButton, Menu._ui.helpNextButton },
    }
    local helpChildren = { helpTitleLabel_, helpPageBox, helpPageNavRow, helpHeadingLabel, helpControlsBox }
    -- 主按钮：知道了（关闭面板，照常选角开局）
    helpOkButton_ = UI.Button(SmoothButton("blue", {
        id = "helpOkButton",
        text = Text.gotIt,
        variant = "secondary",
        fontSize = 16,
        height = 48,
        flex = 1,
        marginTop = 4,
        onClick = function()
            Menu.HideHelp()
        end,
    }))
    local helpButtonRow = UI.Panel {
        id = "helpButtonRow",
        flexDirection = "row",
        gap = 10,
        alignItems = "center",
        justifyContent = "center",
        width = "100%",
        marginTop = 2,
        children = { helpOkButton_ },
    }
    Menu._ui.helpButtonRow = helpButtonRow
    helpChildren[#helpChildren + 1] = helpButtonRow
    helpCard_ = UI.Panel(CardPanel {
        width = "94%",
        maxWidth = 780,
        padding = 24,
        gap = 10,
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
    for i = 1, math.max(#Text.modeHelpLinesSolo, #Text.modeHelpLinesOnline,
        #(Text.modeHelpLinesRanked or {})) do
        local lbl = UI.Label {
            text = modeLines[i] or "",
            fontSize = 13,
            fontColor = BROWN_TEXT,
            textAlign = "left",
            whiteSpace = "normal",
            lineHeight = 1.45,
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
        lineHeight = 1.45,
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

    -- 商店面板：标题 + 金币/钻石 + 关闭；下方切换列表（皮肤商店大卡滑动列表 / 幸运转盘）
    shopCoinsLabel_ = UI.Label {
        text = string.format(Text.shopCoinsFormat, Profile.GetCoins()),
        fontSize = 16,
        height = 28,
        fontWeight = "bold",
        fontColor = { 104, 44, 0, 255 },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    shopDiamondsLabel_ = UI.Label {
        text = string.format(Text.shopDiamondsFormat, Profile.GetDiamonds()),
        fontSize = 16,
        height = 28,
        fontWeight = "bold",
        fontColor = { 12, 48, 120, 255 },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    shopCoinIcon_ = UI.Panel {
        width = 24, height = 24,
        backgroundImage = Settings.UI.CoinImage,
        backgroundFit = "contain",
        flexShrink = 0,
    }
    shopDiamondIcon_ = UI.Panel {
        width = 24, height = 24,
        backgroundImage = Settings.UI.DiamondImage,
        backgroundFit = "contain",
        flexShrink = 0,
    }
    local shopCoinPill = UI.Panel(require("config.UiSkin").BadgeProps("coin", {
        id = "shopCoinPill",
        allowOverflow = true,
        flexDirection = "row", alignItems = "center", gap = 6,
        paddingHorizontal = 12, height = 40,
        children = { shopCoinIcon_, shopCoinsLabel_ },
    }))
    local shopDiamondPill = UI.Panel(require("config.UiSkin").BadgeProps("diamond", {
        id = "shopDiamondPill",
        allowOverflow = true,
        flexDirection = "row", alignItems = "center", gap = 6,
        paddingHorizontal = 12, height = 40,
        children = { shopDiamondIcon_, shopDiamondsLabel_ },
    }))
    shopCoinPill_ = shopCoinPill
    shopDiamondPill_ = shopDiamondPill
    shopMsgLabel_ = UI.Label {
        text = "",
        fontSize = 13,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
    }
    shopTitleLabel_ = UI.Label {
        text = Text.shopTitle,
        fontSize = 28,
        fontWeight = "bold",
        fontColor = { 172, 30, 52, 255 },
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    shopCloseButton_ = UI.Button(SmoothButton("blue", {
        id = "shopCloseButton",
        text = Text.shopClose,
        variant = "primary",
        fontSize = 18,
        width = 120,
        height = 48,
        paddingHorizontal = 12,
        onClick = function()
            Menu.HideShop()
        end,
    }))
    shopHeader_ = UI.Panel {
        id = "shopHeader",
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        gap = 8,
        width = "100%",
        children = {
            shopTitleLabel_,
            UI.Panel { flex = 1, minWidth = 0, pointerEvents = "none" },
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 8, flexShrink = 0,
                children = { shopCoinPill, shopDiamondPill },
            },
            shopCloseButton_,
        },
    }

    -- 列表切换标签：皮肤商店 / 幸运转盘
    shopTabButtons_ = {}
    local shopTabSkins = UI.Button(SmoothButton("gold", {
        id = "shopTabSkins",
        text = Text.shopTabSkins,
        variant = "secondary",
        fontSize = 18,
        height = 52,
        flex = 1,
        minWidth = 0,
        borderWidth = 3,
        onClick = function() Menu.SetShopTab("skins") end,
    }))
    local shopTabWheel = UI.Button(SmoothButton("blue", {
        id = "shopTabWheel",
        text = Text.shopTabWheel,
        variant = "secondary",
        fontSize = 18,
        height = 52,
        flex = 1,
        minWidth = 0,
        borderWidth = 3,
        onClick = function() Menu.SetShopTab("wheel") end,
    }))
    shopTabButtons_.skins = shopTabSkins
    shopTabButtons_.wheel = shopTabWheel
    shopTabRow_ = UI.Panel {
        id = "shopTabRow",
        flexDirection = "row",
        alignItems = "center",
        gap = 10,
        width = "100%",
        children = { shopTabSkins, shopTabWheel },
    }

    -- 角色商店皮肤列表：可上下滑动的 4 列卡片网格（每张卡 = 名字 + 角色/档位 + 大立绘 + 按钮），
    -- 分为「已拥有」「未拥有」两个分区；每屏以 4 列 × 2 行展示
    shopCards_ = {}
    skinButtons_ = {}
    skinPortraits_ = {}
    skinPortraitInners_ = {}
    for _, charId in ipairs(Settings.CharacterOrder) do
        local c = Settings.GetCharacter(charId)
        for _, skin in ipairs(Settings.SkinsFor(charId)) do
            local box, inner = PortraitBox(Settings.SkinPortraitPath(skin.id), 120)
            skinPortraits_[skin.id] = box
            skinPortraitInners_[skin.id] = inner
            local nameLabel = UI.Label {
                text = skin.name,
                fontSize = 18,
                fontWeight = "bold",
                fontColor = BROWN_DARK,
                textAlign = "center",
                whiteSpace = "nowrap",
            }
            local roleLabel = UI.Label {
                text = c.displayName .. " " .. c.role,
                fontSize = 11,
                fontWeight = "bold",
                fontColor = BROWN_SOFT,
                textAlign = "center",
                whiteSpace = "nowrap",
            }
            local tierLabel = UI.Label {
                text = Menu.SkinTierText(skin),
                fontSize = 11,
                fontWeight = "bold",
                fontColor = BROWN_SOFT,
                textAlign = "center",
                whiteSpace = "nowrap",
            }
            local btn = UI.Button(SmoothButton("blue", {
                text = SkinButtonText(skin),
                variant = "secondary",
                fontSize = 16,
                height = 50,
                paddingHorizontal = 8,
                borderWidth = 3,
                onClick = function()
                    Menu.SkinAction(skin.id)
                end,
            }))
            skinButtons_[skin.id] = btn
            local card = UI.Panel(CardPanel {
                id = "shopCard_" .. skin.id,
                padding = 10,
                gap = 6,
                alignItems = "center",
                children = {
                    nameLabel,
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "center",
                        gap = 5,
                        flexShrink = 0,
                        pointerEvents = "none",
                        children = { roleLabel, tierLabel },
                    },
                    box,
                    btn,
                },
            })
            local entry = {
                skinId = skin.id, charId = charId, skin = skin,
                card = card, nameLabel = nameLabel, roleLabel = roleLabel,
                tierLabel = tierLabel,
                box = box, inner = inner, btn = btn,
            }
            shopCards_[#shopCards_ + 1] = entry
        end
    end

    Menu._ui.shopOwnedHeader = UI.Label {
        id = "shopOwnedHeader",
        text = string.format(Text.shopSectionFormat, Text.shopSectionOwned, 0),
        fontSize = 16,
        height = 26,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    Menu._ui.shopUnownedHeader = UI.Label {
        id = "shopUnownedHeader",
        text = string.format(Text.shopSectionFormat, Text.shopSectionUnowned, 0),
        fontSize = 16,
        height = 26,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "left",
        whiteSpace = "nowrap",
    }
    local function MakeSectionGrid(id)
        return UI.Panel {
            id = id,
            width = "100%",
            flexDirection = "row",
            flexWrap = "wrap",
            allowOverflow = true,
            justifyContent = "center",
            alignItems = "flex-start",
            gap = 12,
            rowGap = 12,
            children = {},
        }
    end
    Menu._ui.shopOwnedGrid = MakeSectionGrid("shopOwnedGrid")
    Menu._ui.shopUnownedGrid = MakeSectionGrid("shopUnownedGrid")
    shopGrid_ = UI.Panel {
        id = "shopGrid",
        width = "100%",
        flexDirection = "column",
        alignItems = "stretch",
        allowOverflow = true,
        gap = 10,
        paddingBottom = 10,
        children = { Menu._ui.shopOwnedHeader, Menu._ui.shopOwnedGrid, Menu._ui.shopUnownedHeader, Menu._ui.shopUnownedGrid },
    }
    -- 把卡片按已拥有 / 未拥有归入两个分区并更新标题计数
    Menu.RefreshShopSections()
    shopScroll_ = UI.ScrollView {
        id = "shopScroll",
        width = "100%",
        flexGrow = 1,
        flexBasis = 0,
        scrollY = true,
        scrollX = false,
        showScrollbar = true,
        bounces = true,
        children = { shopGrid_ },
    }
    shopHintLabel_ = UI.Label {
        text = Text.shopScrollHint,
        fontSize = 12,
        fontWeight = "bold",
        fontColor = BROWN_SOFT,
        textAlign = "center",
    }

    -- 金币广告位（皮肤商店页）：看完 +200 金币；剩余次数与转盘页广告位合计
    local coinsAdEntry = Menu._adsEntry("coins")
    local coinsAdBtn = UI.Button(SmoothButton(coinsAdEntry.tone, {
        id = "adsCoinsButton",
        text = coinsAdEntry.text,
        variant = "secondary",
        fontSize = 14,
        height = 44,
        paddingHorizontal = 12,
        borderWidth = 3,
        onClick = function() Menu._watchAd("coins") end,
    }))
    local remainSkinLabel = UI.Label {
        text = "",
        fontSize = 12,
        fontWeight = "bold",
        fontColor = BROWN_SOFT,
        textAlign = "center",
        whiteSpace = "nowrap",
    }
    local skinAdRow = UI.Panel {
        id = "adsSkinRow",
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "center",
        gap = 10,
        width = "100%",
        children = { coinsAdBtn, remainSkinLabel },
    }

    shopSkinPage_ = UI.Panel {
        id = "shopSkinPage",
        width = "100%",
        flexGrow = 1,
        flexBasis = 0,
        gap = 4,
        alignItems = "stretch",
        children = { shopHintLabel_, shopScroll_, skinAdRow },
    }

    -- 幸运转盘页：像素转盘 + 指针 + 抽奖按钮 + 结果/奖池说明
    wheelImage_ = UI.Panel {
        width = 240,
        height = 240,
        backgroundImage = Settings.UI.WheelImage,
        backgroundFit = "contain",
        pointerEvents = "none",
    }
    wheelPointer_ = UI.Panel {
        position = "absolute",
        width = 48,
        height = 72,
        left = 96,
        top = -24,
        backgroundImage = Settings.UI.WheelPointerImage,
        backgroundFit = "contain",
        pointerEvents = "none",
    }
    wheelStage_ = UI.Panel {
        id = "wheelStage",
        width = 240,
        height = 240,
        alignItems = "center",
        justifyContent = "center",
        children = { wheelImage_, wheelPointer_ },
    }
    local legendParts = {}
    for _, pz in ipairs(Settings.Wheel.Prizes) do
        legendParts[#legendParts + 1] = pz.label
    end
    wheelLegendLabel_ = UI.Label {
        text = "奖池：" .. table.concat(legendParts, "，"),
        fontSize = 13,
        fontColor = BROWN_TEXT,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
    }
    wheelResultLabel_ = UI.Label {
        text = "",
        fontSize = 18,
        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
        height = 32,
    }
    wheelCostLabel_ = UI.Label {
        text = string.format(Text.shopDiamondsFormat, Profile.GetDiamonds()),
        fontSize = 15,
        fontWeight = "bold",
        fontColor = { 12, 48, 120, 255 },
        textAlign = "center",
    }
    wheelSpinButton_ = UI.Button(SmoothButton("gold", {
        id = "wheelSpinBtn",
        text = string.format(Text.shopWheelSpinFormat, Settings.Wheel.Cost),
        variant = "secondary",
        fontSize = 18,
        height = 54,
        flex = 1,
        minWidth = 0,
        paddingHorizontal = 8,
        borderWidth = 3,
        onClick = function() Menu.SpinWheel(1) end,
    }))
    wheelSpin10Button_ = UI.Button(SmoothButton("purple", {
        id = "wheelSpin10Btn",
        text = string.format(Text.shopWheelSpin10Format, Settings.Wheel.Cost10),
        variant = "secondary",
        fontSize = 18,
        height = 54,
        flex = 1,
        minWidth = 0,
        paddingHorizontal = 8,
        borderWidth = 3,
        onClick = function() Menu.SpinWheel(10) end,
    }))

    -- 转盘广告位：免费转盘券位 + 钻石位；剩余次数与金币位广告合计
    local ticketAdEntry = Menu._adsEntry("wheel")
    local ticketAdBtn = UI.Button(SmoothButton(ticketAdEntry.tone, {
        id = "adsWheelButton",
        text = ticketAdEntry.text,
        variant = "secondary",
        fontSize = 14,
        height = 44,
        flex = 1,
        minWidth = 0,
        paddingHorizontal = 8,
        borderWidth = 3,
        onClick = function() Menu._watchAd("wheel") end,
    }))
    local diamondAdEntry = Menu._adsEntry("diamond")
    local diamondAdBtn = UI.Button(SmoothButton(diamondAdEntry.tone, {
        id = "adsDiamondButton",
        text = diamondAdEntry.text,
        variant = "secondary",
        fontSize = 14,
        height = 44,
        flex = 1,
        minWidth = 0,
        paddingHorizontal = 8,
        borderWidth = 3,
        onClick = function() Menu._watchAd("diamond") end,
    }))
    local remainWheelLabel = UI.Label {
        text = "",
        fontSize = 12,
        fontWeight = "bold",
        fontColor = BROWN_SOFT,
        textAlign = "center",
        whiteSpace = "nowrap",
    }
    local wheelAdRow = UI.Panel {
        id = "adsWheelRow",
        flexDirection = "row",
        alignItems = "center",
        gap = 10,
        width = "100%",
        maxWidth = 560,
        children = { ticketAdBtn, diamondAdBtn, remainWheelLabel },
    }

    shopWheelPage_ = UI.Panel {
        id = "shopWheelPage",
        visible = false,
        width = "100%",
        flexGrow = 1,
        flexBasis = 0,
        gap = 8,
        alignItems = "center",
        justifyContent = "center",
        children = {
            wheelStage_,
            wheelResultLabel_,
            UI.Panel {
                flexDirection = "row", gap = 10, width = "100%", maxWidth = 560,
                alignItems = "center",
                children = { wheelSpinButton_, wheelSpin10Button_ },
            },
            wheelAdRow,
            wheelCostLabel_,
            wheelLegendLabel_,
        },
    }

    shopCard_ = UI.Panel(CardPanel {
        id = "shopCard",
        width = "92%",
        maxWidth = 1360,
        height = "90%",
        maxHeight = 920,
        padding = 18,
        gap = 10,
        alignItems = "stretch",
        children = {
            shopHeader_,
            shopTabRow_,
            shopSkinPage_,
            shopWheelPage_,
            shopMsgLabel_,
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

    -- 登记广告入口控件并按当前可用状态刷新可见性 / 禁用态 / 剩余次数
    Menu._ads.coinsBtn = coinsAdBtn
    Menu._ads.ticketBtn = ticketAdBtn
    Menu._ads.diamondBtn = diamondAdBtn
    Menu._ads.remainLabelSkin = remainSkinLabel
    Menu._ads.remainLabelWheel = remainWheelLabel
    Menu._ads.skinRow = skinAdRow
    Menu._ads.wheelRow = wheelAdRow
    Menu._refreshAdsEntries()

    offlineLabel_ = UI.Label {
        text = Text.offlineDefault,
        fontSize = 22,
                        fontWeight = "bold",
        fontColor = BROWN_DARK,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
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
                        lineHeight = 1.45,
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

    -- 天梯榜面板：句柄挂在 Menu 表上，不新增顶层 local（Menu.lua 顶层 local 已到上限）
    Menu.board = Menu.board or {}
    local b = Menu.board
    b.visible = false
    b.rows = {}
    b.rowLabels = {}
    b.status = UI.Label {
        text = Text.leaderboardLoading,
        fontSize = 13,
        fontColor = BROWN_TEXT,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
    }
    b.exchangeInfo = UI.Label {
        text = "",
        fontSize = 13,
        fontColor = BROWN_TEXT,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
    }
    b.exchangeMsg = UI.Label {
        text = "",
        fontSize = 12,
        fontColor = BROWN_TEXT,
        textAlign = "center",
        whiteSpace = "normal",
        lineHeight = 1.45,
        maxWidth = "100%",
    }
    local boardRows = {}
    for i = 1, 10 do
        local row = UI.Label {
            text = "",
            fontSize = 14,
            fontColor = BROWN_TEXT,
            textAlign = "left",
            visible = false,
        }
        b.rowLabels[i] = row
        boardRows[#boardRows + 1] = row
    end
    b.panel = UI.Panel {
        id = "boardPanel",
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
                maxWidth = 460,
                padding = 20,
                gap = 8,
                alignItems = "stretch",
                children = {
                    UI.Label {
                        text = Text.leaderboardTitle,
                        fontSize = 20,
                        fontColor = BROWN_TEXT,
                        textAlign = "center",
                    },
                    b.status,
                    UI.Panel {
                        id = "boardList",
                        flexDirection = "column",
                        gap = 4,
                        alignItems = "stretch",
                        width = "100%",
                        children = boardRows,
                    },
                    b.exchangeInfo,
                    UI.Button(SmoothButton("gold", {
                        text = Text.exchangeButton,
                        variant = "secondary",
                        fontSize = 14,
                        alignSelf = "center",
                        onClick = function()
                            Menu.DoExchange()
                        end,
                    })),
                    b.exchangeMsg,
                    UI.Button(SmoothButton("purple", {
                        text = Text.leaderboardClose,
                        variant = "primary",
                        fontSize = 16,
                        alignSelf = "center",
                        onClick = function()
                            Menu.HideLeaderboard()
                        end,
                    })),
                },
            }),
        },
    }

    -- 启动页：初始进入全屏深蓝底 + 白坠工作室 LOGO（素材来自 White Jade 项目），短暂停留或点击后关闭
    Menu._ui.splashLogo = UI.Panel {
        id = "splashLogo",
        width = 520,
        height = 130,
        backgroundImage = Settings.UI.SplashLogo,
        backgroundFit = "contain",
        pointerEvents = "none",
    }
    Menu._ui.splashPanel = UI.Panel {
        id = "splashPanel",
        visible = true,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 24, 58, 255 },
        pointerEvents = "auto",
        onClick = function() Menu.HideSplash() end,
        children = { Menu._ui.splashLogo },
    }
    Menu._ui.splashVisible = true
    Menu._ui.splashT = 0

    -- 好友房面板：创建/加入/房号分享/模式与 AI 设置/房间列表
    local fr = Menu._ui.fr or {}
    Menu._ui.fr = fr
    fr.joinInput = ""
    fr.modeOrder = { "team", "duel", "brawl" }
    Menu._ui.FriendModeText = function(mode)
        if mode == "duel" then return Text.friendRoomModeDuel end
        if mode == "brawl" then return Text.friendRoomModeBrawl end
        return Text.friendRoomModeTeam
    end
    fr.codeLabel = UI.Label {
        text = string.format(Text.friendRoomCodeFormat, "----"),
        fontSize = 26, fontWeight = "bold", fontColor = BROWN_DARK, textAlign = "center",
    }
    fr.tipLabel = UI.Label {
        text = Text.friendRoomInviteTip,
        fontSize = 13, fontColor = BROWN_TEXT, textAlign = "center",
        whiteSpace = "normal", lineHeight = 1.35, maxWidth = "100%",
    }
    fr.modeLabel = UI.Label {
        text = "", fontSize = 15, fontColor = BROWN_DARK, textAlign = "center",
    }
    fr.botsLabel = UI.Label {
        text = "", fontSize = 15, fontColor = BROWN_TEXT, textAlign = "center",
    }
    fr.membersLabel = UI.Label {
        text = "", fontSize = 13, fontColor = BROWN_TEXT, textAlign = "center",
        whiteSpace = "normal", lineHeight = 1.35, maxWidth = "100%",
    }
    fr.msgLabel = UI.Label {
        text = "", fontSize = 13, fontWeight = "bold",
        fontColor = { 180, 50, 50, 255 }, textAlign = "center",
    }
    fr.modeButton = UI.Button(SmoothButton("blue", {
        text = "", fontSize = 15, height = 40, flex = 1, minWidth = 0,
        onClick = function() Menu.FriendRoomCycleMode() end,
    }))
    local botsRow = UI.Panel {
        flexDirection = "row", gap = 8, alignItems = "center", justifyContent = "center",
        children = {
            UI.Button(SmoothButton("blue", {
                text = Text.friendRoomBotsMinus, fontSize = 15, height = 40, flex = 1, minWidth = 0,
                onClick = function() Menu.FriendRoomChangeBots(-1) end,
            })),
            UI.Button(SmoothButton("blue", {
                text = Text.friendRoomBotsPlus, fontSize = 15, height = 40, flex = 1, minWidth = 0,
                onClick = function() Menu.FriendRoomChangeBots(1) end,
            })),
        },
    }
    fr.startButton = UI.Button(SmoothButton("green", {
        text = Text.friendRoomStart, fontSize = 18, height = 48,
        onClick = function() Menu.FriendRoomStart() end,
    }))
    fr.leaveButton = UI.Button(SmoothButton("red", {
        visible = false,
        text = Text.friendRoomLeave, fontSize = 15, height = 40,
        onClick = function()
            local frl = Menu._ui.fr
            if frl and frl.dedicated and frl.callbacks and frl.callbacks.returnLobby then
                frl.callbacks.returnLobby()
            elseif frl and frl.callbacks and frl.callbacks.leave then
                frl.callbacks.leave()
            end
        end,
    }))
    fr.hostRow = UI.Panel {
        flexDirection = "column", gap = 8, alignItems = "stretch",
        children = { fr.modeButton, botsRow, fr.startButton },
    }
    fr.guestRow = UI.Label {
        text = Text.friendRoomWaitHost, fontSize = 15, fontColor = BROWN_TEXT, textAlign = "center",
    }
    fr.closeButton = UI.Button(SmoothButton("blue", {
        text = Text.gotIt, fontSize = 15, height = 40, variant = "secondary",
        onClick = function() Menu.HideFriendRoom() end,
    }))
    fr.roomRow = UI.Panel {
        visible = false, flexDirection = "column", gap = 8, alignItems = "stretch",
        children = {
            fr.codeLabel, fr.tipLabel, fr.modeLabel, fr.botsLabel, fr.membersLabel,
            fr.hostRow, fr.guestRow,
        },
    }
    fr.joinField = UI.TextField {
        width = "100%", height = 40, fontSize = 16,
        value = "", placeholder = Text.friendRoomCodePlaceholder,
        maxLength = 6, textColor = BROWN_DARK,
        backgroundColor = { 255, 255, 255, 235 }, borderRadius = 6,
        borderWidth = 2, borderColor = { 90, 130, 205, 255 }, paddingHorizontal = 10,
        onChange = function(_, v) fr.joinInput = v or "" end,
        onSubmit = function() Menu.FriendRoomJoin() end,
    }
    fr.listBox = UI.Panel {
        width = "100%", flexDirection = "column", gap = 6, alignItems = "stretch",
        children = {},
    }
    fr.lobbyRow = UI.Panel {
        visible = true, flexDirection = "column", gap = 10, alignItems = "stretch",
        children = {
            UI.Button(SmoothButton("green", {
                text = Text.friendRoomCreate, fontSize = 18, height = 48,
                onClick = function() Menu.FriendRoomCreate() end,
            })),
            UI.Panel {
                flexDirection = "row", gap = 8, alignItems = "center",
                children = {
                    fr.joinField,
                    UI.Button(SmoothButton("gold", {
                        text = Text.friendRoomJoin, fontSize = 15, height = 40,
                        onClick = function() Menu.FriendRoomJoin() end,
                    })),
                },
            },
            UI.Label {
                text = Text.friendRoomListTitle,
                fontSize = 15, fontWeight = "bold", fontColor = BROWN_DARK, textAlign = "center",
            },
            fr.listBox,
            UI.Button(SmoothButton("blue", {
                text = Text.friendRoomRefresh, fontSize = 14, height = 36,
                onClick = function() Menu.FriendRoomRefreshList() end,
            })),
        },
    }
    Menu._ui.fr.panel = UI.Panel {
        id = "friendRoomPanel",
        visible = false,
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center", alignItems = "center",
        backgroundColor = { 10, 28, 74, 190 },
        pointerEvents = "auto",
        children = {
            UI.Panel(CardPanel {
                width = "90%", maxWidth = 480,
                padding = 18, gap = 10, alignItems = "stretch",
                children = {
                    UI.Label {
                        text = Text.friendRoomTitle,
                        fontSize = 24, fontWeight = "bold", fontColor = BROWN_DARK, textAlign = "center",
                    },
                    fr.msgLabel,
                    fr.roomRow,
                    fr.leaveButton,
                    fr.lobbyRow,
                    fr.closeButton,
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
            Menu._ui.fr.panel, b.panel, Menu._ui.splashPanel,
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

--- 刷新选角：角色卡选中态（金=已选 / 蓝=未选）、头像皮肤、BP 席位与重复配色
--- 刷新左上角头像框贴图与选中高亮
function Menu.RefreshFrame()
    local info = homeLevelInfo_
    if info ~= nil and info.frame ~= nil then
        info.frame:SetProp("backgroundImage", Settings.FramePortraitPath(Profile.GetEquippedFrame()))
    end
    local equipped = Profile.GetEquippedFrame()
    -- 设置页头像框预览：头像底图跟随当前皮肤
    local skinImg = Settings.SkinPortraitPath(Profile.GetEquippedSkinId(selected_))
    for _, p in ipairs(Menu._ui.framePreviewPortraits or {}) do
        p:SetProp("backgroundImage", skinImg)
    end
    local btns = info and info.frameButtons or nil
    if btns ~= nil then
        local labels = Menu._ui.frameLabels or (info and info.frameLabels) or {}
        for _, f in ipairs(Settings.AvatarFrames) do
            local selected = f.id == equipped
            local btn = btns[f.id]
            if btn ~= nil then
                btn:SetProp("borderColor", selected
                    and { 255, 224, 120, 255 } or { 70, 110, 180, 200 })
            end
            local lbl = labels[f.id]
            if lbl ~= nil then
                if lbl.SetFontColor ~= nil then
                    lbl:SetFontColor(selected and { 150, 78, 10, 255 } or BROWN_SOFT)
                else
                    lbl:SetProp("fontColor", selected and { 150, 78, 10, 255 } or BROWN_SOFT)
                end
            end
        end
    end
end

--- 装备头像框入口
function Menu.EquipFrame(frameId)
    local ok, reason = Profile.EquipFrame(frameId)
    if ok then Menu.RefreshFrame() end
    return ok, reason
end

---@return table 头像框状态快照
function Menu.GetFrameState()
    return { equippedFrame = Profile.GetEquippedFrame(), frames = Profile.GetFrames() }
end

function Menu.RefreshSelection()
    bpPicks_[1] = selected_
    for _, id in ipairs(Settings.CharacterOrder) do
        local card = pickCards_[id]
        if card ~= nil then
            ApplyPickCardTone(card, id == selected_)
            local skin = Settings.GetSkin(id, Profile.GetEquippedSkinId(id))
            if skin ~= nil then
                card.portrait:SetProp("backgroundImage", Settings.SkinPortraitPath(skin.id))
            end
        end
    end
    RefreshBP()
    RefreshHomeInfo()
end

--- 动态调整 Label 字号并同步收紧行高（Label:SetFontSize 不改构造时的 height，紧凑布局会溢出）
---@param lbl table
---@param fontSize number
---@param lineHeight? number 行高倍率（与 Label 默认一致 1.4）
local function SetLabelFont(lbl, fontSize, lineHeight)
    if lbl == nil or lbl.SetFontSize == nil then return end
    local lh = lineHeight or 1.4
    lbl:SetFontSize(fontSize)
    -- 多行（whiteSpace=normal / 含 \n）标签必须保持内容驱动高度，否则换行文字会被单行高度裁掉
    local props = lbl.props or {}
    local text = props.text or ""
    local multiline = props.whiteSpace == "normal" or string.find(text, "\n", 1, true) ~= nil
    if multiline then
        if lbl.SetHeightAuto ~= nil then lbl:SetHeightAuto() end
        return
    end
    if lbl.SetHeight ~= nil then
        -- 与 Label 构造时一致：fontSize(pt) × 96/72(pt→px) × 行高倍率 向上取整
        lbl:SetHeight(math.ceil(fontSize * (96 / 72) * lh))
    end
end

--- 主界面大号开始按钮字号：联机文案「开始匹配（真人优先）」比「AI 对战」长，
--- 固定宽度（最大 360）下 30pt 会超出按钮被裁切，联机与紧凑视口统一降到 22pt
---@return number
local function HomeStartFontSize()
    if compactApplied_ == true or mode_ == "online" then return 22 end
    return 30
end

--- 商店布局档位：按视口宽高与手机/电脑档位计算大卡尺寸、网格列数、立绘大小、转盘尺寸
---@param compact boolean 矮屏（手机基准视口 / 小窗口）
---@param isMobile boolean 手机平台
---@param vw number
---@param vh number
---@param availW number 扣除安全区后的可用宽
---@param availH number 扣除安全区后的可用高
---@return table
local function ShopDensityConfig(compact, isMobile, vw, vh, availW, availH)
    local pad = compact and 12 or 26
    local gap = compact and 6 or 10
    local headerH = compact and 42 or 52
    local tabH = compact and 44 or 50
    local msgH = compact and 18 or 22
    local cardW = math.min(1360, math.floor(availW))
    if cardW < 240 then cardW = 240 end
    local cardH = math.min(960, math.floor(availH))
    if cardH < 260 then cardH = 260 end
    local innerW = cardW - pad * 2
    local innerH = cardH - pad * 2
    local pageH = innerH - headerH - tabH - msgH - gap * 3
    if pageH < 120 then pageH = 120 end

    -- 角色商店：4 列卡片；立绘大小按「一屏可见 4 列 × 2 行」反推（手机矮屏保底后靠上下滚动）
    local gridGap = compact and 6 or 12
    local cardPad = compact and 8 or 10
    local nameFont = compact and 14 or 18
    local roleFont = compact and 9 or 11
    local btnH = compact and 44 or 50
    local btnFont = compact and 13 or 16
    local sectionH = compact and 20 or 26
    local sectionFont = compact and 13 or 16
    local sectionGap = compact and 6 or 10
    local cardGap = compact and 4 or 6
    local boxChrome = 12  -- 头像盒相对立绘每边多 6（PortraitBox: boxSize = size + 12）
    local cols = 4
    if innerW < cols * 120 + (cols - 1) * gridGap then cols = 2 end
    local itemW = math.floor((innerW - (cols - 1) * gridGap) / cols)
    if itemW < 120 then itemW = 120 end

    local rowH = math.floor((pageH - sectionH * 2 - sectionGap * 3 - gridGap) / 2)
    if rowH < 120 then rowH = 120 end
    local nameH = math.ceil(nameFont * (96 / 72) * 1.15)
    local subH = math.ceil(roleFont * (96 / 72) * 1.15)
    local fixedH = cardPad * 2 + nameH + subH + cardGap * 3 + btnH + boxChrome
    local portrait = rowH - fixedH
    local pMin = compact and 92 or 150
    local pMax = compact and 220 or 240
    if portrait < pMin then portrait = pMin elseif portrait > pMax then portrait = pMax end
    local maxPortrait = itemW - cardPad * 2 - boxChrome
    if portrait > maxPortrait then portrait = math.max(48, maxPortrait) end

    local btnW = math.max(88, itemW - cardPad * 2)

    local pillH = compact and 32 or 38
    local pillIcon = compact and 18 or 22
    local pillFont = compact and 13 or 15
    local pillPad = compact and 8 or 12
    local pillGap = compact and 4 or 6
    local titleFont = compact and 19 or 26
    local closeH = compact and 38 or 46
    local closeW = compact and 78 or 120
    local closeFont = compact and 14 or 18
    local closePad = compact and 6 or 12
    local msgFont = compact and 12 or 14
    local tabFont = compact and 15 or 18
    local tabGap = compact and 8 or 10

    -- 转盘页：转盘 + 结果 + 按钮 + 钻石余额 + 奖池说明，按可用高度缩放
    -- 矮屏再分两档：short（vh ≤ ShortHeight）收紧转盘边长，tight（vh ≤ TightHeight）整体再收一档，避免按钮/转盘被裁切
    local wfit = Settings.MobileFit.Wheel
    local tight = vh <= wfit.TightHeight
    local short = vh <= wfit.ShortHeight
    local wheelResultH = tight and wfit.TightResultH or (compact and 24 or 32)
    local wheelBtnH = math.max(44, tight and wfit.TightBtnH or (compact and 44 or 54))
    local wheelBtnFont = tight and wfit.TightBtnFont or (compact and 14 or 18)
    local wheelCostH = tight and wfit.TightCostH or (compact and 18 or 22)
    local wheelCostFont = compact and 13 or 15
    local wheelLegendFont = tight and wfit.TightLegendFont or (compact and 10 or 13)
    local wheelLegendH = tight and wfit.TightLegendH or (compact and 34 or 42)
    local wheelGap = tight and wfit.TightGap or (compact and 5 or 8)
    local stageMax = tight and wfit.StageMaxTight
        or (short and wfit.StageMaxShort
            or (compact and 300 or 360))
    local adRowH = tight and wfit.TightBtnH or (compact and 40 or 44)
    local stage = pageH - (wheelResultH + wheelBtnH + adRowH + wheelCostH + wheelLegendH + wheelGap * 5)
    if stage > stageMax then stage = stageMax end
    if stage < 120 then stage = 120 end
    if stage > innerW - 20 then stage = math.max(80, innerW - 20) end
    local ptrW = math.max(26, math.floor(48 * stage / 240 + 0.5))
    local ptrH = math.max(38, math.floor(72 * stage / 240 + 0.5))

    return {
        tier = compact and "compact" or "desktop",
        compact = compact, mobile = isMobile == true,
        vw = vw, vh = vh,
        pad = pad, gap = gap, headerH = headerH, tabH = tabH, tabFont = tabFont, tabGap = tabGap,
        msgH = msgH, msgFont = msgFont,
        cardW = cardW, cardH = cardH, pageH = pageH,
        portrait = portrait, boxSize = portrait + 12,
        boxRadius = 0,
        innerRadius = 0,
        cols = cols, gridGap = gridGap, itemW = itemW, cardPad = cardPad,
        nameFont = nameFont, roleFont = roleFont,
        sectionH = sectionH, sectionFont = sectionFont, sectionGap = sectionGap, cardGap = cardGap,
        btnW = btnW, btnH = btnH, btnFont = btnFont,
        pillH = pillH, pillIcon = pillIcon, pillFont = pillFont, pillPad = pillPad, pillGap = pillGap,
        titleFont = titleFont, closeH = closeH, closeW = closeW, closeFont = closeFont, closePad = closePad,
        wheelStage = stage, wheelResultH = wheelResultH, wheelBtnH = wheelBtnH, wheelBtnFont = wheelBtnFont,
        wheelCostH = wheelCostH, wheelCostFont = wheelCostFont,
        wheelLegendFont = wheelLegendFont, wheelGap = wheelGap, adRowH = adRowH,
        wheelPtrW = ptrW, wheelPtrH = ptrH,
        wheelPtrLeft = math.floor((stage - ptrW) / 2),
        wheelPtrTop = -math.floor(ptrH / 3),
    }
end

--- 按视口套用商店尺寸：卡片 / 头部货币胶囊 / 切换标签 / 网格大卡 / 立绘 / 按钮 / 转盘随档位缩放
---@param compact boolean
---@param isMobile boolean
---@param vw number
---@param vh number
---@param availW number
---@param availH number
local function ApplyShopDensity(compact, isMobile, vw, vh, availW, availH)
    if shopCard_ == nil then return end
    local cfg = ShopDensityConfig(compact, isMobile, vw, vh, availW, availH)
    shopLayout_ = cfg

    shopCard_:SetProp("width", cfg.cardW)
    shopCard_:SetProp("maxWidth", cfg.cardW)
    shopCard_:SetProp("height", cfg.cardH)
    shopCard_:SetProp("maxHeight", cfg.cardH)
    shopCard_:SetProp("padding", cfg.pad)
    shopCard_:SetProp("gap", cfg.gap)

    if shopHeader_ then shopHeader_:SetProp("height", cfg.headerH) end
    if shopTitleLabel_ then SetLabelFont(shopTitleLabel_, cfg.titleFont) end
    for _, pill in ipairs({ shopCoinPill_, shopDiamondPill_ }) do
        if pill then
            pill:SetProp("height", cfg.pillH)
            pill:SetProp("paddingHorizontal", cfg.pillPad)
            pill:SetProp("gap", cfg.pillGap)
        end
    end
    for _, icon in ipairs({ shopCoinIcon_, shopDiamondIcon_ }) do
        if icon then
            icon:SetProp("width", cfg.pillIcon)
            icon:SetProp("height", cfg.pillIcon)
        end
    end
    for _, lbl in ipairs({ shopCoinsLabel_, shopDiamondsLabel_ }) do
        if lbl then
            SetLabelFont(lbl, cfg.pillFont)
            lbl:SetProp("flexShrink", 0)
        end
    end
    if shopCloseButton_ then
        shopCloseButton_:SetProp("fontSize", cfg.closeFont)
        shopCloseButton_:SetProp("height", cfg.closeH)
        shopCloseButton_:SetProp("width", cfg.closeW)
        shopCloseButton_:SetProp("paddingHorizontal", cfg.closePad)
    end

    if shopTabRow_ then shopTabRow_:SetProp("gap", cfg.tabGap) end
    for _, btn in pairs(shopTabButtons_) do
        btn:SetProp("height", cfg.tabH)
        btn:SetProp("fontSize", cfg.tabFont)
    end

    if shopHintLabel_ then SetLabelFont(shopHintLabel_, cfg.compact and 11 or 12) end
    if shopSkinPage_ then
        shopSkinPage_:SetProp("flexGrow", 0)
        shopSkinPage_:SetProp("flexBasis", cfg.pageH)
        shopSkinPage_:SetProp("height", cfg.pageH)
    end
    if shopWheelPage_ then
        shopWheelPage_:SetProp("flexGrow", 0)
        shopWheelPage_:SetProp("flexBasis", cfg.pageH)
        shopWheelPage_:SetProp("height", cfg.pageH)
        shopWheelPage_:SetProp("gap", cfg.wheelGap)
    end
    if shopGrid_ then
        shopGrid_:SetProp("gap", cfg.sectionGap)
    end
    for _, grid in ipairs({ Menu._ui.shopOwnedGrid, Menu._ui.shopUnownedGrid }) do
        if grid then
            grid:SetProp("gap", cfg.gridGap)
            grid:SetProp("rowGap", cfg.gridGap)
        end
    end
    for _, header in ipairs({ Menu._ui.shopOwnedHeader, Menu._ui.shopUnownedHeader }) do
        if header then
            SetLabelFont(header, cfg.sectionFont, 1.15)
            header:SetProp("height", cfg.sectionH)
        end
    end
    for _, entry in ipairs(shopCards_ or {}) do
        entry.card:SetProp("width", cfg.itemW)
        entry.card:SetProp("padding", cfg.cardPad)
        entry.card:SetProp("gap", cfg.cardGap)
        entry.card:SetProp("borderRadius", 0)
        SetLabelFont(entry.nameLabel, cfg.nameFont, 1.15)
        SetLabelFont(entry.roleLabel, cfg.roleFont, 1.15)
        if entry.tierLabel then SetLabelFont(entry.tierLabel, cfg.roleFont, 1.15) end
        entry.box:SetProp("width", cfg.boxSize)
        entry.box:SetProp("height", cfg.boxSize)
        entry.box:SetProp("borderRadius", 0)
        entry.inner:SetProp("width", cfg.portrait)
        entry.inner:SetProp("height", cfg.portrait)
        entry.inner:SetProp("borderRadius", 0)
        entry.btn:SetProp("width", cfg.btnW)
        entry.btn:SetProp("height", cfg.btnH)
        entry.btn:SetProp("fontSize", cfg.btnFont)
        entry.btn:SetProp("paddingHorizontal", cfg.compact and 4 or 8)
        entry.btn:SetProp("borderRadius", 0)
    end

    if wheelStage_ then
        wheelStage_:SetProp("width", cfg.wheelStage)
        wheelStage_:SetProp("height", cfg.wheelStage)
    end
    if wheelImage_ then
        wheelImage_:SetProp("width", cfg.wheelStage)
        wheelImage_:SetProp("height", cfg.wheelStage)
    end
    if wheelPointer_ then
        wheelPointer_:SetProp("width", cfg.wheelPtrW)
        wheelPointer_:SetProp("height", cfg.wheelPtrH)
        wheelPointer_:SetProp("left", cfg.wheelPtrLeft)
        wheelPointer_:SetProp("top", cfg.wheelPtrTop)
    end
    for _, btn in ipairs({ wheelSpinButton_, wheelSpin10Button_ }) do
        if btn then
            btn:SetProp("height", cfg.wheelBtnH)
            btn:SetProp("fontSize", cfg.wheelBtnFont)
            btn:SetProp("paddingHorizontal", cfg.compact and 4 or 8)
        end
    end
    for _, btn in ipairs({ Menu._ads.coinsBtn, Menu._ads.ticketBtn, Menu._ads.diamondBtn }) do
        if btn then
            btn:SetProp("height", cfg.adRowH)
            btn:SetProp("fontSize", cfg.wheelBtnFont)
            btn:SetProp("paddingHorizontal", cfg.compact and 4 or 8)
        end
    end
    if wheelResultLabel_ then
        SetLabelFont(wheelResultLabel_, cfg.compact and 14 or 18)
        wheelResultLabel_:SetProp("height", cfg.wheelResultH)
    end
    if wheelCostLabel_ then
        SetLabelFont(wheelCostLabel_, cfg.wheelCostFont)
        wheelCostLabel_:SetProp("height", cfg.wheelCostH)
    end
    if wheelLegendLabel_ then SetLabelFont(wheelLegendLabel_, cfg.wheelLegendFont) end
    if shopMsgLabel_ then
        SetLabelFont(shopMsgLabel_, cfg.msgFont)
        shopMsgLabel_:SetProp("height", cfg.msgH)
    end
end

--- 手机/电脑顶部信息区（左上玩家信息 + 右上金币/钻石徽章）尺寸区分
---@param compact boolean
---@param isMobile boolean
local function ApplyTopBars(compact, isMobile)
    local avatar, portrait, avatarR, portraitR, nameFont, charFont
    local bw, bh, bi, bg, bp, bfont, lw, lh, rowGap
    if isMobile then
        avatar, portrait, avatarR, portraitR = 44, 30, 13, 9
        nameFont, charFont = 16, 10
        bw, bh, bi, bg, bp, bfont, lw, lh, rowGap = 110, 38, 20, 5, 8, 15, 52, 24, 5
    elseif compact then
        avatar, portrait, avatarR, portraitR = 44, 31, 14, 9
        nameFont, charFont = 17, 10
        bw, bh, bi, bg, bp, bfont, lw, lh, rowGap = 114, 36, 20, 5, 9, 15, 54, 24, 6
    else
        avatar, portrait, avatarR, portraitR = 52, 38, 18, 12
        nameFont, charFont = 20, 12
        bw, bh, bi, bg, bp, bfont, lw, lh, rowGap = 126, 40, 22, 6, 10, 16, 60, 26, 8
    end

    if homeAvatarBox_ then
        homeAvatarBox_:SetProp("width", avatar)
        homeAvatarBox_:SetProp("height", avatar)
        homeAvatarBox_:SetProp("borderRadius", 0)
    end
    if homePortrait_ then
        homePortrait_:SetProp("width", portrait)
        homePortrait_:SetProp("height", portrait)
        homePortrait_:SetProp("borderRadius", 0)
    end
    if homeNameLabel_ then SetLabelFont(homeNameLabel_, nameFont) end
    if homeCharLabel_ then SetLabelFont(homeCharLabel_, charFont) end
    if homeCurrencyRow_ then homeCurrencyRow_:SetProp("gap", rowGap) end
    if bpCurrencyRow_ then bpCurrencyRow_:SetProp("gap", rowGap) end

    local function styleBadge(badge, icon, label)
        if badge then
            badge:SetProp("width", bw)
            badge:SetProp("minWidth", bw)
            badge:SetProp("height", bh)
            badge:SetProp("gap", bg)
            badge:SetProp("paddingLeft", bp)
            badge:SetProp("paddingRight", bp)
        end
        if icon then
            icon:SetProp("width", bi)
            icon:SetProp("height", bi)
        end
        if label then
            SetLabelFont(label, bfont)
            label:SetProp("width", lw)
            label:SetProp("height", lh)
        end
    end
    styleBadge(homeCoinBadge_, homeCoinBadge_ and homeCoinBadge_.icon_, homeCoinsLabel_)
    styleBadge(homeDiamondBadge_, homeDiamondBadge_ and homeDiamondBadge_.icon_, homeDiamondLabel_)
    styleBadge(bpCoinBadge_, bpCoinBadge_ and bpCoinBadge_.icon_, coinsLabel_)
    styleBadge(bpDiamondBadge_, bpDiamondBadge_ and bpDiamondBadge_.icon_, bpDiamondLabel_)
end

--- 矮屏（高 DPR 手机基准视口高约 480–530）收紧主界面 / BP 选角 / 说明面板的间距与内边距，
--- 避免面板纵向溢出；BP 席位与选角卡同步收紧尺寸以保证一屏可见。
local function DetectMobilePlatform()
    if GetPlatform == nil then return false end
    local ok, p = pcall(GetPlatform)
    if not ok then return false end
    return p == "Android" or p == "iOS" or p == "HarmonyOS"
end

--- BP 选角中央英雄网格配置（Menu 内部方法，避免新增顶层 local 触发 Lua 200 上限）：
--- 参考王者 BP：中央大区域为竖向英雄立绘卡（默认每行 5 张：10 角色 5 列 × 2 行），
--- 宽度不足时自动减列；卡高按中央滚动区可视高/行数自适应（矮视口自动可上下滑动）
---@param compact boolean
---@param innerW number 中央选角列内容区可用宽（已扣面板内边距/描边）
---@param vh number
---@param availH? number 中央滚动区可视高估算
---@return table
function Menu._BPPickGridConfig(compact, innerW, vh, availH)
    local n = math.max(1, #pickCardList_)
    innerW = math.max(80, innerW)
    local colGap = compact and 5 or 8
    local rowGap = compact and 5 or 8
    local minItemW = compact and 82 or 104
    local maxItemW = compact and 112 or 232
    local cols = math.min(5, n)
    local itemW = math.floor((innerW - (cols - 1) * colGap) / cols)
    while cols > 1 and itemW < minItemW do
        cols = cols - 1
        itemW = math.floor((innerW - (cols - 1) * colGap) / cols)
    end
    local rows = math.ceil(n / cols)
    if itemW > maxItemW then itemW = maxItemW end
    local minH = compact and 88 or 128
    local maxH = compact and 132 or 214
    local itemH = compact and 100 or 152
    if type(availH) == "number" and availH > 0 then
        local fit = math.floor((availH - 20 - (rows - 1) * rowGap) / rows)
        if fit > itemH then itemH = fit end
        if itemH < minH then itemH = minH end
        if itemH > maxH then itemH = maxH end
    end
    local cfg = {
        cols = cols, rows = rows, itemW = itemW, itemH = itemH,
        colGap = colGap, rowGap = rowGap, horizontal = false, showTrait = true,
        nameLH = 1.2, roleLH = 1.15, traitLH = 1.15,
    }
    if compact then
        cfg.avatar = math.max(28, math.min(46, math.floor(math.min(itemW * 0.50, itemH * 0.36))))
        cfg.nameFont, cfg.roleFont, cfg.traitFont = 12, 10, 8
        cfg.padV, cfg.padH = 3, 3
        cfg.contentGap = 2
    else
        cfg.avatar = math.max(36, math.min(68, math.floor(math.min(itemW * 0.46, itemH * 0.38))))
        cfg.nameFont, cfg.roleFont, cfg.traitFont = 16, 11, 10
        cfg.padV, cfg.padH = 7, 6
        cfg.contentGap = 4
    end
    return cfg
end

--- 应用 BP 中央角色列表的换行网格样式（视口/面板宽度变化时每次重算，不等 compact 档位切换）
---@param compact boolean
---@param innerW number 中央选角列内容区可用宽
---@param vh number
---@param availH? number 中央滚动区可视高估算（用于铺满行高 & 网格纵向居中）
function Menu._ApplyBPPickGrid(compact, innerW, vh, availH)
    if bpPickRow_ == nil or #pickCardList_ == 0 then return end
    local cfg = Menu._BPPickGridConfig(compact, innerW, vh, availH)
    cfg.gridH = cfg.rows * cfg.itemH + (cfg.rows - 1) * cfg.rowGap
    local padTop = 0
    if type(availH) == "number" and availH > 0 and cfg.gridH < availH - 24 then
        padTop = math.floor((availH - 24 - cfg.gridH) / 2)
    end
    cfg.padTop = padTop
    -- 行宽按列数收口：否则宽屏上卡宽被 maxItemW 封顶后 flexWrap 会多塞进下一列
    cfg.gridW = cfg.cols * cfg.itemW + (cfg.cols - 1) * cfg.colGap
    Menu._bpPickLayout = cfg
    bpPickRow_:SetProp("maxWidth", cfg.gridW)
    bpPickRow_:SetProp("alignSelf", "center")
    bpPickRow_:SetProp("gap", cfg.colGap)
    bpPickRow_:SetProp("columnGap", cfg.colGap)
    bpPickRow_:SetProp("rowGap", cfg.rowGap)
    bpPickRow_:SetProp("paddingTop", padTop)
    bpPickRow_:SetProp("paddingBottom", padTop)
    for _, card in ipairs(pickCardList_) do
        card.btn:SetProp("width", cfg.itemW)
        card.btn:SetProp("height", cfg.itemH)
        card.btn:SetProp("padding", cfg.padV)
        card.btn:SetProp("paddingHorizontal", cfg.padH)
        card.btn:SetProp("borderRadius", 0)
        card.content:SetProp("flexDirection", "column")
        card.content:SetProp("gap", cfg.contentGap)
        card.textCol:SetProp("alignItems", "center")
        card.textCol:SetProp("gap", 1)
        card.avatarBox:SetProp("width", cfg.avatar)
        card.avatarBox:SetProp("height", cfg.avatar)
        card.avatarBox:SetProp("borderRadius", 0)
        local portrait = math.floor(cfg.avatar * 0.74)
        card.portrait:SetProp("width", portrait)
        card.portrait:SetProp("height", portrait)
        card.nameLabel:SetProp("textAlign", "center")
        card.roleLabel:SetProp("textAlign", "center")
        card.traitLabel:SetProp("textAlign", "center")
        SetLabelFont(card.nameLabel, cfg.nameFont, cfg.nameLH)
        SetLabelFont(card.roleLabel, cfg.roleFont, cfg.roleLH)
        SetLabelFont(card.traitLabel, cfg.traitFont, cfg.traitLH)
        card.traitLabel:SetVisible(cfg.showTrait)
    end
    local scroll = Menu._ui.bpPickScroll
    if scroll ~= nil then
        -- 隐藏态用固定高度兜底；进入 BP 后由 ApplyScreen 切为 flexGrow=1/flexBasis=0 填满中间列
        scroll:SetProp("height", cfg.itemH)
        scroll:SetProp("minHeight", cfg.itemH)
        scroll:SetProp("flexShrink", 0)
    end
end

ApplyDensity = function()
    if homeCard_ == nil or bpCard_ == nil then return end
    local vw, vh = Viewport.Refresh()
    local compact = vh < 640
    if mobileOverride_ ~= nil then
        IsNativeMobile_ = mobileOverride_ == true
    else
        IsNativeMobile_ = DetectMobilePlatform()
    end
    local isMobile = IsNativeMobile_ == true
    local ins = SafeArea.UIInsets()
    local insL, insR = ins.left or 0, ins.right or 0
    local insT, insB = ins.top or 0, ins.bottom or 0
    local availW = vw - insL - insR - 24
    local availH = vh - math.max(insT, insB) * 2 - 16
    lastDensity_ = { compact = compact, mobile = isMobile, vw = vw, vh = vh }
    if homeCard_.SetProp then
        homeCard_:SetProp("maxWidth", math.min(440, math.max(300, availW)))
    end
    -- BP 选角铺满全屏（王者 BP 布局）：卡片本身 100% 占满视口，安全区内边距作卡片 padding；
    -- 主体三栏 = 窄蓝方席位（左）+ 宽中央上下滑动角色卡网格（中）+ 窄红方席位（右）
    do
        local bpPadFit = Settings.MobileFit.BpPanel
        local padL = bpPadFit.PaddingLeft + insL
        local padR = bpPadFit.PaddingRight + insR
        local padT = bpPadFit.PaddingTop + insT
        local padB = bpPadFit.PaddingBottom + insB
        bpCard_:SetProp("height", vh - padT - padB)
        bpCard_:SetProp("paddingLeft", padL)
        bpCard_:SetProp("paddingRight", padR)
        bpCard_:SetProp("paddingTop", padT)
        bpCard_:SetProp("paddingBottom", padB)
        local cardGap = compact and 4 or 8
        bpCard_:SetProp("gap", cardGap)
        local cardInnerW = vw - padL - padR
        local cardInnerH = vh - padT - padB
        local bodyGap = compact and 6 or 10
        local teamW = compact and 130 or 172
        local teamPad = compact and 6 or 8
        for _, camp in ipairs({ "blue", "red" }) do
            local box = bpSlotGroups_[camp]
            local root = box and box.teamRoot
            if root ~= nil then
                root:SetProp("width", teamW)
                root:SetProp("paddingLeft", teamPad)
                root:SetProp("paddingRight", teamPad)
                root:SetProp("paddingBottom", teamPad)
                root:SetProp("paddingTop", compact and 18 or 24)
            end
            local teamLabel = bpTeamLabels_[camp]
            if teamLabel ~= nil then
                teamLabel:SetProp("fontSize", compact and 12 or 14)
            end
        end
        local centerW = cardInnerW - teamW * 2 - bodyGap * 2
        if centerW < 140 then centerW = 140 end
        local pickPad = compact and 4 or 6
        local pickInnerW = centerW - pickPad * 2 - 4
        local pickPanel = Menu._ui.bpPickPanel
        if pickPanel ~= nil then
            pickPanel:SetProp("padding", pickPad)
            pickPanel:SetProp("gap", compact and 3 or 4)
        end
        local bodyRow = Menu._ui.bpBodyRow
        if bodyRow ~= nil then bodyRow:SetProp("gap", bodyGap) end
        -- 中央滚动区可视高度估算（头栏/底栏/卡片间距/中间列内边距与标题头），用于角色卡按行数铺满高度
        local estHeaderH = 42
        local estFooterH = compact and 44 or 56
        local estPickHeaderH = 45
        local estScrollH = cardInnerH - estHeaderH - estFooterH - cardGap * 2
            - (pickPad * 2 + 4) - estPickHeaderH - (compact and 3 or 4)
        Menu._ApplyBPPickGrid(compact, pickInnerW, vh, estScrollH)
    end
    -- 主界面顶部玩家栏 / 底部快捷坞让进刘海与手势条安全区
    if homePanel_ ~= nil and homePanel_.SetProp then
        homePanel_:SetProp("paddingTop", 12 + insT)
        homePanel_:SetProp("paddingBottom", 14 + insB)
        homePanel_:SetProp("paddingLeft", 16 + insL)
        homePanel_:SetProp("paddingRight", 16 + insR)
    end
    -- 顶部信息区（手机/电脑按钮大小不同）与商店尺寸随视口独立计算（compact 未变时也要随宽度重算）
    ApplyTopBars(compact, isMobile)
    ApplyShopDensity(compact, isMobile, vw, vh, availW, availH)
    -- 3 秒上手：按平台只显示对应操作（桌面=键鼠插画 / 移动端=摇杆与按钮插画），须在提前返回前调用
    if Menu.RefreshHelpPlatform then Menu.RefreshHelpPlatform() end

    -- 快捷坞档位：横屏矮视口（4:3 平板 / 折叠屏外屏，宽高比 ≤ ShortLandscapeAspect）允许换行并缩小按钮；
    -- 状态挂到 Menu 表，不新增顶层 local。
    local dockFit = Settings.MobileFit.Dock
    local shortLandscape = vw >= vh and vh <= dockFit.ShortHeight and (vw / vh) <= dockFit.ShortLandscapeAspect
    Menu.mobileFit = Menu.mobileFit or {}
    Menu.mobileFit.shortLandscape = shortLandscape
    local dockHeight = math.max(44, shortLandscape and dockFit.ShortLandscapeHeight or (compact and dockFit.CompactHeight or 40))
    local dockFont = shortLandscape and dockFit.ShortLandscapeFont or (compact and dockFit.CompactFont or 13)
    local dockPad = shortLandscape and dockFit.ShortLandscapePad or (compact and 9 or 16)
    if actionRow_ then
        actionRow_:SetProp("flexWrap", (shortLandscape and dockFit.Wrap) and "wrap" or "no-wrap")
        actionRow_:SetProp("padding", compact and 5 or 7)
        actionRow_:SetProp("gap", math.max(8, shortLandscape and dockFit.CompactGap or (compact and 5 or 8)))
    end
    for _, b in ipairs(secondaryButtons_) do
        b:SetProp("height", dockHeight)
        b:SetProp("paddingHorizontal", dockPad)
        b:SetProp("fontSize", dockFont)
    end

    if compactApplied_ == compact then return end
    compactApplied_ = compact

    -- 主界面：顶部玩家信息 / 中央半透明主卡 / 底部悬浮快捷坞
    homeCard_:SetProp("paddingVertical", compact and 4 or 20)
    homeCard_:SetProp("paddingHorizontal", compact and 16 or 24)
    homeCard_:SetProp("gap", compact and 3 or 12)
    homeCard_:SetProp("borderRadius", 0)
    if Menu._ui.splashLogo then
        Menu._ui.splashLogo:SetProp("width", compact and 300 or 520)
        Menu._ui.splashLogo:SetProp("height", compact and 75 or 130)
    end
    -- 主界面四个模式按钮：紧凑视口收矮并缩字号
    for _, item in ipairs(Menu._ui.homeModeButtons or {}) do
        item.btn:SetProp("height", compact and 42 or 54)
        item.btn:SetProp("fontSize", compact and 17 or 22)
    end
    if Menu._ui.homeModeTitle then
        SetLabelFont(Menu._ui.homeModeTitle, compact and 12 or 14)
    end
    if Menu._ui.homeLogo then
        Menu._ui.homeLogo:SetProp("width", compact and 224 or 336)
        Menu._ui.homeLogo:SetProp("height", compact and 104 or 156)
    end

    -- BP 选角：两侧席位卡（全屏卡片内边距含安全区，已在 ApplyDensity 前段按四边设置，此处不改 padding）
    bpCard_:SetProp("gap", compact and 4 or 8)
    for _, slot in ipairs(bpSlots_) do
        slot.card:SetProp("height", compact and 46 or 62)
        slot.card:SetProp("paddingHorizontal", compact and 5 or 8)
        slot.card:SetProp("gap", compact and 5 or 7)
        slot.card:SetProp("borderRadius", 0)
        slot.avatarBox:SetProp("width", compact and 32 or 42)
        slot.avatarBox:SetProp("height", compact and 32 or 42)
        slot.avatarBox:SetProp("borderRadius", 0)
        slot.portrait:SetProp("width", compact and 23 or 30)
        slot.portrait:SetProp("height", compact and 23 or 30)
        SetLabelFont(slot.nameLabel, compact and 12 or 15)
        SetLabelFont(slot.roleLabel, compact and 10 or 12)
    end
    for _, camp in ipairs({ "blue", "red" }) do
        local box = bpSlotGroups_[camp]
        if box then
            box:SetProp("gap", compact and 3 or 6)
            box:SetProp("paddingTop", 26)
        end
        local lbl = bpTeamLabels_[camp]
        if lbl then SetLabelFont(lbl, compact and 12 or 14) end
    end

    -- BP 选角角色卡换行网格尺寸见 ApplyBPPickGrid（随面板宽度/视口高每次重算，不随 compact 档位）

    -- BP 底部按钮
    if backButton_ then
        backButton_:SetProp("height", compact and 44 or 48)
        backButton_:SetProp("fontSize", compact and 12 or 13)
    end
    if difficultyButton_ then
        difficultyButton_:SetProp("height", compact and 44 or 48)
        difficultyButton_:SetProp("fontSize", compact and 10 or 12)
    end
    if modeButton_ then
        modeButton_:SetProp("height", compact and 44 or 48)
        modeButton_:SetProp("fontSize", compact and 10 or 12)
    end
    if confirmButton_ then
        confirmButton_:SetProp("height", compact and 44 or 56)
        confirmButton_:SetProp("fontSize", compact and 15 or 18)
    end

    if helpCard_ then
        -- 10 角色后说明行更长：紧凑屏进一步收紧内边距/行间距并缩小说明字号，保证 905x509 基准视口不纵向溢出
        helpCard_:SetProp("padding", compact and 8 or 20)
        helpCard_:SetProp("gap", compact and 2 or 8)
        if helpTitleLabel_ then SetLabelFont(helpTitleLabel_, compact and 20 or 28) end
        for _, lbl in ipairs(helpLineLabels_ or {}) do
            SetLabelFont(lbl, compact and 12 or 16)
        end
        if Menu._ui.helpHeadingLabel then SetLabelFont(Menu._ui.helpHeadingLabel, compact and 12 or 14) end
        for _, cap in ipairs(Menu._ui.helpCaptionLabels or {}) do
            if cap.SetFontSize then cap:SetFontSize(compact and 12 or 14) end
        end
        if Menu._ui.helpControlsBox then
            Menu._ui.helpControlsBox:SetProp("paddingVertical", compact and 5 or 8)
        end
        if helpOkButton_ then
            helpOkButton_:SetProp("height", compact and 44 or 48)
            helpOkButton_:SetProp("fontSize", compact and 13 or 16)
        end
        local prevBtn = Menu._ui.helpPrevButton
        if prevBtn then
            prevBtn:SetProp("height", compact and 38 or 42)
            prevBtn:SetProp("fontSize", compact and 13 or 15)
        end
        local nextBtn = Menu._ui.helpNextButton
        if nextBtn then
            nextBtn:SetProp("height", compact and 38 or 42)
            nextBtn:SetProp("fontSize", compact and 13 or 15)
        end
    end
    if modeHelpCard_ then
        modeHelpCard_:SetProp("padding", compact and 12 or 20)
        modeHelpCard_:SetProp("gap", compact and 4 or 8)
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

---@param state integer 0=选角（主界面/BP） 1=倒计时 2=对局 3=结算
function Menu.SetState(state)
    local prev = state_
    state_ = state
    Menu.RefreshSafeArea()
    -- 离开选角或回到选角时都回到精简主界面；BP 选角每次点「选角与模式」重新进入
    if state ~= 0 or prev ~= 0 then
        ApplyScreen("home")
    end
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
        if Menu._ui.fr.panel and Menu._ui.fr.visible then
            Menu._ui.fr.visible = false
            Menu._ui.fr.panel:SetVisible(false)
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

---@param mode string "solo"|"online"|"ranked"|"duel"|"brawl"
function Menu.SetMode(mode)
    mode_ = (mode == "online" or mode == "ranked" or mode == "duel" or mode == "brawl") and mode or "solo"
    if modeButton_ then modeButton_:SetText(Menu.ModeText()) end
    if difficultyButton_ then difficultyButton_:SetVisible(mode_ == "solo" or mode_ == "duel" or mode_ == "brawl") end
    if confirmButton_ then confirmButton_:SetText(Menu.ConfirmText()) end
    if modeHintLabel_ then
        modeHintLabel_:SetVisible(mode_ == "online" and onModeChange_ ~= nil)
    end
    RefreshBPSlotVisibility()
    RefreshHomeInfo()
end

--- 主界面四个模式按钮高亮：当前模式用提亮态（hover 贴图），其余普通态
function Menu.RefreshHomeModeButtons()
    for _, item in ipairs(Menu._ui.homeModeButtons or {}) do
        local t = BTN_TONES[item.tone]
        if t ~= nil and item.btn ~= nil and item.btn.SetProp ~= nil then
            local selected = item.id == mode_
            item.btn:SetProp("backgroundImage", selected and t.imgHover or t.imgNormal)
        end
    end
end

--- 主界面模式按钮点击（乱斗 / 单挑 / AI 对战 / 排位赛）
--- 乱斗、单挑、AI 对战：切换模式后直接以当前角色 + 当前难度开局；
--- 排位赛：进入 BP 选角，确认后按排位路由（人少回落本地 AI，钻石及以上/人多走联机）。
---@param id string "brawl"|"duel"|"solo"|"ranked"
---@return boolean
function Menu.ClickHomeMode(id)
    local want = (id == "brawl" and "brawl") or (id == "duel" and "duel")
        or (id == "ranked" and "ranked") or (id == "solo" and "solo") or nil
    if want == nil or screen_ ~= "home" then return false end
    -- 联机客户端首页：乱斗/单挑/AI 对战切到本地单机对应模式；排位赛留在联机客户端走排位匹配
    if onModeChange_ == nil and onLocalMode_ ~= nil and want ~= "ranked" then
        Sfx.Play("ui_click")
        onLocalMode_(want)
        return true
    end
    Sfx.Play("ui_click")
    Menu.SetMode(want)
    if onModeChange_ ~= nil then onModeChange_(want) end
    if want == "ranked" then
        return Menu.EnterBP()
    end
    return Menu.StartQuickBattle()
end

--- 切换模式
--- 单机：solo → duel → brawl → online → solo；
--- 联机客户端：点模式按钮切到本地单机（人机/单挑/乱斗，全部用本地 Sim + 乱斗大地图）
---@return string 切换后的模式
function Menu.ToggleMode()
    if onModeChange_ == nil then
        if onLocalMode_ ~= nil and mode_ == "online" then
            Sfx.Play("ui_confirm")
            onLocalMode_("solo")
            return "solo"
        end
        Menu.ShowModeHelp()
        return mode_
    end
    -- 模式循环：人机对战 → 单挑 1v1 → 乱斗 3v3 → 联机匹配 → 人机对战
    local nextMode = ({ solo = "duel", duel = "brawl", brawl = "online", online = "solo" })[mode_] or "solo"
    Sfx.Play("ui_switch")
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

-- ----------------------------------------------------------------------------
-- 主界面 → BP 选角（只选不Ban）→ 确认开局
-- ----------------------------------------------------------------------------

---@return string "home"|"bp"
function Menu.GetScreen()
    return screen_
end

---@return boolean
function Menu.IsBPVisible()
    return screen_ == "bp" and bpPanel_ ~= nil and bpPanel_:IsVisible()
end

--- 进入 BP 选角界面：随机生成队友/对手选角并刷新界面。单机入口切到联机匹配时只弹模式说明
---@return boolean entered
function Menu.EnterBP()
    if screen_ == "bp" then return true end
    if mode_ == "online" and onModeChange_ ~= nil then
        Menu.ShowModeHelp()
        return false
    end
    if not onStart_ then return false end
    Sfx.Play("ui_click")
    RollBPPicks()
    ApplyScreen("bp")
    return true
end

--- 从 BP 选角返回主界面（保留已选角色）
function Menu.BackToHome()
    if screen_ == "home" then return end
    Sfx.Play("ui_back")
    ApplyScreen("home")
end

--- 点击角色（与点选角卡等价，供自动化验证）
---@param charId string
---@return string 当前选中角色
function Menu.PickChar(charId)
    if type(charId) ~= "string" then return selected_ end
    local c = Settings.GetCharacter(charId)
    if c == nil or c.id ~= charId then return selected_ end
    if selected_ ~= charId then Sfx.Play("ui_select") end
    selected_ = charId
    bpPicks_[1] = charId
    Menu.RefreshSelection()
    return selected_
end

--- BP 确认选择：把 6 席选角交给开局回调（onStart_ 内可读 Menu.GetBPPicks()）
function Menu.ConfirmPick()
    if screen_ ~= "bp" then return end
    Sfx.Play("ui_confirm")
    if onStart_ then onStart_(selected_, nil) end
end

--- 与点击「开始游戏 / 确认选择」等价的入口（供自动化验证）：
--- 主界面 → 进入 BP 选角；BP 界面 → 确认选择开始对局
function Menu.ClickStart()
    if screen_ == "home" then
        Menu.EnterBP()
    else
        Menu.ConfirmPick()
    end
end

--- 主界面「AI 对战」直接开局：当前为人机/单挑/乱斗模式时跳过选角页，
--- 使用当前角色 + 当前 AI 难度，随机补齐队友与对手（BP 选角仍可从「选角与模式」进入）
---@return boolean started 是否已发出开局（联机/排位不在此直接开）
function Menu.StartQuickBattle()
    if screen_ ~= "home" then return false end
    if mode_ ~= "solo" and mode_ ~= "duel" and mode_ ~= "brawl" then return false end
    if onStart_ == nil then return false end
    Sfx.Play("ui_confirm")
    RollBPPicks()
    onStart_(selected_, nil)
    return true
end

--- 主界面大号主按钮点击：AI 对战类模式直接开局；联机/排位仍走 BP 选角（联机弹模式说明）
function Menu.ClickHomeStart()
    if screen_ ~= "home" then
        Menu.ClickStart()
        return
    end
    if Menu.StartQuickBattle() then return end
    Menu.ClickStart()
end

--- 主界面「选角与模式」入口：进入 BP 选角页（换角色 / 调 AI 难度 / 切换单挑、乱斗、联机）
--- 当前若停留在联机说明模式，先切回人机再进选角页，避免在选角页再次被模式说明拦截
---@return boolean entered
function Menu.OpenPickScreen()
    if screen_ == "bp" then return true end
    if screen_ ~= "home" then return false end
    if mode_ == "online" and onModeChange_ ~= nil then
        Menu.SetMode("solo")
        onModeChange_("solo")
    end
    return Menu.EnterBP()
end

---@return string[] BP 6 席选角拷贝：[1..3]=蓝方（1 是你） [4..6]=红方
function Menu.GetBPPicks()
    local out = {}
    for i = 1, 6 do out[i] = bpPicks_[i] end
    return out
end

--- 验证/调试：直接指定 BP 6 席选角（picks[1] 同步为你的当前选择）
---@param picks table
function Menu.SetBPPicks(picks)
    if type(picks) ~= "table" then return end
    if type(picks[1]) == "string" then
        local c = Settings.GetCharacter(picks[1])
        if c ~= nil and c.id == picks[1] then selected_ = picks[1] end
    end
    for i = 2, 6 do
        if type(picks[i]) == "string" then
            local c = Settings.GetCharacter(picks[i])
            if c ~= nil and c.id == picks[i] then
                bpPicks_[i] = picks[i]
            end
        end
    end
    bpPicks_[1] = selected_
    Menu.RefreshSelection()
end

---@return table BP 选角状态快照（供验证脚本）：
--- { screen, selected, homeVisible, bpVisible, pickCount, pickCols, pickRows, pickItemW, pickItemH,
---   pickHorizontal, visibleSlotCount, confirmText, picks,
---   slots = { [1..6] = { index, camp, isYou, charId, tone, name, hasArrow, arrowVisible } } }
function Menu.GetBPState()
    local slots = {}
    local visibleCount = 0
    for i = 1, 6 do
        local s = bpSlots_[i]
        if s ~= nil then
            local vis = (s.card ~= nil and s.card.IsVisible ~= nil) and s.card:IsVisible() or false
            if vis then visibleCount = visibleCount + 1 end
            slots[i] = {
                index = i,
                camp = s.camp,
                isYou = s.isYou,
                charId = s.charId,
                tone = s.toneKey,
                name = s.nameLabel and s.nameLabel.props.text or nil,
                hasArrow = (s.arrow ~= nil),
                arrowVisible = (s.arrow ~= nil) and s.arrow:IsVisible(),
                visible = vis,
            }
        end
    end
    local pickLayout = Menu._bpPickLayout
    local pickScroll = Menu._ui.bpPickScroll
    local pickScrollH, pickScrollY, pickContentH = 0, 0, 0
    if pickScroll ~= nil then
        if pickScroll.GetLayout ~= nil then
            local sl = pickScroll:GetLayout()
            pickScrollH = sl and sl.h or 0
        end
        if pickScroll.GetScroll ~= nil then
            local _, sy = pickScroll:GetScroll()
            pickScrollY = sy or 0
        end
        if pickScroll.GetContentSize ~= nil then
            local _, ch = pickScroll:GetContentSize()
            pickContentH = ch or 0
        end
    end
    return {
        screen = screen_,
        selected = selected_,
        homeVisible = homePanel_ ~= nil and homePanel_:IsVisible(),
        bpVisible = bpPanel_ ~= nil and bpPanel_:IsVisible(),
        pickCount = #pickCardList_,
        pickCols = pickLayout and pickLayout.cols or 0,
        pickRows = pickLayout and pickLayout.rows or 0,
        pickItemW = pickLayout and pickLayout.itemW or 0,
        pickItemH = pickLayout and pickLayout.itemH or 0,
        pickGridH = pickLayout and pickLayout.gridH or 0,
        pickHorizontal = pickLayout ~= nil and pickLayout.horizontal == true,
        pickScrollH = pickScrollH,
        pickContentH = pickContentH,
        pickScrollY = pickScrollY,
        visibleSlotCount = visibleCount,
        confirmText = confirmButton_ ~= nil and confirmButton_.props and confirmButton_.props.text or nil,
        picks = Menu.GetBPPicks(),
        slots = slots,
    }
end

---@return table 主界面状态快照（供验证脚本）：
--- { screen, homeVisible, attractBackdrop, backdropImage, scrimAlpha, startText, pickEntryText, modeTag, charText, coinsText, dockCount, dockTexts }
--- attractBackdrop/backdropImage/scrimAlpha 用于断言主界面背景是实时演示对局而非不透明贴图
function Menu.GetHomeState()
    local sp = selectPanel_ and selectPanel_.props or {}
    local grad = sp.backgroundGradient
    local scrimAlpha = nil
    if type(grad) == "table" and type(grad.from) == "table" then
        scrimAlpha = grad.from[4]
    end
    local dockTexts = {}
    for i, b in ipairs(secondaryButtons_) do
        dockTexts[i] = b.props and b.props.text or nil
    end
    local modeButtons = {}
    for i, item in ipairs(Menu._ui.homeModeButtons or {}) do
        local text = item.btn and item.btn.props and item.btn.props.text or item.text
        modeButtons[i] = {
            id = item.id,
            text = text,
            selected = item.id == mode_,
            visible = item.btn ~= nil and item.btn:IsVisible(),
        }
    end
    return {
        screen = screen_,
        homeVisible = homePanel_ ~= nil and homePanel_:IsVisible(),
        backdropImage = sp.backgroundImage,
        scrimAlpha = scrimAlpha,
        modeTitle = Menu._ui.homeModeTitle and Menu._ui.homeModeTitle.props
            and Menu._ui.homeModeTitle.props.text or nil,
        logoImage = Menu._ui.homeLogo and Menu._ui.homeLogo.props
            and Menu._ui.homeLogo.props.backgroundImage or nil,
        logoVisible = Menu._ui.homeLogo ~= nil and Menu._ui.homeLogo:IsVisible(),
        modeButtons = modeButtons,
        modeCount = #modeButtons,
        charText = homeCharLabel_ and homeCharLabel_.props and homeCharLabel_.props.text or nil,
        coinsText = homeCoinsLabel_ and homeCoinsLabel_.props and homeCoinsLabel_.props.text or nil,
        dockCount = #secondaryButtons_,
        dockTexts = dockTexts,
    }
end

function Menu.ShowModeHelp()
    Sfx.Play("ui_open")
    local lines = Text.modeHelpLinesSolo
    if mode_ == "online" then
        lines = Text.modeHelpLinesOnline
    elseif mode_ == "ranked" then
        lines = Text.modeHelpLinesRanked or Text.modeHelpLinesOnline
    end
    for i, lbl in ipairs(modeHelpLabels_) do
        local line = lines[i]
        lbl:SetText(line or "")
        lbl:SetVisible(line ~= nil)
    end
    modeHelpVisible_ = true
    if modeHelpPanel_ then modeHelpPanel_:SetVisible(true) end
end

function Menu.HideModeHelp()
    if modeHelpVisible_ then Sfx.Play("ui_close") end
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
-- 好友房面板（房号邀请 + 自选模式/AI 数 + 房间列表）
-- ----------------------------------------------------------------------------

--- 服务端推送房间状态（Code 为空表示已离房）
function Menu.ShowFriendRoom(state)
    if type(state) ~= "table" then return end
    Menu._ui.fr.state = state
    local fr = Menu._ui.fr
    if fr == nil then return end
    local code = state.code or ""
    local isDed = (state.dedicated == true) or fr.dedicated == true
    if code == "" then
        Menu._ui.fr.state = nil
        fr.dedicated = false
        if fr.roomRow == nil then return end
        Menu.HideFriendRoom()
        fr.roomRow:SetVisible(false)
        fr.lobbyRow:SetVisible(true)
        if fr.leaveButton then fr.leaveButton:SetVisible(false) end
        return
    end
    if state_ ~= 0 or fr.roomRow == nil then
        -- 对局中只缓存状态，不把房间浮层盖到战斗画面上
        return
    end
    if isDed or fr.visible then
        fr.visible = true
        if fr.panel then fr.panel:SetVisible(true) end
        fr.roomRow:SetVisible(true)
        fr.lobbyRow:SetVisible(false)
        if fr.leaveButton then fr.leaveButton:SetVisible(true) end
        fr.msgLabel:SetText("")
        if isDed then
            fr.codeLabel:SetText(Text.friendRoomDedicatedTitle)
            fr.tipLabel:SetText(Text.friendRoomDedicatedTip)
            fr.leaveButton:SetText(Text.friendRoomReturnLobby)
        else
            fr.codeLabel:SetText(string.format(Text.friendRoomCodeFormat, code))
            fr.tipLabel:SetText(Text.friendRoomInviteTip)
            fr.leaveButton:SetText(Text.friendRoomLeave)
        end
        fr.tipLabel:SetVisible(true)
        if fr.closeButton then fr.closeButton:SetVisible(not isDed) end
    else
        return
    end
    fr.modeLabel:SetText(string.format(Text.friendRoomModeFormat, Menu._ui.FriendModeText(state.mode)))
    local maxBots = math.max(0, (state.max or 6) - (state.count or 1))
    fr.botsLabel:SetText(string.format(Text.friendRoomBotsFormat,
        math.min(state.bots or 0, maxBots)))
    local names = {}
    for item in string.gmatch(state.members or "", "([^,]+)") do
        local uid = string.match(item, "^(%d+)")
        if uid ~= nil then
            names[#names + 1] = "#" .. string.sub(uid, -4)
        end
    end
    fr.membersLabel:SetText(string.format(Text.friendRoomMembersFormat,
        state.count or #names, state.max or 6, table.concat(names, "  ")))
    fr.hostRow:SetVisible(state.me == true)
    fr.guestRow:SetVisible(state.me ~= true)
    fr.modeButton:SetText(string.format(Text.friendRoomModeCycle, Menu._ui.FriendModeText(state.mode)))
end

--- 平台专属好友服：进入游戏后立即打开准备面板（首包 RoomState 到达前先显示等待提示）
function Menu.OpenFriendRoomDedicated()
    local fr = Menu._ui.fr
    if fr == nil then return end
    fr.dedicated = true
    fr.visible = true
    if fr.panel then fr.panel:SetVisible(true) end
    if fr.closeButton then fr.closeButton:SetVisible(false) end
    if fr.lobbyRow then fr.lobbyRow:SetVisible(false) end
    if fr.leaveButton and fr.leaveButton.SetText then fr.leaveButton:SetText(Text.friendRoomReturnLobby) end
    if fr.leaveButton and fr.leaveButton.SetVisible then fr.leaveButton:SetVisible(true) end
    if fr.roomRow then fr.roomRow:SetVisible(false) end
    if fr.msgLabel then fr.msgLabel:SetText(Text.friendRoomJoining) end
end

function Menu.HideFriendRoom()
    Menu._ui.fr.visible = false
    if Menu._ui.fr.panel then Menu._ui.fr.panel:SetVisible(false) end
end

---@return boolean
function Menu.IsFriendRoomVisible()
    return Menu._ui.fr.visible
end

---@return table|nil
function Menu.GetFriendRoomState()
    return Menu._ui.fr.state
end

--- 打开/关闭好友房面板；打开时顺便刷新房间列表
function Menu.ToggleFriendRoom()
    if Menu._ui.fr.callbacks == nil or Menu._ui.fr.roomRow == nil then return end
    if Menu._ui.fr.dedicated == true then return end
    if Menu._ui.fr.visible then
        Menu.HideFriendRoom()
        return
    end
    if state_ ~= 0 then return end
    Menu._ui.fr.visible = true
    if Menu._ui.fr.panel then Menu._ui.fr.panel:SetVisible(true) end
    local fr = Menu._ui.fr
    if fr ~= nil then
        fr.msgLabel:SetText("")
        if Menu._ui.fr.state ~= nil and Menu._ui.fr.state.code ~= nil and Menu._ui.fr.state.code ~= ""
            and Menu._ui.fr.state.status ~= "playing" then
            fr.roomRow:SetVisible(true)
            fr.lobbyRow:SetVisible(false)
        else
            fr.roomRow:SetVisible(false)
            fr.lobbyRow:SetVisible(true)
        end
    end
    Menu.FriendRoomRefreshList()
end

function Menu.FriendRoomCreate()
    if Menu._ui.fr.callbacks == nil or Menu._ui.fr.callbacks.create == nil then return end
    local fr = Menu._ui.fr
    if fr ~= nil then fr.msgLabel:SetText("") end
    Menu._ui.fr.callbacks.create("team", 5)
end

function Menu.FriendRoomJoin()
    if Menu._ui.fr.callbacks == nil or Menu._ui.fr.callbacks.join == nil then return end
    local fr = Menu._ui.fr
    local code = string.gsub(fr and fr.joinInput or "", "%s", "")
    if not string.match(code, "^%d+$") then
        if fr ~= nil then fr.msgLabel:SetText(Text.friendRoomCodeHint) end
        return
    end
    if fr ~= nil then fr.msgLabel:SetText("") end
    Menu._ui.fr.callbacks.join(code)
end

function Menu.FriendRoomRefreshList()
    if Menu._ui.fr.callbacks == nil or Menu._ui.fr.callbacks.list == nil then return end
    Menu._ui.fr.callbacks.list()
end

--- 服务端下发可加入房间列表，重建列表按钮
function Menu.ShowFriendRoomList(list)
    Menu._ui.fr.roomList = list or {}
    local fr = Menu._ui.fr
    if fr == nil or fr.listBox == nil then return end
    fr.listBox:ClearChildren()
    if #Menu._ui.fr.roomList == 0 then
        fr.listBox:AddChild(UI.Label {
            text = Text.friendRoomListEmpty, fontSize = 13,
            fontColor = BROWN_TEXT, textAlign = "center",
        })
        return
    end
    for _, room in ipairs(Menu._ui.fr.roomList) do
        local label = string.format("#%s  %s  AI %d  (%d/%d)",
            tostring(room.code), Menu._ui.FriendModeText(room.mode),
            room.bots or 0, room.count or 0, room.max or 6)
        fr.listBox:AddChild(UI.Button(SmoothButton("blue", {
            text = label, fontSize = 14, height = 36,
            onClick = function()
                if Menu._ui.fr.callbacks and Menu._ui.fr.callbacks.join then
                    Menu._ui.fr.callbacks.join(tostring(room.code))
                end
            end,
        })))
    end
end

function Menu.ShowFriendRoomError(msg)
    local fr = Menu._ui.fr
    if fr ~= nil and fr.msgLabel ~= nil then
        fr.msgLabel:SetText(msg or "房间操作失败")
    end
end

Menu._ui.FriendRoomConfigCurrent = function()
    if Menu._ui.fr.state == nil or Menu._ui.fr.state.me ~= true or Menu._ui.fr.state.code == nil or Menu._ui.fr.state.code == "" then
        return nil
    end
    return Menu._ui.fr.state
end

function Menu.FriendRoomCycleMode()
    local st = Menu._ui.FriendRoomConfigCurrent()
    if st == nil or Menu._ui.fr.callbacks == nil or Menu._ui.fr.callbacks.config == nil then return end
    local idx = 1
    for i, m in ipairs(Menu._ui.fr.modeOrder) do
        if m == st.mode then idx = i; break end
    end
    local mode = Menu._ui.fr.modeOrder[(idx % #Menu._ui.fr.modeOrder) + 1]
    local bots = math.min(st.bots or 0,
        math.max(0, ((mode == "duel" and 2 or 6) - 1) + 1 - (st.count or 1)))
    Menu._ui.fr.callbacks.config(mode, bots)
end

function Menu.FriendRoomChangeBots(delta)
    local st = Menu._ui.FriendRoomConfigCurrent()
    if st == nil or Menu._ui.fr.callbacks == nil or Menu._ui.fr.callbacks.config == nil then return end
    local maxBots = math.max(0, ((st.mode == "duel" and 2 or 6) - 1) + 1 - (st.count or 1))
    local bots = math.max(0, math.min(maxBots, (st.bots or 0) + delta))
    Menu._ui.fr.callbacks.config(st.mode, bots)
end

function Menu.FriendRoomStart()
    local st = Menu._ui.FriendRoomConfigCurrent()
    if st == nil or Menu._ui.fr.callbacks == nil or Menu._ui.fr.callbacks.start == nil then return end
    Menu._ui.fr.callbacks.start(selected_)
end

-- ----------------------------------------------------------------------------
-- 皮肤商店面板
-- ----------------------------------------------------------------------------

function Menu.ShowShop()
    shopVisible_ = true
    Sfx.Play("ui_open")
    wheelMsg_ = ""
    wheelLastResult_ = nil
    if wheelResultLabel_ then wheelResultLabel_:SetText("") end
    Menu.SetShopTab("skins")
    if shopScroll_ and shopScroll_.ScrollToTop then shopScroll_:ScrollToTop() end
    Menu.RefreshCoins()
    if shopPanel_ then shopPanel_:SetVisible(true) end
end

function Menu.ShowSettings()
    if not settingsVisible_ then Sfx.Play("ui_open") end
    settingsVisible_ = true
    if settingsPanel_ then settingsPanel_:SetProp("visible", true) end
end

function Menu.HideSettings()
    if settingsVisible_ then Sfx.Play("ui_close") end
    settingsVisible_ = false
    if settingsPanel_ then settingsPanel_:SetProp("visible", false) end
end

function Menu.IsSettingsVisible()
    return settingsVisible_
end

--- 打开全服天梯榜（本构建云端未接入时显示离线文案）
function Menu.ShowLeaderboard()
    local b = Menu.board
    if b == nil or b.panel == nil then return end
    if not b.visible then Sfx.Play("ui_open") end
    b.visible = true
    b.rows = {}
    b.myRank = nil
    b.statusText = Text.leaderboardLoading
    b.panel:SetProp("visible", true)
    for i = 1, #b.rowLabels do
        b.rowLabels[i]:SetProp("visible", false)
        b.rowLabels[i]:SetText("")
    end
    b.status:SetText(b.statusText)
    Menu.RefreshExchange()
    if b.exchangeMsg ~= nil then b.exchangeMsg:SetText("") end

    local function setStatus(t)
        b.statusText = t
        b.status:SetText(t)
    end

    local CloudRank = require("core.CloudRank")
    if not CloudRank.Available() then
        setStatus(Text.leaderboardUnavailable)
        return
    end

    local function renderStatus()
        if #b.rows == 0 then return end
        setStatus(string.format(Text.leaderboardStatusFormat,
            #b.rows, b.myRank and tostring(b.myRank) or Text.leaderboardNotRanked))
    end

    CloudRank.FetchMyRank(function(ok, rank)
        b.myRank = (ok and type(rank) == "number" and rank > 0) and rank or nil
        renderStatus()
        pcall(function() Sfx.OnLeaderboardRefreshed(b.myRank) end)
    end)

    CloudRank.FetchLeaderboard(10, function(ok, rows)
        if not ok then
            setStatus(Text.leaderboardFailed)
            return
        end
        b.rows = rows or {}
        if #b.rows == 0 then
            setStatus(Text.leaderboardEmpty)
            return
        end
        for i = 1, #b.rowLabels do
            local row = b.rows[i]
            local lbl = b.rowLabels[i]
            if row == nil then
                lbl:SetProp("visible", false)
            else
                local name = (row.nickname ~= nil and row.nickname ~= "")
                    and row.nickname or Text.leaderboardUnknownName
                lbl:SetText(string.format(Text.leaderboardRowFormat,
                    row.rank, name, row.points, row.wins))
                lbl:SetProp("visible", true)
            end
        end
        renderStatus()
    end)
end

--- 刷新钻石兑金币信息行
function Menu.RefreshExchange()
    local b = Menu.board
    if b == nil or b.exchangeInfo == nil then return end
    local u = Profile.GetExchangeUsage()
    local E = Settings.Rewards.Exchange
    b.exchangeInfo:SetText(string.format(Text.exchangeInfoFormat,
        Profile.GetDiamonds(), E.CoinsPerDiamond, u.dailyLeft, u.weeklyLeft))
end

--- 钻石兑金币（一次 5 钻；额度由 Profile / RewardService 校验）
function Menu.DoExchange()
    local b = Menu.board
    local n = 5
    local res, reason = Profile.ExchangeDiamonds(n)
    if b ~= nil and b.exchangeMsg ~= nil then
        if res ~= nil then
            b.exchangeMsg:SetText(string.format(Text.exchangeOkFormat, n, res.coins))
        else
            b.exchangeMsg:SetText(Text.exchangeFailFormat)
            Sfx.Play("ui_error")
        end
    end
    if res ~= nil then pcall(function() Sfx.OnExchangeSuccess() end) end
    Menu.RefreshExchange()
    pcall(function() Menu.RefreshCoins() end)
end

function Menu.HideLeaderboard()
    local b = Menu.board
    if b == nil then return end
    if b.visible then Sfx.Play("ui_close") end
    b.visible = false
    if b.panel ~= nil then b.panel:SetProp("visible", false) end
end

function Menu.IsLeaderboardVisible()
    return Menu.board ~= nil and Menu.board.visible == true
end

---@return table
function Menu.GetLeaderboardState()
    local b = Menu.board or {}
    return {
        visible = b.visible == true,
        rows = b.rows or {},
        myRank = b.myRank,
        status = b.statusText or "",
    }
end

function Menu.ShowExitConfirm()
    if not exitVisible_ then Sfx.Play("ui_open") end
    exitVisible_ = true
    if exitPanel_ then exitPanel_:SetProp("visible", true) end
end

function Menu.HideExitConfirm()
    if exitVisible_ then Sfx.Play("ui_close") end
    exitVisible_ = false
    if exitPanel_ then exitPanel_:SetProp("visible", false) end
end

function Menu.IsExitConfirmVisible()
    return exitVisible_
end

function Menu.HideShop()
    if shopVisible_ then Sfx.Play("ui_close") end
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
    local scrollY, contentH, viewH, canScroll = 0, 0, 0, false
    if shopScroll_ then
        if shopScroll_.GetScroll then
            local _, sy = shopScroll_:GetScroll()
            scrollY = sy or 0
        end
        if shopScroll_.GetContentSize then
            local _, ch = shopScroll_:GetContentSize()
            contentH = ch or 0
        end
        if shopScroll_.GetLayout then
            local l = shopScroll_:GetLayout()
            viewH = (l and l.h) or 0
        end
        canScroll = contentH > viewH + 1
    end
    local layout = shopLayout_
    local ownedIds, unownedIds = {}, {}
    for _, s in ipairs(skins) do
        if s.owned then ownedIds[#ownedIds + 1] = s.id else unownedIds[#unownedIds + 1] = s.id end
    end
    return {
        visible = shopVisible_,
        coins = Profile.GetCoins(),
        diamonds = Profile.GetDiamonds(),
        message = shopMsg_ or "",
        lastResult = shopLastResult_ or "",
        tab = shopTab_,
        skins = skins,
        scrollY = scrollY,
        contentHeight = contentH,
        viewHeight = viewH,
        canScroll = canScroll,
        cardCount = #(shopCards_ or {}),
        mobile = IsNativeMobile_ == true,
        compact = lastDensity_ ~= nil and lastDensity_.compact == true,
        columns = layout and layout.cols or 0,
        itemWidth = layout and layout.itemW or 0,
        portrait = layout and layout.portrait or 0,
        cardWidth = layout and layout.cardW or 0,
        cardHeight = layout and layout.cardH or 0,
        buttonHeight = layout and layout.btnH or 0,
        titleFont = layout and layout.titleFont or 0,
        wheelStage = layout and layout.wheelStage or 0,
        ownedCount = #ownedIds,
        unownedCount = #unownedIds,
        ownedIds = ownedIds,
        unownedIds = unownedIds,
        ownedHeaderText = Menu._ui.shopOwnedHeader ~= nil and Menu._ui.shopOwnedHeader.props ~= nil
            and Menu._ui.shopOwnedHeader.props.text or "",
        unownedHeaderText = Menu._ui.shopUnownedHeader ~= nil and Menu._ui.shopUnownedHeader.props ~= nil
            and Menu._ui.shopUnownedHeader.props.text or "",
    }
end

---@return string
function Menu.GetShopTab()
    return shopTab_
end

---@return table
function Menu.GetWheelState()
    local recs = Profile.Records()
    local prizes = {}
    for i, p in ipairs(Settings.Wheel.Prizes) do
        prizes[i] = { id = p.id, kind = p.kind, amount = p.amount, weight = p.weight, label = p.label }
    end
    local last = nil
    if wheelLastResult_ ~= nil then
        local results = {}
        for i, r in ipairs(wheelLastResult_.results or {}) do
            results[i] = {
                index = r.index, segment = r.segment, prizeId = r.prizeId, kind = r.kind,
                label = r.label, amount = r.amount, angle = r.angle,
                skinId = r.skinId, skinName = r.skinName, charId = r.charId,
                coins = r.coins, diamonds = r.diamonds, duplicate = r.duplicate,
            }
        end
        last = {
            count = wheelLastResult_.count, cost = wheelLastResult_.cost,
            prize = results[#results], results = results,
            coinsWon = wheelLastResult_.coinsWon, diamondsWon = wheelLastResult_.diamondsWon,
        }
    end
    return {
        visible = shopVisible_ and shopTab_ == "wheel",
        tab = shopTab_,
        cost = Settings.Wheel.Cost,
        cost10 = Settings.Wheel.Cost10,
        diamondBalance = Profile.GetDiamonds(),
        coinBalance = Profile.GetCoins(),
        spins = recs.wheelSpins or 0,
        rotation = wheelRot_,
        busy = wheelAnim_ ~= nil,
        animating = wheelAnim_ ~= nil,
        animStarts = wheelAnimStarts_,
        animationDuration = Settings.Wheel.AnimationDuration or 2.6,
        minTurns = Settings.Wheel.MinTurns or 3,
        message = wheelMsg_ or "",
        lastResult = last,
        prizes = prizes,
        stageSize = shopLayout_ and shopLayout_.wheelStage or 0,
    }
end

--- 测试钩子：强制顶部信息区按手机/电脑档位布局（nil 恢复自动检测）
---@param v boolean|nil
function Menu.SetMobileOverride(v)
    mobileOverride_ = v
    ApplyDensity()
end

---@return boolean
function Menu.IsMobileLayout()
    return IsNativeMobile_ == true
end

--- 顶部信息区当前尺寸（供自动化验证手机/电脑差异）
---@return table
function Menu.GetTopBarState()
    local function prop(w, k)
        if w == nil or w.props == nil then return nil end
        return w.props[k]
    end
    local layout = shopLayout_
    return {
        mobile = IsNativeMobile_ == true,
        compact = lastDensity_ ~= nil and lastDensity_.compact == true,
        avatar = prop(homeAvatarBox_, "width"),
        portrait = prop(homePortrait_, "width"),
        avatarClickable = prop(homeAvatarBox_, "pointerEvents") == "auto"
            and type(homeAvatarBox_ ~= nil and homeAvatarBox_.props ~= nil and homeAvatarBox_.props.onClick) == "function",
        avatarCharId = selected_,
        avatarSkinId = Profile.GetEquippedSkinId(selected_),
        nameFont = prop(homeNameLabel_, "fontSize"),
        badgeWidth = prop(homeCoinBadge_, "width"),
        badgeHeight = prop(homeCoinBadge_, "height"),
        badgeIcon = homeCoinBadge_ and prop(homeCoinBadge_.icon_, "width") or nil,
        badgeFont = prop(homeCoinsLabel_, "fontSize"),
        badgeLabelWidth = prop(homeCoinsLabel_, "width"),
        diamondBadgeWidth = prop(homeDiamondBadge_, "width"),
        bpBadgeWidth = prop(bpCoinBadge_, "width"),
        bpBadgeHeight = prop(bpCoinBadge_, "height"),
        bpBadgeIcon = bpCoinBadge_ and prop(bpCoinBadge_.icon_, "width") or nil,
        bpBadgeFont = prop(coinsLabel_, "fontSize"),
        shopButtonHeight = layout and layout.btnH or nil,
        shopBtnWidth = layout and layout.btnW or nil,
        shopCloseWidth = prop(shopCloseButton_, "width"),
        shopCloseHeight = prop(shopCloseButton_, "height"),
        shopTabHeight = prop(shopTabButtons_.skins, "height"),
    }
end

--- 左上角玩家头像状态（供自动化验证点击切换 / 命中测试）
---@return table
function Menu.GetHomeAvatarState()
    local st = {
        selected = selected_,
        skinId = Profile.GetEquippedSkinId(selected_),
        clickable = false,
        rect = nil,
        portraitImage = homePortrait_ ~= nil and homePortrait_.props ~= nil
            and homePortrait_.props.backgroundImage or nil,
        hasWoodFrame = homeLevelInfo_ ~= nil and homeLevelInfo_.frame ~= nil,
        portraitPointersNone = homePortrait_ ~= nil and homePortrait_.props ~= nil
            and homePortrait_.props.pointerEvents == "none",
    }
    if homeAvatarBox_ ~= nil and homeAvatarBox_.props ~= nil then
        st.clickable = type(homeAvatarBox_.props.onClick) == "function"
            and homeAvatarBox_.props.pointerEvents ~= "none"
        if homeAvatarBox_.GetAbsoluteLayout ~= nil then
            local l = homeAvatarBox_:GetAbsoluteLayout()
            if l ~= nil then st.rect = { x = l.x, y = l.y, w = l.w, h = l.h } end
        end
    end
    return st
end

---@return integer
function Menu.GetCoinsShown()
    return coins_
end

-- ----------------------------------------------------------------------------
-- 玩法说明 / 离线 / 音量
-- ----------------------------------------------------------------------------

--- 按当前页刷新帮助面板的分页内容/页码/翻页按钮（最后一页主按钮变为「新手教程」）
function Menu.ApplyHelpPage()
    local u = Menu._ui
    local pages = u.helpPages or {}
    local count = #pages
    if count <= 0 then return end
    local idx = math.max(1, math.min(count, u.helpPageIndex or 1))
    u.helpPageIndex = idx
    local page = pages[idx]
    if u.helpPageTitleLabel then u.helpPageTitleLabel:SetText(page.title or "") end
    if u.helpGoalLabel then u.helpGoalLabel:SetText(page.text or "") end
    if u.helpPageIndicatorLabel then
        u.helpPageIndicatorLabel:SetText(string.format(Text.helpPageFormat, idx, count))
    end
    if u.helpPrevButton then
        u.helpPrevButton:SetVisible(idx > 1)
    end
    if u.helpNextButton then
        u.helpNextButton:SetText(idx >= count and Text.helpTutorialButton or Text.helpNext)
    end
end

--- 帮助面板「上一页」
---@return boolean
function Menu.HelpPrevPage()
    local u = Menu._ui
    if (u.helpPageIndex or 1) <= 1 then return false end
    u.helpPageIndex = u.helpPageIndex - 1
    Menu.ApplyHelpPage()
    return true
end

--- 帮助面板「下一页」：未到最后一页翻页；最后一页（按钮=新手教程）直接进入新手教程关卡
---@return string "page"|"tutorial"|"none"
function Menu.HelpNextPage()
    local u = Menu._ui
    local count = #(u.helpPages or {})
    local idx = u.helpPageIndex or 1
    if idx < count then
        u.helpPageIndex = idx + 1
        Menu.ApplyHelpPage()
        return "page"
    end
    if Menu.StartTutorialFromHelp() then return "tutorial" end
    return "none"
end

--- 玩法说明底部「知道了」：首次未进过新手教程时隐藏，玩家必须翻到最后一页点「新手教程」；
--- 进入一次教程后（Profile.tutorialSeen = true）才显示可点。
function Menu.RefreshHelpOkButton()
    local prof = Profile.Get()
    local seen = prof ~= nil and prof.tutorialSeen == true
    if Menu._ui.helpButtonRow ~= nil then
        Menu._ui.helpButtonRow:SetVisible(seen)
    end
    if helpOkButton_ ~= nil then
        helpOkButton_:SetVisible(seen)
    end
end

function Menu.ShowHelp()
    if not helpVisible_ then Sfx.Play("ui_open") end
    helpVisible_ = true
    Menu._ui.helpPageIndex = 1
    Menu.RefreshHelpPlatform()
    Menu.ApplyHelpPage()
    if helpOkButton_ then
        helpOkButton_:SetText(Text.gotIt)
    end
    Menu.RefreshHelpOkButton()
    if helpPanel_ then helpPanel_:SetVisible(true) end
end

--- 帮助面板点「新手教程」：收起面板并直接进入新手教程关卡（跳过 BP 选角）
---@return boolean started
function Menu.StartTutorialFromHelp()
    if not helpVisible_ then return false end
    Menu.HideHelp()
    if onStart_ == nil then return false end
    Sfx.Play("ui_confirm")
    onStart_(selected_, true, true)
    return true
end

--- 3 秒上手：按平台切换操作插画（桌面只显示键鼠键帽 / 移动端只显示虚拟摇杆与按钮）
function Menu.RefreshHelpPlatform()
    local u = Menu._ui
    local mobile = IsNativeMobile_ == true
    if u.helpDesktopRow ~= nil then u.helpDesktopRow:SetVisible(not mobile) end
    if u.helpMobileRow ~= nil then u.helpMobileRow:SetVisible(mobile) end
    if u.homeControlsLabel ~= nil then
        u.homeControlsLabel:SetText(mobile and Text.controlsShortMobile or Text.controlsShort)
    end
end

--- 3 秒上手状态快照（平台判定、当前可见操作插画与说明文案，供自动化验证）
---@return table
function Menu.GetHelpState()
    local u = Menu._ui
    local function vis(w)
        return w ~= nil and w.props ~= nil and w.props.visible == true
    end
    local function collect(items, key)
        local out = {}
        for _, it in ipairs(items or {}) do
            out[#out + 1] = it[key]
        end
        return out
    end
    local function collectCapWidth(items)
        local out = {}
        for _, it in ipairs(items or {}) do
            local lbl = it.label
            out[#out + 1] = lbl and lbl.props and lbl.props.width or nil
        end
        return out
    end
    -- 说明 Label 多行布局后的自然高度（基准像素）：用于验证一句话没有折成多行碎句
    local function collectCapHeights(items)
        local out = {}
        for _, it in ipairs(items or {}) do
            local lbl = it.label
            local hgt = 0
            if lbl ~= nil then
                hgt = lbl.autoHeightDesiredHeight_ or (lbl.props and lbl.props.height) or 0
            end
            out[#out + 1] = hgt
        end
        return out
    end
    local pages = u.helpPages or {}
    local pageIdx = math.max(1, math.min(#pages, u.helpPageIndex or 1))
    local atLast = #pages > 0 and pageIdx >= #pages
    local function textOf(w)
        return w and w.props and w.props.text or nil
    end
    local function widthOf(w)
        return w and w.props and w.props.width or nil
    end
    local pageTitles, pageTexts, pageBytes = {}, {}, {}
    for _, pg in ipairs(pages) do
        pageTitles[#pageTitles + 1] = pg.title
        pageTexts[#pageTexts + 1] = pg.text
        pageBytes[#pageBytes + 1] = #(pg.text or "")
    end
    return {
        visible = helpVisible_ == true,
        mobile = IsNativeMobile_ == true,
        desktopVisible = vis(u.helpDesktopRow),
        mobileVisible = vis(u.helpMobileRow),
        desktopCount = #(u.helpDesktopItems or {}),
        mobileCount = #(u.helpMobileItems or {}),
        desktopImages = collect(u.helpDesktopItems, "img"),
        mobileImages = collect(u.helpMobileItems, "img"),
        desktopCaptions = collect(u.helpDesktopItems, "cap"),
        mobileCaptions = collect(u.helpMobileItems, "cap"),
        desktopCapWidths = collectCapWidth(u.helpDesktopItems),
        mobileCapWidths = collectCapWidth(u.helpMobileItems),
        desktopCaptionHeights = collectCapHeights(u.helpDesktopItems),
        mobileCaptionHeights = collectCapHeights(u.helpMobileItems),
        -- 分页（目标/抢帽/入库）：当前页、总页数、页码文案、上一页/下一页按钮状态
        page = pageIdx,
        pageCount = #pages,
        pageTitle = textOf(u.helpPageTitleLabel),
        pageText = textOf(u.helpGoalLabel),
        pageIndicatorText = textOf(u.helpPageIndicatorLabel),
        pageTitles = pageTitles,
        pageTexts = pageTexts,
        pageBytes = pageBytes,
        prevVisible = vis(u.helpPrevButton),
        prevText = textOf(u.helpPrevButton),
        nextText = textOf(u.helpNextButton),
        nextIsTutorial = atLast == true and textOf(u.helpNextButton) == Text.helpTutorialButton,
        goalText = textOf(u.helpGoalLabel),
        goalHeight = (u.helpGoalLabel and (u.helpGoalLabel.autoHeightDesiredHeight_
            or (u.helpGoalLabel.props and u.helpGoalLabel.props.height))) or 0,
        okButtonText = helpOkButton_ and helpOkButton_.props and helpOkButton_.props.text or nil,
        okButtonVisible = vis(helpOkButton_),
        okRowVisible = vis(u.helpButtonRow),
        tutorialRequired = not (Profile.Get() ~= nil and Profile.Get().tutorialSeen == true),
    }
end

function Menu.HideHelp()
    if not helpVisible_ then return end
    Sfx.Play("ui_close")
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
