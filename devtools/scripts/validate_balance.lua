-- ============================================================================
-- validate_balance.lua — 全 AI 对局统计（节奏 / 四角色产出 / 队伍均衡）
-- 本地席位交给 Bot（Bot.Update 覆盖真人输入，无需 Input.override），本地角色按
-- CharacterOrder 轮换；其余 5 席由 Standalone.StartMatch 随机选角（与单机一致）。
-- 每局记录：阵容、比分、胜负原因、时长、双方四维数据，以及 0.25s 采样的比分
-- 时间线（最大分差 / 领先易手次数 / 最长比分无变化时长）。
-- 断言：打满 90 秒、双方每局有产出与得分、分差不过大、双方都赢过、无长时间僵局、
--       四角色均有产出且无单一角色压制。
-- ============================================================================

-- 验证运行时每帧固定推进 1/60 秒；关闭垂直同步避免 8 局约 52000 帧被显示器
-- 刷新率限到 60fps（CLI --validate-timeout 上限 580 秒，不加锁帧会超时）
pcall(function()
    if graphics ~= nil and graphics.SetVSync ~= nil then graphics:SetVSync(false) end
    if engine ~= nil then engine:SetMaxFps(0) end
end)

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Bot = require("game.Bot")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local Util = require("core.Util")

