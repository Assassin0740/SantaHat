-- ============================================================================
-- validate_settings.lua — 主界面独立“设置”面板验证（商店/设置/退出各自独立入口）
-- 覆盖：设置面板可独立打开/关闭 → 背景音乐开关走真实回调写 Profile → 静默验证模式
-- 终态停留在设置面板，供截图核对样式。
-- ============================================================================

local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Sfx = require("core.Sfx")
local Menu = require("ui.Menu")

Profile.Reload()
Profile.SetTutorialSeen(true)
Profile.SetMusicOn(false)

Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local done = false
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[SETTINGS] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

print("[SETTINGS] entry loaded")

Standalone.onTick = function(dt)
    t = t + dt
    if not done and t > 0.5 then
        done = true
        Menu.HideHelp()
        Check("settings_closed_initially", Menu.IsSettingsVisible() == false)
        Check("exit_closed_initially", Menu.IsExitConfirmVisible() == false)
        Check("silent_validation_mode", Sfx.IsSilentMode() == true)

        Menu.ShowSettings()
        Check("settings_opens", Menu.IsSettingsVisible() == true and sim.state == sim.STATE.Selecting)
        Menu.SetMusicOn(true)
        Check("music_toggle_on", Menu.GetMusicOn() == true and Sfx.IsMusicEnabled() == true
            and Profile.Get().musicOn == true,
            string.format("menu=%s sfx=%s profile=%s", tostring(Menu.GetMusicOn()),
                tostring(Sfx.IsMusicEnabled()), tostring(Profile.Get().musicOn)))
        Menu.SetMusicOn(false)
        Check("music_toggle_off", Menu.GetMusicOn() == false and Sfx.IsMusicEnabled() == false
            and Profile.Get().musicOn == false)
        Menu.HideSettings()
        Check("settings_hides", Menu.IsSettingsVisible() == false)

        -- 退出按钮只弹确认面板，不直接退出；取消可关闭
        Menu.ShowExitConfirm()
        Check("exit_confirm_opens", Menu.IsExitConfirmVisible() == true)
        Menu.HideExitConfirm()
        Check("exit_confirm_cancels", Menu.IsExitConfirmVisible() == false)

        -- 终态停留设置面板供截图
        Menu.ShowSettings()
        Check("settings_reopen", Menu.IsSettingsVisible() == true)
        print(string.format("[SETTINGS] RESULT pass=%d fail=%d", pass, fail))
    end
end
