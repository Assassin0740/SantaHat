-- ============================================================================
-- Tutorial.lua — 新手教程关卡状态机（走路 → 丢雪球 → 带一顶圣诞帽回己方基地）
-- 只做步骤判定与目标点计算，不直接绘制、不依赖 Hud（Hud 每帧读状态渲染引导）。
-- ============================================================================

local Settings = require("config.Settings")
local Text = require("config.Text")
local Entities = require("game.Entities")
local World = require("core.World")

local Tutorial = {}

local st = {
    active = false,
    step = 0,              -- 0=未开启 1=走路 2=丢雪球 3=带帽回家 4=完成展示
    steps = Settings.Tutorial.Steps,
    time = 0,
    stepTime = 0,
    playerId = 0,
    camp = 0,
    player = nil,
    startX = 0,
    toward = 1,
    walkTargetX = 0,
    throwTargetX = 0,
    throwTargetY = 0,
    thrown = false,
    deposited = false,
    stepStartDeposited = 0,
    wornCount = 0,
    marker = nil,
}

--- 按当前步骤与玩家状态刷新世界目标点（金色走路标记 / 靶心 / 最近的敌方帽或己方基地）
local function ResolveMarker()
    local player = st.player
    if not st.active or player == nil or player.node == nil then
        st.marker = nil
        return
    end
    local groundY = World.GroundTop()
    if st.step == 1 then
        st.marker = { kind = "walk", x = st.walkTargetX, y = groundY + 0.08 }
    elseif st.step == 2 then
        st.marker = { kind = "throw", x = st.throwTargetX, y = st.throwTargetY }
    elseif st.step == 3 then
        local worn = #(player.wornHats or {})
        st.wornCount = worn
        if worn > 0 then
            local base = World.GetBase(player.camp)
            local bx = (base ~= nil) and base.cx or player.node.position2D.x
            st.marker = { kind = "home", x = bx, y = groundY + 0.12 }
        else
            local opp = (player.camp == Settings.Camp.Blue) and Settings.Camp.Red or Settings.Camp.Blue
            local px = player.node.position2D.x
            local best, bestD = nil, math.huge
            for _, hat in pairs(Entities.Hats) do
                if hat.node ~= nil and not hat.carried and hat.camp == opp then
                    local hp = hat.node.position2D
                    local d = math.abs(hp.x - px)
                    if d < bestD then
                        bestD = d
                        best = hat
                    end
                end
            end
            if best ~= nil then
                local hp = best.node.position2D
                st.marker = { kind = "hat", x = hp.x, y = hp.y + 0.75 }
            else
                local base = World.GetBase(opp)
                local bx = (base ~= nil) and base.cx or 0
                st.marker = { kind = "base", x = bx, y = groundY + 0.12 }
            end
        end
    else
        st.marker = nil
    end
end

function Tutorial.Reset()
    st.active = false
    st.step = 0
    st.steps = Settings.Tutorial.Steps
    st.time = 0
    st.stepTime = 0
    st.playerId = 0
    st.camp = 0
    st.player = nil
    st.startX = 0
    st.toward = 1
    st.walkTargetX = 0
    st.throwTargetX = 0
    st.throwTargetY = 0
    st.thrown = false
    st.deposited = false
    st.stepStartDeposited = 0
    st.wornCount = 0
    st.marker = nil
end

---@param enabled boolean
---@param sim table|nil
---@param player table|nil
---@return boolean started
function Tutorial.Start(enabled, sim, player)
    Tutorial.Reset()
    if enabled ~= true or player == nil or player.node == nil then return false end
    local T = Settings.Tutorial
    local pos = player.node.position2D
    local groundY = World.GroundTop()
    local toward = (player.camp == Settings.Camp.Red) and -1 or 1
    st.active = true
    st.step = 1
    st.steps = T.Steps
    st.playerId = player.id
    st.camp = player.camp
    st.player = player
    st.startX = pos.x
    st.toward = toward
    st.walkTargetX = pos.x + toward * T.WalkMarkerAhead
    st.throwTargetX = pos.x + toward * T.ThrowMarkerAhead
    st.throwTargetY = groundY + T.ThrowMarkerHeight
    st.stepStartDeposited = (player.stats and player.stats.deposited or 0)
    ResolveMarker()
    return true
