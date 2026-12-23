-- ============================================================================
-- validate_result.lua — 结算面板常驻页（截图核对 + 记录/按钮状态断言）
-- 开局进入对局后强制蓝方比分获胜，停留在结算面板。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")
local Profile = require("core.Profile")

Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local phase = "menu"
local enterT = 0
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[RESULT] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Standalone.onTick = function(dt)
    t = t + dt
    if phase == "menu" then
        if t > 0.5 then
            -- 已读引导，保证首帧显示选角而不是玩法说明
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            phase = "playing"
        end
        return
    end
    if phase == "playing" then
        if sim.state == sim.STATE.Playing then
            -- 等对局产生一点战绩再结算，让榜单/个人数据非零（最多等 9 秒）
            if enterT == 0 then enterT = t end
            local statSum = 0
            for _, p in pairs(Entities.Players) do
                local s = p.stats
                if s then statSum = statSum + (s.stolen or 0) + (s.deposited or 0) + (s.hits or 0) end
            end
            if t - enterT > 9.0 or (t - enterT > 4.0 and statSum > 0) then
                local p = Entities.Players
                local n = 0
                for _ in pairs(p) do n = n + 1 end
                print(string.format("[RESULT] END n=%d score=%d:%d statSum=%d", n, sim.blueScore, sim.redScore, statSum))
                Standalone.ForceEnd(Settings.Camp.Blue)
                phase = "over"
                enterT = t
            end
        end
        return
    end
    if phase == "over" then
        if t - enterT > 0.3 then
            local rec = Hud.record
            Check("state_gameover", sim.state == sim.STATE.GameOver and Menu.GetState() == 3,
                string.format("state=%d menu=%d", sim.state, Menu.GetState()))
            Check("record_present", rec ~= nil and rec.won == true,
                rec and string.format("wins=%d streak=%d best=%d", rec.wins, rec.streak, rec.bestDeposited) or "nil")
            local okStats, statsVar = pcall(function()
                return sim.stateNode:GetVar("Stats"):GetString()
            end)
            local statsStr = okStats and statsVar or ""
            local rowCount, statSum = 0, 0
            for entry in string.gmatch(statsStr, "[^;]+") do
                local f = {}
                for v in string.gmatch(entry, "[^,]+") do f[#f + 1] = v end
                if #f >= 8 then
                    rowCount = rowCount + 1
                    statSum = statSum + (tonumber(f[5]) or 0) + (tonumber(f[6]) or 0) + (tonumber(f[7]) or 0)
                end
            end
            Check("leaderboard_rows", rowCount == 6 and statSum > 0,
                string.format("rows=%d statSum=%d", rowCount, statSum))
            phase = "done"
            print(string.format("[RESULT] RESULT pass=%d fail=%d", pass, fail))
        end
    end
end

print("[RESULT] entry loaded")
