-- ============================================================================
-- validate_tutorial.lua — 新手教程关卡验证（端到端：帮助面板 → 走路 → 丢雪球 → 带一顶圣诞帽回己方基地）
-- 1) 首次启动自动弹出玩法说明，含「新手教程 / 知道了」按钮，文案不含间隔号「·」；
-- 2) 点「新手教程」直接进入教程局：只有本地玩家、AI 待机、倒数后开始；
-- 3) 步骤 1：向前走 4 米 → 步骤 2（靶心标记 + 蓄力提示）；
-- 4) 步骤 2：按住蓄力 0.5 秒后松手投出雪球 → 步骤 3（去对面基地捡帽提示 + 敌帽/基地标记）；
-- 5) 步骤 3：跑到对面基地捡到 1 顶圣诞帽（提示切为「跑回己方基地」+ 回家标记）→ 跑回己方基地入库；
-- 6) 完成后展示「教程完成」横幅与提示 3 秒，随后收起全部引导，对局仍在继续。
-- ============================================================================

local Profile = require("core.Profile")
local Standalone = require("network.Standalone")
local Menu = require("ui.Menu")
local Hud = require("ui.Hud")
local Text = require("config.Text")
local Settings = require("config.Settings")
local Input = require("core.Input")
local Entities = require("game.Entities")
local Tutorial = require("game.Tutorial")

Profile.SetTutorialSeen(false)

Standalone.Start()

local pass, fail = 0, 0
local t, phase, phaseTimer = 0, "wait_help", 0
local walkX0 = 0

