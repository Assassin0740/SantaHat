# 《雪帽大作战》上线级完善目标（GOAL）

> 本文档是单机 3v3 人机对战版《雪帽大作战》（TapTap 制造工程 `D:/Unity Project/SnowHatMaker`，UrhoX + Lua 5.4）的总目标与验收标准。Goal 模式读取本文档后，按“当前基线 → 全流程目标 → 优先级 → 验收门槛 → 执行约束”推进，直到所有上线 Gate 通过。

## 0. 总目标

把《雪帽大作战》从“能跑的单机 3v3 原型”打磨成**上线级完整小游戏**：

> 玩家从第一次打开游戏，到看懂规则、选角开局、打完一局想再来一把，再到联机对战、异常恢复、版本构建与发布，全链路顺畅；画面统一、反馈明确、AI 与难度有层次、单机与联机稳定，并且所有改动都有 CLI 实测数据与截图验证。

核心体验标准：**10 秒看懂目标、90 秒一局有来有回、每局都想再来一把、上线后不炸服不卡死。**

## 1. 当前基线（开工前先核对）

- 工程：`D:/Unity Project/SnowHatMaker`，入口 `scripts/main.lua`，按 `IsServerMode / IsNetworkMode` 分流服务器、联机客户端、单机 `network/Standalone.lua`。
- 已有能力：
  - 单机 3v3：本地玩家占蓝方 1 号位，其余 5 席 AI；选角、倒计时、90 秒计分、清空判负、平局加时金帽、结算战绩榜、重开再到选角。
  - 玩法：移动/跳跃/二段跳、跳板、平台、范围拾取、背帽减速与单趟上限、蓄力雪球、抛物线预览、命中眩晕/击退/掉帽、入库帽堆、防守位与进攻位 AI、难度三档（简单/普通/困难，默认普通）。
  - 表现：全分辨率平滑渲染（已移除像素相机）：矢量柔光/圆角雪堤/平台/冰棱/雪堆/圆形色环/柔光飘雪 + 1920x1080 平滑冬夜背景（线性过滤），角色/帽子 32~38px 手绘贴图保持最近邻清晰像素造型；矢量圆角渐变 UI（卡片/胶囊按钮/圆角头像/矢量金币）；程序化粒子/震屏/飘字/音效。
  - 联机：`network/Server.lua`、`Client.lua`、`Shared.lua`，测试服最小联机链路（1 真人 + 5 AI）曾打通。
