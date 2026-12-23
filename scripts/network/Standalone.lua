-- ============================================================================
-- Standalone.lua — 单机模式：本地跑权威 Sim + 渲染
-- 3v3，本地玩家操控蓝方 1 号位，其余 5 个席位由 AI 补满。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local Viewport = require("core.Viewport")
local Telemetry = require("core.Telemetry")
local Profile = require("core.Profile")
local Policy = require("config.Matchmaking")
local World = require("core.World")
local Entities = require("game.Entities")
local Sim = require("game.Sim")
local Bot = require("game.Bot")
local View = require("game.View")
local Input = require("core.Input")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")
local Sfx = require("core.Sfx")

local Standalone = {}

---@type table
local sim_ = nil
---@type Scene
local scene_ = nil
---@type NVGContextWrapper|nil
local nvg_ = nil
local localPlayer_ = nil
local difficulty_ = Settings.Difficulty.Normal
local paused_ = false
local bgPaused_ = false   -- 由切后台自动暂停（回到前台保持暂停，等玩家点继续）
local mode_ = "solo"      -- 选角页选择的模式：solo=人机对战 / online=联机匹配（单机入口仅作说明，不实际联网）
local recordMode_ = "solo" -- 本局战绩记录口径：排位回落单机时按 solo 记，不计排位分
local decision_ = nil      -- 最近一次排位路由决策（config/Matchmaking.Policy.Decide）
local seasonTotal_ = nil   -- 云端赛季榜单人数（活跃度兜底信号，异步拉取）
local attractPending_ = false
local attractDelay_ = 0
local ATTRACT_START_DELAY = 0.2
local fromClient_ = false   -- 由联机客户端「模式按钮」切进来的本地模式：切回 online 时回到联机客户端
local running_ = false      -- 当前单机循环是否在跑（Stop 后旧订阅闭包失效）
local runId_ = 0            -- 每次 Start 递增，防止旧订阅闭包误触发

-- 按当前模式重建席位：team=3v3（蓝 1 本地 + 5 AI），duel=1v1（蓝 1 本地 + 红 1 AI），
-- tutorial=新手教程关卡（只有本地玩家，没有 AI 干扰教学）
---@param tutorial? boolean
local function RebuildRoster(tutorial)
    for _, p in pairs(Entities.Players) do
        if p.node ~= nil then p.node:Dispose() end
    end
    Entities.Players = {}
    sim_.bots = {}
    sim_.footShapes = {}
    sim_.attractBots = {}
    sim_.nextPlayerId = 1
    local roster
    if tutorial == true then
        roster = {
            { Settings.Camp.Blue, "lazi", false, 1 },
        }
    elseif sim_.mode == "duel" then
        roster = {
            { Settings.Camp.Blue, "lazi",  false, 1 },
            { Settings.Camp.Red,  "leizi", true,  1, "Attacker" },
        }
    else
        roster = {
            { Settings.Camp.Blue, "lazi",  false, 1 },
            { Settings.Camp.Blue, "qiezi", true, 2 },
            { Settings.Camp.Blue, "taozi", true, 3 },
            { Settings.Camp.Red,  "leizi", true, 1 },
            { Settings.Camp.Red,  "lazi",  true, 2 },
            { Settings.Camp.Red,  "qiezi", true, 3 },
        }
    end
    for _, r in ipairs(roster) do
        sim_:AddPlayer(r[1], r[2], r[3], r[4], r[5])
    end
    localPlayer_ = Entities.Players[1]
    View.localPlayerId = localPlayer_.id
    Sfx.SetLocalPlayer(localPlayer_.id)
    Sfx.SetLocalCamp(localPlayer_.camp)
    -- 席位重建会换掉玩家对象：同步给 HUD，避免血量/新手引导读到旧对象
    if Hud.SetLocalPlayer ~= nil then Hud.SetLocalPlayer(localPlayer_) end
end

-- ============================================================================
-- 启动
-- ============================================================================

