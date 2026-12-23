-- ============================================================================
-- Text.lua — 界面文案集中配置（HUD / Menu / 联机提示共用）
-- 修改文案只需改这里；带格式的条目提供统一 string.format 模板。
-- ============================================================================

local Text = {}

-- ============================================================================
-- 经济闭环盘点（注释，无运行时开销；所有数值以 config/Settings.lua 为准）
--
-- 【金币来源】
--   1. 对战结算（Settings.Economy）：参与奖 MatchBase 10；获胜 WinBonus 20；
--      入库 PerDeposit 3/顶；抢帽 PerSteal 1/顶；雪球命中 PerHit 1/次；单局封顶 MaxReward 120。
--   2. 排位单局奖励（Settings.Rewards.Match）：按段位胜负额外发放金币（青铜胜 30 … 大师胜 90）。
--   3. 幸运转盘（Settings.Wheel）：金币扇区 20/30/60/80；抽到已拥有付费皮肤按「档位价格 × 10%」折算金币。
--   4. 钻石兑金币（Settings.Rewards.Exchange）：1 钻石 = 40 金币。
--   5. 晋升奖励 / 赛季结算奖励（Settings.Rewards.Promotion / Season）。
--   6. 激励视频广告（config/Ads.lua）：金币位 +200；结算位本局结算金币 ×2；每日所有广告位合计上限 10 次。
--
-- 【金币消耗】
--   1. 付费皮肤：按档位定价 普通 600 / 稀有 1200 / 史诗 2400 / 传说 4800（Settings.SkinTiers，经典皮肤免费）。
--   2. 青铜头像框：200 金币（Settings.AvatarFrames）；白银/黄金/钻石/大师框等级解锁。
--
-- 【钻石来源】
--   1. 对战结算（Settings.Economy）：DiamondBase 1/局，获胜 DiamondWinBonus +1；单局封顶 MaxDiamondReward 4。
--   2. 幸运转盘：1/3/5 钻石扇区（权重 4/2/1，合计 7）。
--   3. 晋升奖励 / 赛季结算奖励按段位一次性发放钻石。
--
-- 【钻石消耗】
--   1. 幸运转盘：单抽 2 钻石，十连 18 钻石。
--   2. 钻石兑金币（单向；每日上限 10 钻、每周 50 钻）；金币不能换回钻石。
--
-- 【关键结论（按当前数值）】
--   · 单局金币：败局约 19（入库 2 / 抢帽 1 / 命中 2 口径），胜局约 39；50% 胜率平均约 29 金币/局。
--   · 最贵皮肤 80 金币：平均约 3 局、保守打法约 5 局、顺风胜局约 2 局；60 金币皮肤平均约 3 局。
--   · 青铜头像框 200 金币：平均约 7 局、保守约 11 局、顺风胜局约 5 局。
--   · 钻石每局仅 1~2 个；转盘钻石扇区权重占比约 7%，期望每抽约 0.15 钻，钻石整体偏稀缺。
-- ============================================================================

