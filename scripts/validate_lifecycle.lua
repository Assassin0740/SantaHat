-- ============================================================================
-- validate_lifecycle.lua — 切后台/锁屏/回前台恢复验证（引擎 App* 事件链路）
-- 模拟真实引擎应用生命周期事件：
--   1) 对局中切后台：自动暂停并冻结模拟/输入，暂停面板显示，埋点 app_background；
--   2) 后台期间重复 DidEnterBackground：保持暂停不重复触发；
--   3) 回到前台：保持暂停面板（明确提示），同步视口并清掉残留输入，埋点 app_foreground；
--   4) 点击继续（SetPaused(false)）：对局继续推进、时间步长无额外跳变、本地输入恢复；
--   5) 前台期间物理尺寸/DPI 变化：前台事件立即刷新 View 尺寸（基准像素）；
--   6) 结算后切后台：不再自动暂停，结算面板状态保持。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local View = require("game.View")
local Viewport = require("core.Viewport")
local Input = require("core.Input")
local Telemetry = require("core.Telemetry")
local Sim = require("game.Sim")

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local pass, fail = 0, 0
local t, pt = 0, 0
local phase = "boot"
local recBg, recFg, recResume = nil, nil, nil
local xAtPlay = 0
local xLoss = 0
local fireOk = {}

