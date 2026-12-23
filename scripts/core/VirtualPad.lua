-- ============================================================================
-- VirtualPad.lua — 触摸虚拟摇杆 / 按钮（项目内实现）
-- 坐标统一为「基准像素」（与 Viewport / NanoVG 绘制坐标一致）：
--   * 触摸来自 input:GetTouch(i).position（物理像素）→ Viewport.ToLogical 转基准像素
--   * 控件 position 是相对锚点（alignment）的内侧偏移，锚点按基准像素视口计算
--   * 仅移动端模式（Android / iOS / HarmonyOS 或 SetMobileMode(true)）响应触摸与绘制
-- 轮询式：Input.Read 每帧调用 VirtualPad.Poll()，不订阅任何引擎事件。
-- ============================================================================

local Viewport = require("core.Viewport")

local VirtualPad = {}

local designW_ = 1920
local designH_ = 1080
local joysticks_ = {}
local buttons_ = {}
local prevTouches_ = {}     -- 上一帧的真实触摸集合 touchId -> true
local mobileOverride_ = nil -- nil = 按平台自动判定；true / false = 强制覆盖

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function currentScale()
    local s = tonumber(Viewport.scale) or 1
    if s ~= s or s <= 0 then s = 1 end
    return s
end

--- 控件中心（基准像素）：相对锚点叠加内侧偏移
---@return number, number
local function anchorCenter(pos, alignment)
    local px = (pos ~= nil and pos.x) or 0
    local py = (pos ~= nil and pos.y) or 0
    local ax = (alignment ~= nil and alignment[1]) or nil
    local ay = (alignment ~= nil and alignment[2]) or nil
    local cx, cy
    if ax == nil or ax == HA_LEFT then
        cx = px
    elseif ax == HA_RIGHT then
        cx = designW_ + px
    elseif ax == HA_CENTER then
        cx = designW_ * 0.5 + px
    else
        cx = px
    end
    if ay == nil or ay == VA_BOTTOM then
        cy = designH_ + py
    elseif ay == VA_TOP then
        cy = py
    elseif ay == VA_CENTER then
        cy = designH_ * 0.5 + py
    else
        cy = designH_ + py
    end
    return cx, cy
end

-- ----------------------------------------------------------------------------
-- 设计尺寸 / 平台模式
-- ----------------------------------------------------------------------------

--- 更新设计尺寸（基准像素视口）。只更新尺寸，不清空已创建的控件。
---@param w number|nil
---@param h number|nil
function VirtualPad.Initialize(w, h)
    local dw = tonumber(w)
    local dh = tonumber(h)
    if dw == nil or dw <= 0 then dw = 1920 end
    if dh == nil or dh <= 0 then dh = 1080 end
    designW_ = dw
    designH_ = dh
    return true
end

---@return number, number
function VirtualPad.GetDesignSize()
    return designW_, designH_
end

---@return number
function VirtualPad.GetScaleFactor()
    return currentScale()
end

--- 基准像素 → 物理像素
---@return number, number
function VirtualPad.DesignToScreen(x, y)
    local s = currentScale()
    return (x or 0) * s, (y or 0) * s
end

--- 物理像素 → 基准像素
---@return number, number
function VirtualPad.ScreenToDesign(x, y)
    return Viewport.ToLogical(x or 0, y or 0)
end

--- 设置移动端模式（验证脚本用）；传 nil 恢复按平台自动判定
---@param isMobile boolean|nil
function VirtualPad.SetMobileMode(isMobile)
    if isMobile == nil then
        mobileOverride_ = nil
    else
        mobileOverride_ = isMobile and true or false
    end
end

---@return boolean
function VirtualPad.IsMobileMode()
    if mobileOverride_ ~= nil then return mobileOverride_ end
    if GetPlatform ~= nil then
        local ok, p = pcall(GetPlatform)
        if ok then
            return p == "Android" or p == "iOS" or p == "HarmonyOS"
        end
    end
    return false
end

-- ----------------------------------------------------------------------------
-- 摇杆
-- ----------------------------------------------------------------------------

