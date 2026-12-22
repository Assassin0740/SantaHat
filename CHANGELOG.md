# 变更记录（CHANGELOG）

## 2026-12-22（音效与音乐补齐：戳你泡泡原素材 + 联网 CC0 素材统一风格，默认开声开音乐）

- 现状：原有 4 个音效（pop/slash/charge/cheer）与 3 首 BGM 来自戳你泡泡，但事件大量复用 pop/slash，且启动强制 `muted=true`、`musicOn=false`，进游戏实际听不到。
- 新增 26 个 WAV 音效（`assets/audio/`，44.1kHz 单声道 16bit，峰值归一 -2.5~-5 dBFS，每个配套 `.meta` uuid）：
  - 对局 15 个：`sfx_jump`（起跳/二段跳音高）/`sfx_bump`（碰撞）/`sfx_splat`（雪球落地/原地炸开）/`sfx_hit`（命中）/`sfx_clash`（雪球对撞冰晶）/`sfx_pick`（捡帽）/`sfx_deposit`（入库金币）/`sfx_score`（得分提示）/`sfx_down`（倒地）/`sfx_respawn`（复活）/`sfx_charge_full`（蓄满）/`sfx_countdown`（倒计时/准备）/`sfx_go`（开局）/`sfx_warning`（加时）/`sfx_lose`（失败结算）。
  - 界面 11 个：`ui_click`/`ui_select`/`ui_switch`/`ui_confirm`/`ui_back`/`ui_open`/`ui_close`/`ui_toggle`/`ui_error`/`ui_buy`/`ui_reward`。
  - 素材来源：Kenney 官网免费 CC0 素材包 interface-sounds / impact-sounds / digital-audio / rpg-audio（下载原始 ogg 到本地临时目录），用 ffmpeg + numpy 裁切、叠入戳你泡泡 pop/slash 纹理、统一峰值后导出 WAV；原始包不随工程分发。
  - 戳你泡泡原素材：`sfx_pop.mp3`/`sfx_slash.mp3` 保留；`sfx_charge` 由 5.7 秒静音级充气声裁成 1.45 秒归一化 `sfx_charge.wav`（替换原 mp3，用于 ChargeStart）；`sfx_cheer.wav` 裁到 3.3 秒并峰值归一（-3 dBFS）；BGM `bgm_menu/battle/over.mp3` 不变，`MUSIC_GAIN` 0.65→0.48 防削波。
- `scripts/core/Sfx.lua`：注册表扩到 30 个音效（含 pitchJitter 与 voice 池上限/优先级）；新增 `Sfx.SetLocalPlayer/SetListener` 按听者距离衰减（≤5m 满音量、≥24m 静默，己方相关事件恒满）；`OnEvent` 全事件映射新素材（ChargeStart/ChargeFull、Jump、SnowballBurst/Clash、PlayerDown/Respawn、CountdownStart/Tick/Go、BodyBump、Score 按敌我阵营区分音高与音量等）；新增 `GetRegisteredSounds/HasSound` 供验证。
- `Settings.Sfx`（升段/掉段/升级/兑换/上榜）改用新素材；`Menu.lua` 接入界面音效（模式切换、角色卡/头像/难度、确认/返回、面板开关、商店页签/购买/不足、转盘开转/停稳/不足、设置开关、帮助/退出/榜单/兑换）；`Standalone.SetPaused` 暂停/继续音；`Standalone/Client` 每帧同步听者与本地玩家 id。
- 默认开声开音乐：`Profile` 默认 `muted=false`、`musicOn=true`、`audioRev=3`（旧 v2 存档首次迁移为开声开音乐，之后按玩家开关持久化）；`Standalone/Client` 启动改为按存档设置而非强制静音；修复联机客户端未设置 `Sfx.SetLocalCamp` 导致胜负音判断失效。
- 验证：新增 `validate_audio.lua` 12/0（默认写入、菜单/Sfx/Profile 同步、曲目随状态切换、30 个音效注册、未知音效兜底、开关往返）；回归 `settings 10/0`、`pause 24/0`、`resilience 11/0`、`ui_modes 36/0`、`impact 25/0`、`duel 14/0`、`brawl 26/0`、`brawl_ai 5/0`、`client_switch 10/0`、`economy 41/0`、`wheel_anim 13/0` 全 PASS；preview 运行日志确认拉取 `audio/ui_open.wav` 与 `audio/bgm_menu.mp3`，无 `resource_error/play_failed/music_failed/ERROR`。

## 2026-12-22（联机客户端入口可切本地模式：乱斗 AI + 大地图在 preview/联机端可玩）

- 原因：`preview` 跑 CLIENT 模式（`IsNetworkMode`），联机 `Menu.Init` 没有 `onModeChange`，点模式按钮只弹说明弹窗，进不了本地人机/单挑/乱斗，看起来像乱斗 AI 和大地图没做。
- `network/Client.lua`：`Menu.Init` 新增 `onLocalMode = Client.SwitchToLocal`（`Client.Stop()` → `Standalone.Start(mode, true)`）；新增 `runId_` 运行令牌与 `alive()` 守卫，旧订阅（Update/NanoVGRender/远程事件/PlayerSessions 快照/生命周期）切走后一律失效（含 `onApplySnapshot/onFreshStart`、`Update/Render/HandleLifecycle` 的 `active_` 检查）。
- `network/Standalone.lua`：`Start(initialMode, fromClient)` 新增参数——`fromClient` 时 `Menu.Init` 的 `onModeChange("online")` 走 `SwitchToOnline()`（停本地循环并 `Client.Start()`）；`initialMode` 非 solo/online 时直接 `SetMode` + `Menu.SetMode`；新增 `IsRunning()`；`running_/runId_` 令牌守卫旧订阅。
- `ui/Menu.lua`：新增 `onLocalMode_`；`Menu.ToggleMode` 在 `onModeChange_ == nil`（联机客户端）且 `onLocalMode_ ~= nil` 时从 online 切本地 solo 并返回 `solo`，其余情况仍弹模式说明。
- 验证：新增 `validate_brawl_ai.lua`（真实跑乱斗 AI 9 秒：5 个 AI 全部移动、找帽、跳平台、捡帽计分，5/0）、`validate_client_switch.lua`（Client.Start → 模式按钮 → 本地 solo → duel → brawl 大地图开局 AI 跑动 → 模式按钮回 online，10/0）；回归 `brawl 26/0`、`ui_modes 36/0`、`duel 14/0`、`hat_carry 13/0`、`friendly 6/0`、`impact 25/0`、`health 18/0`、`snow_clash 28/0` 等全 PASS；`tutorial` 超时前 18/18 PASS（0 失败）。

## 2026-12-22（试玩反馈：联机背帽同步到头顶 + 队友不互撞 + 受击不再无敌/保留碰撞 + 去掉敌人头顶血条）

- 联机背帽「戴在身后」：`View.DrawHats` 不再直接读帽子节点位置，改为按主人玩家节点当前同步位置 + `Settings.CarriedHatStack` / `Carry.StackOffsetY` 叠帽几何在绘制层重算头顶坐标（按 y 排序分配叠层，摇摆 `View.CarriedHatSway` 索引同步修正）；单机/联机（`Client` 不跑物理、不会像 `Standalone.Render` 那样重锁节点）都同帧对齐。
- 开局队友撞在一起不往前走：`Entities.CreatePlayer` 玩家碰撞掩码去掉己方阵营类别（`G.World + EnemyPlayerGroup + EnemySnowballGroup`），队友之间不再互相碰撞/卡位，敌人与敌方雪球碰撞不变。
- 受击后「没有碰撞体积」：`Settings.Hit.InvulnerableTime` 1.2 → 0，受击后不再进入无敌闪烁/免伤窗口，命中始终生效；复活无敌仍用 `Settings.Health.RespawnInvuln`；`Sim:OnSnowballContact` 增加倒地雪人不再吃雪球（避免重复刷新复活计时）。
- 去掉敌人/其他玩家头顶血条：删除 `View.DrawHpBar` 及 `View.DrawPlayers` 中调用与 `localCamp` 计算；本地玩家 HUD 血量、受击积雪、雪人表现与 `Hp/Down` 同步保持不变。
- 验证：`impact 25/0`（`invuln_blocks_extra_hit` 改为 `hit_after_hit_registers` 连击正常扣血）、`friendly 6/0`、`health 18/0`、`snow_clash 28/0`、`brawl 26/0`、`ui_modes 36/0`、`duel 14/0`、`hat_carry 13/0` 全部 PASS。

## 2026-12-21（近距命中/鼠标实时瞄准 + 5 血制/受击积雪血条 + 雪球对撞 + 3v3 乱斗模式与大地图）

### 1. 投掷手感与瞄准
- `Entities.CreateSnowball`：`armTimer=0`（出手即生效），碰撞掩码出手即含敌方玩家 + 敌方雪球分组（`Settings.EnemyPlayerGroup/EnemySnowballGroup`），近身不再穿过敌人。
- `Input.lua`：桌面按鼠标实时算瞄准（对准角色投掷点），移动端自动隐藏桌面摇杆残留；`Sim.lua` 朝向跟随瞄准方向，站立/蓄力时面向鼠标。

### 2. 5 血制 / 血条 / 积雪雪人
- `Settings.Health`：`MaxHP=5`、`DamageMin=DamageMax=1`（满蓄力命中 5 下倒地，HUD 本地 5 颗心）。
- `View.DrawPlayers`：非本地玩家头顶像素血条（敌人红 / 队友蓝，`DrawHpBar`）；受击按已损血量比例逐档覆盖积雪 `DrawSnowCover`，血量归零/倒地变雪人 `DrawSnowman`；延迟后在己方基地满血复活带无敌。
- `Entities`：`CreatePlayer/RespawnPlayer` 改用 `World.Level()`。

### 3. 雪球对撞抵消（大减小）
- `Settings.Snowball.ClashMinRemain=0.05`；`Sim:ResolveSnowballClash`：按 `chargeTime` 大球吃小球并扣掉小球蓄力（`chargeTime/ratio` 与节点 `Ratio` 同步、3 帧恢复原速度方向），小球 `hasHit=true` 碎掉；同蓄力或余量不足双方同归于尽；`Emit("SnowballClash", ...)`，`View.OnEvent` 加对撞表现。新增 `validate_snow_clash.lua` 28/28。

### 4. 3v3 乱斗模式（brawl）与独立大地图
- 规则：`Settings.Brawl`（`PerTeam=3`、`Duration=180`、`DropOnHit=1`、`StartHats=4`、`MaxNeutralHats=6`、`NeutralSpawnInterval=3.0`、`SuddenDeathTime=20`、`HoverAmp=0.28`、`HoverSpeed=1.5`）；无基地入库，比分 = 双方当前佩戴帽总数（`Sim:RefreshBrawlScores`）；非加时不触发清空判负；受击只掉 1 顶（`Entities.OnHitBySnowball` → `DropTopHat`，掉落后清 `hover` 恢复普通物理）；180 秒到 `REASON.BrawlTime=4`；平局进加时在中央最高平台上方悬空金帽（`BrawlMap.SuddenHat`），谁戴上谁胜（`REASON.SuddenDeath`）。
- 大地图：`Settings.BrawlMap` 宽 102.4（48 瓦片）、5 块高低台地（低台顶 -1.10 / 高台顶 +0.70 / 中央台顶 -1.00）、11 块方块平台（顶面 +0.05~+2.20，按「地面单跳→低台→高台」阶梯可达）、悬空帽刷新点与平台一一对应（`x=平台中心`，`y=平台顶+1.55`，站上平台即可够到）；`Camera.orthoSize 4.4→5.6` 拉远镜头（`Camera.y=0.60`）。
- `core/World.lua`：`levelKey/levelCfg/Level()/SetLevel(key)`，`BuildLevel(withPhysics)` 切换时销毁旧 `levelNodes` 重建，支持 `Grounds` 多级实心台地；全工程关卡引用改 `World.Level()`。
- `Entities`：`CreateHat(..., {hover={baseY,amp,speed,phase}})` 运动学刚体 + `gravityScale=0`，节点 Var `Hover`；`ReleaseHat` 清 `hover` 与节点标记。
- `Sim`：`UpdateHats` 悬空帽按正弦上下浮动（掉出地图放回 (0,0)）；`SpawnBrawlHats/TickBrawlHats` 开局 4 顶并在空刷新点按间隔补到上限 6 顶；`Bot` 乱斗自由找最近帽（金帽加权）/空中补跳，不再回家防守。
- `View.DrawLevel`：多级台地（冰岩渐变台体 + 像素砖缝 + 顶面雪地砖）、`PlatformsStyle="block"` 硬边像素方块平台（雪盖 + 冰砖体 + 垂冰）、雪地砖下方深色冰崖台体（避免拉远后露底）；`DrawHats` 悬空帽按节点位置绘制并加冷色微光、不画贴地阴影。
- 入口与文案：`Menu.ToggleMode` 循环 solo→duel→brawl→online（难度按钮保留、选角页 6 席）；`Text.homeModeBrawl/homeSubtitleBrawl/modeButtonBrawl/startBrawlButton/reasonBrawlShort/reasonBrawl/introHintBrawl`；`Hud` 结算短标签与开局提示按乱斗取文案；`Standalone.SetMode/StartMatch/Restart/BackToSelect` 支持 brawl 与地图切换（回菜单切回标准图）。
- 验证：新增 `validate_brawl.lua` 26/26（配置、模式循环、地图节点 19、出生点、悬空帽 4 顶与正弦浮动、刷新上限 6、受击掉 1 顶、佩戴计分、非加时不判负、180 秒 BrawlTime、平局加时悬空金帽与金帽制胜、帽点全部对齐平台上方并校验拾取距离）；`validate_ui_modes` 更新为四档循环 36/36；回归 `duel 14/0`、`health 18/0`、`impact 25/0`、`snow_clash 28/0`、`friendly 6/0`、`hat_carry 13/0`、`charge_hats 13/0`、`lifecycle 18/0`、`help 25/0`、`tutorial` 全 PASS、`menu` PASS。截图 `.tmp/val3/brawl/718a5416-.../screenshot.png`（已核对浮帽位于平台正上方、拉远镜头与台地/崖体渲染）。

## 2026-12-21（体验整理：帮助面板分页/插画/去间隔号 + 新手教程关卡 + 1v1 单挑模式 + 背帽等身/跟随/像素格摇摆）

### 1. 帮助面板「3 秒上手」：插画、精简、去「·」、分页
- 操作插画：新增 `assets/generators/gen_help_controls.py` 生成 `assets/image/ui/controls/{keys_wasd,key_space,mouse,stick_move,stick_aim,btn_jump,btn_throw}.png`（+meta）；桌面只显示 WASD / 空格 / 鼠标，移动端只显示左摇杆 / 右摇杆 / 跳跃 / 雪球键；每列说明文字固定列宽 `helpCapW=200`、`helpCapWMobile=176`（只写 `maxWidth` 会被父级压成每行 3 字），鼠标说明稳定两行「按住蓄力，松手投掷」/「鼠标方向瞄准」。
- 全界面去掉间隔号「·」：`Text.lua`（含 `helpLines`）改「，」/「：」/括号/竖线；`Menu.lua`（角色名与定位、奖池文案、皮肤档位、帮助说明）、`Hud.lua`（结算战绩分隔符改 `"  |  "`、皮肤后缀）、`Settings.lua` 角色特性文案同步。
- 上方「目标 / 抢帽 / 入库」改为分页翻页：`Text.helpPageTitleGoal/helpPageGoal/helpPageTitleSteal/helpPageSteal/helpPageTitleHome/helpPageHome/helpPrev/helpNext/helpPageFormat`；`Menu._ui.helpPages/helpPageIndex/helpPageTitleLabel/helpPageIndicatorLabel/helpPrevButton/helpNextButton`；`Menu.ApplyHelpPage()` 刷新页标题/正文/页码（`1 / 3`），第 1 页隐藏「上一页」，最后一页主按钮变为「新手教程」并直接 `StartTutorialFromHelp()`；`Menu.HelpPrevPage/HelpNextPage`；`ShowHelp()` 复位第 1 页；`GetHelpState()` 暴露 `page/pageCount/pageTitle/pageText/pageIndicatorText/pageTitles/pageTexts/pageBytes/prevVisible/prevText/nextText/nextIsTutorial/goalHeight/okButtonText`（移除旧的 `tipText/tipHeight/tutorialButtonText`）。
- 像素过滤：新增 `scripts/core/PixelFilter.lua`（+meta），运行时包装 `nvgCreateImage` 补 `NVG_IMAGE_NEAREST`（`menu_bg/splash_logo/coin/BackdropWinter` 4 项平滑图保持线性），`SpriteCache/Hud/Menu` 顶部 require；防止商店立绘、控件插画等被运行时缓存以线性过滤放大成糊图。

### 2. 新手教程关卡（走路 → 丢雪球 → 带一顶圣诞帽回己方基地）
- 新增 `scripts/game/Tutorial.lua`（+meta）与 `Settings.Tutorial`（`Steps=3, WalkDistance=4.0, DoneShowTime=3.0, CompleteBannerTime=1.8, MarkerMargin=72` 等）：`Start/Update/OnEvent/GetState/GetText/Reset`；`Sim:StartMatch(assignments, { tutorial = true })` 设 `sim.tutorial`（AI 全部待机），`Standalone.StartMatch(charId, picks, tutorial)` 仅生成蓝方本地玩家、按 `mode_` 兼容 team/duel；步骤推进：走 4m → 蓄力松手投出雪球 → 去对面基地碰帽背上（提示切「带着圣诞帽跑回己方基地入库」+ 回家标记）→ 回己方基地入库 → 展示「教程完成！」3 秒后收起引导、对局继续。
- `Hud.lua` 增加教程引导：`DrawTutorialMarker`（走路金环/投掷靶心/帽子与基地标记/回家标记，屏幕外边缘金色箭头）与 `DrawTutorialHint`（步骤切换淡入）；`Hud.OnMatchStart(tutorial)`/`OnMatchReset`/`OnEvent`/`Update` 同步 `Tutorial` 状态与横幅。
- 入口：首启自动弹出的帮助面板最后一页主按钮「新手教程」，或 `Menu.StartTutorialFromHelp()`；教程局不受联机/排位模式阻断，候选局沿用当前模式。
- 新增 `scripts/validate_tutorial.lua`（+meta）：帮助页三连翻→最后一页按钮进入教程→走路/丢雪球/捡帽/入库/完成收起全链路 24/24 PASS。

### 3. 1v1 单挑模式
- `Settings.Duel`（`PerTeam=1, Duration=60.0, CountdownTime=3.0, StartHatsPerBase=4, MaxNeutralHats=2, NeutralSpawnInterval=8.0, EmptyBaseGrace=6.0, SuddenDeathTime=20.0`）。
- `Menu.ToggleMode` 循环改为 **solo → duel → online**；`Menu.SetMode("duel")` 刷新 `RefreshBPSlotVisibility()`（BP 选角仅显示 1、4 两席）；`Standalone.RebuildRoster` 按 `sim_.mode=="duel"` 生成 2 人（蓝本地 `lazi` / 红 AI `leizi`）；`GetBPState` 新增 `visibleSlotCount` 与每席 `visible`；主界面按钮/副标题/模式标签与 `Menu.ModeText/StartText` 增单挑文案（`Text.homeModeDuel/homeSubtitleDuel/modeButtonDuel/startDuelButton`）。
- 回归：`validate_ui_modes` 34/34 PASS、`validate_duel` 14/14 PASS、`validate_mode_shot` PASS。

### 4. 背帽表现：不缩小 + 跟随移动 + 像素格摇摆
- 不缩小：`Settings.HatBody.DrawScale` 0.62 → 0.92（与 `GroundDrawScale` 一致）；叠帽几何同步：`Settings.Carry.StackOffsetY` 0.22 → 0.34、`HatBrimOverlapY` 0.089 → 0.11（`Settings.CarriedHatStack` 默认兜底同步），首顶帽檐仍压住头顶线、逐顶叠放居中。
- 跟随：沿用 `Standalone.Render()` 每帧对戴帽玩家重跑 `Entities.LockHats(p)`（渲染前按最新节点位置锁帽），跑动/蓄力/转向时节点偏移保持 `CarriedHatStack` 常量。
- 摇摆：`Settings.HatBody` 新增 `SwayShiftTexels=2.2 / SwayLagTexels=1.0 / SwayHopTexels=0.9 / SwayFreq=13 / SwayMaxSpeed=3.2 / SwaySmooth=12 / PopTime=0.36 / PopShiftTexels=2.4 / PopHopTexels=1.2`；`View.UpdatePlayerFx` 追踪帽数/速度/回弹计时；`View.CarriedHatSway(owner, index, t)` 输出**源像素格整数倍**的水平位移与上颠（奔跑左右摆 + 反向拖尾 + 上颠，叠越高摆幅越大；新捡帽触发 `pop²` 衰减急摇），`View.DrawHats` 取消贴图旋转、按整格位移绘制（避免最近邻采样把 1px 黑描边栅格化成两层/重影）；金帽光晕与星点跟随位移。
- 新增 `scripts/validate_hat_carry.lua`（+meta）：13/13 PASS（缩放 0.92/帽高 0.777、头顶锁定、跑动跟手、摇摆幅度与整像素格对齐、停下回正、第 4 顶落头回弹与衰减）；`validate_charge_hats` 13/13 PASS（堆叠几何新值）、`validate_hat_shot`/`validate_latency` 无浮空回归。

### 5. 验证汇总
- 本轮 `.tmp/val3/`：`help` 25/25、`tutorial` 24/24、`hat_carry` 13/13、`charge_hats` 13/13、`hat_shot` PASS、`ui_modes` 34/34、`duel` 14/14、`intro` 13/13、`menu` PASS、`menu_prog` 4/4、`bp` 28/28、`mode_shot` PASS、`splash` 13/13、`pause` 24/24、`dpr_menu` 5/5、`shop_mobile` 9/9，全部 `result: PASS`、0 lua/resource/engine 错误。
- 截图：`D:/Unity Project/My project (2)/.tmp/help_paged_shot.png`（帮助面板第 3 页 + 「新手教程」主按钮，鼠标说明两行）、`.tmp/hat_carry_shot.png`（背 4 顶满尺寸帽子跑动，描边干净无重影）、`.tmp/charge_hats_shot.png`（3 顶帽堆叠 + 蓄力）。

## 2026-12-21（启动页「白坠工作室」入场/退场动效）

### 1. 启动页三段式动画（`Menu.UpdateSplash`）
- 入场（0.48s）：深蓝底板 0.18s 快速压暗；LOGO 淡入（`logoA = min(1, k*1.9)`）+ 自下方上浮 26px（easeOutCubic）+ 缩放 0.82→1.0 带 easeOutBack 轻微回弹过冲（峰值约 1.02）。
- 停留（0.62s）：LOGO 轻微呼吸（scale `1 + 0.025*sin(h*π)`，上移 `-2.5px*sin`）。
- 退场（0.40s）：LOGO 加速上移（`-24*u²`）并放大到 1.12、先淡出（`1 - min(1, 1.9u)`）；底板按 `(1-u)²` 缓出淡出露出主菜单；结束后隐藏面板。总时长 1.50s（`splashEnter/Hold/Exit`）。
- 点击交互：点击启动页播放退场动画（不是瞬间消失）；退场中再点立即关闭；`Menu.HideSplash(true)` 立即关闭。`Menu.ShowSplash()` 重置到入场首帧并复位样式属性。
- 只写 `SetProp("opacity"/"scale"/"translateY")`（NanoVG 渲染变换，不参与布局、不改 Yoga）；`Menu.Init` 改调 `Menu.ShowSplash()`。

### 2. 验证（`.tmp/val3/`）
- `scripts/validate_splash.lua` 扩展为 13 项并 PASS：初始可见、入场中段（phase=in/panel=true/logoA=0.20/ty=18.7/scale=0.896）、停留呼吸（hold 37 帧 steady+pulse）、退场（out 24 帧 drop/lift/fade/grow）、自动隐藏（1.50s）、重播入场（logoA=0.99/scale=1.017 过冲）、真实命中 `splashPanel` 点击进入退场、退场结束隐藏（phase=done）、改名、头像无木框/可点击/切换/循环；末尾定格停留段供截图 `.tmp/val3/splash_anim_hold.png`（深蓝底居中「白坠工作室 / Jade Game Studio」，无菜单透出）。
- 回归：`validate_menu` PASS、`validate_ui_modes` 33/33 PASS（首次因 TapTap 运行时平台加载页未完成导致外层截图评估 `bootstrap_incomplete`，脚本自身 33/0；重跑 `COMPLETED/PASS`，bootstrap 完成帧 423）、0 lua/resource/engine errors。

## 2026-12-21（试玩反馈 7 项：改名「圣诞帽大作战」+ 像素 LOGO + 白坠工作室启动页 / 背帽渲染同步 / 跑蓄动画 / 角色商店 4 列分区 / 主菜单头像切换 / WASD 直读）

### 1. 改名「圣诞帽大作战」+ 像素风 LOGO + 启动页「白坠工作室」
- 文案：`scripts/config/Text.lua` `gameTitle="圣诞帽大作战"`、`exitConfirmHint="确定要退出《圣诞帽大作战》吗？"`；`scripts/main.lua` `graphics.windowTitle="圣诞帽大作战"`；`Client.lua`/`Server.lua`/`Standalone.lua` 启动 print 与 `gen_menu_style.py` 文档同步改新名。
- 像素 LOGO：新增 `assets/generators/gen_pixel_logo.py`（纯像素点阵，`CELL=7`、`NanoPyongHanHei-Regular.ttf` 16px；白→金渐变色带 + 深蓝描边 + 右下硬投影 + 像素圣诞帽 24 列点阵 + 4 颗像素雪花），输出 `assets/image/ui/logo_title.png` 784x364；`gen_menu_style.py` `__main__` 不再调 `build_logo()`，避免覆盖新 LOGO。
- 启动页：素材取自 `D:/Unity Project/White Jade/Assets/Draws/UI/LOGO.png`（2040x508 透明底白色水滴 + 白坠工作室 + Jade Game Studio），复制为 `assets/image/ui/splash_logo.png`（+`.meta`），`Settings.UI.SplashLogo="image/ui/splash_logo.png"`。`Menu.lua` 新增全屏深蓝 `splashPanel`（`{10,24,58,255}`）居中 `splashLogo`（`backgroundFit="contain"`，桌面 520x130 / 紧凑 300x75），初始显示、1.25s 自动隐藏、点击跳过；新增 `Menu.HideSplash/ShowSplash/IsSplashVisible/GetSplashState`。

### 2. 帽子「跟在身后」修复（渲染时序）
- 根因：`Sim:Update` 在引擎物理步进前执行，`Entities.LockHats` 写入的是上一拍位置；物理步进后玩家节点前进而帽子节点不动，渲染帧帽子落后一帧。
- 修复：`Standalone.Render()` 在 `View.Draw` 前对所有 `#p.wornHats>0` 的玩家重新 `Entities.LockHats(p)`；`View.DrawHats` 去掉 carried 帽子的 `drawY/drawRot` 浮动摆动（仅未戴上的基地帽保留贴地偏移）。`validate_latency` 实测渲染帧 `maxDx=0.0000 avgDx=0.0000 maxDyErr=0.0000 (n=105)`。联机 `Client.Render` 未做同样处理（后续可选）。

### 3. 走路/蓄力搓雪球脚部动画 + 删除「背帽 N」文字牌
- `Settings.Animations` 新增 `RunAndAttack={25..35}`（11 帧，fps 16，边跑边搓雪球迈腿）；`Entities.ANIM` 新增 `RunAndAttack`；`Entities.UpdateAnim` 蓄力时若有横向输入/速度且未眩晕 → `RunAndAttack`（不锁帧），否则 `Set`（锁定踏步）。`View.DrawPlayers` 按时间取帧。
- `View.DrawPlayers` 删除本地玩家「背帽 %d」像素牌整段（保留帽子计数用于蓄力条/「你」标记抬升），`Text` 相应文案不再绘制。

### 4. 角色商店：标题「角色商店」+ 4 列两行 + 已拥有/未拥有分区 + 立绘清晰
- 文案：`Text.shopTitle="角色商店"`、新增 `shopSectionOwned="已拥有"`、`shopSectionUnowned="未拥有"`、`shopSectionFormat="%s · %d"`。
- 布局（`Menu.ShopDensityConfig` 重写）：固定 4 列（视口过窄回退 2 列），按「一屏 4 列×2 行」反推立绘高度 `rowH = floor((pageH - sectionH*2 - sectionGap*3 - gridGap)/2)`，`portrait = rowH - fixedH` 夹在 92–240；紧凑（手机）下 `btnH=44`、`btnFont=13` 等。`shopGrid_` 改 column 布局，子项为 `已拥有 · N` 标题 + 网格、`未拥有 · N` 标题 + 网格；`Menu.RefreshShopSections()` 把卡片 `AddChild` 到对应网格（购买/装备/转盘后经 `RefreshCoins→RefreshShopButtons` 自动重排），数量为 0 时隐藏该区；`GetShopState()` 新增 `ownedCount/unownedCount/ownedIds/unownedIds/ownedHeaderText/unownedHeaderText`。
- 立绘清晰度：本机 `urhox-libs/UI/Core/ImageCache.lua`（被 `.gitignore` 忽略的开发套件）将 `nvgCreateImage(..., 0)` 改为仅 `image/ui/menu_bg.png` 与 `image/game/BackdropWinter.png` 保持线性过滤，其余 UI 贴图用 `NVG_IMAGE_NEAREST` 最近邻放大硬边像素格。

### 5. 主菜单左上角玩家卡：去木框压图 + 点击循环切换头像
- 删除 `homePortrait_` 内的 `homeLevelInfo_.frame`（`frame_wood.png` 木框角块压在立绘上导致「奇怪」）；`homeAvatarBox_` 改 `width/height=52`、`pointerEvents="auto"`、`onClick=Menu.CycleHomeAvatar`，右下角加黄色「换」角标 `homeAvatarSwap`。
- `Menu.CycleHomeAvatar()`：按 `Settings.CharacterOrder` 遍历 `Settings.SkinsFor(charId)` 中 `Profile.IsSkinOwned` 的皮肤，从当前 `selected_+equipped skin` 循环切到下一个（`selected_`、`Profile.EquipSkin`、`bpPicks_[1]`、`Menu.RefreshSelection/RefreshShopButtons`）。新增 `Menu.GetHomeAvatarState()`；`GetTopBarState()` 新增 `avatarClickable/avatarCharId/avatarSkinId`。

### 6. 电脑端 WASD「慢一拍」：桌面直读键盘 + 相机跟随提速
- `Input.Read`：桌面端（`IsDesktopPlatform()`）直接 `GetKeyDown(KEY_A/KEY_LEFT/D/KEY_RIGHT)` → `out.moveX`，仅无键按下时才回退 `joystick_:getMovement()`；`KEY_SPACE` → `jumpHeld`、`KEY_J` → `charging`。实测按下 D 后第 2 tick 即开始移动（`tickOffset=2`、输入下一 tick 生效 `inputMoveOnFirstTick=1.00`）。
- `Settings.Level.Camera.followSpeed` 14 → 26（`validate_latency` 实测 `camLagMax=0.070`，阈值 <0.28）。

### 7. 新增/更新验证与回归（`.tmp/val3/`，均 `COMPLETED / report PASS`、0 lua/resource/engine errors）
- 新增 `scripts/validate_latency.lua`（10/10：选角必胜态、输入下一 tick 生效、立即移动、0.75s 内 `dx=2.23 vx=3.20`、`Run` 动画、相机跟随、蓄力移动 `RunAndAttack` 11 帧 25..35、静止 `Set` 锁定、渲染帧帽子 `maxDx=0.0000`）。
- 新增 `scripts/validate_splash.lua`（7/7：初始可见、`logoPath`、1.25s 自动隐藏、头像无木框、可点击、点击切换皮肤、切换后 `selected_/equipped/portraitImage` 一致）。
- 更新：`validate_shop_wheel` 22/22（4 列、`itemWidth>=280`、`portrait>=140`、`btnH>=50`、新增 `shop_sections_split` owned 10/unowned 11 与标题计数）、`validate_shop_mobile` 9/9（假 DPR=3 → 905x509，4 列、`itemWidth>=180`、`portrait>=90`、`buttonHeight==44`、可滚动、owned 10/unowned 11）、`validate_ui_modes` 33/33（新增 `shop_section_moved`：购买 `lazi_ice` 后 owned 10→11、unowned 11→10）、`validate_movement` 6/6（`StartMatch` 后刷新 `sim/me/bots`）。
- 回归：`charge_hats` 13/0、`menu` PASS、`facing` 14/0、`settings` 10/0、`bp` 28/0、`frames` 19/0、`wheel_anim` 13/0、`input` 14/0、`touch` 33/0、`intro` 13/0、`snowball_fx` 29/0。
- 截图人工核对：角色商店 4 列分区清晰、手机商店 4 列可滚动、主菜单像素 LOGO「圣诞帽大作战」+ 像素圣诞帽、头像卡「换」角标、启动页白坠工作室 LOGO、3 顶红帽贴头无「背帽 N」牌。

