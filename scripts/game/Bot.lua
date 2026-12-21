-- ============================================================================
-- Bot.lua — AI 决策（移植自 AIPlayer.cs，并补上队伍协作）
-- 只产出输入（移动 / 跳跃 / 蓄力 / 瞄准），其余逻辑全部复用 Entities 的玩家实现。
--
-- 相对原工程的补充：
--   1. 分工：按席位分「进攻 / 防守」，防守位优先回防而不是无脑冲
--   2. 目标去重：队友已经在追的帽子降权，避免三个人扎堆抢同一顶
--   3. 躲雪球：预判来袭雪球，提前起跳
--   4. 攻击优先级：优先砸背着帽子的人
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local World = require("core.World")
local Entities = require("game.Entities")

local Bot = {}

-- 难度配置（模块级，Bot.Update 每帧读取；单机由 Standalone 切换，联机默认普通）
local diff_ = Settings.Difficulties[Settings.Difficulty.Normal]

---@param level integer Settings.Difficulty
function Bot.SetDifficulty(level)
    diff_ = Settings.Difficulties[level] or Settings.Difficulties[Settings.Difficulty.Normal]
end

---@return table
function Bot.GetDifficulty()
    return diff_
end

local CHECK_DISTANCE = 10.0
local STOP_DISTANCE = 0.3

local BALLISTIC_ANGLES = { 30, 38, 45, 55, 65 }

-- 防守位只有在「己方基地囤够帽子」时才放心出门
-- 开局每方只有 6 顶：防守位必须留守，否则对面两人冲家 8 秒就能把基地清空
local DEFEND_LEAVE_HATS = 8
-- 出门后基地又被搬空到阈值以下就回防（滞回，避免在阈值附近反复横跳）
local DEFEND_RETURN_HATS = 4
-- 防守位顺手捡帽子的范围：离门岗多近的散帽值得去捡（不远离基地）
local COLLECT_RADIUS = 9.0

-- 比分停滞计时：双方长时间都未得分时逐步提高进攻频率，避免防守僵局拖满全场
local STALE_RAMP = 6.0
local staleT_ = 0
local staleLastElapsed_ = -1
local staleLastTotal_ = -1

---@param p table
---@param opts? table { role }
---@return table
function Bot.Create(p, opts)
    opts = opts or {}
    -- 3 号位默认防守；单机 / 联机的真人席位不算在内
    local role = opts.role or ((p.slot == 3) and "Defender" or "Attacker")
    return {
        player = p,
        role = role,
        mode = "Defend",   -- 防守位：Defend（留守）/ Sortie（出击）；其他角色不使用
        sortieLow = false, -- Sortie 是否因落后/基地被搬空而发起的反击（回防阈值不同）
        state = "Steal",
        targetX = 0,
        targetY = 0,
        hasTarget = false,
        targetHatId = 0,
        targetPlayerId = 0,
        thinkTimer = 0,
        targetRefreshTimer = 0,
        chargeUntil = 0,
        nextAttackTime = 0,
        stuckTimer = 0,
        lastX = 0,
        lastY = 0,
        jumpWanted = false,
        jumpHeld = false,
        heldJump = false,
        jumpHoldTimer = 0,
        dodgeJump = false,
        dodgeCooldown = 0,
        strafeDir = (p.id % 2 == 0) and 1 or -1,
        strafeTimer = 0,
        chargeAimX = nil,
        chargeAimY = nil,
    }
end

-- ----------------------------------------------------------------------------
-- 弹道反解：给落点，算出让球正好砸到它的角度与速度
-- ----------------------------------------------------------------------------

