-- ============================================================================
-- validate_hurt_fx.lua — 本地玩家受击屏幕反馈（红边 / 白闪 / 震屏分级 / 残血心跳）验证
-- 覆盖：远处 AI 互殴 → 无红边、不整屏白闪、震屏较弱；
--       本地出手命中 → 轻白闪、无红边；本地被打 → 红边峰值/时长按蓄力比公式、白闪、震屏；
--       强红边衰减中不被弱命中覆盖；本地倒地 → 红边拉满；本地复活 → 清空红边；
--       真实 Update 帧衰减（先减剩余时间，到 0 清峰值）；配置数值合理性。
-- 末尾保持「1 血 + 强红边」姿态供截图核对屏幕边缘红光。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local View = require("game.View")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local passCount, failCount = 0, 0
local function P(fmt, ...)
    print("[HURT] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then passCount = passCount + 1 else failCount = failCount + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function ResetFx()
    View.hurtPeak, View.hurtTime, View.hurtDur = 0, 0, 0
    View.flash = 0
    View.shake = 0
    View.shakeTime = 0
end

local t, tick = 0, 0
local phase = "menu"
local phaseTimer = 0
local b1, b2 = nil, nil
local decay0 = 0

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > 0.6 then
            Input.override = nil
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            -- StartMatch 重建席位：刷新本地玩家引用，清掉 AI 并禁用其他玩家物理体
            me = Standalone.GetLocalPlayer()
            sim = Standalone.GetSim()
            sim.bots = {}
            for id, p in pairs(Entities.Players) do
                if id ~= me.id and p.body ~= nil then
                    pcall(function() p.body:SetEnabled(false) end)
                end
            end
            phase = "wait_play"
            phaseTimer = 0
        end
        return
    end

    if phase == "wait_play" then
        if sim.state == sim.STATE.Playing then
            phase = "test"
            phaseTimer = 0
        end
        return
    end

    if phase == "test" then
        if phaseTimer < 0.05 then return end
        local HF = Settings.Hurt
        local bots = {}
        for id, p in pairs(Entities.Players) do
            if id ~= me.id then bots[#bots + 1] = p end
        end
        b1, b2 = bots[1], bots[2]
        Check("setup_local_and_bots", me ~= nil and b1 ~= nil and b2 ~= nil and View.localPlayerId == me.id,
            string.format("local=%s viewer=%s bots=%d",
                tostring(me and me.id), tostring(View.localPlayerId), #bots))
        if b1 == nil or b2 == nil then
            P("RESULT pass=%d fail=%d", passCount, failCount)
            phase = "done"
            return
        end

        -- 1) 配置合理性
        Check("config_hurt_sane",
            HF.NormalPeakBase > 0 and HF.NormalPeakBase + HF.NormalPeakPower <= 1
            and HF.DownPeak >= HF.NormalPeakBase + HF.NormalPeakPower
            and HF.DownDur > HF.NormalDurBase and HF.LowHp >= 1 and HF.LowPulseHz > 0,
            string.format("peak=%.2f+%.2f down=%.2f/%.2fs lowHp=%d hz=%.1f",
                HF.NormalPeakBase, HF.NormalPeakPower, HF.DownPeak, HF.DownDur, HF.LowHp, HF.LowPulseHz))

        -- 2) 远处 AI 互殴：无红边、无整屏白闪、只有较轻震屏
        ResetFx()
        View.OnEvent({ event = "HitPlayer", x = 0, y = 1, targetId = b1.id, playerId = b2.id,
            dropped = 0, camp = b1.camp, power = 0.5 })
        Check("remote_no_hurt", View.hurtPeak == 0 and View.hurtTime == 0,
            string.format("peak=%.2f time=%.2f", View.hurtPeak, View.hurtTime))
        Check("remote_no_flash", View.flash == 0, string.format("flash=%.3f", View.flash))
        Check("remote_small_shake",
            View.shake > 0 and View.shake <= Settings.Hit.ShakeAmplitude * 0.5,
            string.format("shake=%.3f amp=%.3f", View.shake, Settings.Hit.ShakeAmplitude))

        -- 3) 本地出手命中别人：轻白闪、轻震屏、无自己的红边
        ResetFx()
        View.OnEvent({ event = "HitPlayer", x = 0, y = 1, targetId = b1.id, playerId = me.id,
            dropped = 0, camp = b1.camp, power = 0.5 })
        local atkFlash, atkShake = View.flash, View.shake
        Check("attacker_no_hurt", View.hurtPeak == 0, string.format("peak=%.2f", View.hurtPeak))
        Check("attacker_light_flash", atkFlash > 0 and atkFlash < HF.VictimFlashBase,
            string.format("flash=%.3f victimBase=%.2f", atkFlash, HF.VictimFlashBase))
        Check("attacker_shake_above_remote", atkShake > Settings.Hit.ShakeAmplitude * 0.5,
            string.format("shake=%.3f", atkShake))

        -- 4) 本地被打（弱蓄力）：红边峰值/时长符合公式、白闪、震屏到位
        ResetFx()
        View.OnEvent({ event = "HitPlayer", x = 0, y = 1, targetId = me.id, playerId = b1.id,
            dropped = 0, camp = me.camp, power = 0.0 })
        local weakPeak, weakDur = View.hurtPeak, View.hurtDur
        local vicFlash, vicShake = View.flash, View.shake
        Check("victim_weak_peak_formula",
            math.abs(weakPeak - (HF.NormalPeakBase + HF.NormalPeakPower * 0.0)) < 1e-6,
            string.format("peak=%.3f expect=%.3f", weakPeak, HF.NormalPeakBase))
        Check("victim_weak_dur_formula",
            math.abs(weakDur - (HF.NormalDurBase + HF.NormalDurPower * 0.0)) < 1e-6
            and math.abs(View.hurtTime - weakDur) < 1e-6,
            string.format("dur=%.3f time=%.3f", weakDur, View.hurtTime))
        Check("victim_flash_strong", vicFlash >= HF.VictimFlashBase - 1e-6,
            string.format("flash=%.3f base=%.2f", vicFlash, HF.VictimFlashBase))
        Check("victim_shake_strongest", vicShake > atkShake and vicShake > Settings.Hit.ShakeAmplitude * 0.6,
            string.format("victim=%.3f attacker=%.3f", vicShake, atkShake))

        -- 5) 满蓄力命中：峰值与时长随蓄力比增大
        ResetFx()
        View.OnEvent({ event = "HitPlayer", x = 0, y = 1, targetId = me.id, playerId = b1.id,
            dropped = 2, camp = me.camp, power = 1.0 })
        local strongPeak, strongDur = View.hurtPeak, View.hurtDur
        Check("victim_scales_with_power", strongPeak > weakPeak and strongDur > weakDur,
            string.format("weak=%.2f/%.2f strong=%.2f/%.2f", weakPeak, weakDur, strongPeak, strongDur))

        -- 6) 强红边衰减途中，弱命中不覆盖（不削峰）
        View.hurtTime = View.hurtDur * 0.8
        local peakBefore = View.hurtPeak
        View.AddHurt(0.30, 0.5)
        Check("weak_hit_keeps_strong", View.hurtPeak == peakBefore,
            string.format("peak=%.2f before=%.2f", View.hurtPeak, peakBefore))
        -- 强红边快衰减完时，普通命中可以重新点亮
        View.hurtTime = View.hurtDur * 0.1
        View.AddHurt(0.62, 0.5)
        Check("hit_after_fade_refreshes", View.hurtPeak == 0.62 and math.abs(View.hurtDur - 0.5) < 1e-6,
            string.format("peak=%.2f dur=%.2f", View.hurtPeak, View.hurtDur))

        -- 7) 本地倒地：红边拉满 + 时长最长；别人倒地不影响自己的红边
        ResetFx()
        View.OnEvent({ event = "PlayerDown", x = 0, y = 1, playerId = me.id, camp = me.camp })
        Check("down_local_hurt_max",
            View.hurtPeak == HF.DownPeak and math.abs(View.hurtTime - HF.DownDur) < 1e-6,
            string.format("peak=%.2f time=%.2f", View.hurtPeak, View.hurtTime))
        ResetFx()
        View.OnEvent({ event = "PlayerDown", x = 0, y = 1, playerId = b1.id, camp = b1.camp })
        Check("down_remote_no_hurt", View.hurtPeak == 0, string.format("peak=%.2f", View.hurtPeak))

        -- 8) 本地复活：清空红边
        View.AddHurt(HF.DownPeak, HF.DownDur)
        View.OnEvent({ event = "PlayerRespawn", x = 0, y = 1, playerId = me.id, camp = me.camp })
        Check("respawn_clears_hurt",
            View.hurtPeak == 0 and View.hurtTime == 0 and View.hurtDur == 0,
            string.format("peak=%.2f time=%.2f", View.hurtPeak, View.hurtTime))

        -- 进入衰减阶段：挂一个 0.5 秒红边，由真实 View.Update 帧推进
        ResetFx()
        View.AddHurt(1.0, 0.5)
        decay0 = View.hurtTime
        phase = "decay"
        phaseTimer = 0
        return
    end

    if phase == "decay" then
        if phaseTimer >= 0.15 then
            Check("decay_partial",
                View.hurtTime > 0 and View.hurtTime < decay0 - 0.05 and View.hurtPeak == 1.0,
                string.format("time=%.3f peak=%.2f", View.hurtTime, View.hurtPeak))
            phase = "decay_end"
            phaseTimer = 0
        end
        return
    end

    if phase == "decay_end" then
        if phaseTimer >= 0.55 then
            Check("decay_finished", View.hurtTime == 0 and View.hurtPeak == 0,
                string.format("time=%.3f peak=%.2f", View.hurtTime, View.hurtPeak))
            P("RESULT pass=%d fail=%d", passCount, failCount)
            phase = "pose"
            phaseTimer = 0
        end
        return
    end

    if phase == "pose" then
        -- 供截图核对：本地玩家 1 血（残血心跳红边）+ 反复触发强受击红边
        me.hp = 1
        View.AddHurt(0.9, 0.6)
        return
    end
end

P("entry loaded")
