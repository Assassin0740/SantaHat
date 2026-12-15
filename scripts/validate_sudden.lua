-- ============================================================================
-- validate_sudden.lua — 加时赛（金帽）路径自动化验证
-- 流程：选角 → 开局 → 倒计时 → 开打后把剩余时间压到 2 秒（此时 0:0）
--       → 时间到进入加时 → 观察金帽生成 / 被抢 / 入库 → 金帽制胜结算
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Bot = require("game.Bot")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local emit = sim.Emit
local counts = {}
sim.Emit = function(self, name, data)
    counts[name] = (counts[name] or 0) + 1
    return emit(self, name, data)
end

sim.bots[me.id] = Bot.Create(me)

local t = 0
local tick = 0
local phase = "menu"
local phaseTimer = 0
local logTimer = 0
local MENU_DELAY = 1.0
local FORCE_LEFT = 2.0
local forced = false
local goldenId = 0
local suddenAt = -1
local holderSeen = {}
local everTargeted = false

local function P(fmt, ...)
    print("[SUDDEN] " .. string.format(fmt, ...))
end

local function EventCounts()
    local keys = {}
    for k in pairs(counts) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. counts[k] end
    return table.concat(parts, " ")
end

local function GoldenInfo()
    if goldenId == 0 then return "none" end
    for _, hat in pairs(Entities.Hats) do
        if hat.id == goldenId then
            local hp = hat.node.position2D
            local who = hat.carried and ("carriedBy#" .. tostring(hat.owner)) or "free"
            return string.format("id=%d %s camp=%d x=%.1f y=%.1f cd=%.1f",
                goldenId, who, hat.camp, hp.x, hp.y, hat.cooldown or 0)
        end
    end
    return "gone"
end

local function PlayerBrief()
    local parts = {}
    for id = 1, sim.nextPlayerId - 1 do
        local p = Entities.Players[id]
        if p then
            local b = sim.bots[id]
            local pos = p.node.position2D
            local tgt = b and b.targetHatId == goldenId and "★" or ""
            parts[#parts + 1] = string.format("#%d c%d s%d %s x=%.1f hp=%d %s%s",
                id, p.camp, p.slot, p.charId, pos.x, #p.wornHats,
                b and b.state or "-", tgt)
        end
    end
    return table.concat(parts, " | ")
end

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > MENU_DELAY then
            sim.bots[me.id] = Bot.Create(me)
            Standalone.StartMatch("lazi")
            P("StartMatch -> state=%d", sim.state)
            phase = "countdown"
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            P("PLAYING tick=%d timeLeft=%.1f score=%d:%d", tick, sim.timeLeft, sim.blueScore, sim.redScore)
            phase = "playing"
            phaseTimer = 0
            logTimer = 0
        end
        return
    end

    if phase == "playing" then
        -- 开打 1 秒后把剩余时间压到 2 秒，同时保证平分，强制进入加时
        if not forced and phaseTimer >= 1.0 then
            forced = true
            sim.timeLeft = FORCE_LEFT
            P("FORCE timeLeft=%.1f score=%d:%d", sim.timeLeft, sim.blueScore, sim.redScore)
        end

        if sim.suddenDeath and suddenAt < 0 then
            suddenAt = sim.elapsed
            for _, hat in pairs(Entities.Hats) do
                if hat.golden then goldenId = hat.id end
            end
            local hats = 0
            for _ in pairs(Entities.Hats) do hats = hats + 1 end
            P("SUDDEN t=%.1f tick=%d golden=%s hats=%d timeLeft=%.1f suddenScore=%d:%d",
                sim.elapsed, tick, GoldenInfo(), hats, sim.timeLeft, sim.suddenBlue, sim.suddenRed)
            phase = "sudden"
            phaseTimer = 0
            logTimer = 0
        end

        if sim.state == sim.STATE.GameOver then
            P("GAMEOVER tick=%d winner=%d reason=%d text=%s blue=%d red=%d elapsed=%.1f sudden=%s golden=%s",
                tick, sim.winner, sim.reason, tostring(sim.winnerText), sim.blueScore, sim.redScore,
                sim.elapsed, tostring(sim.suddenDeath), GoldenInfo())
            P("EVENTS %s", EventCounts())
            phase = "done"
            phaseTimer = 0
        end
        return
    end

    if phase == "sudden" then
        if sim.timeLeft < 2.0 then forced = true end
        logTimer = logTimer - dt
        if logTimer <= 0 then
            logTimer = 0.4
            local who = GoldenInfo()
            if who ~= "none" and who ~= "gone" then
                holderSeen[who:match("^id=%d+ (%S+)")] = true
            end
            local targeted = false
            for _, b in pairs(sim.bots) do
                if b.targetHatId == goldenId then targeted = true end
            end
            if targeted then everTargeted = true end
            P("T+%.1f left=%.1f score=%d:%d golden=[%s] targeted=%s | %s",
                phaseTimer, sim.timeLeft, sim.blueScore, sim.redScore, who, tostring(targeted), PlayerBrief())
        end
        if sim.state == sim.STATE.GameOver then
            local who = GoldenInfo()
            P("GAMEOVER tick=%d winner=%d reason=%d text=%s blue=%d red=%d elapsed=%.1f sudden=%s golden=[%s]",
                tick, sim.winner, sim.reason, tostring(sim.winnerText), sim.blueScore, sim.redScore,
                sim.elapsed, tostring(sim.suddenDeath), who)
            P("EVENTS %s", EventCounts())
            P("CHECK reasonIsSudden=%s goldenTargeted=%s", tostring(sim.reason == 3), tostring(everTargeted))
            phase = "done"
            phaseTimer = 0
        elseif phaseTimer > 35 then
            P("TIMEOUT sudden did not resolve left=%.1f score=%d:%d golden=[%s]",
                sim.timeLeft, sim.blueScore, sim.redScore, GoldenInfo())
            phase = "done"
        end
        return
    end
end

P("entry loaded")
