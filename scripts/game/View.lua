-- ============================================================================
-- View.lua — NanoVG 渲染层（客户端与单机共用）
-- 只读节点 Vars 与位置，不参与任何规则判定。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local Viewport = require("core.Viewport")
local SafeArea = require("core.SafeArea")
local World = require("core.World")
local SpriteCache = require("core.SpriteCache")
local Profile = require("core.Profile")

local View = {}

-- 节点中心到脚底的世界距离（与 DrawPlayers 的 footY 换算一致）
local CHAR_FOOT_DROP = Settings.PlayerBody.Height * 0.5 - Settings.PlayerBody.OffsetY

---@type NVGContextWrapper|nil
View.ctx = nil
---@type Scene|nil
View.scene = nil
View.cameraX = 0
View.cameraY = Settings.Level.Camera.y
View.ppu = 50            -- 每世界单位的像素数（运行时按分辨率算）
View.shake = 0
View.shakeTime = 0
View.flash = 0
View.time = 0

-- 飘字
View.floaters = {}

-- 粒子（雪花爆散）
View.particles = {}

-- 冲击环（弹板 / 入库 / 命中）
View.rings = {}

-- 雪球拖尾（按节点名缓存最近若干帧的位置）
View.ballTrail = {}

-- 冲击闪光（雪球炸开 / 命中 / 满蓄力）：世界坐标的柔光扩散 + 白芯
View.shocks = {}

-- 上一帧推进步长与帧号（View.Update 写入；绘制期程序化特效用它们估算速度/避免重复触发）
View.dt = 0
View.frameId = 0

-- 每个玩家的运动/落地追踪（脚步雪尘、落地雪雾；只读节点位置，不参与规则）
View.playerFx = {}

-- 粒子总量上限：极端连点/全员奔跑时也把每帧绘制开销压在可控范围
View.MAX_PARTICLES = 420

-- 氛围雪花（屏幕空间，三层视差）
View.flakes = nil

-- 本地玩家 id：用于高亮「自己」和画屏幕外指向箭头（0 = 未指定）
View.localPlayerId = 0

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

---@param ctx NVGContextWrapper
---@param scene Scene
function View.Init(ctx, scene)
    View.ctx = ctx
    View.scene = scene
    SpriteCache.Init(ctx)
    SpriteCache.Prewarm()
    View.floaters = {}
    View.particles = {}
    View.rings = {}
    View.shocks = {}
    View.ballTrail = {}
    View.playerFx = {}
    View.dt = 0
    View.flakes = nil
    View.EnsureSize()
end

-- ----------------------------------------------------------------------------
-- 通用绘制小工具（NanoVG 渐变模拟柔光 / 软阴影 / 冲击环）
-- ----------------------------------------------------------------------------

--- 柔光：中心 alpha → 0 的径向渐变圆
---@param ctx NVGContextWrapper
---@param sx number
---@param sy number
---@param radius number 像素半径
---@param r number
---@param g number
---@param b number
---@param a number 0-255
local function Glow(ctx, sx, sy, radius, r, g, b, a)
    if a <= 0 or radius <= 0 then return end
    local paint = nvgRadialGradient(ctx, sx, sy, 0, radius,
        nvgRGBA(r, g, b, a), nvgRGBA(r, g, b, 0))
    nvgBeginPath(ctx)
    nvgCircle(ctx, sx, sy, radius)
    nvgFillPaint(ctx, paint)
    nvgFill(ctx)
end

--- 软椭圆投影：把圆形径向渐变纵向压扁成椭圆
---@param ctx NVGContextWrapper
---@param sx number
---@param sy number
---@param rx number 像素横半径
---@param ry number 像素纵半径
---@param r number
---@param g number
---@param b number
---@param a number 0-255
local function SoftEllipse(ctx, sx, sy, rx, ry, r, g, b, a)
    if a <= 0 or rx <= 0 or ry <= 0 then return end
    nvgSave(ctx)
    nvgTranslate(ctx, sx, sy)
    nvgScale(ctx, 1, ry / rx)
    local paint = nvgRadialGradient(ctx, 0, 0, rx * 0.2, rx,
        nvgRGBA(r, g, b, a), nvgRGBA(r, g, b, 0))
    nvgBeginPath(ctx)
    nvgCircle(ctx, 0, 0, rx)
    nvgFillPaint(ctx, paint)
    nvgFill(ctx)
    nvgRestore(ctx)
end

-- ----------------------------------------------------------------------------
-- 像素特效精灵（手绘图集 assets/image/fx/PixelFx.png，最近邻放大保持硬边像素颗粒）
-- ----------------------------------------------------------------------------

--- 按屏幕直径选最合适的像素环 / 爆炸星芒帧（帧越大，单个精灵像素占屏幕尺寸越稳定）
local FX_RING_STAGES = {
    { maxD = 64, name = "ring0" },      -- 7px
    { maxD = 104, name = "ring1" },     -- 11px
    { maxD = 156, name = "ring2" },     -- 17px
    { maxD = 236, name = "ring3" },     -- 25px
    { maxD = 344, name = "ring4" },     -- 37px
    { maxD = math.huge, name = "ring5" }, -- 53px
}
local FX_BURST_STAGES = {
    { maxD = 44, name = "burst0" },     -- 9px
    { maxD = 76, name = "burst1" },     -- 15px
    { maxD = 128, name = "burst2" },    -- 25px
    { maxD = 208, name = "burst3" },    -- 41px
    { maxD = math.huge, name = "burst4" }, -- 65px
}