local function P(fmt, ...)
    print("[LIFE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Snap()
    local p = me.node.position2D
    return {
        left = sim.timeLeft or 0,
        elapsed = sim.elapsed or 0,
        x = p.x, y = p.y,
        state = sim.state,
        paused = Standalone.IsPaused(),
        menuPaused = Menu.IsPaused(),
        bgPaused = Standalone.IsBackgroundPaused(),
    }
end

-- 通过真实引擎事件总线触发，验证 Standalone 的 SubscribeToEvent 接线
local function Fire(ev)
    local ok, err = pcall(function()
        SendEvent(ev, VariantMap())
    end)
    fireOk[ev] = ok
    if not ok then
        P("EVENT %s SendEvent failed: %s", ev, tostring(err))
        Standalone.HandleLifecycle(ev)
    end
    return ok
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "boot" then
        if t > 0.4 then
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Input.override = { moveX = 1, jumpHeld = false, chargeHeld = false, aimX = 1, aimY = 0 }
            Standalone.StartMatch("lazi")
            -- StartMatch 会 RebuildRoster() 重建全部玩家节点：刷新本地玩家与 sim 引用
            me = Standalone.GetLocalPlayer()
            sim = Standalone.GetSim()
            phase = "wait_play"
            pt = 0
        end
        return
    end

    if phase == "wait_play" then
        if sim.state == Sim.STATE.Playing then
            xAtPlay = me.node.position2D.x
            phase = "moving"
            pt = 0
        end
        return
    end

    if phase == "moving" then
        if pt > 0.45 then
            local before = Snap()
            local movedOk = before.x - xAtPlay > 0.1
            Fire("AppWillEnterBackground")
            local after = Snap()
            recBg = { before = before, after = after }
            Check("bg_auto_paused", after.paused == true and after.bgPaused == true and after.menuPaused == true,
                string.format("paused=%s bg=%s menu=%s", tostring(after.paused),
                    tostring(after.bgPaused), tostring(after.menuPaused)))
            local ev = Telemetry.Last("app_background")
            Check("bg_event_logged", ev ~= nil and string.find(ev.line, "paused=true", 1, true) ~= nil,
                ev and ev.line or "nil")
            Check("moving_before_bg", movedOk, string.format("x=%.2f", before.x))
            phase = "bg_wait"
            pt = 0
        end
        return
    end

    if phase == "bg_wait" then
        if pt > 0.5 then
            local after = Snap()
            local dElapsed = after.elapsed - recBg.before.elapsed
            local dLeft = recBg.before.left - after.left
            local dx = math.abs(after.x - recBg.before.x)
            Check("bg_freeze_sim", dElapsed == 0 and dLeft == 0 and dx < 1e-9 and after.state == Sim.STATE.Playing,
                string.format("dElapsed=%.4f dLeft=%.4f dx=%.4f state=%d",
                    dElapsed, dLeft, dx, after.state))

            -- 重复 DidEnterBackground：保持暂停且不重复改写状态
            Fire("AppDidEnterBackground")
            local again = Snap()
            Check("bg_repeat_keeps_paused", again.paused == true and again.bgPaused == true,
                string.format("paused=%s bg=%s", tostring(again.paused), tostring(again.bgPaused)))

            -- 回到前台：保持暂停面板（明确提示），不偷偷继续消耗对局时间
            Fire("AppWillEnterForeground")
            local fg = Snap()
            recFg = { snap = fg, inputMove = me.input.moveX, inputJump = me.input.jumpHeld }
            Fire("AppDidEnterForeground")
            local fg2 = Snap()
            Check("fg_keeps_pause_prompt", fg.paused == true and fg.menuPaused == true
                and fg.bgPaused == true and fg2.paused == true,
                string.format("paused=%s menu=%s bg=%s", tostring(fg.paused),
                    tostring(fg.menuPaused), tostring(fg2.paused)))
            Check("fg_clears_input", me.input.moveX == 0 and me.input.jumpHeld == false,
                string.format("moveX=%.2f jump=%s", me.input.moveX, tostring(me.input.jumpHeld)))
            local ev = Telemetry.Last("app_foreground")
            Check("fg_event_logged", ev ~= nil, ev and ev.line or "nil")
            phase = "fg_wait"
            pt = 0
        end
        return
    end

    if phase == "fg_wait" then
        if pt > 0.3 then
            local still = Snap()
            Check("fg_still_frozen", still.elapsed == recBg.before.elapsed and still.paused == true,
                string.format("elapsed=%.4f paused=%s", still.elapsed, tostring(still.paused)))

            -- 点击「继续游戏」
            recResume = Snap()
            Standalone.SetPaused(false)
            local resumed = Snap()
            Check("resume_clears_bg_flag", resumed.paused == false and resumed.menuPaused == false
                and resumed.bgPaused == false,
                string.format("paused=%s menu=%s bg=%s", tostring(resumed.paused),
                    tostring(resumed.menuPaused), tostring(resumed.bgPaused)))
            phase = "resumed"
            pt = 0
        end
        return
    end

    if phase == "resumed" then
        if pt > 0.5 then
            local after = Snap()
            local dElapsed = after.elapsed - recResume.elapsed
            local dLeft = recResume.left - after.left
            local dx = after.x - recResume.x
            Check("resume_advances_normally", after.state == Sim.STATE.Playing
                and dElapsed > 0.2 and dElapsed <= 1.0
                and math.abs(dElapsed - dLeft) < 0.05 and after.paused == false,
                string.format("dElapsed=%.3f dLeft=%.3f state=%d", dElapsed, dLeft, after.state))
            Check("resume_input_restored", dx > 0.05,
                string.format("dx=%.3f", dx))

            -- 输入丢失：松开/断开本地输入（override 置空、无真实键鼠触控按下）
            Input.override = nil
            phase = "loss"
            pt = 0
            return
        end
        return
    end

    if phase == "loss" then
        if pt > 0.45 then
            local p = me.node.position2D
            local inp = Input.Read(View, p.x, p.y)
            local finite = p.x == p.x and p.y == p.y
                and inp.aimX == inp.aimX and inp.aimY == inp.aimY
            Check("loss_no_crash", sim.state == Sim.STATE.Playing and finite,
                string.format("state=%d x=%.2f y=%.2f", sim.state, p.x, p.y))
            Check("loss_input_neutral", inp.moveX == 0 and inp.jumpHeld == false
                and inp.chargeHeld == false,
                string.format("moveX=%s jump=%s charge=%s", tostring(inp.moveX),
                    tostring(inp.jumpHeld), tostring(inp.chargeHeld)))
            xLoss = p.x
            Input.override = { moveX = 1, jumpHeld = false, chargeHeld = false, aimX = 1, aimY = 0 }
            phase = "loss_recover"
            pt = 0
        end
        return
    end

    if phase == "loss_recover" then
        if pt > 0.45 then
            local dx2 = me.node.position2D.x - xLoss
            Check("loss_input_recovered", sim.state == Sim.STATE.Playing and dx2 > 0.1,
                string.format("dx=%.3f", dx2))

            -- 前台尺寸/DPI 变化：前台事件同步刷新 View（基准像素）
            local realGraphics = _G.graphics
            local realGetGraphics = _G.GetGraphics
            local realSafeArea = _G.GetSafeAreaInsets
            local rw, rh = Viewport.Refresh()
            local proxy = setmetatable({
                GetDPR = function() return 1.0 end,
                GetWidth = function() return 1280 end,
                GetHeight = function() return 720 end,
            }, {
                __index = function(_, k)
                    if k == "width" then return 1280 end
                    if k == "height" then return 720 end
                    return realGraphics[k]
                end,
                __newindex = function(_, k, v) realGraphics[k] = v end,
            })
            _G.graphics = proxy
            _G.GetGraphics = function() return proxy end
            _G.GetSafeAreaInsets = function() return { min = { x = 0, y = 0 }, max = { x = 0, y = 0 } } end
            pcall(function() Standalone.HandleLifecycle("AppWillEnterForeground") end)
            local fgW, fgH = View.screenW, View.screenH
            local fgScale = Viewport.scale
            _G.graphics = realGraphics
            _G.GetGraphics = realGetGraphics
            _G.GetSafeAreaInsets = realSafeArea
            pcall(function() Standalone.HandleLifecycle("AppDidEnterForeground") end)
            local rbW, rbH = View.screenW, View.screenH
            Check("fg_viewport_sync", fgW == 1280 and fgH == 720 and fgScale == 1.0
                and rbW == rw and rbH == rh,
                string.format("fg=%sx%s scale=%s restored=%sx%s", tostring(fgW), tostring(fgH),
                    tostring(fgScale), tostring(rbW), tostring(rbH)))

            -- 结算后切后台：不自动暂停，结算状态保持
            Standalone.ForceEnd(Settings.Camp.Blue)
            Fire("AppWillEnterBackground")
            Fire("AppDidEnterForeground")
            local over = Snap()
            Check("gameover_bg_no_pause", sim.state == Sim.STATE.GameOver and over.paused == false
                and over.bgPaused == false and Menu.GetState() == 3,
                string.format("state=%d paused=%s menuState=%d", over.state,
                    tostring(over.paused), Menu.GetState()))
            Check("engine_events_delivered", fireOk["AppWillEnterBackground"] == true
                and fireOk["AppDidEnterBackground"] == true
                and fireOk["AppWillEnterForeground"] == true
                and fireOk["AppDidEnterForeground"] == true,
                string.format("willBg=%s didBg=%s willFg=%s didFg=%s",
                    tostring(fireOk["AppWillEnterBackground"]), tostring(fireOk["AppDidEnterBackground"]),
                    tostring(fireOk["AppWillEnterForeground"]), tostring(fireOk["AppDidEnterForeground"])))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
            return
        end
        return
    end
end
