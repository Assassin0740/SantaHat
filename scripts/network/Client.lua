-- ============================================================================
-- Client.lua — 联网客户端：渲染 + 输入
-- 不跑物理、不做规则判定。所有状态来自服务器同步的节点位置与 Vars。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Util = require("core.Util")
local Viewport = require("core.Viewport")
local Telemetry = require("core.Telemetry")
local Profile = require("core.Profile")
local World = require("core.World")
local View = require("game.View")
local Input = require("core.Input")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")
local Sfx = require("core.Sfx")
local Shared = require("network.Shared")
local Policy = require("config.Matchmaking")
local PlayerSessions = require("urhox-libs/Network/PlayerSessions")

local Client = {}

---@type Scene
local scene_ = nil
---@type NVGContextWrapper|nil
local nvg_ = nil
local myPlayerId_ = 0
local myCamp_ = 0
local matchNode_ = nil
local lastState_ = -1
local clientMode_ = "online"
local active_ = false
local runId_ = 0   -- 每次 Start 递增；旧订阅闭包凭 runId 判断自己是否已失效
local everConnected_ = false
local offlineTime_ = 0
local offlineShown_ = false
local offlineReason_ = nil
local connectTime_ = 0
local OFFLINE_POPUP_AFTER = 8.0
local CONNECT_POPUP_AFTER = 8.0

-- 匹配队列 / 再来一局自动重排 / 结算发奖状态
local lastChar_ = "lazi"
local pendingRequeue_ = false
local dedicatedFriend_ = false
local friendAutoJoinTimer_ = 0
local returningToLobby_ = false
Client.friendRoomDedicated = false

-- 平台大厅写入的本地进入标记（与大厅入口共用文件名；读取一次即清回 none，服务端跳过）
local LAUNCH_FLAG_FILE = "snowhat_launch_flag.txt"
local function ClearLaunchFlag()
    if IsServerMode and IsServerMode() then return end
    local f = File(LAUNCH_FLAG_FILE, FILE_WRITE)
    if f == nil or not f:IsOpen() then return end
    f:WriteString("none")
    f:Close()
end

local function ConsumeLaunchFlag()
    if IsServerMode and IsServerMode() then return "none" end
    local value = "none"
    pcall(function()
        if fileSystem == nil or not fileSystem:FileExists(LAUNCH_FLAG_FILE) then return end
        local f = File(LAUNCH_FLAG_FILE, FILE_READ)
        if f == nil or not f:IsOpen() then return end
        local text = f:ReadString()
        f:Close()
        if text == "public" or text == "friend_server" then value = text end
    end)
    ClearLaunchFlag()
    return value
end
local clientQueued_ = false
local gameOverPending_ = false
local recordDone_ = false
local matchWinner_ = 0
local recordWait_ = 0
---@type table|nil 最近一次服务器推送的匹配队列状态（供验证读取）
Client.matchStatus = nil
---@type table|nil 最近一次服务器推送的好友房状态（供 UI/验证读取）
Client.friendRoom = nil
---@type table|nil 最近一次服务器推送的可加入房间列表（供 UI/验证读取）
Client.friendRoomList = nil
---@type string|nil 最近一次好友房操作错误文案（供 UI/验证读取）
Client.friendRoomError = nil

---@type table|nil 最近一次排位路由决策（config/Matchmaking.Policy.Decide，供验证读取）
local clientDecision_ = nil

-- playerId -> 外观 { tierId, frameId, skinId }（联机同步的纯表现数据；规则判定不读这张表）
local appearances_ = {}

-- ============================================================================
-- VariantMap 容错读取（既兼容 VariantMap，也兼容普通 table）
-- ============================================================================

--- VariantMap 读出来的数字可能是 Double（1.0），拼节点名 / 做下标前必须取整，
--- 否则 tostring(1.0) == "1.0"，匹配不上 "Player1" 这样的节点名。
---@param v number
---@return integer
local function toInt(v)
    return math.floor(v + 0.5)
end

---@param map VariantMap|table|nil
---@param key string
---@param default number
---@return number
local function MapNum(map, key, default)
    if map == nil then return default end
    local v = map[key]
    if type(v) == "number" then return v end
    return Util.VariantNum(v, default)
end

---@param map VariantMap|table|nil
---@param key string
---@param default string
---@return string
local function MapStr(map, key, default)
    if map == nil then return default end
    local v = map[key]
    if type(v) == "string" then return v end
    return Util.VariantStr(v, default)
end

-- ============================================================================
-- 启动
-- ============================================================================

