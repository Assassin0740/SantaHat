-- ============================================================================
-- Ads.lua — 激励视频广告核心逻辑（发奖路由 / 每日计数 / 一次性完成状态 / 看门狗）
-- 配置真源：config/Ads.lua；存档字段由 core/Profile.lua 往返（profile.ads、profile.wheelTickets）
--
-- 平台契约（见 engine-docs/recipes/sdk.md）：
--   * 游戏侧唯一广告 API：sdk:ShowRewardVideoAd(callback) -> boolean
--   * 发奖唯一依据：回调 result.success == true；code/msg 只用于排查，不可依赖
--   * 返回 false = 请求未被受理（防抖 / 冷却 / 已有展示中 / 宿主或 SDK 不可用 / 缺广告位），
--     此时失败回调可能同步触发、也可能完全不触发 → 必须用一次性完成状态兜底
--   * 严禁硬编码平台广告位 ID、严禁直接调用 urhox-libs/FakeAd、严禁循环重试绕过冷却
-- ============================================================================

local cfg = require("config.Ads")
local Settings = require("config.Settings")
local Profile = require("core.Profile")

local Ads = {}

-- ----------------------------------------------------------------------------
-- 运行时状态（不落盘；每日计数持久化在 Profile.ads）
-- ----------------------------------------------------------------------------

local providerFn = nil   -- 仅测试用：替代 SDK 的 provider(fn(callback) -> boolean)
local clockFn = nil      -- 仅测试用：fn() -> "YYYYMMDD"，覆盖本地日期
local tokenSeq = 0       -- 递增请求令牌（调试 / 对账用）
local pending_ = nil     -- 当前进行中的请求 { token, placement, callbacks, settled, deadline }
local resultCoins_ = 0   -- 本局结算金币（结算×2 位的基数）
local resultClaimed_ = false -- 本局结算金币是否已翻倍

-- ----------------------------------------------------------------------------
-- 本地日期 / 每日计数（跨日重置；旧存档缺字段按 0 处理）
-- ----------------------------------------------------------------------------

local function todayStr()
    if type(clockFn) == "function" then return clockFn() end
    return os.date("%Y%m%d")
end

--- 读取（必要时跨日重置后的）每日计数表；直接挂在 Profile 存档数据上
local function dailyState()
    local d = Profile.Get()
    if type(d.ads) ~= "table" then
        d.ads = { date = "", used = 0 }
    end
    if d.ads.date ~= todayStr() then
        d.ads.date = todayStr()
        d.ads.used = 0
    end
    d.ads.used = math.max(0, math.floor(tonumber(d.ads.used) or 0))
    return d.ads
end

-- ----------------------------------------------------------------------------
-- 结算位（本局金币 ×2）
-- ----------------------------------------------------------------------------

--- 结算位可额外发放的金币：本局结算金币，封顶 Settings.Economy.MaxReward
---@return integer
local function resultExtraCoins()
    local coins = math.max(0, math.floor(tonumber(resultCoins_) or 0))
    local cap = Settings.Economy and Settings.Economy.MaxReward
    if type(cap) == "number" and cap > 0 and coins > cap then coins = cap end
    return coins
end

-- ----------------------------------------------------------------------------
-- 失败原因归一化（只看 success；msg 仅用于区分提前关闭）
-- ----------------------------------------------------------------------------

---@param result table|nil
---@return string
local function resultFailReason(result)
    if type(result) ~= "table" then return "failed" end
    local msg = type(result.msg) == "string" and result.msg or ""
    if msg == "embed manual close" then return "closed" end
    return "failed"
end

-- ----------------------------------------------------------------------------
-- 发奖路由（成功才落账；失败 / 超时 / 提前关闭一律不发奖、不扣次数）
-- ----------------------------------------------------------------------------

---@param placement table config/Ads.Placements 项
---@param payload table 待发奖 payload（BuildPayload 已填好各币种字段）
local function grantByKind(placement, payload)
    local kind = placement.kind
    if kind == "coins" then
        Profile.AddCoins(payload.coins or 0)
    elseif kind == "diamonds" then
        Profile.AddDiamonds(payload.diamonds or 0)
    elseif kind == "wheelTicket" then
        Profile.AddWheelTickets(payload.tickets or 0)
    elseif kind == "resultDouble" then
        Profile.AddCoins(payload.extraCoins or 0)
        resultClaimed_ = true
    end
