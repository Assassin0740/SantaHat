-- ============================================================================
-- validate_leak.lua — 连续 3 局单机对局稳定性 / 泄漏检查
-- 每局自然打满 90 秒，结算后记录帽子/雪球/玩家/场景子节点/事件队列/内存，
-- 三局对比计数保持稳定；每局之间用 Restart + StartMatch 走真实重开流程。
-- ============================================================================

local Standalone = require("network.Standalone")
local Entities = require("game.Entities")
local Profile = require("core.Profile")
local Settings = require("config.Settings")

Standalone.Start()

local sim = Standalone.GetSim()
local t = 0
local match = 0
local phase = "idle"
local phaseTimer = 0
local snaps = {}
local startSnaps = {}
local passCount, failCount = 0, 0

local function P(fmt, ...)
    print("[LEAK] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then
        passCount = passCount + 1
        P("CHECK %s PASS %s", name, detail or "")
    else
        failCount = failCount + 1
        P("CHECK %s FAIL %s", name, detail or "")
    end
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function Snapshot(label)
    collectgarbage("collect")
    collectgarbage("collect")
    local scene = sim.scene
    local children = scene and scene:GetChildren(false) or {}
    local s = {
        label = label,
        hats = Count(Entities.Hats),
        balls = Count(Entities.Snowballs),
        players = Count(Entities.Players),
        children = #children,
        events = #sim.eventQueue,
        memKB = math.floor(collectgarbage("count")),
    }
    s.staticNodes = s.children - s.hats - s.balls
    P("%s hats=%d balls=%d players=%d sceneChildren=%d staticNodes=%d eventQueue=%d memKB=%d",
        label, s.hats, s.balls, s.players, s.children, s.staticNodes, s.events, s.memKB)
    return s
end

local function BeginMatch()
    match = match + 1
    Standalone.StartMatch("lazi")
    phase = "playing"
    phaseTimer = 0
    -- 重开后立刻快照：飞行雪球应被清空、帽堆重新摆 12 顶
    local st = { balls = Count(Entities.Snowballs), hats = Count(Entities.Hats),
                 events = #sim.eventQueue }
    startSnaps[#startSnaps + 1] = st
    P("START#%d state=%d balls=%d hats=%d", match, sim.state, st.balls, st.hats)
end

local function OnGameOver()
    phase = "over"
    phaseTimer = 0
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "idle" then
        if t > 0.8 then BeginMatch() end
        return
    end

    if phase == "playing" then
        if sim.state == sim.STATE.GameOver then
            OnGameOver()
        elseif phaseTimer > 130 then
            P("TIMEOUT#%d state=%d elapsed=%.1f left=%.1f", match, sim.state, sim.elapsed, sim.timeLeft)
            Check("match" .. match .. "_timeout", false)
            phase = "done"
        end
        return
    end

    if phase == "over" then
        if phaseTimer >= 0.3 then
            local label = "END#" .. match
            local snap = Snapshot(label)
            snap.score = string.format("%d:%d", sim.blueScore, sim.redScore)
            snap.winner = sim.winner
            snap.reason = sim.reason
            snaps[#snaps + 1] = snap
            P("SCORE#%d %d:%d winner=%d reason=%d", match, sim.blueScore, sim.redScore, sim.winner, sim.reason)

            if match < 3 then
                Standalone.Restart()
                phase = "restarting"
                phaseTimer = 0
            else
                -- 三局对比
                local a, b, c = snaps[1], snaps[2], snaps[3]
                local sa, sb, sc = startSnaps[1], startSnaps[2], startSnaps[3]
                Check("three_matches", #snaps == 3)
                -- 帽子总数 = 12 初始 + 中立帽刷新（每 8 秒最多 1 顶，90 秒上限 23 顶）。
                -- 中立帽是否因场上同色未清而少刷属正常节奏差异，只允许 ±2 波动且不随局数累积增长。
                local neutralCap = Settings.Match.StartHatsPerBase * 2
                    + math.floor(Settings.Match.Duration / Settings.Match.NeutralSpawnInterval)
                local hatsMax = math.max(a.hats, b.hats, c.hats)
                local hatsMin = math.min(a.hats, b.hats, c.hats)
                Check("hats_bounded", hatsMin >= Settings.Match.StartHatsPerBase * 2
                    and hatsMax <= neutralCap and hatsMax - hatsMin <= 2,
                    string.format("%d/%d/%d cap=%d", a.hats, b.hats, c.hats, neutralCap))
                -- 重开瞬间必须没有残留飞行雪球、帽堆重置为 12 顶
                Check("restart_clean", sa.balls == 0 and sb.balls == 0 and sc.balls == 0
                    and sa.hats == Settings.Match.StartHatsPerBase * 2
                    and sb.hats == Settings.Match.StartHatsPerBase * 2
                    and sc.hats == Settings.Match.StartHatsPerBase * 2,
                    string.format("balls %d/%d/%d hats %d/%d/%d",
                        sa.balls, sb.balls, sc.balls, sa.hats, sb.hats, sc.hats))
                -- 终局允许有正在飞行的雪球（正常局内残留，下一局重置），数量有上限
                Check("end_balls_sane", a.balls <= 4 and b.balls <= 4 and c.balls <= 4,
                    string.format("%d/%d/%d", a.balls, b.balls, c.balls))
                Check("players_stable", a.players == 6 and b.players == 6 and c.players == 6,
                    string.format("%d/%d/%d", a.players, b.players, c.players))
                -- 场景子节点 = 静态节点（地面/平台/基地/跳板等） + 帽子节点 + 雪球节点；
                -- 去掉会自然波动的帽子和飞行雪球后，静态节点数三局必须完全一致。
                Check("children_stable", a.staticNodes == b.staticNodes and b.staticNodes == c.staticNodes,
                    string.format("static %d/%d/%d (children %d/%d/%d)",
                        a.staticNodes, b.staticNodes, c.staticNodes,
                        a.children, b.children, c.children))
                Check("event_queue_clear", c.events == 0, "queue=" .. tostring(c.events))
                Check("memory_bounded", c.memKB <= a.memKB + 2048,
                    string.format("memKB %d -> %d -> %d", a.memKB, b.memKB, c.memKB))
                local rec = Profile.Records()
                Check("records_grew", rec.games == 3,
                    string.format("games=%d wins=%d losses=%d streak=%d bestStreak=%d",
                        rec.games, rec.wins, rec.losses, rec.streak, rec.bestStreak))
                Check("match_states_reset", sim.state == sim.STATE.GameOver and sim.winner ~= 0)
                P("RESULT pass=%d fail=%d", passCount, failCount)
                phase = "done"
            end
        end
        return
    end

    if phase == "restarting" then
        if phaseTimer >= 0.25 then
            if sim.state == sim.STATE.Selecting then
                BeginMatch()
            end
        end
        return
    end
end

P("entry loaded")