---@param bot table
---@param tx number
---@param ty number
---@return boolean
local function ComputeBallistic(bot, tx, ty)
    local p = bot.player
    local ox, oy = Entities.ThrowPoint(p)
    local dx = tx - ox
    local dy = ty - oy
    local ax = math.abs(dx)
    if ax < 0.6 then return false end

    local g = Settings.Physics.Gravity * Settings.Snowball.GravityScale
    local dir = Util.Sign(dx)

    for _, deg in ipairs(BALLISTIC_ANGLES) do
        local rad = math.rad(deg)
        local denom = 2 * math.cos(rad) * math.cos(rad) * (ax * math.tan(rad) - dy)
        if denom > 0.05 then
            local v = math.sqrt(g * ax * ax / denom)
            if v >= Settings.Snowball.BaseThrowSpeed * 0.75
                and v <= Settings.Snowball.MaxThrowSpeed then
                p.input.aimX = dir * math.cos(rad)
                p.input.aimY = math.sin(rad)
                p.throwSpeedOverride = v
                return true
            end
        end
    end
    return false
end

-- ----------------------------------------------------------------------------
-- 局势查询
-- ----------------------------------------------------------------------------

--- 基地里属于某阵营、没被背着的帽子数
---@param camp integer
---@return integer
local function CountBaseHats(camp)
    local n = 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.camp == camp then n = n + 1 end
    end
    return n
end

--- 找闯进己方基地的敌人
---@param p table
---@return table|nil
local function FindIntruder(p)
    local base = World.GetBase(p.camp)
    if base == nil then return nil end
    local best, bestD = nil, math.huge
    for _, other in pairs(Entities.Players) do
        if other.camp ~= p.camp and not other.isStunned then
            local pos = other.node.position2D
            if pos.x >= base.minX - 1.5 and pos.x <= base.maxX + 1.5
                and pos.y >= base.minY and pos.y <= base.maxY then
                local d = math.abs(pos.x - p.node.position2D.x)
                if d < bestD then bestD = d; best = other end
            end
        end
    end
    return best
end

--- 最近的存活敌人（只算给定水平/直线距离上限内）
---@param p table
---@param maxDist number
---@return table|nil
---@return number
local function FindNearestEnemy(p, maxDist)
    local pos = p.node.position2D
    local best, bestD = nil, maxDist or math.huge
    for _, other in pairs(Entities.Players) do
        if other.camp ~= p.camp and not other.isStunned then
            local op = other.node.position2D
            local d = Util.Dist(pos.x, pos.y, op.x, op.y)
            if d <= bestD then
                bestD = d
                best = other
            end
        end
    end
    return best, bestD
end

--- 有没有敌方雪球正朝自己飞过来
---@param p table
---@return boolean
local function IncomingSnowball(p)
    local pos = p.node.position2D
    local g = Settings.Physics.Gravity * Settings.Snowball.GravityScale
    for _, ball in pairs(Entities.Snowballs) do
        if ball.ownerCamp ~= p.camp and not ball.hasHit then
            local bp = ball.node.position2D
            local bv = ball.body.linearVelocity
            for t = 0.1, 0.6, 0.1 do
                local x = bp.x + bv.x * t
                local y = bp.y + bv.y * t - 0.5 * g * t * t
                if math.abs(x - pos.x) < 0.8 and math.abs(y - pos.y) < 0.95 then
                    return true
                end
            end
        end
    end
    return false
end

-- ----------------------------------------------------------------------------
-- 目标选择
-- ----------------------------------------------------------------------------

--- 防守位门岗附近值得顺手捡的散帽（中立帽 / 被打掉的帽子）
--- 只捡离门岗 COLLECT_RADIUS 以内的，不追到敌方半场去
---@param p table
---@param postX number
---@param postY number
---@return table|nil
local function FindLooseHatNear(p, postX, postY)
    local px, py = p.node.position2D.x, p.node.position2D.y
    local best, bestD = nil, math.huge
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.cooldown <= 0 and hat.camp ~= p.camp then
            local hx, hy = hat.node.position2D.x, hat.node.position2D.y
            local dPost = Util.Dist(postX, postY, hx, hy)
            if dPost <= COLLECT_RADIUS then
                local d = Util.Dist(px, py, hx, hy)
                if d < bestD then bestD = d; best = hat end
            end
        end
    end
    return best
end

