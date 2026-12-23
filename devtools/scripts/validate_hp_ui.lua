-- ============================================================================
-- validate_hp_ui.lua — 头顶生命条 / 身上积雪分级 / 左上角生命面板 视觉验证
-- 覆盖：5 名玩家并排展示 hp=1..5（本地玩家 hp=3），从左到右积雪逐档变厚；
--       每人头顶 5 格生命条（自己金框 / 蓝方蓝框 / 红方红框）；左上角「生命 3/5」。
-- 结束前保持展示状态供截图。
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
local hold = {}       -- id -> { x, y, hp }

local function P(fmt, ...)
    print("[HPUI] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local LAYOUT = {
    { id = 4, x = -4.8, hp = 1 },
    { id = 5, x = -2.4, hp = 2 },
    { id = 1, x = 0.0,  hp = 3 },   -- 本地玩家（蓝方）
    { id = 2, x = 2.4,  hp = 4 },
    { id = 3, x = 4.8,  hp = 5 },
    { id = 6, x = -14.0, hp = 5 },
}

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
        for _, p in pairs(Entities.Players) do
            p.input.moveX = 0
            p.input.jumpHeld = false
            p.input.chargeHeld = false
        end
        if phaseT > 0.35 then
            local me = Standalone.GetLocalPlayer()
            local baseY = me.node.position2D.y + 0.15
            local byId = {}
            for _, p in pairs(Entities.Players) do byId[p.id] = p end
            for _, lay in ipairs(LAYOUT) do
                local p = byId[lay.id]
                if p ~= nil then
                    p.hp = lay.hp
                    p.isDown = false
                    p.respawnTimer = 0
                    p.invulnTimer = 0
                    p.isStunned = false
                    p.isCharging = false
                    p.node:SetPosition2D(lay.x, baseY)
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
            for _, lay in ipairs(LAYOUT) do
                for _, p in pairs(Entities.Players) do
                    if p.id == lay.id and p.node ~= nil then
                        local pos = p.node.position2D
                        hold[lay.id] = { x = lay.x, y = pos.y, hp = lay.hp }
                    end
                end
            end
            phase = "show"
            phaseT = 0
        end
    elseif phase == "show" then
        sim.neutralTimer = 60
        sim.elapsed = 20
        sim.timeLeft = 75
        sim.blueScore = 2
        sim.redScore = 1
        for id, h in pairs(hold) do
            for _, p in pairs(Entities.Players) do
                if p.id == id then
                    p.hp = h.hp
                    p.isDown = false
                    p.respawnTimer = 0
                    p.isStunned = false
                    p.isCharging = false
                    p.input.moveX = 0
                    p.input.jumpHeld = false
                    p.input.chargeHeld = false
                    p.body.linearVelocity = Vector2(0, 0)
                    p.node:SetPosition2D(h.x, h.y)
                    p.body.awake = true
                end
            end
        end
        if not done and phaseT > 0.15 then
            done = true
            sim:SyncPlayers()
            local me = Standalone.GetLocalPlayer()
            local st = Hud.GetLocalStatus()
            Check("local_status_hp3",
                st.has == true and st.hp == 3 and st.hpMax == 5 and st.down == false,
                string.format("has=%s hp=%s down=%s",
                    tostring(st.has), tostring(st.hp), tostring(st.down)))
            local seenHp = {}
            for _, p in pairs(Entities.Players) do
                seenHp[p.id] = p.hp
                if p.id == 1 then
                    Check("local_player_hp3", p.hp == 3,
                        string.format("hp=%s", tostring(p.hp)))
                end
            end
            Check("roster_five_tiers",
                seenHp[4] == 1 and seenHp[5] == 2 and seenHp[1] == 3
                and seenHp[2] == 4 and seenHp[3] == 5,
                string.format("hp4=%s hp5=%s hp1=%s hp2=%s hp3=%s",
                    tostring(seenHp[4]), tostring(seenHp[5]), tostring(seenHp[1]),
                    tostring(seenHp[2]), tostring(seenHp[3])))
            local byId = {}
            for _, p in pairs(Entities.Players) do byId[p.id] = p end
            local p4 = byId[4]
            local nodeHp = p4 and Util.VariantNum(p4.node:GetVar(Settings.VARS.Hp), -1) or -1
            Check("node_var_hp_sync", nodeHp == 1,
                string.format("nodeHp4=%s expect=1", tostring(nodeHp)))
            P("RESULT pass=%d fail=%d", pass, fail)
        end
    end
end

P("entry loaded")
