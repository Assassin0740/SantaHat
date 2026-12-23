# HANDOFF — 隐私扫描合规（Spark/Maker）2026-12-23

> 接手用。目标：让 TapTap 制造《圣诞帽大作战》（app_id `1186940`，dev_id `348536`，Maker project `fce1ee39-f6ac-4344-9d68-05ab97c82f16`，入口 `scripts/main.lua`）的 Spark 包体通过隐私扫描（`state_analyzed` + 无 `limitations` + `report_key`），然后提交隐私审核（草稿「不处理个人信息」，snapshot `5d997b79ae6d220d77803119117285cbef642f4d7ea8125404d25b7e651320a5`）。
> 工作目录：`D:/Unity Project/SnowHatMaker`。当前分支 `main`，HEAD `be5149e`（真实实现已提交；工作台同步提交 `ad747c7` 即 Spark 11 构建所用 commit）。
>
> **完成状态（2026-12-23 续作）**：§2 三项真实实现已落地并 push；Spark 11 由 `ad747c7` 构建，隐私扫描 PASS（`state_analyzed`、`has_limitations=false`、`version_id 943050`、`report_key 47459e87a67a92b02f886f0f40a0db0bcf371b9199b5beb5b8ee953d71b6e2bf`）；隐私审核已提交并通过：`audit_id 42842`、`review_state: approved`、`effective_state: no_processing`（线上已生效「不处理个人信息」）。
>
> **发布与素材（2026-12-23 终版）**：`V-20261223-2`（revision `1561629`）已提审（`audit_id 1561629`，reviewing），定时上线 `scheduled_exact` = `1798084800`（2026-12-24 12:00 UTC+8），发布状态保持预约（Android/iOS `region_flag=3` 预约、Windows `1` 敬请期待）；预检 `blockers=[]`、`preaudit_status=passed`、无 warnings。素材统一为 24px 逻辑像素格（Lazi 与帽子同粒度，帽子由 `Hat.png` 38 格降采样到 24 格 + 自动 1px 描边），生成脚本 `.tmp/cat/store/assets/gen/compose_icon_final.py`（不入库）：
> - `icon` `https://img-tc.tapimg.com/market/images/7d35d1b82de080c700c4e8da2439073e.png`（1024×1024，78923）
> - `banner_4` 横版宣传图（最新搓雪球版，见下方「搓雪球对打横版封面」段）`https://img-tc.tapimg.com/market/images/c45482d44f2f8b8bee554a87280de755.png`（1920×1080，118940）
> - `square_promo_image` 1:1 宣传图 `https://img-tc.tapimg.com/market/images/896e3bcf9cacbd82f795d085094d48d5.png`（1440×1440，88094）
> - `cover_vertical` 竖版封面 `https://img-tc.tapimg.com/market/images/02ee419f344b60ff018318e59bc3dd37.png`（800×1200，59677）
>
> `assets/generators/gen_hats.py` 的 `GRID` 此前已重写为单像素黑描边（commit `85df233`）。`app save-changes` 必须在撤回审核后的 draft 窗口执行，且 `withdraw-review` 重试需换新的 `--idempotency-key`；`submit-review` 可直接带 `release_schedule.scheduled_exact` 一并提交定时档期。
>
> **好友房（2026-12-23 后续，随本版本提交）**：服务端权威实现（不引入平台大厅 API / 不触发隐私限制码）：`Shared.lua` 新增 6 个 C→S 事件，`Server.lua` 管房号/席位/AI/模式/关卡与开局，`Client.lua` 暴露 `friendRoom`/`friendRoomList`/`friendRoomError`，`Menu.lua` 提供「好友房」入口与房号/模式/AI/房间列表 UI；邀请靠「4 位房号 + 房间列表」，排除排位。离线双端实测 24/24 + UI 11/11 PASS；真实远端测试服 `validate_friend_room.lua` 8/8 PASS、0 错误（命令：`taptap-maker preview validate --validate-test validate_friend_room.lua --network --validate-frames 3000 --validate-timeout 90 --validate-spike-threshold 500 --nosound --json`）。新 Spark `map_version 16` 隐私扫描 PASS（`state_analyzed`、`has_limitations=false`、`version_id 945037`、`report_key d9a450d55bebece2cdd36b0e125fb5238ad503f7bebc6411b9ff262f15514f68`）。
>
> **审核驳回与修复（2026-12-23 晚）**：`V-20261223-2` 两次被驳回，原因均为横版封面图 `banner_4`（首次底部仅 12px 边距；第二次即使改为 80px 边距，背景 `BackdropPixel.png` 本身右侧木屋被雪埋/裁切，审核仍判「4 个角色主体及左右两侧雪屋被画布下边缘截断」）。**最终处理**：放弃自拼横版封面，恢复使用此前已过审的旧横版构图（完整冰屋/雪屋 + 饭团/蘑菇/桃子/茄子站在雪地 + 标题），重新上传后 `banner_4` = `https://img-tc.tapimg.com/market/images/5c3f1d27beafb6aa1a08c6d9304cf749.jpg`（1920×1080，JPEG，514085，`image_ave.rgb 0x152a49`）。预检 `blockers=[]`、`preaudit_status=passed` 后重新 `submit-review` 成功（`audit_id 1561629`，`reviewing`，`advisories=[]`），定时仍为 `scheduled_exact=1798084800`（2026-12-24 12:00 UTC+8）、保持预约，包内含好友房。图标 `icon` 与 1:1 `square_promo_image`、竖版 `cover_vertical` 保持新拼素材不变。
>
> **搓雪球对打横版封面（2026-12-23 22:00 前后最终重提）**：用户指出恢复的旧横版左右冰屋仍被角色遮挡，要求改「搓雪球对打」、撤回审核、Logo 放大至少两倍。已 `withdraw-review`（回到 `draft`，revision `1561629`），经三轮本地预览确认后定稿：纯现有素材拼接（无 AI 生图），四个角色用游戏 `Set` 第 23 帧搓雪球动作（`Mogu_Blue`/`Lazi_Blue`/`Taozi_Red`/`Qiezi_Red`），手球按 `ThrowPoint` 与 `DrawChargeBall` 原公式绘制（冰蓝/金色能量环、星芒、雪雾、光晕，无头顶蓄力条——按用户要求删掉），中间两颗错落对飞雪球队带 `snow`/`spark` 拖尾；两侧贴干净完整 `BlueBase.png`/`RedBase.png`（完全不遮挡），右侧被雪埋木屋用邻近背景镜像覆盖，角色脚底留约 105px 雪地；Logo `1372×637`（约旧版 `627×291` 的 2.19 倍）。生成脚本 `.tmp/cat/store/assets/gen/compose_banner_snowball.py`，源文件 `.tmp/cat/store/assets/promo_banner_snowball_1920x1080.png`，上传后 `banner_4` = `https://img-tc.tapimg.com/market/images/c45482d44f2f8b8bee554a87280de755.png`（1920×1080，PNG，118940，`image_ave.rgb 0x152a49`）。预检 `blockers=[]`、`preaudit_status=passed`、`warnings=[]`；重新 `submit-review` 成功：`audit_id/version_id 1561629`、`status reviewing`（`V-20261223-2`），定时 `scheduled_exact=1798084800`（2026-12-24 12:00 UTC+8），Android/iOS 预约、Windows 敬请期待不变。
>
> 已知非本次引入的验证失败：`validate_touch` 的 `touch_throw_ball`（`vx=-9.31`，HEAD 旧实现同样失败）、`validate_audio` 的 `audio_validation_silent`（HEAD 的 `Sfx` 静默开关本就恒 false）。