---@param sim table
---@param bot table
--- 比分态势（只用于 AI 节奏调节，不改角色数值/物理）
---@param sim table
---@param p table
---@return string "lead"|"chase"|"even"
local function ScoreState(sim, p)
    local isBlue = p.camp == Settings.Camp.Blue
    local myScore = isBlue and (sim.blueScore or 0) or (sim.redScore or 0)
    local oppScore = isBlue and (sim.redScore or 0) or (sim.blueScore or 0)
    if myScore - oppScore >= 2 then return "lead" end
    if oppScore - myScore >= 2 then return "chase" end
    return "even"
end

--- 进攻冷却倍率：落后 ≥2 分时更积极出手（追分节奏），不改变雪球/角色数值
---@param sim table
---@param p table
---@return number
local function AttackCooldownScale(sim, p)
    local s = (diff_.cooldownScale or 1)
    if staleT_ > STALE_RAMP then
        s = s * math.max(0.55, 1 - (staleT_ - STALE_RAMP) * 0.045)
    end
    if ScoreState(sim, p) == "chase" then return s * 0.78 end
    return s
end

local function CarryGoal(sim, p)
    -- 加时赛只背 1 顶（抢到金帽就往回跑）；领先 ≥2 分时也改为逐顶入库：
    -- 领先方回库更频繁、单趟收益降低，避免滚雪球，给落后方追平/反超的节奏窗口；
    -- 若比分已停滞较久则恢复正常搬运，配合停滞加速打破僵局
    if sim.suddenDeath then return 1 end
    if ScoreState(sim, p) == "lead" and staleT_ < 8.0 then return 1 end
    return 2
end

--- 乱斗目标选择：谁近捡谁（优先金帽），队友已盯上的降权；场上没帽子就在中场游走找敌人
---@param sim table
---@param bot table
local function ChooseBrawlTarget(sim, bot)
    local p = bot.player
    local px, py = p.node.position2D.x, p.node.position2D.y
    local best, bestScore = nil, math.huge
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.cooldown <= 0 and hat.camp ~= p.camp then
            local hx, hy = hat.node.position2D.x, hat.node.position2D.y
            local score = Util.Dist(px, py, hx, hy)
            if hat.golden then score = score - 12.0 end
            for _, other in pairs(sim.bots) do
                if other ~= bot and other.player.camp == p.camp
                    and other.targetHatId == hat.id then
                    score = score + 2.5
                    break
                end
            end
            if score < bestScore then
                bestScore = score
                best = hat
            end
        end
    end
    if best ~= nil then
        bot.state = "Collect"
        bot.targetHatId = best.id
        bot.targetPlayerId = 0
        bot.targetX = best.node.position2D.x
        bot.targetY = best.node.position2D.y
        bot.hasTarget = true
        return
    end
    bot.state = "Hunt"
    bot.targetHatId = 0
    bot.targetPlayerId = 0
    bot.targetX = math.sin((sim.time or 0) * 0.6 + (p.id or 0) * 1.3) * 10.0
    bot.targetY = -1.0
    bot.hasTarget = true
end

