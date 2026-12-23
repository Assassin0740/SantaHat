-- ============================================================================
-- Input.lua — 输入采集：虚拟摇杆 + 跳跃 / 蓄力按钮 + 键鼠
-- 统一走 VirtualPad（项目内实现），避免「键盘 + 摇杆」双重输入。
-- ============================================================================

local Settings = require("config.Settings")
local Util = require("core.Util")
local Viewport = require("core.Viewport")
local SafeArea = require("core.SafeArea")

local VirtualControls = require("core.VirtualPad")

local Input = {}

local joystick_ = nil
local jumpButton_ = nil
local chargeButton_ = nil
local aimWheel_ = nil

-- 鼠标瞄准（PC）
local mouseAim_ = false
local lastAimX_ = 1
local lastAimY_ = 0.35

-- 鼠标左键蓄力（PC 桌面端）：指针压在可见 UI 控件（暂停按钮 / 面板）上时不触发；
-- 一旦本次按下落在 UI 上，松开之前都保持抑制，避免点完 UI 松手时误触发雪球炸开。
local mouseBlocked_ = false
local uiLib_ = nil
local uiChecked_ = false

---@return boolean
local function IsDesktopPlatform()
    if GetPlatform == nil then return true end
    local ok, p = pcall(GetPlatform)
    if not ok then return true end
    return p ~= "Android" and p ~= "iOS" and p ~= "HarmonyOS"
end

---@return boolean
local function PointerOverUI()
    if not uiChecked_ then
        uiChecked_ = true
        local ok, mod = pcall(function() return require("urhox-libs/UI") end)
        uiLib_ = ok and mod or false
    end
    if not uiLib_ or uiLib_.FindWidgetAt == nil then return false end
    local mp = input.mousePosition
    if mp == nil then return false end
    local scale = tonumber(Viewport.scale) or 1
    if scale <= 0 then scale = 1 end
    local ok, w = pcall(uiLib_.FindWidgetAt, mp.x / scale, mp.y / scale)
    return ok and w ~= nil
end

-- 虚拟控件锚点：相对屏幕内侧边缘 + 安全区让位（基准像素；阈值见 Settings.MobileFit.VirtualControls）
-- 摇杆贴左、跳跃/蓄力/瞄准贴右，纵向统一抬离底部手势条；原始刘海/圆角 insets 向内侧叠加。
local function ApplyControlAnchors()
    local fit = Settings.MobileFit.VirtualControls
    local ins = SafeArea.Logical(Viewport.width, Viewport.height, Viewport.scale)
    if joystick_ then
        joystick_.position = Vector2(fit.Joystick.x + ins.left, fit.Joystick.y - ins.bottom)
    end
    if jumpButton_ then
        jumpButton_.position = Vector2(fit.Jump.x - ins.right, fit.Jump.y - ins.bottom)
    end
    if chargeButton_ then
        chargeButton_.position = Vector2(fit.Charge.x - ins.right, fit.Charge.y - ins.bottom)
    end
    if aimWheel_ then
        aimWheel_.position = Vector2(fit.AimWheel.x - ins.right, fit.AimWheel.y - ins.bottom)
    end
end

-- 自动化验证钩子：非 nil 时直接作为采集结果返回（结构与 Input.Read 返回值一致），
-- 正式运行保持 nil，不影响真实键鼠/摇杆输入。
Input.override = nil

--- 自动化验证钩子：返回虚拟控件引用（供 validate_touch 走触控路径；正式运行不调用）
function Input.GetVirtualControls()
    return { joystick = joystick_, jump = jumpButton_, charge = chargeButton_, aim = aimWheel_ }
end

-- 虚拟控件按基准像素视口布局，并随视口变化（转屏/窗口缩放/DPR）重同步
local vcW_, vcH_, vcGen_ = nil, nil, nil
local VC_DESIGN_W = 1920
local VC_DESIGN_H = 1080

--- 视口变化时重新同步 VirtualControls 的设计分辨率与缩放（同一基准像素坐标系）
function Input.SyncViewport()
    local w, h = Viewport.width, Viewport.height
    if vcGen_ == Viewport.generation and vcW_ == w and vcH_ == h then return end
    vcGen_ = Viewport.generation
    vcW_, vcH_ = w, h
    -- 传入当前基准像素视口（取整，库内日志按整数 %d 输出）：
    -- _designShortSide = min(w, h)，scaleFactor = min(物理宽, 物理高) / min(w, h) ≈ Viewport.scale
    VirtualControls.Initialize(math.floor(w + 0.5), math.floor(h + 0.5))
    ApplyControlAnchors()
end

-- ----------------------------------------------------------------------------
-- 初始化
-- ----------------------------------------------------------------------------

function Input.Init()
    Viewport.Refresh()
    vcGen_ = nil
    mouseBlocked_ = false
    Input.SyncViewport()

    local vc = Settings.MobileFit.VirtualControls

    joystick_ = VirtualControls.CreateJoystick({
        keyBinding = "WASD",
        position = Vector2(vc.Joystick.x, vc.Joystick.y),
        alignment = { HA_LEFT, VA_BOTTOM },
        baseRadius = 84,
        knobRadius = 32,
        moveRadius = 50,
    })

    jumpButton_ = VirtualControls.CreateButton({
        label = "跳",
        keyBinding = "SPACE",
        position = Vector2(vc.Jump.x, vc.Jump.y),
        alignment = { HA_RIGHT, VA_BOTTOM },
        radius = 48,
    })

    chargeButton_ = VirtualControls.CreateButton({
        label = "雪球",
        keyBinding = "J",
        position = Vector2(vc.Charge.x, vc.Charge.y),
        alignment = { HA_RIGHT, VA_BOTTOM },
        radius = 56,
        color = { 255, 255, 255 },
        pressedColor = { 255, 217, 77 },
    })

    -- 蓄力时用第二个摇杆调方向
    aimWheel_ = VirtualControls.CreateJoystick({
        position = Vector2(vc.AimWheel.x, vc.AimWheel.y),
        alignment = { HA_RIGHT, VA_BOTTOM },
        baseRadius = 64,
        knobRadius = 26,
        moveRadius = 40,
        pressRegionRadius = 110,
    })
    if aimWheel_ and aimWheel_.setVisible then aimWheel_:setVisible(false) end

    -- 控件创建完成后按安全区重算锚点，避开刘海 / 底部手势条
    ApplyControlAnchors()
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