---@param initialMode? string 进入单机后直接选中的模式 "solo"|"duel"|"brawl"
---@param fromClient? boolean 是否由联机客户端切换而来（用于 online 模式切回联机）
function Standalone.Start(initialMode, fromClient)
    Util.Seed(20261225)
    Bot.SetDifficulty(difficulty_)
    fromClient_ = fromClient == true

    nvg_ = nvgCreate(1)
    if nvg_ == nil then
        print("[Standalone] 无法创建 NanoVG 上下文")
        return
    end
    -- 局内文字（头顶标记 / 飘字 / 引导提示）统一用像素字体，与菜单 HUD 的像素风一致；
    -- 像素字体加载失败时回退原来的 MiSans，绝不静默掉到引擎默认字体。
    if not Util.CreateFont(nvg_, "sans", "Fonts/FusionPixel12.ttf") then
        Util.CreateFont(nvg_, "sans", "Fonts/NanoPyongHanHei-Regular.ttf")
    end

    -- 单机不需要同步：全部 LOCAL
    scene_ = World.Create(true)
    sim_ = Sim.Create({ netMode = LOCAL, scene = scene_, mode = "team" })
    RebuildRoster()

    View.Init(nvg_, scene_)
    View.localPlayerId = localPlayer_.id
    Sfx.Init(scene_)

    local prof = Profile.Get()
    Sfx.SetVolume(prof.volume / 100)
    -- 按存档设置应用静音/音乐开关（默认开声开音乐；玩家在设置/暂停面板里改过后持久化）
    Sfx.SetMuted(prof.muted == true)
    Sfx.SetMusicEnabled(prof.musicOn == true)
    Sfx.SetLocalCamp(localPlayer_.camp)
    Sfx.SetLocalPlayer(localPlayer_.id)
    Sfx.SetListener(localPlayer_.node and localPlayer_.node.position2D.x or nil,
        localPlayer_.node and localPlayer_.node.position2D.y or nil)
    paused_ = false

    Hud.Init(sim_, localPlayer_, function(charId)
        Standalone.StartMatch(charId)
    end, function()
        Standalone.Restart()
    end)
    Hud.SetDifficulty(difficulty_)
    mode_ = "solo"
    Menu.Init(function(charId, immediate, tutorial)
        -- 单机入口选“联机匹配”时不能真的联网：弹出模式说明，告知从平台联机入口进入
        -- 新手教程不受联机模式阻断：教程直接以单机 3v3 开局
        if mode_ == "online" and tutorial ~= true then
            Menu.ShowModeHelp()
            return
        end
        Standalone.StartMatch(charId, Menu.GetBPPicks(), tutorial == true)
    end, function()
        Standalone.Restart()
    end, function(level)
        Standalone.SetDifficulty(level)
    end, difficulty_, {
        mode = "solo",
        initialVolume = prof.volume,
        initialMuted = prof.muted == true,
        initialMusicOn = prof.musicOn == true,
        showHelp = not prof.tutorialSeen,
        onModeChange = function(mode)
            if mode == "online" and fromClient_ then
                Standalone.SwitchToOnline()
                return
            end
            Standalone.SetMode(mode)
        end,
        onPause = function() Standalone.SetPaused(true) end,
        onResume = function() Standalone.SetPaused(false) end,
        onQuitToSelect = function() Standalone.BackToSelect() end,
        onVolume = function(v)
            Sfx.SetVolume(v / 100)
            Profile.SetVolume(v)
        end,
        onToggleMute = function(muted)
            Sfx.SetMuted(muted)
            Profile.SetMuted(muted)
        end,
        onToggleMusic = function(enabled)
            Sfx.SetMusicEnabled(enabled)
            Profile.SetMusicOn(enabled)
        end,
        onHelpClosed = function()
            Profile.SetTutorialSeen(true)
        end,
    })
    -- 异步拉取赛季榜单人数作为活跃度兜底信号（失败静默，不影响对局）
    pcall(function()
        require("core.CloudRank").FetchRankTotal(function(ok, total)
            if ok and type(total) == "number" then seasonTotal_ = total end
        end)
    end)

    Menu.SetState(sim_.state)
    Sfx.OnState(sim_.state)
    Menu.SetPaused(false)
    Input.Init()

    -- 联机客户端切进来的模式（人机/单挑/乱斗）：同步菜单文案与本地对局模式
    if initialMode ~= nil and initialMode ~= "solo" and initialMode ~= "online" then
        Standalone.SetMode(initialMode)
        Menu.SetMode(mode_)
    end

    running_ = true
    runId_ = runId_ + 1
    local myRun = runId_
    local function alive() return running_ and runId_ == myRun end

    -- 选角页背景：延迟一小段时间后开始 AI 3v3 演示对局（持续游玩）
    Standalone.StartAttract()

    SubscribeToEvent("Update", function(_, eventData)
        if alive() then Standalone.Update(eventData["TimeStep"]:GetFloat()) end
    end)
    SubscribeToEvent(nvg_, "NanoVGRender", function()
        if alive() then Standalone.Render() end
    end)
    -- 切后台/锁屏：对局中自动暂停并冻结模拟；回到前台保持暂停面板并同步视口
    for _, ev in ipairs({ "AppWillEnterBackground", "AppDidEnterBackground",
        "AppWillEnterForeground", "AppDidEnterForeground" }) do
        SubscribeToEvent(ev, function()
            if alive() then Standalone.HandleLifecycle(ev) end
        end)
    end

    print("[Standalone] 圣诞帽大作战（单机 3v3）已启动")
    Telemetry.Log("boot", { mode = "solo", difficulty = difficulty_ })