---

## 1. 探测结论（已实测，按顺序）

工具：`git fetch origin && git merge --no-edit origin/main && git push origin main` → 工作台会自动生成 `[时间戳] sync at ...` 提交；然后 `python .tmp/_web_drive.py eval .tmp/_wb_pub2.js` 触发构建 → `python .tmp/_wb_poll.py <operationId>` 轮询（结果写 `.tmp/cat/live/publish_op3.json`，含 `map_version` 与 `git_commit_sha`）→ `taptap-cli qualification prepare-privacy-scan --data '{"spark_version_code":"N"}' --dev-id 348536 --app-id 1186940 --idempotency-key pscan-vN-20261223 --yes --json` 扫描。

| Spark 包 | 代码状态 | 扫描结果 |
|---|---|---|
| 1 | 旧线上 `749cd56`（含 72 个 validate 脚本、元表/debug/宿主别名） | `state_partial`：`lua_dynamic_member`、`lua_unresolved_module` |
| 3 | `3fc644a`（`0b4e2b5` 清理动态特征 + validate 移出 scripts 后） | `state_partial`：上述 2 项 + `maker_api_mapping_unavailable` |
| 4 | 探测 A `7d326e6`：**所有** urhox-libs require 改 `{}`，`sdk/clientCloud/GetUserNickname/serverCloud` 改 nil stub | **PASS** `state_analyzed`，`version_id 942183`，`report_key 145ff6867acb8c7416e60ca5b5bad149c4cc3668d405a72aade18dc4048f8616`（功能被破坏，仅用于排除法，**不可发布**） |
| 5 | 探测 B `24bd45f`：恢复 3 个 urhox 库（点号形式），平台仍 stub | `state_partial`：`lua_dynamic_member`、`lua_unresolved_module` |
| 6 | 探测：`package install urhox-libs`（声明依赖 1.1），平台 stub | `state_partial`：`lua_ambiguous_module`、`lua_dynamic_module`（**死路**，已 `package uninstall urhox-libs` 回退） |
| 7 | 探测 C `54dc7cd`：3 个库改斜杠路径、无依赖声明 | 同包 5（`lua_dynamic_member`、`lua_unresolved_module`） |
| 8 | 探测 D `0a21b52`：只保留 `require("urhox-libs/UI")`（斜杠）；VirtualControls/SoundPlayer/PlayerSessions 改 `{}` | **PASS** `state_analyzed`，`version_id 942341`，`report_key 5cb6cd428dccdcc314c65db3094c18ca1252a054fe1d8e1f10c0bbe156be5b8f` |
| 9 | 探测 E1 `5688e45`：再恢复 `require("urhox-libs/Network/PlayerSessions")` | **PASS** `state_analyzed`，`version_id 942364`，`report_key 792108a9ac28ffac8df52e8bde3cdc839b8090b3bb0eb44a607439050356b286` |
| 10 | 探测 E2 `4f92107`：再恢复 `require("urhox-libs/UI/VirtualControls")` | `state_partial`：仅 `lua_dynamic_member` |

### 归因矩阵（确定）

- `require("urhox-libs/UI")`（斜杠形式）：**安全**，扫描器能解析，不需要在 `.project/settings.json` 声明 urhox-libs 依赖（声明反而引入 ambiguous/dynamic）。
- `require("urhox-libs/Network/PlayerSessions")`：**安全**（保留）。
- `require("urhox-libs/UI/VirtualControls")`：→ `lua_dynamic_member`（库内 `_G[keyName]` 等动态成员访问，如 `VirtualControls.lua:1525`）。
- `require("urhox-libs/Audio/SoundPlayer")`：→ `lua_unresolved_module`（`SoundPlayer/init.lua:23` 里 `require("urhox-libs/Audio/SoundSynth")` → `SoundSynth/Presets/init.lua:15 require(path)` 动态 require，溯源判定 unresolved）。
- 平台宿主接口 `sdk`、`clientCloud`、`GetUserNickname`、`serverCloud`（`common.get_server_time` 已在 `0b4e2b5` 移除）：→ `maker_api_mapping_unavailable`。
- 自研运行脚本在 `0b4e2b5` 之后已无动态特征（`debug.getinfo`、`setmetatable/__index`、宿主别名等已清）。
- 已完成的其它清理：`validate_*.lua`、`_tmp_*.lua` 全部移到 `devtools/scripts/`（原 `scripts/` 剩 34 个 lua）；urhox-libs 引用已统一斜杠路径（UI/SafeArea/Menu/Input 43 行 = `urhox-libs/UI`；Input 11 = `urhox-libs/UI/VirtualControls`；Sfx 13 = `urhox-libs/Audio/SoundPlayer`；Client 20 / Server 18 = `urhox-libs/Network/PlayerSessions`）。

### 当前工作区（HEAD `7a52a05`，探测 E2 的临时状态，必须改造后才能发布）