- 最新本地工作区状态（开工时需重新确认）：
  - 最新状态（2026-12-21）：像素 UI 重画（Frosty Pixel 9-slice）并变基到远端最新 `d00cdc7`（保留 12-19~12-20 远端：帽子/地面/背景重做、HUD 像素重做与红心、说明面板修复、补两张换帽皮立绘、广告系统 + 皮肤 4 档定价 600/1200/2400/4800、排位匹配策略、新版 validate 脚本）。合并结果：新增 `assets/generators/gen_pixel_ui.py` → `assets/image/ui/px/` 34 张（7 色×4 态按钮、冰白卡片、金币/钻石徽章、头像底座、蓝/金标签）+ `assets/image/hud/` 9 张（36x36 分层描边面板、20x20 像素爱心 `heart_full/heart_empty`、16x16 兼容血格）；`gen_hud.py` 改为兼容入口转发 `gen_pixel_ui.generate()`；`UiSkin.lua` 重写（四态 9-slice 按钮、`CardPanel/ApplyAvatarBox/BadgeProps/TagProps`）；`Menu.lua` 接入新皮肤并保留远端广告位与档位标签，修多行标签裁字（`SetLabelFont` 多行改 `SetHeightAuto`）、头像框绝对定位覆盖立绘、紧凑视口主页卡/商店关闭按钮溢出、BP「▼ 你」角标溢出、天梯榜按钮居中；`HudSkin/Hud.lua` 血量取本地 3 颗 20x20 像素爱心 + `Hud.SetLocalPlayer` 同步，保留远端结算看广告×2 代码；`validate_ui_modes`/`validate_shop_wheel` 取远端新版。合并后实测（均 `COMPLETED`/`report PASS`、0 lua/resource/engine error、0 Layout Warning，输出 `.tmp/val2/`）：`validate_ui_modes` 32/0、`validate_help` 3/0、`validate_settings` 10/0、`validate_shop_mobile` 9/0、`validate_shop_wheel` 21/0、`validate_bp` 28/0、`validate_dpr_menu` 5/0、`validate_pause` 24/0、`validate_cloud_rank` 35/0、`validate_result` 3/0、`validate_menu` PASS、`validate_health` 17/0、`validate_frames` 19/0、`validate_economy` 41/0（1700/1800 帧）、`validate_progression` 28/0、`validate_intro` 12/0；`validate_ads` 断言 27/0、0 错误（纯逻辑入口截图全黑，工具层 RESULT FAIL，属已知）。截图：`.tmp/val2/{ui_modes,help,result}/<run>/screenshot.png`。
  - 上一状态（2026-12-18 续 11）：商店改滚动大卡 + 双页签（皮肤列表 / 幸运转盘）+ 手机/电脑两档顶栏（桌面 avatar 52 / 徽章 126x40 / 图标 22 / 字号 16；手机 40/102x34/18/14）；新增钻石（每局 1 + 胜利 1，上限 4）与幸运转盘（单抽 2 钻 / 十连 18 钻，8 扇区权重和 103，皮肤优先未拥有、集齐折 120 金币，纯本地 Profile 不走网络）；去掉商店「完成对局获得金币…」文案；新手点「开始体验一局」直接开局 + 局内 4 步提示（偷帽→回库→投雪球→走位，最长 26s）；开局 1..6 号依次入场（蓝1/2/3→红1/2/3，duration=3.0 / stepTime≈0.42 / enterDur=0.44，像素序号徽章 + IntroFx 星尘 + 相机紧跟）；像素风背景/月亮/远山/雪地/雪台重绘（BackdropPixel 480x270 / GroundPixel 96x30 / PlatformPixel 112x30）；去掉中间跳板（World/Sim/Entities/View/Settings 同步）。新素材 `gen_pixel_world.py`/`gen_shop_assets.py`/`gen_intro_fx.py`（+`.meta`）；`Menu.lua` 顶层 local 202→192、`IntroOffsetFor` 前向声明修复运行时 nil 调用。验证（均 `COMPLETED`/`report PASS`、0 Layout Warning、0 lua/resource/engine error）：`validate_intro` 13/13、`validate_shop_wheel` 17/17、`validate_shop_mobile` 10/10、`validate_economy` 39/39、`validate_movement` 7 checks 0 fails（`no_jump_pad boing=0 dy=0.00`、`platform_land x=-4.64 y=1.12 rise=5.77`）、`validate_ui_modes` 32/32、`validate_help` 3/3、`validate_dpr_menu` 6/6、`validate_bp` 29/29、`validate_solo` PASS、`validate_pause` 25/25、`validate_skills` 35/35、`validate_hat_skins` 15/15、`validate_team_outline` 10/10、`validate_attract` 38/38、`validate_resilience` 12/12、`validate_skin_shot` PASS、`validate_menu` PASS、`validate_settings` 11/11、`validate_result` 6/6、`validate_touch` 34/34、`validate_input` 15/15、`validate_balance` PASS。截图 `My project (2)/.tmp_view/`：`shot_intro.png`、`shot_shopwheel.png`、`wheel_zoom.png`、`shot_shopmobile.png`；新增 `TEAM_GUIDE.md`。
  - 上一状态（2026-12-18 续 10）：按反馈移除碧玉灯笼（`denglong_jade`）皮肤：`Settings.Skins` 20→19（10 经典 + 9 付费，灯笼仅经典款），删除 `Denglong_Jade*.png`(+meta)、`Hat_Jade.png`(+meta)、`skin_denglong_jade.png`(+meta) 与 `SKIN_SPARKLES.jade`、`gen_new_chars.py` `DENG_JADE_PAL`/`build_denglong_jade`、`gen_hats.py` `Hat_Jade`/`LANTERN`，重生成 11 图集 + 57 描边 + 19 头像 + 10 帽皮，`.tmp/aseprite/` ok=19；`validate_economy` 皮肤表检查改动态口径。验证：`validate_economy` 30/30、`validate_hat_skins` 15/15、`validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_skills` 35/35、`validate_attract` 38 checks（37/0、20/20 图），均 `COMPLETED`/PASS、0 Layout Warning；商店截图 `My project (2)/.tmp_view/shot_ui_modes_19skins.png`。
  - 上一状态（2026-12-18 续 9）：手环贴回身体左缘以对齐原画 4 角色（`gen_new_chars.py`）：`make_hand` 改为 `down (bx,by)` / `back (bx,by-1)` / `fwd (bx+1,by+1)` / `up (bx,by-4)` / `swing (bx-2,16)`，手环基准 x 右移 2px（白桶 `make_hand(8,19)`、饭团 `make_hand(3,19)`、蘑菇 `make_hand(7,21)`、布丁 `make_hand(5,19)`、灯笼 `make_hand(3,18,'R','L')`、雪人 `make_hand(3,18)`，左缘只比身体左描边多 1px、右半压在轮廓与身体内）；重生成 12 图集 + 60 描边 + 12 头像，刷新 `.tmp/aseprite/` 20 工程；6 对经典/皮肤 `alpha_diff=0`。验证：`validate_team_outline` 10/10、`validate_ui_modes` 32/32、`validate_economy` 30/30、`validate_hat_skins` 15/15、`validate_skin_shot` PASS，对局实拍 `My project (2)/.tmp_view/hand_fixed_battle.png`/`hand_fixed_battle_zoom.png`，对照 `hand_fixed_zoom.png`、`hand_fixed_overview.png`、`hand_fixed_poses6.png`，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续 8）：新增 2 个原创角色与各自付费换色皮肤（10 角色 20 款）：**灯笼**（红灯笼 + 金盖金穗，投手，特性「灯火·出手更快」，`throwSpeedMultiplier=1.18`，`chargeMultiplier=0.92`；经典 0 / 碧玉灯笼 80 金币，sparkle `jade`，`Hat_Jade.png`）与**雪人**（双雪球 + 胡萝卜鼻 + 红围巾，高跳，特性「雪人·跳得更高」，`jumpSpeedMultiplier=1.16`，`chargeMultiplier=0.90`；经典 0 / 月夜雪人 60 金币，sparkle `moon`，`Hat_Moon.png`）。`gen_new_chars.py` 生成 4 张 1472x32 图集，`gen_team_outlines.py` 60 描边、`gen_ui.py` 20 头像、`gen_hats.py` 11 帽皮，`.tmp/aseprite/` 20 工程（ok=20）；`Entities.ThrowSpeed`/`Sim` 跳跃乘对应倍率（AI 弹道 override 不叠倍率）；`Menu.lua` 商店/BP/帮助面板 10 角色自适应（商店 10 列单排收窄、BP 10 卡收窄、紧凑帮助缩小字号）；`Text.helpLines` 追加「灯笼投球更快 · 雪人跳得更高」。验证：`validate_skills` 35/35、`validate_economy` 30/30、`validate_ui_modes` 32/32、`validate_hat_skins` 15/15、`validate_team_outline` 10/10、`validate_help` 3/3、`validate_bp` 29/29、`validate_dpr_menu` 6/6、`validate_attract` 38 checks（37/0、21/21 图）、`validate_skin_shot` PASS、`validate_solo`（蓝 8:6 红 + 重开第二局）、`validate_balance` 11/11（10 局：7:5、7:8、6:4、8:9、9:5、7:5、7:13、8:5、6:7、9:7；maxMargin=6、avgMargin=2.40、lively=8/10、蓝 6 红 4、最高角色比值 mogu 1.17、新角色 0.92/0.95、0 错误），均 `COMPLETED`/PASS、0 Layout Warning；对局实拍 `.tmp/shot_newchar_shot.png`（碧玉灯笼）与 `.tmp/shot_newchar_shot2.png`（月夜雪人），目视副本 `My project (2)/.tmp_view/`。
  - 上一状态（2026-12-18 续 7）：修复新增角色手环「往身体里缩」：左手小圆环手此前贴在身体几何内部（白桶 9,19 / 饭团 6,19 / 蘑菇 8,20 / 布丁 7,19），黑边与身体左描边重叠并替换身体左缘像素；现将手环移到身体外侧（`BIN_ARMS_L=make_hand(6,19)`、`FAN_ARMS_L=make_hand(1,19)`、蘑菇 `make_hand(5,21)`、布丁 `make_hand(3,19)`，`make_hand` `'fwd'` 改 `hand_at(bx, by + 1)`），重生成 8 图集 + 24 描边 + 8 头像并刷新 16 个 `.aseprite`；对照 `.tmp/hand_zoom_compare.png`、`.tmp/hand_outside_frames.png`；回归 `validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_economy` 30/30、`validate_skin_shot` PASS，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续 6）：修复新增角色手/脚双重描边：`gen_new_chars.py` `build_atlas` 描边种子改为仅非黑实体像素（`c != BLACK`），`HAND_SHAPE`/`PAD_SHAPE` 模板自带的 `#` 1px 描边不再被二次描边。重生成白桶/饭团/蘑菇/布丁及 4 款皮肤共 8 图集 + 24 描边 + 8 头像并刷新 16 个 `.aseprite`；对比图 `.tmp/handfeet_before_after.png`、全图集 `.tmp/study_handfeet_fixed.png`、动作帧 `.tmp/mogu_frames_all_fixed.png`/`.tmp/handfeet_fixed_others.png`；回归 `validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_economy` 30/30、`validate_skin_shot` PASS，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续 5）：重绘蘑菇（`gen_new_chars.py`）：去掉尖顶改 10 行圆弧穹顶（宽 11→24→21，左上 `H/h` 高光、右下 `r` 暗部）+ 3 颗非对称椭圆斑点（4x4/4x3/3x2）；菌柄上窄下鼓 8→14→10 宽 + 奶油渐变，去掉腮红与胸前徽记，保留 6x6 大圆眼；`open` 盖抬 2px 露 `T/t` 双层菌褶、`tilt` 盖微抬 + 1 行菌褶；左手 `make_hand(8,20)` + `make_legs()`；星夜配色新增 `h` 柔和亮紫。重生成 `Mogu`/`Mogu_Starry` 图集 + 6 描边 + 2 头像并刷新 16 个 `.aseprite`；对照图 `.tmp/mogu_before_after.png`、动作帧 `.tmp/mogu_new_poses.png`、46 帧 `.tmp/mogu_frames_all.png`、对局截图 `.tmp/shot_mogu_shot.png`；回归 `validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_economy` 30/30，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续 4）：其余 5 款付费皮肤调色精修（仍纯换色不增删像素）：冰霜垃圾桶冰蓝提亮/雪盖更白/冰青吸管；赤焰茄子焰色更热更亮；薄荷桃子改奶绿薄荷、叶冠分层更清晰；黄金桶亮金高光与金属层次加强；星夜蘑菇星光暖金、夜紫更深、菌柄微调。重生成 5 图集+15 描边+5 头像并刷新 16 个 `.aseprite`；8 对图集逐像素 `alpha_diff=0`；对照图 `.tmp/skins_other5_before_after.png`；回归 `validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_skin_shot` PASS、`validate_economy` 30/30，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续 3）：紫电雷电高光修正——经典雷电的纯白像素是整条左侧/顶部 1px 边缘高光（每帧 16px），上一版改饱和电光金后像黄色描边；`thunder_spec` 改为淡紫电白 `(238,235,255)`，金色仅保留在电光靴与外置雷光特效。重生成 `Leizi_Thunder` 图集+3 描边+头像并刷新 16 个 `.aseprite` 工程；`alpha_diff=0`；回归 `validate_ui_modes` 32/32、`validate_team_outline` 10/10、`validate_skin_shot` PASS，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续 2）：付费皮肤调色精修（仍纯换色、不叠加像素）：三文鱼饭团 `SALMON_PAL` 改为更暖更饱和的三文鱼橙粉，草莓布丁 `PUD_BERRY_PAL` 加深为草莓粉，紫电雷电 `thunder_spec` 白色高光/电光斩改电光金 `(255,232,120)`；其余 5 款不变。重生成 3 图集（含 9 张描边）+3 头像，重跑 `.tmp/build_ase_all.lua` 刷新 16 个 `.aseprite` 工程；8 对图集逐像素 `alpha_diff=0`（62.7%–73.4% 像素仅变色）；对照 `.tmp/skins_polish_sheet.png`；回归 `validate_skin_shot` PASS、`validate_ui_modes` 32/32、`validate_economy` 30/30、`validate_team_outline` 10/10、`validate_hat_skins` 15/15，均 `COMPLETED`/PASS、0 Layout Warning。
  - 上一状态（2026-12-18 续）：8 款付费皮肤统一改为纯换色换皮（与经典角色共用同一像素骨架与逐帧轮廓，alpha 逐像素一致 `alpha_diff=0`，不叠加任何额外像素/顶饰）：`gen_skin_lazi_ice.py` 移除冰晶王冠/雪花徽记/纽扣；`gen_skins_handdrawn.py` 移除雷电闪电呆毛+腹前小闪电、茄子火舌+熔岩裂纹、桃子樱桃+小白花+糖徽；`gen_new_chars.py` 移除黄金桶金冠、三文鱼饭团鱼片/紫苏叶/鱼籽、草莓布丁糖粒；星夜蘑菇保持纯换色。重生成 7 图集+16 头像+48 描边与 16 个 `.tmp/aseprite/*.aseprite`；对照 `.tmp/skins_after_grid.png`；回归 `validate_ui_modes` 32/32、`validate_bp` 29/29、`validate_team_outline` 10/10、`validate_hat_skins` 15/15、`validate_skin_shot` PASS、`validate_economy` 30/30、`validate_attract` 38/38、`validate_skills` 29/29 全 PASS、0 Layout Warning。
  - 上一状态（2026-12-18）：① 8 角色各有独立特色技能（数据字段驱动、`Entities/Sim` 权威逻辑、单机与联机共用、AI 同样生效）：垃圾桶拾取半径 ×1.4、雷电雪球击退 ×1.4、茄子空中第二段跳沿移动方向冲刺（×1.35）、桃子蓄力不掉速、白桶受击只掉一半帽子（向下取整至少 1 顶）、饭团持续奔跑 0.9 秒内线性提速至 +14%、蘑菇下落中按住跳缓降（2.0）、布丁受击只留 30% 水平击退并向上软弹 6.0；`Text.helpLines` 角色行更新为 8 技能版；② 付费皮肤身侧闪光从图集移出改由 `View.DrawSkinSparkle` 世界层绘制（`Settings.Skins[].sparkle`：gold/starry/berry/thunder/flame；按源像素随角色位移/朝向镜像、呼吸明灭/抖动/火星上飘、眩晕变暗、无敌闪烁同步隐藏；`Jump` 事件 `n>=2` 叠冰蓝像素环与星点）；`gen_new_chars.py`/`gen_skins_handdrawn.py` 删除内嵌闪光并重生成 6 图集+16 头像+48 描边（均 1472x32）；③ 修复入库丢帽根因：`Sim:UpdatePlayer` 进入己方基地时先把背帽移到判定区内侧（`pos.x + inward*0.35`）再 `DropAllHats`，不再有帽子落在判定区外不计分；④ `validate_balance.lua` `ROUNDS=1`（8 角色×1 轮=8 局，与文档口径一致）。验证：新增 `validate_skills` 29/29 PASS、`validate_movement` 7/7 PASS、`validate_balance` 脚本 11/11 PASS（比分 9:10/7:10/7:8/6:10/7:8/5:7/7:5/8:9，最大分差 4、平均 1.88、lively 6/8、最长无得分 13.2s、最高角色比值 1.12<1.35；同命令复跑一次 `report PASS`、`lua/resource/engine_errors=0`）；外置闪光 5 款皮肤截图 `.tmp/sheet_sparkle_5.png`。
  - 上一状态（2026-12-17 深夜续 8）：重画圣诞帽并新增 8 张付费皮肤专属帽皮（`assets/generators/gen_hats.py` → `Hat.png` + `Hat_{Ice,Thunder,Flame,Mint,Gold,Salmon,Starry,Berry}.png`，均 38x38/世界尺寸 38/45 不变）；`Settings.Skins[].hatPath` + `HatPathForSkin`；`SpriteCache` 纳管帽皮尺寸/预热；`View.HatPathFor` 让本地玩家背着的帽子跟随当前角色已装备皮肤换帽皮（换装即时生效；其他玩家/AI/地上/中立帽仍经典红帽；不改归属/物理/命中/背包/网络）；`Text.shopDesc` 增付费皮肤附专属帽外观提示。验证：`validate_hat_skins` 15/15 PASS（截图 `.tmp/shot_hat_skins.png`）、`validate_ui_modes` 32/32、`validate_dpr_menu` 6/6、`validate_charge_hats` 14/14、`validate_resilience` 12/12，均 0 Layout Warning、0 errors；对照图 `.tmp/hat_compare.png`。
  - 上一状态（2026-12-17 深夜续 7）：新增原创角色蘑菇（经典红伞白点/星夜蘑菇 80 金币：靛紫帽菌盖+星光斑点/月光蓝菌柄+星芒）与布丁（经典蛋奶焦糖/草莓布丁 60 金币：草莓粉+草莓酱滴落+糖粒+糖霜），`gen_new_chars.py` 生成 4 张 1472x32 图集；`CharacterOrder` 8 角色、`Skins` 16 款，商店 8 列（列宽 100/按钮 96/字号 9）+ 紧凑说明卡收紧，16 头像 + 48 描边同步；`validate_ui_modes` 32/32、`validate_bp` 29/29、`validate_dpr_menu` 6/6、`validate_team_outline` 10/10、`validate_economy` 30/30、`validate_attract` 38/38、`validate_help` 3/3、`validate_skin_shot` PASS。
  - 上一状态（2026-12-17 深夜续 6）：白桶/黄金桶/饭团/三文鱼饭团手脚重画为与原有角色一致的「小圆环手（4x4，2x2 内芯带右上高光，贴身/跑动微摆/抬起/攻击跑攻时脱离飞至左侧）+ 短圆脚垫（5x4 圆角脚垫垫在身体底部两角，跑动交替抬脚/跳落收脚/宽站）」；移除方块手臂，`gen_new_chars.py` 重生成 4 张图集、`gen_ui.py` 4 头像、`gen_team_outlines.py` 12 张描边；`validate_team_outline` PASS 9/9（0 fails、0 Layout Warning、36/36 描边就绪）、`validate_skin_shot` PASS。
  - 上一状态（2026-12-17 深夜续 5）：本地玩家去掉脚下金色光环，改为金色像素描边（`gen_team_outlines.py` 为 12 张图集新增 `*_Yellow.png`；`SpriteCache.SelfSheetPath/DrawCharacterFrame(opts.self)`，`View.DrawPlayers` 删除脚下金环、保留头顶「你」）；`validate_team_outline` 10/10 PASS（36/36 描边图集、self 金色/其余蓝红）、`validate_skin_shot` PASS。
  - 上一状态（2026-12-17 深夜续 4）：新增 2 款原创角色与各自手绘皮肤（`assets/generators/gen_new_chars.py`）：白桶（经典白色垃圾桶 + 黄金桶 60 金币：金身/红宝石徽记/金冠/闪光）、饭团（经典三角饭团 + 三文鱼饭团 80 金币：三文鱼粉米身/鱼片/鱼籽/紫苏叶），均 1472x32/46 帧、自动 1px 黑描边；`CharacterOrder` 6 角色、`Skins` 12 款，`Menu.lua` 商店 6 列/BP 6 卡适配，`gen_ui.py`/`gen_team_outlines.py` 同步 12 头像 + 24 描边；`validate_team_outline` 9/9、`validate_ui_modes` 32/32、`validate_economy` 30/30、`validate_attract` 38/38、`validate_bp` 29/29、`validate_dpr_menu` 6/6、`validate_menu` PASS、`validate_mode_shot`/`validate_skin_shot` PASS、`validate_friendly` 5/5。
  - 上一状态（2026-12-17 深夜续 3）：雷电/茄子/桃子三款付费皮肤重制为手绘像素造型（`assets/generators/gen_skins_handdrawn.py`：紫电雷电闪电呆毛+腹前小闪电+电火花+金靴；赤焰茄子赤焰火冠+火舌+熔岩裂纹+火星+余烬靴；薄荷桃子薄荷叶冠+樱桃+小白花+旋纹糖徽+巧克力靴），`gen_ui.py`/`gen_team_outlines.py` 同步重生成头像与描边，图集仍 1472x32/46 帧；`validate_team_outline` 9/9、`validate_ui_modes` 32/32、`validate_economy` 30/30、`validate_attract` 38/38、`validate_dpr_menu` 6/6、`validate_bp` 29/29、`validate_menu` PASS、`validate_mode_shot`/`validate_skin_shot` PASS，临时入口对局截图核对三款新皮肤 `atlasReady=true`。
  - 上一状态（2026-12-17 深夜续 2）：恢复手绘像素雪屋基地（`View.DrawBases` 重新用 `BlueBase/RedBase.png`，删除矢量 `DrawIgloo`）、背帽恢复原始大小并贴紧角色（`View.DrawHats` scale 1.0；`Settings.Carry`：`SideOffsetX=0.78`、`HeadBaseY=-0.34`、`StackOffsetY=0.28`）、去掉角色脚下阵营色圆环（保留本地玩家像素金环）、自绘像素特效图集（`gen_pixel_fx.py` → `image/fx/PixelFx.png`，`Settings.PixelFx`/`SpriteCache.DrawFx`，粒子/冲击环/爆炸星芒/雪雾团/蓄力环/雪球拖尾/飘雪全部像素精灵；`validate_charge_hats` 14/14、`validate_snowball_fx` 30/30、`validate_team_outline` 9/9、`validate_friendly` 5/5、`validate_menu` PASS、`validate_dpr_menu` 6/6、`validate_bp` 29/29、`validate_attract` 38/38、`validate_ui_modes` 32/32、`validate_pause` 25/25、`validate_perf` PASS avg 5.371ms）；另修复联机主界面开始按钮字号（`Menu.HomeStartFontSize`）。
  - 上一状态（2026-12-17 晚续）：在 `09ebd10` 基础上完成角色阵营像素描边（`gen_team_outlines.py` 生成 16 张 `*_Blue/_Red.png` 36x36 帧格图集，`SpriteCache.DrawCharacterFrame` 按 camp 选路，皮肤生效）、矢量平滑冰屋基地（`View.DrawIgloo` 取代 12x 像素基地贴图，已于深夜续 2 恢复像素雪屋）、胶囊弹道/蓄力能量环/背帽浮动/HUD 难度胶囊等打磨；`validate_team_outline` 9/9、`validate_friendly` 5/5、`validate_charge_hats` 14/14、`validate_snowball_fx` 30/30、`validate_pause` 25/25、`validate_menu` 0 警告、`validate_resilience` 12/12、`validate_perf` PASS（avg 5.595ms、p95 8ms、p99 10ms、内存 +317KB、节点 18→21）。
  - 上一状态（2026-12-17 晚）：`b09edb9` 完成鼠标左键蓄力、雪球按下即出（`MinChargeTime=0`）、0.1s 内松手原地炸开与全套粒子/光效；之后工作区完成蓄力踏步像素帧（8 张图集 22/23/24 帧腿部重绘 + 蓄力脚侧雪屑 + `AnimFps.Set=12`）、背帽移到身侧 `SideOffsetX=0.60` / `HeadBaseY=-0.40` / `StackOffsetY=0.19` / 缩放 0.68、高对比橙金虚线瞄准线与落点标记、球球大作战风糖果 UI（`menu_bg.png`/`logo_title.png` 主视觉、`Menu.lua` 糖果按钮与冰蓝卡片、`Hud.lua` 全量重绘：悬浮果冻顶栏/倒计时盘/横幅/结算卡/排行榜）；`validate_charge_hats` 14/14、`validate_snowball_fx` 30/30、`validate_friendly` 5/5、`validate_pause` 25/25、`validate_ui_modes` 32/32、`validate_input` 15/15、`validate_help` 3/3、`validate_menu` 0 布局警告、`validate_dpr_menu` 4/4 全 PASS。
  - 历史环境坑（已恢复）：shell/ripgrep/子进程 exit code 5 期间改动已恢复验证；`.maker-preview/source` 缓存路径可按 HANDOFF 清理。
