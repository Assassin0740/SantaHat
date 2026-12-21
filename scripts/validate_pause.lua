-- ============================================================================
-- validate_pause.lua — 暂停/设置/持久化/重开链路自动化验证
-- 覆盖：玩法说明开关与已读标记 → 音量/静音回调 → 存档重读持久化
--       → 选角期不可暂停 → 对局暂停冻结时间/物理/输入 → 恢复后继续推进
--       → 暂停中返回选角完整清零 → 再开一局 → 强制结算写生涯记录
--       → 再来一局重置完整 → 回到倒计时可正常再开
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Input = require("core.Input")
local Sfx = require("core.Sfx")
local Profile = require("core.Profile")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local function GetMe() return Standalone.GetLocalPlayer() end

local t, phaseTimer, tick = 0, 0, 0
local phase = "init"
local passCount, failCount = 0, 0

local function P(fmt, ...)
    print("[PAUSE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then
        passCount = passCount + 1
        P("CHECK %s PASS %s", name, detail or "")
    else
        failCount = failCount + 1
        P("CHECK %s FAIL %s", name, detail or "")
    end
end

local function HatCount()
    local n = 0
    for _ in pairs(Entities.Hats) do n = n + 1 end
    return n
end

local elapsed0, timeLeft0, xPause, beforeGames, beforeWins = 0, 0, 0, 0, 0
local pauseT = 0

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "init" then
        if t < 0.4 then return end
        -- 1) 玩法说明：首局/菜单可开合，关闭后记录已读
        Profile.SetTutorialSeen(false)
        Menu.ShowHelp()
        Check("help_show", Menu.IsHelpVisible() == true)
        Menu.HideHelp()
        Check("help_hide", Menu.IsHelpVisible() == false)
        Check("help_seen_saved", Profile.Get().tutorialSeen == true,
            "tutorialSeen=" .. tostring(Profile.Get().tutorialSeen))

        -- 2) 音量/静音走真实控件回调并写入 Profile
        Menu.SetVolume(35)
        Check("volume_callback", Profile.Get().volume == 35 and math.abs(Sfx.GetVolume() - 0.35) < 0.001,
            string.format("profile=%d sfx=%.2f", Profile.Get().volume, Sfx.GetVolume()))
        Menu.SetMuted(true)
        Check("mute_callback", Profile.Get().muted == true and Sfx.IsMuted() == true,
            "muted=" .. tostring(Sfx.IsMuted()))

        -- 3) 重新读盘仍能恢复（持久化）
        local loaded = Profile.Reload()
        Check("persist_reload", loaded.volume == 35 and loaded.muted == true,
            string.format("reload volume=%d muted=%s", loaded.volume, tostring(loaded.muted)))

        -- 恢复默认设置，避免污染后续手动体验
        Menu.SetVolume(70)
        Menu.SetMuted(false)
        Check("volume_restore", Profile.Get().volume == 70 and math.abs(Sfx.GetVolume() - 0.70) < 0.001,
            string.format("profile=%d sfx=%.2f", Profile.Get().volume, Sfx.GetVolume()))
        Check("mute_restore", Profile.Get().muted == false and Sfx.IsMuted() == false)

        -- 4) 选角阶段暂停无效
        Standalone.SetPaused(true)
        Check("no_pause_in_select", Standalone.IsPaused() == false and Menu.IsPaused() == false)

        beforeGames = Profile.Records().games
        beforeWins = Profile.Records().wins
        Standalone.StartMatch("taozi")
        P("START#1 state=%d", sim.state)
        phase = "wait_playing"
        phaseTimer = 0
        return
    end

    if phase == "wait_playing" then
        if sim.state == sim.STATE.Playing then
            Input.override = { moveX = 1 }
            P("PLAYING tick=%d elapsed=%.2f x=%.2f", tick, sim.elapsed, GetMe().node.position2D.x)
            phase = "pre_pause"
            phaseTimer = 0
        end
        return
    end

    if phase == "pre_pause" then
        if phaseTimer >= 0.4 then
            elapsed0 = sim.elapsed
            timeLeft0 = sim.timeLeft
            xPause = GetMe().node.position2D.x
            Standalone.SetPaused(true)
            P("PAUSE_CALL elapsed=%.3f left=%.2f x=%.2f paused=%s menuPaused=%s",
                elapsed0, timeLeft0, xPause, tostring(Standalone.IsPaused()), tostring(Menu.IsPaused()))
            Check("pause_enter", Standalone.IsPaused() == true and Menu.IsPaused() == true)
            pauseT = 0
            phase = "paused"
            phaseTimer = 0
        end
        return
    end

    if phase == "paused" then
        pauseT = pauseT + dt
        if phaseTimer >= 0.7 then
            local xNow = GetMe().node.position2D.x
            local dElapsed = sim.elapsed - elapsed0
            local dLeft = sim.timeLeft - timeLeft0
            local dX = xNow - xPause
            P("PAUSED t=%.2f tick=%d dElapsed=%.4f dLeft=%.4f dX=%.4f state=%d",
                pauseT, tick, dElapsed, dLeft, dX, sim.state)
            Check("pause_freeze_time", math.abs(dElapsed) < 0.001 and math.abs(dLeft) < 0.001,
                string.format("dElapsed=%.4f dLeft=%.4f", dElapsed, dLeft))
            Check("pause_freeze_input", math.abs(dX) < 0.001 and sim:CanControl() and
                sim.state == sim.STATE.Playing,
                string.format("dX=%.4f state=%d", dX, sim.state))
            Standalone.SetPaused(false)
            P("RESUME elapsed=%.3f", sim.elapsed)
            Check("resume_state", Standalone.IsPaused() == false and Menu.IsPaused() == false)
            phase = "resumed"
            phaseTimer = 0
        end
        return
    end

    if phase == "resumed" then
        if phaseTimer >= 0.5 then
            local dElapsed = sim.elapsed - elapsed0
            local dX = GetMe().node.position2D.x - xPause
            P("RESUMED dElapsed=%.3f dX=%.3f x=%.2f", dElapsed, dX, GetMe().node.position2D.x)
            Check("resume_advances", dElapsed > 0.35, string.format("dElapsed=%.3f", dElapsed))
            Check("resume_input_works", dX > 0.5, string.format("dX=%.3f", dX))
            Input.override = nil

            -- 暂停中返回选角：必须完整清零并退出暂停
            Standalone.SetPaused(true)
            Standalone.BackToSelect()
            P("BACK_TO_SELECT state=%d paused=%s menuPaused=%s menuState=%d hats=%d score=%d:%d",
                sim.state, tostring(Standalone.IsPaused()), tostring(Menu.IsPaused()),
                Menu.GetState(), HatCount(), sim.blueScore, sim.redScore)
            Check("back_reset_state", sim.state == sim.STATE.Selecting and Menu.GetState() == 0)
            Check("back_clear_pause", Standalone.IsPaused() == false and Menu.IsPaused() == false)
            Check("back_clear_hats", HatCount() == 0 and sim.blueScore == 0 and sim.redScore == 0
                and sim.winner == 0 and sim.winnerText == "", string.format("hats=%d", HatCount()))
            phase = "select_again"
            phaseTimer = 0
        end
        return
    end

    if phase == "select_again" then
        if phaseTimer >= 0.2 then
            Standalone.StartMatch("qiezi")
            P("START#2 char=qiezi state=%d", sim.state)
            phase = "wait_playing2"
            phaseTimer = 0
        end
        return
    end

    if phase == "wait_playing2" then
        if sim.state == sim.STATE.Playing then
            Standalone.ForceEnd(Settings.Camp.Blue)
            phase = "after_end"
            phaseTimer = 0
        end
        return
    end

    if phase == "after_end" then
        if phaseTimer >= 0.25 then
            local rec = Hud.record
            local r = Profile.Records()
            P("GAMEOVER state=%d menuState=%d winner=%d reason=%d record=%s games=%d wins=%d streak=%d",
                sim.state, Menu.GetState(), sim.winner, sim.reason,
                rec and "yes" or "no", r.games, r.wins, r.streak)
            Check("end_state", sim.state == sim.STATE.GameOver and Menu.GetState() == 3)
            Check("record_set", rec ~= nil and rec.won == true, rec and ("won=" .. tostring(rec.won)) or "nil")
            Check("record_saved", r.games == beforeGames + 1 and r.wins == beforeWins + 1
                and r.streak >= 1, string.format("games=%d wins=%d streak=%d", r.games, r.wins, r.streak))
            Check("record_hud", Hud.record ~= nil and Hud.record.games == r.games)

            -- 再来一局：完整重置
            Standalone.Restart()
            Check("restart_reset", sim.state == sim.STATE.Selecting and sim.winner == 0
                and sim.blueScore == 0 and sim.redScore == 0 and HatCount() == 0
                and Menu.GetState() == 0 and Hud.record == nil,
                string.format("state=%d hats=%d", sim.state, HatCount()))
            Standalone.StartMatch("lazi")
            Check("third_start", sim.state == sim.STATE.Countdown and sim.timeLeft == Settings.Match.Duration,
                string.format("state=%d left=%.1f", sim.state, sim.timeLeft))

            P("RESULT pass=%d fail=%d", passCount, failCount)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
