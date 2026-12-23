-- ============================================================================
-- validate_help.lua — 首局玩法说明常驻页（截图核对 + 断言）
-- 先把 tutorialSeen 置 false 并落盘，再启动单机，验证：
-- 1) 首屏自动弹出说明且不被跳过；
-- 2) 桌面版只显示桌面操作内容（WASD / 空格 / J+鼠标 像素插画 + 说明，无摇杆/触屏文案）；
-- 3) 移动端只显示移动端操作内容（左摇杆 / 右摇杆 / 跳键 / 雪球键 像素插画 + 说明，无键鼠文案）；
-- 4) 运行时 PixelFilter 最近邻补丁生效：像素立绘/插画/控件用最近邻，平滑背景/启动页 LOGO 保持线性。
-- ============================================================================

local Profile = require("core.Profile")
local Standalone = require("network.Standalone")
local Menu = require("ui.Menu")
local PixelFilter = require("core.PixelFilter")
local Text = require("config.Text")

Profile.SetTutorialSeen(false)

Standalone.Start()

local t = 0
local phase = "wait_show"
local phaseTimer = 0
local pass, fail = 0, 0

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[HELP] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

local function Join(list)
    return table.concat(list or {}, ",")
end

local function Contains(list, sub)
    for _, s in ipairs(list or {}) do
        if string.find(s, sub, 1, true) ~= nil then return true end
    end
    return false
end

local function NoDot(s)
    return type(s) ~= "string" or string.find(s, "\u{00B7}", 1, true) == nil
end

local function AnyHasDot(list)
    for _, s in ipairs(list or {}) do
        if not NoDot(s) then return true end
    end
    return false
end

