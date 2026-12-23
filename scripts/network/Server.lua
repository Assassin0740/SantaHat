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
local Matchmaking = require("network.Matchmaking")
local Policy = require("config.Matchmaking")
local PlayerSessions = require("urhox-libs/Network/PlayerSessions")

local Server = {}

---@type table
local sim_ = nil
---@type Scene
local scene_ = nil
---@type table
local queue_ = nil
local queueBroadcastTimer_ = 0
local QUEUE_BROADCAST_INTERVAL = 0.5

-- userId -> playerId
local userToPlayer_ = {}
local assignedCount_ = 0

-- playerId -> 本局模式（"solo"/"online"/"duel"/"ranked"），排位局由服务端权威结算
local playerMode_ = {}

-- playerId -> 排位路由决策结果（config/Matchmaking.Policy.Decide）
local playerDecision_ = {}

-- playerId -> 外观 { tierId, frameId, skinId }
-- 纯表现数据：客户端上报值只用于显示，绝不进入任何对局结算或规则判定
local appearance_ = {}

-- 好友房：code -> { code, hostId(userId字符串), mode, bots, members = {[userId]=playerId},
--                    chars = {[userId]=charId}, status="waiting"|"playing" }
local rooms_ = {}
-- userId字符串 -> 房号；用于连接建立/掉线时反查所属房间
local userRoom_ = {}

-- 排位云变量 key（与客户端 CloudRank 用同一套 key，排行榜互通）
-- 排位权威结算（已关闭）：平台服务端云接口未映射到隐私目录，本构建不做服务端写云结算
local rankedSettled_ = false

--- 向所有客户端广播一条对局/房间提示事件（事件名放在 Event 字段，可附带数值/字符串字段）
---@param eventName string
---@param playerId? integer
---@param fields? table
local function BroadcastMatchEvent(eventName, playerId, fields)
    pcall(function()
        local vm = VariantMap()
        vm["Event"] = Variant(eventName)
        if playerId ~= nil then vm["PlayerId"] = Variant(playerId) end
        if fields ~= nil then
            for k, v in pairs(fields) do
                if type(v) == "number" then
                    vm[k] = Variant(v)
                elseif type(v) == "string" then
                    vm[k] = Variant(v)
                elseif type(v) == "boolean" then
                    vm[k] = Variant(v and 1 or 0)
                end
            end
        end
        network:BroadcastRemoteEvent(Shared.EVENTS.MATCH_EVENT, true, vm)
    end)
end

--- 向每个在线客户端单独推送匹配队列状态（Me=1 表示该客户端自己在队列里）
local function BroadcastQueueStatus()
    if queue_ == nil then return end
    local st = queue_:Status()
    PlayerSessions.Server.ForEachOnline(function(entry, conn)
        if entry.state == nil or conn == nil then return end
        pcall(function()
            local vm = VariantMap()
            vm["Event"] = Variant("Matchmaking")
            vm["Active"] = Variant(st.active and 1 or 0)
            vm["WaitLeft"] = Variant(st.waitLeft)
            vm["Requested"] = Variant(st.requested)
            vm["Humans"] = Variant(st.humans)
            vm["Timeout"] = Variant(st.timeout)
            vm["MaxHumans"] = Variant(st.maxHumans)
            vm["Me"] = Variant(queue_:IsRequested(entry.state.playerId) and 1 or 0)
            conn:SendRemoteEvent(Shared.EVENTS.MATCH_EVENT, true, vm)
        end)
    end)
end

-- ----------------------------------------------------------------------------
-- 外观同步（纯显示）：段位 id / 头像框 id / 皮肤 id 只做展示归一化，
-- 不参与得分、段位加减、掉落等任何结算；未知 id 回退到默认项。
-- ----------------------------------------------------------------------------

--- 校验段位 id，未知回退青铜
---@param id string
---@return string
local function NormalizeTierId(id)
    if type(id) ~= "string" then return Settings.Ranked.Tiers[1].id end
    for _, t in ipairs(Settings.Ranked.Tiers) do
        if t.id == id then return id end
    end
    return Settings.Ranked.Tiers[1].id
end

--- 校验头像框 id，未知回退原木框
---@param id string
---@return string
local function NormalizeFrameId(id)
    if type(id) ~= "string" then return "wood" end
    for _, f in ipairs(Settings.AvatarFrames) do
        if f.id == id then return id end
    end
    return "wood"
end

--- 校验皮肤 id，未知/空串回退空（客户端按角色经典皮肤兜底）
---@param id string
---@return string
local function NormalizeSkinId(id)
    if type(id) ~= "string" or id == "" then return "" end
    if Settings.FindSkin(id) ~= nil then return id end
    return ""
end

