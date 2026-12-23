-- ============================================================================
-- validate_ads.lua — 激励视频广告纯逻辑验证（不依赖真实广告 SDK）
-- 通过 Ads.SetProvider / Ads.SetClock 注入桩：覆盖每日上限、跨日重置、各广告位发奖正确性、
-- 失败路径（提前关闭 / 未受理 / 无回调）、一次性完成（重复回调只发一次）与连点 busy 保护。
-- 发奖唯一依据：回调 result.success == true；失败/提前关闭/未受理/超时一律不发奖、不扣每日次数。
-- ============================================================================

local Ads = require("ads.Ads")
local AdsCfg = require("config.Ads")
local Profile = require("core.Profile")
local Settings = require("config.Settings")

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[ADS] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.Reload()
Profile.ResetProgress()

-- 时钟桩：固定当天（YYYYMMDD），跨日重置用例再切到次日
local TODAY = "20261219"
Ads.SetClock(function() return TODAY end)
Ads.Init()

-- ----------------------------------------------------------------------------
-- 1) 开关 / 上限 / 广告位配置与 config/Ads.lua 一致
-- ----------------------------------------------------------------------------
Check("config_enabled", Ads.IsEnabled() == true and AdsCfg.Enabled == true,
    "enabled=" .. tostring(AdsCfg.Enabled))
Check("config_limit", Ads.Limit() == AdsCfg.DailyLimit and AdsCfg.DailyLimit == 10,
    "limit=" .. tostring(Ads.Limit()))
Check("config_timing", AdsCfg.RequestTimeout == 90 and AdsCfg.Debounce == 0.6,
    string.format("timeout=%s debounce=%s", AdsCfg.RequestTimeout, AdsCfg.Debounce))

