-- ============================================================================
-- Hud.lua — 顶部分数 / 计时 / 倒计时 / 选角 / 结算
-- 用 NanoVG 直接画，和游戏画面同一个上下文，避免多上下文层级问题。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Util = require("core.Util")
local SafeArea = require("core.SafeArea")
local Viewport = require("core.Viewport")
local Entities = require("game.Entities")
local View = require("game.View")
local Tutorial = require("game.Tutorial")
local Sfx = require("core.Sfx")
local Skin = require("config.HudSkin")
local AdsConfig = require("config.Ads")
local Profile = require("core.Profile")
require("core.PixelFilter")   -- 像素贴图最近邻过滤补丁（UI 贴图/立绘清晰）

local Hud = {}

Hud.sim = nil
Hud.localPlayer = nil
Hud.localNode = nil      -- 联机客户端本地玩家节点（每帧由 Client.Render 传入，读 Hp/Down/RespawnT/Invuln Vars）
Hud.matchNode = nil
Hud.onStart = nil
Hud.onRestart = nil

Hud.selectedChar = "lazi"
Hud.time = 0
Hud.banner = nil       -- { text, t, life, color }
Hud.pulse = 0
Hud.difficulty = Settings.Difficulty.Normal
Hud.record = nil       -- 本局结算后由宿主写入的生涯快照（含金币奖励）
Hud.notice = nil       -- 持续提示（如联机断开等待重连）
Hud.viewerId = 0       -- 联机客户端自己的 playerId / 阵营（单机用 Hud.localPlayer，不填这里）
Hud.viewerCamp = 0
Hud.insets = { left = 0, top = 0, right = 0, bottom = 0 }  -- 当前帧安全区（基准像素）
Hud.tutorial = false   -- 新手教程关卡：分步引导（走路 → 丢雪球 → 带一顶圣诞帽回己方基地）
Hud.tutorialTime = 0
Hud.tutorialText = nil
Hud.tutorialStep = 0
Hud.tutorialStepTime = 0

-- 结算广告翻倍位状态（ads.Ads 模块可能尚未落地；require 一律 pcall，缺失即隐藏按钮）
Hud.ads = {
    visible = false,       -- 本帧结算面板是否展示翻倍位
    mode = "hidden",        -- hidden|ready|playing|claimed|limit|failed|unavailable
    rect = nil,            -- 按钮矩形 {x,y,w,h}（基准像素，供命中测试）
    offerCoins = 0,        -- 本局可翻倍的结算金币
    claimed = false,       -- 本局已翻倍（防重复发奖兜底）
    playing = false,       -- 广告播放中
    debounceUntil = 0,     -- 防连点时间戳（Hud.time）
    prevMouseDown = false, -- 上一帧左键是否按下（边沿检测）
    touchIds = {},         -- 上一帧活动触摸 id（边沿检测）
    module = nil,          -- 缓存的 ads.Ads 模块（nil = 未加载 / 缺失）
    moduleChecked = false,
}

-- ----------------------------------------------------------------------------
-- 结算广告翻倍位
-- ads.Ads 模块可能尚未落地：require 一律 pcall 包裹，模块缺失时隐藏按钮且不得报错。
-- 联机 / 服务端权威结算由 Ads.OfferResult 判定为不可用，按钮不显示。
-- ----------------------------------------------------------------------------

--- 读取 ads.Ads 模块（缓存；模块缺失返回 nil）
local function GetAdsModule()
    local ads = Hud.ads
    if not ads.moduleChecked then
        ads.moduleChecked = true
        local ok, mod = pcall(function() return require("ads.Ads") end)
        if ok and type(mod) == "table" then ads.module = mod end
    end
    return ads.module
end

--- 广告总开关：配置表 + 模块 IsEnabled 双重判定
local function AdsSwitchOn()
    if AdsConfig.Enabled == false then return false end
    local mod = GetAdsModule()
    if mod == nil then return false end
    if type(mod.IsEnabled) == "function" then
        local ok, on = pcall(mod.IsEnabled)
        return ok and on == true
    end
    return true
end

--- 清理本局结算广告 offer（新一局 / 离开结算面板时调用，避免跨局复用）
local function ClearResultOffer()
    local mod = GetAdsModule()
    if mod ~= nil and type(mod.ClearResultOffer) == "function" then
        pcall(mod.ClearResultOffer)
    end
end

--- 读取本局可翻倍的结算金币（模块不可用返回 0）
local function AdsOfferCoins()
    local mod = GetAdsModule()
    if mod == nil or type(mod.ResultOfferCoins) ~= "function" then return 0 end
    local ok, v = pcall(mod.ResultOfferCoins)
    if ok and type(v) == "number" then return v end
    return 0
end

--- 本局是否已翻倍（模块权威标记 + 本地兜底）
local function AdsResultClaimed()
    local mod = GetAdsModule()
    if mod ~= nil and type(mod.ResultClaimed) == "function" then
        local ok, v = pcall(mod.ResultClaimed)
        if ok then return v == true end
    end
    return Hud.ads.claimed
end

--- 当前广告位是否可立即观看（次数 / 忙闲 / 防抖由模块判定）
local function AdsCanWatch()
    local mod = GetAdsModule()
    if mod == nil then return false end
    if type(mod.CanWatch) ~= "function" then return true end
    local ok, ret = pcall(mod.CanWatch, "result")
    return ok and ret ~= false
end

--- 重置本局广告位状态（新一局 / 重开 / 回选角 / 关停时调用）
local function ResetAdsState()
    ClearResultOffer()
    local ads = Hud.ads
    ads.visible = false
    ads.mode = "hidden"
    ads.rect = nil
    ads.offerCoins = 0
    ads.claimed = false
    ads.playing = false
    ads.debounceUntil = 0
    ads.prevMouseDown = false
    ads.touchIds = {}
end

--- 结算面板刷新广告按钮状态；返回是否展示按钮
local function RefreshAdsResult(rec)
    local ads = Hud.ads
    ads.visible = false
    ads.mode = "hidden"
    ads.rect = nil
    ads.offerCoins = 0
    if rec == nil then return false end
    local coins = rec.coinsEarned
    if coins == nil then return false end
    if not AdsSwitchOn() then return false end

    -- 联机 / 服务端权威结算：OfferResult 返回 false，不展示翻倍位
    local mod = GetAdsModule()
    local okOffer, offer = false, false
    if mod ~= nil and type(mod.OfferResult) == "function" then
        okOffer, offer = pcall(mod.OfferResult, coins)
    end
    if not okOffer or offer ~= true then return false end

    ads.visible = true
    ads.offerCoins = AdsOfferCoins()

    if AdsResultClaimed() then
        ads.mode = "claimed"
        ads.claimed = true
        ads.playing = false
        return true
    end
    if ads.playing then
        ads.mode = "playing"
        return true
    end
    if not AdsCanWatch() then
        ads.mode = "limit"
        return true
    end
    ads.mode = "ready"
    return true
end

--- 点击翻倍位：请求激励视频；成功入账并刷新显示，任何失败路径都不发奖
local function TryWatchResult()
    local ads = Hud.ads
    if not ads.visible or ads.claimed or ads.playing then return end
    if Hud.time < ads.debounceUntil then return end
    local mod = GetAdsModule()
    if mod == nil then
        ads.mode = "unavailable"
        return
    end
    if not AdsCanWatch() then
        ads.mode = "limit"
        return
    end

    local debounce = AdsConfig.Debounce or 0.6
    ads.debounceUntil = Hud.time + debounce
    ads.playing = true
    ads.mode = "playing"

    local accepted = false
    local ok, ret = pcall(mod.Watch, "result", {
        onReward = function(payload)
            -- 一次性完成状态：已翻倍 / 迟到回调一律忽略，绝不重复发奖
            if ads.claimed then return end
            ads.claimed = true
            ads.playing = false
            -- payload.extraCoins 为模块已入账的额外金币；这里同步本局记录的金币总数用于刷新显示
            if Profile ~= nil and type(Profile.GetCoins) == "function" then
                local total = Profile.GetCoins()
                if Hud.record ~= nil then Hud.record.coins = total end
            end
            ads.mode = "claimed"
            -- 同步主菜单/商店的金币徽标（Menu 未加载或未暴露刷新接口时忽略）
            local mOk, MenuMod = pcall(function() return require("ui.Menu") end)
            if mOk and type(MenuMod) == "table" and type(MenuMod.RefreshCoins) == "function" then
                pcall(MenuMod.RefreshCoins)
            end
        end,
        onFail = function(reason)
            ads.playing = false
            ads.debounceUntil = Hud.time + debounce
            -- 次数用尽 → 限制提示；其余（提前关闭 / 加载失败 / 超时 / 未受理）→ 失败或不可用
            local r = type(reason) == "string" and reason or ""
            if r == "limit" then
                ads.mode = "limit"
            elseif r == "unavailable" or r == "timeout" or r == "error" or r == "busy" then
                ads.mode = "unavailable"
            else
                ads.mode = "failed"
            end
        end,
    })
    accepted = ok and ret ~= false
    if not accepted then
        ads.playing = false
        ads.mode = "unavailable"
    end
end

--- 命中测试：点是否落在按钮矩形内
local function AdsHit(x, y)
    local r = Hud.ads.rect
    if r == nil then return false end
    return x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

---@param sim table|nil 单机直接给 sim；联机客户端为 nil（从节点 Vars 读）
---@param localPlayer table|nil
---@param onStart fun(charId: string)
---@param onRestart fun()
function Hud.Init(sim, localPlayer, onStart, onRestart)
    Hud.sim = sim
    Hud.localPlayer = localPlayer
    Hud.localNode = nil
    Hud.onStart = onStart
    Hud.onRestart = onRestart
    Hud.selectedChar = "lazi"
    Hud.banner = nil
    Hud.time = 0
    Hud.difficulty = Settings.Difficulty.Normal
    Hud.record = nil
    Hud.notice = nil
    Hud.viewerId = 0
    Hud.viewerCamp = 0
    Hud.tutorial = false
    Hud.tutorialTime = 0
    Hud.tutorialText = nil
    Hud.tutorialStep = 0
    Hud.tutorialStepTime = 0
    Tutorial.Reset()
    ResetAdsState()
