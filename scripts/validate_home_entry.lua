-- validate_home_entry.lua — 主页入口优化验证 + 截图
-- 覆盖：
--   1) 默认主页中央是 4 个模式按钮，从上到下：乱斗 / 单挑 / AI 对战 / 排位赛；默认高亮 AI 对战
--   2) 底部快捷坞第 3 项为「排行榜」；排行榜只打开天梯榜，不改当前对战模式
--   3) OpenPickScreen / ClickStart 进入 BP 选角（不直接开局），返回主界面正常
--   4) 主页「AI 对战」按钮直接开局：跳过选角、当前角色上场、6 席都拿到合法角色
--   5) 主页「单挑」按钮直接开单挑局（duel 模式，2 席）；「乱斗」按钮开乱斗局（brawl 大地图）
--   6) 主页「排位赛」按钮：切到 ranked 并进入 BP 选角（确认后按排位路由处理）
--   7) 联机说明模式下 OpenPickScreen 仍能切回人机并进入 BP
-- 结束时停在主界面供截图
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local Entities = require("game.Entities")
local World = require("core.World")
local Text = require("config.Text")

Profile.Reload()
Profile.SetTutorialSeen(true)
Profile.SetVolume(70)
Profile.SetMuted(false)

Standalone.Start()

local sim = Standalone.GetSim()
local pass, fail = 0, 0
local t, phase, phaseTimer = 0, "run", 0

