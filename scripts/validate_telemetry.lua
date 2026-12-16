-- ============================================================================
-- validate_telemetry.lua — 统一埋点/日志验证（单机全流程）
-- 断言结构化 [EVENT] 事件：boot / match_start / score / game_over /
-- restart / back_to_select 与字段完整性、格式化与历史查询。
-- ============================================================================

local Standalone = require("network.Standalone")
local Telemetry = require("core.Telemetry")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local pass, fail = 0, 0
local t = 0
local phase = "unit"
local pt = 0

local function P(fmt, ...)
    print("[TELE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function HasEvent(event, key, value)
    local list = Telemetry.History()
    for i = #list, 1, -1 do
        local e = list[i]
        if e.event == event then
            if key == nil then return true end
            if e.fields and e.fields[key] == value then return true end
        end
    end
    return false
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "unit" then
        if t > 0.35 then
            local before = Telemetry.Count()
            Telemetry.Log("unit_probe", { a = "x y", b = 2, c = true })
            local added = Telemetry.Count() - before
            local probe = Telemetry.Last("unit_probe")
            Check("log_format", added == 1 and probe ~= nil
                and probe.line == "[EVENT] unit_probe a=x_y b=2 c=true",
                probe and probe.line or "nil")
            Check("boot_logged", HasEvent("boot", "mode", "solo"),
                "count=" .. tostring(Telemetry.Count()))

            -- 历史记录最多 64 条，溢出淘汰最旧
            for i = 1, 70 do Telemetry.Log("unit_fill", { i = i }) end
            local hist = Telemetry.History()
            Check("history_capped", #hist == 64 and hist[#hist].fields.i == 70
                and hist[1].event ~= "boot",
                string.format("len=%d last=%s", #hist, tostring(hist[#hist].fields.i)))

            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("qiezi")
            phase = "wait_play"
            pt = 0
        end
        return
    end

    if phase == "wait_play" then
        if sim.state == sim.STATE.Playing then
            Check("match_start_event", HasEvent("match_start", "char", "qiezi"),
                "char=qiezi mode=solo")
            -- 模拟一次蓝方得分事件（走真实事件队列与 Standalone.Update 消费路径）
            sim:Emit("Score", { camp = Settings.Camp.Blue, delta = 1 })
            phase = "after_score"
            pt = 0
        end
        return
    end

    if phase == "after_score" then
        if pt > 0.15 then
            Check("score_event", HasEvent("score", "camp", Settings.Camp.Blue)
                and HasEvent("score", "delta", 1),
                "camp=" .. tostring(Settings.Camp.Blue) .. " delta=1")
            Standalone.ForceEnd(Settings.Camp.Blue)
            phase = "after_end"
            pt = 0
        end
        return
    end

    if phase == "after_end" then
        if sim.state == sim.STATE.GameOver and pt > 0.15 then
            local go = Telemetry.Last("game_over")
            Check("game_over_event", go ~= nil and go.fields.winner == Settings.Camp.Blue
                and go.fields.reason == 1 and go.fields.blue ~= nil and go.fields.red ~= nil,
                go and go.line or "nil")
            Standalone.Restart()
            Check("restart_event", HasEvent("restart", "mode", "solo"), "mode=solo")
            -- Restart 后回到 Selecting；再次开局再返回选角验证 back_to_select
            Standalone.StartMatch("taozi")
            Standalone.BackToSelect()
            Check("back_to_select_event", HasEvent("back_to_select", "mode", "solo"),
                "mode=solo")
            Check("state_selecting", sim.state == sim.STATE.Selecting,
                "state=" .. tostring(sim.state))
            Check("count_incremented", Telemetry.Count() >= 6,
                "count=" .. tostring(Telemetry.Count()))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