---@param sim table
---@param bot table
local function ChooseTarget(sim, bot)
    local p = bot.player
    local px, py = p.node.position2D.x, p.node.position2D.y
    local enemyCamp = p.camp == Settings.Camp.Blue and Settings.Camp.Red or Settings.Camp.Blue

    -- 1) 背够了就回家入库
    local carryGoal = CarryGoal(sim, p)
    if #p.wornHats >= carryGoal then
        bot.state = "Return"
        bot.targetHatId = 0
        bot.targetPlayerId = 0
        local base = World.GetBase(p.camp)
        if base then
            bot.targetX = (base.minX + base.maxX) * 0.5
            bot.targetY = base.minY + 1.0
            bot.hasTarget = true
        end
        return
    end

    -- 2) 防守位：基地里有敌人先回防；基地帽子够多才出门；留守时顺手捡门岗附近的散帽
    if bot.role == "Defender" then
        local intruder = FindIntruder(p)
        if intruder then
            bot.state = "Guard"
            bot.targetHatId = 0
            bot.targetPlayerId = intruder.id
            local ip = intruder.node.position2D
            bot.targetX = ip.x
            bot.targetY = ip.y
            bot.hasTarget = true
            return
        end

        local mine = CountBaseHats(p.camp)
        local base = World.GetBase(p.camp)
        local baseX = base and (base.minX + base.maxX) * 0.5 or px
        local baseY = base and (base.minY + base.maxY) * 0.5 or py
        local inward = p.camp == Settings.Camp.Blue and 1 or -1
        local postX = baseX + inward * 2.2
        local postY = base and (base.minY + 1.0) or py

        -- 防守 / 出击滞回：
        --   正常：己方囤够 8 顶出门压制，被打回 4 顶以下立刻回防；
        --   领先保护：领先 ≥2 分时基地未到 12 顶前留守，避免领先方 3 人压制把分差滚大；
        --   落后反击：己方落后 ≥2 分、对面囤了 8 顶以上且基地还有 3 顶以上时，
        --   防守位一起出击去抢对面帽堆（抢走即扣对面分）追分；
        --   反击后基地恢复到 6 顶回防；己方 ≤2 顶时立刻回防，避免被清空。
        local myScore = p.camp == Settings.Camp.Blue and sim.blueScore or sim.redScore
        local oppScore = p.camp == Settings.Camp.Blue and sim.redScore or sim.blueScore
        local deficit = (oppScore or 0) - (myScore or 0)
        local leaveNeed = (deficit <= -2) and (DEFEND_LEAVE_HATS + 4) or DEFEND_LEAVE_HATS
        if bot.mode == "Defend" then
            if mine >= leaveNeed then
                bot.mode = "Sortie"
                bot.sortieLow = false
            elseif CountBaseHats(enemyCamp) >= DEFEND_LEAVE_HATS
                and (mine <= DEFEND_RETURN_HATS or (deficit >= 2 and mine >= 3)) then
                bot.mode = "Sortie"
                bot.sortieLow = true
            end
        elseif bot.sortieLow then
            if mine >= DEFEND_LEAVE_HATS - 2 or mine <= 2 then
                bot.mode = "Defend"
                bot.sortieLow = false
            end
        elseif mine <= DEFEND_RETURN_HATS then
            bot.mode = "Defend"
        end

        if bot.mode == "Defend" then
            -- 2a) 手里已经捡到帽子：先回库入库
            if #p.wornHats > 0 and base then
                bot.state = "Return"
                bot.targetHatId = 0
                bot.targetPlayerId = 0
                bot.targetX = baseX
                bot.targetY = postY
                bot.hasTarget = true
                return
            end

            -- 2b) 门岗附近有散帽：去捡（捡完回库），不远离基地
            local hat = FindLooseHatNear(p, postX, postY)
            if hat then
                bot.state = "Collect"
                bot.targetHatId = hat.id
                bot.targetPlayerId = 0
                bot.targetX = hat.node.position2D.x
                bot.targetY = hat.node.position2D.y
                bot.hasTarget = true
                return
            end

            -- 2c) 守在基地门口，等帽子刷新 / 等队友搬回来 / 等敌人上门
            -- 在基地前沿来回巡逻（避免像木桩一样站着蓄力）
            bot.state = "Guard"
            bot.targetHatId = 0
            bot.targetPlayerId = 0
            if base then
                local patrol = 0.5 + 0.5 * math.sin((sim.time or 0) * 1.6 + (p.id or 0) * 1.7)
                bot.targetX = baseX + inward * (1.0 + 1.2 * patrol)
                bot.targetY = postY
                bot.hasTarget = true
                return
            end
        end
        -- Sortie：基地已经囤够，直接走下面的抢帽子逻辑当进攻手用
    end

    -- 3) 找最值得抢的帽子：敌方帽子优先，队友已在追的降权
    local best, bestScore = nil, math.huge
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.cooldown <= 0 and hat.camp ~= p.camp then
            local hx, hy = hat.node.position2D.x, hat.node.position2D.y
            local score = Util.Dist(px, py, hx, hy)
            -- 中立帽加一点折扣，优先抢对面基地里的
            if hat.camp == Settings.Camp.Middle then score = score + 4.0 end
            -- 加时赛金帽最优先
            if hat.golden then score = score - 12.0 end
            -- 队友已经盯上的帽子降权，避免扎堆
            for _, other in pairs(sim.bots) do
                if other ~= bot and other.player.camp == p.camp
                    and other.targetHatId == hat.id then
                    score = score + 6.0
                    break
                end
            end
            if score < bestScore then
                bestScore = score
                best = hat
            end
        end
    end

    if best then
        bot.state = "Steal"
        bot.targetHatId = best.id
        bot.targetPlayerId = 0
        bot.targetX = best.node.position2D.x
        bot.targetY = best.node.position2D.y
        bot.hasTarget = true
        return
    end

    -- 4) 场上没帽子可抢：去对面基地门口蹲着
    local enemyBase = World.GetBase(enemyCamp)
    bot.targetHatId = 0
    bot.targetPlayerId = 0
    if enemyBase then
        bot.state = "Hunt"
        bot.targetX = (enemyBase.minX + enemyBase.maxX) * 0.5
        bot.targetY = enemyBase.minY + 1.0
        bot.hasTarget = true
    else
        bot.hasTarget = false
    end
