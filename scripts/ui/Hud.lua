-- ============================================================================
-- Hud.lua — 顶部分数 / 计时 / 倒计时 / 选角 / 结算
-- 用 NanoVG 直接画，和游戏画面同一个上下文，避免多上下文层级问题。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Util = require("core.Util")
local SafeArea = require("core.SafeArea")
local Viewport = require("core.Viewport")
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
Hud.difficulty = Settings.Difficulty.Normal
Hud.record = nil       -- 本局结算后由宿主写入的生涯快照（含金币奖励）
Hud.notice = nil       -- 持续提示（如联机断开等待重连）
Hud.viewerId = 0       -- 联机客户端自己的 playerId / 阵营（单机用 Hud.localPlayer，不填这里）
Hud.viewerCamp = 0
Hud.insets = { left = 0, top = 0, right = 0, bottom = 0 }  -- 当前帧安全区（基准像素）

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
    Hud.difficulty = Settings.Difficulty.Normal
    Hud.record = nil
    Hud.notice = nil
    Hud.viewerId = 0
    Hud.viewerCamp = 0
end

--- 联机客户端：告诉结算面板“我是谁”（用于显示胜负/个人战绩）
---@param id integer
---@param camp integer
function Hud.SetViewer(id, camp)
    Hud.viewerId = id or 0
    Hud.viewerCamp = camp or 0
end

---@param rec table|nil
function Hud.SetRecord(rec)
    Hud.record = rec
end

---@param text string|nil
function Hud.SetNotice(text)
    Hud.notice = text
end

--- 单机 AI 难度标签（只影响顶栏左上角的说明文字）
---@param level integer
function Hud.SetDifficulty(level)
    if Settings.Difficulties[level] ~= nil then
        Hud.difficulty = level
    end
end

function Hud.Shutdown()
    Hud.sim = nil
    Hud.localPlayer = nil
    Hud.matchNode = nil
    Hud.record = nil
    Hud.notice = nil
end

--- 联机客户端：指定从哪个节点读对局状态
---@param node Node|nil
function Hud.SetMatchNode(node)
    Hud.matchNode = node
end

function Hud.OnMatchStart()
    Hud.ShowBanner(Text.bannerReady, 1.0, { 255, 255, 255 })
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
        Hud.ShowBanner(Text.bannerGo, 0.9, { 255, 217, 77 })
    elseif ev.event == "SuddenDeath" then
        Hud.ShowBanner(Text.bannerSudden, 1.6, { 255, 215, 64 })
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
function Hud.ParseStats(s)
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
            elapsed = Hud.sim.elapsed or 0,
            blue = Hud.sim.blueScore,
            red = Hud.sim.redScore,
            winner = Hud.sim.winner,
            reason = Hud.sim.reason or 0,
            suddenDeath = Hud.sim.suddenDeath,
            winnerText = Hud.sim.winnerText,
            rows = rows,
        }
    end

    -- 联机客户端：从服务器同步的 MatchState 节点 Vars 读
    local n = Hud.matchNode
    if n == nil then
        return {
            state = 0, countdown = 0, timeLeft = 0, elapsed = 0,
            blue = 0, red = 0, winner = 0, reason = 0, suddenDeath = false,
            winnerText = "", rows = {},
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
        elapsed = 0,
        blue = num("BlueScore", 0),
        red = num("RedScore", 0),
        winner = num("Winner", 0),
        reason = num("Reason", 0),
        suddenDeath = bool("SuddenDeath", false),
        winnerText = str("WinnerText", ""),
        rows = Hud.ParseStats(str("Stats", "")),
    }
end

-- ----------------------------------------------------------------------------
-- 绘制
-- ----------------------------------------------------------------------------

