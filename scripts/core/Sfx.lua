-- ============================================================================
-- Sfx.lua — 程序化音效（对标原工程 Assets/Scripts/Game/Sfx.cs）
-- 原工程没有音频资源，用 AudioClip.Create 现场合成 8 个短音；这里用引擎自带的
-- urhox-libs/Audio/SoundSynth 配方实现同一套，零音频资产。
-- 只在有渲染的进程里初始化（单机 / 客户端），Headless 服务器不碰音频。
-- ============================================================================

local SoundSynth = require("urhox-libs.Audio.SoundSynth")
local SoundPlayer = require("urhox-libs.Audio.SoundPlayer")
local Telemetry = require("core.Telemetry")

local Sfx = {}

local inited_ = false
local failedSounds_ = {}
local volume_ = 0.7       -- 0..1 主音量（由设置面板修改，持久化在 Profile）
local muted_ = false

-- ----------------------------------------------------------------------------
-- 配方积木
-- ----------------------------------------------------------------------------

--- 分段正弦音：每段一个半正弦包络，与原工程 MakeTone 完全一致
---@param T table toolbox
---@param rate integer
---@param seconds number
---@param freqs number[]
---@return AudioBuffer
local function Tone(T, rate, seconds, freqs)
    local buffer = AudioBuffer(rate, seconds)
    local seg = seconds / #freqs
    for i, f in ipairs(freqs) do
        buffer:Mix(T.Chirp(rate, seg, f, f), (i - 1) * seg, 1)
    end
    return buffer
end

-- ----------------------------------------------------------------------------
-- 配方定义
-- ----------------------------------------------------------------------------

-- 命中：短促的闷响 + 一下低频"咚"，蓄力越满越沉
SoundSynth.Define("sh_hit", {
    sampleRate = 32000, variants = 3, peak = 0.9,
    build = function(ctx)
        local T, rate = ctx.toolbox, ctx.sampleRate
        local buffer = AudioBuffer(rate, 0.2)
        buffer:Mix(T.Burst(rate, ctx.rng, 0.16, 0.03, { lowpass = 2600 }), 0, 0.9)
        buffer:Mix(T.Thump(rate, 0.16, 200, 55, 0.035, 0.045), 0, 0.75)
        return buffer
    end,
})

-- 掉帽子：一团软噪声 + 下滑音
SoundSynth.Define("sh_drop", {
    sampleRate = 32000, variants = 2, peak = 0.6,
    build = function(ctx)
        local T, rate = ctx.toolbox, ctx.sampleRate
        local buffer = AudioBuffer(rate, 0.24)
        buffer:Mix(T.Burst(rate, ctx.rng, 0.22, 0.06, { lowpass = 1600 }), 0, 1.0)
        buffer:Mix(T.Chirp(rate, 0.18, 520, 240), 0.01, 0.5)
        return buffer
    end,
})

-- 雪球砸地：比命中更轻更短
SoundSynth.Define("sh_thud", {
    sampleRate = 32000, variants = 3, peak = 0.45,
    build = function(ctx)
        local T, rate = ctx.toolbox, ctx.sampleRate
        return T.Burst(rate, ctx.rng, 0.1, 0.025, { lowpass = 1400 })
    end,
})

-- 出手：一声很短的"呼"
SoundSynth.Define("sh_throw", {
    sampleRate = 32000, variants = 3, peak = 0.4,
    build = function(ctx)
        local T, rate = ctx.toolbox, ctx.sampleRate
        return T.Burst(rate, ctx.rng, 0.11, 0.035, { highpass = 700, lowpass = 5200 })
    end,
})

-- 入库 / 得分：两音上行
SoundSynth.Define("sh_score", {
    sampleRate = 32000, variants = 1, peak = 0.55,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.24, { 784, 1046 })
    end,
})

-- 捡帽子：一声短促的高音
SoundSynth.Define("sh_pick", {
    sampleRate = 32000, variants = 2, peak = 0.35,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.09, { 1174 })
    end,
})

-- 倒计时提示音
SoundSynth.Define("sh_beep", {
    sampleRate = 32000, variants = 1, peak = 0.45,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.11, { 880 })
    end,
})

-- 开始！
SoundSynth.Define("sh_go", {
    sampleRate = 32000, variants = 1, peak = 0.6,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.3, { 1174, 1568 })
    end,
})

-- 跳板：三音上行的弹簧声
SoundSynth.Define("sh_boing", {
    sampleRate = 32000, variants = 2, peak = 0.55,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.22, { 330, 494, 740 })
    end,
})