end

-- ----------------------------------------------------------------------------
-- 转向与跳跃
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
local function SteerTowards(sim, bot)
    local p = bot.player
    local pos = p.node.position2D
    local dx = bot.targetX - pos.x
    local dy = bot.targetY - pos.y

    if math.abs(dx) < 0.45 then
        p.input.moveX = 0
    else
        p.input.moveX = Util.Sign(dx)
        p.facing = Util.Sign(dx)
    end

    local wantJump = false
    if p.isGrounded then
        local dir = math.abs(dx) > 0.05 and Util.Sign(dx) or p.facing
        local originY = pos.y - 0.55
        -- 前方有墙
        local wallAhead = sim:RaycastGround(
            Vector2(pos.x, originY), Vector2(pos.x + dir * 0.65, originY)) ~= nil
        -- 目标在上方
        local needsHeight = dy > 0.9 and math.abs(dx) < 4.5
        if wallAhead or needsHeight then wantJump = true end
    end

    -- 只在「按下」的瞬间跳，避免贴墙连跳
    if wantJump and not bot.jumpHeld then
        bot.jumpWanted = true
    elseif not wantJump then
        bot.jumpWanted = false
    end
end

---@param bot table
---@param dt number
local function DetectStuck(bot, dt)
    local p = bot.player
    if math.abs(p.input.moveX) < 0.01 then
        bot.stuckTimer = 0
        bot.lastX, bot.lastY = p.node.position2D.x, p.node.position2D.y
        return
    end

    local pos = p.node.position2D
    if Util.Dist(pos.x, pos.y, bot.lastX, bot.lastY) < 0.05 then
        bot.stuckTimer = bot.stuckTimer + dt
    else
        bot.stuckTimer = 0
        bot.lastX, bot.lastY = pos.x, pos.y
    end

    if bot.stuckTimer > 0.7 and p.isGrounded then
        bot.jumpWanted = true
        bot.stuckTimer = 0
    end
end