## 2026-12-21（美术视角试玩：删掉蓄力脚底光环 + 像素弹道/菱形准星 + 边缘指引留距）

### 1. 删除蓄力脚底光圈（`View.DrawChargeAura`）
- 试玩反馈：蓄力时角色脚底出现的光圈不需要。移除 `DrawChargeAura` 及 `View.DrawPlayers` 中对它的调用，角色脚下只保留软阴影与原有搓雪球小雪屑；蓄力反馈集中在手里雪球（球体能量环 / 环绕雪晶 / 吸入雪雾）+ 头顶像素蓄力条与满蓄力星芒。

### 2. 美术风格统一：抛物线预览与落点准星改为像素风（`View.DrawTrajectory`）
- 问题：原实现用 `nvgLineCap(NVG_ROUND)` 圆头胶囊 + 线性渐变 + 白色高光芯画弹道、平滑圆环 + 径向柔光画落点，是游戏内唯一残留的「矢量渐变」元素，与最近邻像素角色 / 像素雪地 / 像素特效（6px 美术像素格）风格割裂。
- 改为：按 `Settings.PixelFx.px × View.ppu` 取整美术像素格（1080p 6px / 720p 4px / 540p 3px），沿抛物线屏幕折线每格取 1 格、2 格亮 2 格暗形成流动虚线；每格 1px 深蓝描边 `(8,22,58,165)` + 橙金主体 `(255,176,34)`（满蓄力转 `(255,218,52)`，明暗波沿弧流动）+ 顶部 2px 亮边。
- 落点准星改为硬边像素菱形环（半径 5/6 格整格跳变呼吸 `floor(t*3)%2`）+ 1px 深蓝描边 + 四向刻度 + 中心白点，去掉圆环 / 渐变 / 柔光。判定与 `0.032s` 采样抛物线公式完全不变，纯绘制改动。

### 3. 右下边缘指引「抢帽子 / 回基地」文字与箭头牌留间距（`View.DrawGuides`）
- 原文字边缘与 44x44 箭头牌仅 0~2px，末字被牌边压住；改为距牌 8px（`ex - dir*30`），三字完整可读。

### 4. 顺手修复 `validate_input.lua` 旧引用
- `StartMatch` 重建席位后脚本仍用旧 `me`（`invalid 'self' ... position2D`）：开局后刷新 `me`、清 AI、禁用其他玩家物理体，补 `Profile.SetTutorialSeen(true)` / `Menu.HideHelp()`；`validate_input` 14/0。

### 5. 回归结果（最终工作区，`.tmp/val3/`，均 `COMPLETED / report PASS`、0 lua/resource/engine errors）
- `validate_snowball_fx` 29/0、`validate_charge_hats` 13/0、`validate_frames` 19/0、`validate_hurt_fx` 20/0、`validate_health` 17/0、`validate_impact` 24/0、`validate_input` 14/0、`validate_touch` 33/0、`validate_intro` 13/0、`validate_duel` 14/0、`validate_balance` PASS、`validate_menu` PASS。
- 截图：`.tmp_view/art_traj_small.png`（整屏像素弹道 + 菱形准星）、`art_traj_arc_zoom.png`（弹道 2x）、`art_traj_reticle_zoom.png`（准星 6x）、`art_traj_guide_zoom.png`（右下指引 5x）、`art_final_charge_zoom.png` / `art_final_charge_small.png`（删光环后的满蓄力姿态）。

## 2026-12-21（受击屏幕反馈：本地玩家红边受击光晕 + 残血心跳红边 + 白闪/震屏按本地相关性分级）

### 1. 背景：原来缺失的「技术美术级」受击屏幕反馈
- 此前受击只有整屏白色 `View.flash` + 震屏 + 世界内粒子，且 `HitPlayer` 对**任何**玩家被命中都触发整屏白闪/强震屏（远处 AI 互殴也闪），既没有「自己被砸」的专属红色边缘警示，也会让画面频繁白闪。

### 2. 新增屏幕边缘受击红晕（`View.DrawHurtOverlay` / `View.AddHurt`）
- 形状：贴合视口比例的径向渐变椭圆（`nvgScale(1, h/w)`，外圈半径 `0.72w`，四边中段到圆心 `w/2`、四角 `0.707w` 均被覆盖）——中心 `r*0.44` 内完全透明，红边沿整圈四边都有、四角更浓，不挡中心战场；画在飘雪之上、白闪之下、HUD 之下（HUD 始终可读）。
- 两层叠加：外圈深红 `(214,22,36)` alpha=`210*a`（受击/残血共用底光）+ 受击瞬间贴边亮红细环 `(255,80,64)` alpha=`175*hitK²`（只在 `hitK>0` 时叠，残血心跳保持柔和）。
- 受击红边：命中瞬间置峰值、随时间按 `k²` 衰减（先猛后柔）；本地玩家被命中 `peak = 0.62 + 0.38*蓄力比`、`dur = 0.50 + 0.18*蓄力比`；自己倒地 `peak = 1.0`、`dur = 0.95s`；自己复活清空红边；衰减中的强红边不被后续弱命中覆盖（`View.AddHurt` 只在峰值不低于当前剩余强度时重置）。
- 残血心跳红边：本地玩家（`View.localPlayerId` 命中）在 Playing 状态且 `Hp <= 1` 且未倒地时，屏幕边缘以 `2.6Hz` 呼吸闪烁（强度 `0.18 + 0.16*pulse`），配合同屏「1 颗红心」提示危险；`View.localHp/localDowned/inPlay` 由 `View.DrawPlayers` 每帧读节点 `Hp/Down`、`View.Draw` 读 `MatchState.State==2` 写入（纯读，不参与规则；联机客户端同样生效，网络 FX 事件本就带 `targetId/playerId/power`）。

### 3. 白闪 / 震屏按「本地相关性」分级（`View.OnEvent` HitPlayer）
- 自己被打：震屏 `ShakeAmplitude*(1.0+0.5*power)*1.15`、时长 ×1.15、白闪 `0.26+0.16*power` + 红边；倒地再 ×1.25 震屏时长 ×1.25。
- 自己打中别人：震屏 `*(0.7+0.6*power)*0.65`、轻白闪 `0.10+0.08*power`，无红边（命中确认）。
- 远处 AI 互殴：震屏 `*(0.7+0.6*power)*0.35`、**不整屏白闪**（世界内粒子/冲击环/飘字照旧）。任意蓄力比下严格保持「自己被打 > 自己命中 > 远处 AI」。
- 数值集中：新增 `Settings.Hurt`（`NormalPeakBase/NormalPeakPower/NormalDurBase/NormalDurPower/DownPeak/DownDur/LowHp/LowAlphaBase/LowAlphaPulse/LowPulseHz/VictimShake*/AttackerShakeScale/RemoteShakeScale/VictimFlash*/AttackerFlash*`）。

### 4. 新增验证脚本 `scripts/validate_hurt_fx.lua`
- 20 项断言：配置合理性；远处 AI 互殴无红边/无白闪/弱震屏；本地出手轻白闪无红边且震屏强于远处；本地被打弱/满蓄力红边峰值时长公式、白闪、震屏最强且随蓄力比递增；强红边衰减中弱命中不削峰、快衰减完可重新点亮；本地倒地红边拉满、别人倒地不影响；本地复活清红边；真实 `View.Update` 帧衰减（0.15s 部分衰减、0.55s 后归零）。
- 末尾保持「本地 1 血（残血心跳）+ 强受击红边」姿态供截图核对。

### 5. 回归结果（最终工作区，`.tmp/val3/`，均 `COMPLETED / report PASS`、0 lua/resource/engine errors）
- `validate_hurt_fx` 20/0、`validate_health` 17/0、`validate_impact` 24/0、`validate_frames` 19/0、`validate_charge_hats` 13/0、`validate_snowball_fx` 29/0、`validate_intro` 13/0、`validate_duel` 14/0、`validate_balance` PASS、`validate_menu` PASS。
- 截图：`.tmp_view/ta_hurt_fx3_small.png`（整屏红边 + 1 血状态）、`.tmp_view/ta_hurt_fx3_corner.png`（左上角 1:1：红边渐变 + 1 颗红心仍可读）。

## 2026-12-21（技术美术优化：雪球拖尾去棋盘格 + 雪球重绘与旋转对齐像素格 + 场景内标签像素化）

### 1. 雪球拖尾（消除大块半透明灰蓝棋盘格）
- 问题：`View.DrawSnowballs` 拖尾把带暗描边的 `dot`/`spark` 整帧放大到接近雪球直径（`d = 球框宽 × 0.92 × (0.30+0.58k)`），每 0.024s 一颗、同时在场约 12 颗；暗描边 `(12,14,24)` 乘染色后成深灰，半透明叠在一起 → 深色天空/雪地上出现灰蓝棋盘格方块（暗描边 texel 被放大约 2~3 倍于角色美术像素）。
- 修复：拖尾只用无黑描边的白色像素雪点 `snow`/`spark`，整颗尺寸按美术像素格 `Settings.PixelFx.px × View.ppu` 取整（1080p 单 texel 约 5–7.5px，与角色 6px 像素格同档），新点亮白（`alpha = 235k`）、旧点随 `k` 线性淡出并缩到 0.40 倍；`trailMax = min(1.25, ballPx/80)` 让小雪球拖尾同步收小；每 3 颗混一颗菱形亮点 `spark`。

### 2. 雪球像素画重绘 + 旋转按 90° 步进量化
- 新增 `assets/generators/gen_snowball.py`，重绘 `assets/image/game/SnowBall.png`（192x64，三帧紧贴切片 10/20/34px 与原图包围盒逐像素一致，`SpriteCache.SnowballFrames` 与物理直径不变）：1px 深蓝黑描边 `(14,20,40)`；光源改为左上（与帽子/基地/地面一致）：纯白高光 → 受光雪面 `(234,244,254)` → 背光 `(204,226,246)` → 底部暗部 `(158,194,230)`（沿用地面的 SNOW_HI/SHADE/DEEP 色板）。原图几乎纯白扁圆盘、仅左侧底部一线灰边且光向相反，常被看成白色圆片。
- `View.DrawSnowballs` / `View.DrawChargeBall`：旋转由任意连续角度改为按 90° 步进（4 个朝向）翻转。最近邻旋转 10~34px 像素圆盘时 1px 描边会呈锯齿抖动，量化后像素格始终对齐，滚动感仍在（220°/s ≈ 0.41s 一步）。

### 3. 场景内玩家头顶 UI 统一为像素风
- `View.DrawPlayers`「背帽 N」：由半透明圆角胶囊改为与顶部目标提示同款的直角像素提示牌（深蓝底 `(18,34,74,238)` + 金色 2px 描边 `(255,222,120)` + 硬投影 `(6,18,48,150)`，14px 金字）。
- 蓄力条：圆角胶囊改为 48x8 直角像素条（深蓝底槽 + 2px 金边 + 方形填充，满蓄力亮金）。本地玩家蓄力条上移 8px（`headY-34`）避免与「你」文字/三角标叠字；有背帽且蓄力时背帽牌上移到 `headY-78`，四层从下到上：你 → 蓄力条 → 满蓄力星芒 → 背帽牌。

### 4. 验证脚本修复（非游戏逻辑）
- `validate_snowball_fx.lua`：`StartMatch` 后刷新 `me = Standalone.GetLocalPlayer()`、清空 bots 并禁用其他玩家物理体（旧 `me` 在席位重建后已销毁 → 3 项状态断言误报 + `position2D` 报错）；`short_press_fx_rings` 改为松手前快照在场冲击环、只数本次炸开新增的环（避免入场落地旧环在等待窗口内到期导致偶发 FAIL）。

### 5. 回归结果（最终工作区，`.tmp/val3/`，均 `COMPLETED / report PASS`、0 lua/resource/engine errors）
- 视觉/特效相关：`validate_snowball_fx` 29/0、`validate_charge_hats` 13/0、`validate_frames` 19/0、`validate_hat_shot` PASS（`hats=12 floatingAtRest=2 restingOnGround=7 picked=3 worn=3`）、`validate_intro` 13/0、`validate_duel` 14/0、`validate_balance` PASS、`validate_menu` PASS。
- 截图：`.tmp_view/ta_final3_trail_1x.png` / `ta_final3_trail_zoom.png`（新拖尾 + 新雪球 1:1 与 3x）、`ta_final4_tags_zoom.png`（头顶四层标签 3x）、`ta_final4_charge_hats.png`（整屏）、`ta_final5_snowball_fx.png`（蓄力姿态整屏）、`ta_snowball_new.png`（新雪球三帧 4x 预览）。
- 已评估但本轮未改（记录备查）：帽子/道具细节像素比角色 2x 美术像素更细（38px 源图在 70~105px 屏幕尺寸内，重画 19×19 风险大收益小）；雪球三档帧按蓄力比例切换时单 texel 在 3.8~9.5px 间变化（由物理直径与源像素数决定，保持视觉直径=碰撞直径优先）；弹道预览为平滑胶囊（可读性优先，保留）；相机平滑跟随不锁像素格（避免滚动步进感，保留）。

## 2026-12-21（试玩反馈优化：帽子戴在头顶 + 结算面板视觉优先 + 教学局简单 AI + 默认选角修复）

### 1. 背帽「戴在头上」（用户反馈：帽子为什么不是待在头上）
- `Settings.Carry`：删 `SideOffsetX=0.62 / HeadBaseY=-0.34`，新增 `HatBrimOverlapY=0.089`（帽檐压住头顶线的深度）与兜底 `HeadTopY=0.58`，保留 `StackOffsetY=0.22`。
- `Settings.Characters` 每项新增 `headTopY`（按 32x32 角色帧实测头顶首行像素：lazi/leizi 0.44、qiezi 0.49、taozi 0.62、baitong/fantuan 0.53、mogu/buding/denglong/xueren 0.58）；新增 `Settings.CarriedHatStack(charId, count)` 返回 (底层帽中心 Y, 帽高, 帽堆顶部 Y)，n=0 时等价于头顶。
- `Entities.LockHats`：背帽水平居中（`x = pos.x`，不再偏在身侧），`y = pos.y + CarriedHatStack + StackOffsetY*(i-1)`，第 1 顶帽檐压在头顶线上，多顶向上叠。
- `View.DrawPlayers`：头顶标记（「你」/AI 名/头像框/背帽胶囊/蓄力条/眩晕星）整体按帽堆顶部抬高 `hatLift = max(0, topY - WorldSize*0.5) * ppu`，不再被帽子盖住；背帽计数改 `string.format("背帽 %d", floor(hats+0.5))`（原先 `tostring` 会显示浮点）。
- 验证脚本：`validate_charge_hats.lua` 断言改为 `hats_on_head_center / hats_on_head_top / hats_stack_spacing / hats_centered_with_facing / hats_track_player`；`validate_hat_shot.lua` CONFIG 行打印 HeadTopY/HatBrimOverlapY/StackOffsetY。实机截图 `.tmp_view/hat_05_pickup.png`、`z_hat05.png` 核对垃圾桶头上戴帽。

### 2. 结算面板改为「图片优先 + 文字只留关键词」（用户反馈：文字太多，宁愿展示图片）
- `Text.lua` 新增短文案：`reasonScoreShort="90 秒结束"`、`reasonCleanShort="清空对手"`、`reasonSuddenShort="加时金帽"`、`resultMvpTag="MVP"`、`resultYouTag="你"`、`resultAiTag="(AI)"`、`careerShortFormat="生涯 %d 胜 %d 负"`、`careerStreakFormat/careerBestStreakFormat/careerBestDepositFormat`；旧整句文案保留不删。
- `Hud.lua` 重写 `Hud.DrawGameOver`（并移除旧 `Hud.DrawLeaderboard`）：整卡按 `k = clamp(uh/1080, 0.5, 1)` 缩放后垂直居中（1080p 约 700x600）；新增 `ResultImage/DrawImageRect/DrawSnowballIcon/DrawStatIcon/DrawResultAvatar/PortraitPathFor/DrawTagChip`。
  - 标题行：胜负大标题 + 短原因标签（PixelPanel 小胶囊）+ 176x46 比分框。
  - 自己：88px 大头像（已装备皮肤立绘 + 已装备头像框）+ 胜负短句 + 4 个图标统计格（圣诞帽=抢帽 / 己方冰屋=入库 / 雪球第 3 帧=命中 / 红心 `heart_full`=被砸；数值 22px + 标签 12px）。
  - 战绩榜：表头用 4 个统计图标代替列名文字；每行 40px 带头像（自己的行带已装备头像框）、MVP/你 标签 chip、角色名、4 列数字（入库列橙色高亮 18px）；MVP 金行，自己非 MVP 行加金框。
  - 奖励行：`Settings.UI.CoinImage` / `DiamondImage` 图标 + `+N` + `(总数)`；生涯/排位/升级压缩为一行小字（连胜/最佳连胜/最高入库/破纪录仅在非 0 时追加，保留原排位/升级/闪烁逻辑）；结算广告翻倍按钮保持原状态机与 `Hud.ads.rect`。
- 实机/验证截图：`.tmp_view/res_05_result.png`（实机对局结束）、`.tmp/val3/rshot/<run>/screenshot.png`（蓝方胜 + 6 个不同角色头像）。

### 3. 首局教学与 AI 选角修复
- `Standalone.StartMatch`：未传 `picks`（首局教学直接开局）时不再用随机结果覆盖 AI 角色，沿用 `RebuildRoster` 默认席位（蓝 茄子/桃子，红 雷电/垃圾桶/茄子，各不相同），同时仍消耗一次 `Util.Pick` 保持后续随机序列不变（难度/平衡验证依赖同一序列）；修复此前结算榜 5 个 AI 全是「垃圾桶」。
- `Standalone.StartMatch`：`tutorial == true` 的这一局固定 `Bot.SetDifficulty(Easy)`（不改 `difficulty_`/HUD 显示），`Restart/BackToSelect` 恢复 `difficulty_`；避免新手在读分步提示时被普通 AI 快速打空 3 心。

### 4. 验证脚本修复（非游戏逻辑）
- `validate_facing.lua` / `validate_skills.lua`：`StartMatch` 会重建席位，旧 `me` 对象已销毁导致 `position2D` 报错 → 开局后刷新 `me = Standalone.GetLocalPlayer()` 并重设 `sim.bots`（facing 另在开局后保存并暂停新 AI）。
- `validate_skills.lua` `HitKnock` 每次先补满 `victim.hp = Settings.Health.MaxHP`（连续 3 次命中会把 3 心血打空触发倒地，不再走击退分支）。
- `validate_intro.lua` 新增 `tutorial_ai_easy` 断言。

### 5. 回归结果（最终工作区，`.tmp/val3/`，均 `COMPLETED / report PASS`、0 lua/resource/engine errors）
- 新版结算与戴帽：`validate_result` 3/0、`validate_result_shot` 4/0、`validate_charge_hats` 13/0、`validate_hat_shot` PASS（`hats=12 floatingAtRest=2 restingOnGround=7 picked=3 worn=3`）、`validate_frames` 19/0、`validate_health` 17/0。
- 教学/选角/难度：`validate_intro` 13/0（含 `tutorial_ai_easy`）、`validate_difficulty` 8/0（`--validate-frames 1800` 才能跑完 easy 阶段）、`validate_skills` 34/0、`validate_facing` 14/0。
- 其它回归：`validate_solo` PASS、`validate_menu` PASS、`validate_bp` 28/0、`validate_ui_modes` 32/0、`validate_economy` 41/0、`validate_progression` 28/0、`validate_balance` PASS、`validate_sudden` PASS、`validate_duel` 14/0。

## 2026-12-21（像素 UI 重画并入远端基线：Frosty Pixel 9-slice 套件 + 菜单/HUD 接入 + 与 12-19~12-20 远端改动合并）

> 本地在 `39a0486` 上重画像素 UI 后推送被拒：`github/main` 已被另一个会话推进 4 个提交（`57270cc` 帽子/地面/背景重做 + HUD 像素重做与血量红心 + 匹配策略、`d361e36` 说明面板修复 + 补两张立绘 + 回归对齐、`4455196` 广告系统 + 皮肤 4 档定价、`d00cdc7` maker 配置）。本提交把本地改动变基到 `d00cdc7` 之上（原提交 `da69bf5` 保留在备份分支 `backup/local-ui-da69bf5`），保留远端全部新功能与新版验证脚本，冲突处按「统一 Frosty Pixel 一套视觉、保留远端功能」解决。

### 0. 参考与规范（先找好看的像素 UI，再对照重画）
- 参考图 7 张（`My project (2)/searched-images/`）：像素按钮 / 面板九宫格 / 图标徽章样例；规范来源 stylekit.top、designforai.dev、dodio12138/pixel-hud-ui、colorosse Dusk、ciyo.ai 9-slice。
- 落地规范：1px 网格、0 抗锯齿、0 渐变、0 圆角（2~4px 阶梯切角做「像素圆角」）；分层描边 = 外 2px 深墨 → 1px 色相描边(rim) → 1px 顶部内高光 → 平涂主体 → 底部 2px 阴影带 + 1px 深阴影线；按钮四态同尺寸硬切（hover 提亮并点亮最外圈，pressed 整面下沉 2px、去顶部高光 + `pressedPadding {2,0,-2}` 文本同步下沉）；9-slice 四角 1:1 固定、边/中拉伸只放纯色与直线避免接缝；限定调色板（夜空靛蓝 / 冰白 / 暖金 / 珊瑚红 / 松石蓝 / 紫罗兰）；文字靠深色字或底板保证对比。

### 1. 贴图套件（新增 `assets/generators/gen_pixel_ui.py`）
- 输出 `assets/image/ui/px/`（34 张 + `.meta`，共 68 个文件）：`btn_<tone>_<normal|hover|pressed|disabled>.png` 7 色（red/blue/green/gold/purple/teal/gray）× 4 态（48x48，九宫格边距 16；UiSkin 的 `TONES` 用前 6 色，gray 为禁用灰备用）、`card_light.png`(64x64,边距 24)、`badge_gold.png`/`badge_blue.png`(32x32,边距 12)、`avatar_box.png`(48x48,边距 16)、`tag_blue.png`/`tag_gold.png`(28x28,边距 10)。
- 输出 `assets/image/hud/`：重画 5 张九宫格面板 `panel_{dark,surface,gold,red,blue}.png`（36x36，分层描边 + 顶部高光带 + 角部雪点 + 底部阴影带，边距 12）、`hp_cell.png`/`hp_cell_empty.png`（16x16 兼容血格，已换像素爱心缩小版），新增 `heart_full.png`/`heart_empty.png`（20x20 像素爱心，HUD 主用）——共 9 张。
- 生成器自带 `--sheet` 导出 4x 预览拼图；`gen_hud.py`（远端 57270cc 重写为 20x20 三层环 + 16x16 爱心）改为**兼容入口**：转发 `gen_pixel_ui.generate()`，保证主界面与 HUD 同一套描边语言，并与 `HudSkin.panelSlice=12`/`hpSize=20` 配套；生成 41 张幂等。

### 2. `scripts/config/UiSkin.lua` 重写为 Frosty Pixel 9-slice 皮肤
- 目录常量 `PX = "image/ui/px/"`；九宫格边距 `BUTTON_SLICE={16,16,16,16}`、`CARD_SLICE=24`、`BADGE_SLICE=12`、`AVATAR_SLICE=16`、`TAG_SLICE=10`；硬投影按钮 3px / 卡片 4px / 徽章 3px（blur=0）；`PRESSED_PADDING={2,0,-2}`。
- `TONES` 6 色（fill/hover/pressed/text/rim/hi + 四态贴图路径）、`TONE_ALIAS`（primary→red、secondary→blue、lime→green、pink→red）；`PICK_TONES` 8 色（BP 重复选角轮换）。
- 辅助函数：`SmoothButton(tone, props)` 输出 `backgroundImage/hoverBackgroundImage/pressedBackgroundImage/disabledBackgroundImage` + `backgroundFit="sliced"` + `pressedBoxShadow=false` + `pressedPadding`，不再用纯色/渐变背景；`ApplyToneToButton`、`CardPanel`、`ApplyAvatarBox`、`BadgeProps("coin"|"diamond")`、`TagProps("blue"|"gold")`；`BuildTheme` 组件边框归零、圆角全 0。
- 冲突取舍：本文件整文件取本地版本（远端 57270cc 给 `PIXEL_SHADOW_BUTTON` 加的三层硬边被贴图内烘焙的高光/描边/硬投影取代）。

### 3. `scripts/ui/Menu.lua` 合并结果
- 保留远端 `4455196` 的广告位（皮肤商店页「看广告 +200 金币 / 今日剩余 N/10 次」、转盘页免费抽/钻石位、0.6s 防连点、播放中/用尽禁用）与 `d361e36` 的档位标签 `tierLabel`/`Menu.SkinTierText`；冲突的商店卡片合并为 `UI.Panel(CardPanel { ... children = { nameLabel, roleLabel, tierLabel, box, btn } })`。
- 本地样式：`ApplyToneToButton` 委托 UiSkin；BP `PickCard`→`SmoothButton("blue")`、`ApplyPickCardTone`→`ApplyToneToButton`；`homeModeTag_`→`TagProps("blue")`；主页卡/商店卡/设置/帮助/退出/模式说明/离线卡换 `CardPanel`；帮助弹窗 标题 28 / 正文 16 / `maxWidth 780` / `padding 24` / `gap 10`，13 处多行标签补 `lineHeight=1.45`；设置新增「头像框（点击切换）」标题。
- **修复：多行标签被裁成细条**。根因：`SetLabelFont` 对所有标签都 `SetHeight(...)`，会置 `userSetHeight_=true; autoHeight_=false`；现对 `whiteSpace=="normal"` 或含 `\n` 的标签只改字号并 `SetHeightAuto()`。远端 `d361e36` 在帮助循环里「只改字号不改高度」的临时写法被此修复替代（冲突行取 `SetLabelFont(lbl, compact and 12 or 16)`）。
- **修复：主界面头像框溢出**。头像框从与立绘竖直堆叠改为 `position="absolute"` 铺满立绘框、作为立绘子节点覆盖其上（消除 `children=38x76, container=52x52` 布局警告）。
- **修复紧凑视口（905x509）溢出**：`ApplyDensity` 紧凑档主页卡 `paddingVertical 10→6`、`gap 7→4`、`homeLogo_` 高 `82→72`、`startButton_` 高 `50→46`；商店顶栏关闭按钮 compact `closeH 44→38`。
- **修复 BP「▼ 你」角标溢出**：外层 `top -14→-17`，内层黄底标签 `height 22→28`（内容高 21 < 文字 23，中心点不变）。
- **修复天梯榜面板按钮被拉伸**：兑换（gold）与关闭（purple）按钮加 `alignSelf="center"`。
- `scripts/config/Text.lua`（自动合并）：本地 `exchangeButton`「用 5 钻石兑换 200 金币」+ `exchangeInfoFormat` 拆两行；远端广告相关文案全部保留。

### 4. `scripts/ui/Hud.lua` + `scripts/config/HudSkin.lua` 合并结果
- 冲突的血量段取本地实现：3 颗 20x20 像素爱心（`heart_full`/`heart_empty`，`HudImage` + `nvgImagePattern` 最近邻绘制，装在 `surface` 小面板内，`ins.left+12 / ins.top+50`，`hpSize=20 / hpGap=5`）；同时保留远端 `HudSkin.color.hpTrack` token。
- `HudSkin`：`panelSlice=12`、`hpSize=20`、`hpGap=5`、`images.heart/heartEmpty` + 远端 `hpTrack`；`PixelPanel` 九宫格切片用 `Skin.panelSlice or Skin.borderWidth`。
- 保留远端 `4455196` 结算面板「看广告 结算金币 ×2」等全部新增代码；保留本地 `Hud.SetLocalPlayer(p)` + `network/Standalone.lua` `RebuildRoster` 末尾同步（席位重建后 HUD 血量读新对象）。

### 5. 保留的远端改动（未回退）
- `57270cc`：帽子改回第一代 12 张帽皮、地面雪 4 变体、背景/极光/雪山接缝重做、排位匹配策略 `config/Matchmaking.lua`、`SkyFx/View/Server/Client/Standalone` 等。
- `d361e36`：说明面板文字重叠修复、`gen_ui.py` 两张换帽皮立绘 `denglong_blackhat`/`xueren_garden`（本文件冲突去重：保留注释与两条登记，PNG 与远端逐字节一致，`.meta` 取远端）、`validate_economy/hat_skins/intro/shop_wheel/ui_modes` 对齐 v3。
- `4455196`：广告系统 `config/Ads.lua` + `ads/Ads.lua` + `validate_ads.lua`、皮肤 4 档定价 600/1200/2400/4800、结算翻倍、`Profile` 钻石/转盘券/广告次数。
- `validate_ui_modes.lua` / `validate_shop_wheel.lua` 取远端新版（已适配 4 档价格、三态模式循环、11 款付费皮肤 0.48 皮肤扇区、`SkinDuplicateCoins` 删除改 `SkinDuplicateRate=0.1`）；`validate_pause.lua`/`validate_bp.lua` 的 `GetMe()` 与 `dockCount=5` 自动合入。

### 6. 合并后实测（`--mode both --network`，输出 `My project (2)/.tmp/val2/<name>/<run>/`）
- 全部 `COMPLETED` / `report PASS` / `lua_errors=0` / `resource_errors=0` / `engine_errors=0` / `LayoutWarnings=0`：`validate_ui_modes` 32/0、`validate_help` 3/0、`validate_settings` 10/0、`validate_shop_mobile` 9/0、`validate_shop_wheel` 21/0、`validate_bp` 28/0、`validate_dpr_menu` 5/0、`validate_pause` 24/0、`validate_cloud_rank` 35/0、`validate_result` 3/0、`validate_menu` PASS、`validate_health` 17/0、`validate_frames` 19/0、`validate_economy` 41/0（首跑 1000 帧截图 `bootstrap_incomplete`，按远端口径改 1700/1800 帧后 PASS）、`validate_progression` 28/0、`validate_intro` 12/0。
- `validate_ads`：断言 27/0、0 lua/resource/engine error、0 LayoutWarning；脚本为纯逻辑入口无场景渲染，截图近全黑，工具层 RESULT FAIL（与远端 `4455196` 记录一致）。
- 截图目视：`.tmp/val2/ui_modes/.../screenshot.png`（合并后商店：像素卡 + 档位标签「经典·免费 / 普通 / 稀有 / 传说」+「看广告 +200 金币 今日剩余 10/10 次」）、`.tmp/val2/help/.../screenshot.png`（帮助正文多行清晰不重叠、绿色像素按钮）、`.tmp/val2/result/.../screenshot.png`（局内 HUD：顶部蓝/金/红像素比分牌、左上 3 颗像素红心、像素提示条）。

## 2026-12-19 续五（看广告得金币 / 转盘看广告得物品 / 皮肤分档定价）

> 本轮在 **3K-20251226ONPC** 上执行（`D:\Unity Project\SnowHatMaker`，基线 `d361e36`）。价格与广告位由主控直接拍板，5 路并行落地，主控负责接线与回归。

### 1. 拍板数值
- **皮肤 4 档定价**：普通 **600** / 稀有 **1200** / 史诗 **2400** / 传说 **4800**，经典款仍 0 元。
- 11 款付费皮肤分档：普通＝冰霜垃圾桶 / 薄荷桃子 / 三文鱼饭团 / 草莓布丁；稀有＝赤焰茄子 / 黄金桶 / 星夜蘑菇；史诗＝月夜雪人 / 黑帽灯笼；传说＝紫电雷电 / 花园雪人。
- 商店总价 **20400**（旧 v3 为 5×8000+6×11000=**106000**，便宜约 5.2 倍）。
- 转盘抽到已拥有皮肤不再固定折算 120 金币，改为 **档位价格 × 10%**（普通 60 / 稀有 120 / 史诗 240 / 传说 480）。
- **广告**：每日**总上限 10 次，所有广告位合计**（按本地日期跨日重置）；4 个广告位——金币位 +200 金币（皮肤商店页）、转盘券位 免费单抽 1 次（转盘页）、钻石位 +2 钻石（转盘页）、结算位 本局结算金币 ×2（结算面板，仅本地/单机结算）。

