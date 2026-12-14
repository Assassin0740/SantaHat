-- ============================================================================
-- Sim.lua — 权威模拟：物理步进、对局规则、拾取/交付/命中、跳板、AI
-- 服务器（REPLICATED）与单机（LOCAL）共用同一份逻辑，只有 netMode 不同。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local World = require("core.World")
local Entities = require("game.Entities")
local Bot = require("game.Bot")

local Sim = {}
Sim.__index = Sim

-- 对局状态
local STATE = { Selecting = 0, Countdown = 1, Playing = 2, GameOver = 3 }
local REASON = { None = 0, Score = 1, CleanSweep = 2, SuddenDeath = 3 }

Sim.STATE = STATE
Sim.REASON = REASON

-- ============================================================================
-- 构造
-- ============================================================================

---@param opts table { netMode, scene }
---@return table
function Sim.Create(opts)
    local self = setmetatable({}, Sim)
    self.netMode = opts.netMode or LOCAL
    self.scene = opts.scene
    self.time = 0

    self.state = STATE.Selecting
    self.countdown = Settings.Match.CountdownTime
    self.timeLeft = Settings.Match.Duration
    self.elapsed = 0
    self.suddenDeath = false
    self.suddenBlue = 0
    self.suddenRed = 0
    self.blueScore = 0
    self.redScore = 0
    self.winner = 0
    self.reason = REASON.None
    self.winnerText = ""

    self.neutralTimer = Settings.Match.NeutralSpawnInterval
    self.baseScanTimer = 0

    self.bots = {}
    self.footShapes = {}     -- shape -> player
    self.eventQueue = {}     -- 一次性表现事件（命中/得分/投掷…）
    self.nextPlayerId = 1

    -- 对局状态节点：客户端读 Vars 渲染 HUD
    local node = self.scene:CreateChild("MatchState", self.netMode)
    self.stateNode = node
    self:SyncState(true)

    self:SubscribePhysics()
    return self
end

-- ============================================================================
-- 事件队列（表现层消费）
-- ============================================================================

---@param name string
---@param data table
function Sim:Emit(name, data)
    data = data or {}
    data.event = name
    table.insert(self.eventQueue, data)
end

--- 取走并清空事件队列
---@return table[]
function Sim:DrainEvents()
    local q = self.eventQueue
    self.eventQueue = {}
    return q
end

-- ============================================================================
-- 物理事件
-- ============================================================================

function Sim:SubscribePhysics()
    SubscribeToEvent("PhysicsBeginContact2D", function(_, eventData)
        local shapeA = eventData["ShapeA"]:GetPtr("CollisionShape2D")
        local shapeB = eventData["ShapeB"]:GetPtr("CollisionShape2D")
        local nodeA = eventData["NodeA"]:GetPtr("Node")
        local nodeB = eventData["NodeB"]:GetPtr("Node")
        self:OnBeginContact(shapeA, shapeB, nodeA, nodeB)
    end)
    SubscribeToEvent("PhysicsEndContact2D", function(_, eventData)
        local shapeA = eventData["ShapeA"]:GetPtr("CollisionShape2D")
        local shapeB = eventData["ShapeB"]:GetPtr("CollisionShape2D")
        self:OnEndContact(shapeA, shapeB)
    end)
end

---@param shape CollisionShape2D
---@param p table
function Sim:RegisterFootShape(shape, p)
    self.footShapes[shape] = p
end

---@param shapeA CollisionShape2D
---@param shapeB CollisionShape2D
---@param nodeA Node
---@param nodeB Node
function Sim:OnBeginContact(shapeA, shapeB, nodeA, nodeB)
    -- 脚底传感器 → 着地计数
    local pa = self.footShapes[shapeA]
    local pb = self.footShapes[shapeB]
    if pa then self:AddGroundContact(pa) end
    if pb then self:AddGroundContact(pb) end

    -- 雪球命中
    local ball = self:FindSnowballByNode(nodeA) or self:FindSnowballByNode(nodeB)
    if ball and not ball.hasHit then
        local otherNode = (self:FindSnowballByNode(nodeA) ~= nil) and nodeB or nodeA
        self:OnSnowballContact(ball, otherNode)
    end