---@param cfg table
---@return table
function VirtualPad.CreateJoystick(cfg)
    cfg = cfg or {}
    local j = {}
    j.position = cfg.position or Vector2(150, -150)
    j.alignment = cfg.alignment or { HA_LEFT, VA_BOTTOM }
    j.baseRadius = tonumber(cfg.baseRadius) or 80
    j.knobRadius = tonumber(cfg.knobRadius) or 30
    j.moveRadius = tonumber(cfg.moveRadius) or 50
    if j.moveRadius <= 0 then j.moveRadius = 50 end
    j.deadZone = tonumber(cfg.deadZone) or 0.15
    j.pressRegionRadius = tonumber(cfg.pressRegionRadius) or 150
    j.visible = cfg.visible ~= false
    j.touchId = nil
    j.active = false
    j.x, j.y, j.magnitude, j.angle = 0, 0, 0, 0

    local cx, cy = anchorCenter(j.position, j.alignment)
    j.pressStartX, j.pressStartY = cx, cy
    j.knobX, j.knobY = cx, cy

    --- 设置显示/隐藏；隐藏时释放按住的触摸
    ---@param v boolean
    function j:setVisible(v)
        self.visible = v and true or false
        if not self.visible and self.touchId ~= nil then
            self:handleTouchEnd(self.touchId)
        end
    end

    ---@return boolean
    function j:isVisible()
        return self.visible ~= false
    end

    ---@return number, number
    function j:getCenter()
        return anchorCenter(self.position, self.alignment)
    end

    --- 已应用死区的输入值（-1..1）
    ---@return number, number
    function j:getInput()
        local dz = self.deadZone or 0.1
        local x = math.abs(self.x) > dz and self.x or 0
        local y = math.abs(self.y) > dz and self.y or 0
        return x, y
    end

    --- 移动向量（默认 invertY：向上推 y 为正）
    ---@param invertY boolean|nil
    ---@return number, number
    function j:getMovement(invertY)
        local x, y = self:getInput()
        if invertY == nil or invertY then
            y = -y
        end
        return x, y
    end

    --- 根据摇杆头相对按压点偏移更新方向 / 力度
    function j:updateDirection()
        local dx = self.knobX - self.pressStartX
        local dy = self.knobY - self.pressStartY
        local len = math.sqrt(dx * dx + dy * dy)
        local mag = clamp(len / self.moveRadius, 0, 1)
        if mag < self.deadZone then
            self.x, self.y, self.magnitude = 0, 0, 0
        else
            local adjusted = (mag - self.deadZone) / (1 - self.deadZone)
            local nx, ny = 0, 0
            if len > 0 then
                nx, ny = dx / len, dy / len
            end
            self.x = nx * adjusted
            self.y = ny * adjusted
            self.magnitude = adjusted
        end
        if len > 0 then
            self.angle = math.atan2(dy, dx)
        end
    end

    --- 触摸开始（screenX / screenY 为物理像素）
    ---@param touchId number
    ---@param screenX number
    ---@param screenY number
    ---@return boolean
    function j:handleTouchBegin(touchId, screenX, screenY)
        if not self:isVisible() then return false end
        local lx, ly = Viewport.ToLogical(screenX, screenY)
        local cx, cy = anchorCenter(self.position, self.alignment)
        local dx, dy = lx - cx, ly - cy
        if math.sqrt(dx * dx + dy * dy) > self.pressRegionRadius then
            return false
        end
        self.touchId = touchId
        self.active = true
        self.pressStartX = lx
        self.pressStartY = ly
        self.knobX = lx
        self.knobY = ly
        self.x, self.y, self.magnitude = 0, 0, 0
        return true
    end

    --- 触摸移动（screenX / screenY 为物理像素）
    ---@param touchId number
    ---@param screenX number
    ---@param screenY number
    ---@return boolean
    function j:handleTouchMove(touchId, screenX, screenY)
        if self.touchId ~= touchId then return false end
        local lx, ly = Viewport.ToLogical(screenX, screenY)
        local dx = lx - self.pressStartX
        local dy = ly - self.pressStartY
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist > self.moveRadius then
            local s = self.moveRadius / dist
            dx, dy = dx * s, dy * s
        end
        self.knobX = self.pressStartX + dx
        self.knobY = self.pressStartY + dy
        self:updateDirection()
        return true
    end

    --- 触摸结束
    ---@param touchId number
    ---@return boolean
    function j:handleTouchEnd(touchId)
        if self.touchId ~= touchId then return false end
        self.touchId = nil
        self.active = false
        self.x, self.y, self.magnitude = 0, 0, 0
        local cx, cy = anchorCenter(self.position, self.alignment)
        self.pressStartX, self.pressStartY = cx, cy
        self.knobX, self.knobY = cx, cy
        return true
    end

    joysticks_[#joysticks_ + 1] = j
    return j
end

-- ----------------------------------------------------------------------------
-- 按钮
-- ----------------------------------------------------------------------------

---@param cfg table
---@return table
function VirtualPad.CreateButton(cfg)
    cfg = cfg or {}
    local b = {}
    b.position = cfg.position or Vector2(-80, -80)
    b.alignment = cfg.alignment or { HA_RIGHT, VA_BOTTOM }
    b.radius = tonumber(cfg.radius) or 44
    b.label = cfg.label or ""
    b.color = cfg.color or { 255, 255, 255 }
    b.pressedColor = cfg.pressedColor or { 255, 217, 77 }
    b.visible = cfg.visible ~= false
    b.touchId = nil
    b.isPressed = false
    b.isTouchPressed = false

    --- 设置显示/隐藏；隐藏时释放按住的触摸
    ---@param v boolean
    function b:setVisible(v)
        self.visible = v and true or false
        if not self.visible and self.touchId ~= nil then
            self:handleTouchEnd(self.touchId)
        end
    end

    ---@return boolean
    function b:isVisible()
        return self.visible ~= false
    end

    ---@return number, number
    function b:getCenter()
        return anchorCenter(self.position, self.alignment)
    end

    --- 触摸开始（screenX / screenY 为物理像素）
    ---@param touchId number
    ---@param screenX number
    ---@param screenY number
    ---@return boolean
    function b:handleTouchBegin(touchId, screenX, screenY)
        if not self:isVisible() then return false end
        local lx, ly = Viewport.ToLogical(screenX, screenY)
        local cx, cy = anchorCenter(self.position, self.alignment)
        local dx, dy = lx - cx, ly - cy
        if math.sqrt(dx * dx + dy * dy) > self.radius * 1.2 then
            return false
        end
        self.touchId = touchId
        self.isPressed = true
        self.isTouchPressed = true
        return true
    end

    --- 触摸移动：按钮不跟随手指，只校验归属
    ---@param touchId number
    ---@return boolean
    function b:handleTouchMove(touchId)
        if self.touchId ~= touchId then return false end
        return true
    end

    --- 触摸结束
    ---@param touchId number
    ---@return boolean
    function b:handleTouchEnd(touchId)
        if self.touchId ~= touchId then return false end
        self.touchId = nil
        self.isPressed = false
        self.isTouchPressed = false
        return true
    end

    buttons_[#buttons_ + 1] = b
    return b
end

-- ----------------------------------------------------------------------------
-- 触摸轮询
-- ----------------------------------------------------------------------------

--- 收集本帧真实触摸：touchId -> { x = 物理像素 x, y = 物理像素 y }
local function collectTouches()
    local out = {}
    if input == nil then return out end
    local count = 0
    local okN, n = pcall(function() return input:GetNumTouches() end)
    if okN and type(n) == "number" then
        count = n
    else
        count = tonumber(input.numTouches) or 0
    end
    if count <= 0 then return out end
    for i = 0, count - 1 do
        local okT, t = pcall(function() return input:GetTouch(i) end)
        if okT and t ~= nil and t.position ~= nil then
            local id = t.touchID
            if id == nil then id = i end
            out[id] = { x = t.position.x, y = t.position.y }
        end
    end
    return out
end

--- 每帧轮询触摸（Input.Read 开头调用；Input.override 生效时不调用）
function VirtualPad.Poll()
    local active = collectTouches()
    local mobile = VirtualPad.IsMobileMode()

    -- 1) 释放：控件不可见，或真实触摸已经结束（仅处理真实触摸，手动注入的触摸由调用方自行结束）
    for i = 1, #joysticks_ do
        local j = joysticks_[i]
        if j.touchId ~= nil then
            if not mobile or not j:isVisible() then
                j:handleTouchEnd(j.touchId)
            elseif prevTouches_[j.touchId] and active[j.touchId] == nil then
                j:handleTouchEnd(j.touchId)
            end
        end
    end
    for i = 1, #buttons_ do
        local b = buttons_[i]
        if b.touchId ~= nil then
            if not mobile or not b:isVisible() then
                b:handleTouchEnd(b.touchId)
            elseif prevTouches_[b.touchId] and active[b.touchId] == nil then
                b:handleTouchEnd(b.touchId)
            end
        end
    end

    if mobile then
        -- 2) 更新仍在持续的真实触摸
        for i = 1, #joysticks_ do
            local j = joysticks_[i]
            local id = j.touchId
            if id ~= nil and prevTouches_[id] and active[id] ~= nil then
                j:handleTouchMove(id, active[id].x, active[id].y)
            end
        end
        for i = 1, #buttons_ do
            local b = buttons_[i]
            local id = b.touchId
            if id ~= nil and prevTouches_[id] and active[id] ~= nil then
                b:handleTouchMove(id)
            end
        end

        -- 3) 新触摸分配：按钮优先（命中区域精确），其次摇杆
        for id, t in pairs(active) do
            if not prevTouches_[id] then
                local claimed = false
                for i = 1, #buttons_ do
                    local b = buttons_[i]
                    if b.touchId == nil and b:isVisible() then
                        if b:handleTouchBegin(id, t.x, t.y) then
                            claimed = true
                            break
                        end
                    end
                end
                if not claimed then
                    for i = 1, #joysticks_ do
                        local j = joysticks_[i]
                        if j.touchId == nil and j:isVisible() then
                            if j:handleTouchBegin(id, t.x, t.y) then
                                claimed = true
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    prevTouches_ = {}
    for id in pairs(active) do
        prevTouches_[id] = true
    end