end

--- 从本地模式切回联机客户端（仅当是从联机客户端切来的）：停本地渲染，重新启动 Client
function Standalone.SwitchToOnline()
    fromClient_ = false
    if scene_ ~= nil and scene_.SetUpdateEnabled ~= nil then
        pcall(function() scene_:SetUpdateEnabled(false) end)
    end
    Standalone.Stop()
    require("network.Client").Start()
end

--- 暂停时同时冻结场景更新（PhysicsWorld2D 由场景驱动，否则角色会凭残余速度继续滑行）
local function ApplyScenePaused(paused)
    if scene_ ~= nil and scene_.SetUpdateEnabled ~= nil then
        pcall(function() scene_:SetUpdateEnabled(not paused) end)
    end
end

function Standalone.Stop()
    running_ = false
    runId_ = runId_ + 1
    paused_ = false
    bgPaused_ = false
    attractPending_ = false
    if sim_ ~= nil then sim_.attract = false end
    ApplyScenePaused(false)
    Input.Shutdown()
    Menu.Shutdown()
    Hud.Shutdown()
    Sfx.Shutdown()
    if nvg_ ~= nil then
        nvgDelete(nvg_)
        nvg_ = nil
    end
end

-- ============================================================================
-- 流程
-- ============================================================================

-- 结束选角页背景演示（若在演示中）并清除待启动标记
local function EndAttractIfAny()
    attractPending_ = false
    attractDelay_ = 0
    View.StopIntro()
    if sim_ ~= nil and sim_.attract then
        sim_:StopAttract()
    end
end

--- 开始选角页背景演示（延迟一小段时间等到 Update 再真正启动，期间保持干净选角态）
function Standalone.StartAttract()
    if sim_ == nil or sim_.state ~= Sim.STATE.Selecting then return end
    attractPending_ = true
    attractDelay_ = 0
    -- 延迟到 Update 真正启动演示时才切镜头/标记本地席位为 Bot（返回选角后先保持本地视角）
end

--- 结束背景演示并恢复本地席位标识（回到选角/准备正式开局时调用）
local function RestoreLocalSeat()
    attractPending_ = false
    attractDelay_ = 0
    View.localPlayerId = localPlayer_.id
    if localPlayer_ ~= nil and localPlayer_.node ~= nil and localPlayer_.node.SetVar ~= nil then
        localPlayer_.node:SetVar("IsBot", Variant(false))
    end
end

--- 背景演示镜头焦点：优先持帽最多者，其次最靠近中场的球员
local function PickAttractFocus()
    local bounds = World.Level().CameraBounds
    local cx = (bounds.leftEdge + bounds.rightEdge) * 0.5
    local best, bestHats, bestDist = nil, -1, math.huge
    for _, p in pairs(Entities.Players) do
        if p.node ~= nil then
            local hats = #(p.wornHats or {})
            local d = math.abs(p.node.position2D.x - cx)
            if hats > bestHats or (hats == bestHats and d < bestDist) then
                best, bestHats, bestDist = p, hats, d
            end
        end
    end
    return best
end