-- 标题 / 菜单
Text.gameTitle = "圣诞帽大作战"
Text.subtitle = "抢帽对战，90 秒，基地里帽子多的一方获胜"
Text.controlsShort = "移动 WASD，跳跃 空格，蓄力投掷 鼠标左键"
Text.controlsShortMobile = "左下摇杆移动，跳跃键，右侧摇杆瞄准，雪球键蓄力投掷"
Text.helpTitle = "3 秒上手"
Text.helpButton = "玩法说明"
Text.startButton = "AI 对战"
Text.homePickEntryButton = "选角与模式"
Text.homeModeBtnBrawl = "乱斗"
Text.homeModeBtnDuel = "单挑"
Text.homeModeBtnSolo = "AI 对战"
Text.homeModeBtnRanked = "排位赛"
Text.homeModeBtnFriend = "好友房"
Text.homeModeTitle = "选择模式"
-- 好友房（房号分享邀请，模式与 AI 数由房主设定）
Text.friendRoomTitle = "好友房"
Text.friendRoomCreate = "创建房间"
Text.friendRoomJoin = "加入房间"
Text.friendRoomLeave = "离开房间"
Text.friendRoomReturnLobby = "返回大厅"
Text.friendRoomDedicatedTitle = "好友房 · 赛前准备"
Text.friendRoomDedicatedTip = "全房已进入同一专属服务器，房号邀请在平台大厅已完成。房主选好模式与 AI 人数后开局，其余人随机分配角色。"
Text.friendRoomJoining = "正在进入好友房准备室…"
Text.friendRoomStart = "开始游戏"
Text.friendRoomWaitHost = "等待房主开始…"
Text.friendRoomCodeFormat = "房号：%s"
Text.friendRoomModeFormat = "模式：%s"
Text.friendRoomBotsFormat = "AI 数量：%d"
Text.friendRoomMembersFormat = "房间玩家（%d/%d）：%s"
Text.friendRoomInviteTip = "把房号发给好友，好友点「好友房」输入房号即可加入"
Text.friendRoomCodePlaceholder = "输入 4 位房号"
Text.friendRoomCodeHint = "房号应为 4 位数字"
Text.friendRoomListTitle = "可加入的房间"
Text.friendRoomListEmpty = "暂无房间，可先创建一个"
Text.friendRoomRefresh = "刷新列表"
Text.friendRoomModeTeam = "3v3 团队"
Text.friendRoomModeDuel = "单挑 1v1"
Text.friendRoomModeBrawl = "乱斗 3v3"
Text.friendRoomModeCycle = "模式：%s（点击切换）"
Text.friendRoomBotsMinus = "AI -"
Text.friendRoomBotsPlus = "AI +"
Text.leaderboardButton = "排行榜"
-- 主界面（球球大作战风：实时 AI 演示对局铺满背景，玩家信息/大按钮/快捷坞悬浮其上）
Text.homeNickname = "雪帽小将"
Text.homeCharFormat = "当前角色：%s"
Text.homeModeSoloFormat = "人机对战（AI %s）"
Text.homeModeOnline = "联机匹配"
Text.homeModeRankedFormat = "排位赛（%s，%d 分）"
Text.homeModeDuel = "单挑 1v1，60 秒，每方 4 帽"
Text.homeSubtitleDuel = "1v1 单挑，60 秒，基地里帽子多的一方获胜"
Text.modeButtonDuel = "模式：单挑 1v1"
Text.startDuelButton = "开始单挑"
Text.homeModeBrawl = "乱斗，180 秒，找帽戴帽"
Text.homeSubtitleBrawl = "乱斗，180 秒，场上找帽戴上，被打掉 1 顶，时间到佩戴帽多的一方获胜"
Text.modeButtonBrawl = "模式：乱斗"
Text.startBrawlButton = "开始乱斗"
Text.gotIt = "知道了"
Text.pauseButton = "暂停"
Text.pausedTitle = "已暂停"
Text.menuSettingsButton = "设置"
Text.menuSettingsButtonMuted = "设置（静音）"
Text.menuExitButton = "退出游戏"
Text.settingsTitle = "设置"
Text.settingsDone = "完成"
Text.exitConfirmTitle = "退出游戏？"
Text.exitConfirmHint = "确定要退出《圣诞帽大作战》吗？"
Text.exitCancel = "取消"
Text.resumeButton = "继续游戏"
Text.backToSelect = "返回选角"
Text.againButton = "再来一局"
Text.changeCharButton = "换角色"
Text.quickRestartHint = "按 R 快速再来一局"
Text.pauseHint = "按 P / Esc 也可继续"
Text.muteLabel = "静音开关"
Text.musicLabel = "背景音乐开关"
Text.pauseControls = "操作说明：WASD / 左下摇杆移动；空格 / 跳跃按钮起跳；按住鼠标左键或 J / 雪球按钮蓄力（雪球立刻出现），鼠标或右侧摇杆瞄准，松开投掷；0.1 秒内松手雪球会在手里炸开。"

-- 设置文本（%d 为音量，%s 为难度名）
Text.volumeFormat = "主音量：%d%%"
Text.volumeMutedFormat = "主音量：%d%%（已静音）"
Text.difficultyMenuFormat = "AI 难度：%s（点击切换）"
Text.difficultyHudFormat = "AI 难度：%s"

