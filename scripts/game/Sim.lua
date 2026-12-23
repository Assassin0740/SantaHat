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

-- 对局状态
local STATE = { Selecting = 0, Countdown = 1, Playing = 2, GameOver = 3 }
local REASON = { None = 0, Score = 1, CleanSweep = 2, SuddenDeath = 3, BrawlTime = 4 }

Sim.STATE = STATE
Sim.REASON = REASON

--- 按模式取对局配置（team=3v3 / duel=单挑 / brawl=乱斗）
---@param mode string
---@return table
local function MatchCfgFor(mode)
    if mode == "duel" then return Settings.Duel end
    if mode == "brawl" then return Settings.Brawl end
    return Settings.Match
end

-- ============================================================================
-- 构造
-- ============================================================================

---@param opts table { netMode, scene }
---@return table
function Sim.Create(opts)
    local self = {}
    for k, v in pairs(Sim) do self[k] = v end
    self.netMode = opts.netMode or LOCAL
    self.mode = opts.mode or "team"
    self.matchCfg = MatchCfgFor(self.mode)
    self.scene = opts.scene
    self.time = 0

    self.state = STATE.Selecting
    self.countdown = self.matchCfg.CountdownTime
    self.timeLeft = self.matchCfg.Duration
    self.elapsed = 0
    self.suddenDeath = false
    self.suddenBlue = 0
    self.suddenRed = 0
    self.blueScore = 0
    self.redScore = 0
    self.winner = 0
    self.reason = REASON.None
    self.winnerText = ""

    self.neutralTimer = self.matchCfg.NeutralSpawnInterval
    self.baseScanTimer = 0
    self.hitStop = 0

    self.bots = {}
    self.attractBots = {}    -- 选角页背景演示时本地席位的 AI（正式对局不参与）
    self.attract = false     -- 选角页背景 AI 演示对局
    self.attractTimer = 0
    self.tutorial = false    -- 新手教程关卡：AI 全部待机，不干扰教学步骤
    self.attractDuration = 26
    self.footShapes = {}     -- shape -> player
    self.bumpCooldowns = {}  -- 玩家顶撞配对冷却：key="minId:maxId" -> 到期时间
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

    -- 雪球命中 / 雪球对撞
    local ballA = self:FindSnowballByNode(nodeA)
    local ballB = self:FindSnowballByNode(nodeB)
    if ballA ~= nil and ballB ~= nil then
        self:ResolveSnowballClash(ballA, ballB)
        return
    end
    local ball = ballA or ballB
    if ball and not ball.hasHit then
        local otherNode = (ballA ~= nil) and nodeB or nodeA
        self:OnSnowballContact(ball, otherNode)
    end
    -- 玩家互相顶撞（身体碰撞）
    local playerA = self:FindPlayerByNode(nodeA)
    local playerB = self:FindPlayerByNode(nodeB)
    if playerA ~= nil and playerB ~= nil then
        self:OnPlayerBump(playerA, playerB)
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

--- 玩家互相顶撞：双方按相对速度互推，轻震屏 / 短顿帧 / 粒子 / 音效。
--- 防滥用：配对冷却 + 接近速度阈值 + 背帽稳定性；不眩晕、不掉帽、不刷无敌帧。
---@param p table
---@param q table
function Sim:OnPlayerBump(p, q)
    local I = Settings.Impact
    if not self:CanControl() then return end
    if p == nil or q == nil or p.id == q.id then return end
    if p.invulnTimer > 0 or q.invulnTimer > 0 then return end
    local key = p.id < q.id and (p.id .. ":" .. q.id) or (q.id .. ":" .. p.id)
    local cd = self.bumpCooldowns[key]
    if cd ~= nil and self.time < cd then return end
    local pa, qa = p.node.position2D, q.node.position2D
    local pv, qv = p.body.linearVelocity, q.body.linearVelocity
    local dx, dy = qa.x - pa.x, qa.y - pa.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1e-4 then dx, dy, len = 1.0, 0.0, 1.0 end
    dx, dy = dx / len, dy / len
    -- 接近速度 = (vp - vq)·n，n 为 p→q 单位向量：两人相向而行时为正，互相远离时为负。
    -- （原先这里多写了一个负号，导致顶撞判定永远不成立，BodyBump / 击退 / 顿帧全部失效。）
    local vRelX, vRelY = pv.x - qv.x, pv.y - qv.y
    local closing = vRelX * dx + vRelY * dy
    if closing < I.MinRelativeSpeed then return end
    local friendly = p.camp == q.camp
    local function Resistance(pl)
        local hats = #(pl.wornHats or {})
        local stab = 1 / (1 + hats * I.StabilityPerHat)
        local taken = pl.profile.knockbackTakenMultiplier or 1.0
        return stab * taken
    end
    local rp, rq = Resistance(p), Resistance(q)
    local kb = I.Knockback * (friendly and I.FriendlyKnockbackScale or 1.0)
    p.body.linearVelocity = Vector2(-dx * kb * rp, I.KnockbackUp * rp)
    q.body.linearVelocity = Vector2(dx * kb * rq, I.KnockbackUp * rq)
    p.body.awake = true
    q.body.awake = true
    self.bumpCooldowns[key] = self.time + I.Cooldown
    local mx, my = (pa.x + qa.x) * 0.5, (pa.y + qa.y) * 0.5
    local power = Util.Clamp01(closing / 8.0)
    self:Emit("BodyBump", {
        x = mx, y = my,
        playerId = p.id, targetId = q.id,
        camp = q.camp,
        power = power,
        n = friendly and 1 or 0,
    })
    self.hitStop = math.max(self.hitStop, I.HitStopDuration)
