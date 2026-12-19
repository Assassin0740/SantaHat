-- ============================================================================
-- validate_progression.lua — 排位 / 等级 / 排位奖励 / 钻石兑金币 联合验证
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Ranked = require("game.Ranked")
local RewardService = require("game.RewardService")
local Profile = require("core.Profile")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[PROG] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

-- ---------- 排位 ----------
local R = Settings.Ranked
local tiersOk = #R.Tiers >= 6
for i = 1, #R.Tiers do
    local t = R.Tiers[i]
    if type(t.name) ~= "string" or type(t.minPoints) ~= "number" or type(t.color) ~= "table" then tiersOk = false end
    if i > 1 and t.minPoints <= R.Tiers[i - 1].minPoints then tiersOk = false end
end
Check("tiers_monotonic", tiersOk, "tiers=" .. #R.Tiers)

local t1 = Ranked.TierOf(-100)
local t2 = Ranked.TierOf(R.Tiers[2].minPoints)
local t3 = Ranked.TierOf(999999)
Check("tier_boundaries",
    t1.id == R.Tiers[1].id and t2.id == R.Tiers[2].id and t3.id == R.Tiers[#R.Tiers].id,
    string.format("%s/%s/%s", t1.id, t2.id, t3.id))

local resWin = Ranked.ApplyResult(R.InitialPoints, true, 0)
Check("win_delta", resWin.points == R.InitialPoints + R.WinDelta and resWin.delta == R.WinDelta,
    string.format("points=%d delta=%d", resWin.points, resWin.delta))
local resLoss = Ranked.ApplyResult(R.InitialPoints, false, 3)
Check("loss_delta", resLoss.streak == 0 and resLoss.points >= 0,
    string.format("points=%d streak=%d", resLoss.points, resLoss.streak))

local r1 = Ranked.ApplyResult(R.InitialPoints, true, 0)
local r2 = Ranked.ApplyResult(R.InitialPoints, true, 1)
local r3 = Ranked.ApplyResult(R.InitialPoints, true, R.StreakMax)
local r3b = Ranked.ApplyResult(R.InitialPoints, true, R.StreakMax + 10)
Check("streak_bonus", r1.delta == R.WinDelta and r2.delta == R.WinDelta + R.StreakBonus,
    string.format("d1=%d d2=%d", r1.delta, r2.delta))
Check("streak_capped", r3.delta == R.WinDelta + R.StreakBonus * R.StreakMax and r3b.delta == r3.delta,
    string.format("delta=%d beyond=%d", r3.delta, r3b.delta))

local near = R.Tiers[2].minPoints - 1
local resProt = Ranked.ApplyResult(near, false, 1)
local protFloor = math.max(0, R.Tiers[2].minPoints - R.ProtectionPoints)
Check("protection_floor", resProt.points >= protFloor,
    string.format("points=%d floor=%d", resProt.points, protFloor))

local now = os.time()
Profile.ResetProgress()
Profile.ResetRanked()
Profile.ApplyRankedResult(true, now)
local season1 = Profile.GetRanked().season
Profile.ApplyRankedResult(true, now + R.SeasonDays * 86400 + 10)
local rk = Profile.GetRanked()
Check("season_reset",
    rk.season ~= season1 and rk.streak == 1 and rk.points == R.InitialPoints + R.WinDelta,
    string.format("season=%s/%s points=%d streak=%d", tostring(rk.season), tostring(season1), rk.points, rk.streak))

Profile.ResetRanked()
Profile.ApplyRankedResult(true, now)
Profile.ApplyRankedResult(true, now)
Profile.Reload()
local after = Profile.GetRanked()
Check("ranked_roundtrip",
    after.wins == 2 and after.losses == 0 and after.streak == 2 and after.points > R.InitialPoints,
    string.format("w=%d l=%d s=%d p=%d", after.wins, after.losses, after.streak, after.points))

-- ---------- 等级 ----------
local P = Settings.Progression
local monotonic = true
for lvl = 1, P.MaxLevel - 1 do
    local a = P.BaseExp + (lvl - 1) * P.ExpPerLevel
    local b = P.BaseExp + lvl * P.ExpPerLevel
    if b < a then monotonic = false end
end
Check("exp_curve_monotonic", monotonic, "MaxLevel=" .. P.MaxLevel)

Profile.ResetProgress()
Check("fresh_level", Profile.GetLevel() == 1 and Profile.GetExp() == 0 and Profile.GetExpToNext() == P.BaseExp,
    string.format("lvl=%d exp=%d need=%d", Profile.GetLevel(), Profile.GetExp(), Profile.GetExpToNext()))

local e1 = Profile.AddExp(P.BaseExp)
Check("level_up_boundary", e1.level == 2 and e1.leveledUp == true and Profile.GetExp() == 0,
    string.format("lvl=%d exp=%d", e1.level, Profile.GetExp()))
local e2 = Profile.AddExp(1)
Check("partial_no_levelup", e2.level == 2 and e2.leveledUp == false and Profile.GetExp() == 1,
    string.format("lvl=%d exp=%d", e2.level, Profile.GetExp()))

Profile.ResetProgress()
local huge = P.BaseExp * P.MaxLevel + P.ExpPerLevel * P.MaxLevel * P.MaxLevel
local e3 = Profile.AddExp(huge)
Check("multi_level_to_max", e3.level == P.MaxLevel and Profile.GetExp() == 0,
    string.format("lvl=%d exp=%d", e3.level, Profile.GetExp()))
local e4 = Profile.AddExp(50)
Check("max_overflow", e4.level == P.MaxLevel and Profile.GetExp() == 0 and e4.gained == 50,
    string.format("lvl=%d exp=%d", e4.level, Profile.GetExp()))
Profile.Reload()
Check("level_roundtrip", Profile.GetLevel() == P.MaxLevel, "lvl=" .. Profile.GetLevel())

-- ---------- 排位奖励 ----------
Profile.ResetProgress()
local ids = {}
for _, t in ipairs(RewardService.AllTiers()) do ids[#ids + 1] = t.id end
Check("reward_tiers", #ids == 6, "n=" .. #ids)
local cover = true
for _, id in ipairs(ids) do
    if Settings.Rewards.Match[id] == nil or Settings.Rewards.Season[id] == nil then cover = false end
end
Check("reward_tables_cover", cover, "")
for _, id in ipairs(ids) do
    local w = RewardService.MatchReward(id, true)
    local l = RewardService.MatchReward(id, false)
    if not (w.coins >= l.coins and w.diamonds >= l.diamonds) then cover = false end
end
Check("win_ge_lose", cover, "")

local g1 = Profile.GrantReward(RewardService.PromotionReward("silver"))
Check("grant_first", g1.granted == true and g1.coins == Settings.Rewards.Promotion.silver.coins,
    "coins=" .. tostring(g1.coins))
local coinsBefore = Profile.GetCoins()
local g2 = Profile.GrantReward(RewardService.PromotionReward("silver"))
Check("grant_idempotent", g2.granted == false and Profile.GetCoins() == coinsBefore, "")

local promoGold = RewardService.PromotionReward("gold")
Profile.GrantReward(promoGold)
Check("exclusive_skin_owned", Profile.IsSkinOwned("baitong_gold"), "baitong_gold")

-- ---------- 钻石兑金币 ----------
local rate = RewardService.ExchangeRate()
Check("exchange_rate", rate.coinsPerDiamond == 40 and rate.dailyDiamonds == 10 and rate.weeklyDiamonds == 50, "")
Profile.AddDiamonds(20, true)
local okRes, okReason = Profile.ExchangeDiamonds(1)
Check("exchange_ok", okRes ~= nil and okRes.coins == 40, tostring(okReason))
local badRes, badReason = Profile.ExchangeDiamonds(20)
Check("exchange_cap_reject", badRes == nil and badReason == "exchange_daily_cap", tostring(badReason))
local usage = Profile.GetExchangeUsage()
Check("exchange_usage", usage.daily == 1 and usage.dailyLeft == 9, string.format("daily=%d left=%d", usage.daily, usage.dailyLeft))
Profile.Reload()
Check("reward_roundtrip", Profile.IsRewardClaimed("promotion:silver") and Profile.IsSkinOwned("baitong_gold"), "")

-- ---------- 皮肤表（新增黑帽 / 花园帽）----------
local nSkins = #Settings.Skins
local hasBlack, hasGarden = false, false
for _, s in ipairs(Settings.Skins) do
    if s.id == "denglong_blackhat" then hasBlack = true end
    if s.id == "xueren_garden" then hasGarden = true end
end
Check("new_hat_skins", hasBlack and hasGarden, "skins=" .. nSkins)

Profile.ResetProgress()
Profile.ResetRanked()

print(string.format("[PROG] RESULT pass=%d fail=%d", pass, fail))
