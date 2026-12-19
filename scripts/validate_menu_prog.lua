-- validate_menu_prog.lua — 主界面排位按钮 / 等级徽章目视与状态验证
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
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
Check("mode_tag_ranked", type(hs.modeTag) == "string" and hs.modeTag:find("排位") ~= nil, tostring(hs.modeTag))
Check("start_text_ranked", hs.startText == "开始排位", tostring(hs.startText))
Check("dock_has_rank", hs.dockCount >= 5, "dockCount=" .. tostring(hs.dockCount))
Check("level_badge", Profile.GetLevel() == 1, "lvl=" .. Profile.GetLevel())
Menu.SetMode("solo")
print(string.format("[MENUP] RESULT pass=%d fail=%d", pass, fail))
