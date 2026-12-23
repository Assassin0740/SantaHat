-- ============================================================================
-- validate_respawn_ui.lua — 倒地复活 HUD 验证 + 截图
-- 覆盖：本地玩家倒地 → 左上角「复活中 2.3s」+ 进度条、屏幕上方中央复活倒计时面板、
--       本地雪人头顶与对手倒地雪人头顶的世界空间复活倒计时牌；联机节点 RespawnT 同步；
--       客户端读节点 Var 的 Hud.GetLocalStatus 分支。
-- 结束前保持倒地展示状态供截图。
-- ============================================================================

pcall(function()
    if graphics ~= nil and graphics.SetVSync ~= nil then graphics:SetVSync(false) end
    if engine ~= nil and engine.SetMaxFps ~= nil then engine:SetMaxFps(0) end
end)

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Hud = require("ui.Hud")
local Profile = require("core.Profile")
local Util = require("core.Util")

Profile.Reload()
Profile.SetTutorialSeen(true)

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "boot"
local phaseT = 0
local started = false
local done = false
local holdY = {}
local LOCAL_RT = 2.3
local OTHER_RT = 1.7

local function P(fmt, ...)
    print("[RESPAWNUI] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseT = phaseT + dt
    local sim = Standalone.GetSim()
    if sim == nil then return end

    if phase == "boot" then
        if t < 0.4 then return end
        if not started and sim.state == sim.STATE.Selecting then
            started = true
            Standalone.StartMatch("lazi")
            return
        end
        if started and sim.state == sim.STATE.Playing then
            sim.bots = {}
            sim.attractBots = {}
            sim.neutralTimer = 60
            phase = "settle"
            phaseT = 0
        end
    elseif phase == "settle" then
        sim.neutralTimer = 60
        if phaseT > 0.35 then
            local me = Standalone.GetLocalPlayer()
            local baseY = me.node.position2D.y + 0.15
            local byId = {}
            for _, p in pairs(Entities.Players) do byId[p.id] = p end
            local spots = {
                { id = 4, x = -3.0 },
                { id = 2, x = 3.0 },
                { id = 5, x = -5.2 },
                { id = 1, x = 0.0 },
                { id = 3, x = 5.2 },
                { id = 6, x = -14.0 },
            }
            for _, sp in ipairs(spots) do
                local p = byId[sp.id]
                if p ~= nil then
                    p.hp = Settings.Health.MaxHP
                    p.isDown = false
                    p.respawnTimer = 0
                    p.invulnTimer = 0
                    p.isStunned = false
                    p.isCharging = false
                    p.node:SetPosition2D(sp.x, baseY)
                    p.body.linearVelocity = Vector2(0, 0)
                    p.body.awake = true
                end
            end
            phase = "drop"
            phaseT = 0
        end
    elseif phase == "drop" then
        sim.neutralTimer = 60
        if phaseT > 0.5 then
            for _, p in pairs(Entities.Players) do
                holdY[p.id] = p.node.position2D.y
            end
            local me = Standalone.GetLocalPlayer()
            local byId = {}
            for _, p in pairs(Entities.Players) do byId[p.id] = p end
            -- 本地玩家倒地（帽子掉原地，等待复活）
            me.hp = 0
            Entities.DropAllHats(sim, me)
            Entities.DownPlayer(sim, me)
            me.node:SetPosition2D(0.0, holdY[me.id])
            -- 红方 id5 也倒地（展示对手雪人头顶倒计时）
            local other = byId[5]
            if other ~= nil then
                other.hp = 0
                Entities.DropAllHats(sim, other)
                Entities.DownPlayer(sim, other)
                other.node:SetPosition2D(-5.2, holdY[5])
            end
            -- 其他存活玩家给不同血量展示头顶血条与积雪
            if byId[2] ~= nil then byId[2].hp = 4; byId[2].node:SetPosition2D(3.0, holdY[2]) end
            if byId[4] ~= nil then byId[4].hp = 2; byId[4].node:SetPosition2D(-3.0, holdY[4]) end
            phase = "show"
            phaseT = 0
        end
    elseif phase == "show" then
        sim.neutralTimer = 60
        sim.elapsed = 20
        sim.timeLeft = 75
        sim.blueScore = 2
        sim.redScore = 1
        Hud.banner = nil
        local me = Standalone.GetLocalPlayer()
        local byId = {}
        for _, p in pairs(Entities.Players) do byId[p.id] = p end
        local other = byId[5]
        for id, p in pairs(byId) do
            p.isStunned = false
            p.isCharging = false
            p.input.moveX = 0
            p.input.jumpHeld = false
            p.input.chargeHeld = false
            p.body.linearVelocity = Vector2(0, 0)
            if holdY[id] ~= nil then p.node:SetPosition2D(p.node.position2D.x, holdY[id]) end
            p.body.awake = true
        end
        me.hp = 0
        me.isDown = true
        me.respawnTimer = LOCAL_RT
        me.node:SetPosition2D(0.0, holdY[me.id])
        if other ~= nil then
            other.hp = 0
            other.isDown = true
            other.respawnTimer = OTHER_RT
            other.node:SetPosition2D(-5.2, holdY[5])
        end
        if byId[2] ~= nil then byId[2].hp = 4; byId[2].isDown = false; byId[2].respawnTimer = 0 end
        if byId[4] ~= nil then byId[4].hp = 2; byId[4].isDown = false; byId[4].respawnTimer = 0 end
        sim:SyncPlayers()

        if not done and phaseT > 0.15 then
            done = true
            local st = Hud.GetLocalStatus()
            Check("local_down_status",
                st.has == true and st.down == true and st.hp == 0
                and math.abs(st.respawn - LOCAL_RT) < 0.06,
                string.format("down=%s hp=%s respawn=%.2f",
                    tostring(st.down), tostring(st.hp), st.respawn or -1))
            local downVar = Util.VariantBool(me.node:GetVar(Settings.VARS.Down), false)
            local rtVar = Util.VariantNum(me.node:GetVar(Settings.VARS.RespawnT), -1)
            Check("node_var_down_respawn",
                downVar == true and math.abs(rtVar - LOCAL_RT) <= 0.051,
                string.format("down=%s rt=%.3f local=%.2f",
                    tostring(downVar), rtVar, LOCAL_RT))
            if other ~= nil then
                local oRt = Util.VariantNum(other.node:GetVar(Settings.VARS.RespawnT), -1)
                Check("other_node_respawn",
                    Util.VariantBool(other.node:GetVar(Settings.VARS.Down), false) == true
                    and math.abs(oRt - OTHER_RT) <= 0.051,
                    string.format("otherRt=%.3f expect=%.2f", oRt, OTHER_RT))
            end
            -- 客户端读取分支：localPlayer 为空时从 localNode 的同步 Vars 读取
            local lp = Hud.localPlayer
            Hud.localPlayer = nil
            Hud.SetLocalNode(me.node)
            local cs = Hud.GetLocalStatus()
            Check("client_node_status",
                cs.has == true and cs.down == true and cs.hp == 0
                and math.abs(cs.respawn - LOCAL_RT) <= 0.051,
                string.format("has=%s down=%s hp=%s respawn=%.2f",
                    tostring(cs.has), tostring(cs.down), tostring(cs.hp), cs.respawn or -1))
            Hud.SetLocalNode(nil)
            Hud.localPlayer = lp
            P("RESULT pass=%d fail=%d", pass, fail)
        end
    end
end

P("entry loaded")
