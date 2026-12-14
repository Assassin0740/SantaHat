-- ============================================================================
-- main.lua — 入口：只做运行模式分流
-- 服务器（UrhoXServer）/ 联网客户端 / 单机 三条路径。
-- ============================================================================

---@type table
local Module = nil

function Start()
    graphics.windowTitle = "雪帽大作战"

    if IsServerMode() then
        print("[main] SERVER mode")
        Module = require("network.Server")
    elseif IsNetworkMode() then
        print("[main] CLIENT mode")
        Module = require("network.Client")
    else
        print("[main] 单机模式")
        Module = require("network.Standalone")
    end

    Module.Start()
end

function Stop()
    if Module and Module.Stop then
        Module.Stop()
    end
end
