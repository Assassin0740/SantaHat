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
local PixelCamera = require("game.PixelCamera")
local Input = require("core.Input")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")
local Sfx = require("core.Sfx")
local Shared = require("network.Shared")
local PlayerSessions = require("urhox-libs.Network.PlayerSessions")

local Client = {}

---@type Scene
local scene_ = nil
---@type NVGContextWrapper|nil
local nvg_ = nil
local myPlayerId_ = 0
local myCamp_ = 0
local matchNode_ = nil
local lastState_ = -1
local everConnected_ = false
local offlineTime_ = 0
local offlineShown_ = false
local offlineReason_ = nil
local connectTime_ = 0
local OFFLINE_POPUP_AFTER = 8.0
local CONNECT_POPUP_AFTER = 8.0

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
    Util.CreateFont(nvg_, "sans", "Fonts/MiSans-Regular.ttf")

    -- 客户端不建物理：只拿静态几何用于渲染
    scene_ = World.Create(false)

    View.Init(nvg_, scene_)
    Sfx.Init(scene_)

    local prof = Profile.Get()
    Sfx.SetVolume(prof.volume / 100)
    Sfx.SetMuted(prof.muted)
    everConnected_ = false
    offlineTime_ = 0
    offlineShown_ = false
    offlineReason_ = nil
    connectTime_ = 0

    Hud.Init(nil, nil, nil, nil)
    Menu.Init(function(charId)
        Client.StartMatch(charId)
    end, function()
        Client.RequestRestart()
    end, nil, nil, {
        initialVolume = prof.volume,
        initialMuted = prof.muted,
        showHelp = not prof.tutorialSeen,
        onVolume = function(v)
            Sfx.SetVolume(v / 100)
            Profile.SetVolume(v)
        end,
        onToggleMute = function(muted)
            Sfx.SetMuted(muted)
            Profile.SetMuted(muted)
        end,
        onHelpClosed = function()
            Profile.SetTutorialSeen(true)
        end,
    })
    Input.Init()

    Shared.RegisterClientEvents()
    SubscribeToEvent(Shared.EVENTS.ASSIGN_PLAYER, Client.HandleAssignPlayer)
    SubscribeToEvent(Shared.EVENTS.FX, Client.HandleFx)
    SubscribeToEvent(Shared.EVENTS.MATCH_EVENT, Client.HandleMatchEvent)

    PlayerSessions.Client.Setup({
        scene = scene_,
        onApplySnapshot = function(data)
            myPlayerId_ = toInt(MapNum(data, "PlayerId", 0))
            myCamp_ = toInt(MapNum(data, "Camp", 0))
            View.localPlayerId = myPlayerId_
            print(string.format("[Client] 已激活：playerId=%d camp=%d", myPlayerId_, myCamp_))
        end,
        onFreshStart = function(data)
            myPlayerId_ = toInt(MapNum(data, "PlayerId", 0))
            myCamp_ = toInt(MapNum(data, "Camp", 0))
            View.localPlayerId = myPlayerId_
            print(string.format("[Client] 首次进入：playerId=%d camp=%d", myPlayerId_, myCamp_))
        end,
    })

    SubscribeToEvent("Update", function(_, eventData)
        Client.Update(eventData["TimeStep"]:GetFloat())
    end)
    SubscribeToEvent(nvg_, "NanoVGRender", function()
        Client.Render()
    end)
    -- 切后台/回前台：停止上报残留输入；回前台同步视口与输入（断线由现有重连/超时提示接管）
    for _, ev in ipairs({ "AppWillEnterBackground", "AppDidEnterBackground",
        "AppWillEnterForeground", "AppDidEnterForeground" }) do
        SubscribeToEvent(ev, function()
            Client.HandleLifecycle(ev)
        end)
    end

    print("[Client] 雪帽大作战客户端已启动")
    Telemetry.Log("boot", { mode = "client" })
end

--- 应用生命周期事件（切后台/锁屏/回到前台）
---@param eventName string
function Client.HandleLifecycle(eventName)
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

function Client.Stop()
    PlayerSessions.Client.Shutdown()
    Input.Shutdown()
    Menu.Shutdown()
    Hud.Shutdown()
    Sfx.Shutdown()
    if nvg_ ~= nil then
        PixelCamera.Destroy()
        nvgDelete(nvg_)
        nvg_ = nil
    end
end

