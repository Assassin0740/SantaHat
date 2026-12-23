-- ============================================================================
-- Sfx.lua — 游戏音效 / 背景音乐
-- 核心 4 个原素材与 2 首 BGM 来自 戳你泡泡一(KickBubble) / 戳你泡泡二(Split Mask)：
--   bgm_menu（菜单）+ bgm_battle（原获胜曲裁剪首尾静音后，作为对战与结算共用的循环曲）；
--   原 150BPM 对战胜负分轨已取消，结算不再切歌，音乐无缝连续循环。
-- 其余缺失场景音效取自 Kenney CC0 素材包（interface-sounds / impact-sounds /
-- digital-audio / rpg-audio），并统一叠入戳你泡泡 pop/slash 纹理、统一 44.1kHz 单声道
-- 与 -3dBFS 峰值规格，听感与原有泡泡音效保持同一套轻快卡通风格。
-- 背景音乐/音效开关持久化在 Profile（默认开声音、开音乐）；
-- 自动化验证/测试脚本运行时整条音频链路直接静默（不初始化 SoundPlayer，绝不外放）。
-- ============================================================================

local SoundPlayer = require("urhox-libs.Audio.SoundPlayer")
local Telemetry = require("core.Telemetry")
local Settings = require("config.Settings")

local Sfx = {}

local inited_ = false
local silent_ = false     -- 验证/测试脚本：完全不出声
local failedSounds_ = {}
local volume_ = 0.7
local muted_ = false
local musicEnabled_ = false
local localCamp_ = nil
local localPlayerId_ = 0
local listenerX_, listenerY_ = nil, nil
local MUSIC_GAIN = 0.48

local currentLoop_ = nil
local currentTrack_ = nil
local wantedTrack_ = nil

-- 音效注册表：pitchJitter 让同一素材多次触发不机械重复；priority 决定满池抢占顺序
local SFX_REGISTRY = {
    -- 戳你泡泡原素材（保留原味，sfx_charge/sfx_cheer 做了裁切与响度归一）
    sfx_pop    = { path = "audio/sfx_pop.mp3",    max = 6, priority = 8, gain = 0.86, pitchJitter = 0.06 },
    sfx_slash  = { path = "audio/sfx_slash.mp3",  max = 4, priority = 5, gain = 0.62, pitchJitter = 0.07 },
    sfx_charge = { path = "audio/sfx_charge.wav", max = 2, priority = 6, gain = 0.42, pitchJitter = 0.03 },
    sfx_cheer  = { path = "audio/sfx_cheer.wav",  max = 1, priority = 9, gain = 0.90 },
    -- 对局反馈（Kenney CC0 素材叠戳你泡泡纹理）
    sfx_jump        = { path = "audio/sfx_jump.wav",        max = 4, priority = 3, gain = 0.42, pitchJitter = 0.06 },
    sfx_bump        = { path = "audio/sfx_bump.wav",        max = 4, priority = 4, gain = 0.50, pitchJitter = 0.08 },
    sfx_splat       = { path = "audio/sfx_splat.wav",       max = 6, priority = 7, gain = 0.72, pitchJitter = 0.07 },
    sfx_hit         = { path = "audio/sfx_hit.wav",         max = 5, priority = 9, gain = 0.85, pitchJitter = 0.05 },
    sfx_clash       = { path = "audio/sfx_clash.wav",       max = 4, priority = 7, gain = 0.60, pitchJitter = 0.06 },
    sfx_pick        = { path = "audio/sfx_pick.wav",        max = 4, priority = 6, gain = 0.62, pitchJitter = 0.04 },
    sfx_deposit     = { path = "audio/sfx_deposit.wav",     max = 3, priority = 8, gain = 0.78, pitchJitter = 0.03 },
    sfx_score       = { path = "audio/sfx_score.wav",       max = 3, priority = 8, gain = 0.70, pitchJitter = 0.02 },
    sfx_down        = { path = "audio/sfx_down.wav",        max = 4, priority = 8, gain = 0.80, pitchJitter = 0.04 },
    sfx_respawn     = { path = "audio/sfx_respawn.wav",     max = 3, priority = 6, gain = 0.50, pitchJitter = 0.04 },
    sfx_charge_full = { path = "audio/sfx_charge_full.wav", max = 3, priority = 7, gain = 0.55, pitchJitter = 0.03 },
    sfx_countdown   = { path = "audio/sfx_countdown.wav",   max = 2, priority = 7, gain = 0.55 },
    sfx_go          = { path = "audio/sfx_go.wav",          max = 1, priority = 9, gain = 0.72 },
    sfx_warning     = { path = "audio/sfx_warning.wav",     max = 1, priority = 9, gain = 0.75 },
    sfx_lose        = { path = "audio/sfx_lose.wav",        max = 2, priority = 8, gain = 0.78 },
    -- 界面交互
    ui_click        = { path = "audio/ui_click.wav",   max = 4, priority = 6, gain = 0.55, pitchJitter = 0.02 },
    ui_select       = { path = "audio/ui_select.wav",  max = 4, priority = 6, gain = 0.60, pitchJitter = 0.02 },
    ui_switch       = { path = "audio/ui_switch.wav",  max = 3, priority = 6, gain = 0.58, pitchJitter = 0.02 },
    ui_confirm      = { path = "audio/ui_confirm.wav", max = 2, priority = 8, gain = 0.68 },
    ui_back         = { path = "audio/ui_back.wav",    max = 4, priority = 5, gain = 0.55, pitchJitter = 0.02 },
    ui_open         = { path = "audio/ui_open.wav",    max = 2, priority = 5, gain = 0.50, pitchJitter = 0.02 },
    ui_close        = { path = "audio/ui_close.wav",   max = 2, priority = 5, gain = 0.50, pitchJitter = 0.02 },
    ui_toggle       = { path = "audio/ui_toggle.wav",  max = 3, priority = 5, gain = 0.50, pitchJitter = 0.02 },
    ui_error        = { path = "audio/ui_error.wav",   max = 2, priority = 7, gain = 0.60 },
    ui_buy          = { path = "audio/ui_buy.wav",     max = 2, priority = 8, gain = 0.70 },
    ui_reward       = { path = "audio/ui_reward.wav",  max = 2, priority = 8, gain = 0.72 },
}

