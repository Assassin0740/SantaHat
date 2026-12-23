-- temp screenshot helper: shop
local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
Profile.Reload(); Profile.SetTutorialSeen(true)
Standalone.Start()
local t, opened = 0, false
Standalone.onTick = function(dt)
    t = t + dt
    if t > 0.25 then
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        if Menu.HideSplash then Menu.HideSplash(true) end
    end
    if t > 0.8 and not opened then
        opened = true
        Menu.ShowShop()
    end
end