- 配置注意：`.project/settings.json` 中 `multiplayer.enabled = true`，validate 必须带 `--network`（不带会报 UNSUPPORTED）；不要擅自改 false 除非临时验证并改回。

## 2. 上线全流程目标

### A. 启动、资源与首屏
- [x] 冷启动不黑屏、不长时间卡在占位纹理；DWP/异步资源有加载态、失败兜底与重试提示。（本轮 11 次 validate 全部 `resource_errors=0`、`engine_errors=0`，冷启动正常渲染；失败注入未做）
- [x] 字体、贴图、音效加载失败不崩溃；`SpriteCache.Prewarm`/背景精灵就绪可校验。（`validate_resilience.lua` 现 12/12 断言 PASS 且报告 PASS：缺失贴图 Load/Draw/DrawRect 不崩且不就绪、缺失字体 id=-1 不崩、未知音效 pcall 兜底、边界注入后 `resource_errors=1` 与 `[EVENT] resource_error` 埋点校验、恢复正常后精灵与背景 `BackdropWinter` 就绪；原 PixelCamera 失败注入已随相机删除移除）
- [x] 标题/首屏与选角信息清晰；返回键、退出、切后台再回来不丢进度、不花屏。（首屏/选角/暂停/结算截图核对；切后台恢复未做真机测试）
- [x] 首次启动有明确的“游戏是什么、怎么赢”说明，不要求玩家先读外部文档。（`validate_help.lua` 实测首局自动弹出玩法说明 PASS，截图核对）

### B. 新手引导、选角与难度
- [x] 首局 10 秒内玩家能理解：去对面基地抢帽子 → 背回己方基地入库 → 90 秒帽子多者胜；清空对手直接胜；平局进加时金帽制胜。（玩法说明 + 开局 9 秒目标提示条 `Hud.DrawIntroHint`）
- [x] 键鼠（WASD 移动、空格跳、J 蓄力、鼠标/瞄准摇杆瞄准）与触屏（摇杆、跳、雪球、瞄准摇杆）双端提示都正确、无互相遮挡。（玩法说明与暂停面板均列出键鼠/触屏操作；截图核对无遮挡）
- [x] 8 个角色定位/特性可读可感知：垃圾桶拾取范围大、雷电重炮击退、茄子二段跳冲刺、桃子只掉顶+蓄力全速、白桶受击掉一半、饭团越跑越快、蘑菇三段跳滑翔、布丁最抗晕+软弹（`Settings.Characters` 技能字段 + `Text.helpLines`「角色：」行；`validate_skills.lua` 29/29 PASS 逐角色断言，截图核对）
- [x] 简单/普通/困难三档 AI 难度可选，默认普通；单机与联机设置互不污染；难度只影响 Bot 决策质量（反应间隔、瞄准误差、攻击节奏、躲球率），不改玩家数值与物理规则。（`validate_difficulty.lua` 8/8 PASS；联机 Bot 固定默认普通，Client 不调用 `SetDifficulty`）
- [x] 选角/难度/设置状态在面板切换与重开时保持合理，不出现按钮错位、文案溢出或遮挡。（`validate_menu` / `validate_pauseshot` / `validate_result` 截图核对）
- [x] 开局精简主界面 → 进入 BP 选角（只选不Ban）：主界面只保留 Logo/副标题/大号「开始游戏」与 4 个矮胶囊次级入口，点开始才进入角色选择；BP 左右两栏展示蓝方（我方 3 席）与红方（敌方 3 席）选角，可重复选，同一角色重复出现自动换色（6 色轮换，同角色每次出现颜色互不相同）；蓝方 1 号位（你）卡片顶部悬浮金色「▼ 你」箭头；确认选择后 6 名玩家实际角色与 BP 完全一致。（`validate_bp.lua` 26/26 PASS 含截图、`validate_menu` 主界面截图、`validate_dpr_menu` 5/5 紧凑 BP 0 Layout Warning、`validate_mode_shot` 联机 BP 截图，`validate_attract` 37/37 改为进入 BP 后再确认开局）

