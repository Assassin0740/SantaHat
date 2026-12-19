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
local Sfx = require("core.Sfx")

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
Hud.tutorial = false   -- 首次新手体验局：对局内分步实战提示
Hud.tutorialTime = 0
Hud.tutorialText = nil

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
    Hud.tutorial = false
    Hud.tutorialTime = 0
    Hud.tutorialText = nil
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
    Sfx.OnMatchResult(rec)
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

---@param tutorial? boolean 是否首次新手体验局（对局内显示分步实战提示）
function Hud.OnMatchStart(tutorial)
    Hud.ShowBanner(Text.bannerReady, 1.0, { 255, 255, 255 })
    Hud.tutorial = tutorial == true
    Hud.tutorialTime = 0
    Hud.tutorialText = nil
end

function Hud.OnMatchReset()
    Hud.banner = nil
    Hud.tutorial = false
    Hud.tutorialTime = 0
    Hud.tutorialText = nil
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

--- 首次体验局的实战引导文案：按玩家当前进度给下一步提示（边玩边学）
---@return string|nil
local function TutorialStepText()
    local p = Hud.localPlayer
    if p == nil then return nil end
    local st = p.stats or {}
    local deposited = st.deposited or 0
    local hits = st.hits or 0
    local worn = (p.wornHats ~= nil) and #p.wornHats or 0
    if deposited >= 1 then
        if hits >= 1 then return Text.tutDefend end
        return Text.tutThrow
    end
    if worn > 0 or (st.stolen or 0) >= 1 then
        return Text.tutCarry
    end
    return Text.tutSteal
end

---@param dt number
function Hud.Update(dt)
    Hud.time = Hud.time + dt
    if Hud.pulse > 0 then Hud.pulse = math.max(0, Hud.pulse - dt) end
    if Hud.banner then
        Hud.banner.t = Hud.banner.t + dt
        if Hud.banner.t >= Hud.banner.life then Hud.banner = nil end
    end
    if Hud.tutorial then
        Hud.tutorialTime = Hud.tutorialTime + dt
        local state = Hud.sim and Hud.sim.state or 2
        if Hud.tutorialTime > 26 or state == 3 then
            Hud.tutorial = false
            Hud.tutorialText = nil
        else
            Hud.tutorialText = TutorialStepText()
        end
    else
        Hud.tutorialText = nil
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
                hp = tonumber(f[9]) or 0,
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
            hits = s.hits, hitTaken = s.hitTaken, hp = p.hp,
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

--- 球球大作战风果冻胶囊：硬底边 3D 厚度 + 纵向糖果渐变 + 粗描边 + 顶部白色果冻高光
---@param ctx NVGContextWrapper
---@param x number
---@param y number
---@param w number
---@param h number
---@param from table {r,g,b}
---@param to table {r,g,b}
---@param rim table {r,g,b}
---@param opts? table {radius, bw, shadow}
local function GlossPill(ctx, x, y, w, h, from, to, rim, opts)
    opts = opts or {}
    local r = opts.radius or (h * 0.5)
    local bw = opts.bw or 2.5
    local shadow = opts.shadow or 120
    -- 硬底边投影（气泡厚度）
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, x, y + 4, w, h, r)
    nvgFillColor(ctx, nvgRGBA(8, 24, 64, shadow))
    nvgFill(ctx)
    -- 渐变主体
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, x, y, w, h, r)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, y, 0, y + h,
        nvgRGBA(from[1], from[2], from[3], 255), nvgRGBA(to[1], to[2], to[3], 255)))
    nvgFill(ctx)
    -- 粗描边
    nvgStrokeWidth(ctx, bw)
    nvgStrokeColor(ctx, nvgRGBA(rim[1], rim[2], rim[3], 255))
    nvgStroke(ctx)
    -- 顶部果冻高光
    local gh = math.max(4, (h - 6) * 0.44)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, x + 5, y + 3, w - 10, gh, math.min(r - 3, gh * 0.5))
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, y + 3, 0, y + 3 + gh,
        nvgRGBA(255, 255, 255, 135), nvgRGBA(255, 255, 255, 0)))
    nvgFill(ctx)
end

