-- ============================================================================
-- validate_bp.lua — 精简主界面 + BP 选角（只选不Ban）流程验证 + 截图
-- 覆盖：
--   1) 启动落在精简主界面：BP 选角面板隐藏，只有主按钮与次级入口
--   2) 点「选角与模式」/ ClickStart → 进入 BP 选角（不直接开局）：不Ban只选、双方 3v3 席位、4 张选角卡
--   3) 你自己的席位是蓝方 1 号位：顶部「▼ 你」箭头可见，其余席位无箭头
--   4) 可重复选角：同一角色多次被选时，每次出现颜色（tone）都不同
--   5) 切换角色（PickChar）：你的席位跟随变化并重算重复配色
--   6) 返回主界面再进入：随机生成双方选角，6 席均有角色且重复角色颜色互不相同
--   7) 确认选择 → 开局：进入倒计时，6 名玩家的实际角色与 BP 选角完全一致
--   8) 结束后回到选角重新进入 BP（固定一组含重复的选角）停留供截图
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local Entities = require("game.Entities")

Profile.Reload()
Profile.SetTutorialSeen(true)
Standalone.Start()

local sim = Standalone.GetSim()
local function GetMe() return Standalone.GetLocalPlayer() end
local pass, fail = 0, 0
local t, phase, ticks = 0, "home", 0

