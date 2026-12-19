-- ============================================================================
-- Sfx.lua — 游戏音效 / 背景音乐（只用 戳你泡泡一(KickBubble) 与 戳你泡泡二(Split Mask) 的真实素材）
-- assets/audio/* 全部来自上述两个工程，不再程序化合成。
-- 背景音乐默认关闭（Profile.musicOn=false），主静音默认开启（Profile.muted=true）；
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
local muted_ = true
local musicEnabled_ = false
local localCamp_ = nil
local MUSIC_GAIN = 0.65

local currentLoop_ = nil
local currentTrack_ = nil
local wantedTrack_ = nil

-- 音效注册表：仅真实素材（pitchJitter 让同一素材多次触发不机械重复）
local SFX_REGISTRY = {
    sfx_pop    = { path = "audio/sfx_pop.mp3",    max = 4, priority = 8, gain = 0.85, pitchJitter = 0.06 },
    sfx_slash  = { path = "audio/sfx_slash.mp3",  max = 4, priority = 5, gain = 0.65, pitchJitter = 0.06 },
    sfx_charge = { path = "audio/sfx_charge.mp3", max = 1, priority = 9, gain = 0.80 },
    sfx_cheer  = { path = "audio/sfx_cheer.wav",  max = 1, priority = 9, gain = 0.90 },
}

local KNOWN_SOUNDS = {}
for name in pairs(SFX_REGISTRY) do KNOWN_SOUNDS[name] = true end

-- 按 Settings.Sfx 里的规格播放一个反馈音效（含可选叠加层）；规格缺字段时回退默认值。
-- 新场景一律复用已注册素材（sfx_pop / sfx_slash / sfx_charge / sfx_cheer），不新增音频文件。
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
    battle = { name = "bgm_battle", path = "audio/bgm_battle.mp3" },
    over   = { name = "bgm_over",   path = "audio/bgm_over.mp3" },
}

local STATE_TRACK = {
    [0] = "menu",
    [1] = "battle",
    [2] = "battle",
    [3] = "over",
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

--- 本地玩家阵营（用于 GameOver 判断播欢呼还是失败音；0/nil 表示无本地玩家）
---@param camp integer|nil
function Sfx.SetLocalCamp(camp)
    localCamp_ = tonumber(camp)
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

--- 切换背景音乐曲目（"menu" | "battle" | "over" | nil）；音乐关闭时只记录目标曲目
---@param track string|nil
function Sfx.PlayMusic(track)
    if track ~= nil and MUSIC_REGISTRY[track] == nil then track = nil end
    wantedTrack_ = track
    SyncMusic()
end

--- 按对局状态切换 BGM：0 选角/菜单 → menu；1/2 倒计时/对局 → battle；3 结算 → over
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

-- ----------------------------------------------------------------------------
-- 事件 → 音效（只用真实素材：戳你泡泡的泡泡爆炸/剑气/蓄力/欢呼，用音高变化区分场景）
-- ----------------------------------------------------------------------------

---@param ev table
function Sfx.OnEvent(ev)
    if not inited_ or silent_ then return end
    local n = ev.event
    if n == "HitPlayer" then
        Sfx.Play("sfx_pop")
        if (ev.dropped or 0) > 0 then Sfx.Play("sfx_slash", { gain = 0.6, pitch = 0.8 }) end
    elseif n == "HitGround" then
        Sfx.Play("sfx_slash", { gain = 0.45, pitch = 0.85 })
    elseif n == "Score" or n == "Deposit" then
        Sfx.Play("sfx_pop", { gain = 0.95, pitch = 1.18 })
    elseif n == "Pick" then
        Sfx.Play("sfx_pop", { gain = 0.7, pitch = 1.3 })
    elseif n == "BodyBump" then
        Sfx.Play("sfx_slash", { gain = 0.5, pitch = 0.9 })
    elseif n == "Steal" then
        Sfx.Play("sfx_slash", { gain = 0.7, pitch = 1.35 })
    elseif n == "Throw" or n == "SnowballBurst" then
        Sfx.Play("sfx_slash")
    elseif n == "ChargeFull" then
        Sfx.Play("sfx_charge", { gain = 0.55 })
    elseif n == "Boing" then
        Sfx.Play("sfx_slash", { gain = 0.55, pitch = 1.25 })
    elseif n == "Go" then
        Sfx.Play("sfx_pop", { gain = 0.9, pitch = 1.1 })
    elseif n == "CountdownTick" then
        Sfx.Play("sfx_slash", { gain = 0.35, pitch = 1.4 })
    elseif n == "SuddenDeath" then
        Sfx.Play("sfx_charge", { gain = 0.75 })
    elseif n == "GameOver" then
        if localCamp_ ~= nil and localCamp_ ~= 0 and ev.winner ~= localCamp_ then
            Sfx.Play("sfx_pop", { gain = 0.85, pitch = 0.55 })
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