- `scripts/core/Input.lua:11` = `require("urhox-libs/UI/VirtualControls")`（真实库，但它是 `lua_dynamic_member` 源头）。
- `scripts/core/Sfx.lua:13` = `local SoundPlayer = {}`（**stub，音频全失效**）。
- `scripts/ads/Ads.lua`：`local sdkStub = nil`（stub，广告永远失败）。
- `scripts/core/CloudRank.lua`：`local clientCloudStub = nil`、`local getNickStub = nil`（stub，云存档/天梯永远不可用）。
- `scripts/network/Server.lua`：`local serverCloudStub = nil`（stub，服务端排位结算跳过）。
- `scripts/network/Client.lua:20` / `Server.lua:18`：`require("urhox-libs/Network/PlayerSessions")`（真实，安全）。
- `.project/settings.json` 已恢复原样（无 urhox-libs 依赖）；`.cache/packages/urhox-libs` 本地缓存可忽略。

---

## 2. 待完成的真实实现（下一步直接照做）

目标：保留全部既有功能（除平台广告/云存档/天梯/服务端云结算，它们必须离线降级），同时不再出现任何限制码。新代码**不要用 `setmetatable` / `__index` / `_G` / `rawget` / `debug` / 宿主全局别名**。

### 2.1 新建 `scripts/core/VirtualPad.lua` 替换 VirtualControls（消除 `lua_dynamic_member`）

接口（供 `scripts/core/Input.lua` 现有调用不改语义）：
- `VirtualPad.Initialize(w, h)`：更新设计尺寸 `designW_/designH_`（逻辑基准像素视口），**不能清空已创建控件**（`Input.SyncViewport` 每次视口变化都会调）。
- `VirtualPad.CreateJoystick(cfg)`：cfg 字段 `position`(Vector2)、`alignment`(`{HA_LEFT|HA_RIGHT|HA_CENTER, VA_TOP|VA_BOTTOM|VA_CENTER}`)、`baseRadius`、`knobRadius`、`moveRadius`、`pressRegionRadius`(默认 150)、`deadZone`(默认 0.15)、`visible`(默认 true)。返回普通 table（不用元表）：
  - 字段 `.position`（可写）、`.touchId`、`.active`、`.x/.y/.magnitude`、`.pressStartX/Y`、`.knobX/Y`；
  - 方法字段 `setVisible(self, v)`、`isVisible(self)`、`getInput(self)`（死区 0.1 过滤）、`getMovement(self, invertY)`（默认 `invertY==nil or true` → `y = -y`，返回 `x, y`）。
  - 锚点：`HA_LEFT: cx = pos.x`；`HA_RIGHT: cx = designW_ + pos.x`；`HA_CENTER: cx = designW_*0.5 + pos.x`；`VA_BOTTOM: cy = designH_ + pos.y`；`VA_TOP: cy = pos.y`；`VA_CENTER: cy = designH_*0.5 + pos.y`（`Input.ApplyControlAnchors` 已把安全区让位叠加进 `position`）。
  - 触摸语义（对齐原库）：新触摸落在中心 `pressRegionRadius` 内→占用该 `touchID`，`isPressCenter` 默认 true（按压点即中心：`pressStartX/Y = 触摸逻辑坐标`）；移动时 `dx,dy = 触摸 - pressStart`，长度钳到 `moveRadius`，`knob = pressStart + 钳制后偏移`；`magnitude = clamp(len/moveRadius, 0, 1)`，`< deadZone` 归零，否则 `adjusted = (mag - deadZone)/(1 - deadZone)`、`x = dx/len*adjusted`、`y = dy/len*adjusted`；抬起复位 0。
- `VirtualPad.CreateButton(cfg)`：cfg `position`、`alignment`、`radius`(默认 44)、`label`、`color`(默认 `{255,255,255}`)、`pressedColor`(默认 `{255,217,77}`)、`visible`。返回 table：字段 `.isPressed`（每次 `Poll` 直接写布尔字段，Input 读 `jumpButton_.isPressed`）、`.position`、`.touchId`；方法 `setVisible`。命中半径 `radius * 1.2`。
- `VirtualPad.Poll()`：在 `Input.Read` 开头调用（`Input.override ~= nil` 提前返回之后）。用 `input:GetNumTouches()` / `input:GetTouch(i)`（`touchID`、`position` 物理像素，用 `Viewport.ToLogical(x, y)` 转逻辑基准像素）。维护上一帧 `activeTouches_` 识别新/结束触摸；只处理 `IsMobileMode()` 为真时；控件不可见/被隐藏即释放其 `touchId`。
- `VirtualPad.IsMobileMode()`：`GetPlatform()`（`pcall`）为 `"Android"/"iOS"/"HarmonyOS"` 或 `SetMobileMode(true)` 覆盖时返回 true；`VirtualPad.SetMobileMode(v)` 供 devtools 验证脚本用。
- `VirtualPad.Shutdown()`：清空所有控件与触摸表。
- `VirtualPad.Draw(ctx, w, h)`：非移动模式直接返回；对每个 `visible` 控件用 NanoVG 全局函数（`nvgBeginPath/nvgCircle/nvgFillColor/nvgRGBA/nvgFill/nvgStrokeColor/nvgStrokeWidth/nvgStroke/nvgFontFace/nvgFontSize/nvgTextAlign/nvgText`，字体 `"sans"`，对齐 `NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE`）绘制：
  - 摇杆：底盘圆（黑 `alpha*0.3` 填充 + 白 `alpha*0.15` 描边宽 2 + 半径 0.5 倍内圈白 `alpha*0.2` 描边宽 1），摇杆头实心圆（白 `knobAlpha` 填充 + 白 `alpha*0.4` 描边宽 1.5）；未激活 opacity 0.5，激活 0.85。
  - 按钮：圆填充黑 `alpha*0.4`，描边用 `color`/`pressedColor`（按下时），宽 2；文字 `label` 在圆心，`radius*0.55`，颜色同描边色；未按 opacity 0.55，按下 0.9、半径 ×0.92。
- `scripts/core/Input.lua`：`local VirtualControls = require("core.VirtualPad")`；`Input.Draw(ctx, w, h)` 改为 `VirtualControls.Draw(ctx, w, h)`；`Input.Read` 在 `Input.override` 判断之后调用 `VirtualControls.Poll()`。
- `scripts/network/Client.lua` 的 `Client.Render()` 在 `Hud.Draw(nvg_, w, h)` 之后补一行 `Input.Draw(nvg_, w, h)`（Client 模式原先靠 VirtualControls 自订阅渲染，现在要显式画）。确认 Client.lua 顶部已有 `local Input = require("core.Input")`。
- `devtools/scripts/validate_touch.lua` 等只用 `VirtualControls.SetMobileMode(true)` + `Input.GetVirtualControls()` + `Input.override`（dev-only，不在包内）。