function Client.Start()
    nvg_ = nvgCreate(1)
    if nvg_ == nil then
        print("[Client] 无法创建 NanoVG 上下文")
        return
    end
    -- 局内文字统一用像素字体（与菜单/HUD 一致）；加载失败回退 MiSans
    if not Util.CreateFont(nvg_, "sans", "Fonts/FusionPixel12.ttf") then
        Util.CreateFont(nvg_, "sans", "Fonts/NanoPyongHanHei-Regular.ttf")
    end

    -- 客户端不建物理：只拿静态几何用于渲染
    scene_ = World.Create(false)

    View.Init(nvg_, scene_)
    Sfx.Init(scene_)

    local prof = Profile.Get()
    Sfx.SetVolume(prof.volume / 100)
    -- 按存档设置应用静音/音乐开关（默认开声开音乐）
    Sfx.SetMuted(prof.muted == true)
    Sfx.SetMusicEnabled(prof.musicOn == true)
    Sfx.SetLocalPlayer(0)
    Sfx.SetLocalCamp(0)
    Sfx.SetListener(nil, nil)
    active_ = true
    runId_ = runId_ + 1
    local myRun = runId_
    local function alive() return active_ and runId_ == myRun end
    myPlayerId_ = 0
    myCamp_ = 0
    matchNode_ = nil
    lastState_ = -1
    everConnected_ = false
    offlineTime_ = 0
    offlineShown_ = false
    offlineReason_ = nil
    connectTime_ = 0
    pendingRequeue_ = false
    clientQueued_ = false
    gameOverPending_ = false
    recordDone_ = false
    matchWinner_ = 0
    recordWait_ = 0
    Client.matchStatus = nil
    Client.friendRoom = nil
    Client.friendRoomList = nil
    Client.friendRoomError = nil
    Client.friendRoomDedicated = false
    dedicatedFriend_ = false
    friendAutoJoinTimer_ = 0
    returningToLobby_ = false
    local launchKind = "none"
    pcall(function() launchKind = ConsumeLaunchFlag() end)
    dedicatedFriend_ = (launchKind == "friend_server")
    appearances_ = {}

    Hud.Init(nil, nil, nil, nil)
    Menu.Init(function(charId, immediate)
        Client.StartMatch(charId, immediate)
    end, function()
        -- 再来一局：服务器重置回选角后自动带原角色重新入队
        Client.RequestRestart(true)
    end, nil, nil, {
        mode = "online",
        initialVolume = prof.volume,
        initialMuted = prof.muted == true,
        initialMusicOn = prof.musicOn == true,
        showHelp = not prof.tutorialSeen,
        onMatchCancel = function()
            Client.CancelMatch()
        end,
        onQuitToSelect = function()
            -- 联机“换角色”：请求服务器回到选角（不自动重排）
            Client.RequestRestart(false)
        end,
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
        onLocalMode = function(mode)
            Client.SwitchToLocal(mode)
        end,
        onFriendRoom = {
            create = function(mode, bots) Client.RoomCreate(mode, bots) end,
            join   = function(code) Client.RoomJoin(code) end,
            leave  = function() Client.RoomLeave() end,
            config = function(mode, bots) Client.RoomConfig(mode, bots) end,
            start  = function(charId) Client.RoomStart(charId) end,
            list   = function() Client.RoomList() end,
            returnLobby = function() Client.ReturnToLobby() end,
        },
    })
    if dedicatedFriend_ then
        Menu.OpenFriendRoomDedicated()
        Client.TryAutoJoinFriend()
    end
    Input.Init()
    Sfx.OnState(0)

    Shared.RegisterClientEvents()
    SubscribeToEvent(Shared.EVENTS.ASSIGN_PLAYER, function(t, d) if alive() then Client.HandleAssignPlayer(t, d) end end)
    SubscribeToEvent(Shared.EVENTS.FX, function(t, d) if alive() then Client.HandleFx(t, d) end end)
    SubscribeToEvent(Shared.EVENTS.MATCH_EVENT, function(t, d) if alive() then Client.HandleMatchEvent(t, d) end end)
    SubscribeToEvent(Shared.EVENTS.APPEARANCE_SYNC, function(t, d) if alive() then Client.HandleAppearanceSync(t, d) end end)

    PlayerSessions.Client.Setup({
        scene = scene_,
        onApplySnapshot = function(data)
            if not alive() then return end
            myPlayerId_ = toInt(MapNum(data, "PlayerId", 0))
            myCamp_ = toInt(MapNum(data, "Camp", 0))
            View.localPlayerId = myPlayerId_
            Hud.SetViewer(myPlayerId_, myCamp_)
            Sfx.SetLocalPlayer(myPlayerId_)
            Sfx.SetLocalCamp(myCamp_)
            print(string.format("[Client] 已激活：playerId=%d camp=%d", myPlayerId_, myCamp_))
        end,
        onFreshStart = function(data)
            if not alive() then return end
            myPlayerId_ = toInt(MapNum(data, "PlayerId", 0))
            myCamp_ = toInt(MapNum(data, "Camp", 0))
            View.localPlayerId = myPlayerId_
            Hud.SetViewer(myPlayerId_, myCamp_)
            Sfx.SetLocalPlayer(myPlayerId_)
            Sfx.SetLocalCamp(myCamp_)
            print(string.format("[Client] 首次进入：playerId=%d camp=%d", myPlayerId_, myCamp_))
        end,
    })

    SubscribeToEvent("Update", function(_, eventData)
        if alive() then Client.Update(eventData["TimeStep"]:GetFloat()) end
    end)
    SubscribeToEvent(nvg_, "NanoVGRender", function()
        if alive() then Client.Render() end
    end)
    -- 切后台/回前台：停止上报残留输入；回前台同步视口与输入（断线由现有重连/超时提示接管）
    for _, ev in ipairs({ "AppWillEnterBackground", "AppDidEnterBackground",
        "AppWillEnterForeground", "AppDidEnterForeground" }) do
        SubscribeToEvent(ev, function()
            if alive() then Client.HandleLifecycle(ev) end
        end)
    end

    print("[Client] 圣诞帽大作战客户端已启动")
    Telemetry.Log("boot", { mode = "client" })