-- 对战模式 / 匹配
Text.modeSoloShort = "人机对战"
Text.modeOnlineShort = "联机匹配"
Text.modeButtonSolo = "模式：人机对战"
Text.modeButtonOnline = "模式：联机匹配"
Text.modeButtonRanked = "模式：排位赛"
Text.modeHelpTitle = "对战模式说明"
Text.modeHelpLinesSolo = {
    "人机对战（当前）：本机 1 名玩家 + 5 个 AI，可在选角页切换 AI 难度（简单/普通/困难）。",
    "联机匹配：真人玩家优先进入同一房间；满 6 名真人立即开局，等待超过 30 秒自动用 AI 补满空位并开局。",
    "局域网联机：当前平台不提供局域网直连入口，联机对战通过平台联机入口在线匹配。",
    "当前为单机启动：要玩联机匹配，请从 TapTap 制造的联机入口进入游戏。",
}
Text.modeHelpLinesOnline = {
    "联机匹配（当前）：与在线真人玩家同房对战，空位由 AI 补齐；AI 固定普通难度。",
    "匹配规则：点击开始匹配后等待真人加入；满 6 名真人立即开局，超过 30 秒自动匹配 AI 补满并开始对局。",
    "局域网联机：当前平台不提供局域网直连入口，联机对战通过平台联机入口在线匹配。",
    "联机对局不提供本地暂停（避免卡住其他玩家）；结算后可再来一局或返回换角色。",
}
Text.modeHelpLinesRanked = {
    "排位赛（当前）：按段位积分匹配对战，胜利加排位分，赛季结束按最终段位发放结算奖励。",
    "当前在线人数较少或段位较低时，优先安排本地 AI 对战（不计排位分）；钻石及以上段位强制联机匹配。",
    "当前为单机启动：联机排位需从 TapTap 制造的联机入口进入游戏。",
}
Text.modeHelpClose = "知道了"
Text.startMatchButton = "开始匹配"
Text.startRankedButton = "开始排位"
Text.rankButton = "排位赛"
Text.rankedResultFormat = "段位：%s（%+d 分）%s"
Text.rankedTierUp = " ↑ 升段！"
Text.rankedTierDown = " ↓ 掉段"
Text.rankedTierSame = ""
Text.rankedRewardFormat = "排位奖励：金币 +%d，钻石 +%d"
Text.rankedPromoFormat = "晋升奖励：金币 +%d，钻石 +%d%s"
Text.exchangeRateFormat = "1 钻石 = %d 金币（今日剩 %d，本周剩 %d）"

-- 赛季 / 段位（赛季结算奖励：赛季结束按最终段位发一次，幂等不重复领取）
Text.seasonPanelTitle = "赛季奖励"
Text.seasonEndTitle = "赛季结算"
Text.seasonResultFormat = "赛季结束：最终段位 %s，金币 +%d，钻石 +%d%s"
Text.seasonRewardFormat = "赛季结算奖励：金币 +%d，钻石 +%d"
Text.seasonItemFormat = "，皮肤：%s"
Text.seasonClaimedTag = "已领取"
Text.seasonActiveHint = "本赛季进行中，赛季结束后按最终段位发放结算奖励"
Text.seasonPendingHint = "上一赛季结算奖励待领取"
Text.seasonRemainingFormat = "赛季剩余 %d 天"
Text.tierDescBronze = "青铜：排位入门段位，熟悉规则与角色特长"
Text.tierDescSilver = "白银：稳定发挥，能配合队友搬运与防守"
Text.tierDescGold = "黄金：队伍中的可靠输出，走位与投掷判断到位"
Text.tierDescPlatinum = "铂金：具备配合意识，能主动抢帽与护家"
Text.tierDescDiamond = "钻石：高水平对局者，操作与决策较为成熟"
Text.tierDescMaster = "大师：排行榜顶尖玩家，全队核心战力"

-- 金币 / 钻石获取途径说明
Text.coinSourcesTitle = "金币获取途径"
Text.coinSourcesLines = {
    "对战结算：参与奖 10 金币，所在队伍获胜额外 +20 金币",
    "入库帽子每顶 +3 金币，抢到帽子每顶 +1 金币，雪球命中每次 +1 金币",
    "幸运转盘：金币扇区（20/30/60/80 金币），集齐皮肤后重复皮肤折算 120 金币",
    "钻石兑换：1 钻石 = 40 金币（每日限 10 钻、每周限 50 钻）",
    "段位晋升与赛季结算：按段位一次性发放金币与钻石奖励",
}
Text.diamondSourcesTitle = "钻石获取途径"
Text.diamondSourcesLines = {
    "对战结算：每局必得 1 钻石，获胜再 +1 钻石（单局封顶 4 钻）",
    "幸运转盘：1/3/5 钻石扇区（权重合计 7，约占 7%）",
    "段位晋升与赛季结算：按段位一次性发放钻石奖励",
    "钻石主要用于幸运转盘抽奖；钻石兑金币为单向兑换，不支持金币换回钻石",
}

