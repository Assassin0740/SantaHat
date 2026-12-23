-- ============================================================================
-- validate_solo.lua — 单机 3v3 人机对战自动化验证入口
-- 流程：选角 → 开局 → 倒计时 → 完整一局（AI 接管本地席位，6 人全活跃）
--       → 结算 → 再来一局 → 第二局开局
-- 通过 print("[SOLO] ...") 输出可机读的过程记录。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Bot = require("game.Bot")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

-- 统计表现事件（不改逻辑，只包一层计数）
local emit = sim.Emit
local counts = {}
sim.Emit = function(self, name, data)
    counts[name] = (counts[name] or 0) + 1
    return emit(self, name, data)
end

-- 用 AI 代打本地席位：验证用，真实玩家由键盘/摇杆驱动
sim.bots[me.id] = Bot.Create(me)

local t = 0
local tick = 0
local phase = "menu"
local logTimer = 0
local phaseTimer = 0
local matchNo = 0
local MENU_DELAY = 2.5
local OVER_HOLD = 6.0
local stuck = {}
local oob = {}
local scoreSeen = {}
local maxAbsY = 0
local minX, maxX = 999, -999
local summary = {}

local function P(fmt, ...)
    print("[SOLO] " .. string.format(fmt, ...))
end

local function Snapshot()
    local hats, carried, mid, golden = 0, 0, 0, 0
    for _, h in pairs(Entities.Hats) do
        hats = hats + 1
        if h.carried then carried = carried + 1 end
        if h.camp == Settings.Camp.Middle and not h.carried then mid = mid + 1 end
        if h.golden then golden = golden + 1 end
    end
    local balls = 0
    for _ in pairs(Entities.Snowballs) do balls = balls + 1 end
    return hats, carried, mid, golden, balls
end

local function PlayerLine()
    local parts = {}
    for id = 1, sim.nextPlayerId - 1 do
        local p = Entities.Players[id]
        if p then
            local pos = p.node.position2D
            local b = sim.bots[id]
            parts[#parts + 1] = string.format(
                "#%d c%d s%d %s%s x=%.1f y=%.1f %s%s hp=%d state=%s dep=%d hit=%d tk=%d",
                id, p.camp, p.slot, p.charId, p.isBot and "" or "(P)",
                pos.x, pos.y,
                p.isGrounded and "G" or "A", p.isStunned and "S" or "-",
                #p.wornHats, b and b.state or "-",
                p.stats.deposited, p.stats.hits, p.stats.hitTaken)
        end
    end
    return table.concat(parts, " | ")
end

local function EventCounts()
    local keys = {}
    for k in pairs(counts) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. counts[k] end
    return table.concat(parts, " ")
end

local function ResetCounts()
    counts = {}
end

local function WatchPlayers(dt)
    for id = 1, sim.nextPlayerId - 1 do
        local p = Entities.Players[id]
        if p then
            local pos = p.node.position2D
            if pos.y < -4.5 or pos.y > 16 or pos.x < -26 or pos.x > 26 then
                if not oob[id] then
                    oob[id] = true
                    P("WARN OOB player#%d %s at x=%.2f y=%.2f", id, p.charId, pos.x, pos.y)
                end
            else
                oob[id] = nil
            end
            if pos.y > maxAbsY then maxAbsY = pos.y end
            if pos.x < minX then minX = pos.x end
            if pos.x > maxX then maxX = pos.x end

            local s = stuck[id] or { x = pos.x, y = pos.y, tm = 0, reported = false }
            local b = sim.bots[id]
            local isGuardIdle = b ~= nil and b.state == "Guard" and b.targetPlayerId == 0
            if not p.isStunned and not isGuardIdle
                and math.abs(pos.x - s.x) < 0.25 and math.abs(pos.y - s.y) < 0.25 then
                s.tm = s.tm + dt
                if s.tm > 4.0 and not s.reported then
                    s.reported = true
                    P("WARN STUCK player#%d %s (bot=%s state=%s) at x=%.2f y=%.2f for %.1fs",
                        id, p.charId, tostring(b ~= nil), b and b.state or "-", pos.x, pos.y, s.tm)
                end
            else
                s.x, s.y, s.tm, s.reported = pos.x, pos.y, 0, false
            end
            stuck[id] = s
        end
    end
end

local function StatsSummary()
    local out = {}
    for id = 1, sim.nextPlayerId - 1 do
        local p = Entities.Players[id]
        if p then
            local c = p.camp == Settings.Camp.Blue and "B" or "R"
            out[#out + 1] = string.format("%s%d:%s st%d dep%d hit%d tk%d",
                c, p.slot, p.charId, p.stats.stolen, p.stats.deposited,
                p.stats.hits, p.stats.hitTaken)
        end
    end
    return table.concat(out, " | ")
end