-- ----------------------------------------------------------------------------
-- 战斗走位（蓄力/近身时保持移动，不再站桩搓雪球）
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
---@param dt number
---@return boolean overridden 是否接管了本帧移动
local function CombatMove(sim, bot, dt)
    local p = bot.player
    local pos = p.node.position2D
    local enemy, dist = FindNearestEnemy(p, CHECK_DISTANCE)
    if enemy == nil then return false end
    local nearTarget = math.abs((bot.targetX or pos.x) - pos.x) < 0.8
    -- 蓄力时必走位；在目标点停留且敌人贴近时也走位躲一下
    if not (p.isCharging or (nearTarget and dist <= 5.5)) then return false end

    bot.strafeTimer = bot.strafeTimer - dt
    if bot.strafeTimer <= 0 then
        bot.strafeTimer = 0.5 + Util.Random() * 0.4
        bot.strafeDir = -(bot.strafeDir or 1)
    end
    local dir = bot.strafeDir or 1
    local ex = enemy.node.position2D.x
    -- 离敌人太近先拉开距离
    if dist < 2.6 then
        local away = Util.Sign(pos.x - ex)
        if away == 0 then away = dir end
        dir = away
    end
    -- 场地边界内收
    local bounds = World.Level().CameraBounds
    if pos.x <= bounds.leftEdge + 1.2 then
        dir = 1
    elseif pos.x >= bounds.rightEdge - 1.2 then
        dir = -1
    end
    -- 防守位无入侵者时只在门岗附近小范围走位，不离岗
    if bot.state == "Guard" and bot.targetPlayerId == 0 then
        local home = bot.targetX or pos.x
        if pos.x > home + 1.5 then
            dir = -1
        elseif pos.x < home - 1.5 then
            dir = 1
        end
    end
    p.input.moveX = dir
    p.facing = dir
    return true
end

-- ----------------------------------------------------------------------------
-- 攻击
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
local function TryAttack(sim, bot)
    local p = bot.player
    if p.isCharging or p.isStunned then return end
    if sim.time < bot.nextAttackTime then return end

    -- 选目标：优先砸背着帽子的人，其次看距离
    local target, bestScore = nil, math.huge
    local px, py = p.node.position2D.x, p.node.position2D.y
    for _, other in pairs(Entities.Players) do
        if other.camp ~= p.camp and not other.isStunned then
            local d = Util.Dist(px, py, other.node.position2D.x, other.node.position2D.y)
            if d <= CHECK_DISTANCE then
                local score = d
                if #other.wornHats > 0 then score = score - 4.0 end
                if other.id == bot.targetPlayerId then score = score - 3.0 end
                if score < bestScore then
                    bestScore = score
                    target = other
                end
            end
        end
    end

    if not target then return end
    local tp = target.node.position2D
    -- 离太近不扔（会糊自己脸上）
    if Util.Dist(px, py, tp.x, tp.y) < 1.2 then return end

    -- 难度影响瞄准误差：简单档偏得明显，困难档几乎精确
    local err = diff_.aimError or 0
    local tx = tp.x + Util.Random(-err, err)
    local ty = tp.y + Util.Random(-err * 0.4, err * 0.4)
    if not ComputeBallistic(bot, tx, ty) then
        bot.nextAttackTime = sim.time + 0.4 * AttackCooldownScale(sim, p)
        return
    end

    Entities.BeginCharge(sim, p)
    if not p.isCharging then
        bot.nextAttackTime = sim.time + 0.5 * AttackCooldownScale(sim, p)
        return
    end
    -- 记住本次瞄准的落点：蓄力期间走位导致朝向/出手点变化时每帧重算弹道
    bot.chargeAimX = tx
    bot.chargeAimY = ty
    bot.chargeUntil = sim.time + Util.Random(diff_.chargeMin or 0.5, diff_.chargeMax or 0.95)
end