local KNOWN_SOUNDS = {}
for name in pairs(SFX_REGISTRY) do KNOWN_SOUNDS[name] = true end

-- 按 Settings.Sfx 里的规格播放一个反馈音效（含可选叠加层）；规格缺字段时回退默认值。
local function PlaySpec(spec)
    if type(spec) ~= "table" or spec.sound == nil then return end
    Sfx.Play(spec.sound, {
        gain = spec.gain or 1,
        pitch = spec.pitch or 1,
        delay = spec.delay or 0,
    })
    local extra = spec.extra
    if type(extra) == "table" and extra.sound ~= nil then
        Sfx.Play(extra.sound, {
            gain = extra.gain or 1,
            pitch = extra.pitch or 1,
            delay = extra.delay or 0,
        })
    end
end

local MUSIC_REGISTRY = {
    menu   = { name = "bgm_menu",   path = "audio/bgm_menu.mp3" },
    -- 对战/结算共用一首：原获胜曲裁掉首尾静音，按 16 小节（29.538s）无缝循环
    battle = { name = "bgm_battle", path = "audio/bgm_battle.mp3" },
}

local STATE_TRACK = {
    [0] = "menu",
    [1] = "battle",
    [2] = "battle",
    [3] = "battle",   -- 结算沿用对战曲，不切歌
}

-- ----------------------------------------------------------------------------
-- 内部：验证/测试入口检测（调用栈里出现 validate 脚本时静默）
-- ----------------------------------------------------------------------------

local function IsValidationRun()
    local level = 3
    while true do
        local info = debug.getinfo(level, "S")
        if info == nil then break end
        local src = info.source or ""
        if src:find("validate", 1, true) ~= nil then
            return true
        end
        level = level + 1
    end
    return false
end

-- ----------------------------------------------------------------------------
-- 内部：背景音乐控制
-- ----------------------------------------------------------------------------

local function StopActiveLoop(fade)
    if currentLoop_ ~= nil then
        local loop = currentLoop_
        pcall(function() loop:Stop(fade or 0.2) end)
        currentLoop_ = nil
        currentTrack_ = nil
    end
end

