-- ============================================================================
-- validate_mode_shot.lua — 选角页切到“联机匹配”模式的常驻截图验证
-- 验证：难度按钮隐藏、模式按钮与开始按钮文案切换、单机入口提示显示、不溢出。
-- ============================================================================

local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Profile.SetTutorialSeen(true)
Standalone.Start()

local t = 0
local t0 = 0
local done = false

Standalone.onTick = function(dt)
    t = t + dt
    if not done and t > 0.4 then
        done = true
        t0 = t
        Profile.SetTutorialSeen(true)
        Menu.HideHelp()
        Menu.ClickStart()   -- 主界面 → BP 选角界面
        Menu.ToggleMode()   -- solo → duel（单挑 1v1）
        Menu.ToggleMode()   -- duel → online（联机匹配）
        print(string.format("[MODESHOT] mode=%s difficultyVisible=%s hintVisible=%s simState=%d",
            tostring(Menu.GetMode()), tostring(Menu.IsDifficultyVisible()),
            tostring(Menu.IsModeHintVisible()), Standalone.GetSim().state))
    end
    if done and t - t0 > 1.0 and not _G.__reported then
        _G.__reported = true
        -- 仅打点，截图停在联机匹配模式的选角页
        print(string.format("[MODESHOT] READY tick t=%.2f mode=%s", t, tostring(Menu.GetMode())))
    end
end

print("[MODESHOT] entry loaded")
