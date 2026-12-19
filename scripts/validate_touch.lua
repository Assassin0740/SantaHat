-- ============================================================================
-- validate_touch.lua — 触控虚拟控件驱动链路自动化验证（不挂 Bot、不依赖 Input.override）
-- 切到移动端模式后直接调用虚拟控件的触摸接口（handleTouchBegin/Move/End），验证：
--   虚拟摇杆/跳/雪球/瞄准轮 → Input.Read → localPlayer.input → Sim 完整链路：
--   摇杆拖拽移动/换向/松手刹车、按钮跳跃落地、蓄力按钮、多指同按（移动+蓄力+瞄准）、
--   松手投掷、区域外触摸与错误 touchId 被拒绝。
-- 断言结束后保持「蓄力 + 瞄准轮」姿态，便于固定帧截图核对虚拟控件渲染。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local View = require("game.View")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local VirtualControls = require("urhox-libs.UI.VirtualControls")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local emit = sim.Emit
local counts = {}
sim.Emit = function(self, name, data)
    counts[name] = (counts[name] or 0) + 1
    return emit(self, name, data)
end

-- 只验证本地触控输入：清掉全部 AI，避免 AI 干扰或替本地席位操作
sim.bots = {}

-- 其余玩家的决策清掉后身体仍站在原地挡住本地玩家（玩家之间互相碰撞，蓝方 1/2 号位
-- 出生点仅隔 1.2），与 validate_movement 一致禁用其物理体，避免右移被队友拖慢。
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
local controls = nil
local x0, x1, x2 = 0, 0, 0
local markY = 0
local maxJumpY = 0
local chargeStart = 0
local throwBefore = 0
local joyCenterX, joyCenterY = 0, 0
local poseLogged = false

local function P(fmt, ...)
    print("[TOUCH] " .. string.format(fmt, ...))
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

local function ReadInput()
    local px, py = Pos()
    return Input.Read(View, px, py)
end

local function CenterScreen(ctrl)
    local cx, cy = ctrl:getCenter()
    return VirtualControls.DesignToScreen(cx, cy)
