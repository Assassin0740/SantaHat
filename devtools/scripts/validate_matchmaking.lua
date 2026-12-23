-- ============================================================================
-- validate_matchmaking.lua — 联机匹配队列纯逻辑验证（不依赖引擎/网络）
-- 规则：首人请求开始计时（默认 30 秒）；满 6 人或全部在线真人已入队立即开局；
-- 超时返回 timeout 由服务端 AI 补位；全员取消关闭队列。
-- ============================================================================

local Settings = require("config.Settings")
local Matchmaking = require("network.Matchmaking")

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[MMCHK] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

local q = Matchmaking.New()
local st = q:Status()
Check("defaults", st.active == false and st.timeout == 30 and st.maxHumans == 6
    and st.requested == 0 and q:GetWaitLeft() == 0 and q:IsActive() == false,
    string.format("timeout=%s max=%s active=%s", tostring(st.timeout), tostring(st.maxHumans), tostring(st.active)))
Check("default_timeout_matches_settings", Settings.Matchmaking.Timeout == 30
    and q:GetTimeout() == Settings.Matchmaking.Timeout, "Settings.Matchmaking.Timeout=" .. tostring(Settings.Matchmaking.Timeout))
Check("update_inactive", q:Update(1.0) == nil)

-- 第一名真人请求即开始 30 秒计时
st = q:Request(1, "lazi")
Check("request_starts_timer", st.active == true and st.requested == 1
    and math.abs(q:GetWaitLeft() - 30) < 1e-6 and math.abs(st.waitLeft - 30) < 1e-6,
    string.format("active=%s requested=%d waitLeft=%.2f", tostring(st.active), st.requested, st.waitLeft))
Check("request_records_char", q:GetRequestedChars()[1] == "lazi" and q:IsRequested(1) == true
    and q:IsRequested(2) == false, "p1=lazi")
Check("update_ticks", q:Update(10) == nil and math.abs(q:GetWaitLeft() - 20) < 1e-6,
    string.format("waitLeft=%.2f", q:GetWaitLeft()))

-- 重复请求只更新角色，不重置计时
q:Request(1, "leizi")
Check("duplicate_no_reset", q:RequestedCount() == 1 and math.abs(q:GetWaitLeft() - 20) < 1e-6
    and q:GetRequestedChars()[1] == "leizi",
    string.format("count=%d waitLeft=%.2f char=%s", q:RequestedCount(), q:GetWaitLeft(), tostring(q:GetRequestedChars()[1])))

-- 第二人加入不重置计时
q:Request(2, "qiezi")
q:SetOnlineHumans(3)   -- 还有 1 个在线真人没入队，应继续等待
Check("second_request", q:RequestedCount() == 2 and math.abs(q:GetWaitLeft() - 20) < 1e-6
    and q:GetRequestedChars()[2] == "qiezi", string.format("count=%d waitLeft=%.2f", q:RequestedCount(), q:GetWaitLeft()))
Check("not_full_while_online_unrequested", q:Update(1.0) == nil
    and math.abs(q:GetWaitLeft() - 19) < 1e-6, string.format("waitLeft=%.2f", q:GetWaitLeft()))

-- 计时到 0 → timeout（服务端据此 AI 补位开局）
Check("timeout_near", q:Update(18.9) == nil and q:GetWaitLeft() > 0,
    string.format("waitLeft=%.2f", q:GetWaitLeft()))
Check("timeout_fires", q:Update(0.2) == "timeout" and q:GetWaitLeft() == 0,
    string.format("waitLeft=%.2f", q:GetWaitLeft()))

-- 取消流程
q:Reset()
Check("reset_clean", q:Status().active == false and q:RequestedCount() == 0 and q:GetRequestedChars()[1] == nil)
q:Request(1, "lazi")
q:Request(2, "taozi")
local closed, reason = q:Cancel(1)
Check("cancel_partial", closed == false and reason == "waiting" and q:RequestedCount() == 1
    and q:IsActive() == true and q:IsRequested(1) == false and q:IsRequested(2) == true,
    string.format("closed=%s reason=%s count=%d", tostring(closed), tostring(reason), q:RequestedCount()))
closed, reason = q:Cancel(2)
Check("cancel_last_closes", closed == true and reason == "cancelled" and q:IsActive() == false
    and q:GetWaitLeft() == 0 and q:RequestedCount() == 0,
    string.format("closed=%s reason=%s", tostring(closed), tostring(reason)))
closed, reason = q:Cancel(3)
Check("cancel_inactive", closed == false and reason == "inactive", tostring(reason))

-- 满 6 名真人立即 full
q:Reset()
q:SetOnlineHumans(6)
for i = 1, 6 do q:Request(i, Settings.CharacterOrder[(i - 1) % #Settings.CharacterOrder + 1]) end
Check("full_six", q:RequestedCount() == 6 and q:Update(0.016) == "full",
    string.format("count=%d waitLeft=%.2f", q:RequestedCount(), q:GetWaitLeft()))

-- 在线真人（≥2）全部都入了队 → 不可能再等来更多真人，立即 full
q:Reset()
q:SetOnlineHumans(3)
q:Request(1, "lazi")
q:Request(2, "leizi")
Check("all_online_wait", q:Update(0.016) == nil, string.format("count=%d humans=%d", q:RequestedCount(), q:GetOnlineHumans()))
q:Request(3, "qiezi")
Check("all_online_full", q:Update(0.016) == "full", string.format("count=%d humans=%d", q:RequestedCount(), q:GetOnlineHumans()))

-- 只有 1 名在线真人：不会因 onlineHumans 触发 full，必须等满 30 秒超时 AI 补位
q:Reset()
q:SetOnlineHumans(1)
q:Request(1, "lazi")
Check("solo_human_waits", q:Update(1.0) == nil and math.abs(q:GetWaitLeft() - 29) < 1e-6,
    string.format("waitLeft=%.2f", q:GetWaitLeft()))
Check("solo_human_near_timeout", q:Update(28.9) == nil and q:GetWaitLeft() > 0 and q:GetWaitLeft() < 0.2,
    string.format("waitLeft=%.3f", q:GetWaitLeft()))
Check("solo_human_timeout_30s", q:Update(0.2) == "timeout", "超时返回 timeout")

-- Status 字段完整
q:Reset()
q:SetOnlineHumans(4)
q:Request(7, "taozi")
local s = q:Status()
Check("status_fields", s.active == true and s.requested == 1 and s.humans == 4 and s.timeout == 30
    and s.maxHumans == 6 and math.abs(s.waitLeft - 30) < 1e-6 and q:IsRequested(7) == true,
    string.format("active=%s requested=%d humans=%d waitLeft=%.2f", tostring(s.active), s.requested, s.humans, s.waitLeft))
q:Request(nil, "lazi")
Check("nil_player_ignored", q:RequestedCount() == 1, "count=" .. q:RequestedCount())

-- 自定义参数（可注入更短超时/更少满员人数）
local q2 = Matchmaking.New({ timeout = 5, maxHumans = 2 })
Check("custom_opts", q2:GetTimeout() == 5 and q2:Status().maxHumans == 2,
    string.format("timeout=%s max=%s", tostring(q2:GetTimeout()), tostring(q2:Status().maxHumans)))
q2:Request(1, "lazi")
q2:Request(2, "lazi")
Check("custom_full", q2:Update(0.1) == "full", "2/2 满员")

print(string.format("[MMCHK] RESULT pass=%d fail=%d", pass, fail))

-- 逻辑检查完成后启动单机入口渲染选角页，让截图成为有效视觉证据
require("network.Standalone").Start()
