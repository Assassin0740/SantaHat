-- ============================================================================
-- validate_hat_carry.lua — 背帽表现验证（不缩小 / 跟随移动 / 整像素格摇摆 + 捡帽回弹）
-- 1) 背帽绘制缩放 = 地上帽子绘制缩放（不再缩成 0.62 小帽），帽堆几何随新缩放同步；
-- 2) 跑动时帽子节点逐帧紧跟玩家（水平居中、垂直偏移保持 CarriedHatStack 固定值），不拖后；
-- 3) 跑动时绘制层位移（整源像素格左右摇摆/拖尾/上颠）非零且随时间摆动，停下后回正；
--    位移一律为源像素格整数倍（不旋转贴图，避免最近邻采样把 1px 黑描边重影成两层）；
-- 4) 新捡到帽子瞬间触发落头回弹（hatPop），随后衰减回正。
-- 结束时玩家左右小跑停在 Playing，供截图核对背帽尺寸与摇摆姿态。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local View = require("game.View")
local World = require("core.World")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Profile.SetTutorialSeen(true)
Standalone.Start()

local sim, me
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
Refresh()

local t, phase, phaseTimer = 0, "menu", 0
local passCount, failCount = 0, 0
local resultPrinted = false
local picked = {}
local runSamples = nil
local popSamples = nil
local fxRef = nil
local poseDir, poseTimer = 1, 0
local texelWorld = 0.02

