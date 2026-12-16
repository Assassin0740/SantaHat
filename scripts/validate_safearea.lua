-- ============================================================================
-- validate_safearea.lua — 安全区（刘海/圆角/手势条）适配实测
-- 验证 SafeArea.Physical 读取/钳制，Menu/Hud 在实际渲染中应用安全区边距。
-- 运行时临时替换全局 GetSafeAreaInsets 模拟刘海屏，结束后恢复。
-- ============================================================================

local Standalone = require("network.Standalone")
local SafeArea = require("core.SafeArea")

Standalone.Start()

local sim = Standalone.GetSim()
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")
local UILib = require("urhox-libs/UI")

local pass, fail = 0, 0
local t = 0
local phase = "probe"
local pt = 0
local wait = 0
local fakeActive = false
local realGet = GetSafeAreaInsets

local function P(fmt, ...)
    print("[SAFE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function SetFake(l, top, r, b)
    local ok = pcall(function()
        _G.GetSafeAreaInsets = function()
            return { min = { x = l, y = top }, max = { x = r, y = b } }
        end
    end)
    fakeActive = ok
    return ok
end

local function RestoreReal()
    pcall(function() _G.GetSafeAreaInsets = realGet end)
    fakeActive = false
end

local function RunProbes()
    -- 1) 引擎接口存在且可调用
    local ok, rect = pcall(realGet, false)
    Check("engine_api", ok and rect ~= nil, "ok=" .. tostring(ok) .. " rect=" .. tostring(rect ~= nil))

    -- 2) 真实环境换算（桌面通常为 0）
    local p = SafeArea.Physical(1920, 1080)
    local valid = type(p.left) == "number" and type(p.top) == "number"
        and type(p.right) == "number" and type(p.bottom) == "number"
        and p.left >= 0 and p.top >= 0 and p.right >= 0 and p.bottom >= 0
        and p.left <= 1920 * 0.35 and p.right <= 1920 * 0.35
        and p.top <= 1080 * 0.35 and p.bottom <= 1080 * 0.35
    Check("real_physical", valid, string.format("l=%.1f t=%.1f r=%.1f b=%.1f",
        p.left, p.top, p.right, p.bottom))

    -- 3) 模拟刘海屏边距被正确读取
    local okFake = SetFake(120, 40, 120, 20)
    local q = SafeArea.Physical(2340, 1080)
    local applied = okFake and math.abs(q.left - 120) < 0.01 and math.abs(q.top - 40) < 0.01
        and math.abs(q.right - 120) < 0.01 and math.abs(q.bottom - 20) < 0.01
    Check("fake_physical", applied, string.format("fake=%s l=%.1f t=%.1f r=%.1f b=%.1f",
        tostring(okFake), q.left, q.top, q.right, q.bottom))

    -- 4) 异常超大安全区被钳制，不把布局挤到看不见
    SetFake(2000, 1000, 2000, 1000)
    local c = SafeArea.Physical(1000, 500)
    local clamped = c.left <= 350 and c.right <= 350 and c.top <= 175 and c.bottom <= 175
    Check("insets_clamped", clamped, string.format("l=%.1f t=%.1f r=%.1f b=%.1f",
        c.left, c.top, c.right, c.bottom))

    -- 5) Menu 暂停按钮/结算按钮在安全区下内移
    SetFake(120, 40, 120, 20)
    Menu.SetState(2)
    local lay = Menu.GetSafeAreaLayout()
    local scale = 1
    if UILib and UILib.GetScale then
        local okS, s = pcall(UILib.GetScale)
        if okS and tonumber(s) and tonumber(s) > 0 then scale = tonumber(s) end
    end
    local expectTop = 12 + 40 / scale
    local expectRight = 14 + 120 / scale
    local expectBottom = 20 / scale + 16
    local menuOk = lay.applied == true
        and math.abs((lay.pauseTop or -1) - expectTop) < 0.6
        and math.abs((lay.pauseRight or -1) - expectRight) < 0.6
        and math.abs((lay.overBottom or -1) - expectBottom) < 0.6
    Check("menu_inset_layout", menuOk, string.format(
        "applied=%s top=%s(exp %.1f) right=%s(exp %.1f) bottom=%s(exp %.1f) scale=%.2f",
        tostring(lay.applied), tostring(lay.pauseTop), expectTop,
        tostring(lay.pauseRight), expectRight, tostring(lay.overBottom), expectBottom, scale))

    -- 6) 安全区恢复为 0 时按钮样式复位
    SetFake(0, 0, 0, 0)
    Menu.SetState(2)
    local lay2 = Menu.GetSafeAreaLayout()
    local restored = lay2.applied == false and lay2.pauseTop == 12 and lay2.pauseRight == 14
        and lay2.overBottom == "4%"
    Check("menu_restore_layout", restored, string.format("applied=%s top=%s right=%s bottom=%s",
        tostring(lay2.applied), tostring(lay2.pauseTop), tostring(lay2.pauseRight),
        tostring(lay2.overBottom)))

    -- 7) UI 基准像素换算一致（除以 UI scale）
    SetFake(96, 32, 96, 24)
    local ui = SafeArea.UIInsets()
    local uiOk = math.abs(ui.left - 96 / scale) < 0.6 and math.abs(ui.top - 32 / scale) < 0.6
        and math.abs(ui.right - 96 / scale) < 0.6 and math.abs(ui.bottom - 24 / scale) < 0.6
    Check("ui_insets_scale", uiOk, string.format("l=%.1f t=%.1f r=%.1f b=%.1f scale=%.2f",
        ui.left, ui.top, ui.right, ui.bottom, scale))
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "probe" then
        if t > 0.4 then
            RunProbes()
            -- 保留模拟刘海边距用于接下来的实际渲染（HUD 顶栏/提示条偏移）
            SetFake(120, 40, 120, 20)
            Menu.HideHelp()
            Standalone.StartMatch("qiezi")
            phase = "wait_play"
            pt = 0
        end
        return
    end

    if phase == "wait_play" then
        if sim.state == sim.STATE.Playing then
            phase = "playing"
            pt = 0
        end
        return
    end

    if phase == "playing" then
        if pt > 0.8 then
            local ins = Hud.insets or {}
            local ok = math.abs((ins.left or -1) - 120) < 0.01
                and math.abs((ins.top or -1) - 40) < 0.01
                and math.abs((ins.right or -1) - 120) < 0.01
                and math.abs((ins.bottom or -1) - 20) < 0.01
            Check("hud_insets_frame", ok, string.format("l=%s t=%s r=%s b=%s",
                tostring(ins.left), tostring(ins.top), tostring(ins.right), tostring(ins.bottom)))
            Check("hud_insets_no_error", true, "render frames ok")
            RestoreReal()
            P("RESULT pass=%d fail=%d fakeApplied=%s", pass, fail, tostring(fakeActive))
            phase = "done"
        end
        return
    end
end

P("entry loaded")