local function P(fmt, ...)
    print("[TUTORIAL] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Has(s, sub)
    return type(s) == "string" and string.find(s, sub, 1, true) ~= nil
end

local function HasDot(s)
    return type(s) == "string" and string.find(s, "·", 1, true) ~= nil
end

local function CountPlayers()
    local n = 0
    for _ in pairs(Entities.Players) do n = n + 1 end
    return n
end

local function Finish()
    P("RESULT pass=%d fail=%d", pass, fail)
    phase = "done"
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "wait_help" then
        if t <= 0.5 then return end
        local hs = Menu.GetHelpState()
        Check("help_visible", Menu.IsHelpVisible() == true, "visible=" .. tostring(Menu.IsHelpVisible()))
        Check("help_buttons", hs.page == 1 and hs.pageCount == 3 and hs.prevVisible == false
            and hs.nextText == Text.helpNext and hs.okButtonText == Text.gotIt
            and hs.nextIsTutorial == false
            and hs.okButtonVisible == false and hs.okRowVisible == false
            and hs.tutorialRequired == true,
            string.format("page=%s/%s prevVis=%s next=%s ok=%s okVis=%s",
                tostring(hs.page), tostring(hs.pageCount), tostring(hs.prevVisible),
                tostring(hs.nextText), tostring(hs.okButtonText), tostring(hs.okButtonVisible)))
        Check("help_no_middle_dot",
            not HasDot(hs.goalText) and not HasDot(hs.pageTitle) and not HasDot(hs.prevText)
            and not HasDot(hs.nextText) and not HasDot(hs.pageIndicatorText)
            and not HasDot(Text.helpPageSteal) and not HasDot(Text.helpPageHome)
            and not HasDot(Text.controlsShort)
            and not HasDot(Text.controlsShortMobile) and not HasDot(Text.homeModeDuel)
            and not HasDot(Text.tutStepFormat) and not HasDot(Text.helpDesktopAttack)
            and not HasDot(Text.helpMobileAttack),
            string.format("page=%s text=%s", tostring(hs.pageTitle), tostring(hs.goalText)))

        -- 翻完三页（目标 → 抢帽 → 入库），最后一页主按钮变为「新手教程」，再点一下直接进入教程
        local r1 = Menu.HelpNextPage()
        local r2 = Menu.HelpNextPage()
        local last = Menu.GetHelpState()
        Check("help_pages_flow", r1 == "page" and r2 == "page" and last.page == 3
            and last.pageCount == 3 and last.pageTitle == Text.helpPageTitleHome
            and last.pageText == Text.helpPageHome and last.prevVisible == true
            and last.nextIsTutorial == true and last.nextText == Text.helpTutorialButton,
            string.format("ret=%s/%s page=%s title=%s next=%s", tostring(r1), tostring(r2),
                tostring(last.page), tostring(last.pageTitle), tostring(last.nextText)))

        local clicked = Menu.HelpNextPage() == "tutorial"
        local sim = Standalone.GetSim()
        local me = Standalone.GetLocalPlayer()
        local ts = Tutorial.GetState()
        Check("start_tutorial_click", clicked == true and Menu.IsHelpVisible() == false
            and Profile.Get().tutorialSeen == true,
            string.format("clicked=%s helpVis=%s tutorialSeen=%s", tostring(clicked),
                tostring(Menu.IsHelpVisible()), tostring(Profile.Get().tutorialSeen)))
        Check("tutorial_match_state", sim ~= nil and sim.state == sim.STATE.Countdown
            and sim.tutorial == true and sim.mode == "team",
            string.format("state=%s tutorial=%s mode=%s", tostring(sim and sim.state),
                tostring(sim and sim.tutorial), tostring(sim and sim.mode)))
        Check("tutorial_solo_player", me ~= nil and me.isBot == false and CountPlayers() == 1,
            string.format("count=%d isBot=%s", CountPlayers(), tostring(me and me.isBot)))
        Check("tutorial_step_walk", ts.active == true and ts.step == 1
            and Has(ts.text, "新手教程 1/3") and Has(ts.text, "标记")
            and ts.marker ~= nil and ts.marker.kind == "walk"
            and Hud.tutorial == true and Hud.tutorialText == ts.text,
            string.format("step=%s text=%s marker=%s", tostring(ts.step), tostring(ts.text),
                tostring(ts.marker and ts.marker.kind)))
        walkX0 = me and me.node.position2D.x or 0
        phase = "wait_play"
        phaseTimer = 0
        return
    end

    if phase == "wait_play" then
        local sim = Standalone.GetSim()
        if sim ~= nil and sim.state == sim.STATE.Playing then
            local ts = Tutorial.GetState()
            Check("playing_step_walk", ts.step == 1 and ts.marker ~= nil and ts.marker.kind == "walk",
                string.format("step=%s", tostring(ts.step)))
            Input.override = { moveX = 1 }
            phase = "walk"
            phaseTimer = 0
        end
        return
    end

    if phase == "walk" then
        local ts = Tutorial.GetState()
        if ts.step == 2 then
            local me = Standalone.GetLocalPlayer()
            local dx = (me and me.node.position2D.x or 0) - walkX0
            Check("walk_completed", dx >= Settings.Tutorial.WalkDistance - 0.05,
                string.format("dx=%.2f need=%.2f", dx, Settings.Tutorial.WalkDistance))
            Check("step_throw_prompt", ts.step == 2 and Has(ts.text, "新手教程 2/3")
                and Has(ts.text, "蓄力") and ts.marker ~= nil and ts.marker.kind == "throw",
                string.format("text=%s marker=%s", tostring(ts.text), tostring(ts.marker and ts.marker.kind)))
            Check("hud_sync_step2", Hud.tutorial == true and Hud.tutorialText == ts.text,
                tostring(Hud.tutorialText))
            Input.override = { chargeHeld = true, aimX = 1, aimY = 0.35 }
            phase = "throw_charge"
            phaseTimer = 0
        elseif phaseTimer > 4.0 then
            Check("walk_timeout", false, string.format("step=%s t=%.2f", tostring(ts.step), phaseTimer))
            Finish()
        end
        return
    end

    if phase == "throw_charge" then
        if phaseTimer >= 0.5 then
            Input.override = { chargeHeld = false, aimX = 1, aimY = 0.35 }
            phase = "throw_wait"
            phaseTimer = 0
        end
        return
    end

    if phase == "throw_wait" then
        local ts = Tutorial.GetState()
        if ts.step == 3 then
            Check("throw_completed", ts.thrown == true, "thrown=" .. tostring(ts.thrown))
            Check("step_carry_prompt", ts.step == 3 and Has(ts.text, "新手教程 3/3")
                and Has(ts.text, "对面基地") and ts.marker ~= nil
                and (ts.marker.kind == "hat" or ts.marker.kind == "base"),
                string.format("text=%s marker=%s", tostring(ts.text), tostring(ts.marker and ts.marker.kind)))
            Check("hud_sync_step3", Hud.tutorial == true and Hud.tutorialText == ts.text,
                tostring(Hud.tutorialText))
            Input.override = { moveX = 1 }
            phase = "run_hat"
            phaseTimer = 0
        elseif phaseTimer > 2.5 then
            Check("throw_timeout", false, string.format("step=%s t=%.2f", tostring(ts.step), phaseTimer))
            Input.override = { moveX = 0 }
            Finish()
        end
        return
    end

    if phase == "run_hat" then
        local me = Standalone.GetLocalPlayer()
        local worn = (me ~= nil and me.wornHats ~= nil) and #me.wornHats or 0
        if worn > 0 then
            local ts = Tutorial.GetState()
            Check("hat_picked", worn >= 1 and ts.wornCount >= 1,
                string.format("worn=%d tsWorn=%d x=%.2f", worn, ts.wornCount, me.node.position2D.x))
            Check("step_carry_home_prompt", ts.step == 3 and Has(ts.text, "跑回己方基地")
                and ts.marker ~= nil and ts.marker.kind == "home",
                string.format("text=%s marker=%s", tostring(ts.text), tostring(ts.marker and ts.marker.kind)))
            Check("hud_sync_home", Hud.tutorial == true and Hud.tutorialText == ts.text, tostring(Hud.tutorialText))
            Input.override = { moveX = -1 }
            phase = "run_home"
            phaseTimer = 0
        elseif phaseTimer > 14.0 then
            Check("hat_pickup_timeout", false,
                string.format("x=%.2f t=%.2f", me and me.node.position2D.x or 0, phaseTimer))
            Input.override = { moveX = 0 }
            Finish()
        end
        return
    end

    if phase == "run_home" then
        local ts = Tutorial.GetState()
        local me = Standalone.GetLocalPlayer()
        if ts.step == 4 then
            Check("deposit_completed", ts.done == true and me ~= nil and me.stats ~= nil
                and (me.stats.deposited or 0) >= 1,
                string.format("deposited=%s", tostring(me and me.stats and me.stats.deposited)))
            Check("done_prompt", Has(ts.text, "教程完成") and Hud.tutorial == true and Hud.tutorialText == ts.text,
                string.format("text=%s hud=%s", tostring(ts.text), tostring(Hud.tutorialText)))
            Check("done_banner", Hud.banner ~= nil and Hud.banner.text == Text.tutCompleteBanner,
                tostring(Hud.banner and Hud.banner.text))
            Check("no_middle_dot_done_text", not HasDot(ts.text) and not HasDot(Text.tutDone),
                tostring(ts.text))
            Input.override = { moveX = 0 }
            phase = "done_wait"
            phaseTimer = 0
        elseif phaseTimer > 16.0 then
            Check("carry_home_timeout", false,
                string.format("x=%.2f t=%.2f deposited=%s", me and me.node.position2D.x or 0, phaseTimer,
                    tostring(me and me.stats and me.stats.deposited)))
            Input.override = { moveX = 0 }
            Finish()
        end
        return
    end

    if phase == "done_wait" then
        local ts = Tutorial.GetState()
        if not ts.active then
            local sim = Standalone.GetSim()
            Check("tutorial_finished", ts.step == 0 and ts.text == nil
                and Hud.tutorial == false and Hud.tutorialText == nil,
                string.format("step=%s hudTutorial=%s hudText=%s", tostring(ts.step),
                    tostring(Hud.tutorial), tostring(Hud.tutorialText)))
            Check("match_still_playing", sim ~= nil and sim.state == sim.STATE.Playing,
                "state=" .. tostring(sim and sim.state))
            Finish()
        elseif phaseTimer > 4.5 then
            Check("done_timeout", false, string.format("active=%s step=%s", tostring(ts.active), tostring(ts.step)))
            Finish()
        end
        return
    end
end

P("entry loaded")
