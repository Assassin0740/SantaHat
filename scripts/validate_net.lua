-- ============================================================================
-- validate_net.lua — 临时联机验证入口（仅用于 preview validate --network，验证后删除）
-- 走联网客户端路径，连上服务器 3 秒后自动发「开始对局」，验收服务器权威对局的同步。
-- 注意：不能在这里 SubscribeToEvent("Update")，全局 Update 只保留一个处理器，
-- 会把 network/Client 自己的 Update 顶掉；改用 Client.onTick 钩子。
-- ============================================================================

local Client = require("network.Client")
local View = require("game.View")

local elapsed_ = 0
local sent_ = false
local dumped_ = false

local function DumpScene(tag)
    if View.scene == nil then
        print("[validate_net] " .. tag .. " View.scene = nil")
        return
    end
    local names = {}
    local children = View.scene:GetChildren(false)
    for i = 1, #children do
        names[#names + 1] = tostring(children[i].name)
    end
    print(string.format("[validate_net] %s children(%d): %s", tag, #children, table.concat(names, ", ")))
end

function Start()
    graphics.windowTitle = "雪帽大作战 · net-validate"
    Client.Start()

    Client.onTick = function(dt)
        elapsed_ = elapsed_ + dt

        if not sent_ and elapsed_ > 3.0 then
            sent_ = true
            DumpScene("before-start")
            Client.StartMatch("lazi")
        end

        if not dumped_ and elapsed_ > 7.0 then
            dumped_ = true
            DumpScene("after-start")
        end
    end
end

function Stop()
    Client.Stop()
end
