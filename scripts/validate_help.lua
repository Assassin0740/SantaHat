-- ============================================================================
-- validate_help.lua — 首局玩法说明常驻页（截图核对 + 断言）
-- 先把 tutorialSeen 置 false 并落盘，再启动单机，验证首屏自动弹出说明且不被跳过。
-- ============================================================================

local Profile = require("core.Profile")
local Standalone = require("network.Standalone")
local Menu = require("ui.Menu")

Profile.SetTutorialSeen(false)

Standalone.Start()

local t = 0
local checked = false
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[HELP] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Standalone.onTick = function(dt)
    t = t + dt
    if not checked and t > 0.4 then
        checked = true
        Check("tutorial_auto_show", Menu.IsHelpVisible() == true)
        Check("menu_state_select", Menu.GetState() == 0, "state=" .. tostring(Menu.GetState()))
        local sim = Standalone.GetSim()
        Check("sim_selecting", sim ~= nil and sim.state == sim.STATE.Selecting)
    end
end

print("[HELP] entry loaded")
