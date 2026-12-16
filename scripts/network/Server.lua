-- ============================================================================
-- Server.lua — 权威服务器（Headless，无渲染）
-- 跑完整 Sim：移动 / 碰撞 / AI / 得分，实体用 REPLICATED 创建，
-- 从 connection.controls 读玩家输入，把表现事件广播给客户端。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Util = require("core.Util")
local Telemetry = require("core.Telemetry")
local World = require("core.World")
local Entities = require("game.Entities")
local Sim = require("game.Sim")
local Shared = require("network.Shared")
local PlayerSessions = require("urhox-libs.Network.PlayerSessions")

local Server = {}

---@type table
local sim_ = nil
---@type Scene
local scene_ = nil

-- userId -> playerId
local userToPlayer_ = {}
local assignedCount_ = 0

--- 向所有客户端广播一条对局/房间提示事件（事件名放在 Event 字段）
---@param eventName string
---@param playerId? integer
local function BroadcastMatchEvent(eventName, playerId)
    pcall(function()
        local vm = VariantMap()
        vm["Event"] = Variant(eventName)
        if playerId ~= nil then vm["PlayerId"] = Variant(playerId) end
        network:BroadcastRemoteEvent(Shared.EVENTS.MATCH_EVENT, true, vm)
    end)
end

-- ============================================================================
-- 启动
-- ============================================================================

