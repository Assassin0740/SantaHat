-- ============================================================================
-- validate_lowfps.lua — 帧步长钳制 / 切后台恢复 / 低帧率注入验证
-- 在 onTick 中替换 Standalone.Update 的下一帧时间步长，模拟：
--   1) 切后台恢复 9.5 秒大 TimeStep   2) 连续低帧率 0.25 秒/帧
--   3) 异常负数 / NaN TimeStep
-- 断言：对局时间每次单帧最多推进 Util.MAX_DT，不会被一帧跳完，状态保持对局中。
-- ============================================================================

local Standalone = require("network.Standalone")
local Util = require("core.Util")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
local pass, fail = 0, 0
local t = 0
local phase = "unit"
local pt = 0
local mode = nil
local rec = nil
local rec2 = nil
local rec3 = nil

local function P(fmt, ...)
    print("[LOWFPS] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Snap()
    local p = me.node.position2D
    return { left = sim.timeLeft, elapsed = sim.elapsed, x = p.x, y = p.y, state = sim.state }
end

local origUpdate = Standalone.Update
Standalone.Update = function(dt)
    if mode == "hitch" then
        mode = nil
        local before = Snap()
        origUpdate(9.5)
        rec = { before = before, after = Snap() }
        return
    end
    if mode == "lowfps" then
        mode = nil
        local before = Snap()
        for _ = 1, 8 do origUpdate(0.25) end
        rec2 = { before = before, after = Snap() }
        return
    end
    if mode == "neg" then
        mode = nil
        local before = Snap()
        origUpdate(-1)
        origUpdate(0 / 0)
        rec3 = { before = before, after = Snap() }
        return
    end
    origUpdate(dt)
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "unit" then
        if t > 0.35 then
            local eps = 1e-9
            Check("clamp_normal", math.abs(Util.ClampDt(1 / 60) - 1 / 60) < eps,
                string.format("v=%.5f", Util.ClampDt(1 / 60)))
            Check("clamp_max", Util.ClampDt(9.5) == Util.MAX_DT and Util.ClampDt(0.25) == Util.MAX_DT,
                string.format("9.5->%.2f 0.25->%.2f", Util.ClampDt(9.5), Util.ClampDt(0.25)))
            Check("clamp_bad", Util.ClampDt(-1) == 0 and Util.ClampDt(nil) == 0
                and Util.ClampDt(0 / 0) == 0,
                string.format("neg=%.2f nil=%.2f nan=%.2f", Util.ClampDt(-1),
                    Util.ClampDt(nil), Util.ClampDt(0 / 0)))
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            phase = "wait_play"
            pt = 0
        end
        return
    end

    if phase == "wait_play" then
        if sim.state == sim.STATE.Playing then
            phase = "settle"
            pt = 0
        end
        return
    end

    if phase == "settle" then
        if pt > 0.35 then
            mode = "hitch"
            phase = "wait_hitch"
        end
        return
    end

    if phase == "wait_hitch" then
        if rec ~= nil then
            local dLeft = rec.before.left - rec.after.left
            local dElapsed = rec.after.elapsed - rec.before.elapsed
            local dx = math.abs(rec.after.x - rec.before.x)
            P("HITCH beforeLeft=%.2f dLeft=%.3f dElapsed=%.3f dx=%.3f state=%d",
                rec.before.left, dLeft, dElapsed, dx, rec.after.state)
            Check("hitch_time_capped", dLeft > 0 and dLeft <= Util.MAX_DT + 0.005
                and rec.after.state == sim.STATE.Playing and rec.after.left > 0,
                string.format("dLeft=%.3f state=%d left=%.2f", dLeft, rec.after.state, rec.after.left))
            Check("hitch_elapsed_capped", dElapsed <= Util.MAX_DT + 0.005 and dElapsed > 0,
                string.format("dElapsed=%.3f", dElapsed))
            Check("hitch_no_teleport", dx <= 1.5, string.format("dx=%.3f", dx))
            mode = "lowfps"
            phase = "wait_lowfps"
        end
        return
    end

    if phase == "wait_lowfps" then
        if rec2 ~= nil then
            local dLeft = rec2.before.left - rec2.after.left
            local dElapsed = rec2.after.elapsed - rec2.before.elapsed
            P("LOWFPS 8x0.25s dLeft=%.3f dElapsed=%.3f state=%d", dLeft, dElapsed, rec2.after.state)
            -- 8 帧 × 0.25s 被逐帧截到 0.1s → 最多推进 0.8s；未截断会是 2.0s
            Check("lowfps_elapsed_capped", dElapsed <= 8 * Util.MAX_DT + 0.01
                and dElapsed > 0.7 and dLeft <= 8 * Util.MAX_DT + 0.01,
                string.format("dElapsed=%.3f dLeft=%.3f (raw would be 2.0)", dElapsed, dLeft))
            Check("lowfps_state_playing", rec2.after.state == sim.STATE.Playing
                and rec2.after.left > 80, string.format("state=%d left=%.2f",
                    rec2.after.state, rec2.after.left))
            mode = "neg"
            phase = "wait_neg"
        end
        return
    end

    if phase == "wait_neg" then
        if rec3 ~= nil then
            local dLeft = rec3.before.left - rec3.after.left
            local dElapsed = rec3.after.elapsed - rec3.before.elapsed
            P("NEG dLeft=%.4f dElapsed=%.4f state=%d", dLeft, dElapsed, rec3.after.state)
            Check("bad_dt_no_advance", math.abs(dLeft) < 1e-6 and math.abs(dElapsed) < 1e-6
                and rec3.after.state == sim.STATE.Playing,
                string.format("dLeft=%.4f dElapsed=%.4f", dLeft, dElapsed))
            Standalone.Update = origUpdate
            Check("recover_after_stall", sim.state == sim.STATE.Playing and sim.timeLeft > 80,
                string.format("state=%d left=%.2f", sim.state, sim.timeLeft))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
