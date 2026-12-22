-- ============================================================================
-- validate_client_switch.lua — 联机客户端（preview / IsNetworkMode）切本地模式验证
-- 链路：Client.Start → 点模式按钮(Menu.ToggleMode) → Client.SwitchToLocal("solo")
--       → 单机菜单再切到 duel / brawl → 开乱斗局（大地图 + AI 帽）
--       → 再点模式按钮到 online → SwitchToOnline 回到联机客户端
-- ============================================================================

local Client = require("network.Client")
local Standalone = require("network.Standalone")
local Menu = require("ui.Menu")
local Profile = require("core.Profile")
local World = require("core.World")
local Entities = require("game.Entities")

Profile.Reload()
Profile.SetTutorialSeen(true)
Profile.SetVolume(70)
Profile.SetMuted(true)

local pass, fail = 0, 0
local function P(fmt, ...)
    print("[CLIENT-SW] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local phase = "boot"
local t, phaseT = 0, 0
local startPos = {}
local maxDx = {}
local playT = 0

local function Drive(dt)
    t = t + dt
    phaseT = phaseT + dt
    if phase == "boot" then
        if phaseT < 0.3 then return end
        Check("client_starts_online", Menu.GetMode() == "online",
            string.format("mode=%s", tostring(Menu.GetMode())))
        Menu.ToggleMode()   -- 联机客户端点「模式」：切到本地单机
        local sim = Standalone.GetSim()
        Check("client_switch_to_local", Standalone.IsRunning() == true and sim ~= nil,
            string.format("running=%s", tostring(Standalone.IsRunning())))
        Check("client_local_solo_mode", Standalone.GetMode() == "solo" and Menu.GetMode() == "solo",
            string.format("standalone=%s menu=%s", tostring(Standalone.GetMode()), tostring(Menu.GetMode())))
        Check("client_local_select_state", sim ~= nil and sim.state == sim.STATE.Selecting,
            string.format("state=%s", tostring(sim and sim.state)))
        phase = "solo_wait"
        phaseT = 0
    elseif phase == "solo_wait" then
        if phaseT < 0.35 then return end
        -- 单机菜单里继续点模式按钮：solo → duel → brawl
        Menu.ToggleMode()
        Check("local_toggle_duel", Standalone.GetMode() == "duel" and Menu.GetMode() == "duel",
            string.format("standalone=%s menu=%s", tostring(Standalone.GetMode()), tostring(Menu.GetMode())))
        Menu.ToggleMode()
        local sim = Standalone.GetSim()
        Check("local_toggle_brawl", Standalone.GetMode() == "brawl" and Menu.GetMode() == "brawl"
            and sim ~= nil and sim.mode == "brawl",
            string.format("standalone=%s menu=%s sim=%s", tostring(Standalone.GetMode()),
                tostring(Menu.GetMode()), tostring(sim and sim.mode)))
        Standalone.StartMatch("lazi")
        sim = Standalone.GetSim()
        sim.countdown = 0.1
        local roster = 0
        for _ in pairs(Entities.Players) do roster = roster + 1 end
        local hats = 0
        for _ in pairs(Entities.Hats) do hats = hats + 1 end
        Check("local_brawl_starts_on_big_map", World.levelKey == "brawl" and sim.mode == "brawl",
            string.format("level=%s mode=%s", tostring(World.levelKey), tostring(sim.mode)))
        Check("local_brawl_roster_and_hats", roster == 6 and hats > 0,
            string.format("players=%d hats=%d", roster, hats))
        phase = "brawl_wait"
        phaseT = 0
    elseif phase == "brawl_wait" then
        local sim = Standalone.GetSim()
        if sim == nil or sim.state ~= sim.STATE.Playing then return end
        for id, p in pairs(Entities.Players) do
            if sim.bots[id] ~= nil and p.node ~= nil then
                startPos[id] = p.node.position2D.x
                maxDx[id] = 0
            end
        end
        playT = 0
        phase = "brawl_run"
    elseif phase == "brawl_run" then
        local sim = Standalone.GetSim()
        playT = playT + dt
        for id, p in pairs(Entities.Players) do
            if sim.bots[id] ~= nil and startPos[id] ~= nil and p.node ~= nil then
                local dx = math.abs(p.node.position2D.x - startPos[id])
                if dx > maxDx[id] then maxDx[id] = dx end
            end
        end
        if playT < 4.0 then return end
        local moved, count, best = 0, 0, 0
        for id, _ in pairs(startPos) do
            count = count + 1
            if maxDx[id] > 2.0 then moved = moved + 1 end
            if maxDx[id] > best then best = maxDx[id] end
        end
        Check("local_brawl_ai_runs", count >= 5 and moved >= count - 1,
            string.format("bots=%d moved=%d maxDx=%.2f", count, moved, best))
        -- 再点模式按钮：brawl → online → 切回联机客户端
        Menu.ToggleMode()
        Check("local_back_to_online", Standalone.IsRunning() == false and Menu.GetMode() == "online",
            string.format("running=%s mode=%s", tostring(Standalone.IsRunning()), tostring(Menu.GetMode())))
        phase = "done"
        P("RESULT pass=%d fail=%d", pass, fail)
    end
end

Client.onTick = function(dt) Drive(dt) end
-- 切到单机后由 Standalone.onTick 继续驱动
Standalone.onTick = function(dt) Drive(dt) end

-- 在 boot 阶段由 Client.Update 驱动（Client.onTick）；Client.Start 会重建渲染
Client.Start()
P("entry loaded")
