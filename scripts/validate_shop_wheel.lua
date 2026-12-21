-- ============================================================================
-- validate_shop_wheel.lua — 新版商店（大卡滚动列表 / 皮肤·转盘切换 / 幸运转盘）
-- 与手机/电脑顶部信息区尺寸区分验证（1920x1080 基准视口，结尾停留在幸运轮盘页供截图）
-- ============================================================================

local Standalone = require("network.Standalone")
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
local savedState = nil

local function P(fmt, ...)
    print("[SHOP] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function OwnedSkinCount()
    local st = Menu.GetShopState()
    local paidOwned = 0
    for _, s in ipairs(st.skins or {}) do
        if s.price > 0 and s.owned then paidOwned = paidOwned + 1 end
    end
    return paidOwned
end

-- 驱动转盘走到停稳（直接推进 Menu.Update，不依赖引擎帧序）
local function SettleWheel()
    for _ = 1, 300 do
        local ws = Menu.GetWheelState()
        if not ws.animating then return true end
        Menu.Update(1 / 30)
    end
    return false
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "init" then
        if t < 0.5 then return end
        Profile.SetTutorialSeen(true)
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        Profile.ResetProgress()
        Profile.AddCoins(250)
        Profile.AddDiamonds(30, true)
        Menu.RefreshCoins()

        -- 1) 顶部信息区：桌面 vs 手机尺寸区分
        local tbD = Menu.GetTopBarState()
        Check("topbar_desktop_sizes", tbD.mobile == false and tbD.avatar == 52 and tbD.badgeWidth == 126
            and tbD.badgeHeight == 40 and tbD.badgeIcon == 22 and tbD.badgeFont == 16
            and tbD.bpBadgeWidth == 126 and tbD.bpBadgeHeight == 40 and tbD.bpBadgeIcon == 22,
            string.format("mobile=%s avatar=%s badge=%sx%s icon=%s font=%s",
                tostring(tbD.mobile), tostring(tbD.avatar), tostring(tbD.badgeWidth),
                tostring(tbD.badgeHeight), tostring(tbD.badgeIcon), tostring(tbD.badgeFont)))
        Menu.SetMobileOverride(true)
        local tbM = Menu.GetTopBarState()
        Check("topbar_mobile_sizes", tbM.mobile == true and tbM.avatar == 44 and tbM.badgeWidth == 110
            and tbM.badgeHeight == 38 and tbM.badgeIcon == 20 and tbM.badgeFont == 15
            and tbM.bpBadgeWidth == 110 and tbM.bpBadgeHeight == 38 and tbM.bpBadgeIcon == 20
            and tbM.avatar ~= tbD.avatar and tbM.badgeWidth ~= tbD.badgeWidth
            and tbM.badgeHeight < tbD.badgeHeight and tbM.badgeFont < tbD.badgeFont,
            string.format("mobile=%s avatar=%s badge=%sx%s icon=%s font=%s",
                tostring(tbM.mobile), tostring(tbM.avatar), tostring(tbM.badgeWidth),
                tostring(tbM.badgeHeight), tostring(tbM.badgeIcon), tostring(tbM.badgeFont)))
        Menu.SetMobileOverride(nil)
        local tbD2 = Menu.GetTopBarState()
        Check("topbar_restore_desktop", tbD2.mobile == false and tbD2.avatar == 52 and tbD2.badgeWidth == 126,
            string.format("mobile=%s avatar=%s badge=%s", tostring(tbD2.mobile),
                tostring(tbD2.avatar), tostring(tbD2.badgeWidth)))

        -- 2) 打开商店（默认皮肤大卡列表）
        Menu.ShowShop()
        phase = "open_wait"
        phaseTimer = 0
        return
    end

    if phase == "open_wait" then
        if phaseTimer < 0.35 then return end
        local ss = Menu.GetShopState()
        Check("shop_open_skins_tab", ss.visible == true and ss.tab == "skins" and ss.cardCount == #Settings.Skins,
            string.format("visible=%s tab=%s cards=%d", tostring(ss.visible), tostring(ss.tab), ss.cardCount))
        Check("shop_big_card_layout", ss.cardWidth <= 1360 and ss.cardWidth > 1000 and ss.columns == 4
            and ss.itemWidth >= 280 and ss.portrait >= 140 and ss.buttonHeight >= 44,
            string.format("card=%dx%s cols=%d item=%d portrait=%d btnH=%d",
                ss.cardWidth, tostring(ss.cardHeight), ss.columns, ss.itemWidth, ss.portrait, ss.buttonHeight))
        -- 分区：已拥有（10 款经典免费）与未拥有（11 款付费）分别成区并带计数标题
        local Text = require("config.Text")
        Check("shop_sections_split", ss.ownedCount == 10 and ss.unownedCount == 11
            and #ss.ownedIds == 10 and #ss.unownedIds == 11
            and ss.ownedCount + ss.unownedCount == ss.cardCount
            and string.find(ss.ownedHeaderText, Text.shopSectionOwned, 1, true) ~= nil
            and string.find(ss.unownedHeaderText, Text.shopSectionUnowned, 1, true) ~= nil
            and string.find(ss.ownedHeaderText, "10", 1, true) ~= nil
            and string.find(ss.unownedHeaderText, "11", 1, true) ~= nil,
            string.format("owned=%d unowned=%d cardCount=%d headers=[%s][%s]",
                ss.ownedCount, ss.unownedCount, ss.cardCount,
                tostring(ss.ownedHeaderText), tostring(ss.unownedHeaderText)))
        Check("shop_scrollable", ss.canScroll == true and ss.contentHeight > ss.viewHeight + 100
            and ss.scrollY == 0 and ss.viewHeight > 400,
            string.format("content=%.1f view=%.1f scrollY=%.1f", ss.contentHeight, ss.viewHeight, ss.scrollY))
        sv = UI.FindById("shopScroll")
        Check("scroll_view_found", sv ~= nil and sv.SetScrollDirect ~= nil, tostring(sv ~= nil))
        if sv then sv:SetScrollDirect(0, 220) end
        phase = "scroll_wait"
        phaseTimer = 0
        return
    end

    if phase == "scroll_wait" then
        if phaseTimer < 0.15 then return end
        local ss = Menu.GetShopState()
        savedState = ss
        Check("scroll_moved", ss.scrollY > 100, string.format("scrollY=%.1f content=%.1f", ss.scrollY, ss.contentHeight))
        if sv and sv.ScrollToBottom then sv:ScrollToBottom() end
        phase = "scroll_bottom"
        phaseTimer = 0
        return
    end

    if phase == "scroll_bottom" then
        if phaseTimer < 0.15 then return end
        local ss = Menu.GetShopState()
        local maxY = math.max(0, ss.contentHeight - ss.viewHeight)
        Check("scroll_to_bottom", maxY > 100 and ss.scrollY > maxY - 5,
            string.format("scrollY=%.1f max=%.1f", ss.scrollY, maxY))
        if sv and sv.ScrollToTop then sv:ScrollToTop() end
        phase = "scroll_top"
        phaseTimer = 0
        return
    end

    if phase == "scroll_top" then
        if phaseTimer < 0.15 then return end
        local ss = Menu.GetShopState()
        Check("scroll_back_top", ss.scrollY < 1, string.format("scrollY=%.2f", ss.scrollY))

        -- 3) 切换到幸运转盘列表
        Menu.SetShopTab("wheel")
        phase = "wheel_wait"
        phaseTimer = 0
        return
    end

    if phase == "wheel_wait" then
        if phaseTimer < 0.3 then return end
        local ws = Menu.GetWheelState()
        local ss = Menu.GetShopState()
        Check("wheel_tab_active", ss.tab == "wheel" and ws.visible == true and ws.cost == 2 and ws.cost10 == 18
            and ws.stageSize >= 150 and #ws.prizes == 8 and ws.rotation == 0,
            string.format("tab=%s visible=%s cost=%d/%d stage=%d prizes=%d rot=%.1f",
                tostring(ss.tab), tostring(ws.visible), ws.cost, ws.cost10, ws.stageSize, #ws.prizes, ws.rotation))

        -- 4) 单抽（固定 0.0 → 30 金币扇区）：结果数据立即可读，转盘走动画
        Profile.SetWheelRandom(function() return 0.0 end)
        local coinsBefore, diaBefore = Profile.GetCoins(), Profile.GetDiamonds()
        local ok, res, msg = Menu.SpinWheel(1)
        local ws1 = Menu.GetWheelState()
        Check("wheel_spin1_immediate", ok == true and res == "ok" and ws1.diamondBalance == diaBefore - 2
            and ws1.coinBalance == coinsBefore + 30 and ws1.lastResult ~= nil
            and ws1.lastResult.prize.index == 1 and ws1.lastResult.prize.kind == "coins"
            and ws1.spins == 1 and ws1.animating == true
            and string.find(ws1.message, "30", 1, true) ~= nil,
            string.format("ok=%s res=%s coins=%d diamonds=%d spins=%d anim=%s msg=%s",
                tostring(ok), tostring(res), ws1.coinBalance, ws1.diamondBalance, ws1.spins,
                tostring(ws1.animating), tostring(msg)))
        local okGuard, resGuard = Menu.SpinWheel(1)
        Check("wheel_spin1_guard", okGuard == false and resGuard == "busy",
            string.format("ok=%s res=%s", tostring(okGuard), tostring(resGuard)))
        phase = "spin1_settle"
        phaseTimer = 0
        return
    end

    if phase == "spin1_settle" then
        if phaseTimer < 0.1 then return end
        local settled = SettleWheel()
        local ws1 = Menu.GetWheelState()
        local prize = ws1.lastResult.prize
        local aligned = math.abs((prize.angle + ws1.rotation) % 360) < 0.01
        Check("wheel_spin1_settled", settled and ws1.animating == false and aligned
            and math.abs(ws1.rotation) >= (Settings.Wheel.MinTurns or 3) * 360 - 45
            and string.find(ws1.message, "30", 1, true) ~= nil,
            string.format("settled=%s aligned=%s rot=%.1f msg=%s",
                tostring(settled), tostring(aligned), ws1.rotation, tostring(ws1.message)))

        -- 5) 十连（固定 0.48 → 皮肤扇区，权重累计 46~51）：11 款付费皮肤里拿 10 款，未集齐无重复折算（v4 档位价不影响转盘流程）
        Profile.SetWheelRandom(function() return 0.48 end)
        local coinsBefore10 = Profile.GetCoins()
        local startsBefore = ws1.animStarts or 0
        local ok10, res10, msg10 = Menu.SpinWheel(10)
        local ws2 = Menu.GetWheelState()
        Check("wheel_spin10_immediate", ok10 == true and res10 == "ok" and ws2.diamondBalance == 10
            and ws2.coinBalance == coinsBefore10 and ws2.spins == 11
            and ws2.lastResult ~= nil and ws2.lastResult.count == 10 and ws2.lastResult.diamondsWon == 0
            and ws2.lastResult.coinsWon == 0 and ws2.animating == true,
            string.format("ok=%s res=%s coins=%d diamonds=%d spins=%d count=%d anim=%s",
                tostring(ok10), tostring(res10), ws2.coinBalance, ws2.diamondBalance,
                ws2.spins, ws2.lastResult.count, tostring(ws2.animating)))
        Check("wheel_spin10_one_anim", (ws2.animStarts or 0) == startsBefore + 1,
            string.format("animStarts=%s", tostring(ws2.animStarts)))
        phase = "spin10_settle"
        phaseTimer = 0
        return
    end

    if phase == "spin10_settle" then
        if phaseTimer < 0.1 then return end
        local settled = SettleWheel()
        local ws2 = Menu.GetWheelState()
        local ownedPaid = OwnedSkinCount()
        local prize2 = ws2.lastResult.prize
        local aligned2 = math.abs((prize2.angle + ws2.rotation) % 360) < 0.01
        Check("wheel_spin10_settled", settled and ws2.animating == false and aligned2
            and ownedPaid == 10 and ws2.lastResult.diamondsWon == 0 and ws2.lastResult.coinsWon == 0
            and string.find(ws2.message, "十连抽", 1, true) ~= nil,
            string.format("settled=%s aligned=%s ownedPaid=%d rot=%.1f msg=%s",
                tostring(settled), tostring(aligned2), ownedPaid, ws2.rotation, tostring(ws2.message)))

        -- 6) 钻石不足（10 钻抽十连需 18，差 8）：不扣钻石、提示差额
        local okIns, resIns, msgIns = Menu.SpinWheel(10)
        local ws3 = Menu.GetWheelState()
        Check("wheel_insufficient_ui", okIns == false and resIns == "insufficient"
            and ws3.diamondBalance == 10 and ws3.spins == 11
            and string.find(msgIns, "钻石不足", 1, true) ~= nil
            and string.find(msgIns, "8", 1, true) ~= nil,
            string.format("ok=%s res=%s diamonds=%d msg=%s", tostring(okIns), tostring(resIns),
                ws3.diamondBalance, tostring(msgIns)))

        -- 7) 单抽拿到 1 钻石扇区（0.25 * 100 = 25 → 第 2 扇区 1 钻石，钻石 10-2+1=9）
        Profile.SetWheelRandom(function() return 0.25 end)
        local okD, resD = Menu.SpinWheel(1)
        local ws4 = Menu.GetWheelState()
        Check("wheel_spin1_diamond_immediate", okD == true and resD == "ok"
            and ws4.lastResult.prize.index == 2 and ws4.lastResult.prize.kind == "diamonds"
            and ws4.lastResult.diamondsWon == 1 and ws4.diamondBalance == 9 and ws4.spins == 12
            and ws4.animating == true,
            string.format("ok=%s res=%s diamonds=%d spins=%d anim=%s",
                tostring(okD), tostring(resD), ws4.diamondBalance, ws4.spins, tostring(ws4.animating)))
        phase = "diamond_settle"
        phaseTimer = 0
        return
    end

    if phase == "diamond_settle" then
        if phaseTimer < 0.1 then return end
        local settled = SettleWheel()
        local ws4 = Menu.GetWheelState()
        local prize4 = ws4.lastResult.prize
        local aligned4 = math.abs((prize4.angle + ws4.rotation) % 360) < 0.01
        Check("wheel_spin1_diamond_settled", settled and ws4.animating == false and aligned4
            and ws4.diamondBalance == 9 and ws4.spins == 12
            and string.find(ws4.message, "1 钻石", 1, true) ~= nil,
            string.format("settled=%s aligned=%s diamonds=%d msg=%s",
                tostring(settled), tostring(aligned4), ws4.diamondBalance, tostring(ws4.message)))
        Profile.SetWheelRandom(nil)

        -- 8) 切回皮肤列表：转盘抽到的皮肤已拥有且未装备也算已拥有
        Menu.SetShopTab("skins")
        local ssEnd = Menu.GetShopState()
        Check("tab_back_skins", ssEnd.tab == "skins" and ssEnd.visible == true and ssEnd.diamonds == 9,
            string.format("tab=%s diamonds=%d", tostring(ssEnd.tab), ssEnd.diamonds))
        Menu.SetShopTab("wheel")
        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "done"
        return
    end
end

P("entry loaded")
