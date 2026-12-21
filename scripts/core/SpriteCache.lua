-- ============================================================================
-- SpriteCache.lua — NanoVG 图片句柄缓存与贴图绘制
-- 客户端与单机共用。资源路径相对 assets/。
-- ============================================================================

local Settings = require("config.Settings")
local Telemetry = require("core.Telemetry")
require("core.PixelFilter")   -- 像素贴图最近邻过滤补丁（必须在首次创建图片前安装）

local SpriteCache = {}

---@type NVGContextWrapper|nil
local ctx_ = nil
---@type table<string, integer>
local images_ = {}
---@type table<string, {w: integer, h: integer}>
local sizes_ = {}
---@type table<string, boolean>
local warned_ = {}
---@type table<string, boolean>
local pending_ = {}
---@type table<string, boolean>
local ready_ = {}

-- 贴图的世界尺寸（世界单位），用于按世界单位绘制。
-- 像素画贴图统一取「源像素 × 整数倍 / BasePpu(45)」保持原比例：
-- 角色 2x（在 CharacterSheet 里定义）、帽子 1x、基地 4x；高分辨率背景 16.4 x 9.225。
SpriteCache.WorldSize = {
    ["image/game/Hat.png"]           = { 38 / Settings.BasePpu, 38 / Settings.BasePpu },
    ["image/game/SnowBall.png"]      = { 192 / 12, 64 / 12 },
    ["image/game/Snow.png"]          = { 48 / 100, 16 / 100 },
    ["image/game/BlueBase.png"]      = { 240 / Settings.BasePpu, 124 / Settings.BasePpu },
    ["image/game/RedBase.png"]       = { 240 / Settings.BasePpu, 124 / Settings.BasePpu },
    ["image/game/Background.png"]    = { 192 / 10, 108 / 10 },
    ["image/game/BackGroundBack.png"] = { 1024 / 12, 228 / 12 },
    ["image/game/BackdropWinter.png"] = { 16.4, 9.225 },
    ["image/game/BackdropPixel.png"] = { 16.4, 9.225 },
    ["image/game/GroundPixel.png"]   = { 96 / Settings.BasePpu, 30 / Settings.BasePpu },
    ["image/game/GroundPixelDrift.png"] = { 96 / Settings.BasePpu, 30 / Settings.BasePpu },
    ["image/game/GroundPixelIce.png"]   = { 96 / Settings.BasePpu, 30 / Settings.BasePpu },
    ["image/game/GroundPixelRidge.png"] = { 96 / Settings.BasePpu, 30 / Settings.BasePpu },
    ["image/game/PlatformPixel.png"] = { 112 / Settings.BasePpu, 30 / Settings.BasePpu },
    ["image/game/BaseSkirt.png"]     = { 140 / Settings.BasePpu, 18 / Settings.BasePpu },
    ["image/bg/sky_moon.png"]       = { 864 / Settings.BasePpu, 360 / Settings.BasePpu },
    ["image/bg/far_mountains.png"]  = { 480 / Settings.BasePpu, 120 / Settings.BasePpu },
    ["image/bg/mid_trees.png"]      = { 480 / Settings.BasePpu, 100 / Settings.BasePpu },
    ["image/bg/near_snow.png"]      = { 480 / Settings.BasePpu,  70 / Settings.BasePpu },
    ["image/bg/under_ground.png"]   = { 480 / Settings.BasePpu,  80 / Settings.BasePpu },
    ["image/game/Left.png"]          = { 42 / 12, 22 / 12 },
    ["image/game/Down.png"]          = { 514 / 12, 8 / 12 },
}

-- 皮肤专属圣诞帽贴图（Hat_Ice/Hat_Thunder/... 均 38x38 源像素）与经典帽同世界尺寸 38/45，
-- 保证背帽叠放间距、贴地位置与经典帽完全一致（换帽皮不改变任何碰撞/站位）。
for _, skin in ipairs(Settings.Skins) do
    if skin.hatPath ~= nil then
        SpriteCache.WorldSize[skin.hatPath] = { 38 / Settings.BasePpu, 38 / Settings.BasePpu }
    end
