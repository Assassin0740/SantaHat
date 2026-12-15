-- ============================================================================
-- Settings.lua — 全局数值表与关卡几何
-- 移植自 Unity 工程的 Assets/Scripts/Game/GameBalance.cs、CharacterTable.cs
-- 以及 GameScene.unity 的实际世界坐标（由场景文件解析得出）。
-- ============================================================================

local Settings = {}

-- ----------------------------------------------------------------------------
-- 对局（对应 GameBalance「对局」段）
-- ----------------------------------------------------------------------------
Settings.Match = {
    Duration = 90.0,            -- 单局时长（秒）
    CountdownTime = 3.0,        -- 开局 3-2-1
    StartHatsPerBase = 6,       -- 双方初始帽子
    MaxNeutralHats = 4,         -- 场上中立帽上限
    NeutralSpawnInterval = 8.0, -- 中立帽刷新间隔
    EmptyBaseGrace = 6.0,       -- 开局保护：前 6 秒不判「清空」
    SuddenDeathTime = 20.0,     -- 加时时长
}

-- ----------------------------------------------------------------------------
-- 搬运 / 减速（对应 GameBalance「搬运 / 减速」段）
-- ----------------------------------------------------------------------------
Settings.Carry = {
    BaseMoveSpeed = 5.0,
    SpeedReducePerHat = 0.6,    -- 每顶 -0.6 → -12%
    MinMoveSpeed = 2.0,         -- 40% 上限
    CarrySoftLimit = 5,         -- 单趟软上限
    StackOffsetY = 0.3,         -- 背在身上的帽子堆叠间距
    PickUpRadius = 1.5,         -- 范围拾取半径
    PickUpInterval = 0.1,       -- 拾取检测间隔
}

-- ----------------------------------------------------------------------------
-- 雪球（对应 GameBalance「雪球」段）
-- ----------------------------------------------------------------------------
Settings.Snowball = {
    MinChargeTime = 0.25,
    MaxChargeTime = 1.5,
    ChargeMovePenalty = 0.45,   -- 蓄力时移速 -45%
    ThrowCooldown = 0.4,        -- 投掷硬直
    BaseThrowSpeed = 10.0,
    MaxThrowSpeed = 20.0,
    GravityScale = 1.5,
    MinScale = 0.55,
    MaxScale = 1.45,
    AutoDestroyTime = 5.0,
    RotateSpeed = 220.0,        -- 度/秒
}

-- ----------------------------------------------------------------------------
-- 命中（对应 GameBalance「命中」段）
-- ----------------------------------------------------------------------------
Settings.Hit = {
    MinStun = 0.5,
    MaxStun = 1.6,
    RepickupLock = 1.2,         -- 掉落后 1.2s 内原主捡不回来
    ShakeAmplitude = 0.22,
    ShakeDuration = 0.18,
    HitStopDuration = 0.06,
    -- 以下为移植时补的打击感参数
    Knockback = 5.5,            -- 被砸中的水平击退速度
    KnockbackUp = 3.2,          -- 击退附带的上抛，让受击有"被打飞"的弧线
    InvulnerableTime = 1.2,     -- 受击后的无敌时间，防止被连环砸到起不来
}

-- ----------------------------------------------------------------------------
-- 跳板（对应 GameBalance「跳板」段）
-- ----------------------------------------------------------------------------
Settings.JumpPad = {
    LaunchHeight = 4.8,         -- 弹起高度，远高于普通跳
    Cooldown = 0.45,
    DetectSize = { x = 1.3, y = 0.6 },
    DetectOffset = { x = 0.0, y = 0.35 },
    Xs = { -2.0, 2.0 },          -- 中央空档内左右对称
}