end

--- 应用生命周期事件（切后台/锁屏/回到前台）
---@param eventName string
function Client.HandleLifecycle(eventName)
    if not active_ then return end
    if eventName == "AppWillEnterBackground" or eventName == "AppDidEnterBackground" then
        local conn = network:GetServerConnection()
        if conn ~= nil then
            conn.controls.yaw = 0
            conn.controls.buttons = 0
        end
        Telemetry.Log("app_background", { mode = "client", state = lastState_ })
    elseif eventName == "AppWillEnterForeground" or eventName == "AppDidEnterForeground" then
        local vw, vh = Viewport.Refresh()
        View.Resize(vw, vh)
        Menu.SyncViewport()
        Input.SyncViewport()
        Telemetry.Log("app_foreground", { mode = "client", state = lastState_ })
    end
end

--- 最近一次排位路由决策（供验证 / UI 读取）
---@return table|nil
function Client.GetRankDecision()
    return clientDecision_
end

function Client.Stop()
    active_ = false
    PlayerSessions.Client.Shutdown()
    Input.Shutdown()
    Menu.Shutdown()
    Hud.Shutdown()
    Sfx.Shutdown()
    if nvg_ ~= nil then
        nvgDelete(nvg_)
        nvg_ = nil
    end
end

--- 联机客户端里点「模式」切到本地模式（人机/单挑/乱斗）：
--- 停掉联网客户端渲染，切到本地权威 Sim（Standalone）并直接选中该模式；
--- 乱斗 AI 与大地图全部走单机同一套逻辑，预览/联机端也能直接玩到。
---@param mode string "solo"|"duel"|"brawl"
function Client.SwitchToLocal(mode)
    if not active_ then return end
    local Standalone = require("network.Standalone")
    Client.Stop()
    Standalone.Start(mode, true)
end

-- ============================================================================
-- 与服务器交互
-- ============================================================================

---@param charId string
---@param immediate? boolean 为 true 时跳过匹配队列直接开局（自动化验证/内部使用）
function Client.StartMatch(charId, immediate)
    local conn = network:GetServerConnection()
    if conn == nil then
        Telemetry.Log("net_error", { mode = "client", reason = "no_connection_on_start" })
        return
    end
    lastChar_ = charId or lastChar_

    local vm = VariantMap()
    vm["CharId"] = Variant(charId)
    vm["Protocol"] = Variant(Shared.PROTOCOL)
    vm["Version"] = Variant(Shared.VERSION)
    vm["Immediate"] = Variant(immediate == true and 1 or 0)
    -- 透传本局模式：服务端只给 "ranked" 局做权威排位结算
    local mode = "online"
    pcall(function() mode = Menu.GetMode() or "online" end)
    clientMode_ = mode
    vm["Mode"] = Variant(mode)

    -- 排位路由策略（config/Matchmaking.lua）：钻石强制联机；人多低端联机；人少回落单机。
    -- 在线人数取服务端最近一次队列广播的 Humans 字段；未知（0）按人少处理。
    local rank = Profile.GetRanked()
    clientDecision_ = Policy.Decide({
        tierId = rank and rank.tierId or nil,
        points = rank and rank.points or nil,
        onlineHumans = Client.matchStatus and Client.matchStatus.humans or 0,
    })

    if mode == "ranked" and clientDecision_.route == "offline" then
        Telemetry.Log("match_request", {
            mode = "client", char = charId, route = "offline",
            reason = clientDecision_.reason, tierId = clientDecision_.tierId,
        })
        -- 人少回落单机：本构建客户端无单机入口，弹离线提示，不发送联机请求
        Menu.HideMatchmaking()
        Menu.ShowOffline(Text.offlineTimeout)
        return
    end

    Telemetry.Log("match_request", {
        mode = "client", char = charId, immediate = immediate == true,
        route = clientDecision_.route, reason = clientDecision_.reason,
    })

    -- 先上报自身外观（段位 id / 头像框 id / 皮肤 id）：纯显示，服务端不据此做任何结算；
    -- 必须先于 START_MATCH 到达，服务端排位路由才能读到上报段位做 hint
    local reportChar = charId or lastChar_
    local reportVm = VariantMap()
    reportVm["TierId"] = Variant((rank and rank.tierId) or Settings.Ranked.Tiers[1].id)
    reportVm["FrameId"] = Variant(Profile.GetEquippedFrame())
    reportVm["SkinId"] = Variant(Profile.GetEquippedSkinId(reportChar))
    conn:SendRemoteEvent(Shared.EVENTS.REPORT_APPEARANCE, true, reportVm)

    conn:SendRemoteEvent(Shared.EVENTS.START_MATCH, true, vm)
