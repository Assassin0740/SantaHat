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
    View.ballTrail = {}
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

--- 低分辨率世界画布里 1 个「1080p 屏幕像素」对应的低分辨率像素数（360p 下约为 1/3）。
--- 世界层的固定像素常量（线宽、光晕半径等）都乘上它，放大到全屏后大小才与原来一致。
local function PxScale()
    return (View.screenH or 1080) / 1080
end

--- 记录一个向外扩散的冲击环（世界坐标）
---@param x number
---@param y number
---@param color table {r,g,b} 0-255
---@param r0 number 起始半径（世界单位）
---@param r1 number 结束半径（世界单位）
---@param life number 秒
---@param alpha? number
function View.AddRing(x, y, color, r0, r1, life, alpha)
    table.insert(View.rings, {
        x = x, y = y, color = color, r0 = r0, r1 = r1,
        life = life, t = 0, alpha = alpha or 200,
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
        View.shake = Settings.Hit.ShakeAmplitude * (0.7 + 0.6 * power)
        View.shakeTime = Settings.Hit.ShakeDuration
        View.flash = 0.25 + 0.2 * power
        -- 雪花爆散：蓄力越满炸得越开
        View.Burst(ev.x, ev.y + 0.4, math.floor(14 + power * 16), {
            speed = 4.5 + power * 4.5,
            up = 2.6 + power * 1.8,
            size = 0.11 + power * 0.06,
            life = 0.62,
        })
        View.AddRing(ev.x, ev.y + 0.3, { 255, 255, 255 }, 0.25, 1.4 + power * 0.7, 0.32, 180)
        local text = ev.dropped and ev.dropped > 0
            and ("-" .. tostring(ev.dropped) .. " 顶帽子") or "命中!"
        View.AddFloater(ev.x, ev.y + 2.0, text,
            ev.dropped and ev.dropped > 0 and { 255, 199, 64 } or { 255, 242, 217 }, 44)
    elseif name == "HitGround" then
        View.shake = 0.06
        View.shakeTime = 0.08
        View.Burst(ev.x, ev.y, 8, { speed = 2.4, up = 1.6, size = 0.09, life = 0.45 })
    elseif name == "Score" then
        local base = World.GetBase(ev.camp)
        if base then
            local c = Settings.CampColor[ev.camp]
            local col = { math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255) }
            View.AddFloater(base.cx, base.cy + 2.0, "+" .. tostring(ev.delta) .. " 入库", col, 42)
            View.Burst(base.cx, base.cy, 10 + ev.delta * 4, {
                speed = 4.0, up = 4.2, size = 0.1, life = 0.7, color = col,
            })
            View.AddRing(base.cx, base.cy, col, 0.5, 2.6, 0.55, 200)
        end
    elseif name == "Boing" then
        View.Burst(ev.x, ev.y + 0.4, 8, { speed = 2.6, up = 3.6, size = 0.08, life = 0.45 })
        View.AddRing(ev.x, ev.y + 0.5, { 255, 204, 92 }, 0.35, 1.6, 0.36, 210)
    elseif name == "Throw" then
        -- 出手瞬间的小雪花
        if ev.x ~= nil then
            View.Burst(ev.x, ev.y, 5, { speed = 1.8, up = 1.0, size = 0.07, life = 0.3 })
        end
    elseif name == "Pick" then
        -- 捡起帽子：头顶冒一点亮晶晶；本地玩家再给个 +1 飘字
        if ev.x ~= nil then
            View.Burst(ev.x, ev.y + 0.7, 5, {
                speed = 1.6, up = 1.8, size = 0.06, life = 0.38, color = { 255, 236, 170 },
            })
            if View.localPlayerId ~= 0 and ev.playerId == View.localPlayerId then
                View.AddFloater(ev.x, ev.y + 1.8, "+1 帽子", { 255, 236, 170 }, 28)
            end
        end
    elseif name == "Jump" then
        -- 起跳：脚下踢起一小撮雪
        if ev.x ~= nil then
            View.Burst(ev.x, ev.y - 0.9, 4, {
                speed = 1.4, up = 0.5, size = 0.07, life = 0.32, color = { 235, 245, 255 },
            })
        end
    elseif name == "Deposit" then
        if ev.x ~= nil then
            View.Burst(ev.x, ev.y + 0.3, 6, {
                speed = 2.0, up = 2.0, size = 0.07, life = 0.4, color = { 255, 222, 130 },
            })
        end
    end
end

--- 雪花爆散
---@param wx number
---@param wy number
---@param count integer
---@param opts? table { speed, up, size, life, color }
function View.Burst(wx, wy, count, opts)
    opts = opts or {}
    local speed = opts.speed or 5.0
    for _ = 1, count do
        local a = Util.Random(0, math.pi * 2)
        local s = speed * (0.35 + 0.65 * Util.Random())
        table.insert(View.particles, {
            x = wx, y = wy,
            vx = math.cos(a) * s,
            vy = math.sin(a) * s + (opts.up or 2.0),
            size = (opts.size or 0.12) * (0.6 + 0.8 * Util.Random()),
            color = opts.color or { 255, 255, 255 },
            t = 0,
            life = (opts.life or 0.6) * (0.7 + 0.6 * Util.Random()),
        })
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

    -- 冲击环
    for i = #View.rings, 1, -1 do
        local ring = View.rings[i]
        ring.t = ring.t + dt
        if ring.t >= ring.life then table.remove(View.rings, i) end
    end

    -- 清掉已经消失的雪球拖尾
    for k, tr in pairs(View.ballTrail) do
        if #tr == 0 or (View.time - tr[#tr].t) > 0.4 then
            View.ballTrail[k] = nil
        end
    end

    for i = #View.floaters, 1, -1 do
        local f = View.floaters[i]
        f.t = f.t + dt
        if f.t >= f.life then table.remove(View.floaters, i) end
    end

    for i = #View.particles, 1, -1 do
        local pt = View.particles[i]
        pt.t = pt.t + dt
        if pt.t >= pt.life then
            table.remove(View.particles, i)
        else
            pt.vy = pt.vy - 14.0 * dt
            pt.x = pt.x + pt.vx * dt
            pt.y = pt.y + pt.vy * dt
        end
    end
end

--- 世界层（画进像素摄像机的低分辨率纹理）：背景、场地、角色、特效
---@param ents table
function View.Draw(ents)
    local ctx = View.ctx
    if ctx == nil then return end

    -- 像素对齐：本帧把相机吸附到低分辨率像素网格，避免地面/背景边缘亚像素抖动
    local camX0, camY0 = View.cameraX, View.cameraY
    View.cameraX = math.floor(camX0 * View.ppu + 0.5) / View.ppu
    View.cameraY = math.floor(camY0 * View.ppu + 0.5) / View.ppu

    -- 震屏偏移（同样吸附到整像素）
    local ox, oy = 0, 0
    if View.shake > 0 then
        ox = math.floor((Util.Random() * 2 - 1) * View.shake * View.ppu + 0.5)
        oy = math.floor((Util.Random() * 2 - 1) * View.shake * View.ppu + 0.5)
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
    View.DrawRings()
    View.DrawParticles()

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

    View.cameraX, View.cameraY = camX0, camY0
end

--- 全分辨率叠加层（在像素摄像机放大之后绘制，不进低分辨率纹理）：
--- 浮字、头顶标注、蓄力条、目标引导——文字保持清晰
---@param ents table
function View.DrawOverlay(ents)
    local ctx = View.ctx
    if ctx == nil then return end
    View.DrawFloaters()
    View.DrawPlayerLabels(ents)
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

--- 氛围飘雪：低分辨率画布上的像素雪点（近景柔光 + 远景小点），带轻微视差与横向摇摆
function View.DrawSnowfall()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    if ctx == nil or w == nil or View.flakes == nil then return end
    local ps = PxScale()
    local span = w + 120 * ps
    local camShift = View.cameraX * View.ppu
    for _, f in ipairs(View.flakes) do
        local x = (f.u * span + math.sin(View.time * f.freq + f.phase) * f.sway * w
            - camShift * 0.14 * f.depth) % span
        if x < 0 then x = x + span end
        x = math.floor(x - 60 * ps)
        local y = math.floor(f.v * (h + 40 * ps) - 20 * ps)
        -- 轻微闪烁，避免所有雪片一个亮度
        local tw = 0.80 + 0.20 * math.sin(View.time * f.freq * 1.7 + f.phase)
        local a = math.floor(f.alpha * tw)
        local r = math.max(0.5, f.size * ps * 0.5)
        if f.depth >= 0.99 then
            -- 近景大雪片：柔光边缘 + 亮芯
            Glow(ctx, x, y, r * 5.6, 214, 232, 255, math.floor(a * 0.32))
            nvgBeginPath(ctx)
            nvgCircle(ctx, x, y, r)
            nvgFillColor(ctx, nvgRGBA(252, 254, 255, a))
            nvgFill(ctx)
        elseif f.depth >= 0.7 then
            Glow(ctx, x, y, r * 4.0, 214, 232, 255, math.floor(a * 0.20))
            nvgBeginPath(ctx)
            nvgCircle(ctx, x, y, r)
            nvgFillColor(ctx, nvgRGBA(240, 247, 255, a))
            nvgFill(ctx)
        else
            -- 远景小雪粒：单像素点
            nvgBeginPath(ctx)
            nvgRect(ctx, x, y, 1, 1)
            nvgFillColor(ctx, nvgRGBA(226, 238, 254, math.floor(a * 0.85)))
            nvgFill(ctx)
        end
    end
end

--- 冲击环（世界坐标 → 屏幕）
function View.DrawRings()
    local ctx = View.ctx
    local ps = PxScale()
    for _, ring in ipairs(View.rings) do
        local t = ring.t / ring.life
        local ease = 1 - (1 - t) * (1 - t)
        local rr = (ring.r0 + (ring.r1 - ring.r0) * ease) * View.ppu
        local alpha = math.floor(ring.alpha * (1 - t) * (1 - t))
        if alpha > 0 then
            nvgBeginPath(ctx)
            nvgCircle(ctx, View.ToScreenX(ring.x), View.ToScreenY(ring.y), rr)
            nvgStrokeWidth(ctx, math.max(1, 5 * (1 - t) * ps))
            nvgStrokeColor(ctx, nvgRGBA(ring.color[1], ring.color[2], ring.color[3], alpha))
            nvgStroke(ctx)
        end
    end
end

--- 像素雪堆：在低分辨率像素网格上堆出对称阶梯状小丘（只追加矩形，由调用方统一填充）
---@param ctx NVGContextWrapper
---@param cx integer 中心列（低分辨率像素）
---@param baseY integer 基线行（像素）
---@param halfW integer 半底宽（像素）
---@param height integer 高度（像素）
local function AddMoundRects(ctx, cx, baseY, halfW, height)
    for row = 0, height - 1 do
        local hw = math.max(1, math.floor(halfW * (row + 1) / height + 0.5))
        nvgRect(ctx, cx - hw, baseY - height + row, hw * 2, 1)
    end
end

--- 整像素矩形填充（像素风平涂）
---@param ctx NVGContextWrapper
local function FillRect(ctx, x, y, w, h, r, g, b, a)
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, w, h)
    nvgFillColor(ctx, nvgRGBA(r, g, b, a or 255))
    nvgFill(ctx)
