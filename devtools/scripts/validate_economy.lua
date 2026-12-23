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
    and Profile.GetDiamonds() == 0 and Profile.Records().wheelSpins == 0
    and Profile.IsSkinOwned("lazi_classic") == true and Profile.IsSkinOwned("lazi_ice") == false,
    string.format("coins=%d earned=%d diamonds=%d", Profile.GetCoins(), Profile.Records().totalEarned, Profile.GetDiamonds()))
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

-- 钻石奖励：每局必得（参与 +1，胜利再 +1）
local dLose = Profile.CalcDiamondReward({ won = false })
local dWin = Profile.CalcDiamondReward({ won = true })
Check("diamond_reward", dLose == E.DiamondBase and dWin == E.DiamondBase + E.DiamondWinBonus
    and E.DiamondBase == 1 and E.DiamondWinBonus == 1,
    string.format("lose=%d win=%d", dLose, dWin))

-- RecordMatch：叠加金币并写档
-- 注意：mode 缺省会被当作排位局，额外发段位对局奖励（RewardService.MatchReward），
-- 这里只验基础奖励公式，所以显式传 mode = "solo"；排位奖励由 validate_ranked_server / validate_cloud_rank 覆盖。
local rec = Profile.RecordMatch({ won = true, deposited = 2, stolen = 1, hits = 3, charId = "lazi", mode = "solo" })
Check("record_coins", rec.coinsEarned == 40 and rec.coins == 40 and Profile.GetCoins() == 40,
    string.format("earned=%d coins=%d", rec.coinsEarned, rec.coins))
Check("record_breakdown", rec.reward ~= nil and rec.reward.base == 10 and rec.reward.win == 20
    and rec.reward.deposit == 6 and rec.reward.steal == 1 and rec.reward.hit == 3,
    rec.reward and string.format("base=%d win=%d dep=%d steal=%d hit=%d",
        rec.reward.base, rec.reward.win, rec.reward.deposit, rec.reward.steal, rec.reward.hit) or "nil")
local r1 = Profile.Records()
Check("record_stats", r1.games == 1 and r1.wins == 1 and r1.totalEarned == 40 and r1.totalDeposited == 2
    and r1.diamonds == 2 and r1.totalDiamonds == 2,
    string.format("games=%d wins=%d earned=%d diamonds=%d", r1.games, r1.wins, r1.totalEarned, r1.diamonds))
Check("record_diamonds", rec.diamondsEarned == 2 and rec.diamonds == 2 and rec.totalDiamonds == 2
    and Profile.GetDiamonds() == 2,
    string.format("earned=%d total=%d", rec.diamondsEarned, rec.totalDiamonds))

-- 持久化：重新读盘
local loaded = Profile.Reload()
Check("persist_coins", loaded.coins == 40 and loaded.totalEarned == 40
    and (loaded.diamonds or 0) == 2 and (loaded.totalDiamonds or 0) == 2,
    string.format("coins=%d earned=%d diamonds=%d", loaded.coins, loaded.totalEarned, loaded.diamonds or 0))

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

-- 购买冰霜垃圾桶（v4 普通档 600；价格取 Settings 真实值）
local iceSkin = Settings.FindSkin("lazi_ice")
local icePrice = iceSkin and iceSkin.price or 0
Profile.AddCoins(icePrice + 60)
Check("add_coins", Profile.GetCoins() == 100 + icePrice and Profile.Records().totalEarned == 100 + icePrice,
    string.format("coins=%d price=%d", Profile.GetCoins(), icePrice))
ok, reason = Profile.BuySkin("lazi_ice")
Check("buy_ok", ok == true and reason == "bought" and Profile.GetCoins() == 100 and Profile.IsSkinOwned("lazi_ice"),
    string.format("ok=%s reason=%s coins=%d", tostring(ok), tostring(reason), Profile.GetCoins()))