end

--- 取消匹配（只在匹配队列中有效）
function Client.CancelMatch()
    local conn = network:GetServerConnection()
    if conn == nil then
        Telemetry.Log("net_error", { mode = "client", reason = "no_connection_on_cancel" })
        return
    end
    Telemetry.Log("match_cancel_request", { mode = "client" })
    local vm = VariantMap()
    vm["Protocol"] = Variant(Shared.PROTOCOL)
    conn:SendRemoteEvent(Shared.EVENTS.CANCEL_MATCH, true, vm)
end

-- ============================================================================
-- 好友房（服务端权威，房号邀请；不进排位）
-- ============================================================================

---@return table|nil
function Client.GetFriendRoom()
    return Client.friendRoom
end

local function RoomVM(fields)
    local vm = VariantMap()
    vm["Protocol"] = Variant(Shared.PROTOCOL)
    for k, v in pairs(fields or {}) do
        vm[k] = Variant(v)
    end
    return vm
end

--- 创建好友房
function Client.RoomCreate(mode, bots)
    local conn = network:GetServerConnection()
    if conn == nil then return end
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_CREATE, true,
        RoomVM({ Mode = mode or "team", Bots = bots or 0 }))
end

--- 凭房号加入好友房
function Client.RoomJoin(code)
    local conn = network:GetServerConnection()
    if conn == nil then return end
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_JOIN, true,
        RoomVM({ Code = tostring(code or "") }))
end

--- 离开好友房
function Client.RoomLeave()
    local conn = network:GetServerConnection()
    if conn == nil then return end
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_LEAVE, true, VariantMap())
end

--- 房主修改模式与 AI 数量
function Client.RoomConfig(mode, bots)
    local conn = network:GetServerConnection()
    if conn == nil then return end
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_CONFIG, true,
        RoomVM({ Mode = mode or "team", Bots = bots or 0 }))
end

--- 房主开局（模式/AI 数以服务端已确认的房间配置为准，避免客户端缓存竞态）
function Client.RoomStart(charId)
    local conn = network:GetServerConnection()
    if conn == nil then return end
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_START, true, RoomVM({
        CharId = charId or Menu.SelectedChar(),
    }))
end

--- 平台专属好友服：自动加入本服唯一准备房（服务端按 Auto=1 处理，无需 4 位房号）
function Client.TryAutoJoinFriend()
    if not dedicatedFriend_ or Client.friendRoom ~= nil or returningToLobby_ then return end
    local conn = network:GetServerConnection()
    if conn == nil then return end
    friendAutoJoinTimer_ = 0
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_JOIN, true, RoomVM({ Auto = 1, Code = "" }))
end

--- 离开游戏服返回平台大厅（官方本地事件 ReturnToLobby，由引擎断开并卸载游戏脚本）
function Client.ReturnToLobby()
    if returningToLobby_ then return end
    returningToLobby_ = true
    pcall(function() ClearLaunchFlag() end)
    local conn = network:GetServerConnection()
    if conn ~= nil then
        pcall(function() conn:SendRemoteEvent(Shared.EVENTS.ROOM_LEAVE, true, VariantMap()) end)
    end
    pcall(function() Menu.HideFriendRoom() end)
    SendEvent("ReturnToLobby", VariantMap())
end

--- 拉取可加入的好友房列表
function Client.RoomList()
    local conn = network:GetServerConnection()
    if conn == nil then return end
    conn:SendRemoteEvent(Shared.EVENTS.ROOM_LIST, true, VariantMap())
end