end

--- 联机客户端：告诉结算面板“我是谁”（用于显示胜负/个人战绩）
---@param id integer
---@param camp integer
function Hud.SetViewer(id, camp)
    Hud.viewerId = id or 0
    Hud.viewerCamp = camp or 0
end

--- 单机：席位重建（RebuildRoster）后刷新本地玩家引用
---@param p table|nil
function Hud.SetLocalPlayer(p)
    Hud.localPlayer = p
end

--- 联机客户端：每帧传入本地玩家节点（HUD 读 Hp/Down/RespawnT/Invuln Vars 画左上生命与复活倒计时）
---@param node Node|nil
function Hud.SetLocalNode(node)
    Hud.localNode = node
end

---@param rec table|nil
function Hud.SetRecord(rec)
    Hud.record = rec
    if rec == nil then ResetAdsState() end
    Sfx.OnMatchResult(rec)
end

---@param text string|nil
function Hud.SetNotice(text)
    Hud.notice = text
end

--- 单机 AI 难度（仅保留字段与切换逻辑；顶栏左上角不再绘制难度标签）
---@param level integer
function Hud.SetDifficulty(level)
    if Settings.Difficulties[level] ~= nil then
        Hud.difficulty = level
    end
end

function Hud.Shutdown()
    Hud.sim = nil
    Hud.localPlayer = nil
    Hud.localNode = nil
    Hud.matchNode = nil
    Hud.record = nil
    Hud.notice = nil
    ResetAdsState()
end

--- 联机客户端：指定从哪个节点读对局状态
---@param node Node|nil
function Hud.SetMatchNode(node)
    Hud.matchNode = node
end

---@param tutorial? boolean 是否进入新手教程关卡（分步引导：走路 → 丢雪球 → 带一顶圣诞帽回己方基地）
function Hud.OnMatchStart(tutorial)
    Hud.ShowBanner(Text.bannerReady, 1.0, { 255, 255, 255 })
    local on = (tutorial == true)
    Tutorial.Start(on, Hud.sim, Hud.localPlayer)
    local ts = Tutorial.GetState()
    Hud.tutorial = on and ts.active == true
    Hud.tutorialTime = 0
    Hud.tutorialStep = ts.active and ts.step or 0
    Hud.tutorialStepTime = 0
    Hud.tutorialText = Hud.tutorial and ts.text or nil
    ResetAdsState()
end

function Hud.OnMatchReset()
    Hud.banner = nil
    Hud.tutorial = false
    Hud.tutorialTime = 0
    Hud.tutorialText = nil
    Hud.tutorialStep = 0
    Hud.tutorialStepTime = 0
    Tutorial.Reset()
    ResetAdsState()
end

---@param text string
---@param life number
---@param color table
function Hud.ShowBanner(text, life, color)
    Hud.banner = { text = text, t = 0, life = life, color = color }
end

---@param ev table
function Hud.OnEvent(ev)
    Tutorial.OnEvent(ev)
    if ev.event == "Go" then
        Hud.ShowBanner(Text.bannerGo, 0.9, { 255, 217, 77 })
    elseif ev.event == "SuddenDeath" then
        Hud.ShowBanner(Text.bannerSudden, 1.6, { 255, 215, 64 })
    elseif ev.event == "Score" then
        Hud.pulse = 0.35
    end
end

---@param dt number
function Hud.Update(dt)
    Hud.time = Hud.time + dt
    if Hud.pulse > 0 then Hud.pulse = math.max(0, Hud.pulse - dt) end
    if Hud.banner then
        Hud.banner.t = Hud.banner.t + dt
        if Hud.banner.t >= Hud.banner.life then Hud.banner = nil end
    end
    -- 新手教程关卡：走路 → 丢雪球 → 带一顶圣诞帽回己方基地，完成一步自动切下一步
    if Hud.tutorial then
        local changed = Tutorial.Update(dt, Hud.sim, Hud.localPlayer)
        local ts = Tutorial.GetState()
        if changed == 4 then
            Hud.ShowBanner(Text.tutCompleteBanner, Settings.Tutorial.CompleteBannerTime or 1.8,
                { 120, 255, 150 })
        end
        if ts.active then
            Hud.tutorialTime = Hud.tutorialTime + dt
            Hud.tutorialStep = ts.step
            Hud.tutorialStepTime = ts.stepTime
            Hud.tutorialText = ts.text
        else
            Hud.tutorial = false
            Hud.tutorialStep = 0
            Hud.tutorialStepTime = 0
            Hud.tutorialText = nil
        end
    else
        Hud.tutorialText = nil
    end

    -- 结算广告翻倍位：鼠标 / 触摸按下命中（物理像素 → 基准像素换算）
    local ads = Hud.ads
    if ads.visible then
        local hitX, hitY = nil, nil
        if input ~= nil then
            local mouseDown = input:GetMouseButtonDown(MOUSEB_LEFT) == true
            if mouseDown and not ads.prevMouseDown then
                local mp = input.mousePosition
                if mp ~= nil then hitX, hitY = Viewport.ToLogical(mp.x, mp.y) end
            end
            ads.prevMouseDown = mouseDown
            local nowIds = {}
            local nT = tonumber(input.numTouches) or 0
            for i = 0, nT - 1 do
                local t = input:GetTouch(i)
                if t ~= nil and t.position ~= nil then
                    local id = t.touchID or i
                    nowIds[id] = true
                    if ads.touchIds[id] ~= true then
                        hitX, hitY = Viewport.ToLogical(t.position.x, t.position.y)
                    end
                end
            end
            ads.touchIds = nowIds
        else
            ads.prevMouseDown = false
            ads.touchIds = {}
        end
        if hitX ~= nil and AdsHit(hitX, hitY) then
            TryWatchResult()
        end
    else
        ads.prevMouseDown = false
        ads.touchIds = {}
    end
end

-- ----------------------------------------------------------------------------
-- 状态读取（单机读 sim，联机读节点 Vars）
-- ----------------------------------------------------------------------------

--- 把 Sim:SyncStats 打的字符串还原成战绩表
---@param s string
---@return table[]
function Hud.ParseStats(s)
    local out = {}
    if s == nil or s == "" then return out end
    for entry in string.gmatch(s, "[^;]+") do
        local f = {}
        for v in string.gmatch(entry, "[^,]+") do table.insert(f, v) end
        if #f >= 8 then
            table.insert(out, {
                id = tonumber(f[1]) or 0,
                charId = f[2],
                camp = tonumber(f[3]) or 1,
                isBot = (tonumber(f[4]) or 0) == 1,
                stolen = tonumber(f[5]) or 0,
                deposited = tonumber(f[6]) or 0,
                hits = tonumber(f[7]) or 0,
                hitTaken = tonumber(f[8]) or 0,
                hp = tonumber(f[9]) or 0,
            })
        end
    end
    return out
end

---@return table[]
local function SimStats()
    local out = {}
    for id, p in pairs(Entities.Players) do
        local s = p.stats
        table.insert(out, {
            id = id, charId = p.charId, camp = p.camp, isBot = p.isBot,
            stolen = s.stolen, deposited = s.deposited,
            hits = s.hits, hitTaken = s.hitTaken, hp = p.hp,
        })
    end
    return out
end

--- 按贡献排序：入库多者在前，其次命中多
---@param rows table[]
local function SortRows(rows)
    table.sort(rows, function(a, b)
        if a.deposited ~= b.deposited then return a.deposited > b.deposited end
        if a.hits ~= b.hits then return a.hits > b.hits end
        return a.id < b.id
    end)
end

---@return table
local function ReadState()
    if Hud.sim then
        local rows = SimStats()
        SortRows(rows)
        return {
            state = Hud.sim.state,
            countdown = Hud.sim.countdown,
            timeLeft = Hud.sim.timeLeft,
            elapsed = Hud.sim.elapsed or 0,
            blue = Hud.sim.blueScore,
            red = Hud.sim.redScore,
            winner = Hud.sim.winner,
            reason = Hud.sim.reason or 0,
            suddenDeath = Hud.sim.suddenDeath,
            winnerText = Hud.sim.winnerText,
            rows = rows,
        }
    end

    -- 联机客户端：从服务器同步的 MatchState 节点 Vars 读
    local n = Hud.matchNode
    if n == nil then
        return {
            state = 0, countdown = 0, timeLeft = 0, elapsed = 0,
            blue = 0, red = 0, winner = 0, reason = 0, suddenDeath = false,
            winnerText = "", rows = {},
        }
    end

    local function num(name, default)
        return Util.VariantNum(n:GetVar(name), default)
    end
    local function str(name, default)
        return Util.VariantStr(n:GetVar(name), default)
    end
    local function bool(name, default)
        return Util.VariantBool(n:GetVar(name), default)
    end

    return {
        state = num("State", 0),
        countdown = num("Countdown", 0),
        timeLeft = num("TimeLeft", 0),
        elapsed = 0,
        blue = num("BlueScore", 0),
        red = num("RedScore", 0),
        winner = num("Winner", 0),
        reason = num("Reason", 0),
        suddenDeath = bool("SuddenDeath", false),
        winnerText = str("WinnerText", ""),
        rows = Hud.ParseStats(str("Stats", "")),
    }
end

