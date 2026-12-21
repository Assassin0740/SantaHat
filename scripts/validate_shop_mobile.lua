-- ============================================================================
-- validate_shop_mobile.lua — 手机紧凑视口（假 DPR=3 物理 1920x1080 → 基准约 905x509，
-- 模拟刘海安全区 + 手机平台档位）下的新版商店大卡 / 转盘布局验证 + 截图
-- 覆盖：手机顶部信息区尺寸、商店大卡 3 列排版/可滚动、切到转盘抽奖、无 Layout Warning。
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
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local UI = require("urhox-libs/UI")

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "init"
local phaseTimer = 0
local sv = nil

local function P(fmt, ...)
    print("[SHOPM] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "init" then
        if t < 0.5 then return end
        Profile.SetTutorialSeen(true)
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        Profile.ResetProgress()
        Profile.AddCoins(180)
        Profile.AddDiamonds(8, true)
        Menu.RefreshCoins()
        Menu.SetMobileOverride(true)

        local vw, vh = Viewport.Refresh()
        local tb = Menu.GetTopBarState()
        Check("mobile_compact_detected", vw < 960 and vh < 640 and tb.compact == true and tb.mobile == true
            and Menu.IsMobileLayout() == true,
            string.format("vw=%.1f vh=%.1f compact=%s mobile=%s", vw, vh, tostring(tb.compact), tostring(tb.mobile)))
        Check("mobile_topbar_sizes", tb.avatar == 44 and tb.badgeWidth == 110 and tb.badgeHeight == 38
            and tb.badgeIcon == 20 and tb.badgeFont == 15 and tb.bpBadgeWidth == 110,
            string.format("avatar=%s badge=%sx%s icon=%s font=%s bp=%s", tostring(tb.avatar),
                tostring(tb.badgeWidth), tostring(tb.badgeHeight), tostring(tb.badgeIcon),
                tostring(tb.badgeFont), tostring(tb.bpBadgeWidth)))

        Menu.ShowShop()
        phase = "open_wait"
        phaseTimer = 0
        return
    end

    if phase == "open_wait" then
        if phaseTimer < 0.4 then return end
        local vw, vh = Viewport.Refresh()
        local ss = Menu.GetShopState()
        Check("mobile_shop_fits", ss.visible == true and ss.tab == "skins" and ss.cardWidth <= vw
            and ss.cardWidth > 600 and ss.cardHeight <= vh and ss.cardHeight >= 400,
            string.format("card=%dx%s vw=%.0f vh=%.0f", ss.cardWidth, tostring(ss.cardHeight), vw, vh))
        local Text = require("config.Text")
        Check("mobile_shop_cards", ss.cardCount == #Settings.Skins and ss.columns == 4
            and ss.itemWidth >= 180 and ss.portrait >= 90 and ss.buttonHeight == 44
            and ss.canScroll == true and ss.contentHeight > ss.viewHeight + 100
            and ss.ownedCount == 10 and ss.unownedCount == 11
            and string.find(ss.ownedHeaderText, Text.shopSectionOwned, 1, true) ~= nil
            and string.find(ss.unownedHeaderText, Text.shopSectionUnowned, 1, true) ~= nil,
            string.format("cols=%d item=%d portrait=%d btnH=%d owned=%d unowned=%d content=%.0f view=%.0f",
                ss.columns, ss.itemWidth, ss.portrait, ss.buttonHeight,
                ss.ownedCount, ss.unownedCount, ss.contentHeight, ss.viewHeight))
        sv = UI.FindById("shopScroll")
        Check("mobile_scroll_found", sv ~= nil, tostring(sv ~= nil))
        if sv then sv:SetScrollDirect(0, 180) end
        phase = "scroll_wait"
        phaseTimer = 0
        return
    end

    if phase == "scroll_wait" then
        if phaseTimer < 0.2 then return end
        local ss = Menu.GetShopState()
        Check("mobile_scroll_moved", ss.scrollY > 100, string.format("scrollY=%.1f", ss.scrollY))

        -- 切到转盘并抽一次（8 钻 → 抽 2 钻后 6 钻 + 奖）
        Menu.SetShopTab("wheel")
        phase = "wheel_wait"
        phaseTimer = 0
        return
    end

    if phase == "wheel_wait" then
        if phaseTimer < 0.3 then return end
        local ws = Menu.GetWheelState()
        local ss = Menu.GetShopState()
        Check("mobile_wheel_layout", ss.tab == "wheel" and ws.visible == true and ws.stageSize >= 120
            and ws.stageSize <= 260 and ws.stageSize < ss.cardHeight,
            string.format("tab=%s stage=%d cardH=%d", tostring(ss.tab), ws.stageSize, ss.cardHeight))
        Profile.SetWheelRandom(function() return 0.0 end)
        local ok, res, msg = Menu.SpinWheel(1)
        local ws2 = Menu.GetWheelState()
        Check("mobile_wheel_spin", ok == true and res == "ok" and ws2.diamondBalance == 6
            and ws2.spinOk ~= false and ws2.lastResult ~= nil and ws2.lastResult.prize.index == 1
            and ws2.coinBalance == 210,
            string.format("ok=%s res=%s diamonds=%d coins=%d msg=%s", tostring(ok), tostring(res),
                ws2.diamondBalance, ws2.coinBalance, tostring(msg)))
        Profile.SetWheelRandom(nil)

        -- 截图停在皮肤大卡列表顶部
        Menu.SetShopTab("skins")
        if sv then sv:SetScrollDirect(0, 0) end
        phase = "done_wait"
        phaseTimer = 0
        return
    end

    if phase == "done_wait" then
        if phaseTimer < 0.25 then return end
        local ss = Menu.GetShopState()
        Check("mobile_shot_state", ss.visible == true and ss.tab == "skins" and ss.scrollY < 1
            and ss.diamonds == 6 and ss.coins == 210,
            string.format("tab=%s scrollY=%.1f coins=%d diamonds=%d", tostring(ss.tab), ss.scrollY,
                ss.coins, ss.diamonds))
        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "done"
        return
    end
end

P("entry loaded")