---@param autoRequeue? boolean 为 true 时在服务器重置回选角后自动带原角色重新入队
function Client.RequestRestart(autoRequeue)
    pendingRequeue_ = (autoRequeue == true)
    local conn = network:GetServerConnection()
    if conn == nil then
        pendingRequeue_ = false
        Telemetry.Log("net_error", { mode = "client", reason = "no_connection_on_restart" })
        return
    end
    Telemetry.Log("restart_request", { mode = "client", requeue = pendingRequeue_ })
    conn:SendRemoteEvent(Shared.EVENTS.REQUEST_RESTART, true, VariantMap())
end

function Client.HandleAssignPlayer(eventType, eventData)
    if not active_ then return end
    myPlayerId_ = toInt(MapNum(eventData, "PlayerId", myPlayerId_))
    myCamp_ = toInt(MapNum(eventData, "Camp", myCamp_))
    View.localPlayerId = myPlayerId_
    Sfx.SetLocalCamp(myCamp_)
    Sfx.SetLocalPlayer(myPlayerId_)
    Hud.SetViewer(myPlayerId_, myCamp_)
end

--- 服务器外观同步：存表并交给表现层绘制（段位徽章 / 头像框 / 皮肤；只影响显示）
function Client.HandleAppearanceSync(eventType, eventData)
    if not active_ then return end
    local playerId = toInt(MapNum(eventData, "PlayerId", 0))
    if playerId == 0 then return end
    appearances_[playerId] = {
        tierId = MapStr(eventData, "TierId", ""),
        frameId = MapStr(eventData, "FrameId", ""),
        skinId = MapStr(eventData, "SkinId", ""),
    }
    View.ApplyAppearance(playerId, appearances_[playerId])
end

function Client.HandleFx(eventType, eventData)
    if not active_ then return end
    local ev = {
        event = MapStr(eventData, "Event", ""),
        x = MapNum(eventData, "X", 0),
        y = MapNum(eventData, "Y", 0),
        camp = MapNum(eventData, "Camp", 0),
        delta = MapNum(eventData, "Delta", 0),
        dropped = MapNum(eventData, "Dropped", 0),
        playerId = MapNum(eventData, "PlayerId", 0),
        targetId = MapNum(eventData, "TargetId", 0),
        winner = MapNum(eventData, "Winner", 0),
        reason = MapNum(eventData, "Reason", 0),
        power = MapNum(eventData, "Power", 0),
        n = MapNum(eventData, "N", 0),
    }
    if ev.event == "Score" then
        Telemetry.Log("score", { mode = "client", camp = ev.camp, delta = ev.delta })
    elseif ev.event == "GameOver" then
        Telemetry.Log("game_over", { mode = "client", winner = ev.winner, reason = ev.reason })
        if not recordDone_ then
            gameOverPending_ = true
            matchWinner_ = ev.winner
            recordWait_ = 0
        end
    end
    View.OnEvent(ev)
    Hud.OnEvent(ev)
    Sfx.OnEvent(ev)
end

--- 客户端关卡几何是 LOCAL 的：好友房切到乱斗大地图时，客户端要按服务器模式自行重建
local function ApplyClientLevel(mode)
    local wantLevel = (mode == "brawl") and "brawl" or "team"
    if World.levelKey ~= wantLevel or #(World.levelNodes or {}) == 0 then
        World.SetLevel(wantLevel)
        World.BuildLevel(false)
    end
end

--- 解析房间列表字符串 "code|mode|bots|count/max;..."
local function ParseRoomList(raw)
    local out = {}
    for item in string.gmatch(raw or "", "([^;]+)") do
        local code, mode, bots, cm = string.match(item, "([^|]+)|([^|]+)|([^|]+)|([^|]+)")
        local count, max = string.match(cm or "", "(%d+)/(%d+)")
        if code ~= nil and mode ~= nil then
            out[#out + 1] = {
                code = code, mode = mode, bots = tonumber(bots) or 0,
                count = tonumber(count) or 0, max = tonumber(max) or 6,
            }
        end
    end
    return out
end