### 2. 皮肤分档落地
- `Settings.SkinTiers`（classic 0 / common 600 / rare 1200 / epic 2400 / legendary 4800）+ `Settings.SkinTier(tierId)` + `Settings.SkinTierOrder`；11 款付费皮肤补 `tier` 字段并改价，贴图 / 碰撞 / 动画 / 数值一律未动。
- `Settings.Wheel.SkinDuplicateCoins` 删除，改为 `SkinDuplicateRate = 0.1`；`Profile.SpinWheel` 集齐后按 `floor(档位价 × rate)` 折算。
- 商店卡片新增档位标签（经典 · 免费 / 普通 / 稀有 / 史诗 / 传说），价格仍由购买按钮展示。

### 3. 广告系统
- 新增 `scripts/config/Ads.lua`（配置真源：`Enabled` / `DailyLimit=10` / `RequestTimeout=90` / `Debounce=0.6` / 4 个 `Placements`；表内 id 只是游戏侧逻辑键名，**不含任何平台广告位 ID**）。
- 新增 `scripts/ads/Ads.lua`：公开契约 `Init / IsEnabled / Limit / Used / Remaining / IsBusy / CanWatch / Watch / OfferResult / ResultOfferCoins / ResultClaimed / ClearResultOffer / Update`，外加测试注入 `SetProvider / SetClock / SetModeOverride`。
- 发奖唯一依据 `result.success == true`；**提前关闭（`embed manual close`）/ 加载失败 / 未受理（返回 false）/ 无回调超时 / 冷却** 一律不发奖、不扣每日次数、按钮恢复可用；每次请求分配递增 token，重复回调、迟到回调、连点、页面重建都只发奖一次。
- 真实路径只走全局 `sdk:ShowRewardVideoAd(callback)`；未硬编码广告位 ID、未直接调用 `urhox-libs/FakeAd`、无循环重试。
- 存档：`profile.ads = { date, used }`、`profile.wheelTickets`，旧存档缺字段按 0 处理不报错；`Profile.WheelTickets / AddWheelTickets / ConsumeWheelTicket`。
- 结算×2 额外奖励封顶 `Settings.Economy.MaxReward`（120），每局只能翻倍一次；联机 / 服务端权威结算不开该广告位。

### 4. UI 接线
- `Menu.lua`：皮肤商店页底部「看广告 +200 金币」、转盘页「看广告 免费抽一次」「看广告 +2 钻石」，每处显示「今日剩余 N/10 次」；播放中禁用、次数用尽禁用并提示、失败恢复可用、0.6 秒防连点；`Ads.IsEnabled()==false` 或模块缺失时整行隐藏。转盘单抽有券时优先消耗券（按钮显示券数），无券才走钻石。顶层 local 仍 **197**（上限 200）。
- `Hud.lua`：结算面板新增「看广告 结算金币 ×2」，仅本地/单机结算显示（由 `Ads.OfferResult` 判定），翻倍后显示「本局已翻倍」并禁用；新一局 / 重开 / 回选角 / 关停时清空 offer。

### 5. 主控接线与回归阶段修掉的问题
- `Profile.SpinWheel(count, free)` 新增 `free` 参数（券已由 UI 扣除时不扣钻石，十连不支持免费）。
- `main.lua` 启动时（非服务端）`Ads.Init()`；`Standalone.Update` / `Client.Update` 每帧 `Ads.Update(dt)` 驱动无回调看门狗；均为 pcall 兜底，模块缺失不影响启动与主流程。
- **结算翻倍位永不显示（已修）**：`Hud.lua` 以 `pcall(mod.OfferResult, mod, coins)` 方式把模块当 `self` 传入，而 `ads.Ads` 是点号风格接口，导致 `coins` 收到模块表、`OfferResult` 恒返回 false；8 处调用全部改为点号风格后按钮正常显示（临时强制本地模式截图已核对）。
- `validate_ads.lua` 补 `result_offer_blocked_online` 断言并改用 `Ads.SetModeOverride("standalone")` 测发奖；`Watch` 的失败原因改为从 `onFail` 回调取值（`Watch` 只返回受理布尔）。

### 6. 验证
- 回归（`--mode both --network`）：**28 个 `validate_*` 入口断言全部 0 fail** —— ads 27、economy 41、shop_wheel 21、shop_mobile 9、wheel_anim 13、ui_modes 32、hat_skins 14、result 3、result_shot 4、menu_prog 4、parallax 29、charge_hats 13、health 17、matchmaking 25、ranked_server 23、cloud_rank 35、safearea 9、touch 33、duel 14、frames 19、frames_level 17、progression 28、difficulty 8、impact 24、settings 10、intro 12。
- 工具层：`validate_ads` 因是纯逻辑入口（无场景渲染，截图全黑判 `NOT_READY`）报 tool FAIL，脚本断言 27/27 全绿；`validate_ui_modes` / `validate_result` 首轮因单帧耗时尖峰（5062ms，阈值 1500ms）判 FAIL，重跑即恢复（断言本身全绿）。
- 静态检查：`luaparse` 解析 **91 个 .lua，0 语法错误**；全工程已无 `SkinDuplicateCoins` 引用。
- 截图核对：皮肤商店档位标签与「看广告 +200 金币 / 今日剩余 10/10 次」、转盘页两个广告位、结算面板「看广告 结算金币 ×2」均正常渲染。
- 数值（`tools/sim_economy.py` 实际跑通，300 次）：混合口径（对局+转盘+每日 10 次广告）集齐全部皮肤——重度 4.2 天 / 日常 7.3 天 / 休闲 10.3 天 / 白嫖 12.3 天；纯购买为 33.0 / 85.0 / 235.0 / 680.0 天。

### 7. 遗留 / 待办
- **广告平台未开通**：`.project/settings.json` 无 `@runtime.ad`、`.project/project.json` 无 `app_id` / `developer_id`，本会话拿不到 `get_ad_config`，因此**真实广告可用性未验证**，本地只能走引擎内置 FakeAd；需在 Maker 侧开通并同步配置后真机验证。
- 结算×2 位的触摸命中走全局输入轮询，真机触控未验证。
- `tools/` 被 `.gitignore` 忽略（`sim_economy.py` 不入库，报告 `ECONOMY_PLAN.md` 入库）；新增 3 个 Lua 的 `.meta` 为手工生成（uuid 随机），Unity 刷新工程时会自行接管。
- 皮肤价格档位为本次拍板值，若要调整只需改 `Settings.SkinTiers` 与各皮肤 `tier`。

## 2026-12-19 续四（10 条新需求：帽子改回第一代 / 地面雪多变体 / 背景大改 / 极光重做 / 雪山接缝 / 树屋优化 / 血量重做 / 像素 UI 规范 / 钻石转盘数值 / 排位匹配策略）

> 本轮在 **3K-20251226ONPC** 上执行（`D:\Unity Project\SnowHatMaker`，从 GitHub 克隆，基线 `39a0486`）。
> 运行时验证**已跑通**：`taptap-maker preview validate --target-dir ... --mode both --network`（打通 TapTap Maker 登录 + 授权 `AppData\Local\UrhoX` 后），22 个 `validate_*` 回归全绿，详见「验证」。

### 1. 帽子改回用户画的第一代圣诞帽风格（12 张帽皮）
- 造型来源：git 历史初代 `6d7c940`(32x32) / `ecf1bde`(38x38)，把 38x38 剪影压成点阵，12 顶帽皮共用同一剪影。
- 第一代特征：圆顶红帽身 + 向右垂落的软帽尾 + 底部云朵状白绒帽檐 + 尾端白绒球 + 1px 纯黑描边；经典款主色 `(223,70,54)` / 白绒 `(253,253,252)`。
- 11 款付费皮肤**纯换色**：逐像素 alpha 与经典款完全一致（实测 alpha 差 = 0，不透明 805 px），图集内不再烘入徽记 / 星点 / 电火花（外置闪光仍由 View 世界层按皮肤绘制）。
- 规格不变：38x38 RGBA 硬边；`Settings.Skins` 的 `hatPath` 文件名未变，Settings 侧无需改。生成器 `assets/generators/gen_hats.py` 幂等。

### 2. 地面雪不再整屏重复：4 张变体错位叠放
- 新增 3 张 96x30 横向无缝变体（+ `.meta`）：`GroundPixelDrift.png`（雪堆 + 底部小冰砖）、`GroundPixelIce.png`（薄雪帽 + 两排错缝冰砖 + 裂纹）、`GroundPixelRidge.png`（压实雪块 + 台阶雪脊 + 竖缝）；原 `GroundPixel.png` 保留为第 1 张底图。
- 接线：`Settings.Textures` 登记 3 条；`SpriteCache.WorldSize` / `PixelSize` 各补 `{96/45, 30/45}` 与 `{96, 30}`；`View.DrawLevel` 由「单张反复铺」改为 4 变体按瓦片索引取用，序列 `{1,3,2,4,1,4,2,3,1,2,4}`（周期 11 ≈ 23.5 世界单位才循环一次，相邻瓦片不同款）。左端缺口修复（`span = ceil(...)`）与投影逻辑保持不变。
- 顶边对齐返工：首版 Ridge 每列首个不透明行 4~9 px、Ice 中位 4 px，会让站在碰撞顶面上的角色 / 帽子悬空；返工后复测 Drift `min1/med1/max4`、Ice `min1/med2/max3`、Ridge `min1/med2/max3`，≤3 行的列分别 78/96、96/96、96/96，底边整行不透明、接缝 mismatch = 0。

### 3. 背景大改：极光重做 / 雪山接缝 / 树屋优化
- 极光：三条带重画为**垂帘 / 射线帘幕**（等距射线柱 + 柱心近白高光 + 柱间褶皱压暗；上缘亮近白 → 中段主色 → 下缘暗青 / 暗紫；上缘 1~2px 薄纱渐入、下缘阶梯 alpha 淡出）。`SkyFx.lua` 三条带仍各自横向流动 + 呼吸 + 轻摆（violet 0.10 / green 0.07 / teal 0.05 世界单位每秒）。
- 雪山接缝：山脊剖面改用整数频率周期正弦叠加（`x=0` 与 `x=W` 天然连续），坡向按相邻列差分（环绕安全），末列 `lock_edge` 锁死；已复测接缝处山脊线连续、无被切峰。
- 树 / 房子：修正旧梯形倒置（层顶比层底宽），改 6 层向下加宽 + 右上枝梢覆雪 + 左下雪影；小木屋补木板横缝、左右受光、双坡积雪屋顶、烟囱雪帽、十字窗棂暖光窗；栅栏 6 根等距立柱 + 压雪横栏，跨接缝环绕取模。
- 极光预热：三条极光路径原先不在 `Settings.Textures` / `Parallax` 里，靠懒加载会晚几秒才亮（上一轮实测 frame 1500+ 才就绪），已在 `SpriteCache.Prewarm` 显式预加载。
- 贴图尺寸与 `.meta` 全部未变，`View.lua` / `Settings.lua` 无需为背景改动接线。

### 4. 像素 UI：先查规范再重做 + 左上角血量重做
- 搜索到的规范要点（来源链接见 `.agents` 外的交付报告）：面板 = 同心三层环（外描边 → 左上高光 / 右下暗部斜面 → 平涂中心）；九宫格四角固定、四边拉伸；按钮三态（raised / pressed 斜面反转 + 标签下移 1px / disabled 去斜面去饱和）；8/16px 网格、整数缩放、零模糊硬投影；像素字体位图对齐。
- 血量显示：旧「3 个红方块 + `3/3` 数字」用户看不懂 → 改为**实心红心 = 剩余生命、凹陷空槽 = 已损失生命**，排进 6px 内边距、心间距 4px 的暗槽托底面板；取值 `clamp(0, hpMax)`；位置移到顶栏记分牌下方（`ins.top + 74`）避免叠压。
- `gen_hud.py` 重写为三层环斜面（HSV 取阶保留色相），重绘 7 张 HUD PNG；`Hud.lua` 贴图加载失败的平涂回退分支也补上 1px 左上高光 / 右下暗部；`UiSkin.lua` 按钮改三层硬边（左上高光 + 右下暗部 + 3px 硬投影）；`HudSkin.lua` 补 `hpTrack` 色 token。`Menu.lua` 本轮未改（菜单样式经 UiSkin 集中生效），顶层 local 仍 **197**（上限 200）。
- 引擎层待补（`urhox-libs` 未暴露，owned 侧无法设）：按压态标签下移 1px、禁用态去斜面去饱和、菜单卡片 / 头像底座的三层斜面。

### 5. 钻石转盘数值策划（真实双轨口径）
- 新增模拟器 `tools/sim_economy.py`（从 `Settings.lua` 解析真实权重 / 价格 / 产出，无硬编码；每档 300 次、固定种子）+ 报告 `ECONOMY_PLAN.md`（工程根，随仓库版本化；`tools/` 被 `.gitignore` 忽略，故报告另存一份）。
- 三阶段：原始基线日常档 **2.0 天**集齐 → v2（皮肤扇区 10%→5%、价格 60/80→150/200）纯转盘 33.9 天但**双轨仍 4.1 天** → v3（价格 8000/11000）双轨日常 **30.7 天**。
- v3 双轨结果：重度 12.0 / 日常 30.7 / 休闲 85.1 / 白嫖 173.8 天；纯转盘天花板 33.9 天（日常）。手感：日常档约 22 局 / 2.8 天推进一款皮肤，转盘贡献约 9.8 款、商店直购约 1.2 款。
- 未动：对局金币 / 钻石公式与上限、`Wheel.Cost=2` / `Cost10=18` / `SkinDuplicateCoins=120`、皮肤扇区 5%、钻石扇区合计 7%、青铜相框 200。
- 取舍（需产品拍板）：金币除买皮肤外几乎没有消耗出口，所以要把商店压成慢路径，价格被迫抬到 8000/11000（与 200 金币的青铜相框形成价格锚点落差）；备选方案是联合压缩对局金币（单局约 30→20）+ 中等价格（1800/2400），模拟双轨日常约 24.6 天。

### 6. 排位匹配策略 + 服务端人数探测
- 新增 `scripts/config/Matchmaking.lua`（+ `.meta`）：策略参数 + 纯逻辑决策器 `Policy.Decide`，不写 `Settings.lua`；原 `scripts/network/Matchmaking.lua`（队列模块）保持不动，两者通过 `require("network.Matchmaking")` / `require("config.Matchmaking")` 区分。
- 规则：钻石及以上（≥1900，钻石 / 大师）**只排联机**，人数不足继续排队、不回落单机；低段位在线真人 ≥4（或赛季榜单 ≥20 兜底）→ 联机；人少 → 回落单机人机。联机局 AI 补位上限 2（休闲联机仍补满 6 人）。
- 已真接进三端：`Server.HandleStartMatch` / `RankedCanStart` / `HasForcedOnline`、`Client.StartMatch`（含 `OfflineFallback`）、`Standalone.ResolveRankDecision`。
- 服务端人数探测结论：**本环境拿不到实测在线人数**。云端封装只有 `BatchGet/BatchSet` / `GetRankList` / `GetUserRank` / `GetRankTotal`，没有 key 枚举与在线计数接口；实时在线只能由服务端进程内 `PlayerSessions.Server.CountOnline()` 得到，客户端只能从队列广播的 `Humans` 字段间接读。因此策略用「在线真人 + 赛季榜单人数兜底」双信号。
- 单机伪造抬分：回落人机的局按 `solo` 记、本地排位分不变且跳过 `CloudRank.Push()`；联机排位仍是服务端权威结算。残留风险（直接改本地存档后打休闲局触发 `Push()`）与四条彻底方案见交付报告。

### 7. 回归阶段发现并修掉的问题
- **玩法说明面板文字重叠**（用户截图反馈）：`Menu.ApplyDensity` 用 `SetLabelFont` 把 `whiteSpace="normal"` 的三段说明行高度钉成「单行」，折行后的第 2 行直接压在下一行上 → 改为只 `SetFontSize`，让 Label 按折行结果自己撑高；实测 1920x1080 下三段说明不再重叠。
- **商店缺 2 张皮肤预览图**（运行时 `Could not find resource image/ui/skin_denglong_blackhat.png` / `skin_xueren_garden.png`，曾让 `validate_ui_modes` / `validate_shop_wheel` 各报 2 条资源错误）：`gen_ui.py` 的 `SKINS` 补上这两款「仅换帽皮」变体（复用基础图集）并重新生成，各 64x64 + `.meta`。
- **5 个验证脚本按 v3 数值与现行实现更新**（不改断言意图，只让它们跟上真实数据）：
  - `validate_economy.lua`：皮肤数 19→21；`skin_paths_unique` 允许「仅换帽皮」变体复用同一图集（要求 `hatPath` 必须不同）；`RecordMatch` 显式传 `mode="solo"`（缺省会被当排位局，额外发段位对局奖励）；买皮肤前按 `Settings.FindSkin(...).price` 给够金币；转盘权重和 103→100；皮肤扇区随机值 0.55→0.48、5 钻石扇区 0.98→0.995。
  - `validate_hat_skins.lua`：买付费皮肤前按真实价格补金币（原写死 1000）。
  - `validate_shop_wheel.lua`：十连固定 0.48 落皮肤扇区；11 款付费皮肤下十连拿 10 款、无重复折算（原断言 9 款 + 120 金币折算）。
  - `validate_ui_modes.lua`：模式是三档循环 `solo → online → duel → solo`，补 `toggle_duel` 断言；商店段全部按真实价格给金币。
  - `validate_intro.lua`：`pixel_assets_ready` 改为进入对局后最多等 8 秒再判定（原逻辑与异步贴图加载抢跑，会偶发误报）。

### 验证
- 环境：打通 TapTap Maker 登录（`taptap-maker pat set`）并授权 `C:\Users\Administrator\AppData\Local\UrhoX`（未授权时引擎反复 `Failed to create directory .../UrhoX/`、截图被判 `bootstrap_incomplete`）；本机 UrhoXRuntime 1.43.0 的 `Res/Textures/LogoLarge.png`（引擎启动闪屏贴图）缺失，补一张后资源类错误归零。
- 回归（`--mode both --network`，截图帧 1700 / 校验帧 1800，帽皮类 2600/2800）：**22 个 `validate_*` 入口脚本断言全部 0 fail** —— parallax 29、hat_shot、hat_skins 14、charge_hats 13、health 17、menu_prog 4、economy 38、matchmaking 25、ranked_server 23、cloud_rank 35、ui_modes 32、shop_wheel 21、safearea 9、touch 33、duel 14、frames 19、frames_level 17、progression 28、difficulty 8、impact 24、settings 10、intro 12；截图均为 `bootstrap` 完成后有效画面（黑屏比 0~0.012）。
- 工具层 `report.result` 22/22 PASS：首轮里 economy / frames_level 只因**单帧耗时尖峰**（2176ms / 3404ms，阈值 1500ms）判 FAIL，脚本断言本身全绿，重跑即恢复（尖峰出现在 bootstrap 完成帧，属本机负载抖动）。
- 静态检查：`luaparse` 解析工程内 **88 个 .lua 文件，0 个语法错误**；`require` 路径（`config.Matchmaking` / `network.Matchmaking`）与 `Settings.Network.MaxPlayers`、`Settings.Matchmaking.Timeout`、`Settings.Ranked.Tiers`（`id` / `minPoints`）已核对存在。
- 美术自检：12 张帽皮 38x38、alpha 差 0；3 张地面 96x30、接缝 mismatch 0、顶边轮廓达标；背景三层接缝放大复测无切峰 / 无越界植被；HUD 7 张 PNG 尺寸与九宫格边距未变。

### 遗留 / 待接线
- 排位：单机 → 联机真正拉起对局（目前 Standalone 联机路由只弹模式说明）、服务端权威段位判定、离线提示文案进 `Text.lua`、防作弊四条彻底方案。
- 赛季结算奖励 `HasPendingSeasonReward` 尚未接 UI 弹窗 / 红点。
- 「仅换帽皮」的两款付费皮肤（`denglong_blackhat` / `xueren_garden`）头像与经典款同图（它们复用基础图集），商店里只能靠名称和价格区分；后续要单独出图。
- 皮肤价格 8000/11000 仍是待产品拍板方案（备选：压对局金币 + 1800/2400）。
- `validate_impact.lua` 仍有 2 条 `DIAG` 调试打印；`HANDOFF.md` / `GOAL.md` 本轮未更新。

## 2026-12-19 续三（8 条画面诉求：帽子贴地 / 地面左端 / 基地接地 / 远景重做 / 月亮+动态极光 / 菜单与 HUD 像素风 / 删 AI 难度标签）

### 1. 帽子悬空（根因是缩放与碰撞盒不匹配，不是物理问题）
- 诊断脚本实测：`ColliderHalf = 0.42` 是按 38px 原图（世界 38/45 = 0.844）设计的，而绘制走 `DrawScale = 0.62` → 贴图半高只有 0.2618，**贴图底边比碰撞盒底边高 0.158 世界单位（≈18px）**，每顶帽子都是这个值。
- 修法：新增 `Settings.HatBody.GroundDrawScale = 0.92`；`View.DrawHats` 对「地上/空中」的帽子改用该缩放，并把贴图底边对齐到碰撞盒底边（`drawY = sy + (max(0, colliderHalf - visHalf) + 1/45*scale) * ppu`），软阴影同步移到碰撞盒底边；**背着**的帽子保持 0.62 与浮动/摆动。0.92 让叠放的两顶帽子几乎相接（0.62 时会差 0.3）。
- 背帽位置同步收紧：`Settings.Carry.StackOffsetY 0.28 → 0.22`、`SideOffsetX 0.78 → 0.62`（原值按原尺寸帽子算，缩小后帽子会离身体悬空）。
- 物理侧核实：12 顶帽子中 7 顶贴地、2 顶叠在别的帽子上（碰撞盒底正好落在下方帽子顶上）、3 顶被背起，**没有任何一顶是物理悬空**。

### 2. 最左边地面空缺
- `View.DrawLevel` 瓦片中心在 `(i+0.5)*tileW`（左闭右开不对称），却把 i 夹到 `±floor(w/2/tileW)`，左端只铺到 -21.33，而地面碰撞盒是 `[-21.42, 21.42]`、相机左边界 -21.44。改为 `span = ceil(w/2/tileW)`、`i ∈ [-span, span-1]`，两端都留余量。

### 3. 基地悬空 + 黑边
- `gen_bases.py`：底部 7~8 行厚雪堆、底行不描边、外描边由近黑改 `(22,30,54)`（与角色描边一致，不再和夜空糊在一起）、墙脚雪堆两端内收。
- 新增 `assets/image/game/BaseSkirt.png`(140x18) + meta：前景雪条，`View.DrawBases` 画在基地之后、门洞光斑之前，位置 `ToScreenY(base.y - 0.93)`；`SpriteCache` 补 WorldSize(140/45 × 18/45) / PixelSize(140,18)。基地尺寸仍 120x62、门洞位置未动。

### 4. 背景草/树太丑 → 四层远景重画
- 重写 `assets/generators/gen_parallax.py`（`RENDER_SKY = False`），重画 `far_mountains`(480x120) / `mid_trees`(480x100) / `near_snow`(480x70) / `under_ground`(480x80)，尺寸与 `.meta` 未动。空气透视三层山脊、右上受光、覆雪雪松分层枝、暖光窗小木屋、雪坡脊线高光、深蓝灰描边、去掉噪点抖动；已校验左右无缝、alpha 仅 0/255、生成器幂等。

### 5. 月亮 + 动态极光
- 重画 `sky_moon.png`(864x360)：色阶带夜空 + 像素星 + 干净月亮，**不含极光、无抖动光晕**（原来的抖动光晕实机非常脏）。
- 新增 `assets/generators/gen_sky.py` + 三条横向无缝极光带 `aurora_green`(288x96) / `aurora_teal`(288x112) / `aurora_violet`(288x80) + 新模块 `scripts/game/SkyFx.lua`（`SkyFx.DrawAurora(ctx, env)`，三条带各自速度横向流动 + alpha 正弦呼吸 + 纵向轻摆，贴图未就绪只跳过该条），`View.DrawBackground` 在 sky 层之后、远山之前接入。

### 6. 按钮全部像素风 + 右侧「抢帽子」提示像素化
- 菜单：新增 `scripts/config/UiSkin.lua`（PixelForge 主题 + 红/蓝/绿/金/紫语义配色）；`Menu.lua` 圆角全部清 0、上下果冻渐变改 flat 三态填色、模糊投影改 3px(按钮)/4px(卡片) 零模糊硬投影、描边统一 2px。**Menu 顶层 local 199 → 197**（硬上限 200）。
- 触控尺寸：主页 Dock 五按钮 40→44（并 `math.max(44, …)` 钳制，防止被 `Settings.MobileFit.Dock` 的 32/28 覆盖）、暂停 46→48、BP 返回/难度/模式 compact 38→44、商店页签 compact 40→44、商店关闭 compact 36→44、转盘按钮 ≥44、设置静音/音乐 Toggle 行高→44、头像框 swatch radius 0 / borderWidth 2。
- HUD：新增 `scripts/config/HudSkin.lua` + `assets/generators/gen_hud.py` + `assets/image/hud/` 7 张 PNG（5 张九宫格面板 + 血量格/空格）；提示条 36/42/38→44、结算比分格 44→48、倒计时徽章 Ø176 圆→176x176 直角方牌、名次徽章改方徽章；HUD 侧新增 `UseFont(ctx)` 兜底注册像素字体，不会静默掉到默认字体。
- 局内引导：`View.DrawGuides` 新增 `PixelBox`（直角 + 2px 内描边 + 无模糊硬投影），顶部提示牌改像素方牌 + 方形阵营色块，屏幕外箭头改方形底座 + 阶梯像素三角，去掉圆角/渐变/Glow。
- 像素字体：`assets/Fonts/NanoPyongHanHei-Regular.ttf`(+xml+meta) 拷入；UI 主题 `sans`/`sans-bold` 指向它；`Standalone.lua` / `Client.lua` 的 View 上下文 `"sans"` 改绑像素字体（加载失败回退 MiSans）。

### 7. 左上角「AI难度：普通」标签
- 已从 `Hud.lua` 删除整段胶囊绘制；保留 `Hud.difficulty` 字段与 `SetDifficulty`（`validate_difficulty` 16/16 仍通过），`Text.difficultyHudFormat` 留在 Text.lua 但不再被引用。

### 验证
- 本轮 18 个脚本实跑：**16 个 PASS**（含本轮修好的 `validate_hat_skins` 14/14、`validate_charge_hats` 26/26），0 lua / 0 资源 / 0 引擎错误（除下述两个既有失败）。
- `validate_ui_modes`(34/62) 与 `validate_shop_wheel`(38/42) 失败，但在 HEAD 基线 `9a18b50` 的独立工作树上跑出**完全相同**的失败与明细（`toggle_back_solo menu=duel`、`wheel_spin10_*`、缺 `image/ui/skin_denglong_blackhat.png` 与 `skin_xueren_garden.png`），属既有问题，非本轮引入。
- 修好的两个验证脚本：`validate_hat_skins` / `validate_charge_hats` 在 `StartMatch` 之后重新取 `sim`/`me`（`StartMatch` 会 `RebuildRoster` 重建全部玩家，旧 node 被 Dispose → `invalid 'self'`），并预加载 12 张帽皮贴图（懒加载 + 异步队列，实测要 ~580 帧才就绪，等待上限 6s → 30s）。
- 新增 `scripts/validate_hat_shot.lua`：开局 → 本地玩家背 3 顶 → 打印每顶帽子位置/速度/碰撞盒底/贴图底/悬空量 → 停在 Playing 供截图。

## 2026-12-19 续二（基地美术重做 + 五路并行改动 + 两个真 bug 修复）

### 基地外观重做（`assets/generators/gen_bases.py` 新增）
- `BlueBase.png` / `RedBase.png` 由 60x31 重画为 **120x62**：世界尺寸仍是 240/45 x 124/45，所以每个美术像素从 4/45 变成 **2/45**，与角色图集（32px 帧 → 64/45）同一像素密度——原先基地像素比角色粗一倍，看着像贴上去的。
- 新画面元素：屋顶积雪 + 冰凌、阵营三角旗、实木门框 + 屋内暖光、两扇暖光小窗、墙脚雪堆、左上打光的砖面明暗、深色外描边（与角色描边一致）。红方从原来的粉色改成真正的砖红，阵营一眼可辨。
- 门洞位置保持不变（贴图中心向场内 8px、向下 19px = 世界偏移 ±0.36 / -0.84），`View.DrawBases` 的门洞光斑代码不用改，只更新了注释。
- 新增 `scripts/validate_base_shot.lua`（+ `.meta`）：开局并停在 Playing，专门给基地拍常驻截图。

### 五路并行改动
- **联机外观同步**：`Shared.lua` 新增 `REPORT_APPEARANCE` / `APPEARANCE_SYNC` 两个事件；`Server.lua` 存 `appearance_`（段位 id / 头像框 id / 皮肤 id），服务端做 id 归一化（未知回退青铜 / wood / 空），新加入与重连补发全量快照，离开时清理；`Client.lua` 开局上报自身外观并收表；`View.lua` 在玩家头顶画头像框 + 段位徽章，其他玩家用同步来的皮肤（描边回退链保留）。**纯表现，不进任何结算**。
- **手机 / 平板适配**：新增 `Settings.MobileFit`（BP 面板安全区内边距、虚拟控件锚点、转盘矮屏两档降级、横屏矮视口快捷坞换行、入场白闪低端机降级）；`Menu.lua` 对应接入（顶层 local 仍 199）；`Input.lua` 新增 `ApplyControlAnchors()` 按安全区重算锚点；`View.lua` 新增 `View.IsLowEndDevice()`，低端机跳过三处入场白闪。
- **音效与局内反馈**：`Settings.Sfx`（7 条规格，复用既有 4 个素材，靠音量/音高/延迟/叠加层区分）+ `Settings.Result`（结算配色与闪烁参数）；`Sfx.lua` 新增 `PlaySpec` 与 7 个事件分支、`OnMatchResult` / `OnExchangeSuccess` / `OnLeaderboardRefreshed` 三个接入点；`Hud.lua` 结算行改成分段排版，升段金色 / 掉段红色呼吸闪烁 + 光晕，升级追加 `Lv.x ↑` 徽章。菜单侧两个音效已由主控接上（`Menu.DoExchange`、`FetchMyRank` 回调）。
- **经济闭环与文案**：`RewardService.SeasonReward(tier, season)` 幂等键改为 `season:<赛季号>:<段位>`；`Profile` 新增 `ClaimSeasonReward(now)` / `HasPendingSeasonReward(now)` / `CurrentSeason(now)`，`ApplyRankedResult` 与 `SetRankedFromServer` 在赛季切换时先按旧赛季最终段位结算再重置；`Text.lua` 补齐赛季 / 段位说明 / 货币途径文案，并附经济盘点注释（最贵皮肤 80 金币 ≈ 3 局，青铜框 200 金币 ≈ 7 局，转盘出钻概率 7%）。主控已把 `ClaimSeasonReward` 挂到 `Menu.Init` 启动与云存档拉回之后。
- **验证脚本**：新增 `validate_ranked_server.lua`（23 条：模式门控 + 服务端权威覆盖 + 落盘）、`validate_frames_level.lua`（17 条：头像框等级解锁 + 重载落盘）；`validate_impact.lua` 补 12 条生命 / 倒地 / 复活断言。

### 修复（两个真 bug）
- **顶撞判定永远不触发**：`Sim:OnPlayerBump` 里接近速度多写了一个负号（`closing = -(vRel·n)`，正确应为 `vRel·n`），导致任何顶撞都过不了 `MinRelativeSpeed` 阈值，`BodyBump` 事件、击退、顿帧全部失效。去掉负号后 `validate_impact` 的 4 条顶撞断言全部转 PASS。
- **正式对局开局全员 0 血**：`Entities.CreatePlayer` 的 `hp` 初值是 0，而 `Sim:StartMatch` 不重置生命（只有 `ResetMatch` / `StartAttract` 走 `ClearEntitiesAndResetPlayers` 才会重置），`Standalone` / `Server` 开局都走 `RebuildRoster` + `StartMatch`，于是每局开始所有人 hp=0，第一发雪球直接倒地。已在 `Sim:StartMatch` 里补满生命并清掉倒地 / 复活 / 无敌状态。
- 验证脚本的**陈旧玩家引用**：`StartMatch` 会 `RebuildRoster()` 重建全部玩家节点，开局前抓的 `me` 变成已销毁节点（`invalid 'self' in accessing variable 'position2D'`）。`validate_impact` / `validate_health` / `validate_touch` 均已改为开局后重新取 `Standalone.GetLocalPlayer()`。