--- 本地玩家生命 / 倒地 / 无敌状态快照（HUD 与验证共用；纯读，不改规则）
--- 单机：读 Hud.localPlayer 权威字段；联机客户端：读本地玩家节点同步 Vars（Hp/Down/RespawnT/Invuln）
---@return table { hp, hpMax, down, respawn, invuln, invulnOn, has }
function Hud.GetLocalStatus()
    local H = Settings.Health
    local out = {
        hp = H.MaxHP, hpMax = H.MaxHP,
        down = false, respawn = 0, invuln = 0, invulnOn = false, has = false,
    }
    local p = Hud.localPlayer
    if p ~= nil then
        out.has = true
        out.hp = math.max(0, math.min(H.MaxHP, p.hp or 0))
        out.down = p.isDown == true
        out.respawn = out.down and math.max(0, p.respawnTimer or 0) or 0
        out.invuln = (not out.down) and math.max(0, p.invulnTimer or 0) or 0
        out.invulnOn = out.invuln > 0
        return out
    end

    local n = Hud.localNode
    if n ~= nil then
        out.has = true
        local function num(name, default)
            local ok, v = pcall(function() return n:GetVar(name) end)
            return ok and Util.VariantNum(v, default) or default
        end
        local function bool(name, default)
            local ok, v = pcall(function() return n:GetVar(name) end)
            return ok and Util.VariantBool(v, default) or default
        end
        out.hp = math.max(0, math.min(H.MaxHP, num(Settings.VARS.Hp, H.MaxHP)))
        out.down = bool(Settings.VARS.Down, false)
        out.respawn = out.down and math.max(0, num(Settings.VARS.RespawnT, 0)) or 0
        out.invulnOn = (not out.down) and bool("Invuln", false) or false
        return out
    end

    -- 兜底：只同步到 Stats 行时至少把血量读出来
    local myId = Hud.viewerId
    if myId ~= nil and myId > 0 and Hud.matchNode ~= nil then
        local ok, s = pcall(function() return Util.VariantStr(Hud.matchNode:GetVar("Stats"), "") end)
        if ok then
            for _, r in ipairs(Hud.ParseStats(s)) do
                if r.id == myId then
                    out.has = true
                    out.hp = math.max(0, math.min(H.MaxHP, r.hp or 0))
                    break
                end
            end
        end
    end
    return out
end

-- ----------------------------------------------------------------------------
-- 绘制
-- ----------------------------------------------------------------------------

--- 柔光圆（与 View.lua 里同一套径向渐变做法）
local function HudGlow(ctx, x, y, radius, r, g, b, a)
    if a <= 0 or radius <= 0 then return end
    local paint = nvgRadialGradient(ctx, x, y, 0, radius,
        nvgRGBA(r, g, b, a), nvgRGBA(r, g, b, 0))
    nvgBeginPath(ctx)
    nvgCircle(ctx, x, y, radius)
    nvgFillPaint(ctx, paint)
    nvgFill(ctx)
end

-- 像素面板贴图句柄（懒加载；路径相对 assets/，最近邻采样保持硬边）
local hudImages_ = nil

---@param ctx NVGContextWrapper
---@param key string HudSkin.images 键名
---@return integer 贴图句柄；失败为 -1
local function HudImage(ctx, key)
    if hudImages_ == nil then
        hudImages_ = {}
        for k, p in pairs(Skin.images) do
            local ok, id = pcall(function()
                return nvgCreateImage(ctx, p, NVG_IMAGE_NEAREST or 32)
            end)
            hudImages_[k] = (ok and type(id) == "number" and id >= 0) and id or -1
        end
    end
    return hudImages_[key]
end

--- 选用 HUD 像素字体：共享主题已把 family "sans" 指向像素字体；缺省时兜底登记
---@param ctx NVGContextWrapper
local function UseFont(ctx)
    local face = Skin.fontFamily
    local okFind, found = pcall(function() return nvgFindFont(ctx, face) end)
    if not okFind or type(found) ~= "number" or found < 0 then
        Util.CreateFont(ctx, face, Skin.fontPath)
    end
    nvgFontFace(ctx, face)
end

--- 像素面板：直角 + 2px 深色描边 + 无模糊硬投影；优先九宫格贴图，失败回退平涂
---@param ctx NVGContextWrapper
---@param x number
---@param y number
---@param w number
---@param h number
---@param imgKey string HudSkin.images 键名
---@param fill table {r,g,b,a?} 回退填充色
---@param rim table {r,g,b,a?} 回退描边色
---@param shadow? table {x,y} 硬投影偏移；nil 不画投影
---@param alpha? number 0..1 整体不透明度
local function PixelPanel(ctx, x, y, w, h, imgKey, fill, rim, shadow, alpha)
    alpha = alpha or 1
    local img = HudImage(ctx, imgKey)
    local iw, ih = 0, 0
    if img ~= nil and img >= 0 then
        iw, ih = nvgImageSize(ctx, img)
    end
    local useImg = img ~= nil and img >= 0 and (iw or 0) > 0 and (ih or 0) > 0

    if shadow then
        nvgBeginPath(ctx)
        nvgRect(ctx, x + shadow.x, y + shadow.y, w, h)
        nvgFillColor(ctx, nvgRGBA(Skin.color.shadow[1], Skin.color.shadow[2],
            Skin.color.shadow[3], math.floor(Skin.color.shadow[4] * alpha)))
        nvgFill(ctx)
    end

    if useImg then
        local s = Skin.panelSlice or Skin.borderWidth
        -- 九宫格：四角固定 s×s，上下边 / 左右边 / 中央拉伸
        local slices = {
            { x,         y,         s,         s,         0,     0,     s,         s },
            { x + s,     y,         w - 2 * s, s,         s,     0,     iw - 2 * s, s },
            { x + w - s, y,         s,         s,         iw - s, 0,     s,         s },
            { x,         y + s,     s,         h - 2 * s, 0,     s,     s,         ih - 2 * s },
            { x + s,     y + s,     w - 2 * s, h - 2 * s, s,     s,     iw - 2 * s, ih - 2 * s },
            { x + w - s, y + s,     s,         h - 2 * s, iw - s, s,     s,         ih - 2 * s },
            { x,         y + h - s, s,         s,         0,     ih - s, s,         s },
            { x + s,     y + h - s, w - 2 * s, s,         s,     ih - s, iw - 2 * s, s },
            { x + w - s, y + h - s, s,         s,         iw - s, ih - s, s,         s },
        }
        for _, r in ipairs(slices) do
            local sx, sy, sw, sh = r[5], r[6], r[7], r[8]
            if sw > 0 and sh > 0 and r[3] > 0 and r[4] > 0 then
                local scaleX = r[3] / sw
                local scaleY = r[4] / sh
                local ox = r[1] - sx * scaleX
                local oy = r[2] - sy * scaleY
                nvgBeginPath(ctx)
                nvgRect(ctx, r[1], r[2], r[3], r[4])
                nvgFillPaint(ctx, nvgImagePattern(ctx, ox, oy, iw * scaleX, ih * scaleY, 0, img, alpha))
                nvgFill(ctx)
            end
        end
        return
    end

    -- 回退：纯色平涂 + 2px 描边 + 左上高光 / 右下暗部斜面（直角硬边，与贴图三层环同语言）
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, w, h)
    nvgFillColor(ctx, nvgRGBA(fill[1], fill[2], fill[3], math.floor((fill[4] or 255) * alpha)))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, Skin.borderWidth)
    nvgStrokeColor(ctx, nvgRGBA(rim[1], rim[2], rim[3], math.floor((rim[4] or 255) * alpha)))
    nvgStroke(ctx)
    nvgStrokeWidth(ctx, 1)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, math.floor(40 * alpha)))
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, x + 0.5, y + h - 0.5)
    nvgLineTo(ctx, x + 0.5, y + 0.5)
    nvgLineTo(ctx, x + w - 0.5, y + 0.5)
    nvgStroke(ctx)
    nvgStrokeColor(ctx, nvgRGBA(Skin.color.shadow[1], Skin.color.shadow[2],
        Skin.color.shadow[3], math.floor(150 * alpha)))
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, x + 0.5, y + h - 0.5)
    nvgLineTo(ctx, x + w - 0.5, y + h - 0.5)
    nvgLineTo(ctx, x + w - 0.5, y + 0.5)
    nvgStroke(ctx)
end