ok, reason = Profile.BuySkin("lazi_ice")
Check("buy_owned_no_charge", ok == true and reason == "owned" and Profile.GetCoins() == 100, tostring(reason))
ok, reason = Profile.EquipSkin("lazi_ice")
Check("equip_ok", ok == true and reason == "equipped" and Profile.GetEquippedSkinId("lazi") == "lazi_ice",
    tostring(reason))
Check("equip_per_char", Profile.GetEquippedSkinId("leizi") == "leizi_classic"
    and Profile.GetEquippedSkinId("qiezi") == "qiezi_classic"
    and Profile.GetEquippedSkinId("taozi") == "taozi_classic",
    "未买皮肤的角色回退经典")

local thunderSkin = Settings.FindSkin("leizi_thunder")
local thunderPrice = thunderSkin and thunderSkin.price or 0
Profile.AddCoins(thunderPrice + 80)
ok, reason = Profile.BuySkin("leizi_thunder")
Check("buy_thunder", ok == true and reason == "bought" and Profile.GetCoins() == 180, tostring(reason))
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
    and loaded.coins == 180,
    string.format("coins=%d lazi=%s leizi=%s", loaded.coins,
        tostring(loaded.equippedSkins["lazi"]), tostring(loaded.equippedSkins["leizi"])))