local placements = AdsCfg.PlacementIds()
Check("config_placements", #placements == 4, "ids=" .. table.concat(placements, ","))
local function Placement(id) return AdsCfg.Placement(id) end
Check("config_placement_values",
    Placement("coins") ~= nil and Placement("coins").kind == "coins" and Placement("coins").amount == 200
    and Placement("diamond") ~= nil and Placement("diamond").kind == "diamonds" and Placement("diamond").amount == 2
    and Placement("wheel") ~= nil and Placement("wheel").kind == "wheelTicket" and Placement("wheel").amount == 1
    and Placement("result") ~= nil and Placement("result").kind == "resultDouble" and Placement("result").amount == 2,
    "coins200/diamond2/wheel1/resultDouble2")

Check("initial_balance", Ads.Used() == 0 and Ads.Remaining() == Ads.Limit() and Ads.IsBusy() == false,
    string.format("used=%d remaining=%d", Ads.Used(), Ads.Remaining()))

-- 成功桩：回调 success=true 并受理请求
local successProvider = function(callback)
    callback({ success = true })
    return true
end

-- 单次观看包装：记录奖励/失败回调与 payload
local function WatchOnce(placementId, provider)
    local res = { reward = false, fail = false, reason = nil, payload = nil }
    Ads.SetProvider(provider)
    local ok, reason = Ads.Watch(placementId, {
        onReward = function(payload) res.reward = true; res.payload = payload end,
        onFail = function(r) res.fail = true; res.reason = r end,
    })
    return ok, reason, res
end

-- ----------------------------------------------------------------------------
-- 2) 跨广告位每日上限：3 金币位 + 3 钻石位 + 4 转盘券位 = 10 次，用完即止
-- ----------------------------------------------------------------------------
local plan = {}
for _ = 1, 3 do plan[#plan + 1] = "coins" end
for _ = 1, 3 do plan[#plan + 1] = "diamond" end
for _ = 1, 4 do plan[#plan + 1] = "wheel" end

local coins0, diamonds0, tickets0 = Profile.GetCoins(), Profile.GetDiamonds(), Profile.WheelTickets()
local rewardByPlacement = { coins = 0, diamond = 0, wheel = 0 }
for _, pid in ipairs(plan) do
    local ok, _, res = WatchOnce(pid, successProvider)
    if ok == true and res.reward == true and res.payload ~= nil then
        rewardByPlacement[pid] = rewardByPlacement[pid] + 1
    end
end
Check("limit_used_full", Ads.Used() == 10 and Ads.Remaining() == 0,
    string.format("used=%d remaining=%d", Ads.Used(), Ads.Remaining()))
Check("limit_reward_counts", rewardByPlacement.coins == 3 and rewardByPlacement.diamond == 3 and rewardByPlacement.wheel == 4,
    string.format("coins=%d diamonds=%d wheel=%d", rewardByPlacement.coins, rewardByPlacement.diamond, rewardByPlacement.wheel))
Check("limit_balances",
    Profile.GetCoins() == coins0 + 3 * 200
    and Profile.GetDiamonds() == diamonds0 + 3 * 2
    and Profile.WheelTickets() == tickets0 + 4,
    string.format("coins=%d diamonds=%d tickets=%d", Profile.GetCoins(), Profile.GetDiamonds(), Profile.WheelTickets()))

-- 第 11 次：CanWatch 拒绝（reason="limit"），Watch 同样不受理
local can11, reason11 = Ads.CanWatch("coins")
Check("limit_canwatch_reject", can11 == false and reason11 == "limit", tostring(reason11))
local ok11, reason11b = Ads.Watch("coins", { onReward = function() end, onFail = function() end })
Check("limit_watch_reject", ok11 == false and (reason11b == "limit" or reason11b == nil),
    tostring(reason11b))

-- ----------------------------------------------------------------------------
-- 3) 跨日重置：时钟切到次日并 Init() 后，当日次数清零、额度恢复
-- ----------------------------------------------------------------------------
Ads.SetClock(function() return "20261220" end)
Ads.Init()
Check("next_day_reset", Ads.Used() == 0 and Ads.Remaining() == Ads.Limit() and Ads.IsBusy() == false,
    string.format("used=%d remaining=%d", Ads.Used(), Ads.Remaining()))

-- ----------------------------------------------------------------------------
-- 4) 发奖正确性（次日额度内）
-- ----------------------------------------------------------------------------
-- 4.1 金币位：payload.coins == 200，Profile 金币 +200
local cBefore = Profile.GetCoins()
local okC, _, resC = WatchOnce("coins", successProvider)
Check("reward_coins", okC == true and resC.reward == true and resC.payload ~= nil
    and resC.payload.placement == "coins" and resC.payload.kind == "coins"
    and resC.payload.amount == 200 and resC.payload.coins == 200
    and Profile.GetCoins() == cBefore + 200,
    string.format("coins=%d payload.coins=%s", Profile.GetCoins(), tostring(resC.payload and resC.payload.coins)))

-- 4.2 钻石位：payload.diamonds == 2，Profile 钻石 +2
local dBefore = Profile.GetDiamonds()
local okD, _, resD = WatchOnce("diamond", successProvider)
Check("reward_diamond", okD == true and resD.reward == true and resD.payload ~= nil
    and resD.payload.placement == "diamond" and resD.payload.kind == "diamonds"
    and resD.payload.amount == 2 and resD.payload.diamonds == 2
    and Profile.GetDiamonds() == dBefore + 2,
    string.format("diamonds=%d payload.diamonds=%s", Profile.GetDiamonds(), tostring(resD.payload and resD.payload.diamonds)))

-- 4.3 转盘券位：payload.tickets == 1，Profile.WheelTickets() +1
local tBefore = Profile.WheelTickets()
local okW, _, resW = WatchOnce("wheel", successProvider)
Check("reward_wheel_ticket", okW == true and resW.reward == true and resW.payload ~= nil
    and resW.payload.placement == "wheel" and resW.payload.kind == "wheelTicket"
    and resW.payload.amount == 1 and resW.payload.tickets == 1
    and Profile.WheelTickets() == tBefore + 1,
    string.format("tickets=%d payload.tickets=%s", Profile.WheelTickets(), tostring(resW.payload and resW.payload.tickets)))

-- 4.4 结算双倍位：extraCoins 等于登记的本局结算金币，且不超过 Economy.MaxReward；本局只能翻倍一次
-- 联机 / 服务端结算由服务端权威，不开翻倍位（真实判定下 OfferResult 必须返回 false）；
-- 验证用 Ads.SetModeOverride 强制按本地结算处理后再测发奖。
local offeredOnline = Ads.OfferResult(30)
Check("result_offer_blocked_online", offeredOnline == false and Ads.ResultOfferCoins() == 0,
    "offerCoins=" .. tostring(Ads.ResultOfferCoins()))
Ads.SetModeOverride("standalone")
local offered = Ads.OfferResult(30)
Check("result_offer_register", offered == true and Ads.ResultOfferCoins() == 30,
    "offerCoins=" .. tostring(Ads.ResultOfferCoins()))
local cBeforeR = Profile.GetCoins()
local okR, _, resR = WatchOnce("result", successProvider)
Check("reward_result_double", okR == true and resR.reward == true and resR.payload ~= nil
    and resR.payload.placement == "result" and resR.payload.kind == "resultDouble"
    and resR.payload.extraCoins == 30 and resR.payload.extraCoins <= Settings.Economy.MaxReward
    and Profile.GetCoins() == cBeforeR + 30 and Ads.ResultClaimed() == true,
    string.format("extraCoins=%s maxReward=%d coins=%d",
        tostring(resR.payload and resR.payload.extraCoins), Settings.Economy.MaxReward, Profile.GetCoins()))

-- 第二次翻倍必须失败（claimed / noOffer），不再发奖
local coinsBeforeSecond = Profile.GetCoins()
local secondReason = nil
local okR2 = Ads.Watch("result", {
    onReward = function() end,
    onFail = function(r) secondReason = r end,
})
Check("result_second_claim_reject", okR2 == false
    and (secondReason == "claimed" or secondReason == "noOffer")
    and Profile.GetCoins() == coinsBeforeSecond,
    tostring(secondReason))
Ads.ClearResultOffer()
Ads.SetModeOverride(nil)
Check("result_offer_cleared", Ads.ResultClaimed() == false and Ads.ResultOfferCoins() == 0,
    "cleared")

-- ----------------------------------------------------------------------------
-- 5) 失败路径：均不发奖、不扣每日次数；onFail 被调用且 reason 为非空字符串
-- ----------------------------------------------------------------------------
local usedBeforeFail = Ads.Used()