function Client.HandleMatchEvent(eventType, eventData)
    if not active_ or returningToLobby_ then return end
    local name = MapStr(eventData, "Event", "")
    if name == "RoomState" then
        local code = MapStr(eventData, "Code", "")
        Client.friendRoomError = nil
        if code == "" then
            local wasDedicated = Client.friendRoomDedicated or dedicatedFriend_
            Client.friendRoom = nil
            Menu.HideFriendRoom()
            if wasDedicated then Client.ReturnToLobby() end
        else
            local isDed = MapNum(eventData, "Dedicated", 0) == 1
            if isDed then
                Client.friendRoomDedicated = true
                dedicatedFriend_ = true
            end
            Client.friendRoom = {
                code = code,
                mode = MapStr(eventData, "Mode", "team"),
                bots = toInt(MapNum(eventData, "Bots", 0)),
                host = MapStr(eventData, "Host", ""),
                me = MapNum(eventData, "Me", 0) == 1,
                count = toInt(MapNum(eventData, "Count", 0)),
                max = toInt(MapNum(eventData, "Max", 6)),
                status = MapStr(eventData, "Status", "waiting"),
                dedicated = isDed or Client.friendRoomDedicated,
                members = MapStr(eventData, "Members", ""),
            }
            Menu.ShowFriendRoom(Client.friendRoom)
        end
        return
    elseif name == "RoomList" then
        Client.friendRoomList = ParseRoomList(MapStr(eventData, "Rooms", ""))
        Menu.ShowFriendRoomList(Client.friendRoomList)
        return
    elseif name == "RoomError" then
        Client.friendRoomError = MapStr(eventData, "Message", "房间操作失败")
        Menu.ShowFriendRoomError(Client.friendRoomError)
        return
    elseif name == "MatchStart" then
        ApplyClientLevel(MapStr(eventData, "Mode", "team"))
        Menu.HideFriendRoom()
        Telemetry.Log("match_start", { mode = "client" })
        pendingRequeue_ = false
        clientQueued_ = false
        gameOverPending_ = false
        recordDone_ = false
        matchWinner_ = 0
        recordWait_ = 0
        Hud.OnMatchStart()
        Hud.SetRecord(nil)
        Menu.HideMatchmaking()
        Menu.SetState(1)
        Sfx.OnState(1)
    elseif name == "MatchReset" then
        ApplyClientLevel("team")
        Telemetry.Log("match_reset", { mode = "client" })
        gameOverPending_ = false
        recordDone_ = false
        matchWinner_ = 0
        recordWait_ = 0
        Hud.OnMatchReset()
        Hud.SetRecord(nil)
        Menu.HideMatchmaking()
        Menu.SetState(0)
        Sfx.OnState(0)
        Menu.RefreshCoins()
        if Client.friendRoom ~= nil and Client.friendRoom.code ~= "" then
            -- 好友房再来一局：不进公共匹配队列，重新打开房间由房主按原配置开局
            pendingRequeue_ = false
            Client.friendRoom.status = "waiting"
            if Client.friendRoomDedicated then
                Menu.OpenFriendRoomDedicated()
            elseif not Menu.IsFriendRoomVisible() then
                Menu.ToggleFriendRoom()
            end
        elseif pendingRequeue_ then
            pendingRequeue_ = false
            Client.StartMatch(lastChar_ or Settings.CharacterOrder[1], false)
        end
    elseif name == "RankedResult" then
        -- 服务端权威排位结算结果：直接覆盖本地排位字段，客户端不改分
        local snap = Profile.SetRankedFromServer({
            points = MapNum(eventData, "Points", 0),
            wins = MapNum(eventData, "Wins", 0),
            losses = MapNum(eventData, "Losses", 0),
            streak = MapNum(eventData, "Streak", 0),
            season = MapNum(eventData, "Season", 0),
            delta = MapNum(eventData, "Delta", 0),
            tierUp = MapNum(eventData, "TierUp", 0) == 1,
            tierDown = MapNum(eventData, "TierDown", 0) == 1,
        })
        Telemetry.Log("ranked_result", { mode = "client", points = snap.points, delta = snap.delta })
        print(string.format("[Client] 服务端排位结算：%d 分（%+d）", snap.points, snap.delta))
        pcall(function() Menu.RefreshHome() end)
    elseif name == "Matchmaking" then
        local active = MapNum(eventData, "Active", 0) == 1
        local meFlag = MapNum(eventData, "Me", 0) == 1
        local st = {
            active = active,
            waitLeft = MapNum(eventData, "WaitLeft", 0),
            requested = toInt(MapNum(eventData, "Requested", 0)),
            humans = toInt(MapNum(eventData, "Humans", 0)),
            timeout = MapNum(eventData, "Timeout", Settings.Matchmaking.Timeout),
            maxHumans = toInt(MapNum(eventData, "MaxHumans", Settings.Network.MaxPlayers)),
            me = meFlag and 1 or 0,
        }
        Client.matchStatus = st
        if active and meFlag then
            Menu.ShowMatchmaking(st)
            if not clientQueued_ then
                clientQueued_ = true
                Telemetry.Log("matchmaking", { mode = "client", state = "queued", timeout = st.timeout })
            end
        else
            Menu.HideMatchmaking()
            if clientQueued_ then
                clientQueued_ = false
                Telemetry.Log("matchmaking", { mode = "client", state = "idle", requested = st.requested })
            end
        end
    elseif name == "VersionMismatch" then
        Telemetry.Log("net_error", { mode = "client", reason = "version_mismatch" })
        Menu.HideFriendRoom()
        pendingRequeue_ = false
        Hud.SetNotice(nil)
        Menu.HideMatchmaking()
        offlineShown_ = true
        offlineReason_ = "version_mismatch"
        Menu.ShowOffline(MapStr(eventData, "Message", Text.versionMismatchFallback))
    elseif name == "PlayerOffline" then
        Telemetry.Log("player_offline", { mode = "client" })
        Hud.ShowBanner(Text.noticePlayerOffline, 1.8, { 255, 205, 120 })
    elseif name == "PlayerOnline" then
        Telemetry.Log("player_online", { mode = "client" })
        Hud.ShowBanner(Text.noticePlayerOnline, 1.5, { 140, 230, 170 })
    elseif name == "PlayerLeft" then
        Telemetry.Log("player_left", { mode = "client" })
        Hud.ShowBanner(Text.noticePlayerLeft, 1.6, { 255, 190, 130 })
    elseif name == "OfflineFallback" then
        -- 服务端排位策略判定：在线人数不足，回落单机人机（不进联机队列）
        Telemetry.Log("matchmaking_offline", {
            mode = "client", reason = MapStr(eventData, "reason", ""),
        })
        Menu.HideMatchmaking()
        clientQueued_ = false
        Hud.SetNotice(Text.offlineTimeout)
    end
