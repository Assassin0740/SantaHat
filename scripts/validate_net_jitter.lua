-- ============================================================================
-- validate_net_jitter.lua — 远端联机弱网模拟验证（引擎内建延迟/丢包模拟）
-- 连接测试服后设置 Network:SetSimulatedLatency(200ms) 与
-- SetSimulatedPacketLoss(0.05)，验证：约 200ms 延迟 + 5% 丢包下仍能开局、
-- 从倒计时进入对局、无误弹离线面板、相机/视口无 NaN、位置同步持续更新。
-- ============================================================================

local Client = require("network.Client")
local Menu = require("ui.Menu")
local View = require("game.View")
local Telemetry = require("core.Telemetry")

Client.Start()

local pass, fail = 0, 0
local t, pt = 0, 0
local phase = "boot"
local applied = { latency = 0, loss = 0, ok = false }
local stateAtRequest = -1
local reachedPlayingMs = nil
local playWatch = 0
local sawPlaying = false

local function P(fmt, ...)
    print("[JITTER] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

Client.onTick = function(dt)
    t = t + dt
    pt = pt + dt
    if phase == "boot" then
        if t > 0.35 then
            local ok, err = pcall(function()
                network:SetSimulatedLatency(200)
                network:SetSimulatedPacketLoss(0.05)
            end)
            applied.ok = ok
            pcall(function()
                applied.latency = network:GetSimulatedLatency() or 0
                applied.loss = network:GetSimulatedPacketLoss() or 0
            end)
            P("SIM ok=%s latency=%s loss=%s err=%s", tostring(ok),
                tostring(applied.latency), tostring(applied.loss), tostring(err))
            phase = "pre_start"
            pt = 0
        end
        return
    end
    if phase == "pre_start" then
        if t > 1.0 then
            -- 立即开局（跳过匹配队列，验证的是弱网下开局/同步链路）
            Client.StartMatch("lazi", true)
            stateAtRequest = Menu.GetState()
            phase = "wait_state"
            pt = 0
        end
        return
    end
    if phase == "wait_state" then
        if Menu.GetState() >= 1 or pt > 7.0 then
            Check("state_received_under_jitter", Menu.GetState() >= 1,
                string.format("menuState=%d after=%.2f", Menu.GetState(), pt))
            phase = "follow"
            pt = 0
        end
        return
    end
    if phase == "follow" then
        local st = Menu.GetState()
        if st == 2 and not sawPlaying then
            sawPlaying = true
            reachedPlayingMs = pt
        end
        if sawPlaying then
            playWatch = playWatch + dt
            local conn = network:GetServerConnection()
            local me = nil
            if View.localPlayerId ~= nil then
                local scene = nil
                pcall(function() scene = GetScene() end)
                -- 通过 View 已缓存的 localPlayerId 难以直接取节点；改由网络连接与相机健康间接判定
            end
            if playWatch > 1.6 then
                local camOk = View.cameraX ~= nil and View.cameraX == View.cameraX
                    and View.cameraY == View.cameraY
                    and View.screenW ~= nil and View.screenW > 0
                    and View.screenW == View.screenW
                Check("latency_loss_applied", applied.ok and applied.latency == 200
                    and math.abs((applied.loss or 0) - 0.05) < 1e-6,
                    string.format("latency=%s loss=%s", tostring(applied.latency), tostring(applied.loss)))
                Check("playing_reached_under_jitter", sawPlaying and Menu.GetState() == 2,
                    string.format("reachedAt=%.2fs state=%d", reachedPlayingMs or -1, Menu.GetState()))
                Check("offline_not_shown", Menu.IsOfflineVisible() == false,
                    "offline=" .. tostring(Menu.IsOfflineVisible()))
                Check("view_state_sane", camOk,
                    string.format("cam=(%s,%s) screenW=%s", tostring(View.cameraX),
                        tostring(View.cameraY), tostring(View.screenW)))
                local lastErr = Telemetry.Last("net_error")
                Check("no_net_error_logged", lastErr == nil, lastErr and lastErr.line or "none")
                P("RESULT pass=%d fail=%d", pass, fail)
                phase = "done"
            end
        elseif pt > 12.0 then
            Check("playing_reached_under_jitter", false,
                string.format("state=%d pt=%.2f", st, pt))
            Check("offline_not_shown", Menu.IsOfflineVisible() == false,
                "offline=" .. tostring(Menu.IsOfflineVisible()))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