end

---@param shapeA CollisionShape2D
---@param shapeB CollisionShape2D
function Sim:OnEndContact(shapeA, shapeB)
    local pa = self.footShapes[shapeA]
    local pb = self.footShapes[shapeB]
    if pa then self:RemoveGroundContact(pa) end
    if pb then self:RemoveGroundContact(pb) end
end

---@param p table
function Sim:AddGroundContact(p)
    p.groundContacts = p.groundContacts + 1
    if not p.isGrounded then
        p.isGrounded = true
        p.jumpsLeft = Entities.MaxJumps(p)
    end
end

---@param p table
function Sim:RemoveGroundContact(p)
    p.groundContacts = math.max(0, p.groundContacts - 1)
    if p.groundContacts == 0 then
        p.isGrounded = false
    end
end

---@param node Node
---@return table|nil
function Sim:FindSnowballByNode(node)
    if node == nil then return nil end
    local id = Util.VariantNum(node:GetVar("BallId"), 0)
    if id == 0 then return nil end
    return Entities.Snowballs[id]
end

---@param node Node
---@return table|nil
function Sim:FindPlayerByNode(node)
    if node == nil then return nil end
    local id = Util.VariantNum(node:GetVar("PlayerId"), 0)
    if id == 0 then return nil end
    return Entities.Players[id]
end

-- ============================================================================
-- 玩家管理
-- ============================================================================

---@param camp integer
---@param charId string
---@param isBot boolean
---@param slot integer
---@return table
function Sim:AddPlayer(camp, charId, isBot, slot)
    local p = Entities.CreatePlayer(self, {
        id = self.nextPlayerId,
        camp = camp,
        charId = charId,
        isBot = isBot,
        slot = slot,
    })
    self.nextPlayerId = self.nextPlayerId + 1
    if isBot then
        self.bots[p.id] = Bot.Create(p)
    end
    return p
end

--- 是否允许操作（倒计时与结算期间锁定）
---@return boolean
function Sim:CanControl()
    return self.state == STATE.Playing
end

-- ----------------------------------------------------------------------------
-- 射线查询
-- ----------------------------------------------------------------------------

---@param from Vector2
---@param to Vector2
---@return table|nil
function Sim:RaycastGround(from, to)
    if World.physics == nil then return nil end
    local res = World.physics:RaycastSingle(from, to, Settings.Group.World)
    if res == nil then return nil end
    if res.body == nil then return nil end
    return res
end

-- ============================================================================
-- 开局布置
-- ============================================================================

--- 双方基地各摆一摞帽子
function Sim:SpawnPiles()
    for _, b in ipairs(World.bases) do
        local n = Settings.Match.StartHatsPerBase
        for i = 0, n - 1 do
            local t = (i + 0.5) / n
            local x = Util.Lerp(b.minX + 0.7, b.maxX - 0.7, t)
            local y = b.minY + 0.6 + (i % 3) * 0.35
            Entities.CreateHat(self, x, y, b.camp)
        end
    end
end

--- 应用角色并进入倒数
---@param assignments? table<integer, string> playerId -> charId
function Sim:StartMatch(assignments)
    if self.state ~= STATE.Selecting then return end

    if assignments then
        for id, charId in pairs(assignments) do
            local p = Entities.Players[id]
            if p then
                p.charId = charId
                p.profile = Settings.GetCharacter(charId)
                p.jumpsLeft = Entities.MaxJumps(p)
                p.node:SetVar(Settings.VARS.CharId, Variant(charId))
                Entities.UpdateMoveSpeed(p)
            end
        end
    end

    self:SpawnPiles()
    self.state = STATE.Countdown
    self.countdown = Settings.Match.CountdownTime
    self.timeLeft = Settings.Match.Duration
    self.elapsed = 0
    self:SyncState(true)
    self:Emit("CountdownStart", {})
end