end

-- ----------------------------------------------------------------------------
-- 绘制（基准像素 + NanoVG 全局函数）
-- ----------------------------------------------------------------------------

local function drawJoystick(ctx, j)
    if not j:isVisible() then return end
    local active = j.active == true and j.touchId ~= nil
    local opacity = active and 0.85 or 0.5
    local alpha = math.floor(opacity * 255)

    local baseX, baseY = anchorCenter(j.position, j.alignment)
    if active then
        baseX, baseY = j.pressStartX, j.pressStartY
    end
    local baseRadius = j.baseRadius
    local knobRadius = j.knobRadius

    -- 底盘
    nvgBeginPath(ctx)
    nvgCircle(ctx, baseX, baseY, baseRadius)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, math.floor(alpha * 0.3)))
    nvgFill(ctx)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, math.floor(alpha * 0.15)))
    nvgStrokeWidth(ctx, 2)
    nvgStroke(ctx)

    -- 内圈
    nvgBeginPath(ctx)
    nvgCircle(ctx, baseX, baseY, baseRadius * 0.5)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, math.floor(alpha * 0.2)))
    nvgStrokeWidth(ctx, 1)
    nvgStroke(ctx)

    -- 摇杆头
    local knobX, knobY = baseX, baseY
    if active then
        knobX, knobY = j.knobX, j.knobY
    end
    local knobAlpha = math.floor(alpha * 0.6)
    nvgBeginPath(ctx)
    nvgCircle(ctx, knobX, knobY, knobRadius)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, knobAlpha))
    nvgFill(ctx)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, math.floor(alpha * 0.4)))
    nvgStrokeWidth(ctx, 1.5)
    nvgStroke(ctx)
