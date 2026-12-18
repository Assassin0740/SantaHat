-- ============================================================================
-- Profile.lua — 本地设置与轻量留存（音量/静音/新手引导已读/生涯战绩/金币/皮肤）
-- 走 UrhoX 的 File 存档 API（项目 + 用户隔离，服务器模式自动跳过）。
-- 所有读写都 pcall 兜底：存档损坏/不可用时退回默认值，不影响对局。
-- 服务端（IsServerMode）不读写文件，只返回内存默认值。
-- ============================================================================

local Settings = require("config.Settings")

local Profile = {}

local FILE_NAME = "snowhat_profile.json"

local DEFAULT = {
    volume = 70,
    muted = true,         -- 打开游戏默认静音（不主动外放）；可在暂停设置里手动开
    musicOn = false,      -- 背景音乐默认关闭（打开游戏不吵）；可在暂停设置里开启
    audioRev = 2,         -- 混音默认值版本：旧存档（缺少此字段）会被迁移为静音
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
    ownedSkins = {},
    equippedSkins = {},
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
    if raw.audioRev ~= 2 then
        -- 旧版本存档可能把 muted 存成 false；升级后首次打开默认静音
        d.muted = true
    end
    d.audioRev = 2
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
    if type(raw.ownedSkins) == "table" then
        for k, v in pairs(raw.ownedSkins) do
            if type(k) == "string" and v == true then
                d.ownedSkins[k] = true
            end
        end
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
        reward = reward,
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
    }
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
    d.ownedSkins = {}
    d.equippedSkins = {}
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

--- 幸运转盘抽奖（消耗钻石，抽角色皮肤 / 金币 / 钻石）
---@param count? integer 1=单抽 / 10=十连
---@return table|nil result { results, prize, count, cost, coins, diamonds, coinsWon, diamondsWon }
---@return string reason "ok"|"insufficient"
function Profile.SpinWheel(count)
    local W = Settings.Wheel
    local n = (count == 10) and 10 or 1
    local cost = (n == 10) and (W.Cost10 or W.Cost * 10) or W.Cost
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
                local amt = W.SkinDuplicateCoins or 120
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