local function P(fmt, ...)
    print("[BP] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Tonelist(st)
    local out = {}
    for i = 1, 6 do
        local s = st.slots[i]
        out[#out + 1] = string.format("%d:%s/%s", i, tostring(s and s.charId or "?"), tostring(s and s.tone or "?"))
    end
    return table.concat(out, " ")
end

--- 同一角色的多次出现必须颜色各不相同（不同角色基础色本身错开，不强制互不相同）
local function DuplicateTonesDiffer(st)
    local seen = {}
    for i = 1, 6 do
        local s = st.slots[i]
        if s ~= nil then
            local cat = seen[s.charId]
            if cat == nil then cat = {}; seen[s.charId] = cat end
            if cat[s.tone] then return false end
            cat[s.tone] = true
        end
    end
    return true
end

local function AllSlotsFilled(st)
    for i = 1, 6 do
        local s = st.slots[i]
        if s == nil or type(s.charId) ~= "string" or s.charId == "" or s.name == nil or s.tone == nil then
            return false
        end
    end
    return true
end

local function RunFlow()
    -- 1) 初始：精简主界面
    local st = Menu.GetBPState()
    Check("boot_home", Menu.GetState() == 0 and st.screen == "home"
        and st.homeVisible == true and st.bpVisible == false and Menu.IsBPVisible() == false,
        string.format("state=%d screen=%s home=%s bp=%s", Menu.GetState(), tostring(st.screen),
            tostring(st.homeVisible), tostring(st.bpVisible)))
    Check("boot_sim_selecting", sim.state == sim.STATE.Selecting, "sim=" .. tostring(sim.state))
    -- 主界面背景 = 实时 AI 演示对局（不是不透明贴图/大卡片）：selectPanel 无背景图，只叠极淡暗角
    local hs = Menu.GetHomeState()
    Check("home_live_attract_backdrop", sim.attract == true and Standalone.IsAttractActive() == true
        and hs.backdropImage == nil and type(hs.scrimAlpha) == "number" and hs.scrimAlpha < 128,
        string.format("attract=%s active=%s bg=%s scrim=%s", tostring(sim.attract),
            tostring(Standalone.IsAttractActive()), tostring(hs.backdropImage), tostring(hs.scrimAlpha)))
    -- 球球大作战风主界面信息：中央 4 个模式按钮从上到下（乱斗/单挑/AI 对战/排位赛）、当前模式高亮、当前角色、右上角金币、底部 5 个快捷入口
    local mb = hs.modeButtons or {}
    Check("home_ui_info", hs.modeCount == 4
        and mb[1] ~= nil and mb[1].id == "brawl" and mb[1].text == "乱斗"
        and mb[2] ~= nil and mb[2].id == "duel" and mb[2].text == "单挑"
        and mb[3] ~= nil and mb[3].id == "solo" and mb[3].text == "AI 对战"
        and mb[4] ~= nil and mb[4].id == "ranked" and mb[4].text == "排位赛"
        and mb[3].selected == true and mb[3].visible == true
        and type(hs.charText) == "string" and hs.charText ~= "" and hs.coinsText ~= nil and hs.dockCount == 5
        and hs.dockTexts ~= nil and hs.dockTexts[3] == "排行榜",
        string.format("modes=%d [1]=%s/%s [4]=%s/%s sel=%s char=%s coins=%s dock=%d dock3=%s",
            hs.modeCount or 0, tostring(mb[1] and mb[1].id), tostring(mb[1] and mb[1].text),
            tostring(mb[4] and mb[4].id), tostring(mb[4] and mb[4].text),
            tostring(mb[3] and mb[3].selected), tostring(hs.charText),
            tostring(hs.coinsText), hs.dockCount, tostring(hs.dockTexts and hs.dockTexts[3])))
    Check("home_bp_hidden", st.bpVisible == false and st.pickCount == #Settings.CharacterOrder,
        "bpVisible=" .. tostring(st.bpVisible) .. " pickCards=" .. tostring(st.pickCount))

    -- 2) 点开始 → 进入 BP 选角，而不是直接开局
    Menu.ClickStart()
    st = Menu.GetBPState()
    Check("start_enters_bp", st.screen == "bp" and st.bpVisible == true and st.homeVisible == false
        and Menu.GetScreen() == "bp" and Menu.IsBPVisible() == true,
        string.format("screen=%s bp=%s home=%s", tostring(st.screen), tostring(st.bpVisible), tostring(st.homeVisible)))
    Check("bp_keeps_selecting", sim.state == sim.STATE.Selecting and Menu.GetState() == 0,
        string.format("sim=%d menu=%d", sim.state, Menu.GetState()))
    Check("bp_six_slots_filled", AllSlotsFilled(st) and #st.slots == 6, Tonelist(st))
    Check("bp_pick_cards_all", st.pickCount == #Settings.CharacterOrder, "pickCards=" .. tostring(st.pickCount))

    -- 3) 自己的箭头：蓝方 1 号位（你）带箭头，其余席位没有
    local s1 = st.slots[1]
    local othersNoArrow = true
    for i = 2, 6 do
        local s = st.slots[i]
        if s == nil or s.hasArrow or s.isYou then othersNoArrow = false end
    end
    Check("you_slot_arrow", s1.isYou == true and s1.hasArrow == true and s1.arrowVisible == true
        and s1.camp == "blue" and othersNoArrow,
        string.format("isYou=%s hasArrow=%s arrowVisible=%s", tostring(s1.isYou),
            tostring(s1.hasArrow), tostring(s1.arrowVisible)))
    Check("camp_layout", st.slots[1].camp == "blue" and st.slots[2].camp == "blue"
        and st.slots[3].camp == "blue" and st.slots[4].camp == "red"
        and st.slots[5].camp == "red" and st.slots[6].camp == "red", "blue=1-3 red=4-6")
    Check("you_slot_follows_selected", s1.charId == Menu.SelectedChar(),
        string.format("slot1=%s selected=%s", tostring(s1.charId), tostring(Menu.SelectedChar())))

    -- 4) 重复选角换色：6 席全选垃圾桶 → 6 种不同颜色
    Menu.SetBPPicks({ "lazi", "lazi", "lazi", "lazi", "lazi", "lazi" })
    st = Menu.GetBPState()
    local allLazi, tones = true, {}
    for i = 1, 6 do
        local s = st.slots[i]
        if s.charId ~= "lazi" or s.name ~= "垃圾桶" then allLazi = false end
        tones[s.tone] = true
    end
    local toneKinds = 0
    for _ in pairs(tones) do toneKinds = toneKinds + 1 end
    Check("dup_same_char_all_differ", allLazi and toneKinds == 6 and DuplicateTonesDiffer(st),
        string.format("allLazi=%s toneKinds=%d %s", tostring(allLazi), toneKinds, Tonelist(st)))

    -- 混合重复：桃子×2、雷电×3、茄子×1
    Menu.SetBPPicks({ "taozi", "taozi", "leizi", "leizi", "leizi", "qiezi" })
    st = Menu.GetBPState()
    local dupOk = DuplicateTonesDiffer(st)
        and st.slots[1].tone ~= st.slots[2].tone
        and st.slots[3].tone ~= st.slots[4].tone and st.slots[4].tone ~= st.slots[5].tone
        and st.slots[3].tone ~= st.slots[5].tone
    Check("dup_mixed_colors_differ", dupOk, Tonelist(st))
    Check("dup_pick1_syncs_selected", st.selected == "taozi" and st.slots[1].charId == "taozi",
        string.format("selected=%s slot1=%s", tostring(st.selected), tostring(st.slots[1].charId)))

    -- 5) 切换角色：你的席位跟随，重复配色重算且仍互不相同
    local toneBefore = st.slots[1].tone
    Menu.PickChar("leizi")
    st = Menu.GetBPState()
    Check("pick_char_updates_slot", Menu.SelectedChar() == "leizi" and st.slots[1].charId == "leizi"
        and st.slots[1].name == "雷电" and st.slots[1].tone ~= toneBefore,
        string.format("selected=%s slot1=%s/%s tone %s->%s", tostring(Menu.SelectedChar()),
            tostring(st.slots[1].charId), tostring(st.slots[1].name), tostring(toneBefore), tostring(st.slots[1].tone)))
    Check("pick_char_dup_still_differ", DuplicateTonesDiffer(st), Tonelist(st))
    Menu.PickChar("ghost")
    Check("pick_char_unknown_ignored", Menu.SelectedChar() == "leizi", tostring(Menu.SelectedChar()))

    -- 6) 返回主界面再进入：随机选角 6 席齐全且重复颜色互不相同
    Menu.BackToHome()
    st = Menu.GetBPState()
    Check("back_home", st.screen == "home" and st.homeVisible == true and st.bpVisible == false
        and sim.state == sim.STATE.Selecting, string.format("screen=%s sim=%d", tostring(st.screen), sim.state))
    Menu.ClickStart()
    st = Menu.GetBPState()
    Check("reenter_bp", st.screen == "bp" and st.bpVisible == true and AllSlotsFilled(st),
        string.format("screen=%s %s", tostring(st.screen), Tonelist(st)))
    Check("random_bp_dup_colors_differ", DuplicateTonesDiffer(st), Tonelist(st))
    Check("reenter_keeps_arrow", st.slots[1].hasArrow == true and st.slots[1].arrowVisible == true
        and st.slots[1].isYou == true and st.slots[1].charId == "leizi", Tonelist(st))

    -- 7) 确认选择 → 开局，6 名玩家实际角色与 BP 选角一致
    local chosen = { "qiezi", "lazi", "lazi", "leizi", "qiezi", "taozi" }
    Menu.SetBPPicks(chosen)
    st = Menu.GetBPState()
    Check("confirm_setup_dup_ok", st.slots[1].charId == "qiezi" and st.slots[2].charId == "lazi"
        and st.slots[3].charId == "lazi" and DuplicateTonesDiffer(st), Tonelist(st))
    Menu.ClickStart()
    Check("confirm_starts_match", sim.state == sim.STATE.Countdown and Menu.GetState() == 1
        and Menu.GetScreen() == "home" and sim.attract == false,
        string.format("sim=%d menu=%d screen=%s attract=%s", sim.state, Menu.GetState(),
            tostring(Menu.GetScreen()), tostring(sim.attract)))
    local matchOk, detail = true, {}
    for _, p in pairs(Entities.Players) do
        local idx = (p.slot or 1) + (p.camp == Settings.Camp.Blue and 0 or 3)
        local want = chosen[idx]
        local got = p.charId
        if got ~= want then matchOk = false end
        detail[#detail + 1] = string.format("%s%d=%s", p.camp == Settings.Camp.Blue and "B" or "R",
            p.slot or 0, tostring(got))
    end
    table.sort(detail)
    Check("match_uses_bp_picks", matchOk, table.concat(detail, " "))
    Check("local_char_matches", GetMe() ~= nil and GetMe().charId == "qiezi", "local=" .. tostring(GetMe() and GetMe().charId))

    -- 8) 回到选角 → 重新进入 BP，固定一组含重复的选角供截图
    Standalone.BackToSelect()
    Check("back_to_select_home", sim.state == sim.STATE.Selecting and Menu.GetState() == 0
        and Menu.GetScreen() == "home", string.format("sim=%d screen=%s", sim.state, tostring(Menu.GetScreen())))
    Menu.ClickStart()
    Menu.SetBPPicks({ "leizi", "taozi", "leizi", "lazi", "lazi", "qiezi" })
    st = Menu.GetBPState()
    Check("shot_bp_ready", st.screen == "bp" and st.bpVisible == true and DuplicateTonesDiffer(st)
        and st.slots[1].charId == "leizi" and st.slots[3].charId == "leizi"
        and st.slots[4].charId == "lazi" and st.slots[5].charId == "lazi", Tonelist(st))
    P("RESULT pass=%d fail=%d", pass, fail)
end

Standalone.onTick = function(dt)
    t = t + dt
    if phase == "home" then
        if t < 0.45 then return end
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        RunFlow()
        phase = "shot"
    elseif phase == "shot" then
        ticks = ticks + 1
        if ticks == 20 then
            P("SHOT ready t=%.2f screen=%s", t, tostring(Menu.GetScreen()))
        end
    end
end

P("entry loaded")
