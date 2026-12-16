-- ============================================================================
-- Menu.lua — 选角 / 暂停设置 / 玩法说明 / 结算按钮（urhox-libs/UI 控件）
-- HUD 的 NanoVG 只画分数/计时/倒计时/结算榜单，点击类交互都放这里。
-- ============================================================================

local Settings = require("config.Settings")
local Profile = require("core.Profile")
local SafeArea = require("core.SafeArea")

local UI = require("urhox-libs/UI")

local Menu = {}

local root_ = nil
local selectPanel_ = nil
local overPanel_ = nil
local pausePanel_ = nil
local helpPanel_ = nil
local offlinePanel_ = nil
local offlineLabel_ = nil
local pauseButton_ = nil
local helpButton_ = nil
local difficultyButton_ = nil
local volumeSlider_ = nil
local volumeLabel_ = nil
local muteToggle_ = nil

local onStart_ = nil
local onRestart_ = nil
local onDifficulty_ = nil
local onPause_ = nil
local onResume_ = nil
local onQuitToSelect_ = nil
local onVolume_ = nil
local onToggleMute_ = nil
local onHelpClosed_ = nil

local selected_ = "lazi"
local difficulty_ = nil
local charButtons_ = {}

local state_ = 0          -- 当前对局状态（0 选角 / 1 倒计时 / 2 对局 / 3 结算）
local paused_ = false
local helpVisible_ = false
local helpWasTutorial_ = false
local offlineText_ = ""
local volume_ = 70        -- 0..100
local muted_ = false

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