---@param charId string
---@param picks? table BP 选角结果 [1..6]（蓝 1-3 / 红 4-6，1 号位是你）；nil 时其余席位随机
---@param tutorial? boolean 首次新手体验局（HUD 显示分步实战提示）
function Standalone.StartMatch(charId, picks, tutorial)
    if sim_.state ~= Sim.STATE.Selecting then return end

    -- 结束选角页背景演示并恢复本地席位，随后进入正式对局
    EndAttractIfAny()

    -- 排位路由策略（config/Matchmaking.lua）：钻石及以上 / 人多 → 联机；人少 → 单机人机。
    -- 单机构建内不能真正联网：联机路由沿用现有 online 行为弹模式说明，不开单机局；
    -- 回落单机的人机局不计排位分（防本地伪造抬分），战绩按 solo 记录。
    if mode_ == "ranked" then
        local d = Standalone.ResolveRankDecision()
        if d.route == "online" then
            Menu.ShowModeHelp()
            return
        end
        recordMode_ = "solo"
    else
        recordMode_ = mode_
    end
    -- 新手教程（即使当前切在联机/排位模式）：按单机 3v3 人机局记战绩，不写联机/排位分
    if tutorial == true and (recordMode_ == "online" or recordMode_ == "ranked") then
        recordMode_ = "solo"
    end
    -- 乱斗按单机休闲对局记战绩（不进排位）
    if mode_ == "brawl" then recordMode_ = "solo" end

    -- 按当前模式重建席位：duel=1v1（蓝本地 1 人 + 红 AI 1 人），brawl=乱斗 3v3，其余=3v3；
    -- 教程局沿用标准 3v3 地图，AI 待机不干扰教学
    local wantMode = "team"
    if tutorial ~= true then
        if mode_ == "duel" then
            wantMode = "duel"
        elseif mode_ == "brawl" then
            wantMode = "brawl"
        end
    end
    -- 切换关卡几何：乱斗用独立大地图（多级高低地面 + 平台），其余用标准图
    local wantLevel = (wantMode == "brawl") and "brawl" or "team"
    if World.levelKey ~= wantLevel or #(World.levelNodes or {}) == 0 then
        World.SetLevel(wantLevel)
        World.BuildLevel(true)
    end
    sim_.mode = wantMode
    sim_.matchCfg = (wantMode == "duel") and Settings.Duel
        or (wantMode == "brawl") and Settings.Brawl or Settings.Match
    -- 首局新手体验局这一局统一用「简单」AI：新手还在看分步提示，不该被普通/困难 AI 快速打空血量；
    -- 不改进玩家选择的难度（difficulty_/HUD 不变），下一局开局或返回选角时恢复
    Bot.SetDifficulty((tutorial == true) and Settings.Difficulty.Easy or difficulty_)
    RebuildRoster(tutorial == true)
    RestoreLocalSeat()

    local assignments = {}
    for _, p in pairs(Entities.Players) do
        if p.id == localPlayer_.id then
            assignments[p.id] = charId
        else
            local idx = (p.slot or 1) + (p.camp == Settings.Camp.Blue and 0 or 3)
            local pick = type(picks) == "table" and picks[idx] or nil
            if type(pick) == "string" then
                assignments[p.id] = pick
            else
                -- 没传选角（如首局教学直接开局）：角色沿用 RebuildRoster 的默认席位（各不相同），
                -- 不再用随机结果覆盖，避免随机序列碰巧连出同一个角色、整张结算榜全像同一个人；
                -- 仍消耗一次随机数以保持后续对局随机序列不变（难度/平衡验证依赖同一序列）
                Util.Pick(Settings.CharacterOrder)
            end
        end
    end
    sim_:StartMatch(assignments, { tutorial = tutorial == true })

    -- 开局入场演出：按「蓝 1/2/3 → 红 1/2/3」排序（1..6 号），镜头依次紧跟入场角色
    local entries = {}
    for _, p in pairs(Entities.Players) do
        if p.node ~= nil then
            local pos = p.node.position2D
            entries[#entries + 1] = {
                playerId = p.id, camp = p.camp, slot = p.slot or 1,
                x = pos.x, y = pos.y,
            }
        end
    end
    table.sort(entries, function(a, b)
        if a.camp ~= b.camp then return a.camp < b.camp end
        if a.slot ~= b.slot then return a.slot < b.slot end
        return a.playerId < b.playerId
    end)
    View.StartIntro(entries)
    local introFocus = View.GetIntroFocusX()
    if introFocus ~= nil then View.cameraX = introFocus end

    Telemetry.Log("match_start", { mode = "solo", char = charId, difficulty = difficulty_ })
    Hud.OnMatchStart(tutorial == true)
    Hud.SetRecord(nil)
    Menu.SetState(sim_.state)
    Sfx.OnState(sim_.state)
    Menu.SetPaused(false)
    View.localPlayerId = localPlayer_.id
    if localPlayer_.node ~= nil and localPlayer_.node.SetVar ~= nil then
        localPlayer_.node:SetVar("IsBot", Variant(false))
    end
