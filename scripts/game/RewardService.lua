-- ============================================================================
-- RewardService.lua — 排位奖励 / 晋升 / 赛季结算 / 钻石兑金币（纯逻辑，不写 Profile）
-- 返回值结构：{ coins, diamonds, items = {...}, reason, rewardKey }
-- ============================================================================

local Settings = require("config.Settings")

local RewardService = {}

local function pack(coins, diamonds, items, reason, rewardKey)
    return {
        coins = math.floor(tonumber(coins) or 0),
        diamonds = math.floor(tonumber(diamonds) or 0),
        items = items or {},
        reason = reason,
        rewardKey = rewardKey,
    }
end

function RewardService.AllTiers()
    return Settings.Rewards.Tiers
end

function RewardService.TierExists(tier)
    for _, t in ipairs(Settings.Rewards.Tiers) do
        if t.id == tier then return true end
    end
    return false
end

local function matchRow(tier)
    local M = Settings.Rewards.Match
    return M[tier] or M.bronze
end

--- 排位单局奖励
function RewardService.MatchReward(tier, won)
    local row = matchRow(tier)
    local r = won and row.win or row.lose
    return pack(r.coins, r.diamonds, {},
        won and "ranked_win" or "ranked_lose",
        nil)  -- 单局奖励不设幂等键：每局都发
end

--- 段位晋升一次性奖励
function RewardService.PromotionReward(tier)
    local p = Settings.Rewards.Promotion[tier]
    if p == nil then return pack(0, 0, {}, "promotion_none", nil) end
    return pack(p.coins, p.diamonds, p.items, "promotion", "promotion:" .. tier)
end

--- 赛季结算奖励（tier 段位；season 赛季号，参与幂等键，缺省仅按段位拼键以兼容旧调用）
--- 幂等键 = "season:<赛季号>:<段位>"，保证同一赛季同一段位只结算一次。
function RewardService.SeasonReward(tier, season)
    local s = Settings.Rewards.Season[tier]
    if s == nil then return pack(0, 0, {}, "season_none", nil) end
    local key
    if season ~= nil then
        key = string.format("season:%s:%s", tostring(season), tier)
    else
        key = "season:" .. tier
    end
    return pack(s.coins, s.diamonds, s.items, "season", key)
end

function RewardService.ExchangeRate()
    local E = Settings.Rewards.Exchange
    return {
        coinsPerDiamond = E.CoinsPerDiamond,
        minDiamonds = E.MinDiamondPack,
        dailyDiamonds = E.DailyDiamonds,
        weeklyDiamonds = E.WeeklyDiamonds,
    }
end

--- 钻石兑金币：校验数量与每日/每周上限（不扣货币）
function RewardService.ExchangeDiamonds(amount, usedDaily, usedWeekly)
    local E = Settings.Rewards.Exchange
    amount = math.floor(tonumber(amount) or 0)
    usedDaily = math.floor(tonumber(usedDaily) or 0)
    usedWeekly = math.floor(tonumber(usedWeekly) or 0)
    if amount < E.MinDiamondPack then
        return pack(0, 0, {}, "exchange_too_small", nil)
    end
    if usedDaily + amount > E.DailyDiamonds then
        return pack(0, 0, {}, "exchange_daily_cap", nil)
    end
    if usedWeekly + amount > E.WeeklyDiamonds then
        return pack(0, 0, {}, "exchange_weekly_cap", nil)
    end
    return pack(amount * E.CoinsPerDiamond, -amount, {}, "exchange", nil)
end

return RewardService