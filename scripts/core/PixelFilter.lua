-- ============================================================================
-- PixelFilter.lua — 图片采样过滤规则（纯函数，无全局/宿主改写）
--
-- 像素风贴图应使用 NVG_IMAGE_NEAREST 最近邻采样；平滑插画（背景 / 启动页 LOGO）
-- 保持线性过滤。为满足平台隐私静态扫描要求（禁止改写宿主全局 nvgCreateImage /
-- 动态成员访问），这里不再包装全局函数，只保留过滤标志判定规则；
-- 自定义绘制路径（SpriteCache / Hud）可直接传 NVG_IMAGE_NEAREST。
-- ============================================================================

local PixelFilter = {
    installed = false,
    smoothArt = {
        ["image/ui/menu_bg.png"] = true,        -- 1920x1080 渐变背景插画
        ["image/ui/splash_logo.png"] = true,    -- White Jade 高分辨率白坠工作室 LOGO
        ["image/ui/coin.png"] = true,           -- 96x96 抗锯齿矢量风金币（缩小显示）
        ["image/game/BackdropWinter.png"] = true, -- 世界背景插画（SpriteCache 已单独处理）
    },
    applied = {},   -- path -> 实际传给 nvgCreateImage 的 flags（供验证/调试读取）
}

---@param path string
---@param flags number|nil
---@return integer
function PixelFilter.ResolveFlags(path, flags)
    flags = tonumber(flags) or 0
    if flags ~= 0 then return flags end
    if type(path) == "string" and PixelFilter.smoothArt[path] then return 0 end
    return (NVG_IMAGE_NEAREST or 32)
end

--- 保留接口兼容：不再改写全局 nvgCreateImage
---@return boolean
function PixelFilter.Install()
    return false
end

--- 保留接口兼容：不再改写 UI 库内部 ImageCache
---@return boolean
function PixelFilter.InstallImageRetry()
    return false
end

---@param path string
---@return integer|nil
function PixelFilter.GetAppliedFlags(path)
    return PixelFilter.applied[path]
end

return PixelFilter