-- 局数 = ROUNDS × 角色数（1 轮 = 8 角色各 1 局本地席位，约 52000 帧；每局其余 5 席随机选角）
local ROUNDS = 1
-- 对局节奏阈值（终局基地内总帽量约 12–20 顶）：
--   不一边倒：终局分差 ≤ 8 且败方至少 3 分；
--   有来有回：8 局平均分差 ≤ 5，且至少 75% 的局领先易手 ≥ 2 次。
local MAX_MARGIN = 8
local MIN_LOSER_SCORE = 3
local MAX_AVG_MARGIN = 5.0
local MIN_LEAD_CHANGE_SHARE = 0.75
-- 比分时间线最长无变化时长（秒）：超过视为僵局
local MAX_STALE = 25.0
-- 单角色压制：按「每次出场的人均贡献」与全场人均对比（随机阵容里各角色出场次数
-- 并不相等，直接按总量占比会把出场多的角色误判为强势）；人均超过均值 1.35 倍视为压制。
local MAX_CHAR_AVG_RATIO = 1.35

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
local pass, fail = 0, 0
local t = 0
local pt = 0
local phase = "init"
local matchIdx = 0
local charQueue = {}
for _ = 1, ROUNDS do
    for _, id in ipairs(Settings.CharacterOrder) do
        charQueue[#charQueue + 1] = id
    end
end
local results = {}
local charAgg = {}
local teamOutputOk = true      -- 每局双方都有抢帽/入库/命中
local defendersOk = true       -- 每局双方 3 号位防守位都有抢帽/入库/命中产出
local campAgg = { [Settings.Camp.Blue] = { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 },
                  [Settings.Camp.Red] = { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 } }
local done = false
local endDelay = 0

-- 当前局比分时间线状态
local tl = nil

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

-- 本地席位交给 AI 控制
local localBot = Bot.Create(me, { role = "Attacker" })
sim.bots[me.id] = localBot

local function ResetTimeline()
    tl = {
        sampleTimer = 0,
        lastBlue = sim.blueScore,
        lastRed = sim.redScore,
        marginMax = math.abs(sim.blueScore - sim.redScore),
        lead = 0,
        leadChanges = 0,
        stale = 0,
        staleMax = 0,
    }
end

local function SampleTimeline(dt)
    if tl == nil then return end
    local b, r = sim.blueScore, sim.redScore
    if b ~= tl.lastBlue or r ~= tl.lastRed then
        tl.lastBlue, tl.lastRed = b, r
        tl.stale = 0
    else
        tl.stale = tl.stale + dt
        if tl.stale > tl.staleMax then tl.staleMax = tl.stale end
    end
    tl.sampleTimer = tl.sampleTimer + dt
    if tl.sampleTimer >= 0.25 then
        tl.sampleTimer = tl.sampleTimer - 0.25
        local diff = b - r
        local m = math.abs(diff)
        if m > tl.marginMax then tl.marginMax = m end
        local lead = diff > 0 and 1 or (diff < 0 and -1 or 0)
        if lead ~= 0 and tl.lead ~= 0 and lead ~= tl.lead then
            tl.leadChanges = tl.leadChanges + 1
        end
        if lead ~= 0 then tl.lead = lead end
    end
end

local function StartNext()
    matchIdx = matchIdx + 1
    if matchIdx > #charQueue then
        phase = "summarize"
        return
    end
    local charId = charQueue[matchIdx]
    -- 每局用独立随机种子，避免整段验证的随机数序列被前一局消耗量绑定
    Util.Seed(20261225 + matchIdx * 7919)
    Standalone.StartMatch(charId)
    P("START#%d localChar=%s", matchIdx, charId)
    phase = "playing"
    pt = 0
    ResetTimeline()
end

local function FinishMatch()
    local rows = {}
    local roster = { blue = {}, red = {} }
    local mBlue, mRed = { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 },
                        { stolen = 0, deposited = 0, hits = 0, hitTaken = 0 }
    for _, p in pairs(Entities.Players) do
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
        local isBlue = p.camp == Settings.Camp.Blue
        local m = isBlue and mBlue or mRed
        m.stolen = m.stolen + (s.stolen or 0)
        m.deposited = m.deposited + (s.deposited or 0)
        m.hits = m.hits + (s.hits or 0)
        m.hitTaken = m.hitTaken + (s.hitTaken or 0)
        local ca = campAgg[p.camp]
        ca.stolen = ca.stolen + (s.stolen or 0)
        ca.deposited = ca.deposited + (s.deposited or 0)
        ca.hits = ca.hits + (s.hits or 0)
        ca.hitTaken = ca.hitTaken + (s.hitTaken or 0)
        local col = isBlue and roster.blue or roster.red
        col[#col + 1] = string.format("%d:%s", p.slot, cid)
        if p.slot == 3 then
            local contrib = (s.stolen or 0) + (s.deposited or 0) + (s.hits or 0)
            if contrib <= 0 then
                defendersOk = false
                P("  DEFENDER_IDLE match=%d camp=%s slot=3 char=%s", matchIdx, isBlue and "blue" or "red", tostring(cid))
            end
        end
        rows[#rows + 1] = string.format("%s%s:%s st=%d dp=%d hit=%d tk=%d",
            isBlue and "B" or "R", tostring(p.slot), cid,
            s.stolen or 0, s.deposited or 0, s.hits or 0, s.hitTaken or 0)
    end
    local function teamActive(m)
        return m.stolen > 0 and m.deposited > 0 and m.hits > 0
    end
    if not (teamActive(mBlue) and teamActive(mRed)) then
        teamOutputOk = false
        P("  TEAM_IDLE match=%d blue(st=%d dp=%d hit=%d) red(st=%d dp=%d hit=%d)",
            matchIdx, mBlue.stolen, mBlue.deposited, mBlue.hits,
            mRed.stolen, mRed.deposited, mRed.hits)
    end
    table.sort(roster.blue)
    table.sort(roster.red)
    table.sort(rows)
    local res = {
        localChar = charQueue[matchIdx],
        winner = sim.winner,
        reason = sim.reason,
        blue = sim.blueScore,
        red = sim.redScore,
        elapsed = sim.elapsed,
        sudden = sim.suddenDeath,
        margin = math.abs(sim.blueScore - sim.redScore),
        marginMax = tl.marginMax,
        leadChanges = tl.leadChanges,
        staleMax = tl.staleMax,
        blueStats = mBlue, redStats = mRed,
        roster = roster,
    }
    results[#results + 1] = res
    P("MATCH#%d local=%s winner=%s reason=%d blue=%d red=%d margin=%d marginMax=%d leadChanges=%d staleMax=%.1f elapsed=%.2f sudden=%s",
        matchIdx, res.localChar, tostring(res.winner), res.reason or 0,
        res.blue or 0, res.red or 0, res.margin, res.marginMax, res.leadChanges,
        res.staleMax, res.elapsed or 0, tostring(res.sudden))
    P("  ROSTER#%d blue=[%s] red=[%s]", matchIdx, table.concat(roster.blue, ","), table.concat(roster.red, ","))
    P("  TEAM#%d blue st=%d dp=%d hit=%d tk=%d | red st=%d dp=%d hit=%d tk=%d",
        matchIdx,
        mBlue.stolen, mBlue.deposited, mBlue.hits, mBlue.hitTaken,
        mRed.stolen, mRed.deposited, mRed.hits, mRed.hitTaken)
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
        if sim.state == sim.STATE.Playing then SampleTimeline(dt) end
        if sim.state == sim.STATE.GameOver then
            FinishMatch()
            endDelay = 0.12
            phase = "end_wait"
        elseif pt > 240 then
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
        P("CAMPS blue st=%d dp=%d hit=%d tk=%d | red st=%d dp=%d hit=%d tk=%d",
            campAgg[Settings.Camp.Blue].stolen, campAgg[Settings.Camp.Blue].deposited,
            campAgg[Settings.Camp.Blue].hits, campAgg[Settings.Camp.Blue].hitTaken,
            campAgg[Settings.Camp.Red].stolen, campAgg[Settings.Camp.Red].deposited,
            campAgg[Settings.Camp.Red].hits, campAgg[Settings.Camp.Red].hitTaken)

        Check("all_matches_done", #results == #charQueue,
            string.format("matches=%d expected=%d", #results, #charQueue))

        -- 1) 每局双方有得分（终局双方基地都有帽子）
        local bothScored, minLoser, maxMarginSeen = true, math.huge, 0
        local winsBlue, winsRed = 0, 0
        local fullTime, allStaleOk, allLeadsOk = true, true, true
        local margins = {}
        local marginSum, livelyMatches = 0, 0
        for i, r in ipairs(results) do
            local b, rd = r.blue or 0, r.red or 0
            local loser = math.min(b, rd)
            local margin = r.margin
            if b <= 0 or rd <= 0 then bothScored = false end
            if loser < minLoser then minLoser = loser end
            if margin > maxMarginSeen then maxMarginSeen = margin end
            marginSum = marginSum + margin
            if (r.leadChanges or 0) >= 2 then livelyMatches = livelyMatches + 1 end
            margins[#margins + 1] = tostring(margin)
            if r.winner == Settings.Camp.Blue then winsBlue = winsBlue + 1
            elseif r.winner == Settings.Camp.Red then winsRed = winsRed + 1 end
            if (r.elapsed or 0) < 89.0 then fullTime = false end
            if r.staleMax > MAX_STALE then allStaleOk = false end
            if r.margin > MAX_MARGIN or loser < MIN_LOSER_SCORE then allLeadsOk = false end
            P("SCORES#%d %d:%d margin=%d marginMax=%d leadChanges=%d staleMax=%.1f reason=%d",
                i, b, rd, margin, r.marginMax, r.leadChanges, r.staleMax, r.reason or 0)
        end
        Check("both_teams_score_each_match", bothScored, "see SCORES lines")
        Check("full_time_matches", fullTime, "each elapsed >= 89s")
        Check("match_margin_close", maxMarginSeen <= MAX_MARGIN and minLoser >= MIN_LOSER_SCORE,
            string.format("maxMargin=%d(minLoser=%s) cap=%d loser>=%d margins=[%s]",
                maxMarginSeen, minLoser == math.huge and "-" or tostring(minLoser),
                MAX_MARGIN, MIN_LOSER_SCORE, table.concat(margins, ",")))
        Check("no_long_stalemate", allStaleOk,
            string.format("cap=%.0fs", MAX_STALE))
        local avgMargin = #results > 0 and marginSum / #results or 0
        local minLively = math.ceil(#results * MIN_LEAD_CHANGE_SHARE)
        Check("rhythm_back_and_forth",
            avgMargin <= MAX_AVG_MARGIN and livelyMatches >= minLively,
            string.format("avgMargin=%.2f(cap=%.1f) lively=%d/%d(min=%d leadChanges>=2)",
                avgMargin, MAX_AVG_MARGIN, livelyMatches, #results, minLively))
        Check("both_sides_win", winsBlue > 0 and winsRed > 0,
            string.format("blue=%d red=%d", winsBlue, winsRed))
        Check("both_teams_active_each_match", teamOutputOk,
            "each match both camps stolen/deposited/hits > 0")
        Check("defenders_have_output_each_match", defendersOk,
            "each match both slot-3 defenders stolen+deposited+hits > 0")

        -- 2) 四角色均有产出
        local allChars = true
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            local contribution = a.stolen + a.deposited + a.hits
            if a.matches <= 0 or contribution <= 0 then allChars = false end
        end
        Check("all_chars_have_output", allChars, "each character matches>0 and 4-dim output>0")

        -- 3) 无单一角色绝对压制：按每次出场的人均贡献与全场人均对比
        local totalAppear, totalContrib = 0, 0
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            totalAppear = totalAppear + a.matches
            totalContrib = totalContrib + a.stolen + a.deposited + a.hits
        end
        local overallAvg = totalAppear > 0 and totalContrib / totalAppear or 0
        local maxRatio, maxId, maxAvg = 0, "", 0
        for _, id in ipairs(Settings.CharacterOrder) do
            local a = charAgg[id]
            local contrib = a.stolen + a.deposited + a.hits
            local avg = a.matches > 0 and contrib / a.matches or 0
            local ratio = overallAvg > 0 and avg / overallAvg or 0
            local rawShare = totalContrib > 0 and contrib / totalContrib or 0
            P("CHAR_AVG %s matches=%d contrib=%d avg=%.2f ratio=%.2f rawShare=%.2f",
                id, a.matches, contrib, avg, ratio, rawShare)
            if ratio > maxRatio then maxRatio, maxId, maxAvg = ratio, id, avg end
        end
        Check("no_single_char_dominance",
            totalContrib > 0 and totalAppear > 0 and maxRatio < MAX_CHAR_AVG_RATIO,
            string.format("%s avg=%.2f ratio=%.2f(cap=%.2f) overallAvg=%.2f appearances=%d",
                maxId, maxAvg, maxRatio, MAX_CHAR_AVG_RATIO, overallAvg, totalAppear))

        P("RESULT pass=%d fail=%d", pass, fail)
    end
end

P("entry loaded")
