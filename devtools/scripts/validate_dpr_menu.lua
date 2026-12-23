-- ============================================================================
-- validate_dpr_menu.lua — 高 DPR 下精简主界面 / BP 选角 / 玩法说明菜单紧凑布局验证（截图）
-- 启动前注入假 graphics（DPR=3，物理 1920x1080，模拟刘海安全区），
-- 让 Menu 以手机基准视口（约 905x509）构建紧凑布局；首帧教程说明面板先显示
-- 触发溢出检查，随后关闭进入精简主界面，再进入 BP 选角界面继续触发布局溢出检查，
-- 最后停留在 BP 选角界面供截图人工核对。
-- 断言：Viewport / UI 缩放一致、菜单安全区换算正确、BP 已打开；日志不得出现 Layout Warning。
-- ============================================================================

local realGraphics = graphics
local realGetGraphics = GetGraphics
local realSafeArea = GetSafeAreaInsets

local fake = { width = 1920, height = 1080, dpr = 3.0, insets = { 120, 40, 120, 20 } }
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
})
_G.graphics = proxy
_G.GetGraphics = function() return proxy end
_G.GetSafeAreaInsets = function()
    local i = fake.insets
    return { min = { x = i[1], y = i[2] }, max = { x = i[3], y = i[4] } }
end

local Standalone = require("network.Standalone")
local Viewport = require("core.Viewport")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local View = require("game.View")
local UI = require("urhox-libs/UI")

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "help"
local phaseTimer = 0
local reported = false

local function P(fmt, ...)
    print("[DPRMENU] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.01)
end

local function Report()
    local scale = Viewport.scale
    local uiScale = UI.GetScale()
    local lay = Menu.GetSafeAreaLayout()
    Check("dpr_scale_match", Near(scale, 2.12132, 1e-3) and Near(scale, uiScale, 1e-3) and Viewport.dpr == 3,
        string.format("view=%.4f ui=%.4f dpr=%.2f", scale, uiScale, Viewport.dpr))
    Check("logical_viewport", Near(View.screenW, 1920 / scale, 0.05) and Near(View.screenH, 1080 / scale, 0.05),
        string.format("%.2fx%.2f", View.screenW or -1, View.screenH or -1))
    Check("safe_area_menu", lay.applied == true
        and Near(lay.pauseTop, 12 + 40 / uiScale, 0.6)
        and Near(lay.pauseRight, 14 + 120 / uiScale, 0.6)
        and Near(lay.overBottom, 20 / uiScale + 16, 0.6),
        string.format("top=%s right=%s bottom=%s", tostring(lay.pauseTop),
            tostring(lay.pauseRight), tostring(lay.overBottom)))
    Check("select_visible", Menu.IsHelpVisible() == false, "help closed before screenshot")
    -- BP 选角：全屏铺满 + 中间 5 列英雄卡网格（紧凑视口 10 角色 5×2）+ 底部按钮不出屏
    local vw, vh = Viewport.Refresh()
    local st = Menu.GetBPState()
    local card = UI.FindById("bpCard")
    local body = UI.FindById("bpBodyRow")
    local footer = UI.FindById("bpFooter")
    local scroll = UI.FindById("bpPickScroll")
    if card and body and footer and scroll then
        local cl, bl = card:GetAbsoluteLayout(), body:GetAbsoluteLayout()
        local fl, sl = footer:GetAbsoluteLayout(), scroll:GetAbsoluteLayout()
        P(string.format("BPLAYOUT vp=%.1fx%.1f card=%.1f,%.1f %.1fx%.1f body=%.1f,%.1f %.1fx%.1f footer=%.1f,%.1f %.1fx%.1f scroll=%.1f,%.1f %.1fx%.1f pick=%dx%d item=%dx%d gridH=%d scrollH=%.1f",
            vw, vh, cl.x, cl.y, cl.w, cl.h, bl.x, bl.y, bl.w, bl.h, fl.x, fl.y, fl.w, fl.h,
            sl.x, sl.y, sl.w, sl.h, st.pickCols or 0, st.pickRows or 0, st.pickItemW or 0,
            st.pickItemH or 0, st.pickGridH or 0, st.pickScrollH or 0))
        Check("bp_fullscreen_card", cl.x >= -1 and cl.y >= -1
            and cl.x + cl.w <= vw + 1 and cl.y + cl.h <= vh + 1,
            string.format("card=%.1f,%.1f %.1fx%.1f vp=%.1fx%.1f", cl.x, cl.y, cl.w, cl.h, vw, vh))
        Check("bp_footer_visible", fl.y >= 0 and fl.y + fl.h <= vh + 1,
            string.format("footer=%.1f,%.1f %.1fx%.1f vp=%.1f", fl.y, fl.x, fl.w, fl.h, vh))
        Check("bp_pick_grid", st.pickCols == 5 and st.pickRows == 2
            and st.pickItemW >= 80 and st.pickItemH >= 88 and st.pickHorizontal == false,
            string.format("cols=%d rows=%d item=%dx%d", st.pickCols or 0, st.pickRows or 0,
                st.pickItemW or 0, st.pickItemH or 0))
    end
    P("RESULT pass=%d fail=%d", pass, fail)
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt
    if phase == "help" and t > 0.1 and not Menu.IsHelpVisible() then
        Menu.ShowHelp()
        return
    end
    if phase == "help" and t > 0.5 then
        -- 教程说明已显示过（触发布局溢出检查），关闭后停在精简主界面（紧凑视口）
        Profile.SetTutorialSeen(true)
        Menu.HideHelp()
        Menu.SetState(0)
        phase = "home"
        phaseTimer = 0
        return
    end
    if phase == "home" then
        if phaseTimer < 0.35 then return end
        -- 进入 BP 选角界面：紧凑视口下继续触发布局溢出检查（有溢出会打印 Layout Warning）
        Menu.ClickStart()
        phase = "bp"
        phaseTimer = 0
        return
    end
    if phase == "bp" and not reported and phaseTimer > 0.35 then
        reported = true
        local st = Menu.GetBPState()
        Check("bp_open_compact", st.screen == "bp" and st.bpVisible == true and st.homeVisible == false,
            string.format("screen=%s bp=%s home=%s", tostring(st.screen),
                tostring(st.bpVisible), tostring(st.homeVisible)))
        Report()
        phase = "done"
    end
end

P("entry loaded")