---@param stages table
---@param screenD number
---@return string
local function PickFxFrame(stages, screenD)
    for i = 1, #stages do
        if screenD < stages[i].maxD then return stages[i].name end
    end
    return stages[#stages].name
end

--- 以「屏幕像素宽度」画一个像素特效精灵（内部换算世界尺寸交给 SpriteCache.DrawFx）
---@param name string
---@param sx number 屏幕中心 x
---@param sy number 屏幕中心 y
---@param screenSize number 目标屏幕宽度（像素，高度按精灵宽高比）
---@param opts? table { tint = {r,g,b,a}, rot, flipX }
local function DrawFxScreen(name, sx, sy, screenSize, opts)
    local fr = Settings.PixelFx.frames[name]
    if fr == nil or screenSize <= 0 then return end
    SpriteCache.DrawFx(name, sx, sy, (screenSize / View.ppu) / fr.w, View.ppu, opts)
end

--- 像素冲击环 / 蓄力环：按屏幕直径自动选帧，纯白像素环乘法染色
---@param sx number
---@param sy number
---@param screenD number 目标屏幕直径
---@param color table {r,g,b} 0-255
---@param alpha number 0-255
local function DrawFxRing(sx, sy, screenD, color, alpha)
    if alpha <= 0 or screenD <= 0 then return end
    local name = PickFxFrame(FX_RING_STAGES, screenD)
    DrawFxScreen(name, sx, sy, screenD, {
        tint = { color[1], color[2], color[3], alpha },
    })
end

--- 像素爆炸星芒：按屏幕直径自动选帧，白芯 + 尖刺乘法染色
---@param sx number
---@param sy number
---@param screenD number 目标屏幕直径
---@param color table {r,g,b} 0-255
---@param alpha number 0-255
local function DrawFxBurst(sx, sy, screenD, color, alpha)
    if alpha <= 0 or screenD <= 0 then return end
    local name = PickFxFrame(FX_BURST_STAGES, screenD)
    DrawFxScreen(name, sx, sy, screenD, {
        tint = { color[1], color[2], color[3], alpha },
    })
end

--- 像素四角星芒（雪晶亮点 / 金帽闪光 / 眩晕星 / 满蓄力提示）
---@param sx number
---@param sy number
---@param screenSize number 屏幕宽度（像素）
---@param color table {r,g,b} 0-255
---@param alpha number 0-255
---@param rot? number 旋转（弧度；默认按 90° 对齐保持像素格）
local function DrawFxStar(sx, sy, screenSize, color, alpha, rot)
    if alpha <= 0 or screenSize <= 0 then return end
    DrawFxScreen("star", sx, sy, screenSize, {
        tint = { color[1], color[2], color[3], alpha },
        rot = rot,
    })
end

--- 记录一个向外扩散的冲击环（世界坐标）
---@param x number
---@param y number
---@param color table {r,g,b} 0-255
---@param r0 number 起始半径（世界单位）
---@param r1 number 结束半径（世界单位）
---@param life number 秒
---@param alpha? number
---@param width? number 起始描边宽度（像素）
function View.AddRing(x, y, color, r0, r1, life, alpha, width)
    table.insert(View.rings, {
        x = x, y = y, color = color, r0 = r0, r1 = r1,
        life = life, t = 0, alpha = alpha or 200, w = width or 4.5,
    })
end

--- 记录一次柔光冲击（雪球炸开 / 命中 / 满蓄力）：扩散的径向柔光 + 中心白芯
---@param x number
---@param y number
---@param radius number 最终世界半径
---@param color table {r,g,b} 0-255
---@param life number 秒
---@param alpha? number 0-255
function View.AddShock(x, y, radius, color, life, alpha)
    table.insert(View.shocks, {
        x = x, y = y, radius = radius, color = color,
        life = life, t = 0, alpha = alpha or 170,
    })
end

-- ----------------------------------------------------------------------------
-- 坐标换算
-- ----------------------------------------------------------------------------

---@param wx number
---@return number
function View.ToScreenX(wx)
    if View.screenW == nil then View.EnsureSize() end
    return View.screenW * 0.5 + (wx - View.cameraX) * View.ppu
end

---@param wy number
---@return number
function View.ToScreenY(wy)
    if View.screenH == nil then View.EnsureSize() end
    return View.screenH * 0.5 - (wy - View.cameraY) * View.ppu
end

--- 按屏幕尺寸重算缩放：保证纵向能看到 orthoSize*2 的世界高度
---@param w integer
---@param h integer
function View.Resize(w, h)
    if w == nil or h == nil or w <= 0 or h <= 0 then return end
    View.screenW = w
    View.screenH = h
    View.ppu = h / (Settings.Level.Camera.orthoSize * 2)
end

--- 确保屏幕尺寸已就绪。首帧 NanoVGRender 可能早于 Update，Resize 还没跑过
function View.EnsureSize()
    local w, h = Viewport.Refresh()
    View.Resize(w, h)
end

--- 相机跟随本地玩家，并夹在左右边界内
---@param targetX number
---@param dt number
function View.FollowCamera(targetX, dt)
    local halfW = (View.screenW * 0.5) / View.ppu
    local b = Settings.Level.CameraBounds
    local lo = b.leftEdge + halfW
    local hi = b.rightEdge - halfW
    local clamped = lo <= hi and Util.Clamp(targetX, lo, hi) or (lo + hi) * 0.5
    View.cameraX = Util.Approach(View.cameraX, clamped, Settings.Level.Camera.followSpeed, dt)
    View.cameraY = Settings.Level.Camera.y
end

-- ----------------------------------------------------------------------------
-- 节点扫描
-- ----------------------------------------------------------------------------

---@param node Node
---@param name string
---@return any
local function GetVar(node, name)
    local v = node:GetVar(name)
    if v == nil or v:IsEmpty() then return nil end
    return v
end

--- 节点 Vars 的容错读取（Lua 数字进 Variant 一律是 Double）
---@param node Node
---@param name string
---@param default number
---@return number
local function GetNum(node, name, default)
    return Util.VariantNum(GetVar(node, name), default)
end

---@param node Node
---@param name string
---@param default boolean
---@return boolean
local function GetBool(node, name, default)
    return Util.VariantBool(GetVar(node, name), default)
end

---@param node Node
---@param name string
---@param default string
---@return string
local function GetStr(node, name, default)
    return Util.VariantStr(GetVar(node, name), default)
end

--- 收集场景里的实体，按类型分桶
---@return table
function View.Collect()
    local out = { players = {}, hats = {}, balls = {}, match = nil }
    if View.scene == nil then return out end

    local children = View.scene:GetChildren(false)
    for i = 1, #children do
        local n = children[i]
        local name = n.name
        if name:sub(1, 6) == "Player" then
            table.insert(out.players, n)
        elseif name:sub(1, 3) == "Hat" then
            table.insert(out.hats, n)
        elseif name:sub(1, 8) == "Snowball" then
            table.insert(out.balls, n)
        elseif name == "MatchState" then
            out.match = n
        end
    end
    return out
end

-- ----------------------------------------------------------------------------
-- 表现事件
-- ----------------------------------------------------------------------------

--- 一簇像素雪雾团（落地/炸开/命中时的大颗粒像素雪云）
---@param wx number
---@param wy number
---@param count integer
---@param opts? table { speed, up, size, life, color, drag, kind }
local function SpawnPuffs(wx, wy, count, opts)
    opts = opts or {}
    local speed = opts.speed or 1.6
    local up = opts.up or 0.6
    local size = opts.size or 0.13
    local life = opts.life or 0.42
    local color = opts.color or { 240, 248, 255 }
    local drag = opts.drag or 1.8
    local list = View.particles
    local cap = View.MAX_PARTICLES
    for i = 1, count do
        if #list >= cap then break end
        local a = (i - 1) / count * math.pi * 2 + Util.Random(-0.4, 0.4)
        local s = speed * (0.45 + 0.55 * Util.Random())
        list[#list + 1] = {
            x = wx + math.cos(a) * 0.06, y = wy + math.sin(a) * 0.04,
            vx = math.cos(a) * s,
            vy = math.abs(math.sin(a)) * s * 0.5 + up * Util.Random(0.5, 1.0),
            size = size * Util.Random(0.8, 1.2),
            color = color,
            t = 0, life = life * Util.Random(0.75, 1.15),
            shape = "puff",
            rot = Util.Random(0, math.pi * 2), vr = 0,
            g = 0.25, drag = drag, floor = false, glow = false,
            kind = opts.kind,
        }
    end
end

---@param ev table
function View.OnEvent(ev)
    local name = ev.event
    if name == "HitPlayer" then
        local power = ev.power or 0.5
        View.shake = math.max(View.shake, Settings.Hit.ShakeAmplitude * (0.7 + 0.6 * power))
        View.shakeTime = math.max(View.shakeTime, Settings.Hit.ShakeDuration)
        View.flash = math.max(View.flash, 0.25 + 0.2 * power)
        local camp = Settings.CampColor[ev.camp or 0] or { 1, 1, 1 }
        local ccol = {
            math.floor(camp[1] * 255), math.floor(camp[2] * 255), math.floor(camp[3] * 255),
        }
        -- 命中冲击：像素星芒爆闪 + 双像素环（外环带阵营色）+ 像素雪雾团
        View.AddShock(ev.x, ev.y + 0.4, 1.7 + power * 0.9, { 255, 255, 255 }, 0.24, 200)
        View.AddShock(ev.x, ev.y + 0.4, 2.5 + power * 1.0, ccol, 0.38, 110)
        SpawnPuffs(ev.x, ev.y + 0.4, 3, {
            speed = 2.0, up = 0.9, size = 0.13, life = 0.44, kind = "hit",
            color = { 238, 246, 255 },
        })
        -- 雪花爆散：蓄力越满炸得越开（雪块 + 六角雪晶 + 圆点混合）
        View.Burst(ev.x, ev.y + 0.4, math.floor(16 + power * 20), {
            speed = 4.6 + power * 4.6,
            up = 2.6 + power * 1.8,
            size = 0.11 + power * 0.06,
            life = 0.62, drag = 0.5, floor = true,
            shapes = { "chunk", "flake", "dot", "flake", "dot" },
        })
        -- 冰晶亮点
        View.Burst(ev.x, ev.y + 0.4, math.floor(8 + power * 8), {
            speed = 6.0 + power * 3.5,
            up = 1.2,
            size = 0.048, life = 0.36, gravity = 0.5, drag = 1.4,
            shapes = { "star", "dot" },
            color = { 255, 238, 180 },
        })
        View.AddRing(ev.x, ev.y + 0.3, { 255, 255, 255 }, 0.25, 1.5 + power * 0.8, 0.32, 230, 5.5)
        View.AddRing(ev.x, ev.y + 0.3, ccol, 0.18, 2.2 + power * 0.9, 0.44, 150, 2.5)
        local text = ev.dropped and ev.dropped > 0
            and ("-" .. tostring(ev.dropped) .. " 顶帽子") or "命中!"
        View.AddFloater(ev.x, ev.y + 2.0, text,
            ev.dropped and ev.dropped > 0 and { 255, 199, 64 } or { 255, 242, 217 }, 44)
    elseif name == "HitGround" then
        if ev.x ~= nil then
            View.shake = math.max(View.shake, 0.06)
            View.shakeTime = math.max(View.shakeTime, 0.08)
            View.AddShock(ev.x, ev.y, 0.9, { 214, 238, 255 }, 0.2, 110)
            View.AddRing(ev.x, ev.y, { 226, 244, 255 }, 0.10, 0.85, 0.28, 150, 2.5)
            SpawnPuffs(ev.x, ev.y, 2, { speed = 1.3, up = 0.5, size = 0.105, life = 0.36, kind = "hit" })
            View.Burst(ev.x, ev.y, 11, {
                speed = 2.6, up = 1.5, size = 0.085, life = 0.48,
                floor = true, shapes = { "chunk", "flake", "dot" },
            })
        end
    elseif name == "Score" then
        local base = World.GetBase(ev.camp)
        if base then
            local c = Settings.CampColor[ev.camp]
            local col = { math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255) }
            View.AddFloater(base.cx, base.cy + 2.0, "+" .. tostring(ev.delta) .. " 入库", col, 42)
            View.AddShock(base.cx, base.cy, 2.4, col, 0.42, 130)
            View.Burst(base.cx, base.cy, 12 + ev.delta * 4, {
                speed = 4.0, up = 4.2, size = 0.1, life = 0.72, color = col,
                shapes = { "star", "flake", "dot" },
            })
            View.Burst(base.cx, base.cy, 6 + ev.delta * 2, {
                speed = 5.0, up = 2.4, size = 0.055, life = 0.45,
                gravity = 0.6, drag = 1.0,
                shapes = { "star", "dot" }, color = { 255, 246, 200 },
            })
            View.AddRing(base.cx, base.cy, col, 0.5, 2.6, 0.55, 200, 5)
            View.AddRing(base.cx, base.cy, { 255, 255, 255 }, 0.3, 1.7, 0.38, 170, 3)
        end
    elseif name == "Boing" then
        View.AddShock(ev.x, ev.y + 0.5, 1.6, { 255, 200, 90 }, 0.28, 150)
        SpawnPuffs(ev.x, ev.y + 0.5, 2, {
            speed = 1.4, up = 0.8, size = 0.11, life = 0.36, color = { 255, 236, 190 }, kind = "boing",
        })
        View.Burst(ev.x, ev.y + 0.4, 10, {
            speed = 2.8, up = 3.8, size = 0.085, life = 0.48,
            shapes = { "flake", "dot" },
        })
        View.AddRing(ev.x, ev.y + 0.5, { 255, 204, 92 }, 0.35, 1.6, 0.36, 210, 4.5)
    elseif name == "Throw" then
        -- 出手瞬间的枪口雪雾：沿投掷方向喷一小股
        if ev.x ~= nil then
            local dx, dy = ev.dirX or 1, ev.dirY or 0.35
            local len = math.sqrt(dx * dx + dy * dy)
            if len < 1e-4 then dx, dy, len = 1, 0.35, 1.06 end
            View.Burst(ev.x, ev.y, 7, {
                speed = 2.4, up = 0, size = 0.062, life = 0.3,
                angle = math.atan2(dy / len, dx / len), arc = 0.55,
                gravity = 0.6, drag = 1.5,
                shapes = { "flake", "dot", "flake" }, color = { 240, 249, 255 },
            })
            View.AddShock(ev.x, ev.y, 0.75 + 0.35 * (ev.power or 0), { 206, 236, 255 }, 0.18, 110)
        end
    elseif name == "Pick" then
        -- 捡起帽子：头顶冒一点亮晶晶；本地玩家再给个 +1 飘字
        if ev.x ~= nil then
            View.Burst(ev.x, ev.y + 0.7, 7, {
                speed = 1.9, up = 2.0, size = 0.06, life = 0.42,
                shapes = { "star", "dot", "dot" }, color = { 255, 236, 170 },
            })
            View.AddRing(ev.x, ev.y + 0.6, { 255, 228, 150 }, 0.15, 0.75, 0.26, 140, 2.2)
            if View.localPlayerId ~= 0 and ev.playerId == View.localPlayerId then
                View.AddFloater(ev.x, ev.y + 1.8, "+1 帽子", { 255, 236, 170 }, 28)
            end
        end
    elseif name == "Jump" then
        -- 起跳：脚下踢起一小撮雪 + 小环；二段/三段空中跳（ev.n >= 2）再叠一圈更醒目的冰蓝像素环 + 星点
        if ev.x ~= nil then
            local fy = ev.y - 0.72
            View.Burst(ev.x, fy, 7, {
                speed = 1.9, up = 0.5, size = 0.07, life = 0.34,
                gravity = 0.55, drag = 1.6,
                shapes = { "flake", "dot", "dot" }, color = { 235, 245, 255 },
            })
            View.AddRing(ev.x, fy, { 226, 244, 255 }, 0.12, 0.7, 0.24, 120, 2)
            if (ev.n or 1) >= 2 then
                View.AddRing(ev.x, fy, { 196, 236, 255 }, 0.18, 1.15, 0.3, 190, 3)
                View.Burst(ev.x, fy, 6, {
                    speed = 2.5, up = 0.3, size = 0.058, life = 0.3,
                    gravity = 0.4, drag = 1.8,
                    shapes = { "star", "flake", "dot" }, color = { 214, 240, 255 },
                })
            end
        end
    elseif name == "Deposit" then
        if ev.x ~= nil then
            View.AddShock(ev.x, ev.y + 0.5, 1.5, { 255, 226, 140 }, 0.3, 130)
            View.Burst(ev.x, ev.y + 0.3, 9, {
                speed = 2.4, up = 2.4, size = 0.07, life = 0.46,
                shapes = { "star", "dot", "flake" }, color = { 255, 222, 130 },
            })
            View.AddRing(ev.x, ev.y + 0.2, { 255, 226, 140 }, 0.18, 0.95, 0.3, 150, 2.5)
        end
    elseif name == "ChargeStart" then
        -- 按下瞬间：手里雪球出现的小冰晶
        if ev.x ~= nil then
            View.Burst(ev.x, ev.y, 4, {
                speed = 1.5, up = 0.4, size = 0.045, life = 0.24,
                gravity = 0.3, drag = 2.2,
                shapes = { "dot", "dot", "star" }, color = { 214, 238, 255 },
            })
        end
    elseif name == "ChargeFull" then
        -- 蓄满：金色小爆点提示「可以扔了」
        if ev.x ~= nil then
            View.AddShock(ev.x, ev.y, 0.95, { 255, 220, 110 }, 0.26, 150)
            View.AddRing(ev.x, ev.y, { 255, 224, 120 }, 0.20, 0.9, 0.3, 200, 3)
            View.Burst(ev.x, ev.y, 8, {
                speed = 2.6, up = 0.8, size = 0.05, life = 0.38,
                gravity = 0.4, drag = 1.2,
                shapes = { "star", "dot" }, color = { 255, 232, 140 },
            })
        end
    elseif name == "SnowballBurst" then
        -- 0.1 秒内松手：雪球在手里原地炸开（雪块 + 冰晶 + 三道冲击环 + 柔光爆闪）
        if ev.x ~= nil then
            local ratio = ev.ratio or 0
            View.shake = math.max(View.shake, 0.10)
            View.shakeTime = math.max(View.shakeTime, 0.12)
            View.flash = math.max(View.flash, 0.09)
            View.AddShock(ev.x, ev.y, 1.7 + 0.5 * ratio, { 200, 232, 255 }, 0.34, 170)
            View.AddShock(ev.x, ev.y, 0.85 + 0.25 * ratio, { 255, 255, 255 }, 0.18, 220)
            View.AddRing(ev.x, ev.y, { 255, 255, 255 }, 0.16, 1.15 + 0.55 * ratio, 0.30, 235, 5.5)
            View.AddRing(ev.x, ev.y, { 170, 220, 255 }, 0.24, 1.85 + 0.7 * ratio, 0.44, 155, 3)
            View.AddRing(ev.x, ev.y, { 255, 232, 160 }, 0.10, 0.8 + 0.3 * ratio, 0.24, 190, 2)
            -- 大颗粒像素雪雾团：炸开中心先喷几团蓬松雪云
            SpawnPuffs(ev.x, ev.y, 4, {
                speed = 1.7 + 0.6 * ratio, up = 0.7, size = 0.135, life = 0.42, kind = "burst",
            })
            View.Burst(ev.x, ev.y, math.floor(18 + 10 * ratio), {
                speed = 3.6 + 2.4 * ratio, up = 1.9 + 1.1 * ratio,
                size = 0.105, life = 0.64, drag = 0.6, floor = true,
                shapes = { "chunk", "flake", "dot", "flake", "chunk", "dot" },
                color = { 248, 252, 255 },
            })
            View.Burst(ev.x, ev.y, math.floor(12 + 5 * ratio), {
                speed = 5.4 + 2.6 * ratio, up = 0.8,
                size = 0.048, life = 0.36, gravity = 0.55, drag = 1.3,
                shapes = { "star", "dot" }, color = { 255, 240, 196 },
            })
        end
    end