-- 皮肤配置表完整性（10 角色：各 1 经典免费 + 付费皮肤 11 款；
-- 其中 denglong_blackhat / xueren_garden 是「仅换帽皮」变体，复用基础图集、只有 hatPath 不同）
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
Check("skin_table_count", #Settings.Skins == 21 and classicN == #Settings.CharacterOrder,
    "count=" .. #Settings.Skins .. " classic=" .. classicN)
Check("skin_per_char", perChar, "每角色 1 经典免费 + 其余为付费皮肤")

-- v4 档位定价：经典 0 / 普通 600 / 稀有 1200 / 史诗 2400 / 传说 4800；付费 11 款 + 经典 10 款，商店总价 20400
local paidN, classicPaidN, totalPrice = 0, 0, 0
local tierPriceOk = true
for _, s in ipairs(Settings.Skins) do
    local tier = Settings.SkinTier(s.tier)
    if s.price > 0 then
        paidN = paidN + 1
        totalPrice = totalPrice + s.price
        if tier.price ~= s.price then tierPriceOk = false end
    else
        classicPaidN = classicPaidN + 1
        if tier.price ~= 0 then tierPriceOk = false end
    end
end
Check("skin_tier_prices", paidN == 11 and classicPaidN == 10 and totalPrice == 20400 and tierPriceOk,
    string.format("paid=%d classic=%d total=%d tierOk=%s", paidN, classicPaidN, totalPrice, tostring(tierPriceOk)))
Check("skin_tier_order", #Settings.SkinTierOrder == 4
    and Settings.SkinTierOrder[1] == "common" and Settings.SkinTierOrder[2] == "rare"
    and Settings.SkinTierOrder[3] == "epic" and Settings.SkinTierOrder[4] == "legendary",
    table.concat(Settings.SkinTierOrder, ","))
local pathsOk = true
local seen = {}          -- 图集路径 -> 该路径上已出现过的 hatPath
local sharedAtlases = 0  -- 复用同一张图集的次数（只允许「仅换帽皮」变体）
for _, s in ipairs(Settings.Skins) do
    if type(s.path) ~= "string" or not string.find(s.path, "image/character/", 1, true) then
        pathsOk = false
    else
        local hats = seen[s.path]
        if hats == nil then
            seen[s.path] = { [tostring(s.hatPath)] = true }
        else
            sharedAtlases = sharedAtlases + 1
            if hats[tostring(s.hatPath)] then pathsOk = false end
            hats[tostring(s.hatPath)] = true
        end
    end
end
Check("skin_paths_unique", pathsOk,
    string.format("%d 款皮肤，复用图集 %d 次（仅换帽皮变体）", #Settings.Skins, sharedAtlases))

-- 幸运转盘（纯逻辑：权重、消耗、皮肤奖、重复折算、存档）
local W = Settings.Wheel
Check("wheel_config", W.Cost == 2 and W.Cost10 == 18 and #W.Prizes == 8 and W.SkinDuplicateRate == 0.1,
    string.format("cost=%d cost10=%d prizes=%d rate=%s", W.Cost, W.Cost10, #W.Prizes, tostring(W.SkinDuplicateRate)))
local weightSum = 0
for _, pz in ipairs(W.Prizes) do weightSum = weightSum + pz.weight end
Check("wheel_weights", weightSum == 100, "sum=" .. weightSum)

Profile.AddDiamonds(20, true)
local dBefore, cBefore = Profile.GetDiamonds(), Profile.GetCoins()
Profile.SetWheelRandom(function() return 0.0 end)
local wres, wreason = Profile.SpinWheel(1)
Check("wheel_spin1_coins", wres ~= nil and wreason == "ok" and wres.prize.index == 1
    and wres.prize.kind == "coins" and wres.prize.segment == 0 and wres.prize.angle == 22.5
    and wres.coinsWon == 30 and Profile.GetCoins() == cBefore + 30 and Profile.GetDiamonds() == dBefore - 2
    and Profile.Records().wheelSpins == 1,
    string.format("coins=%d diamonds=%d spins=%d", Profile.GetCoins(), Profile.GetDiamonds(), Profile.Records().wheelSpins))

-- 重复皮肤折算：floor(档位价 × SkinDuplicateRate 0.1) → 普通 60 / 稀有 120 / 史诗 240 / 传说 480
local dupCoinsByTier = {}
for _, sk in ipairs(Settings.Skins) do
    if sk.price > 0 then
        dupCoinsByTier[sk.id] = math.floor(sk.price * W.SkinDuplicateRate)
    end
end
Check("wheel_duplicate_rate", dupCoinsByTier["lazi_ice"] == 60 and dupCoinsByTier["taozi_mint"] == 60
    and dupCoinsByTier["qiezi_flame"] == 120 and dupCoinsByTier["baitong_gold"] == 120
    and dupCoinsByTier["xueren_moon"] == 240 and dupCoinsByTier["denglong_blackhat"] == 240
    and dupCoinsByTier["leizi_thunder"] == 480 and dupCoinsByTier["xueren_garden"] == 480,
    "common60/rare120/epic240/legendary480")

-- 十连抽全中「皮肤」扇区（权重累计 24/28/46/51，0.48 * 100 = 48 落在 [46,51)）：先拿完剩余未拥有的付费皮肤，
-- 集齐后按所在档位 floor(价 × 0.1) 折算金币
local paidTotal, ownedBefore = 0, 0
for _, sk in ipairs(Settings.Skins) do
    if sk.price > 0 then
        paidTotal = paidTotal + 1
        if Profile.IsSkinOwned(sk.id) then ownedBefore = ownedBefore + 1 end
    end
end
local unownedBefore = paidTotal - ownedBefore
Profile.SetWheelRandom(function() return 0.48 end)
local dBefore10, cBefore10 = Profile.GetDiamonds(), Profile.GetCoins()
local w10, wr10 = Profile.SpinWheel(10)
local skinsGot, dupCount, dupCoins = 0, 0, 0
local dupCoinsOk = true
if w10 then
    for _, r in ipairs(w10.results) do
        if r.duplicate then
            dupCount = dupCount + 1
            dupCoins = dupCoins + (r.coins or 0)
            local valid = false
            for _, amt in pairs(dupCoinsByTier) do
                if r.coins == amt then valid = true break end
            end
            if not valid then dupCoinsOk = false end
        elseif r.skinId ~= nil then skinsGot = skinsGot + 1 end
    end
end
local ownedPaid = 0
for _, sk in ipairs(Settings.Skins) do
    if sk.price > 0 and Profile.IsSkinOwned(sk.id) then ownedPaid = ownedPaid + 1 end
end
local expectDup = 10 - unownedBefore
Check("wheel_spin10_skins", w10 ~= nil and wr10 == "ok" and w10.count == 10 and w10.cost == 18
    and skinsGot == unownedBefore and dupCount == expectDup and dupCoinsOk
    and w10.coinsWon == dupCoins
    and ownedPaid == paidTotal and Profile.GetDiamonds() == dBefore10 - 18
    and Profile.GetCoins() == cBefore10 + dupCoins and Profile.Records().wheelSpins == 11,
    string.format("skins=%d(unowned=%d) dup=%d dupCoins=%d ownedPaid=%d/%d coins=%d diamonds=%d",
        skinsGot, unownedBefore, dupCount, dupCoins, ownedPaid, paidTotal, Profile.GetCoins(), Profile.GetDiamonds()))

-- 0.9 * 100 = 90 落在 [85,99) → 80 金币扇区；用光剩余 2 钻石后不足
Profile.SetWheelRandom(function() return 0.9 end)
local cBefore80 = Profile.GetCoins()
local wCoins80 = Profile.SpinWheel(1)
Check("wheel_spin1_coins80", wCoins80 ~= nil and wCoins80.prize.index == 7 and wCoins80.coinsWon == 80
    and Profile.GetCoins() == cBefore80 + 80 and Profile.GetDiamonds() == 0
    and Profile.Records().wheelSpins == 12,
    wCoins80 and ("index=" .. tostring(wCoins80.prize.index) .. " coinsWon=" .. tostring(wCoins80.coinsWon)
        .. " diamonds=" .. tostring(Profile.GetDiamonds())) or "nil")
local wInsuf, rInsuf = Profile.SpinWheel(1)
Check("wheel_insufficient", wInsuf == nil and rInsuf == "insufficient"
    and Profile.GetDiamonds() == 0 and Profile.Records().wheelSpins == 12,
    string.format("reason=%s diamonds=%d", tostring(rInsuf), Profile.GetDiamonds()))

-- 0.995 * 100 = 99.5 落在 [99,100) → 5 钻石扇区
Profile.SetWheelRandom(function() return 0.995 end)
Profile.AddDiamonds(2, true)
local wDia = Profile.SpinWheel(1)
Check("wheel_spin1_diamond5", wDia ~= nil and wDia.prize.index == 8 and wDia.diamondsWon == 5
    and Profile.GetDiamonds() == 5 and Profile.Records().wheelSpins == 13,
    wDia and ("index=" .. tostring(wDia.prize.index) .. " diamonds=" .. tostring(Profile.GetDiamonds())) or "nil")
Profile.SetWheelRandom(nil)

-- ResetProgress 只清金币/皮肤，不动音量/引导/战绩
Profile.SetVolume(55)
Profile.SetTutorialSeen(true)
Profile.ResetProgress()
local after = Profile.Reload()
Check("reset_progress_keeps_settings", after.coins == 0 and (after.diamonds or 0) == 0
    and (after.totalDiamonds or 0) == 0 and (after.wheelSpins or 0) == 0
    and next(after.ownedSkins) == nil
    and next(after.equippedSkins) == nil and after.volume == 55 and after.tutorialSeen == true
    and after.games == 1 and after.wins == 1,
    string.format("coins=%d diamonds=%d spins=%d games=%d volume=%d tutorial=%s", after.coins,
        after.diamonds or 0, after.wheelSpins or 0, after.games, after.volume, tostring(after.tutorialSeen)))
Profile.SetVolume(70)

print(string.format("[ECON] RESULT pass=%d fail=%d", pass, fail))

-- 逻辑检查完成后启动单机入口渲染选角页，让截图成为有效视觉证据
require("network.Standalone").Start()
