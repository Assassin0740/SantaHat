-- ============================================================================
-- validate_balance.lua — 全 AI 对局统计（节奏 / 四角色产出 / 队伍均衡）
-- 将本地席位也交给 Bot（本地输入不覆盖 AI 决策），本地角色依次轮换
-- lazi / leizi / qiezi / taozi 各打一局普通难度完整对局，记录比分与四维数据。
-- 断言：每局双方均有得分、四角色均有产出、无单一角色绝对压制。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Bot = require("game.Bot")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
local pass, fail = 0, 0
local t = 0
local pt = 0
local phase = "init"
local matchIdx = 0
local charQueue = { "lazi", "leizi", "qiezi", "taozi" }
local results = {}
local charAgg = {}
local done = false
local endDelay = 0

local function P(fmt, ...)
    print("[BAL] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

for _, id in ipairs(Settings.CharacterOrder) do
    charAgg[id] = { matches = 0, stolen = 0, deposited = 0, hits = 0, hitTaken = 0 }
end

-- 本地席位交给 AI 控制（Bot.Update 会覆盖真人输入，无需 Input.override）
local localBot = Bot.Create(me, { role = "Attacker" })
sim.bots[me.id] = localBot

local function StartNext()
    matchIdx = matchIdx + 1
    if matchIdx > #charQueue then
        phase = "summarize"
        return
    end
    local charId = charQueue[matchIdx]
    Standalone.StartMatch(charId)
    P("START#%d localChar=%s", matchIdx, charId)
    phase = "playing"
    pt = 0
end

local function FinishMatch()
    local rows = {}
    for id, p in pairs(Entities.Players) do
        local cid = p.charId
        local s = p.stats or {}
        local agg = charAgg[cid]
        if agg ~= nil then
            agg.stolen = agg.stolen + (s.stolen or 0)
            agg.deposited = agg.deposited + (s.deposited or 0)
            agg.hits = agg.hits + (s.hits or 0)
            agg.hitTaken = agg.hitTaken + (s.hitTaken or 0)
            agg.matches = agg.matches + 1
        end
        rows[#rows + 1] = string.format("%s:%s st=%d dp=%d hit=%d tk=%d",
            tostring(id), cid, s.stolen or 0, s.deposited or 0, s.hits or 0, s.hitTaken or 0)
    end
    table.sort(rows)
    local res = {
        localChar = charQueue[matchIdx],
        winner = sim.winner,
        reason = sim.reason,
        blue = sim.blueScore,
        red = sim.redScore,
        elapsed = sim.elapsed,
        sudden = sim.suddenDeath,
        rows = rows,
    }
    results[#results + 1] = res
    P("MATCH#%d local=%s winner=%s reason=%d blue=%d red=%d elapsed=%.2f sudden=%s",
        matchIdx, res.localChar, tostring(res.winner), res.reason or 0,
        res.blue or 0, res.red or 0, res.elapsed or 0, tostring(res.sudden))
    for _, r in ipairs(rows) do P("  %s", r) end
end

Standalone.onTick = function(dt)
    if done then return end
    t = t + dt
    pt = pt + dt

    if phase == "init" then
        if t > 0.5 then
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            StartNext()
        end
        return
    end

    if phase == "playing" then
        if sim.state == sim.STATE.GameOver then
            FinishMatch()
            endDelay = 0.12
            phase = "end_wait"
        elseif pt > 200 then
            Check("match_timeout", false, "match#" .. tostring(matchIdx) .. " still running")
            phase = "summarize"
        end
        return
    end

    if phase == "end_wait" then
        endDelay = endDelay - dt
        if endDelay <= 0 then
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

    if phase == "summarize" then
        done = true
        local totalStolen, totalDep, totalHits, totalTak = 0, 0, 0, 0
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            totalStolen = totalStolen + a.stolen
            totalDep = totalDep + a.deposited
            totalHits = totalHits + a.hits
            totalTak = totalTak + a.hitTaken
            P("CHAR %s matches=%d stolen=%d deposited=%d hits=%d hitTaken=%d",
                id, a.matches, a.stolen, a.deposited, a.hits, a.hitTaken)
        end
        P("TOTAL matches=%d stolen=%d deposited=%d hits=%d hitTaken=%d",
            #results, totalStolen, totalDep, totalHits, totalTak)

        Check("four_matches_done", #results == #charQueue,
            "matches=" .. tostring(#results))

        local bothScored = true
        local margins = {}
        for i, r in ipairs(results) do
            local b, rd = r.blue or 0, r.red or 0
            if b <= 0 or rd <= 0 then bothScored = false end
            margins[#margins + 1] = math.abs(b - rd)
            P("SCORES#%d %d:%d margin=%d reason=%d", i, b, rd, math.abs(b - rd), r.reason or 0)
        end
        Check("both_teams_score_each_match", bothScored, "see SCORES lines")

        local allChars = true
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            local contribution = a.stolen + a.deposited + a.hits
            if a.matches <= 0 or contribution <= 0 then allChars = false end
        end
        Check("all_chars_have_output", allChars, "each character matches>0 and 4-dim output>0")

        local maxShare, maxId = 0, ""
        local totalContrib = 0
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            totalContrib = totalContrib + a.stolen + a.deposited + a.hits
        end
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            local share = totalContrib > 0 and (a.stolen + a.deposited + a.hits) / totalContrib or 0
            if share > maxShare then maxShare, maxId = share, id end
        end
        P("CONTRIB_MAX char=%s share=%.2f total=%d", maxId, maxShare, totalContrib)
        Check("no_single_char_dominance", totalContrib > 0 and maxShare < 0.55,
            string.format("%s share=%.2f", maxId, maxShare))

        P("RESULT pass=%d fail=%d", pass, fail)
    end
end

P("entry loaded")
