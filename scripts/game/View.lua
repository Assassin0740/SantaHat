-- ============================================================================
-- View.lua — NanoVG 渲染层（客户端与单机共用）
-- 只读节点 Vars 与位置，不参与任何规则判定。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Util = require("core.Util")
local Viewport = require("core.Viewport")
local SafeArea = require("core.SafeArea")
local World = require("core.World")
local SpriteCache = require("core.SpriteCache")
local SkyFx = require("game.SkyFx")
local Profile = require("core.Profile")

local View = {}

-- 节点中心到脚底的世界距离（与 DrawPlayers 的 footY 换算一致）
local CHAR_FOOT_DROP = Settings.PlayerBody.Height * 0.5 - Settings.PlayerBody.OffsetY

-- 前向声明：入场偏移在 View.Update 中即被使用，函数体在后面定义
local IntroOffsetFor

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

-- 本地玩家受击红边（屏幕边缘红晕）：峰值 0..1 / 剩余时间 / 总时长。
-- 由 View.AddHurt 在本地玩家被命中或倒地时触发，View.Update 按 k² 衰减，View.DrawHurtOverlay 绘制。
View.hurtPeak = 0
View.hurtTime = 0
View.hurtDur = 0
-- 本地玩家当前血量与倒地状态：View.DrawPlayers 每帧读节点 Hp/Down 写入（残血心跳红边用）
View.localHp = nil
View.localDowned = false
-- 本帧对局是否处于 Playing（State == 2）：残血心跳只在真正对局中闪，结算/选角不闪
View.inPlay = false

-- 低端机判定采样：fpsSampleDt 累计帧步长（秒），lowEndCache 缓存判定结果（阈值见 Settings.MobileFit.IntroFlash）
View.fpsSampleDt = 0
View.lowEndCache = nil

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

-- playerId -> 联机外观 { tierId, frameId, skinId }（服务器同步的纯表现数据；单机为空表）
View.appearance = {}

-- 开局入场演出（纯表现层：倒计时期间 1..6 号依次入场，带像素闪烁特效与镜头跟随）
View.intro = {
    active = false, t = 0, duration = 3.0,
    stepTime = 0.40, enterDur = 0.44,
    entries = {}, map = {}, particles = {}, spawnAcc = 0, landed = {}, flashes = {},
}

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
    View.fpsSampleDt = 0
    View.lowEndCache = nil
    View.appearance = {}
    View.hurtPeak = 0
    View.hurtTime = 0
    View.hurtDur = 0
    View.localHp = nil
    View.localDowned = false
    View.intro = {
        active = false, t = 0, duration = 3.0,
        stepTime = 0.40, enterDur = 0.44,
        entries = {}, map = {}, particles = {}, spawnAcc = 0, landed = {}, flashes = {},
    }
    View.EnsureSize()
end

--- 低端机判定：移动端且（逻辑核心 ≤ 阈值，或预热后实测平均帧率 ≤ 阈值）。
-- 阈值与总开关见 Settings.MobileFit.IntroFlash；判定结果缓存，预热帧不足时不据帧率下结论。
---@return boolean
function View.IsLowEndDevice()
    local cfg = Settings.MobileFit.IntroFlash
    if cfg.Enabled == false or cfg.DisableOnLowEnd == false then return false end
    if View.lowEndCache ~= nil then return View.lowEndCache end

    local platform = ""
    local okP, p = pcall(GetPlatform)
    if okP and type(p) == "string" then platform = p end
    local mobile = platform == "Android" or platform == "iOS" or platform == "HarmonyOS"
    local lowEnd = false
    if mobile then
        local cpuOk, cpu = pcall(GetNumLogicalCPUs)
        local cpuLow = cpuOk and type(cpu) == "number" and cpu == cpu and cpu <= cfg.LowEndMaxLogicalCpus
        local fpsLow = false
        if View.frameId >= cfg.WarmupFrames and View.fpsSampleDt > 0 then
            local avgFps = View.frameId / View.fpsSampleDt
            fpsLow = avgFps <= cfg.LowEndMaxFps
        end
        lowEnd = cpuLow or fpsLow
    end

    -- 帧率需持续观测：核心数判低立即缓存；帧率判定要等预热帧结束后再缓存
    if lowEnd or View.frameId >= cfg.WarmupFrames then
        View.lowEndCache = lowEnd
    end
    return lowEnd
end

--- 写入/更新一名玩家的联机外观（客户端收到服务器外观同步后调用；只影响绘制，不参与判定）
---@param playerId integer
---@param app table|nil { tierId, frameId, skinId }
function View.ApplyAppearance(playerId, app)
    if playerId == nil or playerId == 0 then return end
    View.appearance[playerId] = app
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
    local cam = World.Level().Camera
    View.ppu = h / (cam.orthoSize * 2)
end

--- 确保屏幕尺寸已就绪。首帧 NanoVGRender 可能早于 Update，Resize 还没跑过
function View.EnsureSize()
    local w, h = Viewport.Refresh()
    View.Resize(w, h)
end

--- 相机跟随本地玩家，并夹在左右边界内
---@param targetX number
---@param dt number
---@param speed? number 跟随速度（默认正常跟随；入场演出用更紧的加速）
function View.FollowCamera(targetX, dt, speed)
    local halfW = (View.screenW * 0.5) / View.ppu
    local L = World.Level()
    local b = L.CameraBounds
    local lo = b.leftEdge + halfW
    local hi = b.rightEdge - halfW
    local clamped = lo <= hi and Util.Clamp(targetX, lo, hi) or (lo + hi) * 0.5
    View.cameraX = Util.Approach(View.cameraX, clamped, speed or L.Camera.followSpeed, dt)
    View.cameraY = L.Camera.y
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

--- 按段位 id 取段位表项；未知/空 id 回退青铜（显示用，不涉及结算）
---@param tierId string
---@return table tier
local function TierById(tierId)
    if type(tierId) == "string" then
        for _, t in ipairs(Settings.Ranked.Tiers) do
            if t.id == tierId then return t end
        end
    end
    return Settings.Ranked.Tiers[1]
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

--- 触发屏幕边缘受击红晕（仅本地玩家受击 / 倒地时调用；纯表现层）
---@param peak number 0..1 峰值强度
---@param duration number 衰减时长（秒）
function View.AddHurt(peak, duration)
    peak = Util.Clamp01(peak)
    duration = duration or 0.5
    if peak <= 0 or duration <= 0 then return end
    -- 正在衰减的更强红边不被弱命中直接覆盖（只在新峰值 >= 当前剩余强度时重置）
    local k = (View.hurtDur > 0) and Util.Clamp01(View.hurtTime / View.hurtDur) or 0
    if peak < View.hurtPeak * k then return end
    View.hurtPeak = peak
    View.hurtDur = duration
    View.hurtTime = duration
end