end

-- 雪球贴图三帧切片（原 meta：x/y/w/h，y 轴自下而上）
SpriteCache.SnowballFrames = {
    { x = 27,  y = 27, w = 10, h = 10 },
    { x = 86,  y = 22, w = 20, h = 20 },
    { x = 143, y = 15, w = 34, h = 34 },
}

-- 已知像素尺寸：资源异步下载完成前 nvgImageSize 会返回 0，用它兜底算 pattern
SpriteCache.PixelSize = {
    ["image/character/Lazi.png"]  = { 1472, 32 },
    ["image/character/Leizi.png"] = { 1472, 32 },
    ["image/character/Qiezi.png"] = { 1472, 32 },
    ["image/character/Taozi.png"] = { 1472, 32 },
    ["image/character/Lazi_Ice.png"]      = { 1472, 32 },
    ["image/character/Leizi_Thunder.png"] = { 1472, 32 },
    ["image/character/Qiezi_Flame.png"]   = { 1472, 32 },
    ["image/character/Taozi_Mint.png"]    = { 1472, 32 },
    ["image/game/SnowBall.png"]   = { 192, 64 },
    ["image/game/BackdropWinter.png"] = { 1920, 1080 },
    ["image/game/BackdropPixel.png"]  = { 480, 270 },
    ["image/game/GroundPixel.png"]    = { 96, 30 },
    ["image/game/GroundPixelDrift.png"] = { 96, 30 },
    ["image/game/GroundPixelIce.png"]   = { 96, 30 },
    ["image/game/GroundPixelRidge.png"] = { 96, 30 },
    ["image/game/PlatformPixel.png"]  = { 112, 30 },
    ["image/game/BaseSkirt.png"]      = { 140, 18 },
    ["image/bg/sky_moon.png"]       = { 864, 360 },
    ["image/bg/far_mountains.png"]  = { 480, 120 },
    ["image/bg/mid_trees.png"]      = { 480, 100 },
    ["image/bg/near_snow.png"]      = { 480, 70 },
    ["image/bg/under_ground.png"]   = { 480, 80 },
    ["image/fx/IntroFx.png"]          = { 64, 32 },
}

---@param context NVGContextWrapper
function SpriteCache.Init(context)
    ctx_ = context
    images_ = {}
    sizes_ = {}
    warned_ = {}
    pending_ = {}
    ready_ = {}
end

--- 发起异步加载：等 DWP 真实纹理就绪后再建 NanoVG 句柄
--- 贴图属于 DWP 媒体资源，未下载完成时 nvgCreateImage 只会拿到 16x16 占位纹理，
--- 而句柄按「路径 + flags」共享并缓存尺寸 —— 建早了就永久锁死在占位上。
---@param path string
function SpriteCache.Load(path)
    if ctx_ == nil then return end
    if ready_[path] or pending_[path] or warned_[path] then return end
    pending_[path] = true

    cache:GetResourceAsync("Texture2D", path, function(resource)
        pending_[path] = nil
        if resource == nil then
            warned_[path] = true
            print("[SpriteCache] 资源加载失败: " .. path)
            Telemetry.Log("resource_error", { kind = "texture", reason = "load_failed", path = path })
            return
        end

        -- 手绘像素画贴图（角色/道具/基地）保持最近邻采样，边缘利落不发虚；
        -- 1920x1080 的冬夜背景是平滑渐变插画，用默认线性过滤缩放才细腻无锯齿。
        local flags = (path == Settings.Textures.BackdropWinter) and 0 or (NVG_IMAGE_NEAREST or 32)
        local h = nvgCreateImage(ctx_, path, flags)
        if h == nil or h < 0 then
            warned_[path] = true
            print("[SpriteCache] nvgCreateImage 失败: " .. path)
            Telemetry.Log("resource_error", { kind = "texture", reason = "create_failed", path = path })
            return
        end

        local w, hh = nvgImageSize(ctx_, h)
        images_[path] = h
        sizes_[path] = { w = w or 0, h = hh or 0 }
        ready_[path] = true
        print(string.format("[SpriteCache] 就绪 %s (%dx%d)", path, sizes_[path].w, sizes_[path].h))
    end)
