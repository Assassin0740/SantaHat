-- temp screenshot helper: in-game
local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
Profile.Reload(); Profile.SetTutorialSeen(true)
Standalone.Start()
local t, phase = 0, 0
Standalone.onTick = function(dt)
    t = t + dt
    if t > 0.25 then
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        if Menu.HideSplash then Menu.HideSplash(true) end
    end
    if t > 0.8 and phase == 0 then
        phase = 1
        Menu.ClickStart()
    end
    if t > 1.2 and phase == 1 then
        phase = 2
        Menu.ClickStart()
    end
end