---@param ev table
function View.OnEvent(ev)
    local name = ev.event
    local me = View.localPlayerId ~= 0 and View.localPlayerId or nil
    if name == "HitPlayer" then
        local power = ev.power or 0.5
        local isVictim = me ~= nil and ev.targetId == me
        local isAttacker = me ~= nil and ev.playerId == me
        -- 屏幕级反馈按「本地相关性」分级：自已被打（强震屏+白闪+红边）> 自己打中别人（轻震屏+轻白闪）
        -- > 远处 AI 互殴（只留轻微震屏，不整屏白闪，避免满屏频闪盖住画面）
        if isVictim then
            local HF = Settings.Hurt
            View.shake = math.max(View.shake, Settings.Hit.ShakeAmplitude
                * (HF.VictimShakeBase + HF.VictimShakePower * power) * HF.VictimShakeScale)
            View.shakeTime = math.max(View.shakeTime, Settings.Hit.ShakeDuration * 1.15)
            View.flash = math.max(View.flash, HF.VictimFlashBase + HF.VictimFlashPower * power)
            View.AddHurt(HF.NormalPeakBase + HF.NormalPeakPower * power,
                HF.NormalDurBase + HF.NormalDurPower * power)
        elseif isAttacker then
            local HF = Settings.Hurt
            View.shake = math.max(View.shake, Settings.Hit.ShakeAmplitude * (0.7 + 0.6 * power) * HF.AttackerShakeScale)
            View.shakeTime = math.max(View.shakeTime, Settings.Hit.ShakeDuration)
            View.flash = math.max(View.flash, HF.AttackerFlashBase + HF.AttackerFlashPower * power)
        else
            View.shake = math.max(View.shake, Settings.Hit.ShakeAmplitude * (0.7 + 0.6 * power) * Settings.Hurt.RemoteShakeScale)
            View.shakeTime = math.max(View.shakeTime, Settings.Hit.ShakeDuration)
        end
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
    elseif name == "PlayerDown" then
        -- PlayerDown 的 playerId 是被打倒地的人：自己倒地时红边拉满、持续更久（叠加强白闪与重震屏）
        if me ~= nil and ev.playerId == me then
            local HF = Settings.Hurt
            View.AddHurt(HF.DownPeak, HF.DownDur)
            View.shake = math.max(View.shake, Settings.Hit.ShakeAmplitude
                * (HF.VictimShakeBase + HF.VictimShakePower * HF.DownPeak) * HF.VictimShakeScale * 1.25)
            View.shakeTime = math.max(View.shakeTime, Settings.Hit.ShakeDuration * 1.25)
        else
            View.shake = math.max(View.shake, Settings.Hit.ShakeAmplitude)
            View.shakeTime = math.max(View.shakeTime, Settings.Hit.ShakeDuration)
        end
        View.AddShock(ev.x, ev.y + 0.4, 1.8, { 200, 230, 255 }, 0.28, 150)
        View.Burst(ev.x, ev.y + 0.4, 12, {
            speed = 3.2, up = 3.0, size = 0.08, life = 0.55,
            shapes = { "flake", "star", "dot" }, color = { 220, 240, 255 },
        })
        View.AddFloater(ev.x, ev.y + 2.0, "倒地", { 255, 180, 180 }, 44)
    elseif name == "PlayerRespawn" then
        -- 自己复活：清掉受击红边（血已回满，残血心跳随 Hp 同步自动消失）
        if me ~= nil and ev.playerId == me then
            View.hurtPeak = 0
            View.hurtTime = 0
            View.hurtDur = 0
        end
        View.AddShock(ev.x, ev.y + 0.4, 1.8, { 200, 230, 255 }, 0.28, 150)
        View.Burst(ev.x, ev.y + 0.4, 12, {
            speed = 3.2, up = 3.0, size = 0.08, life = 0.55,
            shapes = { "flake", "star", "dot" }, color = { 170, 230, 190 },
        })
        View.AddFloater(ev.x, ev.y + 2.0, "复活", { 170, 230, 190 }, 44)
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
    elseif name == "BodyBump" then
        -- 顶撞：轻震屏 + 雪雾 / 冲击环 / 小爆星（顿帧由 Sim.hitStop 控制）
        if ev.x ~= nil then
            View.shake = math.max(View.shake, Settings.Impact.ShakeAmplitude)
            View.shakeTime = math.max(View.shakeTime, Settings.Impact.ShakeDuration)
            View.AddShock(ev.x, ev.y + 0.3, 1.1, { 214, 236, 255 }, 0.22, 120)
            View.AddRing(ev.x, ev.y + 0.3, { 226, 244, 255 }, 0.12, 1.0, 0.26, 150, 2.5)
            SpawnPuffs(ev.x, ev.y + 0.3, 2, {
                speed = 1.5, up = 0.7, size = 0.105, life = 0.34, kind = "hit",
            })
            View.Burst(ev.x, ev.y + 0.3, 8, {
                speed = 2.6, up = 1.6, size = 0.08, life = 0.4,
                shapes = { "flake", "dot", "star" }, color = { 238, 246, 255 },
            })
        end
    elseif name == "Steal" then
        -- 抢帽：独立金色飘字 + 小震屏 + 金闪光环，与普通捡起（+1 帽子）区分
        if ev.x ~= nil then
            View.shake = math.max(View.shake, Settings.Impact.ShakeAmplitude * 0.7)
            View.shakeTime = math.max(View.shakeTime, Settings.Impact.ShakeDuration)
            View.AddShock(ev.x, ev.y + 0.6, 1.4, { 255, 232, 140 }, 0.28, 140)
            View.AddRing(ev.x, ev.y + 0.5, { 255, 220, 110 }, 0.18, 1.1, 0.3, 180, 3)
            View.Burst(ev.x, ev.y + 0.5, 9, {
                speed = 2.8, up = 2.2, size = 0.07, life = 0.46,
                shapes = { "star", "flake", "dot" }, color = { 255, 236, 170 },
            })
            View.AddFloater(ev.x, ev.y + 1.8, "抢帽!", { 255, 214, 92 }, 34)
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
    elseif name == "SnowballClash" then
        -- 雪球对撞抵消：双方雪球在白点炸开；蓄力大的胜出时再叠一圈冰蓝余波（越大越明显）
        if ev.x ~= nil then
            local power = ev.power or 0
            local winner = (ev.winnerId or 0) ~= 0
            View.shake = math.max(View.shake, winner and (0.07 + 0.06 * power) or 0.10)
            View.shakeTime = math.max(View.shakeTime, 0.10)
            View.AddShock(ev.x, ev.y, 1.15 + 0.55 * power, { 255, 255, 255 }, 0.20, 190)
            View.AddRing(ev.x, ev.y, { 244, 250, 255 }, 0.14, 0.95 + 0.35 * power, 0.26, 230, 4.5)
            if winner then
                View.AddRing(ev.x, ev.y, { 170, 220, 255 }, 0.20, 1.35 + 0.55 * power, 0.34, 165, 3)
                if power >= 0.45 then
                    View.AddRing(ev.x, ev.y, { 255, 228, 150 }, 0.10, 0.9 + 0.3 * power, 0.24, 180, 2)
                end
            end
            SpawnPuffs(ev.x, ev.y, winner and 2 or 3, {
                speed = 1.5 + 0.5 * power, up = 0.6, size = 0.12, life = 0.38, kind = "burst",
            })
            View.Burst(ev.x, ev.y, math.floor((winner and 9 or 14) + 8 * power), {
                speed = 3.2 + 2.2 * power, up = 1.4 + 0.9 * power,
                size = 0.09, life = 0.52, drag = 0.8, floor = true,
                shapes = { "chunk", "flake", "dot", "flake", "dot" },
                color = { 244, 250, 255 },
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
    View.fpsSampleDt = (View.fpsSampleDt or 0) + dt
    if View.shakeTime > 0 then
        View.shakeTime = View.shakeTime - dt
        if View.shakeTime <= 0 then View.shake = 0 end
    end
    if View.flash > 0 then
        View.flash = math.max(0, View.flash - dt * 2.2)
    end
    -- 受击红边衰减（绘制期按剩余时间比例平方算强度，见 DrawHurtOverlay）
    if View.hurtTime > 0 then
        View.hurtTime = math.max(0, View.hurtTime - dt)
        if View.hurtTime <= 0 then View.hurtPeak = 0 end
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

    -- 开局入场演出：推进时间 / 生成像素星尘拖尾 / 落地像素闪光与雪尘
    local I = View.intro
    if I.active then
        I.t = I.t + dt
        I.spawnAcc = I.spawnAcc + dt
        local cap = 200
        while I.spawnAcc >= 0.024 do
            I.spawnAcc = I.spawnAcc - 0.024
            for _, e in ipairs(I.entries) do
                local tau = I.t - (e.order - 1) * I.stepTime
                if tau >= 0 and tau < I.enterDur and #I.particles < cap then
                    local dx, dy, k = IntroOffsetFor(e)
                    if type(dx) == "number" then
                        local side = (e.camp == Settings.Camp.Blue) and -1 or 1
                        for _ = 1, 2 do
                            local kindRoll = Util.Random()
                            local kind, px, alpha, life
                            if kindRoll < 0.16 then
                                kind, px, alpha, life = "twinkle", 0.9, 255, Util.Random(0.34, 0.52)
                            elseif kindRoll < 0.30 then
                                kind, px, alpha, life = "streak", 0.8, 210, Util.Random(0.18, 0.30)
                            elseif kindRoll < 0.62 then
                                kind, px, alpha, life = "glint", 0.8, 255, Util.Random(0.32, 0.55)
                            else
                                kind, px, alpha, life = "bit", 1.0, 240, Util.Random(0.30, 0.50)
                            end
                            local gold = Util.Random() < 0.45
                            local col = gold and { 255, 232, 130 }
                                or ((e.camp == Settings.Camp.Blue) and { 150, 228, 255 } or { 255, 164, 176 })
                            I.particles[#I.particles + 1] = {
                                x = e.x + dx + Util.Random(-0.28, 0.28),
                                y = e.y + dy + Util.Random(-0.15, 0.85),
                                vx = -side * Util.Random(0.8, 2.6) + Util.Random(-0.4, 0.4),
                                vy = Util.Random(0.2, 1.5) + (1 - k) * 0.8,
                                t = 0, life = life, kind = kind, px = px, alpha = alpha,
                                color = col, rot = (kind == "streak") and 0 or Util.Random(0, 6.28),
                            }
                        end
                    end
                end
            end
        end
        for _, e in ipairs(I.entries) do
            if not I.landed[e.order] then
                local tau = I.t - (e.order - 1) * I.stepTime
                if tau >= I.enterDur then
                    I.landed[e.order] = true
                    I.flashes[e.order] = { t = 0, x = e.x, y = e.y }
                    if not View.IsLowEndDevice() then
                        View.flash = math.max(View.flash, (Settings.IntroFx.flash and Settings.IntroFx.flash.screenFlash) or 0.22)
                    end
                    local col = (e.camp == Settings.Camp.Blue) and { 150, 228, 255 } or { 255, 164, 176 }
                    View.AddRing(e.x, e.y + 0.30, { 255, 255, 255 }, 0.22, 1.45, 0.40, 225, 0.10)
                    View.AddRing(e.x, e.y + 0.30, col, 0.16, 1.15, 0.46, 190, 0.08)
                    for n = 1, 7 do
                        if #I.particles >= cap then break end
                        local a = (n / 7) * math.pi * 2 + Util.Random(-0.3, 0.3)
                        I.particles[#I.particles + 1] = {
                            x = e.x + math.cos(a) * 0.25, y = e.y + 0.15 + math.sin(a) * 0.12,
                            vx = math.cos(a) * Util.Random(1.0, 2.0), vy = math.abs(math.sin(a)) * 1.1 + 0.5,
                            t = 0, life = Util.Random(0.32, 0.48),
                            kind = (n % 3 == 0) and "dust" or "twinkle",
                            px = (n % 3 == 0) and 1.0 or 0.85, alpha = 235,
                            color = (n % 2 == 0) and { 240, 248, 255 } or col, rot = 0,
                        }
                    end
                end
            end
        end
        for i = #I.particles, 1, -1 do
            local p = I.particles[i]
            p.t = p.t + dt
            if p.t >= p.life then
                I.particles[i] = I.particles[#I.particles]
                I.particles[#I.particles] = nil
            else
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
                p.vy = p.vy - 1.4 * dt
            end
        end
        local fWin = (Settings.IntroFx.flash and Settings.IntroFx.flash.window) or 0.46
        for order, fl in pairs(I.flashes) do
            fl.t = fl.t + dt
            if fl.t >= fWin then I.flashes[order] = nil end
        end
        if I.t >= I.duration then
            I.active = false
            I.particles = {}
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
    View.DrawBases(ents)
    -- 层级对齐原工程 sortingOrder：角色 0，帽子与雪球 1（画在角色之上）
    -- 重置本地玩家血量缓存：DrawPlayers 遍历到本地玩家时写入（残血心跳红边只认真实节点数据）
    View.localHp = nil
    View.localDowned = false
    View.inPlay = ents.match ~= nil and GetNum(ents.match, "State", 0) == 2
    View.DrawPlayers(ents)
    View.DrawIntroTags()
    View.DrawHats(ents)
    View.DrawSnowballs(ents)
    View.DrawShocks()
    View.DrawRings()
    View.DrawIntroParticles()
    View.DrawParticles()
    View.DrawFloaters()

    nvgRestore(ctx)

    -- 氛围层：暗角 → 飘雪（屏幕空间，不随镜头晃动）
    View.DrawVignette()
    View.DrawSnowfall()
    -- 受击红边（本地玩家）与残血心跳：屏幕空间，压在飘雪之上、白闪之下，HUD 之下
    View.DrawHurtOverlay()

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

--- 本地玩家受击红边 / 残血心跳（屏幕空间；画在飘雪之上、白闪之下）
--- 形状与暗角同一套椭圆：中心完全透明，仅画面四周泛红，不挡中心战场与 HUD。
function View.DrawHurtOverlay()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    if ctx == nil or w == nil or h == nil or w <= 0 or h <= 0 then return end
    local HF = Settings.Hurt

    -- 1) 受击红边：命中瞬间峰值，按 k² 衰减（先猛后柔）
    local hitK = 0
    if View.hurtTime > 0 and View.hurtDur > 0 then
        local k = Util.Clamp01(View.hurtTime / View.hurtDur)
        hitK = View.hurtPeak * k * k
    end
    -- 2) 残血心跳：本地玩家血量 <= LowHp 且未倒地时，红边缓慢呼吸提醒（仅 Playing 且存在本地玩家）
    local lowK = 0
    if View.inPlay and View.localPlayerId ~= 0 and not View.localDowned
        and View.localHp ~= nil and View.localHp > 0 and View.localHp <= HF.LowHp then
        local pulse = 0.5 + 0.5 * math.sin(View.time * HF.LowPulseHz * math.pi * 2)
        lowK = HF.LowAlphaBase + HF.LowAlphaPulse * pulse
    end
    local a = math.max(hitK, lowK)
    if a <= 0.01 then return end

    nvgSave(ctx)
    nvgTranslate(ctx, w * 0.5, h * 0.5)
    -- 按视口比例压成椭圆：画面四边中段到圆心距离同为 w/2，四角 = 0.707w，
    -- 外圈半径取 0.72w（四角完整覆盖），红边沿整圈四边都有、四角更浓。
    nvgScale(ctx, 1, h / w)
    local r = w * 0.72
    -- 外圈深红底光：中心（r*0.44 内）完全透明，只压四周，不挡中心战场与 HUD
    nvgBeginPath(ctx)
    nvgCircle(ctx, 0, 0, r)
    nvgFillPaint(ctx, nvgRadialGradient(ctx, 0, 0, r * 0.44, r,
        nvgRGBA(170, 12, 28, 0), nvgRGBA(214, 22, 36, math.floor(210 * a))))
    nvgFill(ctx)
    -- 受击瞬间再叠一层贴边亮红细环，命中那一刻更"烫"（残血心跳不叠，保持柔和）
    if hitK > 0.01 then
        nvgBeginPath(ctx)
        nvgCircle(ctx, 0, 0, r)
        nvgFillPaint(ctx, nvgRadialGradient(ctx, 0, 0, r * 0.60, r,
            nvgRGBA(255, 70, 58, 0), nvgRGBA(255, 80, 64, math.floor(175 * hitK * hitK))))
        nvgFill(ctx)
    end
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
    local L = World.Level()
    local b = L.Backdrop
    local halfW = (w * 0.5) / ppu
    local cb = L.CameraBounds
    local maxCam = math.max(math.abs(cb.leftEdge + halfW), math.abs(cb.rightEdge - halfW))
    local maxShift = maxCam * (b.parallax or 0)
    local needW = (w / ppu) + 2 * maxShift
    local s = 1
    if needW > ws[1] then s = needW / ws[1] end
    local vh = (h / ppu) / ws[2]
    if vh > s then s = vh end
    return s
end

--- 分层视差背景的 cover 缩放（口径同 BackdropCoverScale，按层世界尺寸与视差位移计算）
---@param layer table
---@param w number 视口宽
---@param h number 视口高
---@param ppu number
---@return number scale
function View.LayerCoverScale(layer, w, h, ppu)
    if layer == nil or w == nil or h == nil or ppu == nil or w <= 0 or h <= 0 or ppu <= 0 then return 1 end
    local halfW = (w * 0.5) / ppu
    local cb = World.Level().CameraBounds
    local maxCam = math.max(math.abs(cb.leftEdge + halfW), math.abs(cb.rightEdge - halfW))
    local maxShift = maxCam * (layer.parallax or 0)
    local needW = (w / ppu) + 2 * maxShift
    local s = 1
    if needW > layer.worldW then s = needW / layer.worldW end
    local vh = (h / ppu) / layer.worldH
    if vh > s then s = vh end
    return s
end

--- 画一层视差背景：未就绪跳过；tile=true 按世界宽横向平铺，否则整幅 cover 覆盖
---@param layer table
function View.DrawParallaxLayer(layer)
    local ctx = View.ctx
    if ctx == nil or layer == nil then return end
    local path = layer.path
    if not (SpriteCache.IsReady(path) and SpriteCache.WorldSize[path] ~= nil) then return end
    local w, h = View.screenW, View.screenH
    local px = layer.parallax or 0
    -- 视差换算：图层自身坐标 cx 对应世界坐标 cx + cameraX*(1-px)。
    -- 这样图层随相机只按 px 比例滚动（px=0 钉在屏幕上，px=1 与世界同速）。
    -- 旧实现写成 ToScreenX(cx - cameraX*px)，而 ToScreenX 内部已经减过 cameraX，
    -- 等于按 (1+px) 滚动 —— 近层比前景还快、天空被推出画面左侧露出黑底。
    local shift = View.cameraX * (1 - px)
    local camEff = View.cameraX - shift          -- = cameraX * px
    local alpha = (layer.alpha or 255) / 255
    if layer.tile == true then
        local ws = SpriteCache.WorldSize[path]
        local tileW = ws[1]
        local halfW = (w * 0.5) / View.ppu
        -- 只画与视口相交的瓦片，不做额外 padding
        local i0 = math.floor((camEff - halfW) / tileW)
        local i1 = math.floor((camEff + halfW) / tileW)
        for i = i0, i1 do
            local cx = (i + 0.5) * tileW
            SpriteCache.Draw(path, View.ToScreenX(cx + shift), View.ToScreenY(layer.y), View.ppu,
                { alpha = alpha })
        end
    else
        local scale = View.LayerCoverScale(layer, w, h, View.ppu)
        SpriteCache.Draw(path, View.ToScreenX(shift), View.ToScreenY(layer.y), View.ppu,
            { scale = scale, alpha = alpha })
    end
end

function View.DrawBackground()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH
    local b = World.Level().Backdrop
    -- 统一像素雪夜画风：整幅 480x270 像素画最近邻铺满（与前景硬边像素角色 / 地面 / 像素 UI 同一语言），
    -- 不再使用平滑渐变矢量分层背景（渐变与硬边前景衔接生硬）。贴图未就绪时回退冬夜渐变。
    local path = Settings.Textures.BackdropPixel
    if not (SpriteCache.IsReady(path) and SpriteCache.WorldSize[path] ~= nil) then
        path = Settings.Textures.BackdropWinter
    end
    local ready = SpriteCache.IsReady(path) and SpriteCache.WorldSize[path] ~= nil

    -- 兜底冬夜天空渐变：只在背景贴图未就绪时绘制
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

    local px = b.parallax or 0
    local wx = View.cameraX * (1 - px)
    local scale = View.BackdropCoverScale(w, h, View.ppu)
    SpriteCache.Draw(path, View.ToScreenX(wx), View.ToScreenY(b.y), View.ppu,
        scale ~= 1 and { scale = scale } or nil)
end

function View.DrawLevel()
    local L = World.Level()
    local ctx = View.ctx

    -- 像素雪地：4 张 96x30 变体（冰砖雪脊 / 雪堆 / 冰砖 / 雪脊块）按瓦片索引错位叠放，
    -- 避免整屏同一张贴图重复；变体同尺寸同色板，接缝处不跳色。缺哪张就少用哪张，不影响铺砖。
    local groundVariants = {}
    for _, key in ipairs({ "GroundPixel", "GroundPixelDrift", "GroundPixelIce", "GroundPixelRidge" }) do
        local p = Settings.Textures[key]
        if p ~= nil then groundVariants[#groundVariants + 1] = p end
    end
    local groundPath = groundVariants[1]
    local gws = SpriteCache.WorldSize[groundPath] or { 96 / Settings.BasePpu, 30 / Settings.BasePpu }
    local tileW, tileH = gws[1], gws[2]
    local gTopW = L.Ground.y + L.Ground.h * 0.5
    local gcy = View.ToScreenY(gTopW - tileH * 0.5)
    -- 地面下沿冷色投影
    SoftEllipse(ctx, View.ToScreenX(L.Ground.x), gcy + tileH * 0.5 * View.ppu + 0.04 * View.ppu,
        L.Ground.w * 0.52 * View.ppu, 0.20 * View.ppu, 18, 44, 88, 110)
    -- 周期 11 的错位序列：相邻瓦片不同款，也不会出现短周期重复（11 块 ≈ 23.5 世界单位才循环一次）
    local GROUND_SEQ = { 1, 3, 2, 4, 1, 4, 2, 3, 1, 2, 4 }
    local seqN = #GROUND_SEQ
    local varN = #groundVariants
    local halfW = (View.screenW * 0.5) / View.ppu
    -- 瓦片中心在 (i+0.5)*tileW，覆盖 [i*tileW, (i+1)*tileW]。
    -- 旧写法把 i 夹到 ±floor(w/2/tileW)，而瓦片是「左闭右开」不对称的：
    -- 地面碰撞盒是 [-21.42, 21.42]，旧范围只覆盖到 -21.33，相机贴左边界（-21.44）时
    -- 最左边会露出一条没有地砖的空隙（右侧反而多铺出一截）。改成向上取整，两端都留出余量。
    local span = math.ceil((L.Ground.w * 0.5) / tileW)
    local i0 = math.floor((View.cameraX - halfW) / tileW) - 1
    local i1 = math.ceil((View.cameraX + halfW) / tileW) + 1
    if i0 < -span then i0 = -span end
    if i1 > span - 1 then i1 = span - 1 end
    for i = i0, i1 do
        local cx = (i + 0.5) * tileW
        local seq = GROUND_SEQ[(i % seqN) + 1]
        local path = groundVariants[((seq - 1) % varN) + 1]
        if SpriteCache.Get(path) >= 0 then
            SpriteCache.Draw(path, View.ToScreenX(cx), gcy, View.ppu)
        end
    end

    -- 乱斗大地图镜头拉远：雪地砖下方补一段深色冰崖台体，避免露出大片背景底
    if L.Grounds ~= nil then
        local bx0 = View.ToScreenX(L.Ground.x - L.Ground.w * 0.5)
        local bx1 = View.ToScreenX(L.Ground.x + L.Ground.w * 0.5)
        local by0 = gcy + tileH * 0.5 * View.ppu
        local by1 = View.screenH + 4
        if by1 > by0 and bx1 > bx0 then
            nvgBeginPath(ctx)
            nvgRect(ctx, bx0, by0, bx1 - bx0, by1 - by0)
            nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, by0, 0, by1,
                nvgRGBA(34, 62, 108, 255), nvgRGBA(9, 20, 42, 255)))
            nvgFill(ctx)
            -- 冰层横纹 + 交错竖缝
            local pxUnit = View.ppu / Settings.BasePpu
            local bh = 0.3333 * View.ppu
            local bw = 1.0667 * View.ppu
            local row = 0
            local yy = by0 + bh
            while yy < by1 do
                nvgBeginPath(ctx)
                nvgRect(ctx, bx0, yy, bx1 - bx0, math.max(1, pxUnit * 0.6))
                nvgFillColor(ctx, nvgRGBA(6, 14, 32, 150))
                nvgFill(ctx)
                local off = ((row % 2 == 0) and 0 or 0.5) * bw
                local xx = bx0 + off
                nvgBeginPath(ctx)
                while xx < bx1 do
                    nvgRect(ctx, xx, yy - bh, math.max(1, pxUnit * 0.6), bh)
                    xx = xx + bw
                end
                nvgFillColor(ctx, nvgRGBA(6, 14, 32, 110))
                nvgFill(ctx)
                row = row + 1
                yy = yy + bh
            end
            -- 雪沿垂边：贴雪地砖下沿的浅色垂雪像素
            local span2 = bx1 - bx0
            local dripN = math.max(1, math.floor(span2 / (pxUnit * 26)))
            for k = 0, dripN do
                local dx = bx0 + (k + 0.5) * (span2 / (dripN + 1))
                local dh = pxUnit * (2 + (k % 3))
                nvgBeginPath(ctx)
                nvgRect(ctx, dx - pxUnit, by0, pxUnit * 2, dh)
                nvgFillColor(ctx, nvgRGBA(168, 204, 242, 200))
                nvgFill(ctx)
            end
        end
    end

    -- 乱斗大地图：多级高低台地（深色冰块台体 + 顶面铺雪地砖，一级台面就是一层高差）
    if L.Grounds ~= nil then
        local pxUnit = View.ppu / Settings.BasePpu
        for _, g in ipairs(L.Grounds) do
            local topW = g.y + g.h * 0.5
            local botW = g.y - g.h * 0.5
            local leftX = g.x - g.w * 0.5
            local sx0 = View.ToScreenX(leftX)
            local sx1 = View.ToScreenX(g.x + g.w * 0.5)
            local syTop = View.ToScreenY(topW)
            local syBot = View.ToScreenY(botW)
            local wpx, hpx = sx1 - sx0, syBot - syTop
            if wpx > 0 and hpx > 0 then
                -- 台体：上浅下深的冰岩渐变
                nvgBeginPath(ctx)
                nvgRect(ctx, sx0, syTop, wpx, hpx)
                nvgFillPaint(ctx, nvgLinearGradient(ctx, sx0, syTop, sx0, syBot,
                    nvgRGBA(40, 74, 126, 255), nvgRGBA(17, 33, 66, 255)))
                nvgFill(ctx)
                -- 像素砖缝：水平层 + 交错竖缝
                local bh = 0.3333 * View.ppu
                local bw = 1.0667 * View.ppu
                local row = 0
                local yy = syBot - bh
                while yy > syTop do
                    nvgBeginPath(ctx)
                    nvgRect(ctx, sx0, yy, wpx, math.max(1, pxUnit * 0.6))
                    nvgFillColor(ctx, nvgRGBA(8, 18, 40, 150))
                    nvgFill(ctx)
                    local off = (row % 2 == 0) and 0 or bw * 0.5
                    local xx = sx0 + off
                    nvgBeginPath(ctx)
                    while xx < sx1 do
                        nvgRect(ctx, xx, yy, math.max(1, pxUnit * 0.6), math.min(bh, syBot - yy))
                        xx = xx + bw
                    end
                    nvgFillColor(ctx, nvgRGBA(8, 18, 40, 110))
                    nvgFill(ctx)
                    row = row + 1
                    yy = yy - bh
                end
                -- 左缘高光 / 右缘暗面，强调台体侧面
                nvgBeginPath(ctx)
                nvgRect(ctx, sx0, syTop, math.max(1.5, pxUnit * 1.2), hpx)
                nvgFillColor(ctx, nvgRGBA(150, 196, 244, 80))
                nvgFill(ctx)
                nvgBeginPath(ctx)
                nvgRect(ctx, sx1 - math.max(2, pxUnit * 2), syTop, math.max(2, pxUnit * 2), hpx)
                nvgFillColor(ctx, nvgRGBA(6, 14, 32, 110))
                nvgFill(ctx)
                -- 顶面雪地砖：宽度按 96px 瓦片整数倍对齐，与主地面同色同款
                local nTiles = math.max(1, math.floor(g.w / tileW + 0.5))
                for k = 0, nTiles - 1 do
                    local cx = leftX + (k + 0.5) * tileW
                    local idx = math.floor((leftX + k * tileW) / tileW + 0.5)
                    local seq = GROUND_SEQ[(idx % seqN) + 1]
                    local path = groundVariants[((seq - 1) % varN) + 1]
                    if SpriteCache.Get(path) >= 0 then
                        SpriteCache.Draw(path, View.ToScreenX(cx), View.ToScreenY(topW - tileH * 0.5), View.ppu)
                    end
                end
            end
        end
    end

    if L.PlatformsStyle == "block" then
        -- 乱斗平台：硬边像素方块（雪盖 + 冰砖体 + 垂冰），贴合碰撞顶面
        local u = math.max(1, View.ppu / Settings.BasePpu)
        for _, p in ipairs(L.Platforms) do
            local topW = p.y + p.h * 0.5
            local botW = p.y - p.h * 0.5
            local sx0 = View.ToScreenX(p.x - p.w * 0.5)
            local sx1 = View.ToScreenX(p.x + p.w * 0.5)
            local syTop = View.ToScreenY(topW)
            local syBot = View.ToScreenY(botW)
            local wpx, hpx = sx1 - sx0, syBot - syTop
            if wpx > 0 and hpx > 0 then
                local capH = math.min(hpx * 0.52, 0.24 * View.ppu)
                -- 底部一点悬浮阴影
                SoftEllipse(ctx, (sx0 + sx1) * 0.5, syBot + 0.10 * View.ppu, wpx * 0.40, 0.10 * View.ppu,
                    8, 18, 42, 80)
                -- 深色像素描边底
                nvgBeginPath(ctx)
                nvgRect(ctx, sx0 - u, syTop - u, wpx + 2 * u, hpx + 2 * u)
                nvgFillColor(ctx, nvgRGBA(12, 26, 54, 255))
                nvgFill(ctx)
                -- 冰砖台体
                nvgBeginPath(ctx)
                nvgRect(ctx, sx0, syTop + capH, wpx, hpx - capH)
                nvgFillPaint(ctx, nvgLinearGradient(ctx, sx0, syTop + capH, sx0, syBot,
                    nvgRGBA(58, 104, 166, 255), nvgRGBA(32, 63, 114, 255)))
                nvgFill(ctx)
                -- 砖缝（两行交错）
                local rowH = math.max(u * 2, (hpx - capH) * 0.5)
                local bw = math.max(u * 6, wpx * 0.34)
                local row = 0
                local yy = syTop + capH + rowH
                while yy < syBot - u * 0.5 do
                    nvgBeginPath(ctx)
                    nvgRect(ctx, sx0, yy, wpx, u * 0.6)
                    nvgFillColor(ctx, nvgRGBA(14, 30, 62, 190))
                    nvgFill(ctx)
                    local off = ((row % 2 == 0) and 0.5 or 0.25) * bw
                    local xx = sx0 + off
                    nvgBeginPath(ctx)
                    while xx < sx1 - u do
                        nvgRect(ctx, xx, yy - rowH, u * 0.6, rowH)
                        xx = xx + bw
                    end
                    nvgFillColor(ctx, nvgRGBA(14, 30, 62, 150))
                    nvgFill(ctx)
                    row = row + 1
                    yy = yy + rowH
                end
                -- 雪盖：亮白顶面 + 下沿浅蓝阴面
                nvgBeginPath(ctx)
                nvgRect(ctx, sx0, syTop, wpx, capH)
                nvgFillColor(ctx, nvgRGBA(238, 248, 255, 255))
                nvgFill(ctx)
                nvgBeginPath(ctx)
                nvgRect(ctx, sx0, syTop + capH - u * 1.4, wpx, u * 1.4)
                nvgFillColor(ctx, nvgRGBA(168, 204, 242, 255))
                nvgFill(ctx)
                -- 垂冰：底部几根短冰凌
                local iceN = math.max(2, math.floor(wpx / (u * 11) + 0.5))
                for k = 1, iceN do
                    local fx = sx0 + wpx * (k / (iceN + 1))
                    local len = u * (2 + (k % 2) * 2)
                    nvgBeginPath(ctx)
                    nvgRect(ctx, fx - u, syBot, u * 2, len)
                    nvgFillColor(ctx, nvgRGBA(196, 226, 255, 255))
                    nvgFill(ctx)
                    nvgBeginPath(ctx)
                    nvgRect(ctx, fx - u * 0.5, syBot + len, u, u * 1.2)
                    nvgFillColor(ctx, nvgRGBA(226, 242, 255, 255))
                    nvgFill(ctx)
                end
            end
        end
    else
        -- 像素雪台：PlatformPixel.png（112x30）贴合平台碰撞顶面
        local platPath = Settings.Textures.PlatformPixel
        local pws = SpriteCache.WorldSize[platPath] or { 112 / Settings.BasePpu, 30 / Settings.BasePpu }
        for _, p in ipairs(L.Platforms) do
            local pcx = View.ToScreenX(p.x)
            local topW = p.y + p.h * 0.5
            local pTop = View.ToScreenY(topW)
            SoftEllipse(ctx, pcx, pTop + p.h * View.ppu + 0.24 * View.ppu,
                p.spriteW * 0.44 * View.ppu, 0.16 * View.ppu, 18, 44, 88, 76)
            SpriteCache.Draw(platPath, pcx,
                View.ToScreenY(topW - pws[2] * 0.5 + 0.03), View.ppu)
        end
    end

    -- 地图边界：左右两端挡玩家的冰棱提示（基地内侧 HatGate 墙保持不可见）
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

-- ----------------------------------------------------------------------------
-- 开局入场演出（1..6 号依次入场 + 像素闪烁特效 + 镜头跟随；不改任何模拟/物理）
-- ----------------------------------------------------------------------------

--- 开始入场演出：entries = { { playerId, camp, slot, x, y }, ... }（已按 1..6 排好序）
---@param entries table[]
function View.StartIntro(entries)
    local I = View.intro
    I.active = entries ~= nil and #entries > 0
    I.t = 0
    I.duration = math.max(2.6, Settings.Match.CountdownTime or 3.0)
    I.entries = entries or {}
    I.map = {}
    I.particles = {}
    I.landed = {}
    I.flashes = {}
    I.spawnAcc = 0
    if not View.IsLowEndDevice() then
        View.flash = math.max(View.flash, (Settings.IntroFx.flash and Settings.IntroFx.flash.startFlash) or 0.16)
    end
    local n = #I.entries
    I.enterDur = 0.44
    I.stepTime = (n > 1) and math.min(0.42, (I.duration - 0.75) / (n - 1)) or 0.42
    for i, e in ipairs(I.entries) do
        e.order = i
        I.map[e.playerId] = e
    end
end

--- 停止入场演出（回到选角/背景演示/重开时调用）
function View.StopIntro()
    local I = View.intro
    I.active = false
    I.t = 0
    I.entries = {}
    I.map = {}
    I.particles = {}
    I.landed = {}
    I.flashes = {}
end

---@return boolean
function View.IsIntroActive()
    return View.intro.active == true
end

--- 入场偏移：返回 dx, dy（世界单位）, k（0..1 入场进度） 或 "hidden"
---@param e table
---@return any, number?, number?, number?
IntroOffsetFor = function(e)
    local I = View.intro
    if not I.active or e == nil then return nil end
    local tau = I.t - (e.order - 1) * I.stepTime
    if tau < 0 then return "hidden" end
    if tau >= I.enterDur then return nil end
    local k = Util.Clamp01(tau / I.enterDur)
    local ease = 1 - (1 - k) * (1 - k) * (1 - k)
    local side = (e.camp == Settings.Camp.Blue) and -1 or 1
    return side * 4.6 * (1 - ease), math.sin(k * math.pi) * 0.80, k
end

--- 取某个玩家 id 的入场状态：nil=正常绘制 / "hidden"=尚未入场 / dx,dy,k=入场中
---@param playerId integer
---@return any, number?, number?, number?
function View.GetIntroState(playerId)
    local I = View.intro
    if not I.active then return nil end
    local e = I.map[playerId]
    if e == nil then return nil end
    return IntroOffsetFor(e)
end

--- 入场镜头焦点：当前正在入场的角色 x（镜头紧紧跟随，1 号 → ... → 6 号依次摇过去）
---@return number|nil
function View.GetIntroFocusX()
    local I = View.intro
    if not I.active or #I.entries == 0 then return nil end
    local idx = math.floor(I.t / I.stepTime) + 1
    if idx < 1 then idx = 1 elseif idx > #I.entries then idx = #I.entries end
    local e = I.entries[idx]
    local dx = 0
    local d = IntroOffsetFor(e)
    if type(d) == "number" then dx = d end
    return e.x + dx
end

-- 3x5 像素数字（入场序号 1..6：纯像素块手绘，不用矢量字）
local PIXEL_DIGITS = {
    [1] = { "010", "110", "010", "010", "111" },
    [2] = { "111", "001", "111", "100", "111" },
    [3] = { "111", "001", "111", "001", "111" },
    [4] = { "101", "101", "111", "001", "001" },
    [5] = { "111", "100", "111", "001", "111" },
    [6] = { "111", "100", "111", "101", "111" },
}

--- 画像素序号徽章（3x5 像素字放大，深色描边 + 果冻圆底）
---@param ctx NVGContextWrapper
---@param cx number
---@param cy number
---@param digit integer 1..6
---@param scale number
---@param alpha number 0..255
---@param camp integer 1 蓝 / 2 红
local function DrawPixelBadge(ctx, cx, cy, digit, scale, alpha, camp)
    if alpha <= 0 then return end
    local a = math.max(0, math.min(255, math.floor(alpha)))
    local R = 20 * scale
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy + 3 * scale, R)
    nvgFillColor(ctx, nvgRGBA(8, 24, 70, math.floor(a * 0.55)))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, R)
    if camp == Settings.Camp.Blue then
        nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cy - R, 0, cy + R,
            nvgRGBA(132, 228, 255, a), nvgRGBA(38, 138, 255, a)))
    else
        nvgFillPaint(ctx, nvgLinearGradient(ctx, 0, cy - R, 0, cy + R,
            nvgRGBA(255, 158, 172, a), nvgRGBA(255, 62, 100, a)))
    end
    nvgFill(ctx)
    nvgStrokeWidth(ctx, 2.6 * scale)
    nvgStrokeColor(ctx, camp == Settings.Camp.Blue
        and nvgRGBA(12, 76, 190, a) or nvgRGBA(176, 20, 62, a))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, cx - R * 0.22, cy - R * 0.34, R * 0.42)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, math.floor(a * 0.36)))
    nvgFill(ctx)

    local rows = PIXEL_DIGITS[digit] or PIXEL_DIGITS[1]
    local px = 3.4 * scale
    local ox = cx - 1.5 * px
    local oy = cy - 2.5 * px
    -- 先画深色 8 向像素描边，再画白色像素字
    for r = 1, 5 do
        local row = rows[r]
        for c = 1, 3 do
            if row:sub(c, c) == "1" then
                local bx = ox + (c - 1) * px
                local by = oy + (r - 1) * px
                nvgBeginPath(ctx)
                nvgRect(ctx, bx - 1.2 * scale, by - 1.2 * scale, px + 2.4 * scale, px + 2.4 * scale)
                nvgFillColor(ctx, nvgRGBA(14, 38, 96, a))
                nvgFill(ctx)
            end
        end
    end
    for r = 1, 5 do
        local row = rows[r]
        for c = 1, 3 do
            if row:sub(c, c) == "1" then
                local bx = ox + (c - 1) * px
                local by = oy + (r - 1) * px
                nvgBeginPath(ctx)
                nvgRect(ctx, bx, by, px + 0.2, px + 0.2)
                nvgFillColor(ctx, nvgRGBA(255, 255, 255, a))
                nvgFill(ctx)
            end
        end
    end
