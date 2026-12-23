-- ============================================================================
-- validate_input.lua — 真人输入驱动链路自动化验证（不挂 Bot 控制本地席位）
-- 通过 Input.override 注入与 Input.Read 同结构的键鼠/摇杆输入值，验证：
--   Standalone.Update → Input.Read → localPlayer.input → Sim 的完整驱动链
-- 流程：选角 → 开局 → 倒计时 → 右移/左移/刹车 → 起跳/落地
--       → 蓄力/松手投掷 → 松开输入后本地席位不再移动（无人代打）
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

-- 只验证本地输入：清掉全部 AI，避免 AI 干扰或替本地席位操作
sim.bots = {}
-- 与 validate_touch / validate_movement 一致：其余玩家决策清掉后身体仍站在原地挡住本地玩家
-- （玩家之间互相碰撞，蓝方 1/2 号位出生点仅隔 1.2），禁用其物理体避免右移被队友拖慢
for id, p in pairs(Entities.Players) do
    if id ~= me.id and p.body ~= nil then
        pcall(function() p.body:SetEnabled(false) end)
    end
end

local t = 0
local tick = 0
local phase = "menu"
local phaseTimer = 0
local MENU_DELAY = 1.5

local passCount, failCount = 0, 0
local markX, markY = 0, 0
local x0, x1, x2 = 0, 0, 0
local maxJumpY = 0
local throwBefore = 0