end

--- 贴图是否已就绪（真实纹理已下载并建好句柄）
---@param path string
---@return boolean
function SpriteCache.IsReady(path)
    return ready_[path] == true
end

--- 取图片句柄；未就绪时返回 -1 并（首次）发起加载
---@param path string
---@return integer handle 失败为 -1
function SpriteCache.Get(path)
    local h = images_[path]
    if h ~= nil and h >= 0 then return h end
    SpriteCache.Load(path)
    return -1
end

--- 取图片像素尺寸；未就绪时用已知尺寸兜底（仅用于算 pattern，不会让占位纹理被画出来）
---@param path string
---@return integer w
---@return integer h
function SpriteCache.Size(path)
    local h = SpriteCache.Get(path)
    if h < 0 then return 0, 0 end
    local s = sizes_[path]
    if s ~= nil and s.w > 0 and s.h > 0 then return s.w, s.h end
    local k = SpriteCache.PixelSize[path]
    if k ~= nil then return k[1], k[2] end
    -- 阵营描边图集（1656x36）兜底尺寸，资源就绪前也能正确算 pattern
    if path:find("image/character/", 1, true) ~= nil
        and (path:find("_Blue%.png$") ~= nil or path:find("_Red%.png$") ~= nil
            or path:find("_Yellow%.png$") ~= nil) then
        local cs = Settings.CharacterSheet
        return cs.OutlinedFrameSize * cs.FrameCount, cs.OutlinedFrameSize
    end
    return 0, 0
end

--- 预加载全部贴图，避免首帧卡顿
function SpriteCache.Prewarm()
    for _, p in pairs(Settings.Textures) do
        SpriteCache.Load(p)
    end
    -- 入场演出像素特效图集（Settings.IntroFx 与 PixelFx 独立表）
    if Settings.IntroFx ~= nil and Settings.IntroFx.path ~= nil then
        SpriteCache.Load(Settings.IntroFx.path)
    end
    -- 多层视差背景贴图（Settings.Parallax 独立表；未就绪时由 View 跳过 / 回退旧链）
    if Settings.Parallax ~= nil then
        for _, layer in ipairs(Settings.Parallax.layers or {}) do
            if layer.path ~= nil then SpriteCache.Load(layer.path) end
        end
        if Settings.Parallax.under ~= nil and Settings.Parallax.under.path ~= nil then
            SpriteCache.Load(Settings.Parallax.under.path)
        end
    end
    -- 极光帘幕贴图（SkyFx.BANDS 独立表，不在 Settings.Textures / Parallax 里）；
    -- 不预热的话懒加载会让极光晚几秒才亮（上一轮实测到 frame 1500+ 才就绪）
    for _, p in ipairs({ "image/bg/aurora_violet.png", "image/bg/aurora_green.png", "image/bg/aurora_teal.png" }) do
        SpriteCache.Load(p)
    end
    local function loadTeam(path)
        if not path:find("%.png$") then return end
        for _, suffix in pairs(Settings.CharacterSheet.OutlineSuffix) do
            SpriteCache.Load((path:gsub("%.png$", suffix .. ".png")))
        end
        local selfSuffix = Settings.CharacterSheet.SelfOutlineSuffix
        if selfSuffix ~= nil then
            SpriteCache.Load((path:gsub("%.png$", selfSuffix .. ".png")))
        end
    end
    for _, id in ipairs(Settings.CharacterOrder) do
        local p = Settings.CharacterSheet.Path(id)
        SpriteCache.Load(p)
        loadTeam(p)
    end
    -- 皮肤图集（含付费换色版）；与经典同路径的会自动去重
    for _, skin in ipairs(Settings.Skins) do
        if skin.path then
            SpriteCache.Load(skin.path)
            loadTeam(skin.path)
        end
    end
    -- 皮肤专属圣诞帽贴图（经典红帽 Hat 已随 Settings.Textures 载入）
    for _, skin in ipairs(Settings.Skins) do
        if skin.hatPath then
            SpriteCache.Load(skin.hatPath)
        end
    end
