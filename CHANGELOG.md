# 变更记录（CHANGELOG）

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
- `README.md`、`CHANGELOG.md`。

### 改进
- `Sfx` 支持主音量与静音，按音量缩放每次播放增益。
- `Standalone` 暂停时冻结模拟、场景物理步进与输入；支持返回选角、结算写入生涯记录、启动时加载设置。
- `Hud` 结算面板补齐获胜原因、个人战绩、生涯记录与新纪录提示；开局 9 秒内显示目标提示；新增持续提示条（联机断线等待重连）。
- 联机协议升级到 v2（`Shared.PROTOCOL`）：开局携带协议号，服务器不一致回 `VersionMismatch`；掉线/重连/离开广播 `PlayerOffline/PlayerOnline/PlayerLeft`；客户端断线先等待提示、超时弹退出面板。
- 安全区适配：`Hud` 顶栏/AI 难度/倒计时/横幅/开局提示/断线提示/结算与排行榜按物理像素安全区让位；`Menu` 暂停按钮、结算面板在刘海屏自动内移，无安全区时恢复原布局。
- `validate_pauseshot.lua` 改为进入对局后再暂停，避免启动 splash 阶段冻结场景导致截图停在加载页。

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

### 已知未完成
- 真机手机触控/安全区、低端机性能与内存长时测量、多台真机联机掉线重连实测尚未执行。