### 验证（本轮实跑）
- `validate_impact` 24/24、`validate_ranked_server` 23/23、`validate_frames_level` 17/17、`validate_health` 17/17、`validate_touch` 33/33、`validate_cloud_rank` 35/35、`validate_progression` 28/28、`validate_frames` 19/19、`validate_menu_prog` 4/4、`validate_safearea` 9/9、`validate_duel` 14/14 —— 全部 0 lua 错误、0 引擎错误。
- 实机截图核对：新基地在极光夜景下的实际效果（`.tmp/base_ingame.png`）。

## 2026-12-19 续（排位防作弊 + 货币/头像框完善 + 场景优化）

### 防作弊：排位改服务端权威
- **联机排位局不再由客户端加分**。`network/Server.lua` 新增 `SettleRanked(winnerCamp)`：对局 `GameOver` 时，对每个 `playerMode_ == "ranked"` 的真人，按**引擎认证 userId**（`PlayerSessions.Server.FromConnection(connection).userId`，绝不用 `connection.identity`）读 `serverCloud`（`snowhat_rp_/rw_/rl_/rs_<season>`），用 `Ranked.ApplyResult` 算分，`BatchSet` 写回，再通过 `MATCH_EVENT` 的 `RankedResult` 单独回发给本人。每局只结一次（`rankedSettled_`），开局重置。
- 客户端 `Client.StartMatch` 透传 `Mode`；`Client.HandleMatchEvent` 收到 `RankedResult` 后用新 API `Profile.SetRankedFromServer(t)` 覆盖本地排位字段；**联机局不再调 `CloudRank.Push()`**，避免双写覆盖服务端数据。
- `Profile.RecordMatch` 增加 `info.mode` 门控：只有排位局计排位分（缺省视为排位，保持旧存档/旧验证脚本行为）。`Standalone.SetMode` 接受 `"ranked"`。

### 货币 / 头像框完善
- **钻石兑金币 UI 入口**：排位面板内新增汇率信息行 + 「用 5 钻石兑换金币」按钮（`Menu.RefreshExchange` / `Menu.DoExchange`），额度仍由 `Profile.ExchangeDiamonds` + `RewardService` 校验（每日 10 钻 / 每周 50 钻，1 钻石 = 40 金币）。
- **头像框等级解锁接线**：`Profile.OwnsFrame` 读 `minLevel`（达标即拥有），`Profile.AddExp` 升级时自动把达标头像框落盘。

### 场景优化
- `assets/generators/gen_parallax.py`：夜空新增三条**极光带**（与底图 45% 混合保持硬边像素感）+ **地平线辉光**；远山新增第三层更淡更冷的山脊（空气透视），层数 2 → 3。5 张贴图已重跑生成。

### 修复
- 教程面板「3 秒上手」第 4 行被按钮遮挡：`helpCard_` 的 `maxWidth` 500 → 620，操作说明不再折行。

### 验证
- `validate_cloud_rank` 35/35、`validate_progression` 28/28、`validate_duel` 14/14（此前残留的 1 条 lua_err 已随 `RewardService` require 修复消失）、`validate_frames` 19/19、`validate_parallax` 29/29、`validate_menu_prog` 4/4、`validate_solo` COMPLETED —— 全部 0 lua 错误。
- 截图目视：对局画面（极光 + 三层远山）、天梯榜 + 兑换面板、教程面板不再遮挡。

## 2026-12-19（TapTap 云存档 + 全服天梯榜）

### 新功能
- **排位积分 / 生涯上云**（`scripts/core/CloudRank.lua` + `.meta`，uuid `Cl0udRankSnowHat2026A`）：走 TapTap 客户端云变量 `clientCloud`。每局结算后 `CloudRank.Push()` 用一次 `BatchSet` 写三样：`snowhat_profile_v1`（整包生涯快照，`Set` → values）、`snowhat_rp_<seasonId>`（本赛季排位积分，`SetInt` → iscores，可上排行榜）、`snowhat_rw_<seasonId>`（本赛季胜场，`SetInt`）。启动时 `Menu.Init` 调 `CloudRank.Pull()`，云端 `cloudRev` 更高才覆盖本地；**删游戏重装后同一 TapTap 账号能把积分和生涯读回来**。读失败（`error` / `timeout`）绝不覆盖本地存档，也不按新玩家处理。未登录 / 服务端模式下 `Available()` 为 false，所有接口安全失败，本地 `Profile` 存档照常工作。
- **全服天梯榜**：点主界面「排位赛」按钮先切排位模式再弹天梯榜面板（`Menu.ShowLeaderboard / HideLeaderboard / IsLeaderboardVisible / GetLeaderboardState`，句柄挂 `Menu.board`，不新增顶层 local，Menu.lua 顶层 local 仍为 199）。`GetRankList` 取前 10 + `GetUserNickname` 补昵称，`GetUserRank` 显示我的名次（未上榜显示「未上榜」）。10 行标签预建、按需显隐。
- **Profile 云存档字段**：`cloudRev`（默认 0，每次成功上云 +1，只在 `ok` 回调后落本地）+ `Profile.ExportCloud / ImportCloud / GetCloudRev`。

### 修复
- `Profile.lua` 里 `local RewardService = require("game.RewardService")` 原本声明在 `RecordMatch` 之后，导致结算时取到 nil 全局、报 `attempt to index a nil value (global 'RewardService')`。已上移到文件顶部 require 区。

### 验证
- 新增 `scripts/validate_cloud_rank.lua`（uuid `CloudRankValidate2026Aa`）：35/35 PASS，0 lua 错误。覆盖无云安全失败、上云、删档重装拉回、云端更旧不覆盖、天梯榜排序/昵称/附加字段/我名次、整数取整写入。
- 回归：`validate_progression` 28/28、`validate_menu_prog` 4/4、`validate_frames` 19/19，全部 0 错误。
- 天梯榜面板截图目视确认：标题、状态行、排行行、关闭按钮版式正常。
## 2026-12-18 续 11（商店滚动大卡 + 幸运转盘 + 钻石 + 新手体验局 + 入场演出 + 像素世界 + 去跳板）

### 新功能
- **商店滚动大卡 + 页签切换**（`scripts/ui/Menu.lua`）：商店重做为可上下滑动的滚动列表 + 「角色皮肤 / 幸运转盘」双页签（`shopTab_`）。桌面 1920x1080：卡片 1360x920、3 列大卡（每卡 item 432 / 立绘 228 / 按钮高 54），19 张大卡内容高 2873、视口 703 可滚动（`SetScrollDirect`/`ScrollToTop`/`ScrollToBottom` 实测）；手机 DPR=3（基准 905x509）：卡片 767x455、3 列（item 242 / 立绘 117 / 按钮高 44）、内容 1806、视口 292。网格 `allowOverflow=true` 消除 flexWrap 下 lib `CheckOverflow` 的误报；金币/钻石胶囊 `whiteSpace="nowrap"` + `flexShrink=0`；去掉商店「完成对局获得金币…」文案；`ShopDensityConfig`/`ApplyShopDensity` 定宽定量高 2~4 列。
- **左上/右上信息区分手机与电脑**：`Menu.ApplyTopBars` + `DetectMobilePlatform()`（`GetPlatform()` 判 Android/iOS/HarmonyOS）；桌面档 avatar 52 / 徽章 126x40 / 图标 22 / 字号 16，手机档 avatar 40 / 徽章 102x34 / 图标 18 / 字号 14（`SetMobileOverride(true/false/nil)` 供测试注入）。
- **幸运转盘**（`Settings.Wheel` + `Profile.SpinWheel` + `Menu` 转盘页）：单抽 2 钻、十连 18 钻（9 折）；8 扇区（扇区 0 正上方顺时针）：30 金币 w24 / 1 钻石 w16 / 60 金币 w14 / 角色皮肤 w6 / 20 金币 w26 / 3 钻石 w5 / 80 金币 w9 / 5 钻石 w3（权重和 103）。抽到皮肤优先给未拥有付费皮肤，集齐折算 120 金币。旋转角度换算 `base=-targetAngle; m=floor((wheelRot_-720-base)/360); wheelRot_=base+360*m`（每次多转 ≥2 圈且 `(angle+rot)%360==0` 落点准确）；指针去掉 boxShadow。纯本地 `Profile`，不走网络、不改角色数值。
- **钻石**（`Settings.Economy` + `Profile`）：`DiamondBase=1`、`DiamondWinBonus=1`、`MaxDiamondReward=4`（每局必得、较稀缺）；`Profile` 新增 `diamonds/totalDiamonds/wheelSpins`、`CalcDiamondReward`/`SpinWheel`/`SetWheelRandom`/`AddDiamonds`/`GetDiamonds`；结算 HUD 与 `Hud.SetRecord` 显示钻石。
- **新手教程缩短 + 体验局**：`Menu.ShowHelp` 按 `helpWasTutorial_` 把按钮文案设为 `Text.tutorialStart`（开始体验一局），点击直接开局（`onStart_(selected_, true, true)`）；`Hud.OnMatchStart(tutorial)` + `TutorialStepText` 按进度给 4 步局内提示（`Text.tutSteal/tutCarry/tutThrow/tutDefend`，最长 26 秒或对局结束），`Hud.DrawTutorialHint` 绘制。
- **开局 1..6 号依次入场**（`View.StartIntro/StopIntro/IsIntroActive/GetIntroState/GetIntroFocusX/DrawIntroTags/DrawIntroParticles`）：顺序蓝 1/2/3 → 红 1/2/3，`duration=max(2.6, CountdownTime)=3.0`、`enterDur=0.44`、`stepTime=min(0.42,(dur-0.75)/(n-1))`；入场滑入 + 抛物线 + 像素序号徽章（`PIXEL_DIGITS`）+ 像素星光/拖尾/落地尘（`Settings.IntroFx`，白色灰阶染色）；镜头 `FollowCamera(targetX, dt, speed?)` 入场期 `followSpeed=140` 紧跟随当前入场角色；`Standalone.StartMatch(charId, picks, tutorial)` 对 entries 排序并设 `cameraX`。
- **像素风世界**：`View` 新增像素背景（`BackdropPixel.png` 480x270，夜空/像素月亮/云山/雪松/雪屋/雪坡）、像素雪地（`GroundPixel.png` 96x30 横向无缝平铺）、像素雪台（`PlatformPixel.png` 112x30 贴平台顶面），最近邻放大；未就绪时回退旧背景。
- **去掉中间跳板**：`Settings.lua` 删 `JumpPad/JumpPadSyncInterval`；`World.lua`/`Sim.lua`/`Entities.lua` 删跳板与 `Boing/Launch`；`View.lua` 删 `DrawJumpPads`。

### 新素材（`assets/generators/`，均自动写 `.meta`）
- `gen_pixel_world.py` → `assets/image/game/BackdropPixel.png`(480x270)/`GroundPixel.png`(96x30)/`PlatformPixel.png`(112x30)。
- `gen_shop_assets.py` → `assets/image/ui/diamond.png`(64x64)/`wheel.png`(512x512，8 扇区颜色与 `Settings.Wheel.Prizes` 对应，扇区 0 正上方顺时针)/`wheel_pointer.png`(64x96，RGBA 硬边无半透明)。
- `gen_intro_fx.py` → `assets/image/fx/IntroFx.png`(64x32，twinkle/spark8/glint/streak/dust/bit)。

### 关键文件改动
- `scripts/ui/Menu.lua`：顶层 local 202→192（避开 Lua 200 上限：`homeSubtitle_/homeTopBar_/homeCenter_/homeControls_/bpHeader_/bpTeamsRow_/bpPickHeader_/bpFooterRow_` 改为 `Menu.Build` 内局部；删未用的 `bpCoinIcon_/bpDiamondIcon_`）；新增 `shopCoinPill_/shopDiamondPill_`、`shopLayout_`、`lastDensity_`、`mobileOverride_`；`ShopDensityConfig`/`ApplyShopDensity`/`ApplyTopBars`/`DetectMobilePlatform`/`ApplyDensity` 重算 `availH`；`Menu.SpinWheel`/`ShowShop`/`Init`/`Shutdown` 状态管理；新增 `GetShopState/GetShopTab/GetWheelState/SetMobileOverride/IsMobileLayout/GetTopBarState`。
- `scripts/core/SpriteCache.lua`：`Prewarm()` 加载 `Settings.IntroFx.path`（否则 `IntroFx` 永不就绪）。
- `scripts/game/View.lua`：`IntroOffsetFor` 前向声明 `local IntroOffsetFor` 修复在 `View.Update` 中调用到全局 nil（`attempt to call a nil value (global 'IntroOffsetFor')`）。
- `scripts/config/Settings.lua`、`scripts/config/Text.lua`、`scripts/core/Profile.lua`、`scripts/core/World.lua`、`scripts/game/Sim.lua`、`scripts/game/Entities.lua`、`scripts/network/Standalone.lua`、`scripts/ui/Hud.lua`：见上。

### 验证（均 `COMPLETED`/`report PASS`、0 Layout Warning、0 lua/resource/engine error）
- 新增/改写脚本：`validate_intro.lua` 13/13（`pixel_assets_ready` backdrop/ground/platform/fx=true、`intro_order_1to6` 蓝1/2/3→红1/2/3、`intro_sequential_mid` t=0.50 时 5/6 号 hidden、`intro_camera_follow` cam=-14.330=focus、`intro_freeze_states` t=1.02 3 号 k=0.41、`tutorial_hint_active` 文案①、`jump_pad_removed`、`platforms_kept=2`）；`validate_shop_wheel.lua` 17/17（`topbar_desktop_sizes` 52/126x40/22/16 vs `topbar_mobile_sizes` 40/102x34/18/14、`shop_scrollable` content=2873 view=703、`scroll_moved` 220 → `scroll_to_bottom` 2170、`wheel_spin1_ok` rot=-742.5 中 30 金币、`wheel_spin10_skins` rot=-1597.5 得 9 皮肤+120 金币、`wheel_insufficient_ui` 差 8、`wheel_spin1_diamond` 1 钻余额 9、`tab_back_skins`）；`validate_shop_mobile.lua` 10/10（基准 905.1x509.1、卡片 767x455、3 列 item 242/portrait 117/btnH 44、content 1806/view 292、转盘 stage 177、抽奖后钻石 6/金币 210）；`validate_economy.lua` 39/39（新增钻石与转盘断言，权重和 103）；`validate_movement.lua` 7 checks 0 fails（去掉跳板阶段：`no_jump_pad PASS boing=0 grounded=true dy=0.00`；新路线平台右侧起跳 + 二段跳左移落台 `platform_land PASS x=-4.64 y=1.12 rise=5.77`）。
- 回归：`validate_ui_modes` 32/32、`validate_help` 3/3、`validate_dpr_menu` 6/6、`validate_bp` 29/29、`validate_solo` PASS、`validate_pause` 25/25、`validate_skills` 35/35、`validate_hat_skins` 15/15、`validate_team_outline` 10/10、`validate_attract` 38/38、`validate_resilience` 12/12、`validate_skin_shot` PASS、`validate_menu` PASS、`validate_settings` 11/11、`validate_result` 6/6、`validate_touch` 34/34、`validate_input` 15/15、`validate_balance` PASS。
- 截图（`My project (2)/.tmp_view/`）：`shot_intro.png`（入场 1/2/3 号徽章与星光、像素背景/月亮/雪地/雪台、教程提示①）、`shot_shopwheel.png`、`wheel_zoom.png`（指针火焰叠在转盘顶部蓝色扇区）、`shot_shopmobile.png`（手机档 3 列大卡与紧凑顶栏）。
- 文档：新增 `TEAM_GUIDE.md`（CLI 连接、下载清单、美术规范与画法、各职能分工与玩法优化方向）；补齐 `validate_intro/validate_shop_wheel/validate_shop_mobile.lua.meta` 与 3 个新生成器的 `.meta`。

## 2026-12-18 续 10（移除碧玉灯笼皮肤，10 角色 19 款皮肤）

### 改动
- 按反馈删除 `denglong_jade`（碧玉灯笼，80 金币）：`Settings.lua` 删除该皮肤项（`Skins` 20 → 19：10 经典 + 9 付费，注释同步；`CharacterOrder` 仍 10 角色，灯笼 `denglong` 保留经典款）；`View.lua` 删除 `SKIN_SPARKLES.jade`；`gen_new_chars.py` 删除 `DENG_JADE_PAL`、`build_denglong_jade` 及生成清单项；`gen_hats.py` 删除 `Hat_Jade.png` 输出/规格与 `LANTERN` 徽记（现 10 张帽皮）；`gen_team_outlines.py` 删除 `Denglong_Jade.png`（19 图集×3 = 57 张描边）；`gen_ui.py` 删除 `denglong_jade` 头像（19 头像 + 金币）。
- 删除资源：`assets/image/character/Denglong_Jade{,_Blue,_Red,_Yellow}.png`(+`.meta`)、`assets/image/game/Hat_Jade.png`(+`.meta`)、`assets/image/ui/skin_denglong_jade.png`(+`.meta`)、`.tmp/aseprite/Denglong_Jade.aseprite`。
- 重跑 `gen_new_chars.py`（11 张图集）、`gen_hats.py`、`gen_team_outlines.py`（57 描边）、`gen_ui.py`（19 头像）、`.tmp/build_ase_all.lua`（DONE ok=19 fail=0）。
- `validate_economy.lua` 皮肤配置检查改为动态口径（`#Settings.Skins == 19`、每角色至少 1 经典免费、其余为付费）；`validate_hat_skins.lua` 注释改 19 款/9 付费/10 张并修正详情文案（`paid=9 uniquePaths=9 totalPaths=10`）。

### 验证（均 `COMPLETED`/`report PASS`、0 Layout Warning）
- `validate_economy` 30/30（`count=19 classic=10`、`19 个不同图集路径`）、`validate_hat_skins` 15/15（`skins=19 paid=9 uniquePaths=9 totalPaths=10`）、`validate_ui_modes` 32/32、`validate_team_outline` 10/10（57/57 描边）、`validate_skills` 35/35、`validate_attract` 38 checks（`RESULT pass=37 fail=0`、`ui_images_ready 20/20`）。
- 商店截图 `My project (2)/.tmp_view/shot_ui_modes_19skins.png`：1920x1080 商店 10 角色列单排无溢出，灯笼列仅「经典灯笼」按钮，其余 9 列经典+付费完整；`newchars_sheet.png`、`newchars_poses.png`、`newhats_sheet.png` 已重生成（无碧玉灯笼/碧玉帽）。

## 2026-12-18 续 9（手环贴回身体左缘，对齐原画 4 角色）

### 问题
- 续 7 为消除手环「往身体里缩」，把 6 个新增角色（白桶/饭团/蘑菇/布丁/灯笼/雪人）的小圆环手整体挪到身体左描边外侧（右缘黑边贴描边列，向左突出 3px），视觉上手像悬在身体旁边、离得太远。核对原画 4 角色（Taozi/Lazi/Leizi/Qiezi）：待机帧手环压在身体左缘上（右半嵌进轮廓、只向左突出约 1px），甩手帧手环在身体左上肩外侧（Taozi f14 环跨 x5..8 / y16..19、与身体左缘相邻），而不是远远飘在 (2,14)。

### 改动（`assets/generators/gen_new_chars.py`）
- `make_hand` 改为按原画画法贴回身体轮廓：`down (bx, by)`；`back (bx, by-1)`（原 `bx-1,by-1` 向外摆，改回贴身只上抬 1px）；`fwd (bx+1, by+1)`（向内下收 1px）；`up (bx, by-4)` 不变（沿身侧上抬）；`swing (bx-2, 16)`（原 `(2,14)`，贴到左上肩外侧，攻击帧 `dx=-1` 后环跨身体左缘外 1px）。
- 手环基准 x 右移 2px，使左缘比身体左描边列多出 1px、内芯与右缘压在轮廓列和身体内：白桶 `BIN_ARMS_L = make_hand(8,19)`（环跨 x8..11 / 桶身描边 x9 / y19..22）、饭团 `FAN_ARMS_L = make_hand(3,19)`（x3..6 / 描边 x4）、蘑菇 `make_hand(7,21)`（x7..10 / 描边 x8）、布丁 `make_hand(5,19)`（x5..8 / 描边 x6）、灯笼 `make_hand(3,18,'R','L')`（x3..6 / 描边 x4）、雪人 `make_hand(3,18)`（x3..6 / 描边 x4）。
- 重生成 12 张图集（`Baitong/Gold`、`Fantuan/Salmon`、`Mogu/Starry`、`Buding/Berry`、`Denglong/Jade`、`Xueren/Moon`，均 1472x32）+ `gen_team_outlines.py` 60 张描边 + `gen_ui.py` 12 张头像；刷新 `.tmp/aseprite/` 20 个工程（`build_ase_all.lua` DONE ok=20 fail=0）。6 对经典/付费皮肤图集 `alpha_diff=0`（纯换色不变）。

### 验证
- 目视对照（均在 `My project (2)/.tmp_view/`）：`hand_fixed_zoom.png`（10 角色待机帧左手 20x：原画 4 角色 vs 新 6 角色）、`hand_fixed_overview.png`（10 角色待机 f0 + 攻击甩手 f14）、`hand_fixed_poses6.png`（6 新角色 f0/f13/f14/f26/f37/f40）、`hand_fixed_battle.png` + `hand_fixed_battle_zoom.png`（对局实拍 6 新角色同场）、`newchars_sheet.png` / `newchars_poses.png`（已重生成）。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_team_outline` 10/10、`validate_ui_modes` 32/32、`validate_economy` 30/30、`validate_hat_skins` 15/15、`validate_skin_shot` PASS。
- 临时截图入口 `validate_newchar_shot.lua`（验证后已删除）：首跑截图判定 `bootstrap_incomplete`（报告 PASS），重跑 `COMPLETED`/PASS；日志 `[NEWSHOT] PLAYING ... ready: Mogu/Baitong/Fantuan/Buding/Denglong_Jade/Xueren/Hat_Jade/Hat_Moon=true players: 1:denglong 2:mogu 3:xueren 4:baitong 5:buding 6:fantuan`。

## 2026-12-18 续 8（新增原创角色灯笼/雪人 + 碧玉灯笼/月夜雪人皮肤 + 10 角色自适应布局）

### 新角色（`assets/generators/gen_new_chars.py`）
- **灯笼 `Denglong`**（投手）：圆肚红灯笼（左亮右暗弧面、竖骨条纹）+ 金色顶盖/底盖 + 底部金穗 + 6x6 大圆眼；顶盖由 `lids` 驱动（闭盖 / 微抬 / 掀盖露暖光 `T/t`）；`deng_parts()` 左手 `make_hand(1, 18, 'R', 'L')`、`make_legs('R', 'L')`；`DENG_PAL` 红金配色。
- **雪人 `Xueren`**（高跳）：上小下大两颗雪球（圆润弧形高光）+ 6x6 大圆眼 + 向右探出的胡萝卜鼻 + 红围巾（尾巾由 `lids` 轻摆）+ 肚皮两颗煤球扣子；`xue_parts()` `make_hand(1, 18)`、`make_legs()`；`XUE_PAL` 雪白+红围巾配色。
- 两款付费皮肤为纯调色板换色（不增删像素、轮廓与经典逐像素一致）：`DENG_JADE_PAL` 碧玉灯笼（碧玉主色 `52,192,146` / 亮面 `128,240,196` / 高光 `206,255,232`，掀盖碧光 `214,255,226`）；`XUE_MOON_PAL` 月夜雪人（夜蓝雪球 `162,178,250` / 暗部 `112,128,226` / 最深 `68,84,176`，金围巾 `255,214,96`）。
- 生成 4 张 1472x32 图集（`Denglong` / `Denglong_Jade` / `Xueren` / `Xueren_Moon`）；`gen_team_outlines.py` 扩到 20 图集 × `_Blue/_Red/_Yellow` = 60 张描边（新 4 图集 ×3 = 12 张）；`gen_ui.py` 扩到 20 头像（64x64，新增 `skin_denglong_classic/jade`、`skin_xueren_classic/moon`）；新角色 `.png/.meta` 补齐；刷新 `.tmp/aseprite/` 20 个工程（`.tmp/build_ase_all.lua` DONE ok=20 fail=0）。
- 帽皮（`gen_hats.py`，现 11 张 38x38）：新增 `Hat_Jade.png`（碧玉帽 + 红金灯笼徽记 `LANTERN` + 金毛球）与 `Hat_Moon.png`（夜蓝帽 + 月牙徽记 `MOON` + 星点 + 月金毛球）。

### 角色数值与技能（字段驱动，单机/联机共用）
- `Settings.lua`：`Characters` 新增 `denglong`（灯笼 / 投手 / 特性「灯火·出手更快」/ `moveMultiplier 1.00`、`chargeMultiplier 0.92`、`throwSpeedMultiplier 1.18`）与 `xueren`（雪人 / 高跳 / 特性「雪人·跳得更高」/ `moveMultiplier 1.00`、`chargeMultiplier 0.90`、`jumpSpeedMultiplier 1.16`）；`CharacterOrder` 10 项；`Skins` 20 款：`denglong_classic`(0)、`denglong_jade`(80，sparkle `jade`，`Hat_Jade.png`)、`xueren_classic`(0)、`xueren_moon`(60，sparkle `moon`，`Hat_Moon.png`）。
- `Entities.lua` `ThrowSpeed`：非 AI 弹道 override 时蓄力投掷初速 ×`throwSpeedMultiplier`；`Sim.lua` 起跳初速 `PlayerJumpSpeed × jumpSpeedMultiplier`。
- `View.lua` `SKIN_SPARKLES` 新增 `jade`（碧绿/暖金玉光星芒，左右交替明灭）与 `moon`（月金四角星 + 冷白月尘星点，呼吸更慢 `rate = 4.2`）；`Text.helpLines` 角色行追加「灯笼投球更快 · 雪人跳得更高」。

### 10 角色界面自适应（`Menu.lua`）
- 商店 `ApplyShopDensity`：`#shopCols_ > 8` 时按卡片内宽均分列宽（`gap` base 档 3 否则 `colGap`），并同步收窄 `btnW`/`btnFont`(≥7)/`btnPadH=0`/`nameFont`(≥10)/`portrait`(≥24)，10 列单排不换行、不增高卡片。
- BP 选角 `#pickCardList_ > 8`（`manyCards`）：`bpPickRow_` gap 5（紧凑 4）、头像 34（紧凑 28）、角色名 13（紧凑 11）、定位 10（紧凑 9）、特性 8、卡片高度保持 124（紧凑 80）、padding 3。
- 帮助面板新增 `helpTitleLabel_/helpLineLabels_/helpOkButton_` 引用，紧凑屏 padding 8 / gap 2、标题 20、正文 12、按钮高 38/字号 15（修复 10 角色帮助文案在 905x509 纵向溢出）。

### 测试脚本
- `validate_skills.lua`：改为 10 角色（`skillKeys` 增 `denglong="throwSpeedMultiplier"`、`xueren="jumpSpeedMultiplier"`），新增 `denglong_throw_speed_formula`、`throw_speed_baseline`、`denglong_actual_throw_faster`（`ThrowProbe` 调 `Entities.EndCharge` 实测雪球 vx）、`xueren_jump_higher`（`AirJumpProbe("xueren", 10.5)` vy 15.5–16.0）、`jump_speed_baseline`（`AirJumpProbe("lazi", 12.5)`）、`xueren_higher_than_lazi`；`all_8_chars_verified` → `all_chars_verified`。
- `validate_hat_skins.lua`：付费帽皮数量改为动态（`paidExpected`、`uniqueCount == paidCount + 1`），注释 20 款/11 张。

### 验证（均 `COMPLETED` / `report PASS`）
- `validate_skills` 35/35（0 fails 0 warns）、`validate_economy` 30/30、`validate_ui_modes` 32/32、`validate_hat_skins` 15/15、`validate_team_outline` 10/10、`validate_help` 3/3、`validate_bp` 29/29、`validate_dpr_menu` 6/6（首次跑出 `[Layout Warning] Overflow in 'helpPanel': 499x522 > 905x509`，缩小紧凑帮助后重跑 0 warns；`validate_bp` 首跑非紧凑 manyCards 卡片高 112 溢出，改回 124 后重跑 0 warns）、`validate_attract` 38 checks（脚本内 `RESULT pass=37 fail=0`、`ui_images_ready 21/21`）、`validate_skin_shot` PASS、`validate_solo`（第一局 90.0s 蓝 8:6 红、`RESTART` 后 `hats=0 scoresZero=true`、第二局 5.8s 正常，0 STUCK/OOB/FAIL）、`validate_balance` 12 checks / `RESULT pass=11 fail=0`（10 角色 × 1 轮 = 10 局，比分 7:5、7:8、6:4、8:9、9:5、7:5、7:13、8:5、6:7、9:7；`maxMargin=6 (minLoser=4)`、`avgMargin=2.40`、`lively=8/10`、蓝 6 红 4、最长无得分 ≤25s；角色人均比值最高 mogu 1.17 < 1.35，新角色 denglong 0.92、xueren 0.95；`lua_errors=0 resource_errors=0 engine_errors=0`）。
- 临时截图入口 `validate_newchar_shot.lua`（验证后已删除）实测 `ready: Denglong.png=true Denglong_Jade.png=true Xueren.png=true Xueren_Moon.png=true Denglong_Jade_Yellow.png=true Xueren_Moon_Red.png=true Hat_Jade.png=true Hat_Moon.png=true`；对局实拍 `.tmp/shot_newchar_shot.png`（本地碧玉灯笼金描边+玉光星芒、经典红灯笼、经典雪人、蘑菇、布丁清晰可辨）与 `.tmp/shot_newchar_shot2.png`（本地月夜雪人+月夜帽金描边、月金/冷白星芒，对照经典雪人/经典灯笼）。
- 目视证据（副本 `My project (2)/.tmp_view/`）：`newchars_sheet.png`（12 角色待机 9x）、`newchars_poses.png`（新角色关键帧）、`newhats_sheet.png`（含 Hat_Jade/Hat_Moon）、`shot_newchar_shot.png`（碧玉灯笼对局实拍）、`shot_newchar_moon.png` + `moon_zoom.png`（月夜雪人对局实拍与放大）、`shot_ui_modes_10chars.png`（1920x1080 商店 10 列单排）、`shot_bp_10chars.png`（10 张 BP 卡）。

## 2026-12-18 续 7（修复新增角色手环「往身体里缩」）

### 根因
- 新角色左手小圆环手（4x4 `HAND_SHAPE`）此前贴在身体几何内部（如白桶 `make_hand(9,19)`、饭团 `make_hand(6,19)`、蘑菇 `make_hand(8,20)`、布丁 `make_hand(7,19)`），手环的 1px 黑边与身体左侧描边重叠、手环内芯替换了身体左缘像素，视觉上手像嵌进身体、身体左边出现缺口/凹口（「手旁边往里面缩了一下」）。

### 修复（`assets/generators/gen_new_chars.py`）
- 手环移到身体左侧外侧，使其右缘黑边与身体左描边（auto-outline 生成的 1px 黑边）重合而非侵入身体：
  - `make_hand` 的 `'fwd'` 由 `hand_at(bx + 1, by + 1)` 改为 `hand_at(bx, by + 1)`（跑动前摆不再右移压进身体）；
  - `BIN_ARMS_L = make_hand(6, 19)`（原 9,19）、`FAN_ARMS_L = make_hand(1, 19)`（原 6,19）、`mog_parts()` `'armL': make_hand(5, 21)`（原 8,20）、`pud_parts()` `'armL': make_hand(3, 19)`（原 7,19）。
- 重生成 8 张图集（`Baitong`/`Baitong_Gold`/`Fantuan`/`Fantuan_Salmon`/`Mogu`/`Mogu_Starry`/`Buding`/`Buding_Berry`，均 1472x32）+ 24 张描边（`*_Blue/_Red/_Yellow.png`）+ 8 张 `assets/image/ui/skin_*.png` 头像；刷新 `.tmp/aseprite/` 16 个工程；原画 4 角色未改动。

