-- ============================================================================
-- Telemetry.lua — 轻量结构化埋点/日志（统一前缀 [EVENT]）
-- 只写本地日志与内存环形记录，不采集个人敏感信息、不做网络上报。
-- 记录：boot / match_start / restart / back_to_select / score / game_over /
--       net_error / net_reconnect / resource_error 等。
-- ============================================================================

local Telemetry = {}

local HISTORY_MAX = 64
local history_ = {}
local count_ = 0

---@param v any
---@return string
local function fmt(v)
    local tv = type(v)
    if tv == "number" then
        if v ~= v then return "nan" end
        if v == math.floor(v) and math.abs(v) < 1e12 then
            return string.format("%d", v)
        end
        return string.format("%.3f", v)
    elseif tv == "boolean" then
        return v and "true" or "false"
    end
    return (tostring(v):gsub("%s+", "_"))
end

--- 记录一条事件；fields 为可选键值表
---@param event string
---@param fields? table<string, any>
function Telemetry.Log(event, fields)
    if type(event) ~= "string" or event == "" then return end
    local parts = {}
    local flat = {}
    if type(fields) == "table" then
        local keys = {}
        for k in pairs(fields) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local v = fmt(fields[k])
            parts[#parts + 1] = tostring(k) .. "=" .. v
            flat[k] = fields[k]
        end
    end
    local line = "[EVENT] " .. event
    if #parts > 0 then line = line .. " " .. table.concat(parts, " ") end
    print(line)

    count_ = count_ + 1
    history_[#history_ + 1] = { event = event, fields = flat, line = line }
    if #history_ > HISTORY_MAX then
        table.remove(history_, 1)
    end
end

---@return integer 本次进程内累计事件数
function Telemetry.Count()
    return count_
end

---@return table[] 最近的事件记录快照（最多 64 条）
function Telemetry.History()
    local out = {}
    for i = 1, #history_ do out[i] = history_[i] end
    return out
end

--- 取最近一次指定名称的事件
---@param event string
---@return table|nil
function Telemetry.Last(event)
    for i = #history_, 1, -1 do
        if history_[i].event == event then return history_[i] end
    end
    return nil
end

--- 清空内存记录与计数（验证脚本用）
function Telemetry.Reset()
    history_ = {}
    count_ = 0
end

return Telemetry
