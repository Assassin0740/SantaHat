# 雪帽大作战（SnowHatMaker）

TapTap 制造（UrhoX + Lua 5.4）版 3v3 抢帽对战小游戏：单机 3v3 人机对战（本地玩家 + 5 个 AI）与多人联机共用同一套权威 `Sim`，像素风渲染（约 640x360 低分辨率世界 + 最近邻放大，整数倍像素）。

## 玩法

- 去对面基地碰帽子即可背上，带回己方基地入库；**90 秒结束时基地帽子多的一方获胜**。
- 先把对手基地帽子**清空**直接获胜；平局进入**加时赛**，抢到**金帽**并入库的一方获胜。
- 背帽越多跑得越慢；被雪球砸中会眩晕、击退并掉帽（有短暂无敌时间）。

## 操作

| 动作 | 键鼠 | 触屏 |
|------|------|------|
| 移动 | WASD / 左下摇杆 | 左下虚拟摇杆 |
| 跳跃（茄子可二段跳） | 空格 / 跳跃按钮 | 「跳」按钮 |
| 蓄力投掷雪球 | 按住 J 蓄力，鼠标瞄准，松开投掷 | 按住「雪球」蓄力，右侧瞄准摇杆，松开投掷 |
| 暂停 / 继续 | P 或 Esc（或右上角「暂停」） | 右上角「暂停」后点「继续游戏」 |
| 快速再来一局 | 结算后按 R | 结算面板「再来一局」 |

## 角色

- **辣椒**：均衡稳健（标准移速/蓄力）。
- **雷子**：重炮（移速略慢，蓄力更快、雪球更沉）。
- **茄子**：游击（最快，可二段跳）。
- **桃子**：搬运（背帽减速减半，被砸只掉最顶一顶）。

## 已实现系统

- **选角 / 难度**：4 角色卡显示定位与特性；AI 三档难度（简单/普通/困难，默认普通），只影响 Bot 决策质量（反应、瞄准误差、攻击节奏、躲球率），不改玩家数值与物理；联机固定普通，不被单机难度影响。
- **首次引导 / 玩法说明**：首次启动自动弹出规则与操作说明；选角页「玩法说明」可随时重看。
- **暂停 / 设置**：暂停期间冻结模拟、物理与输入；面板内可调音效音量（0–100）、音效开关、查看操作说明、返回选角。
- **结算**：显示获胜方/获胜原因、双方比分、个人战绩、MVP 与全员榜单、本地队伍胜负结论；提供「再来一局」「换角色」。
- **轻量留存**：本地保存音量/静音/引导已读，以及胜、负、当前连胜、最佳连胜、单局最高入库、角色使用次数（不保存任何账号或个人信息，不上传）。
- **联机兜底**：开局携带协议版本（当前 v2），服务器不一致回 `VersionMismatch` 并弹出阻断提示；本地断线先提示等待重连，超时弹出退出面板；服务器对掉线/离开玩家转 AI 接管并广播房间提示。
- **平衡调优**：防守位 AI 带领先保护（领先 ≥2 分且基地未到 12 顶留守）与落后反击（落后 ≥2 分、敌方 ≥8 顶且己方 ≥3 顶出击抢帽，恢复 6 顶回防），8 局全 AI 平均分差 2.12、最大 4、7/8 局领先易手 ≥2、角色人均贡献比 0.89–1.11（`validate_balance.lua` 11/11 PASS）。
- **切后台 / 回前台恢复**：订阅引擎应用生命周期事件 `AppWillEnterBackground/AppDidEnterBackground/AppWillEnterForeground/AppDidEnterForeground`；单机对局中切后台/锁屏自动暂停并冻结模拟，回前台保持暂停面板「已暂停/继续游戏」并清残留输入、同步视口；结算/选角期不误暂停；联机客户端切后台清零上报输入、回前台同步视口，断线由重连/超时面板兜底。
- **高 DPR / 分辨率适配**：`core/Viewport.lua` 统一物理像素与基准像素换算，HUD/浮字/引导/安全区/菜单/虚拟控件共用与 `UI.Scale.DEFAULT` 相同的缩放（桌面 DPR=1 时逐像素不变，高 DPR 手机按 DPR+密度放大文字与按钮）；转屏/窗口尺寸/DPR 变化时自动重建虚拟控件尺寸、刷新菜单缩放与安全区边距；矮屏下选角/玩法说明面板自动收紧间距（按钮保持 44 基准像素触控高度）；开局引导胶囊让开玩法目标提示条与顶部安全区，不重叠。