-- ----------------------------------------------------------------------------
-- 每帧决策
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
---@param dt number
function Bot.Update(sim, bot, dt)
    local p = bot.player

    -- 全局比分停滞计时（每帧只按 elapsed 推进一次；进球或重开清零）
    local el = sim.elapsed or 0
    local total = (sim.blueScore or 0) + (sim.redScore or 0)
    if staleLastElapsed_ ~= el then
        if staleLastElapsed_ < 0 or el < staleLastElapsed_ or total ~= staleLastTotal_ then
            staleT_ = 0
        else
            staleT_ = staleT_ + math.max(0, el - staleLastElapsed_)
        end
        staleLastElapsed_ = el
        staleLastTotal_ = total
    end

    if not sim:CanControl() or p.isStunned or p.isDown then
        p.input.moveX = 0
        p.input.jumpHeld = false
        p.input.chargeHeld = false
        bot.jumpWanted = false
        bot.jumpHeld = false
        bot.heldJump = false
        bot.jumpHoldTimer = 0
        bot.dodgeJump = false
        return
    end

    -- 乱斗：每个人自由找帽戴帽（不回家、不守基地）
    if sim.mode == "brawl" then
        p.carryCap = Settings.Carry.CarrySoftLimit
        bot.targetRefreshTimer = bot.targetRefreshTimer - dt
        if bot.targetRefreshTimer <= 0 then
            bot.targetRefreshTimer = diff_.thinkInterval or 0.25
            ChooseBrawlTarget(sim, bot)
        end
    else
        -- 单趟搬运目标：加时赛 / 大比分领先时只背 1 顶，平时 2 顶（见 CarryGoal）
        p.carryCap = CarryGoal(sim, p)

        bot.targetRefreshTimer = bot.targetRefreshTimer - dt
        if bot.targetRefreshTimer <= 0 then
            bot.targetRefreshTimer = diff_.thinkInterval or 0.25
            ChooseTarget(sim, bot)
        end
    end

    -- 攻击节奏：蓄满就松手
    if p.isCharging then
        if bot.chargeAimX ~= nil then
            ComputeBallistic(bot, bot.chargeAimX, bot.chargeAimY)
        end
        if sim.time >= bot.chargeUntil then
            Entities.EndCharge(sim, p)
            bot.chargeAimX = nil
            bot.chargeAimY = nil
            bot.nextAttackTime = sim.time + Util.Random(0.5, 1.2) * AttackCooldownScale(sim, p)
        end
    end

    if bot.hasTarget then
        SteerTowards(sim, bot)
    else
        p.input.moveX = 0
    end
    CombatMove(sim, bot, dt)

    -- 乱斗：目标/帽子在头顶上方、空中还有跳数时补一段跳（够到高处的悬空帽 / 高台）
    if sim.mode == "brawl" and bot.hasTarget and not p.isGrounded and p.jumpsLeft > 0 then
        local pos = p.node.position2D
        if bot.targetY - pos.y > 0.5 and p.body.linearVelocity.y < 1.5 and not bot.heldJump
            and not p.isCharging then
            bot.jumpWanted = true
            bot.dodgeJump = false
        end
    end

    TryAttack(sim, bot)
    DetectStuck(bot, dt)

    -- 躲雪球：有敌方雪球正朝自己飞来就起跳（受难度躲球率影响）
    -- 蓄力/边打边走时也允许起跳躲避，否则困难档几乎全程在蓄力，永远不躲球
    bot.dodgeCooldown = math.max(0, bot.dodgeCooldown - dt)
    if bot.dodgeCooldown <= 0 and p.isGrounded then
        if IncomingSnowball(p) and Util.Random() < (diff_.dodgeChance or 0.75) then
            bot.jumpWanted = true
            bot.dodgeJump = true
            bot.dodgeCooldown = 0.8
        end
    end

    -- 跳跃：按住一小段时间再松开，否则可变跳高会把起跳速度直接砍到 45%，
    -- AI 只能小跳、上不了高处也蹦不过障碍；躲雪球用小跳（短按）保持灵活
    bot.jumpHoldTimer = math.max(0, bot.jumpHoldTimer - dt)
    if bot.jumpHoldTimer <= 0 then bot.heldJump = false end
    if bot.jumpWanted and not bot.heldJump then
        bot.jumpWanted = false
        bot.heldJump = true
        bot.jumpHoldTimer = bot.dodgeJump and 0.12 or 0.44
        bot.dodgeJump = false
    end
    if not bot.jumpWanted then bot.dodgeJump = false end
    bot.jumpHeld = bot.heldJump
    p.input.jumpHeld = bot.jumpHeld

    p.input.chargeHeld = p.isCharging
end

return Bot
