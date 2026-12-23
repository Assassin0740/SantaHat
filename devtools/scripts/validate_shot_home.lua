-- temp screenshot helper: home
local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
Profile.Reload(); Profile.SetTutorialSeen(true)
Standalone.Start()
local t = 0
Standalone.onTick = function(dt)
    t = t + dt
    if t > 0.25 then
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        if Menu.HideSplash then Menu.HideSplash(true) end
    end
    if t > 0.7 and Menu.GetScreen() ~= "home" and not Menu.IsBPVisible() then
        Menu.BackToHome()
    end
end
