# 新手参与指南 —《雪帽大作战》

> 面向第一次参与开发的人：**安装 → 亲自玩 → 把反馈交给 AI → AI 修改并验证**。
> 全程不用自己写代码，照抄下面的提示词就行。

## 0. 需要准备什么

1. 一台 Windows / Mac 电脑。
2. 一个能执行命令、能联网改代码的 AI 工具（WorkBuddy、Cursor、Claude Code、Codex、Trae 等任选其一）。
3. Node.js 20 或更新版本（不确定有没有装？直接让 AI 检查：`node -v`，没有它会帮你装）。
4. 不需要 GitHub 账号也能下载（仓库是公开的）；想自己收藏/提 PR 再注册。

---

## 1. 把仓库地址发给 AI，让它把游戏跑起来

**仓库地址（GitHub）**

```
https://github.com/Assassin0740/SantaHat.git
```

打开你的 AI 工具，新建一个空的工作目录，把下面这段**整段复制**发给它：

```
请克隆这个游戏仓库并在本地跑起来给我玩：
https://github.com/Assassin0740/SantaHat.git

这是一个 TapTap 制造工程（UrhoX + Lua 5.4），仓库根目录有 HANDOFF.md（交接文档）和 AGENTS.md。
请按顺序做：
1) 把仓库克隆到当前目录；
2) 检查 Node.js 和 taptap-maker CLI（没有就装：npm i -g @taptap/maker，或按 HANDOFF.md 第 3 节）；
3) 读 HANDOFF.md，按里面的方式启动本地预览窗口；
4) 启动成功后告诉我：点哪里开始玩、怎么操作、玩完怎么把反馈给你。
```

如果 AI 卡住了，把这两句补充发给它：

- `先读仓库根目录的 HANDOFF.md 和 AGENTS.md，里面有预览和验证命令。`
- `启动本地预览：taptap-maker preview start --target-dir "<仓库绝对路径>"；不行就用 taptap-maker console open --target-dir "<仓库绝对路径>" 打开制造工作台再点预览；再不行你查 taptap-maker --help。`

**手动命令（备用，电脑已装 Node.js）：**

```bash
git clone https://github.com/Assassin0740/SantaHat.git
cd SantaHat
npx -y --package @taptap/maker@0.0.43 taptap-maker preview start --target-dir .
```

> 首次运行终端可能会提示用 TapTap 账号登录/授权，按提示操作即可（账号自己注册，不要把密码发给 AI）。
> 窗口没弹出来时：改用 `taptap-maker console open --target-dir .` 打开 TapTap 制造工作台，在里面点「预览 / 运行」；也可以让 AI 读终端报错帮你处理。

---

## 2. 亲自玩一局

- **菜单**：选角色 → 可点「AI 难度」切简单/普通/困难 → 点「开始对局」。
- **阵营**：你是 **蓝方**（本地玩家），带 2 个蓝方 AI 队友，对抗 3 个红方 AI。
- **操作**：
  - 移动：`A` / `D`（或 `←` / `→`）
  - 跳跃：`空格`
  - 蓄力投掷雪球：按住 `J`，蓄力时用**鼠标指向**瞄准，松开 `J` 投出
  - 捡帽子：走到帽子旁边会自动捡起、背在背上
- **规则**：
  - 把帽子背回自家（蓝方）基地入库得分；**背得越多跑得越慢**；
  - 雪球打中对手会把他打晕、并打掉他背上的帽子；
  - 单局 90 秒，时间到比分高的一方获胜；
  - 把场上所有帽子都收进自家基地，直接获胜；
  - 平局进入 20 秒加时，场上会刷**金色帽子**，抢到并入库者胜。

建议至少玩 **2 局**：第一局熟悉操作；第二局换角色/难度，故意试试跳跃、蓄力、被打、捡帽。

---

## 3. 把你的感受反馈给 AI（最重要的一步）

玩完直接对**同一个 AI** 说（把例子改成你的真实感受，一次 3～5 条最有效）：