-- ----------------------------------------------------------------------------
-- 物理
-- ----------------------------------------------------------------------------
Settings.Physics = {
    Gravity = 9.81,             -- 世界重力（Box2D）
    PlayerGravityScale = 3.0,   -- 原工程 Player.Awake 里 rb.gravityScale = 3
    PlayerMass = 5.0,           -- 原场景 Rigidbody2D m_Mass = 5
    PlayerJumpSpeed = 13.6,     -- jumpForce=68 冲量 / mass=5 → Δv = 13.6
    GroundFriction = 0.3,

    -- 手感（原工程是瞬时设速度，这里补上过渡，避免操作发"硬"）
    GroundAccel = 62.0,         -- 地面加速度：约 0.08s 到满速
    GroundDecel = 78.0,         -- 松手后的减速：约 0.06s 停住，不打滑
    TurnBoost = 1.7,            -- 反向时加速度倍率，转向更跟手
    AirAccel = 24.0,            -- 空中加速度：明显弱于地面，起跳后不能随意变向
    JumpBuffer = 0.12,          -- 跳跃缓冲：落地前这么久内按的跳，落地瞬间自动起跳
    JumpCutFactor = 0.45,       -- 可变跳高：上升途中松开跳跃键，竖直速度乘这个系数
    StunDecel = 14.0,           -- 眩晕时的水平减速：很慢，让击退能滑出一段距离
}

-- 玩家碰撞体：原场景 CapsuleCollider2D size/offset（世界单位）
Settings.PlayerBody = {
    Width = 0.82295704,
    Height = 1.1775337,
    OffsetX = 0.016621113,
    OffsetY = -0.13850588,
}

-- 雪球碰撞体：原预制体 CircleCollider2D 半径
Settings.SnowballBody = {
    Radius = 0.41666666,
}

-- 帽子：贴图 32x32 / PPU 38 = 0.842，场景实例缩放 1.3465 → 约 1.134
Settings.HatBody = {
    Size = 1.134,
    ColliderHalf = 0.42,
}

-- ----------------------------------------------------------------------------
-- 阵营
-- ----------------------------------------------------------------------------
Settings.Camp = {
    Blue = 1,
    Red = 2,
    Middle = 3,                 -- 中立帽
}

Settings.CampName = {
    [1] = "蓝方",
    [2] = "红方",
    [3] = "中立",
}

Settings.TeamSize = 3           -- 3v3

-- ----------------------------------------------------------------------------
-- 角色表（对应 CharacterTable.cs）
-- ----------------------------------------------------------------------------
Settings.Characters = {
    { id = "lazi",   displayName = "辣椒", role = "均衡",
      moveMultiplier = 1.00, chargeMultiplier = 1.00, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false },
    { id = "leizi",  displayName = "雷子", role = "重炮",
      moveMultiplier = 0.92, chargeMultiplier = 1.25, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false },
    { id = "qiezi",  displayName = "茄子", role = "游击",
      moveMultiplier = 1.12, chargeMultiplier = 1.15, stunTakenMultiplier = 0.85,
      carryResist = 0.0, extraJumps = 1, dropOnlyTopOnHit = false },
    { id = "taozi",  displayName = "桃子", role = "搬运",
      moveMultiplier = 1.00, chargeMultiplier = 0.85, stunTakenMultiplier = 1.00,
      carryResist = 0.5, extraJumps = 0, dropOnlyTopOnHit = true },
}

Settings.CharacterOrder = { "lazi", "leizi", "qiezi", "taozi" }

---@param id string
---@return table
function Settings.GetCharacter(id)
    for _, c in ipairs(Settings.Characters) do
        if c.id == id then return c end
    end
    return Settings.Characters[1]
end

