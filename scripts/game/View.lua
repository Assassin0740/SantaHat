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
        -- 命中冲击：中心白闪 + 阵营色光晕 + 双环（外环带阵营色）
        View.AddShock(ev.x, ev.y + 0.4, 1.7 + power * 0.9, { 255, 255, 255 }, 0.24, 200)
        View.AddShock(ev.x, ev.y + 0.4, 2.5 + power * 1.0, ccol, 0.38, 110)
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
        -- 起跳：脚下踢起一小撮雪 + 小环
        if ev.x ~= nil then
            local fy = ev.y - 0.72
            View.Burst(ev.x, fy, 7, {
                speed = 1.9, up = 0.5, size = 0.07, life = 0.34,
                gravity = 0.55, drag = 1.6,
                shapes = { "flake", "dot", "dot" }, color = { 235, 245, 255 },
            })
            View.AddRing(ev.x, fy, { 226, 244, 255 }, 0.12, 0.7, 0.24, 120, 2)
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

--- 氛围飘雪：远景小雪粒 + 近景柔光圆点，带轻微视差与横向摇摆
function View.DrawSnowfall()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    if ctx == nil or w == nil or View.flakes == nil then return end
    local span = w + 120
    local camShift = View.cameraX * View.ppu
    for _, f in ipairs(View.flakes) do
        local x = (f.u * span + math.sin(View.time * f.freq + f.phase) * f.sway * w
            - camShift * 0.14 * f.depth) % span
        if x < 0 then x = x + span end
        x = x - 60
        local y = f.v * (h + 40) - 20
        -- 轻微闪烁，避免所有雪片一个亮度
        local tw = 0.80 + 0.20 * math.sin(View.time * f.freq * 1.7 + f.phase)
        local a = math.floor(f.alpha * tw)
        if f.depth >= 0.99 then
            -- 近景大雪片：柔光边缘 + 亮芯
            Glow(ctx, x, y, f.size * 2.8, 214, 232, 255, math.floor(a * 0.32))
            nvgBeginPath(ctx)
            nvgCircle(ctx, x, y, f.size * 0.5)
            nvgFillColor(ctx, nvgRGBA(252, 254, 255, a))
            nvgFill(ctx)
        elseif f.depth >= 0.7 then
            Glow(ctx, x, y, f.size * 2.0, 214, 232, 255, math.floor(a * 0.20))
            nvgBeginPath(ctx)
            nvgCircle(ctx, x, y, f.size * 0.5)
            nvgFillColor(ctx, nvgRGBA(240, 247, 255, a))
            nvgFill(ctx)
        else
            -- 远景小雪粒：圆点，不再用方块
            nvgBeginPath(ctx)
            nvgCircle(ctx, x, y, f.size * 0.5)
            nvgFillColor(ctx, nvgRGBA(226, 238, 254, math.floor(a * 0.85)))
            nvgFill(ctx)
        end
    end
end

--- 柔光冲击：扩散的径向渐变（可叠在命中/炸开处当 bloom）
function View.DrawShocks()
    local ctx = View.ctx
    for _, s in ipairs(View.shocks) do
        local k = s.t / s.life
        local ease = 1 - (1 - k) * (1 - k)
        local cx, cy = View.ToScreenX(s.x), View.ToScreenY(s.y)
        local r = (0.30 + 0.70 * ease) * s.radius * View.ppu
        local alpha = math.floor(s.alpha * (1 - k) * (1 - k))
        if alpha > 0 and r > 0 then
            local c = s.color
            Glow(ctx, cx, cy, r, c[1], c[2], c[3], alpha)
            -- 中心白芯：快速收缩的一团亮光
            local core = r * 0.42 * (1 - k)
            if core > 1 then
                Glow(ctx, cx, cy, core, 255, 255, 255, math.floor(alpha * 0.85))
            end
        end
    end
end

