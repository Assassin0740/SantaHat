-- ============================================================================
-- Standalone.lua — 单机模式：本地跑权威 Sim + 渲染
-- 3v3，本地玩家操控蓝方 1 号位，其余 5 个席位由 AI 补满。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local World = require("core.World")
local Entities = require("game.Entities")
local Sim = require("game.Sim")
local Bot = require("game.Bot")
local View = require("game.View")
local PixelCamera = require("game.PixelCamera")
local Input = require("core.Input")
local Hud = require("ui.Hud")
local Menu = require("ui.Menu")
local Sfx = require("core.Sfx")

local Standalone = {}

---@type table
local sim_ = nil
---@type Scene
local scene_ = nil
---@type NVGContextWrapper|nil
local nvg_ = nil
local localPlayer_ = nil
local difficulty_ = Settings.Difficulty.Normal

-- ============================================================================
-- 启动
-- ============================================================================

function Standalone.Start()
    Util.Seed(20261225)
    Bot.SetDifficulty(difficulty_)

    nvg_ = nvgCreate(1)
    if nvg_ == nil then
        print("[Standalone] 无法创建 NanoVG 上下文")
        return
    end
    nvgCreateFont(nvg_, "sans", "Fonts/MiSans-Regular.ttf")

    -- 单机不需要同步：全部 LOCAL
    scene_ = World.Create(true)
    sim_ = Sim.Create({ netMode = LOCAL, scene = scene_ })

    -- 3v3：蓝方 1 号位是本地玩家，其余 AI
    localPlayer_ = sim_:AddPlayer(Settings.Camp.Blue, "lazi", false, 1)
    sim_:AddPlayer(Settings.Camp.Blue, "qiezi", true, 2)
    sim_:AddPlayer(Settings.Camp.Blue, "taozi", true, 3)
    sim_:AddPlayer(Settings.Camp.Red, "leizi", true, 1)
    sim_:AddPlayer(Settings.Camp.Red, "lazi", true, 2)
    sim_:AddPlayer(Settings.Camp.Red, "qiezi", true, 3)

    View.Init(nvg_, scene_)
    View.localPlayerId = localPlayer_.id
    Sfx.Init(scene_)
    Hud.Init(sim_, localPlayer_, function(charId)
        Standalone.StartMatch(charId)
    end, function()
        Standalone.Restart()
    end)
    Hud.SetDifficulty(difficulty_)
    Menu.Init(function(charId)
        Standalone.StartMatch(charId)
    end, function()
        Standalone.Restart()
    end, function(level)
        Standalone.SetDifficulty(level)
    end, difficulty_)
    Menu.SetState(sim_.state)
    Input.Init()

    SubscribeToEvent("Update", function(_, eventData)
        Standalone.Update(eventData["TimeStep"]:GetFloat())
    end)
    SubscribeToEvent(nvg_, "NanoVGRender", function()
        Standalone.Render()
    end)

    print("[Standalone] 雪帽大作战（单机 3v3）已启动")
end

function Standalone.Stop()
    Input.Shutdown()
    Menu.Shutdown()
    Hud.Shutdown()
    Sfx.Shutdown()
    if nvg_ ~= nil then
        PixelCamera.Destroy()
        nvgDelete(nvg_)
        nvg_ = nil
    end
end

-- ============================================================================
-- 流程
-- ============================================================================

---@param charId string
function Standalone.StartMatch(charId)
    if sim_.state ~= Sim.STATE.Selecting then return end

    local assignments = {}
    for _, p in pairs(Entities.Players) do
        if p.id == localPlayer_.id then
            assignments[p.id] = charId
        else
            assignments[p.id] = Util.Pick(Settings.CharacterOrder)
        end
    end
    sim_:StartMatch(assignments)
    Hud.OnMatchStart()
    Menu.SetState(sim_.state)
end

function Standalone.Restart()
    if sim_.state ~= Sim.STATE.GameOver then return end
    sim_:ResetMatch()
    Hud.OnMatchReset()
    Menu.SetState(sim_.state)