local function SyncMusic()
    if not inited_ or silent_ then return end
    local audible = musicEnabled_ and (not muted_) and volume_ > 0 and wantedTrack_ ~= nil
    if not audible then
        if currentLoop_ ~= nil then StopActiveLoop(0.2) end
        return
    end
    if currentTrack_ ~= wantedTrack_ then
        StopActiveLoop(0.2)
        local info = MUSIC_REGISTRY[wantedTrack_]
        if info ~= nil then
            local ok, loop = pcall(function()
                return SoundPlayer.Loop(info.name, { bus = "Music", gain = 0, offset = 0, smoothing = 4 })
            end)
            if ok and loop ~= nil then
                currentLoop_ = loop
                currentTrack_ = wantedTrack_
            else
                Telemetry.Log("resource_error", { kind = "sound", reason = "music_failed", name = info.name })
            end
        end
    end
    if currentLoop_ ~= nil then
        pcall(function() currentLoop_:SetGain(volume_ * MUSIC_GAIN) end)
    end
end

-- ----------------------------------------------------------------------------
-- 生命周期
-- ----------------------------------------------------------------------------

---@param scene Scene
function Sfx.Init(scene)
    if inited_ then return end
    if IsValidationRun() and not silent_ then
        -- 自动化验证：逻辑照常（注册表/音量/异常记录），但不初始化音频输出
        silent_ = true
        inited_ = true
        print("[Sfx] 验证/测试模式：音频静默（不初始化音频输出）")
        return
    end
    local ok, err = pcall(function()
        SoundPlayer.Init({ scene = scene, voices = { Sfx = 12, Music = 2 } })
        for name, opt in pairs(SFX_REGISTRY) do
            local o = { bus = "Sfx" }
            for k, v in pairs(opt) do o[k] = v end
            SoundPlayer.Register(name, o)
        end
        for _, info in pairs(MUSIC_REGISTRY) do
            SoundPlayer.Register(info.name, { bus = "Music", path = info.path, max = 2, gain = 1 })
        end
    end)
    if not ok then
        print("[Sfx] 初始化失败：" .. tostring(err))
        Telemetry.Log("resource_error", { kind = "audio", reason = "init_failed" })
        return
    end
    inited_ = true
    SyncMusic()
end

function Sfx.Shutdown()
    if not inited_ then return end
    if not silent_ then
        StopActiveLoop(0)
        pcall(function() SoundPlayer.Shutdown() end)
    end
    inited_ = false
end

-- ----------------------------------------------------------------------------
-- 音量 / 静音 / 音乐开关
-- ----------------------------------------------------------------------------

--- 设置主音量（0..1），静音时不出声
---@param v number
function Sfx.SetVolume(v)
    volume_ = math.max(0, math.min(1, tonumber(v) or 0))
    SyncMusic()
end

---@return number
function Sfx.GetVolume()
    return volume_
end

---@param muted boolean
function Sfx.SetMuted(muted)
    muted_ = muted == true
    SyncMusic()
end

---@return boolean
function Sfx.IsMuted()
    return muted_
end

--- 背景音乐开关（默认关）
---@param enabled boolean
function Sfx.SetMusicEnabled(enabled)
    musicEnabled_ = enabled == true
    SyncMusic()
end

---@return boolean
function Sfx.IsMusicEnabled()
    return musicEnabled_
end

--- 本地玩家阵营（用于 GameOver / Score 区分己方与敌方；0/nil 表示无本地玩家）
---@param camp integer|nil
function Sfx.SetLocalCamp(camp)
    localCamp_ = tonumber(camp)
end

--- 本地玩家 id（用于把自己的动作/受击与远处 AI 区分，避免被远处音效淹没）
---@param id integer|nil
function Sfx.SetLocalPlayer(id)
    localPlayerId_ = tonumber(id) or 0
end

--- 听者位置（通常为本地玩家位置）：按距离衰减远处 AI 的事件音量，超过 24 米静默
---@param x number|nil
---@param y number|nil
function Sfx.SetListener(x, y)
    if x == nil or y == nil then
        listenerX_, listenerY_ = nil, nil
    else
        listenerX_, listenerY_ = x, y
    end
end

--- 事件到听者的距离衰减系数 0..1（己方相关事件恒为 1，无坐标事件恒为 1）
---@param ev table
---@return number
local function EventAtten(ev)
    if localPlayerId_ ~= 0 and (ev.playerId == localPlayerId_ or ev.targetId == localPlayerId_) then
        return 1
    end
    if ev.x == nil or ev.y == nil or listenerX_ == nil then return 1 end
    local dx = ev.x - listenerX_
    local dy = ev.y - listenerY_
    local d = math.sqrt(dx * dx + dy * dy)
    if d <= 5.0 then return 1 end
    if d >= 24.0 then return 0 end
    return (24.0 - d) / 19.0
