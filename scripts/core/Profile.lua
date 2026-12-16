-- ============================================================================
-- Profile.lua — 本地设置与轻量留存（音量/静音/新手引导已读/生涯战绩）
-- 走 UrhoX 的 File 存档 API（项目 + 用户隔离，服务器模式自动跳过）。
-- 所有读写都 pcall 兜底：存档损坏/不可用时退回默认值，不影响对局。
-- 服务端（IsServerMode）不读写文件，只返回内存默认值。
-- ============================================================================

local Profile = {}

local FILE_NAME = "snowhat_profile.json"

local DEFAULT = {
    volume = 70,
    muted = false,
    tutorialSeen = false,
    games = 0,
    wins = 0,
    losses = 0,
    streak = 0,
    bestStreak = 0,
    bestDeposited = 0,
    totalDeposited = 0,
    charUses = {},
}

local data_ = nil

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
    return d
end

-- 手写 JSON 序列化（只有扁平字段 + 一层 charUses，避免依赖 cjson 是否可用）
local function Encode(d)
    local function q(s)
        s = tostring(s):gsub("\\", "\\\\"):gsub("\"", "\\\"")
        return "\"" .. s .. "\""
    end
    local parts = {
        "\"volume\":" .. tostring(d.volume),
        "\"muted\":" .. (d.muted and "true" or "false"),
        "\"tutorialSeen\":" .. (d.tutorialSeen and "true" or "false"),
        "\"games\":" .. tostring(d.games),
        "\"wins\":" .. tostring(d.wins),
        "\"losses\":" .. tostring(d.losses),
        "\"streak\":" .. tostring(d.streak),
        "\"bestStreak\":" .. tostring(d.bestStreak),
        "\"bestDeposited\":" .. tostring(d.bestDeposited),
        "\"totalDeposited\":" .. tostring(d.totalDeposited),
    }
    local uses = {}
    local keys = {}
    for k in pairs(d.charUses) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        uses[#uses + 1] = q(k) .. ":" .. tostring(d.charUses[k])
    end
    parts[#parts + 1] = "\"charUses\":{" .. table.concat(uses, ",") .. "}"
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

---@param seen boolean
function Profile.SetTutorialSeen(seen)
    local d = Profile.Load()
    d.tutorialSeen = seen == true
    Profile.Save()
    return d.tutorialSeen
end

-- ----------------------------------------------------------------------------
-- 轻量战绩留存
-- ----------------------------------------------------------------------------

--- 一局结束后记录；返回最新快照（含本局是否刷新最佳连胜 / 最高入库）
---@param info table { won:boolean, deposited:integer, charId:string }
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
    }
end

return Profile
