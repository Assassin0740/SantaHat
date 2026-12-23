-- temp screenshot helper: BP select
local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
Profile.Reload(); Profile.SetTutorialSeen(true)
Standalone.Start()
local t, entered = 0, false
Standalone.onTick = function(dt)
    t = t + dt
    if t > 0.25 then
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        if Menu.HideSplash then Menu.HideSplash(true) end
    end
    if t > 0.8 and not entered then
        entered = true
        Menu.ClickStart()
        Menu.SetBPPicks({ "leizi", "taozi", "leizi", "lazi", "lazi", "qiezi" })
    end
end