--- 冲击环（世界坐标 → 屏幕）
function View.DrawRings()
    local ctx = View.ctx
    for _, ring in ipairs(View.rings) do
        local k = ring.t / ring.life
        local ease = 1 - (1 - k) * (1 - k)
        local rr = (ring.r0 + (ring.r1 - ring.r0) * ease) * View.ppu
        local alpha = math.floor(ring.alpha * (1 - k) * (1 - k))
        if alpha > 0 then
            nvgBeginPath(ctx)
            nvgCircle(ctx, View.ToScreenX(ring.x), View.ToScreenY(ring.y), rr)
            nvgStrokeWidth(ctx, math.max(1.4, (ring.w or 4.5) * (1 - k * 0.65)))
            nvgStrokeColor(ctx, nvgRGBA(ring.color[1], ring.color[2], ring.color[3], alpha))
            nvgStroke(ctx)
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
--- 矢量平滑冰屋（取代 60x31 像素基地贴图 12 倍最近邻放大，避免靠近基地时满屏粗像素块）：
--- 椭圆拱顶轮廓内逐行排布圆角雪砖（上白下彩渐变 + 柔色描边，无黑边；砖缝间露出阵营色底衬形成层次），
--- 顶部小雪帽 + 阵营小旗，正面阵营色糖果拱门 + 门洞炉火暖光 + 门楣积雪 + 雪门槛。
---@param ctx NVGContextWrapper
---@param sx number 基地中心屏幕 x
---@param sy number 基地中心屏幕 y
---@param ppu number
---@param camp integer
---@param dir integer 门朝向（蓝方 +1 朝右，红方 -1 朝左）
local function DrawIgloo(ctx, sx, sy, ppu, camp, dir)
    local W = (240 / Settings.BasePpu) * ppu
    local H = (124 / Settings.BasePpu) * ppu
    local cx = sx
    local bottomY = sy + H * 0.5 - 0.02 * ppu
    local blue = (camp == Settings.Camp.Blue)
    local a = W * 0.485
    local Hd = H * 0.90

    -- 配色：雪砖（上白下彩蓝/彩粉）、砖边、穹顶底衬（砖缝阴影色）、阵营强调色
    local brickBot = blue and { 200, 224, 252 } or { 252, 208, 218 }
    local brickEdge = blue and { 92, 146, 226 } or { 224, 116, 138 }
    local backTop = blue and { 136, 180, 238 } or { 236, 150, 168 }
    local backBot = blue and { 78, 124, 206 } or { 188, 92, 118 }
    local accent = blue and { 44, 128, 250 } or { 252, 76, 104 }
    local accentDark = blue and { 18, 74, 190 } or { 176, 28, 64 }
    local accentLight = blue and { 150, 220, 255 } or { 255, 170, 180 }

    -- 穹顶底衬：椭圆拱顶 + 平底，砖缝之间露出深一档的阵营阴影色
    local CW = rawget(_G, "NVG_CW") or 1
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, cx - a, bottomY)
    nvgEllipseArc(ctx, cx, bottomY, a, Hd, 0, math.pi, math.pi * 2, CW)
    nvgLineTo(ctx, cx + a, bottomY)
    nvgClosePath(ctx)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, bottomY - Hd, 0, bottomY,
        nvgRGBA(backTop[1], backTop[2], backTop[3], 255),
        nvgRGBA(backBot[1], backBot[2], backBot[3], 255)))
    nvgFill(ctx)

    -- 逐行圆角雪砖：行宽按椭圆轮廓在行顶处收窄（阶梯穹顶），行高自下而上渐变分层
    local rowF = { 0.00, 0.160, 0.325, 0.490, 0.650, 0.805, 0.945 }
    local gap = 0.036 * ppu
    local brickTarget = 0.92 * ppu
    local function RowHalfWidth(f)
        local s = 1 - f * f
        if s < 0.02 then s = 0.02 end
        return a * math.sqrt(s)
    end
    for r = 1, #rowF - 1 do
        local f0, f1 = rowF[r], rowF[r + 1]
        local yTop = bottomY - f1 * Hd
        local yBot = bottomY - f0 * Hd
        local rh = yBot - yTop
        local hw = RowHalfWidth(f1)
        local nb = math.floor((hw * 2) / brickTarget + 0.5)
        if nb < 1 then nb = 1 end
        local step = (hw * 2) / nb
        local bw = step - gap
        local bh = rh - gap * 0.72
        local by = yTop + gap * 0.36
        local br = math.min(bh * 0.32, 0.15 * ppu)
        -- 越靠下越偏蓝/粉，越靠上越白，让穹顶有由亮到暗的体积感
        local shade = 0.30 + 0.70 * f1
        local botR = math.floor(brickBot[1] + (246 - brickBot[1]) * shade * 0.75)
        local botG = math.floor(brickBot[2] + (250 - brickBot[2]) * shade * 0.75)
        local botB = math.floor(brickBot[3] + (255 - brickBot[3]) * shade * 0.75)
        for i = 0, nb - 1 do
            local bx = cx - hw + i * step + gap * 0.5
            -- 雪砖主体：上白下彩渐变
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, bx, by, bw, bh, br)
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, by, 0, by + bh,
                nvgRGBA(255, 255, 255, 255),
                nvgRGBA(botR, botG, botB, 255)))
            nvgFill(ctx)
            nvgStrokeWidth(ctx, 0.018 * ppu)
            nvgStrokeColor(ctx, nvgRGBA(brickEdge[1], brickEdge[2], brickEdge[3], 205))
            nvgStroke(ctx)
            -- 顶部高光
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, bx + bw * 0.10, by + bh * 0.10, bw * 0.80, bh * 0.30, bh * 0.15)
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, by + bh * 0.10, 0, by + bh * 0.40,
                nvgRGBA(255, 255, 255, 215), nvgRGBA(255, 255, 255, 0)))
            nvgFill(ctx)
        end
    end

    -- 顶部蓬松雪帽：贴穹顶最高处铺一排小雪团
    local domeTop = bottomY - Hd
    SoftEllipse(ctx, cx, domeTop + 0.055 * H, W * 0.24, 0.055 * H, 20, 52, 112, 62)
    local bumps = {
        { -0.150, 0.058, 0.050 }, { -0.080, 0.026, 0.058 }, { 0.000, 0.014, 0.062 },
        { 0.085, 0.028, 0.058 }, { 0.160, 0.062, 0.048 },
    }
    for _, b in ipairs(bumps) do
        local bx, by, br = cx + b[1] * W, domeTop + b[2] * W - 0.015 * ppu, b[3] * W
        nvgBeginPath(ctx)
        nvgCircle(ctx, bx, by, br)
        nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, by - br, 0, by + br,
            nvgRGBA(255, 255, 255, 255),
            nvgRGBA(blue and 222 or 250, blue and 238 or 224, blue and 255 or 230, 255)))
        nvgFill(ctx)
    end

    -- 顶部阵营小旗（随风轻摆，朝场地中央）
    local poleX = cx
    local poleBase = domeTop - 0.02 * W
    local poleTop = poleBase - 0.62 * ppu
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, poleX, poleBase + 0.035 * H)
    nvgLineTo(ctx, poleX, poleTop)
    nvgStrokeWidth(ctx, 0.032 * ppu)
    nvgStrokeColor(ctx, nvgRGBA(48, 68, 118, 255))
    nvgStroke(ctx)
    local wave = math.sin(View.time * 3.4 + camp * 1.9) * 0.05 * ppu
    local fl = 0.78 * ppu
    local fh = 0.44 * ppu
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, poleX, poleTop)
    nvgLineTo(ctx, poleX + dir * fl, poleTop + fh * 0.42 + wave)
    nvgLineTo(ctx, poleX, poleTop + fh * 0.88)
    nvgClosePath(ctx)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, poleX, poleTop, poleX + dir * fl, poleTop + fh,
        nvgRGBA(accentLight[1], accentLight[2], accentLight[3], 255),
        nvgRGBA(accent[1], accent[2], accent[3], 255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 0.024 * ppu)
    nvgStrokeColor(ctx, nvgRGBA(accentDark[1], accentDark[2], accentDark[3], 220))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, poleX + dir * fl * 0.32, poleTop + fh * 0.44 + wave * 0.4, fh * 0.15)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 240))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, poleX, poleTop, 0.062 * ppu)
    nvgFillColor(ctx, nvgRGBA(255, 220, 96, 255))
    nvgFill(ctx)

    -- 拱形门洞：阵营色糖果拱框 + 深蓝内壁 + 底部炉火暖光 + 门楣积雪 + 雪门槛
    local doorW = W * 0.195
    local doorH = H * 0.50
    local doorBottom = bottomY
    local doorTop = doorBottom - doorH
    local doorCX = cx + dir * 0.36 * ppu
    local doorLeft = doorCX - doorW * 0.5
    local rTop = doorW * 0.5
    local fpad = 0.072 * ppu
    local flick = 0.80 + 0.20 * math.sin(View.time * 6.4 + camp * 1.7)

    nvgBeginPath(ctx)
    nvgRoundedRectVarying(ctx, doorLeft - fpad, doorTop - fpad, doorW + fpad * 2, doorH + fpad,
        rTop + fpad, rTop + fpad, 0.05 * ppu, 0.05 * ppu)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, doorTop - fpad, 0, doorBottom,
        nvgRGBA(accentLight[1], accentLight[2], accentLight[3], 255),
        nvgRGBA(accent[1], accent[2], accent[3], 255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 0.020 * ppu)
    nvgStrokeColor(ctx, nvgRGBA(accentDark[1], accentDark[2], accentDark[3], 230))
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRectVarying(ctx, doorLeft, doorTop, doorW, doorH, rTop, rTop, 0.03 * ppu, 0.03 * ppu)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, doorTop, 0, doorBottom,
        nvgRGBA(12, 22, 56, 255), nvgRGBA(42, 30, 66, 255)))
    nvgFill(ctx)
    -- 门洞内壁暖光（拱形内叠一层下暖上透渐变 + 炉芯亮点，像屋里有炉火）
    local iw = doorW - 0.24 * ppu
    local ih = doorH * 0.58
    local ix = doorCX - iw * 0.5
    local iy = doorBottom - ih
    nvgBeginPath(ctx)
    nvgRoundedRectVarying(ctx, ix, iy, iw, ih, iw * 0.5, iw * 0.5, 0.02 * ppu, 0.02 * ppu)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, iy, 0, doorBottom,
        nvgRGBA(255, 132, 48, 0), nvgRGBA(255, 208, 116, math.floor(205 + 35 * flick))))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, doorCX, doorBottom - ih * 0.30, 0.115 * ppu * (0.9 + 0.15 * flick))
    nvgFillColor(ctx, nvgRGBA(255, 244, 196, 230))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRoundedRectVarying(ctx, doorLeft, doorTop, doorW, doorH, rTop, rTop, 0.03 * ppu, 0.03 * ppu)
    nvgStrokeWidth(ctx, 0.024 * ppu)
    nvgStrokeColor(ctx, nvgRGBA(24, 38, 84, 235))
    nvgStroke(ctx)

    -- 门楣积雪（小圆角雪条压在拱框顶）
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, doorLeft - fpad - 0.015 * ppu, doorTop - fpad - 0.055 * ppu,
        doorW + fpad * 2 + 0.03 * ppu, 0.135 * ppu, 0.0675 * ppu)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 252))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 0.018 * ppu)
    nvgStrokeColor(ctx, nvgRGBA(brickEdge[1], brickEdge[2], brickEdge[3], 190))
    nvgStroke(ctx)

    -- 门口雪门槛
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, doorLeft - 0.10 * ppu, doorBottom - 0.085 * ppu,
        doorW + 0.20 * ppu, 0.14 * ppu, 0.07 * ppu)
    nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, doorBottom - 0.085 * ppu, 0, doorBottom + 0.055 * ppu,
        nvgRGBA(255, 255, 255, 255), nvgRGBA(brickBot[1], brickBot[2], brickBot[3], 255)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 0.018 * ppu)
    nvgStrokeColor(ctx, nvgRGBA(brickEdge[1], brickEdge[2], brickEdge[3], 200))
    nvgStroke(ctx)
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

        -- 矢量平滑冰屋（不再用 60x31 像素贴图放大，整体画面保持平滑高清）
        DrawIgloo(ctx, sx, sy, View.ppu, b.camp, dir)

        -- 冰屋门洞暖光：像屋里生了火，轻微呼吸闪烁（蓝方门朝右，红方门朝左）
        -- 门洞中心在基地中心偏内 0.36、偏下 0.84 世界单位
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
        -- 背在身侧的帽子缩小一点，和角色像素并排时不抢角色轮廓
        local drawScale = carried and 0.68 or 1.0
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

        -- 加时金帽：金色光晕 + 环绕的小星点，一眼就能认出来
        if golden then
            local pulse = 0.75 + 0.25 * math.sin(View.time * 6.0)
            Glow(ctx, sx, sy, 1.15 * drawScale * View.ppu, 255, 206, 70, math.floor(110 * pulse))
            for i = 1, 5 do
                local a = View.time * 2.4 + i * (math.pi * 2 / 5)
                local rr = (0.62 + 0.08 * math.sin(View.time * 5 + i)) * drawScale * View.ppu
                local px, py = sx + math.cos(a) * rr, sy + math.sin(a) * rr
                local tw = 0.5 + 0.5 * math.sin(View.time * 9 + i * 1.9)
                Glow(ctx, px, py, 10 + tw * 8, 255, 242, 180, math.floor(90 + 140 * tw))
            end
        end

        -- 原工程帽子不染色（保持红色圣诞帽原样），只有加时赛的金帽染金色便于辨识
        local tint = golden and { 255, 215, 64, 255 } or nil

        SpriteCache.Draw(Settings.Textures.Hat, sx, drawY, View.ppu, {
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

--- 蓄力光环（画在角色贴图之前）：脚底蓄力环随进度扩张，满蓄力转金色
---@param ctx NVGContextWrapper
---@param sx number
---@param footY number
---@param ratio number
local function DrawChargeAura(ctx, sx, footY, ratio)
    local t = View.time
    local ppu = View.ppu
    local pulse = 0.5 + 0.5 * math.sin(t * (7.0 + 5.0 * ratio))
    local full = ratio >= 0.999
    local cr, cg, cb = 176, 220, 255
    if full then cr, cg, cb = 255, 224, 122 end

    local ringR = (0.50 + 0.34 * ratio + 0.035 * pulse) * ppu
    nvgBeginPath(ctx)
    nvgCircle(ctx, sx, footY, ringR)
    nvgStrokeWidth(ctx, full and 3.0 or 2.2)
    nvgStrokeColor(ctx, nvgRGBA(cr, cg, cb, math.floor(70 + 120 * ratio + 35 * pulse)))
    nvgStroke(ctx)
    if full then
        nvgBeginPath(ctx)
        nvgCircle(ctx, sx, footY, ringR * 1.18)
        nvgStrokeWidth(ctx, 1.4)
        nvgStrokeColor(ctx, nvgRGBA(255, 232, 160, math.floor(90 + 90 * pulse)))
        nvgStroke(ctx)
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

    -- 能量环：沿球体边缘的呼吸描边（冰蓝 → 满蓄力转亮金），让蓄力进度与球体轮廓更清楚
    local ballR = world * 0.5 * ppu
    local rr, rg, rb = 150, 214, 255
    if full then rr, rg, rb = 255, 226, 120 end
    nvgBeginPath(ctx)
    nvgCircle(ctx, ox, oy + bob, ballR * (1.06 + 0.03 * pulse))
    nvgStrokeWidth(ctx, full and 3.0 or 1.8)
    nvgStrokeColor(ctx, nvgRGBA(rr, rg, rb, math.floor(120 + 110 * ratio)))
    nvgStroke(ctx)
    if full then
        nvgBeginPath(ctx)
        nvgCircle(ctx, ox, oy + bob, ballR * (1.16 + 0.05 * pulse))
        nvgStrokeWidth(ctx, 1.6)
        nvgStrokeColor(ctx, nvgRGBA(255, 248, 220, math.floor(90 + 100 * pulse)))
        nvgStroke(ctx)
    end

    -- 环绕雪晶：4 颗沿椭圆轨道绕球旋转，蓄力越满转得越快、越亮
    local orbBase = (0.24 + 0.30 * ratio) * ppu
    for i = 1, 4 do
        local dir = (i % 2 == 0) and 1 or -1
        local ang = t * (3.6 + 5.6 * ratio) * dir + i * (math.pi * 2 / 4)
        local orb = orbBase + 0.06 * ppu * math.sin(t * 5.4 + i * 1.7)
        local px = ox + math.cos(ang) * orb
        local py = oy + bob + math.sin(ang) * orb * 0.78
        local tw = 0.5 + 0.5 * math.sin(t * 9.0 + i * 2.1)
        local sz = (0.038 + 0.030 * ratio) * ppu * (0.7 + 0.5 * tw)
        local sr, sg, sb, sa = 214, 238, 255, math.floor(90 + 110 * ratio)
        if full then sr, sg, sb = 255, 234, 150 end
        Glow(ctx, px, py, sz * 4.0, sr, sg, sb, math.floor(sa * 0.85))
        if i % 2 == 0 then
            -- 四角星芒
            nvgBeginPath(ctx)
            for k = 0, 7 do
                local aa = k * (math.pi / 4) + t * 1.6 + i
                local rr = (k % 2 == 0) and (sz * 2.1) or (sz * 0.55)
                local qx, qy = px + math.cos(aa) * rr, py + math.sin(aa) * rr
                if k == 0 then nvgMoveTo(ctx, qx, qy) else nvgLineTo(ctx, qx, qy) end
            end
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(sr, sg, sb, math.floor(150 + 100 * tw)))
            nvgFill(ctx)
        else
            nvgBeginPath(ctx)
            nvgCircle(ctx, px, py, sz)
            nvgFillColor(ctx, nvgRGBA(244, 251, 255, math.floor(170 + 85 * tw)))
            nvgFill(ctx)
        end
    end

    -- 螺旋吸入的雪雾：由外向内收拢到球心
    for i = 1, 3 do
        local phase = (t * (1.25 + 0.9 * ratio) + i / 3) % 1
        local inward = 1 - phase
        local ang = t * 2.4 + i * 2.0 + phase * 1.6
        local dist = (0.16 + 0.58 * inward) * ppu
        local px = ox + math.cos(ang) * dist
        local py = oy + bob + math.sin(ang) * dist * 0.8
        local a = math.floor(math.sin(phase * math.pi) * (100 + 100 * ratio))
        if a > 4 then
            nvgBeginPath(ctx)
            nvgCircle(ctx, px, py, (0.020 + 0.030 * inward) * ppu)
            nvgFillColor(ctx, nvgRGBA(232, 246, 255, a))
            nvgFill(ctx)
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

        -- 皮肤只影响本地玩家自己的贴图配色（在商店/选角装备，存本地 Profile）；
        -- 其他玩家与 AI 使用默认经典皮肤。
        local skinPath = nil
        if View.localPlayerId ~= 0 and playerId == View.localPlayerId then
            local skin = Settings.GetSkin(charId, Profile.GetEquippedSkinId(charId))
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
            })
        end

        -- 蓄力时手里的雪球 + 环绕雪晶 + 吸入雪雾（按下即出现，随蓄力长大转金）
        if charging then
            -- 角色贴图原生面朝左：向右走时水平镜像，手/雪球在朝向一侧的前方
            local ox = sx - Settings.ThrowPoint.x * facing * View.ppu
            local oy = sy - Settings.ThrowPoint.y * View.ppu
            DrawChargeBall(ctx, ox, oy, chargeRatio)
        end

        -- 阵营色环（脚下一圈），区分敌我
        local c = Settings.CampColor[camp] or Settings.CampColor[3]
        local r = Settings.PlayerBody.Width * 0.5 * View.ppu
        local isMe = View.localPlayerId ~= 0 and playerId == View.localPlayerId
        nvgBeginPath(ctx)
        nvgCircle(ctx, sx, footY, r * (isMe and 1.15 or 0.9))
        nvgStrokeWidth(ctx, isMe and 5 or 3)
        nvgStrokeColor(ctx, nvgRGBA(
            math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255),
            isMe and 255 or 220))
        nvgStroke(ctx)

        -- 自己脚下再加一圈呼吸的金色光环，人群里一眼找到自己
        if isMe then
            local pr = 0.5 + 0.5 * math.sin(View.time * 5)
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, footY, r * (1.34 + 0.10 * pr))
            nvgStrokeWidth(ctx, 2)
            nvgStrokeColor(ctx, nvgRGBA(255, 236, 130, math.floor(55 + 120 * pr)))
            nvgStroke(ctx)
        end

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

            -- 蓄力满：头顶冒个金色小光点提示「可以扔了」
            if ratio >= 0.999 then
                local tw = 0.5 + 0.5 * math.sin(View.time * 10)
                Glow(ctx, sx, by - 12, 18 + tw * 8, 255, 226, 110, math.floor(150 + 90 * tw))
            end
        end

        -- 眩晕：头顶绕三颗小星星
        if stunned then
            local orbitY = headY - 18
            for i = 1, 3 do
                local a = View.time * 4.2 + i * (math.pi * 2 / 3)
                local px = sx + math.cos(a) * 22
                local py = orbitY + math.sin(a) * 6
                Glow(ctx, px, py, 9, 255, 220, 90, 120)
                nvgBeginPath(ctx)
                nvgCircle(ctx, px, py, 3.2)
                nvgFillColor(ctx, nvgRGBA(255, 232, 120, 255))
                nvgFill(ctx)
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

        -- 拖尾：按 0.024s 采样最近 0.30 秒的位置，旧点越小越淡，并带冷白光晕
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
                local rr = tr[i].size * 0.46 * (0.30 + 0.58 * k)
                if i % 2 == 0 then
                    Glow(ctx, tr[i].x, tr[i].y, rr * 2.8, 196, 230, 255, math.floor(46 * k * k))
                end
                nvgBeginPath(ctx)
                nvgCircle(ctx, tr[i].x, tr[i].y, rr)
                nvgFillColor(ctx, nvgRGBA(236, 247, 255, math.floor(120 * k * k)))
                nvgFill(ctx)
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
    local ctx = View.ctx
    local ppu = View.ppu
    for _, pt in ipairs(View.particles) do
        local k = pt.t / pt.life
        local alpha = math.floor(255 * (1 - k * k))
        if alpha > 0 then
            local sx = View.ToScreenX(pt.x)
            local sy = View.ToScreenY(pt.y)
            local sizePx = pt.size * ppu * (1 - k * 0.35)
            if sizePx < 0.4 then sizePx = 0.4 end
            local c = pt.color
            local shape = pt.shape or "dot"
            if pt.glow or shape == "star" then
                Glow(ctx, sx, sy, sizePx * 3.4, c[1], c[2], c[3], math.floor(alpha * 0.55))
            end
            if shape == "flake" then
                -- 六角雪晶：三条交叉细线
                local rot = pt.rot or 0
                nvgBeginPath(ctx)
                for a = 0, 2 do
                    local ang = rot + a * (math.pi / 3)
                    local dx, dy = math.cos(ang) * sizePx * 1.35, math.sin(ang) * sizePx * 1.35
                    nvgMoveTo(ctx, sx - dx, sy - dy)
                    nvgLineTo(ctx, sx + dx, sy + dy)
                end
                nvgStrokeWidth(ctx, math.max(1.0, sizePx * 0.34))
                nvgStrokeColor(ctx, nvgRGBA(c[1], c[2], c[3], alpha))
                nvgStroke(ctx)
            elseif shape == "chunk" then
                -- 小雪块：旋转的圆角小方块
                nvgSave(ctx)
                nvgTranslate(ctx, sx, sy)
                nvgRotate(ctx, pt.rot or 0)
                nvgBeginPath(ctx)
                nvgRoundedRect(ctx, -sizePx * 1.15, -sizePx * 0.78, sizePx * 2.3, sizePx * 1.56, sizePx * 0.55)
                nvgFillColor(ctx, nvgRGBA(c[1], c[2], c[3], alpha))
                nvgFill(ctx)
                -- 高光面
                nvgBeginPath(ctx)
                nvgRoundedRect(ctx, -sizePx * 0.85, -sizePx * 0.58, sizePx * 1.1, sizePx * 0.55, sizePx * 0.25)
                nvgFillColor(ctx, nvgRGBA(255, 255, 255, math.floor(alpha * 0.55)))
                nvgFill(ctx)
                nvgRestore(ctx)
            elseif shape == "star" then
                -- 四角星芒（闪亮冰晶）
                nvgBeginPath(ctx)
                for i = 0, 7 do
                    local aa = (pt.rot or 0) + i * (math.pi / 4)
                    local rr = (i % 2 == 0) and (sizePx * 2.1) or (sizePx * 0.55)
                    local qx, qy = sx + math.cos(aa) * rr, sy + math.sin(aa) * rr
                    if i == 0 then nvgMoveTo(ctx, qx, qy) else nvgLineTo(ctx, qx, qy) end
                end
                nvgClosePath(ctx)
                nvgFillColor(ctx, nvgRGBA(c[1], c[2], c[3], alpha))
                nvgFill(ctx)
                nvgBeginPath(ctx)
                nvgCircle(ctx, sx, sy, sizePx * 0.55)
                nvgFillColor(ctx, nvgRGBA(255, 255, 255, alpha))
                nvgFill(ctx)
            else
                -- 圆点雪粒：带一点柔光更蓬松
                nvgBeginPath(ctx)
                nvgCircle(ctx, sx, sy, sizePx)
                nvgFillColor(ctx, nvgRGBA(c[1], c[2], c[3], alpha))
                nvgFill(ctx)
            end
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