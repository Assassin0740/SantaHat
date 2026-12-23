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
    StackOffsetY = 0.34,        -- 戴在头顶的帽子逐顶堆叠间距（配合 DrawScale 0.92 的帽子高度约 0.78，间距约帽高 44%，叠起来像一摞）
    HatBrimOverlapY = 0.11,     -- 帽檐压住角色头顶线的深度（世界单位）：首顶帽子底边落在头顶线下方这么多，帽子才像「戴着」而不是浮在头顶
    HeadTopY = 0.58,            -- 角色头顶线兜底值（相对玩家节点中心，世界 Y 向上；各角色按贴图实测见 Characters.headTopY）
    PickUpRadius = 1.5,         -- 范围拾取半径
    PickUpInterval = 0.1,       -- 拾取检测间隔
}

-- ----------------------------------------------------------------------------
-- 雪球（对应 GameBalance「雪球」段）
-- ----------------------------------------------------------------------------
Settings.Snowball = {
    MinChargeTime = 0.0,        -- 按下即出雪球（不再需要蓄力 0.25s 才出现）
    ShortReleaseTime = 0.1,     -- 蓄力不足该时长就松手：雪球原地炸开（纯表现，不消耗投掷冷却）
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
    ClashMinRemain = 0.05,      -- 雪球对撞：大减小后剩余蓄力低于该值则同归于尽（秒）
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
    InvulnerableTime = 0,       -- 受击后不再进入无敌闪烁：命中始终有效，被击中的人仍保留正常碰撞体积（复活无敌另见 Health.RespawnInvuln）
}

-- ----------------------------------------------------------------------------
-- 受击屏幕反馈（本地玩家受击红边 / 残血心跳；纯表现层，不改任何规则）
-- 屏幕级反馈只在涉及本地玩家时触发：自己被打 → 强震屏 + 白闪 + 红色边缘光晕；
-- 自己打中别人 → 轻震屏 + 轻白闪；远处 AI 互殴 → 只留轻微震屏，不整屏白闪。
-- ----------------------------------------------------------------------------
Settings.Hurt = {
    NormalPeakBase = 0.62,   -- 受击红边峰值 = Base + Power * 蓄力比（0..1）
    NormalPeakPower = 0.38,
    NormalDurBase = 0.50,    -- 红边衰减时长（秒）= Base + Power * 蓄力比
    NormalDurPower = 0.18,
    DownPeak = 1.0,          -- 倒地红边峰值 / 时长（最强）
    DownDur = 0.95,
    LowHp = 1,               -- 本地玩家血量 <= 此值且未倒地：屏幕边缘残血心跳
    LowAlphaBase = 0.18,     -- 残血心跳红边强度 = Base + Pulse * 呼吸
    LowAlphaPulse = 0.16,
    LowPulseHz = 2.6,        -- 残血心跳呼吸频率（次/秒）
    -- 震屏分级：自己被打 (1.0+0.5*power) > 自己打中别人 (0.7+0.6*power)*0.65
    -- > 远处 AI 互殴 (0.7+0.6*power)*0.35（任意蓄力比下都严格保持这个顺序）
    VictimShakeBase = 1.0,   -- 自己被打：ShakeAmplitude * (Base + Power*蓄力比) * VictimShakeScale
    VictimShakePower = 0.5,
    VictimShakeScale = 1.15,
    AttackerShakeScale = 0.65,
    RemoteShakeScale = 0.35, -- 远处 AI 互殴
    VictimFlashBase = 0.26,  -- 自己被打白闪 = Base + Power * 蓄力比
    VictimFlashPower = 0.16,
    AttackerFlashBase = 0.10, -- 自己打中别人轻白闪 = Base + Power * 蓄力比
    AttackerFlashPower = 0.08,
}

-- ----------------------------------------------------------------------------
-- 顶撞 / 抢帽（BodyBump / Steal）：玩家身体碰撞反馈与抢帽专属反馈
-- 数值集中在此段，不散落；弱于雪球命中（Knockback 5.5 / HitStop 0.06 / Shake 0.22）。
-- ----------------------------------------------------------------------------
Settings.Impact = {
    MinRelativeSpeed = 2.2,      -- 接近速度低于该值（贴地擦身 / 站立重叠）不触发顶撞
    Cooldown = 0.6,              -- 同一对玩家顶撞冷却（秒）
    Knockback = 3.2,             -- 顶撞水平击退速度（弱于雪球 Knockback 5.5）
    KnockbackUp = 1.6,           -- 顶撞附带轻上抛
    StabilityPerHat = 0.22,      -- 每顶帽子增加的抗撞稳定性：帽子越多越稳
    FriendlyKnockbackScale = 0.3, -- 队友间顶撞的击退倍率（不互伤）
    HitStopDuration = 0.025,     -- 顶撞短顿帧（短于雪球 HitStopDuration 0.06）
    ShakeAmplitude = 0.08,       -- 顶撞轻震屏（弱于雪球 ShakeAmplitude 0.22）
    ShakeDuration = 0.10,
}

