-- ============================================================================
-- validate_net_mismatch.lua — 联机协议不一致兜底验证（跑在远端测试服构建上）
-- 故意把客户端协议改成错误值发开局请求：服务器应回 VersionMismatch，
-- 客户端弹出带退出按钮的阻断面板，而不是停在选角无响应。
-- ============================================================================

local Client = require("network.Client")
local Shared = require("network.Shared")
local Menu = require("ui.Menu")

Client.Start()

local t = 0
local started = false
local checked = false
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[MISMATCH] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Client.onTick = function(dt)
    t = t + dt
    if not started and t > 1.2 then
        started = true
        Shared.PROTOCOL = 999
        Client.StartMatch("lazi", true)
        print("[MISMATCH] sent start match with protocol=999 server=" .. tostring(Shared.PROTOCOL))
    elseif started and not checked then
        if Menu.IsOfflineVisible() or t > 5.0 then
            checked = true
            local msg = Menu.GetOfflineText()
            Check("offline_panel_shown", Menu.IsOfflineVisible() == true)
            Check("message_is_version", string.find(msg, "版本不一致", 1, true) ~= nil, "msg=" .. tostring(msg))
            Check("menu_still_selecting", Menu.GetState() == 0, "state=" .. tostring(Menu.GetState()))
            print(string.format("[MISMATCH] RESULT pass=%d fail=%d msg=%s", pass, fail, tostring(msg)))
        end
    end
end

print("[MISMATCH] entry loaded")
