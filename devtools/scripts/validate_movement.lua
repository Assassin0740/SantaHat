-- ============================================================================
-- validate_movement.lua — 跳跃/平台/二段跳手感与规则自动化验证
-- 茄子（二段跳）开局，清掉全部 Bot 避免干扰，用 Input.override 注入与
-- Input.Read 同结构的输入，验证：
--   1) 满跳高度   2) 短按松开截断（可变跳高）   3) 二段跳第二段抬升
--   4) 走过原跳板位置（x≈-2）不再被弹起（跳板已移除）   5) 跳上中间平台并站稳
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
sim.bots = {}

-- 其余 5 个 AI 的决策清掉后仍会站在原地挡住本地玩家（玩家之间互相碰撞），
-- 验证走位/跳板/平台前把它们的物理体禁用（不删除实体，不影响 Sim 遍历）。
for id, p in pairs(Entities.Players) do
    if id ~= me.id and p.body ~= nil then
        pcall(function() p.body:SetEnabled(false) end)
    end
end

local emit = sim.Emit
local jumpCount, boingCount = 0, 0
sim.Emit = function(self, name, data)
    if name == "Jump" then jumpCount = jumpCount + 1 end
    if name == "Boing" then boingCount = boingCount + 1 end
    return emit(self, name, data)
end

local t = 0
local phase = "menu"
local pt = 0
local wait = 0
local pass, fail = 0, 0

local startY, maxY, leftGround = 0, 0, false
local fullRise, shortRise, doubleRise = 0, 0, 0
local padStartY = 0
local groundY = 0
local baseJump, baseBoing = 0, 0
local firstReleased, secondPressed = false, false