--- 描边文字：8 向深色粗描边 + 可选投影，再填主色，任何背景都清晰
---@param ctx NVGContextWrapper
---@param x number
---@param y number
---@param text string
---@param fill table {r,g,b,a?}
---@param outline table {r,g,b,a?}
---@param thick number
local function OutlineText(ctx, x, y, text, fill, outline, thick)
    thick = thick or 3
    local oa = outline[4] or 255
    nvgFillColor(ctx, nvgRGBA(outline[1], outline[2], outline[3], oa))
    for _, d in ipairs({
        { -thick, 0 }, { thick, 0 }, { 0, -thick }, { 0, thick },
        { -thick * 0.7, -thick * 0.7 }, { thick * 0.7, -thick * 0.7 },
        { -thick * 0.7, thick * 0.7 }, { thick * 0.7, thick * 0.7 },
    }) do
        nvgText(ctx, x + d[1], y + d[2], text, nil)
    end
    nvgFillColor(ctx, nvgRGBA(fill[1], fill[2], fill[3], fill[4] or 255))
    nvgText(ctx, x, y, text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.Draw(ctx, w, h)
    local st = ReadState()
    -- w/h 为基准像素；安全区按同一套换算（高 DPR 时物理刘海边距 ÷ scale）
    Hud.insets = SafeArea.Logical(w, h, Viewport.scale)

    -- 选角/主界面（state 0）不画对局顶栏：主界面背景为全屏演示对局 + 悬浮 UI，顶栏会与主界面元素重叠
    -- （单机在 Standalone.Render 里整体跳过 Hud.Draw；联机客户端始终调用 Hud.Draw，这里按状态隐藏顶栏）
    if st.state ~= 0 then
        Hud.DrawTopBar(ctx, w, st)
    end

    if st.state == 1 then
        Hud.DrawCountdown(ctx, w, h, st.countdown)
    elseif st.state == 3 then
        Hud.DrawGameOver(ctx, w, h, st)
    elseif st.state == 2 and st.elapsed < 9 then
        Hud.DrawIntroHint(ctx, w, h, st.elapsed)
    end

    -- 新手体验局：分步实战提示（边玩边学，完成一步自动切下一步）
    if st.state == 2 and Hud.tutorial and Hud.tutorialText then
        Hud.DrawTutorialHint(ctx, w, h, Hud.tutorialText, Hud.tutorialTime)
    end

    if Hud.banner then
        Hud.DrawBanner(ctx, w, h)
    end

    if Hud.notice and Hud.notice ~= "" then
        Hud.DrawNotice(ctx, w, h)
    end
end

--- 开局前几秒的目标提示（10 秒内看懂目标）：白色果冻胶囊 + 蓝边 + 海军蓝字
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
    local pw, ph = math.min(bounds + 44, w - 24), 36
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + 92
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5 + 4, pw, ph, ph * 0.5)
    nvgFillColor(ctx, nvgRGBA(8, 24, 64, math.floor(90 * alpha)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, ph * 0.5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cy - ph * 0.5, 0, cy + ph * 0.5,
        nvgRGBA(255, 255, 255, math.floor(246 * alpha)), nvgRGBA(222, 242, 255, math.floor(246 * alpha))))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.5)
    nvgStrokeColor(ctx, nvgRGBA(46, 128, 246, math.floor(255 * alpha)))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(22, 46, 104, math.floor(250 * alpha)))
    nvgText(ctx, cx, cy - 1, text, nil)
end

--- 新手体验局分步提示：金边果冻胶囊 + 轻微呼吸（放在目标提示下方，不遮挡顶栏）
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param text string
---@param t number 进入对局后的时间
function Hud.DrawTutorialHint(ctx, w, h, text, t)
    local alpha = 1
    if t < 0.5 then alpha = t / 0.5 end
    if t > 24 then alpha = math.max(0, 1 - (t - 24) / 2) end
    if alpha <= 0.01 or text == nil or text == "" then return end
    local fs = 17
    nvgFontFace(ctx, "sans")
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local bounds = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local pw, ph = math.min(bounds + 48, w - 24), 42
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + 140 + math.floor(math.sin(t * 4.2) * 2)
    local pulse = 0.5 + 0.5 * math.sin(t * 5.5)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5 + 4, pw, ph, ph * 0.5)
    nvgFillColor(ctx, nvgRGBA(8, 24, 64, math.floor(100 * alpha)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, ph * 0.5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cy - ph * 0.5, 0, cy + ph * 0.5,
        nvgRGBA(255, 252, 226, math.floor(248 * alpha)), nvgRGBA(255, 236, 168, math.floor(248 * alpha))))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 3)
    nvgStrokeColor(ctx, nvgRGBA(236, 150, 20, math.floor((200 + 55 * pulse) * alpha)))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(92, 44, 0, math.floor(252 * alpha)))
    nvgText(ctx, cx, cy - 1, text, nil)
