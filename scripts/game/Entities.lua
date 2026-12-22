-- ============================================================================
-- Entities.lua — 玩家 / 帽子 / 雪球（权威模拟侧）
-- 服务器与单机共用。所有物理组件两端都用 LOCAL 创建：服务器权威，客户端不跑物理。
-- 状态通过节点 Vars 同步给客户端渲染。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local World = require("core.World")

local Entities = {}

---@type table<integer, table>
Entities.Players = {}
---@type table<integer, table>
Entities.Hats = {}
---@type table<integer, table>
Entities.Snowballs = {}

local nextHatId_ = 1
local nextBallId_ = 1

-- 动画常量（对应 PlayerAnim）
local ANIM = {
    Idle = "Idle", Run = "Run", Jump = "Jump",
    Fall = "Fall", Luodi = "Luodi", Set = "Set",
    RunAndAttack = "RunAndAttack",
}

-- ============================================================================
-- 玩家
-- ============================================================================

---@param sim table
---@param opts table { id, camp, charId, isBot, slot }
---@return table
function Entities.CreatePlayer(sim, opts)
    local G = Settings.Group
    local P = Settings.Physics
    local B = Settings.PlayerBody

    local profile = Settings.GetCharacter(opts.charId)
    local L = World.Level()
    local spawn = L.TeamSpawns[opts.camp][opts.slot]
        or L.Spawns[opts.camp]

    local node = sim.scene:CreateChild("Player" .. tostring(opts.id), sim.netMode)
    node:SetPosition2D(spawn.x, spawn.y)

    local body = node:CreateComponent("RigidBody2D", LOCAL)
    body.bodyType = BT_DYNAMIC
    body.fixedRotation = true
    body.linearDamping = 0.0
    body.angularDamping = 0.0
    body.gravityScale = P.PlayerGravityScale
    body.bullet = false

    -- 原工程是胶囊体（0.823 x 1.178）。引擎没有 2D 胶囊，用两个圆拼出等尺寸胶囊：
    -- 半径 = 宽/2，上下圆心相距 = 高 - 2r
    local r = B.Width * 0.5
    local halfSpan = (B.Height - 2 * r) * 0.5
    for _, cy in ipairs({ B.OffsetY + halfSpan, B.OffsetY - halfSpan }) do
        local shape = node:CreateComponent("CollisionCircle2D", LOCAL)
        shape.radius = r
        shape.center = Vector2(B.OffsetX, cy)
        shape.density = 1.0
        shape.friction = 0.0
        shape.restitution = 0.0
        shape.categoryBits = Settings.PlayerGroup(opts.camp)
        -- 队友之间不互相碰撞（只和地形 + 敌方玩家 + 敌方雪球碰撞）：
        -- 避免开局队友顶在一起/堵住去路，队友可互相穿过；敌人与敌方雪球照常碰撞
        shape.maskBits = G.World + Settings.EnemyPlayerGroup(opts.camp)
            + Settings.EnemySnowballGroup(opts.camp)
    end

    -- 脚底传感器：只与地形碰撞，用于着地判定
    local foot = node:CreateComponent("CollisionCircle2D", LOCAL)
    foot.radius = r * 0.7
    foot.center = Vector2(B.OffsetX, B.OffsetY - B.Height * 0.5 + r * 0.35)
    foot.trigger = true
    foot.categoryBits = G.Foot
    foot.maskBits = G.World

    local p = {
        id = opts.id,
        camp = opts.camp,
        charId = opts.charId,
        profile = profile,
        isBot = opts.isBot or false,
        slot = opts.slot or 1,
        node = node,
        body = body,

        -- 输入（由网络 controls 或本地键盘/AI 写入）
        input = { moveX = 0, jumpHeld = false, chargeHeld = false, aimX = 0, aimY = 0 },

        -- 运动
        moveSpeed = Settings.Carry.BaseMoveSpeed * profile.moveMultiplier,
        isGrounded = false,
        groundContacts = 0,
        jumpsLeft = 1 + profile.extraJumps,
        jumpHeldPrev = false,
        jumpBuffer = 0,          -- 跳跃缓冲剩余时间
        jumpCut = false,         -- 本次起跳是否还能靠松手压低
        facing = (opts.camp == Settings.Camp.Red) and -1 or 1,  -- 开局面向中场
        sprintTime = 0,          -- 饭团：已持续奔跑时间（越跑越快）

        -- 雪球
        isCharging = false,
        chargeTime = 0,
        hasSnowball = false,
        chargeFull = false,
        nextThrowTime = 0,
        throwSpeedOverride = -1,

        -- 受击
        isStunned = false,
        stunTimer = 0,
        invulnTimer = 0,        -- 受击后的无敌剩余时间

        -- 生命值 / 倒地复活
        hp = 0,                 -- 当前生命值（开局与复活时置 MaxHP）
        isDown = false,         -- 是否已倒地（等待复活）
        respawnTimer = 0,       -- 倒地剩余复活倒计时
        respawnInvuln = 0,      -- 复活后剩余无敌时间（冗余备份，主判定用 invulnTimer）

        -- 帽子
        wornHats = {},
        pickUpTimer = 0,

        -- 动画
        anim = ANIM.Idle,
        animLocked = false,
        animTime = 0,
        wasFalling = false,

        -- 战绩（结算排行用）
        stats = { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 },
    }

    -- 节点变量：客户端渲染依据
    node:SetVar(Settings.VARS.Camp, Variant(opts.camp))
    node:SetVar(Settings.VARS.CharId, Variant(opts.charId))
    node:SetVar("IsBot", Variant(p.isBot))
    node:SetVar("PlayerId", Variant(opts.id))

    p.sync = {}
    Entities.Players[opts.id] = p
    sim:RegisterFootShape(foot, p)
    return p