-- 起跳：一下很轻的上滑音（移植时补的，原工程没有）
SoundSynth.Define("sh_jump", {
    sampleRate = 32000, variants = 2, peak = 0.22,
    build = function(ctx)
        local T, rate = ctx.toolbox, ctx.sampleRate
        return T.Chirp(rate, 0.09, 420, 700)
    end,
})

-- 加时赛：三音紧张上行，区别于跳板音
SoundSynth.Define("sh_sudden", {
    sampleRate = 32000, variants = 1, peak = 0.65,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.42, { 392, 523, 659 })
    end,
})

-- 结算：四音上行
SoundSynth.Define("sh_win", {
    sampleRate = 32000, variants = 1, peak = 0.6,
    build = function(ctx)
        return Tone(ctx.toolbox, ctx.sampleRate, 0.56, { 523, 659, 784, 1046 })
    end,
})

-- 注册表：name -> SoundPlayer 选项
local REGISTRY = {
    sh_hit   = { max = 4, priority = 8, gain = 1.0 },
    sh_drop  = { max = 3, priority = 6, gain = 0.9 },
    sh_thud  = { max = 4, priority = 2, gain = 0.7 },
    sh_throw = { max = 4, priority = 3, gain = 0.6 },
    sh_score = { max = 3, priority = 7, gain = 0.9 },
    sh_pick  = { max = 3, priority = 2, gain = 0.6 },
    sh_beep  = { max = 2, priority = 6, gain = 0.8 },
    sh_go    = { max = 2, priority = 8, gain = 0.9 },
    sh_boing = { max = 3, priority = 5, gain = 0.85 },
    sh_jump  = { max = 3, priority = 1, gain = 0.6 },
    sh_sudden = { max = 1, priority = 9, gain = 1.0 },
    sh_win   = { max = 1, priority = 9, gain = 1.0 },
}

local NAMES = {}
for name in pairs(REGISTRY) do table.insert(NAMES, name) end
table.sort(NAMES)

-- ----------------------------------------------------------------------------
-- 生命周期
-- ----------------------------------------------------------------------------

---@param scene Scene
function Sfx.Init(scene)
    if inited_ then return end
    local ok, err = pcall(function()
        SoundPlayer.Init({ scene = scene, voices = { Sfx = 12 } })
        for name, opt in pairs(REGISTRY) do
            local o = { bus = "Sfx" }
            for k, v in pairs(opt) do o[k] = v end
            SoundPlayer.Register(name, o)
        end
        -- 分帧生成，避免开局第一声卡顿
        SoundSynth.Prepare(NAMES)
    end)
    if not ok then
        print("[Sfx] 初始化失败：" .. tostring(err))
        Telemetry.Log("resource_error", { kind = "audio", reason = "init_failed" })
        return
    end
    inited_ = true
end

function Sfx.Shutdown()
    if not inited_ then return end
    pcall(function() SoundPlayer.Shutdown() end)
    inited_ = false
end

--- 设置主音量（0..1），静音时不出声
---@param v number
function Sfx.SetVolume(v)
    volume_ = math.max(0, math.min(1, tonumber(v) or 0))
end

---@return number
function Sfx.GetVolume()
    return volume_
end

---@param muted boolean
function Sfx.SetMuted(muted)
    muted_ = muted == true
end

---@return boolean
function Sfx.IsMuted()
    return muted_
end

---@param name string
---@param opts? table
function Sfx.Play(name, opts)
    if not inited_ then return end
    if muted_ or volume_ <= 0 then return end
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

-- ----------------------------------------------------------------------------
-- 事件 → 音效
-- ----------------------------------------------------------------------------

---@param ev table
function Sfx.OnEvent(ev)
    if not inited_ then return end
    local n = ev.event
    if n == "HitPlayer" then
        Sfx.Play("sh_hit")
        if (ev.dropped or 0) > 0 then Sfx.Play("sh_drop") end
    elseif n == "HitGround" then
        Sfx.Play("sh_thud")
    elseif n == "Score" or n == "Deposit" then
        Sfx.Play("sh_score")
    elseif n == "Pick" then
        Sfx.Play("sh_pick")
    elseif n == "Throw" then
        Sfx.Play("sh_throw")
    elseif n == "Boing" then
        Sfx.Play("sh_boing")
    elseif n == "Jump" then
        Sfx.Play("sh_jump")
    elseif n == "Go" then
        Sfx.Play("sh_go")
    elseif n == "CountdownTick" then
        Sfx.Play("sh_beep")
    elseif n == "SuddenDeath" then
        Sfx.Play("sh_sudden")
    elseif n == "GameOver" then
        Sfx.Play("sh_win")
    end
end

return Sfx