### 2.2 新建 `scripts/core/SoundBank.lua` 替换 SoundPlayer（消除 `lua_unresolved_module`）

用引擎自带音频（见 `engine-docs/api/audio.md`、`.emmylua/SoundSource.d.lua`、`Sound.d.lua`），**不要**调用 `SubscribeToEvent("Update", ...)`（`Standalone.lua:207` / `Client.lua:216` 注明全工程只能有一处 Update 订阅）。
- `SoundBank.Init({ scene = scene, voices = {...} })`：保存 `scene_`，清空 registry/loaded/voices/loops，`pcall(audio:Play)`。
- `SoundBank.Register(name, opt)`：`opt` 含 `path`、`max`(默认 4)、`priority`、`gain`(默认 1)、`pitch`(默认 1)、`pitchJitter`。
- `SoundBank.Play(name, opts)`：懒加载 `cache:GetResource("Sound", reg.path)`（失败缓存 `false`）；每名字维护活跃 voice 列表 `{node, src, priority, dead}`；清理 `dead` 或 `not src:IsPlaying()` 的 voice；达到 `max` 时抢占优先级最低且 `priority <= 新优先级` 的 voice（否则放弃本次播放）；`freq = sound:GetFrequency() * pitch * (1 + 抖动)`，`gain = clamp((opts.gain or 1) * reg.gain, 0, 1)`；`scene_:CreateChild("sfx_"..name, LOCAL)` → `node:CreateComponent("SoundSource")` → `SetSoundType(SOUND_EFFECT)` → `src:Play(sound, freq, gain)`；`SubscribeToEvent(src, "SoundFinished", function() voice.dead = true; pcall(function() node:Remove() end) end)`（sender 作用域订阅）。`opts.delay` 可忽略（仅少量 0.1~0.12s 叠音延迟）。
- `SoundBank.Loop(name, opts)`：`sound.looped = true`；`CreateChild("loop_"..name, LOCAL)` → `SoundSource` → `SetSoundType(SOUND_MUSIC)` → `Play(sound, sound:GetFrequency() * pitch, (opts.gain or 1) * reg.gain)`；`opts.offset` 用 `pcall(src.Seek, src, offset)`；返回 table 带字段方法 `SetGain(self, g)`（`pcall(src.SetGain, src, clamp(g,0,1))`）和 `Stop(self, fade)`（`StopImmediate` + `node:Remove()`，幂等）。
- `SoundBank.Shutdown()`：停止并移除全部 voice/loop 节点，清空状态。
- `scripts/core/Sfx.lua:13`：`local SoundPlayer = {}` → `local SoundPlayer = require("core.SoundBank")`。其余 Sfx 调用保持：`Init({scene=..., voices=...})`、`Register`、`Play`、`Loop`（`{bus="Music", gain=0, offset=0, smoothing=4}`）、`Shutdown`。

### 2.3 平台接口离线降级（消除 `maker_api_mapping_unavailable`）

- `scripts/config/Ads.lua:15`：`Ads.Enabled = false`（注释：平台广告接口未映射到隐私目录，入口 UI 由 `Ads.IsEnabled/CanWatch` 自动隐藏，见 `Menu._adsCanWatch`、`Hud.AdsCanWatch`）。
- `scripts/ads/Ads.lua`：删除 `local sdkStub = nil`；`Ads.Watch` 里删除真实 SDK 分支（只保留测试用 `providerFn` 分支，其余 `accepted = false` → `settleFail(p, "failed")`）；清掉文件头/注释里对 `sdk`、`sdkStub` 的引用（可改写成 `engine-docs/recipes/sdk.md` 而不写宿主全局名）。
- `scripts/core/CloudRank.lua`：删除 `local clientCloudStub = nil`、`local getNickStub = nil`；`CloudRank.Available()` 直接 `state.available=false; state.userId=nil; return false`；`Push/Pull/FetchLeaderboard/FetchMyRank/FetchRankTotal` 保留签名，开头 `return Fail(cb, "unavailable")`（删除依赖 stub 的代码）；保留 `SeasonId/RankKey/WinsKey/KEY_PROFILE/state/_SetCloud` 与顶部说明注释改写（云同步在本构建关闭）。调用方（`Menu.lua:359/5233/5244/5250`）已按 `Available()` 走本地/不可用文案。
- `scripts/network/Server.lua`：删除 `local serverCloudStub = nil`；`SettleRanked(winnerCamp)` 直接 `return`（注释：平台服务端云接口未映射，关闭权威结算）；删除 `serverCloudStub` 相关整段逻辑（`BatchGet/BatchSet` 链、RankedResult 回发可整段删）。
- 全仓自检：`grep -rn "\bsdk\b\|clientCloud\|GetUserNickname\|serverCloud\|common\." scripts --include=*.lua` 运行脚本应为 0 命中（注释也可清掉）；`.tmp/_scan_all.py` 应 0 命中。

### 2.4 构建 → 扫描 → 提审（顺序）