end

--- 切换单机 AI 难度（Settings.Difficulty.Easy/Normal/Hard）
---@param level integer
function Standalone.SetDifficulty(level)
    if Settings.Difficulties[level] == nil then level = Settings.Difficulty.Normal end
    difficulty_ = level
    Bot.SetDifficulty(level)
    Hud.SetDifficulty(level)
end

---@return integer
function Standalone.GetDifficulty()
    return difficulty_
end

--- 调试用：强制结算（自动化验证 / 快速看结算面板）
---@param winner integer
function Standalone.ForceEnd(winner)
    if sim_ == nil then return end
    sim_:EndGame(winner or Settings.Camp.Blue, 1)
    Menu.SetState(sim_.state)
end

-- ============================================================================
-- 主循环
-- ============================================================================

--- 调试/自动化验证用的只读访问器
---@return table|nil
function Standalone.GetSim()
    return sim_
end

---@return table|nil
function Standalone.GetLocalPlayer()
    return localPlayer_
end

---@return NVGContextWrapper|nil
function Standalone.GetNvg()
    return nvg_
end

---@param dt number
function Standalone.Update(dt)
    local g = GetGraphics()
    View.Resize(g:GetWidth(), g:GetHeight())

    -- 只在真正能操作角色（倒计时 / 对局中）时显示虚拟摇杆和按钮
    Input.SetVisible(sim_.state == Sim.STATE.Playing)

    -- 本地输入
    if localPlayer_ ~= nil then
        local pp = localPlayer_.node.position2D
        local inp = Input.Read(View, pp.x, pp.y)
        localPlayer_.input.moveX = inp.moveX
        localPlayer_.input.jumpHeld = inp.jumpHeld
        localPlayer_.input.chargeHeld = inp.chargeHeld
        localPlayer_.input.aimX = inp.aimX
        localPlayer_.input.aimY = inp.aimY
    end

    -- 结算后按 R 快速重开
    if sim_.state == Sim.STATE.GameOver and input:GetKeyPress(KEY_R) then
        Standalone.Restart()
    end

    sim_:Update(dt)

    -- 表现事件
    for _, ev in ipairs(sim_:DrainEvents()) do
        View.OnEvent(ev)
        Hud.OnEvent(ev)
        Sfx.OnEvent(ev)
        if ev.event == "GameOver" then
            Menu.SetState(sim_.state)
        end
    end

    -- 相机跟随本地玩家
    if localPlayer_ ~= nil then
        View.FollowCamera(localPlayer_.node.position2D.x, dt)
    end
    View.Update(dt)
    Hud.Update(dt)

    -- 调试/自动化验证用的 tick 钩子（不要在别处再 SubscribeToEvent("Update")：
    -- 全局事件只保留一个处理器，会把这里的 Update 顶掉）
    if Standalone.onTick ~= nil then
        Standalone.onTick(dt)
    end
end

function Standalone.Render()
    if nvg_ == nil then return end
    local g = GetGraphics()
    local w, h = g:GetWidth(), g:GetHeight()
    local ents = View.Collect()

    -- 像素摄像机：世界（背景/地面/角色/特效）渲染到约 640x360 的低分辨率纹理
    PixelCamera.DrawWorld(nvg_, w, h, function(lw, lh)
        View.Resize(lw, lh)
        View.Draw(ents)
    end)

    -- 全分辨率一层：最近邻放大世界 → 清晰的浮字/标注/引导 → HUD → 虚拟控件
    View.Resize(w, h)
    nvgBeginFrame(nvg_, w, h, 1.0)
    PixelCamera.Blit(nvg_, w, h)

    View.DrawOverlay(ents)
    -- 本地玩家的抛物线预览
    if localPlayer_ ~= nil and localPlayer_.node ~= nil then
        View.DrawTrajectory(localPlayer_.node)
    end

    Hud.Draw(nvg_, w, h)
    Input.Draw(nvg_, w, h)

    nvgEndFrame(nvg_)
end

return Standalone
