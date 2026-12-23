-- ============================================================================
-- validate_brawl_ai.lua — 乱斗模式 AI 实测：AI 会自己找帽、跳上平台、捡帽计分
-- 真实跑 Bot.Update + 物理，不冻结 AI；观察约 9 秒乱斗对局
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local World = require("core.World")
local Menu = require("ui.Menu")
local Profile = require("core.Profile")

Profile.Reload()
Profile.SetTutorialSeen(true)
Standalone.Start()

local sim = Standalone.GetSim()
local pass, fail = 0, 0
local function P(fmt, ...)
    print("[BRAWL-AI] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local phase = "boot"
local bootT, playT = 0, 0
local startPos = {}
local maxDx, maxRise = {}, {}
local everCarried = 0
local jumpSeen = 0
local peakScore = 0

local function TotalScore()
    return (sim.blueScore or 0) + (sim.redScore or 0)
end

local function FootY(p)
    return p.node.position2D.y
end

Standalone.onTick = function(dt)
    bootT = bootT + dt
    if phase == "boot" then
        if bootT < 0.5 then return end
        Menu.SetMode("brawl")
        Standalone.SetMode("brawl")
        Standalone.StartMatch("lazi")
        sim = Standalone.GetSim()
        sim.countdown = 0.1
        phase = "wait"
        return
    end
    if phase == "wait" then
        if sim.state ~= sim.STATE.Playing then return end
        for id, p in pairs(Entities.Players) do
            if sim.bots[id] ~= nil then
                local pos = p.node.position2D
                startPos[id] = { x = pos.x, y = pos.y }
                maxDx[id] = 0
                maxRise[id] = 0
            end
        end
        phase = "run"
        playT = 0
        return
    end
    if phase == "run" then
        playT = playT + dt
        for id, p in pairs(Entities.Players) do
            if sim.bots[id] ~= nil and startPos[id] ~= nil then
                local pos = p.node.position2D
                local dx = math.abs(pos.x - startPos[id].x)
                local rise = pos.y - startPos[id].y
                if dx > maxDx[id] then maxDx[id] = dx end
                if rise > maxRise[id] then maxRise[id] = rise end
                if rise > 0.9 then jumpSeen = jumpSeen + 1 end
            end
        end
        local carried = 0
        for _, hat in pairs(Entities.Hats) do
            if hat.carried then carried = carried + 1 end
        end
        if carried > everCarried then everCarried = carried end
        if TotalScore() > peakScore then peakScore = TotalScore() end
        if playT >= 9.0 then
            local movedBots, movedCount = 0, 0
            local maxBotDx, maxBotRise = 0, 0
            for id, _ in pairs(startPos) do
                movedCount = movedCount + 1
                if maxDx[id] > 2.0 then movedBots = movedBots + 1 end
                if maxDx[id] > maxBotDx then maxBotDx = maxDx[id] end
                if maxRise[id] > maxBotRise then maxBotRise = maxRise[id] end
            end
            P("DIAG bots=%d moved=%d maxDx=%.2f maxRise=%.2f everCarried=%d peakScore=%d blue=%d red=%d hats=%d",
                movedCount, movedBots, maxBotDx, maxBotRise, everCarried, peakScore,
                sim.blueScore or 0, sim.redScore or 0, (function()
                    local n = 0
                    for _ in pairs(Entities.Hats) do n = n + 1 end
                    return n
                end)())
            Check("brawl_ai_started", movedCount >= 5,
                string.format("bots=%d", movedCount))
            Check("brawl_ai_moves_to_hats", movedBots >= movedCount - 1 and maxBotDx > 3.0,
                string.format("moved=%d/%d maxDx=%.2f", movedBots, movedCount, maxBotDx))
            Check("brawl_ai_jumps_for_platforms", jumpSeen > 0 and maxBotRise > 0.8,
                string.format("jumpTicks=%d maxRise=%.2f", jumpSeen, maxBotRise))
            Check("brawl_ai_picks_up_hats", everCarried > 0 or peakScore > 0,
                string.format("everCarried=%d peakScore=%d", everCarried, peakScore))
            Check("brawl_ai_on_brawl_map", World.levelKey == "brawl" and sim.mode == "brawl",
                string.format("level=%s mode=%s", tostring(World.levelKey), tostring(sim.mode)))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
    end
end

P("entry loaded")
