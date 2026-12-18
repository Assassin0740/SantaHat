-- ============================================================================
-- Text.lua — 界面文案集中配置（HUD / Menu / 联机提示共用）
-- 修改文案只需改这里；带格式的条目提供统一 string.format 模板。
-- ============================================================================

local Text = {}

-- 标题 / 菜单
Text.gameTitle = "雪帽大作战"
Text.subtitle = "3v3 抢帽对战 · 90 秒 · 基地里帽子多的一方获胜"
Text.controlsShort = "移动 WASD/摇杆 · 跳跃 空格 · 蓄力投掷 J / 鼠标左键"
Text.helpTitle = "怎么玩《雪帽大作战》"
Text.helpButton = "玩法说明"
Text.startButton = "开始游戏"
-- 主界面（球球大作战风：实时 AI 演示对局铺满背景，玩家信息/大按钮/快捷坞悬浮其上）
Text.homeNickname = "雪帽小将"
Text.homeCharFormat = "当前角色 · %s"
Text.homeModeSoloFormat = "人机对战 · AI %s"
Text.homeModeOnline = "联机匹配 · 真人优先"
Text.gotIt = "知道了"
Text.pauseButton = "暂停"
Text.pausedTitle = "已暂停"
Text.menuSettingsButton = "设置"
Text.menuSettingsButtonMuted = "设置 · 静音"
Text.menuExitButton = "退出游戏"
Text.settingsTitle = "设置"
Text.settingsDone = "完成"
Text.exitConfirmTitle = "退出游戏？"
Text.exitConfirmHint = "确定要退出《雪帽大作战》吗？"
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
Text.modeHelpClose = "知道了"
Text.startMatchButton = "开始匹配（真人优先）"

-- BP 选角界面（只选不Ban；可重复选，同角色不同颜色；自己的席位顶部有箭头）
Text.bpTitle = "选择角色"
Text.bpTag = "只选不Ban · 可重复选"
Text.bpBlueTeam = "蓝方 · 我方"
Text.bpRedTeam = "红方 · 敌方"
Text.bpYou = "你"
Text.bpPickTitle = "选择你的角色"
Text.bpPickHint = "可重复 · 同角色不同颜色"
Text.bpBack = "返回"
Text.bpConfirm = "确认选择 · 开始对局"
Text.bpConfirmOnline = "确认选择 · 开始匹配"

Text.matchmakingTitle = "匹配中…"
Text.matchmakingFormat = "已等待 %d / %d 秒 · 当前真人 %d 人"
Text.matchmakingHintFormat = "满 6 名真人立即开局；超过 %d 秒将自动匹配 AI 补满空位并开始对局"
Text.matchmakingNow = "立即人机开局"
Text.matchmakingCancel = "取消匹配"

-- 金币与皮肤商店
Text.shopButtonFormat = "商店：%d 金币"
Text.shopTitle = "皮肤商店"
Text.shopCoinsFormat = "当前金币：%d"
Text.shopDesc = "完成对局获得金币：参与 +%d · 胜利 +%d · 每顶入库 +%d · 每顶抢帽 +%d · 每次命中 +%d。点击已拥有皮肤即可装备；付费皮肤附带专属圣诞帽外观（背上帽子自动换造型）。"
Text.shopClose = "关闭"
Text.shopEquippedFormat = "已装备：%s"
Text.shopBoughtFormat = "购买成功并已装备：%s（-%d 金币）"
Text.shopInsufficientFormat = "金币不足，还差 %d 金币（完成对局可获得金币）"
Text.shopOwnedTag = "已拥有"
Text.shopPriceFormat = "%s %d金币"
Text.shopEquippedPrefix = "▶ "
Text.shopUnknownSkin = "未知皮肤"
Text.soloModeHint = "当前为单机启动：联机匹配需从平台联机入口进入（点击模式按钮查看说明）"
Text.rewardFormat = "本局金币 +%d（当前共 %d 金币）"

-- 玩法说明正文（首局自动弹出 / 选角页可随时重看）
Text.helpLines = {
    "目标：去对面基地抢帽子，背回己方基地入库；90 秒结束时，基地里帽子多的一方获胜。",
    "① 碰到对方基地里的帽子就能背上，带回己方基地碰到基地即入库。",
    "② 先把对手基地的帽子清空，直接获胜。",
    "③ 平局进入加时：抢到金帽并成功入库的一方获胜。",
    "④ 背上的帽子越多跑得越慢；被雪球砸中会眩晕并掉帽。",
    "键鼠：WASD 移动 · 空格跳跃 · 按住鼠标左键或 J 蓄力（按下立刻出现雪球），鼠标瞄准，松开投掷；0.1 秒内松手雪球原地炸开。",
    "触屏：左下摇杆移动 · 右下「跳 / 雪球」按钮 · 蓄力时用右侧摇杆瞄准，松开投掷。",
    "角色：垃圾桶拾取范围大 · 雷电重炮击退 · 茄子二段跳冲刺 · 桃子只掉顶蓄力全速 · 白桶受击掉一半 · 饭团越跑越快 · 蘑菇三段跳滑翔 · 布丁最抗晕软弹 · 灯笼投球更快 · 雪人跳得更高。",
}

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
Text.suddenPrefix = "加时 "
Text.reasonClean = "获胜原因：清空对手基地全部帽子"
Text.reasonSudden = "获胜原因：加时赛抢到金帽并入库"
Text.reasonScore = "获胜原因：90 秒结束，基地帽子更多"
Text.winText = "你所在的队伍获胜！"
Text.loseText = "惜败，再来一局！"
Text.myStatsFormat = "我的战绩：抢帽 %d · 入库 %d · 命中 %d · 被砸 %d"
Text.careerFormat = "生涯：%d 胜 %d 负 · 当前连胜 %d · 最佳连胜 %d · 单局最高入库 %d"
Text.newBestStreak = "  新连胜纪录！"
Text.newBestDeposit = "  入库新纪录！"

-- 结算排行榜列名
Text.lbChar = "角色"
Text.lbStolen = "抢帽"
Text.lbDeposited = "入库"
Text.lbHits = "命中"
Text.lbHitTaken = "被砸"

return Text
