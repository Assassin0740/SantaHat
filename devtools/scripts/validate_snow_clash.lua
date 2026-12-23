-- ============================================================================
-- validate_snow_clash.lua — 雪球对撞抵消（防守玩法）+ 5 血制验证
-- 覆盖：
--   1) 生命配置：满血 5 点、满蓄力命中扣 1 → 满蓄力也要打 5 下才倒地
--   2) 雪球碰撞掩码：出手即带敌方玩家 + 敌方雪球分组，不带己方雪球
--   3) 对撞按蓄力时间「大减小」：大球存活并扣掉小球蓄力（体积/节点 Ratio 降级、
--      飞行方向/速度不被撞偏），小球碎掉；同蓄力双方同归于尽
--   4) 红方大球吃掉蓝方小球后继续命中本地玩家 → 正常扣 1 血
--   5) 本地玩家连吃 5 发满蓄力命中 → 血量归零倒地（View 画雪人）、
--      节点 Hp/Down 同步正确、RespawnDelay 后在己方基地复活满血带无敌
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Util = require("core.Util")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
sim.bots = {}
sim.attractBots = {}

local pass, fail = 0, 0
local function P(fmt, ...)
    print("[CLASH] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local emitted = {}
local rawEmit = sim.Emit
sim.Emit = function(self, name, data)
    emitted[#emitted + 1] = { name = name, data = data or {} }
    return rawEmit(self, name, data)
end
local function LastEvent(name, from)
    for i = #emitted, (from or 1), -1 do
        if emitted[i].name == name then return emitted[i].data end
    end
    return nil
end

local function VariantNum(node, key, default)
    return Util.VariantNum(node:GetVar(key), default)
end

local function SpawnBall(owner, chargeTime, x, y, vx, vy)
    return Entities.CreateSnowball(sim, {
        x = x, y = y, vx = vx, vy = vy,
        owner = owner, chargeTime = chargeTime,
        ratio = Util.Clamp01(chargeTime / Settings.Snowball.MaxChargeTime),
    })
end

local function RemoveBall(ball)
    if ball ~= nil and Entities.Snowballs[ball.id] ~= nil then
        Entities.RemoveSnowball(sim, ball)
    end
end

local H = Settings.Health
local S = Settings.Snowball
local G = Settings.Group
local Camp = Settings.Camp

local script = coroutine.create(function(dt)
    local enemy = nil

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

    sim.bots = {}
    for _ = 1, 5 do coroutine.yield() end
    sim.neutralTimer = 60
    for _, p in pairs(Entities.Players) do
        p.input.moveX = 0
        p.input.chargeHeld = false
        p.input.jumpHeld = false
        p.body.linearVelocity = Vector2(0, 0)
        if p.camp ~= me.camp and enemy == nil then enemy = p end
    end
    if enemy == nil then
        Check("enemy_present", false, "no enemy player")
        P("RESULT pass=%d fail=%d", pass, fail)
        return
    end

    -- 1) 5 血制：满蓄力命中扣 1，满血 5 → 满蓄力打 5 下
    local dmgFull = Entities.DamageAmount(1.0)
    Check("hp_five_full_charge_five_hits",
        H.MaxHP == 5 and dmgFull == 1 and math.ceil(H.MaxHP / dmgFull) == 5,
        string.format("maxHp=%d fullDmg=%d", H.MaxHP, dmgFull))
    Check("clash_config_present", (S.ClashMinRemain or -1) >= 0,
        "ClashMinRemain=" .. tostring(S.ClashMinRemain))

    -- 2) 雪球碰撞掩码：出手即含敌方玩家 + 敌方雪球（不含己方雪球）
    local probe = SpawnBall(me, 0.6, -6, 3, 0, 0)
    local expectMask = G.World + Settings.EnemyPlayerGroup(me.camp) + Settings.EnemySnowballGroup(me.camp)
    Check("blue_ball_mask_enemy_player_and_ball", probe.shape.maskBits == expectMask,
        string.format("mask=%d expect=%d", probe.shape.maskBits, expectMask))
    RemoveBall(probe)
    probe = SpawnBall(enemy, 0.6, -6, 3, 0, 0)
    expectMask = G.World + Settings.EnemyPlayerGroup(enemy.camp) + Settings.EnemySnowballGroup(enemy.camp)
    Check("red_ball_mask_enemy_player_and_ball", probe.shape.maskBits == expectMask,
        string.format("mask=%d expect=%d", probe.shape.maskBits, expectMask))
    RemoveBall(probe)

    -- 3) 大减小：蓝球 1.2s vs 红球 0.4s → 蓝球胜出，蓄力 0.8s，继续原速飞行
    local b1 = SpawnBall(me, 1.2, -8, 3, 10, 0)
    local r1 = SpawnBall(enemy, 0.4, -7.6, 3, -10, 0)
    sim:UpdateSnowballs(0.001)   -- 采样对撞前速度
    local evBefore = #emitted
    sim:OnBeginContact(nil, nil, b1.node, r1.node)
    Check("clash_small_destroyed", r1.hasHit == true, "small.hasHit=" .. tostring(r1.hasHit))
    Check("clash_big_survives", b1.hasHit == false, "big.hasHit=" .. tostring(b1.hasHit))
    Check("clash_charge_subtracted", math.abs(b1.chargeTime - 0.8) < 1e-6,
        string.format("charge=%.4f expect=0.8000", b1.chargeTime))
    local expectRatio = 0.8 / S.MaxChargeTime
    Check("clash_ratio_and_var", math.abs(b1.ratio - expectRatio) < 1e-6
        and math.abs(VariantNum(b1.node, "Ratio", -1) - expectRatio) < 1e-6,
        string.format("ratio=%.4f var=%s", b1.ratio, tostring(VariantNum(b1.node, "Ratio", -1))))
    Check("clash_velocity_kept", math.abs(b1.body.linearVelocity.x - 10) < 1e-3,
        string.format("vx=%.3f", b1.body.linearVelocity.x))
    local ce = LastEvent("SnowballClash", evBefore)
    Check("clash_event_winner", ce ~= nil and ce.winnerId == b1.id
        and ce.winnerCamp == me.camp and math.abs((ce.remain or -1) - 0.8) < 1e-6,
        string.format("winner=%s camp=%s remain=%s", tostring(ce and ce.winnerId),
            tostring(ce and ce.winnerCamp), tostring(ce and ce.remain)))
    sim:UpdateSnowballs(0.016)
    Check("clash_removed_small_only",
        Entities.Snowballs[r1.id] == nil and Entities.Snowballs[b1.id] ~= nil,
        string.format("smallAlive=%s bigAlive=%s", tostring(Entities.Snowballs[r1.id] ~= nil),
            tostring(Entities.Snowballs[b1.id] ~= nil)))
    RemoveBall(b1)

    -- 4) 同蓄力对撞：双方同归于尽
    local b2 = SpawnBall(me, 0.8, -8, 3, 10, 0)
    local r2 = SpawnBall(enemy, 0.8, -7.6, 3, -10, 0)
    sim:UpdateSnowballs(0.001)
    evBefore = #emitted
    sim:OnBeginContact(nil, nil, b2.node, r2.node)
    ce = LastEvent("SnowballClash", evBefore)
    Check("clash_equal_cancels_both", b2.hasHit == true and r2.hasHit == true
        and ce ~= nil and ce.winnerId == 0,
        string.format("b=%s r=%s winner=%s", tostring(b2.hasHit), tostring(r2.hasHit),
            tostring(ce and ce.winnerId)))
    sim:UpdateSnowballs(0.016)
    Check("clash_equal_both_removed",
        Entities.Snowballs[b2.id] == nil and Entities.Snowballs[r2.id] == nil,
        "both removed")

    -- 5) 红方大球（1.0）吃掉蓝方小球（0.3）→ 剩 0.7s，继续命中本地玩家扣 1 血
    local b3 = SpawnBall(me, 0.3, -8, 3, 10, 0)
    local r3 = SpawnBall(enemy, 1.0, -7.6, 3, -10, 0)
    sim:UpdateSnowballs(0.001)
    sim:OnBeginContact(nil, nil, b3.node, r3.node)
    Check("red_big_beats_blue_small", r3.hasHit == false and b3.hasHit == true
        and math.abs(r3.chargeTime - 0.7) < 1e-6,
        string.format("redCharge=%.4f blueHit=%s", r3.chargeTime, tostring(b3.hasHit)))
    me.hp = H.MaxHP
    me.isDown = false
    me.invulnTimer = 0
    sim:OnSnowballContact(r3, me.node)
    Check("weakened_ball_still_hits", me.hp == H.MaxHP - 1 and r3.hasHit == true,
        string.format("hp=%s ballHit=%s", tostring(me.hp), tostring(r3.hasHit)))
    sim:UpdateSnowballs(0.016)
    RemoveBall(r3)

    -- 6) 满蓄力连打 5 下：血量 5→0 倒地（View 读 Hp/Down 画雪人），延迟后基地复活
    me.hp = H.MaxHP
    me.isDown = false
    me.invulnTimer = 0
    me.respawnTimer = 0
    me.wornHats = {}
    local hits = 0
    for i = 1, H.MaxHP do
        me.invulnTimer = 0
        local ball = {
            ownerId = enemy.id, ownerCamp = enemy.camp, node = me.node,
            body = { linearVelocity = Vector2(0, 0) },
            chargeTime = S.MaxChargeTime, ratio = 1.0, hasHit = false,
        }
        sim:OnSnowballContact(ball, me.node)
        sim.hitStop = 0
        hits = i
        if i < H.MaxHP then
            Check("hit_" .. i .. "_leans_not_down", me.isDown == false and me.hp == H.MaxHP - i,
                string.format("hp=%s down=%s", tostring(me.hp), tostring(me.isDown)))
        end
    end
    Check("five_hits_down", hits == 5 and me.hp == 0 and me.isDown == true,
        string.format("hits=%d hp=%s down=%s", hits, tostring(me.hp), tostring(me.isDown)))
    Check("down_respawn_timer", math.abs(me.respawnTimer - H.RespawnDelay) < 1e-6,
        string.format("timer=%.3f", me.respawnTimer))

    -- 同步到节点：View 读 Hp=0 / Down=true → 画满身雪/雪人 + 空血条
    sim:SyncPlayers()
    Check("down_synced_to_node",
        VariantNum(me.node, Settings.VARS.Hp, -1) == 0
        and Util.VariantBool(me.node:GetVar(Settings.VARS.Down), false) == true,
        string.format("nodeHp=%s nodeDown=%s",
            tostring(VariantNum(me.node, Settings.VARS.Hp, -1)),
            tostring(Util.VariantBool(me.node:GetVar(Settings.VARS.Down), false))))

    local spawn = Settings.Level.TeamSpawns[me.camp][me.slot]
        or Settings.Level.Spawns[me.camp]
    sim:UpdatePlayer(me, H.RespawnDelay * 0.5)
    Check("down_half_delay_still_down", me.isDown == true and me.respawnTimer > 0,
        string.format("timer=%.3f", me.respawnTimer))
    sim:UpdatePlayer(me, H.RespawnDelay * 0.5 + 0.05)
    local pos = me.node.position2D
    local dist = math.sqrt((pos.x - spawn.x) ^ 2 + (pos.y - spawn.y) ^ 2)
    Check("respawn_alive_full_hp", me.isDown == false and me.hp == H.MaxHP,
        string.format("down=%s hp=%s", tostring(me.isDown), tostring(me.hp)))
    Check("respawn_at_own_base", dist < 0.1, string.format("dist=%.3f", dist))
    Check("respawn_invuln", me.invulnTimer >= H.RespawnInvuln - 1e-6,
        string.format("invuln=%.3f", me.invulnTimer))
    sim:SyncPlayers()
    Check("respawn_synced_to_node",
        VariantNum(me.node, Settings.VARS.Hp, -1) == H.MaxHP
        and Util.VariantBool(me.node:GetVar(Settings.VARS.Down), true) == false,
        string.format("nodeHp=%s nodeDown=%s",
            tostring(VariantNum(me.node, Settings.VARS.Hp, -1)),
            tostring(Util.VariantBool(me.node:GetVar(Settings.VARS.Down), true))))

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

local bootT = 0
local started = false
local baseTick = Standalone.onTick
Standalone.onTick = function(dt)
    bootT = bootT + dt
    if not started and bootT > 0.5 then
        started = true
        Standalone.StartMatch("lazi")
        -- StartMatch 会重建全部玩家节点：必须重新取本地玩家与 sim
        me = Standalone.GetLocalPlayer()
        sim = Standalone.GetSim()
        P("StartMatch lazi state=%d", sim.state)
    end
    baseTick(dt)
end

P("entry loaded")
