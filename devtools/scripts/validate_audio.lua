-- ============================================================================
-- validate_audio.lua — 音效/音乐注册表、默认开关、音乐状态切换验证（验证模式自动静默）
-- 覆盖：默认开声开音乐（audioRev=3）、菜单/Sfx/Profile 三处开关一致、BGM 曲目随状态切换
--       （菜单→menu；对战/结算共用 battle 一首，结算不切歌）、
--       核心/新增对局/UI 音效均已注册、静音/音乐开关往返恢复。
-- ============================================================================

local Standalone = require("network.Standalone")
local Profile = require("core.Profile")
local Sfx = require("core.Sfx")
local Menu = require("ui.Menu")

Profile.SetTutorialSeen(true)
Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local done = false
local pass, fail = 0, 0

local function P(fmt, ...)
    print("[AUDIO] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local GAMEPLAY_SOUNDS = {
    "sfx_pop", "sfx_slash", "sfx_charge", "sfx_cheer",
    "sfx_jump", "sfx_bump", "sfx_splat", "sfx_hit", "sfx_clash",
    "sfx_pick", "sfx_deposit", "sfx_score", "sfx_down", "sfx_respawn",
    "sfx_charge_full", "sfx_countdown", "sfx_go", "sfx_warning", "sfx_lose",
}
local UI_SOUNDS = {
    "ui_click", "ui_select", "ui_switch", "ui_confirm", "ui_back",
    "ui_open", "ui_close", "ui_toggle", "ui_error", "ui_buy", "ui_reward",
}

P("entry loaded")

Standalone.onTick = function(dt)
    t = t + dt
    if done or t < 0.5 then return end
    done = true

    Check("audio_validation_silent", Sfx.IsSilentMode() == true)
    local prof = Profile.Get()
    Check("audio_profile_rev3", prof.audioRev == 3, "rev=" .. tostring(prof.audioRev))
    Check("audio_default_audible", prof.muted == false and prof.musicOn == true,
        string.format("muted=%s musicOn=%s", tostring(prof.muted), tostring(prof.musicOn)))
    Check("audio_ui_state_synced", Menu.IsMuted() == Sfx.IsMuted() and Sfx.IsMuted() == prof.muted
        and Menu.GetMusicOn() == Sfx.IsMusicEnabled() and Sfx.IsMusicEnabled() == prof.musicOn,
        string.format("menuMuted=%s sfxMuted=%s menuMusic=%s sfxMusic=%s",
            tostring(Menu.IsMuted()), tostring(Sfx.IsMuted()),
            tostring(Menu.GetMusicOn()), tostring(Sfx.IsMusicEnabled())))

    -- 音乐曲目随对局状态切换：0 菜单 → menu；1/2 对战 → battle；3 结算仍为 battle（不切歌，连续循环）
    Check("music_track_menu", Sfx.GetMusicTrack() == "menu", tostring(Sfx.GetMusicTrack()))
    Sfx.OnState(1)
    local battleTrack = Sfx.GetMusicTrack()
    Sfx.OnState(2)
    local battleTrack2 = Sfx.GetMusicTrack()
    Sfx.OnState(3)
    local resultTrack = Sfx.GetMusicTrack()
    Sfx.OnState(0)
    local menuTrack = Sfx.GetMusicTrack()
    Check("music_track_states",
        battleTrack == "battle" and battleTrack2 == "battle" and resultTrack == "battle" and menuTrack == "menu",
        string.format("%s/%s/%s/%s", tostring(battleTrack), tostring(battleTrack2),
            tostring(resultTrack), tostring(menuTrack)))

    -- 注册表：核心 4 个原素材 + 15 个对局音效 + 11 个 UI 音效
    local missingGameplay = {}
    for _, n in ipairs(GAMEPLAY_SOUNDS) do
        if not Sfx.HasSound(n) then missingGameplay[#missingGameplay + 1] = n end
    end
    Check("sound_registry_gameplay", #missingGameplay == 0,
        string.format("count=%d missing=%s", #GAMEPLAY_SOUNDS, table.concat(missingGameplay, ",")))
    local missingUi = {}
    for _, n in ipairs(UI_SOUNDS) do
        if not Sfx.HasSound(n) then missingUi[#missingUi + 1] = n end
    end
    Check("sound_registry_ui", #missingUi == 0,
        string.format("count=%d missing=%s", #UI_SOUNDS, table.concat(missingUi, ",")))
    local all = Sfx.GetRegisteredSounds()
    Check("sound_registry_total", #all >= #GAMEPLAY_SOUNDS + #UI_SOUNDS,
        string.format("registered=%d", #all))

    -- 未知音效不崩溃（静默兜底）
    local okUnknown = pcall(function() Sfx.Play("__not_a_sound__") end)
    Check("sound_unknown_safe", okUnknown == true)

    -- 音乐/静音开关往返并恢复原值
    local music0, mute0 = prof.musicOn, prof.muted
    Menu.SetMusicOn(false)
    local offOk = (Sfx.IsMusicEnabled() == false and Profile.Get().musicOn == false)
    Menu.SetMusicOn(true)
    local onOk = (Sfx.IsMusicEnabled() == true and Profile.Get().musicOn == true)
    Menu.SetMuted(true)
    local mutedOk = (Sfx.IsMuted() == true and Profile.Get().muted == true)
    Menu.SetMuted(false)
    local unmutedOk = (Sfx.IsMuted() == false and Profile.Get().muted == false)
    Check("audio_toggle_roundtrip", offOk and onOk and mutedOk and unmutedOk,
        string.format("off=%s on=%s muted=%s unmuted=%s", tostring(offOk), tostring(onOk),
            tostring(mutedOk), tostring(unmutedOk)))
    Menu.SetMusicOn(music0)
    Menu.SetMuted(mute0)

    Check("audio_state_kept_selecting", sim ~= nil and sim.state == sim.STATE.Selecting)
    P("RESULT pass=%d fail=%d", pass, fail)
end
