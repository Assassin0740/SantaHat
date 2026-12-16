-- ============================================================================
-- validate_net_match.lua — 联机匹配队列端到端验证（跑在远端测试服构建上）
-- 覆盖：点击开始 → 进入匹配中面板且 30 秒计时走动 → 重复请求不重置计时
--       → 取消匹配关闭队列 → 再次入队等待 30 秒超时由服务器 AI 补满并自动开局
--       → 进入对局（State 2）且离线面板未误弹。
-- 注意：预览运行时以固定 1/60 游戏步长高速推进帧（约 190fps），累积的 dt
-- 比真实时间快约 3 倍；而远程服务端按真实帧时间计时，所以等待 30 秒超时
-- 必须用系统时钟（os.time）判断，不能用 onTick 累积的 dt。
-- ============================================================================

local Client = require("network.Client")
local Menu = require("ui.Menu")
local Telemetry = require("core.Telemetry")
local Settings = require("config.Settings")

Client.Start()

local pass, fail = 0, 0
local t, pt = 0, 0
local phase = "boot"
local queueStartWall = 0
local phaseWall = 0
local waitAtReq2 = 0
local queueChecked = false

local function Wall()
    if os and os.time then return os.time() end
    return math.floor(os.clock())
end

local function P(fmt, ...)
    print("[NETMATCH] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Enter(next)
    phase = next
    phaseWall = Wall()
    pt = 0
end

Client.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "boot" then
        if t > 1.2 then
            -- 非立即开局：进入 30 秒匹配队列
            Client.StartMatch("lazi")
            queueStartWall = Wall()
            Enter("queue")
        end
        return
    end

    if phase == "queue" then
        local mm = Menu.GetMatchmaking()
        if not queueChecked and ((Menu.IsMatchmakingVisible() and mm ~= nil) or pt > 6.0) then
            queueChecked = true
            local status = Client.matchStatus
            local mmNow = Menu.GetMatchmaking()
            Check("queue_panel_shown", Menu.IsMatchmakingVisible() == true,
                "visible=" .. tostring(Menu.IsMatchmakingVisible()))
            Check("queue_status_fields", status ~= nil and status.active == true and status.me == 1
                and status.requested >= 1 and status.humans >= 1
                and math.abs(status.timeout - Settings.Matchmaking.Timeout) < 0.01,
                status and string.format("active=%s me=%d requested=%d humans=%d timeout=%.1f",
                    tostring(status.active), status.me, status.requested, status.humans, status.timeout) or "nil")
            waitAtReq2 = mmNow and mmNow.waitLeft or 0
            Client.StartMatch("leizi")
            phaseWall = Wall()
            phase = "wait_tick"
        end
        return
    end

    -- 首检延后 2 秒（真实时间）确认服务器在广播推进中的等待秒数
    if phase == "wait_tick" then
        if Wall() - phaseWall >= 2 then
            local mm = Menu.GetMatchmaking()
            local w = mm and mm.waitLeft or -1
            Check("queue_timer_ticking", w < waitAtReq2 - 1.0 and w >= 0,
                string.format("waitLeft before=%.2f after=%.2f (2s wall)", waitAtReq2, w))
            waitAtReq2 = w
            Client.StartMatch("leizi")   -- 重复请求（换角色）
            phaseWall = Wall()
            phase = "duplicate"
        end
        return
    end

    if phase == "duplicate" then
        if Wall() - phaseWall >= 2 then
            local mm = Menu.GetMatchmaking()
            local w = mm and mm.waitLeft or -1
            Check("duplicate_no_timer_reset", w < waitAtReq2 - 1.0 and w >= 0,
                string.format("before=%.2f after=%.2f (2s wall)", waitAtReq2, w))
            Client.CancelMatch()
            Enter("cancelled")
        end
        return
    end

    if phase == "cancelled" then
        local hidden = not Menu.IsMatchmakingVisible()
        if hidden or (Wall() - phaseWall >= 4) then
            local st = Client.matchStatus
            Check("cancel_hides_panel", Menu.IsMatchmakingVisible() == false,
                "visible=" .. tostring(Menu.IsMatchmakingVisible()))
            Check("cancel_status_inactive", st ~= nil and st.active == false and st.me == 0,
                st and string.format("active=%s me=%s requested=%d", tostring(st.active),
                    tostring(st.me), st.requested or -1) or "nil")
            Check("cancel_before_match_start", Menu.GetState() == 0, "state=" .. tostring(Menu.GetState()))
            -- 重新入队，验证 30 秒（真实时间）超时后服务器自动 AI 补满开局
            queueStartWall = Wall()
            Client.StartMatch("lazi")
            Enter("wait_timeout")
        end
        return
    end

    if phase == "wait_timeout" then
        if Menu.GetState() >= 1 then
            local waited = Wall() - queueStartWall
            Check("timeout_auto_start", waited >= 25 and waited <= 45,
                string.format("waited=%ds wall (timeout=%d)", waited, Settings.Matchmaking.Timeout))
            Check("timeout_panel_hidden", Menu.IsMatchmakingVisible() == false,
                "visible=" .. tostring(Menu.IsMatchmakingVisible()))
            local ms = Telemetry.Last("match_start")
            Check("match_start_logged", ms ~= nil and string.find(ms.line, "mode=client", 1, true) ~= nil,
                ms and ms.line or "nil")
            Enter("wait_playing")
        elseif Wall() - queueStartWall > 55 then
            Check("timeout_auto_start", false,
                string.format("not started after %ds wall, state=%d", Wall() - queueStartWall, Menu.GetState()))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end

    if phase == "wait_playing" then
        if Menu.GetState() == 2 then
            Check("playing_after_timeout_start", true,
                string.format("state=2 after %ds wall", Wall() - phaseWall))
            Check("offline_not_shown", Menu.IsOfflineVisible() == false,
                "offline=" .. tostring(Menu.IsOfflineVisible()))
            local st = Client.matchStatus
            Check("queue_cleared_after_start", st ~= nil and st.active == false,
                st and ("active=" .. tostring(st.active)) or "nil")
            P("RESULT pass=%d fail=%d timeoutWait=%ds", pass, fail, Wall() - queueStartWall)
            phase = "done"
        elseif Wall() - phaseWall > 15 then
            Check("playing_after_timeout_start", false,
                string.format("state=%d after %ds wall", Menu.GetState(), Wall() - phaseWall))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
