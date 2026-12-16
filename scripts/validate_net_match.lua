-- ============================================================================
-- validate_net_match.lua — 联机匹配队列端到端验证（跑在远端测试服构建上）
-- 覆盖：点击开始 → 进入匹配中面板且 30 秒计时走动 → 重复请求不重置计时
--       → 取消匹配关闭队列 → 再次入队等待 30 秒超时由服务器 AI 补满并自动开局
--       → 进入对局（State 2）且离线面板未误弹。
-- ============================================================================

local Client = require("network.Client")
local Menu = require("ui.Menu")
local Telemetry = require("core.Telemetry")
local Settings = require("config.Settings")

Client.Start()

local pass, fail = 0, 0
local t, pt = 0, 0
local phase = "boot"
local queueStartT = 0
local waitAtReq2 = 0

local function P(fmt, ...)
    print("[NETMATCH] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

Client.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "boot" then
        if t > 1.2 then
            -- 非立即开局：进入 30 秒匹配队列
            Client.StartMatch("lazi")
            queueStartT = t
            phase = "queue"
            pt = 0
        end
        return
    end

    if phase == "queue" then
        local mm = Menu.GetMatchmaking()
        if Menu.IsMatchmakingVisible() and mm ~= nil or pt > 6.0 then
            local status = Client.matchStatus
            local mmNow = Menu.GetMatchmaking()
            Check("queue_panel_shown", Menu.IsMatchmakingVisible() == true, "visible=" .. tostring(Menu.IsMatchmakingVisible()))
            Check("queue_status_fields", status ~= nil and status.active == true and status.me == 1
                and status.requested >= 1 and status.humans >= 1
                and math.abs(status.timeout - Settings.Matchmaking.Timeout) < 0.01,
                status and string.format("active=%s me=%d requested=%d humans=%d timeout=%.1f",
                    tostring(status.active), status.me, status.requested, status.humans, status.timeout) or "nil")
            Check("queue_timer_ticking", mmNow ~= nil and mmNow.waitLeft < 30 and mmNow.waitLeft > 20,
                mmNow and string.format("waitLeft=%.2f requested=%d", mmNow.waitLeft, mmNow.requested) or "nil")
            waitAtReq2 = mmNow and mmNow.waitLeft or 0
            -- 队列中再次请求（换角色）：只更新角色，不得重置 30 秒计时
            Client.StartMatch("leizi")
            phase = "duplicate"
            pt = 0
        end
        return
    end

    if phase == "duplicate" then
        if pt > 1.0 then
            local mm = Menu.GetMatchmaking()
            local w = mm and mm.waitLeft or -1
            Check("duplicate_no_timer_reset", w < waitAtReq2 - 0.5 and w >= 0,
                string.format("before=%.2f after=%.2f", waitAtReq2, w))
            Client.CancelMatch()
            phase = "cancelled"
            pt = 0
        end
        return
    end

    if phase == "cancelled" then
        if (not Menu.IsMatchmakingVisible()) or pt > 3.0 then
            local st = Client.matchStatus
            Check("cancel_hides_panel", Menu.IsMatchmakingVisible() == false,
                "visible=" .. tostring(Menu.IsMatchmakingVisible()))
            Check("cancel_status_inactive", st ~= nil and st.active == false and st.me == 0,
                st and string.format("active=%s me=%s requested=%d", tostring(st.active), tostring(st.me), st.requested or -1) or "nil")
            Check("cancel_before_match_start", Menu.GetState() == 0, "state=" .. tostring(Menu.GetState()))
            -- 重新入队，验证 30 秒超时后服务器自动 AI 补满开局
            queueStartT = t
            Client.StartMatch("lazi")
            phase = "wait_timeout"
            pt = 0
        end
        return
    end

    if phase == "wait_timeout" then
        if Menu.GetState() >= 1 then
            local waited = t - queueStartT
            Check("timeout_auto_start", waited >= 28.5 and waited <= 38.0,
                string.format("waited=%.2fs (timeout=%d)", waited, Settings.Matchmaking.Timeout))
            Check("timeout_panel_hidden", Menu.IsMatchmakingVisible() == false,
                "visible=" .. tostring(Menu.IsMatchmakingVisible()))
            local ms = Telemetry.Last("match_start")
            Check("match_start_logged", ms ~= nil and string.find(ms.line, "mode=client", 1, true) ~= nil,
                ms and ms.line or "nil")
            phase = "wait_playing"
            pt = 0
        elseif pt > 45.0 then
            Check("timeout_auto_start", false,
                string.format("not started after %.1fs state=%d", pt, Menu.GetState()))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end

    if phase == "wait_playing" then
        if Menu.GetState() == 2 or pt > 12.0 then
            Check("playing_after_timeout_start", Menu.GetState() == 2,
                string.format("state=%d after=%.2fs", Menu.GetState(), pt))
            Check("offline_not_shown", Menu.IsOfflineVisible() == false,
                "offline=" .. tostring(Menu.IsOfflineVisible()))
            local st = Client.matchStatus
            Check("queue_cleared_after_start", st ~= nil and st.active == false,
                st and ("active=" .. tostring(st.active)) or "nil")
            P("RESULT pass=%d fail=%d timeoutWait=%.2fs", pass, fail, t - queueStartT)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
