-- ============================================================================
-- validate_frames_level.lua — 头像框等级解锁验证
-- 1. Profile.OwnsFrame 在等级达到 minLevel 时返回 true（即使没买过）；
-- 2. 升级（Profile.AddExp）时达标头像框自动落盘到 ownedFrames，重载后仍在。
-- 头像框表：wood(默认) / bronze(200 金币) / silver(3 级) / gold(6 级)
--           diamond(10 级) / master(15 级)。
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[FRAMESLV] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.ResetProgress()

local P = Settings.Progression
local function needExp(level)
    return P.BaseExp + (level - 1) * P.ExpPerLevel
end

-- ---------------------------------------------------------------------------
-- 1. 1 级：默认框可用；付费框 / 等级框都未拥有
-- ---------------------------------------------------------------------------
Check("wood_default_owned", Profile.OwnsFrame("wood") == true, "wood")
Check("bronze_not_owned_at_lv1", Profile.OwnsFrame("bronze") == false, "bronze")
Check("silver_not_owned_at_lv1", Profile.OwnsFrame("silver") == false, "silver")
Check("gold_not_owned_at_lv1", Profile.OwnsFrame("gold") == false, "gold")

-- ---------------------------------------------------------------------------
-- 2. 升到 3 级：白银框 minLevel=3 达标即拥有（没买过也算），并自动落盘 ownedFrames
-- ---------------------------------------------------------------------------
local expToLv3 = needExp(1) + needExp(2)
Profile.AddExp(expToLv3)
Check("level_reached_3", Profile.GetLevel() == 3, "level=" .. tostring(Profile.GetLevel()))
Check("silver_owned_by_level", Profile.OwnsFrame("silver") == true, "silver")

local raw = Profile.Load()
Check("silver_persisted_to_ownedframes", (raw.ownedFrames or {})["silver"] == true,
    "ownedFrames.silver=" .. tostring((raw.ownedFrames or {})["silver"]))
Check("gold_still_locked_at_lv3", Profile.OwnsFrame("gold") == false, "gold")

-- 重载落盘校验
Profile.Reload()
Check("silver_survives_reload", Profile.OwnsFrame("silver") == true, "silver reload")
Check("gold_still_locked_after_reload", Profile.OwnsFrame("gold") == false, "gold reload")

-- ---------------------------------------------------------------------------
-- 3. 升到 6 级：黄金框 minLevel=6 解锁；白银仍在；钻石(10)/大师(15)仍锁
-- ---------------------------------------------------------------------------
local expToLv6 = needExp(3) + needExp(4) + needExp(5)
Profile.AddExp(expToLv6)
Check("level_reached_6", Profile.GetLevel() == 6, "level=" .. tostring(Profile.GetLevel()))
Check("gold_owned_by_level", Profile.OwnsFrame("gold") == true, "gold")
Check("silver_still_owned", Profile.OwnsFrame("silver") == true, "silver")
Check("diamond_locked_at_lv6", Profile.OwnsFrame("diamond") == false, "diamond")
Check("master_locked_at_lv6", Profile.OwnsFrame("master") == false, "master")

Profile.Reload()
Check("gold_survives_reload", Profile.OwnsFrame("gold") == true, "gold reload")
Check("silver_survives_reload_2", Profile.OwnsFrame("silver") == true, "silver reload 2")

print(string.format("[FRAMESLV] RESULT pass=%d fail=%d", pass, fail))
