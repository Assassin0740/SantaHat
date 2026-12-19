-- ============================================================================
-- Matchmaking.lua — 排位匹配策略配置 + 纯逻辑决策器
--
-- 分工（不要互相覆盖原有功能）：
--   scripts/network/Matchmaking.lua  联机队列模块：入队 / 计时 / 满员判断（保持不动）
--   scripts/config/Matchmaking.lua   本文件：决定某局走联机还是单机、最多补几个人机
--
-- 策略目标：排位尽量公平公正、以联机为主。
--   · 钻石及以上段位 → 只排联机（不允许回落单机）；
--   · 服务端人多 → 低段位也排联机；
--   · 服务端人少 → 联机局最多补 OnlineMaxBots（默认 2）个人机，凑不齐则回落单机人机。
--
-- 纯逻辑：不依赖引擎对象，只读 Settings.Ranked 段位表，可离线验证。
-- 按任务约束：需要的策略项都放在本文件，不写 config/Settings.lua。
-- ============================================================================

local Settings = require("config.Settings")

local Policy = {}

-- ----------------------------------------------------------------------------
-- 策略参数（需要调平衡只改这里）
-- ----------------------------------------------------------------------------
Policy.Config = {
    -- 钻石段位 id（与 Settings.Ranked.Tiers 对应；钻石及以上强制联机）
    DiamondTierId = "diamond",

    -- 在线真人数 ≥ 此值视为“人多”：低段位也优先排联机
    ManyOnlineHumans = 4,

    -- 在线真人数 < 此值视为“人少”：联机局压到最少真人，AI 补位不超过 OnlineMaxBots
    FewOnlineHumans = 2,

    -- 联机局 AI 补位上限（钻石 / 人多 / 人少统一：最多 2 个人机）
    OnlineMaxBots = 2,

    -- 纯单机人机局 AI 席位（本地 1 人 + 5 AI）
    OfflineMaxBots = Settings.Network.MaxPlayers - 1,

    -- 云端赛季榜单人数 ≥ 此值视为“赛季活跃”，作为实时在线人数不可用时的兜底信号
    ManySeasonTotal = 20,

    -- 联机等待超时（秒）：沿用 Settings.Matchmaking.Timeout，不在 Settings 里新增项
    QueueTimeout = Settings.Matchmaking.Timeout,
}

-- 段位表缓存（下标 1..#Tiers，与 Ranked.TierOf 同口径）
local tiersCache_ = nil
local function Tiers()
    if tiersCache_ == nil then tiersCache_ = Settings.Ranked.Tiers end
    return tiersCache_
end

--- 钻石段位在段位表中的下标（找不到时按第 5 档兜底：青铜1 白银2 黄金3 铂金4 钻石5 大师6）
---@return integer
function Policy.DiamondTierIndex()
    local tiers = Tiers()
    for i, t in ipairs(tiers) do
        if t.id == Policy.Config.DiamondTierId then return i end
    end
    return math.min(5, #tiers)
end

--- 把 tierId 或积分换算成段位下标；未知 tierId 按 0 分落第一档（青铜）
---@param tierIdOrPoints string|number
---@return integer tierIndex
---@return string tierId
function Policy.TierIndexOf(tierIdOrPoints)
    local tiers = Tiers()
    if type(tierIdOrPoints) == "string" then
        for i, t in ipairs(tiers) do
            if t.id == tierIdOrPoints then return i, t.id end
        end
        return 1, tiers[1].id
    end
    local points = math.max(0, math.floor(tonumber(tierIdOrPoints) or 0))
    local idx = 1
    for i = #tiers, 1, -1 do
        if points >= (tiers[i].minPoints or 0) then idx = i; break end
    end
    return idx, tiers[idx].id
end

--- 是否钻石及以上
---@param tierIdOrPoints string|number
---@return boolean
function Policy.IsDiamond(tierIdOrPoints)
    local idx = Policy.TierIndexOf(tierIdOrPoints)
    return idx >= Policy.DiamondTierIndex()
end

--- 联机一局最少需要的真人数量（6 席 - 联机 AI 上限）
---@return integer
function Policy.OnlineMinHumans()
    return Settings.Network.MaxPlayers - Policy.Config.OnlineMaxBots
end

---@class PolicyDecision
---@field route "online"|"offline"  online=走联机匹配队列；offline=回落单机人机
---@field maxBots integer           本局最多允许的 AI 补位数
---@field reason string            diamond_forced_online / population_high_online / population_low_offline
---@field tierId string
---@field tierIndex integer
---@field onlineHumans integer
---@field seasonTotal integer|nil

--- 排位路由决策
---@param ctx table { tierId?:string, points?:number, onlineHumans?:integer, seasonTotal?:integer }
---@return PolicyDecision
function Policy.Decide(ctx)
    ctx = ctx or {}
    local tierId, points = ctx.tierId, ctx.points
    local tierIndex, resolvedTierId = Policy.TierIndexOf(
        tierId ~= nil and tierId or points or 0)
    local onlineHumans = math.max(0, math.floor(tonumber(ctx.onlineHumans) or 0))
    local seasonTotal = ctx.seasonTotal ~= nil
        and math.max(0, math.floor(tonumber(ctx.seasonTotal))) or nil

    local cfg = Policy.Config
    local decision = {
        route = "offline",
        maxBots = cfg.OfflineMaxBots,
        reason = "population_low_offline",
        tierId = resolvedTierId,
        tierIndex = tierIndex,
        onlineHumans = onlineHumans,
        seasonTotal = seasonTotal,
    }

    -- 规则 1：钻石及以上 → 只排联机，不允许回落单机
    if tierIndex >= Policy.DiamondTierIndex() then
        decision.route = "online"
        decision.maxBots = cfg.OnlineMaxBots
        decision.reason = "diamond_forced_online"
        return decision
    end

    -- 规则 2/3：人多（在线人数达标，或赛季榜单人数兜底达标）→ 低段位也联机；
    -- 人少 → 回落单机人机。
    local many = onlineHumans >= cfg.ManyOnlineHumans
        or (seasonTotal ~= nil and seasonTotal >= cfg.ManySeasonTotal)
    if many then
        decision.route = "online"
        decision.maxBots = cfg.OnlineMaxBots
        decision.reason = "population_high_online"
    end
    return decision
end

--- 校验某局 AI 数是否在策略上限内（供服务端开局前门禁）
---@param route string "online"|"offline"
---@param bots integer
---@return boolean
function Policy.WithinBotCap(route, bots)
    bots = math.max(0, math.floor(tonumber(bots) or 0))
    local cap = route == "online" and Policy.Config.OnlineMaxBots
        or Policy.Config.OfflineMaxBots
    return bots <= cap
end

return Policy
