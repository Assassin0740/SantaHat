-- ============================================================================
-- Bot.lua — AI 决策（移植自 AIPlayer.cs）
-- 只产出输入（移动 / 跳跃 / 蓄力 / 瞄准），其余逻辑全部复用 Entities 的玩家实现。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local World = require("core.World")
local Entities = require("game.Entities")

local Bot = {}

local CHECK_DISTANCE = 10.0
local JUMP_TRIGGER_DISTANCE = 1.0
local STOP_DISTANCE = 0.3

local BALLISTIC_ANGLES = { 30, 38, 45, 55, 65 }

---@param p table
---@return table
function Bot.Create(p)
    return {
        player = p,
        state = "Steal",
        targetX = 0,
        targetY = 0,
        hasTarget = false,
        thinkTimer = 0,
        targetRefreshTimer = 0,
        chargeUntil = 0,
        nextAttackTime = 0,
        stuckTimer = 0,
        lastX = 0,
        lastY = 0,
        jumpWanted = false,
        jumpHeld = false,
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
-- 目标选择
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
local function ChooseTarget(sim, bot)
    local p = bot.player

    -- 1) 背够了就回家入库
    local carryGoal = sim.suddenDeath and 1 or 2
    if #p.wornHats >= carryGoal then
        bot.state = "Return"
        local base = World.GetBase(p.camp)
        if base then
            bot.targetX = (base.minX + base.maxX) * 0.5
            bot.targetY = base.minY + 1.0
            bot.hasTarget = true
        end
        return
    end

    -- 2) 找最近的「能抢的帽子」：敌方帽子 + 中立帽
    local best, bestScore = nil, math.huge
    local px, py = p.node.position2D.x, p.node.position2D.y
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.cooldown <= 0 and hat.camp ~= p.camp then
            local hx, hy = hat.node.position2D.x, hat.node.position2D.y
            local d = Util.Dist(px, py, hx, hy)
            -- 中立帽加一点折扣，优先抢对面基地里的
            if hat.camp == Settings.Camp.Middle then d = d + 4.0 end
            if d < bestScore then
                bestScore = d
                best = hat
            end
        end
    end

    if best then
        bot.state = "Steal"
        bot.targetX = best.node.position2D.x
        bot.targetY = best.node.position2D.y
        bot.hasTarget = true
        return
    end

    -- 3) 场上没帽子可抢：去对面基地门口蹲着
    local enemyCamp = p.camp == Settings.Camp.Blue and Settings.Camp.Red or Settings.Camp.Blue
    local enemyBase = World.GetBase(enemyCamp)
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
-- 攻击
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
local function TryAttack(sim, bot)
    local p = bot.player
    if p.isCharging or p.isStunned then return end
    if sim.time < bot.nextAttackTime then return end

    -- 找最近的敌方玩家
    local target, bestDist = nil, math.huge
    local px, py = p.node.position2D.x, p.node.position2D.y
    for _, other in pairs(Entities.Players) do
        if other.camp ~= p.camp and not other.isStunned then
            local d = Util.Dist(px, py, other.node.position2D.x, other.node.position2D.y)
            if d < bestDist then
                bestDist = d
                target = other
            end
        end
    end

    if not target then return end
    if bestDist > CHECK_DISTANCE then return end
    -- 离太近不扔（会糊自己脸上）
    if bestDist < 1.2 then return end

    local tp = target.node.position2D
    if not ComputeBallistic(bot, tp.x, tp.y) then
        bot.nextAttackTime = sim.time + 0.4
        return
    end

    Entities.BeginCharge(sim, p)
    if not p.isCharging then
        bot.nextAttackTime = sim.time + 0.5
        return
    end
    bot.chargeUntil = sim.time + Util.Random(0.5, 0.95)
end

-- ----------------------------------------------------------------------------
-- 每帧决策
-- ----------------------------------------------------------------------------

---@param sim table
---@param bot table
---@param dt number
function Bot.Update(sim, bot, dt)
    local p = bot.player

    if not sim:CanControl() or p.isStunned then
        p.input.moveX = 0
        p.input.jumpHeld = false
        p.input.chargeHeld = false
        bot.jumpWanted = false
        return
    end

    bot.targetRefreshTimer = bot.targetRefreshTimer - dt
    if bot.targetRefreshTimer <= 0 then
        bot.targetRefreshTimer = 0.25
        ChooseTarget(sim, bot)
    end

    -- 攻击节奏：蓄满就松手
    if p.isCharging then
        if sim.time >= bot.chargeUntil then
            Entities.EndCharge(sim, p)
            bot.nextAttackTime = sim.time + Util.Random(0.5, 1.2)
        end
    end

    if bot.hasTarget then
        SteerTowards(sim, bot)
    else
        p.input.moveX = 0
    end

    TryAttack(sim, bot)
    DetectStuck(bot, dt)

    -- 跳跃：按下瞬间触发一次
    local pressed = bot.jumpWanted
    bot.jumpHeld = pressed
    if pressed then bot.jumpWanted = false end
    p.input.jumpHeld = pressed

    p.input.chargeHeld = p.isCharging
end

return Bot
