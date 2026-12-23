-- ============================================================================
-- SoundBank.lua — 项目内音效播放（引擎 Sound / SoundSource 实现）
-- 仅使用引擎音频接口：Register 注册，Play 一次性播放（池上限 + 抢占），
-- Loop 循环 BGM，Shutdown 释放全部声源。
-- 不订阅 Update（全工程只允许 Standalone / Client 各一处 Update 订阅），
-- 仅对单个声源订阅 SoundFinished 以回收播放结束的节点。
-- ============================================================================

local SoundBank = {}

local scene_ = nil
local registry_ = {}     -- name -> { path, max, priority, gain, pitch, pitchJitter }
local soundCache_ = {}   -- path -> Sound | false（加载失败缓存 false）
local activeVoices_ = {} -- name -> { voice, ... }
local loops_ = {}        -- 活动循环列表

local DEFAULT_PITCH_JITTER = 0.035

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function num(v, fallback)
    if type(v) == "number" and v == v then return v end
    return fallback
end

---@param name string|nil
local function loadSound(name)
    if type(name) ~= "string" or name == "" then return nil end
    local cached = soundCache_[name]
    if cached ~= nil then
        if cached == false then return nil end
        return cached
    end
    local ok, sound = pcall(function() return cache:GetResource("Sound", name) end)
    if not ok or sound == nil then
        soundCache_[name] = false
        return nil
    end
    soundCache_[name] = sound
    return sound
end

local function soundFrequency(sound)
    local freq = 44100
    pcall(function()
        local f = sound:GetFrequency()
        if type(f) == "number" and f > 0 then freq = f end
    end)
    return freq
end

local function releaseVoice(v)
    if v == nil or v.dead then return end
    v.dead = true
    pcall(function() v.src:Stop() end)
    pcall(function() v.node:Remove() end)
end

--- 初始化（可重复调用：会清空注册表与缓存后重新开始）
---@param opts table { scene = Scene, voices = { Sfx = 12, Music = 2 } }
function SoundBank.Init(opts)
    opts = opts or {}
    scene_ = opts.scene
    registry_ = {}
    soundCache_ = {}
    activeVoices_ = {}
    loops_ = {}
    -- 确保输出设备处于播放状态；无音频设备（-nosound / 静默验证环境）时不调用，避免引擎写错误日志
    pcall(function()
        if audio ~= nil and audio.initialized == true and audio.playing == false then
            audio:Play()
        end
    end)
end

--- 注册音效
---@param name string
---@param opt table { path, max?, priority?, gain?, pitch?, pitchJitter? }
function SoundBank.Register(name, opt)
    if type(name) ~= "string" or type(opt) ~= "table" then return end
    registry_[name] = {
        path = opt.path,
        max = math.max(1, math.floor(num(opt.max, 4))),
        priority = num(opt.priority, 0),
        gain = num(opt.gain, 1),
        pitch = num(opt.pitch, 1),
        pitchJitter = math.max(0, num(opt.pitchJitter, DEFAULT_PITCH_JITTER)),
    }
end