end

-- ----------------------------------------------------------------------------
-- 播放
-- ----------------------------------------------------------------------------

---@param name string
---@param opts? table
function Sfx.Play(name, opts)
    if not inited_ then return end
    if not KNOWN_SOUNDS[name] then
        if not failedSounds_[name] then
            failedSounds_[name] = true
            Telemetry.Log("resource_error", { kind = "sound", reason = "play_failed", name = name })
        end
        return
    end
    if silent_ or muted_ or volume_ <= 0 then return end
    local o = {}
    if type(opts) == "table" then
        for k, v in pairs(opts) do o[k] = v end
    end
    o.gain = (o.gain or 1) * volume_
    local ok = pcall(function() SoundPlayer.Play(name, o) end)
    if not ok and not failedSounds_[name] then
        failedSounds_[name] = true
        Telemetry.Log("resource_error", { kind = "sound", reason = "play_failed", name = name })
    end
end

--- 切换背景音乐曲目（"menu" | "battle" | nil）；音乐关闭时只记录目标曲目
---@param track string|nil
function Sfx.PlayMusic(track)
    if track ~= nil and MUSIC_REGISTRY[track] == nil then track = nil end
    wantedTrack_ = track
    SyncMusic()
end

--- 按对局状态切换 BGM：0 选角/菜单 → menu；1/2 倒计时/对局 → battle；3 结算仍为 battle（连续循环不切歌）
---@param state integer
function Sfx.OnState(state)
    Sfx.PlayMusic(STATE_TRACK[state] or "menu")
end

--- 当前目标曲目（验证用）
---@return string|nil
function Sfx.GetMusicTrack()
    return wantedTrack_
end

--- 当前是否处于验证静默模式（验证用）
---@return boolean
function Sfx.IsSilentMode()
    return silent_
end