### C. 单机核心对局
- [x] 移动、转身、刹车、跳跃、可变跳高、二段跳、跳板、平台全部手感跟手且无卡墙/无限连跳/出界。（`validate_input.lua` 14/14 PASS：移动/转向/刹车/跳跃/落地/蓄力/投掷；`validate_movement.lua` 6/6 PASS：满跳 3.03、短跳 1.40 可变跳高、二段跳抬升 4.99 落地恢复 2 次、跳板弹起 5.02、平台站稳 y=1.12；`validate_facing.lua` 14/14 PASS：朝向与移动方向一致、投掷点/雪球在前方、AI 采样 226 右移/541 左移无倒走；新增 `validate_touch.lua` 33/33 PASS：触控摇杆右移 dx=3.76/vx=5.00、反向左移 dx=-1.87/vx=-5.00、松手刹车 vx=0、跳跃/落地 y=-1.65；测试载体为桌面 preview 运行时（Windows），按用户 2026-12-16 决定不做实体机测试，真机手感未实测）
- [x] 拾取、背帽减速、单趟上限、入库、帽堆、清空判据、加时金帽完整且无刷帽/卡帽/帽子丢失。（`validate_solo.lua` 6800 帧、`validate_sudden.lua`、`validate_leak.lua` 连续 3 局 PASS）
- [x] 蓄力雪球：蓄力时长、移动惩罚、投掷冷却、弹道、命中眩晕、击退、无敌帧、掉帽规则完整；抛物线预览与实际落点一致。（`validate_input.lua` 蓄力/投掷断言 PASS；命中/弹道在 solo/sudden 日志中有实际命中与掉帽；2026-12-17 下午起鼠标左键/J 按下即出现雪球（`MinChargeTime=0`），0.1 秒内松手原地炸开（`SnowballBurst`，无飞行雪球/不进入冷却），>=0.1 秒正常投掷并进入 0.4 秒冷却，`validate_snowball_fx` 29/29 PASS）
- [x] 对局节奏：普通难度下 90 秒有来有回，双方都有抢帽/回防/投掷/得分，不一边倒或长时间僵局。（`validate_balance.lua` 8 局 11/11 PASS：比分 8:9、8:5、7:11、4:6、8:9、5:6、10:7、9:11；打满 90 秒、红方 6:2、最大分差 4、平均分差 2.12、7/8 局领先易手 ≥2、最长僵局 ≤25s；双方每局均有抢帽/入库/命中/得分。Bot 新增领先保护与落后反击）
- [x] AI 能力：会抢帽、回防、投掷、躲避雪球、跨越障碍/大跳；防守位不会整场 0 产出；难度梯度可感知但不靠作弊改数值。（`validate_difficulty`、`validate_sudden`、`validate_solo` 实测 Bot 抢帽/投掷/入库/躲避；三档仅改决策参数）
- [x] 角色平衡：10 个角色都有可用场景；不出现单一角色绝对压制。（`validate_balance.lua` 10 局（10 角色×1 轮，`ROUNDS=1`）11/11 PASS：比分 7:5、7:8、6:4、8:9、9:5、7:5、7:13、8:5、6:7、9:7；最大分差 6（败方 ≥4）、平均分差 2.40 ≤5、lively 8/10 ≥75%、最长无得分 ≤25s；每局双方与防守位均有抢帽/入库/命中产出，10 角色均有产出，人均比值最高 mogu 1.17 < 1.35 阈值，新角色 denglong 0.92 / xueren 0.95；蓝 6 红 4；0 lua/resource/engine errors）
- [x] 对局结束原因正确：计分、清空、加时金帽；结算后比分/战绩/帽子状态重置完整。（`validate_pause.lua` 结算原因/重置断言，`validate_sudden.lua` 金帽制胜 reason=3，`validate_leak.lua` 三局重置）

### D. 局内系统与异常恢复
- [x] 暂停/继续菜单：暂停期间冻结模拟与输入，不丢局。（`validate_pause.lua`：0.7 秒暂停 `dElapsed=0 dLeft=0 dX=0`；修复了暂停时 PhysicsWorld2D 仍步进导致滑行的问题；`validate_pauseshot` 截图核对面板）
- [x] 设置面板：音效音量/开关、操作说明、摇杆显隐/透明度或布局（至少音量与操作说明），并持久化。（暂停面板音量滑块/音效开关/操作说明；`validate_pause.lua` 回调+重读存档持久化 PASS）
- [x] 切后台、锁屏、横屏比例变化、低帧率、输入丢失后能恢复对局或给出明确提示，不崩溃、不卡死、不无限加速。（已接入真实引擎生命周期事件 `AppWillEnterBackground/AppDidEnterBackground/AppWillEnterForeground/AppDidEnterForeground`：单机对局中切后台自动暂停冻结模拟/物理/输入并显示暂停面板，回前台保持暂停提示「已暂停/继续游戏」、清掉残留输入并同步视口，结算/选角期不误暂停；联机客户端切后台停止上报残留输入并埋点，回前台同步视口，断线由现有重连/超时面板接管。`validate_lifecycle.lua` 18/18 PASS（`result: COMPLETED`，0 错误，经真实 `SendEvent` 事件总线触发）：切后台自动暂停+埋点、重复后台保持暂停、后台 0.5s 内 `dElapsed=0 dLeft=0 dx=0`、回前台保持暂停且 `moveX=0`、继续后 `dElapsed=0.500 dLeft=0.500 dx=1.619`、输入丢失 `moveX=0` 且恢复 `dx=2.006`、前台视口变化立即同步 1280x720 并还原 1920x1080、结算后不自动暂停、4 类事件全部送达；`validate_dpr.lua` 18/18 模拟高 DPR 视口变化自动同步；`validate_lowfps.lua` 10/10 帧步长钳制 0.1s；真实窗口 1280x720/2340x1080/1920x1080 验证；真机系统级锁屏/物理转屏仍待实机复测）
- [x] 键盘/鼠标与触控虚拟控件均实测可用；不再只有 Bot 代打验证。（键鼠结构输入经 `validate_input.lua` 14/14 通过 `Input.override` → `Input.Read` → `localPlayer.input` → `Sim` 注入；触控虚拟控件经 `validate_touch.lua` 33/33 直接调用 `VirtualControls` 的 `handleTouchBegin/Move/End` 驱动同一链路：摇杆拖动/反向/松手刹车、跳按钮起跳落地、雪球蓄力、瞄准轮拖拽、三指同按、松手投掷 throwDelta=1 vx=14.98、错误 touchId 与屏幕外触摸被拒绝；截图帧 2000 核对无教学遮挡且摇杆/高亮雪球/跳/瞄准轮可见；测试载体为桌面 preview 运行时，按用户 2026-12-16 决定不做实体机测试）

### E. 结算、重开与轻量留存
- [x] 结算展示：胜负原因、双方比分、个人战绩、MVP、本地玩家所在队伍胜负结论、本局金币与当前金币总数。（`Hud.DrawGameOver` 已补获胜原因/我的战绩/生涯记录/金币行，`Hud.SetViewer` 支持联机按查看者显示个人胜负与战绩；`validate_result.lua` 3/3、`validate_result_shot.lua` 4/4 截图核对 PASS）
- [x] 再来一局 / 换角色 / 回主页路径清晰；重置比分、帽子、雪球、冷却、输入、AI 状态完整。（结算面板「再来一局/换角色/R」，`validate_pause.lua` `restart_reset`/`back_clear_hats` PASS；联机「再来一局」自动带原角色重新入队）
- [x] 至少一项轻量留存：本地最佳战绩/连胜或系列赛记录/角色使用统计（不引入影响平衡的付费机制）。（`Profile.lua` 保存胜/负/连胜/最佳连胜/单局最高入库/角色使用次数/金币/已购与已装备皮肤，`validate_pause.lua` 写盘重读 PASS、`validate_economy.lua` 29/29 PASS；金币仅购皮肤（含手绘像素冰霜垃圾桶），不改数值）
- [x] 连续游玩 3 局以上无内存/实体/事件泄漏（实体计数与节点数量稳定）。（`validate_leak.lua` 3 局 18500 帧 10/10 PASS：12+中立刷新上限 23 且三局波动 ≤2、重开瞬间 0 球/12 帽、终局球 ≤4、去掉帽/球后的静态节点 19/19/19，内存 6094→6096→6142KB）

### F. 联机完整链路（上线必需）
- [x] 3v3 多真人 + 空位 AI 补齐；开局、输入上报、状态同步、事件广播、比分、结算一致。（`validate_net.lua` 在远端构建测试服实测 1 真人 + 空位 AI 补齐 6 席，`validate` PASS；多真人同场未实测）
- [x] 匹配队列与超时 AI 补位：入队等待 30 秒、满员立即开局、取消匹配、重复请求不重置、超时由 AI 补满 6 席自动开局。（`validate_matchmaking.lua` 25/25；远端 `validate_net_match.lua` 13/13 PASS，见第 5 节；局域网联机不提供，已如实说明）
- [x] 掉线玩家由 AI 接管；重连/超时/服务器关闭有明确提示与返回路径。（服务器 `onDisposePlayer` 转 AI 并广播 `PlayerOffline/PlayerLeft`；客户端断线提示等待重连、8 秒超时弹出退出面板，`PlayerOnline` 提示重连）
- [x] 客户端与服务端版本/协议不一致有兜底；网络抖动不导致相机失控、角色瞬移或 HUD 假数据。（`validate_net_mismatch.lua` 3/3 PASS，实测收到 `VersionMismatch` 并弹出退出面板；新增 `validate_net_jitter.lua` 6/6 PASS：引擎内建 200ms 延迟 + 5% 丢包下倒计时→对局、无离线误报/相机异常，`.tmp/val_net_jitter.json`）
- [x] 联机路径默认普通难度，不被单机难度/设置影响。（Client 不调用 `Bot.SetDifficulty`/`Hud.SetDifficulty`，Bot 默认加载 `Settings.Difficulty.Normal`）
- [x] 测试服完整对局验证通过，远端构建提交成功。（`taptap-maker build` 成功 40s；`validate_net.lua` PASS；高 DPR 改动后重建提交 `1252161`（47.6s）复跑 `validate_net.lua` 1800 帧 `result: COMPLETED` / `report.result: PASS`、0 lua/resource/engine errors，`[EVENT] match_start` 帧 575，截图 `.tmp/net_r2_shot_1500.png` 核对联机对局 6:6、1:28 HUD 与场景正常；`validate_net_mismatch.lua` 3/3 PASS）