-- BP 选角界面（只选不Ban；可重复选，同角色不同颜色；自己的席位顶部有箭头）
Text.bpTitle = "选择角色"
Text.bpTag = "只选不Ban，可重复选"
Text.bpBlueTeam = "蓝方（我方）"
Text.bpRedTeam = "红方（敌方）"
Text.bpYou = "你"
Text.bpPickTitle = "选择你的角色"
Text.bpPickHint = "可重复，同角色不同颜色"
Text.bpBack = "返回"
Text.bpConfirm = "确认选择，开始对局"
Text.bpConfirmOnline = "确认选择，开始匹配"

Text.matchmakingTitle = "匹配中…"
Text.matchmakingFormat = "已等待 %d / %d 秒，当前真人 %d 人"
Text.matchmakingHintFormat = "满 6 名真人立即开局；超过 %d 秒将自动匹配 AI 补满空位并开始对局"
Text.matchmakingNow = "立即人机开局"
Text.matchmakingCancel = "取消匹配"

-- 金币 / 钻石与商店、转盘
Text.shopButtonFormat = "商店：%d 金币"
Text.shopTitle = "角色商店"
Text.shopSectionOwned = "已拥有"
Text.shopSectionUnowned = "未拥有"
Text.shopSectionFormat = "%s（%d）"
Text.shopTabSkins = "角色皮肤"
Text.shopTabWheel = "幸运转盘"
Text.shopCoinsFormat = "金币：%d"
Text.shopDiamondsFormat = "钻石：%d"
Text.shopScrollHint = "上下滑动查看更多"
Text.shopClose = "关闭"
Text.shopEquippedFormat = "已装备：%s"
Text.shopBoughtFormat = "购买成功并已装备：%s（-%d 金币）"
Text.shopInsufficientFormat = "金币不足，还差 %d 金币"
Text.shopInsufficientDiamondsFormat = "钻石不足，还差 %d 钻石（每局对战都能获得钻石）"
Text.shopOwnedTag = "已拥有"
Text.shopPriceFormat = "%s %d金币"
Text.shopEquippedPrefix = "▶ "
Text.shopUnknownSkin = "未知皮肤"
Text.shopWheelTitle = "幸运转盘"
Text.shopWheelHint = "抽角色皮肤 / 金币 / 钻石"
Text.shopWheelSpinFormat = "抽一次（%d 钻石）"
Text.shopWheelSpin10Format = "十连抽（%d 钻石）"
Text.shopWheelSkinFormat = "抽中皮肤：%s"
Text.shopWheelCoinsFormat = "抽中 %d 金币"
Text.shopWheelDiamondsFormat = "抽中 %d 钻石"
Text.shopWheel10Format = "十连抽：皮肤×%d，金币+%d，钻石+%d"
Text.shopWheelDupFormat = "重复皮肤折算 %d 金币"
Text.soloModeHint = "当前为单机启动：联机匹配需从平台联机入口进入（点击模式按钮查看说明）"
Text.rewardFormat = "本局金币 +%d（当前共 %d 金币）"
Text.rewardDiamondFormat = "钻石 +%d（当前共 %d 钻石）"
Text.levelUpFormat = "Lv.%d ↑"

-- 新手教程关卡（走路 → 丢雪球 → 带一顶圣诞帽回家；由帮助面板或首次启动进入）
Text.helpTutorialButton = "新手教程"
Text.tutStepFormat = "新手教程 %d/%d：%s"
Text.tutWalk = "用 WASD / 左下摇杆走向金色标记"
Text.tutThrow = "按住鼠标左键 / 雪球键蓄力，松开朝靶心投出雪球"
Text.tutGetHat = "去对面基地，碰到圣诞帽就能背上"
Text.tutCarryBack = "带着圣诞帽跑回己方基地入库"
Text.tutDone = "教程完成！去抢更多圣诞帽吧"
Text.tutCompleteBanner = "教程完成！"