--- 描边文字：8 向深色粗描边 + 可选投影，再填主色，任何背景都清晰
---@param ctx NVGContextWrapper
---@param x number
---@param y number
---@param text string
---@param fill table {r,g,b,a?}
---@param outline table {r,g,b,a?}
---@param thick number
local function OutlineText(ctx, x, y, text, fill, outline, thick)
    thick = thick or 3
    local oa = outline[4] or 255
    nvgFillColor(ctx, nvgRGBA(outline[1], outline[2], outline[3], oa))
    for _, d in ipairs({
        { -thick, 0 }, { thick, 0 }, { 0, -thick }, { 0, thick },
        { -thick * 0.7, -thick * 0.7 }, { thick * 0.7, -thick * 0.7 },
        { -thick * 0.7, thick * 0.7 }, { thick * 0.7, thick * 0.7 },
    }) do
        nvgText(ctx, x + d[1], y + d[2], text, nil)
    end
    nvgFillColor(ctx, nvgRGBA(fill[1], fill[2], fill[3], fill[4] or 255))
    nvgText(ctx, x, y, text, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.Draw(ctx, w, h)
    local st = ReadState()
    -- w/h 为基准像素；安全区按同一套换算（高 DPR 时物理刘海边距 ÷ scale）
    Hud.insets = SafeArea.Logical(w, h, Viewport.scale)
    local status = Hud.GetLocalStatus()

    -- 选角/主界面（state 0）不画对局顶栏：主界面背景为全屏演示对局 + 悬浮 UI，顶栏会与主界面元素重叠
    -- （单机在 Standalone.Render 里整体跳过 Hud.Draw；联机客户端始终调用 Hud.Draw，这里按状态隐藏顶栏）
    if st.state ~= 0 then
        Hud.DrawTopBar(ctx, w, st, status)
    end

    if st.state == 1 then
        Hud.DrawCountdown(ctx, w, h, st.countdown)
    elseif st.state == 3 then
        Hud.DrawGameOver(ctx, w, h, st)
    elseif st.state == 2 and st.elapsed < 9 then
        Hud.DrawIntroHint(ctx, w, h, st.elapsed)
    end

    -- 本地玩家倒地：屏幕中央上方显示复活倒计时面板（雪人头顶另有世界空间倒计时）
    if st.state == 2 and status.down then
        Hud.DrawRespawn(ctx, w, h, status)
    end

    -- 新手教程关卡：世界目标指示（金色标记 / 靶心 / 敌方帽 / 己方基地）+ 顶部步骤提示
    if st.state == 2 and Hud.tutorial then
        Hud.DrawTutorialMarker(ctx, w, h)
        if Hud.tutorialText then
            Hud.DrawTutorialHint(ctx, w, h, Hud.tutorialText, Hud.tutorialTime, Hud.tutorialStepTime)
        end
    end

    if Hud.banner then
        Hud.DrawBanner(ctx, w, h)
    end

    if Hud.notice and Hud.notice ~= "" then
        Hud.DrawNotice(ctx, w, h)
    end
end

--- 开局前几秒的目标提示：深紫蓝像素面板 + 2px 靛蓝描边 + 硬投影
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param elapsed number
function Hud.DrawIntroHint(ctx, w, h, elapsed)
    local alpha = 1
    if elapsed < 0.6 then alpha = elapsed / 0.6 end
    if elapsed > 7.5 then alpha = math.max(0, 1 - (elapsed - 7.5) / 1.5) end
    if alpha <= 0.01 then return end
    local text = Text.introHint
    if Hud.sim ~= nil and Hud.sim.mode == "brawl" then text = Text.introHintBrawl end
    local fs = Skin.fontSize.hint
    UseFont(ctx)
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local bounds = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local pw, ph = math.min(bounds + 44, w - 24), 44
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + 92
    PixelPanel(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, "surface",
        Skin.color.surface, Skin.color.border, Skin.shadowBtn, alpha)
    nvgFillColor(ctx, nvgRGBA(Skin.color.text[1], Skin.color.text[2], Skin.color.text[3],
        math.floor(250 * alpha)))
    nvgText(ctx, cx, cy - 1, text, nil)
end

--- 新手教程步骤提示：深紫蓝像素面板 + 金色描边 + 每步淡入（放在目标提示下方）
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param text string
---@param t number 进入对局后的时间（呼吸用）
---@param stepTime? number 当前步骤已持续时间（淡入用）
function Hud.DrawTutorialHint(ctx, w, h, text, t, stepTime)
    local alpha = 1
    local k = stepTime or t or 1
    if k < 0.35 then alpha = k / 0.35 end
    if alpha <= 0.01 or text == nil or text == "" then return end
    local fs = Skin.fontSize.tutorial
    UseFont(ctx)
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local bounds = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local pw, ph = math.min(bounds + 48, w - 24), 44
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + 140 + math.floor(math.sin(t * 4.2) * 2)
    PixelPanel(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, "surface",
        Skin.color.surface, Skin.color.warning, Skin.shadowBtn, alpha)
    nvgFillColor(ctx, nvgRGBA(255, 240, 200, math.floor(252 * alpha)))
    nvgText(ctx, cx, cy - 1, text, nil)
end

--- 教程世界目标指示：屏幕内画像素标记（金色走路点 / 红白靶心 / 敌方帽位 / 己方基地），
--- 屏幕外则在左右边缘画金色箭头指向目标（基准像素坐标）
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawTutorialMarker(ctx, w, h)
    local ts = Tutorial.GetState()
    local m = ts and ts.marker
    if m == nil then return end
    local sx = View.ToScreenX(m.x)
    local sy = View.ToScreenY(m.y)
    local t = Hud.tutorialTime or 0
    local pulse = 0.5 + 0.5 * math.sin(t * 5.0)
    local gold = { 255, 208, 64 }
    local dark = { 60, 32, 8 }
    local margin = (Settings.Tutorial and Settings.Tutorial.MarkerMargin) or 72
    local topLimit, botLimit = 190, h - 130
    local onScreen = sx >= margin and sx <= w - margin and sy >= 180 and sy <= h - 120
    if onScreen then
        if m.kind == "walk" or m.kind == "hat" or m.kind == "base" then
            -- 落点标记：暗描边金环 + 中心菱形 + 上方悬浮向下箭头
            local r = 18 + pulse * 4
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, sy, r + 3)
            nvgStrokeColor(ctx, nvgRGBA(dark[1], dark[2], dark[3], 220))
            nvgStrokeWidth(ctx, 6)
            nvgStroke(ctx)
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, sy, r)
            nvgStrokeColor(ctx, nvgRGBA(gold[1], gold[2], gold[3], 250))
            nvgStrokeWidth(ctx, 3)
            nvgStroke(ctx)
            local d = 6
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, sx, sy - d)
            nvgLineTo(ctx, sx + d, sy)
            nvgLineTo(ctx, sx, sy + d)
            nvgLineTo(ctx, sx - d, sy)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(gold[1], gold[2], gold[3], 250))
            nvgFill(ctx)
            local ay = sy - 46 - pulse * 8
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, sx - 12, ay - 12)
            nvgLineTo(ctx, sx + 12, ay - 12)
            nvgLineTo(ctx, sx, ay + 4)
            nvgClosePath(ctx)
            nvgFillColor(ctx, nvgRGBA(gold[1], gold[2], gold[3], 250))
            nvgFill(ctx)
            nvgStrokeColor(ctx, nvgRGBA(dark[1], dark[2], dark[3], 220))
            nvgStrokeWidth(ctx, 3)
            nvgStroke(ctx)
        elseif m.kind == "throw" then
            -- 靶心：白边红环 / 白中环 / 金心 + 十字准星
            local r = 26 + pulse * 3
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, sy, r + 3)
            nvgFillColor(ctx, nvgRGBA(255, 255, 255, 235))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, sy, r)
            nvgFillColor(ctx, nvgRGBA(232, 62, 74, 250))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, sy, r * 0.64)
            nvgFillColor(ctx, nvgRGBA(255, 255, 255, 245))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgCircle(ctx, sx, sy, r * 0.30)
            nvgFillColor(ctx, nvgRGBA(gold[1], gold[2], gold[3], 255))
            nvgFill(ctx)
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, sx - r - 15, sy)
            nvgLineTo(ctx, sx - r + 2, sy)
            nvgMoveTo(ctx, sx + r - 2, sy)
            nvgLineTo(ctx, sx + r + 15, sy)
            nvgMoveTo(ctx, sx, sy - r - 15)
            nvgLineTo(ctx, sx, sy - r + 2)
            nvgMoveTo(ctx, sx, sy + r - 2)
            nvgLineTo(ctx, sx, sy + r + 15)
            nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, 235))
            nvgStrokeWidth(ctx, 3)
            nvgStroke(ctx)
        end
    else
        -- 屏幕外：左右边缘金色箭头（带暗描边 + 轻微左右浮动）
        local edgeX = (sx < margin) and margin or (w - margin)
        local edgeY = math.max(topLimit, math.min(botLimit, sy))
        local dir = (sx < margin) and -1 or 1
        local ax = edgeX + dir * (8 + pulse * 5)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, ax + dir * 16, edgeY)
        nvgLineTo(ctx, edgeX - dir * 6, edgeY - 17)
        nvgLineTo(ctx, edgeX - dir * 6, edgeY + 17)
        nvgClosePath(ctx)
        nvgFillColor(ctx, nvgRGBA(gold[1], gold[2], gold[3], 250))
        nvgFill(ctx)
        nvgStrokeColor(ctx, nvgRGBA(dark[1], dark[2], dark[3], 220))
        nvgStrokeWidth(ctx, 3)
        nvgStroke(ctx)
    end
end

--- 持续提示（联机断线等待重连等）：暗红像素面板 + 2px 红描边 + 浅红字
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawNotice(ctx, w, h)
    local text = Hud.notice
    local fs = Skin.fontSize.notice
    UseFont(ctx)
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local bounds = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local pw, ph = math.min(bounds + 44, w - 24), 44
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = h - ins.bottom - 110
    PixelPanel(ctx, cx - pw * 0.5, cy - ph * 0.5, pw, ph, "dark",
        { 40, 18, 26, 255 }, Skin.color.danger, Skin.shadowBtn, 1)
    nvgFillColor(ctx, nvgRGBA(255, 180, 186, 255))
    nvgText(ctx, cx, cy - 1, text, nil)
end