---@param onStart fun(charId: string)
---@param onRestart fun()
---@param onDifficulty? fun(level: integer) 传入后显示单机 AI 难度切换按钮
---@param initialDifficulty? integer
---@param opts? table {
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
    onHelpClosed_ = opts.onHelpClosed

    local prof = Profile.Get()
    volume_ = opts.initialVolume or prof.volume or 70
    muted_ = opts.initialMuted
    if muted_ == nil then muted_ = prof.muted == true end

    difficulty_ = initialDifficulty or Settings.Difficulty.Normal
    selected_ = Settings.CharacterOrder[1]
    paused_ = false
    helpVisible_ = false
    state_ = 0

    UI.Init({
        fonts = {
            { family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf" } }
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
    volumeSlider_ = nil
    volumeLabel_ = nil
    muteToggle_ = nil
    charButtons_ = {}
    paused_ = false
    helpVisible_ = false
    safeAreaApplied_ = false
end

---@return string
function Menu.DifficultyText()
    local d = Settings.Difficulties[difficulty_] or Settings.Difficulties[Settings.Difficulty.Normal]
    return "AI 难度：" .. d.name .. "（点击切换）"
end

local function VolumeText()
    if muted_ then
        return "音效音量：" .. tostring(volume_) .. "%（已静音）"
    end
    return "音效音量：" .. tostring(volume_) .. "%"
end

-- ----------------------------------------------------------------------------
-- 构建
-- ----------------------------------------------------------------------------

---@param id string
---@return table
local function CharCard(id)
    local c = Settings.GetCharacter(id)
    local btn = UI.Button {
        text = c.displayName .. " · " .. c.role,
        variant = "secondary",
        onClick = function()
            selected_ = id
            Menu.RefreshSelection()
        end,
    }
    charButtons_[id] = btn
    return btn
end

--- 玩法说明正文（首局自动弹出 / 选角页可随时重看）
local HELP_LINES = {
    "目标：去对面基地抢帽子，背回己方基地入库；90 秒结束时，基地里帽子多的一方获胜。",
    "① 碰到对方基地里的帽子就能背上，带回己方基地碰到基地即入库。",
    "② 先把对手基地的帽子清空，直接获胜。",
    "③ 平局进入加时：抢到金帽并成功入库的一方获胜。",
    "④ 背上的帽子越多跑得越慢；被雪球砸中会眩晕并掉帽。",
    "键鼠：WASD 移动 · 空格跳跃 · 按住 J 蓄力，鼠标瞄准，松开投掷。",
    "触屏：左下摇杆移动 · 右下「跳 / 雪球」按钮 · 蓄力时用右侧摇杆瞄准。",
    "角色：辣椒均衡 · 雷子蓄力快球更沉 · 茄子最快且可二段跳 · 桃子背帽减速减半、被砸只掉最顶一顶。",
}

function Menu.Build()
    local cards = {}
    for _, id in ipairs(Settings.CharacterOrder) do
        table.insert(cards, CharCard(id))
    end

    local childList = {
        UI.Label {
            text = "雪帽大作战",
            fontSize = 26,
            fontColor = { 255, 255, 255, 255 },
            textAlign = "center",
        },
        UI.Label {
            text = "3v3 抢帽对战 · 90 秒 · 基地里帽子多的一方获胜",
            fontSize = 13,
            fontColor = { 170, 190, 220, 220 },
            textAlign = "center",
        },
        UI.Panel {
            gap = 8,
            marginTop = 8,
            children = cards,
        },
    }
    if onDifficulty_ ~= nil then
        difficultyButton_ = UI.Button {
            text = Menu.DifficultyText(),
            variant = "secondary",
            marginTop = 8,
            onClick = function()
                local order = Settings.DifficultyOrder
                local idx = 1
                for i, d in ipairs(order) do
                    if d == difficulty_ then idx = i end
                end
                difficulty_ = order[(idx % #order) + 1]
                if difficultyButton_ then
                    difficultyButton_:SetText(Menu.DifficultyText())
                end
                if onDifficulty_ then onDifficulty_(difficulty_) end
            end,
        }
        table.insert(childList, difficultyButton_)
    end
    helpButton_ = UI.Button {
        text = "玩法说明",
        variant = "secondary",
        onClick = function()
            helpWasTutorial_ = false
            Menu.ShowHelp()
        end,
    }
    table.insert(childList, helpButton_)
    table.insert(childList, UI.Button {
        text = "开始对局",
        variant = "primary",
        marginTop = 4,
        onClick = function()
            if onStart_ then onStart_(selected_) end
        end,
    })
    table.insert(childList, UI.Label {
        text = "移动 WASD/摇杆 · 跳跃 空格 · 蓄力投掷 J",
        fontSize = 12,
        fontColor = { 140, 160, 195, 200 },
        textAlign = "center",
    })

    selectPanel_ = UI.Panel {
        id = "selectPanel",
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 10, 16, 28, 130 },
        pointerEvents = "auto",
        children = {
            UI.Panel {
                width = "90%",
                maxWidth = 420,
                padding = 22,
                gap = 10,
                backgroundColor = { 24, 32, 50, 240 },
                borderRadius = 16,
                borderWidth = 1,
                borderColor = { 90, 110, 150, 120 },
                alignItems = "stretch",
                children = childList,
            },
        },
    }

    -- 对局中右上角暂停按钮（触屏可用，键鼠也可按 P / Esc）
    pauseButton_ = UI.Button {
        id = "pauseButton",
        text = "暂停",
        variant = "secondary",
        position = "absolute",
        top = 12, right = 14,
        pointerEvents = "auto",
        onClick = function()
            if onPause_ then onPause_() end
        end,
    }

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
                    UI.Button {
                        text = "再来一局",
                        variant = "primary",
                        onClick = function()
                            if onRestart_ then onRestart_() end
                        end,
                    },
                    UI.Button {
                        text = "换角色",
                        variant = "secondary",
                        onClick = function()
                            if onQuitToSelect_ then onQuitToSelect_() end
                        end,
                    },
                },
            },
            UI.Label {
                text = "按 R 快速再来一局",
                fontSize = 13,
                fontColor = { 190, 205, 230, 215 },
                textAlign = "center",
            },
        },
    }

    -- 暂停 / 设置面板
    volumeLabel_ = UI.Label {
        text = VolumeText(),
        fontSize = 13,
        fontColor = { 210, 222, 240, 235 },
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
        label = "音效开关",
        value = not muted_,
        onChange = function(_, value)
            muted_ = not (value == true)
            if volumeLabel_ then volumeLabel_:SetText(VolumeText()) end
            if onToggleMute_ then onToggleMute_(muted_) end
        end,
    }

    local pauseCard = {
        UI.Label {
            text = "已暂停",
            fontSize = 24,
            fontColor = { 255, 255, 255, 255 },
            textAlign = "center",
        },
        UI.Button {
            text = "继续游戏",
            variant = "primary",
            onClick = function()
                if onResume_ then onResume_() end
            end,
        },
        volumeLabel_,
        volumeSlider_,
        muteToggle_,
        UI.Label {
            text = "操作说明：WASD / 左下摇杆移动；空格 / 跳跃按钮起跳；按住 J / 雪球按钮蓄力，鼠标或右侧摇杆瞄准，松开投掷。",
            fontSize = 12,
            fontColor = { 165, 182, 210, 225 },
            whiteSpace = "normal",
            maxWidth = "100%",
        },
        UI.Label {
            text = "按 P / Esc 也可继续",
            fontSize = 12,
            fontColor = { 135, 150, 178, 200 },
            textAlign = "center",
        },
        UI.Button {
            text = "返回选角",
            variant = "secondary",
            onClick = function()
                if onQuitToSelect_ then onQuitToSelect_() end
            end,
        },
    }
    pausePanel_ = UI.Panel {
        id = "pausePanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 8, 12, 22, 165 },
        pointerEvents = "auto",
        children = {
            UI.Panel {
                width = "88%",
                maxWidth = 440,
                padding = 22,
                gap = 10,
                backgroundColor = { 22, 30, 48, 245 },
                borderRadius = 16,
                borderWidth = 1,
                borderColor = { 90, 110, 150, 130 },
                alignItems = "stretch",
                children = pauseCard,
            },
        },
    }

    -- 玩法说明 / 首次引导
    local helpChildren = {
        UI.Label {
            text = "怎么玩《雪帽大作战》",
            fontSize = 22,
            fontColor = { 255, 255, 255, 255 },
            textAlign = "center",
        },
    }
    for _, line in ipairs(HELP_LINES) do
        helpChildren[#helpChildren + 1] = UI.Label {
            text = line,
            fontSize = 13,
            fontColor = { 205, 218, 238, 235 },
            textAlign = "left",
            whiteSpace = "normal",
            maxWidth = "100%",
        }
    end
    helpChildren[#helpChildren + 1] = UI.Button {
        text = "知道了",
        variant = "primary",
        marginTop = 4,
        onClick = function()
            Menu.HideHelp()
        end,
    }
    helpPanel_ = UI.Panel {
        id = "helpPanel",
        visible = false,
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 8, 12, 22, 185 },
        pointerEvents = "auto",
        children = {
            UI.Panel {
                width = "94%",
                maxWidth = 500,
                padding = 20,
                gap = 8,
                backgroundColor = { 22, 30, 48, 248 },
                borderRadius = 16,
                borderWidth = 1,
                borderColor = { 90, 110, 150, 140 },
                alignItems = "stretch",
                children = helpChildren,
            },
        },
    }

    offlineLabel_ = UI.Label {
        text = "与服务器断开连接",
        fontSize = 18,
        fontColor = { 255, 235, 235, 250 },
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
        backgroundColor = { 8, 12, 22, 190 },
        pointerEvents = "auto",
        children = {
            UI.Panel {
                width = "88%",
                maxWidth = 420,
                padding = 24,
                gap = 12,
                backgroundColor = { 28, 24, 34, 248 },
                borderRadius = 16,
                borderWidth = 1,
                borderColor = { 200, 120, 120, 140 },
                alignItems = "stretch",
                children = {
                    offlineLabel_,
                    UI.Label {
                        text = "请检查网络后重新打开游戏；对局进度可能无法恢复。",
                        fontSize = 13,
                        fontColor = { 190, 200, 220, 225 },
                        textAlign = "center",
                        whiteSpace = "normal",
                        maxWidth = "100%",
                    },
                    UI.Button {
                        text = "退出游戏",
                        variant = "primary",
                        onClick = function()
                            if engine then engine:Exit() end
                        end,
                    },
                },
            },
        },
    }

    root_ = UI.Panel {
        id = "menuRoot",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = { pauseButton_, selectPanel_, overPanel_, pausePanel_, helpPanel_, offlinePanel_ },
    }
    UI.SetRoot(root_)

    Menu.RefreshSelection()
    Menu.SetState(state_)
end

--- 用文本前缀标记当前选中（Button 没有 SetVariant，用 SetText 最稳）
function Menu.RefreshSelection()
    for cid, btn in pairs(charButtons_) do
        local c = Settings.GetCharacter(cid)
        local prefix = (cid == selected_) and "▶ " or "   "
        local desc = c.trait and (" — " .. c.trait) or ""
        btn:SetText(prefix .. c.displayName .. " · " .. c.role .. desc)
    end
end

local safeAreaApplied_ = false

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
    if pauseButton_ then
        pauseButton_:SetVisible((state == 1 or state == 2) and not paused_)
    end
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
    paused_ = paused == true and (state_ == 1 or state_ == 2)
    Menu.RefreshSafeArea()
    if pausePanel_ then pausePanel_:SetVisible(paused_) end
    if pauseButton_ then
        pauseButton_:SetVisible((state_ == 1 or state_ == 2) and not paused_)
    end
end

---@return boolean
function Menu.IsPaused()
    return paused_
end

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
    offlineText_ = text or "与服务器断开连接"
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
end

---@return integer
function Menu.GetVolume()
    return volume_
end

---@return boolean
function Menu.IsMuted()
    return muted_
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
