-- ============================================================================
-- validate_economy.lua — 金币奖励计算 / 皮肤商店 / 本地存档 纯逻辑验证
-- 不启动渲染：直接校验 Profile + Settings 的经济与皮肤规则。
-- ============================================================================

local Settings = require("config.Settings")
local Profile = require("core.Profile")

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[ECON] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.Reload()
Profile.ResetProgress()

local E = Settings.Economy
Check("reset_clean", Profile.GetCoins() == 0 and Profile.Records().totalEarned == 0
    and Profile.IsSkinOwned("lazi_classic") == true and Profile.IsSkinOwned("lazi_ice") == false,
    string.format("coins=%d earned=%d", Profile.GetCoins(), Profile.Records().totalEarned))
Check("config_values", E.MatchBase == 10 and E.WinBonus == 20 and E.PerDeposit == 3
    and E.PerSteal == 1 and E.PerHit == 1 and E.MaxReward == 120,
    string.format("base=%d win=%d dep=%d steal=%d hit=%d max=%d",
        E.MatchBase, E.WinBonus, E.PerDeposit, E.PerSteal, E.PerHit, E.MaxReward))

-- CalcReward 纯函数
local c1, b1 = Profile.CalcReward({})
Check("calc_base", c1 == E.MatchBase and b1.base == 10 and b1.win == 0,
    string.format("coins=%d base=%d win=%d", c1, b1.base, b1.win))
local c2, b2 = Profile.CalcReward({ won = true })
Check("calc_win", c2 == 30 and b2.win == 20, string.format("coins=%d win=%d", c2, b2.win))
local c3, b3 = Profile.CalcReward({ won = true, deposited = 3, stolen = 2, hits = 4 })
Check("calc_breakdown", c3 == 45 and b3.deposit == 9 and b3.steal == 2 and b3.hit == 4,
    string.format("coins=%d dep=%d steal=%d hit=%d", c3, b3.deposit, b3.steal, b3.hit))
local c4 = Profile.CalcReward({ won = true, deposited = 100, stolen = 100, hits = 100 })
Check("calc_cap", c4 == E.MaxReward, "coins=" .. c4)
local c5 = Profile.CalcReward({ won = false, deposited = -5, stolen = "x", hits = nil })
Check("calc_clamped", c5 == E.MatchBase, "coins=" .. c5)

-- RecordMatch：叠加金币并写档
local rec = Profile.RecordMatch({ won = true, deposited = 2, stolen = 1, hits = 3, charId = "lazi" })
Check("record_coins", rec.coinsEarned == 40 and rec.coins == 40 and Profile.GetCoins() == 40,
    string.format("earned=%d coins=%d", rec.coinsEarned, rec.coins))
Check("record_breakdown", rec.reward ~= nil and rec.reward.base == 10 and rec.reward.win == 20
    and rec.reward.deposit == 6 and rec.reward.steal == 1 and rec.reward.hit == 3,
    rec.reward and string.format("base=%d win=%d dep=%d steal=%d hit=%d",
        rec.reward.base, rec.reward.win, rec.reward.deposit, rec.reward.steal, rec.reward.hit) or "nil")
local r1 = Profile.Records()
Check("record_stats", r1.games == 1 and r1.wins == 1 and r1.totalEarned == 40 and r1.totalDeposited == 2,
    string.format("games=%d wins=%d earned=%d", r1.games, r1.wins, r1.totalEarned))

-- 持久化：重新读盘
local loaded = Profile.Reload()
Check("persist_coins", loaded.coins == 40 and loaded.totalEarned == 40,
    string.format("coins=%d earned=%d", loaded.coins, loaded.totalEarned))

-- 商店：金币不足 / 未拥有不能装备 / 未知皮肤
local ok, reason = Profile.BuySkin("lazi_ice")
Check("buy_insufficient", ok == false and reason == "insufficient" and Profile.GetCoins() == 40,
    string.format("ok=%s reason=%s coins=%d", tostring(ok), tostring(reason), Profile.GetCoins()))
ok, reason = Profile.BuySkin("no_such_skin")
Check("buy_unknown", ok == false and reason == "unknown", tostring(reason))
ok, reason = Profile.BuySkin("lazi_classic")
Check("buy_free", ok == true and reason == "free" and Profile.IsSkinOwned("lazi_classic"), tostring(reason))
ok, reason = Profile.EquipSkin("lazi_ice")
Check("equip_not_owned", ok == false and reason == "not_owned"
    and Profile.GetEquippedSkinId("lazi") == "lazi_classic", tostring(reason))
ok, reason = Profile.EquipSkin("nope")
Check("equip_unknown", ok == false and reason == "unknown", tostring(reason))

