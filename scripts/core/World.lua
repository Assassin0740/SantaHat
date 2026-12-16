-- ============================================================================
-- World.lua — 场景、物理世界与关卡静态几何
-- 服务器与单机共用；客户端只取静态几何做渲染，不建物理。
-- ============================================================================

local Settings = require("config.Settings")

local World = {}

---@type Scene
World.scene = nil
---@type PhysicsWorld2D
World.physics = nil

-- 静态几何列表（客户端渲染也用它）
World.ground = nil
World.platforms = {}
World.walls = {}
World.bases = {}

-- 跳板：位置 + 运行时状态
World.jumpPads = {}

-- ----------------------------------------------------------------------------
-- 场景与物理世界
-- ----------------------------------------------------------------------------

--- 创建场景与 Box2D 物理世界
---@param withPhysics boolean 是否创建物理（服务器/单机 true，客户端 false）
function World.Create(withPhysics)
    -- 客户端也必须自建 Scene：它是 Scene Replication 的同步媒介，
    -- 由 PlayerSessions 在上报就绪前 assign 给服务器连接（connection.scene）。
    World.scene = Scene()
    World.scene:CreateComponent("Octree", LOCAL)

    if withPhysics then
        World.scene:CreateComponent("DebugRenderer", LOCAL)
        local pw = World.scene:CreateComponent("PhysicsWorld2D", LOCAL)
        pw.gravity = Vector2(0, -Settings.Physics.Gravity)
        pw.autoClearForces = true
        pw.continuousPhysics = true
        World.physics = pw
    end

    World.BuildLevel(withPhysics)
    return World.scene
end

-- ----------------------------------------------------------------------------
-- 静态碰撞体
-- ----------------------------------------------------------------------------

--- 建一个静态盒子碰撞体
---@param name string
---@param x number
---@param y number
---@param w number
---@param h number
---@param category integer
---@param maskBits? integer 参与碰撞的类别，默认与所有类别碰撞
---@return Node
local function CreateStaticBox(name, x, y, w, h, category, maskBits)
    local node = World.scene:CreateChild(name, LOCAL)
    node:SetPosition2D(x, y)

    local body = node:CreateComponent("RigidBody2D", LOCAL)
    body.bodyType = BT_STATIC

    local shape = node:CreateComponent("CollisionBox2D", LOCAL)
    shape:SetSize(w, h)
    shape.friction = Settings.Physics.GroundFriction
    shape.restitution = 0.0
    shape.categoryBits = category
    shape.maskBits = maskBits or 0xFFFF
    return node
end

--- 搭建关卡：地面、平台、墙、基地触发器、跳板
---@param withPhysics boolean
function World.BuildLevel(withPhysics)
    local G = Settings.Group
    local L = Settings.Level

    World.platforms = {}
    World.walls = {}
    World.bases = {}
    World.jumpPads = {}

    if withPhysics then
        -- 地面
        World.ground = CreateStaticBox("Ground", L.Ground.x, L.Ground.y,
            L.Ground.w, L.Ground.h, G.World)

        -- 中间平台
        for i, p in ipairs(L.Platforms) do
            local n = CreateStaticBox("Platform" .. i, p.x, p.y, p.w, p.h, G.World)
            table.insert(World.platforms, { data = p, node = n })
        end

        -- 基地两侧挡墙：只挡帽子（原工程排除玩家/雪球图层），玩家可自由穿行
        for i, w in ipairs(L.Walls) do
            local n = CreateStaticBox("Wall" .. i, w.x, w.y, w.w, w.h, G.HatGate, G.Hat)
            table.insert(World.walls, { data = w, node = n })
        end

        -- 地图左右边界墙：实心，挡玩家/雪球/帽子
        for i, w in ipairs(L.EdgeWalls or {}) do
            local n = CreateStaticBox("EdgeWall" .. i, w.x, w.y, w.w, w.h, G.World, 0xFFFF)
            table.insert(World.walls, { data = w, node = n })
        end

        -- 基地触发器：只和帽子、玩家身体碰撞（不挡人）
        for i, b in ipairs(L.Bases) do
            local cx = b.x + b.boxOffX
            local cy = b.y + b.boxOffY
            local node = World.scene:CreateChild("Base" .. b.camp, LOCAL)
            node:SetPosition2D(cx, cy)

            local body = node:CreateComponent("RigidBody2D", LOCAL)
            body.bodyType = BT_STATIC

            local shape = node:CreateComponent("CollisionBox2D", LOCAL)
            shape:SetSize(b.boxW, b.boxH)
            shape.trigger = true
            shape.categoryBits = G.BaseZone
            shape.maskBits = G.Hat + G.PlayerBlue + G.PlayerRed

            table.insert(World.bases, {
                camp = b.camp,
                data = b,
                node = node,
                cx = cx, cy = cy, w = b.boxW, h = b.boxH,
                minX = cx - b.boxW * 0.5, maxX = cx + b.boxW * 0.5,
                minY = cy - b.boxH * 0.5, maxY = cy + b.boxH * 0.5,
            })
        end
    else
        -- 客户端：只记录几何用于渲染
        World.ground = { data = L.Ground }
        for _, p in ipairs(L.Platforms) do
            table.insert(World.platforms, { data = p })
        end
        for _, w in ipairs(L.Walls) do
            table.insert(World.walls, { data = w })
        end
        for _, w in ipairs(L.EdgeWalls or {}) do
            table.insert(World.walls, { data = w })
        end
        for _, b in ipairs(L.Bases) do
            local cx = b.x + b.boxOffX
            local cy = b.y + b.boxOffY
            table.insert(World.bases, {
                camp = b.camp, data = b,
                cx = cx, cy = cy, w = b.boxW, h = b.boxH,
                minX = cx - b.boxW * 0.5, maxX = cx + b.boxW * 0.5,
                minY = cy - b.boxH * 0.5, maxY = cy + b.boxH * 0.5,
            })
        end
    end

    -- 跳板：贴在地面顶面上
    local groundTop = L.Ground.y + L.Ground.h * 0.5
    for i, x in ipairs(Settings.JumpPad.Xs) do
        table.insert(World.jumpPads, {
            x = x,
            y = groundTop,
            cooldown = 0.0,
            animT = -1.0,
        })
    end
end

-- ----------------------------------------------------------------------------
-- 查询辅助
-- ----------------------------------------------------------------------------

--- 点是否在某个基地触发器内
---@param x number
---@param y number
---@return integer camp 0 表示不在任何基地
function World.BaseCampAt(x, y)
    for _, b in ipairs(World.bases) do
        if x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY then
            return b.camp
        end
    end
    return 0
end

--- 取指定阵营的基地记录
---@param camp integer
---@return table|nil
function World.GetBase(camp)
    for _, b in ipairs(World.bases) do
        if b.camp == camp then return b end
    end
    return nil
end

--- 地面顶面高度
---@return number
function World.GroundTop()
    return Settings.Level.Ground.y + Settings.Level.Ground.h * 0.5
end

return World
