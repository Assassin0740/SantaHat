-- ============================================================================
-- validate_snowball_fx.lua — 鼠标左键/雪球即时出现/0.1 秒短按炸开 + 粒子特效验证
-- 流程：选角 → 开局 → 倒计时 → 短按（0.02s 内松手）：按下瞬间手里有雪球、
--       松手只触发 SnowballBurst 不产生飞行雪球且不进入投掷冷却 →
--       立刻连点第二次仍能炸开 → 按住 0.18s 松手正常投掷并进入冷却 →
--       奔跑雪尘 / 起跳落地雪雾（表现层粒子）→ 直接注入炸开/满蓄力事件核对粒子、
--       冲击环、柔光冲击与总量上限 → 保持蓄力姿态供截图核对。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local View = require("game.View")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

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

local t, tick = 0, 0
local phase = "menu"
local phaseTimer = 0
local passCount, failCount = 0, 0
local firstTick = false
local baseBurst, baseThrow, baseBalls = 0, 0, 0
local baseParticles, baseRings, baseShocks, baseCharge = 0, 0, 0, 0
local observed = {}
local sawDust, sawLand = false, false
local jumpStartY, jumpGrounded = 0, false
local resultPrinted = false

local function P(fmt, ...)
    print("[FX] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then passCount = passCount + 1 else failCount = failCount + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function BallCount()
    local n = 0
    for _ in pairs(Entities.Snowballs) do n = n + 1 end
    return n
end

local function HasParticleKind(kind)
    for _, pt in ipairs(View.particles) do
        if pt.kind == kind then return true end
    end
    return false
end

local function PrintResult()
    if resultPrinted then return end
    resultPrinted = true
    P("RESULT pass=%d fail=%d score=%d:%d elapsed=%.2f",
        passCount, failCount, sim.blueScore, sim.redScore, sim.elapsed or 0)
end

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > 1.5 then
            Input.override = nil
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            -- StartMatch 会重建席位（旧玩家对象全部销毁）：必须刷新本地玩家引用，
            -- 再清掉 AI 并禁用其余玩家物理体（只验证本地输入，避免互相碰撞干扰）
            me = Standalone.GetLocalPlayer()
            sim.bots = {}
            for id, p in pairs(Entities.Players) do
                if id ~= me.id and p.body ~= nil then
                    pcall(function() p.body:SetEnabled(false) end)
                end
            end
            phase = "countdown"
            phaseTimer = 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            baseBurst = counts.SnowballBurst or 0
            baseThrow = counts.Throw or 0
            baseBalls = BallCount()
            baseCharge = counts.ChargeStart or 0
            baseParticles, baseRings, baseShocks = #View.particles, #View.rings, #View.shocks
            P("PLAYING tick=%d balls=%d", tick, baseBalls)
            -- 第 1 次短按：按住极短时间后松手
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            firstTick = true
            phase = "tap1_hold"
            phaseTimer = 0
        end
        return
    end

    if phase == "tap1_hold" then
        if firstTick then
            firstTick = false
            observed.tap1Instant = me.isCharging and me.hasSnowball
            observed.tap1ChargeTime = me.chargeTime or -1
        end
        if phaseTimer >= 0.02 then
            observed.tap1ReleaseCharge = me.chargeTime or 0
            -- 快照松手前已在场的冲击环对象：随后只数「本次炸开新加进来的环」，
            -- 避免入场落地旧环在等待窗口内自然到期导致 base 计数少 1 的偶发误报
            observed.ringsBeforeRelease = {}
            for _, r in ipairs(View.rings) do observed.ringsBeforeRelease[r] = true end
            Input.override = { chargeHeld = false, aimX = 1, aimY = 0.35 }
            phase = "tap1_release"
            phaseTimer = 0
        end
        return
    end

    if phase == "tap1_release" then
        if phaseTimer >= 0.06 then
            local burstDelta = (counts.SnowballBurst or 0) - baseBurst
            local throwDelta = (counts.Throw or 0) - baseThrow
            P("TAP1 pressChargeTime=%.3f releaseCharge=%.3f charging=%s burst=%d throw=%d balls=%d particles=%d rings=%d shocks=%d",
                observed.tap1ChargeTime or -1, observed.tap1ReleaseCharge or 0, tostring(me.isCharging),
                burstDelta, throwDelta, BallCount() - baseBalls, #View.particles, #View.rings, #View.shocks)
            Check("instant_ball_on_press", observed.tap1Instant == true,
                string.format("isCharging=%s hasSnowball=%s", tostring(me.isCharging), tostring(me.hasSnowball)))
            Check("instant_press_charge_time_zero", observed.tap1ChargeTime == 0,
                string.format("chargeTime=%.3f", observed.tap1ChargeTime or -1))
            Check("charge_start_event", (counts.ChargeStart or 0) - baseCharge == 1,
                string.format("delta=%d", (counts.ChargeStart or 0) - baseCharge))
            Check("short_press_burst_event", burstDelta == 1 and throwDelta == 0,
                string.format("burst=%d throw=%d", burstDelta, throwDelta))
            Check("short_press_no_projectile", BallCount() == baseBalls,
                string.format("balls=%d base=%d", BallCount(), baseBalls))
            Check("short_press_under_0_1s", (observed.tap1ReleaseCharge or 0) < Settings.Snowball.ShortReleaseTime,
                string.format("releaseCharge=%.3f limit=%.2f", observed.tap1ReleaseCharge or 0,
                    Settings.Snowball.ShortReleaseTime))
            Check("short_press_released_clean", not me.isCharging and not me.hasSnowball,
                string.format("isCharging=%s hasSnowball=%s", tostring(me.isCharging), tostring(me.hasSnowball)))
            Check("short_press_fx_particles", #View.particles > baseParticles,
                string.format("particles=%d base=%d", #View.particles, baseParticles))
            local newRings = 0
            for _, r in ipairs(View.rings) do
                if not (observed.ringsBeforeRelease and observed.ringsBeforeRelease[r]) then
                    newRings = newRings + 1
                end
            end
            Check("short_press_fx_rings", newRings >= 3,
                string.format("newRings=%d rings=%d base=%d", newRings, #View.rings, baseRings))
            Check("short_press_fx_shocks", #View.shocks >= baseShocks + 2,
                string.format("shocks=%d base=%d", #View.shocks, baseShocks))
            Check("short_press_no_throw_cooldown", me.nextThrowTime <= sim.time,
                string.format("cd=%.3f", (me.nextThrowTime or 0) - sim.time))

            -- 立刻连点第二次：不应被投掷冷却拦住
            baseBurst = counts.SnowballBurst or 0
            baseThrow = counts.Throw or 0
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            firstTick = true
            phase = "tap2_hold"
            phaseTimer = 0
        end
        return
    end

    if phase == "tap2_hold" then
        if firstTick then
            firstTick = false
            observed.tap2Instant = me.isCharging and me.hasSnowball
        end
        if phaseTimer >= 0.02 then
            Input.override = { chargeHeld = false, aimX = 1, aimY = 0.35 }
            phase = "tap2_release"
            phaseTimer = 0
        end
        return
    end

    if phase == "tap2_release" then
        if phaseTimer >= 0.06 then
            local burstDelta = (counts.SnowballBurst or 0) - baseBurst
            local throwDelta = (counts.Throw or 0) - baseThrow
            P("TAP2 instant=%s burst=%d throw=%d", tostring(observed.tap2Instant), burstDelta, throwDelta)
            Check("rapid_second_tap_burst", observed.tap2Instant == true and burstDelta == 1 and throwDelta == 0,
                string.format("instant=%s burst=%d throw=%d", tostring(observed.tap2Instant), burstDelta, throwDelta))
            Check("rapid_second_tap_no_projectile", BallCount() == baseBalls,
                string.format("balls=%d", BallCount() - baseBalls))

            -- 正常蓄力投掷：按住 0.18s 再松手（>= 0.1s）应投出雪球
            baseBurst = counts.SnowballBurst or 0
            baseThrow = counts.Throw or 0
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            phase = "hold_throw"
            phaseTimer = 0
        end
        return
    end

    if phase == "hold_throw" then
        if phaseTimer >= 0.18 then
            observed.holdCharge = me.chargeTime or 0
            Input.override = { chargeHeld = false, aimX = 1, aimY = 0.35 }
            phase = "hold_throw_wait"
            phaseTimer = 0
        end
        return
    end

    if phase == "hold_throw_wait" then
        if phaseTimer >= 0.08 then
            local burstDelta = (counts.SnowballBurst or 0) - baseBurst
            local throwDelta = (counts.Throw or 0) - baseThrow
            local balls = BallCount() - baseBalls
            local vx = 0
            for _, b in pairs(Entities.Snowballs) do
                if b.body ~= nil then
                    local v = b.body.linearVelocity
                    if v ~= nil and v.x > vx then vx = v.x end
                end
            end
            P("HOLD_THROW charge=%.3f burst=%d throw=%d balls=%d vx=%.2f cd=%.3f",
                observed.holdCharge or 0, burstDelta, throwDelta, balls, vx,
                (me.nextThrowTime or 0) - sim.time)
            Check("hold_release_throws", throwDelta == 1 and burstDelta == 0 and balls == 1 and vx > 1.0,
                string.format("throw=%d burst=%d balls=%d vx=%.2f", throwDelta, burstDelta, balls, vx))
            Check("throw_cooldown_started", (me.nextThrowTime or 0) > sim.time,
                string.format("cd=%.3f", (me.nextThrowTime or 0) - sim.time))
            Input.override = nil
            phase = "wait_cd"
            phaseTimer = 0
        end
        return
    end

    if phase == "wait_cd" then
        if phaseTimer >= 0.45 then
            -- 奔跑：脚下持续雪尘粒子
            sawDust = false
            Input.override = { moveX = 1 }
            phase = "run"
            phaseTimer = 0
        end
        return
    end

    if phase == "run" then
        if HasParticleKind("dust") then sawDust = true end
        if phaseTimer >= 0.6 then
            local fx = View.playerFx[me.id]
            P("RUN dx? x=%.2f vx=%.2f dust=%s tracked=%s particles=%d",
                me.node.position2D.x, me.body.linearVelocity.x, tostring(sawDust),
                tostring(fx ~= nil), #View.particles)
            Check("run_dust_particles", sawDust == true, "no dust particle observed")
            Check("player_fx_tracked", fx ~= nil and math.abs(fx.x - me.node.position2D.x) < 0.5,
                fx and string.format("fx.x=%.2f", fx.x) or "nil")
            Check("run_particles_bounded", #View.particles <= View.MAX_PARTICLES,
                string.format("particles=%d cap=%d", #View.particles, View.MAX_PARTICLES))
            -- 起跳并落地：落地瞬间应出现落地雪雾
            sawLand = false
            jumpStartY = me.node.position2D.y
            jumpGrounded = false
            Input.override = { jumpHeld = true }
            phase = "jump"
            phaseTimer = 0
        end
        return
    end

    if phase == "jump" then
        if HasParticleKind("land") then sawLand = true end
        if phaseTimer >= 0.08 then
            Input.override = {}
            phase = "land"
            phaseTimer = 0
        end
        return
    end

    if phase == "land" then
        if HasParticleKind("land") then sawLand = true end
        if not me.isGrounded then jumpGrounded = true end
        if jumpGrounded and me.isGrounded then
            phase = "land_settle"
            phaseTimer = 0
        elseif phaseTimer > 2.5 then
            Check("jump_landing_occurred", false, "timeout")
            phase = "fx_direct"
            phaseTimer = 0
        end
        return
    end

    if phase == "land_settle" then
        if HasParticleKind("land") then sawLand = true end
        if phaseTimer >= 0.08 then
            P("LAND rise=%.2f grounded=%s landDust=%s particles=%d",
                me.node.position2D.y - jumpStartY, tostring(me.isGrounded), tostring(sawLand), #View.particles)
            Check("land_puff_particles", sawLand == true, "no land particle observed")
            phase = "fx_direct"
            phaseTimer = 0
        end
        return
    end

    if phase == "fx_direct" then
        if phaseTimer >= 0.02 then
            Check("settings_min_charge_zero", Settings.Snowball.MinChargeTime == 0,
                tostring(Settings.Snowball.MinChargeTime))
            Check("settings_short_release", math.abs(Settings.Snowball.ShortReleaseTime - 0.1) < 1e-6,
                tostring(Settings.Snowball.ShortReleaseTime))

            -- 直接注入炸开事件：粒子/冲击环/柔光冲击/多种形状
            local p0, r0, s0 = #View.particles, #View.rings, #View.shocks
            View.OnEvent({ event = "SnowballBurst", x = 0, y = 1.0, ratio = 0.8, playerId = me.id })
            local shapes = {}
            for i = 1, #View.particles do
                local pt = View.particles[i]
                if pt.shape then shapes[pt.shape] = true end
            end
            P("FX_DIRECT particles+%d rings+%d shocks+%d shapes=%s%s%s%s",
                #View.particles - p0, #View.rings - r0, #View.shocks - s0,
                shapes.chunk and "C" or "-", shapes.flake and "F" or "-",
                shapes.star and "S" or "-", shapes.dot and "D" or "-")
            Check("burst_fx_particles", (#View.particles - p0) >= 28,
                string.format("delta=%d", #View.particles - p0))
            Check("burst_fx_rings", (#View.rings - r0) == 3, string.format("delta=%d", #View.rings - r0))
            Check("burst_fx_shocks", (#View.shocks - s0) == 2, string.format("delta=%d", #View.shocks - s0))
            Check("burst_fx_shapes",
                shapes.chunk == true and shapes.flake == true and shapes.star == true and shapes.dot == true,
                "")

            -- 满蓄力 / 开始蓄力事件也能产出粒子
            local pb = #View.particles
            View.OnEvent({ event = "ChargeFull", x = 0, y = 1, playerId = me.id })
            local pc = #View.particles
            View.OnEvent({ event = "ChargeStart", x = 0, y = 1, playerId = me.id })
            Check("charge_full_fx", pc > pb, string.format("delta=%d", pc - pb))
            Check("charge_start_fx", #View.particles > pc, string.format("delta=%d", #View.particles - pc))

            -- 粒子总量上限：狂轰滥炸也不能无限增长
            for _ = 1, 3 do
                View.Burst(0, 1, 2000, { speed = 2, up = 1, size = 0.05, life = 1 })
            end
            Check("particle_cap", #View.particles <= View.MAX_PARTICLES,
                string.format("particles=%d cap=%d", #View.particles, View.MAX_PARTICLES))
            Check("particle_cap_reached", #View.particles == View.MAX_PARTICLES,
                string.format("particles=%d cap=%d", #View.particles, View.MAX_PARTICLES))

            PrintResult()
            -- 保持蓄力姿态直到验证结束：截图帧应能看到手里雪球 + 环绕雪晶（脚底不画光环）
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            phase = "pose"
            phaseTimer = 0
        end
        return
    end

    if phase == "pose" then
        return
    end
end

P("entry loaded")