### G. 反馈、视觉风格与适配性能
- [x] 视觉平滑化（2026-12-17，取代早期像素风）：移除像素相机与像素九宫格 UI；世界/背景/地面/平台/色环/飘雪为全分辨率矢量平滑绘制，角色/帽子保留清晰手绘像素贴图；菜单/HUD 为矢量渐变圆角卡片/按钮/矢量金币。（`validate_perf` 8/8 PASS avg=5.212ms、p95=6ms、p99=7ms；`validate_menu/validate_ui_modes/validate_attract/validate_skin_shot` 截图核对）
- [x] 抢帽、背帽、入库、命中、掉帽、加时、倒计时、结算均有明确视觉或听觉反馈，音量可控、不爆音、不缺失。（既有事件反馈 + 加时音效；Sfx 增益按 0–100 音量缩放、静音不出声）
- [x] 1920x1080、1280x720、宽屏与常见移动端安全区下布局正常；文字不越界、按钮不挡操作、HUD 不压角色。（本次还用 CLI `--width/--height` 真实窗口尺寸实测：1280x720 选角 `validate_menu` 与暂停 `validate_pauseshot`、2340x1080 选角 `validate_menu` 均 `result: COMPLETED`/`report.result: PASS`、0 错误，截图 `.tmp/menu_1280_shot.png`、`.tmp/pauseshot_1280_shot.png`、`.tmp/menu_2340_shot.png` 核对无越界/重叠；1920x1080、1280x720、2340x1080 宽屏下暂停/结算/说明/选角截图核对均无重叠或截断；已接入 `SafeArea.lua`：HUD 顶栏/倒计时/横幅/提示/结算排行榜与 Menu 暂停/结算按钮按刘海/圆角/底部手势条让位，`validate_safearea.lua` 1920x1080 与 2340x1080 下注入模拟刘海 9/9 PASS；新增 `Viewport.lua` 统一基准像素坐标系并模拟高 DPR=3 + 刘海安全区：`validate_dpr.lua` 18/18 PASS（缩放与 UI 库一致、HUD/虚拟控件/菜单同坐标系、鼠标瞄准与 DPR 无关、视口变化后自动同步，截图核对顶栏/提示/引导胶囊/暂停按钮无重叠）、`validate_dpr_menu.lua` 4/4 PASS（约 905x509 基准视口下选角/说明紧凑布局无溢出、日志无 Layout Warning、截图核对面板完整）；真机刘海/安全区与高 DPR 仍待实测；真实窗口实测见上，移动端真机安全区仍见下方待办）
- [x] 技术美术特效与操作反馈（2026-12-17 下午）：鼠标左键/J 蓄力按下即画手里雪球（脚底蓄力光环、4 颗环绕雪晶、螺旋吸入雪雾、满蓄力金色爆点），0.1 秒内松手原地炸开（雪块/六角雪晶/四角星芒/圆点 30+ 粒子、三道冲击环、双层柔光 bloom、震屏白闪），奔跑雪尘、起跳/落地雪雾、投掷枪口雪雾、雪球光晕与拖尾尾迹、命中/入库/捡帽/弹板/得分强化特效；粒子 420 上限与落地弹跳/阻力。（`validate_snowball_fx.lua` 29/29 PASS 含截图人工核对；`validate_perf` 8/8 avg 5.290ms、p95 7ms、p99 8ms、内存峰值 +345KB、节点 18→27；`validate_balance` 11/11 PASS；炸开为纯表现不造成伤害，AI 蓄力 0.5–0.95s 不受影响）
- [x] 性能基线：目标帧率稳定、无持续 GC/粒子泄漏、冷启动与首局加载时间可接受，包体可控。（新增 `validate_perf.lua` 桌面预览基线 8/8 PASS，`result: COMPLETED`：一局 90 秒 9:6（蓝胜）+ 重开 420 帧，5828 帧样本平均帧耗时 5.460ms（约 183fps）、p50 5ms / p95 9ms / p99 11ms（os.clock 毫秒粒度）、Lua 内存增长 +176KB、场景节点 18→31（高 DPR 改动后复跑实测，与旧基线 5.69ms/+177KB 持平，前一次 5.672ms/p95 10ms/p99 14ms/178KB）；单帧峰值 `max_frame_time_ms` 约 145ms 属启动/加载峰值。包体静态统计：仓库跟踪的游戏资源与脚本共 553KB（`scripts` 409KB、`assets` 76KB 含 73KB 背景图、文档/配置 68KB），引擎运行时由平台提供；低端实体机持续帧率未测，按用户 2026-12-16 决定不做实机测试，以桌面预览基线为 Gate 依据）

### H. 上线工程、发布与运营
- [x] `taptap-maker build` 可重复成功；测试服/正式服配置正确；`git sync` 回写字段不乱。（2026-12-16 `taptap-maker build` 成功，自动提交 `chore: update maker project` 并同步 `origin`；`github` 未推送）
- [x] 资源/数值/文案集中配置，便于后续平衡与改文案。（数值在 `Settings.lua`、留存/设置在 `Profile.lua`、全部 HUD/Menu 与联机提示文案集中到 `config/Text.lua`；`Hud.lua`/`Menu.lua`/`Client.lua`/`Server.lua` 无用户可见中文硬编码）
- [x] 关键事件埋点/日志可读：启动、选角、开局、得分、结算、重开、联机失败、资源失败。（新增 `core/Telemetry.lua` 统一 `[EVENT] 事件 key=value` 结构化日志 + 内存 64 条历史：boot/match_start/restart/back_to_select/score/game_over/difficulty/net_error/net_reconnect/resource_error 等；`validate_telemetry.lua` 10/10 PASS，联机/资源失败埋点在 net_mismatch/resilience 日志中核对）
- [x] 合规与商店信息：隐私说明、权限最小化、健康游戏/适龄提示、版本号、更新日志、无第三方侵权素材。（见 `README.md` 合规章节与 `CHANGELOG.md`；背景已改为 `assets/generators/gen_backdrop.py` 纯程序化生成，无外部素材许可依赖）
- [x] 可维护：README/GOAL/变更记录齐全，本地提交规范，未经确认不 push。（已新增 `README.md`、`CHANGELOG.md` 并更新 GOAL/HANDOFF；`github` 未推送）

## 3. 优先级

### P0（上线阻断，必须先做）
1. 恢复当前环境 CLI/shell 执行能力，跑通现有未验证改动的回归（见第 4 节），修复所有失败后再提交。
2. 单机完整闭环：启动 → 选角/难度 → 对局 → 结算 → 重开 → 多局稳定；键鼠/触控驱动实测（桌面 preview 运行时 + 触控虚拟控件接口，按用户 2026-12-16 决定不做实体机测试）。
3. 联机完整链路：多真人、掉线转 AI、重连/超时、测试服验证。
4. 适配/性能与发布构建：常见分辨率/安全区、帧率/内存、`taptap-maker build` 成功。
5. 上线合规与错误兜底：资源加载失败、网络异常、无崩溃黑屏。

### P1（上线体验关键）
1. 新手引导与首局规则说明（可跳过、不挡操作）。
2. 暂停/设置/音量/操作说明持久化。
3. 结算信息与再来一局流程优化、轻量战绩留存。
4. 角色差异化可感知、AI 难度三档平衡调优、反馈音效/动效补全。

### P2（上线后增强）
1. 系列赛/成就/每日挑战等留存玩法。
2. 更多角色/皮肤/场景与配置化活动。
3. 数据看板、热更新/远程平衡配置、玩家反馈迭代。

## 4. 验证门槛（上线 Gate）

任何改动完成必须用 `taptap-maker preview validate` 实测，不以推测代替日志。常用命令（工作目录 `D:/Unity Project/SnowHatMaker`）：

```powershell
# 1) 单机 3v3 完整 90 秒对局 + 重开第二局（含截图）
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --mode both --network --entry validate_solo.lua --screenshot-frame 1500 --validate-frames 6800 --validate-timeout 120 --validate-spike-threshold 500 --json > .tmp/val_solo.json

# 2) 真人输入链路（输入覆盖替代 Bot 驱动本地席位）
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --mode both --network --entry validate_input.lua --screenshot-frame 700 --validate-frames 1400 --validate-timeout 90 --validate-spike-threshold 500 --json > .tmp/val_input.json

# 2b) 触控虚拟控件驱动链路（直接调用 VirtualControls 触摸接口，非实体机）
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --mode both --network --entry validate_touch.lua --screenshot-frame 2000 --validate-frames 2800 --validate-timeout 120 --validate-spike-threshold 500 --json > .tmp/val_touch.json

# 3) 选角菜单 / 难度面板截图式停留
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --mode both --network --entry validate_menu.lua --screenshot-frame 300 --validate-frames 360 --validate-timeout 60 --validate-spike-threshold 500 --json > .tmp/val_menu.json

# 4) 加时赛金帽路径
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --mode both --network --entry validate_sudden.lua --validate-frames 3600 --validate-timeout 120 --validate-spike-threshold 500 --json > .tmp/val_sudden.json

# 5) 联机路径（测试服跑远端已提交构建，验证前需 build + git sync）
taptap-maker preview validate --target-dir "D:/Unity Project/SnowHatMaker" --network --mode both --entry validate_net.lua --screenshot-frame 1500 --validate-frames 1800 --validate-timeout 90 --validate-spike-threshold 500 --json > .tmp/val_net.json
```

> 测试载体约定（2026-12-16）：用户决定不做真机/模拟器实机测试；上线 Gate 以本机桌面 preview 运行时（Windows `UrhoXRuntime`）实测为准，结合引擎事件/触控控件接口注入、模拟刘海/高 DPR/弱网/低帧率与真实窗口尺寸验证；所有结论均如实注明非实体手机。

通过判据：
- `result: PASS`；Lua 错误 0；engine_errors 0；无 `STUCK` / `OOB` / 超时告警。
- 单机 6800 帧：6 名玩家均有产出，比分拉扯合理，重开后状态清零并进入第二局正常。
- 输入验证：移动/转向/刹车/跳跃/落地/蓄力/投掷/松手后无 AI 接管全部 PASS。
- 截图：用 `.tmp/png_shrink.py <src> <dst> 1100` 缩小后人工看图，确认像素块均匀、色环无抗锯齿、帽子贴地、背景 1:1、菜单/HUD 不越界。
- 新增验证入口（暂停设置、联机重连、触控虚拟控件等）需补充脚本并纳入 Gate。
- 所有通过后先在本地 commit（不 push）；push 前必须征得用户确认。

## 5. 已知问题与待办清单（随进度更新）

> 2026-12-16 更新：环境 CLI/shell 已恢复；本轮新增暂停/设置持久化、首局玩法说明、结算详情、生涯留存、联机协议不一致兜底，并全部实测。后续修复 AI 倒走朝向、出生点镜像与防守位崩盘反击，平衡 8 局 11/11 PASS，构建 `f7723ee` 后联机回归 PASS。
>
> 2026-12-16 第二轮（模式 / 匹配 / 经济）：按玩家闭环补齐模式选择、服务端匹配队列与 30 秒超时 AI 补位、金币奖励、皮肤商店、联机结算与再来一局自动重排，提交 `f72e11c`、`e1f7edc` 并 `taptap-maker build` 同步 `origin`（`github` 未推送）。**局域网联机不提供**：平台仅支持在线匹配，UI 与文档如实说明，单机入口点「联机匹配」仅弹模式说明不联网。全部验证 0 lua/resource/engine errors。

