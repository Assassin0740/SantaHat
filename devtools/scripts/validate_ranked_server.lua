-- ============================================================================
-- validate_ranked_server.lua — 联机排位模式门控 + 服务端权威结算覆盖验证
-- 1. RecordMatch 只有 mode == "ranked"（或缺省 nil）才计排位分；
--    mode == "solo" / "duel" / "online" 时 rec.ranked 为 nil，排位积分/胜场/负场不变。
-- 2. Profile.SetRankedFromServer 用服务端结果覆盖本地排位字段并落盘（重载后仍在）。
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Ranked = require("game.Ranked")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[RANKEDSRV] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.ResetProgress()
Profile.ResetRanked()

local initialPts = Profile.GetRanked().points
Check("initial_points", initialPts == Settings.Ranked.InitialPoints,
    "points=" .. tostring(initialPts))

-- ---------------------------------------------------------------------------
-- 1. 非排位模式：不计排位分，rec.ranked 必须为 nil
-- ---------------------------------------------------------------------------
for _, mode in ipairs({ "solo", "duel", "online" }) do
    local rec = Profile.RecordMatch({
        won = true, deposited = 1, stolen = 0, hits = 1,
        charId = "lazi", mode = mode,
    })
    Check("nonranked_ranked_nil_" .. mode, rec.ranked == nil, "mode=" .. mode)
end

local afterNonRanked = Profile.GetRanked()
Check("nonranked_points_unchanged", afterNonRanked.points == initialPts,
    "points=" .. tostring(afterNonRanked.points))
Check("nonranked_wins_unchanged", afterNonRanked.wins == 0,
    "wins=" .. tostring(afterNonRanked.wins))
Check("nonranked_losses_unchanged", afterNonRanked.losses == 0,
    "losses=" .. tostring(afterNonRanked.losses))

-- ---------------------------------------------------------------------------
-- 2. 显式排位局 mode="ranked"：计排位分
-- ---------------------------------------------------------------------------
local recRanked = Profile.RecordMatch({
    won = true, deposited = 2, stolen = 1, hits = 2,
    charId = "lazi", mode = "ranked",
})
Check("ranked_record_present", recRanked.ranked ~= nil,
    "ranked=" .. tostring(recRanked.ranked ~= nil))
local afterRanked = Profile.GetRanked()
Check("ranked_points_increased", afterRanked.points > initialPts,
    "points=" .. tostring(afterRanked.points))
Check("ranked_wins_increased", afterRanked.wins == 1,
    "wins=" .. tostring(afterRanked.wins))

-- ---------------------------------------------------------------------------
-- 3. 缺省 mode（nil）：视同排位（保持旧存档 / 旧验证脚本行为）
-- ---------------------------------------------------------------------------
local recDefault = Profile.RecordMatch({
    won = false, deposited = 0, stolen = 0, hits = 0, charId = "lazi",
})
Check("default_mode_ranked_present", recDefault.ranked ~= nil,
    "ranked=" .. tostring(recDefault.ranked ~= nil))
local afterDefault = Profile.GetRanked()
Check("default_mode_recorded_loss", afterDefault.losses == 1,
    "losses=" .. tostring(afterDefault.losses))

-- ---------------------------------------------------------------------------
-- 4. SetRankedFromServer：服务端权威结果覆盖本地排位字段并落盘
-- ---------------------------------------------------------------------------
local serverSeason = Ranked.SeasonInfo(os.time()).seasonId
local snap = Profile.SetRankedFromServer({
    points = 1500, wins = 7, losses = 3, streak = 2,
    season = serverSeason, delta = 24, tierUp = true, tierDown = false,
})
Check("server_override_points", snap.points == 1500, "points=" .. tostring(snap.points))
Check("server_override_wins", snap.wins == 7, "wins=" .. tostring(snap.wins))
Check("server_override_losses", snap.losses == 3, "losses=" .. tostring(snap.losses))
Check("server_override_streak", snap.streak == 2, "streak=" .. tostring(snap.streak))
Check("server_override_delta", snap.delta == 24, "delta=" .. tostring(snap.delta))
Check("server_override_tierflags", snap.tierUp == true and snap.tierDown == false,
    "up=" .. tostring(snap.tierUp) .. " down=" .. tostring(snap.tierDown))

-- 落盘校验：重载后字段仍在
Profile.Reload()
local afterReload = Profile.GetRanked()
Check("server_persisted_points", afterReload.points == 1500,
    "points=" .. tostring(afterReload.points))
Check("server_persisted_wins", afterReload.wins == 7,
    "wins=" .. tostring(afterReload.wins))
Check("server_persisted_losses", afterReload.losses == 3,
    "losses=" .. tostring(afterReload.losses))
Check("server_persisted_streak", afterReload.streak == 2,
    "streak=" .. tostring(afterReload.streak))
Check("server_persisted_season", afterReload.season == serverSeason,
    "season=" .. tostring(afterReload.season))

print(string.format("[RANKEDSRV] RESULT pass=%d fail=%d", pass, fail))
