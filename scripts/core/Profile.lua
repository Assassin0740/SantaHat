-- ============================================================================
-- Profile.lua — 本地设置与轻量留存（音量/静音/新手引导已读/生涯战绩/金币/皮肤）
-- 走 UrhoX 的 File 存档 API（项目 + 用户隔离，服务器模式自动跳过）。
-- 所有读写都 pcall 兜底：存档损坏/不可用时退回默认值，不影响对局。
-- 服务端（IsServerMode）不读写文件，只返回内存默认值。
-- ============================================================================

local Settings = require("config.Settings")
local Ranked = require("game.Ranked")
local RewardService = require("game.RewardService")

local Profile = {}

local FILE_NAME = "snowhat_profile.json"

local DEFAULT = {
    volume = 70,
    muted = false,        -- 默认开声音（音效/音乐已补齐）；可在设置或暂停面板里静音
    musicOn = true,       -- 默认开背景音乐；可在设置或暂停面板里关闭
    audioRev = 3,         -- 混音默认值版本：旧存档（v2 及更早）首次升级迁移为开声开音乐
    tutorialSeen = false,
    games = 0,
    wins = 0,
    losses = 0,
    streak = 0,
    bestStreak = 0,
    bestDeposited = 0,
    totalDeposited = 0,
    charUses = {},
    coins = 0,
    totalEarned = 0,
    diamonds = 0,          -- 稀缺货币：每局少量获得，可在幸运转盘抽奖
    totalDiamonds = 0,     -- 累计获得钻石（含转盘抽到）
    wheelSpins = 0,        -- 累计转盘次数
    level = 1,
    exp = 0,
    lastFirstWinDay = nil, -- 每日首胜日期（YYYYMMDD），本地判断用
    ownedSkins = {},
    equippedSkins = {},
    rankedPoints = 0,
    rankedWins = 0,
    rankedLosses = 0,
    rankedStreak = 0,
    rankedSeason = 0,
    claimedRewards = {},        -- 已领取的幂等奖励键（rewardKey -> true）
    exchangeDaily = { date = "", diamonds = 0 },
    exchangeWeekly = { week = "", diamonds = 0 },
    ownedFrames = {},
    equippedFrame = "wood",
    cloudRev = 0,               -- 云存档版本号：每次成功上云 +1，云端更高才覆盖本地
    wheelTickets = 0,           -- 转盘免费券（广告位发放；单抽优先消耗，等同 0 钻石单抽）
    ads = { date = "", used = 0 }, -- 广告每日计数（按本地日期跨日重置；缺字段按 0 处理）
}

local data_ = nil
local wheelRandom_ = nil   -- 转盘随机源（测试注入；nil 用 math.random）

local function Fresh()
    local t = {}
    for k, v in pairs(DEFAULT) do
        if type(v) == "table" then
            t[k] = {}
            for kk, vv in pairs(v) do t[k][kk] = vv end
        else
            t[k] = v
        end
    end
    return t
end

local function ClampInt(v, lo, hi, default)
    v = tonumber(v)
    if v == nil then return default end
    v = math.floor(v + 0.5)
    if v < lo then v = lo end
    if v > hi then v = hi end
    return v
end

---@param raw table
---@return table
local function Sanitize(raw)
    local d = Fresh()
    if type(raw) ~= "table" then return d end
    d.volume = ClampInt(raw.volume, 0, 100, d.volume)
    d.muted = raw.muted == true
    d.musicOn = raw.musicOn == true
    if raw.audioRev ~= 3 then
        -- v2 及更早版本默认静音/关音乐（当时音效尚未补齐）；升级后默认开声开音乐
        d.muted = false
        d.musicOn = true
    end
    d.audioRev = 3
    d.tutorialSeen = raw.tutorialSeen == true
    d.games = ClampInt(raw.games, 0, 100000000, 0)
    d.wins = ClampInt(raw.wins, 0, 100000000, 0)
    d.losses = ClampInt(raw.losses, 0, 100000000, 0)
    d.streak = ClampInt(raw.streak, 0, 100000000, 0)
    d.bestStreak = ClampInt(raw.bestStreak, 0, 100000000, 0)
    d.bestDeposited = ClampInt(raw.bestDeposited, 0, 100000000, 0)
    d.totalDeposited = ClampInt(raw.totalDeposited, 0, 100000000, 0)
    if type(raw.charUses) == "table" then
        for k, v in pairs(raw.charUses) do
            if type(k) == "string" then
                d.charUses[k] = ClampInt(v, 0, 100000000, 0)
            end
        end
    end
    d.coins = ClampInt(raw.coins, 0, 1000000000, 0)
    d.totalEarned = ClampInt(raw.totalEarned, 0, 1000000000, 0)
    d.diamonds = ClampInt(raw.diamonds, 0, 1000000000, 0)
    d.totalDiamonds = ClampInt(raw.totalDiamonds, 0, 1000000000, 0)
    d.wheelSpins = ClampInt(raw.wheelSpins, 0, 1000000000, 0)
    d.level = ClampInt(raw.level, 1, Settings.Progression.MaxLevel, 1)
    d.exp = ClampInt(raw.exp, 0, 1000000000, 0)
    d.lastFirstWinDay = type(raw.lastFirstWinDay) == "string" and raw.lastFirstWinDay or nil
    if type(raw.ownedSkins) == "table" then
        for k, v in pairs(raw.ownedSkins) do
            if type(k) == "string" and v == true then
                d.ownedSkins[k] = true
            end
        end
    end
    d.rankedPoints = ClampInt(raw.rankedPoints, 0, 1000000000, 0)
    d.rankedWins = ClampInt(raw.rankedWins, 0, 100000000, 0)
    d.rankedLosses = ClampInt(raw.rankedLosses, 0, 100000000, 0)
    d.rankedStreak = ClampInt(raw.rankedStreak, 0, 100000000, 0)
    d.rankedSeason = ClampInt(raw.rankedSeason, 0, 1000000000, 0)
    d.cloudRev = ClampInt(raw.cloudRev, 0, 1000000000000, 0)
    d.wheelTickets = ClampInt(raw.wheelTickets, 0, 1000000000, 0)
    if type(raw.ads) == "table" then
        d.ads = {
            date = type(raw.ads.date) == "string" and raw.ads.date or "",
            used = ClampInt(raw.ads.used, 0, 1000000000, 0),
        }
    else
        d.ads = { date = "", used = 0 }
    end
    if type(raw.claimedRewards) == "table" then
        for k, v in pairs(raw.claimedRewards) do
            if type(k) == "string" and v == true then d.claimedRewards[k] = true end
        end
    end
    if type(raw.exchangeDaily) == "table" then
        d.exchangeDaily = {
            date = type(raw.exchangeDaily.date) == "string" and raw.exchangeDaily.date or "",
            diamonds = ClampInt(raw.exchangeDaily.diamonds, 0, 1000000000, 0),
        }
    end
    if type(raw.exchangeWeekly) == "table" then
        d.exchangeWeekly = {
            week = type(raw.exchangeWeekly.week) == "string" and raw.exchangeWeekly.week or "",
            diamonds = ClampInt(raw.exchangeWeekly.diamonds, 0, 1000000000, 0),
        }
    end
    if type(raw.ownedFrames) == "table" then
        for k, v in pairs(raw.ownedFrames) do
            if type(k) == "string" and v == true then d.ownedFrames[k] = true end
        end
    end
    if type(raw.equippedFrame) == "string" and raw.equippedFrame ~= "" then
        d.equippedFrame = raw.equippedFrame
    end
    if type(raw.equippedSkins) == "table" then
        for k, v in pairs(raw.equippedSkins) do
            if type(k) == "string" and type(v) == "string" then
                d.equippedSkins[k] = v
            end
        end
    end
    return d
