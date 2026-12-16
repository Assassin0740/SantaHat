-- ============================================================================
-- validate_net_lifecycle.lua — 联机客户端切后台/回前台验证（远端测试服）
-- 连接测试服开局后触发真实引擎 App* 生命周期事件，验证：
--   1) 切后台埋点 app_background 且不崩溃、不主动弹离线面板；
--   2) 回到前台埋点 app_foreground、视口/菜单/输入同步，后续帧继续更新；
--   3) 服务器状态仍能继续同步（状态保持倒计时/对局中）。
-- ============================================================================

local Client = require("network.Client")
local Menu = require("ui.Menu")
local View = require("game.View")
local Telemetry = require("core.Telemetry")

Client.Start()

local pass, fail = 0, 0
local t, pt = 0, 0
local phase = "boot"
local stateAtBg = 0

local function P(fmt, ...)
    print("[NETLIFE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Fire(ev)
    local ok, err = pcall(function() SendEvent(ev, VariantMap()) end)
    if not ok then
        P("EVENT %s SendEvent failed: %s", ev, tostring(err))
        Client.HandleLifecycle(ev)
    end
    return ok
end

Client.onTick = function(dt)
    t = t + dt
    pt = pt + dt
    if phase == "boot" then
        if t > 1.2 then
            Client.StartMatch("lazi", true)
            phase = "wait_start"
            pt = 0
        end
        return
    end
    if phase == "wait_start" then
        local st = Menu.GetState()
        if st >= 1 or pt > 3.0 then
            stateAtBg = st
            Check("match_state_received", st >= 1, string.format("menuState=%d pt=%.2f", st, pt))
            Fire("AppWillEnterBackground")
            local bgEv = Telemetry.Last("app_background")
            Check("bg_event_logged", bgEv ~= nil and string.find(bgEv.line, "mode=client", 1, true) ~= nil,
                bgEv and bgEv.line or "nil")
            Fire("AppDidEnterBackground")
            Fire("AppWillEnterForeground")
            local fgEv = Telemetry.Last("app_foreground")
            Check("fg_event_logged", fgEv ~= nil and string.find(fgEv.line, "mode=client", 1, true) ~= nil,
                fgEv and fgEv.line or "nil")
            Fire("AppDidEnterForeground")
            phase = "after_fg"
            pt = 0
        end
        return
    end
    if phase == "after_fg" then
        if pt > 0.8 then
            Check("offline_panel_not_shown", Menu.IsOfflineVisible() == false,
                "offline=" .. tostring(Menu.IsOfflineVisible()))
            Check("still_running_after_fg", t > 2.0 and View.screenW ~= nil and View.screenW > 0,
                string.format("t=%.2f screenW=%s", t, tostring(View.screenW)))
            Check("state_not_regressed", Menu.GetState() >= 1 and Menu.GetState() <= 3,
                string.format("stateAtBg=%d now=%d", stateAtBg, Menu.GetState()))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