end

---@param p table
---@return integer
function Entities.MaxJumps(p)
    return 1 + p.profile.extraJumps
end

--- 当前实际移动速度（含帽子减速、蓄力惩罚、角色系数与饭团「越跑越快」加速）
---@param p table
---@return number
function Entities.EffectiveSpeed(p)
    local speed = p.moveSpeed
    -- 桃子「蓄力全速」：蓄力时不受蓄力移速惩罚
    if p.isCharging and not p.profile.noChargeMovePenalty then
        speed = speed * (1 - Settings.Snowball.ChargeMovePenalty)
    end
    -- 饭团「越跑越快」：按持续奔跑时间 sprintTime / sprintRampTime 线性叠加 sprintBonus
    local bonus = p.profile.sprintBonus
    if bonus and bonus > 0 then
        local ramp = p.profile.sprintRampTime or 0.8
        local k = Util.Clamp01((p.sprintTime or 0) / math.max(0.01, ramp))
        speed = speed * (1 + bonus * k)
    end
    return speed
end

--- 蓄力进度 0~1
---@param p table
---@return number
function Entities.ChargeRatio(p)
    return Util.Clamp01(p.chargeTime / Settings.Snowball.MaxChargeTime)
end

--- 投掷点世界坐标（ThrowPoint 是子节点，随朝向镜像）。
--- 贴图原生面朝左，ThrowPoint.x=-0.48 是面朝左时手的前方偏移；
--- 面朝右（facing=+1）时整体镜像到角色右侧前方。
---@param p table
---@return number x
---@return number y
function Entities.ThrowPoint(p)
    local pos = p.node.position2D
    return pos.x - Settings.ThrowPoint.x * p.facing, pos.y + Settings.ThrowPoint.y
end

--- 瞄准方向：输入无效时默认朝面朝方向斜上
---@param p table
---@return number x
---@return number y
function Entities.AimDirection(p)
    local ax, ay = p.input.aimX, p.input.aimY
    if ax * ax + ay * ay < 0.04 then
        ax, ay = p.facing, 0.35
    end
    local len = math.sqrt(ax * ax + ay * ay)
    if len < 1e-5 then return p.facing, 0 end
    return ax / len, ay / len
end