end

--- 生成一簇雪粒（统一入口；总量超过 MAX_PARTICLES 时不再新增）
---@param wx number
---@param wy number
---@param count integer
---@param opts? table { speed, up, size, life, color, gravity, drag, floor, angle, arc, shape, shapes }
function View.Burst(wx, wy, count, opts)
    opts = opts or {}
    local speed = opts.speed or 5.0
    local up = opts.up or 2.0
    local size = opts.size or 0.12
    local life = opts.life or 0.6
    local color = opts.color or { 255, 255, 255 }
    local shapes = opts.shapes
    local shape = opts.shape or "dot"
    local floor = opts.floor or false
    local gravity = opts.gravity or 1.0
    local drag = opts.drag or 0.0
    local angle, arc = opts.angle, opts.arc or 0.6
    local list = View.particles
    local cap = View.MAX_PARTICLES
    for _ = 1, count do
        if #list >= cap then break end
        local a = angle and (angle + Util.Random(-arc, arc)) or Util.Random(0, math.pi * 2)
        local s = speed * (0.35 + 0.65 * Util.Random())
        local sh = shape
        if shapes ~= nil then sh = Util.Pick(shapes) end
        list[#list + 1] = {
            x = wx, y = wy,
            vx = math.cos(a) * s,
            vy = math.sin(a) * s + up,
            size = size * (0.6 + 0.8 * Util.Random()),
            color = color,
            t = 0,
            life = life * (0.7 + 0.6 * Util.Random()),
            shape = sh,
            rot = Util.Random(0, math.pi * 2),
            vr = Util.Random(-8.0, 8.0),
            g = gravity,
            drag = drag,
            floor = floor,
            glow = (sh == "star"),
            kind = opts.kind,
        }
    end
end

---@param wx number
---@param wy number
---@param text string
---@param color table
---@param size integer
function View.AddFloater(wx, wy, text, color, size)
    table.insert(View.floaters, {
        x = wx, y = wy, text = text, color = color, size = size,
        t = 0, life = 1.4,
    })
end

-- ----------------------------------------------------------------------------
-- 绘制
-- ----------------------------------------------------------------------------

---@param dt number
function View.Update(dt)
    View.dt = dt
    View.frameId = View.frameId + 1
    View.time = View.time + dt
    if View.shakeTime > 0 then
        View.shakeTime = View.shakeTime - dt
        if View.shakeTime <= 0 then View.shake = 0 end
    end
    if View.flash > 0 then
        View.flash = math.max(0, View.flash - dt * 2.2)
    end

    -- 氛围雪花初始化 / 下落
    if View.flakes == nil then
        View.flakes = {}
        for i = 1, 84 do
            local near = i <= 26
            local mid = i > 26 and i <= 56
            table.insert(View.flakes, {
                u = Util.Random(), v = Util.Random(),
                depth = near and 1.0 or (mid and 0.72 or 0.45),
                speed = near and Util.Random(0.05, 0.09)
                    or (mid and Util.Random(0.035, 0.06) or Util.Random(0.018, 0.038)),
                sway = Util.Random(0.006, 0.024),
                phase = Util.Random(0, math.pi * 2),
                freq = Util.Random(0.7, 2.0),
                size = near and Util.Random(3.0, 4.8)
                    or (mid and Util.Random(2.0, 3.4) or Util.Random(1.2, 2.2)),
                alpha = near and 220 or (mid and 180 or 140),
            })
        end
    end
    for _, f in ipairs(View.flakes) do
        f.v = f.v + f.speed * dt
        if f.v > 1.02 then
            f.v = -0.02
            f.u = Util.Random()
        end
    end

    -- 冲击环（顺序无关，用尾部交换删除，避免大数组搬移）
    local rings = View.rings
    for i = #rings, 1, -1 do
        local ring = rings[i]
        ring.t = ring.t + dt
        if ring.t >= ring.life then
            rings[i] = rings[#rings]
            rings[#rings] = nil
        end
    end

    -- 柔光冲击
    local shocks = View.shocks
    for i = #shocks, 1, -1 do
        local s = shocks[i]
        s.t = s.t + dt
        if s.t >= s.life then
            shocks[i] = shocks[#shocks]
            shocks[#shocks] = nil
        end
    end

    -- 清掉已经消失的雪球拖尾
    for k, tr in pairs(View.ballTrail) do
        if #tr == 0 or (View.time - tr[#tr].t) > 0.4 then
            View.ballTrail[k] = nil
        end
    end

    local floaters = View.floaters
    for i = #floaters, 1, -1 do
        local f = floaters[i]
        f.t = f.t + dt
        if f.t >= f.life then
            floaters[i] = floaters[#floaters]
            floaters[#floaters] = nil
        end
    end

    -- 粒子：重力可调 + 空气阻力 + 落到雪面弹一下 + 旋转
    local list = View.particles
    local groundTop = World.GroundTop()
    for i = #list, 1, -1 do
        local pt = list[i]
        pt.t = pt.t + dt
        if pt.t >= pt.life then
            list[i] = list[#list]
            list[#list] = nil
        else
            pt.vy = pt.vy - 14.0 * (pt.g or 1.0) * dt
            local drag = pt.drag or 0
            if drag > 0 then
                local d = math.max(0, 1 - drag * dt)
                pt.vx = pt.vx * d
                pt.vy = pt.vy * d
            end
            pt.x = pt.x + pt.vx * dt
            pt.y = pt.y + pt.vy * dt
            if pt.vr ~= nil then
                pt.rot = (pt.rot or 0) + pt.vr * dt
            end
            if pt.floor and pt.y < groundTop and pt.vy < 0 then
                pt.y = groundTop
                pt.vy = -pt.vy * 0.30
                pt.vx = pt.vx * 0.55
                if pt.vr ~= nil then pt.vr = pt.vr * 0.5 end
                if math.abs(pt.vy) < 0.55 then
                    pt.vy = 0
                    pt.vx = pt.vx * 0.82
                end
            end
        end
    end
end

---@param ents table
function View.Draw(ents)
    local ctx = View.ctx
    if ctx == nil then return end

    -- 震屏偏移
    local ox, oy = 0, 0
    if View.shake > 0 then
        ox = (Util.Random() * 2 - 1) * View.shake * View.ppu
        oy = (Util.Random() * 2 - 1) * View.shake * View.ppu
    end

    nvgSave(ctx)
    nvgTranslate(ctx, ox, oy)

    View.DrawBackground()
    View.DrawLevel()
    View.DrawJumpPads()
    View.DrawBases(ents)
    -- 层级对齐原工程 sortingOrder：角色 0，帽子与雪球 1（画在角色之上）
    View.DrawPlayers(ents)
    View.DrawHats(ents)
    View.DrawSnowballs(ents)
    View.DrawShocks()
    View.DrawRings()
    View.DrawParticles()
    View.DrawFloaters()

    nvgRestore(ctx)

    -- 氛围层：暗角 → 飘雪（屏幕空间，不随镜头晃动）
    View.DrawVignette()
    View.DrawSnowfall()

    -- 白闪
    if View.flash > 0 then
        nvgBeginPath(ctx)
        nvgRect(ctx, 0, 0, View.screenW, View.screenH)
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, math.floor(View.flash * 255)))
        nvgFill(ctx)
    end

    View.DrawGuides(ents)
end

--- 屏幕四角压暗，让画面中心更聚焦
function View.DrawVignette()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    if ctx == nil or w == nil then return end
    nvgSave(ctx)
    nvgTranslate(ctx, w * 0.5, h * 0.5)
    nvgScale(ctx, 1, (h / w) * 1.18)
    local r = w * 0.80
    local paint = nvgRadialGradient(ctx, 0, 0, r * 0.52, r,
        nvgRGBA(6, 14, 34, 0), nvgRGBA(6, 14, 34, 118))
    nvgBeginPath(ctx)
    nvgCircle(ctx, 0, 0, r)
    nvgFillPaint(ctx, paint)
    nvgFill(ctx)
    nvgRestore(ctx)
end

--- 氛围飘雪：像素雪片（近景大颗粒 / 中景小颗粒 / 远景 3x3 细雪），带轻微视差与横向摇摆
function View.DrawSnowfall()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    if ctx == nil or w == nil or View.flakes == nil then return end
    local span = w + 120
    local camShift = View.cameraX * View.ppu
    for i, f in ipairs(View.flakes) do
        local x = (f.u * span + math.sin(View.time * f.freq + f.phase) * f.sway * w
            - camShift * 0.14 * f.depth) % span
        if x < 0 then x = x + span end
        x = x - 60
        local y = f.v * (h + 40) - 20
        -- 轻微闪烁，避免所有雪片一个亮度
        local tw = 0.80 + 0.20 * math.sin(View.time * f.freq * 1.7 + f.phase)
        local a = math.floor(f.alpha * tw)
        if f.depth >= 0.99 then
            -- 近景：极淡冷白光晕打底 + 硬边像素雪片（每 4 片混一朵六角雪晶，均无黑描边）
            Glow(ctx, x, y, f.size * 2.6, 214, 232, 255, math.floor(a * 0.22))
            if i % 4 == 0 then
                DrawFxScreen("flake", x, y, f.size * 4.2, { tint = { 246, 251, 255, a } })
            else
                DrawFxScreen("snow", x, y, f.size * 2.6, { tint = { 252, 254, 255, a } })
            end
        elseif f.depth >= 0.7 then
            DrawFxScreen("spark", x, y, f.size * 2.0, { tint = { 240, 247, 255, a } })
        else
            -- 远景小雪粒：3x3 像素十字细雪
            DrawFxScreen("grain", x, y, f.size * 1.8, { tint = { 226, 238, 254, math.floor(a * 0.85) } })
        end
    end
end

--- 像素爆炸闪光：扩散的像素星芒 + 迅速收缩的像素四角星白芯
function View.DrawShocks()
    for _, s in ipairs(View.shocks) do
        local k = s.t / s.life
        local ease = 1 - (1 - k) * (1 - k)
        local cx, cy = View.ToScreenX(s.x), View.ToScreenY(s.y)
        local r = (0.30 + 0.70 * ease) * s.radius * View.ppu
        local alpha = math.floor(s.alpha * (1 - k) * (1 - k))
        if alpha > 0 and r > 0 then
            local c = s.color
            DrawFxBurst(cx, cy, r * 2, c, math.min(255, math.floor(alpha * 1.15)))
            -- 中心白芯：快速收缩的一团四角星亮光
            local core = r * 0.42 * (1 - k)
            if core > 1 then
                DrawFxStar(cx, cy, core * 2.4, { 255, 255, 255 }, math.floor(alpha * 0.9))
            end
        end
    end
end

--- 像素冲击环（世界坐标 → 屏幕）：按屏幕直径自动选帧的硬边像素圆环
function View.DrawRings()
    for _, ring in ipairs(View.rings) do
        local k = ring.t / ring.life
        local ease = 1 - (1 - k) * (1 - k)
        local rr = (ring.r0 + (ring.r1 - ring.r0) * ease) * View.ppu
        local alpha = math.floor(ring.alpha * (1 - k) * (1 - k))
        if alpha > 0 and rr > 0 then
            DrawFxRing(View.ToScreenX(ring.x), View.ToScreenY(ring.y), rr * 2, ring.color, alpha)
        end
    end
end

--- 在一段水平线上铺一排雪堆圆顶（参数确定，不随帧抖动）
---@param ctx NVGContextWrapper
---@param x0 number 屏幕左端
---@param y0 number 雪面基线（屏幕 y）
---@param w number 总宽（像素）
---@param count integer 雪堆个数
---@param seed number
---@param rMin number 最小半径（世界单位）
---@param rMax number 最大半径（世界单位）
---@param fillR? number
---@param fillG? number
---@param fillB? number
local function SnowBumps(ctx, x0, y0, w, count, seed, rMin, rMax, fillR, fillG, fillB)
    for i = 1, count do
        local t = (i - 0.5) / count
        local r = (rMin + (rMax - rMin) * (0.5 + 0.5 * math.sin(i * 12.9898 + seed))) * View.ppu
        local bx = x0 + t * w + math.sin(i * 7.31 + seed) * r * 0.45
        local by = y0 - r * 0.30 + math.cos(i * 3.7 + seed) * r * 0.16
        nvgBeginPath(ctx)
        nvgCircle(ctx, bx, by, r)
        nvgFillColor(ctx, nvgRGBA(fillR or 250, fillG or 253, fillB or 255, 255))
        nvgFill(ctx)
    end
end

--- 计算背景插画的绘制缩放：始终保持视口被完全覆盖（含左右视差最大位移），
--- 16:9 / 16:10 下为 1（维持原构图），更宽屏（如 19.5:9、21:9）按需等比放大居中裁切。
---@param w number 视口宽
---@param h number 视口高
---@param ppu number
---@return number scale
function View.BackdropCoverScale(w, h, ppu)
    if w == nil or h == nil or ppu == nil or w <= 0 or h <= 0 or ppu <= 0 then return 1 end
    local ws = SpriteCache.WorldSize[Settings.Textures.BackdropWinter]
    if ws == nil then return 1 end
    local b = Settings.Level.Backdrop
    local halfW = (w * 0.5) / ppu
    local cb = Settings.Level.CameraBounds
    local maxCam = math.max(math.abs(cb.leftEdge + halfW), math.abs(cb.rightEdge - halfW))
    local maxShift = maxCam * (b.parallax or 0)
    local needW = (w / ppu) + 2 * maxShift
    local s = 1
    if needW > ws[1] then s = needW / ws[1] end
    local vh = (h / ppu) / ws[2]
    if vh > s then s = vh end
    return s
end

function View.DrawBackground()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    local b = Settings.Level.Backdrop
    local path = Settings.Textures.BackdropWinter
    local ws = SpriteCache.WorldSize[path]
    local ready = SpriteCache.IsReady(path) and ws ~= nil

    -- 兜底冬夜天空渐变：只在背景贴图未就绪时绘制；贴图就绪时由 cover 缩放覆盖全视口（含超宽屏）
    if not ready then
        nvgBeginPath(ctx)
        nvgRect(ctx, 0, 0, w, h)
        local g = nvgLinearGradient(ctx, 0, 0, 0, h,
            nvgRGBA(6, 13, 30, 255), nvgRGBA(18, 49, 93, 255))
        nvgFillPaint(ctx, g)
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRect(ctx, 0, h * 0.42, w, h * 0.58)
        local g2 = nvgLinearGradient(ctx, 0, h * 0.42, 0, h,
            nvgRGBA(24, 64, 116, 0), nvgRGBA(140, 184, 222, 255))
        nvgFillPaint(ctx, g2)
        nvgFill(ctx)
    end

    -- 冬夜全景背景（高分辨率矢量风冬夜插画）：只移动 parallax 比例，形成远景视差
    local px = b.parallax or 0
    local wx = View.cameraX * (1 - px)
    local scale = View.BackdropCoverScale(w, h, View.ppu)
    SpriteCache.Draw(path, View.ToScreenX(wx), View.ToScreenY(b.y), View.ppu,
        scale ~= 1 and { scale = scale } or nil)
end

function View.DrawLevel()
    local L = Settings.Level
    local ctx = View.ctx

    -- 地面：整条雪堤（上白下冰蓝的雪层 + 顶部蓬松雪堆 + 下沿冷色投影），圆角柔边
    local gx0 = View.ToScreenX(L.Ground.x - L.Ground.w * 0.5)
    local gw = L.Ground.w * View.ppu
    local gTop = View.ToScreenY(L.Ground.y + L.Ground.h * 0.5)
    local gh = L.Ground.h * View.ppu

    SoftEllipse(ctx, gx0 + gw * 0.5, gTop + gh + 0.10 * View.ppu,
        gw * 0.52, 0.34 * View.ppu, 18, 44, 88, 100)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, gx0, gTop - 0.05 * View.ppu, gw, gh + 0.20 * View.ppu, 10)
    local cg = nvgLinearGradient(ctx, 0, gTop, 0, gTop + gh + 0.16 * View.ppu,
        nvgRGBA(255, 255, 255, 255), nvgRGBA(176, 204, 238, 255))
    nvgFillPaint(ctx, cg)
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, gx0, gTop + gh * 0.46, gw, gh * 0.54 + 0.16 * View.ppu, 10)
    local cg2 = nvgLinearGradient(ctx, 0, gTop + gh * 0.46, 0, gTop + gh + 0.16 * View.ppu,
        nvgRGBA(110, 152, 206, 0), nvgRGBA(70, 108, 166, 225))
    nvgFillPaint(ctx, cg2)
    nvgFill(ctx)

    SnowBumps(ctx, gx0, gTop - 0.02 * View.ppu, gw, 58, 1.7, 0.06, 0.17)

    nvgBeginPath(ctx)
    nvgRect(ctx, gx0 + 8, gTop + 0.025 * View.ppu, gw - 16, 3)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 245))
    nvgFill(ctx)

    -- 平台：雪顶雪台 + 底部垂下的冰棱
    for _, p in ipairs(L.Platforms) do
        local pcx = View.ToScreenX(p.x)
        local pTop = View.ToScreenY(p.y + p.h * 0.5)
        local pw = p.spriteW * View.ppu
        local ph = 0.50 * View.ppu

        SoftEllipse(ctx, pcx, pTop + ph + 0.26 * View.ppu,
            pw * 0.46, 0.18 * View.ppu, 18, 44, 88, 76)

        for k = -2, 2 do
            local ix = pcx + k * pw * 0.17 + math.sin(k * 3.1 + p.x) * pw * 0.03
            local il = (0.15 + 0.10 * (0.5 + 0.5 * math.sin(k * 5.3 + p.x))) * View.ppu
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, ix - 7, pTop + ph - 7)
            nvgLineTo(ctx, ix + 7, pTop + ph - 7)
            nvgLineTo(ctx, ix + 1.5, pTop + ph + il)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(170, 210, 244, 205))
            nvgFill(ctx)
        end

        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, pcx - pw * 0.5, pTop - 0.035 * View.ppu, pw, ph, 9)
        local pg = nvgLinearGradient(ctx, 0, pTop, 0, pTop + ph,
            nvgRGBA(255, 255, 255, 255), nvgRGBA(158, 194, 232, 255))
        nvgFillPaint(ctx, pg)
        nvgFill(ctx)

        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, pcx - pw * 0.5, pTop + ph * 0.50, pw, ph * 0.50, 9)
        local pg2 = nvgLinearGradient(ctx, 0, pTop + ph * 0.50, 0, pTop + ph,
            nvgRGBA(110, 154, 206, 0), nvgRGBA(64, 104, 164, 215))
        nvgFillPaint(ctx, pg2)
        nvgFill(ctx)

        SnowBumps(ctx, pcx - pw * 0.5 + 6, pTop - 0.015 * View.ppu, pw - 12, 14, p.x + 9.1, 0.028, 0.062)

        nvgBeginPath(ctx)
        nvgRect(ctx, pcx - pw * 0.5 + 10, pTop + 0.02 * View.ppu, pw - 20, 3)
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 245))
        nvgFill(ctx)
    end

    -- 地图边界：原工程里挡玩家的只有左右两端这两面墙（贴图隐形），这里画一道很淡的冰棱提示
    -- 基地内侧的 4 面 HatGate 墙只挡帽子不挡人，按原工程保持不可见
    for _, wl in ipairs(L.EdgeWalls or {}) do
        local wx = View.ToScreenX(wl.x)
        local wy = View.ToScreenY(wl.y)
        local ww = wl.w * View.ppu
        local wh = wl.h * View.ppu
        nvgBeginPath(ctx)
        nvgRect(ctx, wx - ww * 0.5, wy - wh * 0.5, ww, wh)
        nvgFillColor(ctx, nvgRGBA(120, 160, 210, 34))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRect(ctx, wx - ww * 0.5, wy - wh * 0.5, 2, wh)
        nvgFillColor(ctx, nvgRGBA(200, 225, 255, 60))
        nvgFill(ctx)
    end
