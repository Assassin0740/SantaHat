-- ============================================================================
-- Util.lua — 数学与通用小工具
-- ============================================================================

local Telemetry = require("core.Telemetry")

local Util = {}

--- 加载 NanoVG 字体；失败/返回负 id 时记录资源错误并继续（引擎使用兜底字体）
---@param ctx any
---@param name string
---@param path string
---@return boolean ok
---@return any id
function Util.CreateFont(ctx, name, path)
    local ok, id = pcall(function() return nvgCreateFont(ctx, name, path) end)
    local bad = not ok or id == nil or (type(id) == "number" and id < 0)
    if bad then
        print("[Util] 字体加载失败，使用引擎兜底: " .. tostring(path))
        Telemetry.Log("resource_error", { kind = "font", reason = "load_failed", path = path })
        return false, id
    end
    return true, id
end

--- 单帧最大推进时间（秒）：切后台恢复 / 严重卡顿时引擎可能给出数秒级 TimeStep，
--- 不限制会让对局被一帧跳完。60fps≈0.0167、10fps=0.1，正常帧不受影响。
Util.MAX_DT = 0.1

--- 钳制帧步长：负数 / nil / NaN 归零，超大值截到 MAX_DT
---@param dt any
---@return number
function Util.ClampDt(dt)
    local n = tonumber(dt)
    if n == nil or n ~= n or n <= 0 then return 0 end
    if n > Util.MAX_DT then return Util.MAX_DT end
    return n
end

---@param v number
---@param lo number
---@param hi number
---@return number
function Util.Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

---@param v number
---@return number
function Util.Clamp01(v)
    if v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

---@param a number
---@param b number
---@param t number
---@return number
function Util.Lerp(a, b, t)
    return a + (b - a) * t
end

---@param v number
---@param inMin number
---@param inMax number
---@param outMin number
---@param outMax number
---@return number
function Util.Remap(v, inMin, inMax, outMin, outMax)
    if math.abs(inMax - inMin) < 1e-6 then return outMin end
    local t = Util.Clamp01((v - inMin) / (inMax - inMin))
    return Util.Lerp(outMin, outMax, t)
end

---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@return number
function Util.Dist(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@return number
function Util.DistSq(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return dx * dx + dy * dy
end

---@param v number
---@return number
function Util.Sign(v)
    if v > 0 then return 1 end
    if v < 0 then return -1 end
    return 0
end

---@param a number
---@param b number
---@return number
function Util.Min(a, b)
    if a < b then return a end
    return b
end

---@param a number
---@param b number
---@return number
function Util.Max(a, b)
    if a > b then return a end
    return b
end

--- 帧率无关的指数趋近：current 以 speed 的速率逼近 target
---@param current number
---@param target number
---@param speed number
---@param dt number
---@return number
function Util.Approach(current, target, speed, dt)
    local k = Util.Clamp01(speed * dt)
    return current + (target - current) * k
end

--- 线性趋近：每步最多移动 maxDelta（用于加速度，不会像指数趋近那样越近越慢）
---@param current number
---@param target number
---@param maxDelta number
---@return number
function Util.MoveTowards(current, target, maxDelta)
    if maxDelta <= 0 then return current end
    if current < target then
        return math.min(current + maxDelta, target)
    end
    return math.max(current - maxDelta, target)
end

--- 确定性随机：服务器与单机用同一个种子序列，避免依赖全局 math.random 状态
local seed_ = 20261225

function Util.Seed(s)
    seed_ = s % 2147483647
    if seed_ <= 0 then seed_ = seed_ + 2147483646 end
end

---@param lo number
---@param hi number
---@return number
function Util.Random(lo, hi)
    seed_ = (seed_ * 48271) % 2147483647
    local r = seed_ / 2147483647
    if lo == nil then return r end
    return lo + (hi - lo) * r
end

---@return integer
function Util.RandomInt(lo, hi)
    return math.floor(Util.Random(lo, hi + 1))
end

---@param t table
---@return any
function Util.Pick(t)
    if #t == 0 then return nil end
    return t[Util.RandomInt(1, #t)]
end

--- 点是否落在轴对齐矩形内
---@param px number
---@param py number
---@param rx number 中心 x
---@param ry number 中心 y
---@param rw number 宽
---@param rh number 高
---@return boolean
function Util.InBox(px, py, rx, ry, rw, rh)
    return math.abs(px - rx) <= rw * 0.5 and math.abs(py - ry) <= rh * 0.5
end

-- ----------------------------------------------------------------------------
-- Variant 读取
-- Lua 侧写进 Variant 的数字一律是 Double，读回来时 GetInt / GetFloat 可能
-- 因类型不匹配而报错或返回 nil，所以统一走 pcall 兜底。
-- ----------------------------------------------------------------------------

---@param v Variant|nil
---@param default number
---@return number
function Util.VariantNum(v, default)
    if v == nil then return default end
    local okEmpty, empty = pcall(function() return v:IsEmpty() end)
    if okEmpty and empty then return default end
    local okF, f = pcall(function() return v:GetFloat() end)
    if okF and type(f) == "number" then return f end
    local okI, i = pcall(function() return v:GetInt() end)
    if okI and type(i) == "number" then return i end
    return default
end

---@param v Variant|nil
---@param default string
---@return string
function Util.VariantStr(v, default)
    if v == nil then return default end
    local okEmpty, empty = pcall(function() return v:IsEmpty() end)
    if okEmpty and empty then return default end
    local ok, s = pcall(function() return v:GetString() end)
    if ok and type(s) == "string" then return s end
    return default
end

---@param v Variant|nil
---@param default boolean
---@return boolean
function Util.VariantBool(v, default)
    if v == nil then return default end
    local okEmpty, empty = pcall(function() return v:IsEmpty() end)
    if okEmpty and empty then return default end
    local ok, b = pcall(function() return v:GetBool() end)
    if ok and type(b) == "boolean" then return b end
    return default
end

return Util