1. 本地自测：用 `node` 直接调 `@taptap/maker/bin/taptap-maker`（不要用 `.cmd` 包装）跑 preview/validate（`devtools/scripts/validate_touch.lua`、`validate_audio.lua` 等；若脚本里还引用 urhox-libs 的 `VirtualControls` stub 请只当 dev 工具，不影响包体）。
2. `git add -A && git commit -m "fix(privacy): 替换 VirtualControls/SoundPlayer 为项目内实现，平台广告/云存档/服务端云结算离线降级"` → `git fetch origin && git merge --no-edit origin/main && git push origin main`。
3. 构建：`python .tmp/_web_drive.py eval .tmp/_wb_pub2.js`（Chrome 9222 调试会话须在线；失效就 `python .tmp/_web_drive.py open https://maker.taptap.cn/...` 重建 target；`.tmp/_wb_pub2.js` 是 POST `/api/v1/apps/fce1ee39-.../publish/publish {"target":"version"}`）。用 `python .tmp/_wb_poll.py <operationId>` 轮询，记下 `map_version`（下一包应为 `11`）和 `git_commit_sha`（工作台会自动生成 `sync at` 提交，构建用的是它）。
4. 扫描：`taptap-cli qualification prepare-privacy-scan --data '{"spark_version_code":"11"}' --dev-id 348536 --app-id 1186940 --idempotency-key pscan-v11-20261223 --yes --json > .tmp/cat/live/pscan_v11.json`；确认 `result.state == "state_analyzed"`、无 `has_limitations`、有 `report_key` 与 `version_id`。若仍有限制：看限制码按第 1 节矩阵排查（`lua_dynamic_member`→VirtualPad 或残留动态特征；`lua_unresolved_module`→残留 urhox 子库 require；`maker_api_mapping_unavailable`→残留宿主接口；`lua_ambiguous_module/lua_dynamic_module`→是否误留 urhox-libs 依赖声明）。**注意：最终包应该同时是线上功能完整的包**，不要用探测包 4/8/9 的 report_key 蒙混。
5. 提审隐私：先 `get-privacy-progress`（`taptap-cli qualification get-privacy-progress --dev-id 348536 --app-id 1186940 --json`）确认 `snapshot` 仍是 `5d997b79...`（若草稿变化用最新 `snapshot`）；`taptap-cli qualification submit-privacy-review --data '{"expected_snapshot":"<snapshot>","report_key":"<report_key>","version_id":<version_id>}' --dev-id 348536 --app-id 1186940 --yes --json`（建议先去掉 `--yes` 或加 `--dry-run` 验证；若报 `PRIVACY_MAKER_DECLARATION_MISMATCH` 或报告不匹配，按 CLI 提示用同 `version_id + report_key` 先 `save-mini-app-privacy` 再提交）。成功后回报审回执并用 `get-privacy-progress` 读 `review_state`。
6. 发布整版（如需要）：目前 Spark 包 1~10 只是构建产物，`V-20261223-2` 仍在审核中（`WAITING`/reviewing）；只有确认新构建（`confirm_operation_id`）才会撤销在审版本并提交新 DC 版本：
   `POST /api/v1/apps/fce1ee39-.../publish/publish {"target":"version","confirm_operation_id":"<上一步 operationId>"}` —— 尚未执行，需与用户确认时机（会撤掉在审的 V-20261223-2）。

---

## 3. 工具与命令速查

### 3.1 taptap-cli

- 启用：`export PATH="$PATH:/c/Users/廖中钰/AppData/Roaming/npm"`；实际二进制 `C:\Users\廖中钰\AppData\Roaming\npm\node_modules\@taptap\cli\bin\taptap-cli-windows-amd64.exe`（入口封装 `...\@taptap\cli\scripts\run.js`）。随附技能文档在 `C:\Users\廖中钰\AppData\Roaming\npm\node_modules\@taptap\cli\skills\`，隐私/扫描限制说明在 `taptap-qualification\references\material-handoff-resume.md`。
- 参数约定：除 `--dev-id 348536 --app-id 1186940`、`--idempotency-key <key>`、`--yes`、`--json`（个别支持 `--format pretty`）外，所有输入都放 `--data '{"app_id":1186940,"developer_id":348536,...}'`；写操作先 `--dry-run` 后 `--yes`；可用 `taptap-cli schema <group> <op>` 查 JSON 输入/输出结构，`taptap-cli <group> <op> --help` 看说明；响应固定 `{"ok":true,"data":{"handoff":{...},"result":{...}}}`。自动更新检查 `update_check.timeout` 属正常干扰，可忽略。
- 常用精确命令：
  - 列 Spark 包体（拿到 `version_code` / `version_id`）：
    `taptap-cli package-management list-spark-versions --data '{"app_id":1186940,"developer_id":348536}' --json`
  - 隐私扫描：
    `taptap-cli qualification prepare-privacy-scan --data '{"spark_version_code":"N"}' --dev-id 348536 --app-id 1186940 --idempotency-key pscan-vN-20261223 --yes --json`
    看 `data.result.{state,has_limitations,limitations,report_key,version_id}`；**仅 `state == "state_analyzed"` 且无 `has_limitations` 时才有 `report_key`**（限制码无 `log_id`、无自由文本）。
  - 隐私进度：
    `taptap-cli qualification get-privacy-progress --dev-id 348536 --app-id 1186940 --json`
    `data.result` 含 `review_state`（draft / reviewing / version_review / …）、`effective_state`、`no_processing`、`snapshot`、`audit_id`、`submit_blockers`、`withdraw_blockers`。
  - 提审（高风险写，先 dry-run 再 `--yes`，参数相同）：
    `taptap-cli qualification submit-privacy-review --data '{"expected_snapshot":"<snapshot>","report_key":"<report_key>","version_id":<version_id>}' --dev-id 348536 --app-id 1186940 --dry-run --json`
    确认后把 `--dry-run` 换成 `--yes`；`version_id`/`report_key` 取同一次 `prepare-privacy-scan`。
  - 草稿相关：已保存的「不处理个人信息」草稿是 `audit_id 42842`、`snapshot 5d997b79ae6d220d77803119117285cbef642f4d7ea8125404d25b7e651320a5`（当初走 `qualification save-mini-app-no-processing-draft`，细节查 `--help`）。若要带报告重存声明：`qualification save-mini-app-privacy --data '{"is_privacy_no_processing":true,"version_id":...,"report_key":"...","privacy_audit_id":"...","contacts":[],"personal_data_types":[],"sdks":[],"personal_data_retention":{"type":"YEAR"}}' ...`（字段以 `schema qualification save-mini-app-privacy` 为准）。撤回独立隐私审核：`qualification withdraw-mini-app-privacy`（高风险，需用户确认）。
  - 其它只读：`qualification get-mini-app-privacy-options`、`qualification get-status`、`qualification get-assessment`、`qualification preview-assessment`。
- 已知坑：`taptap-cli development docs --query ...` 只有 H5 API 文档，没有 Maker 隐私扫描说明；`TAPTAP_CLI_LOG_DIR` 不产生日志文件；`taptap-cli profile list --json` 不支持 `--json`；`grep.app`/WebSearch 搜 `lua_dynamic_member`、`maker_api_mapping_unavailable` 无有用结果。

### 3.2 工作台 Web API（Chrome 调试会话驱动）

- 前置：本机 Chrome 以远程调试端口 `9222` 运行并已登录工作台（`http://127.0.0.1:9222/json/version` 可访问）；页面 `localStorage.getItem("taptap_access_token")` 即 `Authorization: Bearer` 令牌（只能在页面上下文里 fetch 时取用）。
- 驱动 `.tmp/_web_drive.py`（底层 `.tmp/cdp.py` 的 `WS`）：
  - `python .tmp/_web_drive.py open <url>`：`Target.createTarget` 新开标签并把 `{"tid": "<targetId>"}` 写到 `.tmp/_page_info.json`。`developer.taptap.cn` 会自动跳回 maker 应用页；末尾打印 `document.body.innerText` 可能因 None 抛 `KeyError: slice(None, 5000, None)`，不影响 target 创建。
  - `python .tmp/_web_drive.py eval <file.js | 表达式>`：在 target 执行并返回结果（支持 await Promise，返回 JSON/文本，最多 12000 字符）——最常用。
  - 其它子命令：`text`（页面正文前 15000 字）、`shot <path>`（截图）、`nav <url> [wait]`、`url`。
  - target 超时/卡死：重新 `open https://maker.taptap.cn/app/fce1ee39-f6ac-4344-9d68-05ab97c82f16` 刷新 `.tmp/_page_info.json`（旧备份 `.tmp/_page_info_maker.json` 已失效）。