-- ----------------------------------------------------------------------------
-- 关卡几何（世界坐标，直接来自 GameScene.unity 的解析结果）
-- 坐标系与 Unity 一致：X 向右，Y 向上，单位为世界单位。
-- ----------------------------------------------------------------------------
Settings.Level = {
    -- 地面：宽 42.83，高 0.667，中心 (0, -2.72)
    Ground = { x = 0.0, y = -2.72, w = 42.833332, h = 0.6666667 },

    -- 中间两块平台：碰撞盒世界尺寸 2.45 x 0.636，中心比节点高 0.324
    Platforms = {
        { x = -4.400, y = 0.074, w = 2.450, h = 0.636, spriteY = -0.250, spriteW = 2.450, spriteH = 1.283 },
        { x =  4.400, y = 0.074, w = 2.450, h = 0.634, spriteY = -0.250, spriteW = 2.450, spriteH = 1.283 },
    },

    -- 基地：贴图 5.0 x 2.583；触发器盒按原场景 BoxCollider2D 的 size/offset 折算
    Bases = {
        { camp = 1, x = -18.622, y = -1.216, spriteW = 5.0, spriteH = 2.583,
          boxW = 4.750061, boxH = 7.07984, boxOffX = -0.34007645, boxOffY = 2.2482536 },
        { camp = 2, x =  18.300, y = -1.220, spriteW = 5.0, spriteH = 2.583,
          boxW = 4.824766, boxH = 7.336725, boxOffX = 0.22292995, boxOffY = 2.3766966 },
    },

    -- 基地两侧的挡墙（世界尺寸 = 1x1 碰撞盒 x 节点缩放）。
    -- 原工程里这 4 面墙的 ExcludeLayers = 7168（bluePlayer/redPlayer/snowBallLayer），
    -- 只挡帽子不挡人——见 Group.HatGate；玩家能穿过，帽子会被关在基地里。
    Walls = {
        { x = -21.462, y = 1.046, w = 0.639, h = 7.081 },
        { x = -15.852, y = 1.046, w = 0.639, h = 7.081 },
        { x =  15.480, y = 1.161, w = 0.639, h = 7.311 },
        { x =  21.090, y = 1.161, w = 0.639, h = 7.311 },
    },

    -- 地图左右边界墙：原场景 CamaraSquare 下的 Square / Square (1)（layer Default，1x7.992）
    -- 这才是挡玩家的墙，位置正好与相机边界重合（内侧面 -21.44 / 21.37）
    EdgeWalls = {
        { x = -21.940, y = 0.578, w = 1.0, h = 7.992 },
        { x =  21.870, y = 0.578, w = 1.0, h = 7.992 },
    },

    -- 相机左右边界（MainCamera 的 leftBoundary / rightBoundary）
    -- 相机可视半宽 = orthoSize * 宽高比，运行时按实际分辨率算
    CameraBounds = { leftEdge = -21.44, rightEdge = 21.37 },

    -- 出生点：原场景 Player / Enemy 的位置
    Spawns = {
        [1] = { x = -16.170, y = -1.650 },
        [2] = { x =  13.550, y = -1.650 },
    },

    -- 3v3 出生点：在各自基地触发器内横向错开
    TeamSpawns = {
        [1] = { { x = -19.6, y = -1.65 }, { x = -18.4, y = -1.65 }, { x = -17.2, y = -1.65 } },
        [2] = { { x =  17.0, y = -1.65 }, { x =  18.2, y = -1.65 }, { x =  19.4, y = -1.65 } },
    },

    -- 中立帽刷新点（HatProducter 下三个 RectTransform 的世界坐标）
    NeutralSpawns = {
        { x = -4.33, y = 1.78 },
        { x =  0.06, y = -1.73 },
        { x =  4.42, y = 1.78 },
    },

    -- 相机：原场景 Main Camera 的正交尺寸与固定高度
    -- 高度 8.0 = orthoSize 4.0 x 2；固定 Y = 0.3（MainCamera.cameraFixedY）
    Camera = { y = 0.3, orthoSize = 4.0, followSpeed = 5.0 },

    -- 天空背景：BackGroundBack.png 挂在场景里名为 "BackGround" 的节点上（静态，无视差）
    -- 贴图世界尺寸 = 1024/12 x 228/12；节点世界位置 = localPosition + 父节点偏移 (4.4, -0.25)
    -- 新版冬夜背景（素材来自 Unity Asset Store 免费包 Free 4k Parallax Vector Backgrounds / Winter，
    -- 重新配色拼接成 3840x2160 的整张图）：屏幕可见约 86% 画面高度，带轻微视差（0.06）。
    Backdrop = { x = 0.0, y = 0.01, w = 16.4, h = 9.225, parallax = 0.06 },
}

-- 投掷点：ThrowPoint 相对角色的本地偏移（原场景 (-0.48, 0.08)）
Settings.ThrowPoint = { x = -0.48, y = 0.08 }

-- 帽堆可视化（对应 GameBalance「帽子堆可视化」段 + BaseHatPile.cs）
Settings.Pile = {
    StepY = 0.32,
    ColumnCapacity = 14,
    ColumnSpacing = 0.95,
    MoveSpeed = 14.0,
    BottomOffset = 0.55,   -- 第一顶帽子中心离基地底边的高度（约半个帽子高）
    WallInset = 0.9,       -- 帽堆离后墙的距离
    RefreshInterval = 0.12,
}