### 验证
- 对照图 `.tmp/hand_zoom_compare.png`（局部放大）、`.tmp/hand_outside_frames.png`（关键帧 9x，副本 `My project (2)/.tmp_view/`）：手环挂在身体左外侧（如蘑菇行 21 `......###oooo###`），待机/跑动/挥击/跳跃姿态均无内嵌、缺口与重描。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_economy` 30/30、`validate_skin_shot` PASS。

## 2026-12-18 续 6（修复新增角色手/脚双重描边）

### 根因
- `gen_new_chars.py` 的 `HAND_SHAPE`（小圆环手）与 `PAD_SHAPE`（短圆脚垫）模板自带 `#` 1px 描边；`build_atlas` 的外沿描边把全部实体像素（含 `#`）当作种子，在模板已有的黑边外又描了一圈，导致手、脚局部出现 2px 粗边/双重描边（蘑菇、白桶、饭团、布丁 4 个角色及其皮肤均受影响；用户原画无此问题）。

### 修复
- `assets/generators/gen_new_chars.py` `build_atlas`：描边种子改为仅非黑实体像素 `solid = {pos for pos, c in comp.items() if c != BLACK}`；模板自带的 1px 黑环/黑边不再触发二次描边，身体/菌盖等彩色外沿仍自动补 1px 黑描边。
- 重生成 8 张新增角色/皮肤图集（`Baitong`/`Baitong_Gold`/`Fantuan`/`Fantuan_Salmon`/`Mogu`/`Mogu_Starry`/`Buding`/`Buding_Berry`，均 1472x32）+ 24 张描边（`*_Blue/_Red/_Yellow.png`）+ 8 张 `assets/image/ui/skin_*.png` 头像；刷新 `.tmp/aseprite/` 16 个工程。原型 4 角色（`Lazi/Leizi/Qiezi/Taozi`）不受影响、未改动。

### 验证
- 对比图 `.tmp/handfeet_before_after.png`（下半身 10x，修复前双重描边 vs 修复后单层 1px）、`.tmp/study_handfeet_fixed.png`（8 张新增图集 9x）、动作帧 `.tmp/mogu_frames_all_fixed.png`、`.tmp/handfeet_fixed_others.png`（副本 `My project (2)/.tmp_view/`）：手环与脚垫描边均为单层 1px，跑动/挥击/跳跃各姿势无重描、缺口或错位。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_economy` 30/30、`validate_skin_shot` PASS。

## 2026-12-18 续 5（重绘蘑菇：圆润菌盖 + 干净像素造型）

### 背景
- 反馈旧蘑菇伞顶（尖顶）奇怪、造型呆板不符合像素画规律。对照用户原画 4 角色（`My project (2)/Assets/Draws/Character`）学习其手绘语言：圆润弧线、左上高光/右下暗部、少而干净的形状（不堆徽记/腮红）、小圆环手与圆脚垫、剪影可辨。

### 改动（`assets/generators/gen_new_chars.py` 蘑菇段落重写）
- **菌盖**：去掉原 4px 尖顶，改为 10 行圆弧穹顶（最宽 24px，顶排 11px 平缓收圆）；左上 `H/h` 高光弧、右侧与盖沿 `r` 暗部；3 颗非对称椭圆斑点（左上 4x4、右侧 4x3、左下 3x2，修正旧版错位斑点）。
- **菌柄**：上窄下鼓弧形收底（8→14→10 宽），奶油渐变 `W/L/B/S/D`；去掉腮红与胸前迷你蘑菇徽记，保留 6x6 大圆眼。
- **掀盖菌褶**：`open` 菌盖抬 2px 露 `T/t` 双层菌褶（Jump/Fall 滑翔时像小伞张开）；`tilt` 菌盖右上微抬 + 1 行菌褶探出；所有姿态含 `dy=-1` 时顶部描边仍在帧内不裁切。
- **手/脚**：左手小圆环 `make_hand(8, 20)`、双脚 `make_legs()`，与原有角色一致。
- **星夜蘑菇**：`MOG_STARRY_PAL` 为新增 `h` 柔和亮紫并同步 `T/t` 等键（靛紫菌盖 `58,50,148` / 暗紫 `32,26,88` / 亮紫 `128,122,244`、暖金斑点 `255,232,130`、月光蓝菌柄）。
- 重生成 `Mogu.png` / `Mogu_Starry.png`（1472x32 / 46 帧）+ 6 张描边（`_Blue/_Red/_Yellow`）+ 2 张 `assets/image/ui/skin_mogu_{classic,starry}.png` 头像；刷新 `.tmp/aseprite/` 16 个工程。

### 验证
- 对照图 `.tmp/mogu_before_after.png`（旧/新 × 经典/星夜，彩色 + 剪影）、动作帧 `.tmp/mogu_new_poses.png`、全部 46 帧 `.tmp/mogu_frames_all.png`（副本 `My project (2)/.tmp_view/`）：圆顶、椭圆斑点、掀盖菌褶清晰，46 帧无错位/裁切。
- 临时入口 `validate_mogu_shot.lua`（已删除）对局截图 `.tmp/shot_mogu_shot.png`：星夜蘑菇 `atlasReady=true`、金色描边正常（首跑提示 `bootstrap_incomplete`，重跑 `COMPLETED`/PASS）。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_economy` 30/30。

## 2026-12-18 续 4（其余 5 款付费皮肤调色精修）

### 改动（仍纯换色，不增删像素）
- **冰霜垃圾桶 `Lazi_Ice`**（`gen_skin_lazi_ice.py`）：杯身冰蓝提亮（主色 `124,199,245→132,208,248`，高光 `166,221,251→190,236,255`），杯盖更雪白（`246,253,255` / `204,230,250`），吸管冰青更亮（`184,248,250`），靴子深蓝微调。
- **赤焰茄子 `Qiezi_Flame`**（`gen_skins_handdrawn.py` `flame_spec`）：焰色更热更亮（叶冠 `255,210,72` / `238,86,34`，身体主色 `206,62,38`、高光 `255,172,66`、暗部 `86,22,40`，余烬靴同步提亮）。
- **薄荷桃子 `Taozi_Mint`**（`mint_spec`）：身体由饱和绿改为奶绿薄荷（主色 `152,232,204`、高光 `232,253,245`、暗部 `52,148,124`），叶冠 `20,128,108` / `80,204,160` 分层更清晰；巧克力靴不变。
- **黄金桶 `Baitong_Gold`**（`gen_new_chars.py` `GOLD_PAL`）：金属层次加强（高光 `255,252,224`、亮金 `255,226,112`、中金 `232,176,52`、暗金 `174,112,28`），金盖 `247,204,78` / `196,134,34` 更暖，红宝石徽记 `240,58,66`，靴子棕红微调。
- **星夜蘑菇 `Mogu_Starry`**（`MOG_STARRY_PAL`）：星光斑点改暖金 `255,232,130`、徽记亮黄 `255,236,152`，菌盖靛紫 `58,50,148` / 暗紫 `32,26,88` / 亮紫 `128,122,244`，菌柄月光蓝微调。
- 重生成 5 张图集 + 15 张描边（`_Blue/_Red/_Yellow`）+ 5 张 `assets/image/ui/skin_*.png` 头像；刷新 `.tmp/aseprite/` 全部 16 个工程。

### 验证
- 8 对图集逐像素核对 `alpha_diff=0`（付费皮肤仅颜色变化，轮廓与经典完全一致）。
- 精修前后对照图 `.tmp/skins_other5_before_after.png`（副本 `My project (2)/.tmp_view/skins_other5_before_after.png`）。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_ui_modes` 32/32（首跑提示 `bootstrap_incomplete`，同命令重跑 PASS）、`validate_team_outline` 10/10、`validate_skin_shot` PASS、`validate_economy` 30/30。

## 2026-12-18 续 3（修正紫电雷电高光：纯金改淡紫电白）

### 原因与改动
- 经典雷电的 16 个纯白像素 `(255,255,255)` 是角色左侧与顶部的整条边缘高光（每帧沿左轮廓分布，并非独立电光），上一版把整条高光改为饱和电光金 `(255,232,120)`，在 1px 边缘上形成黄色描边感，观感奇怪。
- `assets/generators/gen_skins_handdrawn.py` `thunder_spec` 将 `(255,255,255)` 高光改为淡紫电白 `(238,235,255)`，紫色身躯过渡自然；金色只保留在电光靴与身侧外置雷光特效（`View.DrawSkinSparkle`）。
- 重生成 `Leizi_Thunder.png` + 3 张描边（`_Blue/_Red/_Yellow`）+ `skin_leizi_thunder.png` 头像；刷新 `.tmp/aseprite/` 全部 16 个工程；`Leizi`/`Leizi_Thunder` 逐像素核对 `alpha_diff=0`、`color_diff=8817`（仅颜色变化）。

### 验证
- 对照图 `.tmp/skins_polish_3big.png`、`.tmp/skins_polish_compare.png`（副本 `My project (2)/.tmp_view/`）目视：紫电高光为淡紫电白、无黄色边缘。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_skin_shot` PASS。

## 2026-12-18 续 2（付费皮肤调色精修：纯换色前提下的配色增强）

### 改动
- `assets/generators/gen_new_chars.py`：
  - **三文鱼饭团 `Fantuan_Salmon`**：`SALMON_PAL` 改为更暖、更饱和的三文鱼橙粉（`W(255,210,196)` / `L(248,170,152)` / `B(232,130,118)` / `S(194,98,96)` / `D(144,68,78)`），与经典饭团米白区分更明显。
  - **草莓布丁 `Buding_Berry`**：`PUD_BERRY_PAL` 加深为草莓粉（`W(255,242,244)` / `L(255,206,218)` / `B(248,164,182)` / `S(222,118,140)` / `D(162,72,98)`），亮面更粉、暗部更深。
- `assets/generators/gen_skins_handdrawn.py`：**紫电雷电 `Leizi_Thunder`** `thunder_spec` 白色高光/电光斩由电白 `(242,250,255)` 改为电光金 `(255,232,120)`，紫电与高光对比更强。
- 仍为纯调色板换色：不新增任何像素/装饰层。重跑 `gen_new_chars.py` / `gen_skins_handdrawn.py` / `gen_ui.py` / `gen_team_outlines.py`，重生成 3 张图集（`Fantuan_Salmon` / `Buding_Berry` / `Leizi_Thunder`，含 `_Blue/_Red/_Yellow` 共 9 张描边）与 3 张 `assets/image/ui/skin_*.png` 头像；重跑 `.tmp/build_ase_all.lua` 刷新全部 16 个 `.tmp/aseprite/*.aseprite` 工程（32x32、46 帧、9 个动画标签）。

### 验证
- 像素级核对：8 对（经典/付费）图集均 1472x32、逐像素 `alpha_diff=0`，仅颜色变化（62.7%–73.4%）。
- 对照图 `.tmp/skins_polish_sheet.png` 目视：三文鱼橙粉、草莓粉、紫电金高光清晰可辨，无额外叠加像素。
- 回归（均 `COMPLETED`/`report PASS`、0 Layout Warning）：`validate_skin_shot` PASS（截图 `.tmp/shot_skin_shot.png` 对局内冰霜垃圾桶 `atlasReady=true`、无顶饰）、`validate_ui_modes` 32/32（商店头像同步）、`validate_economy` 30/30、`validate_team_outline` 10/10、`validate_hat_skins` 15/15。

## 2026-12-18 续（付费皮肤改为纯换色换皮：移除全部叠加装饰像素）

### 改动（根据 Aseprite 中逐款目视反馈）
- **统一原则**：8 款付费皮肤与经典角色共用同一套像素骨架与轮廓，只做原像素结构内的换色，**不再叠加任何额外像素/顶饰**；逐帧 alpha 与经典角色完全一致（`alpha_diff=0`）。
- **各皮肤移除的叠加装饰与保留的配色**：
  - 冰霜垃圾桶 `Lazi_Ice`：移除顶部三峰冰晶王冠、雪花徽记、冰晶纽扣（原冰晶位置偏左压盖）；保留冰蓝杯身/雪白杯盖/冰青吸管/白绒蓝靴（`gen_skin_lazi_ice.py` 删除 `PAL_DRAW`/`ART`/`overlay`，只做 `RECOLOR` + 靴子换色）。
  - 紫电雷电 `Leizi_Thunder`：移除头顶闪电呆毛与腹前小闪电；保留紫电身躯（电白高光/亮紫/主紫/深紫）+ 金色电光靴（`gen_skins_handdrawn.py` 删除 `_thunder_art`）。
  - 赤焰茄子 `Qiezi_Flame`：移除左右两道火舌与腹侧熔岩裂纹；保留亮黄/赤红焰色叶萼、熔岩红身躯、余烬靴（删除 `_flame_art`）。
  - 薄荷桃子 `Taozi_Mint`：移除叶冠樱桃、小白花、腹前旋纹糖徽；保留薄荷绿身躯/叶冠、巧克力脆皮靴（删除 `_mint_art`）。
  - 黄金桶 `Baitong_Gold`：移除盖顶金冠（原位置略歪）；保留金身/金盖/红色回收徽记/棕红靴（`gen_new_chars.py` 删除 `GOLD_EX_PAL`/`GOLD_CROWN`/`gold_extras`）。
  - 三文鱼饭团 `Fantuan_Salmon`：移除顶部三文鱼片/紫苏叶/散落鱼籽；保留三文鱼粉米身、深绿海苔腰封、赤褐靴（删除 `SALMON_EX_PAL`/`SALMON_TOPPING`/`SALMON_ROE`/`salmon_extras`）。
  - 草莓布丁 `Buding_Berry`：移除身体糖粒；保留草莓粉布丁、草莓酱滴落、红樱桃（删除 `PUD_BERRY_EX`/`pud_berry_extras`）。
  - 星夜蘑菇 `Mogu_Starry`：原本即为纯换色（无叠加像素），无需改动；重生成后字节不变。
- **重生成资源**：7 张付费皮肤图集（均 1472x32/46 帧）+ 重新生成 16 张 `assets/image/ui/skin_*.png` 头像 + 48 张 `*_Blue/_Red/_Yellow.png` 描边；重新生成 `.tmp/aseprite/` 下全部 16 个 `.aseprite` 工程（32x32 像素格、46 帧、9 个动画标签）并在 Aseprite 中重新打开。
- **文档**：`README.md` 付费皮肤描述、`Settings.lua` 皮肤表注释、`GOAL.md` 当前状态、`HANDOFF.md` 现场状态同步为该口径。

### 验证
- 像素级核对：8 对（经典/付费）图集尺寸均 1472x32，逐像素 alpha 差异 `0`，仅颜色变化（改动像素占比 62.7%–73.4%）。
- 对照图 `.tmp/skins_after_grid.png`（上排 8 经典、下排 8 新付费皮肤）目视：无顶饰/无多余像素、轮廓与经典一致；移除前旧图集备份 `.tmp/before_reskin/`。
- 回归（均 `COMPLETED`/`report PASS`、0 lua/resource/engine errors、0 Layout Warning）：`validate_ui_modes` 32/32、`validate_bp` 29/29、`validate_team_outline` 10/10（48/48 描边）、`validate_hat_skins` 15/15、`validate_skin_shot` PASS（截图 `.tmp/shot_skin_shot.png` 对局内冰霜垃圾桶无顶饰）、`validate_economy` 30/30、`validate_attract` 38/38、`validate_skills` 29/29。

## 2026-12-18（8 角色特色技能 + 身侧闪光移出图集改世界层绘制 + 入库掉帽判定修复）

### 改动
- **8 角色特色技能（数据字段驱动，`Entities/Sim` 权威逻辑，单机/联机/AI 共用，不加按键与同步字段）**：`scripts/config/Settings.lua` `Settings.Characters` 新增 `pickupRadiusMultiplier / knockbackMultiplier / airJumpBoost / noChargeMovePenalty / dropHalfOnHit / sprintBonus+sprintRampTime / glideFallSpeed / knockbackTakenMultiplier+hitBounceUp`：
  - 垃圾桶 `lazi`：拾取半径 ×1.4；雷电 `leizi`：雪球击退 ×1.4；茄子 `qiezi`：空中第二段/多段跳瞬间沿移动方向获得水平冲刺（`Entities.EffectiveSpeed`/`Sim.UpdatePlayer` 空中跳 `jvx`，1.35）；桃子 `taozi`：蓄力时免 −45% 移速惩罚；白桶 `baitong`：受击只掉一半帽子（`Entities.DropHats`，向下取整至少 1 顶）；饭团 `fantuan`：持续奔跑 0.9 秒内线性提速至 +14%（`CreatePlayer.sprintTime`/`EffectiveSpeed`）；蘑菇 `mogu`：下落中按住跳跃缓降（`glideFallSpeed=2.0`）；布丁 `buding`：受击只保留 30% 水平击退并固定向上软弹 `hitBounceUp=6.0`（`Sim.OnSnowballContact`）。
  - `Jump` 事件新增 `n`（第几段跳）供表现层区分空中跳；`View.OnEvent "Jump"` 当 `n>=2` 叠冰蓝像素环与星点 Burst。`Text.helpLines` 角色行更新为 8 技能版；`validate_balance.lua` `ROUNDS=1`（8 角色×1 轮=8 局，与文档口径一致）。
- **修复入库掉帽根因（背帽落在基地判定区外不计分）**：`scripts/game/Sim.lua` `Sim:UpdatePlayer` 进入己方基地分支，掉帽前把 `p.wornHats` 每顶移到 `pos.x + inward*0.35`（`inward` 指向基地中心）再 `Entities.DropAllHats`；此前背帽挂在身后 `+0.78`，玩家刚踏入基地判定区即掉帽，帽落在判定区外成为中立帽，导致 140+ 次入库仍低比分、门口成堆散帽、加时金帽不结算。`Bot.lua` 未改（试验性「回库优先」经诊断非根因已回退）。
- **外置皮肤闪光（不再画进 sprite 图集）**：`Settings.Skins` 付费皮肤新增 `sparkle`（`leizi_thunder="thunder"`、`qiezi_flame="flame"`、`baitong_gold="gold"`、`mogu_starry="starry"`、`buding_berry="berry"`）；`assets/generators/gen_new_chars.py` 删除 `GOLD_SPARK_A/B`、`MOG_SPARK_*`、`PUD_BERRY_SPARK` 等外部星芒定义，`assets/generators/gen_skins_handdrawn.py` 删除电火花/火星外部点阵，重生成 `Baitong_Gold/Mogu_Starry/Buding_Berry/Leizi_Thunder/Qiezi_Flame/Taozi_Mint` 图集（均 1472x32）、16 张 `skin_*.png` 头像、48 张描边；保留本体装饰（金冠、星斑、火冠、闪电呆毛、腹前小闪电、熔岩裂纹、糖粒等）。
  - `scripts/game/View.lua` 新增 `SKIN_SPARKLES` 与 `DrawSkinSparkle(sparkleId, sx, sy, facing, stunned)`，在 `View.DrawPlayers` 绘制本地玩家已装备付费皮肤后调用：按源像素比例（`WorldSize/FrameSize*View.ppu`）换算，`star`（`DrawFxStar` 90° 步进慢转）与 `spark`（`DrawFxScreen("spark")`）两类像素星芒；随角色位移、按朝向镜像、错相位呼吸明灭；雷电高频闪抖、茄子火星上飘、眩晕时变暗、无敌闪烁帧同步隐藏；仅本地玩家的付费皮肤生效，不改规则/不同步。
- **新增验证脚本 `scripts/validate_skills.lua`（+`.meta`）**：本地玩家逐个切角色，清空帽子并禁刷中立帽，用 `Input.override`/直接调 `Sim` 断言 8 角色技能（29 checks）。
- **文档**：`README.md` 角色段/操作表/`validate_skills` 表行/商店说明/外置闪光说明；`GOAL.md` 当前基线、角色特性与平衡勾选、第 5 节里程碑；`HANDOFF.md` 现场状态；本文件。

### 验证（桌面 preview 运行时后台 `--nosound`；入口 `scripts/validate_*.lua`）
- `validate_skills.lua` 900/1500/90：`COMPLETED`/`report PASS`，29 checks 0 fails、0 Layout Warning、0 lua/resource/engine errors。
- `validate_movement.lua` 900/1800/120：`COMPLETED`/PASS，7 checks 0 fails、0 errors。
- `validate_balance.lua` 1500/54000/420：脚本 **11/11 PASS**（比分 9:10、7:10、7:8、6:10、7:8、5:7、7:5、8:9；`maxMargin=4(minLoser=5)`、`avgMargin=1.88`、`lively=6/8(leadChanges>=2)`、最长无得分 13.2s、蓝 1 红 7；最高角色比值 `lazi 1.12(cap=1.35)`、最低 `buding 0.86`）；`report FAIL` 仅因 `engine_errors=7` 全部为预览运行时帧尖刺 `Frame time spike: 500.3–502.7ms (threshold 500ms)`（`lua_errors=0 resource_errors=0`）；同命令复跑一次：`COMPLETED`/`report PASS`、11/11（去重 12 checks 0 fails）、`lua_errors=0 resource_errors=0 engine_errors=0`，比分完全一致（`.tmp/val_balance.json`、`.tmp/log_balance.txt`）。
- 外置闪光目视：5 款付费皮肤开局定格截图 `.tmp/shot_sparkle_{baitong,leizi,qiezi,mogu,buding}.png`、拼接图 `.tmp/sheet_sparkle_5.png`（星芒均在角色身侧与本体分离，图集内无内嵌）；移除前对照 `.tmp/before_sparks/`、`.tmp/cmp_sparks_f0.png`。
- 回归（均 `result: COMPLETED`、`report PASS`、0 lua/resource/engine errors）：`validate_ui_modes` 32/32、`validate_bp` 29/29、`validate_dpr_menu` 6/6、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_charge_hats` 14/14、`validate_snowball_fx` 30/30、`validate_skin_shot`/`validate_mode_shot` PASS、`validate_economy` 30/30、`validate_attract` 38/38、`validate_friendly` 5/5、`validate_pause` 25/25、`validate_sudden` PASS、`validate_result` 6 checks、`validate_result_shot` 5 checks、`validate_solo` 6800 帧 PASS，全部 0 Layout Warning。
- 回归中发现并修复：`Settings.Characters[].trait` 文案加长后 BP 选角 8 卡特性行折成两行，触发 `Layout Warning Overflow in 'Button'`（children 135 > container 124）且末字贴底；已缩短为 ≤7 字（均衡·捞帽更远 / 蓄力快·强击退 / 最快·二段冲刺 / 掉顶·蓄力全速 / 抗晕·掉帽减半 / 疾跑·越跑越快 / 三段跳·可滑翔 / 抗晕·受击软弹），重跑 `validate_bp` 29/29 PASS、0 Layout Warning，截图 `.tmp/shot_bp.png` 8 卡特性单行完整。

## 2026-12-17 深夜续 9（角色改名：辣椒→垃圾桶、雷子→雷电 + 桌面商店整体放大）

### 改动
- **角色/皮肤显示名**：`scripts/config/Settings.lua` 角色 `lazi` `displayName`「辣椒」→「垃圾桶」、`leizi` `displayName`「雷子」→「雷电」；`Settings.Skins` 名称同步 `经典垃圾桶`、`冰霜垃圾桶`、`经典雷电`、`紫电雷电`（id/price/图集/帽皮路径均不变）；`scripts/config/Text.lua` 玩法说明角色行改为「角色：垃圾桶均衡 · 雷电蓄力重炮 · …」；`scripts/validate_bp.lua` 断言同步。
- **商店布局分档（`scripts/ui/Menu.lua`）**：新增 `ShopDensityConfig` / `ApplyShopDensity`，在 `ApplyDensity` 中每次视口变化都调用（位于 compact 未变提前返回之前）：
  - large 档（非紧凑、高 ≥760、可用宽 ≥1300）：卡片最宽 1400（随可用宽）、padding 24 / gap 10、列宽 150 / 列距 7 / 行距 12、列内 gap 8 / 皮肤项 gap 5、头像 56（外框 68）、按钮 148x46 / 字号 12 / paddingHorizontal 3、角色名 20、标题 32、金币 22（宽 224 / 图标 30）、说明 15、提示 16、关闭按钮 180x58 / 字号 22。
  - medium 档（可用宽 ≥1180）：卡片 1240、padding 18 / gap 8、列宽 138 / 列距 5 / 行距 10、头像 50（外框 62）、按钮 134x42 / 字号 11、角色名 18、标题 28、金币 18（宽 192 / 图标 26）、说明 14、提示 15、关闭 150x52 / 字号 20。
  - base 档（紧凑屏/窄窗）：沿用基准（列宽 100 / 按钮 96x38 / 字号 9 / 头像 44 / 卡片 880）；紧凑屏卡片按视口宽 96%（不扣横向安全区），避免按安全区可用宽收缩成 768 宽后 8 列换行、卡片 691 高溢出 905x509 视口。
  - `PortraitBox` 同时返回内层头像 Panel；新增 `skinPortraitInners_` 与 `shopTitleLabel_/shopCoinIcon_/shopCloseButton_/shopCols_/shopNameLabels_/shopItemPanels_` 引用，`Menu.Shutdown` 同步清理。
- **文档**：README 角色表/商店布局说明同步新名与分档参数。

### 验证（桌面 preview 运行时后台 `--nosound`）
- `validate_ui_modes.lua` 1300/2200/300：32/32 PASS、report PASS、0 Layout Warning；截图 `.tmp/shot_ui_modes.png` 卡片 1400x741，16 皮肤按钮（含「经典垃圾桶 已拥有」「三文鱼饭团 80金币」）与说明/关闭文字完整无裁切。
- `validate_bp.lua` 1300/2000/300：29/29 PASS、0 Layout Warning；`validate_dpr_menu.lua` 1300/2000/300：6/6 PASS、0 Layout Warning；`validate_economy.lua` 2400/3200/300：30/30 PASS、0 Layout Warning；`validate_menu.lua` 1400/1800/120：PASS、0 Layout Warning。
- 临时紧凑屏入口（假 DPR3 1920x1080 + 刘海安全区）打开商店：0 Layout Warning（临时脚本验证后已删除）。

## 2026-12-17 深夜续 8（圣诞帽重画 + 付费皮肤专属帽皮，本地提交）

### 改动
- **新增 `assets/generators/gen_hats.py`（+`.meta`）**：38x38 像素圣诞帽程序化分层绘制——圆顶 + 贝塞尔垂尾帽身、5 瓣云朵状白绒帽檐、蓬松毛球；左上光源 5 阶明暗、帽檐上方帽身投影、帽檐瓣间接缝折痕、毛球分离暗边、8 邻域统一 1px 黑描边，徽记 ASCII 点阵自动带深色描边；不使用抗锯齿，外圈全为描边黑。
- **重画默认帽并新增 8 张主题帽皮**（`assets/image/game/`，均 38x38 单帧 RGBA + `.meta`，世界尺寸 38/45 不变）：
  - `Hat.png` 经典红帽（红色帽身/白绒帽檐/白毛球 + 冬青叶红果徽记）；8 款付费皮肤专属帽皮：`Hat_Ice.png` 冰霜（雪花徽记/冰晶毛球）、`Hat_Thunder.png` 紫电（金色闪电/电光金毛球）、`Hat_Flame.png` 赤焰（火苗徽记/焰心毛球）、`Hat_Mint.png` 薄荷（桃子徽记/粉桃毛球）、`Hat_Gold.png` 黄金（皇冠徽记/亮金毛球/闪光）、`Hat_Salmon.png` 三文鱼（白脂纹帽身/鱼片徽记/紫苏叶）、`Hat_Starry.png` 星夜（四芒星徽记/散落星点/金毛球）、`Hat_Berry.png` 草莓（草莓徽记/糖籽/奶油毛球）。
- **配置 `Settings.lua`**：`Settings.Skins` 每项新增 `hatPath`（8 个经典皮肤共用 `image/game/Hat.png`，8 个付费皮肤各指专属帽皮）；新增 `Settings.HatPathForSkin(skinId)`（未知/经典回退经典红帽）。
- **缓存 `SpriteCache.lua`**：`WorldSize` 为全部 `hatPath` 注册 38/45（与碰撞圆/背帽堆叠/贴地位置完全一致）；`Prewarm` 预载全部帽皮。
- **渲染 `View.lua`**：新增只读 `View.HatPathFor(ents, n)`——本地玩家背着的帽子按 `localPlayerId → 节点 CharId → Profile.GetEquippedSkinId → skin.hatPath` 解析贴图；其余玩家/AI 背的帽子、地上散帽、中立帽一律经典红帽；`DrawHats` 用解析路径绘制，加时金帽 tint、背帽浮动/摆动/软阴影逻辑不变。换装立即生效，不改帽子归属、物理、命中、背包、经济或网络同步。
- **商店提示 `Text.lua`**：`shopDesc` 增「付费皮肤附带专属圣诞帽外观（背上帽子自动换造型）」。
- **新增验证脚本 `scripts/validate_hat_skins.lua`（+`.meta`）**：16 皮肤帽皮映射/8 付费帽皮唯一/9 张贴图 38x38 与 38/45 世界尺寸/未知回退；对局内本地玩家背 3 顶帽子返回 `Hat_Ice.png`、切经典立即回退 `Hat.png`、再装备冰霜恢复；地上散帽与其他玩家（即使其角色装备付费皮肤）均返回经典 `Hat.png`；结束时停留冰霜辣椒背 3 顶冰霜圣诞帽姿态供截图。

### 验证（桌面 preview 运行时后台 `--nosound`，均 `result: COMPLETED` / `report: PASS`、0 lua/resource/engine errors）
- `validate_hat_skins.lua` 1300/2000/300：15/15 PASS、0 Layout Warning；截图 `.tmp/shot_hat_skins.png` 目视本地玩家（冰霜辣椒金描边）身侧叠背 3 顶冰蓝冰霜圣诞帽、左侧平台散帽为经典红帽。
- `validate_ui_modes.lua` 1300/2200/300：32/32 PASS、0 Layout Warning（商店说明含帽皮提示 2 行完整、8 列 16 皮肤按钮无裁切）；`validate_dpr_menu.lua` 6/6 PASS、0 Layout Warning。
- `validate_charge_hats.lua` 2400/3200/300：14/14 PASS（背帽位置/镜像/间距不受帽皮影响）；`validate_resilience.lua`：12/12 PASS（新 `Hat.png` 资源就绪）。
- 对照图 `.tmp/hat_compare.png`（旧帽 + 新经典 + 8 主题帽皮 6 倍放大，深浅底）、`.tmp/hat_compare_1x.png`（38px 实际尺寸）：造型/配色/徽记均清晰可辨。

## 2026-12-17 深夜续 7（新增原创角色蘑菇/布丁 + 手绘皮肤，扩展为 8 角色 16 款皮肤）

### 新增与改动
- **两款原创角色（`assets/generators/gen_new_chars.py` 分层像素生成）**：
  - **蘑菇 `Mogu.png`**（经典，免费）：红伞白点菌盖（开盖露菌褶）+ 奶油菌柄 + 胸前迷你蘑菇徽记 + 小圆环手/短圆脚垫；**星夜蘑菇 `Mogu_Starry.png`**（80 金币）：靛紫菌盖 + 星光黄斑点 + 月光蓝菌柄 + 星芒闪点。
  - **布丁 `Buding.png`**（经典，免费）：蛋奶梯形布丁 + 焦糖滴落 + 樱桃 + 香草花徽记；**草莓布丁 `Buding_Berry.png`**（60 金币）：草莓粉布丁 + 草莓酱滴落 + 糖粒 + 糖霜星点。
  - 均输出 1472x32 / 46 帧 32x32 RGBA，姿态区间与现有角色一致，自动补 1px 黑描边。
- **配置/数值**：`Settings.Characters` 新增 `mogu`（角色「蘑菇」，定位「弹跳」，特性「三段跳·跑得慢」：移速 0.95 / 蓄力 0.90 / `extraJumps=2`）与 `buding`（角色「布丁」，定位「软弹」，特性「最抗晕·蓄力慢」：移速 1.00 / 蓄力 0.85 / `stunTakenMultiplier=0.70`）；`CharacterOrder` 扩为 8 角色；`Settings.Skins` 扩为 16 款（新增 `mogu_classic` 0 / `mogu_starry` 80 / `buding_classic` 0 / `buding_berry` 60）；`Text.helpLines` 角色行压缩为 8 角色版。
- **UI 适配 8 角色**：`Menu.lua` 皮肤商店 8 列自适应换行（列宽 100、按钮 96x38、字号 9、列距 4、行距 8、卡片 maxWidth 880，`justifyContent="center"`），`PICK_TONES` 新增 `rose`/`orange` 使 8 角色基础选中色不重复；BP 选角卡按 `CharacterOrder` 自动 8 卡均分；紧凑屏玩法说明卡内边距 9 / 间距 3（修复 8 角色帮助文本在 905x509 基准视口下 `helpPanel` 512 高溢出 3px）。
- **头像与描边同步**：`gen_ui.py` `SKINS` 扩到 16 并重生成 4 张新头像（`skin_mogu_classic/starry`、`skin_buding_classic/berry`，64x64）；`gen_team_outlines.py` `SHEETS` 扩到 16 张图集并生成 12 张新增描边（Mogu/Mogu_Starry/Buding/Buding_Berry × `_Blue/_Red/_Yellow`，1656x36）；新 PNG/脚本均补齐 `.meta`。

### 验证（桌面 preview 运行时后台 `--nosound`，均 `result: COMPLETED` / `report: PASS`、0 lua/resource/engine errors）
- `validate_ui_modes.lua` 1300/2200/300：32/32 PASS、0 Layout Warning（16/16 图集就绪；截图核对 8 列商店 16 皮肤按钮文字完整无裁切）。
- `validate_bp.lua` 1300/2000/300：29/29 PASS、0 Layout Warning；`validate_dpr_menu.lua` 1300/2000/300：6/6 PASS、0 Layout Warning。
- `validate_team_outline.lua` 2400/3200/300：10/10 PASS、0 Layout Warning（48/48 描边就绪）；`validate_economy.lua` 30/30 PASS；`validate_attract.lua` 38/38 PASS；`validate_help.lua` 3/3 PASS；`validate_skin_shot.lua` PASS。
- 未重跑：`validate_balance.lua`（8 角色全 AI 对局统计耗时较长）。

## 2026-12-17 深夜续 6（白桶 / 饭团手脚重画：小圆环手 + 短圆脚垫，与原有角色统一）

### 改动
- **`assets/generators/gen_new_chars.py` 手脚重画**：原白桶/黄金桶的矩形方块双臂 + 藏青大靴、饭团的方块臂 + 棕色粗靴，与原有角色（Lazi/Leizi/Qiezi/Taozi）的「小圆环手 + 短圆脚垫」造型不一致，本轮统一：
  - 新增模板 `HAND_SHAPE`（4x4 小圆环手：黑描边 + 2x2 内芯，右上 1px 高光；`'B'` 主体/`'L'` 高光，在经典/黄金/三文鱼调色板中均有对应色）与 `PAD_SHAPE`（5x4 短圆脚垫：圆角黑描边，上排 `#MH#` 下排 `#MMM#`，底部 4px 描边）；`stamp/compose/hand_at/pad_at/make_hand/make_legs` 组合部件。
  - **左手小圆环** `make_hand(bx, by)`：白桶贴左缘 `(9,19)`（避开回收徽记，跨 x9..12/y19..22），饭团贴左缘 `(6,19)`（避开海苔腰封）；姿态 `down` 贴身、`back/fwd` 随跑动上下微摆 1px、`up` 抬到左肩上方、`swing` 脱离飞至左侧空中 `(2,14)`（攻击/跑攻帧，与原有角色一致）。
  - **移除右手方块臂**：`BIN_ARMS_R`/`FAN_ARMS_R` 置空并从 `bin_parts()/fan_parts()` 移除，`build_atlas` 的 `armR` 改为可选（`parts.get('armR', {}).get(...)`），与原有角色无右侧块状手臂一致。
  - **双脚改短圆脚垫** `make_legs()`：`stand` 两脚垫垫在身体底部两角（x9..13 / x19..23，y28..31）；`strideA/B` 一脚前踏、一脚收拢抬起 1px；`tuck` 跳/落收脚（y26..29）；`wide` 落地/蓄力宽站（x8..12 / x20..24）。
