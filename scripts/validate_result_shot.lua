-- ============================================================================
-- validate_result_shot.lua — 结算面板常驻页（含金币奖励行）截图 + 断言
-- 开局后强制蓝方获胜并停留在结算面板，核对金币奖励写入与结算文案。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")

Profile.SetTutorialSeen(true)
Profile.ResetProgress()

Standalone.Start()

local sim = Standalone.GetSim()
local t, phaseT = 0, 0
local phase = "start"
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[RSHOT] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseT = phaseT + dt
    if phase == "start" then
        if t > 0.4 then
            Menu.HideHelp()
            Menu.RefreshCoins()
            Standalone.StartMatch("lazi")
            phase = "playing"
            phaseT = 0
        end
        return
    end
    if phase == "playing" then
        if sim.state == sim.STATE.Playing and sim.elapsed > 1.2 then
            Standalone.ForceEnd(Settings.Camp.Blue)
            phase = "over"
            phaseT = 0
        end
        return
    end
    if phase == "over" then
        if phaseT > 0.5 then
            local rec = Hud.record
            local r = Profile.Records()
            Check("state_gameover", sim.state == sim.STATE.GameOver and Menu.GetState() == 3,
                string.format("sim=%d menu=%d", sim.state, Menu.GetState()))
            Check("record_with_coins", rec ~= nil and rec.won == true and rec.coinsEarned ~= nil
                and rec.coinsEarned >= Settings.Economy.MatchBase + Settings.Economy.WinBonus
                and rec.coins == rec.coinsEarned and r.coins == rec.coins,
                rec and string.format("won=%s earned=%d coins=%d profile=%d", tostring(rec.won),
                    rec.coinsEarned or -1, rec.coins or -1, r.coins) or "nil")
            Check("record_breakdown", rec ~= nil and rec.reward ~= nil
                and rec.reward.base == Settings.Economy.MatchBase
                and rec.reward.win == Settings.Economy.WinBonus
                and rec.coinsEarned == rec.reward.base + rec.reward.win
                    + rec.reward.deposit + rec.reward.steal + rec.reward.hit,
                rec and rec.reward and string.format("base=%d win=%d dep=%d steal=%d hit=%d",
                    rec.reward.base, rec.reward.win, rec.reward.deposit, rec.reward.steal, rec.reward.hit) or "nil")
            Check("menu_coins_updated", Menu.GetCoinsShown() == r.coins,
                string.format("menuCoins=%d profile=%d", Menu.GetCoinsShown(), r.coins))
            print(string.format("[RSHOT] READY record coinsEarned=%d coins=%d",
                rec and rec.coinsEarned or -1, rec and rec.coins or -1))
            print(string.format("[RSHOT] RESULT pass=%d fail=%d", pass, fail))
            phase = "done"
        end
        return
    end
end

print("[RSHOT] entry loaded")