end

function View.DrawJumpPads()
    local ctx = View.ctx
    for _, pad in ipairs(World.jumpPads) do
        local sx = View.ToScreenX(pad.x)
        local sy = View.ToScreenY(pad.y)

        -- 待机呼吸；弹射后压缩再回弹
        local sy2 = 1.0 + 0.05 * math.sin(View.time * 4)
        local hot = 0.0
        if pad.animT >= 0 then
            local k = Util.Clamp01(pad.animT)
            hot = 1 - k
            if k < 0.25 then
                sy2 = Util.Lerp(1.0, 0.45, k / 0.25)
            else
                sy2 = Util.Lerp(1.7, 1.0, (k - 0.25) / 0.75)
            end
        end

        local w = 1.33 * View.ppu
        local h = 0.83 * View.ppu * sy2

        -- 顶板暖光：待机时轻微呼吸，弹起瞬间爆亮
        Glow(ctx, sx, sy - h, w * 0.66, 255, 194, 90,
            math.floor(22 + 10 * math.sin(View.time * 4) + hot * 120))

        -- 底座
        nvgBeginPath(ctx)
        nvgRect(ctx, sx - w * 0.5, sy - 6, w, 6)
        nvgFillColor(ctx, nvgRGBA(61, 71, 92, 255))
        nvgFill(ctx)

        -- 弹簧
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, sx, sy - 6)
        nvgLineTo(ctx, sx, sy - h + 10)
        nvgStrokeWidth(ctx, 5)
        nvgStrokeColor(ctx, nvgRGBA(209, 219, 235, 255))
        nvgStroke(ctx)

        -- 顶板
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, sx - w * 0.5, sy - h, w, 10, 3)
        nvgFillColor(ctx, nvgRGBA(255, 184, 56, 255))
        nvgFill(ctx)
    end
end

---@param ents table
function View.DrawBases(ents)
    local ctx = View.ctx
    for _, b in ipairs(World.bases) do
        local dir = b.camp == Settings.Camp.Blue and 1 or -1
        local sx = View.ToScreenX(b.data.x)
        local sy = View.ToScreenY(b.data.y)

        -- 冰屋脚下的冷色投影
        SoftEllipse(ctx, sx, View.ToScreenY(World.GroundTop() + 0.02),
            3.0 * View.ppu, 0.22 * View.ppu, 12, 30, 64, 95)

        -- 手绘像素雪屋基地（BlueBase/RedBase 60x31 像素画，最近邻放大保持黑描边像素块）
        local path = b.camp == Settings.Camp.Blue
            and Settings.Textures.BlueBase or Settings.Textures.RedBase
        SpriteCache.Draw(path, sx, sy, View.ppu)

        -- 冰屋门洞暖光：像屋里生了火，轻微呼吸闪烁（蓝方门朝右，红方门朝左）
        -- 60x31 基地贴图的世界尺寸为 240/45 x 124/45，门洞中心在贴图中心偏内 4 源像素、
        -- 偏下 9.5 源像素：世界偏移 x = ±4*4/45 ≈ ±0.36，y = -9.5*4/45 ≈ -0.84。
        local doorX = View.ToScreenX(b.data.x + dir * 0.36)
        local doorY = View.ToScreenY(b.data.y - 0.84)
        local flick = 0.82 + 0.18 * math.sin(View.time * 5.3 + b.camp * 1.7)
        Glow(ctx, doorX, doorY, 0.72 * View.ppu, 255, 176, 84, math.floor(105 * flick))
        Glow(ctx, doorX, doorY, 0.38 * View.ppu, 255, 224, 150, math.floor(140 * flick))
        -- 门前雪地上的光斑
        SoftEllipse(ctx, doorX + dir * 0.55 * View.ppu,
            View.ToScreenY(World.GroundTop() + 0.04),
            1.15 * View.ppu, 0.16 * View.ppu, 255, 196, 110, math.floor(56 * flick))
    end
end