end

--- 角色/皮肤图集对应的阵营描边版本路径（1 蓝 / 2 红；无对应描边返回原路径）
---@param path string
---@param camp integer
---@return string
function SpriteCache.TeamSheetPath(path, camp)
    local suffix = Settings.CharacterSheet.OutlineSuffix[camp]
    if suffix == nil or path == nil then return path end
    local out = path:gsub("%.png$", suffix .. ".png")
    if out == path then return path end
    return out
end

--- 本地玩家自己的金色描边版本路径（与阵营描边同规格 36x36 帧格）
---@param path string
---@return string
function SpriteCache.SelfSheetPath(path)
    local suffix = Settings.CharacterSheet.SelfOutlineSuffix
    if suffix == nil or path == nil then return path end
    local out = path:gsub("%.png$", suffix .. ".png")
    if out == path then return path end
    return out
end

-- ----------------------------------------------------------------------------
-- 绘制
-- ----------------------------------------------------------------------------

--- 以世界坐标为中心画整张贴图
---@param path string
---@param sx number 屏幕 x（中心）
---@param sy number 屏幕 y（中心）
---@param ppu number 每世界单位的像素数
---@param opts? table { alpha, flipX, rot, scale, tint }
function SpriteCache.Draw(path, sx, sy, ppu, opts)
    opts = opts or {}
    local img = SpriteCache.Get(path)
    if img < 0 then return end

    local ws = SpriteCache.WorldSize[path]
    local w, h
    if ws then
        w, h = ws[1] * ppu, ws[2] * ppu
    else
        local pw, ph = SpriteCache.Size(path)
        w, h = pw, ph
    end

    local scale = opts.scale or 1.0
    w, h = w * scale, h * scale

    nvgSave(ctx_)
    nvgTranslate(ctx_, sx, sy)
    if opts.rot and opts.rot ~= 0 then
        nvgRotate(ctx_, opts.rot)
    end
    if opts.flipX then
        nvgScale(ctx_, -1, 1)
    end

    nvgBeginPath(ctx_)
    nvgRect(ctx_, -w * 0.5, -h * 0.5, w, h)

    local paint
    if opts.tint then
        local c = opts.tint
        paint = nvgImagePatternTinted(ctx_, -w * 0.5, -h * 0.5, w, h, 0, img,
            nvgRGBA(c[1], c[2], c[3], c[4] or 255))
    else
        paint = nvgImagePattern(ctx_, -w * 0.5, -h * 0.5, w, h, 0, img, opts.alpha or 1.0)
    end
    nvgFillPaint(ctx_, paint)
    nvgFill(ctx_)
    nvgRestore(ctx_)
end

--- 画贴图的一个切片（源矩形以像素计，y 轴自下而上，与 Unity meta 一致）
---@param path string
---@param rect table { x, y, w, h } 源矩形
---@param sx number 屏幕中心 x
---@param sy number 屏幕中心 y
---@param worldW number 目标世界宽
---@param worldH number 目标世界高
---@param ppu number
---@param opts? table { alpha, flipX, rot, tint }
function SpriteCache.DrawRect(path, rect, sx, sy, worldW, worldH, ppu, opts)
    opts = opts or {}
    local img = SpriteCache.Get(path)
    if img < 0 then return end

    local iw, ih = SpriteCache.Size(path)
    if iw == 0 then return end

    local dw, dh = worldW * ppu, worldH * ppu
    local scaleX = dw / rect.w
    local scaleY = dh / rect.h

    -- Unity 的 rect.y 自下而上，图片像素自上而下
    local srcTop = ih - (rect.y + rect.h)

    nvgSave(ctx_)
    nvgTranslate(ctx_, sx, sy)
    if opts.rot and opts.rot ~= 0 then
        nvgRotate(ctx_, opts.rot)
    end
    if opts.flipX then
        nvgScale(ctx_, -1, 1)
    end

    nvgBeginPath(ctx_)
    nvgRect(ctx_, -dw * 0.5, -dh * 0.5, dw, dh)

    -- pattern 的原点要偏移到切片位置：整图缩放后减去切片左上角
    local ox = -dw * 0.5 - rect.x * scaleX
    local oy = -dh * 0.5 - srcTop * scaleY
    local paint
    if opts.tint then
        local c = opts.tint
        paint = nvgImagePatternTinted(ctx_, ox, oy, iw * scaleX, ih * scaleY, 0, img,
            nvgRGBA(c[1], c[2], c[3], c[4] or 255))
    else
        paint = nvgImagePattern(ctx_, ox, oy, iw * scaleX, ih * scaleY, 0, img, opts.alpha or 1.0)
    end
    nvgFillPaint(ctx_, paint)
    nvgFill(ctx_)
    nvgRestore(ctx_)
