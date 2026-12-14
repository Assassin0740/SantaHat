-- ============================================================================
-- validate_net.lua — 临时联机验证入口：连上测试服后自动请求开局
-- 用 Client.onTick 钩子，不抢占 Client 自己的 Update 订阅
-- ============================================================================

local Client = require("network.Client")

local t_ = 0
local fired_ = false

function Start()
    graphics.windowTitle = "雪帽大作战（联机验证）"
    Client.Start()

    Client.onTick = function(dt)
        t_ = t_ + dt
        if not fired_ and t_ > 1.5 then
            fired_ = true
            Client.StartMatch("lazi")
            print("[validate_net] 已请求开局")
        end
    end
end

function Stop()
    Client.onTick = nil
    Client.Stop()
end