--- 鼠标屏幕坐标（物理像素）→ 世界瞄准向量；view 为基准像素视口（View.screenW/H/ppu）
--- 起点取投掷点高度（ThrowPoint.y）：若额外抬高起点，鼠标指着敌人身体时瞄准向量会朝下，近距离尤其容易砸地。
---@param view table
---@param px number 本地玩家世界 x
---@param py number 本地玩家世界 y
---@param mx number 鼠标物理像素 x
---@param my number 鼠标物理像素 y
---@param scale number 基准像素 → 物理像素倍率
---@return number aimX
---@return number aimY
function Input.AimFromScreen(view, px, py, mx, my, scale)
    local s = tonumber(scale)
    if s == nil or s ~= s or s <= 0 then s = 1 end
    local lx, ly = mx / s, my / s
    local wx = view.cameraX + (lx - view.screenW * 0.5) / view.ppu
    local wy = view.cameraY - (ly - view.screenH * 0.5) / view.ppu
    local originY = py + ((Settings.ThrowPoint and Settings.ThrowPoint.y) or 0.08)
    return wx - px, wy - originY
end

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

    -- 轮询虚拟控件的真实触摸（仅移动端模式；手动注入 handleTouchBegin/End 的验证脚本不受影响）
    VirtualControls.Poll()

    local out = { moveX = 0, jumpHeld = false, chargeHeld = false, aimX = 0, aimY = 0 }
    local desktop = IsDesktopPlatform()

    -- PC 键盘直读（A/D 与 ←/→）：不经过 VirtualControls 的帧首轮询与摇杆死区，按下当帧生效，
    -- 消除 WASD 移动「慢一拍」的输入延迟；触屏设备仍走虚拟摇杆。
    if desktop and input ~= nil then
        local kx = 0
        if input:GetKeyDown(KEY_A) or input:GetKeyDown(KEY_LEFT) then kx = kx - 1 end
        if input:GetKeyDown(KEY_D) or input:GetKeyDown(KEY_RIGHT) then kx = kx + 1 end
        if kx ~= 0 then out.moveX = kx end
    end

    if joystick_ and out.moveX == 0 then
        local mx = joystick_:getMovement()
        if math.abs(mx) > 0.1 then
            out.moveX = Util.Clamp(mx, -1, 1)
        end
    end

    if jumpButton_ then
        out.jumpHeld = jumpButton_.isPressed or false
    end
    if desktop and input ~= nil and input:GetKeyDown(KEY_SPACE) then
        out.jumpHeld = true
    end

    local charging = false
    if chargeButton_ then
        charging = chargeButton_.isPressed or false
    end
    if desktop and input ~= nil and input:GetKeyDown(KEY_J) then
        charging = true
    end

    -- 鼠标左键蓄力（PC 桌面端）：按住左键 → 蓄力，松开 → 投掷 / 短按炸开
    if desktop then
        local held = input.mousePosition ~= nil and input:GetMouseButtonDown(MOUSEB_LEFT) == true
        if held then
            if PointerOverUI() then mouseBlocked_ = true end
        else
            mouseBlocked_ = false
        end
        if held and not mouseBlocked_ then
            charging = true
        end
    end
    out.chargeHeld = charging

    -- 触屏模式（移动端平台，或验证脚本 SetMobileMode(true)）：才显示并读取瞄准摇杆
    local touchMode = (not desktop)
        or (VirtualControls.IsMobileMode ~= nil and VirtualControls.IsMobileMode() == true)

    -- 蓄力时才显示瞄准摇杆（仅触屏模式；PC 键鼠用鼠标瞄准，不再在角落画一只不跟手的摇杆）
    if aimWheel_ and aimWheel_.setVisible then
        aimWheel_:setVisible(charging and touchMode)
    end

    -- 瞄准：触屏优先瞄准摇杆，PC 用鼠标指针（非蓄力时也实时更新，角色站立/蓄力时面朝鼠标方向）
    local aimX, aimY = nil, nil
    if touchMode and aimWheel_ then
        local ax, ay = aimWheel_:getMovement()
        if ax * ax + ay * ay > 0.04 then
            aimX, aimY = ax, ay
        end
    end
    if aimX == nil and desktop then
        local mp = input.mousePosition
        if mp ~= nil then
            local dx, dy = Input.AimFromScreen(view, px, py, mp.x, mp.y, Viewport.scale)
            if dx * dx + dy * dy > 0.04 then
                aimX, aimY = dx, dy
            end
        end
    end
    if aimX ~= nil then
        lastAimX_, lastAimY_ = aimX, aimY
    else
        aimX, aimY = lastAimX_, lastAimY_
    end
    out.aimX, out.aimY = aimX, aimY

    return out
end

---@param ctx NVGContextWrapper
---@param w integer
---@param h integer
function Input.Draw(ctx, w, h)
    VirtualControls.Draw(ctx, w, h)
end

return Input
