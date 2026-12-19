# 团队协作指南（TEAM_GUIDE）—《雪帽大作战》

> 面向策划 / 美术 / 技术 / 程序 / 网络端所有成员：如何连上 TapTap 制造 CLI、要装什么、像素美术规范与画法、各角色分工与让玩法更优的落地方式。
> 工程：`D:/Unity Project/SnowHatMaker`（TapTap 制造，UrhoX + Lua 5.4），3v3 抢帽对战小游戏。
> 相关文档：`README.md`（玩法与系统总览）、`HANDOFF.md`（现场状态与交接）、`NEWBIE_GUIDE.md`（纯新手体验）、`AGENTS.md`（AI 编码入口，本地生成不提交）、`CHANGELOG.md`（每轮改动与实测数据）、`GOAL.md`（上线目标准入）。

---

## 0. 一分钟看懂工程

| 项 | 说明 |
|----|------|
| 玩法 | 3v3（本地玩家 + 5 个 AI，或平台联机 6 人）抢帽：去对面基地碰帽子自动背上，带回己方基地入库；90 秒结束帽子多者胜；清空对面直接胜；平局 20 秒加时抢金帽 |
| 10 个角色 | 垃圾桶(lazi) / 雷电(leizi) / 茄子(qiezi) / 桃子(taozi) / 白桶(baitong) / 饭团(fantuan) / 蘑菇(mogu) / 布丁(buding) / 灯笼(denglong) / 雪人(xueren)，各有 1 个特色技能 |
| 19 款皮肤 | 每角色 1 经典免费 + 9 款付费（60/80 金币；灯笼暂无付费款）；付费皮肤为纯换色 + 外置世界层闪光 + 专属圣诞帽帽皮 |
| 货币 | 金币（每局结算，单局上限 120）+ 钻石（每局必得 1，胜利再 +1，单局上限 4；幸运转盘单抽 2 钻 / 十连 18 钻） |
| 商店 | 滚动大卡 + 双页签（角色皮肤列表 / 幸运转盘），手机与电脑两档自适应（顶栏按钮/字体尺寸不同） |
| 新手引导 | 首次进入点「开始体验一局」直接开局，局内 4 步实战提示（偷帽 → 回库 → 投雪球 → 走位） |
| 画面 | 全分辨率平滑渲染 + 像素风冬夜全景 / 像素雪地 / 像素雪台 / 像素特效用最近邻保持硬边；角色 / 帽子 / 基地为像素贴图；开局 1..6 号依次入场（像素序号徽章 + 星尘 + 镜头紧跟） |
| 目录 | `scripts/`（Lua 源码与验证脚本）、`assets/image/`（图片）、`assets/generators/`（美术生成器 Python 脚本）、`assets/audio/`、`.project/`（工程元数据） |

---

## 1. 怎么连 TapTap 制造的 CLI

### 1.1 前置环境

| 软件 | 版本 / 获取 | 用途 |
|------|-------------|------|
| Node.js | ≥ 20，推荐 22.x（本机 22.23.4） | 运行 `taptap-maker` |
| Git | 任意新版 | 克隆仓库、提交与推送 |
| `@taptap/maker` | **0.0.43**：`npm i -g @taptap/maker@0.0.43`，或免安装 `npx -y --package @taptap/maker@0.0.43 taptap-maker <子命令>` | 本地预览、验证、构建、工作台 |
| TapTap 账号 | 各自注册 | 首次运行 CLI 时按终端提示登录授权 |

> 本机已装好的绝对路径：`C:/Users/廖中钰/.workbuddy/binaries/node/versions/22.23.4-6/taptap-maker`（同目录还有 `taptap-cli`）。换机按上表重装即可，命令完全通用。
> **不要把账号密码或仓库 URL 里的临时 token 发给 AI / 群里**；只给仓库地址或本机工作目录即可。

### 1.2 连上工程（首次）

```bash
# 1) 克隆（GitHub 公开仓库，无需权限）
git clone https://github.com/Assassin0740/SantaHat.git
cd SantaHat

# 2) 自检 CLI
taptap-maker --help

# 3) 启动本地预览窗口（会按提示授权登录；窗口里可直接玩）
taptap-maker preview start --target-dir .
```

如果预览窗口没弹出来或初装异常，改用工作台：

```bash
taptap-maker console open --target-dir .
```

在工作台里点「预览 / 运行」即可；也可以让 AI 读终端报错帮你处理。
**不要直接双击运行 `UrhoXRuntime.exe`**（会报 `Failed to load resource path 'ResCache'`），一律通过 `taptap-maker` 启动。

### 1.3 日常命令速查

| 场景 | 命令 |
|------|------|
| 改完代码刷新预览 | `taptap-maker preview refresh --target-dir "D:/Unity Project/SnowHatMaker"`（或重开 `preview start`） |
| 跑一次自动化验证（必做） | 见 1.4 模板 |
| 打开制造工作台 | `taptap-maker console open --target-dir "D:/Unity Project/SnowHatMaker"` |
| 构建并同步制造平台 | `taptap-maker build --target-dir "D:/Unity Project/SnowHatMaker" --json`（会自动提交并同步 `origin`，**不会**推 `github`；约 40 秒） |
| 查看子命令帮助 | `taptap-maker --help` / `taptap-maker preview --help` |
| 接入 AI 工具（MCP） | 仓库自带 `.maker-mcp/`、`AGENTS.md`（本地生成不入库），按 `AGENTS.md` 指引连接 TapTap 制造 MCP |

### 1.4 验证命令模板（所有改动都要实测）

```bash
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" \
  --mode both --network --entry validate_shop_wheel.lua \
  --screenshot-frame 1000 --validate-frames 1080 --validate-timeout 60 \
  --validate-spike-threshold 500 --json > .tmp/val_shop_wheel.json
```

必知规则（踩坑记录）：

