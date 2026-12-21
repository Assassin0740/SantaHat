-- ============================================================================
-- validate_friendly.lua — 雪球友伤/敌方命中回归验证
-- 覆盖：
--   1) 蓝方雪球穿过同阵营队友身体不命中、不眩晕、不掉帽，继续飞向并命中红方敌人
--   2) 红方雪球命中蓝方本地玩家（敌方雪球正常生效）
--   3) 蓝方雪球出手即 armTimer=0、碰撞掩码只含地形+敌方玩家（碰撞分组按阵营分离）
-- 从真人对局点击开局后的选角页开始，清掉 AI 并冻结其余玩家，沿出生点水平直线发射。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local t, started = 0, false
local phase = "menu"
local phaseTimer = 0
local events = {}
local blueBall, redBall
local redFirst
local blueMates = {}
local pass, fail = 0, 0
local startX, startY = 0, 0

local function P(fmt, ...)
    print("[FRIEND] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function ClearEvents()
    for i = #events, 1, -1 do events[i] = nil end
    local q = sim.eventQueue
    if q then for i = #q, 1, -1 do q[i] = nil end end
end

local function HitEvents()
    local out = {}
    for _, ev in ipairs(events) do
        if ev.event == "HitPlayer" then out[#out + 1] = ev end
    end
    return out
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    -- onTick 在 Standalone.Update 末尾，本帧事件已被 DrainEvents 取走，
    -- 因此包一层 sim:Emit 记录命中事件
    if not started and t > 0.5 then
        started = true
        Profile.SetTutorialSeen(true)
        Menu.HideHelp()
        Standalone.StartMatch("lazi")
        local origEmit = sim.Emit
        sim.Emit = function(self, name, data)
            if name == "HitPlayer" or name == "HitGround" then
                events[#events + 1] = {
                    event = name,
                    targetId = data and data.targetId,
                    camp = data and data.camp,
                    playerId = data and data.playerId,
                    dropped = data and data.dropped,
                }
            end
            return origEmit(self, name, data)
        end
        phase, phaseTimer = "count", 0
        P("StartMatch state=%d", sim.state)
        return
    end

    if phase == "count" then
        if sim.state == sim.STATE.Playing then
            me = Standalone.GetLocalPlayer()
            sim.bots = {}
            -- 清掉 AI 后把残留输入/速度归零，否则玩家会沿最后一帧的 AI 方向一直滑到墙边
            for _, p in pairs(Entities.Players) do
                p.input.moveX = 0
                p.input.chargeHeld = false
                p.input.jumpHeld = false
                p.body.linearVelocity = Vector2(0, 0)
            end
            for _, p in pairs(Entities.Players) do
                local pos = p.node.position2D
                P("POS id=%d camp=%d x=%.2f y=%.2f", p.id, p.camp, pos.x, pos.y)
                if p.camp == Settings.Camp.Blue and p.id ~= me.id then
                    blueMates[#blueMates + 1] = p
                elseif p.camp == Settings.Camp.Red then
                    if redFirst == nil or pos.x < redFirst.node.position2D.x then redFirst = p end
                end
            end
            -- 第一发：蓝方雪球从本方基地向右飞，穿过两名蓝方队友后命中最靠左的红方玩家
            ClearEvents()
            local mp = me.node.position2D
            startX, startY = mp.x, mp.y
            blueBall = Entities.CreateSnowball(sim, {
                x = startX + 0.2, y = startY + 0.15, vx = 10, vy = 0,
                owner = me, chargeTime = 1.0, ratio = 0.6,
            })
            Check("new_ball_arm_zero", blueBall.armTimer == 0, "armTimer=" .. tostring(blueBall.armTimer))
            Check("new_ball_mask_enemy",
                blueBall.shape.maskBits == Settings.Group.World
                    + Settings.EnemyPlayerGroup(Settings.Camp.Blue)
                    + Settings.EnemySnowballGroup(Settings.Camp.Blue),
                "mask=" .. tostring(blueBall.shape.maskBits))
            blueBall.body.gravityScale = 0
            blueBall.armTimer = 0
            blueBall.shape.maskBits = Settings.Group.World + Settings.EnemyPlayerGroup(Settings.Camp.Blue)
            P("blueBall x=%.2f y=%.2f mask=%d redFirst=%d x=%.2f",
                blueBall.node.position2D.x, blueBall.node.position2D.y,
                blueBall.shape.maskBits, redFirst.id, redFirst.node.position2D.x)
            phase, phaseTimer = "wait_blue", 0
        end
        return
    end

    if phase == "wait_blue" then
        local hits = HitEvents()
        if #hits > 0 then
            local first = hits[1]
            Check("blue_ball_hits_enemy", first.targetId == redFirst.id and first.camp == Settings.Camp.Red,
                string.format("target=%s camp=%s owner=%s", tostring(first.targetId), tostring(first.camp), tostring(first.playerId)))
            local blueHit = false
            for _, h in ipairs(hits) do
                if h.camp == Settings.Camp.Blue then blueHit = true end
            end
            local mateStunned = false
            for _, mate in ipairs(blueMates) do
                if mate.isStunned then mateStunned = true end
            end
            Check("blue_ball_no_friendly_fire", not blueHit and not mateStunned,
                string.format("blueHit=%s mateStunned=%s hits=%d", tostring(blueHit), tostring(mateStunned), #hits))
            -- 第二发：红方雪球命中蓝方本地玩家（验证敌方雪球正常生效）
            ClearEvents()
            local owner = redFirst
            redBall = Entities.CreateSnowball(sim, {
                x = startX - 0.9, y = startY + 0.15, vx = 10, vy = 0,
                owner = owner, chargeTime = 1.0, ratio = 0.6,
            })
            redBall.body.gravityScale = 0
            redBall.armTimer = 0
            redBall.shape.maskBits = Settings.Group.World + Settings.EnemyPlayerGroup(Settings.Camp.Red)
            P("redBall x=%.2f y=%.2f mask=%d owner=%s", redBall.node.position2D.x, redBall.node.position2D.y,
                redBall.shape.maskBits, tostring(owner.id))
            phase, phaseTimer = "wait_red", 0
            return
        end
        if phaseTimer > 4.0 then
            Check("blue_ball_hits_enemy", false, "timeout no HitPlayer; ballX=" .. tostring(blueBall and blueBall.node and blueBall.node.position2D.x))
            Check("blue_ball_no_friendly_fire", false, "timeout")
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end

    if phase == "wait_red" then
        local hits = HitEvents()
        if #hits > 0 then
            local h = hits[1]
            Check("enemy_ball_hits_me", h.targetId == me.id and h.camp == Settings.Camp.Blue,
                string.format("target=%s camp=%s me=%d", tostring(h.targetId), tostring(h.camp), me.id))
            Check("me_stunned", me.isStunned == true, "stunned=" .. tostring(me.isStunned))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        elseif phaseTimer > 3.0 then
            Check("enemy_ball_hits_me", false, "timeout; ballX=" .. tostring(redBall and redBall.node and redBall.node.position2D.x))
            Check("me_stunned", me.isStunned == true, "timeout")
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
    end
end

P("entry loaded")
