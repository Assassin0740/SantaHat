-- ============================================================================
-- validate_hat_shot.lua — 帽子「悬空」诊断 + 常驻截图
-- 目的：
--   1) 开一局并停在 Playing，本地玩家背 3 顶帽子，基地里留一批散帽，供截图核对帽子贴地情况；
--   2) 打印每顶帽子的物理位置/速度，以及「碰撞盒底 vs 贴图底」的高度差（悬空量），
--      用来定位「帽子悬空」到底是物理问题还是绘制缩放问题。
-- 不改存档、不改玩法。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local SpriteCache = require("core.SpriteCache")
local Entities = require("game.Entities")
local World = require("core.World")
local Menu = require("ui.Menu")

local PREFIX = "[HATSHOT] "
local function P(fmt, ...)
    print(PREFIX .. string.format(fmt, ...))
end

Profile.Reload()
Profile.SetTutorialSeen(true)
Standalone.Start()

local t = 0
local phase = "boot"
local phaseTimer = 0
local picked = {}
local diagDone = false

local function DisableOthers(me)
    for id, p in pairs(Entities.Players) do
        if id ~= me.id and p.body ~= nil then
            pcall(function() p.body:SetEnabled(false) end)
        end
    end
end

local function SpeedOf(hat)
    local v = hat.body and hat.body.linearVelocity or nil
    if v == nil then return 0 end
    return math.sqrt(v.x * v.x + v.y * v.y)
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "boot" then
        if t > 0.4 then
            Profile.SetTutorialSeen(true)
            pcall(function() Menu.HideHelp() end)
            Standalone.StartMatch("lazi")
            phase, phaseTimer = "start", 0
        end
        return
    end

    -- StartMatch 会 RebuildRoster 重建全部玩家节点，必须重新取引用
    local sim = Standalone.GetSim()
    local me = Standalone.GetLocalPlayer()
    if sim == nil or me == nil then return end

    if phase == "start" then
        if sim.state == sim.STATE.Playing then
            DisableOthers(me)
            me.body.linearVelocity = Vector2(0, 0)
            me.node:SetPosition2D(-13.5, World.GroundTop() + 1.2)
            phase, phaseTimer = "land", 0
        end
        return
    end

    if phase == "land" then
        if me.isGrounded and phaseTimer > 0.3 then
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
        elseif phaseTimer > 3.0 then
            P("WARN land timeout")
            phase, phaseTimer = "settle", 0
        end
        return
    end

    if phase == "settle" then
        if phaseTimer < 1.2 then return end
        if not diagDone then
            diagDone = true
            local H = Settings.HatBody
            local C = Settings.Carry
            local groundTop = World.GroundTop()
            local ws = SpriteCache.WorldSize[Settings.Textures.Hat]
            local visHalf = ((ws and ws[2]) or (38 / Settings.BasePpu)) * 0.5 * (H.DrawScale or 1.0)
            P("CONFIG DrawScale=%.3f ColliderHalf=%.3f visualHalf=%.4f groundTop=%.4f",
                H.DrawScale or 1.0, H.ColliderHalf or 0, visHalf, groundTop)
            P("CONFIG Carry HeadTopY=%.3f HatBrimOverlapY=%.3f StackOffsetY=%.3f",
                C.HeadTopY or 0, C.HatBrimOverlapY or 0, C.StackOffsetY or 0)
            local n, floating, resting = 0, 0, 0
            for id, hat in pairs(Entities.Hats) do
                n = n + 1
                local pos = hat.node.position2D
                local sp = SpeedOf(hat)
                local colliderBottom = pos.y - (H.ColliderHalf or 0)
                local visualBottom = pos.y - visHalf
                local gapGround = colliderBottom - groundTop
                if not hat.carried then
                    if sp < 0.06 and gapGround > 0.06 then floating = floating + 1 end
                    if sp < 0.06 and math.abs(gapGround) <= 0.06 then resting = resting + 1 end
                end
                P("HAT id=%s carried=%s owner=%s x=%.3f y=%.3f speed=%.3f colliderBottom=%.3f visualBottom=%.3f gapAboveGround=%.3f visualFloat=%.3f",
                    tostring(id), tostring(hat.carried), tostring(hat.owner), pos.x, pos.y, sp,
                    colliderBottom, visualBottom, gapGround, visualBottom - colliderBottom)
            end
            P("SUMMARY hats=%d floatingAtRest=%d restingOnGround=%d picked=%d worn=%d",
                n, floating, resting, #picked, #me.wornHats)
        end
        phase, phaseTimer = "hold", 0
        return
    end

    if phase == "hold" then
        -- 停在 Playing 供截图
        return
    end
end

P("entry loaded")