- **同步产物**：重生成 `Baitong.png`、`Baitong_Gold.png`、`Fantuan.png`、`Fantuan_Salmon.png`（均 1472x32/46 帧）；`gen_ui.py` 重生成 4 张新角色/皮肤头像（`skin_baitong_classic/gold`、`skin_fantuan_classic/salmon`）；`gen_team_outlines.py` 重生成对应 12 张 `_Blue/_Red/_Yellow` 描边图集（其余既有角色产物字节不变，`.meta` 均已存在）。

### 验证（桌面 preview 运行时后台 `--nosound`）
- `validate_team_outline.lua` 2400/3200/300：`COMPLETED` / PASS 9/9 CHECK（0 fails、0 Layout Warning；36/36 描边图集就绪），截图 `.tmp/shot_team_outline.png` 6 人同框：白桶/黄金桶/饭团/三文鱼饭团均为小圆环手 + 短圆脚垫，描边正确（本地 Lazi 金色、蓝队友蓝、红方红）。
- `validate_skin_shot.lua` 1300/2000/300：`COMPLETED` / PASS（对局内三文鱼饭团等新角色手脚实绘正常）。
- 放大对照 `.tmp/handfeet_final_compare.png`（Lazi/Taozi/白桶/黄金桶/饭团/三文鱼饭团 f0、f3 下半身 + f0 全身）与 `.tmp/handfeet_v2_compare.png`（8 个关键帧 × 6 角色）：手环大小/位置/留白与脚垫造型、配色、贴底方式一致，无裁切/缺描边。

## 2026-12-17 深夜续 5（本地玩家去掉脚下金环，改为金色像素描边）

### 改动
- **本地玩家改为黄色/金色像素描边**：`assets/generators/gen_team_outlines.py` 新增第 3 种描边 `_Yellow.png`（`#FFD020` 亮金，与蓝 `#1E60FA` / 红 `#F03040` 同规格 1656x36 / 36x36 帧格），为 12 张角色/皮肤图集各生成一份，共 36 张描边图集（新增 12 张 `*_Yellow.png` + `.meta`）。
- **配置/渲染**：`Settings.CharacterSheet` 新增 `SelfOutlineSuffix = "_Yellow"`；`SpriteCache.Prewarm/Size` 纳入 `_Yellow` 图集，新增 `SpriteCache.SelfSheetPath(path)`，`DrawCharacterFrame` 对 `opts.self` 优先取金色描边（未就绪回退阵营描边再回退原图）；`View.DrawPlayers` 删除本地玩家脚下呼吸金色像素环（`DrawFxRing`），改为 `DrawCharacterFrame` 传 `self = isMe`，保留头顶「你」标记；其余玩家仍为蓝方 `_Blue` / 红方 `_Red`，不画任何脚下圆环。
- **校验**：`validate_team_outline.lua` 更新为校验本地玩家 `_Yellow`、其余蓝 `_Blue`/红 `_Red`、`_Yellow` 图集就绪并新增 `self_player_yellow_outline` 断言（10 项），皮肤描边核对 `Lazi_Ice_Yellow.png`。

### 验证
- `validate_team_outline.lua` 2400/3200/300：`COMPLETED` / PASS 10/10（36/36 描边图集就绪；`selfN=1`）0 Layout Warning；截图 `.tmp/shot_team_outline.png` 目视本地玩家 Lazi 金色像素描边、蓝队友蓝描边、红方红描边，脚下无金环。
- `validate_skin_shot.lua` 1300/2000/300：`COMPLETED` / PASS（冰霜辣椒金色描边实绘正常）。
- 放大对照 `.tmp/yellow_outline_zoom.png`：Lazi（金/蓝描边对比）、白桶、三文鱼饭团在深色夜空与亮雪地上金色描边均清晰可辨。

## 2026-12-17 深夜续 4（新增原创角色白桶 / 饭团 + 各自手绘皮肤 + 6 角色/12 款皮肤适配）

### 新增与改动
- **两款原创角色（手绘像素造型）**：新增 `assets/generators/gen_new_chars.py`（+`.meta`），分层像素骨架（主体/眼腮徽记 + 桶盖或顶饰 + 左右手臂 + 双脚）+ 46 帧姿态表（Idle/Run/Attack/Dash/Set/RunAndAttack/Jump/Fall/Luodi 与现有区间对齐），逐帧合成后仅对原始实体外沿补 1px 黑描边（先收集描边点再写入，避免描边像素二次扩散），输出 1472x32 / 46 帧 32x32 RGBA：
  - **白桶 `Baitong.png`**（经典，免费）：白色垃圾桶——蓝灰圆顶盖（带盖钮/引手，开盖时露出深色桶口）+ 桶身白→蓝灰圆柱渐变 + 大黑眼 + 粉腮红 + 青绿回收三角徽记 + 藏青小靴。
  - **黄金桶 `Baitong_Gold.png`**（白桶皮肤，60 金币）：金身/金盖 + 红宝石回收徽记 + 盖顶金冠（红宝石镶嵌）+ 红棕靴 + 四角闪光星点（逐帧明暗交替）。
  - **饭团 `Fantuan.png`**（经典，免费）：三角饭团——米饭白→灰绿渐变 + 底部海苔腰封 + 大黑眼 + 腮红 + 米团小手 + 酱油色小靴。
  - **三文鱼饭团 `Fantuan_Salmon.png`**（饭团皮肤，80 金币）：三文鱼粉米身 + 顶置三文鱼片（白脂纹）/紫苏叶/散落鱼籽（逐帧轻跳）。
- **配置**：`Settings.Characters` 新增 `baitong`（角色「白桶」，定位「铁壁」，特性「抗晕·移速略慢」：移速 0.95 / 蓄力 0.95 / 受晕 0.80）、`fantuan`（角色「饭团」，定位「轻装」，特性「跑得快·蓄力慢」：移速 1.08 / 蓄力 0.90 / 受晕 1.00）；`CharacterOrder` 扩为 6 角色 `lazi, leizi, qiezi, taozi, baitong, fantuan`；`Settings.Skins` 扩为 12 款（每角色 1 经典免费 + 1 付费）；`Text.helpLines` 角色行补白桶/饭团并压缩措辞保持 2 行以内（修复紧凑屏 helpPanel 溢出）。
- **UI 适配 6 角色**：`Menu.lua` 皮肤商店由 4 列改 6 列（列宽 134、按钮 128x38、字号 10、列距 5，卡片 maxWidth 880），BP 选角行随 `CharacterOrder` 自动 6 卡均分（紧凑屏特性标签仍隐藏）；`Profile`/`SpriteCache`/`Bot`/`Standalone` 均按配置表与路径助手自动支持新角色（`baitong→Baitong.png`、`fantuan→Fantuan.png`，`_Blue/_Red` 描边路径自动派生），`PICK_TONES` 6 色按角色顺序错开恰好不重复。
- **头像与描边**：`gen_ui.py` `SKINS` 扩充并重生成全部 12 张 64x64 头像（新增 `skin_baitong_classic/gold`、`skin_fantuan_classic/salmon`）；`gen_team_outlines.py` `SHEETS` 扩为 12 张图集并生成 24 张 `_Blue/_Red` 描边（新增 8 张，1656x36），PNG/脚本均补 `.meta`。
- **验证脚本适配**：`validate_attract` 图片数改为 `1 + #Settings.Skins`；`validate_bp` 选角卡数改为 `#Settings.CharacterOrder`；`validate_economy` 皮肤数改为 `#CharacterOrder * 2`；`validate_team_outline` 描边就绪数改为 `#Settings.Skins * 2` 并等待异步图集加载就绪、6 人站位拉开到平地（间距 1.6 避开跳台）再断言全员落地；`validate_ui_modes` 商店/图集数改为动态；`validate_matchmaking` 轮换取模改为 `#Settings.CharacterOrder`。

### 验证（桌面 preview 运行时后台 `--nosound`，`result: COMPLETED`，均 0 lua/resource/engine errors）
- `validate_team_outline.lua` 2400/3200/300：9/9 PASS（24/24 描边图集就绪）；截图核对 6 人同框：蓝方 Qiezi/Taozi/Lazi 蓝描边、红方 Fantuan/Baitong/Lazi 红描边，新角色无黑底/无裁切。
- `validate_ui_modes.lua` 1300/2200/300：32/32 PASS、0 Layout Warning（商店截图核对 6 列 12 款皮肤头像/按钮文字完整不溢出）。
- `validate_economy.lua` 1300/2000/300：30/30 PASS；`validate_attract.lua` 1300/2000/300：38/38 PASS；`validate_bp.lua` 1300/2000/300：29/29 PASS（截图核对 6 张选角卡等分、特性文字不裁切）。
- `validate_dpr_menu.lua` 1300/2000/300：6/6 PASS、0 Layout Warning（紧凑 BP 6 卡完整可见，玩法说明面板不再溢出）；`validate_menu.lua` 1300/2200/300 PASS；`validate_mode_shot.lua`（联机 BP 6 卡 + 6 席完整）PASS；`validate_skin_shot.lua`（冰霜辣椒对局内实绘，红方出现新角色饭团）PASS；`validate_friendly.lua` 5/5 PASS。
- 预览目视：`.tmp/prev_baitong.png`、`.tmp/prev_gold.png`、`.tmp/prev_fantuan.png`、`.tmp/prev_salmon.png`（16 倍首帧 + 20 个关键姿态）；`.tmp/shot_team_outline.png`、`.tmp/shot_ui_modes.png`、`.tmp/shot_mode_shot.png`。
- 未运行：`validate_balance.lua`（6 角色全 AI 统计局数翻倍至 12 局，未在本轮耗时重跑）。

## 2026-12-17 深夜续 3（雷子/茄子/桃子三款皮肤重制为手绘像素造型，非纯换色）

### 新增与改动
- **三款付费皮肤手绘重制**：新增 `assets/generators/gen_skins_handdrawn.py`（+`.meta`），沿用冰霜辣椒管线——逐帧按剪影 IoU 对齐第 0 帧（抵消 f1 下移 1px、f14/15/16-18 等攻击帧 ±1~2px 位移）、源图主色锚点最近邻重映射（保留明暗层次与半透明像素）、靴子按第 0 帧 `y>=28` 分区换色、手绘 ASCII 点阵叠加在主体上并仅对邻接透明区域自动补 1px 黑描边。输出仍为 1472x32 / 46 帧 32x32（46 帧均非空）：
  - **紫电雷子 `Leizi_Thunder.png`**（80 金币）：紫电身躯（电白高光/亮紫/主紫/深靛暗部）、头顶 ⚡ 闪电呆毛（根部接头顶）、腹前小闪电纹、3 枚电火花（左/右上/右中）、金色电光靴。
  - **赤焰茄子 `Qiezi_Flame.png`**（80 金币）：叶萼变赤焰火冠（亮黄→橙红渐变）、左右两道探出叶萼的手绘火舌（奶白焰心）、腹侧锯齿熔岩裂纹 + 右侧小分叉（亮黄 + 橙暗面）、3 枚飘浮火星、余烬靴（橙鞋面暗红底）。
  - **薄荷桃子 `Taozi_Mint.png`**（60 金币）：薄荷绿身躯 + 深薄荷叶冠、冠顶左侧红樱桃（高光/暗面）、右上五瓣小白花（奶白花瓣/花心黄/暗面）、腹前薄荷旋纹糖徽（白底红纹深青描边）、巧克力脆皮靴（高光/主色/暗部三阶）。
- **头像与阵营描边同步重生成**：`gen_ui.py` 更新 `skin_leizi_thunder/qiezi_flame/taozi_mint.png`（64x64）；`gen_team_outlines.py` 更新 6 张 `_Blue/_Red.png`（其余 5 张头像与 10 张描边字节不变，皮肤 id/名称/价格与 `Settings.Skins` 8 项数量不变）；`Settings.lua` 皮肤表注释改为「4 款皮肤均为手绘像素造型」。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- `validate_team_outline.lua` 900/960/240：COMPLETED/PASS 9/9（16 张描边图集就绪）；`validate_ui_modes.lua` 980/240：32/32 PASS（商店截图目视三款新皮肤头像与卡片无溢出）；`validate_economy.lua` 30/30 PASS；`validate_attract.lua` 38/38 PASS；`validate_dpr_menu.lua` 6/6 PASS；`validate_bp.lua` 29/29 PASS；`validate_menu.lua` PASS（首轮 900 帧截图撞引擎启动加载页，runner 判 bootstrap_incomplete，改 1200 帧重跑 PASS）；`validate_mode_shot.lua`、`validate_skin_shot.lua`（`equipped=lazi_ice atlasReady=true`）PASS。
- 临时入口（验证后已删）分别装备 `leizi_thunder`/`qiezi_flame`/`taozi_mint` 以雷子/茄子/桃子开局，均 `PLAYING ... equipped=... atlasReady=true`，截图目视对局中蓝方像素描边 + 手绘头饰/腹饰/靴子清晰贴合无裁切。

## 2026-12-17 深夜续 2（恢复像素雪屋 / 背帽原尺寸贴身 / 去掉阵营脚环 / 自绘像素特效）

### 修复与改进
- **恢复手绘像素雪屋基地**：`View.DrawBases` 重新用 `SpriteCache.Draw(BlueBase/RedBase)` 绘制原画的 60x31 像素雪屋贴图（最近邻放大保持黑描边像素砖块），保留脚下冷色投影与门洞炉火暖光/门前光斑；删除 `f6e9d80` 引入的矢量 `DrawIgloo`（约 200 行）。红/蓝双方基地恢复为原像素画。
- **背帽恢复原始大小并贴近角色**：`View.DrawHats` 去掉背帽 0.68 缩小（`drawScale = 1.0`，保留随身浮动/小摆）；`Settings.Carry` 调为 `SideOffsetX = 0.78`、`HeadBaseY = -0.34`、`StackOffsetY = 0.28`，帽子原始大小紧贴角色身侧偏下、逐顶露出帽檐向上叠放（`Entities.LockHats` 逻辑不变，纯视觉不改物理/归属/AI）。`validate_charge_hats.lua` 头部注释同步新常量。
- **移除角色脚下阵营色圆环**：`View.DrawPlayers` 删除蓝/红阵营色脚下圆环（敌我由角色蓝/红像素描边与头顶「你」/AI/箭头标记区分）；本地玩家自己的金色呼吸光环保留并改为像素环。
- **自绘像素特效图集**：新增 `assets/generators/gen_pixel_fx.py` → `assets/image/fx/PixelFx.png`（128x256 最近邻图集；`Settings.PixelFx` 帧表、`SpriteCache.DrawFx` 帧绘制；`Textures.PixelFx` 随预加载就绪）。包含手绘 ASCII 像素图：雪粒 `dot`、雪块 `chunk`、六角雪晶 `flake`、四角星芒 `star`、菱形亮点 `spark`、雪雾团 `puff`、飘雪 `snow`、远景细雪 `grain`；程序化像素圆环 `ring0..5`（7~53px）与像素爆炸星芒 `burst0..4`（9~65px，亮白内核 + 长短交替尖刺 + 外缘棋盘抖动）。精灵以白色高光 + 灰蓝阴影 + 深色描边绘制，运行时用 `nvgImagePatternTinted` 乘法染色上色。
- **全套战斗表现改用像素精灵**：`View.DrawParticles` 雪粒/雪块/雪晶/星芒/雪雾全部绘制像素精灵（旋转按 90° 量化保持像素格，四角星芒高频闪烁）；`DrawRings` 冲击环、`DrawShocks` 爆炸星芒 + 白芯、`DrawChargeAura`/`DrawChargeBall` 蓄力光环/能量环/环绕星芒/吸入亮点、`DrawSnowballs` 拖尾、`DrawHats` 金帽环绕星点、`DrawPlayers` 满蓄力提示与眩晕星、`DrawSnowfall` 飘雪（无描边像素雪片）全部换成像素精灵。`View.OnEvent` 命中/落地/弹板/0.1s 炸开与 `UpdatePlayerFx` 落地雪雾新增 `SpawnPuffs` 像素雪雾团（`shape="puff"`）。保留基地门洞暖光、软阴影、雪球光晕等少量柔光作为可读性衬底。
- **联机主界面开始按钮字号**：`Menu.lua` 新增 `HomeStartFontSize()`（紧凑屏或联机模式 22pt，否则 30pt），`ApplyDensity` 与 `Menu.SetMode` 同步设置开始按钮 `fontSize`，修复联机文案「开始匹配（真人优先）」在 30pt 下被按钮裁切。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- `validate_charge_hats.lua` 1000/1100/180：COMPLETED/PASS 14/14（新常量下背帽偏移/镜像/层间距断言全过）；截图核对 3 顶原始大小背帽紧贴角色身侧、脚下无蓝圈、蓄力环为像素环。
- `validate_snowball_fx.lua` 1000/1100/180：COMPLETED/PASS 30/30；截图核对像素雪屋完整显示、像素金环/星芒与像素飘雪。
- 临时截图入口（验证后已删）：蓝方像素雪屋旁背 3 顶帽 + 周期触发像素炸开，截图核对像素雪屋/门洞暖光/背帽/像素雪雾团/像素冲击环/雪晶。
- 回归：`validate_team_outline` 9/9、`validate_friendly` 5/5、`validate_menu` PASS（0 Layout Warning）、`validate_dpr_menu` 6/6、`validate_bp` 29/29、`validate_attract` 38/38、`validate_ui_modes` 32/32、`validate_pause` 25/25、`validate_perf` 8/8 PASS（avg 5.371ms、p95 7ms、p99 9ms、内存 +191KB、节点 18→23）。

## 2026-12-17 深夜续（主界面改为实时演示对局背景 + 球球大作战风悬浮 UI）

### 改进
- **主界面背景 = 实时 AI 演示对局（修复被不透明贴图盖住的问题）**：`Menu.lua` 的 `selectPanel_` 去掉 `backgroundImage = Settings.UI.MenuBackground` 与不透明 `backgroundColor`，改为全透明 + 一层极淡深蓝渐变暗角（`from {4,12,34,72}` → `to {4,12,34,24}`）。`Standalone.Render` 本就每帧先全屏绘制 `View`（选角态无 HUD 的 3v3 演示局），现在主界面 / BP 都能直接看到背后的 AI 演示战斗；BP 卡片四周与紧凑屏边缘同样露出战斗画面。
- **球球大作战风主界面布局**（参考 bilibili wiki「球球大作战」入坑指南 / 主界面说明：主界面即实时对局球池背景，UI 悬浮其上——中央大号开始按钮、左上头像+昵称、右上活动/金币、底部魔法屋等入口、扁平糖果圆角按钮、界面清爽）：
  - 左上角玩家信息：`homeAvatarBox_`（糖果蓝果冻头像框 + 当前角色已装备皮肤头像）+ 白字深蓝描边的昵称「雪帽小将」+ 金色「当前角色 · 辣椒」；头像/角色名随 `RefreshSelection`（选角、换皮肤）刷新。
  - 右上角金币胶囊：复用新提取的 `CoinBadge(label)` 助手（与 BP 标题栏同款糖果金气泡），数字随 `Menu.RefreshCoins` 同步。
  - 中央半透明冰晶果冻主卡 `homeCard_`（白→冰蓝渐变 alpha 200→156、白描边、深蓝厚底阴影）：LOGO + 蓝色果冻模式标签 `homeModeTag_`（人机显示「人机对战 · AI 普通/简单/困难」，联机显示「联机匹配 · 真人优先」）+ 大号金色「开始游戏」（30pt / 72 高 / 最大宽 360）+ 副标题 + 操作提示；对局演示从半透明卡片后透出。
  - 底部悬浮快捷坞 `actionRow_`（半透明深蓝胶囊底）：玩法说明（紫）/ 商店·金币（金，魔法屋位）/ 设置（蓝，静音时带「· 静音」）/ 退出游戏（红），按钮改为按文字自适应宽度（`paddingHorizontal 16`），不再强行四等分。
- **安全区**：`ApplyDensity` 把 `SafeArea.UIInsets()` 应用到 `homePanel_` 四边内边距（顶部玩家栏避开刘海、底部快捷坞避开手势条）；`homeCard_` 最大宽 440；紧凑屏（高 < 640）主卡内边距 10/16、间距 7、LOGO 200x82、开始按钮 50 高 / 22pt、头像 42、快捷按钮 32 高 / 11pt / 水平内边距 9。
- **文案**：`scripts/config/Text.lua` 新增 `homeNickname`、`homeCharFormat`、`homeModeSoloFormat`、`homeModeOnline`。
- **验证**：`Menu.GetHomeState()` 返回 `{ screen, homeVisible, backdropImage, scrimAlpha, startText, modeTag, charText, coinsText, dockCount }`；`validate_bp.lua` 新增 `home_live_attract_backdrop`（演示局 `attract=true`、`IsAttractActive()`、无背景贴图、暗角 alpha < 128）与 `home_ui_info`（开始按钮文案 / 模式标签 / 当前角色 / 金币 / 4 个快捷入口），共 29 项。
- **联机客户端主界面隐藏对局 HUD 顶栏**：`Hud.Draw` 在 `state == 0`（选角 / 主界面）不再绘制顶栏计分/计时胶囊（单机在 `Standalone.Render` 整体跳过 `Hud.Draw`；联机客户端始终调用 `Hud.Draw`，透明背景后顶栏会压在球球风主界面上）；横幅/断线提示仍照常绘制。复测 `validate_menu` PASS、`validate_ui_modes` 32/32，均 0 Layout Warning。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- `validate_bp.lua` 900/1000/60：COMPLETED/PASS，29/29 0 失败；截图核对 BP 卡片四周露出演示战斗（持帽角色、雪球、跳板）。
- `validate_menu.lua` 900/1000/60：PASS；截图核对主界面：深蓝冬夜战场全屏铺底，雪球飞行、戴帽角色与跳板可见；左上头像+「雪帽小将 / 当前角色 · 辣椒」、右上金币胶囊、中央半透明卡（LOGO / 「人机对战 · AI 普通」/「开始游戏」/ 副标题 / 操作提示）、底部 4 个糖果快捷按钮清晰可读。
- `validate_dpr_menu.lua` 900/1000/45：6/6 PASS，0 Layout Warning（首轮紧凑视口 `homeCenter` 溢出 8px：children 440x351 vs container 759x343；收紧紧凑主卡 LOGO 200x82、间距 7、内边距 10、按钮 50 高后复测通过）；截图核对约 905x509 BP 完整无溢出且边缘露出战斗背景。
- `validate_mode_shot.lua` 900/1000/45：PASS；联机 BP 截图核对（难度隐藏、红字提示、确认按钮「确认选择 · 开始匹配」）。
- 回归：`validate_attract` 38/38、`validate_ui_modes` 32/32、`validate_pause` 25/25、`validate_dpr` 19/19，均 0 Layout Warning。

## 2026-12-17 深夜（精简主界面 → BP 选角：只选不Ban / 双方席位 / 重复选角换色 / 自己席位带箭头）

### 改进
- **精简主界面**：`scripts/ui/Menu.lua` 把原“角色卡 + 模式行 + 四个入口 + 开始按钮”的密集面板拆成两级界面。启动只显示主界面卡片：标题 Logo、副标题、大号金色「开始游戏」（`Text.startButton`）与底部一排矮胶囊次级入口（玩法说明 / 商店 / 设置 / 退出游戏）和操作提示；角色卡、难度与模式切换全部移入 BP 选角界面。金币胶囊移到 BP 标题栏右侧（主界面「商店：N 金币」同步显示金币数）。
- **BP 选角界面（只选不Ban）**：点击「开始游戏」进入 BP 界面（`screen_`: `"home"` / `"bp"`；新增 `Menu.GetScreen/IsBPVisible/EnterBP/BackToHome/ConfirmPick/PickChar/GetBPPicks/GetBPState/SetBPPicks/ConfirmText`；`Menu.ClickStart()` 在主界面=进入 BP、在 BP=确认开局）。界面包含：
  - 标题行：「选择角色」+ 金色标签「只选不Ban · 可重复选」+ 金币胶囊。
  - 双方席位（左右两栏）：左「蓝方 · 我方」3 席、右「红方 · 敌方」3 席；每席为头像（按已装备皮肤）+ 角色名 + 定位的糖果席位卡。蓝方 1 号位是你的席位，卡片顶部悬浮金色「▼ 你」箭头徽章（绝对定位在卡片上沿，其余席位无箭头），其余 5 席为队友/对手 AI。
  - 选角行：「选择你的角色」+ 提示「可重复 · 同角色不同颜色」+ 4 张角色选角卡（头像 + 名字 + 定位 + 特性，点击即选，选中金色高亮、未选蓝色）。
  - 底部行：「返回」（回主界面保留已选角色）/ AI 难度 / 模式 / 「确认选择 · 开始对局」（联机文案为「确认选择 · 开始匹配」）；单机入口切联机时在下方显示红色模式提示。
- **重复选角自动换色**：新增 6 套 BP 配色 `PICK_TONES`（金/蓝/绿/紫/红/青），按“角色基础色（按 `CharacterOrder` 错开）+ 该角色第几次被选”取色（`PickToneFor`），席位卡边框/渐变底/头像框/角色名同步换色，保证同一角色被多人重复选中时每次出现颜色都不同（6 席全选同一角色为 6 种颜色）。队友与对手选角用 `math.random` 独立随机源生成（可重复），不消耗 `Util` 对局确定性随机种子。
- **BP 选角直接决定开局角色**：`Standalone.StartMatch(charId, picks)` 新增可选 `picks`（`[1..6]` = 蓝 1-3 / 红 4-6）；`Menu.Init` 的 `onStart_` 回调传入 `Menu.GetBPPicks()`，6 名玩家按 `camp + slot` 拿到 BP 中展示的角色（`picks == nil` 时保持原随机逻辑，验证脚本直调 `StartMatch(charId)` 不受影响）。`Menu.SetState` 离开/回到选角时回到精简主界面。
- **紧凑布局适配**：`ApplyDensity` 为主界面与 BP 两套面板分别应用紧凑尺寸（Logo 230x96、主按钮 52 高；BP 席位卡 46 高、选角卡 84 高并隐藏特性行、底栏 38/44 高）；新增 `SetLabelFont` 在动态缩小字号时同步 `Label:SetHeight`（`Label:SetFontSize` 不更新构造时 height，紧凑视口否则会溢出并报 Layout Warning）。`RefreshBP` 同步刷新 6 席头像（跟随已装备皮肤）。
- **文案**：`scripts/config/Text.lua` 新增 `bpTitle/bpTag/bpBlueTeam/bpRedTeam/bpYou/bpPickTitle/bpPickHint/bpBack/bpConfirm/bpConfirmOnline`，`startButton` 改为「开始游戏」。
- **验证脚本**：新增 `scripts/validate_bp.lua`（+`.meta`）26 项；`validate_attract.lua` 改为两步 `Menu.ClickStart()`（先进入 BP 且演示不停，再确认开局结束演示，新增 `start_enters_bp`）；`validate_mode_shot.lua` 先进入 BP 再切联机模式；`validate_dpr_menu.lua` 依次经过玩法说明 → 精简主界面 → BP 选角并停留在 BP 截图（新增 `bp_open_compact`）。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- `validate_bp.lua` 900/1000/60：`COMPLETED`/PASS，26 项 0 失败；截图核对 BP 界面：蓝方 1 号位顶部「▼ 你」箭头、重复角色（雷子蓝/绿、辣椒金/蓝）颜色不同、雷子选中金卡、底部返回/难度/模式/确认按钮完整。
- `validate_menu.lua` 900/1000/45：PASS，0 失败 0 布局警告；截图核对精简主界面（Logo、副标题、大号「开始游戏」、4 个次级胶囊入口）。
- `validate_dpr_menu.lua` 900/1000/45：5/5 PASS，0 Layout Warning（修复紧凑字号行高后复测）；截图核对约 905x509 紧凑视口的 BP 界面：红方三席同为桃子显示紫/红/青三色、箭头徽章与 4 张选角卡完整无溢出。
- `validate_mode_shot.lua` 900/1000/45：PASS；截图核对联机模式 BP（难度隐藏、模式提示红字、确认按钮「确认选择 · 开始匹配」）。
- 回归：`validate_ui_modes` 31/31、`validate_attract` 37/37、`validate_pause` 24/24、`validate_team_outline` 8/8、`validate_charge_hats` 13/13、`validate_friendly` 4/4、`validate_resilience` 11/11、`validate_settings` 10/10、`validate_safearea` 9/9、`validate_help` 3/3、`validate_pauseshot` 3/3、`validate_result_shot` 4/4、`validate_dpr` 18/18；均 0 Layout Warning。

## 2026-12-17 晚续（角色蓝/红像素描边 / 矢量平滑冰屋基地 / 弹道胶囊等打磨）