end

--- 回到选角/菜单时把场景切回标准 3v3 地图（背景演示演示标准图）
local function ResetToMenuLevel()
    if World.levelKey ~= "team" then
        World.SetLevel("team")
        World.BuildLevel(true)
    end
    if sim_ ~= nil then
        sim_.mode = "team"
        sim_.matchCfg = Settings.Match
    end
end

function Standalone.Restart()
    if sim_.state ~= Sim.STATE.GameOver then return end
    paused_ = false
    bgPaused_ = false
    ApplyScenePaused(false)
    View.StopIntro()
    -- 离开对局时恢复玩家所选难度（教学局以简单 AI 结束后背景演示/下一局回到原难度）
    Bot.SetDifficulty(difficulty_)
    sim_:ResetMatch()
    ResetToMenuLevel()
    RestoreLocalSeat()
    Telemetry.Log("restart", { mode = "solo", difficulty = difficulty_ })
    Hud.OnMatchReset()
    Hud.SetRecord(nil)
    Menu.RefreshCoins()
    Menu.SetState(sim_.state)
    Sfx.OnState(sim_.state)
    Menu.SetPaused(false)
    -- 回到选角页后恢复背景 AI 演示对局
    Standalone.StartAttract()
end

--- 返回选角（暂停中或结算后都可调用；不解散 6 个席位）
function Standalone.BackToSelect()
    if sim_.state == Sim.STATE.Selecting then return end
    paused_ = false
    bgPaused_ = false
    ApplyScenePaused(false)
    View.StopIntro()
    Bot.SetDifficulty(difficulty_)
    sim_:ResetMatch()
    ResetToMenuLevel()
    RestoreLocalSeat()
    Telemetry.Log("back_to_select", { mode = "solo" })
    Hud.OnMatchReset()
    Hud.SetRecord(nil)
    Menu.RefreshCoins()
    Menu.SetState(sim_.state)
    Sfx.OnState(sim_.state)
    Menu.SetPaused(false)
    -- 回到选角页后恢复背景 AI 演示对局
    Standalone.StartAttract()
end

--- 暂停/继续：冻结模拟与输入，不丢局；只在倒计时/对局中生效
---@param paused boolean
function Standalone.SetPaused(paused)
    local want = paused == true
    if want and sim_.state ~= Sim.STATE.Countdown and sim_.state ~= Sim.STATE.Playing then
        want = false
    end
    if not want then bgPaused_ = false end
    if paused_ == want then
        Menu.SetPaused(paused_)
        return
    end
    paused_ = want
    if paused_ then Sfx.Play("ui_open") else Sfx.Play("ui_back") end
    ApplyScenePaused(paused_)
    Menu.SetPaused(paused_)
    if paused_ then
        Input.SetVisible(false)
    end
end

---@return boolean
function Standalone.IsPaused()
    return paused_
end

--- 是否因切后台而自动暂停（供 UI/验证读取）
---@return boolean
function Standalone.IsBackgroundPaused()
    return bgPaused_
end