--- 重开一局：清掉所有实体，回到选角
function Sim:ResetMatch()
    for _, hat in pairs(Entities.Hats) do Entities.RemoveHat(self, hat) end
    for _, ball in pairs(Entities.Snowballs) do Entities.RemoveSnowball(self, ball) end

    for _, p in pairs(Entities.Players) do
        p.wornHats = {}
        p.isCharging = false
        p.chargeTime = 0
        p.hasSnowball = false
        p.isStunned = false
        p.stunTimer = 0
        p.nextThrowTime = 0
        p.jumpsLeft = Entities.MaxJumps(p)
        p.groundContacts = 0
        p.isGrounded = false
        p.input.moveX = 0
        p.input.jumpHeld = false
        p.input.chargeHeld = false
        Entities.UpdateMoveSpeed(p)

        local spawn = Settings.Level.TeamSpawns[p.camp][p.slot]
            or Settings.Level.Spawns[p.camp]
        p.node:SetPosition2D(spawn.x, spawn.y)
        p.body.linearVelocity = Vector2(0, 0)
    end

    self.state = STATE.Selecting
    self.countdown = Settings.Match.CountdownTime
    self.timeLeft = Settings.Match.Duration
    self.elapsed = 0
    self.suddenDeath = false
    self.blueScore = 0
    self.redScore = 0
    self.winner = 0
    self.reason = REASON.None
    self.winnerText = ""
    self.neutralTimer = Settings.Match.NeutralSpawnInterval
    self:SyncState(true)
end

-- ============================================================================
-- 状态同步
-- ============================================================================

---@param force? boolean
function Sim:SyncState(force)
    local n = self.stateNode
    if n == nil then return end
    n:SetVar("State", Variant(self.state))
    n:SetVar("Countdown", Variant(self.countdown))
    n:SetVar("TimeLeft", Variant(self.timeLeft))
    n:SetVar("BlueScore", Variant(self.blueScore))
    n:SetVar("RedScore", Variant(self.redScore))
    n:SetVar("SuddenDeath", Variant(self.suddenDeath))
    n:SetVar("Winner", Variant(self.winner))
    n:SetVar("Reason", Variant(self.reason))
    n:SetVar("WinnerText", Variant(self.winnerText))
end

-- ============================================================================
-- 主循环
-- ============================================================================

---@param dt number
function Sim:Update(dt)
    self.time = self.time + dt

    if self.state == STATE.Countdown then
        self.countdown = self.countdown - dt
        if self.countdown <= 0 then
            self.state = STATE.Playing
            self.countdown = 0
            self:Emit("Go", {})
        end
    elseif self.state == STATE.Playing then
        self.elapsed = self.elapsed + dt
        self.timeLeft = math.max(0, self.timeLeft - dt)
        self:TickNeutralHats(dt)
        self:CheckWin()
        if self.state == STATE.Playing and self.timeLeft <= 0 then
            self:OnTimeUp()
        end
    end

    -- AI 决策
    for _, bot in pairs(self.bots) do
        Bot.Update(self, bot, dt)
    end

    self:UpdatePlayers(dt)
    self:UpdateHats(dt)
    self:UpdateSnowballs(dt)
    self:UpdateJumpPads(dt)
    self:ScanBases(dt)
    self:SyncPlayers()
    self:SyncState(false)
end

-- ----------------------------------------------------------------------------
-- 玩家
-- ----------------------------------------------------------------------------