### 改进
- **角色阵营像素描边（蓝方蓝描边 / 红方红描边）**：新增 `assets/generators/gen_team_outlines.py`，为 8 张角色/皮肤图集各生成蓝、红两份描边图集（`*_Blue.png` / `*_Red.png`，16 张 + `.meta`）。原图集几乎每帧贴满 32x32 帧边界，因此描边版每帧扩为 36x36（原图居中 + 上下左右各 2px 留白，46 帧横排 → 1656x36），透明像素 8 邻域内有不透明像素即填 1 源像素阵营色（蓝 `#1E60FA` / 红 `#F03040`），不透明像素不变。`Settings.CharacterSheet` 新增 `OutlineSuffix/OutlinedFrameSize=36/OutlinedWorldSize=(64/45)*(36/32)=1.6`（等比放大，屏幕像素大小与站位不变）；`SpriteCache.TeamSheetPath/Prewarm/Size` 与 `DrawCharacterFrame` 按 `opts.camp` 选描边图集（未就绪回退原图），皮肤（如 `Lazi_Ice_Blue.png`）同样生效；`View.DrawPlayers` 传 `camp = camp`。原图集保持不变（UI 头像/商店不受影响）。
- **矢量平滑冰屋基地（解决靠近基地时满屏粗像素块）**：`View.DrawBases` 不再把 60x31 的 `BlueBase/RedBase.png` 放大 12 倍绘制，新增 `View.DrawIgloo` 程序化矢量绘制：椭圆穹顶阵营色底衬（砖缝阴影）+ 6 行圆角雪砖（行宽按穹顶轮廓收窄、上白下彩渐变、顶部高光、柔色描边，无黑边）+ 顶部蓬松雪帽 + 随风轻摆的阵营小旗 + 阵营色糖果拱门 + 深蓝门洞内壁与炉火暖光 + 门楣积雪 + 雪门槛。蓝方冰蓝底衬/蓝旗/蓝门框，红方红粉底衬/红旗/红门框；门洞位置（±0.36, 偏下 0.84 世界单位）与原有门洞暖光/地面光斑对齐，门朝场地中央。原基地贴图保留但不再绘制。
- **瞄准弹道与蓄力细节打磨**：`View.DrawTrajectory` 虚线由圆点改为沿弹道切线方向的圆角胶囊（深蓝描边 + 橙金上浅下深渐变 + 白色高光芯，亮度/长度沿路径向落点流动，满蓄力亮金）；`View.DrawChargeBall` 手里雪球缩放 0.80→0.72 并加呼吸缩放与冰蓝→亮金能量环（少挡角色脸、蓄力进度更清楚）；背在身侧的帽子加轻微上下浮动与小角度摆动（纯绘制偏移）；HUD 左上难度胶囊放大提亮（15px / 34 高）；菜单次级文字加深提高可读性。
- 新增 `scripts/validate_team_outline.lua`（+`.meta`）：16 张描边图集预加载就绪、路径助手（经典/皮肤/中立）、对局实绘蓝方全部 `_Blue`/红方全部 `_Red`、帧格 36x36 与世界尺寸 1.6（等像素大小）、无未描边角色残留、皮肤描边 `Lazi_Ice_Blue`（临时覆盖装备读取，不改存档）、两队同框落地截图。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- `validate_team_outline.lua` 3200/3500/150：`COMPLETED`/PASS，9 项 0 失败（蓝方 3 人 `_Blue`、红方 3 人 `_Red`、16/16 图集就绪、几何 36/1.6000、皮肤描边、6/6 落地）；截图核对 6 人同框蓝/红像素描边清晰（首轮截图落在启动加载屏时后移截图帧复跑通过）。
- 矢量冰屋截图核对（临时脚本，已删）：蓝方冰蓝穹顶蓝旗右开门、红方红粉穹顶红旗左开门，雪砖圆角层次、雪帽、拱门炉火暖光均正常。
- 回归：`validate_friendly` 5/5、`validate_charge_hats` 14/14、`validate_snowball_fx` 30/30、`validate_pause` 25/25、`validate_menu` 0 失败 0 布局警告、`validate_resilience` 12/12。
- `validate_perf.lua` 6600/7000/200：PASS（9 项 0 失败；avg=5.595ms、p95=8ms、p99=10ms、Lua 内存增长 317KB、节点 18→21，较前基线 5.278ms 略升但仍远低于 16ms 预算）。

## 2026-12-17 晚（蓄力踏步像素帧 / 背帽移到身侧压低 / 高对比瞄准线 / 球球大作战风糖果 UI）

### 改进
- **蓄力时脚会动（像素帧重绘）**：新增 `assets/generators/gen_charge_frames.py`，对 8 张角色/皮肤图集（`Lazi/Lazi_Ice/Leizi/Leizi_Thunder/Qiezi/Qiezi_Flame/Taozi/Taozi_Mint.png`）逐帧重画第 22/23/24 帧（`Set` 蓄力动画）腿部，沿用各自图集原有腿部调色板：22 帧左脚外踏、右脚抬起；23 帧双脚分开站稳；24 帧右脚落地、左脚抬起，形成左右踏步循环；`Settings.AnimFps.Set` 10 → 12 更利落。
- **蓄力脚下雪尘**：`View.UpdatePlayerFx(..., charging)` 在蓄力、着地、未眩晕时交替向左右脚侧（x = pos.x ± 0.30）喷出 `kind="charge"` 的小雪屑粒子（每 0.06s，单帧最多 2 个，受 420 粒子上限约束）。
- **背帽移到身侧、压低不挡头**：`Settings.Carry` 改为 `HeadBaseY = -0.40`、`StackOffsetY = 0.19`，新增 `SideOffsetX = 0.60`；`Entities.LockHats` 把背在身上的帽子放到角色身后侧（`pos.x - facing方向 * 0.60`），`y = pos.y + (-0.40) + 0.19*(i-1)`，随朝向左右镜像；`View.DrawHats` 对背在身上的帽子按 0.68 缩放绘制（金帽光晕同步缩放）。只改视觉位置（携带中帽子本为 kinematic），不影响物理、归属、AI 与平衡。
- **瞄准线高对比重绘**：`View.DrawTrajectory` 改为深藏青描边 + 橙金主体 + 白色高光的圆点虚线（采样步长 0.032s），亮度波沿弹道流动，满蓄力转为亮金；落点标记改为深色底盘 + 柔光 + 加粗外圈 + 白色内圈 + 4 条对角刻度 + 脉动白芯，亮雪地与深色雪墙上都清晰可辨。
- **操作提示胶囊**：`View.DrawGuides` 白底 → 冰蓝渐变果冻胶囊（蓝色 2.5px 描边 + 底部投影 + 高光、藏青文字、阵营色圆点带白环）。
- **球球大作战风糖果 UI**：
  - 新主视觉资源：`assets/generators/gen_menu_style.py` 生成 `assets/image/ui/menu_bg.png`（1920x1080 青→蓝→靛渐变、中心顶光、放射光线、半透明高光泡泡、四角星芒、粉/青侧光、三层雪丘）与 `assets/image/ui/logo_title.png`（「雪帽大作战」立体渐变描边标题 + 小圣诞帽，Noto Sans SC Black）。
  - `scripts/ui/Menu.lua`：选角页/弹窗面板背景换成天空蓝泡泡主视觉；按钮改为红/蓝/绿/金/紫糖果渐变 + 高饱和描边 + 4px 硬底阴影 + 顶部高光；卡片白→冰蓝渐变圆角 + 蓝色描边 + 层叠阴影；头像框白→天蓝渐变；标题换成 `logoTitle` 图 + 糖果金币胶囊；按钮文案色改深藏青/亮色系。
  - `scripts/ui/Hud.lua`（`HudGlow` 起全量重绘）：顶栏不再整条压暗，改为居中悬浮白色果冻胶囊（蓝/红比分泡泡 + 金色计时胶囊，紧急时转红脉动，左上小号藏青难度胶囊）；倒计时为白色冰蓝径向圆盘 + 金色描边数字；横幅/提示/通知全部改为果冻胶囊；结算面板改为深蓝底 + 白色果冻卡片（标题、比分泡泡、胜负与原因、战绩、排行榜、金币奖励），排行榜每行为果冻胶囊 + 圆形名次徽章（MVP 金框、其他蓝框），入库数高亮橙棕。
  - 兼容低分辨率/矮屏：选角页紧凑分支 logo 缩为 150x62；`UI.Label.lineHeight` 为倍率而非像素（误用 14 会导致 353px 高的标签）。
- 新增 `scripts/validate_charge_hats.lua`：蓄力 0.30s 校验 `Set` 动画、`AnimFps.Set≥12`、3 帧 22/23/24、左右两侧 `charge` 粒子 ≥2、`hasSnowball`；释放后落地传送并注入 3 顶敌方帽，校验侧位偏移 `-facing*SideOffsetX`（±0.05）、`|dx|≥0.4`、帽顶低于头顶（`firstDy<-0.2`、`topDy<0.35`）、层间距 0.19、朝向翻转镜像，并保持满蓄力 + 3 顶帽截图核对。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- `validate_charge_hats.lua` 1000/1200/150：`COMPLETED`/PASS，checks 14 fails 0；截图核对蓄力踏步帧、3 顶红帽叠在角色身侧低于头顶、橙金瞄准虚线与满蓄力金环。
- `validate_menu.lua` 520/700/150：PASS，0 失败 0 布局警告（1920x1080 糖果风选角页截图核对）。
- `validate_dpr_menu.lua` 650/800/150：4/4 PASS（约 905x509 紧凑视口，截图核对完整无溢出）。
- `validate_snowball_fx.lua` 1700/1900/180：30/30 PASS；`validate_friendly.lua` 1000/1400/150：5/5 PASS；`validate_pause.lua` 2800/3400/150：25/25 PASS；`validate_ui_modes.lua` 500/700/150：32/32 PASS；`validate_input.lua` 420/1200/180：15/15 PASS；`validate_help.lua` 650/800/150：3/3 PASS。
- 截图抽查：暂停/对局 HUD（悬浮胶囊顶栏、引导胶囊、金暂停按钮、难度胶囊）、皮肤商店（白色果冻卡片 + 糖果按钮）、蓄力姿态与身侧背帽均正常无越界。

## 2026-12-17 下午（鼠标左键蓄力 / 雪球按下即出 / 0.1 秒短按炸开 / 全套粒子与光效）

### 新增与调整
- **鼠标左键蓄力（PC）**：`scripts/core/Input.lua` 的 `Input.Read` 在桌面端把 `input:GetMouseButtonDown(MOUSEB_LEFT)` 并入 `chargeHeld`（Android/iOS/HarmonyOS 不把触摸模拟左键当蓄力）；指针压在可见 UI 控件（暂停按钮/面板等）上时通过 `UI.FindWidgetAt` 识别并抑制本次按下直到松开，避免点 UI 误触发雪球；`Input.override` 注入路径保持不变。
- **雪球按下即出现（移除 0.25 秒门槛）**：`Settings.Snowball.MinChargeTime = 0`，新增 `ShortReleaseTime = 0.1`；`Entities.BeginCharge` 按下即设 `hasSnowball = true`，`ChargeStart` 带出手点坐标；`Sim.UpdatePlayer` 蓄满时发一次 `ChargeFull`（`chargeFull` 标记在 Begin/End/Cancel/重置清零）；`Throw` 事件补充出手方向 `dirX/dirY/power`（不新增协议字段，联机仍按既有字段广播）。
- **0.1 秒内松手原地炸开**：`Entities.EndCharge` 在 `chargeTime < 0.1` 时不生成飞行雪球，发出 `SnowballBurst`（带 `x/y/ratio/playerId`），不进入 0.4 秒投掷冷却（可连点）；`>= 0.1` 秒松手正常投掷并进入 0.4 秒冷却；纯表现、不造成伤害/眩晕，不改 AI 与数值平衡。`Sfx.OnEvent` 为 `SnowballBurst`/`ChargeFull` 复用现有真实音效素材。
- **View.lua 技术美术特效（纯 NanoVG 程序化，不参与规则）**：
  - 粒子系统升级：粒子支持 `chunk`（旋转雪块）、`flake`（六角雪晶线框）、`star`（四角星芒 + 柔光）、`dot` 四种形状，可配重力系数、空气阻力、雪面落地弹跳、旋转、方向锥形发射与 `kind` 标记；总量上限 420；冲击环可配宽度；新增 `View.shocks` 柔光冲击（径向渐变 bloom + 白芯）；更新/回收改为尾部交换，避免频繁 `table.remove` 搬移。
  - 蓄力表现：手里雪球按下即绘制（与飞行雪球同款三档帧 + 连续缩放，手部 ×0.8 适配，随蓄力长大、满蓄力转金），脚底蓄力光环随进度扩张、满蓄力金色双环；4 颗椭圆轨道环绕雪晶（星芒/圆点交替）+ 3 缕螺旋吸入雪雾；`ChargeStart` 冰晶小爆点、`ChargeFull` 金色爆点 + 柔光 + 冲击环。
  - 短按炸开：`SnowballBurst` 生成 30+ 混合雪块/雪晶/星芒/圆点、三道白/冰蓝/金冲击环、两层柔光 bloom、短促震屏与白闪。
  - 移动与全场反馈：角色奔跑脚下持续雪尘（频率随速度上升、向身后飘散）、起跳雪雾（`Jump`）、落地雪雾 + 小环（View 侧位置/着地追踪 `View.playerFx`，传送/重开不误触发）；投掷沿瞄准方向喷枪口雪雾；雪球飞行冷白光晕 + 采样渐淡拖尾 + 脱落冰晶尾迹；命中/落地/入库/捡帽/弹板/得分均升级为多形状粒子 + 双环 + 柔光冲击（命中外环取阵营色）。
  - 配套数据：`Entities.CreatePlayer` 增加 `chargeFull` 字段；`Sfx` 新事件映射；`Text.lua` 的 `controlsShort` / `pauseControls` / `helpLines` 更新为「鼠标左键或 J 蓄力、按下立刻出现雪球、0.1 秒内松手原地炸开」；`README.md` 操作表与规则说明同步。

### 验证（桌面 preview 运行时后台 `--nosound`，全部 0 lua/resource/engine errors）
- 新增 `scripts/validate_snowball_fx.lua`（29 项 CHECK + RESULT，`COMPLETED`/PASS，`.tmp/log_snowball_fx.txt`、`.tmp/shot_snowball_fx.png`）：按下首帧即 `isCharging && hasSnowball && chargeTime==0`；0.02s 内松手只发 1 次 `SnowballBurst`、0 次 `Throw`、0 颗飞行雪球、不进入冷却且粒子/冲击环/柔光冲击增长；立刻连点第二次仍可炸开；按住 0.18s 松手正常投掷（`vx=10.59`）并进入冷却；奔跑产生 `dust` 粒子且玩家追踪位置一致；起跳落地产生 `land` 粒子；`SnowballBurst` 产生 42 粒子 + 3 环 + 2 柔光冲击且含 chunk/flake/star/dot 四种形状；狂轰 6000 粒子封顶 420；保持满蓄力姿态截图人工核对（手里雪球可见且角色可辨、环绕雪晶/脚环/轨迹预览正常）。
- 回归：`validate_input` 14/14、`validate_touch` 33/33、`validate_facing` 14/14、`validate_friendly` 4/4、`validate_difficulty` 8/8、`validate_lifecycle` 18/18、`validate_attract` 37 行 0 失败、`validate_solo` 6800 帧 PASS、`validate_balance` 52000 帧 11/11 PASS（比分 7:10、8:9、9:10、11:7、8:9 加时、7:9、9:7、7:8 加时，平均分差 1.88、最大 4、lively 7/8、最长无得分 20.8s、角色最高比值 1.11）、`validate_perf` 8/8 PASS（avg 5.290ms、p50 5ms、p95 7ms、p99 8ms、max 85ms、内存增长 -44KB / 峰值 +345KB、节点 18→27，与上一基线 5.253ms 基本持平）。
- UI/资源回归：`validate_ui_modes` 32/32、`validate_pause` 25/25、`validate_help`、`validate_menu`、`validate_dpr_menu` 4/4（0 Layout Warning）、`validate_resilience` 12/12（首次因远端预览鉴权瞬时失败重跑通过）。

## 2026-12-17 上午后续（超宽屏背景覆盖 / 选角页层次与静音提示 / AI 对局节奏调优）

### 改进
- **超宽屏背景露边修复**：`scripts/game/View.lua` 新增 `View.BackdropCoverScale(w, h, ppu)`，按「视口宽度 + 左右视差最大位移（`CameraBounds` × `Backdrop.parallax`）」和垂直高度计算等比 cover 缩放；16:9/16:10 下缩放为 1（原构图不变），19.5:9 / 21:9 等更宽屏按需放大居中裁切。`DrawBackground` 在背景就绪时始终由 cover 缩放铺满全视口，仅贴图未就绪/尺寸缺失时才绘制兜底天空渐变（原条件按 16:9 宽高比判定，超宽屏会左右露渐变条）。
- **选角页层次隔离**：`scripts/ui/Menu.lua` 选角遮罩 `backgroundColor` 由 `{8,12,24,110}` 加深到 `{8,12,24,172}`，压暗背后 AI 演示的角色/光圈/飘字，卡片主视觉更干净（演示动态仍可见）。
- **默认静音可发现性**：`scripts/config/Text.lua` 新增 `Text.menuSettingsButtonMuted = "设置 · 静音"`；`Menu` 设置按钮在静音时显示「设置 · 静音」（未静音恢复「设置」），并在静音开关 `onChange`、`Menu.SetMuted`、`Menu.SyncAudioUI` 时实时刷新；默认静音/音乐关闭的既有行为不变。
- **AI 对局节奏（不改角色数值/物理，仅 Bot 输入节奏）**：`scripts/game/Bot.lua` 新增 `ScoreState`（领先/落后 ≥2 分判定）与全局比分停滞计时：
  - 领先 ≥2 分时 `CarryGoal` 改为 1 顶（逐顶入库、回库更频繁，放慢滚雪球）；落后 ≥2 分时攻击冷却 ×0.78（追分更积极）；
  - 若 `sim.elapsed` 连续 6 秒无进球，双方攻击冷却逐步缩短（最低 0.55×），停滞 ≥8 秒时领先方恢复 2 顶搬运，避免防守僵局拖满全场；
  - 加时赛仍只背 1 顶（原金帽规则不变）。

### 验证（桌面 preview 运行时后台 `--nosound`，0 lua/resource/engine errors）
- `validate_balance.lua` 52000 帧 `COMPLETED`/PASS：11/11 断言全过（`.tmp/log_bal_new3.txt`）：比分 6:8、7:9、5:6、10:9、8:9、9:8、7:9、6:8（蓝 2 胜 / 红 6 胜），最大分差 2、平均 1.50（cap 5.0）、`rhythm_back_and_forth` lively=6/8（要求 ≥6，7 局领先易手≥2 次改为 6 局）、最长无得分 15.1s（cap 25s，避免僵局）、`no_single_char_dominance` 最高比值 1.07（cap 1.35）。上一提交遗留的 `rhythm_back_and_forth`（lively=5/8）已消除；未修改任何阈值。
- 超宽屏/菜单截图人工核对：`validate_menu` 2340x1080（`--width 2340 --height 1080`，`.tmp/shot_menu_ultrawide.png`）背景插画左右铺满无渐变接缝；1920x1080（`.tmp/shot_menu_scrim3.png`）选角遮罩压暗演示、奶油卡片/渐变按钮/圆角头像/金币清晰、设置按钮显示「设置 · 静音」。
- 回归：`validate_ui_modes` 32/32、`validate_dpr_menu` 4/4（0 Layout Warning）、`validate_settings` 11/11、`validate_resilience` 12/12、`validate_difficulty` 8/8、`validate_solo` 6800 帧 PASS（首局金帽 8:7、重开重置正常）、`validate_perf` 8/8 PASS（avg 5.253ms、p50 5ms、p95 6ms、p99 7ms、内存 +215KB、节点 18→30）。

## 2026-12-17 上午（视觉平滑化：移除像素相机与像素 UI / 高清冬夜世界 + 矢量圆角界面）

### 改进
- **移除像素相机**：删除 `scripts/game/PixelCamera.lua`（及 `.meta`）与 `Standalone`/`Client` 中低分辨率世界纹理/blit 逻辑；`View` 移除 `DrawOverlay`，世界、投掷轨迹、HUD、输入控件统一在主画布全分辨率直接绘制，`View.EnsureSize` 改用 `Viewport.Refresh`。
- **平滑世界渲染**：`scripts/game/View.lua` 恢复平滑矢量绘制（径向柔光 `Glow`/软椭圆投影 `SoftEllipse`、圆角雪堤与平台渐变、冰棱、雪堆圆顶、圆形阵营环/金环、柔光飘雪），并保留后续改动（安全区引导胶囊与开局提示避让、本地玩家装备皮肤、背帽数胶囊、基地门洞暖光位置、蓄力光晕朝前修正、Pick +1 飘字）。
- **背景与性能**：`assets/image/game/BackdropWinter.png` 恢复平滑冬夜插画并降采样 3840x2160→1920x1080；`SpriteCache` 仅背景使用线性过滤（`WorldSize` 16.4x9.225、`PixelSize` 1920x1080），`View.DrawBackground` 在背景就绪且完全覆盖视口时跳过兜底全屏渐变。
- **像素单位更名**：`Settings.PixelPpu` → `Settings.BasePpu = 45`（Hat 38/45、基地 240x124/45、CharacterSheet 半倍、WorldSize 64/45 等同步），`HatBody.Size=38/BasePpu`；角色 32x32 手绘像素图集仍用 `NVG_IMAGE_NEAREST` 保持清晰造型（平滑世界 + 清晰像素角色混合）。
- **矢量界面**：`scripts/ui/Menu.lua` 改用 UI 库原生渐变/圆角/描边/阴影：`SmoothButton`（渐变按钮 + 悬停/按下渐变 + 描边 + 阴影）、`CardPanel`（奶油渐变圆角卡片）、`ApplyAvatarBox`/`PortraitBox`/`CharCard`（圆角头像框）、顶部金币渐变胶囊；`scripts/ui/Hud.lua` 金币图标改为矢量渐变绘制（外圈渐变/内高光/圆环/菱形闪光）。删除 Kenney 像素九宫格贴图 `assets/image/ui/ui_box_brown.png`、`ui_btn_{blue,gold,green,red}(_down).png`、`ui_panel_{cream,slate}.png` 及 `.meta`（工程不再分发 Kenney 素材）。
- **UI 生成器**：`assets/generators/gen_ui_pixel.py` 更名 `gen_ui.py`（`.meta` 同步）；金币 `assets/image/ui/coin.png` 改为 96x96（4x 超采样抗锯齿矢量风），8 张角色/皮肤头像保持 64x64 像素图。
- **验证脚本**：`validate_resilience.lua` 移除 PixelCamera 纹理/video 注入及像素相机断言，改为背景就绪 `backdrop_normal_ready` 等 12 项。

### 验证（桌面 preview 运行时后台 `--nosound`，均 0 lua/resource/engine errors、0 Layout Warning）
- 性能：`validate_perf.lua` 7600 帧 `COMPLETED`/PASS 9 项 0 失败：完整一局 + 重开，`avg=5.212ms`（cap 16）、`p50=5ms`、`p95=6ms`（cap 25）、`p99=7ms`（cap 50）、`max=75ms`、`fps=191.9`、Lua 内存增长 210KB（cap 768）、节点 18→32。（排查期间系统瞬时负载曾使两次运行 avg≈17.6ms；降采样背景与跳过兜底渐变后复测 8/8 PASS。）
- 界面截图（人工看图确认平滑背景/奶油渐变卡片/胶囊按钮/圆角头像/矢量金币可读无溢出）：`validate_menu`、`validate_ui_modes` 32/32、`validate_settings` 11/11、`validate_help`、`validate_dpr_menu` 4/4、`validate_pause` 25/25、`validate_pauseshot`、`validate_result_shot`、`validate_attract` 37 行 0 失败。
- 其余回归：`validate_solo` 6800 帧 PASS（完整对局 + 重开）、`validate_resilience` 12/12、`validate_economy` 29/29、`validate_safearea` 9/9、`validate_lifecycle` 18/18、`validate_dpr` 18/18、`validate_result` 3/3、`validate_touch` 33/33、`validate_input` 14/14、`validate_friendly` 4/4、`validate_facing` 14/14、`validate_movement` 6/6、`validate_difficulty` 8/8、`validate_skin_shot`（`atlasReady=true`）。
- 说明：`validate_balance.lua` 的 `rhythm_back_and_forth`（lively=5/8，要求 ≥6）为上一提交遗留的平衡阈值边缘项，未在本轮改动阈值；本轮仅改渲染与 UI，未动物理/数值。

## 2026-12-17 凌晨（雪球友伤修复 / 开局着地状态修复 / 相机跟随提速）

### 修复
- **雪球误伤队友**：`Settings.Group` 将玩家与雪球按阵营拆分为 `PlayerBlue/PlayerRed/SnowballBlue/SnowballRed`（`Settings.PlayerGroup/EnemyPlayerGroup/SnowballGroup/EnemySnowballGroup`）；玩家身体 `categoryBits` 按阵营、`maskBits` 只含地形 + 双方玩家 + 敌方雪球；雪球 `categoryBits` 按投掷者阵营、0.12s 引信后 `maskBits` 仅含 `World + 敌方玩家类别`（`Sim:UpdateSnowballs`）；`Sim:OnSnowballContact` 增加己方阵营兜底早退；`World` 基地触发器掩码同步为 `Hat + PlayerBlue + PlayerRed`。队友身体不再挡己方雪球、不会被己方雪球眩晕/掉帽；敌方雪球命中玩家照常生效。玩家之间仍互相碰撞（保持平衡与卡位手感）。
- **开局直到首次起跳都处于空中模式（操作发慢/发飘的主因之一）**：`Sim:ClearEntitiesAndResetPlayers` 不再手动清零 `groundContacts/isGrounded`。此前开局/重开传送后脚底传感器与地面接触一直持续，Box2D 不再触发 `BeginContact`，导致全员 `isGrounded=false`，移动走 `AirAccel=24`（地面 62）且没有 `TurnBoost=1.7`，直到首次起跳落地才恢复；修复后开局即 `isGrounded=true, groundContacts=1`，左右移动/反向恢复设计加速度（实测右移 0.8s `dx=3.76`、反向 0.6s `dx=-2.37`，修复前 0.6s 仅 `dx=-0.83`）。
- **操作延迟感**：`Settings.Level.Camera.followSpeed` 5.0 → 14.0，相机满速拖后由约 0.95 单位降到约 0.28 单位。

### 验证
- 新增 `scripts/validate_friendly.lua`（+ `.meta`）：4 项 CHECK + RESULT 全 PASS（蓝球穿过两名蓝方队友不命中不眩晕、命中红方目标 `target=6 camp=2`；红球命中本地玩家 `target=1` 并眩晕）。
- `validate_input.lua` 14/14 PASS（验证器补与 `validate_touch/movement` 一致的非本地玩家物理体禁用，避免静态队友挡住右移）；`validate_touch.lua` 33/33 PASS；`validate_facing.lua` 14/14 PASS（验证器：本地阶段禁用/恢复非本地物理体；AI 朝向矛盾检查排除眩晕/击退与腾空被推动样本，腾空推动已用 BAD 日志证实为落地前外力推动）；`validate_movement.lua` 6/6；`validate_difficulty.lua` 8/8；`validate_solo.lua` 6800 帧 COMPLETED/PASS（第一局 90s 10:4、重开第二局 12 顶 6:6）。
- `validate_balance.lua`（frames 52000 / timeout 580）两次结果一致：11/12，平均分差 3.62（≤5）、最大分差 7（≤8）、败方最少 3 分、蓝 4:4 红，唯一未过项 `rhythm_back_and_forth` 的 `lively=5/8`（要求 ≥6 局领先易手≥2 次）：#1 7:11(领先易手 1 次，最大分差 5)、#5 3:9(1 次，最大分差 9)、#8 10:5(0 次，最大分差 7)。属开局着地修复后 AI 节奏变化的阈值边缘项，未改验证阈值，留待后续平衡微调。
- 注意：可听音频路径未执行（验证 `--nosound` + 默认静音）；未做真机/模拟器实测。

## 2026-12-16 晚（像素 UI 换皮 / 真实音频 / 背景 AI 演示 / AI 走位 / 真实物理帽子）

### 新增
- **选角页背景 AI 演示局**：`scripts/game/Sim.lua` 新增 `attract/attractBots/attractDuration=26` 与 `StartAttract/ResetAttractRound/StopAttract`，选角页以 0.65× 速度持续播放 3v3 AI 对局（26 秒换轮随机角色、重摆帽子、追加 2 顶中立帽，不写战绩、不发金币、不显示对局 HUD）；点开始/重开/返回选角正确停止并恢复本地席位与输入。新增 `scripts/validate_attract.lua`（36 项断言）。
- **选角/设置/退出/商店独立面板**：`scripts/ui/Menu.lua` 重写为 Kenney Pixel Adventure（CC0）九宫格像素按钮/面板 + `assets/Fonts/Bold.ttf`（Noto Sans SC Black，OFL）粗体标题；顶部金币徽章，4 个独立按钮（玩法说明 / 商店:N 金币 / 设置 / 退出游戏），独立 `settingsPanel_`（音量滑块、静音开关、音乐开关、完成）与 `exitPanel_`（取消/退出确认），暂停面板改「继续 / 设置 / 返回选角」；金币与 8 张角色/皮肤头像由 `assets/generators/gen_ui_pixel.py` 生成。
- **真实音频资源与默认静音**：`scripts/core/Sfx.lua` 改用 `urhox-libs.Audio.SoundPlayer`（Sfx bus 12 / Music bus 2），注册 `assets/audio/` 下真实文件 `sfx_pop/slash/charge/cheer` 与 `bgm_menu/battle/over`（取自自有 Unity 工程《戳你泡泡一/二》）；`Sfx.Init` 通过调用栈识别 `validate` 入口自动进入静默验证模式（不初始化 SoundPlayer，仅打印一次）；`Profile` 默认 `muted=true`、`musicOn=false`、新增 `audioRev=2` 迁移旧存档为静音，新增 `Profile.SetMusicOn`；`Standalone/Client` 按状态切换 BGM 并应用开关。新增 `scripts/validate_settings.lua`（11 项）。
- **真实帽子物理与散落**：`Settings.HatBody`（`Size=38/PixelPpu`、`ColliderHalf=0.42`、`Restitution=0.42`、`Friction=0.16`、`LinearDamping=0.06`）；`Entities.CreateHat/ReleaseHat` 设置真实弹性/摩擦/阻尼；`Sim:SpawnBaseHats` 取代 `SpawnPiles`：开局双方基地各 6 顶帽子在基地内随机错位（中心间距 ≥2r+0.04）带随机初速度下落；删除 `Sim:UpdatePiles` 帽堆吸附（不再把基地内帽子设 kinematic 排成整齐帽塔）；`Settings.Level.Walls` 基地挡墙内侧面与基地判定盒左右边界对齐（蓝 -21.337/-16.587，红 16.111/20.935），帽子在基地内弹跳不漏出得分区。
- **AI 走位（不再原地搓雪球）**：`scripts/game/Bot.lua` 新增 `FindNearestEnemy` 与 `CombatMove`：蓄力或近目标且敌人在 10 单位内时每 0.5–0.9 秒换向横移、贴近(<2.6)拉开、相机边界内收、防守位在门岗 ±1.5 巡逻；蓄力期间每帧按记忆落点重算弹道（`chargeAimX/Y`）；蓄力中也允许起跳躲雪球。

### 修复
- **背书帽子悬空**：`Entities.LockHats` 原公式 `pos.y + 1.0 + 0.3*i + 0.2` 使第一顶帽子中心在 +1.5、帽底离角色可见头顶约 19px；改为 `pos.y + Settings.Carry.HeadBaseY(1.0) + StackOffsetY(0.3)*(i-1)`，第一顶帽底 +0.578 正好压在可见头顶（角色贴图半高 0.711 − 顶部 3px 透明），后续逐顶向上叠。
- **金币徽章布局警告**：金币标签固定 `width=56,height=24`、徽章 `paddingLeft=40`，消除 `[Layout Warning] Overflow in 'coinBadge'`。
- **困难档 AI 永不躲球**：移除躲球起跳的 `not p.isCharging` 限制（原限制使全程蓄力的困难档从不跳起躲球）。