--- 左上角本地玩家生命面板：标题行（生命/无敌/复活中 + 血量/倒计时）+ 爱心行 + 倒地复活进度条
---@param ctx NVGContextWrapper
---@param ins table 安全区边距
---@param status table Hud.GetLocalStatus 返回值
local function DrawHpPanel(ctx, ins, status)
    local H = Settings.Health
    local hpMax = math.max(1, H.MaxHP)
    local hp = math.max(0, math.min(hpMax, status.hp or hpMax))
    local down = status.down == true
    local invulnT = status.invuln or 0
    local invuln = invulnT > 0 or status.invulnOn == true
    local hs = Skin.hpSize or 20
    local gap = Skin.hpGap or 4
    local padX, padY = 10, 7
    local rowH = 16
    local barH = 8
    local heartsW = hpMax * hs + (hpMax - 1) * gap
    local pw = heartsW + padX * 2
    local ph = padY + rowH + 4 + hs + padY + (down and (6 + barH) or 0)
    local hx, hy = ins.left + 12, ins.top + 50
    PixelPanel(ctx, hx, hy, pw, ph, "surface",
        Skin.color.surface, Skin.color.border, Skin.shadowBtn)

    UseFont(ctx)
    nvgFontSize(ctx, Skin.fontSize.hp or 15)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    local rowCy = hy + padY + rowH * 0.5

    local label, value, labelCol, valueCol
    if down then
        local t = math.max(0, math.ceil(math.max(0, status.respawn or 0) * 10) / 10)
        label = Text.hudRespawnLabel
        value = string.format(Text.hudRespawnSecondsFormat, t)
        labelCol = { 255, 132, 140 }
        valueCol = { 255, 217, 77 }
    elseif invuln then
        if invulnT > 0 then
            label = string.format(Text.hudInvulnSecondsFormat,
                math.max(0, math.ceil(invulnT * 10) / 10))
        else
            label = Text.hudInvulnLabel
        end
        value = string.format(Text.hudHpFormat, hp, hpMax)
        labelCol = { 128, 210, 255 }
        valueCol = { 128, 210, 255 }
    else
        label = Text.hudHpLabel
        value = string.format(Text.hudHpFormat, hp, hpMax)
        labelCol = { 186, 196, 232 }
        if hp > 0 and hp <= (Settings.Hurt.LowHp or 1) then
            local pulse = 0.5 + 0.5 * math.sin(Hud.time * 9.0)
            labelCol = { 255, 150, 156 }
            valueCol = { 255, math.floor(96 + 60 * pulse), math.floor(104 + 50 * pulse) }
        else
            valueCol = { Skin.color.text[1], Skin.color.text[2], Skin.color.text[3] }
        end
    end
    nvgFillColor(ctx, nvgRGBA(labelCol[1], labelCol[2], labelCol[3], 255))
    nvgText(ctx, hx + padX, rowCy + 1, label, nil)
    nvgTextAlign(ctx, NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(valueCol[1], valueCol[2], valueCol[3], 255))
    nvgText(ctx, hx + pw - padX, rowCy + 1, value, nil)

    -- 爱心行：满血红心 / 空槽深色空心；倒地时全空
    local heartsY = hy + padY + rowH + 4
    local filled = down and 0 or hp
    for i = 1, hpMax do
        local img = HudImage(ctx, i <= filled and "heart" or "heartEmpty")
        if img ~= nil and img >= 0 then
            local ix = hx + padX + (i - 1) * (hs + gap)
            nvgBeginPath(ctx)
            nvgRect(ctx, ix, heartsY, hs, hs)
            nvgFillPaint(ctx, nvgImagePattern(ctx, ix, heartsY, hs, hs, 0, img, 1))
            nvgFill(ctx)
        end
    end

    -- 倒地：爱心下方进度条显示复活进度（填满即在己方基地满血复活）
    if down then
        local bx, by = hx + padX, heartsY + hs + 6
        local bw = heartsW
        local frac = Util.Clamp01(1 - math.max(0, status.respawn or 0)
            / math.max(0.001, H.RespawnDelay))
        nvgBeginPath(ctx)
        nvgRect(ctx, bx, by, bw, barH)
        nvgFillColor(ctx, nvgRGBA(10, 20, 50, 240))
        nvgFill(ctx)
        local fw = math.floor((bw - 4) * frac + 0.5)
        if fw > 0 then
            nvgBeginPath(ctx)
            nvgRect(ctx, bx + 2, by + 2, fw, barH - 4)
            nvgFillColor(ctx, nvgRGBA(255, 217, 77, 255))
            nvgFill(ctx)
        end
        nvgBeginPath(ctx)
        nvgRect(ctx, bx, by, bw, barH)
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(255, 226, 130, 210))
        nvgStroke(ctx)
    end
end

--- 本地玩家倒地：屏幕上方中央显示复活倒计时面板（进度条 + 剩余秒数 + 说明）
---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param status table Hud.GetLocalStatus 返回值
function Hud.DrawRespawn(ctx, w, h, status)
    if status == nil or not status.down then return end
    local H = Settings.Health
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + (h - ins.top - ins.bottom) * 0.34
    local pw, ph = math.min(404, w - 32), 96
    local px, py = math.floor(cx - pw * 0.5), math.floor(cy - ph * 0.5)

    PixelPanel(ctx, px, py, pw, ph, "surface",
        Skin.color.surface, Skin.color.danger, Skin.shadowCard)

    local t = math.max(0, status.respawn or 0)
    local tShow = math.max(0, math.ceil(t * 10) / 10)

    UseFont(ctx)
    nvgFontSize(ctx, 21)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    OutlineText(ctx, px + 18, py + 30, Text.hudDownTitle, { 255, 112, 122 }, { 62, 10, 22 }, 3)
    nvgTextAlign(ctx, NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
    OutlineText(ctx, px + pw - 18, py + 30,
        string.format(Text.hudDownCountdownFormat, tShow), { 255, 217, 77 }, { 62, 32, 4 }, 3)

    local bx, by = px + 18, py + 49
    local bw, bh = pw - 36, 12
    nvgBeginPath(ctx)
    nvgRect(ctx, bx, by, bw, bh)
    nvgFillColor(ctx, nvgRGBA(10, 20, 50, 245))
    nvgFill(ctx)
    local frac = Util.Clamp01(1 - t / math.max(0.001, H.RespawnDelay))
    local fw = math.floor((bw - 4) * frac + 0.5)
    if fw > 0 then
        nvgBeginPath(ctx)
        nvgRect(ctx, bx + 2, by + 2, fw, bh - 4)
        nvgFillColor(ctx, nvgRGBA(255, 217, 77, 255))
        nvgFill(ctx)
    end
    nvgBeginPath(ctx)
    nvgRect(ctx, bx, by, bw, bh)
    nvgStrokeWidth(ctx, 2)
    nvgStrokeColor(ctx, nvgRGBA(255, 226, 130, 215))
    nvgStroke(ctx)

    nvgFontSize(ctx, 13)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(176, 186, 222, 255))
    nvgText(ctx, cx, py + 79, Text.hudDownSub, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param st table
---@param status? table Hud.GetLocalStatus 返回值（缺省现取）
function Hud.DrawTopBar(ctx, w, st, status)
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local pulse = Util.Clamp01(Hud.pulse / 0.35)

    -- 顶部中央像素计分盘（深紫蓝面板 + 2px 靛蓝描边 + 4px 硬投影）
    local pillW, pillH = 348, 60
    local px, py = cx - pillW * 0.5, ins.top + 10
    PixelPanel(ctx, px, py, pillW, pillH, "surface",
        Skin.color.surface, Skin.color.border, Skin.shadowCard)

    -- 蓝 / 红 双方比分单元格（平涂 + 2px 深色描边 + 3px 硬投影）
    local bw, bh = 72, 43
    local by = py + (pillH - bh) * 0.5
    local blueX = px + 8
    local redX = px + pillW - 8 - bw
    local bump = math.floor(4 * pulse)
    PixelPanel(ctx, blueX, by - bump * 0.5, bw, bh, "blue",
        Skin.color.blueFill, Skin.color.blueRim, Skin.shadowBtn)
    PixelPanel(ctx, redX, by - bump * 0.5, bw, bh, "red",
        Skin.color.redFill, Skin.color.redRim, Skin.shadowBtn)

    -- 计时单元格（居中）：正常金格，紧急红格
    local timerX = blueX + bw + 6
    local timerW = redX - 6 - timerX
    local secs = math.ceil(st.timeLeft)
    local mm = math.floor(secs / 60)
    local ss = secs % 60
    local text = string.format("%d:%02d", mm, ss)
    if st.suddenDeath then text = Text.suddenPrefix .. text end
    local urgent = st.timeLeft <= 10 and st.state == 2
    if urgent then
        PixelPanel(ctx, timerX, by, timerW, bh, "red",
            Skin.color.danger, Skin.color.dangerDark, Skin.shadowBtn)
    else
        PixelPanel(ctx, timerX, by, timerW, bh, "gold",
            Skin.color.warning, Skin.color.warningDark, Skin.shadowBtn)
    end

    UseFont(ctx)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    -- 比分数字：白色 + 深色硬偏移投影
    local scoreFs = Skin.fontSize.score + bump
    nvgFontSize(ctx, scoreFs)
    local btxt = tostring(math.floor(st.blue + 0.5))
    local rtxt = tostring(math.floor(st.red + 0.5))
    nvgFillColor(ctx, nvgRGBA(8, 24, 64, 150))
    nvgText(ctx, blueX + bw * 0.5 + 1.5, by + bh * 0.5 + 1.5, btxt, nil)
    nvgText(ctx, redX + bw * 0.5 + 1.5, by + bh * 0.5 + 1.5, rtxt, nil)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, blueX + bw * 0.5, by + bh * 0.5, btxt, nil)
    nvgText(ctx, redX + bw * 0.5, by + bh * 0.5, rtxt, nil)

    -- 计时文字：金格深棕字，紧急白字 + 深红描边
    nvgFontSize(ctx, st.suddenDeath and Skin.fontSize.timerSudden or Skin.fontSize.timer)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    if urgent then
        OutlineText(ctx, timerX + timerW * 0.5, by + bh * 0.5, text,
            { 255, 255, 255 }, { 120, 10, 30 }, 2.5)
    else
        nvgFillColor(ctx, nvgRGBA(255, 255, 255, 120))
        nvgText(ctx, timerX + timerW * 0.5, by + bh * 0.5 - 1, text, nil)
        nvgFillColor(ctx, nvgRGBA(96, 42, 0, 255))
        nvgText(ctx, timerX + timerW * 0.5, by + bh * 0.5, text, nil)
    end

    -- 本地玩家生命面板（左上角）：标题行 + 爱心行，倒地时显示复活倒计时与进度条
    DrawHpPanel(ctx, ins, status or Hud.GetLocalStatus())
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
---@param countdown number
function Hud.DrawCountdown(ctx, w, h, countdown)
    local n = math.ceil(countdown)
    if n <= 0 then return end
    local frac = countdown - math.floor(countdown)
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + (h - ins.top - ins.bottom) * 0.42
    local txt = tostring(n)
    local pop = 1 - frac
    local R = 88 + pop * 10

    -- 像素方牌：深蓝底 + 2px 主色描边 + 4px 硬投影（去掉果冻圆 / 光晕 / 波纹）
    PixelPanel(ctx, cx - R, cy - R, R * 2, R * 2, "dark",
        Skin.color.panelDark, Skin.color.primary, Skin.shadowCard, 1)

    -- 数字：金色填充 + 深蓝粗描边 + 白高光偏移
    UseFont(ctx)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFontSize(ctx, math.floor(104 + pop * 14))
    OutlineText(ctx, cx, cy + 4, txt, { 255, 214, 64 }, { 16, 38, 104 }, 5)
    nvgFontSize(ctx, math.floor(104 + pop * 14) - 8)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 70))
    nvgText(ctx, cx - 2, cy + 1, txt, nil)
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Hud.DrawBanner(ctx, w, h)
    local b = Hud.banner
    local k = b.t / b.life
    local alpha = math.floor(255 * (1 - k * k))
    local pop = 1 + 0.16 * math.max(0, 1 - b.t * 8)
    local fs = math.floor(Skin.fontSize.banner * pop)
    UseFont(ctx)
    nvgFontSize(ctx, fs)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    local adv = nvgTextBounds(ctx, 0, 0, b.text, nil)
    local tw = adv or (#b.text * fs)
    local pw, ph = math.min(tw + 104, w - 24), fs + 38
    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local cx = ins.left + (w - ins.left - ins.right) * 0.5
    local cy = ins.top + (h - ins.top - ins.bottom) * 0.30
    local px, py = cx - pw * 0.5, cy - ph * 0.5

    -- 深蓝像素横幅 + 主题色 2px 描边 + 4px 硬投影
    PixelPanel(ctx, px, py, pw, ph, "dark",
        { 18, 42, 122, alpha }, { b.color[1], b.color[2], b.color[3], alpha },
        Skin.shadowCard, alpha / 255)

    -- 文字：主题色填充 + 深色描边
    OutlineText(ctx, cx, cy, b.text,
        { b.color[1], b.color[2], b.color[3], alpha },
        { 10, 22, 66, alpha }, 4)
end

--- 金币图标（像素方块币：直角 + 2px 深金描边 + 硬投影，结算金币行使用）
---@param ctx NVGContextWrapper
---@param cx number 中心 x
---@param cy number 中心 y
---@param d number 边长（基准像素）
local function DrawCoinIcon(ctx, cx, cy, d)
    local x = cx - d * 0.5
    local y = cy - d * 0.5
    nvgBeginPath(ctx)
    nvgRect(ctx, x + 2, y + 2, d, d)
    nvgFillColor(ctx, nvgRGBA(40, 22, 4, 120))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, d, d)
    nvgFillColor(ctx, nvgRGBA(255, 196, 40, 255))
    nvgFill(ctx)
    nvgStrokeWidth(ctx, Skin.borderWidth)
    nvgStrokeColor(ctx, nvgRGBA(180, 118, 10, 255))
    nvgStroke(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, x + d * 0.18, y + d * 0.18, d * 0.26, d * 0.26)
    nvgFillColor(ctx, nvgRGBA(255, 238, 154, 210))
    nvgFill(ctx)