--- 应用生命周期事件（切后台/锁屏/回到前台）：由引擎 App* 事件驱动，也可由验证脚本直接调用
---@param eventName string
function Standalone.HandleLifecycle(eventName)
    if sim_ == nil then return end
    if eventName == "AppWillEnterBackground" or eventName == "AppDidEnterBackground" then
        local active = sim_.state == Sim.STATE.Countdown or sim_.state == Sim.STATE.Playing
        if active and not paused_ then
            bgPaused_ = true
            Standalone.SetPaused(true)
            Telemetry.Log("app_background", { mode = "solo", paused = true, state = sim_.state })
        else
            Telemetry.Log("app_background", { mode = "solo", paused = paused_, state = sim_.state })
        end
    elseif eventName == "AppWillEnterForeground" or eventName == "AppDidEnterForeground" then
        -- 回到前台：同步视口/安全区/虚拟控件，避免用后台期间的旧尺寸渲染；
        -- 若因切后台暂停则保持暂停面板（已暂停 + 继续游戏），等玩家主动继续
        local vw, vh = Viewport.Refresh()
        View.Resize(vw, vh)
        Menu.SyncViewport()
        Input.SyncViewport()
        -- 清掉可能残留的本地输入，防止恢复首帧沿用旧按键/摇杆状态
        if localPlayer_ ~= nil and localPlayer_.input ~= nil then
            local inp = localPlayer_.input
            inp.moveX, inp.jumpHeld, inp.chargeHeld = 0, false, false
        end
        Telemetry.Log("app_foreground", { mode = "solo", paused = paused_, state = sim_.state })
    end
end

--- 切换单机 AI 难度（Settings.Difficulty.Easy/Normal/Hard）
---@param level integer
function Standalone.SetDifficulty(level)
    if Settings.Difficulties[level] == nil then level = Settings.Difficulty.Normal end
    difficulty_ = level
    Bot.SetDifficulty(level)
    Hud.SetDifficulty(level)
    Telemetry.Log("difficulty", { mode = "solo", level = level })
end

---@return integer
function Standalone.GetDifficulty()
    return difficulty_
end

--- 按当前本地段位 + 云端活跃度信号解析排位路由决策（纯逻辑，不联网）
---@return table decision
function Standalone.ResolveRankDecision()
    local rank = Profile.GetRanked()
    decision_ = Policy.Decide({
        tierId = rank and rank.tierId or nil,
        points = rank and rank.points or nil,
        onlineHumans = 0, -- 单机构建没有联机连接，拿不到实时在线人数
        seasonTotal = seasonTotal_,
    })
    return decision_
end

--- 最近一次排位路由决策（供验证 / UI 读取）
---@return table|nil
function Standalone.GetRankDecision()
    return decision_
end

--- 切换选角页的对战模式（单机入口只切 UI 说明，不实际联网）
---@return boolean 单机循环是否在运行（供验证/切换逻辑读取）
function Standalone.IsRunning()
    return running_
end

---@param mode string "solo"|"duel"|"brawl"|"online"
function Standalone.SetMode(mode)
    mode_ = (mode == "online") and "online"
        or (mode == "duel" and "duel")
        or (mode == "brawl" and "brawl")
        or (mode == "ranked" and "ranked")
        or "solo"
    if sim_ ~= nil and mode_ ~= "online" then
        sim_.mode = (mode_ == "duel") and "duel" or (mode_ == "brawl") and "brawl" or "team"
        sim_.matchCfg = (sim_.mode == "duel") and Settings.Duel
            or (sim_.mode == "brawl") and Settings.Brawl or Settings.Match
    end
    if mode_ == "ranked" then Standalone.ResolveRankDecision() end
    Telemetry.Log("mode_select", { mode = "solo", selected = mode_ })
end

---@return string
function Standalone.GetMode()
    return mode_
end

--- 调试用：强制结算（自动化验证 / 快速看结算面板）
---@param winner integer
function Standalone.ForceEnd(winner)
    if sim_ == nil then return end
    paused_ = false
    bgPaused_ = false
    ApplyScenePaused(false)
    Menu.SetPaused(false)
    EndAttractIfAny()
    RestoreLocalSeat()
    View.StopIntro()
    sim_:EndGame(winner or Settings.Camp.Blue, 1)
    Menu.SetState(sim_.state)
    Sfx.OnState(sim_.state)
end

-- ============================================================================
-- 主循环
-- ============================================================================

--- 调试/自动化验证用的只读访问器
---@return table|nil
function Standalone.GetSim()
    return sim_
end

---@return table|nil
function Standalone.GetLocalPlayer()
    return localPlayer_
end

---@return NVGContextWrapper|nil
function Standalone.GetNvg()
    return nvg_
end

