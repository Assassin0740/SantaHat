-- ============================================================================
-- PixelFilter.lua — 运行时图片采样过滤（最近邻）补丁
--
-- 问题：平台运行时下载的 urhox-libs（临时缓存目录）里，UI/Core/ImageCache.lua
--   与 VirtualControls 创建图片都传 flags=0（线性过滤）；工作区 urhox-libs/
--   不参与运行时加载且被 .gitignore 忽略，改它不会生效，也无法随工程提交。
--   结果：商店立绘（64x64 像素画）放大到 ~140px 时发虚。
--
-- 方案：在 Lua 侧包装全局 nvgCreateImage —— 调用方传 flags == 0 时，除少量
--   平滑插画（主菜单背景 / 世界背景 / 高分辨率启动页 LOGO / 抗锯齿金币）保持
--   线性过滤外，其余像素风贴图（皮肤立绘 / 九宫格按钮 / 头像框 / 徽章 / 摇杆
--   贴图 / 轮盘等）改用 NVG_IMAGE_NEAREST，放大保持硬边像素格。
--   只影响采样过滤，不改绘制/布局/规则；显式传非 0 flags 的调用原样透传。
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
    return (rawget(_G, "NVG_IMAGE_NEAREST") or 32)
end

--- 包装全局 nvgCreateImage（幂等；无该全局时返回 false）
---@return boolean
function PixelFilter.Install()
    if PixelFilter.installed then return true end
    local orig = rawget(_G, "nvgCreateImage")
    if type(orig) ~= "function" then return false end
    PixelFilter.orig = orig
    _G.nvgCreateImage = function(ctx, path, flags)
        local resolved = PixelFilter.ResolveFlags(path, flags)
        if type(path) == "string" then PixelFilter.applied[path] = resolved end
        return orig(ctx, path, resolved)
    end
    PixelFilter.installed = true
    return true
end

---@param path string
---@return integer|nil
function PixelFilter.GetAppliedFlags(path)
    return PixelFilter.applied[path]
end

PixelFilter.Install()

return PixelFilter
