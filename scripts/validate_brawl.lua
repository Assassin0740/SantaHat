-- ============================================================================
-- validate_brawl.lua — 乱斗模式（3v3 大地图 / 悬空帽 / 受击掉 1 顶 / 3 分钟计分 / 金帽加时）
-- 覆盖：
--   1) 配置与入口：Settings.Brawl（180 秒 / 3v3 / 掉 1 顶）、菜单模式循环 solo→duel→brawl
--   2) 进入乱斗：sim.mode=brawl、切换到独立大地图（多级台地 + 方块平台，物理节点已建）
--   3) 开局悬空帽：StartHats 顶、中立、运动学、节点 Hover=true
--   4) 悬空帽上下浮动：连续采样 y 在 baseY±amp 内且幅度明显
--   5) 散帽刷新：空格子补 1 顶、到 MaxNeutralHats 封顶
--   6) 受击只掉 1 顶：戴 3 顶被打 → 剩 2 顶，掉落的帽子恢复普通物理（Hover 清除）
--   7) 计分 = 佩戴帽总数；非加时乱斗不触发清空判负
--   8) 180 秒结束：非平局 → REASON.BrawlTime(4) + winnerText「乱斗获胜」
--   9) 平局 → 加时悬空金帽 → 谁戴上谁胜（REASON.SuddenDeath）
--   10) 结束后留在乱斗对局里（镜头居中）供截图核对大地图与悬空帽
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Util = require("core.Util")
local World = require("core.World")
local Menu = require("ui.Menu")
local View = require("game.View")
local Text = require("config.Text")
local Profile = require("core.Profile")

Profile.Reload()
Profile.SetTutorialSeen(true)

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
sim.bots = {}
sim.attractBots = {}