local function StartFirstMatch()
    matchNo = 1
    ResetCounts()
    sim.bots[me.id] = Bot.Create(me)
    Standalone.StartMatch("lazi")
    P("StartMatch#1 -> state=%d", sim.state)
    phase = "countdown"
end

local prevState = sim.state

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > MENU_DELAY then
            local blue, red, bots = 0, 0, 0
            for _, p in pairs(Entities.Players) do
                if p.camp == Settings.Camp.Blue then blue = blue + 1 else red = red + 1 end
                if p.isBot then bots = bots + 1 end
            end
            P("MENU state=%d players=%d blue=%d red=%d aiBots=%d local=%s(slot%d)",
                sim.state, blue + red, blue, red, bots, me.charId, me.slot)
            StartFirstMatch()
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            local hats, carried, mid = Snapshot()
            local grounded = 0
            for _, p in pairs(Entities.Players) do
                if p.isGrounded then grounded = grounded + 1 end
            end
            P("PLAYING#%d hats=%d carried=%d mid=%d grounded=%d/6 tick=%d",
                matchNo, hats, carried, mid, grounded, tick)
            logTimer = 0
            phase = "playing"
        end
        return
    end

    if phase == "playing" then
        WatchPlayers(dt)

        -- 比分/事件变化记录
        local key = sim.blueScore .. ":" .. sim.redScore
        if not scoreSeen[key] then
            scoreSeen[key] = true
            P("SCORE#%d %d:%d t=%.1f timeLeft=%.1f sudden=%s",
                matchNo, sim.blueScore, sim.redScore, sim.elapsed, sim.timeLeft,
                tostring(sim.suddenDeath))
        end

        logTimer = logTimer - dt
        if logTimer <= 0 then
            logTimer = 2.0
            local hats, carried, mid, golden, balls = Snapshot()
            P("TICK#%d t=%.1f left=%.1f score=%d:%d hats=%d carried=%d mid=%d gold=%d balls=%d",
                matchNo, sim.elapsed, sim.timeLeft, sim.blueScore, sim.redScore,
                hats, carried, mid, golden, balls)
            P("POS#%d %s", matchNo, PlayerLine())
        end

        if sim.state == sim.STATE.GameOver then
            local hats, carried, mid, golden, balls = Snapshot()
            P("GAMEOVER#%d tick=%d winner=%d reason=%d text=%s blue=%d red=%d elapsed=%.1f left=%.1f sudden=%s hats=%d balls=%d",
                matchNo, tick, sim.winner, sim.reason, tostring(sim.winnerText),
                sim.blueScore, sim.redScore, sim.elapsed, sim.timeLeft,
                tostring(sim.suddenDeath), hats, balls)
            P("STATS#%d %s", matchNo, StatsSummary())
            P("EVENTS#%d %s", matchNo, EventCounts())
            P("WORLD#%d minX=%.1f maxX=%.1f maxY=%.1f", matchNo, minX, maxX, maxAbsY)
            phase = "over_wait"
            phaseTimer = 0
        end
        return
    end

    if phase == "over_wait" then
        if phaseTimer >= OVER_HOLD then
            P("RESTART request state=%d", sim.state)
            Standalone.Restart()
            local hats = Snapshot()
            local allZero = sim.blueScore == 0 and sim.redScore == 0
                and sim.winner == 0 and not sim.suddenDeath
            P("AFTER_RESTART state=%d hats=%d scoresZero=%s",
                sim.state, hats, tostring(allZero))
            -- 第二局：换角色再开局
            matchNo = 2
            ResetCounts()
            maxAbsY, minX, maxX = 0, 999, -999
            stuck, oob, scoreSeen = {}, {}, {}
            sim.bots[me.id] = Bot.Create(me)
            Standalone.StartMatch("leizi")
            P("StartMatch#2 -> state=%d", sim.state)
            phase = "second_countdown"
            phaseTimer = 0
        end
        return
    end

    if phase == "second_countdown" then
        if sim.state == sim.STATE.Playing then
            local hats, carried, mid = Snapshot()
            P("PLAYING#2 hats=%d carried=%d mid=%d", hats, carried, mid)
            phase = "second_play"
            phaseTimer = 0
            logTimer = 0
        end
        return
    end

    if phase == "second_play" then
        WatchPlayers(dt)
        logTimer = logTimer - dt
        if logTimer <= 0 then
            logTimer = 2.0
            local hats, carried, mid = Snapshot()
            P("TICK#2 t=%.1f left=%.1f score=%d:%d hats=%d carried=%d mid=%d",
                sim.elapsed, sim.timeLeft, sim.blueScore, sim.redScore, hats, carried, mid)
        end
        if phaseTimer >= 6.0 or sim.state == sim.STATE.GameOver then
            P("DONE match2 state=%d elapsed=%.1f score=%d:%d events=%s",
                sim.state, sim.elapsed, sim.blueScore, sim.redScore, EventCounts())
            phase = "done"
        end
        return
    end
end

P("entry loaded")