-- 玩法说明正文（首局自动弹出 / 选角页可随时重看；精简为 3 行：目标 / 操作 / 技巧）
Text.helpLines = {
    "目标：冲到对面基地碰到帽子就自动背上，再跑回己方基地入库；90 秒结束时基地帽子多的一方获胜，清空对手基地直接获胜。",
    "操作：WASD / 左下摇杆移动，空格 / 跳键跳跃，按住 J 或鼠标左键 / 雪球键蓄力，松手投掷（触屏用右侧摇杆瞄准）。",
    "技巧：背的帽子越多跑得越慢，被雪球砸中会眩晕掉帽；10 个角色各有特长（选角页可看特性）。",
}
-- 3 秒上手（按平台显示专属操作插画：桌面=键帽/鼠标，移动端=摇杆/按钮）
-- 上方目标/抢帽/入库改为分页翻页展示；翻到最后一页主按钮变成「新手教程」直接进新手关卡
Text.helpGoal = "抢对面基地的圣诞帽背回己方基地入库；90 秒帽子多者获胜。"
Text.helpTip = "背帽越多跑得越慢，被雪球砸中会掉帽，10 个角色各有特长"
Text.helpPageTitleGoal = "目标"
Text.helpPageGoal = Text.helpGoal
Text.helpPageTitleSteal = "抢帽"
Text.helpPageSteal = "跑到对面基地，碰到圣诞帽就会自动背上；背帽越多跑得越慢，被雪球砸中会掉帽。"
Text.helpPageTitleHome = "入库"
Text.helpPageHome = "把背上的帽子带回己方基地会自动入库；90 秒打平进加时赛，抢金帽入库定胜负。"
Text.helpPrev = "上一页"
Text.helpNext = "下一页"
Text.helpPageFormat = "%d / %d"
Text.helpControlsHeading = "操作"
Text.helpDesktopMove = "移动"
Text.helpDesktopJump = "跳跃"
Text.helpDesktopAttack = "按住蓄力，松手投掷\n鼠标方向瞄准"
Text.helpMobileMove = "移动"
Text.helpMobileAim = "瞄准"
Text.helpMobileJump = "跳跃"
Text.helpMobileAttack = "按住蓄力，松手投掷"

-- 联机阻断面板
Text.offlineDefault = "与服务器断开连接"
Text.offlineHint = "请检查网络后重新打开游戏；对局进度可能无法恢复。"
Text.exitButton = "退出游戏"
Text.versionMismatchFallback = "客户端与服务器版本不一致，请刷新页面或更新游戏后重试。"
Text.versionMismatchFormat = "客户端与服务器版本不一致（客户端 v%s / 服务器 v%s），请刷新页面或更新游戏后重试。"
Text.connectTimeout = "无法连接服务器，请检查网络后重试。"
Text.offlineTimeout = "连接服务器超时，已断开连接。"
Text.reconnectingFormat = "与服务器断开连接，正在等待重连…（%.0f 秒）"
Text.noticePlayerOffline = "有玩家掉线，暂由 AI 接管"
Text.noticePlayerOnline = "玩家已重新连接"
Text.noticePlayerLeft = "玩家离开，已由 AI 接管"

-- 对局内 Hud
Text.bannerReady = "准备！"
Text.bannerGo = "开始！"
Text.bannerSudden = "加时：金帽"
Text.introHint = "抢对面的帽子 → 背回己方基地入库 → 90 秒帽子多者胜"
Text.introHintBrawl = "找悬空的帽子戴上 → 被打会掉 1 顶 → 180 秒佩戴帽子多者胜"
Text.suddenPrefix = "加时 "
-- 局内生命 / 倒地复活 HUD
Text.hudHpLabel = "生命"
Text.hudHpFormat = "%d/%d"
Text.hudRespawnLabel = "复活中"
Text.hudRespawnSecondsFormat = "%.1fs"
Text.hudInvulnLabel = "无敌"
Text.hudInvulnSecondsFormat = "无敌 %.1fs"
Text.hudDownTitle = "倒地了！"
Text.hudDownCountdownFormat = "%.1f 秒后复活"
Text.hudDownSub = "帽子已掉在原地 · 将在己方基地满血复活"
Text.hudRespawnWorldFormat = "复活 %.1fs"
Text.reasonClean = "获胜原因：清空对手基地全部帽子"
Text.reasonSudden = "获胜原因：加时赛抢到金帽并入库"
Text.reasonScore = "获胜原因：90 秒结束，基地帽子更多"
-- 结算卡片上的短标签（视觉优先：只留关键词，不再用整句说明）
Text.reasonScoreShort = "90 秒结束"
Text.reasonCleanShort = "清空对手"
Text.reasonSuddenShort = "加时金帽"
Text.reasonBrawlShort = "乱斗时间到"
Text.reasonBrawl = "获胜原因：180 秒乱斗结束，佩戴帽子更多"
Text.resultMvpTag = "MVP"
Text.resultYouTag = "你"
Text.resultAiTag = "(AI)"
Text.winText = "你所在的队伍获胜！"
Text.loseText = "惜败，再来一局！"
Text.myStatsFormat = "我的战绩：抢帽 %d，入库 %d，命中 %d，被砸 %d"
Text.careerFormat = "生涯：%d 胜 %d 负，当前连胜 %d，最佳连胜 %d，单局最高入库 %d"
-- 生涯压缩格式：基础只写胜负，连胜/纪录为 0 时不显示，有纪录才追加
Text.careerShortFormat = "生涯 %d 胜 %d 负"
Text.careerStreakFormat = "当前连胜 %d"
Text.careerBestStreakFormat = "最佳连胜 %d"
Text.careerBestDepositFormat = "单局最高入库 %d"
Text.newBestStreak = "  新连胜纪录！"
Text.newBestDeposit = "  入库新纪录！"

