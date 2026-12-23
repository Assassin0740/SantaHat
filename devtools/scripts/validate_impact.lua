-- ============================================================================
-- validate_impact.lua — 顶撞（BodyBump）与抢帽（Steal）反馈自动化验证
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local View = require("game.View")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()
local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local events = {}
local origEmit = sim.Emit
sim.Emit = function(self, name, data)
    events[#events + 1] = { event = name, data = data or {} }
    return origEmit(self, name, data)
end

local pass, fail = 0, 0
local t, phaseTimer = 0, 0
local phase = "menu"
local enemy = nil

local function P(fmt, ...)
    print("[IMPACT] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end
local function Count(name)
    local n = 0
    for _, e in ipairs(events) do if e.event == name then n = n + 1 end end
    return n
end
local function Last(name)
    for i = #events, 1, -1 do
        if events[i].event == name then return events[i].data end
    end
    return nil
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt
    if phase == "menu" then
        if t > 0.5 then
            pcall(function() Profile.SetTutorialSeen(true) end)
            pcall(function() Menu.HideHelp() end)
            Standalone.StartMatch("lazi")
            -- StartMatch 会 RebuildRoster() 重建全部玩家节点，开局前抓的 me 已失效，
            -- 必须重新取引擎侧的本地玩家，否则 me.node 是已销毁节点（invalid 'self'）。
            me = Standalone.GetLocalPlayer()
            sim = Standalone.GetSim()
            phase = "count"
            phaseTimer = 0
        end
        return
    end
    if phase == "count" then
        if sim.state == sim.STATE.Playing then
            sim.bots = {}
            for _, p in pairs(Entities.Players) do
                if p.camp ~= me.camp then enemy = p break end
            end
            if enemy ~= nil then
                local mp = me.node.position2D
                me.node:SetPosition2D(mp.x, mp.y)
                enemy.node:SetPosition2D(mp.x + 1.1, mp.y)
                me.body.linearVelocity = Vector2(3, 0)
                enemy.body.linearVelocity = Vector2(-3, 0)
                P("DIAG count hp=%s down=%s invuln=%s state=%s",
                    tostring(me.hp), tostring(me.isDown), tostring(me.invulnTimer), tostring(sim.state))
            end
            phase = "verify"
            phaseTimer = 0
        end
        return
    end
    if phase == "verify" then
        if enemy == nil then
            Check("enemy_present", false, "no enemy player")
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
            return
        end
        sim:OnBeginContact(nil, nil, me.node, enemy.node)
        Check("body_bump_event", Count("BodyBump") == 1,
            string.format("bump=%d", Count("BodyBump")))
        local b1 = Last("BodyBump")
        Check("body_bump_payload", b1 ~= nil and b1.playerId == me.id and b1.targetId == enemy.id
            and b1.camp == enemy.camp,
            string.format("p=%s q=%s camp=%s", tostring(b1 and b1.playerId),
                tostring(b1 and b1.targetId), tostring(b1 and b1.camp)))

        sim:OnBeginContact(nil, nil, me.node, enemy.node)
        Check("body_bump_cooldown", Count("BodyBump") == 1,
            string.format("bump=%d (expect 1)", Count("BodyBump")))
        local bumpKey = me.id < enemy.id and (me.id .. ":" .. enemy.id) or (enemy.id .. ":" .. me.id)
        Check("bump_cooldown_recorded", sim.bumpCooldowns[bumpKey] ~= nil
            and sim.time < sim.bumpCooldowns[bumpKey],
            "cd=" .. tostring(sim.bumpCooldowns[bumpKey]))

        me.profile = Settings.GetCharacter("lazi")
        enemy.profile = Settings.GetCharacter("lazi")
        sim.bumpCooldowns = {}
        me.wornHats = {}
        for _ = 1, 5 do
            local h = Entities.CreateHat(sim, me.node.position2D.x, me.node.position2D.y, Settings.Camp.Middle)
            Entities.PickUpHat(sim, me, h)
        end
        me.body.linearVelocity = Vector2(3, 0)
        enemy.body.linearVelocity = Vector2(-3, 0)
        sim:OnPlayerBump(me, enemy)
        local vMe = math.abs(me.body.linearVelocity.x)
        local vEn = math.abs(enemy.body.linearVelocity.x)
        Check("heavy_carry_stable", vMe < vEn,
            string.format("me=%.2f enemy=%.2f hats=%d", vMe, vEn, #me.wornHats))

        local eCamp = enemy.camp
        local hatEnemy = Entities.CreateHat(sim,
            me.node.position2D.x + 0.3, me.node.position2D.y, eCamp)
        local stealBefore = Count("Steal")
        Entities.PickUpHat(sim, me, hatEnemy)
        Check("steal_event_on_enemy_hat", Count("Steal") == stealBefore + 1,
            string.format("steal=%d", Count("Steal")))
        pcall(function() View.OnEvent(Last("Steal")) end)
        Check("steal_shake", View.shake > 0, string.format("shake=%.3f", View.shake))
        local hatNeutral = Entities.CreateHat(sim,
            me.node.position2D.x + 0.3, me.node.position2D.y, Settings.Camp.Middle)
        local stealMid = Count("Steal")
        Entities.PickUpHat(sim, me, hatNeutral)
        Check("neutral_pick_no_steal", Count("Steal") == stealMid,
            string.format("steal=%d (expect %d)", Count("Steal"), stealMid))

        -- ------------------------------------------------------------------
        -- 雪球命中扣血 / 倒地 / 复活倒计时 / 复活短暂无敌（直调 Sim/Entities）
        -- ------------------------------------------------------------------
        local hpFull = Settings.Health.MaxHP
        P("DIAG before-health hp=%s down=%s invuln=%s respawn=%s wornHats=%d",
            tostring(me.hp), tostring(me.isDown), tostring(me.invulnTimer),
            tostring(me.respawnTimer), #(me.wornHats or {}))
        Check("hp_full_on_spawn", me.hp == hpFull, "hp=" .. tostring(me.hp))

        local function freshBall(owner)
            return {
                ownerId = owner.id, ownerCamp = owner.camp,
                node = me.node,
                body = { linearVelocity = Vector2(0, 0) },
                chargeTime = Settings.Snowball.MaxChargeTime,
                ratio = 1.0, hasHit = false,
            }
        end

        -- 第一发满蓄力：按 DamageMax 扣血，但不倒地
        local dmgMax = Entities.DamageAmount(1.0)
        local ball1 = freshBall(enemy)
        sim:OnSnowballContact(ball1, me.node)
        Check("snowball_damage_hp", me.hp == hpFull - dmgMax,
            "hp=" .. tostring(me.hp) .. " dmg=" .. tostring(dmgMax))
        Check("not_down_after_first_hit", me.isDown == false,
            "down=" .. tostring(me.isDown))

        -- 受击后不再有无敌帧：紧接着再砸一球也要正常扣血（被击中时仍有碰撞体积/命中判定）
        local ballInvuln = freshBall(enemy)
        sim:OnSnowballContact(ballInvuln, me.node)
        Check("hit_after_hit_registers", me.hp == hpFull - dmgMax * 2,
            "hp=" .. tostring(me.hp))

        -- 排空后连续命中直到血量归零（满蓄力 5 下倒地）：进入复活倒计时
        -- 上面 ball1 与 ballInvuln 两发都已造成伤害（hpFull-2），这里从 2 开始累计
        local hitsToDown = 2
        local guard = 0
        while me.hp > 0 and guard < 20 do
            guard = guard + 1
            me.invulnTimer = 0
            sim:OnSnowballContact(freshBall(enemy), me.node)
            hitsToDown = hitsToDown + 1
        end
        Check("down_on_zero_hp", me.isDown == true, "down=" .. tostring(me.isDown))
        Check("full_charge_hits_to_down",
            hitsToDown == math.ceil(hpFull / math.max(1, dmgMax)) and hitsToDown == 5,
            string.format("hits=%d maxHp=%d dmg=%d", hitsToDown, hpFull, dmgMax))
        Check("respawn_timer_set", me.respawnTimer > 0
            and math.abs(me.respawnTimer - Settings.Health.RespawnDelay) < 1e-6,
            "respawnTimer=" .. tostring(me.respawnTimer))
        Check("hp_zero_on_down", me.hp == 0, "hp=" .. tostring(me.hp))

        -- 倒计时走一半：仍倒地，复活计时未结束
        sim:UpdatePlayer(me, Settings.Health.RespawnDelay * 0.5)
        Check("still_down_mid_respawn", me.isDown == true and me.respawnTimer > 0,
            "down=" .. tostring(me.isDown) .. " timer=" .. tostring(me.respawnTimer))

        -- 走完倒计时：起身、回满血、落短暂无敌帧
        sim:UpdatePlayer(me, Settings.Health.RespawnDelay * 0.5 + 0.05)
        Check("respawn_alive", me.isDown == false, "down=" .. tostring(me.isDown))
        Check("respawn_full_hp", me.hp == hpFull, "hp=" .. tostring(me.hp))
        Check("respawn_invuln_set", me.invulnTimer > 0
            and me.respawnInvuln == Settings.Health.RespawnInvuln,
            "invuln=" .. tostring(me.invulnTimer) .. " respawnInvuln=" .. tostring(me.respawnInvuln))

        Check("hit_stop_constant", Settings.Hit.HitStopDuration == 0.06,
            tostring(Settings.Hit.HitStopDuration))
        Check("shake_constant", Settings.Hit.ShakeAmplitude == 0.22,
            tostring(Settings.Hit.ShakeAmplitude))
        Check("knockback_constant", Settings.Hit.Knockback == 5.5,
            tostring(Settings.Hit.Knockback))
        Check("knockup_constant", Settings.Hit.KnockbackUp == 3.2,
            tostring(Settings.Hit.KnockbackUp))
        Check("impact_params_present", Settings.Impact ~= nil and Settings.Impact.Cooldown > 0
            and Settings.Impact.MinRelativeSpeed > 0 and Settings.Impact.Knockback > 0,
            "Impact section loaded")

        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "done"
        return
    end
end

P("entry loaded")
