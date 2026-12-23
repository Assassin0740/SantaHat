-- ============================================================================
-- main.lua — 入口：只做运行模式分流
-- 服务器（UrhoXServer）/ 联网客户端 / 单机 三条路径。
-- ============================================================================

---@type table
local Module = nil

-- 广告模块（scripts/ads/Ads.lua）：仅客户端/单机初始化；模块缺失或初始化失败都不影响启动
local adsOk, AdsModule = pcall(function() return require("ads.Ads") end)

function Start()
    graphics.windowTitle = "圣诞帽大作战"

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

    if not IsServerMode() and adsOk and type(AdsModule) == "table" and type(AdsModule.Init) == "function" then
        pcall(AdsModule.Init)
    end

    Module.Start()
end

function Stop()
    if Module and Module.Stop then
        Module.Stop()
    end
end