--- 当前投掷速度
---@param p table
---@return number
function Entities.ThrowSpeed(p)
    if p.throwSpeedOverride > 0 then return p.throwSpeedOverride end
    local speed = Util.Lerp(Settings.Snowball.BaseThrowSpeed, Settings.Snowball.MaxThrowSpeed,
        Entities.ChargeRatio(p))
    -- 灯笼「灯火·出手更快」：蓄力投掷速度 ×throwSpeedMultiplier（AI 的精确弹道 override 不叠倍率）
    local mult = p.profile.throwSpeedMultiplier
    if mult and mult > 0 then speed = speed * mult end
    return speed
end

---@param p table
function Entities.UpdateMoveSpeed(p)
    local resist = Util.Clamp01(p.profile.carryResist)
    local perHat = Settings.Carry.SpeedReducePerHat * (1 - resist)
    local target = Settings.Carry.BaseMoveSpeed * p.profile.moveMultiplier
        - #p.wornHats * perHat
    p.moveSpeed = math.max(target, Settings.Carry.MinMoveSpeed)
end

-- ----------------------------------------------------------------------------
-- 动画状态机（对应 PlayerAnim）
-- ----------------------------------------------------------------------------

---@param p table
---@param name string
---@param lock boolean
function Entities.PlayAnim(p, name, lock)
    if p.anim == name and (not lock or p.animLocked) then return end
    p.anim = name
    p.animLocked = lock
    p.animTime = 0
end

---@param p table
---@param dt number
function Entities.UpdateAnim(p, dt)
    p.animTime = p.animTime + dt

    local frames = Settings.Animations[p.anim]
    if p.animLocked and frames then
        local dur = #frames / (Settings.AnimFps[p.anim] or 10)
        if p.animTime >= dur then
            p.animLocked = false
            if p.anim == ANIM.Luodi or p.anim == ANIM.Set then
                local vx = p.body.linearVelocity.x
                if math.abs(vx) > 0.01 and not p.isStunned then
                    Entities.PlayAnim(p, ANIM.Run, false)
                else
                    Entities.PlayAnim(p, ANIM.Idle, false)
                end
            end
        end
    end

    if p.animLocked then return end

    -- 落地检测：从下落转为着地时播落地动画
    local vy = p.body.linearVelocity.y
    local falling = (not p.isGrounded) and vy < -0.1
    if p.wasFalling and p.isGrounded then
        Entities.PlayAnim(p, ANIM.Luodi, true)
    end
    p.wasFalling = falling

    if p.isCharging then
        -- 站定蓄力用 Set（原地踏步 3 帧）；边走边搓雪球用 RunAndAttack（奔跑迈腿 + 搓雪球帧），
        -- 不再锁在 Set 导致走路搓雪球时双脚不动。
        local moving = math.abs(p.input.moveX) > 0.01 or math.abs(p.body.linearVelocity.x) > 0.01
        if moving and not p.isStunned then
            Entities.PlayAnim(p, ANIM.RunAndAttack, false)
        else
            Entities.PlayAnim(p, ANIM.Set, true)
        end
    elseif not p.isGrounded then
        if vy > 0.1 then
            Entities.PlayAnim(p, ANIM.Jump, false)
        else
            Entities.PlayAnim(p, ANIM.Fall, false)
        end
    elseif math.abs(p.input.moveX) > 0.01 then
        Entities.PlayAnim(p, ANIM.Run, false)
    else
        Entities.PlayAnim(p, ANIM.Idle, false)
    end
end

-- ----------------------------------------------------------------------------
-- 雪球：蓄力 / 投掷
-- ----------------------------------------------------------------------------

---@param sim table
---@param p table
function Entities.BeginCharge(sim, p)
    if p.isCharging or p.isStunned or not sim:CanControl() then return end
    if sim.time < p.nextThrowTime then return end

    p.isCharging = true
    p.chargeTime = 0
    -- 按下瞬间手里就出现雪球（不再等蓄力达到阈值）
    p.hasSnowball = true
    p.chargeFull = false
    local tx, ty = Entities.ThrowPoint(p)
    sim:Emit("ChargeStart", { playerId = p.id, x = tx, y = ty })
end