end

--- 入场序号徽章 + 落地像素闪光（画在角色之上）
function View.DrawIntroTags()
    local I = View.intro
    local ctx = View.ctx
    if ctx == nil or not I.active then return end
    local pxW = (Settings.IntroFx and Settings.IntroFx.px) or (2 / Settings.BasePpu)
    local fcfg = Settings.IntroFx.flash or {}
    for _, e in ipairs(I.entries) do
        local tau = I.t - (e.order - 1) * I.stepTime
        if tau >= -0.02 and tau < I.enterDur + 1.0 then
            local dx, dy = 0, 0
            local d1, d2 = IntroOffsetFor(e)
            if type(d1) == "number" then dx, dy = d1, d2 end
            local sx = View.ToScreenX(e.x + dx)
            local sy = View.ToScreenY(e.y + dy + 1.28)
            local alpha = 255
            local scale = 1.0
            if tau < 0.10 then
                local k = math.max(0, tau / 0.10)
                scale = 0.55 + 0.45 * k
                alpha = 255 * k
            elseif tau >= I.enterDur then
                local lk = (tau - I.enterDur) / 0.85
                scale = 1.0 + 0.25 * math.max(0, 1 - lk * 3)
                alpha = 255 * math.max(0, 1 - lk * lk)
            end
            local col = (e.camp == Settings.Camp.Blue) and { 150, 228, 255 } or { 255, 160, 172 }
            local spin = View.time * 1.6 + e.order * 0.7
            local tw = 0.65 + 0.35 * math.sin(View.time * 11 + e.order * 1.9)
            SpriteCache.DrawIntroFx("spark8", sx, sy - 26, pxW * 0.95 * (1 + 0.12 * tw), View.ppu, {
                rot = spin, tint = { col[1], col[2], col[3], math.floor(alpha * 0.9) },
            })
            SpriteCache.DrawIntroFx("twinkle", sx, sy - 26, pxW * 0.8 * (1 + 0.15 * tw), View.ppu, {
                rot = -spin * 1.4, tint = { 255, 250, 210, math.floor(alpha * 0.95) },
            })
            DrawPixelBadge(ctx, sx, sy - 26, e.order, scale, alpha, e.camp)
            -- 落地白闪：身体白罩 + 星芒爆闪，按 pulses 次数明暗交替，随 window 衰减；低端机整体跳过
            local fl = I.flashes[e.order]
            if fl ~= nil and not View.IsLowEndDevice() then
                local fwin = fcfg.window or 0.46
                local fpulses = fcfg.pulses or 2
                local fbody = fcfg.bodyAlpha or 0.80
                local fglow = fcfg.glowSize or 1.15
                local fk = fl.t / fwin
                if fk < 1 then
                    local pulse = math.max(0, math.sin(fk * fpulses * math.pi))
                    local fa = fbody * pulse * (1 - fk)
                    local fx = View.ToScreenX(fl.x)
                    local fy = View.ToScreenY(fl.y + 0.55)
                    local gr = fglow * View.ppu
                    SoftEllipse(ctx, fx, fy, gr, gr * 1.15, 255, 255, 255, math.floor(fa * 255))
                    SpriteCache.DrawIntroFx("spark8", fx, fy, pxW * (1.0 + 0.3 * pulse), View.ppu, {
                        rot = fl.t * 2.4, tint = { 255, 255, 255, math.floor(235 * pulse * (1 - fk)) },
                    })
                    SpriteCache.DrawIntroFx("twinkle", fx, fy - 14, pxW * 0.7, View.ppu, {
                        rot = -fl.t * 3.0, tint = { 255, 250, 210, math.floor(220 * pulse * (1 - fk)) },
                    })
                end
            end
            if tau >= I.enterDur then
                local lk = (tau - I.enterDur) / 0.55
                if lk < 1 then
                    local pxs = View.ToScreenX(e.x)
                    local pys = View.ToScreenY(e.y + 0.35)
                    local size = 1.1 + lk * 2.2
                    SpriteCache.DrawIntroFx("spark8", pxs, pys, pxW * size, View.ppu, {
                        rot = lk * 0.9, tint = { 255, 255, 255, math.floor(230 * (1 - lk) * (1 - lk)) },
                    })
                    SpriteCache.DrawIntroFx("twinkle", pxs, pys, pxW * size * 0.9, View.ppu, {
                        rot = -lk * 0.6, tint = { col[1], col[2], col[3], math.floor(240 * (1 - lk)) },
                    })
                end
            end
        end
    end
