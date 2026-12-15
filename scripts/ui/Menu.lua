-- ============================================================================
-- Menu.lua — 选角面板与结算按钮（urhox-libs/UI 控件，负责点击交互）
-- HUD 的 NanoVG 只画分数/计时/倒计时，点击类交互都放这里。
-- ============================================================================

local Settings = require("config.Settings")

local UI = require("urhox-libs/UI")

local Menu = {}

local root_ = nil
local selectPanel_ = nil
local overPanel_ = nil
local onStart_ = nil
local onRestart_ = nil
local onDifficulty_ = nil
local selected_ = "lazi"
local difficulty_ = nil
local charButtons_ = {}
local difficultyButton_ = nil

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

---@param onStart fun(charId: string)
---@param onRestart fun()
---@param onDifficulty? fun(level: integer) 传入后显示单机 AI 难度切换按钮
---@param initialDifficulty? integer
function Menu.Init(onStart, onRestart, onDifficulty, initialDifficulty)
    onStart_ = onStart
    onRestart_ = onRestart
    onDifficulty_ = onDifficulty
    difficulty_ = initialDifficulty or Settings.Difficulty.Normal
    selected_ = Settings.CharacterOrder[1]

    UI.Init({
        fonts = {
            { family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf" } }
        },
        scale = UI.Scale.DEFAULT,
    })

    Menu.Build()
end

function Menu.Shutdown()
    UI.Shutdown()
    root_ = nil
    selectPanel_ = nil
    overPanel_ = nil
    charButtons_ = {}
    difficultyButton_ = nil
end

---@return string
function Menu.DifficultyText()
    local d = Settings.Difficulties[difficulty_] or Settings.Difficulties[Settings.Difficulty.Normal]
    return "AI 难度：" .. d.name .. "（点击切换）"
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
    table.insert(childList, UI.Button {
        text = "开始对局",
        variant = "primary",
        marginTop = 8,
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
                padding = 24,
                gap = 12,
                backgroundColor = { 24, 32, 50, 240 },
                borderRadius = 16,
                borderWidth = 1,
                borderColor = { 90, 110, 150, 120 },
                alignItems = "stretch",
                children = childList,
            },
        },
    }

    overPanel_ = UI.Panel {
        id = "overPanel",
        visible = false,
        position = "absolute",
        left = 0, right = 0, bottom = "22%",
        alignItems = "center",
        pointerEvents = "box-none",
        children = {
            UI.Button {
                text = "再来一局",
                variant = "primary",
                onClick = function()
                    if onRestart_ then onRestart_() end
                end,
            },
        },
    }

    root_ = UI.Panel {
        id = "menuRoot",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = { selectPanel_, overPanel_ },
    }
    UI.SetRoot(root_)

    Menu.RefreshSelection()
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

-- ----------------------------------------------------------------------------
-- 显隐
-- ----------------------------------------------------------------------------

---@param state integer 0=选角 1=倒计时 2=对局 3=结算
function Menu.SetState(state)
    if selectPanel_ then selectPanel_:SetVisible(state == 0) end
    if overPanel_ then overPanel_:SetVisible(state == 3) end
end

---@return string
function Menu.SelectedChar()
    return selected_
end

return Menu
