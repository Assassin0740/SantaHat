-- validate_menu_prog.lua — 主界面模式按钮高亮 / 等级徽章目视与状态验证
local Standalone = require("network.Standalone")
local Text = require("config.Text")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[MENUP] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.ResetProgress()
Profile.ResetRanked()
Menu.SetMode("ranked")
local hs = Menu.GetHomeState()
local function SelectedId(h)
    for _, b in ipairs(h.modeButtons or {}) do
        if b.selected then return b.id end
    end
    return nil
end
Check("home_ranked_selected", SelectedId(hs) == "ranked",
    string.format("selected=%s mode=%s", tostring(SelectedId(hs)), tostring(Menu.GetMode())))
Check("mode_button_ranked", Menu.ModeText() == Text.modeButtonRanked,
    string.format("modeButton=%s start=%s", tostring(Menu.ModeText()), tostring(Menu.StartText())))
Check("start_text_ranked", Menu.StartText() == Text.startRankedButton, tostring(Menu.StartText()))
Check("dock_has_rank", hs.dockCount >= 5, "dockCount=" .. tostring(hs.dockCount))
Check("level_badge", Profile.GetLevel() == 1, "lvl=" .. Profile.GetLevel())
Menu.SetMode("solo")
hs = Menu.GetHomeState()
Check("home_solo_selected_again", SelectedId(hs) == "solo",
    tostring(SelectedId(hs)))
print(string.format("[MENUP] RESULT pass=%d fail=%d", pass, fail))