- `.project/settings.json` 中 `multiplayer.enabled = true` → **必须带 `--network`**，否则报 UNSUPPORTED（不要擅自改成 false）。
- `--entry` 只写脚本名（`validate_xxx.lua`），**不要带 `scripts/` 前缀**，否则会拼成 `scripts/scripts/...`。
- 要截图必须 `--mode both` 并给 `--screenshot-frame`（`--mode validate` 不截图）；截图帧建议 ≥ 1000，避免 bootstrap 期截到黑屏或半初始化。
- `--validate-frames` 至少 `screenshot + 3`；单局全流程用 6800 帧 / 300 秒。
- 验证输出 JSON 里看 `COMPLETED` / `report PASS`、`checks` / `fails`、`layout_warns`（界面溢出警告，必须 0）、`lua_errors`、`resource_errors`、`engine_errors`（必须 0）。
- 日志：`C:/Users/<用户名>/.taptap-maker/preview/<project-hash>/validation/<uuid>/runtime.log`（游戏内 `print` 以 `{"cursor":N,"text":"... [Script] ..."}` 写入），截图在输出 JSON 的 `artifacts` 里。
- 缓存坑：`.maker-preview/source` 是实际跑校验的代码快照，旧代码/备份不要留在里面；要清就整体移走（如 `mv .maker-preview/source .tmp/oldsrc/...`）让 CLI 重建。
- 验证脚本都在 `scripts/validate_*.lua`，每个都配同名 `.meta`；不带 `scripts/` 的 `--entry` 传法同上。
- 平台限制：验证在桌面 Windows 预览窗口跑，不做真机 / 模拟器实测（按项目约定），结论写清「桌面预览 + 接口注入」口径。

常用验证脚本（按改动选跑，改动共享代码时全跑回归）：

| 脚本 | 覆盖 |
|------|------|
| `validate_intro.lua` | 开局 1..6 号依次入场（顺序/隐藏/镜头跟随）、像素世界资源就绪、跳板已移除、新手体验局提示（13 项） |
| `validate_shop_wheel.lua` | 商店滚动大卡（桌面 3 列 1360x920）、页签切换、顶栏桌面/手机两档、转盘单抽/十连/钻石不足/落点角度/宝石/金币结算（17 项，0 警告） |
| `validate_shop_mobile.lua` | 模拟手机 DPR=3（基准 905x509）商店 3 列大卡、滚动、转盘、顶栏紧凑档（10 项） |
| `validate_economy.lua` | 金币公式/上限、钻石奖励、转盘权重与期望、抽到皮肤/重复折算、购买/装备/存档持久化（39 项） |
| `validate_ui_modes.lua` | 模式切换、难度显隐、商店/匹配面板、0 Layout Warning（32 项） |
| `validate_bp.lua` / `validate_dpr_menu.lua` / `validate_help.lua` | BP 选角 / 高 DPR 紧凑布局 / 首局玩法说明 |
| `validate_solo.lua` / `validate_movement.lua` / `validate_skills.lua` / `validate_balance.lua` | 完整对局 / 跳跃平台（无跳板）/ 角色技能 / AI 平衡 |
| `validate_pause.lua` / `validate_result.lua` / `validate_settings.lua` / `validate_attract.lua` | 暂停 / 结算 / 设置 / 演示局 |
| `validate_touch.lua` / `validate_input.lua` / `validate_hat_skins.lua` / `validate_team_outline.lua` / `validate_resilience.lua` / `validate_skin_shot.lua` / `validate_menu.lua` | 触控 / 键鼠 / 帽皮 / 描边 / 资源缺失 / 皮肤截图 / 主界面 |
| `validate_net*.lua` / `validate_matchmaking.lua` | 联机（需先 `taptap-maker build` 再跑） |

### 1.5 代码提交与推送（双远端）

仓库有两个远端，行为不同：

| 远端 | 地址 | 说明 |
|------|------|------|
| `origin` | TapTap 制造工程自带仓库 `https://maker.taptap.cn/git/fce1ee39-f6ac-4344-9d68-05ab97c82f16.git`（本机 remote URL 里带临时访问 token，**不要外泄**） | 制造平台会**自动产生同步提交**（如 `.lua.meta`）；`taptap-maker build` 也会自动提交并推这里 |
| `github` | `https://github.com/Assassin0740/SantaHat.git` | 团队/外部查看用，`--force-with-lease` 仅在 rebase 后需要 |

推送流程：

```bash
git status                     # 确认改动范围（.tmp/、.maker-preview/ 已被忽略，不入库）
git add <改动文件>              # 新增图片/脚本记得带同名 .meta
git commit -m "feat(...): 说明"

git push origin main           # 被 non-fast-forward 拒绝时：
git fetch origin && git rebase origin/main && git push origin main

git push github main           # 若上一步 rebase 改写了已推过的提交，用 git push --force-with-lease github main
```

纪律：小步提交；**push 前先确认**（仓库主人同意，或任务明确要求推送）；不 `--force`（rebase 后用 `--force-with-lease`）；不修正已推送历史；不做「顺手改别人模块」的提交。

---

## 2. 需要下载 / 安装什么内容

### 2.1 必装（每个人都一样）

1. **Git**（克隆、提交、推送）。
2. **Node.js 20+**，推荐 22.23.4（`node -v` 自检）。
3. **TapTap 制造 CLI**：`npm i -g @taptap/maker@0.0.43`，或直接用 `npx -y --package @taptap/maker@0.0.43 taptap-maker ...`（免全局安装；首次 npx 会自动下载该 npm 包）。
4. **TapTap 账号**（自行注册；首次 CLI 运行授权）。
5. **一个能读写本机文件的 AI 编码工具**（可选但强烈推荐：WorkBuddy / CodeBuddy / Cursor / Claude Code / Codex / Trae 任一），把本指南、`HANDOFF.md`、`AGENTS.md` 丢给它即可协作。

> 首次 `preview start` / `preview validate` 时，`taptap-maker` 会自动准备引擎运行时与平台资源（UrhoX、字体等，缓存在 `C:/Users/<用户名>/.taptap-maker/` 下），无需手动下载引擎。
> 不需要安装 Unity，也不需要下载 Asset Store 素材（游戏全部贴图与音效已在仓库内）。

### 2.2 按角色选装

| 角色 | 额外需要 | 说明 |
|------|----------|------|
| 美术 | **Python 3 + Pillow**（`pip install pillow`）；**Aseprite**（可选，推荐：`C:/Program Files (x86)/Aseprite/aseprite.exe`） | 跑 `assets/generators/*.py` 重新生成图集；用 Aseprite 画/改 32x32 像素帧与 `.aseprite` 工程（工程在 `.tmp/aseprite/`，不提交） |
| 策划 | 无（文本编辑器 + CLI 验证） | 改数值表后用验证脚本核对 |
| 程序 / 网络端 | 无额外（Node + CLI + 文本编辑器） | 网络测试需 `taptap-maker build` 后用平台联机环境验证 |
| 找参考素材（可选） | Unity CLI 1.3.0：`winget install --id Unity.CLI --exact` | 目前游戏美术均为自绘/程序化生成，不依赖外部素材；如要参考，只挑可免费商用的像素素材，且不要把原始素材包直接提交进仓库 |