end

--- 像素圆环：用整像素横条拼出无抗锯齿的阶梯圆环（低分辨率世界画布上再整数放大）
---@param ctx NVGContextWrapper
---@param cx number 中心 x（低分辨率像素）
---@param cy number 中心 y（低分辨率像素）
---@param radius number 外半径（像素）
---@param thickness number 环宽（像素）
---@param r number
---@param g number
---@param b number
---@param a number 0-255
local function DrawPixelRing(ctx, cx, cy, radius, thickness, r, g, b, a)
    if radius <= 0 or thickness <= 0 or a <= 0 then return end
    local icx = math.floor(cx + 0.5)
    local icy = math.floor(cy + 0.5)
    local ri = math.max(0, radius - thickness)
    local rows = math.ceil(radius)
    nvgBeginPath(ctx)
    for dy = -rows, rows - 1 do
        local yo = dy + 0.5
        local out2 = radius * radius - yo * yo
        if out2 > 0 then
            local no = math.floor(math.sqrt(out2) + 0.5)
            if no > 0 then
                local in2 = ri * ri - yo * yo
                local ni = in2 > 0 and math.floor(math.sqrt(in2) + 0.5) or 0
                if ni > no then ni = no end
                if no > ni then
                    local y = icy + dy
                    nvgRect(ctx, icx - no, y, no - ni, 1)
                    nvgRect(ctx, icx + ni, y, no - ni, 1)
                end
            end
        end
    end
    nvgFillColor(ctx, nvgRGBA(r, g, b, a))
    nvgFill(ctx)