end

--- 画任意像素图集（sheet = { path, sheetH, frames = { name -> {x,y,w,h} } }，y 自顶向下）里的一帧
---@param sheet table
---@param name string
---@param sx number
---@param sy number
---@param pxWorld number 单个精灵像素对应的世界尺寸
---@param ppu number
---@param opts? table
function SpriteCache.DrawSheetFx(sheet, name, sx, sy, pxWorld, ppu, opts)
    if sheet == nil then return end
    local fr = sheet.frames[name]
    if fr == nil then return end
    local rect = { x = fr.x, y = sheet.sheetH - fr.y - fr.h, w = fr.w, h = fr.h }
    SpriteCache.DrawRect(sheet.path, rect, sx, sy, fr.w * pxWorld, fr.h * pxWorld, ppu, opts)
end

--- 画像素特效图集（Settings.PixelFx）里的一帧
---@param name string 帧名（Settings.PixelFx.frames 的键）
---@param sx number 屏幕中心 x
---@param sy number 屏幕中心 y
---@param pxWorld number 单个精灵像素对应的世界尺寸
---@param ppu number 每世界单位的屏幕像素
---@param opts? table { alpha, flipX, rot, tint = {r,g,b,a} }
function SpriteCache.DrawFx(name, sx, sy, pxWorld, ppu, opts)
    SpriteCache.DrawSheetFx(Settings.PixelFx, name, sx, sy, pxWorld, ppu, opts)
end

--- 画开局入场演出像素特效（Settings.IntroFx）里的一帧
---@param name string
---@param sx number
---@param sy number
---@param pxWorld number
---@param ppu number
---@param opts? table { alpha, flipX, rot, tint = {r,g,b,a} }
function SpriteCache.DrawIntroFx(name, sx, sy, pxWorld, ppu, opts)
    SpriteCache.DrawSheetFx(Settings.IntroFx, name, sx, sy, pxWorld, ppu, opts)
end

--- 画角色图集的一帧
---@param charId string
---@param frameIndex integer 0..45
---@param sx number
---@param sy number
---@param ppu number
---@param opts? table { alpha, flipX, tint, skinPath? }
function SpriteCache.DrawCharacterFrame(charId, frameIndex, sx, sy, ppu, opts)
    opts = opts or {}
    local cs = Settings.CharacterSheet
    local path = opts.skinPath or cs.Path(charId)
    local fs, world = cs.FrameSize, cs.WorldSize
    -- 像素描边：本地玩家自己用 _Yellow 金色描边；其余蓝方用 _Blue、红方用 _Red；
    -- 金色描边未就绪时回退阵营描边，再不行回退原图集
    local outlined = nil
    if opts.self then
        local selfPath = SpriteCache.SelfSheetPath(path)
        if selfPath ~= path and SpriteCache.Get(selfPath) >= 0 then outlined = selfPath end
    end
    if outlined == nil and opts.camp ~= nil then
        local teamPath = SpriteCache.TeamSheetPath(path, opts.camp)
        if teamPath ~= path and SpriteCache.Get(teamPath) >= 0 then outlined = teamPath end
    end
    if outlined ~= nil then
        path, fs, world = outlined, cs.OutlinedFrameSize, cs.OutlinedWorldSize
    end
    local rect = { x = frameIndex * fs, y = 0, w = fs, h = fs }
    SpriteCache.DrawRect(path, rect, sx, sy, world, world, ppu, opts)
end

return SpriteCache