- 触发云端构建（`.tmp/_wb_pub2.js`）：在页面内
  `fetch("/api/v1/apps/fce1ee39-f6ac-4344-9d68-05ab97c82f16/publish/publish", {method:"POST", headers:{Authorization:"Bearer "+token, "Content-Type":"application/json"}, body: JSON.stringify({target:"version"})})`
  返回 202 `{"operationId":"..."}`。
- 轮询构建（`.tmp/_wb_poll.py <operationId>`）：每 3 秒 GET `/api/v1/apps/<id>/publish/operations/<op>`（最多 40 次），结束后写 `.tmp/cat/live/publish_op3.json`。`result` 是 JSON 字符串，字段：`awaiting_confirmation`、`submitted`、`map_version`（= 新 Spark `version_code`）、`git_commit_sha`、`dc_status`、`dc_version`、`message`。当有资料版本在审（如 `V-20261223-2` reviewing）时返回 `awaiting_confirmation:true, submitted:false` 且**新 Spark 包已生成**，可直接用它做 `prepare-privacy-scan`。
- 确认发布（**尚未执行过**，会撤销在审版本并提交新 DC 版本，执行前须与用户确认时机）：再 POST 一次 `/publish/publish`，body `{"target":"version","confirm_operation_id":"<上一步 operationId>"}`（对应前端 `publish({target, confirm_operation_id})`）。
- 其它 API：`GET /api/v1/apps/<id>/files?path=...` → 403 `FILE_ACCESS_DENIED`（读不到云端源码）；版本/资料状态类接口通过页面内 fetch 探测，响应留档在 `.tmp/cat/live/`（`versions_check.json`、`spark_versions.json`、`privacy_options_now.json`、`pprogress_now.json` 等）。

### 3.3 git 与云端同步

- `origin` = `https://maker.taptap.cn/git/fce1ee39-f6ac-4344-9d68-05ab97c82f16.git`；凭据由 manager 处理，输出 `git-credential-manager.exe: No such file or directory` 可忽略，push 实际成功。
- 每次 push 后工作台自动生成 `[<毫秒时间戳>] sync at YYYY/MM/DD HH:MM:SS` 提交（只改 `.project/project.json` 的 `dc_publish_sync` / 时间戳等 4 行），使远端 main 领先本地；所以 push 前固定：
  `git fetch origin && git merge --no-edit origin/main && git push origin main`
  （冲突一般只在 `.project/project.json`，保留本地内容即可）。云端构建的 `git_commit_sha` 是这个 sync 提交，不是功能提交哈希。
- `.cache/`、`.tmp/`、`.maker-preview/`、`dist/` 不入 git；`.cache/packages/` 是包工具缓存。

### 3.4 本地运行 / 验证（node 直接跑 taptap-maker）

- Node：`C:\Users\廖中钰\.workbuddy\binaries\node\versions\22.23.4-6\node.exe`；CLI：`C:\Users\廖中钰\.workbuddy\binaries\node\versions\22.23.4-6\node_modules\@taptap\maker\bin\taptap-maker`。**不要**用 `taptap-maker.cmd` 包装（后台 Bash 会挂起）。
- 封装脚本 `.tmp/runval_bg.py <name> <entry> <shotFrame> <frames> <timeout> [extraArgs]`，实际执行：
  `node <taptap-maker> preview validate --target-dir "D:\Unity Project\SnowHatMaker" --mode both --network --entry <ENTRY> --screenshot-frame <SHOT> --validate-frames <FRAMES> --validate-timeout <TIMEOUT> --validate-spike-threshold 500 --nosound --json`
  日志写 `.tmp/val_<name>.json` 与 `.tmp/val_<name>.err`；脚本会把新出现的 `UrhoXRuntime` 窗口移出屏幕，不打扰用户窗口；`extraArgs` 插在 `--json` 之前。
- `--entry` 只写脚本名（相对 `scripts/`）。注意验证脚本现已全部移到 `devtools/scripts/`、不在云端包内：本地要跑某个 validate 时需临时拷回 `scripts/`（跑完删掉、别提交），或确认 CLI 支持 `devtools/scripts/...` 相对路径。
- 其它：`.tmp/probe_run.py` 为早期探针封装；验证进程被强杀后出现的 `.maker-preview/.cleanup-unverified`，确认无残留 `taptap-maker`/`UrhoXRuntime` 进程后删除即可；偶发「联网预览鉴权失败」重跑即可；`preview start` 是正常交互预览。

### 3.5 Python 工程工具与静态检查

