-- ============================================================================
-- validate_intro.lua — 开局 1..6 号依次入场演出 + 像素风世界资源 + 新手体验局提示验证
-- 1) 验证入场按「蓝 1/2/3 → 红 1/2/3」顺序（1..6 号）：开局时仅 1 号入场、其余隐藏；
--    0.5s 后 5/6 号仍未出现、2 号正在入场；镜头紧跟当前入场角色。
-- 2) 验证像素背景/雪地/雪台/入场像素特效贴图就绪；跳板（JumpPad/Boing 发射）已移除。
-- 3) 验证新手体验局（tutorial=true）进入对局后显示分步实战提示（HUD.tutorial / tutorialText）。
-- 4) 把入场演出冻结在 1.02s 处（1/2 号已落地闪光、3 号正在入场、4~6 号未入场）供截图。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local View = require("game.View")
local SpriteCache = require("core.SpriteCache")
local Entities = require("game.Entities")
local World = require("core.World")
local Menu = require("ui.Menu")
local Hud = require("ui.Hud")
local Bot = require("game.Bot")

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "setup"
local phaseTimer = 0
local orderEntries = nil
local cameraAtStart = nil
local checkedHalf = false
local checkedPlaying = false
local checkedFreeze = false
local checkedAssets = false
local assetTimer = 0
local freezeTick = 0

