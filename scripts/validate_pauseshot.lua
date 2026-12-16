-- ============================================================================
-- validate_pauseshot.lua — 对局中进入暂停并保持，用于核对暂停/设置面板布局
-- （进入 Playing 后再暂停，避免在启动 splash 阶段冻结 scene 导致 splash 残留）
-- ============================================================================

local Standalone = require("network.Standalone")
local Menu = require("ui.Menu")
local Input = require("core.Input")
local Profile = require("core.Profile")

Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local started = false
local pausedAt = nil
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
    end
    if started and pausedAt == nil and sim.state == sim.STATE.Playing then
        -- 进入对局（splash 已结束）后暂停
        Standalone.SetPaused(true)
        pausedAt = t
        print(string.format("[PAUSESHOT] START state=%d paused=%s menuPaused=%s",
            sim.state, tostring(Standalone.IsPaused()), tostring(Menu.IsPaused())))
    end
    if pausedAt ~= nil and not checked and t > pausedAt + 0.4 then
        checked = true
        Check("paused_in_play", Standalone.IsPaused() == true and Menu.IsPaused() == true)
        Check("pause_button_hidden", Menu.IsPaused() == true
            and Menu.GetSafeAreaLayout().pauseVisible == false,
            "state=" .. tostring(Menu.GetState()) .. " visible="
            .. tostring(Menu.GetSafeAreaLayout().pauseVisible))
        Check("menu_volume", Menu.GetVolume() >= 0 and Menu.GetVolume() <= 100,
            "volume=" .. tostring(Menu.GetVolume()))
        print(string.format("[PAUSESHOT] RESULT pass=%d fail=%d", pass, fail))
    end
end

print("[PAUSESHOT] entry loaded")