end

-- ============================================================================
-- 主循环
-- ============================================================================

--- 找到本地玩家的节点
---@return Node|nil
local function FindMyNode()
    if myPlayerId_ == 0 or scene_ == nil then return nil end
    local children = scene_:GetChildren(false)
    for i = 1, #children do
        local n = children[i]
        if n.name == "Player" .. tostring(myPlayerId_) then return n end
    end
    return nil
end

--- 联机结算：从服务器同步的 Stats 里取自己的行，写入本地 Profile（战绩 + 金币）
local function TryRecordGameOver(dt)
    if recordDone_ or not gameOverPending_ or matchNode_ == nil then return end
    recordWait_ = recordWait_ + (dt or 0)
    local rows = Hud.ParseStats(Util.VariantStr(matchNode_:GetVar("Stats"), ""))
    if #rows == 0 and recordWait_ < 2.0 then return end
    recordDone_ = true
    gameOverPending_ = false
    local mine = nil
    for _, r in ipairs(rows) do
        if r.id == myPlayerId_ then mine = r; break end
    end
    local rec = Profile.RecordMatch({
        won = matchWinner_ == myCamp_ and myCamp_ ~= 0,
        deposited = mine and (mine.deposited or 0) or 0,
        stolen = mine and (mine.stolen or 0) or 0,
        hits = mine and (mine.hits or 0) or 0,
        charId = (mine and mine.charId) or lastChar_ or Settings.CharacterOrder[1],
        -- 联机排位局：本地不加减排位分，等服务端 RankedResult 覆盖
        mode = (clientMode_ == "ranked") and "online" or clientMode_,
    })
    Hud.SetRecord(rec)
    Menu.RefreshCoins()
    -- 联机局不推本地云同步：排位由服务端权威结算，避免双写覆盖
    Telemetry.Log("reward", { mode = "client", coins = rec.coinsEarned, total = rec.coins })
    print(string.format("[Client] 结算奖励：金币 +%d（当前 %d）胜=%s 入库=%d 抢帽=%d 命中=%d",
        rec.coinsEarned, rec.coins, tostring(rec.won), rec.deposited,
        mine and (mine.stolen or 0) or 0, mine and (mine.hits or 0) or 0))
end

-- 广告看门狗（scripts/ads/Ads.lua）：模块缺失或未启用时忽略，不影响主流程
local adsOk_, AdsModule_ = pcall(function() return require("ads.Ads") end)

