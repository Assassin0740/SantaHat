-- ============================================================================
-- Input.lua — 输入采集：虚拟摇杆 + 跳跃 / 蓄力按钮 + 键鼠
-- 统一走 VirtualControls，避免「键盘 + 摇杆」双重输入。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")

local VirtualControls = require("urhox-libs.UI.VirtualControls")

local Input = {}

local joystick_ = nil
local jumpButton_ = nil
local chargeButton_ = nil
local aimWheel_ = nil

-- 鼠标瞄准（PC）
local mouseAim_ = false
local lastAimX_ = 1
local lastAimY_ = 0.35

-- 自动化验证钩子：非 nil 时直接作为采集结果返回（结构与 Input.Read 返回值一致），
-- 正式运行保持 nil，不影响真实键鼠/摇杆输入。
Input.override = nil

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

function Input.Init()
    VirtualControls.Initialize()

    joystick_ = VirtualControls.CreateJoystick({
        keyBinding = "WASD",
        position = Vector2(150, -150),
        alignment = { HA_LEFT, VA_BOTTOM },
        baseRadius = 80,
        knobRadius = 30,
        moveRadius = 50,
    })

    jumpButton_ = VirtualControls.CreateButton({
        label = "跳",
        keyBinding = "SPACE",
        position = Vector2(-90, -90),
        alignment = { HA_RIGHT, VA_BOTTOM },
        radius = 44,
    })

    chargeButton_ = VirtualControls.CreateButton({
        label = "雪球",
        keyBinding = "J",
        position = Vector2(-190, -150),
        alignment = { HA_RIGHT, VA_BOTTOM },
        radius = 52,
        color = { 255, 255, 255 },
        pressedColor = { 255, 217, 77 },
    })

    -- 蓄力时用第二个摇杆调方向
    aimWheel_ = VirtualControls.CreateJoystick({
        position = Vector2(-200, -320),
        alignment = { HA_RIGHT, VA_BOTTOM },
        baseRadius = 60,
        knobRadius = 24,
        moveRadius = 40,
        pressRegionRadius = 110,
    })
    if aimWheel_ and aimWheel_.setVisible then aimWheel_:setVisible(false) end
end

function Input.Shutdown()
    VirtualControls.Shutdown()
    joystick_ = nil
    jumpButton_ = nil
    chargeButton_ = nil
    aimWheel_ = nil
end

-- ----------------------------------------------------------------------------
-- 显隐：选角菜单 / 结算面板期间把虚拟摇杆和按钮藏起来，避免盖在界面上
-- ----------------------------------------------------------------------------

---@param visible boolean
function Input.SetVisible(visible)
    if joystick_ and joystick_.setVisible then joystick_:setVisible(visible) end
    if jumpButton_ and jumpButton_.setVisible then jumpButton_:setVisible(visible) end
    if chargeButton_ and chargeButton_.setVisible then chargeButton_:setVisible(visible) end
    if not visible and aimWheel_ and aimWheel_.setVisible then aimWheel_:setVisible(false) end
end

-- ----------------------------------------------------------------------------
-- 读取
-- ----------------------------------------------------------------------------

---@param view table 用于屏幕坐标换算
---@param px number 本地玩家世界 x
---@param py number 本地玩家世界 y
---@return table { moveX, jumpHeld, chargeHeld, aimX, aimY }
function Input.Read(view, px, py)
    if Input.override ~= nil then
        local o = Input.override
        return {
            moveX = o.moveX or 0,
            jumpHeld = o.jumpHeld or false,
            chargeHeld = o.chargeHeld or false,
            aimX = o.aimX or 0,
            aimY = o.aimY or 0,
        }
    end

    local out = { moveX = 0, jumpHeld = false, chargeHeld = false, aimX = 0, aimY = 0 }

    if joystick_ then
        local mx = joystick_:getMovement()
        if math.abs(mx) > 0.1 then
            out.moveX = Util.Clamp(mx, -1, 1)
        end
    end

    if jumpButton_ then
        out.jumpHeld = jumpButton_.isPressed or false
    end

    local charging = false
    if chargeButton_ then
        charging = chargeButton_.isPressed or false
    end
    out.chargeHeld = charging

    -- 蓄力时才显示瞄准摇杆
    if aimWheel_ and aimWheel_.setVisible then
        aimWheel_:setVisible(charging)
    end

    -- 瞄准：蓄力时优先用瞄准摇杆；否则用鼠标指向（PC）
    if charging then
        if aimWheel_ then
            local ax, ay = aimWheel_:getMovement()
            if ax * ax + ay * ay > 0.04 then
                out.aimX, out.aimY = ax, ay
                lastAimX_, lastAimY_ = ax, ay
                return out
            end
        end

        -- 鼠标位置换算到世界坐标（PC 键鼠瞄准）
        local mp = input.mousePosition
        if mp ~= nil then
            local wx = view.cameraX + (mp.x - view.screenW * 0.5) / view.ppu
            local wy = view.cameraY - (mp.y - view.screenH * 0.5) / view.ppu
            local dx = wx - px
            local dy = wy - (py + 0.6)
            if dx * dx + dy * dy > 0.04 then
                out.aimX, out.aimY = dx, dy
                lastAimX_, lastAimY_ = dx, dy
                return out
            end
        end

        out.aimX, out.aimY = lastAimX_, lastAimY_
    else
        out.aimX, out.aimY = lastAimX_, lastAimY_
    end

    return out
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Input.Draw(ctx, w, h)
    -- VirtualControls 自己订阅了 NanoVG 渲染，这里无需重复绘制
end

return Input
