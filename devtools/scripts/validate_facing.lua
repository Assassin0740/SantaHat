-- ============================================================================
-- validate_facing.lua — 角色朝向 / 贴图镜像 / 投掷点前后方向验证
-- 贴图原生面朝左（手与雪球在左侧、冲刺速度线在右侧、攻击向左）。
-- 断言：本地玩家右移时 facing=+1、节点 Facing 同步为 1、投掷点在手前右侧，
--       右向蓄力松手后雪球出现在角色右侧并向右飞；左移时 facing=-1 投掷点在左侧；
--       恢复 AI 后左右两向移动采样均存在，且 AI 的朝向与水平速度方向无持续矛盾。
-- 视觉核对：--screenshot-frame 落在右移段/左移段各截一张，确认镜像方向正确。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local Util = require("core.Util")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local t = 0
local phase = "menu"
local timer = 0
local passCount, failCount = 0, 0
local savedBots = nil
local x0, xTurn = 0, 0
local chargeBalls = {}
local throwRelX, throwVx = nil, nil
local aiLeft, aiRight, aiBad, aiVarBad = 0, 0, 0, 0
local wrongTimers = {}

local function P(fmt, ...)
    print("[FACE] " .. string.format(fmt, ...))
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

local function FacingVar(p)
    local ok, v = pcall(function()
        return Util.VariantNum(p.node:GetVar(Settings.VARS.Facing), nil)
    end)
    if ok then return v end
    return nil
end

local function ThrowRel(p)
    local tx = Entities.ThrowPoint(p)
    return tx - p.node.position2D.x
end

local function SnapshotBalls()
    local ids = {}
    for id in pairs(Entities.Snowballs) do ids[id] = true end
    return ids
end

local function FindNewOwnBall(ids)
    for id, ball in pairs(Entities.Snowballs) do
        if not ids[id] and ball.ownerId == me.id then return ball end
    end
    return nil
end