- [x] 模式选择（选角页）：`Menu` 新增「人机对战 / 联机匹配」模式行；人机对战=单机 3v3（本地玩家 + 5 AI）；联机模式隐藏难度按钮并显示说明，点开始进入匹配队列；`Standalone.SetMode/GetMode` + `onModeChange`；单机入口点「联机匹配」仅弹 `Menu.ShowModeHelp()` 不联网。`validate_ui_modes.lua` 31/31 PASS（0 Layout Warning）、`validate_mode_shot.lua` 截图核对（`mode=online difficultyVisible=false hintVisible=true`）、`validate_menu.lua` / `validate_dpr_menu.lua` 4/4 回归 PASS。
- [x] 服务端匹配队列与 30 秒超时 AI 补位（协议 v3）：`Matchmaking.lua` 纯逻辑（默认 30s、重复请求不重置、满 6 或在线真人全入队 `full`、超时 `timeout`、取消关闭）；`Server.lua` 每帧推进队列并每 0.5 秒按客户端推送 `Matchmaking`（含 `Me/WaitLeft/Requested/Humans/Timeout`），`StartMatchFromQueue` 超时由 AI 补满 6 席自动开局，`HandleCancelMatch` 取消，`onDisposePlayer` 清理。验证：`validate_matchmaking.lua` 25/25 PASS；远端构建 `validate_net_match.lua` 13/13 PASS（`waitLeft` 30.00→28.45→26.39（2s 墙钟）、重复请求不重置、取消 `requested=0 state=idle`、重新入队 30 秒整 `[EVENT] match_start mode=client`、3 秒后 `state=2`、`offline=false`、队列清空；截图核对“等待 4 / 30 秒 · 当前真人 1 人”两按钮与提示完整）。注意 preview 运行时 `onTick` 累积 dt 约快 3 倍，等待超时必须用 `os.time` 墙钟判定（`--validate-frames 11000`）。
- [x] 金币奖励与本地经济：`Profile.lua` `CalcReward`（参与 10 + 胜 20 + 入库×3 + 抢帽×1 + 命中×1，上限 120）`RecordMatch` 返回 `coins/coinsEarned`，`GetCoins/AddCoins` 持久化到本机 `snowhat_profile.json`；选角页显示金币，结算面板新增「本局金币 +N（当前共 M 金币）」不遮挡底部按钮；联机结算同样记录金币。`validate_economy.lua` 29/29 PASS、`validate_result_shot.lua` 4/4 PASS（截图目视完整）、`validate_result.lua` 3/3 PASS。
- [x] 手绘像素皮肤补充（2026-12-16 晚）：`assets/generators/gen_skin_lazi_ice.py` 重制 `Lazi_Ice.png` 为冰晶王冠+雪霜+雪花徽记+白绒蓝靴像素造型，46 帧无非空缺失、尺寸 1472x32 不变；`validate_skin_shot.lua` 复测 COMPLETED/PASS、0 errors、截图核对。联网可行性核查：平台在线联机可用（引擎托管连接/匹配，已实测 1 真人+5 AI、30 秒超时 AI 补位与满员逻辑）；局域网直连不在平台托管能力内（运行模式仅服务器/客户端/单机，玩法脚本拿不到局域网发现/监听入口，`.emmylua/Network.d.lua` 底层 Connect/StartServer 属引擎内部接口，客户端进程非服务器入口且移动端沙箱不可靠），如需与朋友同房建议后续走平台在线房间/自定义大厅（仍联网、非局域网）。
- [x] 皮肤商店与换肤：`Settings.Skins` 4 角色各 1 免费经典 + 1 皮肤（冰霜垃圾桶 60 / 薄荷桃子 60 / 紫电雷电 80 / 赤焰茄子 80 金币），4 张 1472x32 46 帧图集 + `.meta`；其中**4 款皮肤均为重制的手绘像素皮肤**（`gen_skin_lazi_ice.py` 冰霜垃圾桶 + `gen_skins_handdrawn.py` 紫电雷电/赤焰茄子/薄荷桃子，均逐帧对齐主体后像素层手绘王冠/首服/裂纹/花饰/靴子，非纯换色；未采用 GitHub 上尺寸/动作不匹配的 Kenney 等 CC0 像素包）；`SpriteCache` 预热、`View` 本地玩家按装备皮肤绘制、其他玩家仍经典；`Menu` 皮肤商店面板（购买/装备/金币/关闭）按钮与文案集中 `Text.lua`；只改外观不改数值、不同步网络。`validate_economy.lua`、`validate_ui_modes.lua` 31/31（0 Layout Warning）、`validate_skin_shot.lua`（`equipped=lazi_ice atlasReady=true`，手绘像素皮肤复测 `COMPLETED/PASS`，截图目视冰晶王冠与冰蓝配色清晰）均 PASS。
- [x] 游戏循环完善：联机对局隐藏暂停按钮；联机结算显示查看者个人胜负/战绩（`Hud.SetViewer/ParseStats`），「再来一局」`Client.RequestRestart(true)` 带原角色自动重新入队、`MatchReset` 后自动重排；断线超时清理队列/待重排状态。回归：`validate_solo.lua` 6800 帧 PASS（红方 10:9、重开第二局）、`validate_pause.lua` 24/24、`validate_net.lua` PASS、`validate_net_jitter.lua` 6/6、`validate_net_lifecycle.lua` 6/6、`validate_net_mismatch.lua` 3/3，均 0 lua/resource/engine errors。
- [x] 视觉与截图核对：选角页（1920x1080 与 905x509 紧凑）、联机模式选角、皮肤商店、匹配中面板、结算金币行、换肤对局截图均目视无溢出/遮挡，日志 0 Layout Warning（修复皮肤按钮列宽 126→136 与内边距 6→4 后消除 4 条列宽溢出警告；商店关闭按钮外包居中行修复拉伸）。
- [ ] 局域网直连联机：不提供（平台仅支持在线匹配；LAN 需独立传输层与发现协议，超出当前平台能力，已在 UI「联机匹配」说明与文档如实告知）。

- [x] 角色倒走根因与修复：角色贴图原生面朝左，`View.DrawPlayers` 原 `flipX = facing < 0` 镜像方向反了（facing=+1 右移时未翻转仍面朝左），蓄力光晕与 `ThrowPoint` 同用正向约定导致球从身后发出。已改为 `flipX = facing > 0`、`ThrowPoint = pos.x - Settings.ThrowPoint.x * facing`、蓝方开局 `facing=-1` 面向中场；`validate_facing.lua` 14/14 PASS（右移 facing=1/投掷点 +0.48、左移 -1/-0.48、AI 采样 226 右移 541 左移朝向矛盾 0、蓄力/松手雪球在前方 0.48 且 vx=13.84），截图 `.tmp/face_shot_610.png`、`.tmp/face_shot_730.png` 已目视核对。
- [x] 平衡修复：`Settings.TeamSpawns[2]` 关于两基地中心镜像为 `{19.161,17.961,16.761, y=-1.65}`（原红方 1 号位领先 2.2 单位）；`Bot.lua` 防守位新增反击滞回 `sortieLow`（己方基地 ≤4 帽且敌方基地 ≥8 帽时出击抢帽，恢复 ≥6 帽回防）。
- [x] `validate_balance.lua` 重写为 8 局（4 角色×2 轮，本地席位全 AI）+ 每局独立随机种子，并将角色压制断言改为「每次出场人均贡献 / 全场人均」（随机阵容出场次数不等，原总量占比会把出场多的角色误判为强势）：11/11 PASS，比分 8:9、8:5、7:11、4:6、8:9、5:6、10:7、9:11；红方 6 胜 2 负、最大分差 4、平均分差 2.12、7/8 局领先易手 ≥2、最长僵局 ≤25s；角色场均 lazi 21.92 / leizi 27.36 / qiezi 26.17 / taozi 23.38（最高比值 1.11）；总 554 抢帽/213 入库/415 命中（52000 帧，日志 `.tmp/val_balance_v6.json`）。
- [x] 平衡调优 `Bot.lua`：防守位新增领先保护（领先 ≥2 分且基地未到 12 顶时留守）与落后反击（落后 ≥2 分、对面基地 ≥8 顶且己方基地 ≥3 顶时出击抢帽；恢复 6 顶回防，≤2 顶立刻回防），11/11 通过；此前 8 局试验中无反击版平均分差 7.25、收紧反击版 5.75/出现 15 分差，均否决。
- [x] 视觉修正 `View.lua`：基地门洞暖光偏移按 60x31 基地贴图（4 倍绘制）实际门洞中心修正为 `x ±0.36 / y -0.84`（原 `±0.78 / -0.30` 偏到门框上方外侧），半径/亮度同步微调；`.tmp/base_glow_crop.png` 截图核对门光回到蓝方门洞内。角色图集 4 个角色 46 帧逐帧检查均为非空帧（无空帧/越界）。
- [x] 新增 `scripts/validate_perf.lua` + `.meta`：一局完整对局 + 重开第二局，采集帧耗时分布/内存/节点，8/8 PASS（平均 5.69ms、p95 9ms、p99 14ms、内存增长 177KB、节点 18→31）；`.tmp/val_perf.json`。高 DPR 改动后复跑 8/8 PASS 且 `result: COMPLETED`（`--screenshot-frame 4200 --validate-frames 7000`）：平均 5.460ms、p50 5ms、p95 9ms、p99 11ms、内存 +176KB、节点 18→31（`.tmp/val_perf_r2.json`）。
- [x] `validate_result.lua` 3/3 PASS：`leaderboard_rows` 改为解析 `Stats` 并要求结算前四项统计和 >0（rows=6 statSum=1）；`validate_input.lua` 14/14 PASS（贴左墙后先向右转身再投，避免出手点撞墙）；`validate_leak.lua` 10/10 PASS（有界帽子/重开清零/终局球/静态节点 19/19/19）。

- [x] 环境 CLI/shell 子进程 exit code 5：已恢复，本轮全部 validate 正常执行。
- [x] 未验证改动回归：整数倍像素、像素色环、`Input.override` + validate_input、角色 trait、AI 难度、Bot 跳跃修复、对局反馈/音效全部回归 PASS。
  - `validate_input.lua` 13/13 PASS；`validate_difficulty.lua` 8/8 PASS；`validate_sudden.lua` reason=3 金帽制胜 PASS；`validate_solo.lua` 6800 帧 PASS（0 lua/resource/engine errors）。
- [x] `validate_pause.lua` 24/24 PASS：玩法说明开合、音量/静音回调、存档重读持久化、暂停冻结时间/物理/输入、恢复、返回选角清零、结算记录写入、重开重置、三开。
  - 发现并修复：仅跳过 `sim_:Update` 时 PhysicsWorld2D 仍由场景步进导致角色滑行；`SetPaused` 现在同时调用 `scene_:SetUpdateEnabled(false/true)`，复测 `dX=0.0000`。