end

--- 入场像素粒子（星尘拖尾 / 速度线 / 落地雪尘）
function View.DrawIntroParticles()
    local I = View.intro
    if #I.particles == 0 then return end
    local pxW = (Settings.IntroFx and Settings.IntroFx.px) or (2 / Settings.BasePpu)
    for _, p in ipairs(I.particles) do
        local k = Util.Clamp01(p.t / p.life)
        local alpha = math.floor((p.alpha or 255) * (1 - k) * (1 - k * 0.4))
        if alpha > 0 then
            local c = p.color
            SpriteCache.DrawIntroFx(p.kind, View.ToScreenX(p.x), View.ToScreenY(p.y),
                pxW * (p.px or 1.0) * (1 - k * 0.25), View.ppu, {
                rot = p.rot or 0, tint = { c[1], c[2], c[3], alpha },
            })
        end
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

        -- 手绘像素雪屋基地（BlueBase/RedBase 120x62 像素画，最近邻放大保持黑描边像素块；
        -- 由 assets/generators/gen_bases.py 生成：积雪屋顶 + 冰凌 + 阵营旗 + 暖光门窗 + 墙脚雪堆）
        local path = b.camp == Settings.Camp.Blue
            and Settings.Textures.BlueBase or Settings.Textures.RedBase
        SpriteCache.Draw(path, sx, sy, View.ppu)

        -- 前景压雪雪条（BaseSkirt 140x18）：画在基地**前面**，把基地底边彻底埋进雪里，
        -- 解决「基地悬空 / 底边一条硬黑线」。位置：基地贴图中心向下 21 源像素 = 世界 y -0.93。
        -- 贴图未就绪时自动跳过，不影响基地本体显示。
        local skirtPath = Settings.Textures.BaseSkirt
        if skirtPath ~= nil and SpriteCache.Get(skirtPath) >= 0 then
            SpriteCache.Draw(skirtPath, sx, View.ToScreenY(b.data.y - 0.93), View.ppu)
        end

        -- 冰屋门洞暖光：像屋里生了火，轻微呼吸闪烁（蓝方门朝右，红方门朝左）
        -- 120x62 基地贴图的世界尺寸为 240/45 x 124/45，门洞中心在贴图中心偏内 8 源像素、
        -- 偏下 19 源像素：世界偏移 x = ±8*2/45 ≈ ±0.36，y = -19*2/45 ≈ -0.84。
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

--- 背帽表现：奔跑摇摆 + 捡帽落头回弹（只影响绘制层的像素格整格平移/上颠，不改节点位置、碰撞与规则）
--- 像素画不旋转：摆动/回弹全部按源像素格（texel）整数倍平移实现，避免最近邻采样把 1px 黑描边栅格化成两层。
---@param owner integer 背着帽子的玩家 id
---@param index integer 该玩家帽堆里的第几顶（从 1 开始）
---@param t number 绘制时间（View.time）
---@return number shiftX 水平位移（世界单位，向右为正；为源像素格整数倍）
---@return number bobY 上颠位移（世界单位，向上为正；为源像素格整数倍）
function View.CarriedHatSway(owner, index, t)
    local HB = Settings.HatBody
    local fx = View.playerFx[owner]
    if HB == nil or fx == nil then return 0, 0 end
    local sway = math.max(0, math.min(1, fx.sway or 0))
    local pop = math.max(0, math.min(1, fx.hatPop or 0))
    if sway <= 0 and pop <= 0 then return 0, 0 end
    local size = HB.Size or (38 / Settings.BasePpu)
    local drawScale = HB.DrawScale or 1.0
    local texel = size * drawScale / 38   -- 一源像素格的世界尺寸（帽子贴图 38x38）
    local freq = HB.SwayFreq or 13.0
    local idx = math.max(1, index or 1)
    local tier = 1 + 0.5 * math.min(idx - 1, 3)   -- 越靠上的帽子摆幅越大（叠帽甩尾感）
    local shiftT, hopT = 0, 0
    if sway > 0 then
        -- 走动左右摇摆（逐顶相位递增）：帽子始终居中戴在头顶，只做轻微左右摆动 + 上颠；
        -- 不再往速度反方向拖尾（之前 1 格拖尾 + 摆动叠加，奔跑时整摞帽子看起来像被甩在身后）。
        local phase = t * freq + owner * 1.3 + (idx - 1) * 0.55
        local swing = math.sin(phase) * (HB.SwayShiftTexels or 2.2) * tier * 0.62 * sway
        shiftT = swing
        hopT = math.abs(math.sin(t * freq * 0.5 + owner * 0.7 + (idx - 1) * 0.3))
            * (HB.SwayHopTexels or 0.9) * sway
    end
    if pop > 0 then
        -- 回弹：左右急摇 + 上颠，从 0 相位起步（不瞬间跳位），幅度按 pop² 衰减
        local popT = (1 - pop) * (HB.PopTime or 0.36)
        local p2 = pop * pop
        shiftT = shiftT + math.sin(popT * 26.0 + (idx - 1) * 0.45) * (HB.PopShiftTexels or 2.4) * p2
        hopT = hopT + math.abs(math.sin(popT * 17.0)) * (HB.PopHopTexels or 1.2) * p2
    end
    -- 量化到整源像素格：整顶帽子按格跳动，像素网格不抖动、描边不重影
    return math.floor(shiftT + 0.5) * texel, math.floor(hopT + 0.5) * texel