```
我刚玩了两局，下面是我的真实体验，请逐条整理并修复：
1) 【操作/手感】……例如：蓄力时鼠标瞄准的方向和我感觉的不一致，球总往偏上飞
2) 【AI】……例如：红方 AI 太笨/太强，经常挤在……
3) 【平衡】……例如：某个角色太强/太弱，理由……
4) 【画面/界面】……例如：某处字看不清、某特效太花
5) 【想要的新东西】……

要求：
- 先读 HANDOFF.md 了解项目结构和已知问题；
- 每改完一项，用 HANDOFF.md 里的 taptap-maker preview validate 命令实测回归，把日志/结果数据告诉我；
- 改完重启预览让我再玩一遍确认。
```

**反馈小技巧**

- 说清四件事：**在哪、做了什么、以为会发生什么、实际发生了什么**。
- 有截图/录屏最好（游戏窗口截屏发给 AI 即可）。
- 先说影响最大的 3～5 条，改完再提下一批。
- AI 改完后让它**重启预览**（`taptap-maker preview refresh --target-dir <路径>`，或重新 `preview start`），再玩一遍确认才算修好。
- 保存进度：可以让 AI 在本地 `git commit`；**push 到 GitHub 或 TapTap 制造仓库之前，先问仓库主人**。

---

## 4. 想加新素材？去 Unity 免费资源里找

这个游戏的冬夜背景就来自 Unity Asset Store 的免费包 **"Free 4k Parallax Vector Backgrounds / Winter"**（作者 CodeRedCat）。你也可以找更多免费素材：

### 方式 A：网页逛（最直观）

1. 打开 <https://assetstore.unity.com>（免费注册 / 登录 Unity ID）。
2. 价格筛选 **Free（免费）**，分类选 2D → Backgrounds / Sprites / Characters / Particles 等。
3. 看上的点 **Add to My Assets**，之后就能下载。
4. **授权注意**：免费包也有各自的 License（页面上能看到），用之前确认允许你怎么用；**不要把原始素材包直接再传到公开仓库**，改过/烘焙进游戏用一般没问题。

### 方式 B：让 AI 用 Unity CLI 直接搜、直接下

工位上已装 Unity CLI（1.3.0，通过 `winget install --id Unity.CLI --exact` 安装），AI 可以照 `HANDOFF.md` 第 3 节操作。把下面这段发给 AI：

```
请用 unity assetlibrary 在免费 Asset Store 里搜索 "<关键词，如 pixel winter background / pixel art character>"，
筛选可免费商用的 2D/像素素材，下载后放到 assets/ 下，并接入这个游戏的像素风。
Unity CLI 的安装/登录命令见 HANDOFF.md 第 3 节；如果需要我亲自登录授权，告诉我具体要敲什么命令。
```

**注意**：本游戏是**像素风**，请优先挑像素素材（Pixel Art、16×16 / 32×32 之类）；写实/3D 风格素材放进去会不搭。素材接入后同样要用验证命令跑一遍。

---

## 5. 安全与协作提醒

- **不要**把你的账号密码、TapTap 临时 token 发给 AI 或别人；给仓库地址就够了。
- 不要 `git push --force`；不要擅自覆盖别人改的代码。
- AI 说「修好了」不算数：让它跑 `HANDOFF.md` 里的 `taptap-maker preview validate ...` 并把结果贴给你。
- 最常踩的坑（HANDOFF.md 里有详细记录）：
  - `.project/settings.json` 保持 `multiplayer.enabled = true`，validate 要带 `--network`；
  - `--entry` 只写 `validate_solo.lua` 这类脚本名，不要带 `scripts/`；
  - 要截图必须用 `--mode both` 并指定 `--screenshot-frame`；
  - 不要直接运行 `UrhoXRuntime.exe`，一律用 `taptap-maker` 启动。

---

## 6. 最短版（直接转发）

```
1. 把 https://github.com/Assassin0740/SantaHat.git 发给你的 AI，说：
   「克隆它，读 HANDOFF.md，装好 Node.js 和 taptap-maker，启动本地预览让我玩。」
2. 玩两局：WASD 移动、空格跳、按住 J 鼠标瞄准松手扔雪球；把帽子背回蓝方基地得分。
3. 玩完把感受告诉 AI：「我刚玩了，这条体验是……请读 HANDOFF.md 后逐条修，并用 taptap-maker preview validate 实测后告诉我结果。」
4. 想加素材：逛 https://assetstore.unity.com 选 Free，或让 AI 用 unity assetlibrary 下载免费像素素材。
```
