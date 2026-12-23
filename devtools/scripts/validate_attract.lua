-- ============================================================================
-- validate_attract.lua — 选角页背景 AI 演示对局 + 界面像素图片验证
-- 覆盖：选角页自动开始 3v3 AI 演示（持续游玩/自动换轮/不写战绩不发金币）
--       → 点开始进入正式对局（停止演示、恢复本地席位与输入）
--       → 结算后“再来一局”/暂停后“返回选角”重新恢复背景演示
--       → 金币/皮肤头像像素图片资源可加载
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local View = require("game.View")
local Hud = require("ui.Hud")
local Entities = require("game.Entities")

Profile.Reload()
Profile.SetTutorialSeen(true)
Profile.SetVolume(70)
Profile.SetMuted(false)
Profile.ResetProgress()

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
local nvg = Standalone.GetNvg()

local pass, fail = 0, 0
local t, phaseTimer = 0, 0
local phase = "wait_attract"
local snapA, roundElapsed, roundHats = nil, 0, 0
local backGames, backCoins = 0, 0

local function P(fmt, ...)
    print("[ATTRACT] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Count(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function IsBotVar(p)
    if p == nil or p.node == nil or p.node.GetVar == nil then return nil end
    local v = p.node:GetVar("IsBot")
    if v == nil or v:IsEmpty() then return nil end
    return v:GetBool()
end

local function PosSnapshot()
    local out = {}
    for id, p in pairs(Entities.Players) do
        out[id] = { x = p.node.position2D.x, y = p.node.position2D.y, char = p.charId }
    end
    return out
end

local function MovedCount(a, b)
    local moved = 0
    for id, pa in pairs(a) do
        local pb = b[id]
        if pb ~= nil and (math.abs(pa.x - pb.x) > 0.3 or math.abs(pa.y - pb.y) > 0.3) then
            moved = moved + 1
        end
    end
    return moved
end

local function CheckImages()
    local paths = { Settings.UI.CoinImage }
    for _, s in ipairs(Settings.Skins) do
        paths[#paths + 1] = Settings.SkinPortraitPath(s.id)
    end
    local okCount, details = 0, {}
    local prev = {}
    for _, path in ipairs(paths) do
        if prev[path] then
            okCount = okCount + 1
        else
            prev[path] = true
            local h = nvgCreateImage(nvg, path, 0)
            if h ~= nil and h > 0 then
                local w, hh = nvgImageSize(nvg, h)
                if (w or 0) > 0 and (hh or 0) > 0 then
                    okCount = okCount + 1
                    details[#details + 1] = string.format("%s=%dx%d", path:match("[^/]+$"), w, hh)
                    nvgDeleteImage(nvg, h)
                else
                    details[#details + 1] = path .. "=0size"
                end
            else
                details[#details + 1] = path .. "=fail"
            end
        end
    end
    Check("ui_images_ready", okCount == #paths and #paths == 1 + #Settings.Skins,
        string.format("%d/%d %s", okCount, #paths, table.concat(details, " ")))
end

local function EnterAttractChecks(tag, beforeGames, beforeCoins)
    Check(tag .. "_attract_on", sim.attract == true and sim.state == sim.STATE.Selecting
        and Menu.GetState() == 0,
        string.format("attract=%s state=%d menu=%d", tostring(sim.attract), sim.state, Menu.GetState()))
    Check(tag .. "_camera_detached", View.localPlayerId == 0 and IsBotVar(me) == true,
        string.format("viewerId=%s localIsBot=%s", tostring(View.localPlayerId), tostring(IsBotVar(me))))
    Check(tag .. "_hats_spawned", Count(Entities.Hats) >= Settings.Match.StartHatsPerBase * 2,
        "hats=" .. tostring(Count(Entities.Hats)))
    Check(tag .. "_local_seat_bot", Count(sim.attractBots or {}) == 1,
        "attractBots=" .. tostring(Count(sim.attractBots or {})))
    local r = Profile.Records()
    Check(tag .. "_no_profile_side_effect", r.games == beforeGames and Profile.GetCoins() == beforeCoins,
        string.format("games %d->%d coins %d->%d", beforeGames, r.games, beforeCoins, Profile.GetCoins()))
end

-- 背景演示活动检测（任意 AI 捡帽/携帽/蓄力/得分/雪球即算在玩）
local sawPlay = false

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if sim.attract and sim.state == sim.STATE.Selecting then
        if sim.blueScore + sim.redScore > 0 then sawPlay = true end
        for _, p in pairs(Entities.Players) do
            if #p.wornHats > 0 or p.hasSnowball or p.isCharging or p.isStunned then
                sawPlay = true
            end
            if (p.stats.hits or 0) + (p.stats.stolen or 0) + (p.stats.deposited or 0) > 0 then
                sawPlay = true
            end
        end
        if Count(Entities.Snowballs) > 0 then sawPlay = true end
    end

    if phase == "wait_attract" then
        if t < 0.6 then return end
        EnterAttractChecks("attract", 0, 0)
        local chars = 0
        for _, p in pairs(Entities.Players) do
            if p.charId ~= nil and p.charId ~= "" then chars = chars + 1 end
        end
        Check("attract_chars_assigned", chars == 6, "chars=" .. chars)
        CheckImages()
        snapA = PosSnapshot()
        phase = "action"
        phaseTimer = 0
        return
    end

    if phase == "action" then
        if phaseTimer < 2.6 and not (phaseTimer >= 1.6 and sawPlay) then return end
        local moved = MovedCount(snapA, PosSnapshot())
        Check("attract_ai_moves", moved >= 3, string.format("moved=%d/6 in %.2fs", moved, phaseTimer))
        Check("attract_live_play", sawPlay == true, "sawPlay=" .. tostring(sawPlay))
        EnterAttractChecks("attract_running", 0, 0)
        -- 触发一轮自动换轮：把计时器拨到临近结束
        sim.attractTimer = (sim.attractDuration or 26) - 0.05
        phase = "round_reset"
        phaseTimer = 0
        return
    end

    if phase == "round_reset" then
        if phaseTimer < 0.4 then return end
        roundHats = Count(Entities.Hats)
        roundElapsed = sim.elapsed
        Check("round_reset_keeps_attract", sim.attract == true and sim.state == sim.STATE.Selecting
            and Menu.GetState() == 0,
            string.format("attract=%s state=%d", tostring(sim.attract), sim.state))
        local cap = Settings.Match.StartHatsPerBase
        Check("round_reset_fresh_round", sim.blueScore <= cap and sim.redScore <= cap
            and sim.winner == 0 and roundElapsed < 1.0 and (sim.attractTimer or 0) < 2.0,
            string.format("score=%d:%d cap=%d winner=%d elapsed=%.2f timer=%.2f",
                sim.blueScore, sim.redScore, cap, sim.winner, roundElapsed, sim.attractTimer or -1))
        Check("round_reset_hats", roundHats >= Settings.Match.StartHatsPerBase * 2,
            "hats=" .. tostring(roundHats))
        Check("round_reset_single_local_bot", Count(sim.attractBots or {}) == 1,
            "attractBots=" .. tostring(Count(sim.attractBots or {})))
        -- 点开始按钮：主界面 → 进入 BP 选角（演示不停）→ 确认选择 → 正式对局
        Menu.ClickStart()
        Check("start_enters_bp", Menu.GetScreen() == "bp" and sim.state == sim.STATE.Selecting
            and sim.attract == true and Menu.GetState() == 0,
            string.format("screen=%s state=%d attract=%s menu=%d", tostring(Menu.GetScreen()),
                sim.state, tostring(sim.attract), Menu.GetState()))
        Menu.ClickStart()
        Check("start_stops_attract", sim.attract == false and sim.state == sim.STATE.Countdown
            and Menu.GetState() == 1,
            string.format("attract=%s state=%d menu=%d", tostring(sim.attract), sim.state, Menu.GetState()))
        Check("start_restores_seat", View.localPlayerId == me.id and IsBotVar(me) == false
            and Count(sim.attractBots or {}) == 0,
            string.format("viewerId=%s localId=%s localIsBot=%s bots=%d",
                tostring(View.localPlayerId), tostring(me.id), tostring(IsBotVar(me)),
                Count(sim.attractBots or {})))
        Check("start_hats_piles_only", Count(Entities.Hats) == Settings.Match.StartHatsPerBase * 2,
            "hats=" .. tostring(Count(Entities.Hats)))
        phase = "playing"
        phaseTimer = 0
        return
    end

    if phase == "playing" then
        if sim.state == sim.STATE.Playing then
            Check("match_playing_no_attract", sim.attract == false and View.localPlayerId == me.id
                and IsBotVar(me) == false,
                string.format("attract=%s viewerId=%s", tostring(sim.attract), tostring(View.localPlayerId)))
            Standalone.ForceEnd(Settings.Camp.Blue)
            phase = "gameover"
            phaseTimer = 0
        elseif phaseTimer > 6.0 then
            Check("match_playing_no_attract", false, "countdown timeout state=" .. tostring(sim.state))
            phase = "done"
        end
        return
    end

    if phase == "gameover" then
        if phaseTimer < 0.35 then return end
        local r = Profile.Records()
        local coinsAfter = Profile.GetCoins()
        Check("gameover_recorded", sim.state == sim.STATE.GameOver and Menu.GetState() == 3
            and Hud.record ~= nil and r.games == 1 and coinsAfter > 0 and sim.attract == false,
            string.format("state=%d menu=%d games=%d coins=%d rec=%s", sim.state, Menu.GetState(),
                r.games, coinsAfter, tostring(Hud.record ~= nil)))
        Standalone.Restart()
        Check("restart_clean_selecting", sim.state == sim.STATE.Selecting and Menu.GetState() == 0
            and Count(Entities.Hats) == 0 and sim.attract == false and sim.blueScore == 0 and sim.redScore == 0,
            string.format("state=%d hats=%d attract=%s", sim.state, Count(Entities.Hats), tostring(sim.attract)))
        phase = "restart_attract"
        phaseTimer = 0
        return
    end

    if phase == "restart_attract" then
        if phaseTimer < 0.6 then return end
        EnterAttractChecks("restart", 1, Profile.GetCoins())
        -- 正式开局后再返回选角：背景演示也要恢复
        Standalone.StartMatch("qiezi")
        Check("second_start_ok", sim.state == sim.STATE.Countdown and sim.attract == false
            and View.localPlayerId == me.id and IsBotVar(me) == false,
            string.format("state=%d attract=%s viewerId=%s", sim.state, tostring(sim.attract),
                tostring(View.localPlayerId)))
        phase = "back_select"
        phaseTimer = 0
        return
    end

    if phase == "back_select" then
        if phaseTimer < 0.2 then return end
        local gamesBefore = Profile.Records().games
        local coinsBefore = Profile.GetCoins()
        Standalone.BackToSelect()
        Check("back_select_clean", sim.state == sim.STATE.Selecting and Menu.GetState() == 0
            and Count(Entities.Hats) == 0 and sim.attract == false and View.localPlayerId == me.id,
            string.format("state=%d hats=%d attract=%s viewerId=%s", sim.state, Count(Entities.Hats),
                tostring(sim.attract), tostring(View.localPlayerId)))
        phase = "back_attract"
        phaseTimer = 0
        backGames, backCoins = gamesBefore, coinsBefore
        return
    end

    if phase == "back_attract" then
        if phaseTimer < 0.6 then return end
        EnterAttractChecks("back", backGames, backCoins)
        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "done"
        return
    end
end

P("entry loaded")