--- 某顶帽子当前应绘制的帽皮路径：只影响绘制贴图，不改归属/物理/命中/背包逻辑。
--- 本地玩家背着的帽子跟随其当前角色已装备皮肤（付费皮肤带专属主题帽皮）；
--- 其余玩家/AI 背的帽子、地上散帽与中立帽一律用经典红帽（与角色皮肤仅本地可见的约定一致）。
---@param ents table
---@param n SceneNode
---@return string
function View.HatPathFor(ents, n)
    local defaultPath = Settings.Textures.Hat
    if View.localPlayerId == 0 or not GetBool(n, Settings.VARS.Carried, false) then
        return defaultPath
    end
    if GetNum(n, Settings.VARS.Owner, 0) ~= View.localPlayerId then
        return defaultPath
    end
    local charId = nil
    for _, pn in ipairs(ents.players or {}) do
        if GetNum(pn, "PlayerId", 0) == View.localPlayerId then
            charId = GetStr(pn, Settings.VARS.CharId, "lazi")
            break
        end
    end
    if charId == nil then return defaultPath end
    local skin = Settings.GetSkin(charId, Profile.GetEquippedSkinId(charId))
    if skin ~= nil and skin.hatPath ~= nil then return skin.hatPath end
    return defaultPath
end

---@param ents table
function View.DrawHats(ents)
    local ctx = View.ctx
    for _, n in ipairs(ents.hats) do
        local pos = n.position2D
        local sx = View.ToScreenX(pos.x)
        local sy = View.ToScreenY(pos.y)
        local camp = GetNum(n, Settings.VARS.HatCamp, Settings.Camp.Middle)
        local golden = GetBool(n, Settings.VARS.Golden, false)
        local carried = GetBool(n, Settings.VARS.Carried, false)
        local hatPath = View.HatPathFor(ents, n)
        -- 背帽保持原始大小（不再缩小），紧贴角色身侧堆叠
        local drawScale = 1.0
        -- 背帽随角色移动轻微上下浮动 + 左右小摆，贴合角色踏步节奏（纯绘制偏移，不改物理位置）
        local drawY, drawRot = sy, nil
        if carried then
            drawY = sy + math.sin(View.time * 3.4 + sx * 0.035) * 1.8
            drawRot = math.sin(View.time * 2.7 + sy * 0.045) * 0.055
        end

        -- 掉在雪地上的散帽：脚下一点软阴影，帽子不再像浮在空中
        if not carried and camp == Settings.Camp.Middle then
            SoftEllipse(ctx, sx, sy + 0.30 * View.ppu, 0.40 * View.ppu, 0.10 * View.ppu,
                12, 30, 64, 78)
        end

        -- 加时金帽：金色光晕 + 环绕的像素四角星（一眼就能认出来）
        if golden then
            local pulse = 0.75 + 0.25 * math.sin(View.time * 6.0)
            Glow(ctx, sx, sy, 1.15 * drawScale * View.ppu, 255, 206, 70, math.floor(95 * pulse))
            for i = 1, 5 do
                local a = View.time * 2.4 + i * (math.pi * 2 / 5)
                local rr = (0.62 + 0.08 * math.sin(View.time * 5 + i)) * drawScale * View.ppu
                local px, py = sx + math.cos(a) * rr, sy + math.sin(a) * rr
                local tw = 0.5 + 0.5 * math.sin(View.time * 9 + i * 1.9)
                local rot = math.floor(View.time * 2.2 + i) * (math.pi * 0.5)
                DrawFxStar(px, py, 14 + tw * 12, { 255, 240, 170 }, math.floor(110 + 145 * tw), rot)
            end
        end

        -- 原工程帽子不染色（保持各自帽皮原色），只有加时赛的金帽统一染金色便于辨识
        local tint = golden and { 255, 215, 64, 255 } or nil

        SpriteCache.Draw(hatPath, sx, drawY, View.ppu, {
            tint = tint,
            alpha = carried and 0.98 or 1.0,
            scale = drawScale,
            rot = drawRot,
        })
    end
end

--- 玩家运动表现追踪：落地雪雾 + 奔跑脚下雪尘 + 蓄力搓雪球脚边雪屑（只读位置/着地状态，不改任何规则）
---@param playerId integer
---@param pos table Vector2-like
---@param grounded boolean
---@param stunned boolean
---@param dt number
---@param charging? boolean
local function UpdatePlayerFx(playerId, pos, grounded, stunned, dt, charging)
    local fx = View.playerFx[playerId]
    if fx == nil then
        fx = { x = pos.x, y = pos.y, grounded = grounded, dustT = 0, frame = View.frameId }
        View.playerFx[playerId] = fx
        return
    end
    if fx.frame == View.frameId then return end
    fx.frame = View.frameId

    local dx, dy = pos.x - fx.x, pos.y - fx.y
    local prevGrounded = fx.grounded
    fx.x, fx.y, fx.grounded = pos.x, pos.y, grounded
    if dt <= 0 or dt > 0.1 then return end
    -- 开局传送 / 重开回到出生点：直接更新位置，不喷粒子
    if dx * dx + dy * dy > 9.0 then return end

    local vx, vy = dx / dt, dy / dt
    local footY = pos.y - CHAR_FOOT_DROP

    -- 蓄力搓雪球：双脚交替踩地时脚边溅起小雪屑（左右交替，短按 0.1s 内基本不触发）
    if charging and grounded and not stunned then
        fx.chargeT = (fx.chargeT or 0.06) - dt
        local guardC = 0
        while fx.chargeT <= 0 and guardC < 2 do
            guardC = guardC + 1
            fx.chargeStep = (fx.chargeStep or 0) + 1
            local side = (fx.chargeStep % 2 == 0) and 1 or -1
            local list = View.particles
            if #list < View.MAX_PARTICLES then
                list[#list + 1] = {
                    x = pos.x + side * 0.30 + Util.Random(-0.05, 0.05),
                    y = footY + 0.01,
                    vx = side * Util.Random(0.45, 1.30),
                    vy = Util.Random(0.85, 1.85),
                    size = Util.Random(0.035, 0.062),
                    color = { 222, 242, 255 },
                    t = 0,
                    life = Util.Random(0.22, 0.34),
                    shape = Util.Random() < 0.45 and "flake" or "dot",
                    rot = Util.Random(0, math.pi * 2),
                    vr = Util.Random(-7.0, 7.0),
                    g = 0.85,
                    drag = 1.85,
                    floor = false,
                    glow = false,
                    kind = "charge",
                }
            end
            fx.chargeT = fx.chargeT + 0.06
        end
        if fx.chargeT < 0 then fx.chargeT = 0 end
    else
        fx.chargeT = nil
    end

    -- 落地：从空中落到地面的一瞬间扬起一团雪雾 + 小环
    if grounded and not prevGrounded and vy < -1.5 then
        local strength = Util.Clamp01(-vy / 9.0)
        SpawnPuffs(pos.x, footY + 0.04, 2, {
            speed = 1.2 + 0.6 * strength, up = 0.4, size = 0.105, life = 0.36,
            color = { 224, 240, 255 }, kind = "land",
        })
        View.Burst(pos.x, footY + 0.04, math.floor(6 + 9 * strength), {
            speed = 1.7 + 1.9 * strength, up = 0.6 + 1.0 * strength,
            size = 0.07, life = 0.42, gravity = 0.6, drag = 1.8,
            shapes = { "flake", "dot", "dot" }, color = { 218, 236, 255 },
            kind = "land",
        })
        View.AddRing(pos.x, footY, { 224, 242, 255 }, 0.14, 0.62 + 0.55 * strength, 0.26, 120, 2.2)
    end

    -- 奔跑：脚下持续踢起雪尘，向身后飘散（频率随速度上升）
    if grounded and not stunned and math.abs(vx) > 1.1 then
        local speedK = Util.Clamp01(math.abs(vx) / 5.0)
        local dir = vx > 0 and -1 or 1
        fx.dustT = fx.dustT - dt
        local guard = 0
        while fx.dustT <= 0 and guard < 2 do
            guard = guard + 1
            local list = View.particles
            if #list < View.MAX_PARTICLES then
                list[#list + 1] = {
                    x = pos.x + dir * Util.Random(-0.22, 0.04),
                    y = footY + Util.Random(0.01, 0.12),
                    vx = dir * Util.Random(0.5, 1.9) * (0.6 + 0.5 * speedK) + vx * 0.10,
                    vy = Util.Random(0.5, 1.7) * (0.55 + 0.5 * speedK),
                    size = Util.Random(0.035, 0.07),
                    color = { 214, 234, 255 },
                    t = 0,
                    life = Util.Random(0.26, 0.44),
                    shape = Util.Random() < 0.32 and "flake" or "dot",
                    rot = Util.Random(0, math.pi * 2),
                    vr = Util.Random(-6.0, 6.0),
                    g = 0.55,
                    drag = 1.7,
                    floor = false,
                    glow = false,
                    kind = "dust",
                }
            end
            fx.dustT = fx.dustT + Util.Random(0.05, 0.085) * (1.15 - 0.5 * speedK)
        end
        if fx.dustT < 0 then fx.dustT = 0 end
    else
        fx.dustT = math.max(fx.dustT - dt, 0)
        if fx.dustT > 0.12 then fx.dustT = 0.12 end
    end
end

--- 蓄力光环（画在角色贴图之前）：脚底像素环随进度扩张，满蓄力转金色
---@param ctx NVGContextWrapper
---@param sx number
---@param footY number
---@param ratio number
local function DrawChargeAura(ctx, sx, footY, ratio)
    local t = View.time
    local ppu = View.ppu
    local pulse = 0.5 + 0.5 * math.sin(t * (7.0 + 5.0 * ratio))
    local full = ratio >= 0.999
    local col = full and { 255, 224, 122 } or { 176, 220, 255 }

    local ringR = (0.50 + 0.34 * ratio + 0.035 * pulse) * ppu
    DrawFxRing(sx, footY, ringR * 2, col, math.floor(70 + 120 * ratio + 35 * pulse))
    if full then
        DrawFxRing(sx, footY, ringR * 2.36, { 255, 232, 160 }, math.floor(90 + 90 * pulse))
    end
end

--- 蓄力雪球 + 环绕粒子（画在角色贴图之后）：按下瞬间就画球，蓄满转金
---@param ctx NVGContextWrapper
---@param ox number
---@param oy number
---@param ratio number
local function DrawChargeBall(ctx, ox, oy, ratio)
    local t = View.time
    local ppu = View.ppu
    local pulse = 0.5 + 0.5 * math.sin(t * (7.0 + 5.0 * ratio))
    local full = ratio >= 0.999

    -- 球体光晕（满蓄力再叠一层金色；控制在球体附近，避免糊住角色）
    local aura = (0.34 + 0.36 * ratio) * ppu
    Glow(ctx, ox, oy, aura * (1.10 + 0.12 * pulse), 186, 226, 255, math.floor(46 + 56 * ratio))
    if full then
        Glow(ctx, ox, oy, aura * 1.45, 255, 224, 128, math.floor(70 + 56 * pulse))
    end

    -- 雪球本体：贴图三档取帧 + 连续缩放（按下瞬间 ratio=0 就可见；手比飞行雪球略收 0.72 倍
    -- + 呼吸缩放，既显蓄力又有余地看清角色造型）
    local HAND_BALL_SCALE = 0.72
    local frames = SpriteCache.SnowballFrames
    local fi = ratio < 0.34 and 1 or (ratio < 0.67 and 2 or 3)
    local wobble = 1 + 0.035 * math.sin(t * (7.0 + 4.5 * ratio))
    local world = Settings.SnowballBody.Radius * 2 * HAND_BALL_SCALE
        * Util.Lerp(Settings.Snowball.MinScale, Settings.Snowball.MaxScale, ratio) * wobble
    local bob = math.sin(t * (8.0 + 5.0 * ratio)) * (0.018 + 0.024 * ratio) * ppu
    SpriteCache.DrawRect(Settings.Textures.SnowBall, frames[fi], ox, oy + bob, world, world, ppu, {
        rot = -t * math.rad(Settings.Snowball.RotateSpeed) * (0.55 + 0.55 * ratio),
    })

    -- 能量环：像素圆环（冰蓝 → 满蓄力转亮金），让蓄力进度与球体轮廓更清楚
    local ballR = world * 0.5 * ppu
    local ringCol = full and { 255, 226, 120 } or { 150, 214, 255 }
    DrawFxRing(ox, oy + bob, ballR * 2 * (1.24 + 0.06 * pulse), ringCol, math.floor(120 + 110 * ratio))
    if full then
        DrawFxRing(ox, oy + bob, ballR * 2 * (1.52 + 0.10 * pulse), { 255, 248, 220 }, math.floor(90 + 100 * pulse))
    end

    -- 环绕雪晶：4 颗像素星芒/亮点沿椭圆轨道绕球旋转，蓄力越满转得越快、越亮
    local orbBase = (0.24 + 0.30 * ratio) * ppu
    for i = 1, 4 do
        local dir = (i % 2 == 0) and 1 or -1
        local ang = t * (3.6 + 5.6 * ratio) * dir + i * (math.pi * 2 / 4)
        local orb = orbBase + 0.06 * ppu * math.sin(t * 5.4 + i * 1.7)
        local px = ox + math.cos(ang) * orb
        local py = oy + bob + math.sin(ang) * orb * 0.78
        local tw = 0.5 + 0.5 * math.sin(t * 9.0 + i * 2.1)
        local szPx = (0.070 + 0.055 * ratio) * ppu * (0.75 + 0.45 * tw)
        local sr, sg, sb, sa = 214, 238, 255, math.floor(110 + 115 * ratio)
        if full then sr, sg, sb = 255, 234, 150 end
        if i % 2 == 0 then
            -- 像素四角星芒（按 90° 步进翻转，保持像素格）
            local rot = math.floor(t * 1.1 + i) * (math.pi * 0.5)
            DrawFxStar(px, py, szPx * 1.7, { sr, sg, sb }, math.min(255, math.floor(170 + 85 * tw)), rot)
        else
            -- 菱形小亮点
            DrawFxScreen("spark", px, py, szPx * 1.15, {
                tint = { 244, 251, 255, math.min(255, math.floor(180 + 75 * tw)) },
            })
        end
    end

    -- 螺旋吸入的雪雾：像素亮点由外向内收拢到球心
    for i = 1, 3 do
        local phase = (t * (1.25 + 0.9 * ratio) + i / 3) % 1
        local inward = 1 - phase
        local ang = t * 2.4 + i * 2.0 + phase * 1.6
        local dist = (0.16 + 0.58 * inward) * ppu
        local px = ox + math.cos(ang) * dist
        local py = oy + bob + math.sin(ang) * dist * 0.8
        local a = math.floor(math.sin(phase * math.pi) * (100 + 100 * ratio))
        if a > 4 then
            DrawFxScreen("spark", px, py, (0.060 + 0.075 * inward) * ppu, {
                tint = { 232, 246, 255, a },
            })
        end
    end