end

function View.DrawBackground()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH

    -- 兜底冬夜天空渐变（背景贴图未就绪时露出）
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

    -- 冬夜全景背景：已预先烘焙成 738x415 的低分辨率像素画（来自 Asset Store 免费包改色拼接），
    -- 画到低分辨率世界画布上正好 1:1 采样，放大后是均匀的像素块；带极轻微视差。
    -- 把贴图左上角吸附到整像素再画：奇数高度 415 若按中心取整会偏移半个像素，
    -- 最近邻采样下会出现行重复/丢失。
    local b = Settings.Level.Backdrop
    local px = b.parallax or 0
    local wx = View.cameraX * (1 - px)
    local bw, bh = b.w * View.ppu, b.h * View.ppu
    local x0 = math.floor(View.ToScreenX(wx) - bw * 0.5 + 0.5)
    local y0 = math.floor(View.ToScreenY(b.y) - bh * 0.5 + 0.5)
    SpriteCache.Draw(Settings.Textures.BackdropWinter,
        x0 + bw * 0.5, y0 + bh * 0.5, View.ppu)
end

function View.DrawLevel()
    local L = Settings.Level
    local ctx = View.ctx
    local ppu = View.ppu

    -- ---------------- 地面：像素风雪堤 ----------------
    local gx0 = math.floor(View.ToScreenX(L.Ground.x - L.Ground.w * 0.5) + 0.5)
    local gx1 = math.floor(View.ToScreenX(L.Ground.x + L.Ground.w * 0.5) + 0.5)
    local gw = gx1 - gx0
    local gTop = math.floor(View.ToScreenY(L.Ground.y + L.Ground.h * 0.5) + 0.5)
    local gh = math.max(10, math.floor(L.Ground.h * ppu + 0.5))
    local gBot = gTop + gh

    -- 雪堤底下的冷色投影（平涂）
    FillRect(ctx, gx0, gBot, gw, 3, 16, 40, 82, 110)

    -- 横向色带：顶部积雪 → 雪面 → 冰蓝 → 阴影 → 底边，全部整像素
    -- 颜色比远景雪原更亮更饱和，白色雪堤才压得住背景
    local b1 = math.max(2, math.floor(gh * 0.24 + 0.5))
    local b2 = math.max(2, math.floor(gh * 0.20 + 0.5))
    local b3 = math.max(2, math.floor(gh * 0.20 + 0.5))
    local b4 = math.max(2, math.floor(gh * 0.22 + 0.5))
    local b5 = math.max(2, gh - b1 - b2 - b3 - b4 - 2)
    FillRect(ctx, gx0, gTop, gw, b1, 255, 255, 255)
    FillRect(ctx, gx0, gTop + b1, gw, b2, 226, 241, 255)
    FillRect(ctx, gx0, gTop + b1 + b2, gw, b3, 184, 213, 244)
    FillRect(ctx, gx0, gTop + b1 + b2 + b3, gw, b4, 136, 175, 224)
    FillRect(ctx, gx0, gTop + b1 + b2 + b3 + b4, gw, b5, 96, 134, 190)
    FillRect(ctx, gx0, gTop + b1 + b2 + b3 + b4 + b5, gw, 2, 62, 94, 146)

    -- 顶部像素雪堆：一连串阶梯形小丘（堆在雪面之上 1~3 像素）
    nvgBeginPath(ctx)
    do
        local x = gx0 + 3
        local i = 0
        while x < gx1 - 12 do
            i = i + 1
            local r1 = 0.5 + 0.5 * math.sin(i * 12.9898 + 1.7)
            local r2 = 0.5 + 0.5 * math.sin(i * 4.133 + 2.9)
            local r3 = 0.5 + 0.5 * math.sin(i * 7.77 + 0.6)
            local halfW = 2 + math.floor(r1 * 4)
            local h = 1 + math.floor(r2 * 3.2)
            AddMoundRects(ctx, math.floor(x + halfW), gTop + 1, halfW, h)
            x = x + halfW * 2 + 1 + math.floor(r3 * r3 * 14)
        end
    end
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgFill(ctx)

    -- 雪面上的几点反光
    nvgBeginPath(ctx)
    do
        local i = 0
        local x = gx0 + 7
        while x < gx1 - 7 do
            i = i + 1
            local r = 0.5 + 0.5 * math.sin(i * 9.71 + 0.4)
            if r > 0.62 then
                nvgRect(ctx, x, gTop + b1 + math.floor(r * 4), 1, 1)
            end
            x = x + 11 + math.floor(r * 14)
        end
    end
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 200))
    nvgFill(ctx)

    -- ---------------- 平台：雪顶像素雪台 + 底部冰棱 ----------------
    for _, p in ipairs(L.Platforms) do
        local pcx = math.floor(View.ToScreenX(p.x) + 0.5)
        local pw = math.floor(p.spriteW * ppu + 0.5)
        local pxL = pcx - math.floor(pw * 0.5)
        local pTop = math.floor(View.ToScreenY(p.y + p.h * 0.5) + 0.5)
        local ph = math.max(12, math.floor(0.50 * ppu + 0.5))
        local pBot = pTop + ph

        -- 平台投影
        FillRect(ctx, pxL + 4, pBot, pw - 8, 2, 16, 40, 82, 96)

        -- 冰棱：挂在平台底部，上宽下窄的阶梯形
        nvgBeginPath(ctx)
        do
            local n = math.max(3, math.floor(pw / 20))
            for i = 1, n do
                local u = (i - 0.5) / n
                local ix = pxL + math.floor(pw * u) + math.floor(math.sin(i * 5.3 + p.x) * 3)
                local il = 4 + math.floor((0.5 + 0.5 * math.sin(i * 3.7 + p.x * 2)) * 5.2)
                for row = 0, il - 1 do
                    local w = (row < il * 0.5) and 3 or 1
                    nvgRect(ctx, ix - (w - 1) * 0.5, pBot - 1 + row, w, 1)
                end
            end
        end
        nvgFillColor(ctx, nvgRGBA(176, 212, 246, 235))
        nvgFill(ctx)

        -- 雪台本体：阶梯圆角 + 横向色带
        local c1 = math.max(3, math.floor(ph * 0.26 + 0.5))
        local c2 = math.max(3, math.floor(ph * 0.28 + 0.5))
        local c3 = math.max(2, ph - c1 - c2 - 2)

        nvgBeginPath(ctx)
        nvgRect(ctx, pxL + 2, pTop, pw - 4, 1)
        nvgRect(ctx, pxL + 1, pTop + 1, pw - 2, 1)
        if c1 > 2 then nvgRect(ctx, pxL, pTop + 2, pw, c1 - 2) end
        nvgFillColor(ctx, nvgRGBA(250, 253, 255, 255))
        nvgFill(ctx)

        FillRect(ctx, pxL, pTop + c1, pw, c2, 222, 238, 252)
        FillRect(ctx, pxL, pTop + c1 + c2, pw, c3, 172, 204, 240)
        FillRect(ctx, pxL + 1, pTop + ph - 2, pw - 2, 1, 128, 168, 220)
        FillRect(ctx, pxL + 2, pTop + ph - 1, pw - 4, 1, 96, 134, 190)

        -- 平台顶上的像素雪堆
        nvgBeginPath(ctx)
        do
            local x = pxL + 4
            local i = 0
            while x < pxL + pw - 8 do
                i = i + 1
                local r1 = 0.5 + 0.5 * math.sin(i * 11.7 + p.x * 3.1)
                local r2 = 0.5 + 0.5 * math.sin(i * 5.91 + p.x)
                local halfW = 2 + math.floor(r1 * 3)
                local h = 1 + math.floor(r2 * 3.2)
                AddMoundRects(ctx, math.floor(x + halfW), pTop + 2, halfW, h)
                x = x + halfW * 2 + 2 + math.floor(r1 * r1 * 12)
            end
        end
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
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
    local ps = PxScale()
    for _, pad in ipairs(World.jumpPads) do
        local sx = math.floor(View.ToScreenX(pad.x) + 0.5)
        local sy = math.floor(View.ToScreenY(pad.y) + 0.5)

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
        local baseH = math.max(1, math.floor(6 * ps + 0.5))
        local boardH = math.max(2, math.floor(10 * ps + 0.5))

        -- 顶板暖光：待机时轻微呼吸，弹起瞬间爆亮
        Glow(ctx, sx, sy - h, w * 0.66, 255, 194, 90,
            math.floor(22 + 10 * math.sin(View.time * 4) + hot * 120))

        -- 底座
        nvgBeginPath(ctx)
        nvgRect(ctx, sx - w * 0.5, sy - baseH, w, baseH)
        nvgFillColor(ctx, nvgRGBA(61, 71, 92, 255))
        nvgFill(ctx)

        -- 弹簧
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, sx, sy - baseH)
        nvgLineTo(ctx, sx, sy - h + boardH)
        nvgStrokeWidth(ctx, math.max(1, 5 * ps))
        nvgStrokeColor(ctx, nvgRGBA(209, 219, 235, 255))
        nvgStroke(ctx)

        -- 顶板
        nvgBeginPath(ctx)
        nvgRoundedRect(ctx, sx - w * 0.5, sy - h, w, boardH, math.max(1, 3 * ps))
        nvgFillColor(ctx, nvgRGBA(255, 184, 56, 255))
        nvgFill(ctx)
    end