## 本地验证

CLI 位置见 `HANDOFF.md`（本机在 `C:/Users/廖中钰/.workbuddy/binaries/node/versions/22.23.4-6/taptap-maker`，需加入 `PATH`）。`.project/settings.json` 保持 `multiplayer.enabled = true`，validate 必须带 `--network`。

```bash
# 通用模板
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" \
  --mode both --network --entry <脚本名>.lua \
  --screenshot-frame <帧> --validate-frames <帧数> --validate-timeout <秒> \
  --validate-spike-threshold 500 --json > .tmp/val_<名>.json
```

| 脚本 | 覆盖 |
|------|------|
| `validate_solo.lua` | 单机 6800 帧完整对局 + 重开第二局（截图） |
| `validate_input.lua` | 14 项真人输入链路（移动/转向/刹车/跳/落地/蓄力/投掷/不被 AI 接管），含贴墙先转身再投 |
| `validate_touch.lua` | 33 项触控虚拟控件驱动链路：摇杆移动/反向/松手刹车、跳跃/落地、雪球蓄力、瞄准轮、三指同按、松手投掷、错误 touchId/区域外拒绝（直接调用 VirtualControls 触摸接口，含截图） |
| `validate_facing.lua` | 朝向与倒走回归 14 项（facing、投掷点、蓄力/松手雪球方向、AI 连续采样） |
| `validate_difficulty.lua` | 8 项难度切换与 AI 跳跃 |
| `validate_sudden.lua` | 加时金帽生成/被抢/入库/制胜 |
| `validate_pause.lua` | 24 项：玩法说明、音量/静音回调、存档重读持久化、暂停冻结时间/物理/输入、恢复、返回选角清零、结算记录、重开 |
| `validate_help.lua` | 首局自动弹出玩法说明（截图） |
| `validate_pauseshot.lua` | 暂停/设置面板常驻（截图） |
| `validate_result.lua` | 结算面板、排行榜四项统计与生涯记录 3/3（截图） |
| `validate_menu.lua` | 首屏/选角界面（截图） |
| `validate_net.lua` | 测试服远端构建联机链路（需先 `taptap-maker build`） |
| `validate_net_mismatch.lua` | 联机协议不一致兜底（需先 `taptap-maker build`） |
| `validate_net_lifecycle.lua` | 联机客户端切后台/回前台生命周期事件与继续运行（需先 `taptap-maker build`） |
| `validate_net_jitter.lua` | 联机弱网模拟：引擎内建 200ms 延迟 + 5% 丢包下仍能开局、倒计时进入对局、无离线误报/相机异常（6 项，需先 `taptap-maker build`） |
| `validate_leak.lua` | 连续 3 局自然对局（18500 帧）帽子有界/重开清零/终局球/静态节点/内存稳定（10 项） |
| `validate_movement.lua` | 跳跃/可变跳高/二段跳/跳板/平台 6 项物理断言 |
| `validate_safearea.lua` | 安全区读取/异常钳制/Menu 按钮让位/HUD 实际应用（模拟刘海屏注入，9 项） |
| `validate_lowfps.lua` | 帧步长钳制：9.5 秒单帧/连续 0.25 秒低帧/负数与 NaN 帧（10 项） |
| `validate_lifecycle.lua` | 切后台/回前台真实引擎生命周期事件：自动暂停冻结、回前台保持暂停提示、继续恢复、输入丢失与恢复、前台视口同步、结算不误暂停（18 项，含截图） |
| `validate_resilience.lua` | 资源缺失与 PixelCamera 创建失败边界注入（14 项，无引擎错误日志，报告 PASS） |
| `validate_balance.lua` | 全 AI 四角色轮换 8 局（每局独立种子）统计：节奏/分差/领先易手/双方产出/按出场归一化角色压制 11 项 |
| `validate_perf.lua` | 桌面性能基线：一局 + 重开帧耗时 p50/p95/p99/均值、Lua 内存增长、场景节点 8 项 |
| `validate_telemetry.lua` | 统一 `[EVENT]` 埋点格式/历史上限/开局/得分/结算/重开/返回选角（10 项） |
| `validate_dpr.lua` | 高 DPR 缩放（模拟 DPR=3 + 刘海安全区）：基准像素换算与 UI 库一致、HUD/VirtualControls/Menu 同坐标系、鼠标瞄准与 DPR 无关；模拟视口变化 1920x1080@3x→1280x720@1x 后全部自动同步刷新（18 项，含截图） |
| `validate_dpr_menu.lua` | 高 DPR 手机基准视口（约 905x509）下选角/玩法说明紧凑布局无溢出（4 项，含截图；日志无 Layout Warning） |