-- ----------------------------------------------------------------------------
-- 贴图（assets/ 下的相对路径）
-- ----------------------------------------------------------------------------
Settings.Textures = {
    Background = "image/game/Background.png",
    BackGroundBack = "image/game/BackGroundBack.png",
    BackdropWinter = "image/game/BackdropWinter.png",
    BlueBase = "image/game/BlueBase.png",
    RedBase = "image/game/RedBase.png",
    Hat = "image/game/Hat.png",
    SnowBall = "image/game/SnowBall.png",
    Snow = "image/game/Snow.png",
    Left = "image/game/Left.png",
    Down = "image/game/Down.png",
}

-- 角色图集：1472x32，46 帧，每帧 32x32，横排。
-- PPU 22.5 → 单帧世界尺寸 1.4222：像素摄像机 360p（45 px/世界单位）下每帧正好 64 像素 = 2 倍整数放大，
-- 540p（67.5 px/世界单位）下 96 像素 = 3 倍，像素块大小均匀不发虚。
Settings.CharacterSheet = {
    FrameSize = 32,
    FrameCount = 46,
    Ppu = 22.5,
    WorldSize = 32 / 22.5,
    Path = function(id) return "image/character/" .. id:gsub("^%l", string.upper) .. ".png" end,
}

-- 动画帧区间（由 Unity 的 .anim 文件 fileID 反查 sprite 名得到，四个角色布局一致）
-- Qiezi 的 Set 在原工程里就是 6 帧重复引用，这里按原样保留
Settings.Animations = {
    Idle   = { 0, 1 },
    Run    = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 },
    Attack = { 13, 14, 15, 16, 17, 18 },
    Dash   = { 19, 20, 21 },
    Set    = { 22, 23, 24 },
    RunAndAttack = { 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35 },
    Jump   = { 36, 37, 38 },
    Fall   = { 39, 40, 41 },
    Luodi  = { 42, 43, 44, 45 },
}

-- Qiezi 的 Set 动画在原工程 .anim 里引用了 6 帧（重复帧），单独覆盖
Settings.AnimationOverrides = {
    qiezi = { Set = { 22, 23, 23, 23, 23, 22 } },
}

-- 动画播放帧率（秒/帧），按原 Animator 的采样节奏折算
Settings.AnimFps = {
    Idle = 3,
    Run = 16,
    Attack = 14,
    Dash = 12,
    Set = 10,
    RunAndAttack = 16,
    Jump = 10,
    Fall = 10,
    Luodi = 12,
}

-- ----------------------------------------------------------------------------
-- 碰撞分组（Box2D categoryBits / maskBits）
-- ----------------------------------------------------------------------------
Settings.Group = {
    World    = 1,      -- 地面、平台、墙
    Player   = 2,      -- 玩家身体
    Foot     = 4,      -- 玩家脚底传感器
    Hat      = 8,      -- 帽子
    Snowball = 16,     -- 雪球
    BaseZone = 32,     -- 基地判定区（传感器）
    HatGate  = 64,     -- 基地内侧挡墙：只与帽子碰撞（原工程 ExcludeLayers 排除玩家/雪球）
}

-- ----------------------------------------------------------------------------
-- 网络
-- ----------------------------------------------------------------------------
Settings.Network = {
    MaxPlayers = 6,             -- 3v3
    TickRate = 1 / 30,          -- 服务端输入采样与状态广播间隔
    JumpPadSyncInterval = 0.5,
}

-- 远程事件名
Settings.EVENTS = {
    ClientReady      = "SnowHat_ClientReady",
    Input            = "SnowHat_Input",
    MatchState       = "SnowHat_MatchState",
    SnowballThrown   = "SnowHat_SnowballThrown",
    SnowballHit      = "SnowHat_SnowballHit",
    HatScored        = "SnowHat_HatScored",
    PlayerStunned    = "SnowHat_PlayerStunned",
    RequestRestart   = "SnowHat_RequestRestart",
}

-- 节点变量名（随 REPLICATED 节点同步）
Settings.VARS = {
    Camp      = "Camp",
    CharId    = "CharId",
    Hats      = "Hats",
    Stunned   = "Stunned",
    Charging  = "Charging",
    Charge    = "Charge",
    Facing    = "Facing",
    HatCamp   = "HatCamp",
    Carried   = "Carried",
    Owner     = "Owner",
    Golden    = "Golden",
}

-- 阵营配色
Settings.CampColor = {
    [1] = { 0.27, 0.55, 0.96 },
    [2] = { 0.94, 0.35, 0.35 },
    [3] = { 0.95, 0.80, 0.25 },
}

return Settings
