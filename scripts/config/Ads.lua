-- ============================================================================
-- Ads.lua — 激励视频广告配置（所有数值集中在此，逻辑在 scripts/ads/Ads.lua）
-- ============================================================================
-- 平台广告接口未映射到隐私目录，本构建关闭广告总开关（Ads.Enabled = false）：
--   * 入口 UI 通过 Ads.IsEnabled / Ads.CanWatch 自动隐藏（见 Menu._adsCanWatch、Hud.AdsCanWatch）
--   * 观看请求按未受理失败处理，不发奖、不扣每日次数；逻辑层只保留验证脚本注入 provider 的路径
--   * 广告位 id 只是游戏侧逻辑键名（用于每日计数与发奖路由），不是平台广告位 ID

local Ads = {}

-- 总开关：平台广告接口在本构建未接入，关闭全部广告位入口（置 false 后 UI 不显示广告按钮）
Ads.Enabled = false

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