--- 已注册音效名列表（排序；验证/调试用）
---@return string[]
function Sfx.GetRegisteredSounds()
    local out = {}
    for name in pairs(SFX_REGISTRY) do out[#out + 1] = name end
    table.sort(out)
    return out
end

---@param name string
---@return boolean
function Sfx.HasSound(name)
    return KNOWN_SOUNDS[name] == true
end

-- ----------------------------------------------------------------------------
-- 事件 → 音效（只用真实素材：戳你泡泡的泡泡爆炸/剑气/蓄力/欢呼，用音高变化区分场景）
-- ----------------------------------------------------------------------------

--- 事件驱动音效：按事件语义映射到对应素材；带坐标的事件按听者距离衰减
---@param ev table
function Sfx.OnEvent(ev)
    if not inited_ or silent_ then return end
    local function PlayEvent(name, opts)
        local g = EventAtten(ev)
        if g <= 0.04 then return end
        local o = opts or {}
        if g < 1 then
            local scaled = {}
            for k, v in pairs(o) do scaled[k] = v end
            scaled.gain = (o.gain or 1) * g
            o = scaled
        end
        Sfx.Play(name, o)
    end
    local n = ev.event
    if n == "HitPlayer" then
        PlayEvent("sfx_hit", { gain = 0.88, pitch = 0.94 + 0.12 * (ev.power or 0.5) })
        if (ev.dropped or 0) > 0 then PlayEvent("sfx_pop", { gain = 0.55, pitch = 0.82 }) end
    elseif n == "HitGround" then
        PlayEvent("sfx_splat", { gain = 0.60, pitch = 0.94 })
    elseif n == "SnowballBurst" then
        PlayEvent("sfx_splat", { gain = 0.66, pitch = 1.16 })
    elseif n == "SnowballClash" then
        PlayEvent("sfx_clash", { gain = 0.66, pitch = 0.92 + 0.14 * (ev.power or 0) })
    elseif n == "Throw" then
        PlayEvent("sfx_slash", { gain = 0.52, pitch = 0.96 + 0.22 * (ev.power or 0.5) })
    elseif n == "ChargeStart" then
        if localPlayerId_ == 0 or ev.playerId == localPlayerId_ then
            Sfx.Play("sfx_charge", { gain = 0.42 })
        else
            PlayEvent("sfx_charge", { gain = 0.22 })
        end
    elseif n == "ChargeFull" then
        PlayEvent("sfx_charge_full", { gain = 0.55 })
    elseif n == "Jump" then
        PlayEvent("sfx_jump", { gain = 0.42, pitch = (ev.n or 1) > 1 and 1.1 or 1.0 })
    elseif n == "Pick" then
        PlayEvent("sfx_pick", { gain = 0.62 })
    elseif n == "Steal" then
        PlayEvent("sfx_pick", { gain = 0.76, pitch = 1.16 })
        PlayEvent("sfx_slash", { gain = 0.34, pitch = 1.32 })
    elseif n == "Deposit" then
        PlayEvent("sfx_deposit", { gain = 0.78 })
    elseif n == "Score" then
        local own = localCamp_ == nil or localCamp_ == 0 or ev.camp == localCamp_
        Sfx.Play("sfx_score", { gain = own and 0.62 or 0.40, pitch = own and 1.0 or 0.86 })
    elseif n == "BodyBump" then
        PlayEvent("sfx_bump", { gain = 0.46, pitch = 0.92 + 0.16 * (ev.power or 0.3) })
    elseif n == "CountdownStart" then
        Sfx.Play("sfx_countdown", { gain = 0.42, pitch = 0.9 })
    elseif n == "CountdownTick" then
        Sfx.Play("sfx_countdown", { gain = 0.5 })
    elseif n == "Go" then
        Sfx.Play("sfx_go", { gain = 0.7 })
    elseif n == "SuddenDeath" then
        Sfx.Play("sfx_warning", { gain = 0.75 })
    elseif n == "PlayerDown" then
        PlayEvent("sfx_down", { gain = 0.8 })
    elseif n == "PlayerRespawn" then
        PlayEvent("sfx_respawn", { gain = 0.5 })
    elseif n == "GameOver" then
        if localCamp_ ~= nil and localCamp_ ~= 0 and ev.winner ~= localCamp_ then
            Sfx.Play("sfx_lose", { gain = 0.78 })
        else
            Sfx.Play("sfx_cheer")
        end
    -- 排位结果 / 升级 / 兑换 / 天梯榜反馈（素材复用既有注册音效，参数见 Settings.Sfx）
    elseif n == "RankedTierUp" then
        PlaySpec(Settings.Sfx.TierUp)
    elseif n == "RankedTierDown" then
        PlaySpec(Settings.Sfx.TierDown)
    elseif n == "RankedTierSame" then
        PlaySpec(Settings.Sfx.TierSame)
    elseif n == "LevelUp" then
        PlaySpec(Settings.Sfx.LevelUp)
    elseif n == "ExchangeSuccess" then
        PlaySpec(Settings.Sfx.ExchangeSuccess)
    elseif n == "LeaderboardRefresh" then
        PlaySpec(Settings.Sfx.LeaderboardRefresh)
    elseif n == "LeaderboardRank" then
        PlaySpec(Settings.Sfx.LeaderboardRank)
    end
end

--- 对局结算反馈：按排位升/降/不变段播段位音效；若本局升级再叠加升级音效。
--- 由 Hud.SetRecord 接入；rec 为 Profile.RecordMatch 的返回值（可空）。
---@param rec table|nil
function Sfx.OnMatchResult(rec)
    if not inited_ or silent_ then return end
    if type(rec) ~= "table" then return end
    local ranked = rec.ranked
    if type(ranked) == "table" then
        if ranked.tierUp == true then
            PlaySpec(Settings.Sfx.TierUp)
        elseif ranked.tierDown == true then
            PlaySpec(Settings.Sfx.TierDown)
        else
            PlaySpec(Settings.Sfx.TierSame)
        end
    end
    if rec.leveledUp == true then
        PlaySpec(Settings.Sfx.LevelUp)
    end
end

--- 钻石兑金币成功反馈（菜单兑换按钮成功回调接入）
function Sfx.OnExchangeSuccess()
    if not inited_ or silent_ then return end
    PlaySpec(Settings.Sfx.ExchangeSuccess)
end

--- 天梯榜反馈：刷新成功播刷新音；本次上榜再叠加上榜音（菜单榜单回调接入）。
---@param ranked boolean|nil 是否进入榜单
function Sfx.OnLeaderboardRefreshed(ranked)
    if not inited_ or silent_ then return end
    PlaySpec(Settings.Sfx.LeaderboardRefresh)
    if ranked == true then
        PlaySpec(Settings.Sfx.LeaderboardRank)
    end
end

return Sfx