### 2.3 仓库里已经带了什么（不用再下载）

- `scripts/`：全部 Lua 源码（玩法/渲染/UI/联机/验证脚本）。
- `assets/image/`：角色图集与描边、帽子/帽皮、基地、像素世界（`BackdropPixel/GroundPixel/PlatformPixel`）、像素特效（`PixelFx/IntroFx`）、UI 图标（金币/钻石/转盘/指针/头像/Logo/背景）。
- `assets/generators/`：全部美术生成器脚本（改完可一键重生成）。
- `assets/audio/`：全部音效与 BGM。
- `urhox-libs/`：引擎 Lua 绑定（**只读，不要修改**）。
- `.project/`：工程元数据与设置。

---

## 3. 美术规范 & 美术怎么画

### 3.1 风格总纲

- **像素风、硬边、无抗锯齿**：运行时全部**最近邻**放大（只有 1920x1080 的 `BackdropWinter.png` 旧版平滑背景是线性过滤，现已被像素背景取代为回退项）。
- **1px 描边**：角色/帽子/基地/像素特效统一深色 1px 描边（近黑，如 `#0C0E18`）；阵营描边由脚本派生，不要画进原图。
- **光源固定左上**：身体/帽子/平台按左上光源做 4~5 阶明暗（高光 → 亮面 → 主色 → 暗面 → 最深）。
- **尺寸控在帧内**：每帧像素必须完整落在 32x32 帧内，轮廓贴边由描边脚本统一扩帧（36x36）。
- **皮肤 = 纯换色**：付费皮肤与经典角色共用同一像素骨架，逐帧轮廓（alpha）逐像素一致，**不叠加额外顶饰/闪光**；身侧闪光由 `View.DrawSkinSparkle` 在世界层绘制。
- **所有新 PNG 必须配同名 `.png.meta`**（内容 `{"uuid":"<22 位 urlsafe base64>"}`，生成器会自动写；手放素材要自己补）。
- **美术资源用生成器产出**（`assets/generators/gen_*.py`，幂等、可重复生成、自动写 `.meta`），或按下面 3.5 的 PNG 流程交付。

### 3.2 资源规格表（实测尺寸）

| 资源 | 路径 | 尺寸 | 说明 / 生成器 |
|------|------|------|---------------|
| 角色/皮肤图集 | `assets/image/character/<Name>.png` | **1472x32**（46 帧 × 32x32） | 10 角色 + 9 付费皮肤 = 19 张（另 57 张描边 = 共 76 个 PNG）；原画派生 + `gen_new_chars.py` 等 |
| 阵营描边 | `assets/image/character/<Name>_{Blue,Red,Yellow}.png` | **1656x36**（46 帧 × 36x36） | `gen_team_outlines.py` 自动每帧外扩 2px；`_Blue #1E60FA` / `_Red #F03040` / `_Yellow #FFD020`（本地玩家） |
| 圣诞帽 / 帽皮 | `assets/image/game/Hat.png`、`Hat_*.png` | **38x38** 单帧 RGBA | `gen_hats.py`；共 10 张（经典 + Ice/Thunder/Flame/Mint/Gold/Salmon/Starry/Berry/Moon） |
| 基地 | `assets/image/game/BlueBase.png` / `RedBase.png` | **60x31** RGBA | 像素雪屋，世界尺寸 240/45 × 124/45 最近邻放大 |
| 像素背景 | `assets/image/game/BackdropPixel.png` | **480x270** RGB | `gen_pixel_world.py`；夜空/星/像素月亮/云山/雪松/雪屋/雪坡，最近邻铺满 16.4×9.225 世界 |
| 像素地面 | `assets/image/game/GroundPixel.png` | **96x30** RGBA | `gen_pixel_world.py`；沿世界宽 96/45 横向无缝平铺 |
| 像素雪台 | `assets/image/game/PlatformPixel.png` | **112x30** RGBA | `gen_pixel_world.py`；贴到平台碰撞顶面（左右两块平台） |
| 旧版背景（回退） | `assets/image/game/BackdropWinter.png` | 1920x1080 RGB | `gen_backdrop.py`；仅作像素图未就绪时回退 |
| 像素通用特效 | `assets/image/fx/PixelFx.png` | **128x256** RGBA | `gen_pixel_fx.py`；粒子/冲击环/爆炸星芒/雪雾/蓄力环/雪球拖尾/飘雪，帧坐标见 `Settings.PixelFx` |
| 入场像素特效 | `assets/image/fx/IntroFx.png` | **64x32** RGBA | `gen_intro_fx.py`；白色/灰阶染色：twinkle / spark8 / glint / streak / dust / bit,帧坐标见 `Settings.IntroFx` |
| 商店/转盘 UI | `assets/image/ui/diamond.png` | **64x64** | `gen_shop_assets.py`；16x16 逻辑像素 ×4 最近邻 |
| 幸运转盘盘面 | `assets/image/ui/wheel.png` | **512x512** | `gen_shop_assets.py`；128x128 逻辑 ×4；**8 扇区**，扇区 0 在正上方，顺时针顺序与 `Settings.Wheel.Prizes` 一一对应 |
| 转盘指针 | `assets/image/ui/wheel_pointer.png` | **64x96** | `gen_shop_assets.py`；16x24×4，箭头朝下固定在转盘正上方 |
| 角色/皮肤头像 | `assets/image/ui/skin_<skinId>.png` | **64x64** | `gen_ui.py` 自动取图集第 0 帧 2x 放大；19 张 |
| 金币图标 | `assets/image/ui/coin.png` | **96x96** | `gen_ui.py`（4x 超采样矢量风，唯一非硬边 UI 图） |
| 主视觉 | `assets/image/ui/logo_title.png`、`menu_bg.png`、`Yaogan*.png` | 原尺寸 | 已有素材，改前先跑 `validate_menu` 截图对照 |

### 3.3 角色 46 帧约定（必须对齐）