end

---@param p table pending_ 项
---@return table payload
local function buildPayload(p)
    local placement = p.placement
    local payload = {
        placement = placement.id,
        kind = placement.kind,
        amount = placement.amount or 0,
    }
    if placement.kind == "coins" then
        payload.coins = placement.amount or 0
    elseif placement.kind == "diamonds" then
        payload.diamonds = placement.amount or 0
    elseif placement.kind == "wheelTicket" then
        payload.tickets = placement.amount or 0
    elseif placement.kind == "resultDouble" then
        payload.extraCoins = resultExtraCoins()
    end
    return payload
end

-- ----------------------------------------------------------------------------
-- 一次性完成状态：每个请求只有「未结算 && success == true」才发奖并扣次数；
-- 重复回调 / 迟到回调 / 连点一律忽略；返回 false 时不发奖、不扣次数。
-- ----------------------------------------------------------------------------

local function settleFail(p, reason)
    if p.settled then return end
    p.settled = true
    pending_ = nil
    local cb = p.callbacks
    if type(cb) == "table" and type(cb.onFail) == "function" then
        cb.onFail(reason or "failed")
    end
end

local function settleSuccess(p)
    if p.settled then return end
    p.settled = true
    pending_ = nil
    local payload = buildPayload(p)
    grantByKind(p.placement, payload)
    -- 仅成功才计入每日次数并落盘
    local ads = dailyState()
    ads.used = ads.used + 1
    Profile.Save()
    local cb = p.callbacks
    if type(cb) == "table" and type(cb.onReward) == "function" then
        cb.onReward(payload)
    end
end

--- 看门狗：超过 RequestTimeout 秒仍无回调，仅作废本次请求并回调 timeout；迟到回调再进来一律忽略
local function checkTimeout()
    local p = pending_
    if p == nil then return end
    if os.time() >= p.deadline then
        settleFail(p, "timeout")
    end
end

-- ============================================================================
-- 公开 API
-- ============================================================================

--- 启动调用一次；初始化运行时状态并做跨日重置（幂等，可重复调用）
function Ads.Init()
    pending_ = nil
    resultCoins_ = 0
    resultClaimed_ = false
    local ads = dailyState()
    Profile.Save()
end

---@return boolean 总开关（config.Ads.Enabled）
function Ads.IsEnabled()
    return cfg.Enabled == true
end

---@return number 每日总上限（所有广告位合计）
function Ads.Limit()
    return tonumber(cfg.DailyLimit) or 0
end

---@return number 今日已用次数（所有广告位合计）
function Ads.Used()
    return dailyState().used
end

---@return number 今日剩余次数
function Ads.Remaining()
    return math.max(0, Ads.Limit() - Ads.Used())
end

---@return boolean 是否有请求进行中
function Ads.IsBusy()
    checkTimeout()
    return pending_ ~= nil
end

--- 预检某个广告位能否观看。
---@param placementId string|nil
---@return boolean ok
---@return string|nil reason 失败原因：disabled|invalid|busy|limit|noOffer
function Ads.CanWatch(placementId)
    checkTimeout()
    if not Ads.IsEnabled() then return false, "disabled" end
    local placement = cfg.Placement(placementId)
    if placement == nil then return false, "invalid" end
    if pending_ ~= nil then return false, "busy" end
    if Ads.Remaining() <= 0 then return false, "limit" end
    if placement.kind == "resultDouble" then
        if resultClaimed_ then return false, "noOffer" end
        if resultCoins_ <= 0 then return false, "noOffer" end
    end
    return true, nil
end