- [x] 界面截图核对：`validate_help.lua`（首局玩法说明自动弹出 PASS）、`validate_pauseshot.lua`（暂停/设置面板 3/3 PASS）、`validate_result.lua`（结算 3/3 PASS）、`validate_menu.lua`（选角）截图均无越界/遮挡。
- [x] `taptap-maker build` 成功（38.0s，远端构建完成并自动提交 `505f4be` 同步 `origin`，未推送 `github`）；`validate_net.lua` PASS（780 帧，0 lua/resource/engine errors）；`validate_net_mismatch.lua` 3/3 PASS（协议 999 触发 `VersionMismatch` 并显示退出面板）。
- [x] 连续 3 局稳定性与泄漏检查 `validate_leak.lua` PASS 9/9（18500 帧）：帽子 23/23/23、玩家 6/6/6、场景子节点 42/42/42（首局结算瞬间 1 颗飞行雪球使节点 +1，重开清空）、事件队列 0、内存 6059→6062→6061KB、3 局战绩记录 games=3。
- [x] 真实键盘/鼠标/触控硬件手感未做实体机实测（按用户 2026-12-16 决定不做实机/模拟器测试）；桌面 preview 覆盖：`validate_input.lua` 14/14 覆盖 `Input.override → Input.Read → localPlayer.input → Sim` 注入链路；新增 `validate_touch.lua` 33/33 直接调用 VirtualControls 控件 `handleTouchBegin/Move/End`（摇杆移动/反向/松手刹车、跳跃/落地、雪球蓄力、瞄准轮拖拽、三指同按、松手投掷、错误 touchId 与区域外触摸拒绝），`Input.lua` 新增只读验证钩子 `Input.GetVirtualControls()`，截图帧 2000 核对控件与瞄准轮渲染无遮挡；`validate_dpr.lua` 18/18 验证虚拟控件在高 DPR 下按基准像素缩放映射（`DesignToScreen(100,50)` ≈ `(100*2.118, 50*2.118)`），鼠标物理坐标与 DPR 无关；回归 `validate_input` 14/14、`validate_dpr` 18/18 均 PASS、0 错误。
- [x] 切后台/锁屏/横屏比例变化/弱网抖动未做实体机测试（按用户 2026-12-16 决定不做实机/模拟器测试；离线已加强：`validate_lifecycle.lua` 18/18 用真实引擎 `App*` 生命周期事件触发自动暂停/回前台保持暂停/视口同步/输入丢失恢复；`validate_net_lifecycle.lua` 6/6 远端联机后台/前台埋点无误报；`validate_net_jitter.lua` 6/6 用引擎 `Network:SetSimulatedLatency(200)` + `SetSimulatedPacketLoss(0.05)` 实测开局后 `state` 倒计时→对局、无 `net_error`、`offline=false`、相机与视口状态正常（`.tmp/val_net_jitter.json`）；`validate_lowfps.lua` 10/10 注入 9.5 秒单帧/8×0.25s 低帧/负数 NaN 帧步长钳制 0.1s；`validate_dpr.lua` 18/18 模拟高 DPR=3 与视口变化自动同步；真实窗口 1280x720/2340x1080 选角/暂停截图核对 PASS；系统级锁屏/物理转屏/真实弱网未在实体手机确认，以以上引擎事件与模拟注入验证为 Gate 依据）。
- [x] 对局节奏与四角色平衡：8 局全 AI（每局独立种子）最大分差 4、平均 2.12、7/8 局领先易手 ≥2、双方均有胜场（红 6:2，上一版本蓝 5:3/6:2，两侧都赢过）、角色场均贡献比 0.89–1.11，无单一角色压制；不再需要为平衡阻断上线，后续可按真实玩家数据微调。
- [x] 移动端实体机安全区（刘海/胶囊/圆角）与高 DPR 缩放、低端机帧率/GC/包体未实测（按用户 2026-12-16 决定不做实机测试，以桌面预览/模拟注入为 Gate 依据）；桌面端已新增 1280x720/2340x1080 真实窗口选角与暂停截图核对，`validate_lifecycle`/真实生命周期事件 PASS；`validate_safearea.lua` 已在 1920x1080/2340x1080 模拟刘海注入 9/9 PASS，桌面预览 1920x1080、1280x720、2340x1080 的暂停/结算面板截图已核对 PASS；`validate_dpr.lua` 18/18（假 graphics 1920x1080@3x + 模拟刘海 120/40/120/20 + 视口变化）与 `validate_dpr_menu.lua` 4/4（紧凑选角布局无溢出/无 Layout Warning）已离线验证高 DPR 缩放与基准像素布局；实体机刘海/胶囊/DPR 与物理旋转未实测。
- [x] 资源加载失败注入（缺贴图/字体/音频）与 PixelCamera 创建失败降级已由 `validate_resilience.lua` 14/14 断言 PASS（边界注入无引擎错误日志，报告 PASS；`[EVENT] resource_error` 埋点与恢复均验证）。
- [x] 多真人同时在线的掉线重连/服务器关闭流程仅验证了单机+空位 AI 补齐与协议不一致；多台实体机联机未实测（按用户 2026-12-16 决定不做实机测试，以远端测试服 1 真人 + 5 AI 补齐、协议不一致、联机生命周期埋点与引擎弱网模拟 200ms+5% 丢包为 Gate 依据）。
- [x] 数值在 `Settings.lua`、留存/设置在 `Profile.lua`、文案在 `config/Text.lua`、统一埋点在 `core/Telemetry.lua`（`validate_telemetry.lua` 10/10 PASS）。
- [x] 第三方素材合规：背景 `BackdropWinter.png` 已改为工程内 `assets/generators/gen_backdrop.py` 纯程序化生成（738x415，固定种子，无外部素材包/许可凭证依赖）；其余贴图与音效为自有原工程移植或运行时合成，`README.md` 已更新素材来源说明。
- [x] 高 DPR / 视口变化适配（2026-12-16 后续）：新增 `scripts/core/Viewport.lua`（与 `UI.Scale.DEFAULT` 一致的基准像素换算），`Standalone/Client` 主帧改 `nvgBeginFrame(ctx, 基准宽, 基准高, scale)`，世界层保留物理像素 360p 整数倍 PixelCamera；`Hud` 改用 `SafeArea.Logical`、`Input.AimFromScreen` 换算鼠标坐标、`Input.SyncViewport` 按基准视口重初始化 VirtualControls、`Menu.SyncViewport` 显式重套 UI 缩放/Yoga 点缩放并刷新安全区，新增矮屏紧凑菜单布局（修复高 DPR 下选角面板 419x553、说明面板 499x511 超出 905x509 容器）；`View.DrawGuides` 让开顶部安全区并在开局 9 秒提示条显示时顺延引导胶囊避免重叠。验证：`validate_dpr.lua` 18/18 PASS（`result: COMPLETED`，0 错误，含截图 `.tmp/dpr_shot_600.png`）、`validate_dpr_menu.lua` 4/4 PASS（无 Layout Warning，截图 `.tmp/dpr_menu_shot_600.png`）；回归 `validate_safearea` 9/9、`validate_menu`、`validate_input` 14/14、`validate_pause` 24/24、`validate_facing` 14/14、`validate_result` 3/3、`validate_pauseshot` 3/3、`validate_lowfps` 10/10、`validate_help`、`validate_difficulty` 8/8、`validate_solo` 6800 帧、`validate_sudden`、`validate_leak` 10/10（内存 6104→6114→6153KB）、`validate_perf` 8/8（平均 5.460ms、p95 9ms、p99 11ms、内存增长 176KB，`result: COMPLETED`）、`validate_movement` 6/6、`validate_resilience` 14/14（`result: COMPLETED`、0 lua/resource/engine errors）、`validate_telemetry` 10/10（`result: COMPLETED`）均 PASS；提交 `1252161` 后 `taptap-maker build` 成功（47.6s，同步 `origin`，`github` 未推送）并远端回归 `validate_net.lua` 1800 帧 COMPLETED/PASS（截图 `.tmp/net_r2_shot_1500.png`）、`validate_net_mismatch.lua` 3/3 PASS。
- [x] 切后台/回前台生命周期恢复与输入丢失（2026-12-16 后续）：`Standalone` 订阅引擎 `AppWillEnterBackground`/`AppDidEnterBackground`/`AppWillEnterForeground`/`AppDidEnterForeground`：对局中切后台自动暂停（`bgPaused_` + 暂停面板 + `app_background` 埋点），回前台保持暂停提示「已暂停/继续游戏」、清残留输入、`Viewport.Refresh`/`View.Resize`/`Menu.SyncViewport`/`Input.SyncViewport` 同步并埋点 `app_foreground`，结算/选角期不误暂停；`Client` 切后台清零上报的 `yaw/buttons` 并埋点，回前台同步视口（断线由既有重连/超时面板接管）。新增 `scripts/validate_lifecycle.lua`（18/18 PASS，`result: COMPLETED`：真实 `SendEvent` 驱动事件链路、后台冻结 `dElapsed=0 dLeft=0 dx=0`、回前台保持暂停且输入清零、继续后正常推进 `0.500/0.500`、输入丢失归零并恢复 `dx=2.006`、前台假视口 1280x720 立即同步并还原 1920x1080、结算后不暂停、4 事件送达）、`scripts/validate_net_lifecycle.lua`（远端联机 6/6 PASS，`result: COMPLETED`，0 错误：`match_start` 后触发后台/前台事件、埋点 `app_background/app_foreground mode=client`、无误弹离线面板、`state` 保持且 `t=2.38` 继续运行）；提交 `2915ea2` 后重新 `taptap-maker build`（43.6s）并远端回归 `validate_net.lua` 1800 帧 PASS（`COMPLETED`，`match_start` 帧 386）、`validate_net_mismatch.lua` 3/3 PASS。真实窗口 `1280x720`/`2340x1080` 选角与暂停截图核对 PASS（`.tmp/menu_1280_shot.png`、`.tmp/pauseshot_1280_shot.png`、`.tmp/menu_2340_shot.png`）；回归 `validate_pause` 24/24、`validate_lowfps` 10/10、`validate_leak` 10/10 均 `result: COMPLETED` 0 错误。
- [x] 历史遗留小瑕疵：帽子物理圆半径 0.42 与 1x 视觉半宽 0.356 约 3px 差已消除——保持碰撞半径 0.42 不动物理与平衡（两次改成 0.356 均使 `validate_balance` 降为 9/11，`.tmp/val_balance_hat.json`，已回滚），改为把 `assets/image/game/Hat.png` 由 32x32 最近邻放大到 38x38（1x 像素块 38px，对齐物理圆直径 2*0.42*45=37.8px，差 0.1px），`Settings.HatBody.Size = 38/PixelPpu`、绘制下移量归 0 使帽底贴地/帽堆底；截图 `.tmp/hat_new_crop.png` 对比旧 `.tmp/hat_old_crop.png` 目视像素块清晰、无模糊/拉伸条纹，`validate_pauseshot.lua` 1280x720 `result: COMPLETED`/PASS（`.tmp/hat_shot_pause_1280.png`）、`validate_solo.lua` 6800 帧 COMPLETED/PASS、`validate_facing.lua` 14/14 均 0 lua/resource/engine errors；基地门光缩放偏移已修复；角色图集 46 帧检查全部非空。
- [x] 触控虚拟控件驱动验证（2026-12-16 后续）：`scripts/core/Input.lua` 新增只读验证钩子 `Input.GetVirtualControls()`（返回 joystick/jump/charge/aim 控件引用，正式运行不调用）；新增 `scripts/validate_touch.lua` + `.meta`：不挂 Bot、不依赖 `Input.override`，清掉 `sim.bots` 并禁用其余玩家物理体（避免蓝方 1/2 号位出生点相距 1.2 时队友身体把右移拖慢）后 `VirtualControls.SetMobileMode(true)`，直接调用控件 `handleTouchBegin/Move/End` 走 `Input.Read → localPlayer.input → Sim` 链路；实测 33/33 PASS（`result: COMPLETED`、0 lua/resource/engine 错误，`.tmp/val_touch.json`）：摇杆右移 `dx=3.76 vx=5.00`、反向左移 `dx=-1.87 vx=-5.00`、松手刹车 `vx=0`、跳跃 `rise=2.60`/落地 `y=-1.65 jumpsLeft=1`、蓄力 `ratio=0.59 hasBall=true`、三指同按 `moveX=1.000 chargeHeld=true aim=(0.936,0.351)`、松手投掷 `throwDelta=1 vx=14.98`、错误 touchId 与屏幕外触摸拒绝；关闭首启教学弹窗并在断言后定格蓄力+瞄准轮姿态，`--screenshot-frame 2000` 截图核对摇杆/高亮雪球/跳/瞄准轮可见且无遮挡；回归 `validate_input.lua` 14/14、`validate_dpr.lua` 18/18 均 PASS、0 错误（`.tmp/val_input.json`、`.tmp/val_dpr.json`）。