end

local function drawButton(ctx, b)
    if not b:isVisible() then return end
    local pressed = b.isPressed == true
    local opacity = pressed and 0.9 or 0.55
    local alpha = math.floor(opacity * 255)
    local cx, cy = anchorCenter(b.position, b.alignment)
    local radius = b.radius * (pressed and 0.92 or 1.0)

    local col = pressed and b.pressedColor or b.color
    local r = (col ~= nil and col[1]) or 255
    local g = (col ~= nil and col[2]) or 255
    local bl = (col ~= nil and col[3]) or 255

    nvgBeginPath(ctx)
    nvgCircle(ctx, cx, cy, radius)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, math.floor(alpha * 0.4)))
    nvgFill(ctx)
    nvgStrokeColor(ctx, nvgRGBA(r, g, bl, alpha))
    nvgStrokeWidth(ctx, 2)
    nvgStroke(ctx)

    if type(b.label) == "string" and b.label ~= "" then
        nvgFontFace(ctx, "sans")
        nvgFontSize(ctx, radius * 0.55)
        nvgTextAlign(ctx, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, nvgRGBA(r, g, bl, alpha))
        nvgText(ctx, cx, cy, b.label, nil)
    end
end

---@param ctx NVGContextWrapper
---@param w integer|nil
---@param h integer|nil
function VirtualPad.Draw(ctx, w, h)
    if ctx == nil then return end
    if not VirtualPad.IsMobileMode() then return end
    for i = 1, #joysticks_ do
        drawJoystick(ctx, joysticks_[i])
    end
    for i = 1, #buttons_ do
        drawButton(ctx, buttons_[i])
    end
end

--- 清空全部控件与触摸状态
function VirtualPad.Shutdown()
    joysticks_ = {}
    buttons_ = {}
    prevTouches_ = {}
end

return VirtualPad
