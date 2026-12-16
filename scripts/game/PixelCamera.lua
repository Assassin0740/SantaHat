-- ============================================================================
-- PixelCamera.lua — 像素风摄像机
--
-- 世界（背景/地面/角色/特效）先画到一张低分辨率纹理上（约 640x360），
-- 再用最近邻采样放大铺满整屏；HUD、引导文字、虚拟控件等仍按窗口分辨率绘制，
-- 这样画面是统一的像素块，文字又保持清晰。
-- ============================================================================

local Telemetry = require("core.Telemetry")

local PixelCamera = {}

-- 低分辨率目标高度基准：360p。1080p 下正好 3 倍整数放大，720p 下 2 倍。
PixelCamera.BASE_HEIGHT = 360

---@type NVGContextWrapper|nil
local ctx_ = nil
---@type Texture2D|nil
local tex_ = nil
---@type integer
local video_ = 0
local lw_, lh_ = 0, 0

--- 释放低分辨率渲染目标
function PixelCamera.Destroy()
    if ctx_ ~= nil and video_ ~= 0 then
        nvgDeleteVideo(ctx_, video_)
    end
    video_ = 0
    if tex_ ~= nil then
        tex_:Dispose()
    end
    tex_ = nil
    ctx_ = nil
    lw_, lh_ = 0, 0
end

--- 由窗口尺寸算低分辨率世界尺寸：放大倍数取尽量大的整数
---@param w integer
---@param h integer
---@return integer lowW
---@return integer lowH
---@return integer scale
function PixelCamera.GetLowSize(w, h)
    local scale = math.max(1, math.floor(h / PixelCamera.BASE_HEIGHT + 0.5))
    local lw = math.floor(w / scale)
    local lh = math.floor(h / scale)
    return lw, lh, scale
end

--- 低分辨率纹理是否已就绪（供渲染层判断世界是否会被放大）
---@return boolean
function PixelCamera.IsActive()
    return tex_ ~= nil
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@return boolean
local function Ensure(ctx, w, h)
    local lw, lh = PixelCamera.GetLowSize(w, h)
    if lw < 16 or lh < 16 then return false end
    if tex_ ~= nil and ctx_ == ctx and lw == lw_ and lh == lh_ then return true end

    if tex_ ~= nil then PixelCamera.Destroy() end

    local t = Texture2D:new()
    t:SetNumLevels(1)
    if not t:SetSize(lw, lh, Graphics:GetRGBAFormat(), TEXTURE_RENDERTARGET) then
        print(string.format("[PixelCamera] 创建低分辨率纹理失败 %dx%d", lw, lh))
        Telemetry.Log("resource_error", { kind = "pixelcam", reason = "texture_create_failed" })
        t:Dispose()
        return false
    end
    -- 放大时必须是最近邻，否则像素块会被插值糊掉
    t:SetFilterMode(FILTER_NEAREST)
    t:SetAddressMode(COORD_U, ADDRESS_CLAMP)
    t:SetAddressMode(COORD_V, ADDRESS_CLAMP)

    local v = nvgCreateVideo(ctx, t)
    if v == nil or v == 0 then
        print("[PixelCamera] nvgCreateVideo 失败，回退为直接渲染")
        Telemetry.Log("resource_error", { kind = "pixelcam", reason = "video_create_failed" })
        t:Dispose()
        return false
    end

    ctx_, tex_, video_, lw_, lh_ = ctx, t, v, lw, lh
    print(string.format("[PixelCamera] 低分辨率世界 %dx%d（窗口 %dx%d）", lw, lh, w, h))
    return true
end

--- 把世界画到低分辨率渲染目标。drawFn(lw, lh) 负责用低分辨率坐标画完整世界。
--- 创建失败时回退为直接调用 drawFn(w, h)。
---@param ctx NVGContextWrapper
---@param w integer 窗口宽（物理像素）
---@param h integer 窗口高（物理像素）
---@param drawFn fun(lw: integer, lh: integer)
---@return integer usedW
---@return integer usedH
function PixelCamera.DrawWorld(ctx, w, h, drawFn)
    if not Ensure(ctx, w, h) then
        drawFn(w, h)
        return w, h
    end

    nvgSetRenderTarget(ctx, tex_)
    nvgBeginFrame(ctx, lw_, lh_, 1.0)

    -- 渲染目标不会自动清屏：先用 COPY 合成模式铺一层透明底
    nvgGlobalCompositeOperation(ctx, NVG_COPY)
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, lw_, lh_)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 0))
    nvgFill(ctx)
    nvgGlobalCompositeOperation(ctx, NVG_SOURCE_OVER)

    drawFn(lw_, lh_)
    nvgEndFrame(ctx)
    nvgSetRenderTarget(ctx, nil)
    return lw_, lh_
end

--- 在调用方已 nvgBeginFrame(窗口分辨率) 的帧内，把低分辨率世界最近邻放大铺满整屏
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@return boolean
function PixelCamera.Blit(ctx, w, h)
    if video_ == 0 then return false end
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, h)
    local paint = nvgImagePattern(ctx, 0, 0, w, h, 0, video_, 1.0)
    nvgFillPaint(ctx, paint)
    nvgFill(ctx)
    return true
end

return PixelCamera
