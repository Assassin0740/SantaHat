-- ============================================================================
-- validate_ui_modes.lua — 模式选择 / 皮肤商店 UI / 皮肤图集就绪 验证（单机入口）
-- 覆盖：模式切换（人机对战 ↔ 联机匹配）与单机入口的说明拦截、商店买卖装备
--       不扣错钱/不足提示、金币刷新、图集资源就绪；结束时停留在商店面板供截图。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local SpriteCache = require("core.SpriteCache")

Profile.Reload()
Profile.SetTutorialSeen(true)
Profile.SetVolume(70)
Profile.SetMuted(false)

Standalone.Start()

local sim = Standalone.GetSim()
local pass, fail = 0, 0
local t, tick = 0, 0
local phase = "run"
local phaseTimer = 0

local function P(fmt, ...)
    print("[UIMODE] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function SkinState(id)
    local st = Menu.GetShopState()
    for _, s in ipairs(st.skins or {}) do
        if s.id == id then return s end
    end
    return nil
end

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "run" then
        if t < 0.4 then return end
        Profile.SetTutorialSeen(true)
        Menu.HideHelp()
        Profile.ResetProgress()
        Menu.RefreshCoins()

        -- 1) 默认人机对战模式
        Check("default_solo_mode", Menu.GetMode() == "solo" and Standalone.GetMode() == "solo",
            string.format("menu=%s game=%s", tostring(Menu.GetMode()), tostring(Standalone.GetMode())))
        Check("difficulty_visible_solo", Menu.IsDifficultyVisible() == true)
        Check("mode_hint_hidden_solo", Menu.IsModeHintVisible() == false)
        Check("coins_zero_ui", Menu.GetCoinsShown() == 0, "coins=" .. tostring(Menu.GetCoinsShown()))

        -- 2) 模式四档循环：solo → duel（单挑）→ brawl（乱斗）→ online → solo
        local function SelectedId(h)
            for _, b in ipairs(h.modeButtons or {}) do
                if b.selected then return b.id end
            end
            return nil
        end
        Menu.ToggleMode()
        local hs = Menu.GetHomeState()
        Check("toggle_duel", Menu.GetMode() == "duel" and Standalone.GetMode() == "duel"
            and Menu.IsDifficultyVisible() == true and Menu.IsModeHintVisible() == false
            and SelectedId(hs) == "duel",
            string.format("menu=%s game=%s diff=%s sel=%s", tostring(Menu.GetMode()),
                tostring(Standalone.GetMode()), tostring(Menu.IsDifficultyVisible()),
                tostring(SelectedId(hs))))
        -- 单挑选角页只显示双方 1 号位（蓝 1 你 / 红 1 对手）
        Menu.EnterBP()
        local bp = Menu.GetBPState()
        Check("duel_bp_two_slots", bp.screen == "bp" and bp.visibleSlotCount == 2
            and bp.slots[1] ~= nil and bp.slots[1].visible == true
            and bp.slots[4] ~= nil and bp.slots[4].visible == true
            and bp.slots[2] ~= nil and bp.slots[2].visible == false
            and bp.slots[5] ~= nil and bp.slots[5].visible == false,
            string.format("vis=%s s1=%s s2=%s s4=%s", tostring(bp.visibleSlotCount),
                tostring(bp.slots[1] and bp.slots[1].visible), tostring(bp.slots[2] and bp.slots[2].visible),
                tostring(bp.slots[4] and bp.slots[4].visible)))
        Menu.BackToHome()

        -- 乱斗：只切 UI 说明；难度按钮保留、模式提示不显示、选角页显示全部 6 席
        Menu.ToggleMode()
        hs = Menu.GetHomeState()
        Check("toggle_brawl", Menu.GetMode() == "brawl" and Standalone.GetMode() == "brawl"
            and Menu.IsDifficultyVisible() == true and Menu.IsModeHintVisible() == false
            and SelectedId(hs) == "brawl",
            string.format("menu=%s game=%s diff=%s sel=%s", tostring(Menu.GetMode()),
                tostring(Standalone.GetMode()), tostring(Menu.IsDifficultyVisible()),
                tostring(SelectedId(hs))))
        Menu.EnterBP()
        bp = Menu.GetBPState()
        Check("brawl_bp_six_slots", bp.screen == "bp" and bp.visibleSlotCount == 6,
            string.format("vis=%s", tostring(bp.visibleSlotCount)))
        Menu.BackToHome()

        -- 切到联机匹配：单机入口不联网，点开始只给模式说明
        Menu.ToggleMode()
        Check("toggle_online", Menu.GetMode() == "online" and Standalone.GetMode() == "online",
            string.format("menu=%s game=%s", tostring(Menu.GetMode()), tostring(Standalone.GetMode())))
        Check("difficulty_hidden_online", Menu.IsDifficultyVisible() == false)
        Check("mode_hint_visible_online", Menu.IsModeHintVisible() == true)
        Menu.ClickStart()
        Check("solo_online_start_blocked",
            sim.state == sim.STATE.Selecting and Menu.IsModeHelpVisible() == true,
            string.format("sim=%d modeHelp=%s", sim.state, tostring(Menu.IsModeHelpVisible())))
        Menu.HideModeHelp()
        Check("mode_help_hidden", Menu.IsModeHelpVisible() == false)
        Menu.ToggleMode()
        Check("toggle_back_solo", Menu.GetMode() == "solo" and Standalone.GetMode() == "solo"
            and Menu.IsDifficultyVisible() == true and Menu.IsModeHintVisible() == false,
            string.format("menu=%s diff=%s hint=%s", tostring(Menu.GetMode()),
                tostring(Menu.IsDifficultyVisible()), tostring(Menu.IsModeHintVisible())))

        -- 3) 商店：初始状态与金币不足（价格取 Settings v4 档位价：普通 600 / 稀有 1200 / 传说 4800）
        local icePrice = Settings.FindSkin("lazi_ice").price
        local thunderPrice = Settings.FindSkin("leizi_thunder").price
        local flamePrice = Settings.FindSkin("qiezi_flame").price
        Check("shop_hidden_initially", Menu.IsShopVisible() == false)
        Menu.ShowShop()
        Check("shop_open", Menu.IsShopVisible() == true)
        local ss = Menu.GetShopState()
        Check("shop_initial_state", ss.coins == 0 and #ss.skins == #Settings.Skins, string.format("coins=%d skins=%d", ss.coins, #ss.skins))
        local ok, res, msg = Menu.SkinAction("lazi_ice")
        Check("shop_insufficient_initial", ok == false and res == "insufficient"
            and string.find(msg, "金币不足", 1, true) ~= nil
            and string.find(msg, tostring(icePrice), 1, true) ~= nil
            and Profile.GetCoins() == 0, msg)

        -- 4) 一局胜利结算金币 → 菜单金币刷新（mode="solo"：只验基础奖励，不含排位段位奖励）
        local rec = Profile.RecordMatch({ won = true, deposited = 2, stolen = 1, hits = 2, charId = "lazi", mode = "solo" })
        Menu.RefreshCoins()
        Check("coins_after_match", rec.coinsEarned == 39 and Menu.GetCoinsShown() == 39 and Profile.GetCoins() == 39,
            string.format("earned=%d ui=%d", rec.coinsEarned, Menu.GetCoinsShown()))
        ok, res, msg = Menu.SkinAction("lazi_ice")
        Check("shop_still_insufficient", ok == false and res == "insufficient"
            and string.find(msg, tostring(icePrice - 39), 1, true) ~= nil and Profile.GetCoins() == 39, msg)

        -- 5) 购买并自动装备
        Profile.AddCoins(icePrice + 100)
        Menu.RefreshCoins()
        local coinsAfterBuy = 139   -- 39 + (icePrice + 100) - icePrice
        Check("coins_added", Menu.GetCoinsShown() == 39 + icePrice + 100,
            "coins=" .. tostring(Menu.GetCoinsShown()))
        ok, res, msg = Menu.SkinAction("lazi_ice")
        Check("shop_buy_equip", ok == true and res == "bought" and Profile.GetCoins() == coinsAfterBuy
            and Profile.GetEquippedSkinId("lazi") == "lazi_ice"
            and string.find(msg, "购买成功", 1, true) ~= nil, msg)
        local ice, classic = SkinState("lazi_ice"), SkinState("lazi_classic")
        Check("shop_state_after_buy", ice ~= nil and ice.owned == true and ice.equipped == true
            and classic ~= nil and classic.owned == true and classic.equipped == false, "lazi_ice=equipped")
        -- 买完 lazi_ice 后应从「未拥有」分区挪进「已拥有」分区（10→11 / 11→10）
        local stBuy = Menu.GetShopState()
        local iceInOwned, iceInUnowned = false, false
        for _, id in ipairs(stBuy.ownedIds or {}) do if id == "lazi_ice" then iceInOwned = true end end
        for _, id in ipairs(stBuy.unownedIds or {}) do if id == "lazi_ice" then iceInUnowned = true end end
        Check("shop_section_moved", stBuy.ownedCount == 11 and stBuy.unownedCount == 10
            and iceInOwned == true and iceInUnowned == false,
            string.format("owned=%d unowned=%d inOwned=%s inUnowned=%s",
                stBuy.ownedCount, stBuy.unownedCount, tostring(iceInOwned), tostring(iceInUnowned)))
        Check("shop_ui_coins_synced", Menu.GetCoinsShown() == coinsAfterBuy
            and Menu.GetShopState().coins == coinsAfterBuy, "coins=" .. tostring(coinsAfterBuy))

        -- 6) 点击已拥有皮肤：只装备不扣钱
        ok, res, msg = Menu.SkinAction("lazi_classic")
        Check("shop_equip_classic", ok == true and res == "equipped"
            and Profile.GetEquippedSkinId("lazi") == "lazi_classic" and Profile.GetCoins() == coinsAfterBuy, msg)
        ok, res, msg = Menu.SkinAction("lazi_ice")
        Check("shop_equip_owned", ok == true and res == "equipped"
            and Profile.GetEquippedSkinId("lazi") == "lazi_ice" and Profile.GetCoins() == coinsAfterBuy, msg)
        ok, res, msg = Menu.SkinAction("lazi_ice")
        Check("shop_reclick_no_charge", ok == true and res == "equipped" and Profile.GetCoins() == coinsAfterBuy, msg)

        -- 7) 差 1 金币买不起紫电雷电
        Profile.AddCoins(thunderPrice - 1 - Profile.GetCoins())
        Menu.RefreshCoins()
        ok, res, msg = Menu.SkinAction("leizi_thunder")
        Check("shop_insufficient_one", ok == false and res == "insufficient"
            and string.find(msg, "还差 1 金币", 1, true) ~= nil
            and Profile.GetCoins() == thunderPrice - 1, msg)
        Profile.AddCoins(1)
        Menu.RefreshCoins()
        ok, res, msg = Menu.SkinAction("leizi_thunder")
        Check("shop_buy_thunder", ok == true and res == "bought" and Profile.GetCoins() == 0
            and Profile.GetEquippedSkinId("leizi") == "leizi_thunder", msg)

        -- 8) 未知皮肤
        ok, res, msg = Menu.SkinAction("ghost_skin")
        Check("shop_unknown_skin", ok == false and res == "unknown"
            and string.find(msg, "未知", 1, true) ~= nil, msg)

        -- 9) 商店开关 + 存档
        Menu.HideShop()
        Check("shop_close", Menu.IsShopVisible() == false)
        local loaded = Profile.Reload()
        Check("profile_persist_ui", loaded.coins == 0 and loaded.ownedSkins["lazi_ice"] == true
            and loaded.ownedSkins["leizi_thunder"] == true
            and loaded.equippedSkins["lazi"] == "lazi_ice"
            and loaded.equippedSkins["leizi"] == "leizi_thunder",
            string.format("coins=%d", loaded.coins))

        -- 10) 准备最终截图状态：买冰霜垃圾桶 + 赤焰茄子后剩 10 金币，再点紫电雷电显示金币不足
        Profile.ResetProgress()
        Profile.AddCoins(icePrice + flamePrice + 10)
        Menu.RefreshCoins()
        Menu.ShowShop()
        Menu.SkinAction("lazi_ice")     -- -icePrice
        Menu.SkinAction("qiezi_flame")  -- -flamePrice → 剩 10
        local okLast, resLast, msgLast = Menu.SkinAction("leizi_thunder")
        Check("shot_state_ready", okLast == false and resLast == "insufficient"
            and Profile.GetCoins() == 10
            and string.find(msgLast, "还差 " .. tostring(thunderPrice - 10) .. " 金币", 1, true) ~= nil,
            string.format("coins=%d msg=%s", Profile.GetCoins(), tostring(msgLast)))
        phase = "sprites"
        phaseTimer = 0
        return
    end

    if phase == "sprites" then
        -- 等异步贴图就绪：#Skins 张角色图集（每角色 1 经典 + 1 皮肤）都应成功加载
        local allReady, missing = true, {}
        for _, skin in ipairs(Settings.Skins) do
            if not SpriteCache.IsReady(skin.path) then
                allReady = false
                missing[#missing + 1] = skin.path
            end
        end
        if allReady or phaseTimer > 8.0 then
            Check("skin_atlases_ready", allReady, #missing == 0 and string.format("%d/%d atlases", #Settings.Skins, #Settings.Skins) or ("missing: " .. table.concat(missing, ",")))
            Check("shop_visible_for_shot", Menu.IsShopVisible() == true and Menu.GetMode() == "solo",
                string.format("shop=%s mode=%s", tostring(Menu.IsShopVisible()), tostring(Menu.GetMode())))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