end

---@param ents table
function View.DrawHats(ents)
    local ctx = View.ctx
    -- 背帽按「主人玩家节点」的当前同步位置重算头顶坐标：
    -- 服务端 LockHats 在物理步进前锁定，帽子节点会落后玩家一帧；联机客户端不跑物理，
    -- 无法像单机那样在渲染前重锁节点，直接读帽子节点会看起来戴在身后。
    -- 绘制层统一按玩家当前位置 + 叠帽几何计算，单机/联机都同帧对齐在头顶。
    local playerNodes = {}
    for _, pn in ipairs(ents.players) do
        playerNodes[GetNum(pn, "PlayerId", 0)] = pn
    end
    local carriedByOwner = {}
    for _, n in ipairs(ents.hats) do
        if GetBool(n, Settings.VARS.Carried, false) then
            local owner = GetNum(n, Settings.VARS.Owner, 0)
            local list = carriedByOwner[owner]
            if list == nil then
                list = {}
                carriedByOwner[owner] = list
            end
            list[#list + 1] = n
        end
    end
    local stackSlot = {}
    for _, list in pairs(carriedByOwner) do
        table.sort(list, function(a, b)
            return a.position2D.y < b.position2D.y
        end)
        for i, n in ipairs(list) do
            stackSlot[n] = i - 1
        end
    end
    for _, n in ipairs(ents.hats) do
        local carried = GetBool(n, Settings.VARS.Carried, false)
        local ownerId = carried and GetNum(n, Settings.VARS.Owner, 0) or 0
        local pos = n.position2D
        if carried then
            local pn = playerNodes[ownerId]
            local list = carriedByOwner[ownerId]
            if pn ~= nil and list ~= nil then
                local ppos = pn.position2D
                local charId = GetStr(pn, Settings.VARS.CharId, "lazi")
                local baseY = Settings.CarriedHatStack(charId, #list)
                local hy = ppos.y + baseY + Settings.Carry.StackOffsetY * (stackSlot[n] or 0)
                pos = { x = ppos.x, y = hy }
            end
        end
        local sx = View.ToScreenX(pos.x)
        local sy = View.ToScreenY(pos.y)
        local camp = GetNum(n, Settings.VARS.HatCamp, Settings.Camp.Middle)
        local golden = GetBool(n, Settings.VARS.Golden, false)
        local hovering = GetBool(n, "Hover", false)
        local hatPath = View.HatPathFor(ents, n)
        -- 绘制缩放走 Settings.HatBody.DrawScale（物理碰撞盒不变，只改表现尺寸）
        local drawScale = (Settings.HatBody and Settings.HatBody.DrawScale) or 1.0
        -- 背在头上的帽子：已按主人玩家当前位置算好头顶坐标，只在绘制层加整像素格摇摆 + 捡帽回弹（不旋转贴图）
        local drawX, drawY = sx, sy
        if carried then
            local idx = (stackSlot[n] or 0) + 1
            local shiftX, bobY = View.CarriedHatSway(ownerId, idx, View.time)
            drawX = sx + shiftX * View.ppu
            drawY = sy - bobY * View.ppu
        elseif hovering then
            -- 悬空帽：按物理节点位置居中绘制（不贴地），带一圈冷色微光
            drawScale = (Settings.HatBody and Settings.HatBody.DrawScale) or drawScale
        else
            -- 掉在地上的帽子：碰撞盒半高 0.42 是按原始贴图尺寸定的，而贴图按 DrawScale 缩小后
            -- 半高只有 ≈0.26 —— 直接按物理中心画，帽底会比地面高出 ≈0.16 世界单位（看着像悬空）。
            -- 所以地上帽子改用 GroundDrawScale，并把贴图底边对齐到碰撞盒底边。
            drawScale = (Settings.HatBody and Settings.HatBody.GroundDrawScale) or drawScale
            local ws = SpriteCache.WorldSize[hatPath]
            local visHalf = ((ws and ws[2]) or (38 / Settings.BasePpu)) * 0.5 * drawScale
            local colliderHalf = (Settings.HatBody and Settings.HatBody.ColliderHalf) or 0.42
            -- 贴图最底下还有 1 个透明像素行，额外补 1/45 世界单位让帽檐真正贴地
            drawY = sy + (math.max(0, colliderHalf - visHalf) + (1 / Settings.BasePpu) * drawScale) * View.ppu
        end

        -- 掉在雪地上的散帽：脚下一点软阴影，帽子不再像浮在空中
        if not carried and not hovering and camp == Settings.Camp.Middle then
            local colliderHalf = (Settings.HatBody and Settings.HatBody.ColliderHalf) or 0.42
            SoftEllipse(ctx, sx, sy + colliderHalf * View.ppu, 0.30 * View.ppu, 0.07 * View.ppu,
                12, 30, 64, 78)
        end
        if hovering and not carried then
            Glow(ctx, sx, sy, 0.66 * drawScale * View.ppu, 170, 212, 255, 44)
        end

        -- 加时金帽：金色光晕 + 环绕的像素四角星（一眼就能认出来）
        if golden then
            local pulse = 0.75 + 0.25 * math.sin(View.time * 6.0)
            Glow(ctx, drawX, drawY, 1.15 * drawScale * View.ppu, 255, 206, 70, math.floor(95 * pulse))
            for i = 1, 5 do
                local a = View.time * 2.4 + i * (math.pi * 2 / 5)
                local rr = (0.62 + 0.08 * math.sin(View.time * 5 + i)) * drawScale * View.ppu
                local px, py = drawX + math.cos(a) * rr, drawY + math.sin(a) * rr
                local tw = 0.5 + 0.5 * math.sin(View.time * 9 + i * 1.9)
                local rot = math.floor(View.time * 2.2 + i) * (math.pi * 0.5)
                DrawFxStar(px, py, 14 + tw * 12, { 255, 240, 170 }, math.floor(110 + 145 * tw), rot)
            end
        end

        -- 原工程帽子不染色（保持各自帽皮原色），只有加时赛的金帽统一染金色便于辨识
        local tint = golden and { 255, 215, 64, 255 } or nil

        SpriteCache.Draw(hatPath, drawX, drawY, View.ppu, {
            tint = tint,
            alpha = carried and 0.98 or 1.0,
            scale = drawScale,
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
---@param hats? integer 当前背帽数（用于捡到帽子时触发落头回弹）
local function UpdatePlayerFx(playerId, pos, grounded, stunned, dt, charging, hats)
    hats = hats or 0
    local fx = View.playerFx[playerId]
    if fx == nil then
        fx = { x = pos.x, y = pos.y, grounded = grounded, dustT = 0, frame = View.frameId,
            sway = 0, hats = hats, hatPop = 0 }
        View.playerFx[playerId] = fx
        return
    end
    if fx.frame == View.frameId then return end
    fx.frame = View.frameId

    local dx, dy = pos.x - fx.x, pos.y - fx.y
    local prevGrounded = fx.grounded
    fx.x, fx.y, fx.grounded = pos.x, pos.y, grounded
    if dt <= 0 or dt > 0.1 then return end
    local HB = Settings.HatBody
    -- 新背上一顶帽子：落头瞬间摇一下（只做绘制层回弹，不改位置/规则）
    if hats > (fx.hats or 0) then fx.hatPop = 1.0 end
    fx.hats = hats
    if (fx.hatPop or 0) > 0 then
        fx.hatPop = math.max(0, fx.hatPop - dt / ((HB and HB.PopTime) or 0.36))
    end
    -- 开局传送 / 重开回到出生点：直接更新位置，不喷粒子
    if dx * dx + dy * dy > 9.0 then
        fx.sway = 0
        return
    end

    local vx, vy = dx / dt, dy / dt
    fx.vx = vx
    -- 背帽摇摆幅度：随水平速度增大，停下/眩晕时平滑回正（只影响绘制层旋转/轻颠）
    local targetSway = math.min(1, math.abs(vx) / ((HB and HB.SwayMaxSpeed) or 5.0))
    if stunned then targetSway = 0 end
    local curSway = fx.sway or 0
    fx.sway = curSway + (targetSway - curSway) * math.min(1, dt * ((HB and HB.SwaySmooth) or 12.0))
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
    -- 像素画旋转量化：与飞行雪球一致，按 90° 步进翻转（4 个朝向），像素格始终对齐，避免锯齿描边
    local quarter = math.pi * 0.5
    local spin = -t * math.rad(Settings.Snowball.RotateSpeed) * (0.55 + 0.55 * ratio)
    local qRot = math.floor(spin / quarter + 0.5) * quarter
    SpriteCache.DrawRect(Settings.Textures.SnowBall, frames[fi], ox, oy + bob, world, world, ppu, {
        rot = qRot ~= 0 and qRot or nil,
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

-- ============================================================================
-- 受击积雪表现（纯绘制层，不改规则）：被雪球打中 → 身上积雪逐层变多 → 满身雪变成雪人
-- 全部按角色 32x32 源像素格（u = 角色一格在屏幕上的像素）绘制，保持像素块硬边。
-- 雪块由椭圆雪团叠加成 4 档（0.2 / 0.4 / 0.6 / 0.8 积雪比例），模块加载时预生成像素掩码：
-- 每档统一外轮廓深蓝描边 + 下沿冷蓝阴影 + 白色雪面 + 顶沿高光，避免多块雪团之间出现内部描边。
-- ============================================================================
-- { 中心x, 中心y, 半径x, 半径y, 至少需要多少积雪比例(0..1) }（坐标在 32x32 角色源像素格内）
local SNOW_BLOBS = {
    -- 0.20（掉 1 格血）：头顶斜雪帽 + 左肩 + 右胸小撮 + 左脚面 + 零星雪屑
    { 11.0,  8.3, 4.4, 1.9, 0.20 },
    { 20.4,  7.2, 3.5, 1.4, 0.20 },
    {  8.3, 16.4, 1.9, 2.8, 0.20 },
    { 22.7, 15.2, 1.9, 2.5, 0.20 },
    { 12.0, 28.3, 1.8, 1.2, 0.20 },
    { 21.8, 20.1, 1.1, 1.3, 0.20 },
    { 10.7, 24.7, 1.0, 1.2, 0.20 },
    -- 0.40（掉 2 格血）：雪帽盖过额顶 + 两侧垂边冰凌 + 肩背成片 + 右脚背
    { 14.8,  8.0, 5.3, 2.3, 0.40 },
    { 21.2,  8.4, 3.9, 2.1, 0.40 },
    {  9.0, 10.7, 1.5, 2.3, 0.40 },
    { 10.2, 10.9, 1.0, 1.6, 0.40 },
    { 19.2, 10.3, 0.9, 1.4, 0.40 },
    {  9.3, 20.2, 2.4, 3.0, 0.40 },
    { 12.7, 13.5, 2.8, 2.2, 0.40 },
    { 21.4, 21.0, 2.3, 2.8, 0.40 },
    { 20.6, 29.2, 2.2, 1.6, 0.40 },
    -- 0.60（掉 3 格血）：宽雪帽 + 两侧冰凌垂边 + 胸腹大片 + 左右腿
    { 16.0,  8.8, 8.4, 2.6, 0.60 },
    { 10.2, 11.3, 3.0, 2.3, 0.60 },
    { 22.6, 10.9, 2.9, 2.4, 0.60 },
    {  8.1, 12.4, 1.3, 1.8, 0.60 },
    {  9.6, 12.9, 1.0, 1.8, 0.60 },
    { 14.6, 11.1, 1.0, 1.3, 0.60 },
    { 20.0, 12.5, 1.1, 1.7, 0.60 },
    { 16.0, 15.4, 4.4, 3.3, 0.60 },
    { 10.5, 22.9, 2.8, 3.1, 0.60 },
    { 20.5, 24.4, 2.8, 2.8, 0.60 },
    { 14.8, 27.7, 2.5, 2.2, 0.60 },
    -- 0.80（掉 4 格血）：近乎雪人，只露胸腹一块底色与脚底
    { 15.8, 19.1, 6.1, 4.1, 0.80 },
    { 12.0, 25.6, 3.1, 2.5, 0.80 },
    { 20.4, 27.1, 3.1, 2.5, 0.80 },
    { 23.2, 12.9, 1.6, 2.2, 0.80 },
    {  8.0, 12.6, 1.5, 2.0, 0.80 },
    {  8.6, 15.6, 1.7, 2.2, 0.80 },
    { 23.3, 17.4, 1.5, 2.3, 0.80 },
    { 15.8, 25.3, 3.8, 2.2, 0.80 },
}

local SNOW_TIERS = { 0.20, 0.40, 0.60, 0.80 }
local SNOW_GRID = 32

--- 预生成某一档积雪的像素分组（{ outline, deep, mid, base, hi }，每组为 {x, y, ...} 扁平表）
---@param tier number
---@return table
local function BuildSnowMask(tier)
    local active = {}
    for y = 0, SNOW_GRID - 1 do
        active[y] = {}
        for x = 0, SNOW_GRID - 1 do active[y][x] = false end
    end
    for _, b in ipairs(SNOW_BLOBS) do
        if tier + 1e-6 >= b[5] then
            local cx, cy, rx, ry = b[1], b[2], b[3], b[4]
            local x0 = math.max(0, math.floor(cx - rx - 1))
            local x1 = math.min(SNOW_GRID - 1, math.ceil(cx + rx + 1))
            local y0 = math.max(0, math.floor(cy - ry - 1))
            local y1 = math.min(SNOW_GRID - 1, math.ceil(cy + ry + 1))
            for y = y0, y1 do
                for x = x0, x1 do
                    local dx = (x + 0.5 - cx) / rx
                    local dy = (y + 0.5 - cy) / ry
                    if dx * dx + dy * dy <= 1.0 then active[y][x] = true end
                end
            end
        end
    end
    local function inGrid(x, y)
        return x >= 0 and x < SNOW_GRID and y >= 0 and y < SNOW_GRID and active[y][x]
    end
    local outline, deep, mid, base, hi, frost = {}, {}, {}, {}, {}, {}
    for y = 0, SNOW_GRID - 1 do
        for x = 0, SNOW_GRID - 1 do
            if active[y][x] then
                local below = inGrid(x, y + 1)
                local above = inGrid(x, y - 1)
                local below2 = inGrid(x, y + 2)
                local right = inGrid(x + 1, y)
                -- 洞口/断崖边：外沿 1 格画深蓝描边
                if not inGrid(x - 1, y) or not inGrid(x + 1, y) or not above or not below then
                    if not inGrid(x - 1, y) then outline[#outline + 1] = x - 0.32; outline[#outline + 1] = y - 0.32 end
                    if not inGrid(x + 1, y) then outline[#outline + 1] = x + 1 - 0.32; outline[#outline + 1] = y - 0.32 end
                    if not above then outline[#outline + 1] = x - 0.32; outline[#outline + 1] = y - 1 - 0.32 end
                    if not below then outline[#outline + 1] = x - 0.32; outline[#outline + 1] = y + 1 - 0.32 end
                end
                if not below then
                    deep[#deep + 1] = x; deep[#deep + 1] = y
                elseif not below2 then
                    mid[#mid + 1] = x; mid[#mid + 1] = y
                elseif not right then
                    mid[#mid + 1] = x; mid[#mid + 1] = y
                elseif (x * 7 + y * 13) % 19 == 0 then
                    -- 雪面细碎冰晶颗粒（低对比冷蓝点，避免大片纯白太平）
                    frost[#frost + 1] = x; frost[#frost + 1] = y
                elseif not above then
                    hi[#hi + 1] = x; hi[#hi + 1] = y
                else
                    base[#base + 1] = x; base[#base + 1] = y
                end
            end
        end
    end
    -- 顶沿高光也保留在白色雪面上（above 外侧那一格）
    for y = 0, SNOW_GRID - 1 do
        for x = 0, SNOW_GRID - 1 do
            if active[y][x] and not inGrid(x, y - 1) then
                hi[#hi + 1] = x; hi[#hi + 1] = y
            end
        end
    end
    return { outline = outline, deep = deep, mid = mid, base = base, hi = hi, frost = frost }
end

local SNOW_MASKS = {}
for i, tier in ipairs(SNOW_TIERS) do SNOW_MASKS[i] = BuildSnowMask(tier) end

--- 按扁平像素表批量绘制一个颜色组（单 path 多矩形，减少 NanoVG 状态切换）
---@param ctx any
---@param x0 number
---@param y0 number
---@param u number
---@param list table
---@param r number
---@param g number
---@param b number
---@param a number
local function FillSnowPixels(ctx, x0, y0, u, list, r, g, b, a)
    if #list == 0 then return end
    nvgBeginPath(ctx)
    local sz = u + 0.5
    for i = 1, #list, 2 do
        nvgRect(ctx, x0 + list[i] * u, y0 + list[i + 1] * u, sz, sz)
    end
    nvgFillColor(ctx, nvgRGBA(r, g, b, a))
    nvgFill(ctx)
end

---@param ctx any
---@param sx number 角色屏幕中心 x
---@param sy number 角色屏幕中心 y
---@param u number 1 源像素格在屏幕上的边长
---@param snow number 积雪比例 0..1
local function DrawSnowCover(ctx, sx, sy, u, snow)
    if snow <= 0.01 then return end
    local idx = 0
    for i, tier in ipairs(SNOW_TIERS) do
        if snow + 1e-6 >= tier then idx = i end
    end
    if idx == 0 then return end
    local m = SNOW_MASKS[idx]
    local x0, y0 = sx - 16 * u, sy - 16 * u
    FillSnowPixels(ctx, x0, y0, u, m.outline, 22, 36, 74, 220)
    FillSnowPixels(ctx, x0, y0, u, m.deep, 150, 192, 240, 255)
    FillSnowPixels(ctx, x0, y0, u, m.mid, 198, 224, 252, 255)
    FillSnowPixels(ctx, x0, y0, u, m.base, 241, 248, 255, 255)
    FillSnowPixels(ctx, x0, y0, u, m.frost, 214, 234, 255, 255)
    FillSnowPixels(ctx, x0, y0, u, m.hi, 255, 255, 255, 255)
    -- 高阶积雪上点缀像素冰晶闪光（沿源像素格对齐的十字小星，两颗错相闪烁；不抢角色主体）
    if idx >= 2 then
        local glints = { { 11, 9 }, { 21, 12 } }
        for k, sp in ipairs(glints) do
            local a = math.floor(110 + 135 * (0.5 + 0.5 * math.sin(View.time * 4.2 + k * 2.4)))
            local gx, gy = sp[1], sp[2]
            local px, py = x0 + gx * u, y0 + gy * u
            local sz = u + 0.5
            nvgBeginPath(ctx)
            nvgRect(ctx, px - u, py, sz, sz)
            nvgRect(ctx, px + u, py, sz, sz)
            nvgRect(ctx, px, py - u, sz, sz)
            nvgRect(ctx, px, py + u, sz, sz)
            nvgFillColor(ctx, nvgRGBA(210, 240, 255, a))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgRect(ctx, px, py, sz, sz)
            nvgFillColor(ctx, nvgRGBA(255, 255, 255, math.floor(a * 0.95)))
            nvgFill(ctx)
        end
    end
end

--- 满身雪时的雪人形态（替代角色贴图）：两个雪球 + 煤眼 + 胡萝卜鼻 + 红围巾 + 纽扣 + 树枝手
---@param ctx any
---@param sx number
---@param sy number
---@param u number
---@param facing number 1 朝右 / -1 朝左（胡萝卜鼻、围巾尾随朝向镜像）
local function DrawSnowman(ctx, sx, sy, u, facing)
    local x0, y0 = sx - 16 * u, sy - 16 * u
    local function BallHit(gx, gy)
        local cx, cy = gx + 0.5, gy + 0.5
        local dx, dy = cx - 16, cy - 24.5
        if dx * dx + dy * dy <= 7.0 * 7.0 then return 1, dx, dy end
        dx, dy = cx - 16, cy - 12.0
        if dx * dx + dy * dy <= 4.9 * 4.9 then return 2, dx, dy end
        return nil
    end
    local outline, white, shade = {}, {}, {}
    for gy = 0, 31 do
        for gx = 0, 31 do
            local ball, dx, dy = BallHit(gx, gy)
            if ball ~= nil then
                local edge = (BallHit(gx - 1, gy) == nil) or (BallHit(gx + 1, gy) == nil)
                    or (BallHit(gx, gy - 1) == nil) or (BallHit(gx, gy + 1) == nil)
                if edge then
                    outline[#outline + 1] = gx; outline[#outline + 1] = gy
                else
                    local r = ball == 1 and 7.0 or 4.9
                    local k = (dx + dy) / (r * 1.4142)
                    if k > 0.34 or dy > r * 0.62 then
                        shade[#shade + 1] = gx; shade[#shade + 1] = gy
                    else
                        white[#white + 1] = gx; white[#white + 1] = gy
                    end
                end
            end
        end
    end
    local function FillList(list, grow, r, g, b, a)
        if #list == 0 then return end
        nvgBeginPath(ctx)
        local sz = (1 + grow * 2) * u
        for i = 1, #list, 2 do
            nvgRect(ctx, x0 + (list[i] - grow) * u, y0 + (list[i + 1] - grow) * u, sz + 0.5, sz + 0.5)
        end
        nvgFillColor(ctx, nvgRGBA(r, g, b, a))
        nvgFill(ctx)
    end
    FillList(outline, 0.16, 18, 32, 68, 255)
    FillList(white, 0, 247, 252, 255, 255)
    FillList(shade, 0, 199, 224, 250, 255)

    local function R(gx, gy, gw, gh, r, g, b, a)
        nvgBeginPath(ctx)
        nvgRect(ctx, x0 + gx * u, y0 + gy * u, gw * u + 0.5, gh * u + 0.5)
        nvgFillColor(ctx, nvgRGBA(r, g, b, a or 255))
        nvgFill(ctx)
    end
    local function M(gx, gy, gw, gh, r, g, b, a)
        if facing >= 0 then R(gx, gy, gw, gh, r, g, b, a)
        else R(32 - gx - gw, gy, gw, gh, r, g, b, a) end
    end
    local CR, CG, CB = 22, 34, 66
    -- 眼睛（煤块 + 高光）
    R(12.5, 9.4, 1.8, 1.9, CR, CG, CB)
    R(17.7, 9.4, 1.8, 1.9, CR, CG, CB)
    R(12.9, 9.8, 0.6, 0.6, 255, 255, 255)
    R(18.1, 9.8, 0.6, 0.6, 255, 255, 255)
    -- 胡萝卜鼻子（朝面朝方向伸出）
    M(15.6, 11.9, 2.4, 1.2, 244, 138, 40)
    M(15.6, 11.9, 2.2, 0.4, 255, 184, 92)
    M(17.9, 12.2, 1.1, 0.7, 224, 106, 28)
    -- 嘴（煤渣小弧线）
    R(13.0, 13.8, 0.9, 0.9, CR, CG, CB)
    R(14.6, 14.8, 0.9, 1.0, CR, CG, CB)
    R(16.3, 15.2, 1.0, 1.0, CR, CG, CB)
    R(17.9, 14.4, 0.9, 0.9, CR, CG, CB)
    -- 红围巾（绕颈 + 垂下的一截）
    R(10.9, 16.5, 5.0, 1.2, 214, 56, 72)
    R(15.7, 16.8, 4.0, 1.2, 214, 56, 72)
    R(19.5, 16.5, 2.2, 1.2, 200, 46, 62)
    R(11.3, 16.7, 9.8, 0.35, 244, 120, 122)
    M(20.0, 17.7, 1.7, 3.8, 200, 46, 62)
    M(20.0, 21.5, 1.7, 0.7, 246, 238, 226)
    -- 纽扣
    R(15.2, 20.2, 1.7, 1.7, CR, CG, CB)
    R(15.2, 23.6, 1.7, 1.7, CR, CG, CB)
    R(15.2, 27.0, 1.7, 1.7, CR, CG, CB)
    -- 树枝手臂（左右对称像素阶梯 + 枝杈）
    local TR, TG, TB = 118, 76, 42
    for i = 0, 3 do
        R(8.6 - i * 1.35, 20.4 - i * 1.35, 1.35, 1.35, TR, TG, TB)
        R(22.05 + i * 1.35, 20.4 - i * 1.35, 1.35, 1.35, TR, TG, TB)
    end
    R(3.3, 15.9, 1.4, 1.2, TR, TG, TB)
    R(27.3, 15.9, 1.4, 1.2, TR, TG, TB)
end

--- 8 向深色描边文字（世界/头顶 HUD 小字用；与 Hud.lua 的 OutlineText 同风格但独立实现）
---@param ctx any
---@param x number
---@param y number
---@param text string
---@param fill table {r,g,b,a?}
---@param outline table {r,g,b,a?}
---@param thick number
local function DrawOutlinedText(ctx, x, y, text, fill, outline, thick)
    thick = thick or 2
    nvgFillColor(ctx, nvgRGBA(outline[1], outline[2], outline[3], outline[4] or 255))
    for _, d in ipairs({
        { -thick, 0 }, { thick, 0 }, { 0, -thick }, { 0, thick },
        { -thick * 0.75, -thick * 0.75 }, { thick * 0.75, -thick * 0.75 },
        { -thick * 0.75, thick * 0.75 }, { thick * 0.75, thick * 0.75 },
    }) do
        nvgText(ctx, x + d[1], y + d[2], text, nil)
    end
    nvgFillColor(ctx, nvgRGBA(fill[1], fill[2], fill[3], fill[4] or 255))
    nvgText(ctx, x, y, text, nil)
end

--- 玩家头顶生命条：5 格像素血格（红色血格 + 深蓝空槽；外框按自己金 / 蓝方天蓝 / 红方亮红）
---@param ctx any
---@param sx number 玩家屏幕 x
---@param bottomY number 血条外框底边屏幕 y
---@param hp number 当前生命
---@param hpMax number 最大生命
---@param camp number 阵营（蓝 / 红）
---@param isMe boolean 是否本地玩家
local function DrawHeadHpBar(ctx, sx, bottomY, hp, hpMax, camp, isMe)
    hpMax = math.max(1, math.floor(hpMax or 5))
    hp = math.max(0, math.min(hpMax, math.floor(hp or 0)))
    local cellW, cellH, gap, pad = 11, 7, 1, 2
    local innerW = hpMax * cellW + (hpMax - 1) * gap
    local innerH = cellH
    local bw, bh = innerW + pad * 2, innerH + pad * 2
    local bx = math.floor(sx - bw * 0.5 + 0.5)
    local by = math.floor(bottomY - bh + 0.5)
    local rim
    if isMe then rim = { 255, 217, 77, 250 }
    elseif camp == Settings.Camp.Blue then rim = { 86, 176, 255, 245 }
    else rim = { 255, 96, 112, 245 } end
    -- 1px 深色外描边 + 2px 阵营/自己色框 + 深色底槽
    nvgBeginPath(ctx)
    nvgRect(ctx, bx - 3, by - 3, bw + 6, bh + 6)
    nvgFillColor(ctx, nvgRGBA(10, 12, 30, 200))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, bx - 2, by - 2, bw + 4, bh + 4)
    nvgFillColor(ctx, nvgRGBA(rim[1], rim[2], rim[3], rim[4]))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, bx, by, bw, bh)
    nvgFillColor(ctx, nvgRGBA(16, 22, 48, 248))
    nvgFill(ctx)
    local low = hp > 0 and hp <= 1
    local pulse = 0.5 + 0.5 * math.sin(View.time * 9.0)
    for i = 1, hpMax do
        local cx = bx + pad + (i - 1) * (cellW + gap)
        local cy = by + pad
        if i <= hp then
            local fr, fg, fb = 255, 92, 108
            if low then
                fr = 255
                fg = math.floor(96 + 74 * pulse)
                fb = math.floor(106 + 62 * pulse)
            end
            nvgBeginPath(ctx)
            nvgRect(ctx, cx, cy, cellW, cellH)
            nvgFillColor(ctx, nvgRGBA(fr, fg, fb, 255))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgRect(ctx, cx, cy, cellW, 2)
            nvgFillColor(ctx, nvgRGBA(255, 202, 208, 245))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgRect(ctx, cx, cy + cellH - 1, cellW, 1)
            nvgFillColor(ctx, nvgRGBA(188, 40, 66, 245))
            nvgFill(ctx)
        else
            nvgBeginPath(ctx)
            nvgRect(ctx, cx, cy, cellW, cellH)
            nvgFillColor(ctx, nvgRGBA(42, 48, 90, 255))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgRect(ctx, cx, cy, cellW, 1)
            nvgFillColor(ctx, nvgRGBA(62, 70, 116, 255))
            nvgFill(ctx)
        end
    end
    -- 血量数字（深色粗描边 + 暖白字；剩 1 格血脉冲发红）
    nvgFontSize(ctx, 12)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    local txt = string.format("%d/%d", hp, hpMax)
    local tr, tg, tb = 255, 246, 238
    if low then
        tr = 255
        tg = math.floor(170 + 60 * pulse)
        tb = math.floor(150 + 50 * pulse)
    end
    DrawOutlinedText(ctx, bx + bw + 6, by + bh * 0.5 + 1, txt,
        { tr, tg, tb }, { 12, 12, 34 }, 2)
end

--- 倒地雪人头顶：复活倒计时牌（剩余秒数 + 进度细条）
---@param ctx any
---@param sx number
---@param bottomY number 牌底边屏幕 y
---@param rt number 剩余复活秒数
---@param isMe boolean
local function DrawHeadRespawn(ctx, sx, bottomY, rt, isMe)
    rt = math.max(0, rt or 0)
    local txt = string.format(Text.hudRespawnWorldFormat, math.max(0, math.ceil(rt * 10) / 10))
    nvgFontSize(ctx, 13)
    nvgFontFace(ctx, "sans")
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local tw = nvgTextBounds(ctx, 0, 0, txt, nil) or (#txt * 13)
    local bw, bh = math.floor(tw + 18), 24
    local bx = math.floor(sx - bw * 0.5 + 0.5)
    local by = math.floor(bottomY - bh + 0.5)
    nvgBeginPath(ctx)
    nvgRect(ctx, bx + 2, by + 2, bw, bh)
    nvgFillColor(ctx, nvgRGBA(10, 10, 26, 160))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, bx, by, bw, bh)
    nvgFillColor(ctx, nvgRGBA(24, 26, 60, 245))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, bx, by, bw, bh)
    nvgStrokeWidth(ctx, 2)
    if isMe then
        nvgStrokeColor(ctx, nvgRGBA(255, 217, 77, 240))
    else
        nvgStrokeColor(ctx, nvgRGBA(184, 196, 240, 220))
    end
    nvgStroke(ctx)
    local trackW = bw - 8
    local frac = Util.Clamp01(1 - rt / math.max(0.001, Settings.Health.RespawnDelay))
    nvgBeginPath(ctx)
    nvgRect(ctx, bx + 4, by + bh - 6, trackW, 3)
    nvgFillColor(ctx, nvgRGBA(10, 18, 42, 235))
    nvgFill(ctx)
    local fw = math.floor(trackW * frac + 0.5)
    if fw > 0 then
        nvgBeginPath(ctx)
        nvgRect(ctx, bx + 4, by + bh - 6, fw, 3)
        nvgFillColor(ctx, nvgRGBA(255, 217, 77, 250))
        nvgFill(ctx)
    end
    nvgFontSize(ctx, 13)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(255, 242, 210, 255))
    nvgText(ctx, sx, by + 9, txt)
end

---@param ents table
function View.DrawPlayers(ents)
    local ctx = View.ctx
    local sheet = Settings.CharacterSheet
    local maxHp = Settings.Health.MaxHP
    local snowU = sheet.WorldSize / 32 * View.ppu

    for _, n in ipairs(ents.players) do
        local pos = n.position2D
        local playerId = GetNum(n, "PlayerId", 0)
        local camp = GetNum(n, Settings.VARS.Camp, 1)

        -- 开局入场演出：未轮到入场的角色隐藏；入场中的角色叠加入场位移（只影响绘制，不改物理位置）
        local introDx, introDy = 0, 0
        local introState, odx, ody = View.GetIntroState(playerId)
        if introState == "hidden" then
            goto continue_player
        elseif type(odx) == "number" then
            introDx, introDy = odx, ody
        end

        local sx = View.ToScreenX(pos.x + introDx)
        local sy = View.ToScreenY(pos.y + introDy)

        local charId = GetStr(n, Settings.VARS.CharId, "lazi")
        local facing = GetNum(n, Settings.VARS.Facing, 1)
        local stunned = GetBool(n, Settings.VARS.Stunned, false)
        local downed = GetBool(n, Settings.VARS.Down, false)
        local anim = GetStr(n, "Anim", "Idle")
        local isBot = GetBool(n, "IsBot", false)
        local isMe = View.localPlayerId ~= 0 and playerId == View.localPlayerId
        if isMe then
            -- 残血心跳红边用：每帧从节点读本地玩家血量 / 倒地状态（纯读，不参与规则）
            View.localHp = GetNum(n, Settings.VARS.Hp, Settings.Health.MaxHP)
            View.localDowned = GetBool(n, Settings.VARS.Down, false)
        end

        -- 联机外观：服务器同步的段位 id / 头像框 id / 皮肤 id（纯显示；单机或未同步时为空）
        local app = View.appearance[playerId]

        -- 皮肤沿用现有绘制管线（Settings.GetSkin → skinPath → DrawCharacterFrame）：
        -- 本地玩家取本地 Profile 装备；其他玩家优先用同步来的皮肤 id，未知回退经典皮肤。
        local skinPath = nil
        local skin = nil
        if isMe then
            skin = Settings.GetSkin(charId, Profile.GetEquippedSkinId(charId))
            if skin ~= nil then skinPath = skin.path end
        elseif app ~= nil then
            skin = Settings.GetSkin(charId, app.skinId)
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
        if downed then
            tint = { 96, 104, 128, 255 }
        elseif stunned then
            tint = { 140, 153, 184, 255 }
        end
        local invuln = GetBool(n, "Invuln", false)
        local blinkSkip = invuln and (math.floor(View.time * 14) % 2 == 0)

        -- 圆心落在胶囊碰撞体底边：胶囊底 = 节点 + OffsetY - Height/2（世界，Y 向上）
        local footY = sy + (Settings.PlayerBody.Height * 0.5 - Settings.PlayerBody.OffsetY) * View.ppu
        local grounded = GetBool(n, "Grounded", false)
        local charging = GetBool(n, Settings.VARS.Charging, false)
        local chargeRatio = charging and GetNum(n, Settings.VARS.Charge, 0) or 0
        -- 血量 / 积雪：血越少身上雪越多；血归零（倒地）直接变成雪人，稍后在己方基地复活
        local hpNow = GetNum(n, Settings.VARS.Hp, maxHp)
        if hpNow < 0 then hpNow = 0 elseif hpNow > maxHp then hpNow = maxHp end
        local snow = 1 - hpNow / maxHp
        local frozen = downed or hpNow <= 0

        -- 移动表现：落地雪雾 + 奔跑雪尘 + 蓄力脚边雪屑（在画角色前推进本帧位置追踪 + 背帽摇摆）
        local hats = GetNum(n, Settings.VARS.Hats, 0)
        UpdatePlayerFx(playerId, pos, grounded, stunned, View.dt, charging, hats)

        -- 脚下软阴影：落地时更实，腾空时更淡
        SoftEllipse(ctx, sx, footY + 2,
            (grounded and 0.66 or 0.46) * View.ppu, 0.13 * View.ppu,
            10, 26, 58, grounded and 110 or 55)

        -- 蓄力表现集中在手里雪球（球体能量环 / 环绕雪晶 / 吸入雪雾 / 头顶蓄力条），脚底不再画光环
        if frozen then
            -- 血量归零：角色被雪糊成雪人（不再画角色本体，等复活倒计时结束从己方基地出生）
            DrawSnowman(ctx, sx, sy, snowU, facing)
        elseif not blinkSkip then
            SpriteCache.DrawCharacterFrame(charId, frameIndex, sx, sy, View.ppu, {
                flipX = facing > 0,  -- 贴图原生面朝左，facing>0 时镜像成面朝右
                tint = tint,
                skinPath = skinPath,
                camp = camp,  -- 蓝方蓝像素描边 / 红方红像素描边
                self = isMe,  -- 本地玩家自己用金色像素描边，混战中一眼找到自己
            })
            -- 皮肤外置闪光（世界层，不烘在图集里）：贴在角色身旁随身体位移/镜像
            DrawSkinSparkle(skin and skin.sparkle, sx, sy, facing, stunned)
            -- 受击积雪：按已损失血量逐层覆盖在角色身上（一层雪 → 大半身雪）
            if snow > 0.01 then
                DrawSnowCover(ctx, sx, sy, snowU, snow)
            end
        end

        -- 蓄力时手里的雪球 + 环绕雪晶 + 吸入雪雾（按下即出现，随蓄力长大转金）
        if charging then
            -- 角色贴图原生面朝左：向右走时水平镜像，手/雪球在朝向一侧的前方
            local ox = sx - Settings.ThrowPoint.x * facing * View.ppu
            local oy = sy - Settings.ThrowPoint.y * View.ppu
            DrawChargeBall(ctx, ox, oy, chargeRatio)
        end

        -- 不再画脚下圆环：本地玩家自己用金色像素描边（_Yellow 图集）区分，其余按阵营蓝/红描边
        -- 背起来的帽子戴在头顶：标记/头像框/蓄力条随帽堆顶一起抬高，避免被帽子挡住
        local hatLift = 0
        if hats > 0 then
            local _, _, hatTopY = Settings.CarriedHatStack(charId, hats)
            hatLift = math.max(0, hatTopY - sheet.WorldSize * 0.5) * View.ppu
        end
        -- 头顶标记：自己标「你」，AI 标小字，其他真人标箭头
        local headY = sy - sheet.WorldSize * 0.5 * View.ppu - 10 - hatLift
        -- 头顶生命条（自己 + 队友 + 对手都画）；倒地雪人头顶改为复活倒计时牌。
        -- 仅正式对局（Playing）显示：主界面/选角背景演示与开局入场演出保持画面干净。
        if View.inPlay then
            if downed then
                DrawHeadRespawn(ctx, sx, headY - 42, GetNum(n, Settings.VARS.RespawnT, 0), isMe)
            else
                DrawHeadHpBar(ctx, sx, headY - 42, hpNow, maxHp, camp, isMe)
            end
        end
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

        -- 联机外观：头顶画头像框贴图 + 段位徽章（段位色小色块 + 段位名文字）；
        -- 未同步到外观的玩家不画。贴图路径 image/ui/frame_<id>.png（72x72），
        -- 走现有 SpriteCache 切片绘制通道；皮肤仍由上面的现有皮肤管线负责。
        if app ~= nil then
            local tier = TierById(app.tierId)
            local frameId = app.frameId or ""
            local framePath = frameId ~= "" and Settings.FramePortraitPath(frameId) or nil
            local framePx = Settings.Appearance.FrameWorldSize * View.ppu
            local badgeFs = Settings.Appearance.BadgeFontSize
            local block = Settings.Appearance.BadgeBlockSize
            local gap = Settings.Appearance.BadgeGap

            -- 头像框：贴图就绪才画（未下载完不画占位纹理）
            local frameCy = headY
            if framePath ~= nil and SpriteCache.IsReady(framePath) then
                local fiw, fih = SpriteCache.Size(framePath)
                if fiw > 0 then
                    frameCy = headY - framePx * 0.5 - Settings.Appearance.FrameBadgeGap
                    SpriteCache.DrawRect(framePath, { x = 0, y = 0, w = fiw, h = fih },
                        sx, frameCy, Settings.Appearance.FrameWorldSize,
                        Settings.Appearance.FrameWorldSize, View.ppu, {})
                end
            end

            -- 段位徽章：色块 + 段位名整行居中，排在头像框下方
            local nameW = nvgTextBounds(ctx, 0, 0, tier.name, nil) or (#tier.name * badgeFs)
            local rowW = block + gap + nameW
            local badgeCy = frameCy - framePx * 0.5 - Settings.Appearance.FrameBadgeGap
            local bx = sx - rowW * 0.5
            local by = badgeCy
            nvgFontSize(ctx, badgeFs)
            nvgFontFace(ctx, "sans")
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
            nvgBeginPath(ctx)
            nvgRoundedRect(ctx, bx, by - block * 0.5, block, block, 2)
            nvgFillColor(ctx, nvgRGBA(tier.color[1], tier.color[2], tier.color[3],
                tier.color[4] or 255))
            nvgFill(ctx)
            nvgFillColor(ctx, nvgRGBA(255, 255, 255, 235))
            nvgText(ctx, bx + block + gap + nameW * 0.5, by, tier.name, nil)
        end

        -- 本地玩家背着帽子只在头顶保留「你」标记（不再显示「背帽 N」文字牌，帽堆数直接看头顶帽子）
        -- 蓄力条（像素风：深蓝底槽 + 2px 金边 + 方形填充，满蓄力转亮金）
        if charging then
            local ratio = chargeRatio
            local bw, bh = 48, 8
            local bx = math.floor(sx - bw * 0.5)
            -- 本地玩家头顶还有「你」文字 + 三角标（顶部约 headY-26），蓄力条上移 8px 避免叠字
            local by = math.floor(headY - (isMe and 34 or 26))
            nvgBeginPath(ctx)
            nvgRect(ctx, bx, by, bw, bh)
            nvgFillColor(ctx, nvgRGBA(10, 22, 52, 235))
            nvgFill(ctx)
            local fw = math.floor((bw - 4) * Util.Clamp01(ratio) + 0.5)
            if fw > 0 then
                nvgBeginPath(ctx)
                nvgRect(ctx, bx + 2, by + 2, fw, bh - 4)
                nvgFillColor(ctx, ratio >= 0.999
                    and nvgRGBA(255, 217, 77, 255) or nvgRGBA(244, 250, 255, 255))
                nvgFill(ctx)
            end
            nvgBeginPath(ctx)
            nvgRect(ctx, bx, by, bw, bh)
            nvgStrokeWidth(ctx, 2)
            nvgStrokeColor(ctx, nvgRGBA(255, 226, 130, 210))
            nvgStroke(ctx)

            -- 蓄力满：蓄力条右侧冒颗像素金星提示「可以扔了」（避开头顶生命条）
            if ratio >= 0.999 then
                local tw = 0.5 + 0.5 * math.sin(View.time * 10)
                DrawFxStar(sx + 36, by + 4, 16 + tw * 10, { 255, 226, 110 }, math.floor(150 + 100 * tw),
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
        ::continue_player::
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

        -- 拖尾：按 0.024s 采样最近 0.30 秒的位置。只用无黑描边的白色像素雪点（snow/spark），
        -- 整颗尺寸按美术像素格（PixelFx.px）缩放、越旧越小越淡；不再把带暗描边的 dot 帧
        -- 放大成接近雪球大小的半透明方块（那样叠起来会变成灰蓝棋盘格）。
        local key = n.name or tostring(n)
        local tr = View.ballTrail[key]
        if tr == nil then tr = {}; View.ballTrail[key] = tr end
        local TRAIL_LIFE = 0.30
        for i = #tr, 1, -1 do
            if now - tr[i].t > TRAIL_LIFE then table.remove(tr, i) end
        end
        local tail = tr[#tr]
        if tail == nil or (now - tail.t) >= 0.024 then
            tr[#tr + 1] = { x = sx, y = sy, t = now }
        end
        local ballPx = world * View.ppu
        local artPx = Settings.PixelFx.px * View.ppu
        local trailMax = math.min(1.25, ballPx / 80)   -- 小雪球拖尾同步收小，避免拖尾比球还抢眼
        for i = 1, #tr do
            local k = 1 - (now - tr[i].t) / TRAIL_LIFE
            if k > 0 then
                local sizeK = (0.40 + 0.60 * k) * trailMax
                -- 靠近雪球的新点保持亮白（深色天空/远山前不显灰），旧点线性淡出
                local a = math.floor(235 * k)
                if i % 3 == 0 then
                    DrawFxScreen("spark", tr[i].x, tr[i].y, artPx * 4.2 * sizeK, {
                        tint = { 250, 253, 255, math.min(255, a + 20) },
                    })
                else
                    DrawFxScreen("snow", tr[i].x, tr[i].y, artPx * 5 * sizeK, {
                        tint = { 248, 252, 255, a },
                    })
                end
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

        -- 像素画旋转量化：按 90° 步进（4 个朝向）翻转，像素格始终对齐，滚动时描边不再出锯齿
        local quarter = math.pi * 0.5
        local spin = -now * math.rad(Settings.Snowball.RotateSpeed)
        local qRot = math.floor(spin / quarter + 0.5) * quarter
        SpriteCache.DrawRect(Settings.Textures.SnowBall, rect, sx, sy,
            world, world, View.ppu, {
                rot = qRot ~= 0 and qRot or nil,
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

--- 像素风方框：直角 + 2px 内描边 + 无模糊硬投影（不用圆角 / 渐变 / 模糊光晕）
---@param ctx userdata
---@param x number
---@param y number
---@param w number
---@param h number
---@param fill table {r,g,b,a}
---@param border table {r,g,b,a}
---@param shadow? table {r,g,b,a}
local function PixelBox(ctx, x, y, w, h, fill, border, shadow)
    if shadow ~= nil then
        nvgBeginPath(ctx)
        nvgRect(ctx, x + 3, y + 3, w, h)
        nvgFillColor(ctx, nvgRGBA(shadow[1], shadow[2], shadow[3], shadow[4] or 160))
        nvgFill(ctx)
    end
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, w, h)
    nvgFillColor(ctx, nvgRGBA(border[1], border[2], border[3], border[4] or 255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, x + 2, y + 2, w - 4, h - 4)
    nvgFillColor(ctx, nvgRGBA(fill[1], fill[2], fill[3], fill[4] or 255))
    nvgFill(ctx)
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
    local boxW = math.floor(tw + 62)
    local boxH = 38
    local boxX = math.floor(View.screenW * 0.5 - boxW * 0.5)
    local boxY = math.floor(insetTop + (introVisible and 118 or 72))
    -- 像素风提示牌：雪夜深蓝底 + 2px 冰蓝描边 + 顶部积雪条 + 硬投影 + 方形阵营色块
    PixelBox(ctx, boxX, boxY, boxW, boxH, { 16, 28, 62, 244 }, { 164, 212, 255, 255 },
        { 4, 10, 28, 170 })
    nvgBeginPath(ctx)
    nvgRect(ctx, boxX + 2, boxY + 2, boxW - 4, 5)
    nvgFillColor(ctx, nvgRGBA(232, 246, 255, 235))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, boxX + 2, boxY + 7, boxW - 4, 2)
    nvgFillColor(ctx, nvgRGBA(98, 152, 230, 120))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, boxX + 12, boxY + math.floor(boxH * 0.5) - 7, 14, 14)
    nvgFillColor(ctx, nvgRGBA(232, 246, 255, 255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, boxX + 14, boxY + math.floor(boxH * 0.5) - 5, 10, 10)
    nvgFillColor(ctx, nvgRGBA(col[1], col[2], col[3], 255))
    nvgFill(ctx)
    nvgFillColor(ctx, nvgRGBA(240, 248, 255, 252))
    nvgText(ctx, math.floor(View.screenW * 0.5) + 10, boxY + boxH * 0.5 + 1, hint, nil)

    -- 目标在屏幕内就不用画箭头
    local sx = View.ToScreenX(tx)
    if sx >= 0 and sx <= View.screenW then return end

    local left = sx < 0
    local ex = left and 44 or (View.screenW - 44)
    local ey = Util.Clamp(View.ToScreenY(ty), 120, View.screenH - 160)
    local dir = left and -1 or 1
    ex, ey = math.floor(ex), math.floor(ey)

    -- 像素风箭头牌：方形底座 + 硬投影 + 阶梯像素三角（不用圆、不用渐变、不用模糊光晕）
    PixelBox(ctx, ex - 22, ey - 22, 44, 44, { 16, 28, 56, 235 }, { col[1], col[2], col[3], 255 },
        { 0, 0, 0, 120 })
    for step = 0, 4 do
        local half = 13 - step * 3          -- 阶梯三角：越靠箭头尖端越窄
        local px = ex + dir * (16 - step * 6)
        nvgBeginPath(ctx)
        nvgRect(ctx, px - 3, ey - half, 6, half * 2)
        nvgFillColor(ctx, nvgRGBA(col[1], col[2], col[3], 255))
        nvgFill(ctx)
    end

    nvgFontSize(ctx, 16)
    nvgTextAlign(ctx, left and (NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        or (NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE))
    -- 文字与箭头牌留 8px 间距，避免末字压到牌边
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 170))
    nvgText(ctx, ex - dir * 29, ey + 2, label, nil)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 245))
    nvgText(ctx, ex - dir * 30, ey + 1, label, nil)
end

--- 蓄力时的抛物线预览（与投掷完全同一套公式）
--- 像素风：沿弹道按美术像素格（PixelFx.px）排布硬边方块点（2 格亮 2 格暗形成流动虚线，
--- 深蓝 1px 描边 + 橙金主体 + 顶部亮边，满蓄力转亮金）；落点为硬边像素菱形准星（整格呼吸跳变）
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
    local cr, cg, cb = 255, 176, 34
    if full then cr, cg, cb = 255, 218, 52 end
    local or_, og, ob = 8, 22, 58

    -- 采样抛物线（0.032s 一个点：先算世界轨迹点，再转屏幕折线）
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

    -- 美术像素格边长（屏幕像素）：1920x1080 下 6px，与角色 / 雪球 / 特效像素同密度
    local pix = math.max(2, math.floor(Settings.PixelFx.px * View.ppu + 0.5))

    -- 屏幕折线：沿弧长每 pix 取 1 格，2 格亮 2 格暗（整格对齐，硬边无抗锯齿）
    local sp = {}
    for i = 1, #pts do
        local p = pts[i]
        if not p.hit then
            sp[#sp + 1] = { x = View.ToScreenX(p.x), y = View.ToScreenY(p.y) }
        end
    end
    local cells = {}
    if #sp >= 2 then
        local k = 0
        local dist, nextAt = 0, 0
        for i = 1, #sp - 1 do
            local a, b = sp[i], sp[i + 1]
            local dx, dy = b.x - a.x, b.y - a.y
            local seg = math.sqrt(dx * dx + dy * dy)
            while nextAt <= dist + seg do
                local f = seg > 1e-6 and (nextAt - dist) / seg or 0
                local px = a.x + dx * f
                local py = a.y + dy * f
                if k % 4 < 2 then
                    local gx = math.floor(px / pix) * pix
                    local gy = math.floor(py / pix) * pix
                    local last = cells[#cells]
                    if last == nil or last.x ~= gx or last.y ~= gy then
                        cells[#cells + 1] = { x = gx, y = gy, k = k }
                    end
                end
                k = k + 1
                nextAt = nextAt + pix
            end
            dist = dist + seg
        end
    end

    -- 深蓝 1px 描边打底（批量一次填充，弧线暗部不露缝）
    nvgBeginPath(ctx)
    for _, c in ipairs(cells) do
        nvgRect(ctx, c.x - 1, c.y - 1, pix + 2, pix + 2)
    end
    nvgFillColor(ctx, nvgRGBA(or_, og, ob, 165))
    nvgFill(ctx)

    -- 橙金主体（明暗沿弧线流动）+ 顶部 2px 亮边，保持糖果感但全部落在像素格上
    local hiH = math.max(2, math.floor(pix * 0.34 + 0.5))
    for _, c in ipairs(cells) do
        local wave = 0.5 + 0.5 * math.sin(c.k * 0.55 - t * 9.5)
        local r = math.min(255, math.floor(cr * (0.80 + 0.20 * wave)))
        local gg = math.min(255, math.floor(cg * (0.72 + 0.28 * wave)))
        local bb = math.min(255, math.floor(cb * (0.55 + 0.45 * wave)))
        nvgBeginPath(ctx)
        nvgRect(ctx, c.x, c.y, pix, pix)
        nvgFillColor(ctx, nvgRGBA(r, gg, bb, 255))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRect(ctx, c.x, c.y, pix, hiH)
        nvgFillColor(ctx, nvgRGBA(255,
            math.min(255, math.floor(cg + 52 + 12 * wave)),
            math.min(255, math.floor(cb + 112 + 8 * wave)), 255))
        nvgFill(ctx)
    end

    -- 落点准星：硬边像素菱形环（整格对齐；呼吸只在 5 / 6 格间跳变）+ 深蓝 1px 描边
    -- + 四向刻度 + 白色中心点；不用圆环 / 渐变 / 柔光，与像素角色同一密度
    if hitX then
        local ix, iy = View.ToScreenX(hitX), View.ToScreenY(hitY)
        local gx0 = math.floor(ix / pix) * pix
        local gy0 = math.floor(iy / pix) * pix
        local R = 5 + (math.floor(t * 3.0) % 2)

        -- 外描边（R+1 格菱形环，向外 1px 硬边底）
        nvgBeginPath(ctx)
        for dx = -(R + 1), (R + 1) do
            local dy = (R + 1) - math.abs(dx)
            local x1, y1 = gx0 + dx * pix, gy0 + dy * pix
            nvgRect(ctx, x1 - 1, y1 - 1, pix + 2, pix + 2)
            if dy ~= 0 then
                nvgRect(ctx, x1 - 1, gy0 - dy * pix - 1, pix + 2, pix + 2)
            end
        end
        nvgFillColor(ctx, nvgRGBA(or_, og, ob, 165))
        nvgFill(ctx)

        -- 亮色菱形环主体
        nvgBeginPath(ctx)
        for dx = -R, R do
            local dy = R - math.abs(dx)
            local x1, y1 = gx0 + dx * pix, gy0 + dy * pix
            nvgRect(ctx, x1, y1, pix, pix)
            if dy ~= 0 then
                nvgRect(ctx, x1, gy0 - dy * pix, pix, pix)
            end
        end
        nvgFillColor(ctx, nvgRGBA(cr, cg, cb, 255))
        nvgFill(ctx)

        -- 四向刻度 + 中心白点
        nvgBeginPath(ctx)
        for _, off in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 } }) do
            nvgRect(ctx, gx0 + off[1] * pix, gy0 + off[2] * pix, pix, pix)
        end
        nvgFillColor(ctx, nvgRGBA(255, 250, 226, 240))
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRect(ctx, gx0, gy0, pix, pix)
        nvgFillColor(ctx, nvgRGBA(255, 252, 236, 255))
        nvgFill(ctx)
    end
end

return View