local function P(fmt, ...)
    print("[HATCARRY] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then passCount = passCount + 1 else failCount = failCount + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.02)
end

local function StackOffset(i)
    local baseY = Settings.CarriedHatStack(me.charId, #picked)
    return baseY + Settings.Carry.StackOffsetY * (i - 1)
end

local function HatOffsetsOk(eps)
    local pos = me.node.position2D
    for i, hat in ipairs(picked) do
        local hp = hat.node.position2D
        local dx, dy = hp.x - pos.x, hp.y - pos.y
        if not Near(dx, 0, eps) or not Near(dy, StackOffset(i), eps) then
            return false, i, dx, dy
        end
    end
    return true
end

--- 位移是否为源像素格整数倍（含 0）
local function OnTexelGrid(v)
    if type(v) ~= "number" then return false end
    local n = v / texelWorld
    return math.abs(n - math.floor(n + 0.5)) <= 0.02
end

local function PrintResult()
    if resultPrinted then return end
    resultPrinted = true
    P("RESULT pass=%d fail=%d hats=%d char=%s", passCount, failCount, #picked, tostring(me and me.charId))
end

Standalone.onTick = function(dt)
    t = t + dt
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
    if sim == nil or me == nil then return end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            me.body.linearVelocity = Vector2(0, 0)
            me.node:SetPosition2D(0, World.GroundTop() + 1.4)
            phase, phaseTimer = "land", 0
        end
        return
    end

    if phase == "land" then
        if me.isGrounded and phaseTimer > 0.25 then
            local wantCamp = (me.camp == Settings.Camp.Blue) and Settings.Camp.Red or Settings.Camp.Blue
            for _, hat in pairs(Entities.Hats) do
                if #picked < 3 and not hat.carried then
                    hat.camp = wantCamp
                    hat.owner = 0
                    hat.cooldown = 0
                    Entities.PickUpHat(sim, me, hat)
                    picked[#picked + 1] = hat
                end
            end
            phase, phaseTimer = "settle", 0
        elseif phaseTimer > 2.5 then
            Check("landed_midfield", false, "timeout waiting for grounded")
            PrintResult()
            phase = "done"
        end
        return
    end

    if phase == "settle" then
        -- 等捡帽落头回弹（PopTime 0.36s）完全结束，再检查静止不摇摆
        if phaseTimer < 0.5 then return end
        local H = Settings.HatBody
        local _, hatH = Settings.CarriedHatStack(me.charId, #picked)
        texelWorld = hatH / 38
        Check("hat_not_shrunk", H.DrawScale >= 0.9 and Near(H.DrawScale, H.GroundDrawScale, 0.001)
            and hatH >= 0.7 and H.DrawScale > 0.62,
            string.format("drawScale=%.3f groundScale=%.3f hatH=%.3f", H.DrawScale, H.GroundDrawScale, hatH))
        local okOff, badIdx, badDx, badDy = HatOffsetsOk(0.04)
        Check("hats_lock_on_head", #me.wornHats == 3 and #picked == 3 and okOff == true,
            string.format("worn=%d picked=%d badIdx=%s dx=%s dy=%s",
                #me.wornHats, #picked, tostring(badIdx), tostring(badDx), tostring(badDy)))
        local fx = View.playerFx[me.id]
        fxRef = fx
        local sx1, sy1 = View.CarriedHatSway(me.id, 1, View.time)
        Check("idle_no_sway", fx ~= nil and (fx.sway or 0) < 0.05 and sx1 == 0 and sy1 == 0,
            string.format("sway=%.3f shiftX=%.4f bobY=%.4f", fx and (fx.sway or 0) or -1, sx1, sy1))
        Input.override = { moveX = 1 }
        runSamples = {
            minShift = 999, maxShift = -999, maxShift3 = 0, maxBob = 0,
            offsetOk = true, onGrid = true,
            startX = me.node.position2D.x, endX = me.node.position2D.x,
            maxSway = 0, maxSpeed = 0,
        }
        phase, phaseTimer = "run", 0
        return
    end

    if phase == "run" then
        local fx = View.playerFx[me.id]
        local s1, b1 = View.CarriedHatSway(me.id, 1, View.time)
        local s3, b3 = View.CarriedHatSway(me.id, 3, View.time)
        runSamples.minShift = math.min(runSamples.minShift, s1, s3)
        runSamples.maxShift = math.max(runSamples.maxShift, s1, s3)
        runSamples.maxShift3 = math.max(runSamples.maxShift3, math.abs(s3))
        runSamples.maxBob = math.max(runSamples.maxBob, b1, b3)
        if not (OnTexelGrid(s1) and OnTexelGrid(s3) and OnTexelGrid(b1) and OnTexelGrid(b3)) then
            runSamples.onGrid = false
        end
        runSamples.maxSway = math.max(runSamples.maxSway, fx and fx.sway or 0)
        runSamples.maxSpeed = math.max(runSamples.maxSpeed, math.abs(fx and fx.vx or 0))
        local ok, i, dx, dy = HatOffsetsOk(0.04)
        if not ok then
            runSamples.offsetOk = false
            runSamples.badIdx, runSamples.badDx, runSamples.badDy = i, dx, dy
        end
        runSamples.endX = me.node.position2D.x
        if phaseTimer >= 0.5 then
            local moved = runSamples.endX - runSamples.startX
            local shiftRange = runSamples.maxShift - runSamples.minShift
            Check("run_moved", moved > 0.8, string.format("dx=%.2f speed=%.2f", moved, runSamples.maxSpeed))
            Check("hat_follows_while_running", runSamples.offsetOk == true,
                string.format("badIdx=%s dx=%s dy=%s", tostring(runSamples.badIdx),
                    tostring(runSamples.badDx), tostring(runSamples.badDy)))
            Check("run_sway_active", runSamples.maxSway >= 0.75
                and runSamples.maxShift3 >= texelWorld * 2.0 and shiftRange >= texelWorld * 3.0
                and runSamples.maxBob >= texelWorld * 0.9,
                string.format("sway=%.2f shift=%.4f..%.4f (texel=%.4f) bobMax=%.4f vx=%.2f",
                    runSamples.maxSway, runSamples.minShift, runSamples.maxShift, texelWorld,
                    runSamples.maxBob, runSamples.maxSpeed))
            Check("run_sway_on_texel_grid", runSamples.onGrid == true,
                string.format("texel=%.4f", texelWorld))
            Input.override = { moveX = 0 }
            phase, phaseTimer = "stop", 0
        end
        return
    end

    if phase == "stop" then
        if phaseTimer < 0.6 then return end
        local fx = View.playerFx[me.id] or fxRef
        local s1, b1 = View.CarriedHatSway(me.id, 1, View.time)
        Check("stop_recenter", (fx.sway or 0) <= 0.12 and s1 == 0 and b1 == 0,
            string.format("sway=%.3f shiftX=%.4f bobY=%.4f", fx.sway or 0, s1, b1))
        -- 再捡一顶（第 4 顶）触发落头回弹「摇一下」
        for _, hat in pairs(Entities.Hats) do
            if #picked < 4 and not hat.carried then
                local wantCamp = (me.camp == Settings.Camp.Blue) and Settings.Camp.Red or Settings.Camp.Blue
                hat.camp = wantCamp
                hat.owner = 0
                hat.cooldown = 0
                Entities.PickUpHat(sim, me, hat)
                picked[#picked + 1] = hat
                break
            end
        end
        Check("hat_4_picked", #me.wornHats == 4 and #picked == 4,
            string.format("worn=%d picked=%d", #me.wornHats, #picked))
        popSamples = { maxPop = 0, maxAbsShift = 0, minShift = 999, maxShift = -999, maxBob = 0, onGrid = true }
        phase, phaseTimer = "pop", 0
        return
    end

    if phase == "pop" then
        local fx = View.playerFx[me.id]
        local s1, b1 = View.CarriedHatSway(me.id, 1, View.time)
        local s4, b4 = View.CarriedHatSway(me.id, 4, View.time)
        popSamples.maxPop = math.max(popSamples.maxPop, fx and fx.hatPop or 0)
        popSamples.maxAbsShift = math.max(popSamples.maxAbsShift, math.abs(s1), math.abs(s4))
        popSamples.minShift = math.min(popSamples.minShift, s1, s4)
        popSamples.maxShift = math.max(popSamples.maxShift, s1, s4)
        popSamples.maxBob = math.max(popSamples.maxBob, b1, b4)
        if not (OnTexelGrid(s1) and OnTexelGrid(s4) and OnTexelGrid(b1) and OnTexelGrid(b4)) then
            popSamples.onGrid = false
        end
        if phaseTimer >= 0.6 then
            local s4Now, b4Now = View.CarriedHatSway(me.id, 4, View.time)
            Check("pickup_pop_triggered", popSamples.maxPop >= 0.7,
                string.format("maxPop=%.2f", popSamples.maxPop))
            Check("pickup_pop_wobble", popSamples.maxAbsShift >= texelWorld * 1.2
                and (popSamples.maxShift - popSamples.minShift) >= texelWorld * 2.0
                and popSamples.maxBob >= texelWorld * 0.9,
                string.format("maxShift=%.4f range=%.4f bobMax=%.4f texel=%.4f",
                    popSamples.maxAbsShift, popSamples.maxShift - popSamples.minShift,
                    popSamples.maxBob, texelWorld))
            Check("pickup_pop_on_texel_grid", popSamples.onGrid == true, string.format("texel=%.4f", texelWorld))
            Check("pickup_pop_settles", (fx.hatPop or 0) <= 0.1 and s4Now == 0 and b4Now == 0,
                string.format("pop=%.3f shift=%.4f bob=%.4f", fx.hatPop or 0, s4Now, b4Now))
            PrintResult()
            -- 截图姿态：回到中场左侧小跑（左右折返，避免跑进基地自动入库）
            me.body.linearVelocity = Vector2(0, 0)
            me.node:SetPosition2D(-4.5, World.GroundTop() + 1.0)
            Input.override = { moveX = 1 }
            poseDir, poseTimer = 1, 0
            phase = "pose"
        end
        return
    end

    if phase == "pose" then
        poseTimer = poseTimer + dt
        if poseTimer >= 1.1 then
            poseTimer = 0
            poseDir = -poseDir
            Input.override = { moveX = poseDir }
        end
        return
    end
end

P("entry loaded")