local function P(fmt, ...)
    print("[INTRO] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function PlayerByOrder(order)
    if orderEntries == nil then return nil end
    local entry = orderEntries[order]
    if entry == nil then return nil end
    return Entities.Players[entry.playerId]
end

local function CameraTargetFor(focusX)
    local halfW = (View.screenW * 0.5) / View.ppu
    local b = Settings.Level.CameraBounds
    local lo = b.leftEdge + halfW
    local hi = b.rightEdge - halfW
    if lo <= hi then
        return math.max(lo, math.min(hi, focusX))
    end
    return (lo + hi) * 0.5
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "setup" then
        if t < 0.5 then return end
        Profile.SetTutorialSeen(true)
        if Menu.IsHelpVisible() then Menu.HideHelp() end
        Profile.ResetProgress()
        Menu.RefreshCoins()

        -- 像素风资源与跳板清理
        Check("pixel_textures_configured", Settings.Textures.BackdropPixel ~= nil
            and Settings.Textures.GroundPixel ~= nil and Settings.Textures.PlatformPixel ~= nil
            and Settings.IntroFx ~= nil and Settings.IntroFx.path ~= nil,
            string.format("backdrop=%s ground=%s platform=%s fx=%s",
                tostring(Settings.Textures.BackdropPixel), tostring(Settings.Textures.GroundPixel),
                tostring(Settings.Textures.PlatformPixel), tostring(Settings.IntroFx and Settings.IntroFx.path)))
        Check("jump_pad_removed", Settings.JumpPad == nil and World.jumpPads == nil
            and View.DrawJumpPads == nil and Entities.Launch == nil,
            string.format("setting=%s pads=%s draw=%s launch=%s", tostring(Settings.JumpPad),
                tostring(World.jumpPads), tostring(View.DrawJumpPads), tostring(Entities.Launch)))
        Check("platforms_kept", World.platforms ~= nil and #World.platforms == 2,
            "platforms=" .. tostring(World.platforms and #World.platforms))

        local picks = { "lazi", "leizi", "qiezi", "taozi", "mogu", "buding" }
        Standalone.StartMatch("taozi", picks, true)

        local views = {}
        for _, e in ipairs(View.intro.entries or {}) do
            local p = Entities.Players[e.playerId]
            views[#views + 1] = string.format("%d:%s/%s", e.order, tostring(e.camp),
                tostring(p and p.charId))
        end
        orderEntries = {}
        for i, e in ipairs(View.intro.entries or {}) do orderEntries[i] = e end
        Check("intro_started_order", View.IsIntroActive() == true and #orderEntries == 6
            and (View.intro.duration or 0) >= 2.6,
            string.format("entries=%d duration=%.2f order=%s", #orderEntries,
                View.intro.duration or -1, table.concat(views, " ")))
        local seqOk = true
        for i, e in ipairs(orderEntries) do
            if e.order ~= i then seqOk = false end
            if i <= 3 and e.camp ~= Settings.Camp.Blue then seqOk = false end
            if i >= 4 and e.camp ~= Settings.Camp.Red then seqOk = false end
        end
        Check("intro_order_1to6", seqOk, table.concat(views, " "))
        local p1 = PlayerByOrder(1)
        local p2 = PlayerByOrder(2)
        local dx1, dy1, k1 = nil, nil, nil
        if p1 ~= nil then dx1, dy1, k1 = View.GetIntroState(p1.id) end
        Check("intro_first_entering", p1 ~= nil and type(dx1) == "number" and type(dy1) == "number"
            and type(k1) == "number" and k1 >= 0 and k1 < 1
            and p2 ~= nil and View.GetIntroState(p2.id) == "hidden",
            string.format("p1dx=%s k=%s p2state=%s", tostring(dx1), tostring(k1),
                tostring(p2 ~= nil and View.GetIntroState(p2.id) or "nil")))

        cameraAtStart = View.cameraX
        phase = "half_wait"
        phaseTimer = 0
        return
    end

    if phase == "half_wait" then
        local I = View.intro
        if not checkedHalf and I.t >= 0.50 then
            checkedHalf = true
            local p2 = PlayerByOrder(2)
            local p5 = PlayerByOrder(5)
            local p6 = PlayerByOrder(6)
            local dx2, dy2, k2 = nil, nil, nil
            if p2 ~= nil then dx2, dy2, k2 = View.GetIntroState(p2.id) end
            Check("intro_sequential_mid", p5 ~= nil and p6 ~= nil
                and View.GetIntroState(p5.id) == "hidden" and View.GetIntroState(p6.id) == "hidden"
                and type(dx2) == "number" and type(k2) == "number",
                string.format("t=%.2f p2dx=%s k=%s p5=%s p6=%s", I.t, tostring(dx2), tostring(k2),
                    tostring(p5 ~= nil and View.GetIntroState(p5.id) or "nil"),
                    tostring(p6 ~= nil and View.GetIntroState(p6.id) or "nil")))
            local focus = View.GetIntroFocusX()
            local target = focus ~= nil and CameraTargetFor(focus) or 0
            Check("intro_camera_follow", focus ~= nil and (math.abs(View.cameraX - target) < 0.6
                or math.abs(View.cameraX - cameraAtStart) > 0.05),
                string.format("cam=%.3f target=%.3f focus=%s start=%.3f", View.cameraX, target,
                    tostring(focus), cameraAtStart or 0))
        end
        if I.t >= 1.0 then
            phase = "freeze"
        end
        return
    end

    if phase == "freeze" then
        -- 冻结局情：View.Update 已在 onTick 前推进过 I.t，这里钉在 1.02s
        local I = View.intro
        if I.t > 1.02 then I.t = 1.02 end
        freezeTick = freezeTick + 1
        if not checkedFreeze and freezeTick >= 2 then
            checkedFreeze = true
            local p1 = PlayerByOrder(1)
            local p2 = PlayerByOrder(2)
            local p3 = PlayerByOrder(3)
            local p4 = PlayerByOrder(4)
            local p6 = PlayerByOrder(6)
            local dx3, dy3, k3 = nil, nil, nil
            if p3 ~= nil then dx3, dy3, k3 = View.GetIntroState(p3.id) end
            Check("intro_freeze_states", View.IsIntroActive() == true
                and p1 ~= nil and View.GetIntroState(p1.id) == nil
                and p2 ~= nil and View.GetIntroState(p2.id) == nil
                and type(dx3) == "number" and type(k3) == "number"
                and p4 ~= nil and View.GetIntroState(p4.id) == "hidden"
                and p6 ~= nil and View.GetIntroState(p6.id) == "hidden"
                and math.abs(I.t - 1.02) < 0.03,
                string.format("t=%.2f p3dx=%s k=%s hidden4/6", I.t, tostring(dx3), tostring(k3)))
            local focus = View.GetIntroFocusX()
            local target = focus ~= nil and CameraTargetFor(focus) or 0
            Check("intro_camera_on_focus", focus ~= nil and math.abs(View.cameraX - target) < 0.15,
                string.format("cam=%.3f target=%.3f focus=%s", View.cameraX, target, tostring(focus)))
        end
        local sim = Standalone.GetSim()
        if not checkedPlaying and sim.state == sim.STATE.Playing and phaseTimer > 0.12 then
            checkedPlaying = true
            Check("tutorial_hint_active", Hud.tutorial == true and type(Hud.tutorialText) == "string"
                and #Hud.tutorialText > 0,
                string.format("tutorial=%s text=%s", tostring(Hud.tutorial), tostring(Hud.tutorialText)))
            -- 首局教学局固定用「简单」AI（不改玩家难度选择）
            Check("tutorial_ai_easy", Bot.GetDifficulty().name == "简单",
                "bot=" .. tostring(Bot.GetDifficulty().name))
            assetTimer = 0
        end
        -- 像素贴图是异步加载的：进入对局后最多等 8 秒再判定，避免和加载时序抢跑
        if checkedPlaying and not checkedAssets then
            assetTimer = assetTimer + (dt or 0)
            local ready = true
            for _, path in ipairs({ "image/game/BackdropPixel.png", "image/game/GroundPixel.png",
                "image/game/PlatformPixel.png", "image/fx/IntroFx.png" }) do
                if not SpriteCache.IsReady(path) then ready = false end
            end
            if ready or assetTimer > 8.0 then
                checkedAssets = true
                Check("pixel_assets_ready", ready,
                    string.format("backdrop=%s ground=%s platform=%s fx=%s waited=%.2fs",
                        tostring(SpriteCache.IsReady("image/game/BackdropPixel.png")),
                        tostring(SpriteCache.IsReady("image/game/GroundPixel.png")),
                        tostring(SpriteCache.IsReady("image/game/PlatformPixel.png")),
                        tostring(SpriteCache.IsReady("image/fx/IntroFx.png")), assetTimer))
                P("RESULT pass=%d fail=%d", pass, fail)
                phase = "shot"
            end
        end
        return
    end

    if phase == "shot" then
        local I = View.intro
        if I.t > 1.02 then I.t = 1.02 end
        return
    end
end

P("entry loaded")
