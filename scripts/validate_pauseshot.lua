-- ============================================================================
-- validate_pauseshot.lua — 倒计时中进入暂停并保持，用于核对暂停/设置面板布局
-- ============================================================================

local Standalone = require("network.Standalone")
local Menu = require("ui.Menu")
local Input = require("core.Input")
local Profile = require("core.Profile")

Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local started = false
local checked = false
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[PAUSESHOT] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Standalone.onTick = function(dt)
    t = t + dt
    if not started and t > 0.5 then
        started = true
        Profile.SetTutorialSeen(true)
        Menu.HideHelp()
        Standalone.StartMatch("taozi")
        Standalone.SetPaused(true)
        print(string.format("[PAUSESHOT] START state=%d paused=%s menuPaused=%s",
            sim.state, tostring(Standalone.IsPaused()), tostring(Menu.IsPaused())))
    end
    if started and not checked and t > 1.2 then
        checked = true
        Check("paused_in_countdown", Standalone.IsPaused() == true and Menu.IsPaused() == true)
        Check("pause_button_hidden", Menu.GetState() == 1)
        Check("menu_volume", Menu.GetVolume() >= 0 and Menu.GetVolume() <= 100,
            "volume=" .. tostring(Menu.GetVolume()))
        print(string.format("[PAUSESHOT] RESULT pass=%d fail=%d", pass, fail))
    end
end

print("[PAUSESHOT] entry loaded")
