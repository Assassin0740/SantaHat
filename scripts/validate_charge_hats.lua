-- ============================================================================
-- validate_charge_hats.lua — 蓄力踏步像素动画 / 脚边雪屑 / 背帽戴在头顶 验证
-- 流程：开局 → 按住蓄力 0.3s：角色进入 Set 动作（12fps 三帧踏步循环）、
--       脚边左右交替溅起雪屑（kind="charge"）→ 松手正常投掷 →
--       传送到中场落地，拾取 3 顶敌方帽子：核对帽堆戴在头顶（水平居中在角色正上方、
--       首顶帽檐压在头顶线 headTopY 下方一点、逐顶间距 StackOffsetY、转向后不左右偏移）→
--       背 3 顶帽继续蓄力保持姿态供截图核对。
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
local me = Standalone.GetLocalPlayer()

-- StartMatch 会重建全部玩家实体（RebuildRoster / RestoreLocalSeat），旧 node 被 Dispose，
-- 所以开局后必须重新取 sim / me 并重新清 bot，否则会拿到已销毁节点（invalid 'self'）。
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

local t, tick = 0, 0
local phase = "menu"
local phaseTimer = 0
local passCount, failCount = 0, 0
local resultPrinted = false
local heldTicks = 0
local chargeStartT = 0
local picked = {}
local snapFirst = {}
local snapFlip = nil
local landReady = false

