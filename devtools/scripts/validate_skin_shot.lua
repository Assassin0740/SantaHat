-- ============================================================================
-- validate_skin_shot.lua — 装备皮肤后进入单机对局的常驻截图验证
-- 本地玩家（垃圾桶）装备“冰霜垃圾桶”后开局并停留在对局中，供目视核对换色贴图。
-- ============================================================================

local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local View = require("game.View")

Profile.Reload()
Profile.ResetProgress()
Profile.SetTutorialSeen(true)
Profile.AddCoins(60)
Profile.BuySkin("lazi_ice")
Profile.EquipSkin("lazi_ice")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
local t = 0
local started = false
local reported = false

Standalone.onTick = function(dt)
    t = t + dt
    if not started and t > 0.4 then
        started = true
        Menu.HideHelp()
        Menu.RefreshCoins()
        Standalone.StartMatch("lazi")
        print(string.format("[SKINSHOT] StartMatch char=lazi equipped=%s state=%d",
            tostring(Profile.GetEquippedSkinId("lazi")), sim.state))
    end
    if started and not reported and sim.state == sim.STATE.Playing and sim.elapsed > 1.0 then
        reported = true
        local ok, ready = pcall(function()
            return require("core.SpriteCache").IsReady("image/character/Lazi_Ice.png")
        end)
        print(string.format("[SKINSHOT] PLAYING elapsed=%.2f localId=%s viewerId=%s char=%s equipped=%s atlasReady=%s",
            sim.elapsed, tostring(me.id), tostring(View.localPlayerId), tostring(me.charId),
            tostring(Profile.GetEquippedSkinId("lazi")), tostring(ok and ready or "err")))
    end
end

print("[SKINSHOT] entry loaded")
