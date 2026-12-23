-- ============================================================================
-- validate_duel.lua — 单挑 1v1 模式验证
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[DUEL] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

local D = Settings.Duel
Check("duel_table", D ~= nil and D.PerTeam == 1 and D.Duration == 60.0
    and D.StartHatsPerBase == 4 and D.MaxNeutralHats == 2,
    string.format("team=%s dur=%s hats=%s cap=%s",
        tostring(D and D.PerTeam), tostring(D and D.Duration),
        tostring(D and D.StartHatsPerBase), tostring(D and D.MaxNeutralHats)))

Standalone.SetMode("duel")
local sim = Standalone.GetSim()
Check("sim_mode_duel", sim ~= nil and sim.mode == "duel", "mode=" .. tostring(sim and sim.mode))
Check("matchcfg_duel", sim ~= nil and sim.matchCfg == D, "matchCfg==Settings.Duel")

Standalone.StartMatch("qiezi")

local players = {}
for _, p in pairs(Entities.Players) do players[#players + 1] = p end
Check("player_count_2", #players == 2, "count=" .. tostring(#players))

local blue, red = nil, nil
for _, p in ipairs(players) do
    if p.camp == Settings.Camp.Blue then blue = p else red = p end
end
Check("blue_local", blue ~= nil and blue.isBot == false, "isBot=" .. tostring(blue and blue.isBot))
Check("red_bot", red ~= nil and red.isBot == true, "isBot=" .. tostring(red and red.isBot))

local spawns = Settings.Level.TeamSpawns
local function near(a, b)
    return a ~= nil and b ~= nil and math.abs(a.x - b.x) < 0.05 and math.abs(a.y - b.y) < 0.05
end
Check("blue_spawn", blue ~= nil and near(blue.node.position2D, spawns[1][1]),
    tostring(blue and blue.node.position2D.x))
Check("red_spawn", red ~= nil and near(red.node.position2D, spawns[2][1]),
    tostring(red and red.node.position2D.x))

local baseBlue, baseRed = 0, 0
for _, h in pairs(Entities.Hats) do
    if h.camp == Settings.Camp.Blue then baseBlue = baseBlue + 1
    elseif h.camp == Settings.Camp.Red then baseRed = baseRed + 1 end
end
Check("blue_start_hats_4", baseBlue == 4, "blue=" .. baseBlue)
Check("red_start_hats_4", baseRed == 4, "red=" .. baseRed)

Check("duration_60", math.abs(sim.timeLeft - 60.0) < 3.5, "timeLeft=" .. tostring(sim.timeLeft))

sim.blueScore, sim.redScore = 2, 2
sim:OnTimeUp()
Check("sudden_death", sim.suddenDeath == true, "sd=" .. tostring(sim.suddenDeath))

sim:EndGame(Settings.Camp.Blue, 1)
Check("game_over", sim.state == 3, "state=" .. tostring(sim.state))

-- 切回 3v3 应恢复 6 人
Standalone.BackToSelect()
Standalone.SetMode("solo")
Standalone.StartMatch("lazi")
local n2 = 0
for _ in pairs(Entities.Players) do n2 = n2 + 1 end
Check("team_restored_6", n2 == 6, "count=" .. n2)

print(string.format("[DUEL] RESULT pass=%d fail=%d", pass, fail))