- `python .cli/urhox-project-tools.pyz package ls --project . [--all]`：查看依赖（当前 `{}`；`urhox-libs` 是引擎共享库，不声明依赖）。
- `python .cli/urhox-project-tools.pyz package install urhox-libs --project . [--dry-run]` / `package uninstall urhox-libs --project .`：会改 `.project/settings.json` 的 `sources` 并维护 `.cache/packages/`。**已验证声明 urhox-libs 依赖会让扫描变成 `lua_ambiguous_module + lua_dynamic_module`，不要采用。**
- `python .cli/urhox-project-tools.pyz package outdated --all --project .`（无 `--json`）；其余子命令查 `--help`。
- `.tmp/_scan_all.py`：全量扫描 `scripts/` 的动态特征（`_G/_ENV/rawget/rawset/getfenv/setfenv/loadstring/load/dofile/loadfile/debug/setmetatable/getmetatable/package/dynreq/xpcall/__index` 等，RUNTIME 与 DEV 分组统计）。改完代码跑一遍，确保 RUNTIME 0 命中。
- `.tmp/_check_case.py`：require 路径大小写/存在性核对（启发式；urhox-libs 共享库路径会被它标 UNRESOLVED，属预期）。
- 手工自检 grep：
  - `grep -rn 'urhox-libs' scripts --include=*.lua | grep require`（应只剩 `urhox-libs/UI` 与 `urhox-libs/Network/PlayerSessions`）
  - `grep -rn '\bsdk\b\|clientCloud\|GetUserNickname\|serverCloud\|common\.' scripts --include=*.lua`（运行代码应为 0 命中）
  - `grep -rn 'setmetatable\|__index\|_G\[\|rawget\|debug\.' scripts --include=*.lua`（运行代码应为 0 命中，注释除外）

### 3.6 文档与记录位置

- 构造/引擎文档：`engine-docs/`（`api/audio.md`、`recipes/ui.md`、`recipes/package-management.md`、`recipes/sdk.md` 等）、`.emmylua/`（`SoundSource.d.lua`、`Sound.d.lua`、`Audio.d.lua`、`Node.d.lua`、`LuaScript.d.lua`、`Events.d.lua` 等类型声明）、`urhox-libs/` 源码副本（只读参考，不打包：`.project/settings.json` 的 `asset_ignores` 屏蔽）、`examples/`、`templates/`。
- 扫描/发布留档：`.tmp/cat/live/`（`pscan_v3.json`…`pscan_v10.json`、`publish_op3.json`、`pprogress_now.json`、`versions_check.json`、`spark_versions.json`、`privacy_options_now.json`、`schema_pscan.json`、`cli_logs/` 空）。
- 历史交接：`HANDOFF.md`（玩法/版本迭代长文）、本文件 `HANDOFF_PRIVACY.md`（隐私扫描与提审线）。

---

## 4. 其它现状 / 提醒

- git 推送前必须 `git fetch origin && git merge --no-edit origin/main`（远端每次构建后会有工作台 `sync at` 提交推进 main）；凭据 manager 报错可忽略，push 仍成功。
- `taptap-cli` 路径：`export PATH="$PATH:/c/Users/廖中钰/AppData/Roaming/npm"`；所有命令用 `--data '{"app_id":1186940,"developer_id":348536,...}'`（或 `--dev-id 348536 --app-id 1186940`）。
- 扫描器规则（CLI 随附 `taptap-qualification/references/material-handoff-resume.md`）：Spark 仅 `state_analyzed` 且无任何 `limitations` 才返回 `report_key`；`state_partial`/有 `limitations` 时 `save-mini-app-privacy`、`submit-privacy-review` 会被 `PRIVACY_MAKER_SCAN_INCOMPLETE` 拒绝。
- 本地验证脚本都在 `devtools/scripts/`（不在包内）；`scripts/` 仅运行代码（34 个 lua）。
- 已有产物记录：`.tmp/cat/live/pscan_v{3..10}.json`、`publish_op3.json`、`pprogress_now.json`、`versions_check.json`、`privacy_options_now.json`。
- 历史遗留（非本轮优先）：DC 草稿物料已恢复像素图但服务端 `project-config/project.json` 的 `assets.*_url` 仍为 AI 图；`gameplay_demo_video_id` 为 0（实机视频未上传，`.temp/promo/` 有素材无 ffmpeg）。
- 用户明确要求「做快一点」：少做重复探测，直接按第 2 节实现并推进到提审。

---

## 5. 平台原生好友房（lobby_runtime）与 Spark 17–21 隐私扫描异常（2026-12-23 深夜）

### 5.1 已实现并测试通过的原生好友房方案

- 配置：`.project/settings.json` → `@runtime.multiplayer.lobby_runtime = "scripts/lobby_runtime.lua"`（正式恢复提交 `4cfe52b`，合并远端 sync 后已推送 `origin/main` = `a0efd0b`）。
- `scripts/lobby_runtime.lua`（约 670 行）：唯一 `require` 为 `local UI = require("urhox-libs.UI")`；四屏 `main`/`friend`/`room`/`connecting`；快速匹配（公共服，若 `IsInRoom()` 先 `LeaveRoom`）、好友房（`CreateRoom` 显式传 `maxPlayers`、`JoinRoom` 整数房号、房间列表、房主开局）。内联像素 9-slice 按钮/卡片样式（不依赖 `UiSkin` 模块），不引用 `GetUserNickname`、`sdk`、系统弹窗 handler（保留引擎默认被踢/版本低弹窗）。全局 `OnError` 只处理 `MATCH_STATUS_CHANGED` 与 `GAME_START` 回退，避免与动作 `opts.onError` 重复弹错。
- 跨实例进入标记：本地文件 `snowhat_launch_flag.txt`（`none`/`public`/`friend_server`），大厅写、游戏端 `Client` 读后立即写回 `none`（消费一次）；`ReturnToLobby` 前客户端写 `none`；回到大厅发本地 `SendEvent("ReturnToLobby", VariantMap())`。
- 专属赛前准备房：进专属游戏服后 `Client` 自动发 `ROOM_JOIN (Auto=1)`，若首包早于服务端玩家实体创建被忽略，每累计 1.5s 重试；`Server.lua` 中 `room.auto=true` 为专属准备房（`Dedicated=1` 广播、不出现在公共 `RoomSendList`、已在房内成员重复 `Auto=1` 只重发状态不触发 `RoomLeaveUser`、拒绝房内玩家请求公共 `START_MATCH`）。房主在专属面板选模式/AI 开局；所有成员可点「返回大厅」（`leaveButton` 独立挂在卡片层级，不受 `roomRow` 隐藏影响；`ToggleFriendRoom` 在专属态拦截）。
- 测试结果（全绿）：
  - 离线：`.tmp/test_lobby_runtime.py` 19/19、`.tmp/test_dedicated_room.py` 13/13、`.tmp/test_friend_room_dedicated_ui.py` 10/10、旧好友房协议 `test_friend_room.py` 24/24、旧 UI `test_friend_room_ui.py` 11/11。
  - 真实远端网络验证：`taptap-maker preview validate --target-dir ... --validate-test validate_friend_room.lua --network --validate-frames 3000 --validate-timeout 90 --validate-spike-threshold 500 --nosound --json` → `[FRIENDROOM] RESULT pass=8 fail=0`。
  - 静态扫描：RUNTIME 组 `_G`/`package.`/`rawget`/`setmetatable`/动态 require 全 0；`urhox-libs` 引用仅 `UI` 与 `Network/PlayerSessions`；`sdk`/`clientCloud`/`GetUserNickname`/`serverCloud` 0 命中。

