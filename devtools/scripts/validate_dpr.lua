-- ============================================================================
-- validate_dpr.lua — 高 DPR 缩放 + 视口变化（转屏/分辨率）恢复验证
-- 1) 纯函数校验：Viewport.Compute 与 urhox-libs/UI 的 UI.Scale.DEFAULT 在多种
--    物理尺寸/DPR 组合下输出完全一致（桌面 DPR=1 时 scale=1 行为不变）。
-- 2) 运行时注入假 graphics（DPR=3，物理仍 1920x1080）：验证
--    - Viewport/View/Hud/VirtualControls/Menu 都切到同一套基准像素坐标系；
--    - 模拟刘海屏安全区边距按 scale 换算成基准像素；
--    - 鼠标物理像素瞄准坐标与 DPR 无关（与 scale=1 时方向一致）；
--    并保持高 DPR 画面用于截图核对 HUD 可读性。
-- 3) 模拟视口变化（1920x1080@3x -> 1280x720@1x，类似转屏/窗口变化）：
--    验证 View/Viewport/VirtualControls/Menu 安全区自动跟随刷新。
-- 注：假 graphics 只影响 Lua 侧读取的 DPR/尺寸，真实帧缓冲不变；结束时全部还原。
-- ============================================================================

local realGraphics = graphics
local realGetGraphics = GetGraphics
local realSafeArea = GetSafeAreaInsets

local fake = { width = 1920, height = 1080, dpr = 3.0, insets = { 120, 40, 120, 20 } }

local function installProxy()
    local proxy = setmetatable({
        GetDPR = function() return fake.dpr end,
        GetWidth = function() return fake.width end,
        GetHeight = function() return fake.height end,
    }, {
        __index = function(_, k)
            if k == "width" then return fake.width end
            if k == "height" then return fake.height end
            return realGraphics[k]
        end,
        __newindex = function(_, k, v)
            realGraphics[k] = v
        end,
    })
    _G.graphics = proxy
    _G.GetGraphics = function()
        return proxy
    end
    _G.GetSafeAreaInsets = function()
        local i = fake.insets
        return { min = { x = i[1], y = i[2] }, max = { x = i[3], y = i[4] } }
    end
    return proxy
end

local function restoreEnv()
    pcall(function() _G.graphics = realGraphics end)
    pcall(function() _G.GetGraphics = realGetGraphics end)
    pcall(function() _G.GetSafeAreaInsets = realSafeArea end)
end

-- 在启动前注入假 DPR=3（UI.Init 也按 3x 计算 scale）
installProxy()

local Standalone = require("network.Standalone")
local Viewport = require("core.Viewport")
local Settings = require("config.Settings")
local Input = require("core.Input")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local Hud = require("ui.Hud")
local View = require("game.View")
local UI = require("urhox-libs/UI")
local VirtualControls = require("urhox-libs.UI.VirtualControls")

Standalone.Start()

local sim = Standalone.GetSim()
local pass, fail = 0, 0
local t, pt = 0, 0
local frame = 0
local phase = "probe"
local resizeTime = nil
local checksDone = false
local snap = {}