--- 打包一名玩家的外观为外观同步事件 VM
---@param playerId integer
---@param app table
---@return VariantMap
local function AppearanceVM(playerId, app)
    local vm = VariantMap()
    vm["PlayerId"] = Variant(playerId)
    vm["TierId"] = Variant(app.tierId or "")
    vm["FrameId"] = Variant(app.frameId or "")
    vm["SkinId"] = Variant(app.skinId or "")
    return vm
end

--- 把全量外观单独补发给指定连接（新加入 / 重连客户端）
---@param conn Connection
local function SendAppearanceSnapshot(conn)
    for playerId, app in pairs(appearance_) do
        pcall(function()
            conn:SendRemoteEvent(Shared.EVENTS.APPEARANCE_SYNC, true, AppearanceVM(playerId, app))
        end)
    end
end

--- 广播一名玩家的外观到所有在线客户端（仅显示）
---@param playerId integer
local function BroadcastAppearance(playerId)
    local app = appearance_[playerId]
    if app == nil then return end
    pcall(function()
        network:BroadcastRemoteEvent(Shared.EVENTS.APPEARANCE_SYNC, true, AppearanceVM(playerId, app))
    end)
end

-- ============================================================================
-- 好友房（权威）：建房 / 房号加入 / 模式与 AI 配置 / 房主开局
-- 平台不提供游戏内好友邀请接口，邀请通过「房号 + 房间列表」由玩家自行分享。
-- 好友房不进排位、不做排位结算；模式与 AI 数由服务端校验后执行。
-- ============================================================================

local ROOM_MODES = { team = true, duel = true, brawl = true }

---@param mode string
---@return integer 每队人数
local function RoomPerTeam(mode)
    if mode == "duel" then return Settings.Duel.PerTeam end
    return Settings.TeamSize
end

---@param mode string
---@return integer 房间总人数上限
local function RoomMaxMembers(mode)
    return RoomPerTeam(mode) * 2
end

---@param room table
---@return integer
local function RoomCount(room)
    local n = 0
    for _ in pairs(room.members) do n = n + 1 end
    return n
end

--- 生成 4 位不重复房号（便于口头/聊天分享）
local function NewRoomCode()
    for _ = 1, 200 do
        local code = tostring(Util.RandomInt(1000, 9999))
        if rooms_[code] == nil then return code end
    end
    return nil
end

--- 向单个连接发一条 MATCH_EVENT 通道的房间消息
local function RoomSend(conn, eventName, fields)
    if conn == nil then return end
    pcall(function()
        local vm = VariantMap()
        vm["Event"] = Variant(eventName)
        if fields ~= nil then
            for k, v in pairs(fields) do
                if type(v) == "number" then
                    vm[k] = Variant(v)
                elseif type(v) == "string" then
                    vm[k] = Variant(v)
                elseif type(v) == "boolean" then
                    vm[k] = Variant(v and 1 or 0)
                end
            end
        end
        conn:SendRemoteEvent(Shared.EVENTS.MATCH_EVENT, true, vm)
    end)
end