end

--- 持续提示（联机断线等待重连等）：白色果冻胶囊 + 红边 + 深红字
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
    local pw, ph = math.min(bounds + 44, w - 24), 38
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = h - ins.bottom - 110
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5 + 4, pw, ph, ph * 0.5)
    nvgFillColor(ctx, nvgRGBA(8, 24, 64, 110))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, ph * 0.5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cy - ph * 0.5, 0, cy + ph * 0.5,
        nvgRGBA(255, 250, 250, 250), nvgRGBA(255, 224, 228, 250)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.5)
    nvgStrokeColor(ctx, nvgRGBA(226, 52, 66, 255))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(132, 18, 34, 255))
    nvgText(ctx, cx, cy - 1, text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param st table
function Hud.DrawTopBar(ctx, w, st)
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local pulse = Util.Clamp01(Hud.pulse / 0.35)

    -- 顶部中央悬浮气泡计分盘（不铺满整条暗色横栏，保留明亮画面）
    local pillW, pillH = 348, 60
    local px, py = cx - pillW * 0.5, ins.top + 10

    -- 底部投影 + 白色果冻底 + 蓝色粗描边 + 顶部高光
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px, py + 7, pillW, pillH, pillH * 0.5)
    nvgFillColor(ctx, nvgRGBA(6, 20, 60, 115))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px, py, pillW, pillH, pillH * 0.5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, py, 0, py + pillH,
        nvgRGBA(255, 255, 255, 252), nvgRGBA(204, 234, 255, 252)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 3.5)
    nvgStrokeColor(ctx, nvgRGBA(42, 126, 246, 255))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px + 12, py + 4, pillW - 24, pillH * 0.34, pillH * 0.17)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, py + 4, 0, py + 4 + pillH * 0.34,
        nvgRGBA(255, 255, 255, 215), nvgRGBA(255, 255, 255, 0)))
    nvgFill(ctx)

    -- 蓝 / 红 双方比分气泡
    local bw, bh = 72, 43
    local by = py + (pillH - bh) * 0.5
    local blueX = px + 8
    local redX = px + pillW - 8 - bw
    local bump = math.floor(4 * pulse)
    GlossPill(ctx, blueX, by - bump * 0.5, bw, bh, { 116, 228, 255 }, { 30, 138, 255 }, { 10, 74, 186 }, { bw = 2.5, radius = 21.5, shadow = 110 })
    GlossPill(ctx, redX, by - bump * 0.5, bw, bh, { 255, 150, 166 }, { 255, 50, 96 }, { 168, 20, 60 }, { bw = 2.5, radius = 21.5, shadow = 110 })

    -- 计时胶囊（居中）
    local timerX = blueX + bw + 6
    local timerW = redX - 6 - timerX
    local secs = math.ceil(st.timeLeft)
    local mm = math.floor(secs / 60)
    local ss = secs % 60
    local text = string.format("%d:%02d", mm, ss)
    if st.suddenDeath then text = Text.suddenPrefix .. text end
    local urgent = st.timeLeft <= 10 and st.state == 2
    local u = 0.5 + 0.5 * math.sin(Hud.time * 9)
    if urgent then
        HudGlow(ctx, timerX + timerW * 0.5, by + bh * 0.5, 70, 255, 90, 90, math.floor(70 + 70 * u))
    end
    if urgent then
        GlossPill(ctx, timerX, by, timerW, bh, { 255, 168, 150 }, { 255, 58, 70 }, { 168, 16, 44 }, { bw = 2.5, radius = 21.5, shadow = 110 })
    else
        GlossPill(ctx, timerX, by, timerW, bh, { 255, 244, 140 }, { 255, 172, 26 }, { 180, 88, 0 }, { bw = 2.5, radius = 21.5, shadow = 110 })
    end

    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    -- 比分数字：白色粗体 + 深色偏移投影
    local scoreFs = 30 + bump
    nvgFontSize(ctx, scoreFs)
    local btxt = tostring(math.floor(st.blue + 0.5))
    local rtxt = tostring(math.floor(st.red + 0.5))
    nvgFillColor(ctx, nvgRGBA(8, 44, 110, 150))
    nvgText(ctx, blueX + bw * 0.5 + 1.5, by + bh * 0.5 + 1.5, btxt, nil)
    nvgText(ctx, redX + bw * 0.5 + 1.5, by + bh * 0.5 + 1.5, rtxt, nil)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, blueX + bw * 0.5, by + bh * 0.5, btxt, nil)
    nvgText(ctx, redX + bw * 0.5, by + bh * 0.5, rtxt, nil)

    -- 计时文字：金色胶囊上用深棕字，紧急时用白字 + 深红描边
    nvgFontSize(ctx, st.suddenDeath and 20 or 25)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    if urgent then
        OutlineText(ctx, timerX + timerW * 0.5, by + bh * 0.5, text,
            { 255, 255, 255 }, { 120, 10, 30 }, 2.5)
    else
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 120))
        nvgText(ctx, timerX + timerW * 0.5, by + bh * 0.5 - 1, text, nil)
        nvgFillColor(ctx, nvgRGBA(96, 42, 0, 255))
        nvgText(ctx, timerX + timerW * 0.5, by + bh * 0.5, text, nil)
    end

    -- 单机对局左上角标出当前 AI 难度（深蓝半透明小胶囊，白字）
    if Hud.localPlayer then
        local d = Settings.Difficulties[Hud.difficulty] or Settings.Difficulties[Settings.Difficulty.Normal]
        local dtext = string.format(Text.difficultyHudFormat, d.name)
        nvgFontSize(ctx, 15)
        nvgFontFace(ctx, "sans")
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        local adv = nvgTextBounds(ctx, 0, 0, dtext, nil) or (#dtext * 15)
        local tw = adv + 32
        local dx, dy = ins.left + 14, ins.top + 12
        GlossPill(ctx, dx, dy, tw, 34, { 40, 88, 198 }, { 18, 44, 116 }, { 132, 190, 255 }, { bw = 2.2, radius = 17, shadow = 70 })
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
        nvgText(ctx, dx + tw * 0.5, dy + 17, dtext, nil)
    end

    -- 本地玩家血量格（3 格；联机从 Stats 行读 hp，倒地时全空）
    do
        local hpMax = Settings.Health.MaxHP
        local myIdHp = Hud.localPlayer and Hud.localPlayer.id or Hud.viewerId
        local hpNow = Hud.localPlayer and (Hud.localPlayer.hp or 0) or hpMax
        if myIdHp and myIdHp > 0 and st.rows then
            for _, r in ipairs(st.rows) do
                if r.id == myIdHp then hpNow = r.hp or 0; break end
            end
        end
        local hpx, hpy = ins.left + 14, ins.top + 58
        nvgFontFace(ctx, "sans")
        nvgFontSize(ctx, 15)
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        for i = 1, hpMax do
            local filled = i <= hpNow
            local cx = hpx + (i - 1) * 20
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, cx, hpy, 16, 16, 4)
            nvgFillColor(ctx, nvgRGBA(filled and 232 or 84, filled and 86 or 92, filled and 96 or 116, 235))
            nvgFill(ctx)
        end
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 235))
        nvgText(ctx, hpx + hpMax * 20 + 6, hpy + 8, string.format("%d/%d", hpNow, hpMax), nil)
    end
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
    local txt = tostring(n)
    local pop = 1 - frac
    local R = 88 + pop * 10

    -- 气泡底盘：白→冰蓝果冻圆 + 蓝色粗边 + 金色光晕；外圈扩散波纹
    HudGlow(ctx, cx, cy, R * 2.3, 255, 236, 150, math.floor(70 + 70 * frac))
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy + 6, R)
    nvgFillColor(ctx, nvgRGBA(8, 24, 70, 110))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, R)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, cx - R * 0.25, cy - R * 0.32, R * 0.1, R * 1.15,
        nvgRGBA(255, 255, 255, 255), nvgRGBA(188, 228, 255, 255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 4.5)
    nvgStrokeColor(ctx, nvgRGBA(40, 126, 248, 255))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, R + 10 + (1 - frac) * 16)
    nvgStrokeWidth(ctx, 3)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, math.floor(180 * frac)))
    nvgStroke(ctx)

    -- 数字：金色填充 + 深蓝粗描边 + 白高光偏移
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFontSize(ctx, math.floor(104 + pop * 14))
    OutlineText(ctx, cx, cy + 4, txt, { 255, 214, 64 }, { 16, 38, 104 }, 5)
    nvgFontSize(ctx, math.floor(104 + pop * 14) - 8)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 70))
    nvgText(ctx, cx - 2, cy + 1, txt, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawBanner(ctx, w, h)
    local b = Hud.banner
    local k = b.t / b.life
    local alpha = math.floor(255 * (1 - k * k))
    local pop = 1 + 0.16 * math.max(0, 1 - b.t * 8)
    local fs = math.floor(48 * pop)
    nvgFontSize(ctx, fs)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local adv = nvgTextBounds(ctx, 0, 0, b.text, nil)
    local tw = adv or (#b.text * fs)
    local pw, ph = math.min(tw + 104, w - 24), fs + 38
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + (h - ins.top - ins.bottom) * 0.30
    local px, py = cx - pw * 0.5, cy - ph * 0.5

    -- 深蓝果冻横幅 + 主题色粗描边 + 顶部高光 + 底边投影
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px, py + 6, pw, ph, ph * 0.5)
    nvgFillColor(ctx, nvgRGBA(4, 14, 48, math.floor(alpha * 0.55)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px, py, pw, ph, ph * 0.5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, py, 0, py + ph,
        nvgRGBA(44, 92, 204, alpha), nvgRGBA(18, 42, 122, alpha)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 4)
    nvgStrokeColor(ctx, nvgRGBA(b.color[1], b.color[2], b.color[3], alpha))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, px + 12, py + 5, pw - 24, ph * 0.34, ph * 0.17)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, py + 5, 0, py + 5 + ph * 0.34,
        nvgRGBA(255, 255, 255, math.floor(alpha * 0.30)), nvgRGBA(255, 255, 255, 0)))
    nvgFill(ctx)

    -- 文字：主题色填充 + 深色描边
    OutlineText(ctx, cx, cy, b.text,
        { b.color[1], b.color[2], b.color[3], alpha },
        { 10, 22, 66, alpha }, 4)