-- ============================================================================
-- 与服务器交互
-- ============================================================================

---@param charId string
function Client.StartMatch(charId)
    local conn = network:GetServerConnection()
    if conn == nil then
        Telemetry.Log("net_error", { mode = "client", reason = "no_connection_on_start" })
        return
    end
    Telemetry.Log("match_request", { mode = "client", char = charId })
    local vm = VariantMap()
    vm["CharId"] = Variant(charId)
    vm["Protocol"] = Variant(Shared.PROTOCOL)
    vm["Version"] = Variant(Shared.VERSION)
    conn:SendRemoteEvent(Shared.EVENTS.START_MATCH, true, vm)
end

function Client.RequestRestart()
    local conn = network:GetServerConnection()
    if conn == nil then
        Telemetry.Log("net_error", { mode = "client", reason = "no_connection_on_restart" })
        return
    end
    Telemetry.Log("restart_request", { mode = "client" })
    conn:SendRemoteEvent(Shared.EVENTS.REQUEST_RESTART, true, VariantMap())
end

function Client.HandleAssignPlayer(eventType, eventData)
    myPlayerId_ = toInt(MapNum(eventData, "PlayerId", myPlayerId_))
    myCamp_ = toInt(MapNum(eventData, "Camp", myCamp_))
    View.localPlayerId = myPlayerId_
end

function Client.HandleFx(eventType, eventData)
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
    end
    View.OnEvent(ev)
    Hud.OnEvent(ev)
    Sfx.OnEvent(ev)
end

function Client.HandleMatchEvent(eventType, eventData)
    local name = MapStr(eventData, "Event", "")
    if name == "MatchStart" then
        Telemetry.Log("match_start", { mode = "client" })
        Hud.OnMatchStart()
        Menu.SetState(1)
    elseif name == "MatchReset" then
        Telemetry.Log("match_reset", { mode = "client" })
        Hud.OnMatchReset()
        Menu.SetState(0)
    elseif name == "VersionMismatch" then
        Telemetry.Log("net_error", { mode = "client", reason = "version_mismatch" })
        Hud.SetNotice(nil)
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

---@param dt number
function Client.Update(dt)
    dt = Util.ClampDt(dt)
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
                Menu.ShowOffline(Text.connectTimeout)
                Telemetry.Log("net_error", { mode = "client", reason = "connect_timeout" })
            end
        end
    elseif not offlineShown_ then
        offlineTime_ = offlineTime_ + dt
        if offlineTime_ >= OFFLINE_POPUP_AFTER then
            offlineShown_ = true
            offlineReason_ = "offline_timeout"
            Hud.SetNotice(nil)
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

    -- 结算后按 R 快速重开
    if lastState_ == 3 and input:GetKeyPress(KEY_R) then
        Client.RequestRestart()
    end

    -- 相机跟随自己
    if myNode ~= nil then
        View.FollowCamera(myNode.position2D.x, dt)
    end

    -- 菜单状态跟随服务器对局状态
    if matchNode_ ~= nil then
        local st = Util.VariantNum(matchNode_:GetVar("State"), -1)
        if st >= 0 and st ~= lastState_ then
            lastState_ = st
            Menu.SetState(st)
        end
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
    if nvg_ == nil then return end
    local w, h, scale = Viewport.Refresh()
    local pw, ph = Viewport.physW, Viewport.physH
    local ents = View.Collect()

    -- 像素摄像机：世界渲染到低分辨率纹理（倍率按物理像素选整数）
    PixelCamera.DrawWorld(nvg_, pw, ph, function(lw, lh)
        View.Resize(lw, lh)
        View.Draw(ents)
    end)

    -- 全分辨率一层（基准像素坐标 × scale）：放大世界 → 浮字/标注/引导 → HUD
    View.Resize(w, h)
    nvgBeginFrame(nvg_, w, h, scale)
    PixelCamera.Blit(nvg_, w, h)

    -- 对局状态节点可能晚于首帧同步到，用它驱动 HUD
    if ents.match ~= nil and matchNode_ ~= ents.match then
        matchNode_ = ents.match
        Hud.SetMatchNode(matchNode_)
    end

    View.DrawOverlay(ents)
    local myNode = FindMyNode()
    if myNode ~= nil then
        View.DrawTrajectory(myNode)
    end

    Hud.Draw(nvg_, w, h)
    nvgEndFrame(nvg_)
end

return Client
