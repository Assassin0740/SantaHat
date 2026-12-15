-- ============================================================================
-- validate_menu.lua — 只停留在选角菜单，用于截图验证菜单 / 选角面板 UI
-- ============================================================================

local Standalone = require("network.Standalone")

Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local printed = false
local lastSec = -1

Standalone.onTick = function(dt)
    t = t + dt
    local sec = math.floor(t)
    if sec ~= lastSec then
        lastSec = sec
        print(string.format("[MENUCHK] t=%.1f state=%d players=%d", t, sim.state,
            (function() local n = 0; for _ in pairs(require("game.Entities").Players) do n = n + 1 end; return n end)()))
    end
    if not printed and t > 0.5 then
        printed = true
        local Menu = require("ui.Menu")
        print("[MENUCHK] menu module=" .. tostring(Menu ~= nil))
    end
end

print("[MENUCHK] entry loaded")