end

---@param ents table
function View.DrawBases(ents)
    local ctx = View.ctx
    for _, b in ipairs(World.bases) do
        local path = b.camp == Settings.Camp.Blue
            and Settings.Textures.BlueBase or Settings.Textures.RedBase
        local sx = math.floor(View.ToScreenX(b.data.x) + 0.5)
        local sy = math.floor(View.ToScreenY(b.data.y) + 0.5)

        -- 冰屋脚下的冷色投影
        SoftEllipse(ctx, sx, View.ToScreenY(World.GroundTop() + 0.02),
            3.0 * View.ppu, 0.22 * View.ppu, 12, 30, 64, 95)

        SpriteCache.Draw(path, sx, sy, View.ppu)

        -- 冰屋门洞暖光：像屋里生了火，轻微呼吸闪烁（蓝方门朝右，红方门朝左）
        -- 60x31 基地贴图按 4 倍像素绘制，门洞中心在贴图中心偏内 4 源像素、偏下 9.5 源像素：
        -- 世界偏移 x = ±4*4/45 ≈ ±0.36，y = -9.5*4/45 ≈ -0.84（原 0.78/0.30 会偏到门框外沿）。
        local dir = b.camp == Settings.Camp.Blue and 1 or -1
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
    local ps = PxScale()
    -- 帽子视觉按 1 倍整数像素绘制（38/45 世界单位 ≈ 物理圆直径 2*0.42，差 0.1px），
    -- 仍按半径差计算微调像素（当前为 0），让帽底贴地/贴帽堆底
    local drop = math.floor(
        (Settings.HatBody.ColliderHalf - Settings.HatBody.Size * 0.5) * View.ppu + 0.5)
    for _, n in ipairs(ents.hats) do
        local pos = n.position2D
        local sx = math.floor(View.ToScreenX(pos.x) + 0.5)
        local sy = math.floor(View.ToScreenY(pos.y) + 0.5) + drop
        local camp = GetNum(n, Settings.VARS.HatCamp, Settings.Camp.Middle)
        local golden = GetBool(n, Settings.VARS.Golden, false)
        local carried = GetBool(n, Settings.VARS.Carried, false)

        -- 掉在雪地上的散帽：脚下一点软阴影，帽子不再像浮在空中
        if not carried and camp == Settings.Camp.Middle then
            SoftEllipse(ctx, sx, sy + 0.30 * View.ppu, 0.40 * View.ppu, 0.10 * View.ppu,
                12, 30, 64, 78)
        end

        -- 加时金帽：金色光晕 + 环绕的小星点，一眼就能认出来
        if golden then
            local pulse = 0.75 + 0.25 * math.sin(View.time * 6.0)
            Glow(ctx, sx, sy, 1.15 * View.ppu, 255, 206, 70, math.floor(110 * pulse))
            for i = 1, 5 do
                local a = View.time * 2.4 + i * (math.pi * 2 / 5)
                local rr = (0.62 + 0.08 * math.sin(View.time * 5 + i)) * View.ppu
                local px, py = sx + math.cos(a) * rr, sy + math.sin(a) * rr
                local tw = 0.5 + 0.5 * math.sin(View.time * 9 + i * 1.9)
                Glow(ctx, px, py, (10 + tw * 8) * ps, 255, 242, 180, math.floor(90 + 140 * tw))
            end
        end

        -- 原工程帽子不染色（保持红色圣诞帽原样），只有加时赛的金帽染金色便于辨识
        local tint = golden and { 255, 215, 64, 255 } or nil

        SpriteCache.Draw(Settings.Textures.Hat, sx, sy, View.ppu, {
            tint = tint,
            alpha = carried and 0.95 or 1.0,
        })
    end