--- 柔光圆（与 View.lua 里同一套径向渐变做法）
local function HudGlow(ctx, x, y, radius, r, g, b, a)
    if a <= 0 or radius <= 0 then return end
    local paint = nvgRadialGradient(ctx, x, y, 0, radius,
        nvgRGBA(r, g, b, a), nvgRGBA(r, g, b, 0))
    nvgBeginPath(ctx)
    nvgCircle(ctx, x, y, radius)
    nvgFillPaint(ctx, paint)
    nvgFill(ctx)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.Draw(ctx, w, h)
    local st = ReadState()
    -- w/h 为基准像素；安全区按同一套换算（高 DPR 时物理刘海边距 ÷ scale）
    Hud.insets = SafeArea.Logical(w, h, Viewport.scale)

    Hud.DrawTopBar(ctx, w, st)

    if st.state == 1 then
        Hud.DrawCountdown(ctx, w, h, st.countdown)
    elseif st.state == 3 then
        Hud.DrawGameOver(ctx, w, h, st)
    elseif st.state == 2 and st.elapsed < 9 then
        Hud.DrawIntroHint(ctx, w, h, st.elapsed)
    end

    if Hud.banner then
        Hud.DrawBanner(ctx, w, h)
    end

    if Hud.notice and Hud.notice ~= "" then
        Hud.DrawNotice(ctx, w, h)
    end
end

--- 开局前几秒的目标提示（10 秒内看懂目标）
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param elapsed number
function Hud.DrawIntroHint(ctx, w, h, elapsed)
    local alpha = 1
    if elapsed < 0.6 then alpha = elapsed / 0.6 end
    if elapsed > 7.5 then alpha = math.max(0, 1 - (elapsed - 7.5) / 1.5) end
    if alpha <= 0.01 then return end
    local text = Text.introHint
    local fs = 16
    nvgFontFace(ctx, "sans")
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local bounds = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local pw, ph = math.min(bounds + 36, w - 24), 34
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + 92
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, ph * 0.5)
    nvgFillColor(ctx, nvgRGBA(8, 16, 32, math.floor(170 * alpha)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, nvgRGBA(150, 200, 255, math.floor(80 * alpha)))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(235, 243, 255, math.floor(240 * alpha)))
    nvgText(ctx, cx, cy - 1, text, nil)
end