---@param dt number
function Client.Update(dt)
    if not active_ then return end
    dt = Util.ClampDt(dt)
    if dedicatedFriend_ and Client.friendRoom == nil and not returningToLobby_ then
        friendAutoJoinTimer_ = friendAutoJoinTimer_ + dt
        if friendAutoJoinTimer_ >= 1.5 then
            Client.TryAutoJoinFriend()
        end
    end
    if adsOk_ and type(AdsModule_) == "table" and type(AdsModule_.Update) == "function" then
        pcall(AdsModule_.Update, dt)
    end
    local vw, vh = Viewport.Refresh()
    View.Resize(vw, vh)
    Menu.SyncViewport()
    Input.SyncViewport()

    local conn = network:GetServerConnection()
    local myNode = FindMyNode()

    -- 连接状态：断线先提示等待重连，超时后弹出退出面板；首次连接超时同样给明确提示
    if conn ~= nil then
        if not everConnected_ then
            Telemetry.Log("net_connected", { mode = "client" })
        end
        everConnected_ = true
        connectTime_ = 0
        local reconnected = false
        if offlineTime_ > 0 then
            Telemetry.Log("net_reconnect", { mode = "client", waited = offlineTime_ })
            offlineTime_ = 0
            reconnected = true
            Hud.SetNotice(nil)
        end
        -- 版本不一致面板不能被「已连接」自动关掉，其他网络原因恢复后关闭
        if offlineShown_ and offlineReason_ ~= "version_mismatch" then
            offlineShown_ = false
            offlineReason_ = nil
            Menu.HideOffline()
            reconnected = true
        end
        if reconnected then Hud.SetNotice(nil) end
    elseif not everConnected_ then
        if not offlineShown_ then
            connectTime_ = connectTime_ + dt
            if connectTime_ >= CONNECT_POPUP_AFTER then
                offlineShown_ = true
                offlineReason_ = "connect_timeout"
                pendingRequeue_ = false
                clientQueued_ = false
                Menu.HideMatchmaking()
                Menu.ShowOffline(Text.connectTimeout)
                Telemetry.Log("net_error", { mode = "client", reason = "connect_timeout" })
            end
        end
    elseif not offlineShown_ then
        offlineTime_ = offlineTime_ + dt
        if offlineTime_ >= OFFLINE_POPUP_AFTER then
            offlineShown_ = true
            offlineReason_ = "offline_timeout"
            pendingRequeue_ = false
            clientQueued_ = false
            Hud.SetNotice(nil)
            Menu.HideMatchmaking()
            Menu.ShowOffline(Text.offlineTimeout)
            Telemetry.Log("net_error", { mode = "client", reason = "offline_timeout" })
        else
            Hud.SetNotice(string.format(Text.reconnectingFormat, offlineTime_))
        end
    end

    -- 上报输入
    if conn ~= nil then
        local px, py = 0, 0
        if myNode ~= nil then
            px, py = myNode.position2D.x, myNode.position2D.y
        end
        local inp = Input.Read(View, px, py)
        conn.controls.yaw = inp.moveX
        local buttons = 0
        if inp.jumpHeld then buttons = buttons + Shared.CTRL.JUMP end
        if inp.chargeHeld then buttons = buttons + Shared.CTRL.CHARGE end
        conn.controls.buttons = buttons
        conn.controls.pitch = math.atan2(inp.aimY, inp.aimX)
    end

    -- 结算后按 R 快速重开（联机自动带原角色重新入队）
    if lastState_ == 3 and input:GetKeyPress(KEY_R) then
        Client.RequestRestart(true)
    end

    -- 相机跟随自己（同时把听者位置同步给音效距离衰减）
    if myNode ~= nil then
        View.FollowCamera(myNode.position2D.x, dt)
        Sfx.SetListener(myNode.position2D.x, myNode.position2D.y)
    else
        Sfx.SetListener(nil, nil)
    end

    -- 菜单状态跟随服务器对局状态
    if matchNode_ ~= nil then
        local st = Util.VariantNum(matchNode_:GetVar("State"), -1)
        if st >= 0 and st ~= lastState_ then
            lastState_ = st
            Menu.SetState(st)
            Sfx.OnState(st)
            if st == 3 and not recordDone_ and not gameOverPending_ then
                -- 兜底：GameOver 表现事件还没到/丢了，用节点里的 Winner 记录
                gameOverPending_ = true
                matchWinner_ = toInt(Util.VariantNum(matchNode_:GetVar("Winner"), 0))
                recordWait_ = 0
            end
        end
    end
    if lastState_ == 3 then
        TryRecordGameOver(dt)
    end

    View.Update(dt)
    Hud.Update(dt)

    -- 调试/自动化验证用的 tick 钩子（不要在别处再 SubscribeToEvent("Update")：
    -- 全局事件只保留一个处理器，会把这里的 Update 顶掉）
    if Client.onTick ~= nil then
        Client.onTick(dt)
    end
end

function Client.Render()
    if not active_ or nvg_ == nil then return end
    local w, h, scale = Viewport.Refresh()
    local ents = View.Collect()

    -- 整帧按窗口逻辑分辨率直接绘制（scale 输出到物理像素），世界为高分辨率平滑缩放
    View.Resize(w, h)
    nvgBeginFrame(nvg_, w, h, scale)

    -- 对局状态节点可能晚于首帧同步到，用它驱动 HUD
    if ents.match ~= nil and matchNode_ ~= ents.match then
        matchNode_ = ents.match
        Hud.SetMatchNode(matchNode_)
    end

    View.Draw(ents)
    local myNode = FindMyNode()
    if myNode ~= nil then
        View.DrawTrajectory(myNode)
    end
    Hud.SetLocalNode(myNode)

    Hud.Draw(nvg_, w, h)
    Input.Draw(nvg_, w, h)
    nvgEndFrame(nvg_)
end

return Client
