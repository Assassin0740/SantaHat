-- ============================================================================
-- validate_perf.lua — 桌面预览性能基线（帧耗时 / 内存 / 节点）
-- 本地席位同样交给 Bot 跑满一局再重开第二局，统计对局中每帧 os.clock 耗时：
--   平均帧耗时、p95、p99、最差帧；Lua 内存峰值与两局间增长；场景子节点数。
-- 说明：预览机为桌面环境，低端真机帧率/包体仍需真机测量，本脚本只提供可复现基线。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Bot = require("game.Bot")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

local WARMUP_FRAMES = 60
local MAX_AVG_MS = 16.0
local MAX_P95_MS = 25.0
local MAX_P99_MS = 50.0
local MAX_MEM_GROWTH_KB = 768
local SECOND_MATCH_FRAMES = 420

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
local pass, fail = 0, 0
local t, pt = 0, 0
local phase = "init"
local frame = 0
local matchIdx = 0
local samples = {}
local memStart, memPeak, memEnd = 0, 0, 0
local nodeStart, nodeEnd = 0, 0
local countdownSeen = false
local fullMatchDone = false
local gameOver = { winner = 0, blue = 0, red = 0, elapsed = 0 }
local secondStarted = false
local secondFrames = 0
local result = {}

local function P(fmt, ...)
    print("[PERF] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function MeasureMem()
    collectgarbage("collect")
    collectgarbage("collect")
    return math.floor(collectgarbage("count"))
end

local function CountNodes()
    local n = 0
    for _, p in pairs(Entities.Players) do
        if p.node then n = n + 1 end
    end
    for _, h in pairs(Entities.Hats) do
        if h.node then n = n + 1 end
    end
    for _, b in pairs(Entities.Snowballs) do
        if b.node then n = n + 1 end
    end
    return n
end

local simBot = Bot.Create(me, { role = "Attacker" })
sim.bots[me.id] = simBot

local function Percentile(sorted, q)
    if #sorted == 0 then return 0 end
    local idx = math.max(1, math.min(#sorted, math.ceil(#sorted * q)))
    return sorted[idx]
end

local function StartNext()
    matchIdx = matchIdx + 1
    local charId = matchIdx == 1 and "lazi" or "leizi"
    Standalone.StartMatch(charId)
    if matchIdx == 1 then
        memStart = MeasureMem()
        memPeak = memStart
        nodeStart = CountNodes()
    end
    countdownSeen = false
    phase = "playing"
    pt = 0
    P("START#%d char=%s", matchIdx, charId)
end

local finishScript = false
local lastClock = nil

Standalone.onTick = function(dt)
    if finishScript then return end
    -- 相邻两次 onTick 的 os.clock 差值 = 一整个引擎帧（更新+渲染）的主线程耗时
    local now = os.clock()
    if lastClock ~= nil and sim.state == sim.STATE.Playing and frame > WARMUP_FRAMES then
        samples[#samples + 1] = (now - lastClock) * 1000
    end
    lastClock = now
    t = t + dt
    pt = pt + dt
    frame = frame + 1

    if phase == "init" then
        if t > 0.5 then
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            StartNext()
        end
        return
    end

    if phase == "playing" then
        if matchIdx == 2 then secondFrames = secondFrames + 1 end
        if sim.state == sim.STATE.Countdown then countdownSeen = true end

        if frame % 300 == 0 then
            local m = MeasureMem()
            if m > memPeak then memPeak = m end
        end

        if matchIdx == 1 and sim.state == sim.STATE.GameOver then
            fullMatchDone = true
            gameOver.winner = sim.winner
            gameOver.blue = sim.blueScore or 0
            gameOver.red = sim.redScore or 0
            gameOver.elapsed = sim.elapsed or 0
            memEnd = MeasureMem()
            nodeEnd = CountNodes()
            phase = "end_wait"
            pt = 0
            P("GAMEOVER match=1 winner=%s blue=%d red=%d elapsed=%.2f",
                tostring(sim.winner), sim.blueScore or 0, sim.redScore or 0, sim.elapsed or 0)
        elseif matchIdx == 2 and sim.state == sim.STATE.Playing and secondFrames >= SECOND_MATCH_FRAMES then
            secondStarted = true
            finishScript = true
            phase = "summarize"
        elseif pt > 200 then
            phase = "timeout"
        end
        return
    end

    if phase == "end_wait" then
        if pt > 0.2 then
            Standalone.Restart()
            phase = "reset_wait"
        end
        return
    end

    if phase == "reset_wait" then
        if sim.state == sim.STATE.Selecting then
            StartNext()
        end
        return
    end

    if phase == "summarize" or phase == "timeout" then
        if phase == "summarize" then finishScript = true end
        return
    end
end

-- 用帧计数触发汇总：脚本末尾的轮询由每次 onTick 末尾处理更直接，这里改为在总结条件满足时执行
local function Summarize()
    table.sort(samples)
    local sum = 0
    for _, v in ipairs(samples) do sum = sum + v end
    local avg = #samples > 0 and sum / #samples or 0
    local p50 = Percentile(samples, 0.50)
    local p95 = Percentile(samples, 0.95)
    local p99 = Percentile(samples, 0.99)
    local worst = #samples > 0 and samples[#samples] or 0
    local fps = avg > 0 and 1000 / avg or 0
    local memGrowth = memEnd - memStart
    local estMemPeakGrowth = memPeak - memStart
    P("FRAME samples=%d avg=%.3fms p50=%.3fms p95=%.3fms p99=%.3fms max=%.3fms fps=%.1f",
        #samples, avg, p50, p95, p99, worst, fps)
    P("MEM startKB=%d endKB=%d peakKB=%d growthKB=%d peakGrowthKB=%d",
        memStart, memEnd, memPeak, memGrowth, estMemPeakGrowth)
    P("NODES start=%d end=%d", nodeStart, nodeEnd)

    Check("full_match_completed", fullMatchDone, string.format("winner=%s blue=%d red=%d elapsed=%.2f",
        tostring(gameOver.winner), gameOver.blue, gameOver.red, gameOver.elapsed))
    Check("second_match_started", secondStarted, string.format("secondFrames=%d", secondFrames))
    Check("samples_collected", #samples >= 4000, string.format("samples=%d", #samples))
    Check("avg_frame_budget", avg > 0 and avg <= MAX_AVG_MS,
        string.format("avg=%.3fms cap=%.1fms", avg, MAX_AVG_MS))
    Check("p95_frame_budget", p95 > 0 and p95 <= MAX_P95_MS,
        string.format("p95=%.3fms cap=%.1fms", p95, MAX_P95_MS))
    Check("p99_frame_budget", p99 > 0 and p99 <= MAX_P99_MS,
        string.format("p99=%.3fms cap=%.1fms", p99, MAX_P99_MS))
    Check("lua_memory_growth", memGrowth <= MAX_MEM_GROWTH_KB,
        string.format("growthKB=%d cap=%d", memGrowth, MAX_MEM_GROWTH_KB))
    -- 终局场上帽子可随中立帽入库累积（上限约 23 顶 + 6 玩家 + 少量雪球）
    Check("scene_nodes_sane", nodeEnd >= nodeStart and nodeEnd <= 40,
        string.format("start=%d end=%d cap=40", nodeStart, nodeEnd))

    P("RESULT pass=%d fail=%d", pass, fail)
end

-- 轮询：作为独立节点更新在每帧末尾检查，保证总结只执行一次
local summarized = false
local origOnTick = Standalone.onTick
Standalone.onTick = function(dt)
    origOnTick(dt)
    if not summarized and finishScript and (phase == "summarize" or phase == "timeout") then
        summarized = true
        if phase == "timeout" then
            P("TIMEOUT phase=%s match=%d", phase, matchIdx)
        end
        Summarize()
    end
end

P("entry loaded")