function Server.Start()
    Util.Seed(20261225)

    scene_ = World.Create(true)
    sim_ = Sim.Create({ netMode = REPLICATED, scene = scene_ })

    Shared.RegisterServerEvents()

    -- 事件注册后再订阅（接收方必须先注册才会处理）
    SubscribeToEvent(Shared.EVENTS.START_MATCH, Server.HandleStartMatch)
    SubscribeToEvent(Shared.EVENTS.REQUEST_RESTART, Server.HandleRequestRestart)

    PlayerSessions.Server.Setup({
        scene = scene_,

        onCreatePlayer = function(userId, connection)
            -- 首个真人进蓝方，其余按阵营交替；席位固定 3v3
            local playerId = sim_.nextPlayerId
            local camp = (assignedCount_ % 2 == 0)
                and Settings.Camp.Blue or Settings.Camp.Red
            local slot = math.floor(assignedCount_ / 2) % Settings.TeamSize + 1
            assignedCount_ = assignedCount_ + 1

            local charId = Settings.CharacterOrder[
                (assignedCount_ - 1) % #Settings.CharacterOrder + 1]
            local p = sim_:AddPlayer(camp, charId, false, slot)
            userToPlayer_[tostring(userId)] = p.id

            print(string.format("[Server] 玩家 %s 加入 → playerId=%d camp=%d slot=%d",
                tostring(userId), p.id, camp, slot))
            return { playerId = p.id, camp = camp }
        end,

        onBuildSnapshot = function(entry, isRestore, snapshot)
            snapshot["PlayerId"] = Variant(entry.state.playerId)
            snapshot["Camp"] = Variant(entry.state.camp)
        end,

        onActivated = function(entry, isRestore)
            local conn = entry.connection
            if conn == nil then return end
            -- 脉冲位走可靠通道，避免跳跃丢包
            conn:SetPulseButtonMask(Shared.CTRL.JUMP)

            local vm = VariantMap()
            vm["PlayerId"] = Variant(entry.state.playerId)
            vm["Camp"] = Variant(entry.state.camp)
            conn:SendRemoteEvent(Shared.EVENTS.ASSIGN_PLAYER, true, vm)
            if isRestore then
                BroadcastMatchEvent("PlayerOnline", entry.state.playerId)
            end
        end,

        onDisconnected = function(entry, timeout)
            print(string.format("[Server] 玩家 %s 掉线，宽限 %.0f 秒（AI 暂代）",
                tostring(entry.userId), timeout))
            BroadcastMatchEvent("PlayerOffline", entry.state and entry.state.playerId or nil)
        end,

        onDisposePlayer = function(entry, reason)
            local p = Entities.Players[entry.state.playerId]
            if p then
                -- 掉线玩家交给 AI 接管，避免队伍少人
                p.isBot = true
                p.node:SetVar("IsBot", Variant(true))
                sim_.bots[p.id] = require("game.Bot").Create(p)
            end
            userToPlayer_[tostring(entry.userId)] = nil
            print(string.format("[Server] 玩家 %s 离开：%s（已转 AI）",
                tostring(entry.userId), reason))
            BroadcastMatchEvent("PlayerLeft", entry.state and entry.state.playerId or nil)
        end,
    })

    SubscribeToEvent("Update", function(_, eventData)
        Server.Update(eventData["TimeStep"]:GetFloat())
    end)

    print("[Server] 雪帽大作战服务器已启动")
    Telemetry.Log("boot", { mode = "server", protocol = Shared.PROTOCOL })
end

function Server.Stop()
    PlayerSessions.Server.Shutdown()
end

-- ============================================================================
-- 补 AI：真人不足 6 人时补满席位
-- ============================================================================

--- 按当前真人数量补 AI 到 3v3
local function FillBots()
    local blueHumans, redHumans = 0, 0
    for _, p in pairs(Entities.Players) do
        if not p.isBot then
            if p.camp == Settings.Camp.Blue then
                blueHumans = blueHumans + 1
            else
                redHumans = redHumans + 1
            end
        end
    end

    for camp = Settings.Camp.Blue, Settings.Camp.Red do
        local humans = (camp == Settings.Camp.Blue) and blueHumans or redHumans
        local have = 0
        for _, p in pairs(Entities.Players) do
            if p.camp == camp then have = have + 1 end
        end

        local slot = have
        while have < Settings.TeamSize do
            local charId = Settings.CharacterOrder[
                (sim_.nextPlayerId - 1) % #Settings.CharacterOrder + 1]
            sim_:AddPlayer(camp, charId, true, slot + 1)
            slot = slot + 1
            have = have + 1
        end
    end
end

-- ============================================================================
-- 主循环
-- ============================================================================

---@param dt number
function Server.Update(dt)
    dt = Util.ClampDt(dt)
    -- 读取真人输入
    PlayerSessions.Server.ForEachOnline(function(entry, conn)
        local p = Entities.Players[entry.state.playerId]
        if p == nil or p.isBot then return end

        local buttons = conn.controls.buttons
        p.input.moveX = Util.Clamp(conn.controls.yaw, -1, 1)
        p.input.jumpHeld = (buttons & Shared.CTRL.JUMP) ~= 0
        p.input.chargeHeld = (buttons & Shared.CTRL.CHARGE) ~= 0

        -- 瞄准角：pitch 存弧度，0 = 正右，逆时针为正
        local ang = conn.controls.pitch
        p.input.aimX = math.cos(ang)
        p.input.aimY = math.sin(ang)
    end)

    sim_:Update(dt)

    -- 表现事件广播
    local events = sim_:DrainEvents()
    if #events > 0 then
        for _, ev in ipairs(events) do
            local vm = VariantMap()
            vm["Event"] = Variant(ev.event)
            vm["X"] = Variant(ev.x or 0)
            vm["Y"] = Variant(ev.y or 0)
            vm["Camp"] = Variant(ev.camp or 0)
            vm["Delta"] = Variant(ev.delta or 0)
            vm["Dropped"] = Variant(ev.dropped or 0)
            vm["PlayerId"] = Variant(ev.playerId or 0)
            vm["TargetId"] = Variant(ev.targetId or 0)
            vm["Winner"] = Variant(ev.winner or 0)
            vm["Reason"] = Variant(ev.reason or 0)
            vm["Power"] = Variant(ev.power or 0)
            vm["N"] = Variant(ev.n or 0)
            network:BroadcastRemoteEvent(Shared.EVENTS.FX, true, vm)
        end
    end
end

-- ============================================================================
-- 客户端事件
-- ============================================================================

--- 客户端选好角色并请求开局
function Server.HandleStartMatch(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil then return end

    local charId = eventData["CharId"]:GetString()
    if Settings.GetCharacter(charId).id ~= charId then return end

    -- 协议版本兜底：旧客户端/不同构建连新服务器时明确告知，而不是静默无响应
    local protoVar = eventData["Protocol"]
    local proto = protoVar and protoVar:GetInt() or 0
    if proto ~= Shared.PROTOCOL then
        local vm = VariantMap()
        vm["Event"] = Variant("VersionMismatch")
        vm["Message"] = Variant(string.format(Text.versionMismatchFormat,
            tostring(proto), tostring(Shared.PROTOCOL)))
        connection:SendRemoteEvent(Shared.EVENTS.MATCH_EVENT, true, vm)
        print(string.format("[Server] 拒绝开局：协议不一致 client=%d server=%d",
            proto, Shared.PROTOCOL))
        return
    end

    -- 只有第一个真人能开局
    if sim_.state ~= Sim.STATE.Selecting then return end

    FillBots()

    -- 蓝方用请求者的角色，其余随机分配
    local assignments = {}
    for _, p in pairs(Entities.Players) do
        if p.id == entry.state.playerId then
            assignments[p.id] = charId
        else
            assignments[p.id] = Util.Pick(Settings.CharacterOrder)
        end
    end
    sim_:StartMatch(assignments)
    Telemetry.Log("match_start", { mode = "server", char = charId })
    BroadcastMatchEvent("MatchStart")
end

--- 客户端请求重开
function Server.HandleRequestRestart(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil then return end
    if sim_.state ~= Sim.STATE.GameOver then return end

    sim_:ResetMatch()
    Telemetry.Log("restart", { mode = "server" })
    BroadcastMatchEvent("MatchReset")
end

return Server
