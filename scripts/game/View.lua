-- ============================================================================
-- View.lua — NanoVG 渲染层（客户端与单机共用）
-- 只读节点 Vars 与位置，不参与任何规则判定。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local World = require("core.World")
local SpriteCache = require("core.SpriteCache")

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
    View.EnsureSize()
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
    local g = GetGraphics()
    View.Resize(g:GetWidth(), g:GetHeight())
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
        View.shake = Settings.Hit.ShakeAmplitude
        View.shakeTime = Settings.Hit.ShakeDuration
        View.flash = 0.35
        local text = ev.dropped and ev.dropped > 0
            and ("-" .. tostring(ev.dropped) .. " 顶帽子") or "命中!"
        View.AddFloater(ev.x, ev.y + 2.0, text,
            ev.dropped and ev.dropped > 0 and { 255, 199, 64 } or { 255, 242, 217 }, 44)
    elseif name == "HitGround" then
        View.shake = 0.06
        View.shakeTime = 0.08
    elseif name == "Score" then
        local base = World.GetBase(ev.camp)
        if base then
            local c = Settings.CampColor[ev.camp]
            View.AddFloater(base.cx, base.cy + 2.0, "+" .. tostring(ev.delta) .. " 入库",
                { math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255) }, 42)
        end
    elseif name == "Throw" then
        -- 预留：投掷音效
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

    for i = #View.floaters, 1, -1 do
        local f = View.floaters[i]
        f.t = f.t + dt
        if f.t >= f.life then table.remove(View.floaters, i) end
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
    View.DrawHats(ents)
    View.DrawPlayers(ents)
    View.DrawSnowballs(ents)
    View.DrawFloaters()

    nvgRestore(ctx)

    -- 白闪
    if View.flash > 0 then
        nvgBeginPath(ctx)
        nvgRect(ctx, 0, 0, View.screenW, View.screenH)
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, math.floor(View.flash * 255)))
        nvgFill(ctx)
    end
end

function View.DrawBackground()
    local ctx = View.ctx
    local w, h = View.screenW, View.screenH

    -- 兜底天空渐变（背景贴图透明处露出）
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, h)
    local g = nvgLinearGradient(ctx, 0, 0, 0, h,
        nvgRGBA(120, 190, 240, 255), nvgRGBA(214, 236, 255, 255))
    nvgFillPaint(ctx, g)
    nvgFill(ctx)

    -- 天空背景：BackGroundBack.png 挂在场景 "BackGround" 节点上，静态世界物体（无视差）
    local b = Settings.Level.Backdrop
    SpriteCache.Draw(Settings.Textures.BackGroundBack,
        View.ToScreenX(b.x), View.ToScreenY(b.y), View.ppu)
end