local function P(fmt, ...)
    print("[FX2] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then passCount = passCount + 1 else failCount = failCount + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.02)
end

local function CountChargePuffs()
    local n, left, right = 0, 0, 0
    local mx = me.node.position2D.x
    for _, pt in ipairs(View.particles) do
        if pt.kind == "charge" then
            n = n + 1
            if pt.x < mx - 0.2 then left = left + 1 end
            if pt.x > mx + 0.2 then right = right + 1 end
        end
    end
    return n, left, right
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
            Refresh()
            phase, phaseTimer = "countdown", 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            -- 站定蓄力：进入踏步循环 + 脚边雪屑
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            chargeStartT = t
            phase, phaseTimer, heldTicks = "charge_hold", 0, 0
        end
        return
    end

    if phase == "charge_hold" then
        heldTicks = heldTicks + 1
        if heldTicks == 3 then
            Check("charge_anim_set", me.isCharging and me.anim == "Set",
                string.format("charging=%s anim=%s", tostring(me.isCharging), tostring(me.anim)))
            Check("charge_anim_fps_fast", Settings.AnimFps.Set >= 12,
                string.format("fps=%s frames=%d", tostring(Settings.AnimFps.Set),
                    #(Settings.Animations.Set or {})))
            Check("charge_anim_three_frames", #(Settings.Animations.Set or {}) == 3
                and Settings.Animations.Set[1] == 22 and Settings.Animations.Set[2] == 23
                and Settings.Animations.Set[3] == 24, "frames=22,23,24")
        end
        if phaseTimer >= 0.30 then
            local n, left, right = CountChargePuffs()
            Check("charge_foot_puffs", n >= 2, string.format("puffs=%d left=%d right=%d", n, left, right))
            Check("charge_puffs_both_sides", left >= 1 and right >= 1,
                string.format("left=%d right=%d", left, right))
            Check("charge_ball_present", me.hasSnowball == true, "hasSnowball=" .. tostring(me.hasSnowball))
            Input.override = { chargeHeld = false, aimX = 1, aimY = 0.35 }
            phase, phaseTimer = "after_throw", 0
        end
        return
    end

    if phase == "after_throw" then
        if phaseTimer >= 0.08 then
            -- 传送到中场上方自由落体落地（离开己方基地范围，避免自动入库）
            me.body.linearVelocity = Vector2(0, 0)
            me.node:SetPosition2D(0, World.GroundTop() + 1.4)
            phase, phaseTimer = "land", 0
        end
        return
    end

    if phase == "land" then
        if me.isGrounded and phaseTimer > 0.25 then
            -- 拾取 3 顶敌方帽子（直接进背上列表，锁定位置由 Entities.LockHats 驱动）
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
            phase, phaseTimer = "hats_settle", 0
        elseif phaseTimer > 2.0 then
            Check("landed_midfield", false, "timeout waiting for grounded")
            PrintResult()
            phase = "pose"
        end
        return
    end

    if phase == "hats_settle" then
        if phaseTimer >= 0.25 then
            Check("hat_pickup_three", #me.wornHats == 3 and #picked == 3,
                string.format("worn=%d picked=%d", #me.wornHats, #picked))
            local C = Settings.Carry
            local pos = me.node.position2D
            local facing = me.facing
            local headTop = Settings.GetCharacter(me.charId).headTopY or C.HeadTopY
            local baseY = Settings.CarriedHatStack(me.charId, #picked)
            local okCenter, okOnHead, okStack = #picked == 3, #picked == 3, #picked == 3
            local firstDy, topDy = 0, 0
            for i, hat in ipairs(picked) do
                local hp = hat.node.position2D
                local dx, dy = hp.x - pos.x, hp.y - pos.y
                snapFirst[i] = { dx = dx, dy = dy }
                local wantDy = baseY + C.StackOffsetY * (i - 1)
                if not Near(dx, 0, 0.03) or not Near(dy, wantDy, 0.03) then okCenter = false end
                if i == 1 then firstDy = dy end
                if i == 3 then topDy = dy end
                if i > 1 then
                    local prev = snapFirst[i - 1]
                    if not Near(dy - prev.dy, C.StackOffsetY, 0.03) then okStack = false end
                end
            end
            -- 戴在头上：首顶帽子中心高于头顶线、帽檐（中心 − 半个帽高）压回头顶线以下，顶帽也明显高于头顶
            local hatH = select(2, Settings.CarriedHatStack(me.charId, #picked))
            if not (firstDy > headTop and (firstDy - hatH * 0.5) < headTop and topDy > headTop) then okOnHead = false end
            Check("hats_on_head_center", okCenter,
                string.format("char=%s dx1=%.2f dy1=%.2f dy2=%.2f dy3=%.2f expectDy1=%.2f",
                    tostring(me.charId), snapFirst[1] and snapFirst[1].dx or 0, firstDy,
                    snapFirst[2] and snapFirst[2].dy or 0, snapFirst[3] and snapFirst[3].dy or 0, baseY))
            Check("hats_on_head_top", okOnHead,
                string.format("firstDy=%.2f brim=%.2f headTop=%.2f topDy=%.2f hatH=%.3f",
                    firstDy, firstDy - hatH * 0.5, headTop, topDy, hatH))
            Check("hats_stack_spacing", okStack,
                string.format("dy1=%.2f dy2=%.2f dy3=%.2f step=%.2f",
                    snapFirst[1] and snapFirst[1].dy or 0, snapFirst[2] and snapFirst[2].dy or 0,
                    snapFirst[3] and snapFirst[3].dy or 0, C.StackOffsetY))

            -- 转向不影响帽子位置：面朝左 / 朝右都居中戴在头顶
            local keepFacing = me.facing
            me.facing = -1
            Entities.LockHats(me)
            local hp1 = picked[1].node.position2D
            local dxFlip = hp1.x - me.node.position2D.x
            local dyFlip = hp1.y - me.node.position2D.y
            me.facing = keepFacing
            Entities.LockHats(me)
            local hp2 = picked[1].node.position2D
            local dxBack = hp2.x - me.node.position2D.x
            Check("hats_centered_with_facing", Near(dxFlip, 0, 0.03) and Near(dxBack, 0, 0.03)
                and Near(dyFlip, baseY, 0.03),
                string.format("facing-1 dx=%.2f dy=%.2f facing%d dx=%.2f", dxFlip, dyFlip, keepFacing, dxBack))

            -- 背 3 顶帽继续蓄力（满蓄力姿态供截图：头顶帽堆 + 手中雪球 + 踏步 + 瞄准虚线）
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.30 }
            phase, phaseTimer = "pose_charge", 0
        end
        return
    end

    if phase == "pose_charge" then
        if not resultPrinted and me.isCharging and phaseTimer > 0.35 then
            Check("charging_with_hats", #me.wornHats == 3 and me.anim == "Set" and me.isCharging == true,
                string.format("worn=%d anim=%s", #me.wornHats, tostring(me.anim)))
            local pos = me.node.position2D
            local baseY = Settings.CarriedHatStack(me.charId, #picked)
            local okStill = true
            for i, hat in ipairs(picked) do
                local hp = hat.node.position2D
                if not Near(hp.x - pos.x, 0, 0.03)
                    or not Near(hp.y - pos.y, baseY + Settings.Carry.StackOffsetY * (i - 1), 0.03) then
                    okStill = false
                end
            end
            Check("hats_track_player", okStill, string.format("facing=%d", me.facing))
            PrintResult()
        end
        return
    end
end

P("entry loaded")