local function P(fmt, ...)
    print("[MOVE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Pos()
    local p = me.node.position2D
    return p.x, p.y
end

local function ResetJumpTrack()
    local _, y = Pos()
    startY, maxY = y, y
    leftGround = false
    pt = 0
end

local function TrackY()
    local _, y = Pos()
    if y > maxY then maxY = y end
    if not leftGround and (not me.isGrounded or y > startY + 0.15) then
        leftGround = true
    end
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "menu" then
        if t > 0.5 then
            Standalone.StartMatch("qiezi")
            -- StartMatch 会重建全部玩家实体（旧节点销毁），必须重新取本地玩家 / 清 AI / 禁用其余物理体
            sim = Standalone.GetSim()
            me = Standalone.GetLocalPlayer()
            sim.bots = {}
            for id, p in pairs(Entities.Players) do
                if id ~= me.id and p.body ~= nil then
                    pcall(function() p.body:SetEnabled(false) end)
                end
            end
            phase = "countdown"
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            wait = 0.25
            phase = "settle"
        end
        return
    end

    if phase == "settle" then
        wait = wait - dt
        if wait <= 0 then
            groundY = select(2, Pos())
            P("GROUND y=%.2f grounded=%s jumpsLeft=%d", groundY, tostring(me.isGrounded), me.jumpsLeft)
            Input.override = { jumpHeld = true }
            ResetJumpTrack()
            phase = "full_jump"
        end
        return
    end

    if phase == "full_jump" then
        TrackY()
        if (leftGround and me.isGrounded and pt > 0.25) or pt > 3.0 then
            fullRise = maxY - startY
            Input.override = {}
            P("FULL_JUMP rise=%.2f grounded=%s t=%.2f", fullRise, tostring(me.isGrounded), pt)
            Check("full_jump_height", fullRise > 2.0 and me.isGrounded,
                string.format("rise=%.2f", fullRise))
            wait = 0.25
            phase = "after_full"
        end
        return
    end

    if phase == "after_full" then
        wait = wait - dt
        if wait <= 0 then
            Input.override = { jumpHeld = true }
            ResetJumpTrack()
            phase = "short_jump"
        end
        return
    end

    if phase == "short_jump" then
        TrackY()
        if pt >= 0.07 and Input.override.jumpHeld then
            Input.override = {}
        end
        if (leftGround and me.isGrounded and pt > 0.25) or pt > 3.0 then
            shortRise = maxY - startY
            P("SHORT_JUMP rise=%.2f full=%.2f ratio=%.2f", shortRise, fullRise,
                fullRise > 0 and shortRise / fullRise or 0)
            Check("variable_jump_cut", shortRise < fullRise * 0.8 and fullRise - shortRise > 0.4,
                string.format("short=%.2f full=%.2f", shortRise, fullRise))
            Input.override = {}
            wait = 0.25
            phase = "after_short"
        end
        return
    end

    if phase == "after_short" then
        wait = wait - dt
        if wait <= 0 then
            baseJump = jumpCount
            firstReleased, secondPressed = false, false
            Input.override = { jumpHeld = true }
            ResetJumpTrack()
            phase = "double_jump"
        end
        return
    end

    if phase == "double_jump" then
        TrackY()
        -- 0.16s 松开一次（截断第一段上升），随后再按并保持按住触发第二段跳跃
        if not firstReleased and pt >= 0.16 then
            Input.override = {}
            firstReleased = true
        elseif firstReleased and not secondPressed and pt >= 0.21 and jumpCount == baseJump + 1 then
            Input.override = { jumpHeld = true }
            secondPressed = true
        end
        if (leftGround and me.isGrounded and pt > 0.25) or pt > 3.2 then
            doubleRise = maxY - startY
            local used = jumpCount - baseJump
            local left = me.jumpsLeft
            Input.override = {}
            P("DOUBLE_JUMP rise=%.2f jumpsUsed=%d jumpsLeftAfterLand=%d t=%.2f",
                doubleRise, used, left, pt)
            Check("double_jump_second_boost", used == 2 and doubleRise > fullRise + 0.5,
                string.format("used=%d doubleRise=%.2f full=%.2f", used, doubleRise, fullRise))
            -- 落地后剩余跳跃次数恢复为角色上限（茄子 2 次）
            Check("double_jump_restore", left == 2, "jumpsLeft=" .. tostring(left))
            wait = 0.25
            phase = "after_double"
        end
        return
    end

    if phase == "after_double" then
        wait = wait - dt
        if wait <= 0 then
            -- 走过原跳板位置（x=-2 附近），应保持在地面、不再触发 Boing
            baseBoing = boingCount
            Input.override = { moveX = 1 }
            pt = 0
            phase = "walk_mid"
        end
        return
    end

    if phase == "walk_mid" then
        local x, y = Pos()
        if x >= -0.6 then
            Input.override = {}
            padStartY = y
            pt = 0
            phase = "pad_idle"
        elseif pt > 8.0 then
            P("WALK_MID timeout x=%.2f boing=%d", x, boingCount)
            Check("no_jump_pad", false, string.format("walk timeout x=%.2f", x))
            phase = "done"
        end
        return
    end

    if phase == "pad_idle" then
        local x, y = Pos()
        if pt >= 0.8 or boingCount > baseBoing then
            local dy = y - padStartY
            P("NO_PAD x=%.2f y=%.2f dy=%.2f grounded=%s boing=%d", x, y, dy, tostring(me.isGrounded), boingCount - baseBoing)
            Check("no_jump_pad", boingCount == baseBoing and me.isGrounded and math.abs(dy) < 0.08,
                string.format("boing=%d grounded=%s dy=%.2f", boingCount - baseBoing, tostring(me.isGrounded), dy))
            Input.override = { moveX = -1 }
            phase = "to_platform"
            pt = 0
            wait = 0
        end
        return
    end

    if phase == "to_platform" then
        local x, y = Pos()
        -- 停在中间平台（中心 x=-4.4，宽 2.45）的右侧外沿，避免从正下方起跳撞到平台底面
        if x <= -2.5 or pt > 3.5 then
            Input.override = {}
            wait = 0.3
            phase = "pre_platform"
            pt = 0
            P("AT_PLATFORM_X x=%.2f y=%.2f grounded=%s", x, y, tostring(me.isGrounded))
        end
        return
    end

    if phase == "pre_platform" then
        wait = wait - dt
        if wait <= 0 then
            Input.override = { jumpHeld = true }
            ResetJumpTrack()
            firstReleased, secondPressed = false, false
            phase = "platform_jump"
            wait = 0
        end
        return
    end

    if phase == "platform_jump" then
        TrackY()
        -- 先起跳到平台上方（二段跳抬高），再向左移动到平台正上方并松手落到平台上
        if not firstReleased and pt >= 0.30 then
            Input.override = { moveX = -1 }
            firstReleased = true
        elseif firstReleased and not secondPressed and pt >= 0.34 then
            Input.override = { jumpHeld = true, moveX = -1 }
            secondPressed = true
        elseif secondPressed and Input.override.moveX == -1 then
            local px = Pos()
            if px <= -4.0 then
                Input.override = { jumpHeld = true }
            end
        end
        if (leftGround and me.isGrounded and pt > 0.3) or pt > 3.2 then
            local x, y = Pos()
            Input.override = {}
            P("PLATFORM_JUMP x=%.2f y=%.2f grounded=%s rise=%.2f t=%.2f",
                x, y, tostring(me.isGrounded), maxY - startY, pt)
            Check("platform_land", me.isGrounded and y > 0.5,
                string.format("x=%.2f y=%.2f grounded=%s", x, y, tostring(me.isGrounded)))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
