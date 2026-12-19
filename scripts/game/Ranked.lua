-- ============================================================================
-- Ranked.lua — 排位赛纯逻辑（段位 / 积分 / 连胜 / 赛季）
-- 不碰 UI、不碰网络；输入 points/won/streak，返回积分变化与段位升降。
-- ============================================================================

local Settings = require("config.Settings")

local Ranked = {}

--- 取积分所属段位下标（1..#Tiers）；低于第一档归第一档
---@param points number
---@return integer
local function TierIndexOf(points)
    local tiers = Settings.Ranked.Tiers
    local idx = 1
    for i = #tiers, 1, -1 do
        if points >= (tiers[i].minPoints or 0) then
            idx = i
            break
        end
    end
    return idx
end

--- 按积分取段位表项
---@param points number
---@return table tier
---@return integer index
function Ranked.TierOf(points)
    local tiers = Settings.Ranked.Tiers
    local idx = TierIndexOf(points)
    return tiers[idx], idx
end

--- 结算一局排位结果
---@param points integer 结算前积分
---@param won boolean 本局是否获胜
---@param streak integer 结算前连胜
---@return table { points, delta, tier, tierId, tierName, tierUp, tierDown, streak, newStreak }
function Ranked.ApplyResult(points, won, streak)
    local R = Settings.Ranked
    points = math.max(0, math.floor(tonumber(points) or R.InitialPoints))
    streak = math.max(0, math.floor(tonumber(streak) or 0))
    won = won == true

    local beforeIdx = TierIndexOf(points)
    local delta
    local newStreak
    if won then
        newStreak = streak + 1
        local bonus = R.StreakBonus * math.min(math.max(0, newStreak - 1), R.StreakMax)
        delta = R.WinDelta + bonus
    else
        newStreak = 0
        delta = R.LossDelta
    end

    local newPoints = math.max(0, points + delta)

    -- 掉段保护：失败不会把你打落到上一段保护分线以下
    local beforeTier = R.Tiers[beforeIdx]
    local floor = math.max(0, (beforeTier.minPoints or 0) - R.ProtectionPoints)
    if not won and newPoints < floor then
        newPoints = floor
    end

    local afterIdx = TierIndexOf(newPoints)
    local tier = R.Tiers[afterIdx]
    return {
        points = newPoints,
        delta = newPoints - points,
        tier = tier,
        tierId = tier.id,
        tierName = tier.name,
        tierUp = afterIdx > beforeIdx,
        tierDown = afterIdx < beforeIdx,
        streak = newStreak,
        newStreak = newStreak,
    }
end

--- 赛季信息（now 为秒级时间戳，测试可注入；缺省取 os.time()）
---@param now? number
---@return table { seasonId, remainingSeconds, seasonDays }
function Ranked.SeasonInfo(now)
    now = tonumber(now) or os.time()
    local R = Settings.Ranked
    local seasonLen = R.SeasonDays * 86400
    local seasonId = math.floor(now / seasonLen)
    local remaining = seasonLen - (now - seasonId * seasonLen)
    return { seasonId = seasonId, remainingSeconds = remaining, seasonDays = R.SeasonDays }
end

--- 新赛季重置后的默认排位字段（纯数据，不写存档）
---@return table
function Ranked.ResetSeason()
    local R = Settings.Ranked
    return {
        rankedPoints = R.InitialPoints,
        rankedWins = 0,
        rankedLosses = 0,
        rankedStreak = 0,
    }
end

return Ranked