---@param sim table
---@param p table
function Entities.EndCharge(sim, p)
    if not p.isCharging then return end
    p.isCharging = false
    local S = Settings.Snowball

    if p.hasSnowball and p.chargeTime < S.ShortReleaseTime then
        -- 短按（0.1 秒内松手）：雪球在出手点原地炸开，只做表现；不产生飞行雪球、不进入投掷冷却
        local tx, ty = Entities.ThrowPoint(p)
        sim:Emit("SnowballBurst", {
            playerId = p.id, x = tx, y = ty,
            ratio = Entities.ChargeRatio(p),
        })
    elseif p.chargeTime >= S.MinChargeTime and p.hasSnowball then
        local ax, ay = Entities.AimDirection(p)
        local speed = Entities.ThrowSpeed(p)
        local tx, ty = Entities.ThrowPoint(p)
        Entities.CreateSnowball(sim, {
            x = tx, y = ty,
            vx = ax * speed, vy = ay * speed,
            owner = p,
            chargeTime = p.chargeTime,
            ratio = Entities.ChargeRatio(p),
        })
        sim:Emit("Throw", {
            playerId = p.id, x = tx, y = ty,
            dirX = ax, dirY = ay, power = Entities.ChargeRatio(p),
        })
        p.nextThrowTime = sim.time + S.ThrowCooldown
    else
        p.nextThrowTime = sim.time + S.ThrowCooldown
    end

    p.chargeTime = 0
    p.hasSnowball = false
    p.chargeFull = false
    p.throwSpeedOverride = -1
end

---@param sim table
---@param p table
function Entities.CancelCharge(sim, p)
    if not p.isCharging then return end
    p.isCharging = false
    p.chargeTime = 0
    p.hasSnowball = false
    p.chargeFull = false
    p.throwSpeedOverride = -1
end

-- ----------------------------------------------------------------------------
-- 帽子：拾取 / 堆叠 / 掉落
-- ----------------------------------------------------------------------------

---@param p table
---@param hat table
---@return boolean
function Entities.CanPickUpHat(p, hat)
    if hat.carried or hat.cooldown > 0 then return false end
    -- 自己阵营的帽子不捡（基地里的、己方掉落的）
    if hat.camp == p.camp then return false end
    -- 单趟上限：玩家用软上限（5 顶）；AI 用 bot.carryCap（默认 2 顶，加时赛 1 顶）
    -- ——对应原工程 AI「背够了就回家」的 carryGoal，避免 AI 把整摞帽子一次吸走
    local cap = math.min(p.carryCap or Settings.Carry.CarrySoftLimit, Settings.Carry.CarrySoftLimit)
    if #p.wornHats >= cap then return false end
    return true
end

---@param sim table
---@param p table
---@param hat table
function Entities.PickUpHat(sim, p, hat)
    -- 被抢的是敌方基地里的帽子（非中立）：记为抢帽，与中立帽普通捡起区分
    local wasEnemy = hat.camp ~= Settings.Camp.Middle
    local enemyCamp = hat.camp
    hat.carried = true
    hat.owner = p.id
    hat.camp = Settings.Camp.Middle
    hat.cooldown = 0
    hat.everPicked = true

    -- 被背上后脱离物理
    hat.body.bodyType = BT_KINEMATIC
    hat.body.linearVelocity = Vector2(0, 0)
    hat.shape.maskBits = 0
    hat.shape.categoryBits = 0

    table.insert(p.wornHats, hat)
    p.stats.stolen = p.stats.stolen + 1
    local px, py = p.node.position2D.x, p.node.position2D.y
    sim:Emit("Pick", { playerId = p.id, x = px, y = py })
    if wasEnemy then
        sim:Emit("Steal", { playerId = p.id, x = px, y = py, camp = enemyCamp })
    end
end