---@param p table
---@param dt number
function Sim:UpdatePlayer(p, dt)
    local controllable = self:CanControl() and not p.isStunned

    -- 眩晕计时
    if p.isStunned then
        p.stunTimer = p.stunTimer - dt
        if p.stunTimer <= 0 then
            p.isStunned = false
            Entities.UpdateMoveSpeed(p)
        end
    end

    -- 蓄力推进
    if p.isCharging then
        p.chargeTime = math.min(
            p.chargeTime + dt * p.profile.chargeMultiplier,
            Settings.Snowball.MaxChargeTime)
        if p.chargeTime >= Settings.Snowball.MinChargeTime then
            p.hasSnowball = true
        end
    end

    -- 蓄力输入：按下开始、松开投掷
    if controllable then
        if p.input.chargeHeld and not p.isCharging then
            Entities.BeginCharge(self, p)
        elseif not p.input.chargeHeld and p.isCharging then
            Entities.EndCharge(self, p)
        end
    elseif p.isCharging then
        Entities.CancelCharge(self, p)
    end

    -- 移动：速度控制（保持竖直速度）
    local v = p.body.linearVelocity
    if controllable then
        local h = Util.Clamp(p.input.moveX, -1, 1)
        p.body.linearVelocity = Vector2(h * Entities.EffectiveSpeed(p), v.y)
        if math.abs(h) > 0.01 then p.facing = Util.Sign(h) end

        -- 跳跃：按下瞬间触发
        local jump = p.input.jumpHeld
        if jump and not p.jumpHeldPrev and p.jumpsLeft > 0 then
            local cur = p.body.linearVelocity
            p.body.linearVelocity = Vector2(cur.x, Settings.Physics.PlayerJumpSpeed)
            p.body.awake = true
            p.jumpsLeft = p.jumpsLeft - 1
            p.isGrounded = false
            p.groundContacts = 0
            self:Emit("Jump", { playerId = p.id })
        end
        p.jumpHeldPrev = jump
    else
        p.body.linearVelocity = Vector2(0, v.y)
        p.jumpHeldPrev = false
    end

    -- 范围拾取
    p.pickUpTimer = p.pickUpTimer - dt
    if p.pickUpTimer <= 0 then
        p.pickUpTimer = Settings.Carry.PickUpInterval
        if controllable then self:PickUpInRange(p) end
    end

    -- 进入己方基地：身上的帽子全部入库
    if controllable and #p.wornHats > 0 then
        local pos = p.node.position2D
        if World.BaseCampAt(pos.x, pos.y) == p.camp then
            Entities.DropAllHats(self, p)
            self:Emit("Deposit", { playerId = p.id })
        end
    end

    if #p.wornHats > 0 then
        Entities.LockHats(p)
        Entities.UpdateMoveSpeed(p)
    end

    Entities.UpdateAnim(p, dt)
end

---@param dt number
function Sim:UpdatePlayers(dt)
    for _, p in pairs(Entities.Players) do
        self:UpdatePlayer(p, dt)
    end
end

---@param p table
function Sim:PickUpInRange(p)
    local px, py = p.node.position2D.x, p.node.position2D.y
    local r = Settings.Carry.PickUpRadius
    for _, hat in pairs(Entities.Hats) do
        if Entities.CanPickUpHat(p, hat) then
            local hp = hat.node.position2D
            if Util.DistSq(px, py, hp.x, hp.y) <= r * r then
                Entities.PickUpHat(self, p, hat)
            end
        end
    end
end

-- ----------------------------------------------------------------------------
-- 帽子
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:UpdateHats(dt)
    for _, hat in pairs(Entities.Hats) do
        if hat.cooldown > 0 then
            hat.cooldown = hat.cooldown - dt
        end

        if not hat.carried then
            -- 落地后按所在基地归属，离开基地即回到中立（不做延迟一帧的旧状态保留）
            local pos = hat.node.position2D
            local camp = World.BaseCampAt(pos.x, pos.y)
            hat.camp = (camp ~= 0) and camp or Settings.Camp.Middle

            -- 掉出地图兜底
            if pos.y < -12 then
                hat.node:SetPosition2D(0, 2)
                hat.body.linearVelocity = Vector2(0, 0)
            end
        end
    end
end

-- ----------------------------------------------------------------------------
-- 雪球
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:UpdateSnowballs(dt)
    local toRemove = {}
    for _, ball in pairs(Entities.Snowballs) do
        ball.age = ball.age + dt

        -- 出手后放开与玩家的碰撞
        if ball.armTimer > 0 then
            ball.armTimer = ball.armTimer - dt
            if ball.armTimer <= 0 then
                ball.shape.maskBits = Settings.Group.World + Settings.Group.Player
            end
        end

        if ball.age >= Settings.Snowball.AutoDestroyTime or ball.hasHit then
            table.insert(toRemove, ball)
        end
    end
    for _, ball in ipairs(toRemove) do
        Entities.RemoveSnowball(self, ball)
    end
end