### 5.2 平台扫描异常的铁证（非本轮代码导致）

- 在**不确认工作台发布**（均 `awaiting_confirmation: true, submitted: false`）的前提下并行构建了 Spark 17–21（`version_id` 分别为 `948389`、`948506`、`948590`、`948619`、`948639`），全部只返回 `limitations: ["lua_unresolved_module"]`、`state_partial`：
  - Spark 17：新增 `LaunchContext.lua` + `UiSkin` 引用。
  - Spark 18：内联消除 `LaunchContext`/`UiSkin`，包内 `.lua` 集合与 Spark 16 完全一致，仅 `lobby_runtime.lua` 多一行 UI require → 仍报同码。
  - Spark 19：改官方文档点号写法 `require("urhox-libs.UI")`，`lobby_runtime: "lobby_runtime.lua"` → 仍报同码。
  - Spark 20：`lobby_runtime.lua` 临时换成 5 行零 require 空壳 → **仍报 `lua_unresolved_module`**。
  - Spark 21：`settings.json` 去掉 `lobby_runtime` 键（与 Spark 16 完全一致），与 Spark 16 构建提交 `c7ee5b4` 全量 diff 中新增 `require` 仅 `lobby_runtime.lua` 一行 UI require → 仍报同码。
- **决定性对照**：Spark 16 原包（`version_id=945037`、`package_id=537935`、`source_sha256=a818e1d5d9cfae02d70b6c3dec081a44c2ac9a6819cfe664fc5b717626288723`）在 19:25 扫描为 `state_analyzed`、`has_limitations=false`、`report_key=d9a450d55bebece2cdd36b0e125fb5238ad503f7bebc6411b9ff262f15514f68`；23:21 对**同一个不可变包**原样重扫（`--idempotency-key pscan-v16-recheck-20261223`），结果变为 `STATE_PARTIAL` + `lua_unresolved_module`（新 `report_key=4627ca606cfb93b9ad8f9982c8312c7d0038ac805d252c8d4266365bf4517932`）。
  - 当前扫描器指纹：`analyzer_version: "privacy-lua-v39"`、`rules_digest: "e5ece59715c31270e31d8215cc6a7f5939b0d77bf4085f6b5755b472937beacf"`（留档 `.tmp/cat/live/pscan_info_compare.json`、`scan_v18_internal.json`）。
  - 结论：平台在 19:25–23:04（北京时间）之间更新了扫描器/共享库解析规则并产生回归，导致连历史过审包重扫也失败。`limitations` 只下发机器码（OpenAPI `outputSchema` 明确不含上游自由文本），DC `/api/mini-app/v1/privacy-scan/info` 也只给同样字段。
- 按官方 `material-handoff-resume.md` 要求：**不原样反复构建/重扫碰运气**；保留 `version_id`、`limitations`、`analyzer_version`、`rules_digest` 交平台维护者核查。
- 影响范围核实：`V-20261223-2` 审核已通过、状态 `scheduled`（`release_time=1798084800` = 2026-12-24 12:00 UTC+8）；已生效隐私声明 `audit_id 42842`（`no_processing`）保持 `approved` 不受影响。注意：`version_id 945037` 当前最新 `info` 记录已被重扫覆盖为 partial（旧 `report_key d9a450d5...` 已留档）。若换包提审时间晚于 `2026-12-24 06:00 UTC+8`（档期前 6 小时），原定时档期 `1798084800` 将不可沿用。

### 5.3 最终换包与 Windows 预约提审结果（2026-12-23 23:41 完成，经用户明确授权）

- **关键验证结论**：隐私扫描 `lua_unresolved_module`（平台扫描器 `privacy-lua-v39` 异常）**不阻塞游戏提审**——因为「不处理个人信息」声明（`audit_id 42842`）早已 `approved` 且 `effective_state: no_processing` 独立生效，游戏 `precheck-review` / `submit-review` 不校验新包最新 `report_key`。
- **工作台行为差异**：存在「定时上线（scheduled）」版本时调用工作台 `publish`（`target: "version"`，不带 `confirmOperationId`）会直接报 `TOOL_FAILED: 定时上线不能在本次发布里修改或撤销，请到开发者中心处理`；而退回草稿后调用工作台 `publish` 会**直接构建并自动提交审核**（`submitted: true`，保留草稿原 `release_time` 档期），无需 `confirmOperationId`。
- 执行链路（均用 `taptap-cli.cmd`）：
  1. `app cancel-pending-release`（`revision: 1561629`）取消原 Spark 15 定时待发 → 版本回可编辑态（`status` 显示 `rejected`、`last_event: schedule_cancelled`）。
  2. 工作台 `publish` 构建成功 → 新包 **Spark `map_version = "22"`**（`version_id 948967`，`git_commit_sha: 568a327faabea4f4f3b8ab86ae165588fd92914a`，含完整 `lobby_runtime` 原生好友房），工作台自动将 `V-20261223-2` 提审并绑定 Spark 22（保留 `release_time=1798084800`）。新包隐私扫描仍为 `state_partial` / `lua_unresolved_module`（平台扫描器问题），但不影响提审。
  3. 用户要求 Windows 预约一起上 → `app withdraw-review` 撤回回 `draft` → `app save-changes` 写入 `region_flag_pc`（`expected: 1, value: 3`）→ `app precheck-review`（带 `release_schedule: {"kind":"scheduled_exact","release_time":1798084800}`）返回 `blockers=[]`、`preaudit_status=passed`、`warnings=[]` → `app submit-review`（同 `release_schedule`）成功。
- 最终回读状态：`V-20261223-2` `status = reviewing`（`audit_id = 1561629`），最新 `review_submitted` 日志 `release_time = 1798084800`（2026-12-24 12:00 UTC+8）；`current_bindings` = `package_id "22"`（slot `main`）；`region_flag_android = 3`、`region_flag_ios = 3`、`region_flag_pc = 3`、`app_platforms = ["MOBILE","PC_OFFICIAL"]`。定时复扫探针已删除。