--- 把捡到的帽子戴在头顶（对应 LockAllHatsTransform）
--- 帽子水平居中在角色正上方：首顶帽檐压在头顶线（Characters.headTopY）下方一点，看起来就是「戴在头上」；
--- 多顶逐顶向上叠成一摞（间距 StackOffsetY 略小于帽高，像一叠摞起来的帽子），任何朝向都不偏移。
--- 几何统一走 Settings.CarriedHatStack（View 的头顶标记也用同一套数值，避免帽子盖住「你」/蓄力条）。
---@param p table
function Entities.LockHats(p)
    local pos = p.node.position2D
    local C = Settings.Carry
    local baseY = Settings.CarriedHatStack(p.charId, #p.wornHats)
    for i, hat in ipairs(p.wornHats) do
        local y = pos.y + baseY + C.StackOffsetY * (i - 1)
        hat.node:SetPosition2D(pos.x, y)
    end
end

---@param sim table
---@param p table
---@param hat table
---@param spreadX number
---@param upSpeed number
local function ReleaseHat(sim, hat, spreadX, upSpeed)
    hat.carried = false
    hat.owner = 0
    hat.camp = Settings.Camp.Middle
    hat.hover = nil   -- 悬空帽掉落/被打掉后恢复普通物理下落
    if hat.node ~= nil then hat.node:SetVar("Hover", Variant(false)) end
    -- 掉落后 1.2s 内谁都不能捡（对应 TriggerDropCoolDown）
    hat.cooldown = Settings.Hit.RepickupLock

    hat.body.bodyType = BT_DYNAMIC
    hat.body.gravityScale = 1.0
    hat.body.fixedRotation = true
    hat.shape.friction = Settings.HatBody.Friction or 0.16
    hat.shape.restitution = Settings.HatBody.Restitution or 0.42
    hat.shape.categoryBits = Settings.Group.Hat
    hat.shape.maskBits = Settings.Group.World + Settings.Group.Hat + Settings.Group.HatGate
    hat.body.linearVelocity = Vector2(Util.Random(-spreadX, spreadX), upSpeed)
    hat.body.awake = true
end

---@param sim table
---@param p table
function Entities.DropAllHats(sim, p)
    if #p.wornHats == 0 then return 0 end
    local snapshot = p.wornHats
    p.wornHats = {}
    for _, hat in ipairs(snapshot) do
        ReleaseHat(sim, hat, 3.0, 1.0 * 1.6)
    end
    Entities.UpdateMoveSpeed(p)
    return #snapshot
end

---@param sim table
---@param p table
function Entities.DropTopHat(sim, p)
    if #p.wornHats == 0 then return 0 end
    local hat = table.remove(p.wornHats)
    ReleaseHat(sim, hat, 2.0, 3.0)
    Entities.UpdateMoveSpeed(p)
    return 1
end

--- 从最上面往下掉 count 顶帽子（白桶「铁壁」受击只掉一半时用）
---@param sim table
---@param p table
---@param count integer
---@return integer dropped
function Entities.DropHats(sim, p, count)
    if #p.wornHats == 0 or count <= 0 then return 0 end
    count = math.min(count, #p.wornHats)
    for _ = 1, count do
        local hat = table.remove(p.wornHats)
        ReleaseHat(sim, hat, 2.0, 3.0)
    end
    Entities.UpdateMoveSpeed(p)
    return count
end

-- ----------------------------------------------------------------------------
-- 受击
-- ----------------------------------------------------------------------------

---@param sim table
---@param p table
---@param duration number
function Entities.Stun(sim, p, duration)
    if p.isStunned then return end
    p.isStunned = true
    p.stunTimer = math.max(0.1, duration)
    Entities.CancelCharge(sim, p)
    Entities.PlayAnim(p, ANIM.Idle, true)
end

---@param sim table
---@param p table
---@param stunTime number
---@return integer dropped
function Entities.OnHitBySnowball(sim, p, stunTime)
    Entities.Stun(sim, p, stunTime * p.profile.stunTakenMultiplier)
    -- 乱斗模式：被打中只掉 1 顶帽子（其他模式沿用角色特性的掉帽规则）
    if sim ~= nil and sim.mode == "brawl" then
        return Entities.DropTopHat(sim, p)
    end
    if p.profile.dropOnlyTopOnHit then
        return Entities.DropTopHat(sim, p)
    end
    -- 白桶「铁壁」：受击只掉一半帽子（向下取整，至少掉 1 顶）
    if p.profile.dropHalfOnHit then
        return Entities.DropHats(sim, p, math.max(1, #p.wornHats // 2))
    end
    return Entities.DropAllHats(sim, p)
end

-- ============================================================================
-- 帽子
-- ============================================================================

---@param sim table
---@param x number
---@param y number
---@param camp integer
---@param opts? table { golden, hover? = { baseY, amp, speed, phase } }
---@return table
function Entities.CreateHat(sim, x, y, camp, opts)
    opts = opts or {}
    local G = Settings.Group
    local id = nextHatId_
    nextHatId_ = nextHatId_ + 1

    local node = sim.scene:CreateChild("Hat" .. tostring(id), sim.netMode)
    node:SetPosition2D(x, y)

    local hover = nil
    if opts.hover ~= nil then
        -- 悬空帽：运动学刚体，由 Sim:UpdateHats 上下浮动（受击掉落/拾取后失效）
        hover = {
            x = x,
            baseY = opts.hover.baseY or y,
            amp = opts.hover.amp or Settings.Brawl.HoverAmp,
            speed = opts.hover.speed or Settings.Brawl.HoverSpeed,
            phase = opts.hover.phase or 0,
        }
    end

    local body = node:CreateComponent("RigidBody2D", LOCAL)
    body.bodyType = hover ~= nil and BT_KINEMATIC or BT_DYNAMIC
    body.gravityScale = hover ~= nil and 0 or 1.0
    body.fixedRotation = true
    body.linearDamping = Settings.HatBody.LinearDamping or 0.06

    local shape = node:CreateComponent("CollisionCircle2D", LOCAL)
    shape.radius = Settings.HatBody.ColliderHalf
    shape.density = 1.0
    shape.friction = Settings.HatBody.Friction or 0.16
    shape.restitution = Settings.HatBody.Restitution or 0.42
    -- 帽子有体积：与地面/平台/其他帽子/基地挡墙真实碰撞弹跳；不挡人、不挡雪球（靠范围拾取）
    shape.categoryBits = G.Hat
    shape.maskBits = G.World + G.Hat + G.HatGate

    local hat = {
        id = id,
        node = node,
        body = body,
        shape = shape,
        camp = camp,
        carried = false,
        owner = 0,
        cooldown = 0,
        everPicked = false,
        golden = opts.golden or false,
        hover = hover,
    }

    node:SetVar("EntityType", Variant("hat"))
    node:SetVar("HatId", Variant(id))
    node:SetVar(Settings.VARS.Golden, Variant(hat.golden))
    node:SetVar("Hover", Variant(hover ~= nil))
    hat.sync = {}

    Entities.Hats[id] = hat
    return hat
end

---@param sim table
---@param hat table
function Entities.RemoveHat(sim, hat)
    if hat.node then
        hat.node:Dispose()
        hat.node = nil
    end
    Entities.Hats[hat.id] = nil
end

-- ============================================================================
-- 雪球
-- ============================================================================

---@param sim table
---@param opts table { x, y, vx, vy, owner, chargeTime, ratio }
---@return table
function Entities.CreateSnowball(sim, opts)
    local G = Settings.Group
    local id = nextBallId_
    nextBallId_ = nextBallId_ + 1

    local node = sim.scene:CreateChild("Snowball" .. tostring(id), sim.netMode)
    node:SetPosition2D(opts.x, opts.y)

    local body = node:CreateComponent("RigidBody2D", LOCAL)
    body.bodyType = BT_DYNAMIC
    body.gravityScale = Settings.Snowball.GravityScale
    body.fixedRotation = true
    body.bullet = true
    body.linearVelocity = Vector2(opts.vx, opts.vy)

    local shape = node:CreateComponent("CollisionCircle2D", LOCAL)
    shape.radius = Settings.SnowballBody.Radius
    shape.density = 1.0
    shape.friction = 0.0
    shape.restitution = 0.0
    local ownerCamp = opts.owner and opts.owner.camp or 0
    -- 出手即只与地形 + 敌方玩家 + 敌方雪球碰撞：己方/自己阵营的分组天然被掩码排除，不会误伤自己；
    -- 不再设 0.12s 出手延迟（近身贴脸时延迟期内雪球会直接穿过敌人导致打不到）。
    -- 与敌方雪球互撞由 Sim 按蓄力时间「大减小」抵消（见 Sim:ResolveSnowballClash）。
    shape.categoryBits = Settings.SnowballGroup(ownerCamp)
    shape.maskBits = G.World + Settings.EnemyPlayerGroup(ownerCamp) + Settings.EnemySnowballGroup(ownerCamp)

    local ball = {
        id = id,
        node = node,
        body = body,
        shape = shape,
        ownerId = opts.owner and opts.owner.id or 0,
        ownerCamp = ownerCamp,
        chargeTime = opts.chargeTime or 0,
        ratio = opts.ratio or 0,
        age = 0,
        hasHit = false,
        armTimer = 0,
    }

    node:SetVar("EntityType", Variant("snowball"))
    node:SetVar("BallId", Variant(id))
    node:SetVar("Ratio", Variant(ball.ratio))
    node:SetVar("Owner", Variant(ball.ownerId))

    Entities.Snowballs[id] = ball
    return ball
end

---@param sim table
---@param ball table
function Entities.RemoveSnowball(sim, ball)
    if ball.node then
        ball.node:Dispose()
        ball.node = nil
    end
    Entities.Snowballs[ball.id] = nil
end

--- 雪球命中玩家的眩晕时长（按蓄力比例插值）
---@param ball table
---@return number
function Entities.SnowballStun(ball)
    local S = Settings.Snowball
    local H = Settings.Hit
    local ratio = Util.Clamp01(
        (ball.chargeTime - S.MinChargeTime) / math.max(0.01, S.MaxChargeTime - S.MinChargeTime))
    return Util.Lerp(H.MinStun, H.MaxStun, ratio)
end

-- 命中扣血：按蓄力比在 DamageMin~DamageMax 之间线性取整
function Entities.DamageAmount(ratio)
    local D = Settings.Health
    ratio = Util.Clamp01(ratio or 0)
    return math.floor(D.DamageMin + ratio * (D.DamageMax - D.DamageMin) + 0.5)
end

-- 血量归零倒地：只切状态；帽子由 Sim 在调用前全部掉在原地（不跟回基地）
function Entities.DownPlayer(sim, p)
    p.isDown = true
    p.hp = 0
    p.respawnTimer = Settings.Health.RespawnDelay
    p.respawnInvuln = 0
    Entities.CancelCharge(sim, p)
    p.body.linearVelocity = Vector2(0, p.body.linearVelocity.y)
    Entities.PlayAnim(p, ANIM.Idle, true)
    local bp = p.node.position2D
    sim:Emit("PlayerDown", {
        x = bp.x, y = bp.y,
        playerId = p.id,
        camp = p.camp,
    })
end

-- 回己方基地出生点复活：血回满、清眩晕、给复活无敌
function Entities.RespawnPlayer(sim, p)
    local L = World.Level()
    local spawn = L.TeamSpawns[p.camp][p.slot]
        or L.Spawns[p.camp]
    p.node:SetPosition2D(spawn.x, spawn.y)
    p.body.linearVelocity = Vector2(0, 0)
    p.isDown = false
    p.respawnTimer = 0
    p.hp = Settings.Health.MaxHP
    p.isStunned = false
    p.stunTimer = 0
    p.jumpsLeft = Entities.MaxJumps(p)
    p.invulnTimer = math.max(p.invulnTimer, Settings.Health.RespawnInvuln)
    p.respawnInvuln = Settings.Health.RespawnInvuln
    p.input.moveX = 0
    p.input.jumpHeld = false
    p.input.chargeHeld = false
    p.input.aimX = nil
    p.input.aimY = nil
    local bp = p.node.position2D
    sim:Emit("PlayerRespawn", {
        x = bp.x, y = bp.y,
        playerId = p.id,
        camp = p.camp,
    })
end

Entities.ANIM = ANIM

return Entities
