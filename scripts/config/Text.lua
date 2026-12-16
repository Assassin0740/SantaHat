-- ============================================================================
-- Text.lua — 界面文案集中配置（HUD / Menu / 联机提示共用）
-- 修改文案只需改这里；带格式的条目提供统一 string.format 模板。
-- ============================================================================

local Text = {}

-- 标题 / 菜单
Text.gameTitle = "雪帽大作战"
Text.subtitle = "3v3 抢帽对战 · 90 秒 · 基地里帽子多的一方获胜"
Text.controlsShort = "移动 WASD/摇杆 · 跳跃 空格 · 蓄力投掷 J"
Text.helpTitle = "怎么玩《雪帽大作战》"
Text.helpButton = "玩法说明"
Text.startButton = "开始对局"
Text.gotIt = "知道了"
Text.pauseButton = "暂停"
Text.pausedTitle = "已暂停"
Text.resumeButton = "继续游戏"
Text.backToSelect = "返回选角"
Text.againButton = "再来一局"
Text.changeCharButton = "换角色"
Text.quickRestartHint = "按 R 快速再来一局"
Text.pauseHint = "按 P / Esc 也可继续"
Text.muteLabel = "音效开关"
Text.pauseControls = "操作说明：WASD / 左下摇杆移动；空格 / 跳跃按钮起跳；按住 J / 雪球按钮蓄力，鼠标或右侧摇杆瞄准，松开投掷。"

-- 设置文本（%d 为音量，%s 为难度名）
Text.volumeFormat = "音效音量：%d%%"
Text.volumeMutedFormat = "音效音量：%d%%（已静音）"
Text.difficultyMenuFormat = "AI 难度：%s（点击切换）"
Text.difficultyHudFormat = "AI 难度：%s"

-- 玩法说明正文（首局自动弹出 / 选角页可随时重看）
Text.helpLines = {
    "目标：去对面基地抢帽子，背回己方基地入库；90 秒结束时，基地里帽子多的一方获胜。",
    "① 碰到对方基地里的帽子就能背上，带回己方基地碰到基地即入库。",
    "② 先把对手基地的帽子清空，直接获胜。",
    "③ 平局进入加时：抢到金帽并成功入库的一方获胜。",
    "④ 背上的帽子越多跑得越慢；被雪球砸中会眩晕并掉帽。",
    "键鼠：WASD 移动 · 空格跳跃 · 按住 J 蓄力，鼠标瞄准，松开投掷。",
    "触屏：左下摇杆移动 · 右下「跳 / 雪球」按钮 · 蓄力时用右侧摇杆瞄准。",
    "角色：辣椒均衡 · 雷子蓄力快球更沉 · 茄子最快且可二段跳 · 桃子背帽减速减半、被砸只掉最顶一顶。",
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