---@param ball table
---@param otherNode Node
function Sim:OnSnowballContact(ball, otherNode)
    if ball.hasHit then return end
    ball.hasHit = true

    local target = self:FindPlayerByNode(otherNode)
    if target and target.id ~= ball.ownerId then
        local stun = Entities.SnowballStun(ball)
        local dropped = Entities.OnHitBySnowball(self, target, stun)
        local tp = target.node.position2D
        self:Emit("HitPlayer", {
            x = tp.x, y = tp.y,
            targetId = target.id,
            dropped = dropped,
            camp = target.camp,
        })
        return
    end

    -- 打到地面 / 自己：只留一团雪花
    local bp = ball.node.position2D
    self:Emit("HitGround", { x = bp.x, y = bp.y })
end

-- ----------------------------------------------------------------------------
-- 跳板
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:UpdateJumpPads(dt)
    local J = Settings.JumpPad
    for _, pad in ipairs(World.jumpPads) do
        if pad.cooldown > 0 then pad.cooldown = pad.cooldown - dt end
        if pad.animT >= 0 then
            pad.animT = pad.animT + dt / 0.32
            if pad.animT >= 1 then pad.animT = -1 end
        end

        if pad.cooldown <= 0 and self:CanControl() then
            local cx = pad.x + J.DetectOffset.x
            local cy = pad.y + J.DetectOffset.y
            local hw, hh = J.DetectSize.x * 0.5, J.DetectSize.y * 0.5

            for _, p in pairs(Entities.Players) do
                local pos = p.node.position2D
                if math.abs(pos.x - cx) <= hw and math.abs(pos.y - cy) <= hh then
                    -- 上升途中不重复弹，避免连弹把人顶飞出屏幕
                    if p.body.linearVelocity.y <= 1.0 then
                        Entities.Launch(p, Entities.LaunchSpeedForHeight(J.LaunchHeight))
                        pad.cooldown = J.Cooldown
                        pad.animT = 0
                        self:Emit("Boing", { x = pad.x, y = pad.y })
                        break
                    end
                end
            end
        end
    end
end

-- ----------------------------------------------------------------------------
-- 比分：基地里实际躺着几顶己方帽子
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:ScanBases(dt)
    self.baseScanTimer = self.baseScanTimer - dt
    if self.baseScanTimer > 0 then return end
    self.baseScanTimer = 0.12

    local blue, red = 0, 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried then
            if hat.camp == Settings.Camp.Blue then blue = blue + 1 end
            if hat.camp == Settings.Camp.Red then red = red + 1 end
        end
    end

    if blue ~= self.blueScore then
        local delta = blue - self.blueScore
        self.blueScore = blue
        if delta > 0 and self.state == STATE.Playing then
            self:Emit("Score", { camp = Settings.Camp.Blue, delta = delta })
        end
    end
    if red ~= self.redScore then
        local delta = red - self.redScore
        self.redScore = red
        if delta > 0 and self.state == STATE.Playing then
            self:Emit("Score", { camp = Settings.Camp.Red, delta = delta })
        end
    end
end

-- ----------------------------------------------------------------------------
-- 中立帽刷新
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:TickNeutralHats(dt)
    self.neutralTimer = self.neutralTimer - dt
    if self.neutralTimer > 0 then return end
    self.neutralTimer = Settings.Match.NeutralSpawnInterval

    local alive = 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.camp == Settings.Camp.Middle then
            alive = alive + 1
        end
    end
    if alive >= Settings.Match.MaxNeutralHats then return end

    local sp = Util.Pick(Settings.Level.NeutralSpawns)
    if sp == nil then return end
    Entities.CreateHat(self,
        sp.x + Util.Random(-0.6, 0.6),
        sp.y + 0.4,
        Settings.Camp.Middle)
end

-- ----------------------------------------------------------------------------
-- 胜负
-- ----------------------------------------------------------------------------

function Sim:CheckWin()
    if self.suddenDeath then
        if self.blueScore ~= self.suddenBlue or self.redScore ~= self.suddenRed then
            local winner = self.blueScore > self.redScore
                and Settings.Camp.Blue or Settings.Camp.Red
            self:EndGame(winner, REASON.SuddenDeath)
        end
        return
    end

    if self.elapsed < Settings.Match.EmptyBaseGrace then return end

    if self.blueScore <= 0 and self.redScore > 0 then
        self:EndGame(Settings.Camp.Red, REASON.CleanSweep)
    elseif self.redScore <= 0 and self.blueScore > 0 then
        self:EndGame(Settings.Camp.Blue, REASON.CleanSweep)
    end