--- 持续提示（联机断线等待重连等）
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawNotice(ctx, w, h)
    local text = Hud.notice
    local fs = 16
    nvgFontFace(ctx, "sans")
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local bounds = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local pw, ph = math.min(bounds + 40, w - 24), 36
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = h - ins.bottom - 110
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, 10)
    nvgFillColor(ctx, nvgRGBA(60, 18, 22, 225))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, nvgRGBA(255, 140, 140, 190))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(255, 230, 230, 245))
    nvgText(ctx, cx, cy - 1, text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param st table
function Hud.DrawTopBar(ctx, w, st)
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local contentH = 60
    local barH = contentH + ins.top
    local contentY = ins.top + contentH * 0.5
    -- 顶栏底：上深下浅的渐变 + 底部一条冷色细亮线
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, barH)
    local grad = nvgLinearGradient(ctx, 0, 0, 0, barH,
        nvgRGBA(8, 15, 30, 228), nvgRGBA(10, 20, 40, 150))
    nvgFillPaint(ctx, grad)
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, barH - 1, w, 1)
    nvgFillColor(ctx, nvgRGBA(150, 200, 255, 46))
    nvgFill(ctx)

    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local bc = Settings.CampColor[1]
    local rc = Settings.CampColor[2]

    -- 单机对局左上角标出当前 AI 难度，方便确认这局在打什么强度
    if Hud.localPlayer then
        local d = Settings.Difficulties[Hud.difficulty] or Settings.Difficulties[Settings.Difficulty.Normal]
        nvgFontSize(ctx, 13)
        nvgFontFace(ctx, "sans")
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, nvgRGBA(150, 178, 215, 205))
        nvgText(ctx, ins.left + 18, contentY, string.format(Text.difficultyHudFormat, d.name), nil)
    end
    local br, bg, bb = math.floor(bc[1] * 255), math.floor(bc[2] * 255), math.floor(bc[3] * 255)
    local rr, rg, rb = math.floor(rc[1] * 255), math.floor(rc[2] * 255), math.floor(rc[3] * 255)

    -- 入库瞬间的高亮（Hud.pulse 0.35 -> 0）
    local pulse = Util.Clamp01(Hud.pulse / 0.35)

    -- 双方比分胶囊
    local chipW, chipH = 78, 40
    local chipY = ins.top + (contentH - chipH) * 0.5
    local leftX = cx - 74 - chipW
    local rightX = cx + 74

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, leftX, chipY, chipW, chipH, 12)
    nvgFillColor(ctx, nvgRGBA(br, bg, bb, math.floor(46 + 80 * pulse)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, nvgRGBA(br, bg, bb, 160))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, rightX, chipY, chipW, chipH, 12)
    nvgFillColor(ctx, nvgRGBA(rr, rg, rb, math.floor(46 + 80 * pulse)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, nvgRGBA(rr, rg, rb, 160))
    nvgStroke(ctx)

    -- 蓝方 / 红方分数（Variant 读回来是 Double，必须取整再显示，否则会出现 "6.0"）
    nvgFontSize(ctx, 30)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(br, bg, bb, 255))
    nvgText(ctx, leftX + chipW * 0.5, contentY - 1, tostring(math.floor(st.blue + 0.5)), nil)
    nvgFillColor(ctx, nvgRGBA(rr, rg, rb, 255))
    nvgText(ctx, rightX + chipW * 0.5, contentY - 1, tostring(math.floor(st.red + 0.5)), nil)

    -- 计时胶囊
    local secs = math.ceil(st.timeLeft)
    local mm = math.floor(secs / 60)
    local ss = secs % 60
    local text = string.format("%d:%02d", mm, ss)
    if st.suddenDeath then text = Text.suddenPrefix .. text end
    local urgent = st.timeLeft <= 10 and st.state == 2

    local timerW = 132
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - timerW * 0.5, chipY, timerW, chipH, chipH * 0.5)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 14))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, urgent and nvgRGBA(255, 110, 110, 200) or nvgRGBA(255, 255, 255, 46))
    nvgStroke(ctx)

    nvgFontSize(ctx, 24)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    if urgent then
        local u = 0.5 + 0.5 * math.sin(Hud.time * 9)
        HudGlow(ctx, cx, contentY, timerW * 0.62, 255, 90, 90, math.floor(36 + 52 * u))
    end
    nvgFillColor(ctx, urgent and nvgRGBA(255, 120, 120, 255) or nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, cx, contentY - 1, text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param countdown number
function Hud.DrawCountdown(ctx, w, h, countdown)
    local n = math.ceil(countdown)
    if n <= 0 then return end
    local frac = countdown - math.floor(countdown)
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + (h - ins.top - ins.bottom) * 0.42
    nvgFontSize(ctx, 96 + (1 - frac) * 20)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    -- 数字背后的冷光圆盘
    HudGlow(ctx, cx, cy, 150, 140, 200, 255, math.floor(60 + 70 * frac))
    -- 四向描边再叠白字，保证任何背景上都清晰
    local txt = tostring(n)
    nvgFillColor(ctx, nvgRGBA(10, 22, 46, 235))
    nvgText(ctx, cx - 3, cy, txt, nil)
    nvgText(ctx, cx + 3, cy, txt, nil)
    nvgText(ctx, cx, cy - 3, txt, nil)
    nvgText(ctx, cx, cy + 3, txt, nil)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, cx, cy, txt, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawBanner(ctx, w, h)
    local b = Hud.banner
    local k = b.t / b.life
    local alpha = math.floor(255 * (1 - k * k))
    local pop = 1 + 0.14 * math.max(0, 1 - b.t * 8)
    local fs = math.floor(54 * pop)
    nvgFontSize(ctx, fs)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local adv = nvgTextBounds(ctx, 0, 0, b.text, nil)
    local tw = adv or (#b.text * fs)
    local pw, ph = math.min(tw + 96, w - 24), fs + 36
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + (h - ins.top - ins.bottom) * 0.3
    local px, py = cx - pw * 0.5, cy - ph * 0.5
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px, py, pw, ph, ph * 0.5)
    nvgFillColor(ctx, nvgRGBA(8, 16, 32, math.floor(alpha * 0.55)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2)
    nvgStrokeColor(ctx, nvgRGBA(b.color[1], b.color[2], b.color[3], math.floor(alpha * 0.5)))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, math.floor(alpha * 0.55)))
    nvgText(ctx, cx + 3, cy + 3, b.text, nil)
    nvgFillColor(ctx, nvgRGBA(b.color[1], b.color[2], b.color[3], alpha))
    nvgText(ctx, cx, cy, b.text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param st table
-- 金币图标（与界面金币图标同款：矢量圆形金币，结算金币行使用）
---@param ctx NVGContextWrapper
---@param cx number 中心 x
---@param cy number 中心 y
---@param d number 直径（基准像素）
local function DrawCoinIcon(ctx, cx, cy, d)
    local r = d * 0.5
    -- 外圈：深金渐变 + 轻投影
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy + d * 0.07, r)
    nvgFillColor(ctx, nvgRGBA(40, 22, 4, 70))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, r)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - r, cx, cy + r,
        nvgRGBA(255, 218, 116, 255), nvgRGBA(204, 122, 16, 255)))
    nvgFill(ctx)
    -- 内面：亮金渐变
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, r * 0.78)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - r * 0.78, cx, cy + r * 0.78,
        nvgRGBA(255, 238, 154, 255), nvgRGBA(246, 176, 40, 255)))
    nvgFill(ctx)
    -- 内圈细线
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, r * 0.64)
    nvgStrokeWidth(ctx, math.max(1, d * 0.05))
    nvgStrokeColor(ctx, nvgRGBA(210, 136, 22, 170))
    nvgStroke(ctx)
    -- 左上高光圆点
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx - r * 0.30, cy - r * 0.32, r * 0.16)
    nvgFillColor(ctx, nvgRGBA(255, 255, 238, 210))
    nvgFill(ctx)
    -- 中心菱形反光
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, cx, cy - r * 0.40)
    nvgLineTo(ctx, cx + r * 0.16, cy)
    nvgLineTo(ctx, cx, cy + r * 0.40)
    nvgLineTo(ctx, cx - r * 0.16, cy)
    nvgClosePath(ctx)
    nvgFillColor(ctx, nvgRGBA(255, 251, 214, 190))
    nvgFill(ctx)