end

-- 手写 JSON 序列化（扁平字段 + 一层字符串表，避免依赖 cjson 是否可用）
local function Encode(d)
    local function q(s)
        s = tostring(s):gsub("\\", "\\\\"):gsub("\"", "\\\"")
        return "\"" .. s .. "\""
    end
    local parts = {
        "\"volume\":" .. tostring(d.volume),
        "\"muted\":" .. (d.muted and "true" or "false"),
        "\"musicOn\":" .. (d.musicOn and "true" or "false"),
        "\"audioRev\":" .. tostring(d.audioRev or 2),
        "\"tutorialSeen\":" .. (d.tutorialSeen and "true" or "false"),
        "\"games\":" .. tostring(d.games),
        "\"wins\":" .. tostring(d.wins),
        "\"losses\":" .. tostring(d.losses),
        "\"streak\":" .. tostring(d.streak),
        "\"bestStreak\":" .. tostring(d.bestStreak),
        "\"bestDeposited\":" .. tostring(d.bestDeposited),
        "\"totalDeposited\":" .. tostring(d.totalDeposited),
        "\"coins\":" .. tostring(d.coins),
        "\"totalEarned\":" .. tostring(d.totalEarned),
        "\"diamonds\":" .. tostring(d.diamonds or 0),
        "\"totalDiamonds\":" .. tostring(d.totalDiamonds or 0),
        "\"wheelSpins\":" .. tostring(d.wheelSpins or 0),
        "\"level\":" .. tostring(d.level),
        "\"exp\":" .. tostring(d.exp),
        "\"lastFirstWinDay\":" .. (d.lastFirstWinDay and ("\"" .. d.lastFirstWinDay .. "\"") or "null"),
    }
    local uses = {}
    local keys = {}
    for k in pairs(d.charUses) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        uses[#uses + 1] = q(k) .. ":" .. tostring(d.charUses[k])
    end
    parts[#parts + 1] = "\"charUses\":{" .. table.concat(uses, ",") .. "}"

    local owned = {}
    local okeys = {}
    for k, v in pairs(d.ownedSkins) do
        if v == true then okeys[#okeys + 1] = k end
    end
    table.sort(okeys)
    for _, k in ipairs(okeys) do
        owned[#owned + 1] = q(k) .. ":true"
    end
    parts[#parts + 1] = "\"rankedPoints\":" .. tostring(d.rankedPoints)
    parts[#parts + 1] = "\"rankedWins\":" .. tostring(d.rankedWins)
    parts[#parts + 1] = "\"rankedLosses\":" .. tostring(d.rankedLosses)
    parts[#parts + 1] = "\"rankedStreak\":" .. tostring(d.rankedStreak)
    parts[#parts + 1] = "\"rankedSeason\":" .. tostring(d.rankedSeason or 0)
    parts[#parts + 1] = "\"cloudRev\":" .. tostring(d.cloudRev or 0)
    parts[#parts + 1] = "\"wheelTickets\":" .. tostring(d.wheelTickets or 0)
    parts[#parts + 1] = "\"ads\":{\"date\":" .. q(d.ads and d.ads.date or "")
        .. ",\"used\":" .. tostring(d.ads and d.ads.used or 0) .. "}"
    local claimed = {}
    local ckeys = {}
    for k, v in pairs(d.claimedRewards or {}) do
        if v == true then ckeys[#ckeys + 1] = k end
    end
    table.sort(ckeys)
    for _, k in ipairs(ckeys) do claimed[#claimed + 1] = q(k) .. ":true" end
    parts[#parts + 1] = "\"claimedRewards\":{" .. table.concat(claimed, ",") .. "}"
    parts[#parts + 1] = "\"exchangeDaily\":{\"date\":" .. q(d.exchangeDaily.date or "")
        .. ",\"diamonds\":" .. tostring(d.exchangeDaily.diamonds or 0) .. "}"
    parts[#parts + 1] = "\"exchangeWeekly\":{\"week\":" .. q(d.exchangeWeekly.week or "")
        .. ",\"diamonds\":" .. tostring(d.exchangeWeekly.diamonds or 0) .. "}"
    local ownedFrames = {}
    local fkeys = {}
    for k, v in pairs(d.ownedFrames or {}) do
        if v == true then fkeys[#fkeys + 1] = k end
    end
    table.sort(fkeys)
    for _, k in ipairs(fkeys) do ownedFrames[#ownedFrames + 1] = q(k) .. ":true" end
    parts[#parts + 1] = "\"ownedFrames\":{" .. table.concat(ownedFrames, ",") .. "}"
    parts[#parts + 1] = "\"equippedFrame\":" .. q(d.equippedFrame or "wood")
    parts[#parts + 1] = "\"ownedSkins\":{" .. table.concat(owned, ",") .. "}"

    local equipped = {}
    local ekeys = {}
    for k in pairs(d.equippedSkins) do ekeys[#ekeys + 1] = k end
    table.sort(ekeys)
    for _, k in ipairs(ekeys) do
        equipped[#equipped + 1] = q(k) .. ":" .. q(d.equippedSkins[k])
    end
    parts[#parts + 1] = "\"equippedSkins\":{" .. table.concat(equipped, ",") .. "}"

    return "{" .. table.concat(parts, ",") .. "}"
end

local function Decode(text)
    if type(text) ~= "string" or text == "" then return nil end
    local decode = cjson and cjson.decode or nil
    if decode == nil then return nil end
    local ok, t = pcall(decode, text)
    if ok and type(t) == "table" then return t end
    return nil
end

--- 读取（首次调用从磁盘载入并缓存）
---@return table
function Profile.Load()
    if data_ ~= nil then return data_ end
    data_ = Fresh()
    if IsServerMode and IsServerMode() then return data_ end
    pcall(function()
        if fileSystem == nil or not fileSystem:FileExists(FILE_NAME) then return end
        local f = File(FILE_NAME, FILE_READ)
        if f == nil or not f:IsOpen() then return end
        local text = f:ReadString()
        f:Close()
        local raw = Decode(text)
        if raw then data_ = Sanitize(raw) end
    end)
    return data_
end

--- 写回磁盘（失败静默，不打断游戏）
---@return boolean
function Profile.Save()
    if data_ == nil then return false end
    if IsServerMode and IsServerMode() then return false end
    local ok = pcall(function()
        local f = File(FILE_NAME, FILE_WRITE)
        if f == nil or not f:IsOpen() then return end
        f:WriteString(Encode(data_))
        f:Close()
    end)
    return ok and true or false
end

function Profile.Get()
    return Profile.Load()
end

--- 仅测试用：丢弃内存缓存并重新读盘
function Profile.Reload()
    data_ = nil
    return Profile.Load()
end

-- ----------------------------------------------------------------------------
-- 云存档（TapTap clientCloud）：整包导出 / 导入，按 cloudRev 合并
-- ----------------------------------------------------------------------------

--- 当前云存档版本号（未上云过为 0）
---@return integer
function Profile.GetCloudRev()
    return tonumber(Profile.Load().cloudRev) or 0
end

--- 导出可上云的完整快照（浅拷贝，值类型字段直接复制）
---@return table
function Profile.ExportCloud()
    local d = Profile.Load()
    local snap = {}
    for k, v in pairs(d) do snap[k] = v end
    return snap
end

--- 用云端快照整体替换本地存档并写盘
--- 只应由 CloudRank 在「云端 cloudRev 更高」时调用；服务端模式不落盘
---@param snap table
---@return boolean
function Profile.ImportCloud(snap)
    if type(snap) ~= "table" then return false end
    if IsServerMode and IsServerMode() then return false end
    data_ = Sanitize(snap)
    return Profile.Save()
end

-- ----------------------------------------------------------------------------
-- 设置
-- ----------------------------------------------------------------------------

---@param v number 0..100
function Profile.SetVolume(v)
    local d = Profile.Load()
    d.volume = ClampInt(v, 0, 100, d.volume)
    Profile.Save()
    return d.volume
end

---@param muted boolean
function Profile.SetMuted(muted)
    local d = Profile.Load()
    d.muted = muted == true
    Profile.Save()
    return d.muted
end

---@param enabled boolean
function Profile.SetMusicOn(enabled)
    local d = Profile.Load()
    d.musicOn = enabled == true
    Profile.Save()
    return d.musicOn
end

---@param seen boolean
function Profile.SetTutorialSeen(seen)
    local d = Profile.Load()
    d.tutorialSeen = seen == true
    Profile.Save()
    return d.tutorialSeen
end

-- ----------------------------------------------------------------------------
-- 金币奖励计算（每局结束由 RecordMatch 发放；纯函数便于验证）
-- ----------------------------------------------------------------------------

---@param info table { won:boolean, deposited:integer, stolen:integer, hits:integer }
---@return integer coins
---@return table breakdown { base, win, deposit, steal, hit }
function Profile.CalcReward(info)
    local E = Settings.Economy
    info = info or {}
    local base = E.MatchBase
    local win = info.won == true and E.WinBonus or 0
    local dep = ClampInt(info.deposited, 0, 1000000, 0)
    local stolen = ClampInt(info.stolen, 0, 1000000, 0)
    local hits = ClampInt(info.hits, 0, 1000000, 0)
    local depositCoins = dep * E.PerDeposit
    local stealCoins = stolen * E.PerSteal
    local hitCoins = hits * E.PerHit
    local total = base + win + depositCoins + stealCoins + hitCoins
    if E.MaxReward and total > E.MaxReward then total = E.MaxReward end
    return total, {
        base = base, win = win,
        deposit = depositCoins, steal = stealCoins, hit = hitCoins,
    }
end

--- 单局钻石奖励：参与 +1，胜利再 +1（每局都能拿到，但比金币稀缺得多）
---@param info table { won:boolean }
---@return integer diamonds
function Profile.CalcDiamondReward(info)
    local E = Settings.Economy
    info = info or {}
    local base = E.DiamondBase or 1
    local win = info.won == true and (E.DiamondWinBonus or 1) or 0
    local total = base + win
    local cap = E.MaxDiamondReward or total
    if total > cap then total = cap end
    return total
end

-- ----------------------------------------------------------------------------
-- 轻量战绩留存
-- ----------------------------------------------------------------------------

--- 一局结束后记录；返回最新快照（含本局是否刷新最佳连胜 / 最高入库 / 金币奖励）
---@param info table { won:boolean, deposited:integer, stolen?:integer, hits?:integer, charId:string }
---@return table
function Profile.RecordMatch(info)
    local d = Profile.Load()
    info = info or {}
    local prevBestStreak = d.bestStreak
    local prevBestDeposited = d.bestDeposited
    d.games = d.games + 1
    if info.won then
        d.wins = d.wins + 1
        d.streak = d.streak + 1
        if d.streak > d.bestStreak then d.bestStreak = d.streak end
    else
        d.losses = d.losses + 1
        d.streak = 0
    end
    local dep = ClampInt(info.deposited, 0, 1000000, 0)
    local stolen = ClampInt(info.stolen, 0, 1000000, 0)
    local hits = ClampInt(info.hits, 0, 1000000, 0)
    d.totalDeposited = d.totalDeposited + dep
    if dep > d.bestDeposited then d.bestDeposited = dep end
    if type(info.charId) == "string" and info.charId ~= "" then
        d.charUses[info.charId] = (d.charUses[info.charId] or 0) + 1
    end
    local earned, reward = Profile.CalcReward(info)
    d.coins = math.min(1000000000, d.coins + earned)
    d.totalEarned = math.min(1000000000, d.totalEarned + earned)
    local diamonds = Profile.CalcDiamondReward(info)
    d.diamonds = math.min(1000000000, (d.diamonds or 0) + diamonds)
    d.totalDiamonds = math.min(1000000000, (d.totalDiamonds or 0) + diamonds)
    -- 本局经验：参与 + 胜利 + 入库/抢帽/命中；每日首胜额外加成（本地记录日期）
    local P = Settings.Progression
    local expMatch = P.MatchBase + (info.won and P.WinBonus or 0)
        + dep * P.PerDeposit + stolen * P.PerSteal + hits * P.PerHit
    local today = (os.date and os.date("%Y%m%d")) or "0"
    local firstWinToday = info.won == true and d.lastFirstWinDay ~= today
    if firstWinToday then
        expMatch = expMatch + P.DailyFirstWinBonus
        d.lastFirstWinDay = today
    end
    local expRes = Profile.AddExp(expMatch)
    -- 只有排位局计排位分；联机排位局由服务端权威结算（见 network/Server.lua），
    -- 客户端不再本地加减分。缺省 mode 视为排位，保持旧存档/旧验证脚本行为不变。
    local ranked = nil
    if info.mode == nil or info.mode == "ranked" then
        ranked = Profile.ApplyRankedResult(info.won == true)
    end
    -- 排位奖励：单局奖励 + 晋升一次性奖励（幂等键 = 赛季:晋升段位）
    local rewardInfo = nil
    if ranked ~= nil then
        local tierId = ranked.tierId
        local matchReward = RewardService.MatchReward(tierId, info.won == true)
        local g1 = Profile.GrantReward(matchReward)
        local g2 = nil
        if ranked.tierUp == true then
            local promo = RewardService.PromotionReward(tierId)
            promo.rewardKey = string.format("promotion:%s:%s", tostring(ranked.season), tierId)
            g2 = Profile.GrantReward(promo)
        end
        rewardInfo = {
            matchCoins = g1.coins, matchDiamonds = g1.diamonds,
            promoted = g2 ~= nil and g2.granted == true,
            promoCoins = g2 and g2.coins or 0,
            promoDiamonds = g2 and g2.diamonds or 0,
            promoItems = g2 and g2.items or {},
        }
    end
    Profile.Save()
    return {
        won = info.won == true,
        games = d.games,
        wins = d.wins,
        losses = d.losses,
        streak = d.streak,
        bestStreak = d.bestStreak,
        deposited = dep,
        bestDeposited = d.bestDeposited,
        newBestStreak = info.won == true and d.bestStreak > prevBestStreak,
        newBestDeposited = dep > prevBestDeposited,
        coins = d.coins,
        coinsEarned = earned,
        totalEarned = d.totalEarned,
        diamonds = d.diamonds,
        diamondsEarned = diamonds,
        totalDiamonds = d.totalDiamonds,
        expEarned = expMatch,
        level = expRes.level,
        leveledUp = expRes.leveledUp,
        expToNext = Profile.GetExpToNext(),
        reward = reward,
        ranked = ranked,
        rankReward = rewardInfo,
    }
end

--- 当前留存快照
---@return table
function Profile.Records()
    local d = Profile.Load()
    return {
        games = d.games, wins = d.wins, losses = d.losses,
        streak = d.streak, bestStreak = d.bestStreak,
        bestDeposited = d.bestDeposited, totalDeposited = d.totalDeposited,
        coins = d.coins, totalEarned = d.totalEarned,
        diamonds = d.diamonds or 0, totalDiamonds = d.totalDiamonds or 0,
        wheelSpins = d.wheelSpins or 0,
        level = d.level, exp = d.exp,
        expToNext = Profile.GetExpToNext(),
    }
end

-- ----------------------------------------------------------------------------
-- 排位赛（段位 / 积分 / 连胜 / 赛季）
-- ----------------------------------------------------------------------------

--- 当前排位快照
---@return table
function Profile.GetRanked()
    local d = Profile.Load()
    local tier, idx = Ranked.TierOf(d.rankedPoints or 0)
    return {
        points = d.rankedPoints or 0,
        wins = d.rankedWins or 0,
        losses = d.rankedLosses or 0,
        streak = d.rankedStreak or 0,
        season = d.rankedSeason or 0,
        tier = tier,
        tierId = tier.id,
        tierName = tier.name,
        tierColor = tier.color,
        tierIndex = idx,
    }
end

--- 记录一局排位结果；返回快照（含本局积分变化 / 段位升降 / 连胜）
---@param won boolean
---@param now? number
---@return table
function Profile.ApplyRankedResult(won, now)
    local d = Profile.Load()
    local season = Ranked.SeasonInfo(now).seasonId
    if (d.rankedSeason or 0) ~= season then
        -- 赛季切换：先按旧赛季最终段位结算上一赛季奖励（幂等），再重置积分/连胜
        Profile.ClaimSeasonReward(now)
        local fresh = Ranked.ResetSeason()
        d.rankedPoints = fresh.rankedPoints
        d.rankedWins = 0
        d.rankedLosses = 0
        d.rankedStreak = 0
        d.rankedSeason = season
    end
    local res = Ranked.ApplyResult(d.rankedPoints, won == true, d.rankedStreak)
    d.rankedPoints = res.points
    d.rankedStreak = res.newStreak
    if won == true then
        d.rankedWins = d.rankedWins + 1
    else
        d.rankedLosses = d.rankedLosses + 1
    end
    d.rankedSeason = season
    Profile.Save()
    return {
        points = res.points,
        delta = res.delta,
        tier = res.tier,
        tierId = res.tierId,
        tierName = res.tierName,
        tierUp = res.tierUp,
        tierDown = res.tierDown,
        streak = res.newStreak,
        wins = d.rankedWins,
        losses = d.rankedLosses,
        season = season,
    }
end

--- 清空排位进度（测试 / 重置排位用）
---@return table
function Profile.ResetRanked()
    local d = Profile.Load()
    local fresh = Ranked.ResetSeason()
    d.rankedPoints = fresh.rankedPoints
    d.rankedWins = 0
    d.rankedLosses = 0
    d.rankedStreak = 0
    d.rankedSeason = Ranked.SeasonInfo(os.time()).seasonId
    Profile.Save()
    return Profile.GetRanked()
end

--- 用服务端权威结算结果覆盖本地排位字段（联机排位局用；客户端不改分）
---@param t table { points, wins, losses, streak, season, delta, tierUp, tierDown }
---@return table 覆盖后的排位快照
function Profile.SetRankedFromServer(t)
    local d = Profile.Load()
    if type(t) ~= "table" then return Profile.GetRanked() end
    -- 服务端跨赛季覆盖前，先按本地保存的旧赛季最终段位结算上一赛季奖励（幂等），再覆盖排位字段
    local serverSeason = ClampInt(t.season, 0, 1000000000, d.rankedSeason or 0)
    if (d.rankedSeason or 0) ~= serverSeason then
        Profile.ClaimSeasonReward()
    end
    d.rankedPoints = ClampInt(t.points, 0, 1000000000, d.rankedPoints or 0)
    d.rankedWins = ClampInt(t.wins, 0, 100000000, d.rankedWins or 0)
    d.rankedLosses = ClampInt(t.losses, 0, 100000000, d.rankedLosses or 0)
    d.rankedStreak = ClampInt(t.streak, 0, 100000000, d.rankedStreak or 0)
    d.rankedSeason = ClampInt(t.season, 0, 1000000000, d.rankedSeason or 0)
    Profile.Save()
    local snap = Profile.GetRanked()
    snap.delta = tonumber(t.delta) or 0
    snap.tierUp = t.tierUp == true
    snap.tierDown = t.tierDown == true
    return snap
end

-- ----------------------------------------------------------------------------
-- 赛季结算奖励（幂等：同一赛季号 + 段位只发一次）
-- ----------------------------------------------------------------------------

--- 当前赛季号（缺省 os.time()，测试可注入 now）
---@param now? number
---@return integer
function Profile.CurrentSeason(now)
    return Ranked.SeasonInfo(now).seasonId
end

--- 上一赛季是否留有待领取的结算奖励。
--- 仍在本赛季 / 本赛季没打过排位 / 已领取，均返回 false。
---@param now? number
---@return boolean pending
---@return table status { season, tierId, tierName, played, claimed }
function Profile.HasPendingSeasonReward(now)
    local d = Profile.Load()
    local season = Ranked.SeasonInfo(now).seasonId
    local storedSeason = d.rankedSeason or 0
    local played = (d.rankedWins or 0) + (d.rankedLosses or 0) > 0
    if storedSeason == season or not played then
        return false, { season = storedSeason, tierId = nil, tierName = nil, played = played, claimed = false }
    end
    local tier = Ranked.TierOf(d.rankedPoints or 0)
    local reward = RewardService.SeasonReward(tier.id, storedSeason)
    local claimed = Profile.IsRewardClaimed(reward.rewardKey)
    return not claimed, { season = storedSeason, tierId = tier.id, tierName = tier.name, played = played, claimed = claimed }
end

--- 领取赛季结算奖励：赛季结束时按最终段位发一次。
--- 幂等键 = 赛季号 + 段位（见 RewardService.SeasonReward），重复调用返回 already_claimed，不重复发奖。
--- 触发入口（调用时机）：
---   ① 进入主菜单 / 启动游戏时（Profile.Load 之后）调用一次，补发跨赛季期间漏掉的结算；
---   ② 每局排位结算前后作为兜底——ApplyRankedResult 检测到赛季切换时内部已先调一次。
--- 结算口径：按存档中保存的旧赛季最终段位；本赛季还没打过排位（胜+负=0）则不发。
---@param now? number 秒级时间戳（缺省 os.time()，测试可注入）
---@return table { granted, reason, season, tierId, tierName, coins, diamonds, items }
function Profile.ClaimSeasonReward(now)
    local d = Profile.Load()
    local season = Ranked.SeasonInfo(now).seasonId
    local storedSeason = d.rankedSeason or 0
    local played = (d.rankedWins or 0) + (d.rankedLosses or 0) > 0
    if storedSeason == season then
        return { granted = false, reason = "season_active", season = storedSeason,
                 tierId = nil, tierName = nil, coins = 0, diamonds = 0, items = {} }
    end
    if not played then
        return { granted = false, reason = "no_rank_matches", season = storedSeason,
                 tierId = nil, tierName = nil, coins = 0, diamonds = 0, items = {} }
    end
    local tier = Ranked.TierOf(d.rankedPoints or 0)
    local reward = RewardService.SeasonReward(tier.id, storedSeason)
    if Profile.IsRewardClaimed(reward.rewardKey) then
        return { granted = false, reason = "already_claimed", season = storedSeason,
                 tierId = tier.id, tierName = tier.name, coins = 0, diamonds = 0, items = {} }
    end
    local grant = Profile.GrantReward(reward)
    return { granted = grant.granted, reason = grant.reason, season = storedSeason,
             tierId = tier.id, tierName = tier.name, coins = grant.coins,
             diamonds = grant.diamonds, items = grant.items }
end

-- ----------------------------------------------------------------------------
-- 排位奖励发放（幂等）与钻石兑金币
-- ----------------------------------------------------------------------------

function Profile.IsRewardClaimed(rewardKey)
    if type(rewardKey) ~= "string" or rewardKey == "" then return false end
    return (Profile.Load().claimedRewards or {})[rewardKey] == true
end

--- 发放奖励；result 结构同 RewardService 返回值。返回 { granted, reason, coins, diamonds, items }
function Profile.GrantReward(result)
    local d = Profile.Load()
    result = result or {}
    local key = result.rewardKey
    if type(key) == "string" and key ~= "" then
        if (d.claimedRewards or {})[key] == true then
            return { granted = false, reason = "already_claimed", coins = 0, diamonds = 0, items = {} }
        end
        d.claimedRewards = d.claimedRewards or {}
        d.claimedRewards[key] = true
    end
    local coins = math.max(0, math.floor(tonumber(result.coins) or 0))
    local diamonds = math.max(0, math.floor(tonumber(result.diamonds) or 0))
    d.coins = math.min(1000000000, d.coins + coins)
    d.totalEarned = math.min(1000000000, d.totalEarned + coins)
    if diamonds > 0 then
        d.diamonds = math.min(1000000000, (d.diamonds or 0) + diamonds)
        d.totalDiamonds = math.min(1000000000, (d.totalDiamonds or 0) + diamonds)
    end
    local items = {}
    for _, it in ipairs(result.items or {}) do
        if it.kind == "skin" and Settings.FindSkin ~= nil and Settings.FindSkin(it.id) ~= nil then
            d.ownedSkins[it.id] = true
            items[#items + 1] = it
        end
    end
    Profile.Save()
    return { granted = true, reason = result.reason or "reward", coins = coins, diamonds = diamonds, items = items }
end

--- 钻石兑金币（单向；每日/每周上限由 RewardService 校验）
---@return table|nil res
---@return string reason
function Profile.ExchangeDiamonds(amount)
    local d = Profile.Load()
    local today = os.date("%Y%m%d")
    local week = os.date("%Y%U")
    d.exchangeDaily = d.exchangeDaily or { date = "", diamonds = 0 }
    d.exchangeWeekly = d.exchangeWeekly or { week = "", diamonds = 0 }
    if d.exchangeDaily.date ~= today then d.exchangeDaily = { date = today, diamonds = 0 } end
    if d.exchangeWeekly.week ~= week then d.exchangeWeekly = { week = week, diamonds = 0 } end
    local res = RewardService.ExchangeDiamonds(amount, d.exchangeDaily.diamonds, d.exchangeWeekly.diamonds)
    if res.reason ~= "exchange" then return nil, res.reason end
    local n = math.floor(tonumber(amount) or 0)
    if (d.diamonds or 0) < n then return nil, "insufficient" end
    d.diamonds = (d.diamonds or 0) - n
    d.exchangeDaily.diamonds = d.exchangeDaily.diamonds + n
    d.exchangeWeekly.diamonds = d.exchangeWeekly.diamonds + n
    d.coins = math.min(1000000000, d.coins + res.coins)
    d.totalEarned = math.min(1000000000, d.totalEarned + res.coins)
    Profile.Save()
    return res, "ok"
end

--- 当前兑换额度使用情况
function Profile.GetExchangeUsage()
    local d = Profile.Load()
    local today = os.date("%Y%m%d")
    local week = os.date("%Y%U")
    local daily = (d.exchangeDaily and d.exchangeDaily.date == today) and (d.exchangeDaily.diamonds or 0) or 0
    local weekly = (d.exchangeWeekly and d.exchangeWeekly.week == week) and (d.exchangeWeekly.diamonds or 0) or 0
    local E = Settings.Rewards.Exchange
    return { daily = daily, weekly = weekly, dailyLeft = E.DailyDiamonds - daily, weeklyLeft = E.WeeklyDiamonds - weekly }
end

-- ----------------------------------------------------------------------------
-- 头像框（纯本地外观：拥有 / 装备 / 存档往返）
-- ----------------------------------------------------------------------------
function Profile.FindFrame(frameId)
    return Settings.FindFrame(frameId)
end

function Profile.OwnsFrame(frameId)
    local f = Profile.FindFrame(frameId)
    if f == nil then return false end
    if f.default == true then return true end
    if (Profile.Load().ownedFrames or {})[frameId] == true then return true end
    -- 等级解锁：达到 minLevel 即视为拥有（升级时 AddExp 也会落盘）
    if type(f.minLevel) == "number" and Profile.GetLevel() >= f.minLevel then return true end
    return false
end

--- 购买金币头像框（不自动装备）
function Profile.BuyFrame(frameId)
    local f = Profile.FindFrame(frameId)
    if f == nil then return false, "unknown" end
    if (f.price or 0) <= 0 then return true, "free" end
    local d = Profile.Load()
    if (d.ownedFrames or {})[frameId] == true then return true, "owned" end
    if d.coins < f.price then return false, "insufficient" end
    d.coins = d.coins - f.price
    d.ownedFrames = d.ownedFrames or {}
    d.ownedFrames[frameId] = true
    Profile.Save()
    return true, "bought"
end

function Profile.GrantFrame(frameId)
    local f = Profile.FindFrame(frameId)
    if f == nil then return false, "unknown" end
    local d = Profile.Load()
    d.ownedFrames = d.ownedFrames or {}
    if d.ownedFrames[frameId] == true then return true, "already" end
    d.ownedFrames[frameId] = true
    Profile.Save()
    return true, "granted"
end

function Profile.EquipFrame(frameId)
    local f = Profile.FindFrame(frameId)
    if f == nil then return false, "unknown" end
    if not Profile.OwnsFrame(frameId) then return false, "not_owned" end
    local d = Profile.Load()
    d.equippedFrame = frameId
    Profile.Save()
    return true, "equipped"
end

function Profile.GetEquippedFrame()
    local d = Profile.Load()
    local fid = d.equippedFrame
    local f = Profile.FindFrame(fid)
    if f ~= nil and Profile.OwnsFrame(fid) then return fid end
    return "wood"
end

function Profile.GetFrames()
    local out = {}
    local equipped = Profile.GetEquippedFrame()
    for _, f in ipairs(Settings.AvatarFrames) do
        out[#out + 1] = {
            id = f.id, name = f.name, path = f.path, rarity = f.rarity,
            desc = f.desc or "", price = f.price or 0,
            owned = Profile.OwnsFrame(f.id),
            equipped = f.id == equipped,
        }
    end
    return out
end

-- ----------------------------------------------------------------------------
-- 等级 / 经验（本地轻量留存，不发联机同步字段）
-- ----------------------------------------------------------------------------
---@return integer
function Profile.GetLevel()
    return Profile.Load().level
end
---@return integer
function Profile.GetExp()
    return Profile.Load().exp
end
---@return integer 升到下一级所需经验；满级返回 0
function Profile.GetExpToNext()
    local P = Settings.Progression
    local lvl = Profile.Load().level
    if lvl >= P.MaxLevel then return 0 end
    return P.BaseExp + (lvl - 1) * P.ExpPerLevel
end
--- 加经验；自动处理连升与满级溢出（满级后经验清零，不再累积）。
---@param n integer
---@return table { level:integer, leveledUp:boolean, gained:integer }
function Profile.AddExp(n)
    local d = Profile.Load()
    local P = Settings.Progression
    local gained = ClampInt(n, 0, 1000000000, 0)
    local leveledUp = false
    d.exp = d.exp + gained
    while d.level < P.MaxLevel do
        local need = P.BaseExp + (d.level - 1) * P.ExpPerLevel
        if d.exp < need then break end
        d.exp = d.exp - need
        d.level = d.level + 1
        leveledUp = true
    end
    if d.level >= P.MaxLevel then d.exp = 0 end
    -- 升级自动解锁对应等级的头像框（minLevel 达标即永久拥有）
    if leveledUp then
        for _, f in ipairs(Settings.AvatarFrames or {}) do
            if type(f.minLevel) == "number" and d.level >= f.minLevel then
                d.ownedFrames = d.ownedFrames or {}
                d.ownedFrames[f.id] = true
            end
        end
    end
    Profile.Save()
    return { level = d.level, leveledUp = leveledUp, gained = gained }
end

-- ----------------------------------------------------------------------------
-- 金币 / 皮肤商店
-- ----------------------------------------------------------------------------

---@return integer
function Profile.GetCoins()
    return Profile.Load().coins
end

--- 增加金币（奖励/验证用）；返回最新金币数
---@param amount integer
---@return integer
function Profile.AddCoins(amount)
    local n = ClampInt(amount, 0, 1000000000, 0)
    local d = Profile.Load()
    d.coins = math.min(1000000000, d.coins + n)
    if n > 0 then
        d.totalEarned = math.min(1000000000, d.totalEarned + n)
    end
    Profile.Save()
    return d.coins
end

---@param skinId string|nil
---@return boolean
function Profile.IsSkinOwned(skinId)
    local skin = Settings.FindSkin(skinId)
    if skin == nil then return false end
    if skin.price <= 0 then return true end
    return Profile.Load().ownedSkins[skinId] == true
end

--- 购买皮肤（不自动装备）；返回 ok, reason
---@param skinId string
---@return boolean ok
---@return string reason "bought"|"owned"|"free"|"insufficient"|"unknown"
function Profile.BuySkin(skinId)
    local skin = Settings.FindSkin(skinId)
    if skin == nil then return false, "unknown" end
    if skin.price <= 0 then return true, "free" end
    local d = Profile.Load()
    if d.ownedSkins[skinId] == true then return true, "owned" end
    if d.coins < skin.price then return false, "insufficient" end
    d.coins = d.coins - skin.price
    d.ownedSkins[skinId] = true
    Profile.Save()
    return true, "bought"
end

--- 装备已拥有皮肤（免费经典皮肤始终可用）；返回 ok, reason
---@param skinId string
---@return boolean ok
---@return string reason "equipped"|"not_owned"|"unknown"
function Profile.EquipSkin(skinId)
    local skin = Settings.FindSkin(skinId)
    if skin == nil then return false, "unknown" end
    if not Profile.IsSkinOwned(skinId) then return false, "not_owned" end
    local d = Profile.Load()
    if skin.price <= 0 then
        d.equippedSkins[skin.charId] = nil
    else
        d.equippedSkins[skin.charId] = skinId
    end
    Profile.Save()
    return true, "equipped"
end

--- 角色当前装备的皮肤 id（始终返回有效皮肤：默认经典）
---@param charId string
---@return string skinId
function Profile.GetEquippedSkinId(charId)
    local d = Profile.Load()
    local sid = d.equippedSkins[charId]
    local skin = Settings.FindSkin(sid)
    if skin ~= nil and skin.charId == charId and Profile.IsSkinOwned(sid) then
        return sid
    end
    return Settings.DefaultSkinFor(charId).id
end

--- 重置金币/钻石/皮肤/转盘进度（保留音量/引导/生涯战绩；测试与“清空养成”用）
function Profile.ResetProgress()
    local d = Profile.Load()
    d.coins = 0
    d.totalEarned = 0
    d.diamonds = 0
    d.totalDiamonds = 0
    d.wheelSpins = 0
    d.level = 1
    d.exp = 0
    d.lastFirstWinDay = nil
    d.ownedSkins = {}
    d.equippedSkins = {}
    d.claimedRewards = {}
    d.exchangeDaily = { date = "", diamonds = 0 }
    d.exchangeWeekly = { week = "", diamonds = 0 }
    d.ownedFrames = {}
    d.equippedFrame = "wood"
    d.wheelTickets = 0
    Profile.Save()
    return d
end

-- ----------------------------------------------------------------------------
-- 钻石 / 幸运转盘
-- ----------------------------------------------------------------------------

---@return integer
function Profile.GetDiamonds()
    return Profile.Load().diamonds or 0
end

--- 增加钻石（奖励/验证用）；返回最新钻石数
---@param amount integer
---@param countAsTotal? boolean 默认 true 计入累计获得
---@return integer
function Profile.AddDiamonds(amount, countAsTotal)
    local n = ClampInt(amount, 0, 1000000000, 0)
    local d = Profile.Load()
    d.diamonds = math.min(1000000000, (d.diamonds or 0) + n)
    if n > 0 and countAsTotal ~= false then
        d.totalDiamonds = math.min(1000000000, (d.totalDiamonds or 0) + n)
    end
    Profile.Save()
    return d.diamonds
end

--- 转盘免费券数量（广告位发放；单抽优先消耗，等同 0 钻石单抽）
---@return integer
function Profile.WheelTickets()
    return ClampInt(Profile.Load().wheelTickets, 0, 1000000000, 0)
end

--- 增加转盘免费券；返回最新券数
---@param n integer 张数（负数按 0 处理）
---@return integer
function Profile.AddWheelTickets(n)
    local add = ClampInt(n, 0, 1000000000, 0)
    local d = Profile.Load()
    d.wheelTickets = math.min(1000000000, (d.wheelTickets or 0) + add)
    Profile.Save()
    return d.wheelTickets
end

--- 消耗一张免费券；有券则 -1 返回 true，无券返回 false
---@return boolean
function Profile.ConsumeWheelTicket()
    local d = Profile.Load()
    if (d.wheelTickets or 0) <= 0 then return false end
    d.wheelTickets = d.wheelTickets - 1
    Profile.Save()
    return true
end

--- 转盘随机源注入（测试用；传 nil 恢复默认 math.random）
---@param fn fun(): number|nil 返回 [0,1) 浮点
function Profile.SetWheelRandom(fn)
    wheelRandom_ = type(fn) == "function" and fn or nil
end

local function WheelRandom()
    local r = wheelRandom_ and wheelRandom_() or math.random()
    r = tonumber(r) or 0
    if r < 0 then r = 0 end
    if r >= 1 then r = 0.999999 end
    return r
end

--- 按权重抽一个扇区下标（1..#Prizes）
---@return integer
local function RollPrizeIndex()
    local W = Settings.Wheel
    local total = 0
    for _, p in ipairs(W.Prizes) do total = total + (p.weight or 1) end
    local r = WheelRandom() * total
    local acc = 0
    for i, p in ipairs(W.Prizes) do
        acc = acc + (p.weight or 1)
        if r < acc then return i end
    end
    return #W.Prizes
end

--- 随机挑一款尚未拥有的付费皮肤（集齐返回 nil）
---@return table|nil
local function RollUnownedPaidSkin()
    local pool = {}
    for _, s in ipairs(Settings.Skins) do
        if s.price > 0 and not Profile.IsSkinOwned(s.id) then
            pool[#pool + 1] = s
        end
    end
    if #pool == 0 then return nil end
    local idx = math.floor(WheelRandom() * #pool) + 1
    if idx < 1 then idx = 1 elseif idx > #pool then idx = #pool end
    return pool[idx]
end

--- 已集齐时：随机挑一款付费皮肤作为重复折算的档位依据（全部已拥有，取任意一款档位价格）
---@return table|nil
local function RollPaidSkinForDup()
    local pool = {}
    for _, s in ipairs(Settings.Skins) do
        if s.price > 0 then
            pool[#pool + 1] = s
        end
    end
    if #pool == 0 then return nil end
    local idx = math.floor(WheelRandom() * #pool) + 1
    if idx < 1 then idx = 1 elseif idx > #pool then idx = #pool end
    return pool[idx]
end

--- 幸运转盘抽奖（消耗钻石，抽角色皮肤 / 金币 / 钻石）
---@param count? integer 1=单抽 / 10=十连
---@param free? boolean true=UI 已消耗 1 张转盘券的免费单抽（不扣钻石；十连不支持免费）
---@return table|nil result { results, prize, count, cost, coins, diamonds, coinsWon, diamondsWon }
---@return string reason "ok"|"insufficient"
function Profile.SpinWheel(count, free)
    local W = Settings.Wheel
    local n = (count == 10) and 10 or 1
    local cost = (n == 10) and (W.Cost10 or W.Cost * 10) or W.Cost
    if free == true and n == 1 then cost = 0 end
    local d = Profile.Load()
    d.diamonds = d.diamonds or 0
    d.totalDiamonds = d.totalDiamonds or 0
    if d.diamonds < cost then
        return nil, "insufficient"
    end
    d.diamonds = d.diamonds - cost
    local results = {}
    local coinsWon, diamondsWon = 0, 0
    for _ = 1, n do
        local idx = RollPrizeIndex()
        local p = W.Prizes[idx]
        local seg = idx - 1
        local res = {
            index = idx,
            segment = seg,
            prizeId = p.id,
            kind = p.kind,
            label = p.label,
            amount = p.amount or 0,
            angle = seg * (360 / #W.Prizes) + (180 / #W.Prizes),
        }
        if p.kind == "coins" then
            local amt = math.max(0, math.floor(p.amount or 0))
            d.coins = math.min(1000000000, d.coins + amt)
            d.totalEarned = math.min(1000000000, d.totalEarned + amt)
            res.coins = amt
            coinsWon = coinsWon + amt
        elseif p.kind == "diamonds" then
            local amt = math.max(0, math.floor(p.amount or 0))
            d.diamonds = math.min(1000000000, d.diamonds + amt)
            d.totalDiamonds = math.min(1000000000, d.totalDiamonds + amt)
            res.diamonds = amt
            diamondsWon = diamondsWon + amt
        elseif p.kind == "skin" then
            local skin = RollUnownedPaidSkin()
            if skin ~= nil then
                d.ownedSkins[skin.id] = true
                res.skinId = skin.id
                res.skinName = skin.name
                res.charId = skin.charId
            else
                -- 已集齐：按代表付费皮肤的档位价格 × 重复折算率折算金币
                local dupSkin = RollPaidSkinForDup()
                local tier = Settings.SkinTier(dupSkin and dupSkin.tier)
                local rate = W.SkinDuplicateRate or 0.1
                local amt = math.floor((tier.price or 0) * rate)
                if amt < 0 then amt = 0 end
                d.coins = math.min(1000000000, d.coins + amt)
                d.totalEarned = math.min(1000000000, d.totalEarned + amt)
                res.duplicate = true
                res.coins = amt
                res.label = string.format("重复皮肤折算 %d 金币", amt)
                coinsWon = coinsWon + amt
            end
        end
        results[#results + 1] = res
    end
    d.wheelSpins = (d.wheelSpins or 0) + n
    Profile.Save()
    local main = results[#results]
    return {
        results = results,
        prize = main,
        count = n,
        cost = cost,
        coins = d.coins,
        diamonds = d.diamonds,
        coinsWon = coinsWon,
        diamondsWon = diamondsWon,
    }, "ok"
end

return Profile