--- 发起激励视频观看。
---@param placementId string
---@param callbacks table { onReward = function(payload), onFail = function(reason) }
---@return boolean accepted 受理返回 true；未受理返回 false 且同步调用 onFail(reason)
---
--- payload = { placement, kind, amount, coins?, diamonds?, tickets?, extraCoins? }
--- onFail reason ∈ closed|failed|timeout|busy|limit|disabled|invalid|noOffer|claimed
function Ads.Watch(placementId, callbacks)
    local ok, reason = Ads.CanWatch(placementId)
    if not ok then
        if type(callbacks) == "table" and type(callbacks.onFail) == "function" then
            callbacks.onFail(reason)
        end
        return false
    end

    local placement = cfg.Placement(placementId)
    callbacks = callbacks or {}
    tokenSeq = tokenSeq + 1
    local p = {
        token = tokenSeq,
        placement = placement,
        callbacks = callbacks,
        settled = false,
        deadline = os.time() + (tonumber(cfg.RequestTimeout) or 90),
    }
    pending_ = p

    local function onResult(result)
        if p.settled then return end
        if type(result) == "table" and result.success == true then
            settleSuccess(p)
        else
            settleFail(p, resultFailReason(result))
        end
    end

    local accepted = false
    if type(providerFn) == "function" then
        -- 测试注入 provider：fn(callback) -> boolean
        local okP, resP = pcall(providerFn, onResult)
        if okP then
            accepted = resP == true
        end
    else
        -- 真实 SDK：全局 sdk 对象不可用 / 无 ShowRewardVideoAd 时按失败处理
        local sdkObj = rawget(_G, "sdk")
        if type(sdkObj) == "table" and type(sdkObj.ShowRewardVideoAd) == "function" then
            local okS, resS = pcall(function()
                return sdkObj:ShowRewardVideoAd(onResult)
            end)
            if okS then accepted = resS == true end
        end
    end

    if p.settled then
        -- 回调已同步结算（成功或失败都已落账/回调过）
        return accepted
    end
    if not accepted then
        -- 未受理：回调可能完全不触发，直接作废本次请求（不发奖、不扣次数）
        settleFail(p, "failed")
        return false
    end
    return true
end

-- 仅测试用：覆盖运行模式判定（"standalone" 强制按本地结算处理；nil 恢复真实判定）
local modeOverride_ = nil

--- 仅测试用：覆盖运行模式判定（"standalone" 强制按本地结算处理；nil 恢复真实判定）
---@param mode string|nil
function Ads.SetModeOverride(mode)
    modeOverride_ = mode
end

--- 结算面板登记本局结算金币并开启「结算×2」位。
--- 联机 / 服务端结算由服务端权威，本地不开翻倍位，返回 false。
---@param coins number 本局结算金币
---@return boolean offerOpen
function Ads.OfferResult(coins)
    local mode = modeOverride_
    if mode == nil then
        if IsServerMode and IsServerMode() then mode = "server" end
        if IsNetworkMode and IsNetworkMode() then mode = "network" end
    end
    if mode == "server" or mode == "network" then return false end
    local n = math.floor(tonumber(coins) or 0)
    if n <= 0 then return false end
    resultCoins_ = n
    resultClaimed_ = false
    return true
end

---@return number 本局结算金币基数（结算×2 位可翻倍的金币）
function Ads.ResultOfferCoins()
    return math.max(0, math.floor(tonumber(resultCoins_) or 0))
end

---@return boolean 本局是否已翻倍
function Ads.ResultClaimed()
    return resultClaimed_
end

--- 关闭结算位（新一局 / 结算面板关闭时调用）
function Ads.ClearResultOffer()
    resultCoins_ = 0
    resultClaimed_ = false
end

--- 仅测试用：注入替代 SDK 的 provider；传 nil 恢复真实全局 sdk
---@param fn fun(callback: fun(result: table)): boolean|nil
function Ads.SetProvider(fn)
    providerFn = type(fn) == "function" and fn or nil
end

--- 仅测试用：注入本地日期时钟；传 nil 恢复 os.date("%Y%m%d")
---@param fn fun(): string|nil
function Ads.SetClock(fn)
    clockFn = type(fn) == "function" and fn or nil
end

--- 帧驱动看门狗（可选；未挂载时 IsBusy/CanWatch/Watch 内也会惰性检查超时）
---@param dt number 帧步长（秒）
function Ads.Update(dt)
    checkTimeout()
end

return Ads
