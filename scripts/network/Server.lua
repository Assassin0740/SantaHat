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
local Ranked = require("game.Ranked")
local Shared = require("network.Shared")
local Matchmaking = require("network.Matchmaking")
local Policy = require("config.Matchmaking")
local PlayerSessions = require("urhox-libs/Network/PlayerSessions")

local serverCloudStub = nil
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

-- 排位云变量 key（与客户端 CloudRank 用同一套 key，排行榜互通）
local RANK_KEY_RP = "snowhat_rp_"
local RANK_KEY_RW = "snowhat_rw_"
local RANK_KEY_RL = "snowhat_rl_"
local RANK_KEY_RS = "snowhat_rs_"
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
-- 排位权威结算（防作弊）：只有服务端按引擎认证 userId 写 serverCloudStub
-- ============================================================================

--- 排位局结束：读云端积分 → 算分 → 写回 → 把结果单独回发给本人
---@param winnerCamp integer
local function SettleRanked(winnerCamp)
    if serverCloudStub == nil then
        print("[Server] serverCloudStub 不可用，跳过排位权威结算")
        return
    end
    local season = Ranked.SeasonInfo(os.time()).seasonId
    local rpKey = RANK_KEY_RP .. tostring(season)
    local rwKey = RANK_KEY_RW .. tostring(season)
    local rlKey = RANK_KEY_RL .. tostring(season)
    local rsKey = RANK_KEY_RS .. tostring(season)

    PlayerSessions.Server.ForEachOnline(function(entry, conn)
        if entry == nil or entry.state == nil or conn == nil then return end
        local playerId = entry.state.playerId
        if playerMode_[playerId] ~= "ranked" then return end
        local p = Entities.Players[playerId]
        if p == nil or p.isBot then return end
        local uid = entry.userId   -- 引擎认证后的 userId；不可用 connection.identity
        if uid == nil then return end
        local won = (p.camp == winnerCamp)

        pcall(function()
            serverCloudStub:BatchGet(uid)
                :Key(rpKey):Key(rwKey):Key(rlKey):Key(rsKey)
                :Fetch({
                    ok = function(_, iscores)
                        iscores = iscores or {}
                        local points = math.floor(tonumber(iscores[rpKey]) or Settings.Ranked.InitialPoints)
                        local wins = math.floor(tonumber(iscores[rwKey]) or 0)
                        local losses = math.floor(tonumber(iscores[rlKey]) or 0)
                        local streak = math.floor(tonumber(iscores[rsKey]) or 0)
                        local res = Ranked.ApplyResult(points, won, streak)
                        local newWins = wins + (won and 1 or 0)
                        local newLosses = losses + (won and 0 or 1)

                        serverCloudStub:BatchSet(uid)
                            :SetInt(rpKey, math.floor(res.points))
                            :SetInt(rwKey, newWins)
                            :SetInt(rlKey, newLosses)
                            :SetInt(rsKey, math.floor(res.newStreak))
                            :Save("ranked settle", {
                                ok = function()
                                    local vm = VariantMap()
                                    vm["Event"] = Variant("RankedResult")
                                    vm["Points"] = Variant(math.floor(res.points))
                                    vm["Wins"] = Variant(newWins)
                                    vm["Losses"] = Variant(newLosses)
                                    vm["Streak"] = Variant(math.floor(res.newStreak))
                                    vm["Season"] = Variant(season)
                                    vm["Delta"] = Variant(math.floor(res.delta))
                                    vm["TierUp"] = Variant(res.tierUp and 1 or 0)
                                    vm["TierDown"] = Variant(res.tierDown and 1 or 0)
                                    pcall(function()
                                        conn:SendRemoteEvent(Shared.EVENTS.MATCH_EVENT, true, vm)
                                    end)
                                    print(string.format(
                                        "[Server] 排位结算 uid=%s %s %d→%d (%+d)",
                                        tostring(uid), won and "胜" or "负",
                                        points, math.floor(res.points), math.floor(res.delta)))
                                end,
                                error = function(code, reason)
                                    print(string.format("[Server] 排位写云失败 uid=%s %s %s",
                                        tostring(uid), tostring(code), tostring(reason)))
                                end,
                            })
                    end,
                    error = function(code, reason)
                        print(string.format("[Server] 排位读云失败 uid=%s %s %s",
                            tostring(uid), tostring(code), tostring(reason)))
                    end,
                })
        end)
    end)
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
    -- 权威段位需服务端从 serverCloudStub 拉取该 uid 积分，见交付报告接线项）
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
    if queue_ ~= nil then
        queue_:Reset()
        queueBroadcastTimer_ = 0
        BroadcastQueueStatus()
    end
    Telemetry.Log("restart", { mode = "server" })
    BroadcastMatchEvent("MatchReset")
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

return Server