local pass, fail = 0, 0
local function P(fmt, ...)
    print("[BRAWL] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    cond = cond and true or false
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function RefreshRefs()
    me = Standalone.GetLocalPlayer()
    sim = Standalone.GetSim()
end

local function ClearBots()
    sim.bots = {}
    sim.attractBots = {}
end

local function CountAliveHats()
    local n = 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried then n = n + 1 end
    end
    return n
end

local function CountHoverHats()
    local n = 0
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.hover ~= nil then n = n + 1 end
    end
    return n
end

local function HighestHoverHat()
    local best = nil
    for _, hat in pairs(Entities.Hats) do
        if not hat.carried and hat.hover ~= nil then
            if best == nil or hat.hover.baseY > best.hover.baseY then best = hat end
        end
    end
    return best
end

local function FindEnemy()
    for _, p in pairs(Entities.Players) do
        if p.camp ~= me.camp then return p end
    end
    return nil
end

local function GiveHat(p, withHover)
    local pos = p.node.position2D
    local hat = Entities.CreateHat(sim, pos.x, pos.y + 1.0, Settings.Camp.Middle,
        withHover and { hover = { baseY = pos.y + 1.0, amp = 0.3, speed = 1.5, phase = 0 } } or nil)
    Entities.PickUpHat(sim, p, hat)
    return hat
end

local function DropAllWorn()
    for _, p in pairs(Entities.Players) do
        if #(p.wornHats or {}) > 0 then Entities.DropAllHats(sim, p) end
    end
end

local function WornTotals()
    local blue, red = 0, 0
    for _, p in pairs(Entities.Players) do
        local n = #(p.wornHats or {})
        if p.camp == Settings.Camp.Blue then blue = blue + n else red = red + n end
    end
    return blue, red
end

local function WaitPlaying()
    local guard = 0
    while sim.state ~= sim.STATE.Playing and guard < 900 do
        guard = guard + 1
        coroutine.yield()
    end
    return sim.state == sim.STATE.Playing
end

local H = Settings.Camp
local B = Settings.Brawl
local M = Settings.BrawlMap

local script = coroutine.create(function()
    -- 1) 开局（倒计时中）：模式 / 地图 / 悬空帽
    Check("sim_mode_brawl", sim.mode == "brawl" and sim.matchCfg == Settings.Brawl,
        string.format("mode=%s cfg=%s", tostring(sim.mode), tostring(sim.matchCfg == Settings.Brawl)))
    Check("world_level_brawl", World.levelKey == "brawl" and World.Level() == Settings.BrawlMap,
        string.format("key=%s same=%s", tostring(World.levelKey), tostring(World.Level() == Settings.BrawlMap)))

    local expectNodes = 1 + #M.Grounds + #M.Platforms + #(M.EdgeWalls or {})
    local platsHaveNodes = true
    for _, p in ipairs(World.platforms) do
        if p.node == nil then platsHaveNodes = false end
    end
    Check("brawl_level_geometry", #(World.levelNodes or {}) == expectNodes
        and #World.platforms == #M.Platforms and #World.bases == 0 and platsHaveNodes,
        string.format("nodes=%d expect=%d platforms=%d bases=%d",
            #(World.levelNodes or {}), expectNodes, #World.platforms, #World.bases))

    local spawnOk = true
    for _, p in pairs(Entities.Players) do
        local sp = M.TeamSpawns[p.camp] and M.TeamSpawns[p.camp][p.slot]
        local pos = p.node.position2D
        if sp == nil or math.abs(pos.x - sp.x) > 0.25 then spawnOk = false end
    end
    Check("brawl_team_spawns", spawnOk and #(M.TeamSpawns[1] or {}) == 3 and #(M.TeamSpawns[2] or {}) == 3,
        string.format("spawnsOk=%s blue=%d red=%d", tostring(spawnOk),
            #(M.TeamSpawns[1] or {}), #(M.TeamSpawns[2] or {})))

    -- 悬空帽刷新点必须一一对应平台正上方，且站在平台上帽心距离 ≤ 拾取半径（跳上平台够得到）
    local standOff = -Settings.PlayerBody.OffsetY + Settings.PlayerBody.Height * 0.5
    local alignOk, alignCount = true, 0
    for _, sp in ipairs(M.HatSpawns or {}) do
        local pl = nil
        for _, q in ipairs(M.Platforms) do
            if math.abs(q.x - sp.x) < 1e-6
                and math.abs((q.y + q.h * 0.5 + 1.55) - sp.y) < 1e-6 then
                pl = q
                break
            end
        end
        if pl == nil then
            alignOk = false
        else
            alignCount = alignCount + 1
            local standY = (pl.y + pl.h * 0.5) + standOff
            local reach = Settings.Carry.PickUpRadius
            local dyNear = math.abs((sp.y - (sp.amp or 0)) - standY)
            local dyFar = math.abs((sp.y + (sp.amp or 0)) - standY)
            if dyNear > reach or dyFar > reach then alignOk = false end
        end
    end
    Check("brawl_hats_above_platforms", alignOk and alignCount == #(M.HatSpawns or {})
        and #(M.HatSpawns or {}) == #M.Platforms,
        string.format("aligned=%d/%d/%d ok=%s standOff=%.3f", alignCount,
            #(M.HatSpawns or {}), #M.Platforms, tostring(alignOk), standOff))

    local hoverN, hoverOk = 0, true
    for _, hat in pairs(Entities.Hats) do
        if hat.hover ~= nil and not hat.carried then
            hoverN = hoverN + 1
            if hat.camp ~= H.Middle or hat.body.bodyType ~= BT_KINEMATIC
                or math.abs(hat.body.gravityScale or 0) > 1e-6
                or Util.VariantBool(hat.node:GetVar("Hover"), false) ~= true then
                hoverOk = false
            end
        end
    end
    Check("brawl_start_hover_hats", hoverN == B.StartHats and hoverOk,
        string.format("hover=%d expect=%d ok=%s", hoverN, B.StartHats, tostring(hoverOk)))

    if not WaitPlaying() then
        Check("brawl_playing", false, "state=" .. tostring(sim.state))
        P("RESULT pass=%d fail=%d", pass, fail)
        return
    end
    ClearBots()
    Check("brawl_playing", sim.state == sim.STATE.Playing, "state=Playing")

    -- 2) 悬空帽上下浮动（取最高的悬空帽，避免出生点旁队友自动顺手捡起）
    local h = HighestHoverHat()
    if h == nil then
        Check("hover_hat_exists", false, "no hover hat")
    else
        local hv = h.hover
        local minY, maxY = math.huge, -math.huge
        local inRange = true
        for _ = 1, 50 do
            coroutine.yield()
            local y = h.node.position2D.y
            if y < minY then minY = y end
            if y > maxY then maxY = y end
            if math.abs(y - hv.baseY) > hv.amp + 0.03 then inRange = false end
        end
        Check("hover_hat_oscillates", inRange and not h.carried and (maxY - minY) > hv.amp * 0.4,
            string.format("min=%.3f max=%.3f base=%.3f amp=%.2f carried=%s inRange=%s",
                minY, maxY, hv.baseY, hv.amp, tostring(h.carried), tostring(inRange)))
    end

    -- 3) 散帽刷新：空格子补一顶；到上限封顶
    ClearBots()
    local alive0, hover0 = CountAliveHats(), CountHoverHats()
    sim.neutralTimer = 0
    sim:TickBrawlHats(0)
    local alive1, hover1 = CountAliveHats(), CountHoverHats()
    Check("brawl_refresh_one", alive1 == alive0 + 1 and hover1 == hover0 + 1,
        string.format("alive %d→%d hover %d→%d", alive0, alive1, hover0, hover1))
    for _ = 1, 12 do
        sim.neutralTimer = 0
        sim:TickBrawlHats(0)
    end
    local aliveCap = CountAliveHats()
    Check("brawl_refresh_cap", aliveCap == B.MaxNeutralHats,
        string.format("alive=%d cap=%d", aliveCap, B.MaxNeutralHats))

    -- 4) 受击只掉 1 顶（其余帽子保留，掉落帽恢复普通物理）
    DropAllWorn()
    local enemy = FindEnemy()
    if enemy == nil then
        Check("enemy_present", false, "no enemy")
        P("RESULT pass=%d fail=%d", pass, fail)
        return
    end
    enemy.isStunned = false
    enemy.stunTimer = 0
    enemy.isDown = false
    enemy.hp = Settings.Health.MaxHP
    local given = { GiveHat(enemy), GiveHat(enemy), GiveHat(enemy, true) }
    local dropped = Entities.OnHitBySnowball(sim, enemy, 1.0)
    local droppedHat = given[3]
    Check("brawl_hit_drops_one", dropped == 1 and #enemy.wornHats == 2
        and given[1].carried == true and given[2].carried == true and enemy.isStunned == true,
        string.format("dropped=%d worn=%d keep=%s/%s stunned=%s", tostring(dropped), #enemy.wornHats,
            tostring(given[1].carried), tostring(given[2].carried), tostring(enemy.isStunned)))
    Check("brawl_dropped_hat_physical", droppedHat.carried == false and droppedHat.hover == nil
        and droppedHat.camp == H.Middle and droppedHat.body.bodyType == BT_DYNAMIC
        and math.abs((droppedHat.body.gravityScale or 0) - 1.0) < 1e-6
        and Util.VariantBool(droppedHat.node:GetVar("Hover"), true) == false
        and droppedHat.cooldown == Settings.Hit.RepickupLock,
        string.format("carried=%s hover=%s dyn=%s grav=%.2f hovVar=%s cd=%.2f",
            tostring(droppedHat.carried), tostring(droppedHat.hover ~= nil),
            tostring(droppedHat.body.bodyType == BT_DYNAMIC), droppedHat.body.gravityScale or -1,
            tostring(droppedHat.node:GetVar("Hover")), droppedHat.cooldown or -1))
    enemy.isStunned = false
    enemy.stunTimer = 0

    -- 5) 计分 = 佩戴帽总数；非加时乱斗不触发清空判负
    DropAllWorn()
    GiveHat(me)
    GiveHat(me)
    GiveHat(me)
    GiveHat(enemy)
    GiveHat(enemy)
    sim:RefreshBrawlScores()
    local blueExp, redExp = WornTotals()
    Check("brawl_score_worn_hats", sim.blueScore == blueExp and sim.redScore == redExp
        and blueExp == 3 and redExp == 2,
        string.format("blue=%s/%d red=%s/%d", tostring(sim.blueScore), blueExp,
            tostring(sim.redScore), redExp))
    sim:CheckWin()
    Check("brawl_no_clearsweep", sim.state == sim.STATE.Playing and (sim.reason or 0) == 0,
        string.format("state=%s reason=%s", tostring(sim.state), tostring(sim.reason)))

    -- 6) 180 秒结束：非平局 → REASON.BrawlTime(4) + winnerText「乱斗获胜」
    sim:OnTimeUp()
    Check("brawl_timeup_blue_wins", sim.state == sim.STATE.GameOver and sim.reason == 4
        and sim.winner == H.Blue and string.find(tostring(sim.winnerText), "乱斗获胜", 1, true) ~= nil,
        string.format("state=%s reason=%s winner=%s text=%s", tostring(sim.state),
            tostring(sim.reason), tostring(sim.winner), tostring(sim.winnerText)))
    Check("brawl_reason_text", type(Text.reasonBrawlShort) == "string" and #Text.reasonBrawlShort > 0
        and type(Text.reasonBrawl) == "string" and #Text.reasonBrawl > 0
        and type(Text.introHintBrawl) == "string"
        and string.find(Text.introHintBrawl, "180", 1, true) ~= nil,
        tostring(Text.reasonBrawlShort))

    -- 让 GameOver 事件在下一帧被主循环处理（结算面板/战绩）
    coroutine.yield()
    coroutine.yield()

    -- 7) 重开再进乱斗：平局 → 加时悬空金帽 → 戴金帽者胜
    Standalone.Restart()
    RefreshRefs()
    ClearBots()
    Check("brawl_restart_team_level", World.levelKey == "team" and sim.state == sim.STATE.Selecting
        and sim.mode == "team",
        string.format("level=%s state=%d mode=%s", tostring(World.levelKey), sim.state, tostring(sim.mode)))
    Standalone.StartMatch("lazi")
    RefreshRefs()
    ClearBots()
    sim.countdown = 0.1
    Check("brawl_reenter", World.levelKey == "brawl" and sim.mode == "brawl"
        and World.Level() == Settings.BrawlMap and #World.bases == 0,
        string.format("level=%s mode=%s bases=%d", tostring(World.levelKey), tostring(sim.mode), #World.bases))
    if not WaitPlaying() then
        Check("brawl_second_playing", false, "state=" .. tostring(sim.state))
        P("RESULT pass=%d fail=%d", pass, fail)
        return
    end
    ClearBots()
    DropAllWorn()
    me = Standalone.GetLocalPlayer()
    enemy = FindEnemy()
    GiveHat(me)
    GiveHat(me)
    GiveHat(enemy)
    GiveHat(enemy)
    sim:RefreshBrawlScores()
    Check("brawl_tie_2_2", sim.blueScore == 2 and sim.redScore == 2,
        string.format("blue=%s red=%s", tostring(sim.blueScore), tostring(sim.redScore)))
    sim:OnTimeUp()
    local golden = nil
    for _, hat in pairs(Entities.Hats) do
        if hat.golden then golden = hat end
    end
    Check("brawl_tie_enters_sudden_death", sim.suddenDeath == true and sim.state == sim.STATE.Playing
        and math.abs((sim.timeLeft or 0) - B.SuddenDeathTime) < 1e-6
        and string.find(tostring(sim.winnerText), "加时", 1, true) ~= nil,
        string.format("sudden=%s state=%s timeLeft=%s text=%s", tostring(sim.suddenDeath),
            tostring(sim.state), tostring(sim.timeLeft), tostring(sim.winnerText)))
    local goldenHoverOk = golden ~= nil and golden.hover ~= nil and not golden.carried
        and golden.body.bodyType == BT_KINEMATIC
        and math.abs((golden.hover.baseY or 0) - (M.SuddenHat and M.SuddenHat.y or -1)) < 1e-6
        and math.abs((golden.node.position2D.x or 99)) < 0.01
        and Util.VariantBool(golden.node:GetVar(Settings.VARS.Golden), false) == true
        and Util.VariantBool(golden.node:GetVar("Hover"), false) == true
    Check("brawl_sudden_golden_hover", goldenHoverOk,
        string.format("golden=%s hover=%s carried=%s baseY=%s", tostring(golden ~= nil),
            tostring(golden ~= nil and golden.hover ~= nil),
            tostring(golden ~= nil and golden.carried),
            tostring(golden ~= nil and golden.hover and golden.hover.baseY)))
    if golden ~= nil and enemy ~= nil then
        Entities.PickUpHat(sim, enemy, golden)
        sim:CheckWin()
        Check("brawl_golden_carrier_wins", sim.state == sim.STATE.GameOver and sim.reason == 3
            and sim.winner == enemy.camp
            and string.find(tostring(sim.winnerText), "金帽制胜", 1, true) ~= nil,
            string.format("state=%s reason=%s winner=%s text=%s", tostring(sim.state),
                tostring(sim.reason), tostring(sim.winner), tostring(sim.winnerText)))
    else
        Check("brawl_golden_carrier_wins", false, "golden or enemy missing")
    end

    coroutine.yield()
    coroutine.yield()

    -- 8) 第三次开局：带 AI 正常乱斗，镜头固定中场，供截图核对大地图 / 方块平台 / 悬空帽
    Standalone.Restart()
    Standalone.StartMatch("lazi")
    RefreshRefs()
    sim.countdown = 0.1
    if not WaitPlaying() then
        Check("brawl_shot_playing", false, "state=" .. tostring(sim.state))
        P("RESULT pass=%d fail=%d", pass, fail)
        return
    end
    Check("brawl_shot_playing", true, "live brawl for screenshot")
    -- 截图核对：清掉 AI 避免悬空帽立刻被抢光，摆几顶在镜头中场的悬空帽，本地玩家站在中央台地右侧
    ClearBots()
    -- 本地玩家站上 +7.4 低平台（顶面 +0.30），摆几顶正上方悬空帽核对位置与拉远镜头
    local lowPlat = M.Platforms[2]
    local standNodeY = (lowPlat.y + lowPlat.h * 0.5) + standOff + 0.01
    me.node:SetPosition2D(lowPlat.x, standNodeY)
    me.body.linearVelocity = Vector2(0, 0)
    sim:SpawnBrawlHoverHat({ x = -7.4, y = 1.85, amp = 0.28, speed = 1.6, phase = 0.4 })
    sim:SpawnBrawlHoverHat({ x = 7.4, y = 1.85, amp = 0.28, speed = 1.5, phase = 1.8 })
    sim:SpawnBrawlHoverHat({ x = 0.0, y = 3.25, amp = 0.30, speed = 1.8, phase = 2.7 })
    P("RESULT pass=%d fail=%d", pass, fail)
    while true do
        coroutine.yield()
        View.cameraX = 0
    end
end)

Standalone.onTick = function(dt)
    if coroutine.status(script) == "dead" then return end
    local ok, err = coroutine.resume(script, dt)
    if not ok then
        P("COROUTINE_ERROR %s", tostring(err))
        Check("script_no_error", false, tostring(err))
        P("RESULT pass=%d fail=%d", pass, fail)
        script = coroutine.create(function() while true do coroutine.yield() end end)
    end
end

local bootT = 0
local started = false
local baseTick = Standalone.onTick
Standalone.onTick = function(dt)
    bootT = bootT + dt
    if not started and bootT > 0.5 then
        started = true
        -- 配置：180 秒 / 3v3 / 受击掉 1 顶 / 大地图配置齐全
        Check("config_brawl_duration_180", B.Duration == 180.0 and B.PerTeam == 3 and B.DropOnHit == 1,
            string.format("dur=%.1f perTeam=%d dropOnHit=%s", B.Duration, B.PerTeam, tostring(B.DropOnHit)))
        Check("config_brawl_hats_and_map",
            (B.StartHats or 0) > 0 and (B.MaxNeutralHats or 0) >= (B.StartHats or 0)
            and #(M.Grounds or {}) >= 3 and #M.Platforms >= 8
            and #(M.HatSpawns or {}) >= (B.StartHats or 0) and M.PlatformsStyle == "block",
            string.format("grounds=%d platforms=%d spawns=%d style=%s",
                #(M.Grounds or {}), #M.Platforms, #(M.HatSpawns or {}), tostring(M.PlatformsStyle)))
        -- 菜单模式循环：solo → duel → brawl（难度按钮保留、模式提示不显示）
        Menu.SetMode("solo")
        Standalone.SetMode("solo")
        Menu.ToggleMode()
        local duelOk = Menu.GetMode() == "duel" and Standalone.GetMode() == "duel"
        Menu.ToggleMode()
        local hs = Menu.GetHomeState()
        local selId = nil
        for _, b in ipairs(hs.modeButtons or {}) do
            if b.selected then selId = b.id end
        end
        Check("menu_mode_cycle_brawl", duelOk and Menu.GetMode() == "brawl"
            and Standalone.GetMode() == "brawl" and selId == "brawl"
            and Menu.IsDifficultyVisible() == true and Menu.IsModeHintVisible() == false,
            string.format("mode=%s game=%s selected=%s diff=%s hint=%s",
                tostring(Menu.GetMode()), tostring(Standalone.GetMode()), tostring(selId),
                tostring(Menu.IsDifficultyVisible()), tostring(Menu.IsModeHintVisible())))
        if #(M.TeamSpawns or {}) == 0 then
            P("WARN missing BrawlMap.TeamSpawns")
        end
        Standalone.StartMatch("lazi")
        RefreshRefs()
        ClearBots()
        sim.countdown = 0.1   -- 验证提速：跳过 3 秒开场倒计时
    end
    if started then baseTick(dt) end
end

P("entry loaded")