end

-- ----------------------------------------------------------------------------
-- 皮肤外置闪光（原烘在角色 sprite 内的星芒 / 电火花 / 火星，改为世界层绘制）
-- dx/dy：32px 贴图帧内相对角色中心的源像素偏移（与旧图集点阵同一点位，负 dx 为贴图左侧）；
-- 按角色朝向镜像（screenX = sx - dx * facing），随角色位移；phase 错开使各闪光交替明灭。
-- style："star" = 像素四角星芒（DrawFxStar）；"spark" = 菱形小亮点（rot45 为斜十字）。
-- rate/flicker：呼吸频率 / 闪烁熄灭频率；rise：向上飘浮幅度（火星余烬）；minA：最暗透明度。
-- ----------------------------------------------------------------------------
local SKIN_SPARKLES = {
    gold = {   -- 黄金桶：原 GOLD_SPARK_A/B 两点位，暖金星芒交替亮起
        { dx = -13, dy = -8,  size = 4.4, style = "star", color = { 255, 244, 184 }, phase = 0.0 },
        { dx = 13,  dy = -2,  size = 4.4, style = "star", color = { 255, 244, 184 }, phase = 0.6 },
        { dx = -13, dy = -3,  size = 4.4, style = "star", color = { 255, 248, 196 }, phase = math.pi },
        { dx = 13,  dy = -9,  size = 4.4, style = "star", color = { 255, 248, 196 }, phase = math.pi + 0.6 },
    },
    starry = { -- 星夜蘑菇：原 MOG_SPARK_A/B 三点位（暖黄十字 + 冰蓝星点 + 斜十字）
        { dx = -13, dy = -10, size = 4.2, style = "star",  color = { 255, 238, 150 }, phase = 0.0 },
        { dx = 13,  dy = -6,  size = 3.9, style = "spark", color = { 150, 224, 255 }, phase = 0.8 },
        { dx = 12,  dy = 8,   size = 4.2, style = "star",  color = { 255, 238, 150 }, phase = 1.6 },
        { dx = -14, dy = -4,  size = 3.9, style = "spark", color = { 150, 224, 255 }, phase = math.pi },
        { dx = 13,  dy = -11, size = 4.2, style = "star",  color = { 255, 238, 150 }, phase = math.pi + 0.8 },
        { dx = -12, dy = 9,   size = 3.8, style = "spark", color = { 255, 246, 204 }, phase = math.pi + 1.6, rot45 = true },
    },
    berry = {  -- 草莓布丁：原 PUD_BERRY_SPARK 两点位（糖霜白 + 奶油黄星芒）
        { dx = -13, dy = -10, size = 4.0, style = "star", color = { 255, 244, 246 }, phase = 0.0 },
        { dx = 13,  dy = -5,  size = 4.0, style = "star", color = { 255, 226, 136 }, phase = 0.7 },
        { dx = -14, dy = -4,  size = 4.0, style = "star", color = { 255, 226, 136 }, phase = math.pi },
        { dx = 13,  dy = -11, size = 4.0, style = "star", color = { 255, 244, 246 }, phase = math.pi + 0.7 },
    },
    thunder = { -- 紫电雷电：原右侧 / 右下 / 左侧三点位，电火花高频闪烁抖动
        { dx = 9.5,  dy = -9.5, size = 4.2, style = "star",  color = { 255, 242, 160 }, phase = 0.0, rate = 9.0, flicker = 13.0, minA = 55 },
        { dx = 11.5, dy = -5.5, size = 3.6, style = "spark", color = { 255, 214, 64 },  phase = 1.9, rate = 9.0, flicker = 11.0, minA = 55 },
        { dx = -11.5, dy = -6.5, size = 3.8, style = "spark", color = { 255, 242, 160 }, phase = 3.7, rate = 9.0, flicker = 12.0, minA = 55 },
    },
    flame = {  -- 赤焰茄子：原左 / 右 / 右上三点位，火星余烬边闪边向上飘
        { dx = -10,  dy = -5,    size = 3.8, style = "star",  color = { 255, 190, 64 },  phase = 0.0, rate = 7.0, flicker = 10.0, rise = 1.6, minA = 45 },
        { dx = 10,   dy = -6,    size = 3.8, style = "spark", color = { 255, 170, 48 },  phase = 2.1, rate = 7.0, flicker = 11.0, rise = 1.4, minA = 45 },
        { dx = 10.5, dy = -11.5, size = 3.3, style = "star",  color = { 255, 236, 150 }, phase = 4.0, rate = 7.5, flicker = 12.0, rise = 1.8, minA = 45 },
    },
    jade = {   -- 碧玉灯笼：碧绿与暖金交错的玉光星芒（左右交替明灭）
        { dx = -13, dy = -9,  size = 4.1, style = "star",  color = { 190, 255, 224 }, phase = 0.0 },
        { dx = 13,  dy = -4,  size = 4.1, style = "star",  color = { 255, 228, 136 }, phase = 0.7 },
        { dx = -13, dy = -3,  size = 3.8, style = "spark", color = { 128, 240, 196 }, phase = math.pi },
        { dx = 13,  dy = -10, size = 3.8, style = "spark", color = { 214, 255, 232 }, phase = math.pi + 0.7, rot45 = true },
    },
    moon = {   -- 月夜雪人：月金四角星与冷白月尘星点（更慢的呼吸）
        { dx = -13, dy = -10, size = 4.2, style = "star",  color = { 255, 236, 160 }, phase = 0.0, rate = 4.2 },
        { dx = 13,  dy = -6,  size = 3.8, style = "spark", color = { 204, 224, 255 }, phase = 1.0, rate = 4.2 },
        { dx = -14, dy = -4,  size = 3.6, style = "spark", color = { 255, 246, 204 }, phase = math.pi, rate = 4.2 },
        { dx = 12,  dy = -11, size = 4.2, style = "star",  color = { 204, 224, 255 }, phase = math.pi + 1.0, rate = 4.2 },
    },
}

--- 皮肤外置闪光：固定在角色身侧，随呼吸明灭/浮动，并跟随角色身体位移与朝向镜像。
--- 眩晕时整体变暗；不写进图集、不参与任何规则判定。
---@param sparkleId string|nil 皮肤 sparkle 标识
---@param sx number 角色屏幕中心 x
---@param sy number 角色屏幕中心 y
---@param facing number
---@param stunned boolean
local function DrawSkinSparkle(sparkleId, sx, sy, facing, stunned)
    if sparkleId == nil then return end
    local list = SKIN_SPARKLES[sparkleId]
    if list == nil then return end
    local cs = Settings.CharacterSheet
    -- 1 源像素 = (WorldSize / FrameSize) 世界单位；换成屏幕像素以保持与角色贴图同像素格缩放
    local pxPerSrc = (cs.WorldSize / cs.FrameSize) * View.ppu
    local t = View.time
    local stunK = stunned and 0.45 or 1.0
    for i, e in ipairs(list) do
        local rate = e.rate or 5.2
        local tw = 0.5 + 0.5 * math.sin(t * rate + e.phase + i * 0.37)
        local a = ((e.minA or 65) + (255 - (e.minA or 65)) * tw) * stunK
        local jitter = 0.0
        if e.flicker then
            if math.sin(t * e.flicker + i * 2.1) < -0.45 then
                a = 0
            else
                jitter = math.sin(t * e.flicker * 0.7 + i * 1.3)
            end
        end
        if a > 4 then
            local bob = 0.7 * math.sin(t * 3.1 + i * 2.3)
            local rise = (e.rise or 0) * (0.5 + 0.5 * math.sin(t * 2.9 + i * 2.4)) + jitter * 0.5
            local px = sx - (e.dx + jitter * 0.5) * facing * pxPerSrc
            local py = sy + (e.dy + bob - rise) * pxPerSrc
            local sz = e.size * pxPerSrc * (0.62 + 0.56 * tw)
            local ai = math.min(255, math.floor(a))
            if e.style == "spark" then
                DrawFxScreen("spark", px, py, sz, {
                    tint = { e.color[1], e.color[2], e.color[3], ai },
                    rot = e.rot45 and (math.pi * 0.25) or 0,
                })
            else
                -- 四角星芒按 90° 步进慢转，保持像素格
                local rot = math.floor(t * 1.25 + i * 0.5) * (math.pi * 0.5)
                DrawFxStar(px, py, sz, e.color, ai, rot)
            end
        end
    end
end