构建：`taptap-maker build --target-dir "D:/Unity Project/SnowHatMaker" --json`（会自动提交并同步到 `origin`，不会推送 `github`）。

## 合规与素材说明

- **素材来源（无第三方素材）**：
  - 冬夜背景 `assets/image/game/BackdropWinter.png`（738x415 像素版）由工程内 `assets/generators/gen_backdrop.py` 纯程序化生成（固定随机种子，完全自绘夜空/云层/月亮/雪山/雪地，不依赖任何外部图片或付费/免费素材包），可随时复现，无外部许可与署名义务。
  - 角色/帽子/基地贴图与音效来自自有 Unity 原工程（`D:/Unity Project/My project (2)`）或工程内程序化/移植资源；音效由 `urhox-libs/Audio/SoundSynth` 运行时合成，无外部音频素材。
- **隐私说明**：游戏不收集、不上传个人信息，无账号与定位/通讯录等权限；仅在本机沙箱存档 `snowhat_profile.json` 保存设置与战绩，可由玩家清除应用数据一并删除。
- **健康游戏提示**：适度游戏益脑，沉迷游戏伤身；建议未成年人在监护人指导下合理安排游戏时间。
- **版本与更新记录**：版本 `1.0.0`，见 `CHANGELOG.md`（项目元数据 `.project/project.json`）。

## 已知限制（未做实体机实测）

- 按用户 2026-12-16 决定不做真机/模拟器实机测试；以下结论均基于桌面 preview 运行时（Windows）与模拟/接口注入，不冒称实体手机通过。未在真实手机与低端机上实测触控手感、刘海/胶囊安全区、高 DPR 缩放与长时帧率。
- 已覆盖验证：桌面预览 1920x1080、1280x720、2340x1080 暂停/结算/选角截图核对无重叠或截断；键鼠结构输入注入（`validate_input.lua` 14/14）；触控虚拟控件真实触摸接口驱动（`validate_touch.lua` 33/33：摇杆/跳/雪球蓄力/瞄准轮/三指同按/投掷/错误 touchId 与区域外拒绝，含截图）；模拟刘海安全区注入（`validate_safearea.lua` 9/9）；模拟高 DPR=3 下全界面基准像素换算、安全区换算、鼠标坐标与视口变化同步（`validate_dpr.lua` 18/18）；高 DPR 紧凑选角/说明面板（`validate_dpr_menu.lua` 4/4）；帧步长注入（`validate_lowfps.lua` 10/10）；真实引擎生命周期事件自动暂停/回前台恢复（`validate_lifecycle.lua` 18/18）。
- 资源缺失/PixelCamera 创建失败已用边界注入验证（`validate_resilience.lua` 14/14 断言 PASS，报告无引擎错误）；全 AI 8 局统计见 `validate_balance.lua`（11/11 PASS：平均分差 2.12、最大分差 4、7/8 局领先易手 ≥2、角色人均贡献比 0.89–1.11）。
- 桌面预览性能基线：`validate_perf.lua` 8/8 PASS（平均帧耗时 5.460ms、p50 5ms、p95 9ms、p99 11ms、Lua 内存增长 176KB、节点 18→31）；游戏包体静态占用 553KB（脚本 409KB、素材 76KB，引擎运行时由平台提供）；低端实体机持续帧率未测（按用户决定不做实机测试）。
- 关键事件埋点为本地结构化日志 `[EVENT]`（不联网上报），见 `scripts/core/Telemetry.lua`；全部界面/联机提示文案集中在 `scripts/config/Text.lua`。
- 多真人同时在线的掉线重连由远端测试服最小链路（1 真人 + 5 AI 补齐）、协议不一致与引擎弱网模拟（`validate_net_jitter.lua` 6/6）覆盖，未做多台实体机联调（按用户决定不做实机测试）。
- 远端构建与 `origin` 同步已验证；推送到 `github` 需确认后手动执行。