local function P(fmt, ...)
    print("[HOMEENTRY] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function CountPlayers()
    local n, valid = 0, 0
    for _, p in pairs(Entities.Players or {}) do
        n = n + 1
        if type(p.charId) == "string" and p.charId ~= "" then valid = valid + 1 end
    end
    return n, valid
end

local function SelectedId(hs)
    for _, b in ipairs(hs.modeButtons or {}) do
        if b.selected then return b.id end
    end
    return nil
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "run" then
        if t < 0.4 then return end
        Menu.HideHelp()
        Menu.HideSplash(true)

        -- 1) 默认主页：4 个模式按钮（从上到下 乱斗/单挑/AI 对战/排位赛），默认高亮 AI 对战
        local hs = Menu.GetHomeState()
        Check("home_default_solo", Menu.GetMode() == "solo" and Standalone.GetMode() == "solo"
            and hs.screen == "home" and hs.homeVisible == true and Menu.GetState() == 0
            and sim.state == sim.STATE.Selecting,
            string.format("menuMode=%s gameMode=%s screen=%s sim=%d", tostring(Menu.GetMode()),
                tostring(Standalone.GetMode()), tostring(hs.screen), sim.state))
        local mb = hs.modeButtons or {}
        Check("home_four_mode_buttons", hs.modeCount == 4
            and mb[1] ~= nil and mb[1].id == "brawl" and mb[1].text == Text.homeModeBtnBrawl
            and mb[2] ~= nil and mb[2].id == "duel" and mb[2].text == Text.homeModeBtnDuel
            and mb[3] ~= nil and mb[3].id == "solo" and mb[3].text == Text.homeModeBtnSolo
            and mb[4] ~= nil and mb[4].id == "ranked" and mb[4].text == Text.homeModeBtnRanked
            and mb[1].text == "乱斗" and mb[2].text == "单挑" and mb[3].text == "AI 对战"
            and mb[4].text == "排位赛" and SelectedId(hs) == "solo"
            and mb[3].visible == true and hs.modeTitle ~= nil,
            string.format("count=%s sel=%s texts=%s/%s/%s/%s", tostring(hs.modeCount),
                tostring(SelectedId(hs)), tostring(mb[1] and mb[1].text), tostring(mb[2] and mb[2].text),
                tostring(mb[3] and mb[3].text), tostring(mb[4] and mb[4].text)))
        Check("home_logo_title", hs.logoVisible == true
            and hs.logoImage == Settings.UI.LogoTitle
            and hs.logoImage == "image/ui/logo_title.png"
            and hs.modeTitle ~= nil,
            string.format("logoVis=%s logo=%s title=%s", tostring(hs.logoVisible),
                tostring(hs.logoImage), tostring(hs.modeTitle)))
        Check("home_no_3v3_copy", string.find(tostring(Text.subtitle), "3v3", 1, true) == nil
            and string.find(tostring(Text.modeButtonBrawl), "3v3", 1, true) == nil
            and string.find(tostring(Text.homeModeBrawl), "3v3", 1, true) == nil,
            string.format("subtitle=%s modeBrawl=%s", tostring(Text.subtitle), tostring(Text.modeButtonBrawl)))
        Check("dock_board_entry", hs.dockCount == 5 and hs.dockTexts[3] == "排行榜"
            and hs.dockTexts[1] == "玩法说明",
            string.format("dock=%d t1=%s t3=%s", hs.dockCount,
                tostring(hs.dockTexts[1]), tostring(hs.dockTexts[3])))

        -- 2) 排行榜不再改模式：打开天梯榜前后都保持人机对战
        Menu.ShowLeaderboard()
        Check("leaderboard_keeps_mode", Menu.IsLeaderboardVisible() == true and Menu.GetMode() == "solo"
            and Standalone.GetMode() == "solo",
            string.format("board=%s mode=%s", tostring(Menu.IsLeaderboardVisible()), tostring(Menu.GetMode())))
        Menu.HideLeaderboard()

        -- 3) 进入 BP 选角（不直接开局）再返回
        local entered = Menu.OpenPickScreen()
        local bp = Menu.GetBPState()
        Check("pick_entry_enters_bp", entered == true and bp.screen == "bp" and bp.bpVisible == true
            and bp.homeVisible == false and sim.state == sim.STATE.Selecting
            and bp.visibleSlotCount == 6,
            string.format("entered=%s screen=%s vis=%s", tostring(entered), tostring(bp.screen),
                tostring(bp.visibleSlotCount)))
        Menu.BackToHome()
        Check("back_to_home", Menu.GetScreen() == "home" and sim.state == sim.STATE.Selecting,
            string.format("screen=%s sim=%d", tostring(Menu.GetScreen()), sim.state))

        -- 4) 点主页「AI 对战」直接开局：跳过选角，当前角色上场，6 席都拿到合法角色
        local beforeChar = Menu.SelectedChar()
        local clicked = Menu.ClickHomeMode("solo")
        local n, valid = CountPlayers()
        local me = Standalone.GetLocalPlayer()
        Check("quick_ai_starts_match", clicked == true and sim.state == sim.STATE.Countdown
            and Menu.GetState() == sim.STATE.Countdown
            and Menu.GetScreen() == "home"
            and Menu.IsBPVisible() == false and Standalone.GetMode() == "solo"
            and sim.mode == "team" and sim.tutorial == false,
            string.format("clicked=%s sim=%d menu=%d mode=%s team=%s tut=%s", tostring(clicked),
                sim.state, Menu.GetState(), tostring(Standalone.GetMode()),
                tostring(sim.mode), tostring(sim.tutorial)))
        Check("quick_ai_roster", n == 6 and valid == 6 and me ~= nil and me.charId == beforeChar,
            string.format("players=%d valid=%d me=%s want=%s", n, valid,
                tostring(me and me.charId), tostring(beforeChar)))
        local picks = Menu.GetBPPicks()
        Check("quick_ai_skips_bp_picks", picks[1] == beforeChar and type(picks[2]) == "string",
            string.format("picks=%s,%s", tostring(picks[1]), tostring(picks[2])))

        -- 5) 返回选角 → 主页 → 点「单挑」直接开单挑局
        Standalone.BackToSelect()
        local hs3 = Menu.GetHomeState()
        Check("back_home_after_quick", sim.state == sim.STATE.Selecting and hs3.screen == "home"
            and hs3.homeVisible == true,
            string.format("sim=%d screen=%s home=%s", sim.state, tostring(hs3.screen),
                tostring(hs3.homeVisible)))
        local clickedDuel = Menu.ClickHomeMode("duel")
        Check("quick_duel_starts_match", clickedDuel == true and sim.state == sim.STATE.Countdown
            and Standalone.GetMode() == "duel" and sim.mode == "duel",
            string.format("clicked=%s sim=%d mode=%s simMode=%s", tostring(clickedDuel), sim.state,
                tostring(Standalone.GetMode()), tostring(sim.mode)))
        local hsDuel = Menu.GetHomeState()
        Check("home_duel_highlight", SelectedId(hsDuel) == "duel",
            tostring(SelectedId(hsDuel)))
        Standalone.BackToSelect()

        -- 6) 点「乱斗」直接开乱斗局（brawl 模式 + 乱斗大地图）
        local clickedBrawl = Menu.ClickHomeMode("brawl")
        Check("quick_brawl_starts_match", clickedBrawl == true and sim.state == sim.STATE.Countdown
            and Standalone.GetMode() == "brawl" and sim.mode == "brawl"
            and World.levelKey == "brawl",
            string.format("clicked=%s sim=%d mode=%s simMode=%s level=%s", tostring(clickedBrawl),
                sim.state, tostring(Standalone.GetMode()), tostring(sim.mode), tostring(World.levelKey)))
        local hsBrawl = Menu.GetHomeState()
        Check("home_brawl_highlight", SelectedId(hsBrawl) == "brawl", tostring(SelectedId(hsBrawl)))
        Standalone.BackToSelect()

        -- 7) 点「排位赛」：切到 ranked 并进入 BP 选角
        local clickedRanked = Menu.ClickHomeMode("ranked")
        local bpRanked = Menu.GetBPState()
        Check("ranked_button_enters_bp", clickedRanked == true and Menu.GetMode() == "ranked"
            and Standalone.GetMode() == "ranked" and bpRanked.screen == "bp"
            and bpRanked.bpVisible == true and bpRanked.visibleSlotCount == 6,
            string.format("clicked=%s menuMode=%s gameMode=%s screen=%s", tostring(clickedRanked),
                tostring(Menu.GetMode()), tostring(Standalone.GetMode()), tostring(bpRanked.screen)))
        local hsRanked = Menu.GetHomeState()
        Check("home_ranked_highlight", SelectedId(hsRanked) == "ranked", tostring(SelectedId(hsRanked)))
        Menu.BackToHome()

        -- 8) 联机说明模式下 OpenPickScreen 仍能切回人机并进入 BP
        Menu.SetMode("online")
        Standalone.SetMode("online")
        local entered2 = Menu.OpenPickScreen()
        local bp2 = Menu.GetBPState()
        Check("pick_entry_from_online", entered2 == true and bp2.screen == "bp"
            and Menu.GetMode() == "solo" and Standalone.GetMode() == "solo",
            string.format("entered=%s screen=%s mode=%s gameMode=%s", tostring(entered2),
                tostring(bp2.screen), tostring(Menu.GetMode()), tostring(Standalone.GetMode())))
        Menu.BackToHome()
        Menu.SetMode("solo")
        Standalone.SetMode("solo")

        -- 停在主页供截图（等背景演示/贴图稳定）
        phase = "shot"
        phaseTimer = 0
        return
    end

    if phase == "shot" then
        if phaseTimer > 1.6 then
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
    end
end

P("entry loaded")