---@param ents table
function View.DrawPlayers(ents)
    local ctx = View.ctx
    local sheet = Settings.CharacterSheet

    for _, n in ipairs(ents.players) do
        local pos = n.position2D
        local sx = View.ToScreenX(pos.x)
        local sy = View.ToScreenY(pos.y)

        local charId = GetStr(n, Settings.VARS.CharId, "lazi")
        local facing = GetNum(n, Settings.VARS.Facing, 1)
        local stunned = GetBool(n, Settings.VARS.Stunned, false)
        local anim = GetStr(n, "Anim", "Idle")
        local camp = GetNum(n, Settings.VARS.Camp, 1)
        local isBot = GetBool(n, "IsBot", false)
        local playerId = GetNum(n, "PlayerId", 0)
        local isMe = View.localPlayerId ~= 0 and playerId == View.localPlayerId

        -- 皮肤只影响本地玩家自己的贴图配色（在商店/选角装备，存本地 Profile）；
        -- 其他玩家与 AI 使用默认经典皮肤。
        local skinPath = nil
        local skin = nil
        if View.localPlayerId ~= 0 and playerId == View.localPlayerId then
            skin = Settings.GetSkin(charId, Profile.GetEquippedSkinId(charId))
            if skin ~= nil then skinPath = skin.path end
        end

        -- 帧索引：按动画名与时间取帧
        local frames = Settings.Animations[anim] or Settings.Animations.Idle
        local ov = Settings.AnimationOverrides[charId]
        if ov and ov[anim] then frames = ov[anim] end
        local fps = Settings.AnimFps[anim] or 10
        local idx = math.floor(View.time * fps) % #frames + 1
        local frameIndex = frames[idx]

        -- 眩晕时压暗；无敌帧内闪烁
        local tint = nil
        if stunned then
            tint = { 140, 153, 184, 255 }
        end
        local invuln = GetBool(n, "Invuln", false)
        local blinkSkip = invuln and (math.floor(View.time * 14) % 2 == 0)

        -- 圆心落在胶囊碰撞体底边：胶囊底 = 节点 + OffsetY - Height/2（世界，Y 向上）
        local footY = sy + (Settings.PlayerBody.Height * 0.5 - Settings.PlayerBody.OffsetY) * View.ppu
        local grounded = GetBool(n, "Grounded", false)
        local charging = GetBool(n, Settings.VARS.Charging, false)
        local chargeRatio = charging and GetNum(n, Settings.VARS.Charge, 0) or 0

        -- 移动表现：落地雪雾 + 奔跑雪尘 + 蓄力脚边雪屑（在画角色前推进本帧位置追踪）
        UpdatePlayerFx(playerId, pos, grounded, stunned, View.dt, charging)

        -- 脚下软阴影：落地时更实，腾空时更淡
        SoftEllipse(ctx, sx, footY + 2,
            (grounded and 0.66 or 0.46) * View.ppu, 0.13 * View.ppu,
            10, 26, 58, grounded and 110 or 55)

        -- 蓄力光环（脚底）：手里雪球越滚越大，光环越亮
        if charging then
            DrawChargeAura(ctx, sx, footY, chargeRatio)
        end

        if not blinkSkip then
            SpriteCache.DrawCharacterFrame(charId, frameIndex, sx, sy, View.ppu, {
                flipX = facing > 0,  -- 贴图原生面朝左，facing>0 时镜像成面朝右
                tint = tint,
                skinPath = skinPath,
                camp = camp,  -- 蓝方蓝像素描边 / 红方红像素描边
                self = isMe,  -- 本地玩家自己用金色像素描边，混战中一眼找到自己
            })
            -- 皮肤外置闪光（世界层，不烘在图集里）：贴在角色身旁随身体位移/镜像
            DrawSkinSparkle(skin and skin.sparkle, sx, sy, facing, stunned)
        end

        -- 蓄力时手里的雪球 + 环绕雪晶 + 吸入雪雾（按下即出现，随蓄力长大转金）
        if charging then
            -- 角色贴图原生面朝左：向右走时水平镜像，手/雪球在朝向一侧的前方
            local ox = sx - Settings.ThrowPoint.x * facing * View.ppu
            local oy = sy - Settings.ThrowPoint.y * View.ppu
            DrawChargeBall(ctx, ox, oy, chargeRatio)
        end

        -- 不再画脚下圆环：本地玩家自己用金色像素描边（_Yellow 图集）区分，其余按阵营蓝/红描边
        -- 头顶标记：自己标「你」，AI 标小字，其他真人标箭头
        local headY = sy - sheet.WorldSize * 0.5 * View.ppu - 10
        if isMe then
            nvgFontSize(ctx, 15)
            nvgFontFace(ctx, "sans")
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_BOTTOM)
            nvgFillColor(ctx, nvgRGBA(0, 0, 0, 150))
            nvgText(ctx, sx + 1, headY - 9, "你", nil)
            nvgFillColor(ctx, nvgRGBA(255, 230, 90, 255))
            nvgText(ctx, sx, headY - 10, "你", nil)
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, sx - 6, headY - 9)
            nvgLineTo(ctx, sx + 6, headY - 9)
            nvgLineTo(ctx, sx, headY - 1)
            nvgClosePath(ctx)
            nvgFill(ctx)
        elseif isBot then
            nvgFontSize(ctx, 12)
            nvgFontFace(ctx, "sans")
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_BOTTOM)
            nvgFillColor(ctx, nvgRGBA(255, 255, 255, 170))
            nvgText(ctx, sx, headY, "AI", nil)
        else
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, sx - 7, headY - 10)
            nvgLineTo(ctx, sx + 7, headY - 10)
            nvgLineTo(ctx, sx, headY)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(255, 230, 90, 255))
            nvgFill(ctx)
        end

        -- 本地玩家背着帽子：头顶显示数量，让「抢到了几顶 / 该回基地了」一目了然
        local hats = GetNum(n, Settings.VARS.Hats, 0)
        if isMe and hats > 0 then
            local by = charging and (headY - 60) or (headY - 44)
            local text = "背帽 " .. tostring(hats)
            nvgFontSize(ctx, 14)
            nvgFontFace(ctx, "sans")
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
            local adv = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * 14)
            local pw, ph = adv + 18, 22
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, sx - pw * 0.5, by - ph * 0.5, pw, ph, ph * 0.5)
            nvgFillColor(ctx, nvgRGBA(255, 220, 110, 38))
            nvgFill(ctx)
            nvgStrokeWidth(ctx, 1)
            nvgStrokeColor(ctx, nvgRGBA(255, 226, 130, 170))
            nvgStroke(ctx)
            nvgFillColor(ctx, nvgRGBA(255, 240, 180, 255))
            nvgText(ctx, sx, by, text, nil)
        end

        -- 蓄力条
        if charging then
            local ratio = chargeRatio
            local bw, bh = 46, 6
            local bx = sx - bw * 0.5
            local by = headY - 26
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, bx, by, bw, bh, 3)
            nvgFillColor(ctx, nvgRGBA(0, 0, 0, 140))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, bx, by, bw * ratio, bh, 3)
            nvgFillColor(ctx, ratio >= 0.999
                and nvgRGBA(255, 217, 77, 255) or nvgRGBA(255, 255, 255, 230))
            nvgFill(ctx)

            -- 蓄力满：头顶冒颗像素金星提示「可以扔了」
            if ratio >= 0.999 then
                local tw = 0.5 + 0.5 * math.sin(View.time * 10)
                DrawFxStar(sx, by - 12, 16 + tw * 10, { 255, 226, 110 }, math.floor(150 + 100 * tw),
                    math.floor(View.time * 2.5) * (math.pi * 0.5))
            end
        end

        -- 眩晕：头顶绕三颗像素小金星
        if stunned then
            local orbitY = headY - 18
            for i = 1, 3 do
                local a = View.time * 4.2 + i * (math.pi * 2 / 3)
                local px = sx + math.cos(a) * 22
                local py = orbitY + math.sin(a) * 6
                local rot = math.floor(View.time * 3.0 + i) * (math.pi * 0.5)
                DrawFxStar(px, py, 13, { 255, 224, 100 }, 255, rot)
            end
        end
    end
end

---@param ents table
function View.DrawSnowballs(ents)
    local ctx = View.ctx
    local now = View.time
    local groundSy = View.ToScreenY(World.GroundTop())

    for _, n in ipairs(ents.balls) do
        local pos = n.position2D
        local sx = View.ToScreenX(pos.x)
        local sy = View.ToScreenY(pos.y)
        local ratio = GetNum(n, "Ratio", 0)

        -- 贴图按蓄力比例分三档取帧，但绘制尺寸始终是「碰撞直径 × Lerp(minScale, maxScale, ratio)」，
        -- 与原工程 SnowBall.UpdateChargeScale 的连续缩放一致，不会出现换档跳变。
        local frames = SpriteCache.SnowballFrames
        local fi = ratio < 0.34 and 1 or (ratio < 0.67 and 2 or 3)
        local rect = frames[fi]
        local base = Settings.SnowballBody.Radius * 2
        local world = base * Util.Lerp(Settings.Snowball.MinScale, Settings.Snowball.MaxScale, ratio)

        -- 地面上的投影：离地越近越实
        local height = pos.y - World.GroundTop()
        if height >= -0.5 then
            local near = Util.Clamp01(1 - height / 7.0)
            SoftEllipse(ctx, sx, groundSy + 3, world * 0.55 * View.ppu, 0.09 * View.ppu,
                10, 26, 58, math.floor(20 + 70 * near))
        end

        -- 拖尾：按 0.024s 采样最近 0.30 秒的位置，像素雪点越旧越小越淡
        local key = n.name or tostring(n)
        local tr = View.ballTrail[key]
        if tr == nil then tr = {}; View.ballTrail[key] = tr end
        local TRAIL_LIFE = 0.30
        for i = #tr, 1, -1 do
            if now - tr[i].t > TRAIL_LIFE then table.remove(tr, i) end
        end
        local tail = tr[#tr]
        if tail == nil or (now - tail.t) >= 0.024 then
            tr[#tr + 1] = { x = sx, y = sy, t = now, size = world * View.ppu }
        end
        local ballPx = world * View.ppu
        for i = 1, #tr do
            local k = 1 - (now - tr[i].t) / TRAIL_LIFE
            if k > 0 then
                local d = tr[i].size * 0.92 * (0.30 + 0.58 * k)
                local name = d < 14 and "spark" or "dot"
                DrawFxScreen(name, tr[i].x, tr[i].y, d, {
                    tint = { 236, 247, 255, math.floor(150 * k * k) },
                })
            end
        end

        -- 飞行雪雾：每 0.035s 从球体脱落一颗细小冰晶（受总量上限约束）
        if now - (tr.wake or -1) >= 0.035 then
            tr.wake = now
            local list = View.particles
            if #list < View.MAX_PARTICLES then
                local r = Util.Random()
                list[#list + 1] = {
                    x = pos.x + Util.Random(-0.10, 0.10),
                    y = pos.y + Util.Random(-0.10, 0.10),
                    vx = Util.Random(-0.35, 0.35),
                    vy = Util.Random(-0.15, 0.55),
                    size = Util.Random(0.028, 0.055),
                    color = { 224, 242, 255 },
                    t = 0,
                    life = Util.Random(0.22, 0.38),
                    shape = r < 0.10 and "star" or (r < 0.40 and "flake" or "dot"),
                    rot = Util.Random(0, math.pi * 2),
                    vr = Util.Random(-5.0, 5.0),
                    g = 0.45,
                    drag = 1.3,
                    floor = false,
                    glow = false,
                }
            end
        end

        -- 雪球自带的冷白光晕（越大越亮，蓄满偏金）
        Glow(ctx, sx, sy, ballPx * 1.25, 220, 240, 255, math.floor(58 + 74 * ratio))
        if ratio >= 0.999 then
            Glow(ctx, sx, sy, ballPx * 1.6, 255, 226, 140, 90)
        end

        SpriteCache.DrawRect(Settings.Textures.SnowBall, rect, sx, sy,
            world, world, View.ppu, {
                rot = -now * math.rad(Settings.Snowball.RotateSpeed),
            })
    end
end

function View.DrawParticles()
    local ppu = View.ppu
    local fx = Settings.PixelFx
    local baseSize = fx.particleBase
    local t = View.time
    for _, pt in ipairs(View.particles) do
        local k = pt.t / pt.life
        local alpha = math.floor(255 * (1 - k * k))
        if alpha > 0 then
            local sx = View.ToScreenX(pt.x)
            local sy = View.ToScreenY(pt.y)
            local c = pt.color
            local shape = pt.shape or "dot"
            if fx.frames[shape] == nil then shape = "dot" end
            -- 每个精灵像素的世界尺寸随粒子大小与生命衰减（保持像素格一致）
            local pxWorld = fx.px * (pt.size / baseSize) * (1 - k * 0.30)
            -- 旋转按 90° 量化（四向翻转），像素块不会斜切发糊
            local rot = math.floor((pt.rot or 0) / (math.pi * 0.5) + 0.5) * (math.pi * 0.5)
            local a = alpha
            if shape == "star" then
                -- 像素四角星芒闪烁：叠加高频明暗脉动
                a = math.min(255, math.floor(alpha * (0.72 + 0.28 * math.sin(t * 18 + (pt.rot or 0) * 3))))
            end
            SpriteCache.DrawFx(shape, sx, sy, pxWorld, ppu, {
                tint = { c[1], c[2], c[3], a },
                rot = rot ~= 0 and rot or nil,
            })
        end
    end
end

function View.DrawFloaters()
    local ctx = View.ctx
    for _, f in ipairs(View.floaters) do
        local k = f.t / f.life
        local alpha = math.floor(255 * (1 - k * k))
        local sx = View.ToScreenX(f.x)
        local sy = View.ToScreenY(f.y + k * 1.2)
        nvgFontSize(ctx, f.size)
        nvgFontFace(ctx, "sans")
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, nvgRGBA(0, 0, 0, math.floor(alpha * 0.6)))
        nvgText(ctx, sx + 2, sy + 2, f.text, nil)
        nvgFillColor(ctx, nvgRGBA(f.color[1], f.color[2], f.color[3], alpha))
        nvgText(ctx, sx, sy, f.text, nil)
    end
end

--- 引导：顶栏下方的目标提示 + 屏幕外目标的指向箭头
--- 只在对局中、且知道本地玩家是谁时才画
---@param ents table
function View.DrawGuides(ents)
    local ctx = View.ctx
    if ctx == nil or ents.match == nil then return end
    if GetNum(ents.match, "State", 0) ~= 2 then return end
    if View.localPlayerId == 0 then return end

    local me = nil
    for _, n in ipairs(ents.players) do
        if GetNum(n, "PlayerId", 0) == View.localPlayerId then me = n break end
    end
    if me == nil then return end

    local pos = me.position2D
    local camp = GetNum(me, Settings.VARS.Camp, 1)
    local hats = GetNum(me, Settings.VARS.Hats, 0)

    local tx, ty, color, label
    if hats > 0 then
        local base = World.GetBase(camp)
        if base == nil then return end
        tx, ty = base.cx, base.cy
        color = Settings.CampColor[camp]
        label = "回基地"
    else
        local best, bestD = nil, math.huge
        for _, n in ipairs(ents.hats) do
            if not GetBool(n, Settings.VARS.Carried, false) then
                local hc = GetNum(n, Settings.VARS.HatCamp, Settings.Camp.Middle)
                if hc ~= camp then
                    local hp = n.position2D
                    local d = Util.Dist(pos.x, pos.y, hp.x, hp.y)
                    if d < bestD then bestD = d; best = n end
                end
            end
        end
        if best == nil then return end
        tx, ty = best.position2D.x, best.position2D.y
        color = { 1.0, 0.82, 0.30 }
        label = "抢帽子"
    end

    local col = { math.floor(color[1] * 255), math.floor(color[2] * 255), math.floor(color[3] * 255) }

    -- 目标提示（顶栏下方居中）：圆角胶囊底 + 左侧阵营色小圆点
    -- 基准像素坐标下让开顶部安全区；开局前 9 秒玩法目标提示条占用顶栏下方位置，
    -- 此时引导胶囊顺延到提示条下方，避免两层文字/底板互相重叠
    local hint = (hats > 0) and "把帽子带回你的基地！" or "去抢对面的帽子！"
    local insetTop = 0
    do
        local ok, ins = pcall(SafeArea.Logical, View.screenW or 1920, View.screenH or 1080, Viewport.scale)
        if ok and ins ~= nil then insetTop = ins.top or 0 end
    end
    local timeLeft = GetNum(ents.match, "TimeLeft", Settings.Match.Duration)
    local elapsed = Settings.Match.Duration - timeLeft
    local introVisible = elapsed >= 0 and elapsed < 9
    nvgFontSize(ctx, 20)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local adv = nvgTextBounds(ctx, 0, 0, hint, nil)
    local tw = adv or (#hint * 20)
    local pillW, pillH = tw + 62, 38
    local pillX, pillY = View.screenW * 0.5 - pillW * 0.5, insetTop + (introVisible and 118 or 72)
    -- 白色果冻气泡胶囊 + 蓝色粗描边 + 底边投影 + 阵营色圆点徽章 + 深海军蓝文字
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, pillX, pillY + 4, pillW, pillH, pillH * 0.5)
    nvgFillColor(ctx, nvgRGBA(8, 24, 64, 100))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, pillX, pillY, pillW, pillH, pillH * 0.5)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, pillY, 0, pillY + pillH,
        nvgRGBA(255, 255, 255, 248), nvgRGBA(220, 240, 255, 248)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.5)
    nvgStrokeColor(ctx, nvgRGBA(44, 126, 246, 255))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, pillX + 8, pillY + 3, pillW - 16, pillH * 0.36, pillH * 0.18)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, pillY + 3, 0, pillY + 3 + pillH * 0.36,
        nvgRGBA(255, 255, 255, 200), nvgRGBA(255, 255, 255, 0)))
    nvgFill(ctx)
    Glow(ctx, pillX + 23, pillY + pillH * 0.5, 15, col[1], col[2], col[3], 150)
    nvgBeginPath(ctx)
    nvgCircle(ctx, pillX + 23, pillY + pillH * 0.5, 8)
    nvgFillColor(ctx, nvgRGBA(col[1], col[2], col[3], 255))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgStroke(ctx)
    nvgFillColor(ctx, nvgRGBA(22, 46, 104, 250))
    nvgText(ctx, View.screenW * 0.5 + 10, pillY + pillH * 0.5, hint, nil)

    -- 目标在屏幕内就不用画箭头
    local sx = View.ToScreenX(tx)
    if sx >= 0 and sx <= View.screenW then return end

    local left = sx < 0
    local ex = left and 44 or (View.screenW - 44)
    local ey = Util.Clamp(View.ToScreenY(ty), 120, View.screenH - 160)
    local dir = left and -1 or 1

    -- 箭头底座：带阵营色描边的圆形玻璃底
    Glow(ctx, ex, ey, 40, col[1], col[2], col[3], 80)
    nvgBeginPath(ctx)
    nvgCircle(ctx, ex, ey, 22)
    nvgFillColor(ctx, nvgRGBA(10, 20, 38, 155))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, nvgRGBA(col[1], col[2], col[3], 160))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, ex + dir * 16, ey)
    nvgLineTo(ctx, ex - dir * 8, ey - 13)
    nvgLineTo(ctx, ex - dir * 8, ey + 13)
    nvgClosePath(ctx)
    nvgFillColor(ctx, nvgRGBA(col[1], col[2], col[3], 235))
    nvgFill(ctx)

    nvgFontSize(ctx, 16)
    nvgTextAlign(ctx, left and (NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        or (NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE))
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 140))
    nvgText(ctx, ex - dir * 19, ey + 1, label, nil)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 235))
    nvgText(ctx, ex - dir * 20, ey, label, nil)