-- ----------------------------------------------------------------------------
-- 生命值 / 倒地复活（治「赖在对面基地不走」：血归零倒地，延迟回己方基地复活）
-- ----------------------------------------------------------------------------
Settings.Health = {
    MaxHP = 5,                  -- 每名玩家满血值（5 格生命；满蓄力也要打 5 下）
    DamageMin = 1,              -- 命中扣血：蓄力大小改由雪球体积/对撞抵消/眩晕/初速体现
    DamageMax = 1,              -- 未满蓄力与满蓄力命中都只扣 1 格：满血 5 格需要命中 5 次才倒地
    RespawnDelay = 2.5,         -- 倒地后延迟多少秒才在己方基地复活（给对手喘息；HUD 显示倒计时）
    RespawnInvuln = 2.0,        -- 复活后无敌时间（覆盖原有受击无敌；HUD 显示无敌提示）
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

-- ----------------------------------------------------------------------------
-- 世界尺寸基准：360p 视口（高 360 基准像素，相机高 orthoSize * 2 = 8）下每世界单位 45 像素。
-- 贴图世界尺寸统一取「源像素 × 整数倍 / 45」：1080p 下每单位 135 像素，与 360p 等比，
-- 整张画面按窗口分辨率平滑缩放；角色/帽子仍保持原 32px 像素画的比例与位置。
-- ----------------------------------------------------------------------------
Settings.BasePpu = 45

-- 帽子：贴图 38x38（由原 32x32 放大，与物理碰撞圆对齐），世界尺寸 38/45。
-- 物理碰撞圆半径沿用原工程 0.42，直径 2*0.42*45 = 37.8 与视觉宽度 38 只差 0.1 基准像素。
Settings.HatBody = {
    Size = 38 / Settings.BasePpu,
    DrawScale = 0.92,          -- 背上身（戴在头顶）的帽子绘制缩放：不再缩小，与地上帽子同尺寸
    GroundDrawScale = 0.92,    -- 掉在地上的帽子绘制缩放：贴近碰撞盒（半高 0.42）设计时的原始大小，
                               -- 底边对齐碰撞盒底边后单顶贴地、叠放时上下两顶几乎相接（原来 0.62 会悬空 0.16）
    SwayShiftTexels = 2.2,     -- 背帽奔跑摇摆最大水平位移（源贴图 38px 像素格数，按整格跳变保持像素画清晰）
    SwayLagTexels = 1.0,       -- 奔跑时帽堆向运动反方向拖后的最大位移（源像素格）
    SwayHopTexels = 0.9,       -- 奔跑时帽子上颠幅度（源像素格，取整格）
    SwayFreq = 13.0,           -- 奔跑摇摆角频率（rad/s，约 2 次/秒）
    SwayMaxSpeed = 3.2,        -- 达到满幅摇摆的水平速度（世界单位/秒；背 3 顶帽减速后约 3.2，仍能满幅摇）
    SwaySmooth = 12.0,         -- 起步/停步时摇摆幅度收敛速度（越大越快跟上）
    PopTime = 0.36,            -- 捡到帽子落头瞬间「摇一下」回弹时长（秒）
    PopShiftTexels = 2.4,      -- 捡帽回弹水平摇晃幅度（源像素格，取整格）
    PopHopTexels = 1.2,        -- 捡帽回弹上颠幅度（源像素格，取整格）
    ColliderHalf = 0.42,
    Restitution = 0.42,       -- 帽子撞地面/挡墙/其他帽子弹跳
    Friction = 0.16,          -- 低摩擦，掉落时在基地里滑/滚一段
    LinearDamping = 0.06,     -- 轻微阻尼，最终能停下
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
-- 单机 AI 难度：只调整 Bot 的决策质量（反应、准度、节奏、躲球率），
-- 不改玩家数值和物理规则，联机默认使用普通。
-- ----------------------------------------------------------------------------
Settings.Difficulty = { Easy = 1, Normal = 2, Hard = 3 }
Settings.DifficultyOrder = { 1, 2, 3 }
Settings.Difficulties = {
    [1] = { name = "简单", thinkInterval = 0.45, cooldownScale = 1.55, aimError = 0.95,
            dodgeChance = 0.35, chargeMin = 0.35, chargeMax = 0.70 },
    [2] = { name = "普通", thinkInterval = 0.25, cooldownScale = 1.00, aimError = 0.20,
            dodgeChance = 0.90, chargeMin = 0.50, chargeMax = 0.95 },
    [3] = { name = "困难", thinkInterval = 0.15, cooldownScale = 0.72, aimError = 0.05,
            dodgeChance = 1.00, chargeMin = 0.60, chargeMax = 1.00 },
}

-- ----------------------------------------------------------------------------
-- 角色表（对应 CharacterTable.cs）
-- 每名角色除基础系数外各带一个「特色技能」参数（由 Entities.lua / Sim.lua 共用逻辑实现，
-- 服务端权威与单机一致，AI 直接受益，不需要新按键或新同步字段）：
--   lazi  垃圾桶：pickupRadiusMultiplier  拾取范围 ×1.4（顺手捞帽）
--   leizi 雷电  ：knockbackMultiplier     雪球击退 ×1.4（重炮击退）
--   qiezi 茄子  ：airJumpBoost            二段跳时沿移动方向空中冲刺
--   taozi 桃子  ：noChargeMovePenalty     蓄力时不受 -45% 移速惩罚（只掉顶保留）
--   baitong 白桶：dropHalfOnHit           受击只掉一半帽子（向下取整至少 1 顶）
--   fantuan 饭团：sprintBonus/RampTime    持续奔跑逐步加速 +14%
--   mogu  蘑菇  ：glideFallSpeed          下落中按住跳跃缓降（滑翔）
--   buding 布丁 ：knockbackTakenMultiplier/hitBounceUp 受击几乎不后退并向上软弹
--   denglong 灯笼：throwSpeedMultiplier   雪球投掷初速 ×1.18（蓄力出手更快更难躲）
--   xueren 雪人 ：jumpSpeedMultiplier     跳跃初速 ×1.16（跳得更高）
--   headTopY     ：角色贴图头顶线相对节点中心的高度（世界单位，Y 向上；32x32 帧按 2/45 缩放，节点在帧中心）。
--                  背起来的帽子就戴在这条线上（Entities.LockHats 读取），按各角色像素贴图实测头顶行填写。
-- ----------------------------------------------------------------------------
Settings.Characters = {
    { id = "lazi",   displayName = "垃圾桶", role = "均衡",
      trait = "均衡，捞帽更远",
      moveMultiplier = 1.00, chargeMultiplier = 1.00, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      pickupRadiusMultiplier = 1.40, headTopY = 0.44 },
    { id = "leizi",  displayName = "雷电", role = "重炮",
      trait = "蓄力快，强击退",
      moveMultiplier = 0.92, chargeMultiplier = 1.25, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      knockbackMultiplier = 1.40, headTopY = 0.44 },
    { id = "qiezi",  displayName = "茄子", role = "游击",
      trait = "最快，二段冲刺",
      moveMultiplier = 1.12, chargeMultiplier = 1.15, stunTakenMultiplier = 0.85,
      carryResist = 0.0, extraJumps = 1, dropOnlyTopOnHit = false,
      airJumpBoost = 1.35, headTopY = 0.49 },
    { id = "taozi",  displayName = "桃子", role = "搬运",
      trait = "掉顶，蓄力全速",
      moveMultiplier = 1.00, chargeMultiplier = 0.85, stunTakenMultiplier = 1.00,
      carryResist = 0.5, extraJumps = 0, dropOnlyTopOnHit = true,
      noChargeMovePenalty = true, headTopY = 0.62 },
    { id = "baitong", displayName = "白桶", role = "铁壁",
      trait = "抗晕，掉帽减半",
      moveMultiplier = 0.95, chargeMultiplier = 0.95, stunTakenMultiplier = 0.80,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      dropHalfOnHit = true, headTopY = 0.53 },
    { id = "fantuan", displayName = "饭团", role = "轻装",
      trait = "疾跑，越跑越快",
      moveMultiplier = 1.08, chargeMultiplier = 0.90, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      sprintBonus = 0.14, sprintRampTime = 0.9, headTopY = 0.53 },
    { id = "mogu",   displayName = "蘑菇", role = "弹跳",
      trait = "三段跳，可滑翔",
      moveMultiplier = 0.95, chargeMultiplier = 0.90, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 2, dropOnlyTopOnHit = false,
      glideFallSpeed = 2.0, headTopY = 0.58 },
    { id = "buding", displayName = "布丁", role = "软弹",
      trait = "抗晕，受击软弹",
      moveMultiplier = 1.00, chargeMultiplier = 0.85, stunTakenMultiplier = 0.70,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      knockbackTakenMultiplier = 0.30, hitBounceUp = 6.0, headTopY = 0.58 },
    { id = "denglong", displayName = "灯笼", role = "投手",
      trait = "灯火，出手更快",
      moveMultiplier = 1.00, chargeMultiplier = 0.92, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      throwSpeedMultiplier = 1.18, headTopY = 0.58 },
    { id = "xueren", displayName = "雪人", role = "高跳",
      trait = "雪人，跳得更高",
      moveMultiplier = 1.00, chargeMultiplier = 0.90, stunTakenMultiplier = 1.00,
      carryResist = 0.0, extraJumps = 0, dropOnlyTopOnHit = false,
      jumpSpeedMultiplier = 1.16, headTopY = 0.58 },
}

Settings.CharacterOrder = { "lazi", "leizi", "qiezi", "taozi", "baitong", "fantuan", "mogu", "buding", "denglong", "xueren" }

--- 背在头上的帽子几何（Entities.LockHats 与 View.DrawPlayers 头顶标记共用，保证「帽子戴在哪」与「标记抬多高」同一套数值）
---@param charId string|nil
---@param count integer 背帽数
---@return number baseY 首顶帽子中心相对玩家节点的 Y（世界，Y 向上）
---@return number hatH 背在头上时一顶帽子的绘制高度（世界单位）
---@return number topY 最上面一顶帽子上沿相对玩家节点的 Y（无帽时返回头顶线）
function Settings.CarriedHatStack(charId, count)
    local C = Settings.Carry
    local H = Settings.HatBody
    local n = math.max(count or 0, 0)
    local hatH = (H.Size or (38 / Settings.BasePpu)) * (H.DrawScale or 1.0)
    local c = nil
    if charId ~= nil then c = Settings.GetCharacter(charId) end
    local headTop = (c and c.headTopY) or C.HeadTopY or 0.58
    if n <= 0 then return headTop + hatH * 0.5, hatH, headTop end
    local baseY = headTop + hatH * 0.5 - (C.HatBrimOverlapY or 0.11)
    local topY = baseY + C.StackOffsetY * (n - 1) + hatH * 0.5
    return baseY, hatH, topY
end

---@param id string
---@return table
function Settings.GetCharacter(id)
    for _, c in ipairs(Settings.Characters) do
        if c.id == id then return c end
    end
    return Settings.Characters[1]
end

-- ----------------------------------------------------------------------------
-- 金币与皮肤商店（纯本地轻量养成，不改角色数值，不影响平衡）
-- 每局限时 90 秒：参与 + 胜利 + 入库/抢帽/命中奖励，全部记在本地 Profile。
-- ----------------------------------------------------------------------------
Settings.Economy = {
    MatchBase = 10,      -- 完成一局参与奖
    WinBonus = 20,       -- 所在队伍获胜额外奖励
    PerDeposit = 3,      -- 每顶入库帽子
    PerSteal = 1,        -- 每顶抢到的帽子
    PerHit = 1,          -- 每次雪球命中
    MaxReward = 120,     -- 单局奖励上限（防止异常数值膨胀）
    -- 钻石：稀缺货币，每局必得但数量少（参与 +1，胜利再 +1），主要靠转盘少量抽取
    DiamondBase = 1,
    DiamondWinBonus = 1,
    MaxDiamondReward = 4,
}

-- ----------------------------------------------------------------------------
-- 等级 / 经验（本地轻量养成，不发联机同步字段，不改角色数值与对局平衡）
-- 升级曲线：L 级升到 L+1 需要 BaseExp + (L-1) * ExpPerLevel；满级不再累积经验。
-- ----------------------------------------------------------------------------
Settings.Progression = {
    MaxLevel = 30,             -- 等级上限
    BaseExp = 60,              -- 1→2 所需经验
    ExpPerLevel = 20,          -- 每级额外递增经验
    MatchBase = 20,            -- 每局基础经验
    WinBonus = 10,             -- 胜利经验加成
    PerDeposit = 2,            -- 每顶入库帽子经验
    PerSteal = 1,              -- 每顶抢到帽子经验
    PerHit = 1,                -- 每次雪球命中经验
    DailyFirstWinBonus = 30,   -- 每日首胜额外经验（按本地存档日期判断）
}

-- 幸运转盘：消耗钻石抽取「角色皮肤 / 金币 / 钻石」。
-- 8 个扇区顺时针排布（扇区 0 在正上方，起始角 -90°，每格 45°），颜色与 gen_shop_assets.py 的 wheel 图一致。
Settings.Wheel = {
    Cost = 2,            -- 单抽消耗钻石
    Cost10 = 18,         -- 十连消耗钻石（9 折）
    Prizes = {
        { id = "coins30",  kind = "coins",    amount = 30,  weight = 24, label = "30 金币",  color = { 255, 205, 80, 255 } },
        { id = "diamond1", kind = "diamonds", amount = 1,   weight = 4,  label = "1 钻石",   color = { 110, 228, 255, 255 } },
        { id = "coins60",  kind = "coins",    amount = 60,  weight = 18, label = "60 金币",  color = { 255, 172, 62, 255 } },
        { id = "skin",     kind = "skin",     amount = 1,   weight = 5, label = "角色皮肤", color = { 255, 132, 200, 255 } },
        { id = "coins20",  kind = "coins",    amount = 20,  weight = 32, label = "20 金币",  color = { 255, 226, 112, 255 } },
        { id = "diamond3", kind = "diamonds", amount = 3,   weight = 2,  label = "3 钻石",   color = { 132, 198, 255, 255 } },
        { id = "coins80",  kind = "coins",    amount = 80,  weight = 14, label = "80 金币",  color = { 255, 150, 48, 255 } },
        { id = "diamond5", kind = "diamonds", amount = 5,   weight = 1,  label = "5 钻石",   color = { 180, 156, 255, 255 } },
    },
    -- 抽到「角色皮肤」时若已集齐全部付费皮肤，按该皮肤档位价格 × SkinDuplicateRate 折算金币
    SkinDuplicateRate = 0.1,
    -- 转盘旋转动画（表现层；结果数据在抽奖时立即落账，不受动画时长影响）
    AnimationDuration = 2.6,  -- 单次转盘动画时长（秒）：加速 → 匀速 → 减速缓动
    MinTurns = 3,             -- 抽奖至少额外转过的整圈数
    PointerWobble = 6,        -- 减速阶段指针按扇区拨动的幅度（度）
}

-- 皮肤档位（v4 拍板）：付费皮肤按档位定价，商店售价 = 档位价格；
-- 转盘抽到已拥有皮肤时按「档位价格 × Wheel.SkinDuplicateRate」折算金币。
-- 档位只影响价格与展示，不改贴图、碰撞、动画与数值。
Settings.SkinTiers = {
    classic   = { id = "classic",   name = "经典", price = 0,    order = 0 },
    common    = { id = "common",    name = "普通", price = 600,  order = 1 },
    rare      = { id = "rare",      name = "稀有", price = 1200, order = 2 },
    epic      = { id = "epic",      name = "史诗", price = 2400, order = 3 },
    legendary = { id = "legendary", name = "传说", price = 4800, order = 4 },
}
-- 商店展示顺序（低 → 高）
Settings.SkinTierOrder = { "common", "rare", "epic", "legendary" }

---@param tierId string|nil
---@return table
function Settings.SkinTier(tierId)
    return Settings.SkinTiers[tierId or "classic"] or Settings.SkinTiers.classic
end

-- 皮肤表：每个角色 1 个经典（免费）+ 付费皮肤（金币购买），共 10 角色 21 款。
-- tier 决定价格：common 600 / rare 1200 / epic 2400 / legendary 4800（见 Settings.SkinTiers）。
-- 9 款付费皮肤均为原像素结构内的换色皮肤（冰霜垃圾桶 / 紫电雷电 / 赤焰茄子 / 薄荷桃子 / 黄金桶 / 三文鱼饭团 / 星夜蘑菇 / 草莓布丁 / 月夜雪人），
-- 与经典角色共用同一像素骨架与逐帧轮廓，只改配色、不叠加额外像素。
-- 只改贴图，不改碰撞、动画帧区间与角色数值；图集仍为 1472x32 46 帧。
-- sparkle：角色身侧的外置闪光样式（gold/starry/berry/thunder/flame/moon），由 View.lua 世界层按皮肤
-- 绘制并跟随角色闪烁，不再烘进角色图集。
-- hatPath：该皮肤对应的圣诞帽外观（经典皮肤共用经典红帽 Hat.png；付费皮肤附带专属主题帽皮，
-- 由 assets/generators/gen_hats.py 生成，38x38 与默认帽同尺寸）。本地玩家背着帽子时按当前角色已装备皮肤选帽皮，
-- 只改绘制贴图，不改帽子归属/物理/命中/背包逻辑。
-- 原创角色白桶 / 饭团 / 蘑菇 / 布丁 / 灯笼 / 雪人由 assets/generators/gen_new_chars.py 分层像素骨架程序化生成。
Settings.Skins = {
    { id = "lazi_classic",   charId = "lazi",  name = "经典垃圾桶", price = 0,
      path = "image/character/Lazi.png",
      hatPath = "image/game/Hat.png" },
    { id = "lazi_ice",       charId = "lazi",  name = "冰霜垃圾桶", price = 600, tier = "common",
      path = "image/character/Lazi_Ice.png",
      hatPath = "image/game/Hat_Ice.png" },
    { id = "leizi_classic",  charId = "leizi", name = "经典雷电", price = 0,
      path = "image/character/Leizi.png",
      hatPath = "image/game/Hat.png" },
    { id = "leizi_thunder",  charId = "leizi", name = "紫电雷电", price = 4800, tier = "legendary",
      path = "image/character/Leizi_Thunder.png",
      hatPath = "image/game/Hat_Thunder.png",
      sparkle = "thunder" },
    { id = "qiezi_classic",  charId = "qiezi", name = "经典茄子", price = 0,
      path = "image/character/Qiezi.png",
      hatPath = "image/game/Hat.png" },
    { id = "qiezi_flame",    charId = "qiezi", name = "赤焰茄子", price = 1200, tier = "rare",
      path = "image/character/Qiezi_Flame.png",
      hatPath = "image/game/Hat_Flame.png",
      sparkle = "flame" },
    { id = "taozi_classic",  charId = "taozi", name = "经典桃子", price = 0,
      path = "image/character/Taozi.png",
      hatPath = "image/game/Hat.png" },
    { id = "taozi_mint",     charId = "taozi", name = "薄荷桃子", price = 600, tier = "common",
      path = "image/character/Taozi_Mint.png",
      hatPath = "image/game/Hat_Mint.png" },
    { id = "baitong_classic", charId = "baitong", name = "经典白桶", price = 0,
      path = "image/character/Baitong.png",
      hatPath = "image/game/Hat.png" },
    { id = "baitong_gold",   charId = "baitong", name = "黄金桶", price = 1200, tier = "rare",
      path = "image/character/Baitong_Gold.png",
      hatPath = "image/game/Hat_Gold.png",
      sparkle = "gold" },
    { id = "fantuan_classic", charId = "fantuan", name = "经典饭团", price = 0,
      path = "image/character/Fantuan.png",
      hatPath = "image/game/Hat.png" },
    { id = "fantuan_salmon", charId = "fantuan", name = "三文鱼饭团", price = 600, tier = "common",
      path = "image/character/Fantuan_Salmon.png",
      hatPath = "image/game/Hat_Salmon.png" },
    { id = "mogu_classic",   charId = "mogu",   name = "经典蘑菇", price = 0,
      path = "image/character/Mogu.png",
      hatPath = "image/game/Hat.png" },
    { id = "mogu_starry",    charId = "mogu",   name = "星夜蘑菇", price = 1200, tier = "rare",
      path = "image/character/Mogu_Starry.png",
      hatPath = "image/game/Hat_Starry.png",
      sparkle = "starry" },
    { id = "buding_classic", charId = "buding", name = "经典布丁", price = 0,
      path = "image/character/Buding.png",
      hatPath = "image/game/Hat.png" },
    { id = "buding_berry",   charId = "buding", name = "草莓布丁", price = 600, tier = "common",
      path = "image/character/Buding_Berry.png",
      hatPath = "image/game/Hat_Berry.png",
      sparkle = "berry" },
    { id = "denglong_classic", charId = "denglong", name = "经典灯笼", price = 0,
      path = "image/character/Denglong.png",
      hatPath = "image/game/Hat.png" },
    { id = "xueren_classic", charId = "xueren", name = "经典雪人", price = 0,
      path = "image/character/Xueren.png",
      hatPath = "image/game/Hat.png" },
    { id = "xueren_moon",    charId = "xueren", name = "月夜雪人", price = 2400, tier = "epic",
      path = "image/character/Xueren_Moon.png",
      hatPath = "image/game/Hat_Moon.png",
      sparkle = "moon" },
    { id = "denglong_blackhat", charId = "denglong", name = "黑帽灯笼", price = 2400, tier = "epic",
      path = "image/character/Denglong.png",
      hatPath = "image/game/Hat_Black.png" },
    { id = "xueren_garden",  charId = "xueren", name = "花园雪人", price = 4800, tier = "legendary",
      path = "image/character/Xueren.png",
      hatPath = "image/game/Hat_Garden.png" },
}

--- 皮肤 id 对应的圣诞帽贴图路径（未知/经典皮肤回退经典红帽）
---@param skinId string|nil
---@return string
function Settings.HatPathForSkin(skinId)
    local skin = Settings.FindSkin(skinId)
    if skin ~= nil and skin.hatPath ~= nil then return skin.hatPath end
    return Settings.Textures.Hat
end

---@param charId string
---@return table
function Settings.DefaultSkinFor(charId)
    for _, s in ipairs(Settings.Skins) do
        if s.charId == charId and s.price <= 0 then return s end
    end
    return Settings.Skins[1]
end

---@param skinId string|nil
---@return table|nil
function Settings.FindSkin(skinId)
    if type(skinId) ~= "string" then return nil end
    for _, s in ipairs(Settings.Skins) do
        if s.id == skinId then return s end
    end
    return nil
end

---@param charId string
---@param skinId string|nil
---@return table
function Settings.GetSkin(charId, skinId)
    local s = Settings.FindSkin(skinId)
    if s ~= nil and s.charId == charId then return s end
    return Settings.DefaultSkinFor(charId)
end

---@param charId string
---@return table[]
function Settings.SkinsFor(charId)
    local out = {}
    for _, s in ipairs(Settings.Skins) do
        if s.charId == charId then out[#out + 1] = s end
    end
    return out
end

-- 界面图片资源（由 assets/generators/gen_ui.py 生成）
Settings.UI = {
    CoinImage = "image/ui/coin.png",
    DiamondImage = "image/ui/diamond.png",
    WheelImage = "image/ui/wheel.png",
    WheelPointerImage = "image/ui/wheel_pointer.png",
    MenuBackground = "image/ui/menu_bg.png",
    LogoTitle = "image/ui/logo_title.png",
    -- 启动页 LOGO：White Jade 项目 Assets/Draws/UI/LOGO.png（白坠工作室 / Jade Game Studio）
    SplashLogo = "image/ui/splash_logo.png",
}

--- 角色/皮肤头像图路径（64x64 图，源自对应皮肤图集第 0 帧的 2x 放大）
---@param skinId string
---@return string
function Settings.SkinPortraitPath(skinId)
    return "image/ui/skin_" .. tostring(skinId) .. ".png"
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

    -- 基地：贴图 120x62，世界尺寸 240/45 x 124/45（每个美术像素 2/45，与角色图集同一像素密度）；
    -- 触发器盒仍按原场景 BoxCollider2D 的 size/offset 折算
    Bases = {
        { camp = 1, x = -18.622, y = -1.216,
          spriteW = 240 / Settings.BasePpu, spriteH = 124 / Settings.BasePpu,
          boxW = 4.750061, boxH = 7.07984, boxOffX = -0.34007645, boxOffY = 2.2482536 },
        { camp = 2, x =  18.300, y = -1.220,
          spriteW = 240 / Settings.BasePpu, spriteH = 124 / Settings.BasePpu,
          boxW = 4.824766, boxH = 7.336725, boxOffX = 0.22292995, boxOffY = 2.3766966 },
    },

    -- 基地两侧的挡墙（世界尺寸 = 1x1 碰撞盒 x 节点缩放）。
    -- 原工程里这 4 面墙的 ExcludeLayers = 7168（bluePlayer/redPlayer/snowBallLayer），
    -- 只挡帽子不挡人——见 Group.HatGate；玩家能穿过，帽子会被关在基地里。
    -- 挡墙内侧面与基地判定盒左右边界对齐，保证帽子在基地内弹跳时始终算在基地里
    Walls = {
        { x = -21.6566, y = 1.046, w = 0.639, h = 7.081 },
        { x = -16.2675, y = 1.046, w = 0.639, h = 7.081 },
        { x =  15.7910, y = 1.161, w = 0.639, h = 7.311 },
        { x =  21.2548, y = 1.161, w = 0.639, h = 7.311 },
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

    -- 3v3 出生点：在各自基地触发器内横向错开。
    -- 红方三点按两基地中心（蓝 -18.962 / 红 18.523，关于 x=-0.2195 对称）对蓝方镜像，
    -- 保证 1/2/3 号位离中场的距离完全一致（旧值 17.0/18.2/19.4 让红方 1 号位凭空领先 2.2）。
    TeamSpawns = {
        [1] = { { x = -19.600, y = -1.65 }, { x = -18.400, y = -1.65 }, { x = -17.200, y = -1.65 } },
        [2] = { { x =  19.161, y = -1.65 }, { x =  17.961, y = -1.65 }, { x =  16.761, y = -1.65 } },
    },

    -- 中立帽刷新点（HatProducter 下三个 RectTransform 的世界坐标）
    NeutralSpawns = {
        { x = -4.33, y = 1.78 },
        { x =  0.06, y = -1.73 },
        { x =  4.42, y = 1.78 },
    },

    -- 相机：原场景 Main Camera 的正交尺寸与固定高度
    -- 高度 8.0 = orthoSize 4.0 x 2；固定 Y = 0.3（MainCamera.cameraFixedY）
    -- followSpeed 由 5 提到 14、再提到 26：跟随时画面不再明显拖后（原值满速约落后一个身位，有操作延迟感）
    Camera = { y = 0.3, orthoSize = 4.0, followSpeed = 26.0 },

    -- 天空背景：BackGroundBack.png 挂在场景里名为 "BackGround" 的节点上（静态，无视差）
    -- 贴图世界尺寸 = 1024/12 x 228/12；节点世界位置 = localPosition + 父节点偏移 (4.4, -0.25)
    -- 冬夜背景（1920x1080 矢量风渐变插画）：世界尺寸 16.4 x 9.225，带轻微视差（0.06）。
    Backdrop = {
        x = 0.0, y = 0.01,
        w = 16.4, h = 9.225,
        parallax = 0.06,
    },
}

-- 投掷点：ThrowPoint 相对角色的本地偏移（原场景 (-0.48, 0.08)）
-- ----------------------------------------------------------------------------
-- 多层视差背景（由远到近，视差系数递增：前面走得快、后面走得慢）
-- layers[1] 为最远层（天空/月亮），layers 末尾为近景；under 为地面以下的「底下地图」。
-- 任一层贴图未就绪时跳过该层（不黑屏）；最底层天空未就绪则回退旧背景链。
-- 透视：远层 y 偏上、worldH 偏小；近层 y 偏下、worldH 偏大。
-- ----------------------------------------------------------------------------
Settings.Parallax = {
    layers = {
        { path = "image/bg/sky_moon.png",      parallax = 0.02, y =  0.30, worldW = 864 / Settings.BasePpu, worldH = 360 / Settings.BasePpu, tile = false, alpha = 255 },
        { path = "image/bg/far_mountains.png", parallax = 0.08, y = -0.55, worldW = 480 / Settings.BasePpu, worldH = 120 / Settings.BasePpu, tile = true,  alpha = 255 },
        { path = "image/bg/mid_trees.png",     parallax = 0.20, y = -0.95, worldW = 480 / Settings.BasePpu, worldH = 100 / Settings.BasePpu, tile = true,  alpha = 255 },
        { path = "image/bg/near_snow.png",     parallax = 0.45, y = -1.55, worldW = 480 / Settings.BasePpu, worldH =  70 / Settings.BasePpu, tile = true,  alpha = 255 },
    },
    under = { path = "image/bg/under_ground.png", parallax = 0.60, y = -3.35, worldW = 480 / Settings.BasePpu, worldH = 80 / Settings.BasePpu, tile = true, alpha = 220 },
}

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
    BackdropPixel = "image/game/BackdropPixel.png",
    GroundPixel = "image/game/GroundPixel.png",
    GroundPixelDrift = "image/game/GroundPixelDrift.png",
    GroundPixelIce = "image/game/GroundPixelIce.png",
    GroundPixelRidge = "image/game/GroundPixelRidge.png",
    PlatformPixel = "image/game/PlatformPixel.png",
    BlueBase = "image/game/BlueBase.png",
    RedBase = "image/game/RedBase.png",
    BaseSkirt = "image/game/BaseSkirt.png",
    Hat = "image/game/Hat.png",
    SnowBall = "image/game/SnowBall.png",
    Snow = "image/game/Snow.png",
    Left = "image/game/Left.png",
    Down = "image/game/Down.png",
    PixelFx = "image/fx/PixelFx.png",
}

-- ----------------------------------------------------------------------------
-- 像素特效图集（assets/generators/gen_pixel_fx.py 程序化绘制，手绘像素风硬边精灵）
-- 所有精灵以白色高光 + 灰蓝阴影 + 深色描边绘制，运行时用乘法染色上色；
-- 帧坐标采用图片坐标（y 自顶向下），由 SpriteCache.DrawFx 换算成源矩形后按最近邻绘制。
-- ----------------------------------------------------------------------------
Settings.PixelFx = {
    path = "image/fx/PixelFx.png",
    sheetW = 128, sheetH = 256,
    px = 2 / Settings.BasePpu,   -- 一个特效像素的世界尺寸（与角色像素同格）
    particleBase = 0.105,        -- 粒子 size 基准（Burst 默认尺寸）
    frames = {
        burst0 = { x = 73, y = 109, w = 9, h = 9 }, burst1 = { x = 45, y = 109, w = 15, h = 15 },
        burst2 = { x = 81, y = 67, w = 25, h = 25 }, burst3 = { x = 1, y = 67, w = 41, h = 41 },
        burst4 = { x = 1, y = 1, w = 65, h = 65 }, chunk = { x = 115, y = 109, w = 7, h = 7 },
        dot = { x = 9, y = 135, w = 6, h = 6 }, flake = { x = 83, y = 109, w = 9, h = 9 },
        grain = { x = 29, y = 135, w = 3, h = 3 }, puff = { x = 103, y = 109, w = 11, h = 8 },
        ring0 = { x = 1, y = 135, w = 7, h = 7 }, ring1 = { x = 61, y = 109, w = 11, h = 11 },
        ring2 = { x = 27, y = 109, w = 17, h = 17 }, ring3 = { x = 1, y = 109, w = 25, h = 25 },
        ring4 = { x = 43, y = 67, w = 37, h = 37 }, ring5 = { x = 67, y = 1, w = 53, h = 53 },
        snow = { x = 16, y = 135, w = 6, h = 6 }, spark = { x = 23, y = 135, w = 5, h = 5 },
        star = { x = 93, y = 109, w = 9, h = 9 },
    },
}

-- 开局入场演出像素特效图集（assets/generators/gen_intro_fx.py 生成，64x32）：
-- 闪烁星芒 / 8 角闪星 / 星尘点 / 横向速度线 / 落地雪尘 / 星屑小方点；白色灰阶运行时染色。
Settings.IntroFx = {
    path = "image/fx/IntroFx.png",
    sheetW = 64, sheetH = 32,
    px = 2 / Settings.BasePpu,   -- 一个特效像素的世界尺寸（与角色像素同格）
    -- 入场落地白闪（角色落地瞬间全身白罩 + 星芒爆闪 + 屏幕轻闪白，按 stepTime 逐角色触发）
    flash = {
        pulses = 2,          -- 落地白闪次数（1..3，次数内明暗交替）
        window = 0.46,       -- 白闪总时长（秒），与 enterDur/stepTime 节奏对齐
        bodyAlpha = 0.80,    -- 身体白罩峰值 alpha/255
        screenFlash = 0.22,  -- 落地瞬间屏幕白闪峰值（View.flash 倍率）
        startFlash = 0.16,   -- 开场入场整屏轻闪峰值
        glowSize = 1.15,     -- 身体白罩世界半径倍率
    },
    frames = {
        bit = { x = 1, y = 15, w = 4, h = 4 },
        dust = { x = 27, y = 1, w = 11, h = 7 },
        glint = { x = 55, y = 1, w = 5, h = 5 },
        spark8 = { x = 1, y = 1, w = 13, h = 13 },
        streak = { x = 39, y = 1, w = 15, h = 5 },
        twinkle = { x = 15, y = 1, w = 11, h = 11 },
    },
}

-- ----------------------------------------------------------------------------
-- 移动端 / 矮屏适配阈值（集中管理，UI 与虚拟控件不得在代码里写魔法数字）
-- 分五块：BP 面板安全区内边距、虚拟控件边缘让位、转盘页矮屏降级、主界面快捷坞换行缩小、
-- 入场白闪低端机降级。桌面 1920x1080 下各档位均不触发，版式与原先一致。
-- ----------------------------------------------------------------------------
Settings.MobileFit = {
    -- BP 选角面板：四边内边距（基准像素兜底值；实际 = 安全区 insets + 兜底内边距）
    BpPanel = {
        PaddingTop = 26,
        PaddingRight = 24,
        PaddingBottom = 20,
        PaddingLeft = 24,
    },

    -- 虚拟摇杆 / 按键：相对屏幕内侧边缘的锚点偏移（基准像素；安全区 insets 再向内侧叠加）
    VirtualControls = {
        Joystick = { x = 150, y = -150 },   -- 左下移动摇杆
        Jump = { x = -90, y = -90 },         -- 右下跳跃键
        Charge = { x = -190, y = -150 },     -- 右下蓄力/雪球键
        AimWheel = { x = -200, y = -320 },   -- 蓄力方向瞄准摇杆（默认隐藏）
    },

    -- 幸运转盘页：按视口高度分档降级，避免矮屏上按钮 / 转盘被裁切
    Wheel = {
        ShortHeight = 520,    -- 视口高 ≤ 此值：紧凑档（沿用 compact 收窄）
        TightHeight = 430,    -- 视口高 ≤ 此值：极紧档（转盘 / 按钮 / 文案再收一档）
        StageMaxShort = 240,  -- 紧凑档转盘边长上限
        StageMaxTight = 188,  -- 极紧档转盘边长上限
        TightBtnH = 40,       -- 极紧档抽奖按钮高度
        TightBtnFont = 13,    -- 极紧档抽奖按钮字号
        TightResultH = 22,    -- 极紧档结果文案高度
        TightCostH = 16,      -- 极紧档钻石余额高度
        TightLegendH = 28,    -- 极紧档奖池说明高度
        TightLegendFont = 9,  -- 极紧档奖池说明字号
        TightGap = 3,         -- 极紧档转盘页纵向间距
    },

    -- 主界面快捷坞：横屏矮视口（4:3 平板 / 折叠屏外屏）换行 + 缩小
    Dock = {
        ShortLandscapeAspect = 1.33, -- 宽/高 ≤ 此值且宽 ≥ 高：视为横屏矮视口
        ShortHeight = 560,           -- 视口高 ≤ 此值才启用矮屏坞档位
        MaxPerRow = 5,               -- 单行最多按钮数，超出换行
        Wrap = true,
        CompactHeight = 32,          -- 矮屏 / 横屏矮视口按钮高度
        CompactFont = 11,            -- 矮屏 / 横屏矮视口按钮字号
        CompactGap = 5,
        ShortLandscapeHeight = 28,   -- 横屏矮视口进一步压缩的按钮高度
        ShortLandscapeFont = 10,
        ShortLandscapePad = 6,
    },

    -- 入场白闪：低端机降级开关（平台 + 实测帧率 / 核心数判断）
    IntroFlash = {
        Enabled = true,                -- 总开关：false 直接关闭白闪
        DisableOnLowEnd = true,         -- 低端机关闭屏幕白闪与身体白罩
        LowEndMaxLogicalCpus = 4,       -- 逻辑核心 ≤ 此值判为低端
        LowEndMaxFps = 30,              -- 实测平均帧率 ≤ 此值判为低端
        WarmupFrames = 30,              -- 帧率采样预热帧数（不足时不据此降级）
    },
}

-- 角色图集：1472x32，46 帧，每帧 32x32，横排。
-- 世界尺寸 64/45（≈ 32 源像素 / 22.5），角色在 8 单位高的画面里约占 1.42 单位。
Settings.CharacterSheet = {
    FrameSize = 32,
    FrameCount = 46,
    Ppu = Settings.BasePpu / 2,
    WorldSize = 64 / Settings.BasePpu,
    Path = function(id) return "image/character/" .. id:gsub("^%l", string.upper) .. ".png" end,
    -- 像素描边图集（gen_team_outlines.py 生成）：每帧 36x36（原 32x32 居中 + 2px 像素描边留白），
    -- 46 帧横排 → 1656x36；世界尺寸按 36/32 等比放大，屏幕像素大小/站位与旧图集一致。
    -- 1=蓝方（蓝描边）、2=红方（红描边）；3=中立不描边；本地玩家自己用金色描边（SelfOutlineSuffix）。
    OutlineSuffix = { [1] = "_Blue", [2] = "_Red" },
    SelfOutlineSuffix = "_Yellow",
    OutlinedFrameSize = 36,
    OutlinedWorldSize = (64 / Settings.BasePpu) * (36 / 32),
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
    Set = 12,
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
    Foot     = 4,      -- 玩家脚底传感器
    Hat      = 8,      -- 帽子
    BaseZone = 32,     -- 基地判定区（传感器）
    HatGate  = 64,     -- 基地内侧挡墙：只与帽子碰撞（原工程 ExcludeLayers 排除玩家/雪球）
    -- 玩家身体与雪球按阵营分位：雪球只和敌方玩家碰撞，不会误伤/被队友身体挡住
    PlayerBlue   = 128,
    PlayerRed    = 256,
    SnowballBlue = 512,
    SnowballRed  = 1024,
}

--- 玩家身体碰撞类别（按阵营）
---@param camp integer
---@return integer
function Settings.PlayerGroup(camp)
    return camp == Settings.Camp.Blue and Settings.Group.PlayerBlue or Settings.Group.PlayerRed
end

--- 敌方玩家碰撞类别（雪球可命中的目标）
---@param camp integer
---@return integer
function Settings.EnemyPlayerGroup(camp)
    return camp == Settings.Camp.Blue and Settings.Group.PlayerRed or Settings.Group.PlayerBlue
end

--- 雪球碰撞类别（按投掷者阵营）
---@param camp integer
---@return integer
function Settings.SnowballGroup(camp)
    return camp == Settings.Camp.Blue and Settings.Group.SnowballBlue or Settings.Group.SnowballRed
end

--- 敌方雪球碰撞类别（玩家可被命中的来源）
---@param camp integer
---@return integer
function Settings.EnemySnowballGroup(camp)
    return camp == Settings.Camp.Blue and Settings.Group.SnowballRed or Settings.Group.SnowballBlue
end

-- ----------------------------------------------------------------------------
-- 网络
-- ----------------------------------------------------------------------------
-- 匹配规则：真人优先进入同一房间；满 6 名真人立即开局，
-- 等待超过 30 秒自动用 AI 补满空位并开局（在“人机对战”单机模式不参与）。
Settings.Matchmaking = {
    Timeout = 30,
}

Settings.Network = {
    MaxPlayers = 6,             -- 3v3
    TickRate = 1 / 30,          -- 服务端输入采样与状态广播间隔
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
    Down      = "Down",
    Hp        = "Hp",
    RespawnT  = "RespawnT",     -- 倒地剩余复活秒数（HUD/雪人头顶倒计时用；0 = 未倒地）
}

-- 阵营配色
Settings.CampColor = {
    [1] = { 0.27, 0.55, 0.96 },
    [2] = { 0.94, 0.35, 0.35 },
    [3] = { 0.95, 0.80, 0.25 },
}

-- ----------------------------------------------------------------------------
-- 排位赛：段位 / 积分 / 连胜 / 赛季（数值集中在本表，逻辑见 game/Ranked.lua）
-- ----------------------------------------------------------------------------
Settings.Ranked = {
    InitialPoints = 1000,
    WinDelta = 24,
    LossDelta = -18,
    StreakBonus = 4,
    StreakMax = 5,
    ProtectionPoints = 100,
    SeasonDays = 30,
    Tiers = {
        { id = "bronze",   name = "青铜", minPoints = 0,    color = { 176, 128, 86, 255 } },
        { id = "silver",   name = "白银", minPoints = 1000, color = { 176, 196, 214, 255 } },
        { id = "gold",     name = "黄金", minPoints = 1300, color = { 255, 205, 80, 255 } },
        { id = "platinum", name = "铂金", minPoints = 1600, color = { 126, 226, 214, 255 } },
        { id = "diamond",  name = "钻石", minPoints = 1900, color = { 132, 198, 255, 255 } },
        { id = "master",   name = "大师", minPoints = 2200, color = { 255, 132, 200, 255 } },
    },
}

-- ----------------------------------------------------------------------------
-- 排位奖励与货币价值（纯本地养成；不改角色数值 / 对局平衡）
-- 奖励全部经 game/RewardService.lua 计算、Profile.GrantReward 幂等发放。
-- 限定皮肤挂在现有皮肤 id 上，不新造贴图。
-- ----------------------------------------------------------------------------
Settings.Rewards = {
    Tiers = {
        { id = "bronze",    name = "青铜", rank = 0 },
        { id = "silver",    name = "白银", rank = 1 },
        { id = "gold",      name = "黄金", rank = 2 },
        { id = "platinum",  name = "铂金", rank = 3 },
        { id = "diamond",   name = "钻石", rank = 4 },
        { id = "master",    name = "大师", rank = 5 },
    },
    Match = {
        bronze   = { win = { coins = 30, diamonds = 2 }, lose = { coins = 12, diamonds = 1 } },
        silver   = { win = { coins = 40, diamonds = 2 }, lose = { coins = 15, diamonds = 1 } },
        gold     = { win = { coins = 50, diamonds = 3 }, lose = { coins = 18, diamonds = 1 } },
        platinum = { win = { coins = 60, diamonds = 3 }, lose = { coins = 22, diamonds = 1 } },
        diamond  = { win = { coins = 75, diamonds = 4 }, lose = { coins = 26, diamonds = 2 } },
        master   = { win = { coins = 90, diamonds = 5 }, lose = { coins = 30, diamonds = 2 } },
    },
    Promotion = {
        silver   = { coins = 60,  diamonds = 3,  items = {} },
        gold     = { coins = 100, diamonds = 5,  items = { { kind = "skin", id = "baitong_gold" } } },
        platinum = { coins = 150, diamonds = 7,  items = { { kind = "skin", id = "buding_berry" } } },
        diamond  = { coins = 220, diamonds = 10, items = { { kind = "skin", id = "qiezi_flame" } } },
        master   = { coins = 300, diamonds = 15, items = { { kind = "skin", id = "mogu_starry" } } },
    },
    -- 赛季结算：赛季结束按最终段位发一次，入口 Profile.ClaimSeasonReward(now)，
    -- 幂等键 = 赛季号 + 段位（RewardService.SeasonReward 拼键），同一赛季只发一次。
    Season = {
        bronze   = { coins = 40,  diamonds = 2,  items = {} },
        silver   = { coins = 70,  diamonds = 3,  items = {} },
        gold     = { coins = 110, diamonds = 5,  items = {} },
        platinum = { coins = 160, diamonds = 7,  items = { { kind = "skin", id = "fantuan_salmon" } } },
        diamond  = { coins = 230, diamonds = 10, items = { { kind = "skin", id = "taozi_mint" } } },
        master   = { coins = 320, diamonds = 15, items = { { kind = "skin", id = "xueren_moon" } } },
    },
    Exchange = {
        CoinsPerDiamond = 40,
        MinDiamondPack = 1,
        DailyDiamonds = 10,
        WeeklyDiamonds = 50,
    },
}

-- ----------------------------------------------------------------------------
-- 音效反馈：排位/升级/兑换/天梯榜等场景的叠加音效规格（素材见 scripts/core/Sfx.lua 注册表）。
-- 条目字段：sound=已注册素材名，gain=音量，pitch=音高倍率，delay=延迟秒；extra=第二层叠加音效（可空）。
-- ----------------------------------------------------------------------------
Settings.Sfx = {
    TierUp = {
        sound = "sfx_cheer", gain = 0.90, pitch = 1.00, delay = 0,
        extra = { sound = "sfx_score", gain = 0.75, pitch = 1.05, delay = 0.12 },
    },
    TierDown = {
        sound = "sfx_lose", gain = 0.80, pitch = 1.00, delay = 0,
        extra = { sound = "sfx_pop", gain = 0.50, pitch = 0.70, delay = 0.10 },
    },
    TierSame = {
        sound = "ui_click", gain = 0.55, pitch = 1.00, delay = 0,
    },
    LevelUp = {
        sound = "sfx_score", gain = 0.75, pitch = 1.05, delay = 0,
        extra = { sound = "sfx_charge_full", gain = 0.70, pitch = 1.10, delay = 0.12 },
    },
    ExchangeSuccess = {
        sound = "sfx_deposit", gain = 0.80, pitch = 1.05, delay = 0,
        extra = { sound = "ui_confirm", gain = 0.55, pitch = 1.10, delay = 0.10 },
    },
    LeaderboardRefresh = {
        sound = "ui_click", gain = 0.50, pitch = 1.00, delay = 0,
    },
    -- 上榜提示：不用 sfx_cheer（max=1，会与升段/胜利欢呼抢同一声道），改用成就提示音
    LeaderboardRank = {
        sound = "ui_reward", gain = 0.78, pitch = 1.05, delay = 0,
        extra = { sound = "sfx_pop", gain = 0.60, pitch = 1.30, delay = 0.10 },
    },
}

-- ----------------------------------------------------------------------------
-- 结算面板表现：排位升/掉段高亮闪烁与升级徽章的配色、节奏（纯表现层，不改玩法数值）。
-- ----------------------------------------------------------------------------
Settings.Result = {
    TierUpColor = { 255, 176, 32 },   -- 升段：金色高亮
    TierDownColor = { 232, 74, 88 },  -- 掉段：红色高亮
    TierSameColor = { 54, 84, 144 },  -- 段位不变 / 生涯段：中性深蓝
    LevelUpColor = { 255, 196, 40 },  -- 升级徽章：亮金
    BlinkSpeed = 6.0,                 -- 升/掉段闪烁频率（次/秒级角频率）
    BlinkMinAlpha = 170,              -- 闪烁最低不透明度 0..255
    BlinkMaxAlpha = 255,              -- 闪烁最高不透明度 0..255
    GlowRadius = 120,                 -- 升/掉段行后光晕半径（基准像素）
}

-- ----------------------------------------------------------------------------
-- 单挑（1v1 Duel）专用对局参数：节奏比 3v3 更快。字段与 Settings.Match 对齐，
-- Sim 按当前模式取对应配置；搬运/雪球/命中/物理等未覆盖项仍沿用全局表。
-- ----------------------------------------------------------------------------
Settings.Duel = {
    PerTeam = 1,               -- 每方人数
    Duration = 60.0,           -- 单局时长（秒）
    CountdownTime = 3.0,       -- 开局 3-2-1
    StartHatsPerBase = 4,      -- 双方初始帽子
    MaxNeutralHats = 2,        -- 场上中立帽上限
    NeutralSpawnInterval = 8.0,
    EmptyBaseGrace = 6.0,
    SuddenDeathTime = 20.0,
}

-- ----------------------------------------------------------------------------
-- 乱斗（Brawl）专用对局参数：3 分钟自由找帽戴帽，受击只掉 1 顶，时间到按队伍佩戴帽数结算
-- 与 Settings.Duel 一样字段对齐 Settings.Match；没有基地，帽子悬空上下浮动刷新
-- ----------------------------------------------------------------------------
Settings.Brawl = {
    PerTeam = 3,               -- 3v3 乱斗
    Duration = 180.0,          -- 3 分钟后看最终结果
    CountdownTime = 3.0,
    StartHatsPerBase = 0,      -- 无基地初始帽
    StartHats = 4,             -- 开局场上直接悬空 4 顶帽子
    MaxNeutralHats = 6,        -- 场上最多同时存在的散帽/悬空帽（稀疏一些）
    NeutralSpawnInterval = 3.0,-- 悬空帽刷新间隔（秒）
    EmptyBaseGrace = 99999.0,  -- 没有基地清空判负
    SuddenDeathTime = 20.0,    -- 平局加时（金帽定胜负）
    DropOnHit = 1,             -- 被雪球命中只掉 1 顶帽子
    HoverAmp = 0.28,           -- 悬空帽默认上下浮动幅度（米）
    HoverSpeed = 1.5,          -- 悬空帽默认上下浮动角速度（弧度/秒）
}

-- ----------------------------------------------------------------------------
-- 乱斗大地图（关卡几何与 Settings.Level 同结构；无基地，多级高低地面 + 平台 + 悬空帽刷新点）
-- 坐标系同标准图：X 向右、Y 向上；地面顶面 y≈-2.39；平台/台地最高约 +2.4
-- ----------------------------------------------------------------------------
Settings.BrawlMap = {
    -- 乱斗大地图（96px 瓦片整数倍：102.4 = 48 瓦片宽；镜头拉远到 orthoSize 5.6）
    Ground = { x = 0.0, y = -2.72, w = 102.4, h = 0.6666667 },   -- 顶面 -2.3867

    -- 高低台地（实心地面块；低台顶 -1.10 可从地面跳上，高台顶 +0.70 可从低台跳上）
    Grounds = {
        -- 西侧低台 / 高台（阶梯金字塔）
        { x = -31.0, y = -1.7433, w = 8.5333, h = 1.2867 },   -- 顶面 -1.10
        { x = -31.0, y = -0.8433, w = 4.2667, h = 3.0867 },   -- 顶面 +0.70
        -- 东侧低台 / 高台（镜像）
        { x =  31.0, y = -1.7433, w = 8.5333, h = 1.2867 },
        { x =  31.0, y = -0.8433, w = 4.2667, h = 3.0867 },
        -- 中央台地（顶面 -1.00，可跳上中央平台）
        { x =   0.0, y = -1.6933, w = 4.2667, h = 1.3867 },
    },

    -- 悬空平台（方块像素风绘制，见 PlatformsStyle="block"）：
    -- 全部按「地面单跳可上 ≤0.55 / 低台可上 ≤0.55+2.0 / 高台可上 ≤3.2」排成阶梯，
    -- 每个平台正上方都对应一个悬空帽刷新点（站上平台即可够到帽）
    Platforms = {
        { x =  -7.4, y =  0.075, w = 3.2, h = 0.45 },   -- 顶面 +0.30（地面单跳可上）
        { x =   7.4, y =  0.075, w = 3.2, h = 0.45 },
        { x = -16.8, y = -0.175, w = 3.2, h = 0.45 },   -- 顶面 +0.05（地面单跳可上）
        { x =  16.8, y = -0.175, w = 3.2, h = 0.45 },
        { x = -12.4, y =  1.275, w = 3.0, h = 0.45 },   -- 顶面 +1.50（从 ±7.4 / ±16.8 平台跳上）
        { x =  12.4, y =  1.275, w = 3.0, h = 0.45 },
        { x = -23.2, y =  0.975, w = 3.0, h = 0.45 },   -- 顶面 +1.20（从 ±16.8 平台 / 低台跳上）
        { x =  23.2, y =  0.975, w = 3.0, h = 0.45 },
        { x = -39.2, y =  1.975, w = 3.2, h = 0.45 },   -- 顶面 +2.20（从高台顶 +0.70 跳上）
        { x =  39.2, y =  1.975, w = 3.2, h = 0.45 },
        { x =   0.0, y =  1.475, w = 3.4, h = 0.45 },   -- 顶面 +1.70（从中央台地顶 -1.00 跳上）
    },
    PlatformsStyle = "block",

    Bases = {},   -- 乱斗没有基地
    Walls = {},

    EdgeWalls = {
        { x = -51.7, y = 3.5, w = 1.0, h = 18.0 },
        { x =  51.7, y = 3.5, w = 1.0, h = 18.0 },
    },

    CameraBounds = { leftEdge = -51.2, rightEdge = 51.2 },

    Spawns = {
        [1] = { x = -44.0, y = -1.650 },
        [2] = { x =  44.0, y = -1.650 },
    },
    TeamSpawns = {
        [1] = { { x = -45.3, y = -1.65 }, { x = -44.1, y = -1.65 }, { x = -42.9, y = -1.65 } },
        [2] = { { x =  45.3, y = -1.65 }, { x =  44.1, y = -1.65 }, { x =  42.9, y = -1.65 } },
    },

    -- 悬空帽刷新点：与上方 Platforms 一一对应，x = 平台中心，y = 平台顶面 + 1.55
    -- （站在平台上时帽心距角色中心 0.5~1.1，拾取半径 1.5 内够得到；没上平台够不到）
    HatSpawns = {
        { x = -39.2, y = 3.75, amp = 0.26, speed = 1.5, phase = 0.3 },   -- 上方 +2.20 平台
        { x =  39.2, y = 3.75, amp = 0.26, speed = 1.6, phase = 2.2 },
        { x = -23.2, y = 2.75, amp = 0.28, speed = 1.4, phase = 1.1 },   -- 上方 +1.20 平台
        { x =  23.2, y = 2.75, amp = 0.28, speed = 1.7, phase = 3.0 },
        { x = -12.4, y = 3.05, amp = 0.26, speed = 1.5, phase = 2.0 },   -- 上方 +1.50 平台
        { x =  12.4, y = 3.05, amp = 0.26, speed = 1.4, phase = 0.6 },
        { x =  -7.4, y = 1.85, amp = 0.28, speed = 1.6, phase = 2.6 },   -- 上方 +0.30 平台
        { x =   7.4, y = 1.85, amp = 0.28, speed = 1.5, phase = 4.0 },
        { x = -16.8, y = 1.60, amp = 0.28, speed = 1.7, phase = 0.9 },   -- 上方 +0.05 平台
        { x =  16.8, y = 1.60, amp = 0.28, speed = 1.6, phase = 3.5 },
        { x =   0.0, y = 3.25, amp = 0.30, speed = 1.8, phase = 1.5 },   -- 上方 +1.70 中央平台
    },
    NeutralSpawns = {
        { x = -44.0, y = -0.40, amp = 0.28, speed = 1.5, phase = 0.0 },
        { x =   0.0, y =  3.25, amp = 0.30, speed = 1.8, phase = 1.5 },
        { x =  44.0, y = -0.40, amp = 0.28, speed = 1.5, phase = 1.0 },
    },

    -- 平局加时金帽：悬空在中央最高平台正上方（+1.70 + 1.55）
    SuddenHat = { x = 0.0, y = 3.25, amp = 0.30, speed = 1.8, phase = 0.0 },

    -- 相机拉远：orthoSize 4.4 → 5.6（纵向视野 8.8 → 11.2，横向约 15.6 → 19.9）
    Camera = { y = 0.60, orthoSize = 5.6, followSpeed = 26.0 },
    Backdrop = { x = 0.0, y = 0.01, w = 16.4, h = 9.225, parallax = 0.06 },
}

-- ----------------------------------------------------------------------------
-- 新手教程关卡（走路 → 丢雪球 → 带一顶圣诞帽回己方基地入库）
-- 教程局 AI 待机不干扰；世界坐标单位为米（与 Map 一致）
-- ----------------------------------------------------------------------------
Settings.Tutorial = {
    Steps = 3,                 -- 教学步数：1 走路 / 2 丢雪球 / 3 带帽回家（完成后展示完毕提示）
    WalkDistance = 4.0,        -- 朝中场走出这么远算完成「走路」
    WalkMarkerAhead = 4.6,     -- 金色走路标记放在出生点朝中场多远处
    ThrowMarkerAhead = 9.0,    -- 靶心放在出生点朝中场多远处
    ThrowMarkerHeight = 1.6,   -- 靶心离地高度
    DoneShowTime = 3.0,        -- 「教程完成」提示停留秒数，之后收起引导
    CompleteBannerTime = 1.8,  -- 完成横幅停留秒数
    MarkerMargin = 72,         -- 目标在屏幕外时边缘箭头的留边（屏幕像素）
}

-- ----------------------------------------------------------------------------
-- 头像框表：6 款程序化生成（72x72，内孔 64x64，外圈 4px）
-- default 免费；price 金币购买；minLevel 需等级系统授予
-- ----------------------------------------------------------------------------
Settings.AvatarFrames = {
    { id = "wood",    name = "原木框", path = "image/ui/frame_wood.png",    rarity = "common",    default = true, desc = "默认头像框" },
    { id = "bronze",  name = "青铜框", path = "image/ui/frame_bronze.png", rarity = "common",    price = 200,    desc = "金币商店购买" },
    { id = "silver",  name = "白银框", path = "image/ui/frame_silver.png", rarity = "rare",      minLevel = 3,  desc = "等级达到 3 级" },
    { id = "gold",    name = "黄金框", path = "image/ui/frame_gold.png",    rarity = "rare",      minLevel = 6,  desc = "等级达到 6 级" },
    { id = "diamond", name = "钻石框", path = "image/ui/frame_diamond.png", rarity = "epic",      minLevel = 10, desc = "等级达到 10 级" },
    { id = "master",  name = "大师框", path = "image/ui/frame_master.png",  rarity = "legendary", minLevel = 15, desc = "等级达到 15 级" },
}

-- ----------------------------------------------------------------------------
-- 联机外观同步（纯表现：段位徽章 / 头像框 / 皮肤；客户端上报值只用于显示，
-- 不参与任何对局结算，不影响角色数值与平衡）
-- 头像框贴图路径规则：image/ui/frame_<id>.png（72x72，内孔 64x64，外圈 4px），
-- 复用上面的 Settings.FramePortraitPath；这里只放绘制尺寸与排版数值。
-- ----------------------------------------------------------------------------
Settings.Appearance = {
    FrameWorldSize = 0.52,    -- 头顶头像框世界尺寸（与帽子 DrawScale 后的视觉尺寸同档，不大于帽子）
    FrameBadgeGap = 4,        -- 头像框与徽章行的垂直间距（屏幕像素）
    BadgeBlockSize = 10,      -- 段位徽章左侧小色块边长（屏幕像素）
    BadgeFontSize = 12,       -- 段位名文字字号（屏幕像素）
    BadgeGap = 4,             -- 色块与段位名间距（屏幕像素）
}

---@param frameId string|nil
---@return table|nil
function Settings.FindFrame(frameId)
    if type(frameId) ~= "string" then return nil end
    for _, f in ipairs(Settings.AvatarFrames) do
        if f.id == frameId then return f end
    end
    return nil
end

--- 头像框图路径（72x72）
---@param frameId string
---@return string
function Settings.FramePortraitPath(frameId)
    return "image/ui/frame_" .. tostring(frameId) .. ".png"
end
return Settings
