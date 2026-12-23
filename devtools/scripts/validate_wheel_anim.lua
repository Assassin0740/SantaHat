-- ============================================================================
-- validate_wheel_anim.lua — 转盘旋转动画 / 按钮禁用 / 钻石新权重期望值
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "init"
local phaseTimer = 0

local function P(fmt, ...)
    print("[WHEEL-ANIM] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function WheelStats()
    local total, diaW, diaE = 0, 0, 0
    for _, p in ipairs(Settings.Wheel.Prizes) do
        total = total + (p.weight or 1)
        if p.kind == "diamonds" then
            diaW = diaW + p.weight
            diaE = diaE + (p.weight or 1) * (p.amount or 0)
        end
    end
    local eDia = diaE / total
    return {
        total = total,
        diamondWeight = diaW,
        diamondShare = diaW / total,
        eDiamond = eDia,
        drawsPerDiamond = 1 / eDia,
        payback = eDia / Settings.Wheel.Cost,
    }
end

local function SettleWheel()
    for _ = 1, 300 do
        local ws = Menu.GetWheelState()
        if not ws.animating then return true end
        Menu.Update(1 / 30)
    end
    return false
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "init" then
        if t < 0.5 then return end
        pcall(function() Profile.SetTutorialSeen(true) end)
        pcall(function() if Menu.IsHelpVisible and Menu.IsHelpVisible() then Menu.HideHelp() end end)
        pcall(function() Profile.ResetProgress() end)
        pcall(function() Profile.AddCoins(250) end)
        pcall(function() Profile.AddDiamonds(40, true) end)
        pcall(function() Menu.RefreshCoins() end)
        pcall(function() Menu.ShowShop() end)
        pcall(function() Menu.SetShopTab("wheel") end)

        local st = WheelStats()
        Check("anim_config", Settings.Wheel.AnimationDuration > 0
            and (Settings.Wheel.MinTurns or 0) >= 3,
            string.format("dur=%.2f minTurns=%s", Settings.Wheel.AnimationDuration,
                tostring(Settings.Wheel.MinTurns)))
        Check("wheel_8_sectors", #Settings.Wheel.Prizes == 8,
            string.format("prizes=%d", #Settings.Wheel.Prizes))
        Check("diamond_weights", st.diamondWeight == 7 and math.abs(st.diamondShare - 0.07) < 1e-6,
            string.format("diaW=%d share=%.3f", st.diamondWeight, st.diamondShare))
        Check("diamond_expectation", math.abs(st.eDiamond - 0.15) < 1e-6
            and math.abs(st.drawsPerDiamond - 20 / 3) < 1e-6
            and math.abs(st.payback - 0.075) < 1e-6,
            string.format("eDia=%.4f drawsPer=%.2f payback=%.3f",
                st.eDiamond, st.drawsPerDiamond, st.payback))
        phase = "spin1"
        phaseTimer = 0
        return
    end

    if phase == "spin1" then
        if phaseTimer < 0.3 then return end
        Profile.SetWheelRandom(function() return 0.0 end)
        local diaBefore = Profile.GetDiamonds()
        local startsBefore = Menu.GetWheelState().animStarts or 0
        local ok, res, msg = Menu.SpinWheel(1)
        local ws = Menu.GetWheelState()

        Check("spin1_data_immediate", ok == true and res == "ok"
            and ws.diamondBalance == diaBefore - Settings.Wheel.Cost
            and ws.lastResult ~= nil and ws.lastResult.prize.kind == "coins"
            and ws.spins == 1,
            string.format("ok=%s res=%s dia=%d spins=%d",
                tostring(ok), tostring(res), ws.diamondBalance, ws.spins))
        Check("spin1_busy_during", ws.animating == true and ws.busy == true,
            string.format("animating=%s", tostring(ws.animating)))
        local ok2, res2 = Menu.SpinWheel(1)
        Check("spin1_guard_rejects", ok2 == false and res2 == "busy",
            string.format("ok2=%s res2=%s", tostring(ok2), tostring(res2)))
        Check("spin1_one_animation", ws.animStarts == startsBefore + 1,
            string.format("animStarts=%s", tostring(ws.animStarts)))

        local settled = SettleWheel()
        local ws1 = Menu.GetWheelState()
        local prize = ws1.lastResult.prize
        local aligned = math.abs((prize.angle + ws1.rotation) % 360) < 0.01
        local enoughTurns = math.abs(ws1.rotation)
            >= (Settings.Wheel.MinTurns or 3) * 360 - 45
        Check("spin1_settled_center", settled and ws1.animating == false and aligned and enoughTurns,
            string.format("settled=%s aligned=%s turns=%s rot=%.1f msg=%s",
                tostring(settled), tostring(aligned), tostring(enoughTurns), ws1.rotation,
                tostring(ws1.message)))
        phase = "spin10"
        phaseTimer = 0
        return
    end

    if phase == "spin10" then
        if phaseTimer < 0.3 then return end
        Profile.SetWheelRandom(function() return 0.55 end)
        local startsBefore = Menu.GetWheelState().animStarts or 0
        local ok, res = Menu.SpinWheel(10)
        local ws = Menu.GetWheelState()

        Check("spin10_data_immediate", ok == true and res == "ok"
            and ws.lastResult ~= nil and ws.lastResult.count == 10,
            string.format("ok=%s count=%s", tostring(ok),
                tostring(ws.lastResult and ws.lastResult.count)))
        Check("spin10_busy_during", ws.animating == true and ws.busy == true,
            string.format("animating=%s", tostring(ws.animating)))
        Check("spin10_one_animation", ws.animStarts == startsBefore + 1,
            string.format("animStarts=%s", tostring(ws.animStarts)))

        local settled = SettleWheel()
        local ws10 = Menu.GetWheelState()
        local prize10 = ws10.lastResult.prize
        local aligned10 = math.abs((prize10.angle + ws10.rotation) % 360) < 0.01
        Check("spin10_settled_center", settled and ws10.animating == false and aligned10,
            string.format("settled=%s aligned=%s rot=%.1f",
                tostring(settled), tostring(aligned10), ws10.rotation))
        Profile.SetWheelRandom(nil)

        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "done"
        return
    end
end

P("entry loaded")