end

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > MENU_DELAY then
            VirtualControls.SetMobileMode(true)
            controls = Input.GetVirtualControls()
            Check("controls_exist",
                controls ~= nil and controls.joystick ~= nil and controls.jump ~= nil
                and controls.charge ~= nil and controls.aim ~= nil,
                "joystick/jump/charge/aim")
            Input.override = nil
            -- 关掉首次启动的“怎么玩”教学弹窗，避免遮挡触控控件与截图
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            -- StartMatch 会 RebuildRoster() 重建全部玩家节点，开局前抓的 me 已失效，
            -- 必须重新取引擎侧的本地玩家，否则 Pos() 里的 me.node 是已销毁节点（invalid 'self'）。
            me = Standalone.GetLocalPlayer()
            sim = Standalone.GetSim()
            -- 开局后席位是新建的：再关一次其它玩家的物理体，避免队友挡路影响移动断言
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
            -- 生产帧里由 Standalone.Update 在 Playing 时显示控件，这里同步一次确保当帧可触控
            Input.SetVisible(true)
            x0 = Pos()
            joyCenterX, joyCenterY = controls.joystick:getCenter()
            local sx, sy = CenterScreen(controls.joystick)
            local down = controls.joystick:handleTouchBegin(1, sx, sy)
            local tx, ty = VirtualControls.DesignToScreen(joyCenterX + 50, joyCenterY)
            local moved = controls.joystick:handleTouchMove(1, tx, ty)
            Check("joystick_touch_begin", down == true, string.format("screen=(%.1f,%.1f)", sx, sy))
            Check("joystick_touch_move", moved == true, "")
            local inp = ReadInput()
            Check("joystick_move_value", inp.moveX > 0.8,
                string.format("moveX=%.3f", inp.moveX))
            P("PLAYING tick=%d x0=%.2f", tick, x0)
            phase = "move_right"
            phaseTimer = 0
        end
        return
    end

    if phase == "move_right" then
        if phaseTimer >= 0.8 then
            local pos = me.node.position2D
            x1 = pos.x
            local vx = me.body.linearVelocity.x
            P("TOUCH_MOVE_RIGHT dt=%.2f x=%.2f dx=%.2f vx=%.2f facing=%d",
                phaseTimer, x1, x1 - x0, vx, me.facing)
            Check("touch_move_right", x1 - x0 > 1.0 and vx > 1.0,
                string.format("dx=%.2f vx=%.2f", x1 - x0, vx))
            Check("touch_facing_right", me.facing > 0, string.format("facing=%d", me.facing))

            -- 同一根手指反向拖拽
            local tx, ty = VirtualControls.DesignToScreen(joyCenterX - 50, joyCenterY)
            local moved = controls.joystick:handleTouchMove(1, tx, ty)
            Check("joystick_touch_reverse", moved == true, "")
            phase = "move_left"
            phaseTimer = 0
        end
        return
    end

    if phase == "move_left" then
        if phaseTimer >= 0.5 then
            local pos = me.node.position2D
            x2 = pos.x
            local vx = me.body.linearVelocity.x
            P("TOUCH_MOVE_LEFT dt=%.2f x=%.2f dx=%.2f vx=%.2f facing=%d",
                phaseTimer, x2, x2 - x1, vx, me.facing)
            Check("touch_move_left", x2 < x1 - 0.5 and vx < -1.0,
                string.format("dx=%.2f vx=%.2f", x2 - x1, vx))
            Check("touch_facing_left", me.facing < 0, string.format("facing=%d", me.facing))

            local ended = controls.joystick:handleTouchEnd(1)
            Check("joystick_touch_end", ended == true, "")
            phase = "brake"
            phaseTimer = 0
        end
        return
    end

    if phase == "brake" then
        if phaseTimer >= 0.35 then
            local vx = me.body.linearVelocity.x
            local inp = ReadInput()
            P("TOUCH_BRAKE dt=%.2f vx=%.2f moveX=%.3f", phaseTimer, vx, inp.moveX)
            Check("touch_brake", math.abs(vx) < 0.05 and inp.moveX == 0,
                string.format("vx=%.3f moveX=%.2f", vx, inp.moveX))
            Check("wrong_touchid_ignored", controls.joystick:handleTouchMove(99, 0, 0) == false, "")

            local jx, jy = CenterScreen(controls.jump)
            local ok = controls.jump:handleTouchBegin(2, jx, jy)
            Check("jump_touch_begin", ok == true, string.format("screen=(%.1f,%.1f)", jx, jy))
            local _, sy0 = Pos()
            markY, maxJumpY = sy0, sy0
            P("TOUCH_JUMP_START y=%.2f grounded=%s", markY, tostring(me.isGrounded))
            phase = "jump"
            phaseTimer = 0
        end
        return
    end

    if phase == "jump" then
        local _, py = Pos()
        maxJumpY = math.max(maxJumpY, py)
        if phaseTimer >= 0.3 then
            local pos = me.node.position2D
            local inp = ReadInput()
            P("TOUCH_JUMP dt=%.2f rise=%.2f y=%.2f vy=%.2f grounded=%s jumpHeld=%s",
                phaseTimer, maxJumpY - markY, pos.y, me.body.linearVelocity.y,
                tostring(me.isGrounded), tostring(inp.jumpHeld))
            Check("touch_jump_rise", maxJumpY - markY > 0.8 and not me.isGrounded and inp.jumpHeld,
                string.format("rise=%.2f grounded=%s jumpHeld=%s",
                    maxJumpY - markY, tostring(me.isGrounded), tostring(inp.jumpHeld)))
            local ended = controls.jump:handleTouchEnd(2)
            Check("jump_touch_end", ended == true, "")
            phase = "land"
            phaseTimer = 0
        end
        return
    end

    if phase == "land" then
        local _, py = Pos()
        maxJumpY = math.max(maxJumpY, py)
        if me.isGrounded and phaseTimer > 0.15 then
            local pos = me.node.position2D
            P("TOUCH_LAND dt=%.2f y=%.2f maxRise=%.2f grounded=%s jumpsLeft=%d",
                phaseTimer, pos.y, maxJumpY - markY, tostring(me.isGrounded), me.jumpsLeft or -1)
            Check("touch_land", me.isGrounded and math.abs(pos.y - markY) < 0.2,
                string.format("y=%.2f yStart=%.2f", pos.y, markY))
            Check("touch_jump_cleared", (me.jumpsLeft or 0) >= 1,
                string.format("jumpsLeft=%d", me.jumpsLeft or -1))
            local inp = ReadInput()
            Check("jump_released", inp.jumpHeld == false, string.format("jumpHeld=%s", tostring(inp.jumpHeld)))

            -- 蓄力按钮（touchId=3）
            local bx, by = CenterScreen(controls.charge)
            local ok = controls.charge:handleTouchBegin(3, bx, by)
            Check("charge_touch_begin", ok == true, string.format("screen=(%.1f,%.1f)", bx, by))
            chargeStart = t
            phase = "charge_aim"
            phaseTimer = 0
            return
        end
        if phaseTimer > 2.5 then
            P("TOUCH_LAND_TIMEOUT y=%.2f grounded=%s", select(2, Pos()), tostring(me.isGrounded))
            Check("touch_land", false, "timeout")
            phase = "done"
            P("RESULT pass=%d fail=%d", passCount, failCount)
        end
        return
    end

    if phase == "charge_aim" then
        if phaseTimer >= 0.25 then
            local inp = ReadInput()
            local aimVisible = controls.aim:isVisible()
            P("TOUCH_CHARGE dt=%.2f charging=%s aimVisible=%s chargeHeld=%s",
                phaseTimer, tostring(me.isCharging), tostring(aimVisible), tostring(inp.chargeHeld))
            Check("touch_charge_begin", me.isCharging and inp.chargeHeld,
                string.format("isCharging=%s chargeHeld=%s", tostring(me.isCharging), tostring(inp.chargeHeld)))
            Check("aim_wheel_shown", aimVisible, string.format("visible=%s", tostring(aimVisible)))

            -- 瞄准轮（touchId=4）：向右上方拖拽
            local acx, acy = controls.aim:getCenter()
            local ax, ay = VirtualControls.DesignToScreen(acx, acy)
            local aimDown = controls.aim:handleTouchBegin(4, ax, ay)
            local atx, aty = VirtualControls.DesignToScreen(acx + 40, acy - 15)
            local aimMove = controls.aim:handleTouchMove(4, atx, aty)
            Check("aim_touch_begin", aimDown == true, string.format("screen=(%.1f,%.1f)", ax, ay))
            Check("aim_touch_move", aimMove == true, "")

            -- 同时用 touchId=1 再按住移动摇杆（多指同按：移动 + 蓄力 + 瞄准）
            local jsx, jsy = CenterScreen(controls.joystick)
            local jDown = controls.joystick:handleTouchBegin(1, jsx, jsy)
            local jtx, jty = VirtualControls.DesignToScreen(joyCenterX + 50, joyCenterY)
            local jMove = controls.joystick:handleTouchMove(1, jtx, jty)
            Check("multitouch_begin", jDown == true and jMove == true, "")
            phase = "multitouch"
            phaseTimer = 0
        end
        return
    end

    if phase == "multitouch" then
        if phaseTimer >= 0.25 then
            local inp = ReadInput()
            P("TOUCH_MULTI dt=%.2f moveX=%.3f chargeHeld=%s aim=(%.3f,%.3f)",
                phaseTimer, inp.moveX, tostring(inp.chargeHeld), inp.aimX, inp.aimY)
            Check("multitouch_charge", inp.chargeHeld == true, "")
            Check("multitouch_move", inp.moveX > 0.5, string.format("moveX=%.3f", inp.moveX))
            Check("multitouch_aim", inp.aimX > 0.6,
                string.format("aimX=%.3f aimY=%.3f", inp.aimX, inp.aimY))
            controls.joystick:handleTouchEnd(1)
            phase = "charge_hold"
            phaseTimer = 0
        end
        return
    end

    if phase == "charge_hold" then
        local ratio = me.chargeTime / Settings.Snowball.MaxChargeTime
        if (t - chargeStart) >= Settings.Snowball.MaxChargeTime * 0.6 then
            P("TOUCH_CHARGE_HOLD held=%.2f ratio=%.2f isCharging=%s hasBall=%s",
                t - chargeStart, ratio, tostring(me.isCharging), tostring(me.hasSnowball))
            Check("touch_charge_grow", me.isCharging and ratio > 0.5 and me.hasSnowball,
                string.format("ratio=%.2f hasBall=%s", ratio, tostring(me.hasSnowball)))
            throwBefore = counts.Throw or 0
            local released = controls.charge:handleTouchEnd(3)
            local aimReleased = controls.aim:handleTouchEnd(4)
            Check("charge_touch_end", released == true, "")
            Check("aim_touch_end", aimReleased == true, "")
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
            for _, b in pairs(Entities.Snowballs) do
                local bp = b.node.position2D
                local v = b.body.linearVelocity
                bx, vx, vy = bp.x, v.x, v.y
                ballInfo = string.format("x=%.2f vx=%.2f vy=%.2f ratio=%.2f", bx, vx, vy, b.ratio or 0)
            end
            local threw = (counts.Throw or 0) - throwBefore
            local inp = ReadInput()
            P("TOUCH_THROW dt=%.2f throwDelta=%d balls=%d charging=%s chargeHeld=%s ball=[%s]",
                phaseTimer, threw, balls, tostring(me.isCharging), tostring(inp.chargeHeld), ballInfo)
            Check("touch_throw_event", threw == 1 and not me.isCharging,
                string.format("throwDelta=%d isCharging=%s", threw, tostring(me.isCharging)))
            Check("touch_throw_ball", balls >= 1 and vx > 1.0,
                string.format("balls=%d vx=%.2f", balls, vx))

            -- 区域外触摸：屏幕左上角点按跳/雪球/摇杆应被拒绝
            local outJump = controls.jump:handleTouchBegin(5, 5, 5)
            local outCharge = controls.charge:handleTouchBegin(6, 5, 5)
            local outJoy = controls.joystick:handleTouchBegin(7, 5, 5)
            local idle = ReadInput()
            P("TOUCH_OUTSIDE jump=%s charge=%s joy=%s moveX=%.3f jumpHeld=%s chargeHeld=%s",
                tostring(outJump), tostring(outCharge), tostring(outJoy),
                idle.moveX, tostring(idle.jumpHeld), tostring(idle.chargeHeld))
            Check("outside_touch_rejected",
                outJump == false and outCharge == false and outJoy == false
                and idle.jumpHeld == false and idle.chargeHeld == false and idle.moveX == 0,
                "")
            P("RESULT pass=%d fail=%d score=%d:%d elapsed=%.2f",
                passCount, failCount, sim.blueScore, sim.redScore, sim.elapsed)
            -- 断言完成后重新按住蓄力并拖动瞄准轮，保持到验证结束：
            -- 这样无论引导耗时如何波动，固定帧截图都能落在虚拟控件激活的画面上。
            phase = "pose_wait"
            phaseTimer = 0
        end
        return
    end

    if phase == "pose_wait" then
        if phaseTimer >= 0.5 then
            local bx, by = CenterScreen(controls.charge)
            controls.charge:handleTouchBegin(3, bx, by)
            phase = "pose_aim"
            phaseTimer = 0
        end
        return
    end

    if phase == "pose_aim" then
        -- 等一帧 Input.Read 把瞄准轮显示出来后再拖拽（隐藏状态下触摸不生效）
        if phaseTimer >= 0.2 then
            local acx, acy = controls.aim:getCenter()
            local ax, ay = VirtualControls.DesignToScreen(acx, acy)
            controls.aim:handleTouchBegin(4, ax, ay)
            local atx, aty = VirtualControls.DesignToScreen(acx + 40, acy - 15)
            controls.aim:handleTouchMove(4, atx, aty)
            phase = "pose"
            phaseTimer = 0
        end
        return
    end

    if phase == "pose" then
        if not poseLogged and phaseTimer >= 0.3 then
            poseLogged = true
            local inp = ReadInput()
            P("POSE charging=%s chargeHeld=%s aimVisible=%s aim=(%.3f,%.3f) moveX=%.2f",
                tostring(me.isCharging), tostring(inp.chargeHeld),
                tostring(controls.aim:isVisible()), inp.aimX, inp.aimY, inp.moveX)
        end
        return
    end
end

P("entry loaded")