local function P(fmt, ...)
    print("[INPUT] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then
        passCount = passCount + 1
        P("CHECK %s PASS %s", name, detail or "")
    else
        failCount = failCount + 1
        P("CHECK %s FAIL %s", name, detail or "")
    end
end

local function Pos()
    local p = me.node.position2D
    return p.x, p.y
end

local function BallCount()
    local n = 0
    for _ in pairs(Entities.Snowballs) do n = n + 1 end
    return n
end

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > MENU_DELAY then
            P("MENU simState=%d local=%s id=%d bots=%d",
                sim.state, me.charId, me.id, (function()
                    local n = 0
                    for _ in pairs(sim.bots) do n = n + 1 end
                    return n
                end)())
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
            P("StartMatch -> state=%d", sim.state)
            phase = "countdown"
            phaseTimer = 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            x0 = Pos()
            local cam0 = View.cameraX
            P("PLAYING tick=%d x0=%.2f gold=%s cam=%.2f", tick, x0, tostring(me.isGrounded), cam0)
            -- 右移
            Input.override = { moveX = 1 }
            phase = "move_right"
            phaseTimer = 0
        end
        return
    end

    if phase == "move_right" then
        maxJumpY = math.max(maxJumpY, select(2, Pos()))
        if phaseTimer >= 0.8 then
            local pos = me.node.position2D
            x1 = pos.x
            local vx = me.body.linearVelocity.x
            P("MOVE_RIGHT dt=%.2f x=%.2f dx=%.2f vx=%.2f facing=%d cam=%.2f",
                phaseTimer, x1, x1 - x0, vx, me.facing, View.cameraX)
            Check("move_right", x1 - x0 > 1.0 and vx > 1.0, string.format("dx=%.2f vx=%.2f", x1 - x0, vx))
            Check("facing_right", me.facing > 0, string.format("facing=%d", me.facing))

            -- 左移
            Input.override = { moveX = -1 }
            phase = "move_left"
            phaseTimer = 0
        end
        return
    end

    if phase == "move_left" then
        if phaseTimer >= 0.6 then
            local pos = me.node.position2D
            x2 = pos.x
            local vx = me.body.linearVelocity.x
            P("MOVE_LEFT dt=%.2f x=%.2f dx=%.2f vx=%.2f facing=%d",
                phaseTimer, x2, x2 - x1, vx, me.facing)
            Check("move_left", x2 < x1 - 0.5 and vx < -1.0, string.format("dx=%.2f vx=%.2f", x2 - x1, vx))
            Check("facing_left", me.facing < 0, string.format("facing=%d", me.facing))

            -- 松开移动，验证刹车
            Input.override = {}
            phase = "brake"
            phaseTimer = 0
        end
        return
    end

    if phase == "brake" then
        if phaseTimer >= 0.35 then
            local vx = me.body.linearVelocity.x
            P("BRAKE dt=%.2f vx=%.2f", phaseTimer, vx)
            Check("brake", math.abs(vx) < 0.05, string.format("vx=%.3f", vx))

            markX, markY = Pos()
            maxJumpY = markY
            P("JUMP_START y=%.2f grounded=%s", markY, tostring(me.isGrounded))
            Input.override = { jumpHeld = true }
            phase = "jump"
            phaseTimer = 0
        end
        return
    end

    if phase == "jump" then
        maxJumpY = math.max(maxJumpY, select(2, Pos()))
        if phaseTimer >= 0.35 then
            local pos = me.node.position2D
            P("JUMP dt=%.2f rise=%.2f y=%.2f vy=%.2f grounded=%s jumpsLeft=%d",
                phaseTimer, maxJumpY - markY, pos.y, me.body.linearVelocity.y,
                tostring(me.isGrounded), me.jumpsLeft)
            Check("jump_rise", maxJumpY - markY > 0.8 and not me.isGrounded,
                string.format("rise=%.2f grounded=%s", maxJumpY - markY, tostring(me.isGrounded)))
            Input.override = {}
            phase = "land"
            phaseTimer = 0
            throwBefore = counts.Throw or 0
        end
        return
    end

    if phase == "land" then
        maxJumpY = math.max(maxJumpY, select(2, Pos()))
        if me.isGrounded and phaseTimer > 0.15 then
            local pos = me.node.position2D
            P("LAND dt=%.2f y=%.2f maxRise=%.2f grounded=%s",
                phaseTimer, pos.y, maxJumpY - markY, tostring(me.isGrounded))
            Check("land", me.isGrounded and math.abs(pos.y - markY) < 0.2,
                string.format("y=%.2f yStart=%.2f", pos.y, markY))
            Check("jump_cleared", (me.jumpsLeft or 0) >= 1, string.format("jumpsLeft=%d", me.jumpsLeft))

            -- 靠近左边界墙，先向右转身离开墙面（贴墙朝左出手会落进边界墙）
            Input.override = { moveX = 1 }
            phase = "face_right"
            phaseTimer = 0
            return
        end
        if phaseTimer > 2.5 then
            P("LAND_TIMEOUT y=%.2f grounded=%s", select(2, Pos()), tostring(me.isGrounded))
            Check("land", false, "timeout")
            phase = "done"
            P("RESULT pass=%d fail=%d", passCount, failCount)
        end
        return
    end

    if phase == "face_right" then
        if phaseTimer >= 0.2 then
            P("FACE_RIGHT facing=%d x=%.2f", me.facing, me.node.position2D.x)
            Check("face_right_before_throw", me.facing > 0 and me.node.position2D.x > -21.3,
                string.format("facing=%d x=%.2f", me.facing, me.node.position2D.x))
            -- 站定蓄力（瞄准右上方）
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            phase = "charge"
            phaseTimer = 0
        end
        return
    end

    if phase == "charge" then
        local ratio = me.chargeTime / Settings.Snowball.MaxChargeTime
        if phaseTimer >= 0.95 then
            P("CHARGE dt=%.2f charging=%s chargeTime=%.2f ratio=%.2f hasBall=%s",
                phaseTimer, tostring(me.isCharging), me.chargeTime, ratio, tostring(me.hasSnowball))
            Check("charge_begin", me.isCharging, string.format("isCharging=%s", tostring(me.isCharging)))
            Check("charge_grow", ratio > 0.5 and me.hasSnowball,
                string.format("ratio=%.2f hasBall=%s", ratio, tostring(me.hasSnowball)))
            local ballsBefore = BallCount()
            P("THROW_RELEASE ballsBefore=%d throwEventsBefore=%d",
                ballsBefore, throwBefore)
            -- 松开蓄力键：投掷
            Input.override = { chargeHeld = false, aimX = 1, aimY = 0.35 }
            phase = "throw"
            phaseTimer = 0
        end
        return
    end

    if phase == "throw" then
        if phaseTimer >= 0.08 then
            local balls = BallCount()
            local ballInfo = "none"
            local vx, vy, bx = 0, 0, 0
            for id, b in pairs(Entities.Snowballs) do
                local bp = b.node.position2D
                local v = b.body.linearVelocity
                bx, vx, vy = bp.x, v.x, v.y
                ballInfo = string.format("id=%d x=%.2f vx=%.2f vy=%.2f ratio=%.2f",
                    id, bp.x, v.x, v.y, b.ratio or 0)
            end
            local threw = (counts.Throw or 0) - throwBefore
            P("THROW dt=%.2f throwEventDelta=%d balls=%d charging=%s ball=[%s]",
                phaseTimer, threw, balls, tostring(me.isCharging), ballInfo)
            Check("throw_event", threw == 1 and not me.isCharging,
                string.format("throwDelta=%d isCharging=%s", threw, tostring(me.isCharging)))
            Check("throw_ball_flying", balls >= 1 and vx > 1.0,
                string.format("balls=%d vx=%.2f", balls, vx))

            -- 松开全部输入，确认本地席位不会被任何 AI 接管
            Input.override = nil
            markX, markY = Pos()
            phase = "idle"
            phaseTimer = 0
        end
        return
    end

    if phase == "idle" then
        if phaseTimer >= 0.6 then
            local pos = me.node.position2D
            local dx, dy = pos.x - markX, pos.y - markY
            P("IDLE_INPUT_NIL dt=%.2f dx=%.3f dy=%.3f vx=%.3f bots=%d",
                phaseTimer, dx, dy, me.body.linearVelocity.x,
                (function()
                    local n = 0
                    for _ in pairs(sim.bots) do n = n + 1 end
                    return n
                end)())
            Check("no_ai_takeover", math.abs(dx) < 0.05 and math.abs(dy) < 0.05,
                string.format("dx=%.3f dy=%.3f", dx, dy))
            P("RESULT pass=%d fail=%d score=%d:%d elapsed=%.2f",
                passCount, failCount, sim.blueScore, sim.redScore, sim.elapsed)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