- 图集 = 横排 **46 个 32x32 帧**，帧区间与所有现有角色一致（待机 / 跑 / 攻击 / 冲刺 / 蓄力 / 跑攻 / 跳 / 落 / 落地等，详见 `scripts/game/Entities.lua` 与 `gen_new_chars.py` 的 46 帧姿态表），图集须为 **1472x32**。
- 画法参考 `gen_new_chars.py`：分层像素骨架（身体 / 眼腮徽记 / 桶盖等配件 / 左手小圆环手 / 双脚短圆脚垫）+ 46 帧姿态表逐帧合成，逐帧自动在透明外沿补 1px 黑描边；皮肤只换调色板（`*_PAL`）。
- 手脚沿用既有语言：左手 4x4 小圆环手（2x2 内芯带右上高光，贴身体左缘只突出 1px；攻击/跑攻时甩到左上肩外侧）、5x4 短圆脚垫垫在身体底部两角。
- 眼睛统一 6x6 大圆眼，表情用像素块表达，不画渐变/半透明（图集内 alpha 只用 0 或 255）。
- 派生流程（**每次改角色图集后必须重跑**）：
  ```bash
  python assets/generators/gen_team_outlines.py   # 57 张 Blue/Red/Yellow 描边
  python assets/generators/gen_ui.py              # 19 张 64x64 头像
  # 如改了帽皮：python assets/generators/gen_hats.py
  ```

### 3.4 美术怎么画（两条路线）

**路线 A：改生成器（推荐，团队惯例）**

1. 打开对应 `assets/generators/gen_*.py`（纯 Python + Pillow，ASCII 像素点阵/分层骨架/调色板）。
2. 改像素点阵或调色板，运行 `python assets/generators/<脚本>.py`（工程根目录执行；自动写 PNG 与 `.meta`，输出尺寸与帧坐标）。
3. 重跑派生脚本（`gen_team_outlines.py`、`gen_ui.py`；帽皮 `gen_hats.py`）。
4. 跑验证（`validate_team_outline`、`validate_skin_shot`、`validate_hat_skins`、`validate_shop_wheel`/`validate_ui_modes` 等）并看截图。
5. 在 `CHANGELOG.md` 记一笔（改了什么、验证结果）。

**路线 B：Aseprite / 手绘 PNG**

1. 在 Aseprite 新建 32x32 帧，或在 `.tmp/aseprite/*.aseprite` 现有工程上改（工程为本地临时文件，不提交）。
2. 按 46 帧顺序导出横排图集 `1472x32` RGBA（无抗锯齿、索引/硬边 alpha）；或只交单帧由程序合成。
3. 覆盖 `assets/image/character/<Name>.png`（保留原 `.meta`；新文件补 `.meta`）。
4. 若为**付费皮肤**：必须与经典角色逐帧轮廓逐像素一致（只改颜色）；新皮肤还要在 `Settings.Skins` 加条目（id / 名称 / 价格 / 图集路径 / 头像 / sparkle / hatPath）、`gen_ui.py` 加头像、`gen_team_outlines.py` 加图集名。
5. 跑 `gen_team_outlines.py`、`gen_ui.py`，再跑验证脚本与截图核对。

**转盘 / 商店 UI 美术**：`gen_shop_assets.py` 生成 `diamond.png`（64x64）、`wheel.png`（512x512，8 扇区配色必须与 `Settings.Wheel.Prizes[i].color` 对应，扇区 0 在正上方顺时针）、`wheel_pointer.png`（64x96，RGBA 硬边、无半透明，箭头朝下）。改扇区数量/顺序要同步改 `Settings.Wheel.Prizes`、`Menu.lua` 扇区绘制与 `validate_shop_wheel.lua` 的落点断言。

**像素世界美术**：`gen_pixel_world.py` 生成 480x270 背景（需保证 1920x1080 放大后月亮/远山/地面分层清晰、无接缝）、96x30 地面（左右边缘可无缝平铺）、112x30 平台。改完跑 `validate_intro`（像素资源就绪 + 截图）与 `validate_attract`/`validate_skin_shot`。

### 3.5 美术交付 checklist（提 PR / 交给程序前自检）

- [ ] 尺寸严格符合 3.2 表（行列 / 帧数 / 透明通道 / 是否 RGB 或 RGBA）。
- [ ] 硬边无抗锯齿、1px 深色描边、无半透明像素（图集/帽子/基地/世界/UI）。
- [ ] 付费皮肤 = 纯换色，轮廓 alpha 与经典逐像素一致，没有身侧闪光烘进图集。
- [ ] 每个新文件都有 `.png.meta`（UUID，22 位）。
- [ ] 改了角色图集 → 已重跑 `gen_team_outlines.py` + `gen_ui.py`；改了帽皮 → 已重跑 `gen_hats.py`。
- [ ] 同步改了引用它的 Lua 配置（`Settings.Skins` / `Settings.Textures` / `Settings.IntroFx` / `Settings.PixelFx` / `Settings.UI`）与验证脚本。
- [ ] 对应 `validate_*` 脚本 `report PASS`、0 Layout Warning、0 lua/resource/engine error，截图已核对。

---

## 4. 分工与玩法优化信息

> 原则：**所有人共用同一份 `scripts/config/Settings.lua` 数值与 `Text.lua` 文案**；任何人改完都要跑验证并把实测数据写进 `CHANGELOG.md`。不新增按键、不新增联机同步字段是当前版本的硬约束（新增必须走程序 + 网络端评审）。

### 4.1 策划（玩法 / 数值 / 内容）

**主战场文件**：`scripts/config/Settings.lua`（`Match`、`Level`、`Move`、`Characters`、`Economy`、`Wheel`、`Skins`、`Bot`、`SuddenDeath` 等）、`scripts/config/Text.lua`（全部 UI 与提示文案，集中管理）。

**当前核心数值（2026-12-18 续 11 基线）**：

