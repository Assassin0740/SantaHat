-- ============================================================================
-- validate_base_shot.lua — 基地外观常驻截图验证
-- 目的：开一局并停在 Playing，把双方基地（冰屋）拍进截图，供人工核对美术。
-- 不改存档、不改玩法，只做开局 + 隐藏教程面板。
-- ============================================================================

local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Profile.SetTutorialSeen(true)
Standalone.Start()

local t = 0
local started = false
local reported = false

Standalone.onTick = function(dt)
    t = t + dt
    if not started and t > 0.4 then
        started = true
        Profile.SetTutorialSeen(true)
        pcall(function() Menu.HideHelp() end)
        Standalone.StartMatch("lazi")
    end
    if started and not reported then
        local sim = Standalone.GetSim()
        if sim ~= nil and sim.state == sim.STATE.Playing then
            reported = true
            print(string.format("[BASESHOT] READY t=%.2f state=%d", t, sim.state))
        end
    end
end

print("[BASESHOT] entry loaded")