end

-- ============================================================================
-- 玩家管理
-- ============================================================================

---@param camp integer
---@param charId string
---@param isBot boolean
---@param slot integer
---@return table
function Sim:AddPlayer(camp, charId, isBot, slot, role)
    local p = Entities.CreatePlayer(self, {
        id = self.nextPlayerId,
        camp = camp,
        charId = charId,
        isBot = isBot,
        slot = slot,
    })
    self.nextPlayerId = self.nextPlayerId + 1
    if isBot then
        self.bots[p.id] = Bot.Create(p, { role = role })
    end
    return p
end

--- 是否允许操作（倒计时与结算期间锁定；背景演示局也允许 AI 驱动）
---@return boolean
function Sim:CanControl()
    return self.state == STATE.Playing or (self.attract == true and self.state == STATE.Selecting)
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

--- 双方基地各放一批真实物理帽子：基地内错开下落并带随机初速度，
--- 帽子有体积，会互相碰撞、撞挡墙/地面弹跳，不再吸成整齐的一摞塔。
function Sim:SpawnBaseHats()
    local H = Settings.HatBody
    local r = H.ColliderHalf or 0.42
    local gap = 0.04
    local minDist = r * 2 + gap
    local floorY = World.GroundTop() + r + 0.02
    for _, b in ipairs(World.bases) do
        local minCX = b.minX + r + 0.02
        local maxCX = b.maxX - r - 0.02
        local placed = {}
        for i = 1, self.matchCfg.StartHatsPerBase do
            local x, y
            for _ = 1, 60 do
                x = Util.Random(minCX, maxCX)
                y = Util.Random(floorY, floorY + 1.8)
                local ok = true
                for _, q in ipairs(placed) do
                    local dx, dy = x - q.x, y - q.y
                    if dx * dx + dy * dy < minDist * minDist then
                        ok = false
                        break
                    end
                end
                if ok then break end
            end
            local hat = Entities.CreateHat(self, x, y, b.camp)
            -- 给一点水平初速度，让帽子在基地里真实碰撞、滚动后自然停稳
            hat.body.linearVelocity = Vector2(Util.Random(-1.1, 1.1), Util.Random(0.2, 1.0))
            hat.body.awake = true
            placed[#placed + 1] = { x = x, y = y }
        end
    end
end

--- 乱斗：在固定刷新点生成一顶「悬空上下浮动」的中立帽
---@param sp table { x, y, amp?, speed?, phase? }
---@return table
function Sim:SpawnBrawlHoverHat(sp)
    local B = Settings.Brawl
    return Entities.CreateHat(self, sp.x, sp.y, Settings.Camp.Middle, {
        hover = {
            baseY = sp.y,
            amp = sp.amp or B.HoverAmp,
            speed = sp.speed or B.HoverSpeed,
            phase = sp.phase or Util.Random(0, math.pi * 2),
        },
    })
end

--- 乱斗开局：从刷新点里随机挑不重复的若干点，摆上开局悬空帽
function Sim:SpawnBrawlHats()
    local L = World.Level()
    local points = L.HatSpawns or L.NeutralSpawns or {}
    local pool = {}
    for i, sp in ipairs(points) do pool[i] = sp end
    local want = math.min(self.matchCfg.StartHats or 6, #pool)
    for _ = 1, want do
        if #pool == 0 then break end
        local sp = table.remove(pool, Util.RandomInt(1, #pool))
        self:SpawnBrawlHoverHat(sp)
    end
end

--- 乱斗散帽刷新：场上未佩戴的帽子不足上限时，在空着的悬空点刷一顶新的
---@param dt number
function Sim:TickBrawlHats(dt)
    self.neutralTimer = self.neutralTimer - dt
    if self.neutralTimer > 0 then return end
    self.neutralTimer = self.matchCfg.NeutralSpawnInterval

    local alive = 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried then alive = alive + 1 end
    end
    if alive >= self.matchCfg.MaxNeutralHats then return end

    local L = World.Level()
    local points = L.HatSpawns or L.NeutralSpawns or {}
    local pool = {}
    for _, sp in ipairs(points) do
        local ok = true
        for _, hat in pairs(Entities.Hats) do
            if not hat.carried and hat.node ~= nil then
                local hp = hat.node.position2D
                if math.abs(hp.x - sp.x) < 1.0 and math.abs(hp.y - sp.y) < 2.0 then
                    ok = false
                    break
                end
            end
        end
        if ok then pool[#pool + 1] = sp end
    end
    local sp = Util.Pick(pool)
    if sp ~= nil then
        self:SpawnBrawlHoverHat(sp)
    end
end

--- 乱斗计分：按双方所有玩家当前「佩戴在头上的帽子总数」计分
function Sim:RefreshBrawlScores()
    local blue, red = 0, 0
    for _, p in pairs(Entities.Players) do
        local n = #(p.wornHats or {})
        if p.camp == Settings.Camp.Blue then
            blue = blue + n
        elseif p.camp == Settings.Camp.Red then
            red = red + n
        end
    end
    self.blueScore = blue
    self.redScore = red
end

--- 应用角色并进入倒数
---@param assignments? table<integer, string> playerId -> charId
---@param opts? table { tutorial?: boolean } 新手教程关卡：AI 待机不干扰教学
function Sim:StartMatch(assignments, opts)
    if self.state ~= STATE.Selecting then return end
    self.tutorial = (opts ~= nil and opts.tutorial == true)

    -- 开局补满生命并清掉倒地/复活状态。
    -- RebuildRoster 新建的玩家 hp 初值是 0（Entities.CreatePlayer），而 StartMatch 以前不重置，
    -- 导致正式对局（单机与联机）开局全员 0 血：第一发雪球直接把 hp 打到 0 立刻倒地。
    -- ResetMatch / StartAttract 走 ClearEntitiesAndResetPlayers 会重置，唯独这条开局路径漏了。
    for _, p in pairs(Entities.Players) do
        p.hp = Settings.Health.MaxHP
        p.isDown = false
        p.respawnTimer = 0
        p.respawnInvuln = 0
        p.invulnTimer = 0
    end

    if assignments then
        for id, charId in pairs(assignments) do
            local p = Entities.Players[id]
            if p then
                p.charId = charId
                p.profile = Settings.GetCharacter(charId)
                p.jumpsLeft = Entities.MaxJumps(p)
                p.sprintTime = 0
                p.node:SetVar(Settings.VARS.CharId, Variant(charId))
                Entities.UpdateMoveSpeed(p)
            end
        end
    end

    -- 乱斗模式：开局直接在场内悬空刷若干顶帽子（没有基地）
    if self.mode == "brawl" then
        self.blueScore = 0
        self.redScore = 0
        self:SpawnBrawlHats()
    else
        self:SpawnBaseHats()
    end
    self.neutralTimer = self.matchCfg.NeutralSpawnInterval or 8.0
    self.state = STATE.Countdown
    self.countdown = self.matchCfg.CountdownTime
    self.timeLeft = self.matchCfg.Duration
    self.elapsed = 0
    self:SyncState(true)
    self:Emit("CountdownStart", {})
end

--- 清掉所有帽子/雪球并重置 6 名玩家状态与出生点（ResetMatch 与背景演示共用）
function Sim:ClearEntitiesAndResetPlayers()
    for _, hat in pairs(Entities.Hats) do Entities.RemoveHat(self, hat) end
    for _, ball in pairs(Entities.Snowballs) do Entities.RemoveSnowball(self, ball) end

    for _, p in pairs(Entities.Players) do
        p.wornHats = {}
        p.isCharging = false
        p.chargeTime = 0
        p.hasSnowball = false
        p.chargeFull = false
        p.isStunned = false
        p.stunTimer = 0
        p.invulnTimer = 0
        p.isDown = false
        p.respawnTimer = 0
        p.respawnInvuln = 0
        p.hp = Settings.Health.MaxHP
        p.stats = { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 }
        p.nextThrowTime = 0
        p.jumpsLeft = Entities.MaxJumps(p)
        -- 不手动清零 groundContacts/isGrounded：出生点都在地面上，传送后脚底传感器与地面的接触
        -- 可能一直持续（Box2D 不再触发 BeginContact），若这里清零会让所有人在开局直到首次起跳
        -- 都处于 isGrounded=false 的空中模式（弱加速度、无转身加速，操作发飘发慢）。
        p.jumpBuffer = 0
        p.jumpCut = false
        p.sprintTime = 0
        p.input.moveX = 0
        p.input.jumpHeld = false
        p.input.chargeHeld = false
        p.input.aimX = nil
        p.input.aimY = nil
        p.carryCap = nil
        Entities.UpdateMoveSpeed(p)

        local L = World.Level()
        local spawn = L.TeamSpawns[p.camp][p.slot]
            or L.Spawns[p.camp]
        p.node:SetPosition2D(spawn.x, spawn.y)
        p.body.linearVelocity = Vector2(0, 0)
    end
    self.bumpCooldowns = {}
end

--- 重开一局：清掉所有实体，回到选角
function Sim:ResetMatch()
    self:ClearEntitiesAndResetPlayers()
    self.attract = false
    self.attractTimer = 0
    self.attractBots = {}
    self.tutorial = false

    self.state = STATE.Selecting
    self.countdown = self.matchCfg.CountdownTime
    self.timeLeft = self.matchCfg.Duration
    self.elapsed = 0
    self.suddenDeath = false
    self.blueScore = 0
    self.redScore = 0
    self.winner = 0
    self.reason = REASON.None
    self.winnerText = ""
    self.neutralTimer = self.matchCfg.NeutralSpawnInterval
    self:SyncState(true)
end

-- ============================================================================
-- 选角页背景演示对局（AI 3v3 持续游玩；不改正式对局状态、不写战绩）
-- ============================================================================

--- 开始背景演示：仅在选角态（Selecting）有效；正式开局前需 StopAttract/ResetMatch
function Sim:StartAttract()
    if self.state ~= STATE.Selecting or self.attract then return end
    self.attract = true
    self.attractTimer = 0
    self:ResetAttractRound()
end

--- 重开一轮演示局：换随机角色、重新摆帽、继续跑 AI（不改变选择态）
function Sim:ResetAttractRound()
    self:ClearEntitiesAndResetPlayers()
    local order = Settings.CharacterOrder
    self.attractBots = {}
    for _, p in pairs(Entities.Players) do
        local charId = Util.Pick(order)
        p.charId = charId
        p.profile = Settings.GetCharacter(charId)
        p.jumpsLeft = Entities.MaxJumps(p)
        p.node:SetVar(Settings.VARS.CharId, Variant(charId))
        Entities.UpdateMoveSpeed(p)
        if self.bots[p.id] ~= nil then
            self.bots[p.id] = Bot.Create(p, { role = role })
        else
            self.attractBots[p.id] = Bot.Create(p)
        end
    end
    self:SpawnBaseHats()
    -- 额外在中间放几顶中立帽，让背景对局一上来就有冲抢/投掷互动
    for _, sp in ipairs({ World.Level().NeutralSpawns[1], World.Level().NeutralSpawns[#World.Level().NeutralSpawns] }) do
        if sp ~= nil then
            Entities.CreateHat(self, sp.x, sp.y + 0.4, Settings.Camp.Middle)
        end
    end
    self.attractTimer = 0
    self.blueScore = 0
    self.redScore = 0
    self.elapsed = 0
    self.suddenDeath = false
    self.suddenBlue = 0
    self.suddenRed = 0
    self.winner = 0
    self.reason = REASON.None
    self.winnerText = ""
    self.neutralTimer = self.matchCfg.NeutralSpawnInterval
    self.baseScanTimer = 0
    self.hitStop = 0
    self:SyncState(true)
end

--- 结束背景演示并复位到干净选角态（供正式开局调用）
function Sim:StopAttract()
    if not self.attract then return end
    self:ResetMatch()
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
        parts[#parts + 1] = string.format("%d,%s,%d,%d,%d,%d,%d,%d,%d",
            id, p.charId, p.camp, p.isBot and 1 or 0,
            s.stolen, s.deposited, s.hits, s.hitTaken,
            math.max(0, p.hp or Settings.Health.MaxHP))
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

    if self.attract and self.state == STATE.Selecting then
        -- 背景演示局：持续 AI 对战，超时自动换角色重开一轮，不触发结算/胜负
        self.attractTimer = self.attractTimer + dt
        if self.attractTimer >= (self.attractDuration or 26) then
            self:ResetAttractRound()
        else
            self:TickNeutralHats(dt)
        end
    elseif self.state == STATE.Countdown then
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

    -- AI 决策（新手教程关卡：AI 全部待机，避免干扰教学步骤）
    if not self.tutorial then
        for _, bot in pairs(self.bots) do
            Bot.Update(self, bot, dt)
        end
    end
    if self.attract then
        for _, bot in pairs(self.attractBots or {}) do
            Bot.Update(self, bot, dt)
        end
    end

    self:UpdatePlayers(dt)
    self:UpdateHats(dt)
    self:UpdateSnowballs(dt)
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
    local controllable = self:CanControl() and not p.isStunned and not p.isDown

    -- 倒地：锁定移动，推进复活倒计时；期间不拾取/入库/蓄力/跳跃
    if p.isDown then
        p.respawnTimer = p.respawnTimer - dt
        p.body.linearVelocity = Vector2(0, p.body.linearVelocity.y)
        if p.respawnTimer <= 0 then
            Entities.RespawnPlayer(self, p)
        end
        return
    end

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
        local S = Settings.Snowball
        p.chargeTime = math.min(
            p.chargeTime + dt * p.profile.chargeMultiplier,
            S.MaxChargeTime)
        if p.chargeTime >= S.MinChargeTime then
            p.hasSnowball = true
        end
        if p.chargeTime >= S.MaxChargeTime and not p.chargeFull then
            p.chargeFull = true
            local tx, ty = Entities.ThrowPoint(p)
            self:Emit("ChargeFull", { playerId = p.id, x = tx, y = ty })
        end
    end

    -- 朝向意图：PC 鼠标 / 触屏瞄准轮给出的瞄准方向决定角色面朝哪边（水平方向）
    -- 玩家：蓄力时始终面向瞄准侧（出手点/弹道预览同侧），站立不动时也跟随鼠标转向；
    -- AI：只在站定（moveX≈0）时跟随瞄准方向，移动/扫射时保持移动方向，避免倒着走。
    local aimVX, aimVY = p.input.aimX or 0, p.input.aimY or 0
    local aimValid = aimVX * aimVX + aimVY * aimVY >= 0.04 and math.abs(aimVX) > 0.05
    local aimFacing = aimVX >= 0 and 1 or -1
    local movingInput = math.abs(p.input.moveX or 0) > 0.01
    local aimControlsFacing = controllable and aimValid and (not p.isBot or not movingInput)
    if aimControlsFacing and (p.isCharging or not movingInput) then
        p.facing = aimFacing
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
    -- 起手当帧也要把朝向切到瞄准侧，否则首帧出手点仍在旧朝向一侧
    if aimControlsFacing and p.isCharging then
        p.facing = aimFacing
    end

    -- 移动：带加速度的速度控制（保持竖直速度）
    local P = Settings.Physics
    local v = p.body.linearVelocity
    if controllable then
        local h = Util.Clamp(p.input.moveX, -1, 1)
        -- 饭团「越跑越快」：贴地持续朝输入方向奔跑累积 sprintTime，停下 / 反向 / 腾空则回落
        if p.profile.sprintBonus then
            local ramp = p.profile.sprintRampTime or 0.8
            if p.isGrounded and math.abs(h) > 0.5 and h * v.x > 0.3 then
                p.sprintTime = math.min(ramp, (p.sprintTime or 0) + dt)
            else
                p.sprintTime = math.max(0, (p.sprintTime or 0) - dt * 2.0)
            end
        end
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
        if math.abs(h) > 0.01 and not (p.isCharging and aimControlsFacing) then
            p.facing = Util.Sign(h)
        end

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
            local airJump = not p.isGrounded
            local jvx = cur.x
            -- 茄子「二段跳冲刺」：空中跳（非地面起跳）瞬间沿当前移动输入方向给一次水平冲刺
            local boost = p.profile.airJumpBoost
            if airJump and boost and boost > 0 and math.abs(h) > 0.01 then
                jvx = h * Entities.EffectiveSpeed(p) * boost
            end
            p.body.linearVelocity = Vector2(jvx, P.PlayerJumpSpeed * (p.profile.jumpSpeedMultiplier or 1))
            p.body.awake = true
            p.jumpsLeft = p.jumpsLeft - 1
            p.isGrounded = false
            p.groundContacts = 0
            p.jumpBuffer = 0
            p.jumpCut = true
            local jp = p.node.position2D
            -- n = 第几段跳（1 地面起跳，2+ 空中跳）：表现层据此给空中跳加强画特效
            self:Emit("Jump", {
                playerId = p.id, x = jp.x, y = jp.y,
                n = Entities.MaxJumps(p) - p.jumpsLeft,
            })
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

        -- 蘑菇「伞盖滑翔」：下落中按住跳跃键时把下落速度限制在 glideFallSpeed（松手恢复正常下落）
        local glide = p.profile.glideFallSpeed
        if glide and glide > 0 and jump and not p.isGrounded then
            local cur = p.body.linearVelocity
            if cur.y < -glide then
                p.body.linearVelocity = Vector2(cur.x, -glide)
            end
        end
    else
        -- 眩晕 / 非对局阶段：平滑刹停。眩晕时减速很慢，让击退能滑出一段
        local decel = p.isStunned and P.StunDecel or P.GroundDecel
        p.body.linearVelocity = Vector2(Util.MoveTowards(v.x, 0, decel * dt), v.y)
        p.jumpHeldPrev = false
        p.jumpBuffer = 0
        p.jumpCut = false
        p.sprintTime = 0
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
            -- 入库前先把头顶戴着的帽子收拢到玩家所在位置（朝基地内侧偏 0.35）再松开：
            -- 帽子戴在头顶（LockHats），若刚踏进基地判定区就原地松手，半空中的帽子可能落在
            -- 判定区外变回中立帽，导致入库不计分、基地门口堆散帽拖成长僵局（加时金帽同理）
            local base = World.GetBase(p.camp)
            local inward = (base ~= nil and pos.x > (base.minX + base.maxX) * 0.5) and -1 or 1
            for _, hat in ipairs(p.wornHats) do
                hat.node:SetPosition2D(pos.x + inward * 0.35, pos.y)
            end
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
    -- 垃圾桶「顺手捞帽」：拾取范围按角色系数放大（默认 1.0）
    local r = Settings.Carry.PickUpRadius * (p.profile.pickupRadiusMultiplier or 1.0)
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

        -- 悬空帽：在刷新点上方按正弦上下浮动（被拾取后不再驱动）
        if hat.hover ~= nil and not hat.carried then
            local hv = hat.hover
            local hy = hv.baseY + math.sin(self.time * hv.speed + (hv.phase or 0)) * hv.amp
            hat.node:SetPosition2D(hv.x, hy)
        end

        if not hat.carried then
            -- 落地后按所在基地归属，离开基地即回到中立（不做延迟一帧的旧状态保留）
            local pos = hat.node.position2D
            local camp = World.BaseCampAt(pos.x, pos.y)
            hat.camp = (camp ~= 0) and camp or Settings.Camp.Middle

            -- 掉出地图兜底
            if pos.y < -12 then
                if self.mode == "brawl" then
                    hat.node:SetPosition2D(0, 0.0)
                else
                    hat.node:SetPosition2D(0, 2)
                end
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
        -- 对撞胜出的雪球：连续几帧恢复对撞前的飞行速度（碰撞只削蓄力/体积，不把球撞偏；
    -- 多帧恢复可覆盖物理步与 Sim 更新先后顺序不同的情况）
        if ball.restoreFrames ~= nil and ball.restoreFrames > 0 then
            ball.body.linearVelocity = Vector2(ball.restoreVx or 0, ball.restoreVy or 0)
            ball.restoreFrames = ball.restoreFrames - 1
        end
        ball.age = ball.age + dt

        -- 出手后放开与玩家的碰撞
        if ball.armTimer > 0 then
            ball.armTimer = ball.armTimer - dt
            if ball.armTimer <= 0 then
                -- 只与敌方玩家碰撞：己方队友不会被雪球误伤，也不会挡球
                ball.shape.maskBits = Settings.Group.World + Settings.EnemyPlayerGroup(ball.ownerCamp)
            end
        end

        if ball.age >= Settings.Snowball.AutoDestroyTime or ball.hasHit then
            table.insert(toRemove, ball)
        end
        local v = ball.body.linearVelocity
        ball.lastVx, ball.lastVy = v.x, v.y
    end
    for _, ball in ipairs(toRemove) do
        Entities.RemoveSnowball(self, ball)
    end
end

--- 雪球对撞（防守抵消）：按蓄力时间「大的减去小的」——蓄力更大的雪球存活，
--- 蓄力扣掉对方部分（体积/眩晕/蓄力档位随之降级）并按原方向继续飞；小球碎掉；
--- 蓄力相同或剩余不足 ClashMinRemain 时双方同归于尽。
---@param a table
---@param b table
function Sim:ResolveSnowballClash(a, b)
    if a == nil or b == nil or a == b then return end
    if a.hasHit or b.hasHit then return end
    if a.ownerCamp == b.ownerCamp then return end   -- 同阵营雪球互不碰撞（掩码已隔离，兜底）
    local S = Settings.Snowball
    local ca = math.max(0, a.chargeTime or 0)
    local cb = math.max(0, b.chargeTime or 0)
    local big, small = a, b
    if cb > ca then big, small = b, a end
    local remain = math.abs(ca - cb)
    local ap, bp = a.node.position2D, b.node.position2D
    local cx, cy = (ap.x + bp.x) * 0.5, (ap.y + bp.y) * 0.5

    -- 小球碎掉；大球先标记，若剩余蓄力足够再复活继续飞（UpdateSnowballs 统一移除 hasHit）
    small.hasHit = true
    big.hasHit = true

    if remain > (S.ClashMinRemain or 0.05) then
        big.hasHit = false
        big.chargeTime = remain
        big.ratio = Util.Clamp01(remain / S.MaxChargeTime)
        if big.node ~= nil then
            big.node:SetVar("Ratio", Variant(big.ratio))
        end
        -- 物理碰撞会把大球撞偏：恢复成对撞前的飞行速度（只削蓄力，方向/速度不变）
        if big.lastVx ~= nil and big.body ~= nil then
            big.body.linearVelocity = Vector2(big.lastVx, big.lastVy or 0)
            big.restoreVx, big.restoreVy = big.lastVx, big.lastVy
            big.restoreFrames = 3
        end
        self:Emit("SnowballClash", {
            x = cx, y = cy,
            remain = remain,
            ratio = big.ratio,
            winnerId = big.id,
            winnerCamp = big.ownerCamp,
            winnerOwnerId = big.ownerId,
            power = big.ratio,
        })
    else
        self:Emit("SnowballClash", {
            x = cx, y = cy,
            remain = 0, ratio = 0,
            winnerId = 0, winnerCamp = 0, winnerOwnerId = 0, power = 0,
        })
    end
end

---@param ball table
---@param otherNode Node
function Sim:OnSnowballContact(ball, otherNode)
    if ball == nil or ball.hasHit then return end
    local otherBall = self:FindSnowballByNode(otherNode)
    if otherBall ~= nil and otherBall ~= ball then
        self:ResolveSnowballClash(ball, otherBall)
        return
    end
    local target = self:FindPlayerByNode(otherNode)
    -- 兜底：己方雪球不会命中队友（碰撞分组已按阵营过滤，正常不会进到这里）
    if target ~= nil and target.id ~= ball.ownerId and target.camp == ball.ownerCamp then
        return
    end
    ball.hasHit = true
    if target and target.id ~= ball.ownerId then
        local H = Settings.Hit

        -- 已倒地（雪人）：不再吃雪球，避免反复刷新复活计时
        if target.isDown then
            local bp0 = ball.node.position2D
            self:Emit("HitGround", { x = bp0.x, y = bp0.y })
            return
        end

        -- 无敌帧内（复活保护）：雪球只是碎掉，不会把人砸到起不来
        if target.invulnTimer > 0 then
            local bp0 = ball.node.position2D
            self:Emit("HitGround", { x = bp0.x, y = bp0.y })
            return
        end

        local stun = Entities.SnowballStun(ball)
        target.stats.hitTaken = target.stats.hitTaken + 1
        local owner = Entities.Players[ball.ownerId]
        if owner then owner.stats.hits = owner.stats.hits + 1 end

        -- 命中扣血：按蓄力比在 DamageMin~DamageMax 之间取整
        local ratio = Util.Clamp01(ball.ratio or 0)
        local damage = Entities.DamageAmount(ratio)
        target.hp = math.max(0, (target.hp or Settings.Health.MaxHP) - damage)

        if target.hp <= 0 then
            -- 血量归零倒地：帽子全部掉在原地（不跟回基地），进入复活倒计时
            local droppedAll = Entities.DropAllHats(self, target)
            Entities.DownPlayer(self, target)
            local tp0 = target.node.position2D
            self:Emit("HitPlayer", {
                x = tp0.x, y = tp0.y,
                targetId = target.id,
                playerId = ball.ownerId,
                dropped = droppedAll,
                camp = target.camp,
                power = ratio,
            })
            self.hitStop = H.HitStopDuration
            return
        end

        local dropped = Entities.OnHitBySnowball(self, target, stun)
        target.invulnTimer = H.InvulnerableTime

        -- 击退：沿雪球飞行方向把人打飞
        -- 雷电「重炮击退」：出手方 knockbackMultiplier ×1.4；
        -- 布丁「软弹」：受击方 knockbackTakenMultiplier 只留 30% 水平击退，并固定向上软弹 hitBounceUp
        local bv = ball.body.linearVelocity
        local len = math.sqrt(bv.x * bv.x + bv.y * bv.y)
        local kx = len > 0.01 and (bv.x / len) or (target.facing * -1)
        local km = (owner and owner.profile.knockbackMultiplier) or 1.0
        local tk = target.profile.knockbackTakenMultiplier or 1.0
        local ky = H.KnockbackUp * km * tk
        local bounce = target.profile.hitBounceUp
        if bounce and bounce > 0 then ky = bounce end
        target.body.linearVelocity = Vector2(kx * H.Knockback * km * tk, ky)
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
-- 比分：基地里实际躺着几顶己方帽子
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:ScanBases(dt)
    self.baseScanTimer = self.baseScanTimer - dt
    if self.baseScanTimer > 0 then return end
    self.baseScanTimer = 0.12

    -- 乱斗：没有基地入库，比分 = 双方玩家当前佩戴在头上的帽子总数
    if self.mode == "brawl" then
        self:RefreshBrawlScores()
        return
    end

    local blue, red = 0, 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried then
            if hat.camp == Settings.Camp.Blue then blue = blue + 1 end
            if hat.camp == Settings.Camp.Red then red = red + 1 end
        end
    end

    local active = self.state == STATE.Playing or (self.attract == true and self.state == STATE.Selecting)
    if blue ~= self.blueScore then
        local delta = blue - self.blueScore
        self.blueScore = blue
        if delta > 0 and active then
            self:Emit("Score", { camp = Settings.Camp.Blue, delta = delta })
        end
    end
    if red ~= self.redScore then
        local delta = red - self.redScore
        self.redScore = red
        if delta > 0 and active then
            self:Emit("Score", { camp = Settings.Camp.Red, delta = delta })
        end
    end
end

-- ----------------------------------------------------------------------------
-- 中立帽刷新
-- ----------------------------------------------------------------------------

---@param dt number
function Sim:TickNeutralHats(dt)
    -- 乱斗：不刷基地中立帽，改为定期在悬空点刷上下浮动的帽子
    if self.mode == "brawl" then
        self:TickBrawlHats(dt)
        return
    end
    self.neutralTimer = self.neutralTimer - dt
    if self.neutralTimer > 0 then return end
    self.neutralTimer = self.matchCfg.NeutralSpawnInterval

    local alive = 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.camp == Settings.Camp.Middle then
            alive = alive + 1
        end
    end
    if alive >= self.matchCfg.MaxNeutralHats then return end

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
        if self.mode == "brawl" then
            -- 乱斗加时：抢到金帽戴在头上的一方直接获胜
            for _, hat in pairs(Entities.Hats) do
                if hat.golden and hat.carried then
                    local owner = hat.owner and Entities.Players[hat.owner] or nil
                    if owner ~= nil then
                        self:EndGame(owner.camp, REASON.SuddenDeath)
                        return
                    end
                end
            end
            return
        end
        if self.blueScore ~= self.suddenBlue or self.redScore ~= self.suddenRed then
            local winner = self.blueScore > self.redScore
                and Settings.Camp.Blue or Settings.Camp.Red
            self:EndGame(winner, REASON.SuddenDeath)
        end
        return
    end

    -- 乱斗没有基地清空判负：打满 3 分钟看双方佩戴帽数
    if self.mode == "brawl" then return end

    if self.elapsed < self.matchCfg.EmptyBaseGrace then return end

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
    if self.mode == "brawl" then self:RefreshBrawlScores() end
    if self.blueScore == self.redScore then
        self:EnterSuddenDeath()
    else
        local winner = self.blueScore > self.redScore
            and Settings.Camp.Blue or Settings.Camp.Red
        self:EndGame(winner, self.mode == "brawl" and REASON.BrawlTime or REASON.Score)
    end
end

function Sim:EnterSuddenDeath()
    self.suddenDeath = true
    self.timeLeft = self.matchCfg.SuddenDeathTime
    self.suddenBlue = self.blueScore
    self.suddenRed = self.redScore
    self.winnerText = "加时：金帽"

    -- 场中刷一顶金帽，先进库者胜（乱斗：悬空在中央最高平台正上方，谁抢到戴上谁领先）
    if self.mode == "brawl" then
        local sp = World.Level().SuddenHat
            or { x = 0, y = 3.25, amp = 0.30, speed = 1.8, phase = 0 }
        Entities.CreateHat(self, sp.x, sp.y, Settings.Camp.Middle, {
            golden = true,
            hover = { baseY = sp.y, amp = sp.amp, speed = sp.speed, phase = sp.phase },
        })
    else
        Entities.CreateHat(self, 0, 3.0, Settings.Camp.Middle, { golden = true })
    end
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
    elseif reason == REASON.BrawlTime then
        self.winnerText = camp .. "乱斗获胜！"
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
        if p.sync.down ~= p.isDown then
            p.sync.down = p.isDown
            n:SetVar(Settings.VARS.Down, Variant(p.isDown))
        end
        -- 倒地剩余复活秒数（0.05s 粒度）：单机/服务器写节点 Var，联机客户端 HUD 与雪人头顶倒计时读取
        local respawnT = p.isDown and math.max(0, p.respawnTimer or 0) or 0
        local respawnQ = math.floor(respawnT * 20 + 0.5) / 20
        if p.sync.respawnT ~= respawnQ then
            p.sync.respawnT = respawnQ
            n:SetVar(V.RespawnT, Variant(respawnQ))
        end
        local hpNow = math.max(0, p.hp or Settings.Health.MaxHP)
        if p.sync.hp ~= hpNow then
            p.sync.hp = hpNow
            n:SetVar(Settings.VARS.Hp, Variant(hpNow))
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