local function CheckDesktop(tag)
    local st = Menu.GetHelpState()
    Check(tag .. "_platform", st.mobile == false and st.desktopVisible == true and st.mobileVisible == false,
        string.format("mobile=%s desktopVis=%s mobileVis=%s", tostring(st.mobile),
            tostring(st.desktopVisible), tostring(st.mobileVisible)))
    Check(tag .. "_art", st.desktopCount == 3
        and st.desktopImages[1] == "image/ui/controls/keys_wasd.png"
        and st.desktopImages[2] == "image/ui/controls/key_space.png"
        and st.desktopImages[3] == "image/ui/controls/mouse.png",
        "imgs=" .. Join(st.desktopImages))
    Check(tag .. "_captions", Contains(st.desktopCaptions, "移动")
        and Contains(st.desktopCaptions, "跳跃") and Contains(st.desktopCaptions, "按住蓄力，松手投掷")
        and Contains(st.desktopCaptions, "鼠标方向瞄准"),
        "caps=" .. string.gsub(Join(st.desktopCaptions), "\n", "\\n"))
    Check(tag .. "_no_mobile_words", not Contains(st.desktopCaptions, "摇杆")
        and not Contains(st.desktopCaptions, "触屏"), "caps=" .. Join(st.desktopCaptions))
    Check(tag .. "_mobile_hidden", st.mobileCount == 4 and st.mobileVisible == false,
        "mobileCount=" .. tostring(st.mobileCount))
    -- 说明列有固定宽度（不再被插画宽度挤成每行 3 个字）；鼠标说明只折成两行
    Check(tag .. "_cap_widths", st.desktopCapWidths[3] ~= nil and st.desktopCapWidths[3] >= 160,
        "capW=" .. tostring(st.desktopCapWidths[3]))
    local h1, h2, h3 = st.desktopCaptionHeights[1], st.desktopCaptionHeights[2], st.desktopCaptionHeights[3]
    Check(tag .. "_mouse_two_lines", type(h3) == "number" and h3 > 0
        and type(h1) == "number" and h1 > 0 and h1 <= 36
        and type(h2) == "number" and h2 > 0 and h2 <= 36
        and h3 <= h1 * 2.4,
        string.format("heights=%s,%s,%s limit=%.1f", tostring(h1), tostring(h2), tostring(h3),
            (tonumber(h1) or 0) * 2.4))
    -- 文案精简：每页正文不超过两行（≤46 基准像素 / ≤120 字节）
    local allConcise = #(st.pageBytes or {}) == 3
    for _, n in ipairs(st.pageBytes or {}) do
        if n > 120 then allConcise = false end
    end
    Check(tag .. "_concise_text", st.goalHeight > 0 and st.goalHeight <= 46 and allConcise,
        string.format("goalH=%s goalBytes=%d pageBytes=%s", tostring(st.goalHeight),
            #(st.goalText or ""), Join(st.pageBytes)))
    -- 分页：默认第 1 页（目标），上一页隐藏，下一页=「下一页」；知道按钮始终可用
    Check(tag .. "_paged_first", st.page == 1 and st.pageCount == 3
        and st.pageTitle == Text.helpPageTitleGoal and st.pageText == Text.helpPageGoal
        and st.pageIndicatorText ~= nil and st.prevVisible == false
        and st.nextText == Text.helpNext and st.okButtonText == Text.gotIt,
        string.format("page=%s/%s title=%s prevVis=%s next=%s ind=%s", tostring(st.page),
            tostring(st.pageCount), tostring(st.pageTitle), tostring(st.prevVisible),
            tostring(st.nextText), tostring(st.pageIndicatorText)))
    -- 去掉间隔号「·」：帮助面板 / 主界面 / 教程文案均不再出现
    local texts = {
        st.goalText, st.pageTitle, st.pageIndicatorText, st.prevText, st.nextText,
        Text.helpTutorialButton, Text.helpPrev, Text.helpNext, Text.helpGoal,
        Text.helpPageTitleGoal, Text.helpPageTitleSteal, Text.helpPageTitleHome,
        Text.helpPageSteal, Text.helpPageHome, Text.helpControlsHeading, Text.controlsShort,
        Text.controlsShortMobile, Text.subtitle, Text.tutWalk, Text.tutThrow, Text.tutGetHat,
        Text.tutCarryBack, Text.tutDone, Text.homeModeDuel, Text.homeSubtitleDuel,
        Text.modeButtonDuel, Text.startDuelButton,
    }
    for _, pg in ipairs(st.pageTexts or {}) do texts[#texts + 1] = pg end
    for _, pg in ipairs(st.pageTitles or {}) do texts[#texts + 1] = pg end
    local joined = AnyHasDot(texts) or AnyHasDot(st.desktopCaptions) or AnyHasDot(st.mobileCaptions)
    if type(Text.helpLines) == "table" then joined = joined or AnyHasDot(Text.helpLines) end
    Check(tag .. "_no_middle_dot", joined == false, "dot_texts=pages/controls/tutorial/mobile")
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "wait_show" then
        if t <= 0.4 then return end
        Check("tutorial_auto_show", Menu.IsHelpVisible() == true)
        Check("menu_state_select", Menu.GetState() == 0, "state=" .. tostring(Menu.GetState()))
        local sim = Standalone.GetSim()
        Check("sim_selecting", sim ~= nil and sim.state == sim.STATE.Selecting)
        CheckDesktop("desktop")
        local stInit = Menu.GetHelpState()
        Check("ok_hidden_first_time", stInit.okButtonVisible == false and stInit.okRowVisible == false
            and stInit.tutorialRequired == true and stInit.okButtonText == Text.gotIt,
            string.format("okVis=%s rowVis=%s required=%s", tostring(stInit.okButtonVisible),
                tostring(stInit.okRowVisible), tostring(stInit.tutorialRequired)))

        -- 分页翻页：1 → 2 → 3（最后一页主按钮变成「新手教程」），上一页可回退
        local st0 = Menu.GetHelpState()
        local p1title, p1text = st0.pageTitle, st0.pageText
        local rNext1 = Menu.HelpNextPage()
        local s2 = Menu.GetHelpState()
        Check("paged_next", rNext1 == "page" and s2.page == 2 and s2.pageTitle == Text.helpPageTitleSteal
            and s2.pageText == Text.helpPageSteal and s2.pageText ~= p1text and s2.prevVisible == true
            and s2.prevText == Text.helpPrev and s2.nextText == Text.helpNext and s2.nextIsTutorial == false,
            string.format("ret=%s page=%s title=%s prevVis=%s next=%s", tostring(rNext1), tostring(s2.page),
                tostring(s2.pageTitle), tostring(s2.prevVisible), tostring(s2.nextText)))
        local rPrev = Menu.HelpPrevPage()
        local s1b = Menu.GetHelpState()
        Check("paged_prev", rPrev == true and s1b.page == 1 and s1b.pageTitle == p1title
            and s1b.pageText == p1text and s1b.prevVisible == false,
            string.format("ret=%s page=%s", tostring(rPrev), tostring(s1b.page)))
        local rNext2 = Menu.HelpNextPage()
        local rNext3 = Menu.HelpNextPage()
        local s3 = Menu.GetHelpState()
        Check("paged_last_tutorial", rNext2 == "page" and rNext3 == "page" and s3.page == 3
            and s3.pageCount == 3 and s3.pageTitle == Text.helpPageTitleHome
            and s3.pageText == Text.helpPageHome and s3.prevVisible == true
            and s3.nextIsTutorial == true and s3.nextText == Text.helpTutorialButton,
            string.format("ret=%s/%s page=%s title=%s next=%s tutorial=%s", tostring(rNext2),
                tostring(rNext3), tostring(s3.page), tostring(s3.pageTitle), tostring(s3.nextText),
                tostring(s3.nextIsTutorial)))

        -- 像素过滤补丁：纯函数规则 + 实际加载标志（立绘/控件插画最近邻；背景/启动页 LOGO 线性）
        local nearest = rawget(_G, "NVG_IMAGE_NEAREST") or 32
        Check("pixel_filter_installed", PixelFilter.installed == true
            and PixelFilter.ResolveFlags("image/ui/skin_lazi_classic.png", 0) == nearest
            and PixelFilter.ResolveFlags("image/ui/controls/keys_wasd.png", 0) == nearest
            and PixelFilter.ResolveFlags("image/ui/menu_bg.png", 0) == 0
            and PixelFilter.ResolveFlags("image/ui/splash_logo.png", 0) == 0
            and PixelFilter.ResolveFlags("image/ui/px/btn_gold_normal.png", 0) == nearest,
            string.format("nearest=%s skin=%s bg=%s splash=%s", tostring(nearest),
                tostring(PixelFilter.ResolveFlags("image/ui/skin_lazi_classic.png", 0)),
                tostring(PixelFilter.ResolveFlags("image/ui/menu_bg.png", 0)),
                tostring(PixelFilter.ResolveFlags("image/ui/splash_logo.png", 0))))
        local skinFlags = PixelFilter.GetAppliedFlags("image/ui/skin_lazi_classic.png")
        local keyFlags = PixelFilter.GetAppliedFlags("image/ui/controls/keys_wasd.png")
        local splashFlags = PixelFilter.GetAppliedFlags("image/ui/splash_logo.png")
        Check("pixel_filter_applied", skinFlags == nearest and keyFlags == nearest and splashFlags == 0,
            string.format("skin=%s keys_wasd=%s splash_logo=%s", tostring(skinFlags),
                tostring(keyFlags), tostring(splashFlags)))

        -- 切到移动端布局视图：帮助面板只显示摇杆/按钮插画
        Menu.SetMobileOverride(true)
        phase = "check_mobile"
        phaseTimer = 0
        return
    end

    if phase == "check_mobile" then
        if phaseTimer < 0.12 then return end
        local st = Menu.GetHelpState()
        Check("mobile_platform", st.mobile == true and st.mobileVisible == true and st.desktopVisible == false,
            string.format("mobile=%s mobileVis=%s desktopVis=%s", tostring(st.mobile),
                tostring(st.mobileVisible), tostring(st.desktopVisible)))
        Check("mobile_art", st.mobileCount == 4
            and st.mobileImages[1] == "image/ui/controls/stick_move.png"
            and st.mobileImages[2] == "image/ui/controls/stick_aim.png"
            and st.mobileImages[3] == "image/ui/controls/btn_jump.png"
            and st.mobileImages[4] == "image/ui/controls/btn_throw.png",
            "imgs=" .. Join(st.mobileImages))
        Check("mobile_captions", Contains(st.mobileCaptions, "移动") and Contains(st.mobileCaptions, "瞄准")
            and Contains(st.mobileCaptions, "跳跃") and Contains(st.mobileCaptions, "按住蓄力"),
            "caps=" .. Join(st.mobileCaptions))
        Check("mobile_no_desktop_words", not Contains(st.mobileCaptions, "WASD")
            and not Contains(st.mobileCaptions, "鼠标") and not Contains(st.mobileCaptions, "空格"),
            "caps=" .. Join(st.mobileCaptions))
        Check("mobile_single_line", st.mobileCapWidths[1] ~= nil and st.mobileCapWidths[1] >= 176
            and st.mobileCaptionHeights[4] ~= nil and st.mobileCaptionHeights[4] > 0
            and st.mobileCaptionHeights[1] ~= nil and st.mobileCaptionHeights[1] > 0
            and st.mobileCaptionHeights[4] <= (st.mobileCaptionHeights[1] or 0) * 1.35,
            string.format("capW=%s height=%s base=%s", tostring(st.mobileCapWidths[1]),
                tostring(st.mobileCaptionHeights[4]), tostring(st.mobileCaptionHeights[1])))

        -- 恢复桌面（截图固定为桌面帮助面板：键帽/空格/J+鼠标 插画）
        Menu.SetMobileOverride(false)
        phase = "restore_desktop"
        phaseTimer = 0
        return
    end

    if phase == "restore_desktop" then
        if phaseTimer < 0.12 then return end
        local st = Menu.GetHelpState()
        Check("desktop_restored", st.mobile == false and st.desktopVisible == true and st.mobileVisible == false,
            string.format("mobile=%s desktopVis=%s", tostring(st.mobile), tostring(st.desktopVisible)))
        Check("paged_hold_last", st.page == 3 and st.nextIsTutorial == true
            and st.nextText == Text.helpTutorialButton and st.okButtonText == Text.gotIt,
            string.format("page=%s next=%s", tostring(st.page), tostring(st.nextText)))
        Check("ok_still_hidden_first_time", st.okButtonVisible == false and st.tutorialRequired == true,
            string.format("okVis=%s required=%s", tostring(st.okButtonVisible), tostring(st.tutorialRequired)))
        -- 加入过一次新手教程后（tutorialSeen = true）「知道了」才出现可点；未进教程时隐藏
        Profile.SetTutorialSeen(true)
        Menu.RefreshHelpOkButton()
        local stSeen = Menu.GetHelpState()
        Check("ok_unlocked_after_tutorial", stSeen.okButtonVisible == true and stSeen.okRowVisible == true
            and stSeen.tutorialRequired == false and stSeen.okButtonText == Text.gotIt,
            string.format("okVis=%s rowVis=%s required=%s", tostring(stSeen.okButtonVisible),
                tostring(stSeen.okRowVisible), tostring(stSeen.tutorialRequired)))
        Profile.SetTutorialSeen(false)
        Menu.RefreshHelpOkButton()
        local stBack = Menu.GetHelpState()
        Check("ok_hidden_first_time_again", stBack.okButtonVisible == false
            and stBack.tutorialRequired == true, tostring(stBack.okButtonVisible))
        print(string.format("[HELP] RESULT pass=%d fail=%d", pass, fail))
        phase = "done"
    end
end

print("[HELP] entry loaded")
