-- ============================================================================
-- SafeArea.lua — 刘海 / 圆角 / 手势条安全区换算
-- NanoVG（Hud）用物理像素边距；urhox-libs/UI（Menu）用 UI.GetSafeAreaInsets()。
-- 引擎不支持或桌面无安全区时返回全 0，布局与原先一致。
-- ============================================================================

local SafeArea = {}

local ZERO = { left = 0, top = 0, right = 0, bottom = 0 }

---@param v any
---@return number
local function toNum(v)
    local n = tonumber(v)
    if n == nil or n ~= n or n < 0 then return 0 end
    return n
end

--- 读取物理像素安全区边距（供 NanoVG 全分辨率层使用）
---@param w integer 物理像素宽
---@param h integer 物理像素高
---@return table { left, top, right, bottom }
function SafeArea.Physical(w, h)
    if type(GetSafeAreaInsets) ~= "function" then return ZERO end
    local ok, rect = pcall(GetSafeAreaInsets, false)
    if not ok or rect == nil then return ZERO end
    local mn, mx = rect.min, rect.max
    if mn == nil or mx == nil then return ZERO end

    local left, top = toNum(mn.x), toNum(mn.y)
    local right, bottom = toNum(mx.x), toNum(mx.y)

    -- 异常值保护：单边安全区不超过视口 35%，避免布局被挤到看不见
    w = tonumber(w) or 0
    h = tonumber(h) or 0
    if w > 0 then
        local lim = w * 0.35
        left = math.min(left, lim)
        right = math.min(right, lim)
        if left + right > lim * 1.5 then
            left, right = 0, 0
        end
    else
        left, right = 0, 0
    end
    if h > 0 then
        local lim = h * 0.35
        top = math.min(top, lim)
        bottom = math.min(bottom, lim)
        if top + bottom > lim * 1.5 then
            top, bottom = 0, 0
        end
    else
        top, bottom = 0, 0
    end

    return { left = left, top = top, right = right, bottom = bottom }
end

--- 读取基准像素安全区边距（供以基准像素绘制的 NanoVG 层使用）
---@param w number 基准像素宽
---@param h number 基准像素高
---@param scale number 基准像素 → 物理像素倍率
---@return table { left, top, right, bottom }
function SafeArea.Logical(w, h, scale)
    local s = tonumber(scale)
    if s == nil or s ~= s or s <= 0 then s = 1 end
    local p = SafeArea.Physical((tonumber(w) or 0) * s, (tonumber(h) or 0) * s)
    return { left = p.left / s, top = p.top / s, right = p.right / s, bottom = p.bottom / s }
end

--- 读取 UI 基准像素安全区边距（供 urhox-libs/UI 控件定位）
--- 依赖 UI 已初始化；不可用时返回全 0。
---@return table { left, top, right, bottom }
function SafeArea.UIInsets()
    local ok, ret = pcall(function()
        local UI = require("urhox-libs.UI")
        if UI and UI.GetSafeAreaInsets then return UI.GetSafeAreaInsets() end
    end)
    if not ok or ret == nil then return ZERO end
    return {
        left = toNum(ret.left),
        top = toNum(ret.top),
        right = toNum(ret.right),
        bottom = toNum(ret.bottom),
    }
end

return SafeArea
