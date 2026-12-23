-- ============================================================================
-- validate_latency.lua — 输入延迟 / 背帽跟随 / 走搓雪球动画 验证
-- 1) 按 D（Input.override moveX=1）后当帧起摇杆加速生效，短 tick 内角色位移明显；
-- 2) 相机紧跟（满速时不明显拖后）；本地输入咬合无「慢一拍」；
-- 3) 背 3 顶帽子边走边蓄力：渲染帧帽堆与玩家节点同帧对齐（不滞后跟在身后）；
-- 4) 移动中蓄力播 RunAndAttack（奔跑迈腿 + 搓雪球，不锁帧）；站定蓄力播 Set。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local View = require("game.View")
local World = require("core.World")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()
local sim = Standalone.GetSim()
local me = nil

local t, tick = 0, 0
local phase = "menu"
local phaseTimer = 0
local passCount, failCount = 0, 0
local resultPrinted = false

local xStart = 0
local moveSetTick = 0
local moveSetT = 0
local movedTick = nil
local movedT = nil
local inputMoveOnFirstTick = nil
local camLagMax, velMax, camLagAtMax = 0, 0, 0

local renderStats = { n = 0, maxDx = 0, maxDyErr = 0, firstDx = 0, sumDx = 0 }
local renderPhase = nil

local picked = {}