-- 购买冰霜垃圾桶（60 金币）
Profile.AddCoins(60)
Check("add_coins", Profile.GetCoins() == 100 and Profile.Records().totalEarned == 100,
    string.format("coins=%d", Profile.GetCoins()))
ok, reason = Profile.BuySkin("lazi_ice")
Check("buy_ok", ok == true and reason == "bought" and Profile.GetCoins() == 40 and Profile.IsSkinOwned("lazi_ice"),
    string.format("ok=%s reason=%s coins=%d", tostring(ok), tostring(reason), Profile.GetCoins()))
ok, reason = Profile.BuySkin("lazi_ice")
Check("buy_owned_no_charge", ok == true and reason == "owned" and Profile.GetCoins() == 40, tostring(reason))
ok, reason = Profile.EquipSkin("lazi_ice")
Check("equip_ok", ok == true and reason == "equipped" and Profile.GetEquippedSkinId("lazi") == "lazi_ice",
    tostring(reason))
Check("equip_per_char", Profile.GetEquippedSkinId("leizi") == "leizi_classic"
    and Profile.GetEquippedSkinId("qiezi") == "qiezi_classic"
    and Profile.GetEquippedSkinId("taozi") == "taozi_classic",
    "未买皮肤的角色回退经典")

Profile.AddCoins(80)
ok, reason = Profile.BuySkin("leizi_thunder")
Check("buy_thunder", ok == true and reason == "bought" and Profile.GetCoins() == 40, tostring(reason))
Profile.EquipSkin("leizi_thunder")
Check("default_skin_fallback", Settings.DefaultSkinFor("lazi").id == "lazi_classic"
    and Settings.GetSkin("lazi", "leizi_thunder").id == "lazi_classic"
    and Settings.GetSkin("lazi", nil).id == "lazi_classic", "跨角色/空 id 回退经典")

-- 装备经典＝清除覆盖，回到默认
Profile.EquipSkin("lazi_classic")
Check("equip_classic_resets", Profile.GetEquippedSkinId("lazi") == "lazi_classic"
    and Profile.Get().equippedSkins["lazi"] == nil, "equippedSkins.lazi=nil")
Profile.EquipSkin("lazi_ice")

-- 持久化皮肤
loaded = Profile.Reload()
Check("persist_skins", loaded.ownedSkins["lazi_ice"] == true and loaded.ownedSkins["leizi_thunder"] == true
    and loaded.equippedSkins["lazi"] == "lazi_ice" and loaded.equippedSkins["leizi"] == "leizi_thunder"
    and loaded.coins == 40,
    string.format("coins=%d lazi=%s leizi=%s", loaded.coins,
        tostring(loaded.equippedSkins["lazi"]), tostring(loaded.equippedSkins["leizi"])))

-- 皮肤配置表完整性（10 角色：各 1 经典免费 + 付费皮肤 9 款，灯笼暂无付费款）
local perChar, classicN = true, 0
for _, charId in ipairs(Settings.CharacterOrder) do
    local list = Settings.SkinsFor(charId)
    if #list < 1 or list[1].price ~= 0 or list[1].charId ~= charId then
        perChar = false
    end
    for i = 2, #list do
        if list[i].charId ~= charId or list[i].price <= 0 then
            perChar = false
        end
    end
    classicN = classicN + 1
end
Check("skin_table_count", #Settings.Skins == 19 and classicN == #Settings.CharacterOrder,
    "count=" .. #Settings.Skins .. " classic=" .. classicN)
Check("skin_per_char", perChar, "每角色 1 经典免费 + 其余为付费皮肤")
local pathsOk = true
local seen = {}
for _, s in ipairs(Settings.Skins) do
    if type(s.path) ~= "string" or seen[s.path] or not string.find(s.path, "image/character/", 1, true) then
        pathsOk = false
    end
    seen[s.path] = true
end
Check("skin_paths_unique", pathsOk, #Settings.Skins .. " 个不同图集路径")

-- ResetProgress 只清金币/皮肤，不动音量/引导/战绩
Profile.SetVolume(55)
Profile.SetTutorialSeen(true)
Profile.ResetProgress()
local after = Profile.Reload()
Check("reset_progress_keeps_settings", after.coins == 0 and next(after.ownedSkins) == nil
    and next(after.equippedSkins) == nil and after.volume == 55 and after.tutorialSeen == true
    and after.games == 1 and after.wins == 1,
    string.format("coins=%d games=%d volume=%d tutorial=%s", after.coins, after.games,
        after.volume, tostring(after.tutorialSeen)))
Profile.SetVolume(70)

print(string.format("[ECON] RESULT pass=%d fail=%d", pass, fail))

-- 逻辑检查完成后启动单机入口渲染选角页，让截图成为有效视觉证据
require("network.Standalone").Start()
