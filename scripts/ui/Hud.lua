-- ============================================================================
-- Hud.lua — 顶部分数 / 计时 / 倒计时 / 选角 / 结算
-- 用 NanoVG 直接画，和游戏画面同一个上下文，避免多上下文层级问题。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")

local Hud = {}

Hud.sim = nil
Hud.localPlayer = nil
Hud.matchNode = nil
Hud.onStart = nil
Hud.onRestart = nil

Hud.selectedChar = "lazi"
Hud.time = 0
Hud.banner = nil       -- { text, t, life, color }
Hud.pulse = 0

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

---@param sim table|nil 单机直接给 sim；联机客户端为 nil（从节点 Vars 读）
---@param localPlayer table|nil
---@param onStart fun(charId: string)
---@param onRestart fun()
function Hud.Init(sim, localPlayer, onStart, onRestart)
    Hud.sim = sim
    Hud.localPlayer = localPlayer
    Hud.onStart = onStart
    Hud.onRestart = onRestart
    Hud.selectedChar = "lazi"
    Hud.banner = nil
    Hud.time = 0
end

function Hud.Shutdown()
    Hud.sim = nil
    Hud.localPlayer = nil
    Hud.matchNode = nil
end

--- 联机客户端：指定从哪个节点读对局状态
---@param node Node|nil
function Hud.SetMatchNode(node)
    Hud.matchNode = node
end

function Hud.OnMatchStart()
    Hud.ShowBanner("准备！", 1.0, { 255, 255, 255 })
end

function Hud.OnMatchReset()
    Hud.banner = nil
end

---@param text string
---@param life number
---@param color table
function Hud.ShowBanner(text, life, color)
    Hud.banner = { text = text, t = 0, life = life, color = color }
end

---@param ev table
function Hud.OnEvent(ev)
    if ev.event == "Go" then
        Hud.ShowBanner("开始！", 0.9, { 255, 217, 77 })
    elseif ev.event == "SuddenDeath" then
        Hud.ShowBanner("加时：金帽", 1.6, { 255, 215, 64 })
    elseif ev.event == "Score" then
        Hud.pulse = 0.35
    end
end

---@param dt number
function Hud.Update(dt)
    Hud.time = Hud.time + dt
    if Hud.pulse > 0 then Hud.pulse = math.max(0, Hud.pulse - dt) end
    if Hud.banner then
        Hud.banner.t = Hud.banner.t + dt
        if Hud.banner.t >= Hud.banner.life then Hud.banner = nil end
    end
end

-- ----------------------------------------------------------------------------
-- 状态读取（单机读 sim，联机读节点 Vars）
-- ----------------------------------------------------------------------------

---@return table
local function ReadState()
    if Hud.sim then
        return {
            state = Hud.sim.state,
            countdown = Hud.sim.countdown,
            timeLeft = Hud.sim.timeLeft,
            blue = Hud.sim.blueScore,
            red = Hud.sim.redScore,
            suddenDeath = Hud.sim.suddenDeath,
            winnerText = Hud.sim.winnerText,
        }
    end

    -- 联机客户端：从服务器同步的 MatchState 节点 Vars 读
    local n = Hud.matchNode
    if n == nil then
        return {
            state = 0, countdown = 0, timeLeft = 0,
            blue = 0, red = 0, suddenDeath = false, winnerText = "",
        }
    end

    local function num(name, default)
        return Util.VariantNum(n:GetVar(name), default)
    end
    local function str(name, default)
        return Util.VariantStr(n:GetVar(name), default)
    end
    local function bool(name, default)
        return Util.VariantBool(n:GetVar(name), default)
    end

    return {
        state = num("State", 0),
        countdown = num("Countdown", 0),
        timeLeft = num("TimeLeft", 0),
        blue = num("BlueScore", 0),
        red = num("RedScore", 0),
        suddenDeath = bool("SuddenDeath", false),
        winnerText = str("WinnerText", ""),
    }
