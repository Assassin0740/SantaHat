-- ============================================================================
-- CloudRank.lua — 排位积分 / 生涯存档的 TapTap 云端同步（客户端 clientCloud）
--
-- 解决三件事：
--   1. 排位积分上云，删游戏重装后同一 TapTap 账号能把积分和生涯读回来
--   2. 全服天梯榜（基于 iscores 整数排序，跨玩家共享）
--   3. 本地存档与云端存档按 cloudRev 单调版本号合并，云端更新才覆盖本地
--
-- 只在客户端跑（Standalone / Client）。服务端模式或未登录时 Available() 为 false，
-- 所有接口直接回调失败，本地 Profile 存档照常工作，不影响对局。
--
-- 云变量 key：
--   snowhat_profile_v1        Set  → values  完整生涯快照（重装恢复用）
--   snowhat_rp_<seasonId>     SetInt → iscores 本赛季排位积分（天梯榜排序键）
--   snowhat_rw_<seasonId>     SetInt → iscores 本赛季排位胜场（天梯榜附加字段）
-- ============================================================================

local Profile = require("core.Profile")
local Ranked = require("game.Ranked")

local CloudRank = {}

local KEY_PROFILE = "snowhat_profile_v1"
local KEY_RP = "snowhat_rp_"
local KEY_RW = "snowhat_rw_"

-- 运行期状态（供 UI / 验证脚本读取）
CloudRank.state = {
    available = false,
    userId = nil,
    pulled = false,
    restored = false,
    pushed = false,
    lastError = nil,
}

-- 测试注入：CloudRank._SetCloud(mock) 用 mock 顶替真实 clientCloud；
-- CloudRank._SetCloud(nil, true) 强制视为「无云」（不碰真实云端）
local mockCloud_ = nil
local forceDisabled_ = false

local function Cloud()
    if forceDisabled_ then return nil end
    if mockCloud_ ~= nil then return mockCloud_ end
    return clientCloud
end

local function NicknameFn()
    return GetUserNickname
end

--- 权威时间：优先服务器时间（改系统时间无效），拿不到再退回本地时钟
---@return integer sec
---@return boolean authoritative
local function Now()
    local hostCommon = common
    if hostCommon ~= nil and type(hostCommon.get_server_time) == "function" then
        local ok, sec = pcall(hostCommon.get_server_time)
        if ok and type(sec) == "number" and sec > 0 then
            return math.floor(sec), true
        end
    end
    return os.time(), false
end

--- 当前赛季号（与 Ranked.SeasonInfo 同口径）
---@return integer
---@return boolean authoritative
function CloudRank.SeasonId()
    local sec, auth = Now()
    return Ranked.SeasonInfo(sec).seasonId, auth
end

---@return string
function CloudRank.RankKey()
    local season = CloudRank.SeasonId()
    return KEY_RP .. tostring(season)
end

---@return string
function CloudRank.WinsKey()
    local season = CloudRank.SeasonId()
    return KEY_RW .. tostring(season)
end

--- 云服务是否可用（已登录且 clientCloud 存在）
---@return boolean
function CloudRank.Available()
    local c = Cloud()
    if c == nil then
        CloudRank.state.available = false
        CloudRank.state.userId = nil
        return false
    end
    local uid = c.userId
    if type(uid) ~= "number" or uid <= 0 then
        CloudRank.state.available = false
        CloudRank.state.userId = nil
        return false
    end
    CloudRank.state.available = true
    CloudRank.state.userId = uid
    return true
end

local function Fail(cb, why)
    CloudRank.state.lastError = tostring(why)
    if cb then cb(false, tostring(why)) end
end

--- 把本地存档整包推上云（一次 BatchSet = 一个写请求）
--- rev 只在云端确认成功后才落到本地，避免失败后本地版本号虚高
---@param cb? fun(ok: boolean, info: any)
function CloudRank.Push(cb)
    if not CloudRank.Available() then return Fail(cb, "unavailable") end
    local c = Cloud()
    local d = Profile.Load()
    local nextRev = (tonumber(d.cloudRev) or 0) + 1

    local snapshot = {}
    for k, v in pairs(d) do snapshot[k] = v end
    snapshot.cloudRev = nextRev

    local rpKey = CloudRank.RankKey()
    local rwKey = CloudRank.WinsKey()
    local points = math.floor(tonumber(d.rankedPoints) or 0)
    local wins = math.floor(tonumber(d.rankedWins) or 0)

    local ok, err = pcall(function()
        c:BatchSet()
            :Set(KEY_PROFILE, snapshot)
            :SetInt(rpKey, points)
            :SetInt(rwKey, wins)
            :Save("snowhat progress", {
                ok = function()
                    local cur = Profile.Load()
                    cur.cloudRev = nextRev
                    Profile.Save()
                    CloudRank.state.pushed = true
                    CloudRank.state.lastError = nil
                    if cb then cb(true, { rev = nextRev, points = points }) end
                end,
                error = function(code, reason)
                    Fail(cb, tostring(code) .. ":" .. tostring(reason))
                end,
                timeout = function()
                    Fail(cb, "timeout")
                end,
            })
    end)
    if not ok then return Fail(cb, err) end
end