local function P(fmt, ...)
    print("[LAT] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then passCount = passCount + 1 else failCount = failCount + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function PrintResult()
    if resultPrinted then return end
    resultPrinted = true
    P("RESULT pass=%d fail=%d elapsed=%.2f", passCount, failCount, sim.elapsed or 0)
end

local function Refresh()
    sim = Standalone.GetSim()
    me = Standalone.GetLocalPlayer()
    if sim ~= nil then sim.bots = {} end
    for id, p in pairs(Entities.Players) do
        if me ~= nil and id ~= me.id and p.body ~= nil then
            pcall(function() p.body:SetEnabled(false) end)
        end
    end
end

local nvg = Standalone.GetNvg()
SubscribeToEvent(nvg, "NanoVGRender", function()
    if me == nil or #me.wornHats == 0 or renderPhase ~= "move" then return end
    local p = me.node.position2D
    local C = Settings.Carry
    local baseY = Settings.CarriedHatStack(me.charId, #me.wornHats)
    local worst = 0
    for i, hat in ipairs(me.wornHats) do
        local hp = hat.node.position2D
        local dx = math.abs(hp.x - p.x)
        local wantY = p.y + baseY + C.StackOffsetY * (i - 1)
        local dy = math.abs(hp.y - wantY)
        if dx > renderStats.maxDx then renderStats.maxDx = dx end
        if dy > renderStats.maxDyErr then renderStats.maxDyErr = dy end
        if i == 1 then renderStats.firstDx = hp.x - p.x end
        worst = math.max(worst, dx)
    end
    renderStats.sumDx = renderStats.sumDx + worst
    renderStats.n = renderStats.n + 1
end)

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
            Refresh()
            phase, phaseTimer = "countdown", 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            me.node:SetPosition2D(0, World.GroundTop() + 1.2)
            me.body.linearVelocity = Vector2(0, 0)
            phase, phaseTimer = "land", 0
        end
        return
    end

    if phase == "land" then
        if me.isGrounded and phaseTimer > 0.35 then
            local n = 0
            for _, hat in pairs(Entities.Hats) do
                if n < 3 and not hat.carried and not hat.golden then
                    Entities.PickUpHat(sim, me, hat)
                    picked[#picked + 1] = hat
                    n = n + 1
                end
            end
            P("PICKED n=%d worn=%d pos=%.2f,%.2f grounded=%s", n, #me.wornHats,
                me.node.position2D.x, me.node.position2D.y, tostring(me.isGrounded))
            phase, phaseTimer = "settle_hats", 0
        elseif phaseTimer > 2.5 then
            Check("landed_midfield", false, "timeout")
            PrintResult()
            phase = "done"
        end
        return
    end

    if phase == "settle_hats" then
        if phaseTimer > 0.4 then
            Check("picked_three_hats", #me.wornHats == 3, string.format("worn=%d", #me.wornHats))
            -- 开始向右移动
            xStart = me.node.position2D.x
            moveSetTick, moveSetT = tick, t
            movedTick, movedT = nil, nil
            renderPhase = "move"
            renderStats = { n = 0, maxDx = 0, maxDyErr = 0, firstDx = 0, sumDx = 0 }
            camLagMax, velMax, camLagAtMax = 0, 0, 0
            Input.override = { moveX = 1 }
            P("MOVE_START tick=%d x=%.3f", tick, xStart)
            phase, phaseTimer = "move", 0
        end
        return
    end

    if phase == "move" then
        local p = me.node.position2D
        local vx = me.body.linearVelocity.x
        if tick == moveSetTick + 1 then
            inputMoveOnFirstTick = me.input.moveX
        end
        if movedTick == nil and p.x - xStart > 0.01 then
            movedTick, movedT = tick, t
            P("FIRST_MOVE tickOffset=%d tOffset=%.3f x=%.3f vx=%.2f inputMove=%.2f anim=%s",
                tick - moveSetTick, t - moveSetT, p.x, vx, me.input.moveX, tostring(me.anim))
        end
        if phaseTimer > 0.12 then
            local lag = math.abs(p.x - View.cameraX)
            if lag > camLagMax then camLagMax = lag end
            if vx > velMax then velMax = vx; camLagAtMax = lag end
        end
        if phaseTimer >= 0.75 then
            P("MOVE tickOffset=%s x=%.3f dx=%.3f vx=%.2f camLagMax=%.3f camLagAtMax=%.3f anim=%s",
                tostring(movedTick and (movedTick - moveSetTick) or -1), p.x, p.x - xStart, vx,
                camLagMax, camLagAtMax, tostring(me.anim))
            Check("input_applied_next_tick", inputMoveOnFirstTick == 1,
                string.format("moveX=%.2f", inputMoveOnFirstTick or -1))
            Check("move_starts_immediately", movedTick ~= nil and (movedTick - moveSetTick) <= 4,
                string.format("tickOffset=%s", tostring(movedTick and (movedTick - moveSetTick) or -1)))
            Check("move_speed_reached", p.x - xStart > 1.2 and vx > 2.8,
                string.format("dx=%.2f vx=%.2f", p.x - xStart, vx))
            Check("anim_run_while_moving", me.anim == "Run" and not me.animLocked,
                string.format("anim=%s locked=%s", tostring(me.anim), tostring(me.animLocked)))
            Check("camera_follow_tight", camLagAtMax < 0.28,
                string.format("camLagAtMax=%.3f", camLagAtMax))
            -- 边走边蓄力：RunAndAttack
            Input.override = { moveX = 1, chargeHeld = true }
            phase, phaseTimer = "charge_move", 0
        end
        return
    end

    if phase == "charge_move" then
        if phaseTimer >= 0.45 then
            local frames = Settings.Animations.RunAndAttack or {}
            local fps = Settings.AnimFps.RunAndAttack or 0
            local idx1 = math.floor((View.time - 0.06) * fps) % #frames + 1
            local idx2 = math.floor(View.time * fps) % #frames + 1
            P("CHARGE_MOVE charging=%s anim=%s locked=%s frames=%d fps=%s idx=%d->%d dx=%.3f",
                tostring(me.isCharging), tostring(me.anim), tostring(me.animLocked),
                #frames, tostring(fps), idx1, idx2, me.node.position2D.x - xStart)
            Check("charge_move_anim", me.isCharging and me.anim == "RunAndAttack" and not me.animLocked,
                string.format("anim=%s locked=%s", tostring(me.anim), tostring(me.animLocked)))
            Check("charge_move_frames_walk", #frames >= 10 and frames[1] == 25 and frames[#frames] == 35,
                string.format("frames=%d", #frames))
            -- 站定蓄力：Set
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.3 }
            phase, phaseTimer = "charge_stop", 0
        end
        return
    end

    if phase == "charge_stop" then
        if phaseTimer >= 0.45 then
            P("CHARGE_STOP charging=%s anim=%s locked=%s", tostring(me.isCharging),
                tostring(me.anim), tostring(me.animLocked))
            Check("charge_stop_anim_set", me.isCharging and me.anim == "Set" and me.animLocked,
                string.format("anim=%s locked=%s", tostring(me.anim), tostring(me.animLocked)))
            Input.override = { chargeHeld = false, moveX = 0 }
            phase, phaseTimer = "finalize", 0
        end
        return
    end

    if phase == "finalize" then
        if phaseTimer >= 0.1 then
            renderPhase = nil
            Check("hats_render_synced", renderStats.n > 10
                and renderStats.maxDx < 0.02 and renderStats.maxDyErr < 0.02,
                string.format("n=%d maxDx=%.4f avgDx=%.4f maxDyErr=%.4f",
                    renderStats.n, renderStats.maxDx,
                    renderStats.n > 0 and renderStats.sumDx / renderStats.n or 0,
                    renderStats.maxDyErr))
            PrintResult()
            phase = "done"
        end
        return
    end
end

P("entry loaded")
