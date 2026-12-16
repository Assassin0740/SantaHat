-- ============================================================================
-- Matchmaking.lua — 联机匹配队列（纯逻辑，不依赖引擎，可离线验证）
-- 规则：第一名真人请求开始匹配即开始计时（默认 30 秒）；期间其他真人可加入并
-- 各自提交角色；满 6 名真人立即开局，或计时到 0 自动用 AI 补满空位并开局。
-- 所有请求者都取消时队列关闭。由 Server 驱动，Client 只展示状态。
-- ============================================================================

local Settings = require("config.Settings")

local Matchmaking = {}
Matchmaking.__index = Matchmaking

---@param opts? table { timeout?, maxHumans?, humans? }
---@return table
function Matchmaking.New(opts)
    opts = opts or {}
    local self = setmetatable({}, Matchmaking)
    self.timeout = tonumber(opts.timeout) or Settings.Matchmaking.Timeout
    self.maxHumans = tonumber(opts.maxHumans) or Settings.Network.MaxPlayers
    self.active = false
    self.timer = 0
    self.order = {}
    self.requested = {}
    self.onlineHumans = tonumber(opts.humans) or 0
    return self
end

--- 玩家请求加入匹配（同一玩家重复请求只更新角色，不重置计时）
---@param playerId any
---@param charId? string
---@return table status
function Matchmaking:Request(playerId, charId)
    if playerId == nil then return self:Status() end
    if self.requested[playerId] == nil then
        self.order[#self.order + 1] = playerId
    end
    self.requested[playerId] = charId or "lazi"
    if not self.active then
        self.active = true
        self.timer = self.timeout
    end
    return self:Status()
end

--- 取消某个玩家的匹配请求；返回 true 表示队列已无请求者并关闭
---@param playerId any
---@return boolean cancelled
---@return string reason "cancelled"|"waiting"|"inactive"
function Matchmaking:Cancel(playerId)
    if self.requested[playerId] == nil then
        return false, self.active and "waiting" or "inactive"
    end
    self.requested[playerId] = nil
    for i = #self.order, 1, -1 do
        if self.order[i] == playerId then table.remove(self.order, i) end
    end
    if #self.order == 0 then
        self.active = false
        self.timer = 0
        return true, "cancelled"
    end
    return false, "waiting"
end

--- 更新在线真人数（Server 每帧传入在线人数）
---@param n integer
function Matchmaking:SetOnlineHumans(n)
    self.onlineHumans = math.max(0, math.floor(tonumber(n) or 0))
end

---@return boolean
function Matchmaking:IsActive() return self.active end

--- 某个玩家当前是否在匹配队列中
---@param playerId any
---@return boolean
function Matchmaking:IsRequested(playerId)
    return playerId ~= nil and self.requested[playerId] ~= nil
end

---@return number
function Matchmaking:GetTimeout() return self.timeout end

---@return number
function Matchmaking:GetWaitLeft()
    if self.timer < 0 then return 0 end
    return self.timer
end

---@return integer
function Matchmaking:RequestedCount() return #self.order end

---@return integer
function Matchmaking:GetOnlineHumans() return self.onlineHumans end

---@return table
function Matchmaking:Status()
    return {
        active = self.active,
        waitLeft = self:GetWaitLeft(),
        requested = #self.order,
        humans = self.onlineHumans,
        timeout = self.timeout,
        maxHumans = self.maxHumans,
    }
end

--- 推进计时；返回 nil 等待中 | "timeout"（超时 AI 补位）| "full"（真人已满）
--- 满员判定：请求人数达到 6 人，或在线真人数 ≥ 2 且所有在线真人都已入队
--- （此时已不可能再等到更多真人，立即开局，空位 AI 补满）。
---@param dt number
---@return string|nil
function Matchmaking:Update(dt)
    if not self.active then return nil end
    local n = #self.order
    if n >= self.maxHumans then return "full" end
    if self.onlineHumans >= 2 and n >= self.onlineHumans then return "full" end
    self.timer = self.timer - (tonumber(dt) or 0)
    if self.timer <= 0 then
        self.timer = 0
        return "timeout"
    end
    return nil
end

--- 返回 玩家id -> 角色id 的副本（开局分配用）
---@return table
function Matchmaking:GetRequestedChars()
    local copy = {}
    for k, v in pairs(self.requested) do copy[k] = v end
    return copy
end

--- 清空队列（开局/重置后调用）
function Matchmaking:Reset()
    self.active = false
    self.timer = 0
    self.order = {}
    self.requested = {}
end

return Matchmaking