- 对局：3v3、单局 90 秒、倒计时 3.0 秒（同时作为 1..6 号入场演出时长）、平局 20 秒加时刷金帽、先清空对方基地帽子直接获胜。
- 金币：参与 10 + 胜利 20 + 每顶入库 3 + 每顶抢帽 1 + 每次命中 1，单局上限 120。
- 钻石：每局必得 参与 1（`DiamondBase=1`） + 胜利再 1（`DiamondWinBonus=1`），单局上限 4（`MaxDiamondReward=4`）。
- 幸运转盘（`Settings.Wheel`）：单抽 **2 钻**、十连 **18 钻**（9 折）；8 个扇区（扇区 0 正上方顺时针），权重合计 103：

  | 扇区 | 奖励 | 权重 | 概率 |
  |------|------|------|------|
  | 0 | 30 金币 | 24 | 23.3% |
  | 1 | 1 钻石 | 16 | 15.5% |
  | 2 | 60 金币 | 14 | 13.6% |
  | 3 | 角色皮肤（未拥有付费皮肤，随机 1 款） | 6 | 5.8% |
  | 4 | 20 金币 | 26 | 25.2% |
  | 5 | 3 钻石 | 5 | 4.9% |
  | 6 | 80 金币 | 9 | 8.7% |
  | 7 | 5 钻石 | 3 | 2.9% |

  - 单抽期望（不含皮肤）：金币 ≈ **27.18**、钻石 ≈ **0.447**（抽一次 2 钻，净 −1.55 钻；靠每局 1~2 钻 + 十连 9 折维持循环）；皮肤综合概率 **5.83%/抽**，十连至少 1 款肤概率 ≈ 45%（未集齐时）。
  - 抽到「角色皮肤」时优先给**未拥有**的付费皮肤；抽到已拥有皮肤则按「该皮肤档位价格 × `Wheel.SkinDuplicateRate`（0.1）」向下取整折算金币。纯本地 `Profile`，不走网络、不改角色数值。
- 皮肤：21 款 = 10 经典（0）+ 11 付费，按档位定价（v4）：普通 600（冰霜垃圾桶 / 薄荷桃子 / 三文鱼饭团 / 草莓布丁）、稀有 1200（赤焰茄子 / 黄金桶 / 星夜蘑菇）、史诗 2400（月夜雪人 / 黑帽灯笼）、传说 4800（紫电雷电 / 花园雪人）；商店总价 20400。
- 激励视频广告（`scripts/config/Ads.lua` + `scripts/ads/Ads.lua`）：4 个广告位（金币 +200 / 转盘券 ×1 / 钻石 +2 / 结算金币 ×2），**所有广告位合计每日上限 10 次**，按本地日期跨日重置；只有回调 `success == true` 才发奖，失败/提前关闭/未受理/超时一律不发奖不扣次数。
- 角色技能：`Settings.Characters` 字段驱动，单机/联机共用、AI 同样生效（垃圾桶拾取 ×1.4、雷电击退 ×1.4、茄子二段跳冲刺 ×1.35、桃子蓄力不减速、白桶受击掉半帽、饭团奔跑 0.9s +14%、蘑菇按住跳缓降 2.0、布丁受击击退 ×0.3 上弹 6.0、灯笼蓄力 ×0.92 投速 ×1.18、雪人蓄力 ×0.90 跳速 ×1.16）。
- AI 三档难度（简单/普通/困难，默认普通，只影响 Bot 决策，不改玩家数值）；联机固定普通。
- 新手体验局：首次进入点主界面「开始体验一局」直接开局（`tutorial=true`），局内 4 步提示：`① 冲向对面基地，碰到帽子就会自动背上！` → `② 背回己方基地，碰到基地就入库！` → `③ 干得漂亮！按住雪球键蓄力，松手投掷砸晕对手！` → `④ 帽子越多跑得越慢，被砸中会掉帽，注意走位！`（最长显示 26 秒或对局结束）。

**策划改数值的流程**：
1. 改 `Settings.lua` / `Text.lua`（注释写清设计意图与单位）。
2. 同步更新对应验证脚本的期望值（如 `validate_economy.lua` 的权重和 103、期望金币、皮肤价格；`validate_movement/skills/intro` 等）。
3. 跑验证：数值/经济 → `validate_economy` + `validate_shop_wheel` + `validate_shop_mobile`；对局节奏 → `validate_balance`、`validate_solo`；新手/文案 → `validate_intro`、`validate_help`、`validate_bp`。
4. 在 `CHANGELOG.md` 追加「改动 + 实测数据 + 截图」。

**玩法优化方向（可排期，按投入产出排序）**：
- P1：新手体验局 4 步提示的完成度追踪（首次回库/首次投中/首次胜利给一次性金币奖励，写入 `Profile` 并在 `Text.lua` 配文案）；转盘十连保底（如十连内至少 1 款皮肤或 1 次≥3 钻，纯 `Profile.SpinWheel` 可加，注意同步改单抽/十连期望与 `validate_economy`）。
- P1：转盘抽奖动画可跳过 / 加速（当前旋转约 2 圈，手机端可点击跳过直接出结果）。
- P2：金币/钻石用途扩展——每日首胜 +10 金币、累计入库里程碑奖励、转盘新增头像框/表情（纯本地）；商店分类/排序/「已拥有」筛选（大卡滚动列表下加筛选胶囊）。
- P2：角色平衡——用 `validate_balance` 的角色贡献比值（当前最高约 1.1x，上限 1.35）逐角色微调 `moveMultiplier` / `chargeMultiplier`；新角色优先补齐灯笼付费皮肤（保持 1 经典 + 1 付费对称）。
- P3：模式扩展（2v2 快速局、限时抢帽赛）需程序 + 网络端评估同步字段；策划先出规则与数值草案。

### 4.2 美术（像素 / 界面 / 特效）

**交付物**：角色图集 + 描边 + 头像、帽皮、基地、像素世界（背景/地面/平台）、像素特效（`PixelFx`/`IntroFx`）、商店/转盘图素（钻石/转盘/指针/金币）、Logo/主视觉。

**文件与工具**：`assets/generators/gen_*.py`（Python + Pillow）；Aseprite 工程在 `.tmp/aseprite/`（本地临时，不提交）；规范与流程见第 3 节。

**与其他职能的协作接口**：
- 新角色/新皮肤 → 通知程序在 `Settings.Skins` 加条目、`gen_ui.py`/`gen_team_outlines.py` 列表加名、`View.lua` `SKIN_SPARKLES`（如需身侧闪光）；程序负责数值与技能字段；美术负责图集 + 帽皮 + 头像 + 描边。
- 新 UI 图素 → 程序接入 `Settings.UI.*Image` 与 `SpriteCache.Prewarm`（漏了会加载不到），并跑 `validate_shop_wheel`/`validate_ui_modes` 看 0 Layout Warning。
- 新像素特效 → 改 `gen_intro_fx.py`/`gen_pixel_fx.py` 后把打印出的帧坐标粘贴进 `Settings.IntroFx`/`Settings.PixelFx` 的 `frames` 表，同步 `validate_intro` 的 `pixel_assets_ready`。