--- 当前是否处于选角页背景演示对局（供验证/UI 读取）
---@return boolean
function Standalone.IsAttractActive()
    return sim_ ~= nil and sim_.attract == true and sim_.state == Sim.STATE.Selecting
end

-- 广告看门狗（scripts/ads/Ads.lua）：模块缺失或未启用时忽略，不影响主流程
local adsOk_, AdsModule_ = pcall(function() return require("ads.Ads") end)

---@param dt number
function Standalone.Update(dt)
    if not running_ then return end
    dt = Util.ClampDt(dt)
    if adsOk_ and type(AdsModule_) == "table" and type(AdsModule_.Update) == "function" then
        pcall(AdsModule_.Update, dt)
    end
    -- 基准像素视口（高 DPR 按 scale 换算）；视口变化时同步安全区与虚拟控件
    local vw, vh = Viewport.Refresh()
    View.Resize(vw, vh)
    Menu.SyncViewport()
    Menu.Update(dt)
    Input.SyncViewport()

    -- 暂停：P / Esc 切换；暂停期间冻结模拟与输入，只保留 UI 交互
    if (sim_.state == Sim.STATE.Countdown or sim_.state == Sim.STATE.Playing)
        and (input:GetKeyPress(KEY_ESCAPE) or input:GetKeyPress(KEY_P)) then
        Standalone.SetPaused(not paused_)
    end
    if paused_ and sim_.state ~= Sim.STATE.Countdown and sim_.state ~= Sim.STATE.Playing then
        Standalone.SetPaused(false)
    end
    if paused_ then
        Input.SetVisible(false)
        Hud.Update(dt)  -- 只推进横幅/闪烁时间；不推进 sim
        if Standalone.onTick ~= nil then
            Standalone.onTick(dt)
        end
        return
    end

    -- 选角页背景演示：延迟片刻后启动 AI 3v3 演示对局（持续游玩）
    if attractPending_ then
        if sim_.state == Sim.STATE.Selecting then
            attractDelay_ = attractDelay_ + dt
            if attractDelay_ >= ATTRACT_START_DELAY then
                attractPending_ = false
                attractDelay_ = 0
                if not sim_.attract then
                    View.localPlayerId = 0
                    if localPlayer_ ~= nil and localPlayer_.node ~= nil
                        and localPlayer_.node.SetVar ~= nil then
                        localPlayer_.node:SetVar("IsBot", Variant(true))
                    end
                    sim_:StartAttract()
                end
            end
        else
            attractPending_ = false
            attractDelay_ = 0
        end
    end
    if sim_.attract and sim_.state ~= Sim.STATE.Selecting then
        -- 安全兜底：演示标记只应存在于选角态
        sim_.attract = false
        sim_.attractTimer = 0
        sim_.attractBots = {}
    end
    local attracting = sim_.attract == true and sim_.state == Sim.STATE.Selecting

    -- 只在真正能操作角色（对局中）时显示虚拟摇杆和按钮；背景演示由 AI 驱动不显示
    Input.SetVisible(sim_.state == Sim.STATE.Playing and not attracting)

    -- 本地输入（背景演示局本地席位也由 AI 接管，不读本地输入）
    if not attracting and localPlayer_ ~= nil then
        local pp = localPlayer_.node.position2D
        Sfx.SetListener(pp.x, pp.y)
        local inp = Input.Read(View, pp.x, pp.y)
        localPlayer_.input.moveX = inp.moveX
        localPlayer_.input.jumpHeld = inp.jumpHeld
        localPlayer_.input.chargeHeld = inp.chargeHeld
        localPlayer_.input.aimX = inp.aimX
        localPlayer_.input.aimY = inp.aimY
    end

    -- 结算后按 R 快速重开
    if not attracting and sim_.state == Sim.STATE.GameOver and input:GetKeyPress(KEY_R) then
        Standalone.Restart()
    end

    -- 背景演示故意放慢节奏（0.65x），避免选角页背后乱成一团、看起来像加速
    sim_:Update(attracting and dt * 0.65 or dt)

    -- 表现事件（背景演示只做画面/音效表现，不记战绩、不发金币、不写遥测）
    for _, ev in ipairs(sim_:DrainEvents()) do
        if not attracting then
            if ev.event == "Score" then
                Telemetry.Log("score", {
                    mode = "solo", camp = ev.camp, delta = ev.delta,
                    blue = sim_.blueScore, red = sim_.redScore,
                })
            elseif ev.event == "GameOver" then
                Telemetry.Log("game_over", {
                    mode = "solo", winner = ev.winner, reason = ev.reason,
                    blue = sim_.blueScore, red = sim_.redScore, elapsed = sim_.elapsed,
                })
            end
        end
        View.OnEvent(ev)
        Hud.OnEvent(ev)
        Sfx.OnEvent(ev)
        if ev.event == "GameOver" and not attracting then
            if localPlayer_ ~= nil and localPlayer_.stats ~= nil then
                local won = ev.winner == localPlayer_.camp
                local rec = Profile.RecordMatch({
                    won = won,
                    deposited = localPlayer_.stats.deposited or 0,
                    stolen = localPlayer_.stats.stolen or 0,
                    hits = localPlayer_.stats.hits or 0,
                    charId = localPlayer_.charId,
                    mode = recordMode_,
                })
                Hud.SetRecord(rec)
                Menu.RefreshCoins()
                -- 排位积分 / 生涯整包上云（失败静默，本地存档照常保留）
                -- 回落单机的人机局不计排位分：不推 clientCloud，避免本地分数被写上天梯榜
                if not (mode_ == "ranked" and recordMode_ == "solo") then
                    pcall(function()
                        require("core.CloudRank").Push()
                    end)
                end
                Telemetry.Log("reward", {
                    mode = "solo", coins = rec.coinsEarned, total = rec.coins,
                    diamonds = rec.diamondsEarned, totalDiamonds = rec.diamonds,
                })
            end
            Menu.SetState(sim_.state)
            Sfx.OnState(sim_.state)
        end
    end

    -- 相机跟随：入场演出跟随当前入场角色（加速紧跟）；背景演示跟持帽最多者；正式对局跟本地玩家
    local followX, followSpeed = nil, nil
    if View.IsIntroActive() then
        followX = View.GetIntroFocusX()
        followSpeed = 140
    elseif attracting then
        local focus = PickAttractFocus()
        if focus ~= nil then followX = focus.node.position2D.x end
    elseif localPlayer_ ~= nil then
        followX = localPlayer_.node.position2D.x
    end
    if followX ~= nil then
        View.FollowCamera(followX, dt, followSpeed)
    end
    View.Update(dt)
    Hud.Update(dt)

    -- 调试/自动化验证用的 tick 钩子（不要在别处再 SubscribeToEvent("Update")：
    -- 全局事件只保留一个处理器，会把这里的 Update 顶掉）
    if Standalone.onTick ~= nil then
        Standalone.onTick(dt)
    end
