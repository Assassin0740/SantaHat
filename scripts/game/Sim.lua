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
    self.hitStop = 0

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

--- 双方基地各摆一摞帽子（直接按 BaseHatPile 的槽位摆放）
function Sim:SpawnPiles()
    local P = Settings.Pile
    for _, b in ipairs(World.bases) do
        local blue = (b.camp == Settings.Camp.Blue)
        local inward = blue and 1 or -1
        local anchorX = blue and (b.minX + P.WallInset) or (b.maxX - P.WallInset)
        local baseY = b.minY + P.BottomOffset

        b.pileOrder = {}
        b.pileTimer = 0
        for i = 0, Settings.Match.StartHatsPerBase - 1 do
            local col = math.floor(i / P.ColumnCapacity)
            local row = i % P.ColumnCapacity
            local hat = Entities.CreateHat(self,
                anchorX + inward * col * P.ColumnSpacing,
                baseY + row * P.StepY, b.camp)
            table.insert(b.pileOrder, hat.id)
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
        p.invulnTimer = 0
        p.stats = { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 }
        p.nextThrowTime = 0
        p.jumpsLeft = Entities.MaxJumps(p)
        p.groundContacts = 0
        p.isGrounded = false
        p.jumpBuffer = 0
        p.jumpCut = false
        p.input.moveX = 0
        p.input.jumpHeld = false
        p.input.chargeHeld = false
        p.carryCap = nil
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

--- 战绩同步：每 0.5 秒把所有人的数据打成一条字符串放进节点 Vars
--- 客户端不跑逻辑，只能靠这个渲染结算排行
---@param force? boolean
function Sim:SyncStats(force)
    if not force then
        self.statsTimer = (self.statsTimer or 0) - self.lastDt
        if self.statsTimer > 0 then return end
    end
    self.statsTimer = 0.5

    local n = self.stateNode
    if n == nil then return end

    local parts = {}
    for id, p in pairs(Entities.Players) do
        local s = p.stats
        parts[#parts + 1] = string.format("%d,%s,%d,%d,%d,%d,%d,%d",
            id, p.charId, p.camp, p.isBot and 1 or 0,
            s.stolen, s.deposited, s.hits, s.hitTaken)
    end
    table.sort(parts)
    n:SetVar("Stats", Variant(table.concat(parts, ";")))
end

-- ============================================================================
-- 主循环
-- ============================================================================

---@param dt number
function Sim:Update(dt)
    dt = Util.ClampDt(dt)
    -- 命中顿帧：短暂冻结整个模拟（对应原工程 GameManager.HitStop 的 timeScale = 0.05）
    if self.hitStop > 0 then
        self.hitStop = self.hitStop - dt
        return
    end

    self.time = self.time + dt
    self.lastDt = dt

    if self.state == STATE.Countdown then
        local before = math.ceil(self.countdown)
        self.countdown = self.countdown - dt
        local after = math.ceil(self.countdown)
        if self.countdown <= 0 then
            self.state = STATE.Playing
            self.countdown = 0
            self:Emit("Go", {})
        elseif after ~= before and after > 0 then
            self:Emit("CountdownTick", { n = after })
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
    self:UpdatePiles(dt)
    self:UpdateSnowballs(dt)
    self:UpdateJumpPads(dt)
    self:ScanBases(dt)
    self:SyncPlayers()
    self:SyncState(false)
    self:SyncStats(false)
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
    if p.invulnTimer > 0 then p.invulnTimer = p.invulnTimer - dt end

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

    -- 移动：带加速度的速度控制（保持竖直速度）
    local P = Settings.Physics
    local v = p.body.linearVelocity
    if controllable then
        local h = Util.Clamp(p.input.moveX, -1, 1)
        local target = h * Entities.EffectiveSpeed(p)
        local accel
        if not p.isGrounded then
            accel = P.AirAccel                       -- 空中控制力弱
        elseif math.abs(h) < 0.01 then
            accel = P.GroundDecel                    -- 松手：快速刹停
        elseif h * v.x < -0.01 then
            accel = P.GroundAccel * P.TurnBoost      -- 反向：加速掉头
        else
            accel = P.GroundAccel
        end
        p.body.linearVelocity = Vector2(Util.MoveTowards(v.x, target, accel * dt), v.y)
        if math.abs(h) > 0.01 then p.facing = Util.Sign(h) end

        -- 跳跃：按下瞬间触发；带缓冲，落地前按的也算数
        local jump = p.input.jumpHeld
        if jump and not p.jumpHeldPrev then
            p.jumpBuffer = P.JumpBuffer
        else
            p.jumpBuffer = math.max(0, p.jumpBuffer - dt)
        end
        p.jumpHeldPrev = jump

        if p.jumpBuffer > 0 and p.jumpsLeft > 0 then
            local cur = p.body.linearVelocity
            p.body.linearVelocity = Vector2(cur.x, P.PlayerJumpSpeed)
            p.body.awake = true
            p.jumpsLeft = p.jumpsLeft - 1
            p.isGrounded = false
            p.groundContacts = 0
            p.jumpBuffer = 0
            p.jumpCut = true
            local jp = p.node.position2D
            self:Emit("Jump", { playerId = p.id, x = jp.x, y = jp.y })
        end

        -- 可变跳高：上升途中松开跳跃键就把上升速度压低，小跳更跟手
        if p.jumpCut then
            local cur = p.body.linearVelocity
            if cur.y <= 0 then
                p.jumpCut = false                      -- 过了最高点，不再截断
            elseif not jump then
                p.body.linearVelocity = Vector2(cur.x, cur.y * P.JumpCutFactor)
                p.jumpCut = false
            end
        end
    else
        -- 眩晕 / 非对局阶段：平滑刹停。眩晕时减速很慢，让击退能滑出一段
        local decel = p.isStunned and P.StunDecel or P.GroundDecel
        p.body.linearVelocity = Vector2(Util.MoveTowards(v.x, 0, decel * dt), v.y)
        p.jumpHeldPrev = false
        p.jumpBuffer = 0
        p.jumpCut = false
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
            local n = Entities.DropAllHats(self, p)
            p.stats.deposited = p.stats.deposited + n
            self:Emit("Deposit", { playerId = p.id, dropped = n, x = pos.x, y = pos.y })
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