--- 广播房间当前状态给房内所有在线玩家（每人带自己的 Me 标记）
local function RoomBroadcastState(room)
    if room == nil then return end
    local ids = {}
    for uid, pid in pairs(room.members) do
        ids[#ids + 1] = { uid = uid, pid = pid }
    end
    table.sort(ids, function(a, b) return a.pid < b.pid end)
    local list = {}
    for _, it in ipairs(ids) do
        list[#list + 1] = it.uid .. ":" .. tostring(it.pid)
    end
    PlayerSessions.Server.ForEachOnline(function(entry, conn)
        local uid = tostring(entry.userId)
        if room.members[uid] ~= nil then
            RoomSend(conn, "RoomState", {
                Code = room.code,
                Mode = room.mode,
                Bots = room.bots,
                Host = room.hostId,
                Me = (uid == room.hostId) and 1 or 0,
                Count = #ids,
                Max = RoomMaxMembers(room.mode),
                Status = room.status,
                Dedicated = room.auto and 1 or 0,
                Members = table.concat(list, ","),
            })
        end
    end)
end

--- 给指定连接下发可加入的房间列表
local function RoomSendList(conn)
    local items = {}
    for _, room in pairs(rooms_) do
        if not room.auto and room.status == "waiting" and RoomCount(room) < RoomMaxMembers(room.mode) then
            items[#items + 1] = string.format("%s|%s|%d|%d/%d",
                room.code, room.mode, room.bots, RoomCount(room), RoomMaxMembers(room.mode))
        end
    end
    table.sort(items)
    RoomSend(conn, "RoomList", { Rooms = table.concat(items, ";") })
end

--- 玩家离开房间（主动离房 / 掉线销毁 / 被踢）；房主离开则顺延给下一位成员
local function RoomLeaveUser(uid)
    local code = userRoom_[uid]
    if code == nil then return nil end
    local room = rooms_[code]
    userRoom_[uid] = nil
    if room == nil then return nil end
    room.members[uid] = nil
    room.chars[uid] = nil
    if room.hostId == uid then
        local nextHost = nil
        for memberUid in pairs(room.members) do
            if nextHost == nil or memberUid < nextHost then nextHost = memberUid end
        end
        if nextHost == nil then
            rooms_[code] = nil
            return nil
        end
        room.hostId = nextHost
    end
    RoomBroadcastState(room)
    return room
end

--- 重建某名真人的席位（阵营/出生位变更时碰撞分组也随之改变，必须重建实体）
local function ReassignHumanSeat(entry, camp, slot)
    local uid = tostring(entry.userId)
    local oldId = entry.state.playerId
    local oldP = Entities.Players[oldId]
    if oldP ~= nil and oldP.camp == camp and oldP.slot == slot then
        return oldP
    end
    local charId = (oldP and oldP.charId) or Settings.CharacterOrder[1]
    local app = appearance_[oldId]
    local pm = playerMode_[oldId]
    local pd = playerDecision_[oldId]
    if oldP ~= nil then
        if oldP.node ~= nil then oldP.node:Dispose() end
        Entities.Players[oldId] = nil
    end
    sim_.bots[oldId] = nil
    local np = sim_:AddPlayer(camp, charId, false, slot)
    entry.state.playerId = np.id
    entry.state.camp = camp
    userToPlayer_[uid] = np.id
    local code = userRoom_[uid]
    if code ~= nil and rooms_[code] ~= nil then
        rooms_[code].members[uid] = np.id
    end
    appearance_[np.id] = app
    appearance_[oldId] = nil
    playerMode_[np.id] = pm or "friend"
    playerMode_[oldId] = nil
    playerDecision_[np.id] = pd
    playerDecision_[oldId] = nil
    if queue_ ~= nil and queue_:IsRequested(oldId) then queue_:Cancel(oldId) end
    if entry.connection ~= nil then
        local vm = VariantMap()
        vm["PlayerId"] = Variant(np.id)
        vm["Camp"] = Variant(camp)
        entry.connection:SendRemoteEvent(Shared.EVENTS.ASSIGN_PLAYER, true, vm)
        PlayerSessions.Server.PushSnapshot(entry.userId)
    end
    return np
end

--- 清掉上一局残留的 AI 实体（好友房 AI 数量由房主决定）
local function ClearRoomBots()
    for id, p in pairs(Entities.Players) do
        if p.isBot then
            if p.node ~= nil then p.node:Dispose() end
            Entities.Players[id] = nil
            sim_.bots[id] = nil
        end
    end
end

--- 按房主配置补 AI：优先补齐人数少的一队，单队不超过 perTeam
local function FillRoomBots(mode, bots)
    local perTeam = RoomPerTeam(mode)
    local humans = { [Settings.Camp.Blue] = 0, [Settings.Camp.Red] = 0 }
    local totals = { [Settings.Camp.Blue] = 0, [Settings.Camp.Red] = 0 }
    for _, p in pairs(Entities.Players) do
        if p.camp == Settings.Camp.Blue or p.camp == Settings.Camp.Red then
            totals[p.camp] = totals[p.camp] + 1
            if not p.isBot then humans[p.camp] = humans[p.camp] + 1 end
        end
    end
    local humanCount = humans[Settings.Camp.Blue] + humans[Settings.Camp.Red]
    local want = math.max(0, math.min(math.floor(bots or 0), perTeam * 2 - humanCount))
    local added = 0
    for _ = 1, want do
        local camp
        if totals[Settings.Camp.Blue] < totals[Settings.Camp.Red] then
            camp = Settings.Camp.Blue
        elseif totals[Settings.Camp.Red] < totals[Settings.Camp.Blue] then
            camp = Settings.Camp.Red
        elseif humans[Settings.Camp.Blue] <= humans[Settings.Camp.Red] then
            camp = Settings.Camp.Red
        else
            camp = Settings.Camp.Blue
        end
        if totals[camp] >= perTeam then break end
        local slot = totals[camp] + 1
        local charId = Settings.CharacterOrder[
            (sim_.nextPlayerId - 1) % #Settings.CharacterOrder + 1]
        sim_:AddPlayer(camp, charId, true, slot)
        totals[camp] = totals[camp] + 1
        added = added + 1
    end
    return added
end

--- 按房间当前模式重排所有真人席位：蓝红交替，duel 第 2 人固定红方
local function AssignRoomSeats(room)
    local perTeam = RoomPerTeam(room.mode)
    local list = {}
    PlayerSessions.Server.ForEach(function(entry)
        local uid = tostring(entry.userId)
        if room.members[uid] ~= nil and entry.state ~= nil then
            list[#list + 1] = entry
        end
    end)
    table.sort(list, function(a, b) return a.state.playerId < b.state.playerId end)
    for i, entry in ipairs(list) do
        local camp = (i % 2 == 1) and Settings.Camp.Blue or Settings.Camp.Red
        local slot = math.floor((i - 1) / 2) % perTeam + 1
        ReassignHumanSeat(entry, camp, slot)
        playerMode_[entry.state.playerId] = "friend"
    end
end

--- 房主开局：校验模式/AI、切关卡、重排席位、补 AI、立即开局（不走 30 秒匹配队列）
local function StartFriendRoomMatch(room)
    if room == nil or room.status == "playing" then return end
    if PlayerSessions.Server.CountOnline() == 0 then return end
    if sim_.state == Sim.STATE.GameOver then sim_:ResetMatch() end
    if sim_.state ~= Sim.STATE.Selecting then return end

    local mode = ROOM_MODES[room.mode] and room.mode or "team"
    local wantLevel = (mode == "brawl") and "brawl" or "team"
    if World.levelKey ~= wantLevel or #(World.levelNodes or {}) == 0 then
        World.SetLevel(wantLevel)
        World.BuildLevel(true)
    end
    sim_.mode = mode
    sim_.matchCfg = (mode == "duel") and Settings.Duel
        or (mode == "brawl") and Settings.Brawl or Settings.Match

    if queue_ ~= nil then
        queue_:Reset()
        queueBroadcastTimer_ = 0
    end
    ClearRoomBots()
    AssignRoomSeats(room)
    local addedBots = FillRoomBots(mode, room.bots)
    sim_:ClearEntitiesAndResetPlayers()

    local assignments = {}
    local humanCount = 0
    for uid, pid in pairs(room.members) do
        local pick = room.chars[uid]
        if type(pick) == "string" and Settings.GetCharacter(pick).id == pick then
            assignments[pid] = pick
        else
            assignments[pid] = Util.Pick(Settings.CharacterOrder)
        end
        humanCount = humanCount + 1
    end
    room.status = "playing"
    sim_:StartMatch(assignments)
    rankedSettled_ = false
    Telemetry.Log("match_start", { mode = "friend", roomMode = mode,
        humans = humanCount, bots = addedBots })
    print(string.format("[Server] 好友房开局：房号 %s 模式 %s 真人 %d 人 AI %d 人",
        room.code, mode, humanCount, addedBots))
    BroadcastMatchEvent("MatchStart", nil, { Mode = mode, Bots = addedBots })
    BroadcastQueueStatus()
    RoomBroadcastState(room)
end

-- ============================================================================
-- 启动
-- ============================================================================

function Server.Start()
    Util.Seed(20261225)

    scene_ = World.Create(true)
    sim_ = Sim.Create({ netMode = REPLICATED, scene = scene_ })
    queue_ = Matchmaking.New()
    queueBroadcastTimer_ = 0

    Shared.RegisterServerEvents()

    -- 事件注册后再订阅（接收方必须先注册才会处理）
    SubscribeToEvent(Shared.EVENTS.START_MATCH, Server.HandleStartMatch)
    SubscribeToEvent(Shared.EVENTS.CANCEL_MATCH, Server.HandleCancelMatch)
    SubscribeToEvent(Shared.EVENTS.REQUEST_RESTART, Server.HandleRequestRestart)
    SubscribeToEvent(Shared.EVENTS.REPORT_APPEARANCE, Server.HandleReportAppearance)
    SubscribeToEvent(Shared.EVENTS.ROOM_CREATE, Server.HandleRoomCreate)
    SubscribeToEvent(Shared.EVENTS.ROOM_JOIN, Server.HandleRoomJoin)
    SubscribeToEvent(Shared.EVENTS.ROOM_LEAVE, Server.HandleRoomLeave)
    SubscribeToEvent(Shared.EVENTS.ROOM_CONFIG, Server.HandleRoomConfig)
    SubscribeToEvent(Shared.EVENTS.ROOM_START, Server.HandleRoomStart)
    SubscribeToEvent(Shared.EVENTS.ROOM_LIST, Server.HandleRoomList)

    PlayerSessions.Server.Setup({
        scene = scene_,

        onCreatePlayer = function(userId, connection)
            -- 首个真人进蓝方，其余按阵营交替；好友房按房间模式决定每队人数
            local uid = tostring(userId)
            local room = rooms_[userRoom_[uid] or ""]
            local perTeam = room and RoomPerTeam(room.mode) or Settings.TeamSize
            local camp = (assignedCount_ % 2 == 0)
                and Settings.Camp.Blue or Settings.Camp.Red
            local slot = math.floor(assignedCount_ / 2) % perTeam + 1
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
            -- 新加入 / 重连客户端：补发当前全量外观（纯显示，不含任何结算字段）
            SendAppearanceSnapshot(conn)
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
            RoomLeaveUser(tostring(entry.userId))
            local p = Entities.Players[entry.state.playerId]
            if p then
                -- 掉线玩家交给 AI 接管，避免队伍少人
                p.isBot = true
                p.node:SetVar("IsBot", Variant(true))
                sim_.bots[p.id] = require("game.Bot").Create(p)
            end
            -- 离开的玩家从匹配队列移除；若队列因此关闭也同步通知其余客户端
            if queue_ ~= nil and entry.state ~= nil and queue_:IsRequested(entry.state.playerId) then
                queue_:Cancel(entry.state.playerId)
                BroadcastQueueStatus()
            end
            userToPlayer_[tostring(entry.userId)] = nil
            playerMode_[entry.state and entry.state.playerId or 0] = nil
            playerDecision_[entry.state and entry.state.playerId or 0] = nil
            appearance_[entry.state and entry.state.playerId or 0] = nil
            print(string.format("[Server] 玩家 %s 离开：%s（已转 AI）",
                tostring(entry.userId), reason))
            BroadcastMatchEvent("PlayerLeft", entry.state and entry.state.playerId or nil)
        end,
    })

    SubscribeToEvent("Update", function(_, eventData)
        Server.Update(eventData["TimeStep"]:GetFloat())
    end)

    print("[Server] 圣诞帽大作战服务器已启动")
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

--- 排位局开局门禁：只约束 "ranked" 局的 AI 补位数（休闲联机保持原补满行为）。
--- 联机局 AI 数超过 Policy.Config.OnlineMaxBots（默认 2）时不允许开局。
---@return boolean
function Server.RankedCanStart()
    local anyRanked, humans = false, 0
    for _, p in pairs(Entities.Players) do
        if not p.isBot then humans = humans + 1 end
    end
    for _, m in pairs(playerMode_) do
        if m == "ranked" then anyRanked = true; break end
    end
    if not anyRanked then return true end
    local bots = Settings.Network.MaxPlayers - humans
    return Policy.WithinBotCap("online", bots)
end

--- 队列里是否有钻石及以上被强制联机的玩家（这类玩家人数不足时继续排队，不回落单机）
---@return boolean
function Server.HasForcedOnline()
    for playerId, m in pairs(playerMode_) do
        if m == "ranked" then
            local d = playerDecision_[playerId]
            if d ~= nil and d.reason == "diamond_forced_online" then return true end
        end
    end
    return false
end

--- 从匹配队列开局：请求者用自己提交的角色，其余席位随机角色；空位由 FillBots 补齐 AI
---@param reason string "timeout"|"full"|"immediate"
local function StartMatchFromQueue(reason)
    local chars = queue_:GetRequestedChars()
    queue_:Reset()
    queueBroadcastTimer_ = 0

    FillBots()

    local assignments = {}
    local humanCount = 0
    for _, p in pairs(Entities.Players) do
        local req = chars[p.id]
        if req ~= nil and Settings.GetCharacter(req).id == req then
            assignments[p.id] = req
        else
            assignments[p.id] = Util.Pick(Settings.CharacterOrder)
        end
        if not p.isBot then humanCount = humanCount + 1 end
    end
    sim_:StartMatch(assignments)
    rankedSettled_ = false
    Telemetry.Log("match_start", { mode = "server", reason = reason, humans = humanCount })
    print(string.format("[Server] 匹配开局（%s）：真人 %d 人，AI %d 人",
        tostring(reason), humanCount, 6 - humanCount))
    BroadcastMatchEvent("MatchStart")
    BroadcastQueueStatus()
end

-- ============================================================================
-- 排位权威结算（已关闭）：平台服务端云接口未映射到隐私目录，本构建跳过权威结算
-- ============================================================================

--- 排位局结束：服务端权威结算已关闭（本地 Profile 契约照常记录）
---@param winnerCamp integer
local function SettleRanked(winnerCamp)
    return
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

    -- 匹配队列推进：仅在选角阶段有效；满员或等待超过 30 秒自动开局（空位 AI 补齐）
    if queue_ ~= nil then
        queue_:SetOnlineHumans(PlayerSessions.Server.CountOnline())
        if sim_.state == Sim.STATE.Selecting then
            if queue_:IsActive() then
                local result = queue_:Update(dt)
                if result == "timeout" or result == "full" then
                    if Server.RankedCanStart() then
                        StartMatchFromQueue(result)
                    elseif Server.HasForcedOnline() then
                        -- 钻石及以上强制联机：真人不足联机下限也继续排队，不回落单机
                        queueBroadcastTimer_ = 0
                        BroadcastQueueStatus()
                    else
                        -- 低段位真人不足联机下限：不强行用 AI 凑满，清空队列并通知回落单机
                        queue_:Reset()
                        queueBroadcastTimer_ = 0
                        BroadcastQueueStatus()
                        BroadcastMatchEvent("OfflineFallback", nil, { reason = "few_humans" })
                    end
                else
                    queueBroadcastTimer_ = queueBroadcastTimer_ + dt
                    if queueBroadcastTimer_ >= QUEUE_BROADCAST_INTERVAL then
                        queueBroadcastTimer_ = 0
                        BroadcastQueueStatus()
                    end
                end
            end
        elseif queue_:IsActive() then
            queue_:Reset()
            queueBroadcastTimer_ = 0
            BroadcastQueueStatus()
        end
    end

    -- 表现事件广播
    local events = sim_:DrainEvents()
    local gameOverWinner = nil
    if #events > 0 then
        for _, ev in ipairs(events) do
            if ev.event == "GameOver" then gameOverWinner = ev.winner end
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

    -- 排位局结束：服务端权威结算（每局只结一次）
    if gameOverWinner ~= nil and not rankedSettled_ then
        rankedSettled_ = true
        SettleRanked(gameOverWinner)
    end
end

-- ============================================================================
-- 客户端事件
-- ============================================================================

--- 客户端选好角色并请求匹配（Immediate=1 时跳过队列直接开局，供自动化验证使用）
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

    if sim_.state ~= Sim.STATE.Selecting then return end
    -- 已在好友房（含平台专属好友服准备房）里的玩家不进公共匹配队列
    if userRoom_[tostring(entry.userId)] ~= nil then return end

    local immediateVar = eventData["Immediate"]
    local immediate = immediateVar ~= nil and immediateVar:GetInt() == 1
    local playerId = entry.state.playerId

    -- 记录本局模式：只有 "ranked" 会在结算时走服务端权威加分
    local modeVar = eventData["Mode"]
    local mode = (modeVar ~= nil and modeVar:GetString()) or "online"
    playerMode_[playerId] = mode

    -- 排位路由策略（config/Matchmaking.lua）：
    -- 钻石及以上强制联机；人多低端联机；人少回落单机。
    -- 段位取客户端上报的 appearance.tierId（显示字段，仅作路由 hint；
    -- 权威段位需服务端从云端拉取该 uid 积分，本构建未接入）
    local reportedTier = appearance_[playerId] and appearance_[playerId].tierId or nil
    local decision = Policy.Decide({
        tierId = reportedTier,
        onlineHumans = PlayerSessions.Server.CountOnline(),
    })
    playerDecision_[playerId] = decision

    -- 排位局被策略判为回落单机：不进联机队列，通知客户端走单机人机
    if mode == "ranked" and decision.route == "offline" then
        BroadcastMatchEvent("OfflineFallback", playerId, { reason = decision.reason })
        Telemetry.Log("matchmaking_offline", {
            mode = "server", reason = decision.reason,
            tierId = decision.tierId, onlineHumans = decision.onlineHumans,
        })
        return
    end

    queue_:Request(playerId, charId)
    if immediate then
        print(string.format("[Server] 立即开局请求：playerId=%d char=%s", playerId, charId))
        StartMatchFromQueue("immediate")
        return
    end

    print(string.format("[Server] 匹配入队：playerId=%d char=%s 队列 %d 人 剩余 %.1f 秒",
        playerId, charId, queue_:RequestedCount(), queue_:GetWaitLeft()))
    Telemetry.Log("matchmaking_enter", { mode = "server", char = charId,
        requested = queue_:RequestedCount() })
    BroadcastQueueStatus()
end

--- 客户端取消匹配
function Server.HandleCancelMatch(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil or entry.state == nil then return end

    local closed, reason = queue_:Cancel(entry.state.playerId)
    print(string.format("[Server] 匹配取消：playerId=%d 结果=%s 队列 %d 人",
        entry.state.playerId, tostring(reason), queue_:RequestedCount()))
    Telemetry.Log("matchmaking_cancel", { mode = "server",
        closed = closed and true or false, requested = queue_:RequestedCount() })
    BroadcastQueueStatus()
end

--- 客户端请求重开（回到选角）
function Server.HandleRequestRestart(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil then return end
    if sim_.state ~= Sim.STATE.GameOver then return end

    sim_:ResetMatch()
    if World.levelKey ~= "team" then
        World.SetLevel("team")
        World.BuildLevel(true)
    end
    sim_.mode = "team"
    sim_.matchCfg = Settings.Match
    if queue_ ~= nil then
        queue_:Reset()
        queueBroadcastTimer_ = 0
        BroadcastQueueStatus()
    end
    Telemetry.Log("restart", { mode = "server" })
    BroadcastMatchEvent("MatchReset")
    for _, room in pairs(rooms_) do
        room.status = "waiting"
        RoomBroadcastState(room)
    end
end

--- 客户端上报自身外观（段位/头像框/皮肤）：仅存入显示表并广播给其余客户端，
--- 不参与得分、段位加减、掉落等任何结算；上报数值不被信任用于规则判定。
function Server.HandleReportAppearance(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil or entry.state == nil then return end
    local playerId = entry.state.playerId

    local tierVar = eventData["TierId"]
    local frameVar = eventData["FrameId"]
    local skinVar = eventData["SkinId"]

    appearance_[playerId] = {
        tierId = NormalizeTierId(tierVar and tierVar:GetString() or ""),
        frameId = NormalizeFrameId(frameVar and frameVar:GetString() or ""),
        skinId = NormalizeSkinId(skinVar and skinVar:GetString() or ""),
    }
    BroadcastAppearance(playerId)
    -- 段位上报后刷新路由决策（START_MATCH 早于外观到达时的兜底）
    playerDecision_[playerId] = Policy.Decide({
        tierId = appearance_[playerId].tierId,
        onlineHumans = PlayerSessions.Server.CountOnline(),
    })
end

-- ============================================================================
-- 好友房客户端事件
-- ============================================================================

--- 好友房请求统一协议校验；不一致时给该连接回 VersionMismatch
local function RoomCheckProto(connection, eventData)
    local protoVar = eventData["Protocol"]
    local proto = protoVar and protoVar:GetInt() or 0
    if proto == Shared.PROTOCOL then return true end
    RoomSend(connection, "VersionMismatch", {
        Message = string.format(Text.versionMismatchFormat,
            tostring(proto), tostring(Shared.PROTOCOL)),
    })
    return false
end

local function RoomVarStr(eventData, key, default)
    local v = eventData[key]
    return (v ~= nil and v:GetString()) or default
end

local function RoomVarInt(eventData, key, default)
    local v = eventData[key]
    return (v ~= nil and v:GetInt()) or default
end

local function RoomClampBots(mode, bots)
    local max = RoomMaxMembers(mode) - 1
    return math.max(0, math.min(math.floor(bots or 0), max))
end

--- 创建好友房：房号由服务端生成，房主可设置初始模式与 AI 数
function Server.HandleRoomCreate(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil or entry.state == nil then return end
    if not RoomCheckProto(connection, eventData) then return end
    if sim_.state ~= Sim.STATE.Selecting and sim_.state ~= Sim.STATE.GameOver then
        RoomSend(connection, "RoomError", { Message = "对局进行中，暂不能创建房间" })
        return
    end

    local uid = tostring(entry.userId)
    local mode = RoomVarStr(eventData, "Mode", "team")
    if not ROOM_MODES[mode] then mode = "team" end
    local bots = RoomClampBots(mode, RoomVarInt(eventData, "Bots", RoomMaxMembers(mode) - 1))

    if userRoom_[uid] ~= nil then RoomLeaveUser(uid) end
    local code = NewRoomCode()
    if code == nil then
        RoomSend(connection, "RoomError", { Message = "房间号已用尽，请稍后重试" })
        return
    end

    local room = {
        code = code, hostId = uid, mode = mode, bots = bots,
        members = { [uid] = entry.state.playerId }, chars = {}, status = "waiting",
    }
    rooms_[code] = room
    userRoom_[uid] = code
    playerMode_[entry.state.playerId] = "friend"
    if queue_ ~= nil and queue_:IsRequested(entry.state.playerId) then
        queue_:Cancel(entry.state.playerId)
        BroadcastQueueStatus()
    end
    print(string.format("[Server] 创建好友房：%s 房主=%s 模式=%s AI=%d",
        code, uid, mode, bots))
    RoomBroadcastState(room)
end

--- 平台专属好友服自动进房：整台服由平台房间独占，所有连入的真人进同一个准备房（room.auto=true）
local function HandleRoomAutoJoin(connection, entry)
    local uid = tostring(entry.userId)
    local pid = entry.state.playerId
    local room = nil
    for _, r in pairs(rooms_) do
        if r.auto then room = r; break end
    end

    if room ~= nil and room.members[uid] ~= nil and userRoom_[uid] == room.code then
        RoomBroadcastState(room)
        return
    end
    if room ~= nil and room.status == "playing" then
        RoomSend(connection, "RoomError", { Message = "该房间已开始对局" })
        return
    end
    if userRoom_[uid] ~= nil then RoomLeaveUser(uid) end
    if room == nil then
        if sim_.state ~= Sim.STATE.Selecting and sim_.state ~= Sim.STATE.GameOver then
            RoomSend(connection, "RoomError", { Message = "对局进行中，暂不能进入准备房" })
            return
        end
        local code = NewRoomCode()
        if code == nil then
            RoomSend(connection, "RoomError", { Message = "准备房创建失败，请重试" })
            return
        end
        room = {
            code = code, hostId = uid, mode = "team",
            bots = RoomMaxMembers("team") - 1,
            members = {}, chars = {}, status = "waiting", auto = true,
        }
        rooms_[code] = room
    end

    room.members[uid] = pid
    userRoom_[uid] = room.code
    playerMode_[pid] = "friend"
    if queue_ ~= nil and queue_:IsRequested(pid) then
        queue_:Cancel(pid)
        BroadcastQueueStatus()
    end
    -- AI 默认随人数自动收敛，避免满员房间还挂着多余 AI 数
    room.bots = math.min(room.bots or 0, math.max(0, RoomMaxMembers(room.mode) - RoomCount(room)))
    print(string.format("[Server] 专属服自动进准备房：房号 %s 玩家=%s pid=%d 当前 %d 人",
        room.code, uid, pid, RoomCount(room)))
    RoomBroadcastState(room)
end

--- 凭房号加入好友房（Auto=1 时进本服唯一的平台专属准备房）
function Server.HandleRoomJoin(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil or entry.state == nil then return end
    if not RoomCheckProto(connection, eventData) then return end

    if RoomVarInt(eventData, "Auto", 0) == 1 then
        HandleRoomAutoJoin(connection, entry)
        return
    end

    local uid = tostring(entry.userId)
    local code = string.gsub(RoomVarStr(eventData, "Code", ""), "%s", "")
    local room = rooms_[code]
    if room == nil then
        RoomSend(connection, "RoomError", { Message = "房间不存在或已结束，请核对房号" })
        return
    end
    if room.status == "playing" then
        RoomSend(connection, "RoomError", { Message = "该房间已开始对局" })
        return
    end
    if room.members[uid] ~= nil then
        RoomBroadcastState(room)
        return
    end
    if RoomCount(room) >= RoomMaxMembers(room.mode) then
        RoomSend(connection, "RoomError", { Message = "房间已满" })
        return
    end
    if sim_.state ~= Sim.STATE.Selecting and sim_.state ~= Sim.STATE.GameOver then
        RoomSend(connection, "RoomError", { Message = "对局进行中，暂不能加入房间" })
        return
    end

    if userRoom_[uid] ~= nil then RoomLeaveUser(uid) end
    room.members[uid] = entry.state.playerId
    userRoom_[uid] = code
    playerMode_[entry.state.playerId] = "friend"
    if queue_ ~= nil and queue_:IsRequested(entry.state.playerId) then
        queue_:Cancel(entry.state.playerId)
        BroadcastQueueStatus()
    end
    print(string.format("[Server] 加入好友房：%s 玩家=%s 当前 %d 人",
        code, uid, RoomCount(room)))
    RoomBroadcastState(room)
end

--- 离开好友房
function Server.HandleRoomLeave(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil then return end
    RoomLeaveUser(tostring(entry.userId))
    -- 通知离开者清空房间界面
    RoomSend(connection, "RoomState", { Code = "", Members = "", Count = 0, Max = 0 })
end

--- 房主修改模式与 AI 数（广播给房内全员）
function Server.HandleRoomConfig(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil then return end
    if not RoomCheckProto(connection, eventData) then return end

    local uid = tostring(entry.userId)
    local room = rooms_[userRoom_[uid] or ""]
    if room == nil then
        RoomSend(connection, "RoomError", { Message = "你不在房间中" })
        return
    end
    if room.hostId ~= uid then
        RoomSend(connection, "RoomError", { Message = "只有房主可以修改房间设置" })
        return
    end
    if room.status == "playing" then
        RoomSend(connection, "RoomError", { Message = "对局中不能修改房间设置" })
        return
    end

    local mode = RoomVarStr(eventData, "Mode", room.mode)
    if not ROOM_MODES[mode] then
        RoomSend(connection, "RoomError", { Message = "不支持的游戏模式" })
        return
    end
    if RoomCount(room) > RoomMaxMembers(mode) then
        RoomSend(connection, "RoomError", { Message = "当前人数超过该模式人数上限，请减少人数或选其他模式" })
        return
    end
    room.mode = mode
    room.bots = RoomClampBots(mode, RoomVarInt(eventData, "Bots", room.bots))
    RoomBroadcastState(room)
end

--- 房主开局：立即按房间模式与 AI 数进入对局
function Server.HandleRoomStart(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    local entry = PlayerSessions.Server.FromConnection(connection)
    if entry == nil then return end
    if not RoomCheckProto(connection, eventData) then return end

    local uid = tostring(entry.userId)
    local room = rooms_[userRoom_[uid] or ""]
    if room == nil then
        RoomSend(connection, "RoomError", { Message = "你不在房间中" })
        return
    end
    if room.hostId ~= uid then
        RoomSend(connection, "RoomError", { Message = "只有房主可以开始游戏" })
        return
    end
    if room.status == "playing" then return end

    -- 开局请求允许原子带上最新模式/AI 数，避免「改设置后立刻开局」丢配置
    local mode = RoomVarStr(eventData, "Mode", room.mode)
    if ROOM_MODES[mode] and RoomCount(room) <= RoomMaxMembers(mode) then
        room.mode = mode
    end
    local botsVar = eventData["Bots"]
    if botsVar ~= nil then room.bots = RoomClampBots(room.mode, botsVar:GetInt()) end
    local charId = RoomVarStr(eventData, "CharId", "")
    if Settings.GetCharacter(charId).id == charId then room.chars[uid] = charId end

    StartFriendRoomMatch(room)
end

--- 拉取当前可加入的好友房列表
function Server.HandleRoomList(eventType, eventData)
    local connection = eventData["Connection"]:GetPtr("Connection")
    if connection == nil then return end
    RoomSendList(connection)
end

return Server