end

--- 角色本体与落地表现（世界层，低分辨率像素画布）
---@param ents table
function View.DrawPlayers(ents)
    local ctx = View.ctx
    local ps = PxScale()

    for _, n in ipairs(ents.players) do
        local pos = n.position2D
        local sx = math.floor(View.ToScreenX(pos.x) + 0.5)
        local sy = math.floor(View.ToScreenY(pos.y) + 0.5)

        local charId = GetStr(n, Settings.VARS.CharId, "lazi")
        local facing = GetNum(n, Settings.VARS.Facing, 1)
        local stunned = GetBool(n, Settings.VARS.Stunned, false)
        local anim = GetStr(n, "Anim", "Idle")
        local camp = GetNum(n, Settings.VARS.Camp, 1)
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

        -- 脚下软阴影：落地时更实，腾空时更淡
        SoftEllipse(ctx, sx, footY + 2 * ps,
            (grounded and 0.66 or 0.46) * View.ppu, 0.13 * View.ppu,
            10, 26, 58, grounded and 110 or 55)

        -- 蓄力光晕：手里雪球越滚越大，光越亮
        if charging then
            local ratio = GetNum(n, Settings.VARS.Charge, 0)
            -- 角色贴图原生面朝左：向右走时水平镜像，手/雪球在朝向一侧的前方
            local ox = sx - Settings.ThrowPoint.x * facing * View.ppu
            local oy = sy - Settings.ThrowPoint.y * View.ppu
            Glow(ctx, ox, oy, (0.55 + 0.45 * ratio) * View.ppu, 214, 238, 255,
                math.floor(36 + 92 * ratio))
        end

        if not blinkSkip then
            SpriteCache.DrawCharacterFrame(charId, frameIndex, sx, sy, View.ppu, {
                flipX = facing > 0,  -- 贴图原生面朝左，facing>0 时镜像成面朝右
                tint = tint,
                skinPath = skinPath,
            })
        end

        -- 阵营色环（脚下一圈），区分敌我：整像素阶梯像素环，与角色像素块统一、无抗锯齿
        local c = Settings.CampColor[camp] or Settings.CampColor[3]
        local cr = math.floor(c[1] * 255)
        local cg = math.floor(c[2] * 255)
        local cb = math.floor(c[3] * 255)
        local r = Settings.PlayerBody.Width * 0.5 * View.ppu
        local isMe = View.localPlayerId ~= 0 and playerId == View.localPlayerId
        DrawPixelRing(ctx, sx, footY, r * (isMe and 1.15 or 0.9), 2,
            cr, cg, cb, isMe and 255 or 220)

        -- 自己脚下再加一圈呼吸的金色像素光环，人群里一眼找到自己
        if isMe then
            local pr = 0.5 + 0.5 * math.sin(View.time * 5)
            DrawPixelRing(ctx, sx, footY, r * (1.34 + 0.10 * pr), 1,
                255, 236, 130, math.floor(55 + 120 * pr))
        end

        -- 眩晕：头顶绕三颗小星星
        if stunned then
            local headY = sy - Settings.CharacterSheet.WorldSize * 0.5 * View.ppu - 10 * ps
            local orbitY = headY - 18 * ps
            for i = 1, 3 do
                local a = View.time * 4.2 + i * (math.pi * 2 / 3)
                local px = sx + math.cos(a) * 22 * ps
                local py = orbitY + math.sin(a) * 6 * ps
                Glow(ctx, px, py, 9 * ps, 255, 220, 90, 120)
                nvgBeginPath(ctx)
                nvgCircle(ctx, px, py, math.max(1, 3.2 * ps))
                nvgFillColor(ctx, nvgRGBA(255, 232, 120, 255))
                nvgFill(ctx)
            end
        end
    end
