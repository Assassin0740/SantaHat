-- ============================================================================
-- CloudRank.lua — 排位积分 / 生涯存档的云端同步接口（本构建关闭）
--
-- 说明：
--   平台云端接口未映射到隐私目录，本构建不做云端读写：
--   * Available() 恒为 false，所有同步 / 天梯接口直接以 "unavailable" 失败回调
--   * 本地 Profile 存档照常工作，对局、排位、生涯不受影响
--   * 保留 API 签名与 key 规则，供 UI 与验证脚本按「离线」路径处理
--
-- 云变量 key（预留，本构建不写入）：
--   snowhat_profile_v1        完整生涯快照（重装恢复用）
--   snowhat_rp_<seasonId>     本赛季排位积分（天梯榜排序键）
--   snowhat_rw_<seasonId>     本赛季排位胜场
-- ============================================================================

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

-- 离线开关：CloudRank._SetCloud(nil, true) 保持强制离线（保留接口兼容验证脚本）
local forceDisabled_ = true

--- 当前赛季号（与 Ranked.SeasonInfo 同口径，使用本地时钟）
---@return integer
---@return boolean authoritative
function CloudRank.SeasonId()
    return Ranked.SeasonInfo(os.time()).seasonId, false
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

--- 云服务是否可用：本构建关闭云端同步，恒为 false
---@return boolean
function CloudRank.Available()
    CloudRank.state.available = false
    CloudRank.state.userId = nil
    return false
end

local function Fail(cb, why)
    CloudRank.state.lastError = tostring(why)
    if cb then cb(false, tostring(why)) end
end

--- 把本地存档整包推上云（本构建关闭：直接失败回调）
---@param cb? fun(ok: boolean, info: any)
function CloudRank.Push(cb)
    return Fail(cb, "unavailable")
end

--- 从云端拉存档（本构建关闭：直接失败回调，不覆盖本地存档）
---@param cb? fun(ok: boolean, info: any)
function CloudRank.Pull(cb)
    return Fail(cb, "unavailable")
end

--- 拉全服天梯榜（本构建关闭：直接失败回调）
---@param count? integer 默认 20
---@param cb? fun(ok: boolean, rows: table[], info: any)
function CloudRank.FetchLeaderboard(count, cb)
    return Fail(cb, "unavailable")
end

--- 我的全服名次（本构建关闭：直接失败回调）
---@param cb? fun(ok: boolean, rank: integer|nil, score: number|nil)
function CloudRank.FetchMyRank(cb)
    return Fail(cb, "unavailable")
end

--- 天梯榜总人数（本构建关闭：直接失败回调）
---@param cb? fun(ok: boolean, total: integer|nil)
function CloudRank.FetchRankTotal(cb)
    return Fail(cb, "unavailable")
end

-- 仅供验证脚本使用：保留离线开关接口（本构建恒离线）
function CloudRank._SetCloud(mock, disable)
    forceDisabled_ = (disable == true) or (mock == nil)
end

CloudRank.KEY_PROFILE = KEY_PROFILE

return CloudRank