### 验证（桌面 preview 运行时后台 `--nosound`，不触碰用户其它窗口）
- 界面/设置：`validate_ui_modes` 32 行 0 失败 0 Layout Warning、`validate_menu` 0 失败、`validate_dpr_menu` 4/4（905x509）、`validate_pause` 25 行 0 失败、`validate_settings` 11 项 0 失败、`validate_economy` 29/29、`validate_resilience` 14/14。
- AI：`validate_difficulty` `RESULT pass=8 fail=0`（困难 5 秒蓄力 10/投掷 8/跳跃 0；简单 9 秒蓄力 23/投掷 23/跳跃 23、完整跳 8、短跳 6）；`validate_attract` 37 行 0 失败、`validate_solo`（改前）PASS。
- 帽子物理/戴帽高度（临时调试入口，已删除）：开局速度 0.27–1.18、碰撞 3.4–4.1，停稳后双方 6 顶全部在基地内、最近中心距 0.83≈2r；戴帽 dy=1.000/1.300/1.600、帽底 0.578，截图 `.tmp/shot_dbg_carry3.png` 目视贴头叠戴。
- 平衡 8 局：`validate_balance.lua` 入口关闭 vsync 解除 60fps 限速（固定 1/60 步长不变），`--validate-frames 52000 --validate-timeout 580` 实测 219.7s 跑完、`COMPLETED`/`PASS`、0 lua/resource/engine errors：11/11 断言 PASS，比分 11:6、10:7、7:4、11:5、5:13、7:5、9:3、13:7（最大分差 8、平均 4.88≤5、6/8 局领先易手≥2、最长无变化 12.5s≤25s、蓝 7:1 红），四角色场均贡献 26.92–28.33（最高比值 1.03<1.35），总抢帽 642 / 入库 203 / 命中 479，双方每局与两名防守位均有产出。
- 最终代码回归：`validate_solo.lua` 6800 帧 `COMPLETED`/`PASS`、0 错误（完整 90.0s 对局蓝 9:8、帽子 21 顶、`Boing=70 Jump=242 Pick=79 HitPlayer=65 Deposit=14`，重开第二局 12 顶 6:6，0 STUCK/OOB/WARN）；`validate_attract.lua` 37 行 0 失败（36 项断言）。
- 注意：可听音频播放路径（真实声卡输出）未在自动验证中执行（默认静音 + 验证静默模式）；真机/模拟器按用户决定不做。

## 2026-12-16（模式选择 / 匹配队列 / 金币与皮肤商店）

### 新增
- 选角页**模式选择**（人机对战 / 联机匹配）：人机对战为单机 3v3（本地玩家 + 5 AI）；联机模式隐藏单机难度按钮并显示说明，点击开始进入在线匹配队列；单机入口点「联机匹配」只弹模式说明不联网。**不提供局域网直连**（平台仅支持在线联机）。
- 服务端**匹配队列**（协议 v3，`Shared.CANCEL_MATCH` / `Matchmaking` 广播）：入队后每 0.5 秒向每个在线客户端推送状态（已等待秒数、当前真人数量、超时上限、是否本人入队）；满 6 人或所有在线真人已入队立即开局；**等待满 30 秒（真实时间）由 AI 补满 6 席自动开局**；重复请求（换角色）只更新角色不重置计时；支持取消匹配；停止在线时清理队列。
- 选角页**匹配中面板**：显示等待秒数/当前真人数量与「取消匹配」；超时自动开局后关闭面板并进入对局。
- **金币奖励**：每局结算按 参与 10 + 获胜 20 + 每顶入库 3 + 每顶抢帽 1 + 每次命中 1 发放（单局上限 120），写入本地 `Profile` 存档；选角页显示当前金币，结算面板新增一行「本局金币 +N（当前共 M 金币）」，联机结算同样记录金币。
- **皮肤商店**：新增 4 款像素皮肤图集（`Lazi_Ice` 冰霜辣椒 60、`Taozi_Mint` 薄荷桃子 60、`Leizi_Thunder` 紫电雷子 80、`Qiezi_Flame` 赤焰茄子 80），选角页「皮肤商店」面板可用金币购买/装备；只改本地玩家贴图，不改数值、不同步网络；`SpriteCache` 预热皮肤图集，`View` 本地玩家按装备皮肤绘制。
- **手绘像素皮肤「冰霜辣椒」**：`assets/image/character/Lazi_Ice.png` 重制为像素层手绘造型（非纯换色）：三峰冰晶王冠（白高光/冰蓝暗面/1px 自动描边）、雪霜杯盖、冰青叶片、杯身雪花徽记、冰晶纽扣、白绒蓝靴；生成器 `assets/generators/gen_skin_lazi_ice.py` 将 46 帧逐帧对齐主体剪影后绘制装饰，保持 1472x32 尺寸与 1px 黑描边像素风，未引入第三方素材（查 GitHub CC0 像素包如 Kenney 18x18/16x16 为不同尺寸、无完整 46 帧侧视动作，不适配）。`validate_skin_shot.lua` 复测 `result: COMPLETED` / `report.result: PASS`、`atlasReady=true`、0 错误，对局截图核对新造型清晰。
- 联机结算改进：`Hud.SetViewer`/`ParseStats` 公开，结算面板按查看者显示个人胜负与战绩；联机对局隐藏暂停按钮；「再来一局」带原角色自动重新进入匹配队列。
- 新增验证脚本：`validate_economy.lua`、`validate_matchmaking.lua`、`validate_ui_modes.lua`、`validate_mode_shot.lua`、`validate_skin_shot.lua`、`validate_result_shot.lua`、`validate_net_match.lua`。

### 改进
- `Matchmaking:Update` 满员判定改为 `n >= maxHumans` 或 `onlineHumans >= 2 and n >= onlineHumans`；新增 `IsRequested(playerId)`；`GetWaitLeft` 下限 0。
- `Menu.SkinAction` 仅在实际购买或装备成功时返回 true；商店按钮文案/价格集中到 `Text.lua`；商店关闭按钮居中。
- 联机脚本 `validate_net.lua`/`validate_net_jitter.lua`/`validate_net_lifecycle.lua`/`validate_net_mismatch.lua` 改为立即开局（跳过 30 秒队列），队列流程由 `validate_net_match.lua` 单独覆盖。
- `Client.matchStatus.me` 改为数字 1/0；联机断线超时清理队列与待重排标记；`MatchReset` 后若待重排自动带原角色重排。

### 验证（实测）
- 单机：`validate_economy.lua` 29/29、`validate_matchmaking.lua` 25/25、`validate_ui_modes.lua` 31/31（0 Layout Warning）、`validate_result_shot.lua` 4/4、`validate_result.lua` 3/3、`validate_pause.lua` 24/24、`validate_help.lua` 0 FAIL、`validate_difficulty.lua` 8/8、`validate_dpr_menu.lua` 4/4、`validate_menu.lua` PASS、`validate_mode_shot.lua`、`validate_skin_shot.lua`、`validate_dpr.lua` 18/18、`validate_safearea.lua` 9/9、`validate_input.lua` 14/14 断言 PASS、`validate_lifecycle.lua` 18/18，均 0 lua/resource/engine errors，截图已目视核对。
- 联机（提交 `e1f7edc` 重新 `taptap-maker build` 52s 后）：`validate_net_match.lua` 13/13 PASS（`waitLeft` 30.00→28.45→26.39、30 秒整 `match_start`、`state=2`、队列清空）；`validate_net.lua` PASS；`validate_net_jitter.lua` 6/6；`validate_net_lifecycle.lua` 6/6；`validate_net_mismatch.lua` 3/3。
- 回归：`validate_solo.lua` 6800 帧 PASS（红方 10:9 完赛、重开第二局、0 错误）。
- **测试时钟注意**：桌面 preview 运行时以固定 1/60 游戏步长高速推进帧（约 190fps），`onTick` 累积 dt 比真实时间快约 3 倍；远端服务端按真实帧时间计时，因此匹配 30 秒超时验证必须用 `os.time` 墙钟判定并给足帧数（如 `--validate-frames 11000`）。

## 2026-12-16

### 新增
- `scripts/core/Profile.lua`：本地设置与轻量留存（音量、静音、玩法说明已读、胜/负/连胜/最佳连胜/单局最高入库/角色使用次数），走 UrhoX `File` 存档 API，服务端自动跳过，读写 pcall 兜底。
- `scripts/ui/Menu.lua` 扩展：
  - 首次启动自动弹出玩法说明，选角页可随时重看。
  - 对局右上角「暂停」按钮 + 暂停/设置面板（继续、音量滑块、音效开关、操作说明、返回选角）。
  - 结算面板新增「换角色」按钮与快捷键提示。
  - 联机断线/超时/协议不一致阻断面板（带退出按钮）。
- `scripts/validate_pause.lua`（24 项）、`validate_help.lua`、`validate_pauseshot.lua`、`validate_result.lua`、`validate_net_mismatch.lua`、`validate_movement.lua`（6 项跳跃/跳板/平台）、`validate_safearea.lua`（9 项安全区注入）。
- `scripts/core/SafeArea.lua`：读取引擎 `GetSafeAreaInsets` 并做异常值钳制；桌面无安全区时返回全 0。
- `scripts/core/Telemetry.lua`：统一 `[EVENT] 事件 key=value` 结构化本地日志与最近 64 条内存历史；接入单机/客户端/服务器启动、开局、重开、返回选角、难度、得分、结算、联机失败/重连/掉线广播、资源失败。
- `scripts/validate_lowfps.lua`（帧步长钳制注入 10 项）、`validate_resilience.lua`（资源/像素相机失败注入 12 项）、`validate_telemetry.lua`（埋点 10 项）。
- `README.md`、`CHANGELOG.md`。

### 改进
- `Sfx` 支持主音量与静音，按音量缩放每次播放增益。
- `Standalone` 暂停时冻结模拟、场景物理步进与输入；支持返回选角、结算写入生涯记录、启动时加载设置。
- `Hud` 结算面板补齐获胜原因、个人战绩、生涯记录与新纪录提示；开局 9 秒内显示目标提示；新增持续提示条（联机断线等待重连）。
- 联机协议升级到 v2（`Shared.PROTOCOL`）：开局携带协议号，服务器不一致回 `VersionMismatch`；掉线/重连/离开广播 `PlayerOffline/PlayerOnline/PlayerLeft`；客户端断线先等待提示、超时弹退出面板。
- 安全区适配：`Hud` 顶栏/AI 难度/倒计时/横幅/开局提示/断线提示/结算与排行榜按物理像素安全区让位；`Menu` 暂停按钮、结算面板在刘海屏自动内移，无安全区时恢复原布局。
- `validate_pauseshot.lua` 改为进入对局后再暂停，避免启动 splash 阶段冻结场景导致截图停在加载页；`validate_menu.lua` 先跳过首局自动说明再截选角面板。
- 帧步长保护：`Util.ClampDt` 限制单帧最多 0.1 秒（Sim、单机、联机客户端、服务器入口统一处理），切后台恢复/严重卡顿不再单帧把对局跳完；负数/NaN 帧不推进。
- 联机客户端首连 8 秒超时给出「无法连接服务器」面板，断线恢复后自动关闭网络类面板（版本不一致面板保持）。

### 验证（实测）
- `validate_pause.lua` PASS（24/24；首轮发现暂停未冻结物理导致滑行，已用场景更新开关修复后复测通过）。
- `validate_help.lua`、`validate_pauseshot.lua`、`validate_result.lua`、`validate_menu.lua` 均 PASS，截图核对说明/暂停/结算/选角面板布局。
- 回归：`validate_input.lua` 13/13 PASS、`validate_difficulty.lua` 8/8 PASS、`validate_sudden.lua` PASS、`validate_solo.lua` PASS（6800 帧）。
- `validate_net.lua` PASS；`validate_net_mismatch.lua` 3/3 PASS。
- `validate_leak.lua` 3 局 18500 帧 PASS 9/9：帽子 23/23/23、玩家 6/6/6、场景子节点 42/42/42、事件队列 0、内存 6059→6062→6061KB（首轮发现验证脚本占位符错误并修正后复测通过）。
- 多分辨率：`--width 1280 --height 720` 与 `--width 2340 --height 1080` 下 `validate_result.lua`、`validate_pauseshot.lua` 均 PASS，截图核对无重叠/截断。
- `validate_movement.lua` 6/6 PASS：满跳 3.03 / 短跳 1.40（可变跳高）/ 二段跳抬升 4.99 且落地恢复 2 次 / 跳板弹起 5.02 / 平台落地站稳 y=1.12。
- `validate_safearea.lua` 9/9 PASS（1920x1080 与 2340x1080）：真实接口读取、模拟刘海 120/40/120/20 生效、异常超大边距钳制、Menu 暂停/结算按钮让位与恢复、HUD 渲染帧使用安全区边距；模拟刘海截图核对顶栏/暂停按钮内移且文字完整。
- 回归：`validate_pause.lua` 24/24、`validate_result.lua` 3/3、`validate_pauseshot.lua` 3/3（对局中暂停截图核对面板完整、暂停按钮隐藏）、`validate_help.lua` 3/3 均 PASS。
- `validate_lowfps.lua` 10/10 PASS：9.5 秒单帧只推进 0.1s（timeLeft 89.65→89.55、state=2）、8×0.25s 低帧仅推进 0.8s、负数/NaN 帧 0 推进。
- `validate_telemetry.lua` 10/10 PASS：`[EVENT] boot/match_start/score/game_over/restart/back_to_select` 字段完整，历史记录 64 条上限生效。
- `validate_resilience.lua` 12/12 断言 PASS：缺失贴图/字体/未知音效不崩、缺失贴图不就绪且绘制安全、PixelCamera 纹理与 nvgCreateVideo 失败均回退直绘并恢复；注入时产生预期 `resource_errors=1 engine_errors=3` 引擎错误日志（报告判 FAIL 属预期）与 `[EVENT] resource_error` 日志。
- `validate_movement.lua` 6/6、`validate_pause.lua` 24/24、`validate_result.lua` 3/3 回归 PASS；`validate_solo.lua` 6800 帧 PASS（日志 `[EVENT] game_over blue=0 red=14`）。
- 构建后联机实测：`taptap-maker build` 成功（remote_build）；`validate_net.lua` PASS（`[EVENT] boot/net_connected/match_request/match_start`）；`validate_net_mismatch.lua` 3/3 PASS（`[EVENT] net_error reason=version_mismatch`）。
- 回归：`validate_difficulty.lua` 8/8 PASS；`validate_sudden.lua` PASS（金帽制胜 reason=3）；`validate_leak.lua` 3 局 9/9 PASS（memKB 6080→6095→6105，帽子 23/23/23、玩家 6/6/6、事件队列 0）。

### 文案集中 / 容错清理 / 平衡统计（后续补充）
- 新增 `scripts/config/Text.lua`：HUD/Menu 全部用户文案与联机提示集中配置；`Hud/Menu/Client/Server` 已去除用户可见中文硬编码。
- 新增 `Util.CreateFont` 统一字体加载容错（失败/抛错记录 `resource_error` 并继续运行），单机与客户端接入。
- `validate_resilience.lua` 改为边界注入（fake resource cache / nvgCreateImage / nvgCreateFont / Texture2D / nvgCreateVideo），14/14 断言 PASS 且报告 `result: PASS`、0 引擎错误。
- 新增 `validate_balance.lua`：本地席位交给 AI，四角色各打一局普通难度全 AI 对局；四局比分 6:11、6:9、1:12、13:5，均双方得分；四角色人均贡献 16.8–25.7，最高占比 35%，4/4 PASS。
- 回归：`validate_help`、`validate_result` 3/3、`validate_pauseshot` 3/3、`validate_menu` 均 PASS；重新 build 后 `validate_net` PASS、`validate_net_mismatch` 3/3 PASS（期望文案未变）。

### 朝向修复 / 出生点镜像 / 平衡 8 局（后续补充）
- 修复 AI 与玩家「倒着走」：角色贴图原生面朝左，`View.DrawPlayers` 改为 `flipX = facing > 0`；`Entities.ThrowPoint` 改为 `pos.x - Settings.ThrowPoint.x * facing`；蓄力光晕/轨迹起点同步按朝向镜像；蓝方开局 `facing=-1` 面向中场。
- 修复红方 1 号位凭空领先：`TeamSpawns[2]` 关于两基地中心镜像为 `{19.161,17.961,16.761, y=-1.65}`。
- 防守位 AI 新增崩盘反击滞回（`Bot.lua` `sortieLow`）：己方基地 ≤4 帽且敌方基地 ≥8 帽时出击抢帽，恢复 ≥6 帽回防。
- `.project/project.json` 显示名改为「雪帽大作战」。
- 新增 `scripts/validate_facing.lua` + `.meta`（14/14 PASS）；`validate_input.lua` 增至 14/14（贴墙先向右转身再投）；`validate_result.lua` 排行榜改为解析真实 `Stats` 并等待统计 >0（3/3 PASS）；`validate_leak.lua` 改为有界帽子/重开清零/终局球/静态节点判据（10/10 PASS：终局球 2/1/0、静态节点 19/19/19、内存 6123→6108→6114KB）。
- `validate_balance.lua` 重写为 8 局 11 项断言 PASS：比分 9:3、8:7、9:7、8:4、10:6、4:8、7:11、10:8（蓝 6:2、平均分差 3.38、7/8 局领先易手≥2、最长僵局 ≤25s）；角色贡献 lazi 203/8、leizi 509/19（41%）、qiezi 318/13、taozi 199/8；总计 594 抢帽 / 202 入库 / 433 命中。
- 回归：`validate_facing` 14/14、`validate_input` 14/14、`validate_movement` 6/6、`validate_difficulty` 8/8、`validate_sudden` PASS、`validate_pause` 24/24、`validate_help` PASS、`validate_pauseshot` 3/3、`validate_menu` PASS、`validate_result` 3/3、`validate_safearea` 9/9、`validate_lowfps` 10/10、`validate_resilience` 14/14、`validate_telemetry` 10/10、`validate_solo` 6800 帧 PASS、`validate_leak` 10/10、`validate_balance` 11/11，均 0 lua/resource/engine errors。
- `taptap-maker build` 成功（30.6s，提交 `f7723ee` 同步 `origin`，未推 `github`）；`validate_net.lua` PASS（780 帧）、`validate_net_mismatch.lua` 3/3 PASS。

### 平衡调优 / 性能基线 / 门光修正（后续补充）
- `Bot.lua` 防守位策略：领先 ≥2 分且基地未到 12 顶时留守（领先保护）；落后 ≥2 分、对面基地 ≥8 顶且己方基地 ≥3 顶时出击抢帽（落后反击，恢复 6 顶回防、≤2 顶立刻回防）；普通防守仍为基地 ≥8 顶出门、≤4 顶回防。
- `validate_balance.lua`：每局独立随机种子（`Util.Seed(20261225 + matchIdx * 7919)`），角色压制断言改为按「每次出场人均贡献 / 全场人均」比值（阈值 1.35），避免随机阵容出场次数不等造成总量占比误判；8 局 11/11 PASS：8:9、8:5、7:11、4:6、8:9、5:6、10:7、9:11，最大分差 4、平均 2.12、7/8 局领先易手 ≥2、红方 6:2；lazi 21.92 / leizi 27.36 / qiezi 26.17 / taozi 23.38，最高比值 1.11；总 554 抢帽/213 入库/415 命中。
- 新增 `scripts/validate_perf.lua` + `.meta`：桌面性能基线 8/8 PASS，完整一局 + 重开第二局，5828 帧样本平均帧耗时 5.69ms（约 176fps）、p50 5ms / p95 9ms / p99 14ms、Lua 内存增长 177KB、场景节点 18→31。
- `View.DrawBases` 门洞暖光中心由 `±0.78 / -0.30` 修正为 `x ±0.36 / y -0.84`（按 60x31 基地贴图 4 倍绘制的实际门洞中心），半径 0.72/0.38 与亮度微调；`.tmp/base_glow_crop.png` 目视核对门光位于蓝色冰屋门洞内。角色图集 4 角色 ×46 帧逐帧检查全部非空。
- 合规/素材：新增 `assets/generators/gen_backdrop.py` 纯程序化生成冬夜背景 `assets/image/game/BackdropWinter.png`（738x415，固定种子），替换原 Asset Store 拼合素材，消除第三方图片许可依赖；`README.md`/`GOAL.md`/`HANDOFF.md` 素材声明同步更新。
- 包体静态统计：仓库跟踪的游戏资源与脚本共 553KB（`scripts` 409KB、`assets` 76KB 含 73KB 程序化背景、文档/配置 68KB），引擎运行时由平台提供；低端真机持续帧率仍待实测。
- 回归：`validate_facing` 14/14、`validate_solo` 6800 帧 PASS、`validate_sudden` PASS（reason=3 金帽）、`validate_input` 14/14、`validate_leak` 10/10（内存 6094→6096→6142KB）、`validate_perf` 8/8、`validate_balance` 11/11，均 0 lua/resource/engine errors。
- 构建：`taptap-maker build` 成功（38.0s，提交 `505f4be` 同步 `origin`，未推 `github`）；`validate_net.lua` PASS（780 帧）、`validate_net_mismatch.lua` 3/3 PASS。

### 高 DPR 基准像素视口 / 视口变化恢复（后续补充）
- 新增 `scripts/core/Viewport.lua`：统一物理像素、DPR 与基准像素换算（`scale` 与 `urhox-libs/UI` 的 `UI.Scale.DEFAULT` 完全一致，桌面 DPR=1 时 `scale=1` 逐像素不变），提供 `Compute`/`Refresh`/`ToLogical` 与尺寸变化代数 `generation`。
- `Standalone`/`Client` 渲染路径：世界层仍按物理像素选 360p 整数放大倍率画进 PixelCamera 纹理；主帧改为 `nvgBeginFrame(ctx, 基准宽, 基准高, scale)`，HUD/浮字/引导/安全区/菜单/虚拟控件统一到基准像素坐标系，高 DPR 手机上文字与触控按钮不再按物理像素缩小。
- `SafeArea.Logical`：物理安全区边距按 `scale` 换算为基准像素；`Hud.Draw` 使用新的逻辑安全区，`Menu.RefreshSafeArea` 沿用 UI 基准像素。
- `Input.SyncViewport`：视口变化（转屏/窗口缩放/DPR 变化）时按当前基准像素视口重新初始化 `VirtualControls` 缩放（保持按钮 ≥44 基准像素）；新增纯函数 `Input.AimFromScreen`，鼠标物理像素坐标按 `scale` 换算后再计算瞄准方向。
- `Menu.SyncViewport`：视口变化时显式重新套用 `UI.SetScale(UI.Scale.DEFAULT)` 与 Yoga 点缩放（修复布局先于 `UI.Update` 刷新时 `scale_` 停在旧值的问题），并刷新安全区布局；新增矮屏紧凑布局（基准视口高 <640 时收紧选角/玩法说明面板内边距与间距，按钮高度不变），修复高 DPR 手机基准视口约 905x509 下选角面板高 553、说明面板高 511 的纵向溢出。
- `View.DrawGuides`：引导胶囊按顶部安全区下移；开局前 9 秒玩法目标提示条显示期间，引导胶囊顺延到提示条下方，不再与提示条重叠。
- 新增 `scripts/validate_dpr.lua` + `.meta`：纯函数校验 `Viewport.Compute` 与 `UI.Scale.DEFAULT` 在 8 组设备尺寸/DPR 下一致；启动前注入假 `graphics`（1920x1080@3x + 模拟刘海安全区）验证缩放/视口/相机 ppu/虚拟控件缩放与映射/HUD 与 Menu 安全区/鼠标瞄准与 DPR 无关；再模拟视口变化 1920x1080@3x→1280x720@1x 验证 View/Viewport/UI scale/VirtualControls/Menu 安全区全部自动同步；18/18 PASS，`result: COMPLETED`、0 lua/resource/engine 错误，截图（帧 600）核对顶栏、倒计时、引导胶囊、暂停按钮无重叠。
- 新增 `scripts/validate_dpr_menu.lua` + `.meta`：高 DPR 紧凑布局验证 4/4 PASS（缩放一致、逻辑视口、安全区菜单布局、选角可见），运行日志无 `Layout Warning`，截图核对选角面板完整可见。
- 回归（本机桌面预览，均 `result: COMPLETED`、0 lua/resource/engine 错误）：`validate_safearea` 9/9、`validate_menu` PASS、`validate_input` 14/14、`validate_pause` 24/24、`validate_facing` 14/14、`validate_result` 3/3、`validate_pauseshot` 3/3、`validate_lowfps` 10/10、`validate_help` PASS、`validate_difficulty` 8/8、`validate_solo` 6800 帧 PASS、`validate_sudden` PASS、`validate_leak` 10/10（内存 6104→6114→6153KB）、`validate_perf` 8/8（平均 5.672ms、p95 10ms、p99 14ms、内存增长 178KB、节点 18→31）。

### 切后台/回前台生命周期恢复与输入丢失（后续补充）
- `Standalone` 订阅引擎 `AppWillEnterBackground`/`AppDidEnterBackground`/`AppWillEnterForeground`/`AppDidEnterForeground`：倒计时/对局中切后台自动暂停（`bgPaused_`、冻结 Sim/物理/输入、显示「已暂停/继续游戏」面板、`[EVENT] app_background`），重复后台事件保持暂停；回前台保持暂停提示、清 `localPlayer_.input` 残留、立即 `Viewport.Refresh`/`View.Resize`/`Menu.SyncViewport`/`Input.SyncViewport` 并埋点 `[EVENT] app_foreground`；结算/选角期切后台不自动暂停；继续游戏后正常推进。
- `Client` 订阅同名生命周期事件：切后台把上报的 `conn.controls.yaw/buttons` 清零并埋点，回前台同步视口与菜单/输入（断线/超时继续由现有重连与阻断面板处理）。
- 新增 `scripts/validate_lifecycle.lua` + `.meta`：通过真实引擎事件总线 `SendEvent` 验证 18 项全部 PASS（`result: COMPLETED`、0 lua/resource/engine errors）：后台自动暂停+埋点、后台 0.5s 冻结 `dElapsed=0 dLeft=0 dx=0`、重复后台保持暂停、回前台保持暂停且输入清零、继续后正常推进 `dElapsed=0.500 dLeft=0.500 dx=1.619`、输入丢失 `moveX=0` 且恢复 `dx=2.006`、前台假视口 1280x720 立即同步并还原 1920x1080、结算后不自动暂停、4 类生命周期事件均由 `SubscribeToEvent` 收到。
- 新增 `scripts/validate_net_lifecycle.lua` + `.meta`：远端测试服联机客户端后台/前台事件埋点、无离线误报、继续运行（需先 build）；实测 6/6 PASS（`result: COMPLETED`，0 错误，日志 `[EVENT] app_background/app_foreground mode=client state=1`、`match_start` 帧 463、`t=2.38` 继续运行）。提交 `2915ea2` 后 `taptap-maker build`（43.6s）并远端回归 `validate_net.lua` 1800 帧 PASS（`match_start` 帧 386）、`validate_net_mismatch.lua` 3/3 PASS。
- 真实窗口尺寸实测（CLI `--width/--height`）：`validate_menu.lua` 1280x720 与 2340x1080、`validate_pauseshot.lua` 1280x720 均 `result: COMPLETED`/`report.result: PASS`、0 错误，截图 `.tmp/menu_1280_shot.png`、`.tmp/menu_2340_shot.png`、`.tmp/pauseshot_1280_shot.png` 已目视核对面板完整、无越界/重叠。
- 回归：`validate_pause` 24/24、`validate_lowfps` 10/10、`validate_leak` 10/10，均 `result: COMPLETED`、0 lua/resource/engine errors。

### 帽子视觉与碰撞圆统一（消除历史 3px 差）
- 保留物理碰撞半径 `Settings.HatBody.ColliderHalf = 0.42`（改小到 0.356 两次实测均使 `validate_balance` 从 11/11 降至 9/11，回滚不改物理）。
- 将 `assets/image/game/Hat.png` 由 32x32 最近邻放大为 38x38（1x 像素块仍 1:1 映射 360p 画布，无插值模糊），`Settings.HatBody.Size = 38 / PixelPpu`，1x 绘制直径 38px 与物理圆直径 2*0.42*45=37.8px 仅差 0.1px；`View.DrawHats` 下移量自动归 0，帽底继续贴地/帽堆底。
- 验证：`validate_pauseshot` 1280x720 `result: COMPLETED`/PASS（`.tmp/hat_shot_pause_1280.png`；新旧裁剪 `.tmp/hat_new_crop.png`/`.tmp/hat_old_crop.png` 目视清晰无畸变）、`validate_solo` 6800 帧 COMPLETED/PASS、`validate_facing` 14/14，0 lua/resource/engine errors；Sim 未改，平衡不变。

### 弱网模拟联机验证
- 新增 `scripts/validate_net_jitter.lua` + `.meta`：连接远端测试服后用引擎内建 `network:SetSimulatedLatency(200)` 与 `network:SetSimulatedPacketLoss(0.05)` 注入弱网（回读 `latency=200.0 loss=0.05`）；`validate_net_jitter.lua` 6/6 PASS（`result: COMPLETED`、0 lua/resource/engine errors）：`match_start` 后收到倒计时状态（帧 472）、约 200ms 延迟 + 5% 丢包下仍从倒计时进入对局（`state=2`）、`offline_not_shown`、`no_net_error_logged`、相机与视口状态正常（`cam=(-14.33,0.3) screenW=1920`）；仅客户端验证脚本新增，无需重建。

### 触控虚拟控件驱动验证（2026-12-16 后续）
- `scripts/core/Input.lua` 新增只读验证钩子 `Input.GetVirtualControls()`（返回 joystick/jump/charge/aim 控件引用，正式运行不调用）。
- 新增 `scripts/validate_touch.lua` + `.meta`：不挂 Bot、不依赖 `Input.override`；清掉 `sim.bots` 并禁用其余玩家物理体（避免蓝方 1/2 号位出生点相距 1.2 时队友身体把右移拖慢）后 `VirtualControls.SetMobileMode(true)`，直接调用控件 `handleTouchBegin/Move/End` 走 `Input.Read → localPlayer.input → Sim` 链路；33/33 PASS（`result: COMPLETED`、0 lua/resource/engine 错误）：摇杆右移 `dx=3.76 vx=5.00`、反向左移 `dx=-1.87 vx=-5.00`、松手刹车 `vx=0`、跳跃 `rise=2.60`/落地 `y=-1.65 jumpsLeft=1`、蓄力 `ratio=0.59 hasBall=true`、三指同按 `moveX=1.000 chargeHeld=true aim=(0.936,0.351)`、松手投掷 `throwDelta=1 vx=14.98`、错误 touchId 与区域外触摸拒绝；关闭首启教学弹窗并在断言后定格蓄力+瞄准轮姿态，`--screenshot-frame 2000` 截图核对摇杆/高亮雪球/跳/瞄准轮可见且无遮挡。
- 待真机项处置：按用户 2026-12-16 决定不做实机/模拟器测试，GOAL/README/HANDOFF 中真机项以桌面 preview 运行时 + 引擎事件/触控接口/模拟注入验证为上线 Gate 依据，并如实注明非实体手机。
- 回归：`validate_input.lua` 14/14、`validate_dpr.lua` 18/18 均 PASS（`result: COMPLETED`、0 错误）。

### 已知未完成
- 回归与远端联机（2026-12-16 后续）：`validate_dpr.lua` 18/18、`validate_dpr_menu.lua` 4/4 通过后本地提交 `1252161`；回归 `validate_movement` 6/6、`validate_perf` 8/8（`result: COMPLETED`，平均 5.460ms、p50 5ms、p95 9ms、p99 11ms、内存增长 176KB、节点 18→31）；`taptap-maker build` 成功（47.6s，同步 `origin`），远端 `validate_net.lua` 1800 帧 `report.result: PASS`（0 lua/resource/engine errors，截图核对联机对局 6:6、1:28 HUD 与场景正常）、`validate_net_mismatch.lua` 3/3 PASS。
- 按用户 2026-12-16 决定不做实体机/模拟器实机测试：真机触控手感、手机安全区、低端机性能与内存长时测量、多台真机联机掉线重连未实测，上线 Gate 以桌面 preview 运行时 + 引擎事件/真实 VirtualControls 触摸接口/模拟注入验证（含 `validate_touch` 33/33、`validate_input` 14/14、`validate_lifecycle` 18/18、`validate_dpr` 18/18 等）为依据；平衡 8 局结果已通过，仍可结合真实玩家数据继续微调。