--- 从云端拉存档；只有 ok 且云端 cloudRev 更高时才覆盖本地
--- 读失败（error / timeout）绝不覆盖本地存档，也不当作新玩家
---@param cb? fun(ok: boolean, info: any)
function CloudRank.Pull(cb)
    if not CloudRank.Available() then return Fail(cb, "unavailable") end
    local c = Cloud()
    local rpKey = CloudRank.RankKey()
    local rwKey = CloudRank.WinsKey()

    local ok, err = pcall(function()
        c:BatchGet()
            :Key(KEY_PROFILE)
            :Key(rpKey)
            :Key(rwKey)
            :Fetch({
                ok = function(values, iscores)
                    CloudRank.state.pulled = true
                    CloudRank.state.lastError = nil
                    local snap = values and values[KEY_PROFILE] or nil
                    local restored = false
                    if type(snap) == "table" then
                        local cloudRev = tonumber(snap.cloudRev) or 0
                        local localRev = tonumber(Profile.Load().cloudRev) or 0
                        if cloudRev > localRev then
                            restored = Profile.ImportCloud(snap) == true
                        end
                    end
                    CloudRank.state.restored = restored
                    if cb then
                        cb(true, {
                            restored = restored,
                            hasCloud = type(snap) == "table",
                            points = iscores and iscores[rpKey] or nil,
                        })
                    end
                end,
                error = function(code, reason)
                    Fail(cb, tostring(code) .. ":" .. tostring(reason))
                end,
                timeout = function()
                    Fail(cb, "timeout")
                end,
            })
    end)
    if not ok then return Fail(cb, err) end
end

--- 拉全服天梯榜（积分降序），昵称用 GetUserNickname 补
---@param count? integer 默认 20
---@param cb? fun(ok: boolean, rows: table[], info: any)
function CloudRank.FetchLeaderboard(count, cb)
    if not CloudRank.Available() then return Fail(cb, "unavailable") end
    local c = Cloud()
    local rpKey = CloudRank.RankKey()
    local rwKey = CloudRank.WinsKey()
    local n = math.max(1, math.floor(tonumber(count) or 20))
    local myId = c.userId

    local ok, err = pcall(function()
        c:GetRankList(rpKey, 0, n, {
            ok = function(rankList)
                local rows, ids = {}, {}
                for i, item in ipairs(rankList or {}) do
                    local uid = item.userId
                    local isc = item.iscore or {}
                    rows[#rows + 1] = {
                        rank = i,
                        userId = uid,
                        points = math.floor(tonumber(isc[rpKey]) or 0),
                        wins = math.floor(tonumber(isc[rwKey]) or 0),
                        nickname = "",
                        isMe = (uid == myId),
                    }
                    ids[#ids + 1] = uid
                end
                if #ids == 0 then
                    if cb then cb(true, rows, { total = 0 }) end
                    return
                end
                local getNick = NicknameFn()
                if getNick == nil then
                    if cb then cb(true, rows, { total = #rows }) end
                    return
                end
                local done = false
                local finish = function()
                    if done then return end
                    done = true
                    if cb then cb(true, rows, { total = #rows }) end
                end
                pcall(function()
                    getNick({
                        userIds = ids,
                        onSuccess = function(nicknames)
                            local map = {}
                            for _, info in ipairs(nicknames or {}) do
                                map[info.userId] = info.nickname or ""
                            end
                            for _, row in ipairs(rows) do
                                row.nickname = map[row.userId] or ""
                            end
                            finish()
                        end,
                        onError = function()
                            finish()
                        end,
                    })
                end)
                if not done then finish() end
            end,
            error = function(code, reason)
                Fail(cb, tostring(code) .. ":" .. tostring(reason))
            end,
            timeout = function()
                Fail(cb, "timeout")
            end,
        }, rwKey)
    end)
    if not ok then return Fail(cb, err) end
end

--- 我的全服名次；未上榜 rank 为 nil
---@param cb? fun(ok: boolean, rank: integer|nil, score: number|nil)
function CloudRank.FetchMyRank(cb)
    if not CloudRank.Available() then return Fail(cb, "unavailable") end
    local c = Cloud()
    local rpKey = CloudRank.RankKey()
    local ok, err = pcall(function()
        c:GetUserRank(c.userId, rpKey, {
            ok = function(rank, scoreValue)
                if cb then cb(true, rank, scoreValue) end
            end,
            error = function(code, reason)
                Fail(cb, tostring(code) .. ":" .. tostring(reason))
            end,
            timeout = function()
                Fail(cb, "timeout")
            end,
        })
    end)
    if not ok then return Fail(cb, err) end
end

--- 天梯榜总人数
---@param cb? fun(ok: boolean, total: integer|nil)
function CloudRank.FetchRankTotal(cb)
    if not CloudRank.Available() then return Fail(cb, "unavailable") end
    local c = Cloud()
    local ok, err = pcall(function()
        c:GetRankTotal(CloudRank.RankKey(), {
            ok = function(total)
                if cb then cb(true, total) end
            end,
            error = function(code, reason)
                Fail(cb, tostring(code) .. ":" .. tostring(reason))
            end,
            timeout = function()
                Fail(cb, "timeout")
            end,
        })
    end)
    if not ok then return Fail(cb, err) end
end

-- 仅供验证脚本使用
function CloudRank._SetCloud(mock, disable)
    mockCloud_ = mock
    forceDisabled_ = disable == true
end

CloudRank.KEY_PROFILE = KEY_PROFILE

return CloudRank