-- 结算排行榜列名
Text.lbChar = "角色"
Text.lbStolen = "抢帽"
Text.lbDeposited = "入库"
Text.lbHits = "命中"
Text.lbHitTaken = "被砸"

-- 全服天梯榜（TapTap 云变量排行榜）
Text.leaderboardTitle = "全服天梯榜"
Text.leaderboardClose = "关闭"
Text.leaderboardLoading = "正在读取云端排行…"
Text.leaderboardEmpty = "本赛季还没有人上榜，快去打第一局"
Text.leaderboardFailed = "排行读取失败，请稍后重试"
Text.leaderboardUnavailable = "未登录 TapTap 账号，无法查看全服排行"
Text.leaderboardUnknownName = "匿名玩家"
Text.leaderboardStatusFormat = "前 %d 名，我的名次：%s"
Text.leaderboardNotRanked = "未上榜"

-- 钻石兑金币（排位面板内）
Text.exchangeButton = "用 5 钻石兑换 200 金币"
Text.exchangeInfoFormat = "钻石 %d，1 钻石 = %d 金币\n今日还可换 %d 钻 / 本周 %d 钻"
Text.exchangeOkFormat = "兑换成功：-%d 钻石，+%d 金币"
Text.exchangeFailFormat = "兑换失败：钻石不足或超出今日/本周额度"
Text.leaderboardRowFormat = "#%d  %s  %d 分  %d 胜"

-- 激励视频广告（config/Ads.lua；逻辑在 scripts/ads/Ads.lua）
Text.adsTitle = "看广告领奖励"
Text.adsRemainingFormat = "今日剩余 %d/%d 次"
Text.adsWatch = "看广告"
Text.adsPlaying = "广告播放中…"
Text.adsUnavailable = "广告暂不可用，稍后再试"
Text.adsLimitReached = "今日广告次数已用完（每天 %d 次）"
Text.adsFailed = "未完整观看广告，未发放奖励"
Text.adsRewardCoinsFormat = "广告奖励：+%d 金币"
Text.adsRewardDiamondsFormat = "广告奖励：+%d 钻石"
Text.adsRewardTicketFormat = "广告奖励：免费转盘 ×%d"
Text.adsRewardResultFormat = "广告奖励：本局结算金币 ×2（+%d）"
Text.adsCoinsButton = "看广告 +%d 金币"
Text.adsWheelButton = "看广告 免费抽一次"
Text.adsDiamondButton = "看广告 +%d 钻石"
Text.adsResultButton = "看广告 结算金币 ×2"
Text.adsResultClaimed = "本局已翻倍"
Text.adsTicketFormat = "免费转盘 ×%d"
Text.adsSpinFreeFormat = "免费抽一次（券 ×%d）"
Text.skinTierFormat = "%s"

-- 皮肤档位名（Settings.SkinTiers.name 的兜底副本，UI 可直接用 Settings.SkinTier(tier).name）
Text.tierClassic = "经典"
Text.tierCommon = "普通"
Text.tierRare = "稀有"
Text.tierEpic = "史诗"
Text.tierLegendary = "传说"
Text.skinFreeTag = "免费"

return Text
