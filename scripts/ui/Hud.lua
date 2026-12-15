-- ============================================================================
-- Hud.lua — 顶部分数 / 计时 / 倒计时 / 选角 / 结算
-- 用 NanoVG 直接画，和游戏画面同一个上下文，避免多上下文层级问题。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local Entities = require("game.Entities")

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

--- 把 Sim:SyncStats 打的字符串还原成战绩表
---@param s string
---@return table[]
local function ParseStats(s)
    local out = {}
    if s == nil or s == "" then return out end
    for entry in string.gmatch(s, "[^;]+") do
        local f = {}
        for v in string.gmatch(entry, "[^,]+") do table.insert(f, v) end
        if #f >= 8 then
            table.insert(out, {
                id = tonumber(f[1]) or 0,
                charId = f[2],
                camp = tonumber(f[3]) or 1,
                isBot = (tonumber(f[4]) or 0) == 1,
                stolen = tonumber(f[5]) or 0,
                deposited = tonumber(f[6]) or 0,
                hits = tonumber(f[7]) or 0,
                hitTaken = tonumber(f[8]) or 0,
            })
        end
    end
    return out
end

---@return table[]
local function SimStats()
    local out = {}
    for id, p in pairs(Entities.Players) do
        local s = p.stats
        table.insert(out, {
            id = id, charId = p.charId, camp = p.camp, isBot = p.isBot,
            stolen = s.stolen, deposited = s.deposited,
            hits = s.hits, hitTaken = s.hitTaken,
        })
    end
    return out
end

--- 按贡献排序：入库多者在前，其次命中多
---@param rows table[]
local function SortRows(rows)
    table.sort(rows, function(a, b)
        if a.deposited ~= b.deposited then return a.deposited > b.deposited end
        if a.hits ~= b.hits then return a.hits > b.hits end
        return a.id < b.id
    end)
end

---@return table
local function ReadState()
    if Hud.sim then
        local rows = SimStats()
        SortRows(rows)
        return {
            state = Hud.sim.state,
            countdown = Hud.sim.countdown,
            timeLeft = Hud.sim.timeLeft,
            blue = Hud.sim.blueScore,
            red = Hud.sim.redScore,
            suddenDeath = Hud.sim.suddenDeath,
            winnerText = Hud.sim.winnerText,
            rows = rows,
        }
    end

    -- 联机客户端：从服务器同步的 MatchState 节点 Vars 读
    local n = Hud.matchNode
    if n == nil then
        return {
            state = 0, countdown = 0, timeLeft = 0,
            blue = 0, red = 0, suddenDeath = false, winnerText = "", rows = {},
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
        rows = ParseStats(str("Stats", "")),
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
    nvgFillColor(ctx, nvgRGBA(8, 12, 22, 170))
    nvgFill(ctx)

    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    nvgFontSize(ctx, 48)
    nvgFillColor(ctx, nvgRGBA(255, 230, 120, 255))
    nvgText(ctx, w * 0.5, h * 0.2, st.winnerText or "", nil)

    nvgFontSize(ctx, 26)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 230))
    nvgText(ctx, w * 0.5, h * 0.29,
        string.format("%d  :  %d", math.floor(st.blue + 0.5), math.floor(st.red + 0.5)), nil)

    Hud.DrawLeaderboard(ctx, w, h, st.rows or {})

    nvgFontSize(ctx, 18)
    nvgFillColor(ctx, nvgRGBA(200, 215, 235, 220))
    nvgText(ctx, w * 0.5, h * 0.9, "按 R 或点「再来一局」继续", nil)
end

--- 结算战绩榜：按入库数排序，第一名标 MVP
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param rows table[]
function Hud.DrawLeaderboard(ctx, w, h, rows)
    if #rows == 0 then return end
    SortRows(rows)

    local tableW = math.min(560, w - 40)
    local x0 = w * 0.5 - tableW * 0.5
    local top = h * 0.37
    local rowH = 30

    -- 列位置：名字 / 抢帽 / 入库 / 命中 / 被砸
    local colName = x0 + 16
    local cols = {}
    for i = 0, 3 do
        cols[i + 1] = x0 + tableW * (0.48 + 0.13 * i)
    end

    nvgFontFace(ctx, "sans")

    -- 表头
    nvgFontSize(ctx, 15)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(150, 170, 205, 230))
    nvgText(ctx, colName, top, "角色", nil)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local heads = { "抢帽", "入库", "命中", "被砸" }
    for i = 1, 4 do
        nvgText(ctx, cols[i], top, heads[i], nil)
    end

    for i, r in ipairs(rows) do
        local y = top + rowH * i
        local c = Settings.CampColor[r.camp] or Settings.CampColor[3]
        local cr = math.floor(c[1] * 255)
        local cg = math.floor(c[2] * 255)
        local cb = math.floor(c[3] * 255)

        -- 行底
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, x0, y - rowH * 0.42, tableW, rowH * 0.84, 6)
        nvgFillColor(ctx, i == 1 and nvgRGBA(255, 230, 120, 38) or nvgRGBA(255, 255, 255, 16))
        nvgFill(ctx)

        -- 阵营色条
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, x0 + 6, y - rowH * 0.28, 5, rowH * 0.56, 2)
        nvgFillColor(ctx, nvgRGBA(cr, cg, cb, 255))
        nvgFill(ctx)

        -- 名字
        local name = Settings.GetCharacter(r.charId).displayName
        if r.isBot then name = name .. " (AI)" end
        if i == 1 then name = "MVP  " .. name end
        nvgFontSize(ctx, 17)
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, i == 1 and nvgRGBA(255, 230, 120, 255)
            or nvgRGBA(255, 255, 255, 235))
        nvgText(ctx, colName, y, name, nil)

        -- 数值
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        local vals = { r.stolen, r.deposited, r.hits, r.hitTaken }
        for k = 1, 4 do
            nvgFillColor(ctx, (k == 2 and r.deposited > 0)
                and nvgRGBA(255, 230, 120, 255) or nvgRGBA(235, 240, 250, 235))
            nvgText(ctx, cols[k], y, tostring(vals[k]), nil)
        end
    end
end

return Hud