-- 5.1 回调 success=false，msg="embed manual close"（提前关闭）
local okF1, _, resF1 = WatchOnce("coins", function(callback)
    callback({ success = false, msg = "embed manual close" })
    return true
end)
Check("fail_callback_close", resF1.reward == false and resF1.fail == true
    and type(resF1.reason) == "string" and resF1.reason ~= ""
    and Ads.Used() == usedBeforeFail,
    "reason=" .. tostring(resF1.reason))

-- 5.2 回调 success=false（无 msg，通用失败）
local okF2, _, resF2 = WatchOnce("coins", function(callback)
    callback({ success = false })
    return true
end)
Check("fail_callback_generic", resF2.reward == false and resF2.fail == true
    and type(resF2.reason) == "string" and resF2.reason ~= ""
    and Ads.Used() == usedBeforeFail,
    "reason=" .. tostring(resF2.reason))

-- 5.3 Provider 返回 false：请求未被受理，不回调
local okF3, _, resF3 = WatchOnce("coins", function() return false end)
Check("fail_provider_reject", resF3.reward == false and resF3.fail == true
    and type(resF3.reason) == "string" and resF3.reason ~= ""
    and Ads.Used() == usedBeforeFail,
    "reason=" .. tostring(resF3.reason))

-- 5.4 完全不回调：Provider 受理但静默；同步快照内不得发奖、不得扣次数。
--     onFail 由无回调看门狗（RequestTimeout）超时后补发；这里同步模拟看门狗以释放 busy 锁，
--     迟到回调一律忽略。
local silenceCb = nil
local okF4, _, resF4 = WatchOnce("coins", function(callback) silenceCb = callback; return true end)
Check("fail_silence_no_reward", resF4.reward == false and Ads.Used() == usedBeforeFail,
    "watchOk=" .. tostring(okF4) .. " fail=" .. tostring(resF4.fail))
if silenceCb then silenceCb({ success = false, msg = "timeout" }) end

-- ----------------------------------------------------------------------------
-- 6) 一次性完成 / 连点保护
-- ----------------------------------------------------------------------------
-- 6.1 同一请求触发两次 success 回调：只发奖一次，第二次回调被忽略
local cBeforeD = Profile.GetCoins()
local rewardCount = 0
Ads.SetProvider(function(callback)
    callback({ success = true })
    callback({ success = true })
    return true
end)
local okDbl = Ads.Watch("coins", {
    onReward = function() rewardCount = rewardCount + 1 end,
    onFail = function() end,
})
Check("double_callback_grant_once", okDbl == true and rewardCount == 1
    and Profile.GetCoins() == cBeforeD + 200,
    string.format("rewardCount=%d coins=%d", rewardCount, Profile.GetCoins()))

-- 6.2 播放中再次 Watch：返回 false 且 onFail reason=="busy"，不发奖；请求完成后 Busy 解除
local heldCallback = nil
Ads.SetProvider(function(callback) heldCallback = callback; return true end)
local okBusy1 = Ads.Watch("coins", { onReward = function() end, onFail = function() end })
local busyReason = nil
local okBusy2 = Ads.Watch("coins", {
    onReward = function() end,
    onFail = function(r) busyReason = r end,
})
Check("busy_reject_inflight", Ads.IsBusy() == true and okBusy1 == true
    and okBusy2 == false and busyReason == "busy",
    string.format("ok1=%s ok2=%s reason=%s", tostring(okBusy1), tostring(okBusy2), tostring(busyReason)))
if heldCallback then heldCallback({ success = true }) end
Check("busy_released_after_done", Ads.IsBusy() == false, "busy=" .. tostring(Ads.IsBusy()))

print(string.format("[ADS] RESULT pass=%d fail=%d", pass, fail))