end

-- ----------------------------------------------------------------------------
-- 绘制
-- ----------------------------------------------------------------------------

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.Draw(ctx, w, h)
    local st = ReadState()

    Hud.DrawTopBar(ctx, w, st)

    if st.state == 1 then
        Hud.DrawCountdown(ctx, w, h, st.countdown)
    elseif st.state == 3 then
        Hud.DrawGameOver(ctx, w, h, st)
    end

    if Hud.banner then
        Hud.DrawBanner(ctx, w, h)
    end
end

---@param ctx NVGContextWrapper
---@param w integer
---@param st table
function Hud.DrawTopBar(ctx, w, st)
    local barH = 56
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, barH)
    nvgFillColor(ctx, nvgRGBA(16, 24, 40, 150))
    nvgFill(ctx)

    local cx = w * 0.5
    local bc = Settings.CampColor[1]
    local rc = Settings.CampColor[2]

    -- 蓝方分数（Variant 读回来是 Double，必须取整再显示，否则会出现 "6.0"）
    nvgFontSize(ctx, 30)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(math.floor(bc[1] * 255), math.floor(bc[2] * 255),
        math.floor(bc[3] * 255), 255))
    nvgText(ctx, cx - 78, barH * 0.5, tostring(math.floor(st.blue + 0.5)), nil)

    -- 红方分数
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(math.floor(rc[1] * 255), math.floor(rc[2] * 255),
        math.floor(rc[3] * 255), 255))
    nvgText(ctx, cx + 78, barH * 0.5, tostring(math.floor(st.red + 0.5)), nil)

    -- 计时
    local secs = math.ceil(st.timeLeft)
    local mm = math.floor(secs / 60)
    local ss = secs % 60
    local text = string.format("%d:%02d", mm, ss)
    if st.suddenDeath then text = "加时 " .. text end

    nvgFontSize(ctx, 24)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local urgent = st.timeLeft <= 10 and st.state == 2
    nvgFillColor(ctx, urgent and nvgRGBA(255, 110, 110, 255) or nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, cx, barH * 0.5, text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param countdown number
function Hud.DrawCountdown(ctx, w, h, countdown)
    local n = math.ceil(countdown)
    if n <= 0 then return end
    local frac = countdown - math.floor(countdown)

    nvgFontSize(ctx, 96 + (1 - frac) * 20)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 120))
    nvgText(ctx, w * 0.5 + 4, h * 0.42 + 4, tostring(n), nil)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, w * 0.5, h * 0.42, tostring(n), nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawBanner(ctx, w, h)
    local b = Hud.banner
    local k = b.t / b.life
    local alpha = math.floor(255 * (1 - k * k))
    nvgFontSize(ctx, 54)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, math.floor(alpha * 0.55)))
    nvgText(ctx, w * 0.5 + 3, h * 0.3 + 3, b.text, nil)
    nvgFillColor(ctx, nvgRGBA(b.color[1], b.color[2], b.color[3], alpha))
    nvgText(ctx, w * 0.5, h * 0.3, b.text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param st table
function Hud.DrawGameOver(ctx, w, h, st)
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, h)
    nvgFillColor(ctx, nvgRGBA(8, 12, 22, 150))
    nvgFill(ctx)

    nvgFontSize(ctx, 52)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(255, 230, 120, 255))
    nvgText(ctx, w * 0.5, h * 0.4, st.winnerText or "", nil)

    nvgFontSize(ctx, 26)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 230))
    nvgText(ctx, w * 0.5, h * 0.52,
        string.format("%d  :  %d", math.floor(st.blue + 0.5), math.floor(st.red + 0.5)), nil)

    nvgFontSize(ctx, 18)
    nvgFillColor(ctx, nvgRGBA(200, 215, 235, 220))
    nvgText(ctx, w * 0.5, h * 0.62, "按 R 再来一局", nil)
end

return Hud