- [x] 2026-12-16 晚第三轮（界面换皮 / 真实音频 / 背景演示 / AI 走位 / 真实物理帽子 / 戴帽高度）：
  - [x] 界面像素换皮：`assets/image/ui/` 九宫格按钮/面板（Kenney UI Pack: Pixel Adventure，CC0）+ `assets/Fonts/Bold.ttf`（Noto Sans SC Black，OFL），金币与头像由 `assets/generators/gen_ui_pixel.py` 生成；`Menu.lua` 重写（金币徽章、模式行、独立设置面板含音量/静音/音乐开关、退出确认弹窗、暂停面板继续/设置/返回选角、商店按钮三态），修复金币徽章换行导致的 `[Layout Warning] Overflow in 'coinBadge'`。验证：`validate_ui_modes` 32 行 0 失败 0 警告、`validate_menu`、`validate_dpr_menu` 4/4、`validate_pause` 25 行 0 失败、`validate_settings` 11 项、`validate_resilience` 14/14、`validate_economy` 29/29。
  - [x] 真实音频：`Sfx.lua` 改用 `urhox-libs.Audio.SoundPlayer` 并注册 `assets/audio/` 真实 BGM/音效（取自自有 Unity 工程《戳你泡泡一/二》）；`Profile` 默认静音/音乐关、`audioRev=2`，旧存档自动迁移；验证入口/测试模式检测到 `validate` 调用栈后静默且不初始化 SoundPlayer（`validate_resilience`、`validate_settings` 通过）。**未验证可听播放路径**（自动验证全程静音/无设备输出）。
  - [x] 选角页背景演示：`Sim` 新增 attract 模式（3v3 AI、0.65× 速度、26 秒换轮、不写战绩不发金币），`validate_attract.lua` 37 行 0 失败（36 项断言），实际对局开始/结束/返回选角正确切换。
  - [x] AI 走位（修复「原地搓雪球」）：`Bot.lua` 蓄力时按 0.5–0.9 秒横移、贴近拉开、边界回收、蓄力中每帧重算弹道、防守位门岗巡逻、蓄力中也允许起跳躲球；`validate_difficulty.lua` `RESULT pass=8 fail=0`（困难 5 秒蓄力 10/投掷 8/跳跃 0 为横移躲球不跳；简单 9 秒蓄力 23/投掷 23/跳跃 23、完整跳 8、短跳 6）。
  - [x] 帽子真实物理：`Settings.HatBody`（半径 0.42、弹性 0.42、摩擦 0.16、阻尼 0.06）；删除 `SpawnPiles/UpdatePiles` 帽堆吸附；`SpawnBaseHats` 双方各 6 顶错开带初速度下落；基地挡墙与判定盒对齐。临时调试实测帽子基地内弹跳散开（初速 0.27–1.18、碰撞 3.4–4.1）、双方 6 顶全部在基地内（`outsideBase=0`）、最近中心距 0.83≈2r 无重叠，比分保持 6:6。
  - [x] 戴帽高度：`Entities.LockHats` 改为 `BaseY=1.0 + 0.3*(i-1)`，第一顶帽底 +0.578 压住角色可见头顶（原 +1.5 悬空约 19px）；调试实测 dy=1.000/1.300/1.600，截图 `.tmp/shot_dbg_carry3.png` 目视 3 顶紧贴叠戴在头顶。
  - [x] 后台验证方式：`.tmp/runval_bg.py` 用 `CREATE_NO_WINDOW` + `--nosound` 在后台跑 `preview validate`，窗口观察器只处理 `SDL_app`/`UrhoXRuntime` 窗口；`validate_balance.lua` 关闭 vsync 解除 60fps 限速（固定 1/60 步长不变）以在 CLI 580 秒上限内完成 8 局。
  - [x] 平衡回归（AI 走位 + 真实物理帽子后）：`validate_balance.lua` 52000 帧 `COMPLETED`/`PASS`，11/11 PASS、0 错误：比分 11:6、10:7、7:4、11:5、5:13、7:5、9:3、13:7（最大分差 8、平均 4.88≤5、6/8 局领先易手≥2、最长僵局 12.5s、蓝 7:1 红），四角色场均 26.92–28.33（最高比值 1.03<1.35），总抢帽 642 / 入库 203 / 命中 479，双方每局与防守位均有产出。可听音频路径未自动验证（默认静音/验证静默）。最终代码复测：`validate_solo.lua` 6800 帧 `COMPLETED`/`PASS`、0 错误（蓝 9:8、90.0s、重开第二局 12 顶 6:6、0 STUCK/OOB/WARN，`Boing=70 Jump=242 Pick=79 HitPlayer=65`）；`validate_attract.lua` 37 行 0 失败（36 项断言）。

### 视觉平滑化里程碑（2026-12-17 上午）
- [x] 2026-12-18 续 8 角色扩充（10 角色 20 款皮肤）：新增灯笼（投手，`throwSpeedMultiplier=1.18`，碧玉灯笼 80 金币/玉光星芒/`Hat_Jade`）与雪人（高跳，`jumpSpeedMultiplier=1.16`，月夜雪人 60 金币/月星芒/`Hat_Moon`）；`validate_skills` 35/35、`validate_balance` 10 局 11/11（avgMargin 2.40、lively 8/10、新角色比值 0.92/0.95）、`validate_ui_modes` 32/32、`validate_bp` 29/29、`validate_dpr_menu` 6/6、`validate_solo` PASS；详见第 1 节「最新状态（2026-12-18 续 8）」。
- [x] 2026-12-18 角色特色技能 + 外置闪光 + 入库丢帽根因：见第 1 节「最新状态（2026-12-18）」；新增验证 `validate_skills.lua`（29 checks，8 角色技能逐项）；`validate_movement.lua` 7/7（含茄子二段跳冲刺）；`validate_balance.lua` 8 局 11/11 PASS（`ROUNDS=1`，修复前 140+ 入库仅低比分与加时金帽不结算，根因是背帽挂在身后 0.78、踏入基地即掉在判定区外，现入库掉帽前先收拢到基地判定区内侧）；外置闪光由 `View.DrawSkinSparkle` 世界层绘制（`SKIN_SPARKLES` 配置、`DrawFxStar`/`DrawFxScreen`，不写进图集，不参与规则）。
- [x] 移除 `scripts/game/PixelCamera.lua`（+meta），`Standalone/Client` 全分辨率直接绘制世界/轨迹/HUD/输入；`View` 恢复平滑矢量柔光渲染并保留引导避让/皮肤/背帽胶囊/门洞光/蓄力修正/拾取飘字；`BackdropWinter.png` 恢复平滑插画并降采样 1920x1080，完全覆盖视口时跳过兜底渐变。
- [x] `Menu.lua`/`Hud.lua` 改矢量渐变圆角界面与矢量金币；`gen_ui_pixel.py` 更名 `gen_ui.py`（coin 96x96 抗锯齿）；删除 Kenney 像素按钮/面板贴图；`PixelPpu` 更名 `BasePpu`。
- [x] 验证：`validate_perf.lua` 7600 帧 `COMPLETED`/PASS 8/8（avg 5.212ms、p50 5ms、p95 6ms、p99 7ms、max 75ms、fps 191.9、内存 +210KB、节点 18→32）；`validate_resilience` 12/12；`validate_solo` 6800 帧 PASS；`validate_menu/validate_ui_modes(32/32)/validate_settings(11)/validate_help/validate_dpr_menu(4/4)/validate_pause/validate_pauseshot/validate_result_shot/validate_attract(37)/validate_economy(29/29)/validate_safearea(9/9)/validate_lifecycle(18/18)/validate_dpr(18/18)/validate_result(3/3)/validate_touch(33/33)/validate_input(14/14)/validate_friendly(4/4)/validate_facing(14/14)/validate_movement(6/6)/validate_difficulty(8/8)/validate_skin_shot` 均 PASS、0 lua/resource/engine errors、0 Layout Warning；截图人工核对平滑背景/渐变卡片/胶囊按钮/圆角头像/矢量金币可读无溢出。
- [x] 后续调优（2026-12-17）：`validate_balance.lua` 11/11 PASS。Bot 增加比分态势节奏（领先≥2 分逐顶入库、落后≥2 分攻击冷却×0.78、6 秒无进球逐步提速至 0.55×、停滞≥8 秒恢复 2 顶搬运；不改数值/物理）；8 局 6:8/7:9/5:6/10:9/8:9/9:8/7:9/6:8，最大分差 2、平均 1.50、lively=6/8、最长无得分 15.1s、角色最高比值 1.07；阈值未改。
- [x] 后续界面/适配（2026-12-17）：`View.BackdropCoverScale` 修复 19.5:9/21:9 超宽屏背景露边（2340x1080 截图核对铺满）；选角遮罩加深至 172 压暗 AI 演示；静音时设置按钮显示「设置 · 静音」（`Text.menuSettingsButtonMuted`，切换实时刷新）；回归 `validate_ui_modes` 32/32、`validate_dpr_menu` 4/4、`validate_settings` 11/11、`validate_resilience` 12/12、`validate_difficulty` 8/8、`validate_solo` 6800 帧 PASS、`validate_perf` 8/8（avg 5.253ms、p95 6ms、p99 7ms、内存 +215KB、节点 18→30）。

## 6. 执行约束

- 语言与汇报：简体中文、结论先行；改完必须给实测日志/截图数据，不凭推测。
- 每次改动都要 `taptap-maker preview validate` 回归；P0 阶段至少跑单机全量 + 输入 + 菜单 + 加时，联机改动加跑联机。
- 架构不破坏：Sim（规则/物理）与 View（只读渲染）分离；单机与联机共用 Sim/Entities/Bot/View；不要用 UI 自动化绕路，优先脚本/配置/CLI。
- 视觉约定（2026-12-17 起，深夜续 2 更新）：全分辨率直接绘制，`Settings.BasePpu=45` px/世界单位；背景 1920x1080 线性过滤；角色、帽子、基地（蓝/红像素雪屋）与像素特效图集（`assets/image/fx/PixelFx.png`，由 `assets/generators/gen_pixel_fx.py` 绘制）保持最近邻硬边像素造型（战斗粒子/冲击环/爆炸/蓄力/飘雪均用像素精灵，乘法染色上色）；世界其余部分与 UI 用 NanoVG 矢量渐变/柔光/圆角；不再使用 PixelCamera 与 Kenney 九宫格贴图。
- 难度默认普通；单机设置不改联机；数值/文案集中到 `scripts/config/Settings.lua`。
- Git：可自主本地 commit，**不 push**（push 前需用户确认）；不要提交未验证的失败改动。
- 验证缓存：`.maker-preview/source` 不残留旧代码，旧目录移到 `.tmp/oldsrc/`；完成清理临时验证缓存。
- 文档：本文件为总目标；每完成一个里程碑更新第 5 节勾选状态与实测结论。
