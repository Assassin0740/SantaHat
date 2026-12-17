-- ============================================================================
-- Viewport.lua — 物理像素 / DPR / 基准像素换算
--
-- 约定：界面层（HUD、浮字、引导、安全区、Menu、VirtualControls）统一用
-- “基准像素”坐标绘制；物理像素 = 基准像素 × scale。
-- scale 与 urhox-libs/UI 的 UI.Scale.DEFAULT（DPR_DENSITY_ADAPTIVE）完全一致：
--   scale = dpr × clamp(sqrt(min(物理宽, 物理高) / dpr / 720), 0.625, 1)
-- 桌面 DPR = 1 时 scale = 1，与原先 1920x1080 物理像素布局逐像素相同；
-- 高 DPR 手机（如 2400x1080 @3x）上界面按 DPR 放大，文字/按钮不再只有
-- 物理像素大小（原先 13px 文字在 3x 屏上约 4pt，不可读）。
--
-- 世界层与界面层现在都按同一逻辑分辨率直接绘制：nvgBeginFrame(ctx, 基准宽, 基准高, scale)
-- 输出到物理像素，世界画面由 NanoVG 平滑缩放，不再经过 360p 低分辨率像素化纹理。
-- ============================================================================

local Viewport = {}

Viewport.physW = 1920     -- 物理像素宽
Viewport.physH = 1080     -- 物理像素高
Viewport.dpr = 1          -- 设备像素比
Viewport.scale = 1        -- 基准像素 → 物理像素倍率（= UI.GetScale()）
Viewport.width = 1920     -- 基准像素宽（逻辑宽）
Viewport.height = 1080    -- 基准像素高（逻辑高）
Viewport.changed = false  -- 最近一次 Refresh 是否发生尺寸/缩放变化
Viewport.generation = 0   -- 尺寸/缩放变化代数（每次变化 +1）

--- 纯函数：由物理尺寸和设备 DPR 计算基准像素视口
---@param pw number 物理像素宽
---@param ph number 物理像素高
---@param dpr number 设备像素比
---@return number scale, number w, number h
function Viewport.Compute(pw, ph, dpr)
    pw = tonumber(pw) or 0
    ph = tonumber(ph) or 0
    dpr = tonumber(dpr) or 1
    if dpr ~= dpr or dpr <= 0 then dpr = 1 end
    if pw <= 0 then pw = 1920 end
    if ph <= 0 then ph = 1080 end
    -- 与 UI.Scale.DPR_DENSITY_ADAPTIVE 一致：短边 CSS 像素相对 720 的密度自适应
    local shortCss = math.min(pw, ph) / dpr
    local density = math.sqrt(shortCss / 720)
    if density < 0.625 then density = 0.625 elseif density > 1.0 then density = 1.0 end
    local scale = dpr * density
    if scale ~= scale or scale <= 0 then scale = 1 end
    return scale, pw / scale, ph / scale
end

--- 读取当前图形对象：优先全局 graphics（离线验证可替换为带假 DPR/尺寸的代理）
---@return any
local function graphicsObj()
    local g = rawget(_G, "graphics")
    if g ~= nil then return g end
    return GetGraphics()
end

--- 从图形对象读取物理宽高与 DPR（字段缺失时回退 GetWidth/GetHeight）
---@param g any
---@return number, number, number
local function readGraphics(g)
    if g == nil then return 1920, 1080, 1 end
    local pw, ph = nil, nil
    local okSize, sw, sh = pcall(function() return g.width, g.height end)
    if okSize then pw, ph = sw, sh end
    if type(pw) ~= "number" then
        local okW, v = pcall(function() return g:GetWidth() end)
        if okW and type(v) == "number" then pw = v end
    end
    if type(ph) ~= "number" then
        local okH, v = pcall(function() return g:GetHeight() end)
        if okH and type(v) == "number" then ph = v end
    end
    local dpr = 1
    local okD, d = pcall(function() return g:GetDPR() end)
    if okD and type(d) == "number" and d == d and d > 0 then dpr = d end
    return pw, ph, dpr
end

--- 刷新缓存的视口数据
---@return number w 基准像素宽
---@return number h 基准像素高
---@return number scale 基准像素 → 物理像素倍率
---@return number dpr 设备像素比
function Viewport.Refresh()
    local pw, ph, dpr = readGraphics(graphicsObj())
    local scale, w, h = Viewport.Compute(pw, ph, dpr)
    local changed = (pw ~= Viewport.physW) or (ph ~= Viewport.physH)
        or (scale ~= Viewport.scale) or (w ~= Viewport.width) or (h ~= Viewport.height)
    Viewport.physW, Viewport.physH = pw, ph
    Viewport.dpr = dpr
    Viewport.scale = scale
    Viewport.width, Viewport.height = w, h
    Viewport.changed = changed
    if changed then Viewport.generation = Viewport.generation + 1 end
    return w, h, scale, dpr
end

--- 物理像素坐标 → 基准像素坐标（鼠标/触摸输入换算）
---@param x number
---@param y number
---@param scale number|nil 默认当前缓存 scale
---@return number, number
function Viewport.ToLogical(x, y, scale)
    local s = scale or Viewport.scale
    if type(s) ~= "number" or s <= 0 then s = 1 end
    return x / s, y / s
end

return Viewport