end

--- 蓄力时的抛物线预览（与投掷完全同一套公式）
--- 高对比：每个点带深蓝描边 + 橙金主色 + 白色高光，沿路径流动；满蓄力转亮金
---@param n Node
function View.DrawTrajectory(n)
    local ctx = View.ctx
    if not GetBool(n, Settings.VARS.Charging, false) then return end

    local pos = n.position2D
    local facing = GetNum(n, Settings.VARS.Facing, 1)
    local ax = GetNum(n, "AimX", facing)
    local ay = GetNum(n, "AimY", 0.35)
    local speed = GetNum(n, "ThrowSpeed", Settings.Snowball.BaseThrowSpeed)
    local ratio = GetNum(n, Settings.VARS.Charge, 0)
    local t = View.time

    local g = Settings.Physics.Gravity * Settings.Snowball.GravityScale
    local sx0 = pos.x - Settings.ThrowPoint.x * facing
    local sy0 = pos.y + Settings.ThrowPoint.y
    local vx, vy = ax * speed, ay * speed

    local full = ratio >= 0.999
    local cr, cg, cb = 255, 168, 26
    if full then cr, cg, cb = 255, 214, 36 end

    -- 采样抛物线（0.032s 一个点，虚线更密、更好瞄准）
    local step = 0.032
    local pts = {}
    local tt = 0
    local hitX, hitY
    local guard = 0
    while tt <= 2.2 and guard < 110 do
        guard = guard + 1
        tt = tt + step
        local wx = sx0 + vx * tt
        local wy = sy0 + vy * tt - 0.5 * g * tt * tt
        if wy < World.GroundTop() then
            hitX, hitY = wx, World.GroundTop()
            pts[#pts + 1] = { x = wx, y = hitY, t = tt, hit = true }
            break
        end
        hitX, hitY = wx, wy
        pts[#pts + 1] = { x = wx, y = wy, t = tt }
    end

    -- 虚线胶囊：沿弹道切线方向的圆角胶囊，深蓝描边打底 → 橙色渐变主色 → 白色高光芯；
    -- 亮度与长度沿路径向落点方向流动，满蓄力转亮金；胶囊沿弧线首尾相接更像一条弹道
    nvgLineCap(ctx, NVG_ROUND)
    for i = 1, #pts do
        local p = pts[i]
        if not p.hit then
            local q = pts[i + 1] or pts[i - 1] or p
            local sxDot, syDot = View.ToScreenX(p.x), View.ToScreenY(p.y)
            local qx, qy = View.ToScreenX(q.x), View.ToScreenY(q.y)
            local dx, dy = qx - sxDot, qy - syDot
            local len = math.sqrt(dx * dx + dy * dy)
            if len < 0.001 then dx, dy, len = 1, 0, 1 end
            local tx, ty = dx / len, dy / len

            local fade = Util.Clamp01(1.16 - p.t / 1.9)
            local wave = 0.5 + 0.5 * math.sin(i * 0.95 - t * 13.0)
            local w = 4.4 + 4.0 * fade * (0.72 + 0.38 * wave)
            local half = w * 1.10
            local a = math.floor(240 * (0.48 + 0.52 * fade))
            local x0, y0 = sxDot - tx * half, syDot - ty * half
            local x1, y1 = sxDot + tx * half, syDot + ty * half

            -- 深蓝描边胶囊（亮雪地与深色墙前都压得住）
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, x0, y0)
            nvgLineTo(ctx, x1, y1)
            nvgStrokeWidth(ctx, w + 5.0)
            nvgStrokeColor(ctx, nvgRGBA(8, 22, 58, math.floor(a * 0.86)))
            nvgStroke(ctx)
            -- 主体：上浅下深的糖果渐变
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, x0, y0)
            nvgLineTo(ctx, x1, y1)
            nvgStrokePaint(ctx, nvgLinearGradient(ctx, sxDot, syDot - w, sxDot, syDot + w,
                nvgRGBA(math.min(255, cr + 30), math.min(255, cg + 46), math.min(255, cb + 90), a),
                nvgRGBA(cr, math.max(0, cg - 46), math.max(0, cb - 10), a)))
            nvgStroke(ctx)
            -- 白色高光芯
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, x0, y0)
            nvgLineTo(ctx, x1, y1)
            nvgStrokeWidth(ctx, math.max(1.3, w * 0.30))
            nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, math.floor(a * 0.78)))
            nvgStroke(ctx)
        end
    end
    nvgLineCap(ctx, NVG_BUTT or 0)

    -- 落点标记：深色底盘 + 亮色双环 + 四向刻度 + 白芯，呼吸扩散
    if hitX then
        local ix, iy = View.ToScreenX(hitX), View.ToScreenY(hitY)
        local pulse = 0.5 + 0.5 * math.sin(t * 8.5)
        local outer = 13 + pulse * 5
        -- 深色投影底，压住亮雪地
        nvgBeginPath(ctx)
        nvgCircle(ctx, ix, iy, outer + 3.5)
        nvgFillColor(ctx, nvgRGBA(10, 26, 62, 120))
        nvgFill(ctx)
        Glow(ctx, ix, iy, 30 + pulse * 8, cr, cg, cb, 150)
        -- 外环（亮色）
        nvgBeginPath(ctx)
        nvgCircle(ctx, ix, iy, outer)
        nvgStrokeWidth(ctx, 4.2)
        nvgStrokeColor(ctx, nvgRGBA(cr, cg, cb, 255))
        nvgStroke(ctx)
        -- 内环（白芯）
        nvgBeginPath(ctx)
        nvgCircle(ctx, ix, iy, outer * 0.52)
        nvgStrokeWidth(ctx, 2.4)
        nvgStrokeColor(ctx, nvgRGBA(255, 252, 235, 245))
        nvgStroke(ctx)
        -- 四向刻度
        for k = 0, 3 do
            local a = k * (math.pi * 0.5) + math.pi * 0.25
            local r0, r1 = outer + 3, outer + 9 + pulse * 3
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, ix + math.cos(a) * r0, iy + math.sin(a) * r0)
            nvgLineTo(ctx, ix + math.cos(a) * r1, iy + math.sin(a) * r1)
            nvgStrokeWidth(ctx, 3.2)
            nvgStrokeColor(ctx, nvgRGBA(255, 250, 224, 235))
            nvgStroke(ctx)
        end
        -- 中心圆点
        nvgBeginPath(ctx)
        nvgCircle(ctx, ix, iy, 4.4 + pulse * 1.2)
        nvgFillColor(ctx, nvgRGBA(255, 252, 235, 255))
        nvgFill(ctx)
    end
end

return View