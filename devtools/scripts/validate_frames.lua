-- ============================================================================
-- validate_frames.lua — 头像框系统验证
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local pass, fail = 0, 0
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[FRAMES] CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or ""))
end

Profile.ResetProgress()

Check("frames_count", #Settings.AvatarFrames == 6, "count=" .. #Settings.AvatarFrames)
local paths, wood = {}, nil
local fieldsOk = true
for _, f in ipairs(Settings.AvatarFrames) do
    paths[f.path] = true
    if f.default then wood = f.id end
    if type(f.name) ~= "string" or type(f.path) ~= "string" or type(f.rarity) ~= "string" then
        fieldsOk = false
    end
end
Check("frame_fields", fieldsOk, "")
local np = 0
for _ in pairs(paths) do np = np + 1 end
Check("frame_paths_unique", np == 6, "paths=" .. np)
Check("frame_default_wood", wood == "wood", tostring(wood))
Check("frame_path_helper", Settings.FramePortraitPath("gold") == "image/ui/frame_gold.png",
    Settings.FramePortraitPath("gold"))

local list = Profile.GetFrames()
Check("frames_list_count", #list == 6, "count=" .. #list)
local woodEntry, silverEntry = nil, nil
for _, e in ipairs(list) do
    if e.id == "wood" then woodEntry = e end
    if e.id == "silver" then silverEntry = e end
end
Check("wood_owned_equipped", woodEntry ~= nil and woodEntry.owned and woodEntry.equipped, "")
Check("silver_locked", silverEntry ~= nil and silverEntry.owned == false and silverEntry.equipped == false, "")
Check("equipped_default", Profile.GetEquippedFrame() == "wood", Profile.GetEquippedFrame())

local okNo, reasonNo = Profile.EquipFrame("silver")
Check("equip_locked", okNo == false and reasonNo == "not_owned" and Profile.GetEquippedFrame() == "wood",
    tostring(reasonNo))

local okIns, reasonIns = Profile.BuyFrame("bronze")
Check("buy_insufficient", okIns == false and reasonIns == "insufficient", tostring(reasonIns))
Profile.AddCoins(200)
local okBuy, reasonBuy = Profile.BuyFrame("bronze")
Check("buy_ok", okBuy == true, tostring(reasonBuy))
local okEqB, reasonEqB = Profile.EquipFrame("bronze")
Check("equip_bronze", okEqB == true and Profile.GetEquippedFrame() == "bronze", tostring(reasonEqB))

local okG, reasonG = Profile.GrantFrame("silver")
Check("grant", okG == true, tostring(reasonG))
local okEqS = Profile.EquipFrame("silver")
Check("equip_silver", okEqS == true and Profile.GetEquippedFrame() == "silver", "")
local okBad, reasonBad = Profile.EquipFrame("nonexistent")
Check("unknown", okBad == false and reasonBad == "unknown", tostring(reasonBad))

Profile.Reload()
Check("roundtrip",
    Profile.GetEquippedFrame() == "silver"
    and Profile.OwnsFrame("bronze") and Profile.OwnsFrame("silver")
    and Profile.OwnsFrame("gold") == false,
    "equipped=" .. Profile.GetEquippedFrame())

local fs = Menu.GetFrameState()
Check("menu_state", fs ~= nil and fs.equippedFrame == "silver" and #fs.frames == 6,
    "equipped=" .. tostring(fs and fs.equippedFrame))
local okMenu = Menu.EquipFrame("wood")
Check("menu_equip", okMenu == true and Menu.GetFrameState().equippedFrame == "wood", "")

Profile.ResetProgress()
print(string.format("[FRAMES] RESULT pass=%d fail=%d", pass, fail))