end

function Standalone.Render()
    if not running_ or nvg_ == nil then return end
    -- 物理步进后才更新玩家节点位置，而 LockHats 在 Sim:Update（物理步进前）里锁的是上一拍位置；
    -- 渲染前按最新玩家位置重锁背帽，帽子与角色头顶同帧对齐，不再慢一拍像跟在身后。
    for _, p in pairs(Entities.Players) do
        if p.node ~= nil and #(p.wornHats or {}) > 0 then
            Entities.LockHats(p)
        end
    end
    local w, h, scale = Viewport.Refresh()
    local ents = View.Collect()

    -- 整帧按窗口的逻辑分辨率直接绘制（nvgBeginFrame 的 scale 输出到物理像素）：
    -- 背景/地形/角色/特效/浮字/引导都是高分辨率平滑缩放，不再经过低分辨率像素化纹理
    View.Resize(w, h)
    nvgBeginFrame(nvg_, w, h, scale)

    View.Draw(ents)
    -- 本地玩家的抛物线预览（背景演示时不画）
    if localPlayer_ ~= nil and localPlayer_.node ~= nil
        and not (sim_.attract and sim_.state == Sim.STATE.Selecting) then
        View.DrawTrajectory(localPlayer_.node)
    end

    -- 选角/主界面隐藏对局 HUD，保持背景演示画面干净
    if sim_.state ~= Sim.STATE.Selecting then
        Hud.Draw(nvg_, w, h)
    end
    Input.Draw(nvg_, w, h)

    nvgEndFrame(nvg_)
end

return Standalone