end

--- 角色头顶标注（「你」/ AI / 箭头）与蓄力条 —— 全分辨率叠加层，文字不经过像素摄像机
---@param ents table
function View.DrawPlayerLabels(ents)
    local ctx = View.ctx
    if ctx == nil then return end
    local sheet = Settings.CharacterSheet

    for _, n in ipairs(ents.players) do
        local pos = n.position2D
        local sx = View.ToScreenX(pos.x)
        local sy = View.ToScreenY(pos.y)

        local isBot = GetBool(n, "IsBot", false)
        local playerId = GetNum(n, "PlayerId", 0)
        local isMe = View.localPlayerId ~= 0 and playerId == View.localPlayerId
        local charging = GetBool(n, Settings.VARS.Charging, false)

        local headY = sy - sheet.WorldSize * 0.5 * View.ppu - 10

        -- 头顶标记：自己标「你」，AI 标小字，其他真人标箭头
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
            local ratio = GetNum(n, Settings.VARS.Charge, 0)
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
    end
end

---@param ents table
function View.DrawSnowballs(ents)
    local ctx = View.ctx
    local now = View.time
    local groundSy = View.ToScreenY(World.GroundTop())

    for _, n in ipairs(ents.balls) do
        local pos = n.position2D
        local sx = math.floor(View.ToScreenX(pos.x) + 0.5)
        local sy = math.floor(View.ToScreenY(pos.y) + 0.5)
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

        -- 拖尾：记录最近 0.2 秒的位置，越旧越小越淡
        local key = n.name or tostring(n)
        local tr = View.ballTrail[key]
        if tr == nil then tr = {}; View.ballTrail[key] = tr end
        for i = #tr, 1, -1 do
            if now - tr[i].t > 0.2 then table.remove(tr, i) end
        end
        table.insert(tr, { x = sx, y = sy, t = now, size = world * View.ppu })
        for i = 1, #tr - 1 do
            local k = 1 - (now - tr[i].t) / 0.2
            if k > 0 then
                local rr = tr[i].size * 0.5 * (0.35 + 0.55 * k)
                nvgBeginPath(ctx)
                nvgCircle(ctx, tr[i].x, tr[i].y, rr)
                nvgFillColor(ctx, nvgRGBA(235, 246, 255, math.floor(110 * k * k)))
                nvgFill(ctx)
            end
        end

        -- 雪球自带的冷白光晕（越大越亮）
        Glow(ctx, sx, sy, world * View.ppu * 1.15, 220, 240, 255, math.floor(60 + 70 * ratio))

        SpriteCache.DrawRect(Settings.Textures.SnowBall, rect, sx, sy,
            world, world, View.ppu, {
                rot = -now * math.rad(Settings.Snowball.RotateSpeed),
            })
    end
