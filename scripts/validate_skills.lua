-- ============================================================================
-- validate_skills.lua — 10 角色特色技能机制自动化验证
-- 本地玩家逐个切换角色（直接写入 profile，不改存档），进入一局后清空场上帽子并
-- 禁止中立帽刷新，用 Input.override 注入输入 / 直接调用 Sim 权威逻辑，断言：
--   lazi    顺手捞帽：拾取半径 ×1.4（1.75 距离可捡，普通角色不可）
--   leizi   重炮击退：雪球命中击退 ×1.4（水平 5.5 → 7.7）
--   qiezi   二段跳冲刺：空中第二段跳瞬间获得水平冲刺（> 步行上限）；蘑菇无此加成
--   taozi   蓄力全速：蓄力时不减速（EffectiveSpeed = 基础 5.0）；普通角色蓄力 ×0.55
--   baitong 铁壁：受击只掉一半帽子（5→掉 2 留 3、2→掉 1 留 1、1→掉 1）
--   fantuan 越跑越快：持续奔跑后实际速度 > 基础 ×1.10，停下后回落；普通角色不变
--   mogu    伞盖滑翔：下落中按住跳跃，下落速度被限制在 -2 附近；普通角色正常加速下落
--   buding  软弹：受击水平击退只剩 30% 并固定向上弹起 hitBounceUp
--   denglong 灯笼：出手更快——蓄力投掷初速 ×1.18（实际出手雪球水平速度同步 ×1.18）
--   xueren  雪人：跳得更高——起跳初速 ×1.16（15.78 vs 普通 13.60）
-- 只验证规则逻辑，不改存档 / 不依赖 Bot 决策。
-- ============================================================================

-- 验证运行时每帧固定推进 1/60 秒；关闭垂直同步避免被显示器刷新率限速
pcall(function()
    if graphics ~= nil and graphics.SetVSync ~= nil then graphics:SetVSync(false) end
    if engine ~= nil then engine:SetMaxFps(0) end
end)

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
sim.bots = {}          -- 关掉 AI 决策，其它 5 人原地待命不干扰
sim.attractBots = {}