--- 范围拾取：每个检测间隔（0.1s）只捡最近的一顶。
--- 原工程是一口全捡，3v3 下一个人冲进对面基地 0.1s 就能把整摞吸走、瞬间触发清空判负；
--- 改为逐顶拾取后 5 顶需要 0.5s，防守方和雪球才有反应时间。
---@param p table
function Sim:PickUpInRange(p)
    local px, py = p.node.position2D.x, p.node.position2D.y
    local r = Settings.Carry.PickUpRadius
    local r2 = r * r
    local best, bestD = nil, r2
    for _, hat in pairs(Entities.Hats) do
        if Entities.CanPickUpHat(p, hat) then
            local hp = hat.node.position2D
            local d = Util.DistSq(px, py, hp.x, hp.y)
            if d <= bestD then
                bestD = d
                best = hat
            end
        end
    end
    if best ~= nil then
        Entities.PickUpHat(self, p, best)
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
-- 帽堆（对应 BaseHatPile.cs）
-- ----------------------------------------------------------------------------

--- 把基地里属于自己的帽子吸到靠墙一侧叠成一摞，堆得越高说明分数越高
--- 只接管位置，不改计分规则：比分仍由 ScanBases 统计基地里的己方帽子
---@param dt number
function Sim:UpdatePiles(dt)
    local P = Settings.Pile

    for _, hat in pairs(Entities.Hats) do
        hat.inPile = false
    end

    for _, b in ipairs(World.bases) do
        b.pileOrder = b.pileOrder or {}
        b.pileTimer = (b.pileTimer or 0) - dt

        if b.pileTimer <= 0 then
            b.pileTimer = P.RefreshInterval

            -- 收集基地里属于该阵营、没被背着的帽子
            local present = {}
            for _, hat in pairs(Entities.Hats) do
                if not hat.carried and hat.camp == b.camp and hat.node ~= nil then
                    local pos = hat.node.position2D
                    if pos.x >= b.minX and pos.x <= b.maxX
                        and pos.y >= b.minY and pos.y <= b.maxY then
                        present[hat.id] = true
                    end
                end
            end

            -- 已经不在基地 / 被抢走的移出队列
            for i = #b.pileOrder, 1, -1 do
                if not present[b.pileOrder[i]] then
                    table.remove(b.pileOrder, i)
                end
            end

            -- 新入库的排到队尾（= 堆顶）；按 id 升序保证顺序稳定
            local fresh = {}
            for id in pairs(present) do
                local found = false
                for _, v in ipairs(b.pileOrder) do
                    if v == id then found = true break end
                end
                if not found then table.insert(fresh, id) end
            end
            table.sort(fresh)
            for _, id in ipairs(fresh) do
                table.insert(b.pileOrder, id)
            end
        end

        local blue = (b.camp == Settings.Camp.Blue)
        local inward = blue and 1 or -1
        local anchorX = blue and (b.minX + P.WallInset) or (b.maxX - P.WallInset)
        local baseY = b.minY + P.BottomOffset

        for i, id in ipairs(b.pileOrder) do
            local hat = Entities.Hats[id]
            if hat ~= nil and hat.node ~= nil and not hat.carried then
                local col = math.floor((i - 1) / P.ColumnCapacity)
                local row = (i - 1) % P.ColumnCapacity
                local tx = anchorX + inward * col * P.ColumnSpacing
                local ty = baseY + row * P.StepY

                local pos = hat.node.position2D
                local dx, dy = tx - pos.x, ty - pos.y
                local dist = math.sqrt(dx * dx + dy * dy)
                -- 入库时"飞"进帽堆：离得远就快一点，贴近后收敛
                local step = P.MoveSpeed * Util.Clamp(dist, 0.35, 1.6) * dt

                hat.body.bodyType = BT_KINEMATIC
                hat.body.linearVelocity = Vector2(0, 0)

                if dist <= step or dist < 0.001 then
                    hat.node:SetPosition2D(tx, ty)
                else
                    hat.node:SetPosition2D(pos.x + dx / dist * step, pos.y + dy / dist * step)
                end
                hat.inPile = true
            end
        end
    end

    -- 离开帽堆的帽子（被抢走 / 掉出基地）恢复动态刚体
    for _, hat in pairs(Entities.Hats) do
        if not hat.inPile and not hat.carried
            and hat.body ~= nil and hat.body.bodyType == BT_KINEMATIC then
            hat.body.bodyType = BT_DYNAMIC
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
        local H = Settings.Hit

        -- 无敌帧内：雪球只是碎掉，不会把人砸到起不来
        if target.invulnTimer > 0 then
            local bp0 = ball.node.position2D
            self:Emit("HitGround", { x = bp0.x, y = bp0.y })
            return
        end

        local stun = Entities.SnowballStun(ball)
        local dropped = Entities.OnHitBySnowball(self, target, stun)
        target.invulnTimer = H.InvulnerableTime
        target.stats.hitTaken = target.stats.hitTaken + 1
        local owner = Entities.Players[ball.ownerId]
        if owner then owner.stats.hits = owner.stats.hits + 1 end

        -- 击退：沿雪球飞行方向把人打飞
        local bv = ball.body.linearVelocity
        local len = math.sqrt(bv.x * bv.x + bv.y * bv.y)
        local kx = len > 0.01 and (bv.x / len) or (target.facing * -1)
        target.body.linearVelocity = Vector2(kx * H.Knockback, H.KnockbackUp)
        target.body.awake = true

        local tp = target.node.position2D
        self:Emit("HitPlayer", {
            x = tp.x, y = tp.y,
            targetId = target.id,
            playerId = ball.ownerId,
            dropped = dropped,
            camp = target.camp,
            power = Util.Clamp01(ball.ratio or 0),
        })
        self.hitStop = H.HitStopDuration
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

            local B = Settings.PlayerBody
            for _, p in pairs(Entities.Players) do
                local pos = p.node.position2D
                -- 按碰撞体 AABB 判重叠（与 Unity OverlapBoxAll 查 Player 碰撞体一致）；
                -- 只拿节点坐标判会漏掉站在跳板上的玩家（节点中心比检测框高一点）
                local pcx = pos.x + B.OffsetX
                local pcy = pos.y + B.OffsetY
                local phw, phh = B.Width * 0.5, B.Height * 0.5
                if math.abs(pcx - cx) <= hw + phw and math.abs(pcy - cy) <= hh + phh then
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

    -- 清空对手：场上【所有】帽子都躺在己方基地里（含中立帽、对方背在身上的，一顶不剩）。
    -- 原工程判据只是「对手基地为 0 且自己 >0」，3v3 里开局 8 秒被抢光基地就会直接判负，
    -- 90 秒的对局 9 秒结束；收紧成真正的「清空」后，胜负主要由 90 秒计时与比分决定。
    local allBlue, allRed, any = true, true, false
    for _, hat in pairs(Entities.Hats) do
        any = true
        if hat.carried or hat.camp ~= Settings.Camp.Blue then allBlue = false end
        if hat.carried or hat.camp ~= Settings.Camp.Red then allRed = false end
    end
    if any and allRed then
        self:EndGame(Settings.Camp.Red, REASON.CleanSweep)
    elseif any and allBlue then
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
    self:SyncStats(true)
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
        local inv = p.invulnTimer > 0
        if p.sync.invuln ~= inv then
            p.sync.invuln = inv
            n:SetVar("Invuln", Variant(inv))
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