**美术优先级建议**：① 灯笼付费皮肤（补齐 10 角色×2 款对称）；② 角色跑/攻击/蓄力/跳跃帧动作细化与差异化皮肤专属帽皮补全（目前 9/10 角色有专属帽皮）；③ 商店/转盘切换动效与抽中结果展示卡；④ 像素世界局部（雪屋基地贴图精修、雪台冰棱、月亮环形山）；⑤ 主界面 Logo/背景季节性皮肤（圣诞/新年）。

### 4.3 技术 / 程序（客户端玩法 + 渲染 + UI）

**模块地图（`scripts/`）**：

| 模块 | 负责内容 | 改动注意 |
|------|----------|----------|
| `config/Settings.lua` | 全部数值、角色、皮肤、经济、转盘、贴图路径、像素特效表 | 数值/资源总入口；改字段先全局搜引用 |
| `config/Text.lua` | 全部文案/提示 | 文案统一放这里，不硬编码在 UI |
| `core/Profile.lua` | 本地存档（金币/钻石/皮肤/战绩/设置/已读引导）与转盘 `SpinWheel`、`SetWheelRandom` | 纯本地 JSON；改存档字段要做旧档兼容读取（`ClampInt` 默认值） |
| `core/SpriteCache.lua` | 贴图加载与预热（`Prewarm`）、像素特效绘制 | 新贴图必须加进 `Prewarm`/`Settings.Textures`/`Settings.IntroFx`，否则永不就绪 |
| `core/World.lua` | 场景碰撞体（地面/平台/基地挡墙/边界），**已无跳板** | 改平台/地面后跑 `validate_movement` |
| `game/Entities.lua` / `game/Sim.lua` | 权威玩法逻辑（单机/联机共用）、角色技能参数、事件 `Emit` | 改规则/技能必须跑 `validate_skills`、`validate_solo`、`validate_balance`；新增同步字段必须同步网络端 |
| `game/Bot.lua` | AI 三档难度与走位策略 | 改动跑 `validate_balance`、`validate_difficulty` |
| `game/View.lua` | NanoVG 渲染：像素背景/地面/平台、角色/帽子/基地、技能与皮肤外置闪光、入场演出（`StartIntro`/`GetIntroState`/`GetIntroFocusX`/`FollowCamera`）、粒子 | 纯表现层不改规则；注意 Lua 顶层 local 数量与定义顺序（`IntroOffsetFor` 已用前向声明） |
| `ui/Menu.lua` | 主界面、BP 选角、商店（滚动大卡/双页签/转盘）、帮助/设置/匹配面板、两档布局（`ApplyDensity`/`ApplyShopDensity`/`ApplyTopBars`/`DetectMobilePlatform`） | 顶层 local 上限 200（当前约 192，加 local 先核对）；布局改完跑 `validate_shop_wheel`/`validate_shop_mobile`/`validate_ui_modes`/`validate_bp`/`validate_dpr_menu` 必须 0 Layout Warning |
| `ui/Hud.lua` | 局内 HUD、教程提示（`TutorialStepText`/`DrawTutorialHint`）、结算面板 | 改 HUD 跑 `validate_result`/`validate_pause`/`validate_intro` |
| `network/Standalone.lua` | 单机 3v3 宿主、`StartMatch(charId,picks,tutorial)`、相机跟随（入场 `followSpeed=140`） | 入口/回合流程改动跑 `validate_solo`、`validate_attract`、`validate_pause` |
| `network/Server.lua` / `Client.lua` / `Shared.lua` / `Matchmaking.lua` | 联机权威服务、客户端、协议 v3、30 秒匹配队列 | 见 4.4 |

**硬性约束**：
- 不修改 `urhox-libs/`（引擎绑定只读）；临时文件放 `.tmp/`（不提交）。
- 任何共享行为改动必须跑对应验证并贴实测数字；`layout_warns`、`lua_errors`、`resource_errors`、`engine_errors` 必须为 0。
- 避免运行 `taptap-maker build`（会远端构建并自动提交/同步 `origin`，仅在需要联机验证或发布时由负责人执行）。
- 性能：新增大量粒子/绘制后跑 `validate_perf`（桌面基线均值约 5.3ms/帧）与 `validate_leak`（连续 3 局内存/节点稳定）。

**加新角色 / 新皮肤的 checklist（程序视角）**：
1. `Settings.Characters` 加字段（id、名称、定位、技能参数、图集路径）；`Settings.CharacterOrder` 加 id；`Text` 帮助行/技能行。
2. 角色贴图 `assets/image/character/<Name>.png` + 描边（重跑 `gen_team_outlines.py`）+ 头像（重跑 `gen_ui.py`）；`Settings.Skins` 加经典/付费条目；如有专属帽皮 `Settings.HatPathForSkin` 自动读取 `hatPath`。
3. 在 `Entities.lua`/`Sim.lua` 实现技能参数（字段驱动优先）；在 `validate_skills.lua`/`validate_economy.lua`/`validate_help.lua`/`validate_bp.lua` 补断言（注意 `helpLines` 行数与字号溢出）。
4. 跑 `validate_ui_modes`、`validate_bp`、`validate_economy`、`validate_hat_skins`、`validate_skills`、`validate_team_outline`、`validate_help`。
5. 更新 `CHANGELOG.md`、`HANDOFF.md`、`GOAL.md` 现场状态。

### 4.4 网络端

**现状**：平台在线联机（不做局域网直连）。`network/Server.lua` 权威房间、`Client.lua` 输入上报与插值渲染、`Shared.lua` 协议（当前 **v3**）、`Matchmaking.lua` 匹配队列（最长 30 秒真实时间：满 6 人或所有在线真人已入队立即开局，超时 AI 补满；支持取消；重复请求不重置计时）。单机 `Standalone.lua` 与联机共用同一套 `Sim` 逻辑；本地玩家皮肤/金币/钻石/转盘**不上网络**（其他玩家仍看到经典配色）。

**改动流程**：
1. 改 `Shared.lua` 协议版本号与字段（如新增），同步 `Server`/`Client`/`Sim` 消费方与 `Client` 的版本校验提示文案（`Text`）。
2. `taptap-maker build --target-dir "D:/Unity Project/SnowHatMaker" --json` 构建并同步测试服（会自动提交/推 `origin`，**不推 `github`**）。
3. 依次跑 `validate_net_mismatch.lua`、`validate_net.lua`、`validate_net_lifecycle.lua`、`validate_net_jitter.lua`、`validate_net_match.lua`、`validate_matchmaking.lua`（按修改面选跑），确认 `COMPLETED`/`report PASS`、0 lua/resource/engine error。
4. 更新 `HANDOFF.md` 的协议版本与测试服状态、`CHANGELOG.md`。