local function P(fmt, ...)
    print("[DPR] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.01)
end

local function RunPureChecks()
    -- Compute 与 UI.Scale.DEFAULT 在多种设备组合下一致
    local combos = {
        { 1920, 1080, 1 },
        { 1280, 720, 1 },
        { 2340, 1080, 3 },
        { 2400, 1080, 3 },
        { 3200, 1440, 4 },
        { 1600, 2560, 2 },
        { 800, 600, 1 },
        { 2732, 2048, 2 },
    }
    local allMatch, firstDiff = true, ""
    for _, c in ipairs(combos) do
        fake.width, fake.height, fake.dpr = c[1], c[2], c[3]
        local ok, uiScale = pcall(function() return UI.Scale.DEFAULT() end)
        local scale, w, h = Viewport.Compute(c[1], c[2], c[3])
        if not ok or not Near(scale, uiScale, 1e-6) then
            allMatch = false
            firstDiff = string.format("(%dx%d@%s) ui=%s view=%s",
                c[1], c[2], tostring(c[3]), tostring(uiScale), tostring(scale))
            break
        end
        if not Near(w, c[1] / scale, 1e-6) or not Near(h, c[2] / scale, 1e-6) then
            allMatch = false
            firstDiff = "logical size mismatch " .. tostring(w) .. "x" .. tostring(h)
            break
        end
    end
    Check("compute_matches_ui_scale", allMatch, firstDiff ~= "" and firstDiff or ("combos=" .. #combos))
    -- 桌面 DPR=1 时 scale=1，逻辑 = 物理
    local s1, w1, h1 = Viewport.Compute(1920, 1080, 1)
    Check("desktop_scale_one", Near(s1, 1, 1e-9) and Near(w1, 1920, 1e-9) and Near(h1, 1080, 1e-9),
        string.format("scale=%.4f logical=%.1fx%.1f", s1, w1, h1))
    -- 异常 DPR / 尺寸兜底
    local sBad = Viewport.Compute(1920, 1080, 0)
    local sNil = Viewport.Compute(0, -5, 0 / 0)
    Check("compute_fallbacks", type(sBad) == "number" and sBad > 0
        and type(sNil) == "number" and sNil > 0,
        string.format("dpr0=%.3f invalid=%.3f", sBad, sNil))
    -- 还原为测试用的 1920x1080@3x
    fake.width, fake.height, fake.dpr = 1920, 1080, 3.0
end

local function RunRuntimeChecks()
    local scale = Viewport.scale
    local expW, expH = 1920 / scale, 1080 / scale
    local ortho = Settings.Level.Camera.orthoSize
    local uiScale = UI.GetScale()
    local vcScale = VirtualControls.GetScaleFactor()
    local dw, dh = VirtualControls.GetDesignSize()
    local dx, dy = VirtualControls.DesignToScreen(100, 50)

    Check("dpr_ui_scale", Near(scale, 3.0 * math.sqrt(360 / 720), 1e-4) and Near(scale, uiScale, 1e-4),
        string.format("dpr=%.2f viewScale=%.4f uiScale=%.4f", Viewport.dpr, scale, uiScale))
    Check("viewport_logical", Near(Viewport.width, expW, 0.01) and Near(Viewport.height, expH, 0.01)
        and Near(View.screenW, expW, 0.01) and Near(View.screenH, expH, 0.01),
        string.format("vp=%.2fx%.2f view=%.2fx%.2f", Viewport.width, Viewport.height,
            View.screenW or -1, View.screenH or -1))
    Check("view_ppu_scaled", Near(View.ppu, expH / (ortho * 2), 0.01),
        string.format("ppu=%.3f exp=%.3f", View.ppu, expH / (ortho * 2)))
    Check("virtual_controls_scale", Near(vcScale, scale, 0.01) and Near(dw, Viewport.width, 0.5)
        and Near(dh, Viewport.height, 0.5),
        string.format("vcScale=%.4f exp=%.4f design=%.1fx%.1f", vcScale, scale, dw, dh))
    -- 设计尺寸取整后有一个像素以内的偏移，允许 ±0.5 物理像素
    Check("virtual_controls_map", Near(dx, 100 * scale, 0.5) and Near(dy, 50 * scale, 0.5),
        string.format("design(100,50)->screen(%.2f,%.2f) exp(%.2f,%.2f)",
            dx, dy, 100 * scale, 50 * scale))

    -- 安全区换算（模拟物理边距 120/40/120/20）
    local ins = Hud.insets or {}
    Check("hud_insets_logical", Near(ins.left, 120 / scale, 0.02) and Near(ins.top, 40 / scale, 0.02)
        and Near(ins.right, 120 / scale, 0.02) and Near(ins.bottom, 20 / scale, 0.02),
        string.format("l=%.2f t=%.2f r=%.2f b=%.2f scale=%.3f",
            ins.left or -1, ins.top or -1, ins.right or -1, ins.bottom or -1, scale))

    Menu.SetState(2)
    local lay = Menu.GetSafeAreaLayout()
    local expTop = 12 + 40 / uiScale
    local expRight = 14 + 120 / uiScale
    local expBottom = 20 / uiScale + 16
    Check("menu_insets_logical", lay.applied == true
        and Near(lay.pauseTop, expTop, 0.6) and Near(lay.pauseRight, expRight, 0.6)
        and Near(lay.overBottom, expBottom, 0.6),
        string.format("top=%s(exp %.2f) right=%s(exp %.2f) bottom=%s(exp %.2f)",
            tostring(lay.pauseTop), expTop, tostring(lay.pauseRight), expRight,
            tostring(lay.overBottom), expBottom))

    -- 鼠标瞄准坐标：物理像素 ÷ scale 后与 scale=1 的基准像素坐标结果一致
    local viewScaled = { cameraX = 0.5, cameraY = 1.2, screenW = expW, screenH = expH, ppu = View.ppu }
    local viewDesktop = { cameraX = 0.5, cameraY = 1.2, screenW = expW, screenH = expH, ppu = View.ppu }
    local ax1, ay1 = Input.AimFromScreen(viewDesktop, 1.0, -1.0, expW * 0.75, expH * 0.4, 1)
    local ax2, ay2 = Input.AimFromScreen(viewScaled, 1.0, -1.0, expW * 0.75 * scale, expH * 0.4 * scale, scale)
    local aimOk = Near(ax1, ax2, 1e-6) and Near(ay1, ay2, 1e-6) and ax2 > 0
    Check("mouse_aim_dpr_invariant", aimOk,
        string.format("logical=(%.4f,%.4f) scaled=(%.4f,%.4f)", ax1, ay1, ax2, ay2))

    -- 真正渲染一帧后读取（Hud.insets 在 Draw 中更新）
    Check("render_frame_alive", View.screenW ~= nil and #(View.flakes or {}) > 0,
        string.format("flakes=%d", #(View.flakes or {})))
end

local function ApplyResize(w, h, dpr, insets)
    fake.width, fake.height, fake.dpr = w, h, dpr
    fake.insets = insets or { 0, 0, 0, 0 }
    return Viewport.Refresh()
end

local function RunResizeChecks(prevGen)
    local scale = Viewport.scale
    local ortho = Settings.Level.Camera.orthoSize
    local uiScale = UI.GetScale()
    local vcScale = VirtualControls.GetScaleFactor()
    local dw, dh = VirtualControls.GetDesignSize()
    local dx, dy = VirtualControls.DesignToScreen(100, 50)
    local ins = Hud.insets or {}
    local lay = Menu.GetSafeAreaLayout()

    Check("resize_detected", Viewport.generation > prevGen and Viewport.dpr == 1
        and Near(scale, 1, 1e-6),
        string.format("gen=%d->%d dpr=%.2f scale=%.4f", prevGen, Viewport.generation, Viewport.dpr, scale))
    Check("resize_view_updated", Near(View.screenW, 1280, 0.5) and Near(View.screenH, 720, 0.5)
        and Near(View.ppu, 720 / (ortho * 2), 0.01),
        string.format("view=%.1fx%.1f ppu=%.3f", View.screenW or -1, View.screenH or -1, View.ppu))
    Check("resize_ui_scale", Near(uiScale, 1, 1e-4) and Near(vcScale, 1, 1e-3)
        and Near(dw, 1280, 0.5) and Near(dh, 720, 0.5),
        string.format("ui=%.4f vc=%.4f design=%.1fx%.1f", uiScale, vcScale, dw, dh))
    Check("resize_vc_map", Near(dx, 100, 0.5) and Near(dy, 50, 0.5),
        string.format("(100,50)->(%.2f,%.2f)", dx, dy))
    Check("resize_hud_insets", Near(ins.left, 80, 0.02) and Near(ins.top, 0, 0.02)
        and Near(ins.right, 0, 0.02) and Near(ins.bottom, 30, 0.02),
        string.format("l=%.2f t=%.2f r=%.2f b=%.2f", ins.left or -1, ins.top or -1,
            ins.right or -1, ins.bottom or -1))
    local expTop, expRight, expBottom = 12, 14, 30 / uiScale + 16
    Check("resize_menu_insets", lay.applied == true
        and Near(lay.pauseTop, expTop, 0.6) and Near(lay.pauseRight, expRight, 0.6)
        and Near(lay.overBottom, expBottom, 0.6),
        string.format("top=%s exp=%.1f right=%s exp=%.1f bottom=%s exp=%.1f",
            tostring(lay.pauseTop), expTop, tostring(lay.pauseRight), expRight,
            tostring(lay.overBottom), expBottom))
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt
    frame = frame + 1

    if phase == "probe" then
        if t > 0.4 then
            RunPureChecks()
            -- 启动对局并缩短倒计时，尽快进入 Playing 以便截图核对 HUD
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("qiezi")
            if sim ~= nil then sim.countdown = 0.3 end
            phase = "wait_play"
            pt = 0
        end
        return
    end

    if phase == "wait_play" then
        if sim.state == sim.STATE.Playing then
            phase = "playing"
            pt = 0
        elseif pt > 5 then
            P("TIMEOUT waiting Playing state=%d", sim.state or -1)
            Check("reached_playing", false, "state=" .. tostring(sim.state))
            phase = "done"
        end
        return
    end

    if phase == "playing" then
        -- 等 HUD 实际绘制过若干帧后再断言/截图
        if pt > 0.35 then
            RunRuntimeChecks()
            phase = "settle"
            pt = 0
        end
        return
    end

    if phase == "settle" then
        -- 保持高 DPR 对局画面直到截图帧之后，再模拟视口变化（转屏/分辨率）
        if frame >= 700 and not checksDone then
            snap.gen = Viewport.generation
            -- 高 DPR 下对局可操作帧已过：切到 1280x720@1x（类似转屏/缩放窗口）
            Menu.SetState(2) -- 确保暂停按钮处于可检查状态
            ApplyResize(1280, 720, 1, { 80, 0, 0, 30 })
            phase = "resize_wait"
            pt = 0
        end
        return
    end

    if phase == "resize_wait" then
        if pt > 0.25 then
            RunResizeChecks(snap.gen)
            checksDone = true
            restoreEnv()
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
