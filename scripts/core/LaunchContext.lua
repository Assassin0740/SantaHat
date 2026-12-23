-- ============================================================================
-- LaunchContext.lua — 大厅（lobby_runtime）切到游戏脚本时传递本次进入来源
-- 大厅与游戏脚本分处不同运行实例、内存缓存互不共享，因此用与 Profile 相同的
-- 项目+用户隔离 File 存档传递一个极小的标记字符串：
--   "none"         普通进入（默认；直接 validate / 直连测试也是这个行为）
--   "public"       大厅「快速匹配」进入公共游戏服
--   "friend_server" 平台好友房「开始游戏」后全员进入专属游戏服（自动进服内准备房）
-- 读取即消费（立刻覆盖回 "none"），避免下次普通进游戏误入好友房。
-- 全部 pcall 兜底，读写失败静默退回 "none"。
-- ============================================================================

local LaunchContext = {}

local FILE_NAME = "snowhat_launch_flag.txt"

local VALID = {
    none = true,
    public = true,
    friend_server = true,
}

local function IsServer()
    return IsServerMode and IsServerMode() or false
end

---@param kind string "none"|"public"|"friend_server"
function LaunchContext.Set(kind)
    if IsServer() then return false end
    if not VALID[kind] then kind = "none" end
    local ok = pcall(function()
        local f = File(FILE_NAME, FILE_WRITE)
        if f == nil or not f:IsOpen() then return end
        f:WriteString(kind)
        f:Close()
    end)
    return ok and true or false
end

--- 读取并立刻清成 "none"（消费一次）
---@return string
function LaunchContext.Consume()
    if IsServer() then return "none" end
    local value = "none"
    pcall(function()
        if fileSystem == nil or not fileSystem:FileExists(FILE_NAME) then return end
        local f = File(FILE_NAME, FILE_READ)
        if f == nil or not f:IsOpen() then return end
        local text = f:ReadString()
        f:Close()
        if type(text) == "string" and VALID[text] then value = text end
    end)
    LaunchContext.Set("none")
    return value
end

return LaunchContext