**网络端注意**：不把 `origin` URL 里的临时 token 写进日志/文档/聊天；掉线转 AI 接管与重连提示文案走 `Text.lua`；联机固定普通难度，不被单机难度影响；联机结算无暂停按钮；`os.time` 墙钟用于匹配超时判断（预览运行时 `onTick` 比真实时间快约 3 倍）。

### 4.5 让玩法更优的跨职能信息

**已落地（本轮 续 11）**：商店滚动大卡 + 皮肤/转盘双页签 + 手机/电脑两档顶栏；幸运转盘（皮肤/金币/钻石，单抽 2 钻 / 十连 18 钻，皮肤重复折 120 金币）；钻石每局必得 1~2；去掉商店「完成对局获得金币…」文案；新手体验局直接开局 + 局内 4 步提示；开局 1..6 号依次入场（蓝 1/2/3 → 红 1/2/3，0.42s 间隔、0.44s 入场动画、像素序号徽章、星尘/落地尘、镜头紧紧跟随）；像素风背景/月亮/远山/雪地/雪台重绘；去掉中间跳板（`validate_movement` 改为二段跳上平台路线）。

**下一步可做的优化（建议由策划牵头、按 P1→P3 推进）**：
1. **新手转化**：体验局结束给「首次完成体验局」一次性奖励（如 20 金币 + 引导去转盘），把留存钩子接上；`Text.tutorialStart` 按钮旁加副标题说明。
2. **转盘体验**：抽奖旋转动画支持点击跳过；十连结果用卡片列表逐条展示（现在是一条消息文本）；加「保底/概率公示」入口（按合规要求展示各奖励概率）。
3. **金币/钻石消耗**：每日首次胜利 +10 金币；成就/里程碑（累计入库 50/100/200 顶）送钻石；商店加入「已拥有」标记与价格可负担高亮（未拥有付费皮肤按价格排序）。
4. **角色平衡**：每赛季用 `validate_balance` 跑角色贡献比值（阈值 1.35），把高于 1.15 或低于 0.85 的角色参数微调；新皮肤优先覆盖灯笼。
5. **联机体验**：匹配等待时显示当前真人数量与预计补 AI 倒计时（`Matchmaking` 已广播，检查客户端 UI 是否展示完整）；掉线重连面板加进度提示。
6. **性能与适配**：手机高 DPR 下商店滚动/转盘旋转帧率实测（目前只有接口注入验证，未真机）；粒子上限（420）在低端机可自动降档。

### 4.6 协作纪律（所有人）

- 每人开工前先 `git pull`，并读 `HANDOFF.md` 第 2 节「现场状态」了解最新基线。
- 每次改动：**小步改 → 跑对应 `taptap-maker preview validate` → 看截图 → 写 `CHANGELOG.md` → 更新 `HANDOFF.md`/`GOAL.md` 现场状态 → `git commit`**。
- 验证口径必须如实：桌面预览 + 接口注入，不冒称真机验证；失败就贴失败数字与日志行，不含糊。
- 截图原件不入库（在 `C:/Users/<用户名>/.taptap-maker/.../screenshot.png` 或 `.tmp/`）；需要给团队看时复制到 `D:/Unity Project/My project (2)/.tmp_view/` 并在文档里写文件名。
- 不修改 `urhox-libs/`、不提交 `.tmp/` 与 `.maker-preview/`、不删 `.codebuddy`/`.maker*` 等环境目录；不 force push；push 前确认。
- 任何拿不准的规则设计，先回到 `GOAL.md`（上线级验收标准）与 `README.md`（玩法总览）对齐，再动手。

---

## 5. 接手提示词（直接整段复制给接手的 AI / 人）