Standalone.onTick = function(dt)
    if phase == "done" then return end
    t = t + dt
    timer = timer + dt

    if phase == "menu" then
        if t > 0.6 then
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            -- StartMatch 会重建席位（旧玩家对象全部销毁）：必须刷新本地玩家引用，
            -- 再存下新一批 AI 并暂时停掉，先清空 AI 单独验证玩家朝向/投掷点，稍后恢复 AI 采样
            me = Standalone.GetLocalPlayer()
            savedBots = sim.bots
            sim.bots = {}
            -- 其余玩家决策清掉后身体仍站在原地挡住本地玩家（玩家之间互相碰撞），
            -- 与 validate_touch / validate_movement 一致先禁用其物理体，AI 阶段再恢复
            for id, p in pairs(Entities.Players) do
                if id ~= me.id and p.body ~= nil then
                    pcall(function() p.body:SetEnabled(false) end)
                end
            end
            phase = "countdown"
            timer = 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            x0 = me.node.position2D.x
            Input.override = { moveX = 1 }
            phase = "right"
            timer = 0
            P("RIGHT_START x=%.2f facing=%d", x0, me.facing)
        end
        return
    end

    if phase == "right" then
        if timer >= 1.0 then
            local px = me.node.position2D.x
            local vx = me.body.linearVelocity.x
            local fv = FacingVar(me)
            local rel = ThrowRel(me)
            P("RIGHT dx=%.2f vx=%.2f facing=%d var=%s throwRel=%.2f",
                px - x0, vx, me.facing, tostring(fv), rel)
            Check("right_move", px - x0 > 0.8 and vx > 1.0,
                string.format("dx=%.2f vx=%.2f", px - x0, vx))
            Check("right_facing", me.facing == 1, "facing=" .. tostring(me.facing))
            Check("right_facing_var", fv == 1, "var=" .. tostring(fv))
            Check("right_throwpoint_front", rel > 0.3, string.format("throwRel=%.2f", rel))
            chargeBalls = SnapshotBalls()
            Input.override = { moveX = 1, chargeHeld = true }
            phase = "charge"
            timer = 0
        end
        return
    end

    if phase == "charge" then
        if timer >= 0.7 then
            local rel = ThrowRel(me)
            P("CHARGE_R charging=%s facing=%d throwRel=%.2f", tostring(me.isCharging), me.facing, rel)
            Check("right_charge_ready", me.isCharging == true and me.hasSnowball == true and me.facing == 1,
                string.format("charging=%s hasBall=%s facing=%d", tostring(me.isCharging),
                    tostring(me.hasSnowball), me.facing))
            Input.override = { moveX = 1, chargeHeld = false }
            phase = "throw"
            timer = 0
        end
        return
    end

    if phase == "throw" then
        if throwRelX == nil then
            local ball = FindNewOwnBall(chargeBalls)
            if ball ~= nil then
                throwRelX = ball.node.position2D.x - me.node.position2D.x
                throwVx = ball.body.linearVelocity.x
            end
        end
        if timer >= 0.15 then
            P("THROW_R relX=%s vx=%s", tostring(throwRelX), tostring(throwVx))
            Check("right_throw_spawn_front", throwRelX ~= nil and throwRelX > 0.3 and (throwVx or 0) > 0,
                string.format("relX=%s vx=%s", tostring(throwRelX), tostring(throwVx)))
            xTurn = me.node.position2D.x
            Input.override = { moveX = -1 }
            phase = "left"
            timer = 0
        end
        return
    end

    if phase == "left" then
        if timer >= 1.2 then
            local px = me.node.position2D.x
            local vx = me.body.linearVelocity.x
            local fv = FacingVar(me)
            local rel = ThrowRel(me)
            P("LEFT dx=%.2f vx=%.2f facing=%d var=%s throwRel=%.2f",
                px - xTurn, vx, me.facing, tostring(fv), rel)
            Check("left_move", px - xTurn < -0.8 and vx < -1.0,
                string.format("dx=%.2f vx=%.2f", px - xTurn, vx))
            Check("left_facing", me.facing == -1, "facing=" .. tostring(me.facing))
            Check("left_facing_var", fv == -1, "var=" .. tostring(fv))
            Check("left_throwpoint_front", rel < -0.3, string.format("throwRel=%.2f", rel))
            -- 恢复 AI 并放开本地输入，采样 AI 移动方向与朝向是否一致
            Input.override = nil
            sim.bots = savedBots
            savedBots = nil
            for id, p in pairs(Entities.Players) do
                if id ~= me.id and p.body ~= nil then
                    pcall(function() p.body:SetEnabled(true) end)
                    p.input.moveX = 0
                    p.body.linearVelocity = Vector2(0, 0)
                end
            end
            wrongTimers = {}
            phase = "ai"
            timer = 0
        end
        return
    end

    if phase == "ai" then
        for id, bot in pairs(sim.bots) do
            local p = bot.player
            local vx = p.body.linearVelocity.x
            local facing = p.facing
            if vx > 1.5 then aiRight = aiRight + 1
            elseif vx < -1.5 then aiLeft = aiLeft + 1 end
            -- 被雪球砸中处于眩晕/击退中说不了输入：击退速度方向与朝向相反是正常受击表现；
            -- 腾空时被其他玩家碰撞推动/击退时，弱空中控制也压不过外力，facing 表示输入意图而非瞬时速度。
            -- 两者都不计入矛盾，只检查落地后可操控状态下朝向与水平速度是否持续相反。
            if p.isGrounded and not p.isStunned and vx * facing < -1.5 then
                wrongTimers[id] = (wrongTimers[id] or 0) + dt
                if wrongTimers[id] > 0.35 then aiBad = aiBad + 1 end
            else
                wrongTimers[id] = 0
            end
            if math.abs(vx) > 1.5 then
                local fv = FacingVar(p)
                if fv ~= nil and fv ~= facing then aiVarBad = aiVarBad + 1 end
            end
        end
        if timer >= 4.5 then
            P("AI_SAMPLES right=%d left=%d bad=%d varBad=%d", aiRight, aiLeft, aiBad, aiVarBad)
            Check("ai_facing_right_samples", aiRight > 0, "right=" .. aiRight)
            Check("ai_facing_left_samples", aiLeft > 0, "left=" .. aiLeft)
            Check("ai_facing_no_contradiction", aiBad == 0, "bad=" .. aiBad)
            Check("ai_facing_vars_synced", aiVarBad == 0, "varBad=" .. aiVarBad)
            P("RESULT pass=%d fail=%d", passCount, failCount)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
