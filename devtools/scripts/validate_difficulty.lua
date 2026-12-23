-- ============================================================================
-- validate_difficulty.lua — 单机 AI 难度切换 + Bot 跳跃按键时长 验证
-- 覆盖：默认普通 → 简单/困难配置生效 → 非法值回落 → 困难档开局 Bot 活跃
--       → 局中切回简单仍正常 → 普通起跳（非短按）高度可达 2.5 以上
-- 通过 print("[DIFF] ...") 输出可机读的过程记录。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local Bot = require("game.Bot")
local Hud = require("ui.Hud")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()
sim.bots[me.id] = Bot.Create(me)

-- 统计表现事件（不改逻辑，只包一层计数）
local emit = sim.Emit
local counts = {}
sim.Emit = function(self, name, data)
    counts[name] = (counts[name] or 0) + 1
    return emit(self, name, data)
end

local t, tick = 0, 0
local phase, phaseTimer = "menu", 0
local passCount, failCount = 0, 0
local MENU_DELAY = 1.5
local maxBotY = -99
local jumps = {}
local goodJumps, shortJumps, padLikeJumps = 0, 0, 0

local function P(fmt, ...)
    print("[DIFF] " .. string.format(fmt, ...))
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

local prevHeld_ = {}

--- 跟踪每个玩家「按下跳 → 落地」的完整上升高度，区分完整跳与短按小跳
local function TrackJumps()
    for id, p in pairs(Entities.Players) do
        local pos = p.node.position2D
        if pos.y > maxBotY then maxBotY = pos.y end
        local held = p.input.jumpHeld
        local was = prevHeld_[id] or false
        prevHeld_[id] = held
        local j = jumps[id]
        if j == nil then
            -- 按下沿（onTick 在 Sim.Update 之后，此时 jumpHeldPrev 已是按下后的值）
            if held and not was then
                jumps[id] = { startY = pos.y, maxY = pos.y, t = 0 }
            end
        else
            j.t = j.t + 1 / 60
            if pos.y > j.maxY then j.maxY = pos.y end
            if p.isGrounded and j.t > 0.08 and j.maxY > j.startY + 0.05 then
                local rise = j.maxY - j.startY
                if rise >= 2.5 and rise <= 4.0 then
                    goodJumps = goodJumps + 1
                elseif rise > 4.0 then
                    padLikeJumps = padLikeJumps + 1
                else
                    shortJumps = shortJumps + 1
                end
                jumps[id] = nil
            elseif j.t > 4.0 then
                jumps[id] = nil
            end
        end
    end
end

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "menu" then
        if t > MENU_DELAY then
            local d0 = Bot.GetDifficulty()
            Check("default_normal",
                Standalone.GetDifficulty() == Settings.Difficulty.Normal
                    and d0.name == "普通" and Hud.difficulty == Settings.Difficulty.Normal,
                string.format("level=%d bot=%s hud=%d",
                    Standalone.GetDifficulty(), d0.name, Hud.difficulty))

            Standalone.SetDifficulty(Settings.Difficulty.Easy)
            local dE = Bot.GetDifficulty()
            Check("easy_applied",
                Standalone.GetDifficulty() == Settings.Difficulty.Easy
                    and dE.name == "简单" and dE.aimError == 0.95
                    and Hud.difficulty == Settings.Difficulty.Easy,
                string.format("bot=%s aimErr=%.2f think=%.2f cd=%.2f",
                    dE.name, dE.aimError, dE.thinkInterval, dE.cooldownScale))

            Standalone.SetDifficulty(Settings.Difficulty.Hard)
            local dH = Bot.GetDifficulty()
            Check("hard_applied",
                Standalone.GetDifficulty() == Settings.Difficulty.Hard
                    and dH.name == "困难" and dH.aimError == 0.05
                    and Hud.difficulty == Settings.Difficulty.Hard,
                string.format("bot=%s aimErr=%.2f think=%.2f cd=%.2f",
                    dH.name, dH.aimError, dH.thinkInterval, dH.cooldownScale))

            Standalone.SetDifficulty(99)
            Check("invalid_falls_back",
                Standalone.GetDifficulty() == Settings.Difficulty.Normal
                    and Bot.GetDifficulty().name == "普通",
                string.format("level=%d", Standalone.GetDifficulty()))

            -- 困难档开一局
            Standalone.SetDifficulty(Settings.Difficulty.Hard)
            Standalone.StartMatch("lazi")
            P("StartMatch hard -> state=%d", sim.state)
            phase, phaseTimer = "countdown", 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            counts = {}
            maxBotY = -99
            P("PLAYING hard tick=%d", tick)
            phase, phaseTimer = "hard_play", 0
        end
        return
    end

    if phase == "hard_play" then
        TrackJumps()
        if phaseTimer >= 5.0 then
            P("HARD 5s charge=%d throw=%d jump=%d maxBotY=%.2f",
                counts.ChargeStart or 0, counts.Throw or 0, counts.Jump or 0, maxBotY)
            -- 困难档开局靠横移走位躲球、边打边蓄力，不一定起跳；
            -- 用「蓄力 + 投掷」判定 Bot 活跃，跳跃另由 bot_full_jumps 验证
            Check("hard_bots_active",
                (counts.ChargeStart or 0) > 0 and (counts.Throw or 0) > 0,
                string.format("charge=%d throw=%d jump=%d",
                    counts.ChargeStart or 0, counts.Throw or 0, counts.Jump or 0))

            -- 局中切回简单：立即生效且不影响当前对局
            Standalone.SetDifficulty(Settings.Difficulty.Easy)
            Check("switch_midmatch",
                Bot.GetDifficulty().name == "简单" and Hud.difficulty == Settings.Difficulty.Easy
                    and sim.state == sim.STATE.Playing,
                string.format("bot=%s state=%d", Bot.GetDifficulty().name, sim.state))
            counts = {}
            phase, phaseTimer = "easy_play", 0
        end
        return
    end

    if phase == "easy_play" then
        TrackJumps()
        -- 观察窗口 9 秒：覆盖第 8 秒中立帽刷新后 Bot 跳上平台取帽的完整跳
        if phaseTimer >= 9.0 then
            P("EASY 9s charge=%d throw=%d jump=%d jumps good=%d short=%d high=%d maxBotY=%.2f",
                counts.ChargeStart or 0, counts.Throw or 0, counts.Jump or 0,
                goodJumps, shortJumps, padLikeJumps, maxBotY)
            Check("easy_bots_active",
                (counts.ChargeStart or 0) > 0 and (counts.Throw or 0) > 0,
                string.format("charge=%d throw=%d jump=%d",
                    counts.ChargeStart or 0, counts.Throw or 0, counts.Jump or 0))
            -- 修复前 Bot 只按 1 帧就松手，可变跳高把上升砍掉，完整跳（>=2.5）应明显出现
            Check("bot_full_jumps", goodJumps >= 1,
                string.format("good=%d short=%d high=%d", goodJumps, shortJumps, padLikeJumps))
            P("RESULT pass=%d fail=%d score=%d:%d elapsed=%.2f",
                passCount, failCount, sim.blueScore, sim.redScore, sim.elapsed)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