end

function Sim:OnTimeUp()
    if self.blueScore == self.redScore then
        self:EnterSuddenDeath()
    else
        local winner = self.blueScore > self.redScore
            and Settings.Camp.Blue or Settings.Camp.Red
        self:EndGame(winner, REASON.Score)
    end
end

function Sim:EnterSuddenDeath()
    self.suddenDeath = true
    self.timeLeft = Settings.Match.SuddenDeathTime
    self.suddenBlue = self.blueScore
    self.suddenRed = self.redScore
    self.winnerText = "加时：金帽"

    -- 场中刷一顶金帽，先进库者胜
    Entities.CreateHat(self, 0, 3.0, Settings.Camp.Middle, { golden = true })
    self:Emit("SuddenDeath", {})
end

---@param winner integer
---@param reason integer
function Sim:EndGame(winner, reason)
    if self.state == STATE.GameOver then return end
    self.state = STATE.GameOver
    self.reason = reason
    self.winner = winner

    local camp = winner == Settings.Camp.Blue and "蓝方" or "红方"
    if reason == REASON.CleanSweep then
        self.winnerText = camp .. "清空对手！"
    elseif reason == REASON.SuddenDeath then
        self.winnerText = camp .. "金帽制胜！"
    else
        self.winnerText = camp .. "获胜！"
    end
    self:Emit("GameOver", { winner = winner, reason = reason })
end

-- ----------------------------------------------------------------------------
-- 玩家状态同步到节点 Vars
-- ----------------------------------------------------------------------------

function Sim:SyncPlayers()
    local V = Settings.VARS
    for _, p in pairs(Entities.Players) do
        local n = p.node
        if p.sync.facing ~= p.facing then
            p.sync.facing = p.facing
            n:SetVar(V.Facing, Variant(p.facing))
        end
        if p.sync.hats ~= #p.wornHats then
            p.sync.hats = #p.wornHats
            n:SetVar(V.Hats, Variant(#p.wornHats))
        end
        if p.sync.stunned ~= p.isStunned then
            p.sync.stunned = p.isStunned
            n:SetVar(V.Stunned, Variant(p.isStunned))
        end
        if p.sync.charging ~= p.isCharging then
            p.sync.charging = p.isCharging
            n:SetVar(V.Charging, Variant(p.isCharging))
        end
        local ratio = Entities.ChargeRatio(p)
        if p.sync.charge ~= ratio then
            p.sync.charge = ratio
            n:SetVar(V.Charge, Variant(ratio))
        end
        if p.sync.anim ~= p.anim then
            p.sync.anim = p.anim
            n:SetVar("Anim", Variant(p.anim))
        end
        if p.sync.grounded ~= p.isGrounded then
            p.sync.grounded = p.isGrounded
            n:SetVar("Grounded", Variant(p.isGrounded))
        end
        -- 瞄准方向（客户端画抛物线预览用）
        if p.isCharging then
            local ax, ay = Entities.AimDirection(p)
            n:SetVar("AimX", Variant(ax))
            n:SetVar("AimY", Variant(ay))
            n:SetVar("ThrowSpeed", Variant(Entities.ThrowSpeed(p)))
        end
    end

    -- 帽子
    for _, hat in pairs(Entities.Hats) do
        local n = hat.node
        if hat.sync.camp ~= hat.camp then
            hat.sync.camp = hat.camp
            n:SetVar(Settings.VARS.HatCamp, Variant(hat.camp))
        end
        if hat.sync.carried ~= hat.carried then
            hat.sync.carried = hat.carried
            n:SetVar(Settings.VARS.Carried, Variant(hat.carried))
        end
        if hat.sync.owner ~= hat.owner then
            hat.sync.owner = hat.owner
            n:SetVar(Settings.VARS.Owner, Variant(hat.owner))
        end
    end
end

return Sim