end

--- 金币图标（与界面金币图标同款：矢量圆形金币，结算金币行使用）
---@param ctx NVGContextWrapper
---@param cx number 中心 x
---@param cy number 中心 y
---@param d number 直径（基准像素）
local function DrawCoinIcon(ctx, cx, cy, d)
    local r = d * 0.5
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy + d * 0.07, r)
    nvgFillColor(ctx, nvgRGBA(40, 22, 4, 70))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, r)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - r, cx, cy + r,
        nvgRGBA(255, 218, 116, 255), nvgRGBA(204, 122, 16, 255)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, r * 0.78)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, cx, cy - r * 0.78, cx, cy + r * 0.78,
        nvgRGBA(255, 238, 154, 255), nvgRGBA(246, 176, 40, 255)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, r * 0.64)
    nvgStrokeWidth(ctx, math.max(1, d * 0.05))
    nvgStrokeColor(ctx, nvgRGBA(210, 136, 22, 170))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx - r * 0.30, cy - r * 0.32, r * 0.16)
    nvgFillColor(ctx, nvgRGBA(255, 255, 238, 210))
    nvgFill(ctx)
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
    -- 深海蓝渐变遮罩（保留一点战场背景）
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, h)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, 0, 0, h,
        nvgRGBA(10, 34, 92, 190), nvgRGBA(6, 16, 52, 205)))
    nvgFill(ctx)

    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local ux = ins.left + (w - ins.left - ins.right) * 0.5
    local uy = ins.top
    local uh = h - ins.top - ins.bottom
    local tableTop = uy + uh * 0.445
    local rowH = 30

    -- 白色果冻结算气泡卡片（包住标题/比分/榜单/战绩）
    local cardW = math.min(700, w - ins.left - ins.right - 32)
    local cardTop = uy + uh * 0.112
    local cardBottom = tableTop + 50 + 6 * rowH + 92
    local cardH = cardBottom - cardTop
    local cardX = ux - cardW * 0.5
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cardX, cardTop + 10, cardW, cardH, 36)
    nvgFillColor(ctx, nvgRGBA(4, 14, 48, 150))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cardX, cardTop, cardW, cardH, 36)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cardTop, 0, cardTop + cardH,
        nvgRGBA(255, 255, 255, 252), nvgRGBA(220, 241, 255, 252)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 4)
    nvgStrokeColor(ctx, nvgRGBA(44, 126, 246, 255))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, cardX + 16, cardTop + 8, cardW - 32, 46, 23)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cardTop + 8, 0, cardTop + 54,
        nvgRGBA(255, 255, 255, 200), nvgRGBA(255, 255, 255, 0)))
    nvgFill(ctx)

    -- 胜负大标题：金色/冰白粗体 + 深蓝描边
    local titleTxt = st.winnerText or ""
    local titleColor = { 255, 206, 54 }
    if st.winner == nil or st.winner == 0 then titleColor = { 255, 255, 255 } end
    nvgFontSize(ctx, 50)
    OutlineText(ctx, ux, uy + uh * 0.196, titleTxt, titleColor, { 16, 38, 104 }, 4.5)

    -- 比分胶囊
    local scW, scH = 240, 44
    local scX, scY = ux - scW * 0.5, uy + uh * 0.29 - scH * 0.5
    GlossPill(ctx, scX, scY, scW, scH, { 255, 255, 255 }, { 206, 234, 255 }, { 44, 126, 246 }, { bw = 2.5, radius = 22, shadow = 80 })
    local blueSc = math.floor(st.blue + 0.5)
    local redSc = math.floor(st.red + 0.5)
    nvgFontSize(ctx, 27)
    local bc = Settings.CampColor[1]
    local rc = Settings.CampColor[2]
    nvgTextAlign(ctx, NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(math.floor(bc[1] * 255), math.floor(bc[2] * 255), math.floor(bc[3] * 255), 255))
    nvgText(ctx, ux - 26, scY + scH * 0.5, tostring(blueSc), nil)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(30, 56, 112, 255))
    nvgText(ctx, ux, scY + scH * 0.5, ":", nil)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(math.floor(rc[1] * 255), math.floor(rc[2] * 255), math.floor(rc[3] * 255), 255))
    nvgText(ctx, ux + 26, scY + scH * 0.5, tostring(redSc), nil)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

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
        OutlineText(ctx, ux, uy + uh * 0.338,
            won and Text.winText or Text.loseText,
            won and { 255, 188, 40 } or { 236, 244, 255 },
            { 28, 56, 118 }, 1.8)
    end

    if reasonText then
        nvgFontSize(ctx, 15)
        nvgFillColor(ctx, nvgRGBA(92, 122, 178, 245))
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
            nvgFillColor(ctx, nvgRGBA(26, 52, 108, 245))
            nvgText(ctx, ux, uy + uh * 0.408, string.format(Text.myStatsFormat,
                mine.stolen or 0, mine.deposited or 0, mine.hits or 0, mine.hitTaken or 0), nil)
        end
    end

    Hud.DrawLeaderboard(ctx, w, h, st.rows or {}, tableTop)

    -- 轻量生涯留存 + 本局金币奖励
    if Hud.record then
        local rec = Hud.record
        local txt = string.format(Text.careerFormat,
            rec.wins or 0, rec.losses or 0, rec.streak or 0, rec.bestStreak or 0, rec.bestDeposited or 0)
        local badge = ""
        if rec.newBestStreak then badge = Text.newBestStreak elseif rec.newBestDeposited then badge = Text.newBestDeposit end
        local lineY = tableTop + 50 + 6 * 30 + 6
        local R = Settings.Result

        -- 排位结果段：升段金 / 掉段红高亮并随时间呼吸闪烁，段位不变用中性深蓝
        local rankText = ""
        local rankColor = R.TierSameColor
        local blink = false
        if rec.ranked then
            local rk = rec.ranked
            local tierTag = rk.tierUp and Text.rankedTierUp or (rk.tierDown and Text.rankedTierDown or Text.rankedTierSame)
            rankText = string.format(Text.rankedResultFormat, rk.tierName, rk.delta, tierTag)
            local rr = rec.rankReward
            if rr then
                rankText = rankText .. "  " .. string.format(Text.rankedRewardFormat, rr.matchCoins or 0, rr.matchDiamonds or 0)
                if rr.promoted then
                    local itemNames = {}
                    for _, it in ipairs(rr.promoItems or {}) do
                        local sk = Settings.FindSkin and Settings.FindSkin(it.id)
                        itemNames[#itemNames + 1] = sk and sk.name or it.id
                    end
                    local suffix = (#itemNames > 0) and (" · 皮肤 " .. table.concat(itemNames, "、")) or ""
                    rankText = rankText .. "  " .. string.format(Text.rankedPromoFormat, rr.promoCoins or 0, rr.promoDiamonds or 0, suffix)
                end
            end
            if rk.tierUp == true then
                rankColor = R.TierUpColor; blink = true
            elseif rk.tierDown == true then
                rankColor = R.TierDownColor; blink = true
            end
        end

        -- 升级徽章：Lv.x ↑
        local levelText = ""
        if rec.leveledUp == true then
            levelText = string.format(Text.levelUpFormat, rec.level or 1)
        end

        -- 行内分段排版：生涯段 · 排位段 · 升级徽章，整体居中依次排列
        local segments = {}
        local function pushSeg(text, color)
            if text == nil or text == "" then return end
            segments[#segments + 1] = { text = text, color = color }
        end
        pushSeg(txt .. badge, R.TierSameColor)
        pushSeg(rankText, rankColor)
        pushSeg(levelText, R.LevelUpColor)

        local fs = 14
        local sep = "  ·  "
        nvgFontFace(ctx, "sans")
        nvgFontSize(ctx, fs)
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        local sepW = nvgTextBounds(ctx, 0, 0, sep, nil) or (#sep * fs)
        local totalW = 0
        for i, seg in ipairs(segments) do
            seg.w = nvgTextBounds(ctx, 0, 0, seg.text, nil) or (#seg.text * fs)
            totalW = totalW + seg.w
            if i > 1 then totalW = totalW + sepW end
        end

        -- 升/掉段：行后光晕 + 文字颜色随时间呼吸闪烁
        local alpha = 255
        if blink then
            local pulse = 0.5 + 0.5 * math.sin(Hud.time * R.BlinkSpeed)
            alpha = math.floor(R.BlinkMinAlpha + (R.BlinkMaxAlpha - R.BlinkMinAlpha) * pulse)
            HudGlow(ctx, ux, lineY, R.GlowRadius, rankColor[1], rankColor[2], rankColor[3], math.floor(70 * pulse))
        end

        local cursor = ux - totalW * 0.5
        for i, seg in ipairs(segments) do
            if i > 1 then
                nvgFillColor(ctx, nvgRGBA(R.TierSameColor[1], R.TierSameColor[2], R.TierSameColor[3], 200))
                nvgText(ctx, cursor, lineY, sep, nil)
                cursor = cursor + sepW
            end
            local segAlpha = (seg.color == rankColor) and alpha or 240
            nvgFillColor(ctx, nvgRGBA(seg.color[1], seg.color[2], seg.color[3], segAlpha))
            nvgText(ctx, cursor, lineY, seg.text, nil)
            cursor = cursor + seg.w
        end
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        if rec.coinsEarned ~= nil then
            local coinText = string.format(Text.rewardFormat, rec.coinsEarned or 0, rec.coins or 0)
            nvgFontSize(ctx, 16)
            nvgFillColor(ctx, nvgRGBA(196, 96, 0, 255))
            local adv = nvgTextBounds(ctx, 0, 0, coinText, nil) or (#coinText * 16)
            local iconSize = 20
            local gap = 7
            local totalW = iconSize + gap + adv
            local startX = ux - totalW * 0.5
            local textY = lineY + 24
            DrawCoinIcon(ctx, startX + iconSize * 0.5, textY, iconSize)
            nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
            nvgFillColor(ctx, nvgRGBA(196, 96, 0, 255))
            nvgText(ctx, startX + iconSize + gap, textY, coinText, nil)
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        end
        if rec.diamondsEarned ~= nil then
            local diaText = string.format(Text.rewardDiamondFormat, rec.diamondsEarned or 0, rec.diamonds or 0)
            nvgFontSize(ctx, 14)
            local adv = nvgTextBounds(ctx, 0, 0, diaText, nil) or (#diaText * 14)
            local iconSize, gap = 16, 7
            local totalW = iconSize + gap + adv
            local startX = ux - totalW * 0.5
            local textY = lineY + 47
            local dx, dy = startX + iconSize * 0.5, textY
            -- 像素风菱形钻石小图标（矢量硬边，与商店钻石同色系）
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, dx, dy - 8)
            nvgLineTo(ctx, dx + 7, dy - 2)
            nvgLineTo(ctx, dx, dy + 8)
            nvgLineTo(ctx, dx - 7, dy - 2)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(80, 190, 255, 255))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, dx, dy - 8)
            nvgLineTo(ctx, dx + 7, dy - 2)
            nvgLineTo(ctx, dx, dy - 1)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(196, 246, 255, 255))
            nvgFill(ctx)
            nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
            nvgFillColor(ctx, nvgRGBA(26, 108, 186, 255))
            nvgText(ctx, startX + iconSize + gap, textY, diaText, nil)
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
    local colName = x0 + 40
    local cols = {}
    for i = 0, 3 do
        cols[i + 1] = x0 + tableW * (0.50 + 0.125 * i)
    end

    nvgFontFace(ctx, "sans")

    -- 表头
    nvgFontSize(ctx, 15)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(84, 114, 172, 240))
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
        local rx, ry, rw, rh = x0, y - rowH * 0.43, tableW, rowH * 0.86

        -- 行底：MVP 金色果冻，其余白→冰蓝果冻
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, rx, ry + 2, rw, rh, 13)
        nvgFillColor(ctx, nvgRGBA(10, 40, 110, 45))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, rx, ry, rw, rh, 13)
        if i == 1 then
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, ry, 0, ry + rh,
                nvgRGBA(255, 252, 224, 255), nvgRGBA(255, 228, 150, 255)))
        else
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, ry, 0, ry + rh,
                nvgRGBA(255, 255, 255, 245), nvgRGBA(224, 242, 255, 245)))
        end
        nvgFill(ctx)
        nvgStrokeWidth(ctx, i == 1 and 2.2 or 1.4)
        nvgStrokeColor(ctx, i == 1 and nvgRGBA(214, 132, 0, 255) or nvgRGBA(cr, cg, cb, 135))
        nvgStroke(ctx)

        -- 名次圆徽章（第 1 名金色、其余蓝色）
        local rankX = rx + 20
        nvgBeginPath(ctx)
        nvgCircle(ctx, rankX, y, 11)
        if i == 1 then
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, y - 11, 0, y + 11,
                nvgRGBA(255, 226, 90, 255), nvgRGBA(255, 158, 20, 255)))
        else
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, y - 11, 0, y + 11,
                nvgRGBA(120, 206, 255, 255), nvgRGBA(52, 132, 246, 255)))
        end
        nvgFill(ctx)
        nvgStrokeWidth(ctx, 1.5)
        nvgStrokeColor(ctx, i == 1 and nvgRGBA(160, 82, 0, 255) or nvgRGBA(18, 72, 168, 255))
        nvgStroke(ctx)
        nvgFontSize(ctx, 13)
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
        nvgText(ctx, rankX, y, tostring(i), nil)

        -- 名字
        local name = Settings.GetCharacter(r.charId).displayName
        if r.isBot then name = name .. " (AI)" end
        if i == 1 then name = "MVP  " .. name end
        nvgFontSize(ctx, 16)
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, i == 1 and nvgRGBA(150, 76, 0, 255) or nvgRGBA(26, 52, 108, 245))
        nvgText(ctx, colName, y, name, nil)

        -- 数值
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        local vals = { r.stolen, r.deposited, r.hits, r.hitTaken }
        for k = 1, 4 do
            if k == 2 and r.deposited > 0 then
                nvgFillColor(ctx, nvgRGBA(206, 102, 0, 255))
            else
                nvgFillColor(ctx, i == 1 and nvgRGBA(120, 66, 0, 245) or nvgRGBA(40, 70, 130, 240))
            end
            nvgText(ctx, cols[k], y, tostring(vals[k]), nil)
        end
    end
end

return Hud