end

function View.DrawParticles()
    local ctx = View.ctx
    for _, pt in ipairs(View.particles) do
        local k = pt.t / pt.life
        local alpha = math.floor(255 * (1 - k * k))
        nvgBeginPath(ctx)
        nvgCircle(ctx, View.ToScreenX(pt.x), View.ToScreenY(pt.y),
            pt.size * View.ppu * (1 - k * 0.35))
        nvgFillColor(ctx, nvgRGBA(pt.color[1], pt.color[2], pt.color[3], alpha))
        nvgFill(ctx)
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
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, pillX, pillY, pillW, pillH, pillH * 0.5)
    nvgFillColor(ctx, nvgRGBA(10, 20, 38, 150))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 1.5)
    nvgStrokeColor(ctx, nvgRGBA(col[1], col[2], col[3], 130))
    nvgStroke(ctx)
    Glow(ctx, pillX + 22, pillY + pillH * 0.5, 14, col[1], col[2], col[3], 150)
    nvgBeginPath(ctx)
    nvgCircle(ctx, pillX + 22, pillY + pillH * 0.5, 5)
    nvgFillColor(ctx, nvgRGBA(col[1], col[2], col[3], 255))
    nvgFill(ctx)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 242))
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

    local g = Settings.Physics.Gravity * Settings.Snowball.GravityScale
    local sx0 = pos.x - Settings.ThrowPoint.x * facing
    local sy0 = pos.y + Settings.ThrowPoint.y
    local vx, vy = ax * speed, ay * speed

    local full = ratio >= 0.999
    local r, gcol, b = 255, full and 220 or 255, full and 90 or 255
    local baseAlpha = full and 240 or 160

    local step = 0.04
    local t = 0
    local hitX, hitY
    while t <= 2.2 do
        t = t + step
        local wx = sx0 + vx * t
        local wy = sy0 + vy * t - 0.5 * g * t * t
        if wy < World.GroundTop() then
            hitX, hitY = wx, World.GroundTop()
            break
        end
        hitX, hitY = wx, wy
        -- 越远越淡、越小，形成虚线拖尾的透视感
        local fade = Util.Clamp01(1 - t / 2.2)
        local sxDot, syDot = View.ToScreenX(wx), View.ToScreenY(wy)
        nvgBeginPath(ctx)
        nvgCircle(ctx, sxDot, syDot, 1.8 + 2.4 * fade)
        nvgFillColor(ctx, nvgRGBA(r, gcol, b, math.floor(baseAlpha * (0.2 + 0.8 * fade))))
        nvgFill(ctx)
    end

    -- 落点标记：呼吸小圆环，方便瞄准
    if hitX then
        local ix, iy = View.ToScreenX(hitX), View.ToScreenY(hitY)
        local pulse = 0.5 + 0.5 * math.sin(View.time * 8)
        Glow(ctx, ix, iy, 18, r, gcol, b, 110)
        nvgBeginPath(ctx)
        nvgCircle(ctx, ix, iy, 6 + pulse * 4)
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(r, gcol, b, 220))
        nvgStroke(ctx)
    end
end

return View