local pass, fail = 0, 0
local function P(fmt, ...)
    print("[SKILL] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local restY = 0
local checkedChars = {}
local function MarkChar(id) checkedChars[id] = true end

local function SetChar(id)
    me.charId = id
    me.profile = Settings.GetCharacter(id)
    me.jumpsLeft = Entities.MaxJumps(me)
    me.sprintTime = 0
    me.isStunned = false
    me.stunTimer = 0
    me.invulnTimer = 0
    me.isCharging = false
    me.chargeTime = 0
    me.hasSnowball = false
    me.chargeFull = false
    me.throwSpeedOverride = -1
    me.wornHats = {}
    me.node:SetVar(Settings.VARS.CharId, Variant(id))
    Entities.UpdateMoveSpeed(me)
end

local function Teleport(x, y)
    me.node:SetPosition2D(x, y)
    me.body.linearVelocity = Vector2(0, 0)
    me.body.awake = true
end

local function ClearHats()
    local list = {}
    for _, h in pairs(Entities.Hats) do list[#list + 1] = h end
    for _, h in ipairs(list) do Entities.RemoveHat(sim, h) end
end

-- 记录本地玩家每次跳跃事件（含 emit 瞬间的水平/竖直速度）
local jumpLog = {}
local baseEmit = sim.Emit
sim.Emit = function(self, name, data)
    if name == "Jump" and data ~= nil and data.playerId == me.id then
        local v = me.body.linearVelocity
        jumpLog[#jumpLog + 1] = { n = data.n or 1, vx = v.x, vy = v.y }
    end
    return baseEmit(self, name, data)
end

-- ============================================================================
-- 同步单元断言（不依赖帧推进）
-- ============================================================================

--- 在距玩家 dist 处放一顶敌方可捡帽子，直接跑一次范围拾取，返回是否拾取成功
local function PickupAt(charId, dist)
    SetChar(charId)
    me.wornHats = {}
    local pos = me.node.position2D
    local hat = Entities.CreateHat(sim, pos.x + dist, pos.y, Settings.Camp.Red)
    sim:PickUpInRange(me)
    local picked = hat.carried == true and hat.owner == me.id
    me.wornHats = {}
    Entities.RemoveHat(sim, hat)
    return picked
end

--- 造 n 顶轻量假帽子背在身上（DropAllHats/DropHats 只读字段，不需要真实物理体）
local function FakeHats(n)
    local list = {}
    for i = 1, n do
        list[i] = {
            carried = true, owner = me.id, camp = Settings.Camp.Middle, cooldown = 0,
            body = {}, shape = {},
        }
    end
    me.wornHats = list
end

--- 让本地玩家以 charId 承受一次 1.0 秒基础眩晕的雪球命中，返回掉帽数/剩余/眩晕时长
local function HitSelf(charId, n)
    SetChar(charId)
    FakeHats(n)
    local dropped = Entities.OnHitBySnowball(sim, me, 1.0)
    local left = #me.wornHats
    local stun = me.stunTimer
    me.isStunned = false
    me.stunTimer = 0
    me.wornHats = {}
    return dropped, left, stun
end

local victim = nil
--- 让 ownerChar 的雪球（+x 方向飞行）命中 targetChar，返回命中瞬间受击者速度
local function HitKnock(ownerChar, targetChar)
    victim.charId = targetChar
    victim.profile = Settings.GetCharacter(targetChar)
    victim.wornHats = {}
    victim.isStunned = false
    victim.stunTimer = 0
    victim.invulnTimer = 0
    -- 连续三次命中（雷电/普通/布丁）会把血打空触发倒地而不走击退分支，先补满血
    victim.hp = Settings.Health.MaxHP
    victim.isDown = false
    victim.respawnTimer = 0
    victim.body.linearVelocity = Vector2(0, 0)
    victim.body.awake = true

    me.charId = ownerChar
    me.profile = Settings.GetCharacter(ownerChar)
    local vp = victim.node.position2D
    local ball = Entities.CreateSnowball(sim, {
        x = vp.x - 2.0, y = vp.y, vx = 8.0, vy = 0.0,
        owner = me, chargeTime = 0.5, ratio = 0.3,
    })
    sim:OnSnowballContact(ball, victim.node)
    local v = victim.body.linearVelocity
    local vx, vy = v.x, v.y
    Entities.RemoveSnowball(sim, ball)
    sim.hitStop = 0
    victim.isStunned = false
    victim.stunTimer = 0
    victim.invulnTimer = 0
    victim.wornHats = {}
    victim.body.linearVelocity = Vector2(0, 0)
    return vx, vy
end

local function RunUnitChecks()
    -- 0) 每个角色都有独立技能参数（不是纯数值微调）
    local skillKeys = {
        lazi = "pickupRadiusMultiplier", leizi = "knockbackMultiplier",
        qiezi = "airJumpBoost", taozi = "noChargeMovePenalty",
        baitong = "dropHalfOnHit", fantuan = "sprintBonus",
        mogu = "glideFallSpeed", buding = "knockbackTakenMultiplier",
        denglong = "throwSpeedMultiplier", xueren = "jumpSpeedMultiplier",
    }
    local allHaveSkill, missing = true, ""
    for _, id in ipairs(Settings.CharacterOrder) do
        local c = Settings.GetCharacter(id)
        local key = skillKeys[id]
        if key == nil or c[key] == nil then
            allHaveSkill = false
            missing = missing .. id .. " "
        end
    end
    Check("all_chars_have_skill", allHaveSkill, "missing=" .. missing)

    -- 1) 垃圾桶：顺手捞帽（拾取半径 ×1.4 = 2.1，普通 1.5）
    local laziFar = PickupAt("lazi", 1.75)
    local leiziFar = PickupAt("leizi", 1.75)
    local leiziNear = PickupAt("leizi", 1.2)
    MarkChar("lazi"); MarkChar("leizi")
    Check("lazi_pickup_range_1_75", laziFar, "lazi r=1.75 picked=" .. tostring(laziFar))
    Check("pickup_range_baseline_out", not leiziFar, "leizi r=1.75 picked=" .. tostring(leiziFar))
    Check("pickup_range_baseline_in", leiziNear, "leizi r=1.20 picked=" .. tostring(leiziNear))

    -- 2) 桃子：蓄力全速（蓄力时不减 45% 移速）；普通角色蓄力 ×0.55
    SetChar("taozi")
    me.isCharging = true
    local vTao = Entities.EffectiveSpeed(me)
    me.isCharging = false
    SetChar("lazi")
    me.isCharging = true
    local vLaziCharge = Entities.EffectiveSpeed(me)
    me.isCharging = false
    MarkChar("taozi")
    Check("taozi_charge_no_slow", math.abs(vTao - 5.0) < 0.01,
        string.format("taozi charging speed=%.2f (base 5.00)", vTao))
    Check("charge_penalty_baseline", math.abs(vLaziCharge - 2.75) < 0.02,
        string.format("lazi charging speed=%.2f (expect 2.75)", vLaziCharge))

    -- 3) 饭团：越跑越快（sprintTime 满 0.9s 时 ×1.14）；普通角色无此加成
    SetChar("fantuan")
    me.sprintTime = 0
    local vFan0 = Entities.EffectiveSpeed(me)
    me.sprintTime = 0.9
    local vFan1 = Entities.EffectiveSpeed(me)
    SetChar("lazi")
    me.sprintTime = 0.9
    local vLaziSprint = Entities.EffectiveSpeed(me)
    MarkChar("fantuan")
    Check("fantuan_sprint_formula",
        math.abs(vFan0 - 5.4) < 0.01 and vFan1 > vFan0 * 1.10 and vFan1 <= vFan0 * 1.15,
        string.format("start=%.2f ramp=%.2f (base %.2f)", vFan0, vFan1, vFan0))
    Check("fantuan_sprint_only_fantuan", math.abs(vLaziSprint - 5.0) < 0.01,
        string.format("lazi sprintTime=0.9 speed=%.2f", vLaziSprint))

    -- 4) 白桶：受击只掉一半（向下取整至少 1 顶）；普通角色全掉；桃子只掉顶
    local b5 = HitSelf("baitong", 5)
    local b2 = HitSelf("baitong", 2)
    local b1 = HitSelf("baitong", 1)
    local _, _, b0stun = HitSelf("baitong", 0)
    local l5 = HitSelf("lazi", 5)
    local t5 = HitSelf("taozi", 5)
    MarkChar("baitong")
    Check("baitong_drop_half_5", b5 == 2, "baitong 5 hats dropped=" .. tostring(b5))
    Check("baitong_drop_half_2", b2 == 1, "baitong 2 hats dropped=" .. tostring(b2))
    Check("baitong_drop_half_1", b1 == 1, "baitong 1 hat dropped=" .. tostring(b1))
    Check("baitong_stun_080", math.abs(b0stun - 0.8) < 0.01,
        string.format("baitong stun=%.2f (expect 0.80)", b0stun))
    Check("drop_all_baseline", l5 == 5, "lazi 5 hats dropped=" .. tostring(l5))
    Check("taozi_drop_top_kept", t5 == 1, "taozi 5 hats dropped=" .. tostring(t5))

    -- 5) 命中击退：雷电 ×1.4；布丁水平 ×0.3 且向上软弹（hitBounceUp=6.0）
    local enemies = {}
    for _, p in pairs(Entities.Players) do
        if p.id ~= me.id and p.camp ~= me.camp then enemies[#enemies + 1] = p end
    end
    table.sort(enemies, function(a, b) return a.id < b.id end)
    victim = enemies[1]
    Check("victim_found", victim ~= nil, "enemy target for hit tests")

    local lx, ly = 0, 0
    local bkx, bky = 0, 0
    local lzx, lzy = 0, 0
    if victim ~= nil then
        lx, ly = HitKnock("lazi", "lazi")
        lzx, lzy = HitKnock("leizi", "lazi")
        bkx, bky = HitKnock("lazi", "buding")
    end
    MarkChar("leizi"); MarkChar("buding")
    Check("leizi_knockback_140", lzx > 7.0 and lzx <= 8.2 and lzy > 4.0,
        string.format("leizi hit vx=%.2f vy=%.2f (lazi %.2f/%.2f)", lzx, lzy, lx, ly))
    Check("knockback_baseline", math.abs(lx - 5.5) < 0.05 and math.abs(ly - 3.2) < 0.05,
        string.format("lazi hit vx=%.2f vy=%.2f (expect 5.50/3.20)", lx, ly))
    Check("buding_soft_hit",
        bkx > 1.0 and bkx < 2.2 and bky >= 5.8 and bky <= 6.2,
        string.format("buding hit vx=%.2f vy=%.2f (expect 1.65/6.00)", bkx, bky))

    -- 6) 灯笼：出手更快（投掷初速 ×1.18，实际出手雪球速度同步）；雪人：跳得更高（起跳初速 ×1.16）
    SetChar("denglong")
    me.throwSpeedOverride = -1
    me.chargeTime = 0
    local vDeng0 = Entities.ThrowSpeed(me)
    me.chargeTime = Settings.Snowball.MaxChargeTime
    local vDeng1 = Entities.ThrowSpeed(me)
    me.chargeTime = 0
    SetChar("lazi")
    me.throwSpeedOverride = -1
    me.chargeTime = 0
    local vLazi0 = Entities.ThrowSpeed(me)
    me.chargeTime = Settings.Snowball.MaxChargeTime
    local vLazi1 = Entities.ThrowSpeed(me)
    me.chargeTime = 0
    Check("denglong_throw_speed_formula",
        math.abs(vDeng0 - vLazi0 * 1.18) < 0.02 and math.abs(vDeng1 - vLazi1 * 1.18) < 0.02,
        string.format("base %.2f->%.2f max %.2f->%.2f", vLazi0, vDeng0, vLazi1, vDeng1))
    Check("throw_speed_baseline", math.abs(vLazi0 - 10.0) < 0.01 and math.abs(vLazi1 - 20.0) < 0.01,
        string.format("lazi base=%.2f max=%.2f", vLazi0, vLazi1))

    local function ThrowProbe(charId)
        SetChar(charId)
        me.isCharging = true
        me.hasSnowball = true
        me.chargeTime = 0.8
        me.input.aimX, me.input.aimY = 1, 0
        local before = {}
        for id in pairs(Entities.Snowballs) do before[id] = true end
        local oldNext = me.nextThrowTime
        me.nextThrowTime = 0
        Entities.EndCharge(sim, me)
        me.nextThrowTime = oldNext
        local created = nil
        for id, b in pairs(Entities.Snowballs) do
            if not before[id] then created = b end
        end
        local speed = created and created.body.linearVelocity.x or -1
        if created then Entities.RemoveSnowball(sim, created) end
        me.input.aimX, me.input.aimY = 0, 0
        return speed
    end
    local vxLazi = ThrowProbe("lazi")
    local vxDeng = ThrowProbe("denglong")
    MarkChar("denglong")
    Check("denglong_actual_throw_faster",
        vxLazi > 15.0 and vxDeng > 17.8 and math.abs(vxDeng / vxLazi - 1.18) < 0.02,
        string.format("lazi vx=%.2f denglong vx=%.2f ratio=%.3f", vxLazi, vxDeng, vxDeng / vxLazi))