function View.DrawLevel()
    local L = Settings.Level
    local ctx = View.ctx

    -- 地面：原场景 Down 节点的 SpriteRenderer（贴图世界尺寸 = 碰撞盒尺寸）
    SpriteCache.Draw(Settings.Textures.Down,
        View.ToScreenX(L.Ground.x), View.ToScreenY(L.Ground.y), View.ppu)

    -- 平台：原场景 Left 节点（scale 0.7），贴图中心比碰撞盒中心低 0.324
    for _, p in ipairs(L.Platforms) do
        SpriteCache.Draw(Settings.Textures.Left,
            View.ToScreenX(p.x), View.ToScreenY(p.spriteY), View.ppu,
            { scale = p.spriteW / (42 / 12) })
    end

    -- 挡墙（半透明，表示不可越过）
    for _, wl in ipairs(L.Walls) do
        local wx = View.ToScreenX(wl.x)
        local wy = View.ToScreenY(wl.y)
        local ww = wl.w * View.ppu
        local wh = wl.h * View.ppu
        nvgBeginPath(ctx)
        nvgRect(ctx, wx - ww * 0.5, wy - wh * 0.5, ww, wh)
        nvgFillColor(ctx, nvgRGBA(150, 170, 200, 90))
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
        if pad.animT >= 0 then
            local k = Util.Clamp01(pad.animT)
            if k < 0.25 then
                sy2 = Util.Lerp(1.0, 0.45, k / 0.25)
            else
                sy2 = Util.Lerp(1.7, 1.0, (k - 0.25) / 0.75)
            end
        end

        local w = 1.33 * View.ppu
        local h = 0.83 * View.ppu * sy2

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
    for _, b in ipairs(World.bases) do
        local path = b.camp == Settings.Camp.Blue
            and Settings.Textures.BlueBase or Settings.Textures.RedBase
        local sx = View.ToScreenX(b.data.x)
        local sy = View.ToScreenY(b.data.y)
        SpriteCache.Draw(path, sx, sy, View.ppu)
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

        local c = Settings.CampColor[camp] or Settings.CampColor[3]
        local tint = golden
            and { 255, 215, 64, 255 }
            or { math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), 255 }

        SpriteCache.Draw(Settings.Textures.Hat, sx, sy, View.ppu, {
            tint = tint,
            alpha = carried and 0.95 or 1.0,
        })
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

        -- 帧索引：按动画名与时间取帧
        local frames = Settings.Animations[anim] or Settings.Animations.Idle
        local ov = Settings.AnimationOverrides[charId]
        if ov and ov[anim] then frames = ov[anim] end
        local fps = Settings.AnimFps[anim] or 10
        local idx = math.floor(View.time * fps) % #frames + 1
        local frameIndex = frames[idx]

        -- 眩晕时压暗
        local tint = nil
        if stunned then
            tint = { 140, 153, 184, 255 }
        end

        SpriteCache.DrawCharacterFrame(charId, frameIndex, sx, sy, View.ppu, {
            flipX = facing < 0,
            tint = tint,
        })

        -- 阵营色环（脚下一圈），区分敌我
        local c = Settings.CampColor[camp] or Settings.CampColor[3]
        local r = Settings.PlayerBody.Width * 0.5 * View.ppu
        -- 圆心落在胶囊碰撞体底边：胶囊底 = 节点 + OffsetY - Height/2（世界，Y 向上）
        local footY = sy + (Settings.PlayerBody.Height * 0.5 - Settings.PlayerBody.OffsetY) * View.ppu
        nvgBeginPath(ctx)
        nvgCircle(ctx, sx, footY, r * 0.9)
        nvgStrokeWidth(ctx, 3)
        nvgStrokeColor(ctx, nvgRGBA(
            math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), 220))
        nvgStroke(ctx)

        -- 头顶标记：AI 标小字，真人标箭头
        local headY = sy - sheet.WorldSize * 0.5 * View.ppu - 10
        if isBot then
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

        -- 蓄力条
        if GetBool(n, Settings.VARS.Charging, false) then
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
        end
    end
end

---@param ents table
function View.DrawSnowballs(ents)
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

        SpriteCache.DrawRect(Settings.Textures.SnowBall, rect, sx, sy,
            world, world, View.ppu, {
                rot = -View.time * math.rad(Settings.Snowball.RotateSpeed),
            })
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
    local sx0 = pos.x + Settings.ThrowPoint.x * facing
    local sy0 = pos.y + Settings.ThrowPoint.y
    local vx, vy = ax * speed, ay * speed

    local col = ratio >= 0.999
        and nvgRGBA(255, 217, 77, 217)
        or nvgRGBA(255, 255, 255, 115)

    local step = 0.035
    local t = 0
    while t <= 2.2 do
        t = t + step
        local wx = sx0 + vx * t
        local wy = sy0 + vy * t - 0.5 * g * t * t
        if wy < World.GroundTop() then break end
        nvgBeginPath(ctx)
        nvgCircle(ctx, View.ToScreenX(wx), View.ToScreenY(wy), 3)
        nvgFillColor(ctx, col)
        nvgFill(ctx)
    end
end

return View