end

function Hud.DrawGameOver(ctx, w, h, st)
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, h)
    nvgFillColor(ctx, nvgRGBA(8, 12, 22, 170))
    nvgFill(ctx)

    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local ux = ins.left + (w - ins.left - ins.right) * 0.5
    local uy = ins.top
    local uh = h - ins.top - ins.bottom

    nvgFontSize(ctx, 48)
    nvgFillColor(ctx, nvgRGBA(255, 230, 120, 255))
    nvgText(ctx, ux, uy + uh * 0.2, st.winnerText or "", nil)

    nvgFontSize(ctx, 26)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 230))
    nvgText(ctx, ux, uy + uh * 0.29,
        string.format("%d  :  %d", math.floor(st.blue + 0.5), math.floor(st.red + 0.5)), nil)

    -- 告诉玩家自己所在队伍的胜负（单机取本地玩家，联机取 viewer）
    local myCamp = Hud.localPlayer and Hud.localPlayer.camp or Hud.viewerCamp
    local myId = Hud.localPlayer and Hud.localPlayer.id or Hud.viewerId
    local reasonText = nil
    if st.reason == 2 then
        reasonText = Text.reasonClean
    elseif st.reason == 3 then
        reasonText = Text.reasonSudden
    elseif st.reason == 1 then
        reasonText = Text.reasonScore
    end
    if myCamp and myCamp > 0 then
        local won = st.winner == myCamp
        nvgFontSize(ctx, 22)
        nvgFillColor(ctx, won and nvgRGBA(255, 230, 120, 255)
            or nvgRGBA(185, 202, 232, 235))
        nvgText(ctx, ux, uy + uh * 0.335,
            won and Text.winText or Text.loseText, nil)
    end

    if reasonText then
        nvgFontSize(ctx, 15)
        nvgFillColor(ctx, nvgRGBA(160, 185, 220, 230))
        nvgText(ctx, ux, uy + uh * 0.372, reasonText, nil)
    end

    -- 本地玩家个人战绩（结算面板一眼看到自己的贡献）
    if myId and myId > 0 then
        local rows = st.rows or {}
        local mine = nil
        for _, r in ipairs(rows) do
            if r.id == myId then mine = r; break end
        end
        if mine then
            nvgFontSize(ctx, 16)
            nvgFillColor(ctx, nvgRGBA(235, 240, 250, 235))
            nvgText(ctx, ux, uy + uh * 0.408, string.format(Text.myStatsFormat,
                mine.stolen or 0, mine.deposited or 0, mine.hits or 0, mine.hitTaken or 0), nil)
        end
    end

    local tableTop = uy + uh * 0.445
    Hud.DrawLeaderboard(ctx, w, h, st.rows or {}, tableTop)

    -- 轻量生涯留存（胜/负、连胜、单局最高入库）+ 本局金币奖励
    if Hud.record then
        local rec = Hud.record
        local txt = string.format(Text.careerFormat,
            rec.wins or 0, rec.losses or 0, rec.streak or 0, rec.bestStreak or 0, rec.bestDeposited or 0)
        local badge = ""
        if rec.newBestStreak then badge = Text.newBestStreak elseif rec.newBestDeposited then badge = Text.newBestDeposit end
        local lineY = tableTop + 50 + 6 * 30 + 6
        nvgFontSize(ctx, 14)
        nvgFillColor(ctx, nvgRGBA(180, 200, 230, 230))
        nvgText(ctx, ux, lineY, txt .. badge, nil)
        if rec.coinsEarned ~= nil then
            local coinText = string.format(Text.rewardFormat, rec.coinsEarned or 0, rec.coins or 0)
            nvgFontSize(ctx, 15)
            local adv = nvgTextBounds(ctx, 0, 0, coinText, nil) or (#coinText * 15)
            local iconSize = 19
            local gap = 7
            local totalW = iconSize + gap + adv
            local startX = ux - totalW * 0.5
            local textY = lineY + 23
            DrawCoinIcon(ctx, startX + iconSize * 0.5, textY, iconSize)
            nvgFillColor(ctx, nvgRGBA(255, 226, 130, 245))
            nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
            nvgText(ctx, startX + iconSize + gap, textY, coinText, nil)
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        end
    end
end

--- 结算战绩榜：按入库数排序，第一名标 MVP
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param rows table[]
---@param top? number 表头 y 坐标（默认 h*0.37）
function Hud.DrawLeaderboard(ctx, w, h, rows, top)
    if #rows == 0 then return end
    SortRows(rows)

    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local tableW = math.min(560, w - ins.left - ins.right - 40)
    local x0 = ins.left + (w - ins.left - ins.right) * 0.5 - tableW * 0.5
    top = top or (ins.top + (h - ins.top - ins.bottom) * 0.37)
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
    nvgText(ctx, colName, top, Text.lbChar, nil)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local heads = { Text.lbStolen, Text.lbDeposited, Text.lbHits, Text.lbHitTaken }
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
