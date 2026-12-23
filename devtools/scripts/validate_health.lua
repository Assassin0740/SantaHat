-- ============================================================================
-- validate_health.lua — 生命值 / 倒地复活系统验证
-- 覆盖：扣血取值、倒地掉帽（帽子留原地不跟回基地）、复活延迟、复活位置在己方基地、
--       复活无敌、联机事件名与 Stats 第 9 列 hp。
-- 直接驱动 Sim 权威逻辑，不依赖 Bot 决策、不改存档。
-- ============================================================================

pcall(function()
    if graphics ~= nil and graphics.SetVSync ~= nil then graphics:SetVSync(false) end
    if engine ~= nil and engine.SetMaxFps ~= nil then engine:SetMaxFps(0) end
end)

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Util = require("core.Util")
local Hud = require("ui.Hud")
local Shared = require("network.Shared")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
sim.bots = {}
sim.attractBots = {}

local pass, fail = 0, 0
local function P(fmt, ...)
    print("[HEALTH] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

-- 截获表现事件
local emitted = {}
local rawEmit = sim.Emit
sim.Emit = function(self, name, data)
    emitted[#emitted + 1] = { name = name, data = data }
    return rawEmit(self, name, data)
end

local function CountEvent(name, from)
    local n = 0
    for i = (from or 1), #emitted do
        if emitted[i].name == name then n = n + 1 end
    end
    return n
end

local H = Settings.Health

local script = coroutine.create(function(dt)
    -- 等开局进入 Playing
    local guard = 0
    while sim.state ~= sim.STATE.Playing and guard < 900 do
        guard = guard + 1
        coroutine.yield()
    end
    if sim.state ~= sim.STATE.Playing then
        Check("match_started", false, "state=" .. tostring(sim.state))
        P("RESULT pass=%d fail=%d", pass, fail)
        return
    end
    Check("match_started", true, "state=Playing")

    -- 再跑几帧让实体与物理稳定
    for _ = 1, 20 do coroutine.yield() end
    sim.neutralTimer = 60      -- 验证期间不刷中立帽

    -- 1) 配置值合理性
    Check("config_positive",
        H.MaxHP > 0 and H.DamageMin > 0 and H.DamageMax >= H.DamageMin
        and H.RespawnDelay > 0 and H.RespawnInvuln > 0,
        string.format("max=%d dmgMin=%d dmgMax=%d delay=%.2f inv=%.2f",
            H.MaxHP, H.DamageMin, H.DamageMax, H.RespawnDelay, H.RespawnInvuln))

    -- 2) 开局满血
    Check("start_full_hp", me.hp == H.MaxHP, string.format("hp=%s", tostring(me.hp)))

    -- 3) 扣血取值：弱蓄力 / 满蓄力
    local dmgWeak = Entities.DamageAmount(0)
    local dmgFull = Entities.DamageAmount(1)
    Check("damage_charge_linked", dmgWeak == H.DamageMin and dmgFull == H.DamageMax,
        string.format("weak=%d full=%d", dmgWeak, dmgFull))
    Check("full_charge_five_hits", H.MaxHP == 5 and dmgFull == 1 and H.MaxHP / dmgFull == 5,
        string.format("maxHp=%d fullDmg=%d hits=%d", H.MaxHP, dmgFull, H.MaxHP / math.max(1, dmgFull)))

    -- 4) 背 2 顶帽子，然后血量归零倒地
    local mp = me.node.position2D
    local h1 = Entities.CreateHat(sim, mp.x + 0.6, mp.y + 0.4, Settings.Camp.Middle)
    local h2 = Entities.CreateHat(sim, mp.x - 0.6, mp.y + 0.4, Settings.Camp.Middle)
    Entities.PickUpHat(sim, me, h1)
    Entities.PickUpHat(sim, me, h2)
    Check("carried_two", #me.wornHats == 2, string.format("worn=%d", #me.wornHats))

    -- 把人挪到对面基地门口（模拟「赖在对面家」），再倒地
    local enemyBase = Settings.Level.Bases[2]
    me.node:SetPosition2D(enemyBase.x - 1.5, mp.y)
    Entities.LockHats(me)          -- 帽子跟着人走到对面基地门口
    me.hp = 0
    local evBefore = #emitted
    local dropped = Entities.DropAllHats(sim, me)
    Entities.DownPlayer(sim, me)

    Check("down_state", me.isDown == true and me.hp == 0 and #me.wornHats == 0 and dropped == 2,
        string.format("down=%s hp=%d worn=%d dropped=%d",
            tostring(me.isDown), me.hp, #me.wornHats, dropped))
    Check("down_timer", math.abs(me.respawnTimer - H.RespawnDelay) < 1e-6,
        string.format("respawnTimer=%.3f", me.respawnTimer))
    Check("down_event", CountEvent("PlayerDown", evBefore + 1) >= 1, "PlayerDown 已下发")

    -- 5) 帽子留在原地（没跟回基地）：帽子节点 x 仍在对面基地附近
    local hx = h1.node.position2D.x
    Check("hats_stay_in_place", math.abs(hx - (enemyBase.x - 1.5)) < 3.0,
        string.format("hatX=%.2f enemyBaseX=%.2f", hx, enemyBase.x))

    -- 6) 复活延迟：只走一半倒计时，仍然倒地
    local evMid = #emitted
    sim:UpdatePlayer(me, H.RespawnDelay * 0.5)
    local stillDown = me.isDown == true
    local noRespawnYet = CountEvent("PlayerRespawn", evMid + 1) == 0
    Check("respawn_delay", stillDown and noRespawnYet,
        string.format("stillDown=%s noRespawn=%s", tostring(stillDown), tostring(noRespawnYet)))

    -- 7) 倒计时走完：回己方基地复活
    local spawn = Settings.Level.TeamSpawns[me.camp][me.slot]
        or Settings.Level.Spawns[me.camp]
    local evEnd = #emitted
    sim:UpdatePlayer(me, H.RespawnDelay * 0.5 + 0.05)
    local pos = me.node.position2D
    local dist = math.sqrt((pos.x - spawn.x) ^ 2 + (pos.y - spawn.y) ^ 2)

    Check("respawn_not_down", me.isDown == false and me.respawnTimer <= 0,
        string.format("down=%s timer=%.3f", tostring(me.isDown), me.respawnTimer))
    Check("respawn_at_own_base", dist < 0.1,
        string.format("dx=%.3f dy=%.3f dist=%.3f", pos.x - spawn.x, pos.y - spawn.y, dist))
    Check("respawn_full_hp", me.hp == H.MaxHP, string.format("hp=%d", me.hp))
    Check("respawn_invuln", me.invulnTimer >= H.RespawnInvuln - 1e-6,
        string.format("invuln=%.3f", me.invulnTimer))
    Check("respawn_event", CountEvent("PlayerRespawn", evEnd + 1) >= 1, "PlayerRespawn 已下发")

    -- 8) 联机：事件名已登记；Stats 第 9 列 hp 能解析回读
    Check("network_events",
        Shared.EVENTS.PLAYER_DOWN ~= nil and Shared.EVENTS.PLAYER_RESPAWN ~= nil,
        "PLAYER_DOWN / PLAYER_RESPAWN 已登记")

    sim:SyncStats(true)
    local statsStr = Util.VariantStr(sim.stateNode:GetVar("Stats"), "")
    local rows = Hud.ParseStats(statsStr)
    local mine = nil
    for _, r in ipairs(rows) do
        if r.id == me.id then mine = r; break end
    end
    Check("network_stats_hp", mine ~= nil and mine.hp == me.hp,
        string.format("rows=%d myHp=%s expect=%d", #rows,
            mine and tostring(mine.hp) or "nil", me.hp))

    P("RESULT pass=%d fail=%d", pass, fail)
end)

Standalone.onTick = function(dt)
    if sim.state == sim.STATE.Playing then
        sim.neutralTimer = 60
    end
    if coroutine.status(script) == "dead" then return end
    local ok, err = coroutine.resume(script, dt)
    if not ok then
        P("COROUTINE_ERROR %s", tostring(err))
        Check("script_no_error", false, tostring(err))
        P("RESULT pass=%d fail=%d", pass, fail)
        script = coroutine.create(function() coroutine.yield() end)
    end
end

-- 延迟启动开局（与其它验证脚本一致：先让 Standalone.Start 完成初始化）
local bootT = 0
local started = false
local baseTick = Standalone.onTick
Standalone.onTick = function(dt)
    bootT = bootT + dt
    if not started and bootT > 0.5 then
        started = true
        Standalone.StartMatch("lazi")
        -- StartMatch 会 RebuildRoster() 重建全部玩家节点，开局前抓的 me 已失效，
        -- 必须重新取引擎侧的本地玩家，否则 me.node 是已销毁节点（invalid 'self'）。
        me = Standalone.GetLocalPlayer()
        sim = Standalone.GetSim()
        P("StartMatch lazi state=%d", sim.state)
    end
    baseTick(dt)
end

P("entry loaded")