end

-- ----------------------------------------------------------------------------
-- 结算面板：视觉优先（皮肤头像 / 图标统计 / 图标奖励），文字只留关键词
-- ----------------------------------------------------------------------------

-- 结算面板贴图句柄（懒加载；路径相对 assets/，最近邻采样保持像素硬边）
local resultImages_ = {}

---@param ctx NVGContextWrapper
---@param path string|nil
---@return integer 贴图句柄；失败为 -1
local function ResultImage(ctx, path)
    if path == nil then return -1 end
    local id = resultImages_[path]
    if id ~= nil then return id end
    local ok, img = pcall(function()
        return nvgCreateImage(ctx, path, NVG_IMAGE_NEAREST or 32)
    end)
    id = (ok and type(img) == "number" and img >= 0) and img or -1
    resultImages_[path] = id
    return id
end

--- 在矩形内画一张贴图；贴图不可用返回 false
local function DrawImageRect(ctx, path, x, y, w, h, alpha)
    local img = ResultImage(ctx, path)
    if img < 0 or w <= 0 or h <= 0 then return false end
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, w, h)
    nvgFillPaint(ctx, nvgImagePattern(ctx, x, y, w, h, 0, img, alpha or 1.0))
    nvgFill(ctx)
    return true
end

--- 雪球图标：SnowBall.png 为 192x64 三帧序列（小/中/大），裁出第 3 帧（最大最圆）画进方框
local function DrawSnowballIcon(ctx, cx, cy, size)
    local img = ResultImage(ctx, Settings.Textures.SnowBall)
    if img < 0 or size <= 0 then return false end
    local x, y = cx - size * 0.5, cy - size * 0.5
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, size, size)
    -- 图像按 3 帧宽铺开，pattern 原点左移两帧宽 → 第 3 帧正好落在裁剪矩形里
    nvgFillPaint(ctx, nvgImagePattern(ctx, x - 2 * size, y, size * 3, size, 0, img, 1.0))
    nvgFill(ctx)
    return true
end

--- 结算统计列图标：1 抢帽（圣诞帽）2 入库（己方冰屋）3 命中（雪球）4 被砸（红心）
local function DrawStatIcon(ctx, col, cx, cy, size)
    if col == 1 then
        DrawImageRect(ctx, Settings.Textures.Hat, cx - size * 0.5, cy - size * 0.5, size, size)
    elseif col == 2 then
        local w, h = size * 1.22, size * 1.22 * (62 / 120)
        DrawImageRect(ctx, Settings.Textures.BlueBase, cx - w * 0.5, cy - h * 0.5, w, h)
    elseif col == 3 then
        DrawSnowballIcon(ctx, cx, cy, size * 1.25)
    else
        local img = ResultImage(ctx, Skin.images and (Skin.images.heart or Skin.images.heartEmpty))
        if img >= 0 then
            local s = size * 0.92
            nvgBeginPath(ctx)
            nvgRect(ctx, cx - s * 0.5, cy - s * 0.5, s, s)
            nvgFillPaint(ctx, nvgImagePattern(ctx, cx - s * 0.5, cy - s * 0.5, s, s, 0, img, 1.0))
            nvgFill(ctx)
        end
    end
end

--- 角色头像 + 头像框：立绘 64x64，头像框 72x72（内孔 64x64）→ 立绘按 4/72 内缩，外圈正好包住
local function DrawResultAvatar(ctx, cx, cy, size, portraitPath, frameId)
    local x, y = cx - size * 0.5, cy - size * 0.5
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, size, size)
    nvgFillColor(ctx, nvgRGBA(Skin.color.panelDark[1], Skin.color.panelDark[2], Skin.color.panelDark[3], 255))
    nvgFill(ctx)
    local pad = math.max(1, math.floor(size * (4 / 72) + 0.5))
    if portraitPath ~= nil then
        DrawImageRect(ctx, portraitPath, x + pad, y + pad, size - pad * 2, size - pad * 2)
    end
    if frameId ~= nil and frameId ~= "" then
        DrawImageRect(ctx, Settings.FramePortraitPath(frameId), x, y, size, size)
    end
end

--- 玩家头像立绘路径：本地玩家用已装备皮肤；AI / 远端用该角色默认皮肤
local function PortraitPathFor(charId, isLocal)
    local skin = nil
    if isLocal and Profile ~= nil and type(Profile.GetEquippedSkinId) == "function" then
        local ok, sid = pcall(Profile.GetEquippedSkinId, charId)
        if ok then skin = Settings.GetSkin(charId, sid) end
    end
    if skin == nil then skin = Settings.DefaultSkinFor(charId) end
    if skin == nil then return nil end
    return Settings.SkinPortraitPath(skin.id)
end

--- 小标签（像素实心块 + 短文字）：MVP / 你
local function DrawTagChip(ctx, x, cy, text, fs, bg, fg, rim)
    nvgFontSize(ctx, fs)
    local tw = nvgTextBounds(ctx, 0, 0, text, nil) or (#text * fs)
    local padX = math.floor(fs * 0.45)
    local w = tw + padX * 2
    local h = math.floor(fs * 1.55)
    nvgBeginPath(ctx)
    nvgRect(ctx, x, cy - h * 0.5, w, h)
    nvgFillColor(ctx, nvgRGBA(bg[1], bg[2], bg[3], 255))
    nvgFill(ctx)
    if rim ~= nil then
        nvgStrokeWidth(ctx, 2)
        nvgStrokeColor(ctx, nvgRGBA(rim[1], rim[2], rim[3], 255))
        nvgStroke(ctx)
    end
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(fg[1], fg[2], fg[3], 255))
    nvgText(ctx, x + padX, cy, text, nil)
    return w
end