end

--- 教程进度判定：走路达到距离 → 丢出雪球 → 入库一顶帽子 → 展示完成提示后收起
---@param dt number
---@param sim table|nil
---@param player table|nil
---@return integer|nil changedTo 本帧切换到的新步骤（4=刚完成带帽回家）
function Tutorial.Update(dt, sim, player)
    if not st.active then return nil end
    st.time = st.time + dt
    st.stepTime = st.stepTime + dt
    if sim ~= nil and sim.state == 3 then
        Tutorial.Reset()
        return nil
    end
    if sim ~= nil and sim.state == 0 then
        Tutorial.Reset()
        return nil
    end
    if player == nil or player.node == nil then
        st.marker = nil
        return nil
    end
    st.player = player
    local T = Settings.Tutorial
    local playing = (sim == nil) or (sim.state == 2)
    local changedTo = nil
    if playing then
        if st.step == 1 then
            local moved = (player.node.position2D.x - st.startX) * st.toward
            if moved >= T.WalkDistance then
                st.step = 2
                st.stepTime = 0
                changedTo = 2
            end
        elseif st.step == 2 then
            if st.thrown then
                st.step = 3
                st.stepTime = 0
                st.stepStartDeposited = (player.stats and player.stats.deposited or 0)
                st.wornCount = #(player.wornHats or {})
                changedTo = 3
            end
        elseif st.step == 3 then
            local dep = (player.stats and player.stats.deposited or 0)
            if st.deposited or dep > st.stepStartDeposited then
                st.step = 4
                st.stepTime = 0
                st.deposited = true
                changedTo = 4
            end
        elseif st.step == 4 then
            if st.stepTime >= T.DoneShowTime then
                Tutorial.Reset()
                return nil
            end
        end
    end
    ResolveMarker()
    return changedTo
end

--- 对局事件钩子：只认本地玩家的「投出雪球」与「入库帽子」
---@param ev table
function Tutorial.OnEvent(ev)
    if not st.active or ev == nil then return end
    if st.playerId ~= 0 and ev.playerId ~= st.playerId then return end
    if st.step == 2 and ev.event == "Throw" then
        st.thrown = true
    elseif st.step == 3 and ev.event == "Deposit" and (ev.dropped or 0) >= 1 then
        st.deposited = true
    end
end

---@return string|nil
function Tutorial.GetText()
    if not st.active then return nil end
    local T = Settings.Tutorial
    if st.step == 1 then
        return string.format(Text.tutStepFormat, 1, T.Steps, Text.tutWalk)
    elseif st.step == 2 then
        return string.format(Text.tutStepFormat, 2, T.Steps, Text.tutThrow)
    elseif st.step == 3 then
        local tip = (st.wornCount > 0) and Text.tutCarryBack or Text.tutGetHat
        return string.format(Text.tutStepFormat, 3, T.Steps, tip)
    elseif st.step == 4 then
        return Text.tutDone
    end
    return nil
end

---@return table 教程状态快照（供 HUD 绘制与自动化验证）
function Tutorial.GetState()
    local m = st.marker
    return {
        active = st.active,
        step = st.step,
        steps = st.steps,
        done = st.step == 4,
        text = Tutorial.GetText(),
        time = st.time,
        stepTime = st.stepTime,
        playerId = st.playerId,
        toward = st.toward,
        startX = st.startX,
        walkTargetX = st.walkTargetX,
        throwTargetX = st.throwTargetX,
        throwTargetY = st.throwTargetY,
        thrown = st.thrown,
        deposited = st.deposited,
        wornCount = st.wornCount,
        marker = m and { kind = m.kind, x = m.x, y = m.y } or nil,
    }
end

return Tutorial
