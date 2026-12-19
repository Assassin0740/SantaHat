-- ============================================================================
-- Ads.lua — 激励视频广告配置（v4 拍板；所有数值集中在此，逻辑在 scripts/ads/Ads.lua）
-- ============================================================================
-- 平台契约（见 engine-docs/recipes/sdk.md 激励视频章节）：
--   * 游戏侧唯一广告 API：sdk:ShowRewardVideoAd(callback) -> boolean
--   * 发奖唯一依据：回调结果 result.success == true
--   * 返回 false = 请求未被受理（3 秒防抖 / 冷却中 / 已有广告展示中 / 宿主或 SDK 不可用 / 缺广告位）
--   * 失败回调可能同步触发，也可能完全不触发 → 必须用「一次性完成状态」处理
--   * 严禁硬编码平台广告位 ID、严禁直接调用 urhox-libs/FakeAd、严禁循环重试绕过冷却
--   * 本表的 id 只是游戏侧逻辑键名（用于每日计数与发奖路由），不是平台广告位 ID

local Ads = {}

-- 总开关：平台广告未开通时可在这一处关掉全部广告位入口（置 false 后 UI 不显示广告按钮）
Ads.Enabled = true

-- 每日总上限：所有广告位合计（不是每个广告位各 10 次）；按本地日期 os.date("%Y%m%d") 跨日重置
Ads.DailyLimit = 10

-- 无回调看门狗（秒）：超时后仅恢复按钮并作废本次请求；迟到回调一律忽略（宁可不发，绝不重复发）
Ads.RequestTimeout = 90

-- 按钮自身的连点保护（秒）；引擎另有 3 秒调用防抖与服务端冷却
Ads.Debounce = 0.6

-- 广告位定义：kind 决定发奖路由，amount 为发奖数量
--   coins        → 金币 +amount
--   diamonds     → 钻石 +amount
--   wheelTicket  → 转盘券 +amount（转盘页单抽优先消耗券，等同 0 钻石单抽）
--   resultDouble → 结算金币 ×2（额外再发一次本局结算金币；仅本地/单机结算可用）
Ads.Placements = {
    coins   = { id = "coins",   kind = "coins",        amount = 200 },
    wheel   = { id = "wheel",   kind = "wheelTicket",  amount = 1 },
    diamond = { id = "diamond", kind = "diamonds",     amount = 2 },
    result  = { id = "result",  kind = "resultDouble", amount = 2 },
}

-- 结算双倍位的额外上限：额外奖励不超过 Settings.Economy.MaxReward（nil = 不额外限制）
Ads.ResultDoubleCap = nil

--- 全部广告位 id 列表（每日计数校验用）
---@return string[]
function Ads.PlacementIds()
    local ids = {}
    for _, p in pairs(Ads.Placements) do ids[#ids + 1] = p.id end
    table.sort(ids)
    return ids
end

---@param placementId string|nil
---@return table|nil
function Ads.Placement(placementId)
    if type(placementId) ~= "string" then return nil end
    return Ads.Placements[placementId]
end

return Ads