```text
你是《雪帽大作战》（TapTap 制造，UrhoX + Lua 5.4）的新接手开发者，请按下面要求继续推进，不要重复造轮子，也不要说空话，每步都给实测结果。

【仓库与位置】
- 本机工程：D:/Unity Project/SnowHatMaker（Git 分支 main）
- GitHub：https://github.com/Assassin0740/SantaHat.git
- TapTap 制造仓库：https://maker.taptap.cn/git/fce1ee39-f6ac-4344-9d68-05ab97c82f16.git（git remote 名 origin；本机 remote URL 含临时 token，禁止外泄/写进文档/发到聊天）
- 截图/临时展示目录：D:/Unity Project/My project (2)/.tmp_view/（不提交）
- 最近提交：82a57d2（商店滚动大卡/幸运转盘/钻石、新手体验局、1~6号入场、像素世界重绘、去跳板）

【开工前先读（按顺序）】
1) TEAM_GUIDE.md（CLI、下载清单、美术规范、分工与玩法优化方向）
2) HANDOFF.md 第 2 节「现场状态」最新一条（续 11）与第 3 节 CLI/工具、第 4 节 Git 推送
3) README.md（玩法/角色/系统/操作总览）
4) CHANGELOG.md 顶部「续 11」与「续 10」（改动细节与实测数字）
5) NEWBIE_GUIDE.md / GOAL.md（体验口径与上线验收目标）
6) AGENTS.md（AI 编码入口，本地生成不入库）

【环境与命令】
- Node 22（本机 taptap-maker 在 C:/Users/廖中钰/.workbuddy/binaries/node/versions/22.23.4-6/taptap-maker）；换机用 npm i -g @taptap/maker@0.0.43 或 npx -y --package @taptap/maker@0.0.43 taptap-maker ...
- 本地预览：taptap-maker preview start --target-dir "D:/Unity Project/SnowHatMaker"；刷新 preview refresh；打不开用 console open --target-dir "..."
- 验证模板（所有改动必须跑）：
  taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --mode both --network --entry validate_xxx.lua --screenshot-frame 1000 --validate-frames 1080 --validate-timeout 60 --validate-spike-threshold 500 --json > .tmp/val_xxx.json
- 硬性规则：.project/settings.json 的 multiplayer.enabled 保持 true，validate 必须带 --network；--entry 只写脚本名（不要带 scripts/ 前缀）；截图必须 --mode both 且 shot>=1000、frames>=shot+3；结果要 COMPLETED / report PASS / fails=0 / layout_warns=0 / lua_errors=0 / resource_errors=0 / engine_errors=0
- 不做真机/模拟器实测（不跑 MuMu/真机，不打开 preview 给人看）；如用后台脚本跑验证，结果写 .tmp/，截图看整体后再汇报
- 不要修改 urhox-libs/；临时文件只放 .tmp/；不要运行 taptap-maker build（除非明确要做联机测试/发布，它会把当前代码构建并自动提交同步 origin）

【当前已完成基线（续 11，不要回退）】
- 商店：滚动大卡 + 双页签「角色皮肤/幸运转盘」；桌面 1920x1080 卡片 1360x920、3 列（item 432/立绘 228/按钮 54），手机 DPR=3（基准 905x509）卡片 767x455、3 列（item 242/立绘 117/按钮 44）；无「完成对局获得金币…」文案
- 顶栏两档：桌面 avatar 52/徽章 126x40/图标 22/字号 16；手机 40/102x34/18/14（DetectMobilePlatform 判 Android/iOS/HarmonyOS；测试可 Menu.SetMobileOverride(true/false/nil)）
- 钻石：每局必得 1（胜利再 +1，单局上限 4）；幸运转盘单抽 2 钻、十连 18 钻，8 扇区权重和 103（30金币24/1钻16/60金币14/皮肤6/20金币26/3钻5/80金币9/5钻3），皮肤优先未拥有付费款、集齐折 120 金币；纯本地 Profile，不走网络
- 新手：首次点「开始体验一局」直接开局（StartMatch(charId,picks,tutorial=true)），局内 4 步提示（tutSteal→tutCarry→tutThrow→tutDefend，最长 26s 或对局结束）
- 入场演出：开局 1..6 号按 蓝1/2/3→红1/2/3 依次入场，duration=max(2.6,CountdownTime)=3.0、stepTime≈0.42、enterDur=0.44，像素序号徽章+星光/拖尾/落地尘（Settings.IntroFx），镜头 FollowCamera 紧跟，入场 followSpeed=140
- 像素世界：BackdropPixel.png(480x270)/GroundPixel.png(96x30 平铺)/PlatformPixel.png(112x30) 最近邻；未就绪回退旧背景
- 中间跳板已移除（Settings/World/Sim/Entities/View 全删；validate_movement 路线为二段跳上平台）
- 角色 10 个、皮肤 19 款（9 付费纯换色 + 外置闪光 + 9/10 有专属帽皮）；金币公式：参与10+胜利20+入库3/顶+抢帽1/顶+命中1/次，上限 120

【开工第一步（必须先做）】
1) git status 确认工作区干净、git log -1 看是否 82a57d2 或其后续提交
2) 立即跑一遍基线验证确认环境正常：
   validate_intro.lua、validate_shop_wheel.lua、validate_shop_mobile.lua、validate_economy.lua、validate_movement.lua（参数用上面模板，shot=1000/frames=1080/timeout=60）
   再按改动范围选跑 validate_ui_modes / validate_bp / validate_help / validate_dpr_menu / validate_solo / validate_pause / validate_skills / validate_hat_skins / validate_team_outline / validate_attract / validate_resilience / validate_touch / validate_input / validate_balance
3) 有失败先修到全绿再改新需求；把实测数字报给用户

【模块地图（改哪看哪）】
- 数值/配置：scripts/config/Settings.lua（Economy/Wheel/Skins/Characters/Textures/IntroFx/PixelFx）；文案：scripts/config/Text.lua
- 存档/经济逻辑：scripts/core/Profile.lua；资源加载：scripts/core/SpriteCache.lua（新贴图必须 Prewarm，否则永不就绪）
- 玩法权威：scripts/game/Entities.lua、Sim.lua（单机/联机共用）；AI：Bot.lua
- 渲染纯表现层：scripts/game/View.lua（像素世界、入场演出 StartIntro/GetIntroState/GetIntroFocusX/FollowCamera、外置闪光 DrawSkinSparkle）
- 界面：scripts/ui/Menu.lua（主界面/BP/商店/转盘/帮助/匹配；ApplyDensity/ApplyShopDensity/ApplyTopBars）；HUD：scripts/ui/Hud.lua（教程提示/结算）
- 单机宿主：scripts/network/Standalone.lua；联机：network/Server.lua、Client.lua、Shared.lua（协议 v3）、Matchmaking.lua
- 美术生成器：assets/generators/gen_*.py（Python+Pillow，幂等，自动写 .meta）；像素规范见 TEAM_GUIDE.md 第 3 节
- 验证脚本：scripts/validate_*.lua，每个带同名 .meta；新增脚本/生成器/图片都要补 .meta 才能入库

【已知坑（务必避开）】
- Lua 单个函数/文件顶层 local 上限 200：Menu.lua 已约 192，加 local 前先数；View.lua 的 IntroOffsetFor 用前向声明 local IntroOffsetFor（定义在文件后部），不要再写成 local function
- UI 库 flexWrap 网格会误报 children 宽度溢出：网格容器设 allowOverflow=true；标签给 SetLabelFont 后不要再设固定 height，用 whiteSpace="nowrap"+flexShrink=0
- 验证截图帧太早（<1000）会截到 bootstrap 黑屏；shot 后至少再跑 3 帧
- 日志/输出目录：.tmp/log_*.txt、.tmp/val_*.json、.tmp/shot_*.png；看截图前把图片复制到 D:/Unity Project/My project (2)/.tmp_view/ 再用 ![](.tmp_view/xxx.png) 展示
- 美术改图后要重跑 gen_team_outlines.py（描边）、gen_ui.py（头像）、必要时 gen_hats.py；付费皮肤必须纯换色（逐像素 alpha 与经典一致），外置闪光不烘进图集
- 改动任何共享行为都要同步更新对应 validate 断言（不要为了让测试过而放宽断言，要改到真实行为正确）

【交付纪律】
- 每次改动流程：小步改 → 跑相关 validate（report PASS、0 警告、0 错误）→ 看截图 → 更新 CHANGELOG.md 顶部 + HANDOFF.md 第 2 节 + GOAL.md 当前基线 → git commit
- 推送：git push origin main；若被 non-fast-forward 拒绝，先 git fetch origin && git rebase origin/main 再 push；之后 git push github main（rebase 后用 --force-with-lease，绝不直接 --force）。push 前如用户未明确授权，先问。
- 汇报口径：简体中文、结论先行、附实测数字/截图文件名；不说「应该可以」，只说跑过什么、结果是什么
- 用户风格：节奏快、讨厌空话和拖延，直接给结果与可复制命令

【用户明确要求时立即执行，不要反问已能从文档确认的信息】
```