--- 播放一次性音效
---@param name string
---@param opts table|nil { gain?, pitch?, pitchJitter?, priority? }
---@return boolean
function SoundBank.Play(name, opts)
    if scene_ == nil then return false end
    local reg = registry_[name]
    if reg == nil then return false end
    local sound = loadSound(reg.path)
    if sound == nil then return false end

    local o = type(opts) == "table" and opts or {}
    local list = activeVoices_[name]
    if list == nil then
        list = {}
        activeVoices_[name] = list
    end

    -- 清理已结束 / 已失效的 voice
    local alive = {}
    for i = 1, #list do
        local v = list[i]
        local dead = v.dead == true
        if not dead then
            local okP, playing = pcall(function() return v.src:IsPlaying() end)
            dead = (not okP) or (not playing)
        end
        if dead then
            releaseVoice(v)
        else
            alive[#alive + 1] = v
        end
    end
    list = alive
    activeVoices_[name] = list

    local priority = num(o.priority, reg.priority)
    if #list >= reg.max then
        -- 抢占优先级最低且 <= 新优先级的 voice；否则放弃本次播放
        local victimIdx, victimPri = nil, nil
        for i = 1, #list do
            local pri = num(list[i].priority, 0)
            if victimPri == nil or pri < victimPri then
                victimIdx, victimPri = i, pri
            end
        end
        if victimIdx == nil or victimPri == nil or victimPri > priority then
            return false
        end
        local victim = table.remove(list, victimIdx)
        releaseVoice(victim)
    end

    local pitch = num(o.pitch, 1) * reg.pitch
    if pitch <= 0 then pitch = 1 end
    local jitter = num(o.pitchJitter, reg.pitchJitter)
    if jitter > 0 then
        pitch = pitch * (1 + (math.random() * 2 - 1) * jitter)
    end
    local freq = soundFrequency(sound) * pitch
    local gain = clamp(num(o.gain, 1) * reg.gain, 0, 1)

    local okNode, node = pcall(function() return scene_:CreateChild("sfx_" .. tostring(name), LOCAL) end)
    if not okNode or node == nil then return false end
    local src = nil
    pcall(function() src = node:CreateComponent("SoundSource") end)
    if src == nil then
        pcall(function() node:Remove() end)
        return false
    end
    pcall(function() src:SetSoundType(SOUND_EFFECT) end)
    local played = pcall(function() src:Play(sound, freq, gain) end)
    if not played then
        pcall(function() node:Remove() end)
        return false
    end

    local voice = { node = node, src = src, priority = priority, dead = false }
    list[#list + 1] = voice
    pcall(function()
        SubscribeToEvent(src, "SoundFinished", function()
            voice.dead = true
            pcall(function() node:Remove() end)
        end)
    end)
    return true
end

--- 启动循环音（BGM）
---@param name string
---@param opts table|nil { gain?, pitch?, offset?, bus?, smoothing? }
---@return table|nil loop { SetGain(self, g), Stop(self, fade) }
function SoundBank.Loop(name, opts)
    if scene_ == nil then return nil end
    local reg = registry_[name]
    if reg == nil then return nil end
    local sound = loadSound(reg.path)
    if sound == nil then return nil end
    local o = type(opts) == "table" and opts or {}

    pcall(function() sound.looped = true end)

    local okNode, node = pcall(function() return scene_:CreateChild("loop_" .. tostring(name), LOCAL) end)
    if not okNode or node == nil then return nil end
    local src = nil
    pcall(function() src = node:CreateComponent("SoundSource") end)
    if src == nil then
        pcall(function() node:Remove() end)
        return nil
    end
    pcall(function() src:SetSoundType(SOUND_MUSIC) end)

    local pitch = num(o.pitch, 1) * reg.pitch
    if pitch <= 0 then pitch = 1 end
    local gain = clamp(num(o.gain, 1) * reg.gain, 0, 1)
    local freq = soundFrequency(sound) * pitch
    local played = pcall(function() src:Play(sound, freq, gain) end)
    if not played then
        pcall(function() node:Remove() end)
        return nil
    end
    if o.offset ~= nil then
        pcall(src.Seek, src, num(o.offset, 0))
    end

    local loop = { node = node, src = src, stopped = false }

    function loop:SetGain(g)
        if self.stopped then return end
        local v = tonumber(g) or 0
        if v ~= v then v = 0 end
        pcall(self.src.SetGain, self.src, clamp(v, 0, 1))
    end

    function loop:Stop(fade)
        if self.stopped then return end
        self.stopped = true
        pcall(self.src.StopImmediate, self.src)
        pcall(function() self.node:Remove() end)
        for i = #loops_, 1, -1 do
            if loops_[i] == self then table.remove(loops_, i) end
        end
    end

    loops_[#loops_ + 1] = loop
    return loop
end

--- 停止并移除全部声源与循环，清空状态
function SoundBank.Shutdown()
    for _, list in pairs(activeVoices_) do
        for i = 1, #list do
            local v = list[i]
            if not v.dead then
                v.dead = true
                pcall(function() v.src:StopImmediate() end)
                pcall(function() v.node:Remove() end)
            end
        end
    end
    for i = #loops_, 1, -1 do
        local loop = loops_[i]
        if not loop.stopped then
            loop.stopped = true
            pcall(loop.src.StopImmediate, loop.src)
            pcall(function() loop.node:Remove() end)
        end
    end
    activeVoices_ = {}
    loops_ = {}
    soundCache_ = {}
    registry_ = {}
    scene_ = nil
end

return SoundBank