function Hud.DrawGameOver(ctx, w, h, st)
    -- 深色遮罩（像素风纯色，保留一点战场背景）
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, w, h)
    nvgFillColor(ctx, nvgRGBA(Skin.color.overlay[1], Skin.color.overlay[2],
        Skin.color.overlay[3], Skin.color.overlay[4]))
    nvgFill(ctx)

    UseFont(ctx)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    local ins = Hud.insets or { left = 0, top = 0, right = 0, bottom = 0 }
    local ux = ins.left + (w - ins.left - ins.right) * 0.5
    local uy = ins.top
    local uh = h - ins.top - ins.bottom

    -- 整卡按视口高度等比缩放：1080p 基准 1.0，矮屏 / 手机基准视口自动收紧，避免溢出
    local k = math.max(0.5, math.min(1, uh / 1080))
    local function S(v) return v * k end

    local rows = st.rows or {}
    SortRows(rows)
    local n = #rows

    local myCamp = Hud.localPlayer and Hud.localPlayer.camp or Hud.viewerCamp
    local myId = Hud.localPlayer and Hud.localPlayer.id or Hud.viewerId
    local mine = nil
    for _, r in ipairs(rows) do
        if r.id == myId then mine = r; break end
    end
    local rec = Hud.record
    if rec ~= nil then RefreshAdsResult(rec) end
    local adsVisible = Hud.ads.visible

    -- ---------------- 先竖排量高度（全部相对卡片顶部），再垂直居中画卡 ----------------
    local pad = S(22)
    local headerH = S(46)
    local heroH = S(88)
    local lbHeadH = (n > 0) and S(26) or 0
    local rowH, rowGap = S(40), S(5)
    local lbH = (n > 0) and (lbHeadH + n * rowH + (n - 1) * rowGap) or 0
    local rewardH = (rec ~= nil) and S(34) or 0
    local careerH = (rec ~= nil) and S(20) or 0
    local adsH = adsVisible and S(36) or 0

    local yCursor = pad
    local headerTop = yCursor; yCursor = yCursor + headerH + S(8)
    local heroTop = yCursor; yCursor = yCursor + heroH + S(14)
    local lbTop = yCursor; yCursor = yCursor + lbH + ((lbH > 0) and S(14) or 0)
    local rewardTop = yCursor; if rec ~= nil then yCursor = yCursor + rewardH end
    local careerTop = yCursor; if rec ~= nil then yCursor = yCursor + careerH end
    if rec ~= nil then yCursor = yCursor + S(2) end
    local adsTop = yCursor; if adsVisible then yCursor = yCursor + adsH end
    yCursor = yCursor + pad
    local cardH = yCursor

    local cardW = math.min(S(700), w - ins.left - ins.right - S(16))
    local cardX = ux - cardW * 0.5
    local cardTop = uy + math.max(S(8), (uh - cardH) * 0.5)
    if cardTop + cardH > uy + uh - S(4) then cardTop = uy + math.max(S(4), uh - cardH) end
    local innerX = cardX + S(24)
    local innerW = cardW - S(48)
    local rightEdge = cardX + cardW - S(24)

    -- 深紫蓝结算卡片：2px 描边 + 4px 硬投影
    PixelPanel(ctx, cardX, cardTop, cardW, cardH, "surface",
        Skin.color.surface, Skin.color.border, Skin.shadowCard, 1)

    -- ---------------- 标题行：胜负大标题 + 短原因标签 + 比分 ----------------
    local titleTxt = st.winnerText or ""
    local titleColor = { 255, 206, 54 }
    if st.winner == nil or st.winner == 0 then titleColor = { 255, 255, 255 } end
    local headerCy = cardTop + headerTop + headerH * 0.5
    nvgFontSize(ctx, S(Skin.fontSize.title * 0.88))
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    OutlineText(ctx, innerX, headerCy, titleTxt, titleColor, { 16, 38, 104 }, math.max(2, S(4)))

    local scW, scH = S(176), S(46)
    local scX, scY = rightEdge - scW, headerCy - scH * 0.5
    PixelPanel(ctx, scX, scY, scW, scH, "surface",
        Skin.color.surfaceHover, Skin.color.border, Skin.shadowBtn, 1)
    local blueSc = math.floor(st.blue + 0.5)
    local redSc = math.floor(st.red + 0.5)
    local bc, rc = Settings.CampColor[1], Settings.CampColor[2]
    nvgFontSize(ctx, S(Skin.fontSize.scoreBig))
    nvgTextAlign(ctx, NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(math.floor(bc[1] * 255), math.floor(bc[2] * 255), math.floor(bc[3] * 255), 255))
    nvgText(ctx, scX + scW * 0.5 - S(14), scY + scH * 0.5, tostring(blueSc), nil)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(Skin.color.textSecondary[1], Skin.color.textSecondary[2], Skin.color.textSecondary[3], 255))
    nvgText(ctx, scX + scW * 0.5, scY + scH * 0.5, ":", nil)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(math.floor(rc[1] * 255), math.floor(rc[2] * 255), math.floor(rc[3] * 255), 255))
    nvgText(ctx, scX + scW * 0.5 + S(14), scY + scH * 0.5, tostring(redSc), nil)

    -- 短原因标签：贴在比分框左侧（不再单独占一行整句）
    local reasonShort = nil
    if st.reason == 2 then reasonShort = Text.reasonCleanShort
    elseif st.reason == 3 then reasonShort = Text.reasonSuddenShort
    elseif st.reason == 4 then reasonShort = Text.reasonBrawlShort
    elseif st.reason == 1 then reasonShort = Text.reasonScoreShort end
    if reasonShort ~= nil then
        local fs = S(13)
        nvgFontSize(ctx, fs)
        local tw = nvgTextBounds(ctx, 0, 0, reasonShort, nil) or (#reasonShort * fs)
        local pw, ph = tw + S(20), S(26)
        local px, py = scX - S(10) - pw, headerCy - ph * 0.5
        PixelPanel(ctx, px, py, pw, ph, "dark", Skin.color.panelDark, Skin.color.border, nil, 1)
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, nvgRGBA(Skin.color.textSecondary[1], Skin.color.textSecondary[2], Skin.color.textSecondary[3], 250))
        nvgText(ctx, px + pw * 0.5, headerCy - 1, reasonShort, nil)
    end

    -- ---------------- 自己：大头像（含头像框）+ 胜负短句 + 4 个图标统计格 ----------------
    local heroY = cardTop + heroTop
    local myChar = (mine and mine.charId) or (Hud.localPlayer and Hud.localPlayer.charId)
        or Hud.selectedChar or "lazi"
    local myFrame = nil
    if Profile ~= nil and type(Profile.GetEquippedFrame) == "function" then
        local okF, fid = pcall(Profile.GetEquippedFrame)
        if okF then myFrame = fid end
    end
    local avSize = S(88)
    DrawResultAvatar(ctx, innerX + avSize * 0.5, heroY + avSize * 0.5, avSize,
        PortraitPathFor(myChar, true), myFrame)

    local infoX = innerX + avSize + S(14)
    local infoW = rightEdge - infoX
    if myCamp and myCamp > 0 then
        local won = st.winner == myCamp
        nvgFontSize(ctx, S(Skin.fontSize.winLose))
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        OutlineText(ctx, infoX, heroY + S(16),
            won and Text.winText or Text.loseText,
            won and { 255, 188, 40 } or { 236, 244, 255 },
            { 28, 56, 118 }, math.max(1.2, S(1.8)))
    end

    local tileGap = S(8)
    local tileH = S(52)
    local tileW = math.min(S(124), (infoW - tileGap * 3) / 4)
    local tileY = heroY + S(34)
    local statLabels = { Text.lbStolen, Text.lbDeposited, Text.lbHits, Text.lbHitTaken }
    local statVals = {
        mine and (mine.stolen or 0) or 0,
        mine and (mine.deposited or 0) or 0,
        mine and (mine.hits or 0) or 0,
        mine and (mine.hitTaken or 0) or 0,
    }
    for i = 1, 4 do
        local tx = infoX + (i - 1) * (tileW + tileGap)
        PixelPanel(ctx, tx, tileY, tileW, tileH, "dark", Skin.color.panelDark, Skin.color.border, nil, 1)
        DrawStatIcon(ctx, i, tx + S(25), tileY + tileH * 0.5 - S(3), S(28))
        local numX = tx + S(46)
        nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        nvgFontSize(ctx, S(22))
        nvgFillColor(ctx, nvgRGBA(255, 236, 170, 255))
        nvgText(ctx, numX, tileY + S(19), tostring(statVals[i]), nil)
        nvgFontSize(ctx, S(12))
        nvgFillColor(ctx, nvgRGBA(170, 190, 232, 245))
        nvgText(ctx, numX, tileY + S(38), statLabels[i], nil)
    end
    nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

    -- ---------------- 6 人战绩榜：头像 + 名字 + 4 列图标数字（入库列高亮；自己的行金边 +「你」） ----------------
    if n > 0 then
        local lbY = cardTop + lbTop
        local statColW = S(55)
        local statsX0 = rightEdge - S(6) - statColW * 4
        local function ColX(i) return statsX0 + statColW * (i - 0.5) end

        -- 表头：4 个统计图标代替列名文字
        for i = 1, 4 do
            DrawStatIcon(ctx, i, ColX(i), lbY + S(12), S(20))
        end

        local ry = lbY + lbHeadH
        for i, r in ipairs(rows) do
            local isMvp = (i == 1)
            local isMine = (myId ~= nil and r.id == myId)
            local rx, rw, rh = innerX, innerW, rowH
            local rowCy = ry + rh * 0.5
            local c = Settings.CampColor[r.camp] or Settings.CampColor[3]
            local cr, cg, cb = math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)
            if isMvp then
                PixelPanel(ctx, rx, ry, rw, rh, "gold",
                    { 255, 228, 150, 255 }, { 214, 132, 0, 255 }, nil, 1)
            else
                PixelPanel(ctx, rx, ry, rw, rh, "surface",
                    Skin.color.surface, { cr, cg, cb, 150 }, nil, 1)
            end
            if isMine and not isMvp then
                nvgBeginPath(ctx)
                nvgRect(ctx, rx + 1, ry + 1, rw - 2, rh - 2)
                nvgStrokeWidth(ctx, 2)
                nvgStrokeColor(ctx, nvgRGBA(255, 220, 110, 235))
                nvgStroke(ctx)
            end

            -- 头像：每行都有（自己的行带已装备头像框）
            local rowAv = S(28)
            DrawResultAvatar(ctx, rx + S(10) + rowAv * 0.5, rowCy, rowAv,
                PortraitPathFor(r.charId, isMine), (isMine and myFrame) or nil)

            -- 名字区：MVP 标签 + 「你」标签 + 角色名（AI 追加 (AI)）
            local nx = rx + S(10) + rowAv + S(8)
            if isMvp then
                nx = nx + DrawTagChip(ctx, nx, rowCy, Text.resultMvpTag, S(11),
                    { 120, 66, 8 }, { 255, 226, 130 }, nil) + S(5)
            end
            if isMine then
                nx = nx + DrawTagChip(ctx, nx, rowCy, Text.resultYouTag, S(11),
                    { 255, 180, 32 }, { 104, 44, 0 }, { 176, 92, 0 }) + S(5)
            end
            local name = Settings.GetCharacter(r.charId).displayName
            if r.isBot then name = name .. Text.resultAiTag end
            nvgFontSize(ctx, S(Skin.fontSize.leaderName))
            nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
            if isMvp then
                nvgFillColor(ctx, nvgRGBA(120, 66, 0, 255))
            else
                nvgFillColor(ctx, nvgRGBA(Skin.color.text[1], Skin.color.text[2], Skin.color.text[3], 245))
            end
            nvgText(ctx, nx, rowCy, name, nil)

            -- 4 列数字：入库列高亮放大
            local vals = { r.stolen or 0, r.deposited or 0, r.hits or 0, r.hitTaken or 0 }
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
            for col = 1, 4 do
                local highlight = (col == 2 and vals[col] > 0)
                nvgFontSize(ctx, S(highlight and 18 or 15))
                if isMvp then
                    nvgFillColor(ctx, nvgRGBA(120, 66, 0, 255))
                elseif highlight then
                    nvgFillColor(ctx, nvgRGBA(255, 176, 72, 255))
                else
                    nvgFillColor(ctx, nvgRGBA(Skin.color.text[1], Skin.color.text[2], Skin.color.text[3], 240))
                end
                nvgText(ctx, ColX(col), rowCy, tostring(vals[col]), nil)
            end
            ry = ry + rh + rowGap
        end
    end

    -- ---------------- 奖励行 + 生涯 / 排位 / 升级 + 结算广告翻倍位 ----------------
    if rec ~= nil then
        local rewardCy = cardTop + rewardTop + rewardH * 0.5
        local parts = {}
        if rec.coinsEarned ~= nil then
            parts[#parts + 1] = {
                icon = Settings.UI.CoinImage, iconSize = S(30),
                text = string.format("+%d", rec.coinsEarned or 0), font = S(22),
                total = string.format("(%d)", rec.coins or 0),
                color = { 255, 196, 40 },
            }
        end
        if rec.diamondsEarned ~= nil then
            parts[#parts + 1] = {
                icon = Settings.UI.DiamondImage, iconSize = S(24),
                text = string.format("+%d", rec.diamondsEarned or 0), font = S(20),
                total = string.format("(%d)", rec.diamonds or 0),
                color = { 120, 210, 255 },
            }
        end
        local itemGap = S(26)
        local totalW = 0
        for i, p in ipairs(parts) do
            nvgFontSize(ctx, p.font)
            p.wT = nvgTextBounds(ctx, 0, 0, p.text, nil) or (#p.text * p.font)
            nvgFontSize(ctx, S(12))
            p.wS = nvgTextBounds(ctx, 0, 0, p.total, nil) or (#p.total * S(12))
            p.w = p.iconSize + S(4) + p.wT + S(4) + p.wS
            totalW = totalW + p.w + ((i > 1) and itemGap or 0)
        end
        local cxR = ux - totalW * 0.5
        for i, p in ipairs(parts) do
            DrawImageRect(ctx, p.icon, cxR, rewardCy - p.iconSize * 0.5, p.iconSize, p.iconSize)
            cxR = cxR + p.iconSize + S(4)
            nvgFontSize(ctx, p.font)
            nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
            nvgFillColor(ctx, nvgRGBA(p.color[1], p.color[2], p.color[3], 255))
            nvgText(ctx, cxR, rewardCy, p.text, nil)
            cxR = cxR + p.wT + S(4)
            nvgFontSize(ctx, S(12))
            nvgFillColor(ctx, nvgRGBA(Skin.color.textSecondary[1], Skin.color.textSecondary[2], Skin.color.textSecondary[3], 230))
            nvgText(ctx, cxR, rewardCy + S(2), p.total, nil)
            cxR = cxR + p.wS + itemGap
        end
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)

        -- 生涯 / 排位 / 升级：一行小字（生涯只写胜负，连胜与纪录非 0 才追加）
        local lineY = cardTop + careerTop + careerH * 0.5
        local R = Settings.Result
        local segments = {}
        local function pushSeg(text, color)
            if text == nil or text == "" then return end
            segments[#segments + 1] = { text = text, color = color }
        end
        if rec.wins ~= nil or rec.losses ~= nil then
            local txt = string.format(Text.careerShortFormat, rec.wins or 0, rec.losses or 0)
            local extra = {}
            if (rec.streak or 0) > 0 then extra[#extra + 1] = string.format(Text.careerStreakFormat, rec.streak) end
            if (rec.bestStreak or 0) > 0 then extra[#extra + 1] = string.format(Text.careerBestStreakFormat, rec.bestStreak) end
            if (rec.bestDeposited or 0) > 0 then extra[#extra + 1] = string.format(Text.careerBestDepositFormat, rec.bestDeposited) end
            if #extra > 0 then txt = txt .. "，" .. table.concat(extra, "，") end
            if rec.newBestStreak then txt = txt .. Text.newBestStreak end
            if rec.newBestDeposited then txt = txt .. Text.newBestDeposit end
            pushSeg(txt, { 156, 176, 220 })
        end

        local rankText = ""
        local rankColor = R.TierSameColor
        local blink = false
        if rec.ranked then
            local rk = rec.ranked
            local tierTag = rk.tierUp and Text.rankedTierUp or (rk.tierDown and Text.rankedTierDown or Text.rankedTierSame)
            rankText = string.format(Text.rankedResultFormat, rk.tierName, rk.delta, tierTag)
            local rr = rec.rankReward
            if rr then
                rankText = rankText .. "  " .. string.format(Text.rankedRewardFormat, rr.matchCoins or 0, rr.matchDiamonds or 0)
                if rr.promoted then
                    local itemNames = {}
                    for _, it in ipairs(rr.promoItems or {}) do
                        local sk = Settings.FindSkin and Settings.FindSkin(it.id)
                        itemNames[#itemNames + 1] = sk and sk.name or it.id
                    end
                    local suffix = (#itemNames > 0) and ("，皮肤 " .. table.concat(itemNames, "、")) or ""
                    rankText = rankText .. "  " .. string.format(Text.rankedPromoFormat, rr.promoCoins or 0, rr.promoDiamonds or 0, suffix)
                end
            end
            if rk.tierUp == true then
                rankColor = R.TierUpColor; blink = true
            elseif rk.tierDown == true then
                rankColor = R.TierDownColor; blink = true
            end
        end
        pushSeg(rankText, rankColor)
        if rec.leveledUp == true then
            pushSeg(string.format(Text.levelUpFormat, rec.level or 1), R.LevelUpColor)
        end

        if #segments > 0 then
            local fs = S(Skin.fontSize.career)
            local sep = "  |  "
            UseFont(ctx)
            nvgFontSize(ctx, fs)
            nvgTextAlign(ctx, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
            local sepW = nvgTextBounds(ctx, 0, 0, sep, nil) or (#sep * fs)
            local width = 0
            for i, seg in ipairs(segments) do
                seg.w = nvgTextBounds(ctx, 0, 0, seg.text, nil) or (#seg.text * fs)
                width = width + seg.w + ((i > 1) and sepW or 0)
            end
            local alpha = 255
            if blink then
                local pulse = 0.5 + 0.5 * math.sin(Hud.time * R.BlinkSpeed)
                alpha = math.floor(R.BlinkMinAlpha + (R.BlinkMaxAlpha - R.BlinkMinAlpha) * pulse)
                HudGlow(ctx, ux, lineY, S(R.GlowRadius), rankColor[1], rankColor[2], rankColor[3], math.floor(70 * pulse))
            end
            local cursor = ux - math.min(width, innerW) * 0.5
            for i, seg in ipairs(segments) do
                if i > 1 then
                    nvgFillColor(ctx, nvgRGBA(136, 156, 204, 190))
                    nvgText(ctx, cursor, lineY, sep, nil)
                    cursor = cursor + sepW
                end
                local segAlpha = (seg.color == rankColor) and alpha or 240
                nvgFillColor(ctx, nvgRGBA(seg.color[1], seg.color[2], seg.color[3], segAlpha))
                nvgText(ctx, cursor, lineY, seg.text, nil)
                cursor = cursor + seg.w
            end
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        end

        -- 结算广告翻倍位（仅本地/单机结算；联机与服务端权威结算不显示）
        if adsVisible then
            local btnW = math.min(S(300), innerW - S(20))
            local btnH = adsH
            local btnX = ux - btnW * 0.5
            local btnY = cardTop + adsTop
            Hud.ads.rect = { x = btnX, y = btnY, w = btnW, h = btnH }

            local panelImg = "surface"
            local fill = Skin.color.surface
            local rim = Skin.color.border
            local textColor = { Skin.color.textSecondary[1], Skin.color.textSecondary[2],
                Skin.color.textSecondary[3], 245 }
            local label = Text.adsResultButton
            if Hud.ads.mode == "ready" then
                panelImg, fill, rim = "gold", Skin.color.warning, Skin.color.warningDark
                textColor = { 96, 42, 0, 255 }
            elseif Hud.ads.mode == "playing" then
                label = Text.adsPlaying
            elseif Hud.ads.mode == "claimed" then
                label = Text.adsResultClaimed
            elseif Hud.ads.mode == "limit" then
                local limit = AdsConfig.DailyLimit
                local mod = GetAdsModule()
                if mod ~= nil and type(mod.Limit) == "function" then
                    local okL, v = pcall(mod.Limit)
                    if okL and type(v) == "number" then limit = v end
                end
                label = string.format(Text.adsLimitReached, limit)
            elseif Hud.ads.mode == "failed" then
                label = Text.adsFailed
            elseif Hud.ads.mode == "unavailable" then
                label = Text.adsUnavailable
            end

            PixelPanel(ctx, btnX, btnY, btnW, btnH, panelImg, fill, rim, Skin.shadowBtn, 1)
            nvgFontSize(ctx, S(Skin.fontSize.coin))
            nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
            nvgFillColor(ctx, nvgRGBA(textColor[1], textColor[2], textColor[3], textColor[4] or 255))
            nvgText(ctx, ux, btnY + btnH * 0.5 - 1, label, nil)
        end
    end
end




return Hud
