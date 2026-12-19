-- ============================================================================
-- validate_cloud_rank.lua — 云存档 / 天梯榜（clientCloud）验证
-- 用 mock clientCloud 走通：上云 → 本地清档（模拟删游戏重装）→ 拉回 → 天梯榜
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local CloudRank = require("core.CloudRank")
local Menu = require("ui.Menu")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[CLOUDRANK] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.ImportCloud({})   -- 全新安装态（等价于删游戏重装后的本地空档）

-- ---------------------------------------------------------------------------
-- 1. 无云环境（未登录 / 服务端模式）：所有接口必须安全失败，不动本地存档
-- ---------------------------------------------------------------------------
CloudRank._SetCloud(nil, true)
Check("unavailable_detect", CloudRank.Available() == false, "")
local called = false
CloudRank.Push(function(ok) called = ok end)
Check("push_unavailable_false", called == false, tostring(called))
called = false
CloudRank.Pull(function(ok) called = ok end)
Check("pull_unavailable_false", called == false, tostring(called))
called = false
CloudRank.FetchLeaderboard(10, function(ok) called = ok end)
Check("board_unavailable_false", called == false, tostring(called))
Check("local_untouched", Profile.GetCloudRev() == 0, "rev=" .. Profile.GetCloudRev())

-- ---------------------------------------------------------------------------
-- 2. mock clientCloud：模拟云端存储
-- ---------------------------------------------------------------------------
local cloud = { values = {}, iscores = {} }
local mock = {
    userId = 777001,
    BatchSet = function(self)
        local ops = {}
        local b = {}
        function b:Set(key, value) ops[#ops + 1] = { t = "v", k = key, v = value }; return b end
        function b:SetInt(key, value) ops[#ops + 1] = { t = "i", k = key, v = value }; return b end
        function b:Add(key, delta) ops[#ops + 1] = { t = "a", k = key, v = delta }; return b end
        function b:Save(desc, events)
            for _, o in ipairs(ops) do
                if o.t == "v" then
                    local copy = {}
                    for k, v in pairs(o.v) do copy[k] = v end
                    cloud.values[o.k] = copy
                elseif o.t == "i" then
                    cloud.iscores[o.k] = math.floor(o.v)
                elseif o.t == "a" then
                    cloud.iscores[o.k] = (cloud.iscores[o.k] or 0) + math.floor(o.v)
                end
            end
            if events and events.ok then events.ok() end
        end
        return b
    end,
    BatchGet = function(self)
        local keys = {}
        local b = {}
        function b:Key(key) keys[#keys + 1] = key; return b end
        function b:Fetch(events)
            local values, iscores = {}, {}
            for _, k in ipairs(keys) do
                if cloud.values[k] ~= nil then values[k] = cloud.values[k] end
                if cloud.iscores[k] ~= nil then iscores[k] = cloud.iscores[k] end
            end
            if events and events.ok then events.ok(values, iscores) end
        end
        return b
    end,
    GetRankList = function(self, key, start, count, events, ...)
        local rows = {}
        local extra = { ... }
        local names = { [777001] = "中钰desu", [777002] = "对手A" }
        local all = {
            { userId = 777002, pts = 1520, wins = 9 },
            { userId = 777001, pts = 1180, wins = 4 },
            { userId = 777003, pts = 1050, wins = 2 },
        }
        for i = 1, math.min(count, #all) do
            local a = all[i]
            local isc = { [key] = a.pts }
            for _, ek in ipairs(extra) do isc[ek] = a.wins end
            rows[#rows + 1] = { userId = a.userId, iscore = isc, score = {}, sscore = {} }
        end
        if events and events.ok then events.ok(rows) end
    end,
    GetUserRank = function(self, userId, key, events)
        if events and events.ok then events.ok(2, cloud.iscores[key] or 0) end
    end,
    GetRankTotal = function(self, key, events)
        if events and events.ok then events.ok(3) end
    end,
}
CloudRank._SetCloud(mock)
_G.GetUserNickname = function(opts)
    local map = { [777001] = "中钰desu", [777002] = "对手A", [777003] = "对手B" }
    local out = {}
    for _, uid in ipairs(opts.userIds or {}) do
        out[#out + 1] = { userId = uid, nickname = map[uid] or "" }
    end
    if opts.onSuccess then opts.onSuccess(out) end
end

Check("available_with_mock", CloudRank.Available() == true, "")
Check("season_key_format", CloudRank.RankKey():find("snowhat_rp_") == 1, CloudRank.RankKey())

-- ---------------------------------------------------------------------------
-- 3. 打一局排位 → 上云
-- ---------------------------------------------------------------------------
Profile.RecordMatch({ won = true, deposited = 3, stolen = 1, hits = 2, charId = "lazi" })
local ptsAfter = Profile.GetRanked().points
Check("ranked_points_positive", ptsAfter > 0, "points=" .. ptsAfter)

local pushOk, pushInfo = false, nil
CloudRank.Push(function(ok, info) pushOk = ok; pushInfo = info end)
Check("push_ok", pushOk == true, tostring(pushOk))
Check("push_rev_1", Profile.GetCloudRev() == 1, "rev=" .. Profile.GetCloudRev())
Check("cloud_has_profile", cloud.values[CloudRank.KEY_PROFILE] ~= nil, "")
Check("cloud_rank_int", cloud.iscores[CloudRank.RankKey()] == ptsAfter,
    tostring(cloud.iscores[CloudRank.RankKey()]))
Check("cloud_wins_int", cloud.iscores[CloudRank.WinsKey()] == 1,
    tostring(cloud.iscores[CloudRank.WinsKey()]))

-- ---------------------------------------------------------------------------
-- 4. 模拟删游戏重装：本地存档整包清空（等同全新安装）→ 拉回
-- ---------------------------------------------------------------------------
Profile.ImportCloud({})
Check("after_reinstall_empty", Profile.GetCloudRev() == 0, "rev=" .. Profile.GetCloudRev())
Check("after_reinstall_points_reset", Profile.GetRanked().points ~= ptsAfter,
    "points=" .. Profile.GetRanked().points)

local pullOk, pullInfo = false, nil
CloudRank.Pull(function(ok, info) pullOk = ok; pullInfo = info end)
Check("pull_ok", pullOk == true, tostring(pullOk))
Check("pull_restored", pullInfo ~= nil and pullInfo.restored == true, tostring(pullInfo and pullInfo.restored))
Check("restore_rev", Profile.GetCloudRev() == 1, "rev=" .. Profile.GetCloudRev())
Check("restore_points", Profile.GetRanked().points == ptsAfter,
    "points=" .. Profile.GetRanked().points)

-- ---------------------------------------------------------------------------
-- 5. 云端更旧时不覆盖本地
-- ---------------------------------------------------------------------------
Profile.RecordMatch({ won = true, deposited = 2, stolen = 0, hits = 1, charId = "lazi" })
CloudRank.Push()
local localRev = Profile.GetCloudRev()
local localPts = Profile.GetRanked().points
cloud.values[CloudRank.KEY_PROFILE].cloudRev = 1   -- 云端退回旧版本
local pulled2 = false
CloudRank.Pull(function(ok, info) pulled2 = (ok and info.restored == true) end)
Check("stale_cloud_not_applied", pulled2 == false, tostring(pulled2))
Check("stale_local_kept", Profile.GetRanked().points == localPts,
    "points=" .. Profile.GetRanked().points)
Check("stale_rev_kept", Profile.GetCloudRev() == localRev, "rev=" .. Profile.GetCloudRev())

-- ---------------------------------------------------------------------------
-- 6. 天梯榜
-- ---------------------------------------------------------------------------
local boardOk, boardRows = false, nil
CloudRank.FetchLeaderboard(10, function(ok, rows) boardOk = ok; boardRows = rows end)
Check("board_ok", boardOk == true, tostring(boardOk))
Check("board_rows", boardRows ~= nil and #boardRows == 3, "rows=" .. tostring(boardRows and #boardRows))
if boardRows ~= nil and boardRows[1] ~= nil then
    Check("board_sorted_desc", boardRows[1].points >= boardRows[2].points,
        tostring(boardRows[1].points) .. ">=" .. tostring(boardRows[2].points))
    Check("board_nickname", boardRows[1].nickname == "对手A", tostring(boardRows[1].nickname))
    Check("board_wins_field", boardRows[1].wins == 9, tostring(boardRows[1].wins))
    Check("board_isme", boardRows[2].isMe == true, tostring(boardRows[2].isMe))
else
    Check("board_sorted_desc", false, "no rows")
    Check("board_nickname", false, "no rows")
    Check("board_wins_field", false, "no rows")
    Check("board_isme", false, "no rows")
end

local rankOk, myRank = false, nil
CloudRank.FetchMyRank(function(ok, rank) rankOk = ok; myRank = rank end)
Check("myrank_ok", rankOk == true and myRank == 2, tostring(myRank))

local totalOk, total = false, nil
CloudRank.FetchRankTotal(function(ok, t) totalOk = ok; total = t end)
Check("rank_total", totalOk == true and total == 3, tostring(total))

-- ---------------------------------------------------------------------------
-- 7. 天梯榜面板
-- ---------------------------------------------------------------------------
Menu.ShowLeaderboard()
Check("panel_visible", Menu.IsLeaderboardVisible() == true, "")
local st = Menu.GetLeaderboardState()
Check("panel_rows", #st.rows == 3, "rows=" .. #st.rows)
Check("panel_myrank", st.myRank == 2, tostring(st.myRank))
Menu.HideLeaderboard()
Check("panel_hidden", Menu.IsLeaderboardVisible() == false, "")

-- 收尾前重新打开面板，让截图能目视确认天梯榜版式
Menu.ShowLeaderboard()

-- ---------------------------------------------------------------------------
-- 8. 写入只收整数（SetInt 传小数会被当 0）
-- ---------------------------------------------------------------------------
Profile.ImportCloud({})
Profile.RecordMatch({ won = true, deposited = 1, stolen = 0, hits = 0, charId = "lazi" })
local d = Profile.Load()
d.rankedPoints = 1234.87
CloudRank.Push()
Check("int_floor_on_write", cloud.iscores[CloudRank.RankKey()] == 1234,
    tostring(cloud.iscores[CloudRank.RankKey()]))

CloudRank._SetCloud(nil, true)
_G.GetUserNickname = nil

print(string.format("[CLOUDRANK] RESULT pass=%d fail=%d", pass, fail))
