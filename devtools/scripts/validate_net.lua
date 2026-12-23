-- 自动化验证入口：联机客户端自动请求开局，检查服务器权威对局同步与渲染。

local Client = require("network.Client")

Client.Start()

local t = 0
local started = false

Client.onTick = function(dt)
    t = t + dt
    if not started and t > 1.2 then
        started = true
        -- 立即开局（跳过 30 秒匹配队列；队列流程由 validate_net_match.lua 单独验证）
        Client.StartMatch("lazi", true)
        print("[validate_net] 已请求开局")
    end
end

print("[validate_net] 入口已加载")