end

-- ============================================================================
-- 协程调度：顺序脚本 + wait / waitUntil
-- ============================================================================

local function wait(sec)
    local e = 0
    while e < sec do e = e + (coroutine.yield() or 0) end
end

local function waitUntil(pred, timeout)
    local e = 0
    while not pred() and e < (timeout or 3.0) do e = e + (coroutine.yield() or 0) end
    return pred()
end

--- 从地面起跳（按住跳跃并向右移动 0.16s 后松手截断上升）→ 空中再按跳触发二段跳；
--- 返回 (是否成功二段跳, 第一段事件, 第二段事件)
local function AirJumpProbe(charId, startX)
    SetChar(charId)
    Teleport(startX, restY)
    Input.override = {}
    wait(0.4)
    jumpLog = {}
    Input.override = { jumpHeld = true, moveX = 1 }
    waitUntil(function() return #jumpLog >= 1 end, 0.3)
    wait(0.16)
    Input.override = { moveX = 1 }
    wait(0.05)
    Input.override = { jumpHeld = true, moveX = 1 }
    local got2 = waitUntil(function() return #jumpLog >= 2 end, 0.5)
    local ev1, ev2 = jumpLog[1], jumpLog[2]
    Input.override = {}
    waitUntil(function() return me.isGrounded end, 1.6)
    wait(0.15)
    return got2, ev1, ev2
end

--- 高空下落：drop physics（不按键）或按住跳跃（可选禁用剩余跳数模拟已跳过的状态）
local function FallProbe(charId, holdJump, zeroJumps, fallSec, height)
    SetChar(charId)
    Teleport(10, restY + (height or 7.0))
    Input.override = {}
    waitUntil(function() return not me.isGrounded end, 0.4)
    if zeroJumps then me.jumpsLeft = 0 end
    Input.override = holdJump and { jumpHeld = true } or {}
    wait(fallSec)
    local grounded = me.isGrounded
    local vy = me.body.linearVelocity.y
    Input.override = {}
    waitUntil(function() return me.isGrounded end, 1.8)
    wait(0.15)
    return vy, grounded
end

local script = coroutine.create(function()
    -- 等开局进入对局
    while not (sim.state == sim.STATE.Playing) do coroutine.yield() end
    ClearHats()
    wait(0.3)
    restY = me.node.position2D.y
    P("PLAYING restY=%.2f grounded=%s", restY, tostring(me.isGrounded))

    -- A) 同步单元断言
    RunUnitChecks()

    -- B) 饭团：持续奔跑越跑越快（实测 1.3s 内水平速度突破基础 5.4）
    SetChar("fantuan")
    Teleport(4.0, restY)
    Input.override = {}
    wait(0.35)
    Input.override = { moveX = 1 }
    local maxVx = 0
    local elapsed = 0
    while elapsed < 1.35 do
        local dt = coroutine.yield() or 0
        elapsed = elapsed + dt
        local vx = me.body.linearVelocity.x
        if vx > maxVx then maxVx = vx end
    end
    Input.override = {}
    local sprintAtEnd = me.sprintTime or 0
    Check("fantuan_sprint_ramps_in_play",
        sprintAtEnd >= 0.8 and maxVx > 5.9 and maxVx <= 6.5,
        string.format("maxVx=%.2f sprintTime=%.2f (base 5.40, max 6.16)", maxVx, sprintAtEnd))
    wait(0.55)
    Check("fantuan_sprint_decays", (me.sprintTime or 0) < 0.5,
        string.format("sprintTime after stop=%.2f", me.sprintTime or 0))

    -- C) 茄子：二段跳带水平冲刺；蘑菇二段跳无此加成
    MarkChar("qiezi")
    MarkChar("mogu")
    local gotQ, q1, q2 = AirJumpProbe("qiezi", 6.5)
    Check("qiezi_double_jump_fires", gotQ and q2 ~= nil and q2.n == 2,
        string.format("got=%s n=%s", tostring(gotQ), tostring(q2 and q2.n)))
    Check("qiezi_air_jump_boost",
        gotQ and q2 ~= nil and q2.vx > 6.8 and q2.vx <= 8.2 and q1 ~= nil and q2.vx > q1.vx + 2.0,
        string.format("airJump vx=%.2f groundJump vx=%.2f (expect 7.56)",
            q2 and q2.vx or -1, q1 and q1.vx or -1))

    local gotM, m1, m2 = AirJumpProbe("mogu", 8.5)
    Check("mogu_double_jump_no_boost",
        gotM and m2 ~= nil and m2.n == 2 and m2.vx < 5.2,
        string.format("airJump vx=%.2f (mogu base 4.75)", m2 and m2.vx or -1))
    Check("qiezi_boost_exceeds_mogu",
        gotQ and gotM and q2 ~= nil and m2 ~= nil and q2.vx > m2.vx + 1.5,
        string.format("qiezi=%.2f mogu=%.2f", q2 and q2.vx or -1, m2 and m2.vx or -1))

    -- D) 蘑菇：下落按住跳跃缓降（vy 限制在 -2）；松手 / 普通角色正常加速下落
    local vyGlide, groundedGlide = FallProbe("mogu", true, true, 0.55)
    Check("mogu_glide_hold_fall",
        (not groundedGlide) and vyGlide > -2.3 and vyGlide < -1.0,
        string.format("vy=%.2f grounded=%s (expect -2.0)", vyGlide, tostring(groundedGlide)))

    local vyMoguFree, groundedFree = FallProbe("mogu", false, false, 0.45)
    Check("mogu_no_hold_falls_normally",
        (not groundedFree) and vyMoguFree < -8.0,
        string.format("vy=%.2f grounded=%s", vyMoguFree, tostring(groundedFree)))

    local vyLaziHold, groundedLazi = FallProbe("lazi", true, true, 0.45)
    Check("lazi_hold_does_not_glide",
        (not groundedLazi) and vyLaziHold < -8.0,
        string.format("vy=%.2f grounded=%s", vyLaziHold, tostring(groundedLazi)))

    -- E) 雪人：起跳初速 ×1.16（高于普通角色 13.60）
    MarkChar("xueren")
    local gotX, x1 = AirJumpProbe("xueren", 10.5)
    Check("xueren_jump_higher",
        x1 ~= nil and x1.vy > 15.5 and x1.vy <= 16.0,
        string.format("xueren jump vy=%.2f (expect 15.78, base 13.60)", x1 and x1.vy or -1))
    local _, l1 = AirJumpProbe("lazi", 12.5)
    Check("jump_speed_baseline",
        l1 ~= nil and math.abs(l1.vy - 13.6) < 0.05,
        string.format("lazi jump vy=%.2f (expect 13.60)", l1 and l1.vy or -1))
    Check("xueren_higher_than_lazi",
        x1 ~= nil and l1 ~= nil and x1.vy > l1.vy + 1.8,
        string.format("xueren=%.2f lazi=%.2f", x1 and x1.vy or -1, l1 and l1.vy or -1))

    -- 汇总
    local allChecked = true
    for _, id in ipairs(Settings.CharacterOrder) do
        if not checkedChars[id] then
            allChecked = false
            P("MISSING_CHAR %s", id)
        end
    end
    Check("all_chars_verified", allChecked, table.concat(Settings.CharacterOrder, ","))
    P("RESULT pass=%d fail=%d", pass, fail)
end)

Standalone.onTick = function(dt)
    if sim.state == sim.STATE.Playing then
        sim.neutralTimer = 60       -- 验证期间不刷中立帽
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
        -- StartMatch 会重建席位（旧玩家对象销毁、AI 重建）：刷新本地玩家引用并重新关掉 AI
        me = Standalone.GetLocalPlayer()
        sim.bots = {}
        sim.attractBots = {}
        P("StartMatch lazi state=%d", sim.state)
    end
    baseTick(dt)
end

P("entry loaded")
