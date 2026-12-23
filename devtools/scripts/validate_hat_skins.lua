-- ============================================================================
-- validate_hat_skins.lua — 圣诞帽新贴图 + 皮肤专属帽皮验证（逻辑 + 截图）
-- 覆盖：21 款皮肤 hatPath 配置（经典共用红帽 / 11 款付费皮肤 11 张唯一帽皮）→
--       12 张帽贴图世界尺寸 38/45、资源异步就绪 38x38 →
--       本地玩家装备「冰霜垃圾桶」背着 3 顶帽子时 View.HatPathFor 返回 Hat_Ice.png →
--       切回经典皮肤立即回退 Hat.png、再装备冰霜恢复 Hat_Ice.png →
--       地上散帽与其他玩家（即使其角色装备付费皮肤）背着的帽子均用经典 Hat.png；
--       结束后停留身着冰霜垃圾桶 + 背 3 顶冰霜圣诞帽姿态供截图核对。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Profile = require("core.Profile")
local SpriteCache = require("core.SpriteCache")
local Entities = require("game.Entities")
local View = require("game.View")
local World = require("core.World")
local Menu = require("ui.Menu")

local PREFIX = "[HATSKIN] "
local pass, fail = 0, 0
local done = false

local function P(fmt, ...)
    print(PREFIX .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6)
end

-- ---------------------------------------------------------------------------
-- 1) 配置层：19 款皮肤帽皮映射 + 10 张贴图唯一性/世界尺寸
-- ---------------------------------------------------------------------------
local baseHat = Settings.Textures.Hat
local hatSet, uniqueCount = {}, 0
local allHaveHat, classicUsesBase, paidUnique, paidCount = true, true, true, 0
local paidPaths = {}
local allWorldSize = true
for _, skin in ipairs(Settings.Skins) do
    local checkHat = skin.hatPath
    if type(checkHat) ~= "string" then allHaveHat = false end
    local hp = Settings.HatPathForSkin(skin.id)
    if skin.price <= 0 then
        if hp ~= baseHat then classicUsesBase = false end
    else
        paidCount = paidCount + 1
        if hp == baseHat or paidPaths[hp] ~= nil then paidUnique = false end
        paidPaths[hp] = skin.id
    end
    if hp ~= nil and not hatSet[hp] then
        hatSet[hp] = true
        uniqueCount = uniqueCount + 1
        local ws = SpriteCache.WorldSize[hp]
        local expect = 38 / Settings.BasePpu
        if ws == nil or not Near(ws[1], expect) or not Near(ws[2], expect) then
            allWorldSize = false
        end
    end
end
Check("skins_all_have_hat_path", allHaveHat, string.format("skins=%d", #Settings.Skins))
Check("classic_skins_use_base_hat", classicUsesBase, "classic->" .. baseHat)
local paidExpected = 0
for _, s in ipairs(Settings.Skins) do
    if s.price > 0 then paidExpected = paidExpected + 1 end
end
Check("paid_skins_unique_hat_paths", paidUnique and paidCount == paidExpected and paidCount > 0
    and uniqueCount == paidCount + 1,
    string.format("paid=%d uniquePaths=%d totalPaths=%d", paidCount, paidCount, uniqueCount))
Check("hat_world_size_38", allWorldSize, string.format("expect=%.5f", 38 / Settings.BasePpu))
Check("hat_path_unknown_fallback", Settings.HatPathForSkin("no_such_skin") == baseHat
    and Settings.HatPathForSkin(nil) == baseHat, "fallback=" .. tostring(Settings.HatPathForSkin(nil)))

-- ---------------------------------------------------------------------------
-- 2) 运行时：开局 → 背 3 顶帽子 → 核对帽皮解析
-- ---------------------------------------------------------------------------
Profile.Reload()
Profile.ResetProgress()
Profile.SetTutorialSeen(true)
-- 皮肤价格取 Settings v4 档位价（普通 600 / 稀有 1200 / 史诗 2400 / 传说 4800），这里给够金币
local iceSkin = Settings.FindSkin("lazi_ice")
Profile.AddCoins((iceSkin and iceSkin.price or 0) + 1000)
Profile.BuySkin("lazi_ice")
Profile.EquipSkin("lazi_ice")

Standalone.Start()

-- 帽皮贴图是懒加载的：这里先把 12 张帽贴图全部排进异步队列，
-- 否则到 finish 阶段才 Load 会排在其它资源后面，6 秒内等不到（实测要 ~580 帧）。
for path in pairs(hatSet) do
    SpriteCache.Load(path)
end

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

-- StartMatch 会 RebuildRoster + RestoreLocalSeat 重建全部玩家实体（旧的 node 会被 Dispose），
-- 所以每次开局后必须重新取 sim / me，并重新清掉 bot 与其他玩家刚体，否则会拿到已销毁的节点。
local function Refresh()
    sim = Standalone.GetSim()
    me = Standalone.GetLocalPlayer()
    if sim ~= nil then sim.bots = {} end
    for id, p in pairs(Entities.Players) do
        if me ~= nil and id ~= me.id and p.body ~= nil then
            pcall(function() p.body:SetEnabled(false) end)
        end
    end
end
Refresh()

local t, tick = 0, 0
local phase = "boot"
local phaseTimer = 0
local picked = {}
local otherPlayer, otherHat, freeHat = nil, nil, nil
local readyWait = 0

Standalone.onTick = function(dt)
    t = t + dt
    tick = tick + 1
    phaseTimer = phaseTimer + dt

    if phase == "boot" then
        if t > 0.4 then
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            Refresh()
            phase, phaseTimer = "start", 0
        end
        return
    end

    if phase == "start" then
        if sim.state == sim.STATE.Playing then
            me.body.linearVelocity = Vector2(0, 0)
            me.node:SetPosition2D(0, World.GroundTop() + 1.2)
            phase, phaseTimer = "land", 0
        end
        return
    end

    if phase == "land" then
        if me.isGrounded and phaseTimer > 0.3 then
            local wantCamp = (me.camp == Settings.Camp.Blue) and Settings.Camp.Red or Settings.Camp.Blue
            for _, hat in pairs(Entities.Hats) do
                if #picked < 3 and not hat.carried then
                    hat.camp = wantCamp
                    hat.owner = 0
                    hat.cooldown = 0
                    Entities.PickUpHat(sim, me, hat)
                    picked[#picked + 1] = hat
                end
            end
            -- 另找两顶未被背起的帽子：一顶作为地上散帽，一顶用于验证「其他玩家背着」的节点状态
            for _, hat in pairs(Entities.Hats) do
                if not hat.carried then
                    if freeHat == nil then freeHat = hat
                    elseif otherHat == nil then otherHat = hat end
                end
            end
            for id, p in pairs(Entities.Players) do
                if id ~= me.id then otherPlayer = p break end
            end
            phase, phaseTimer = "settle", 0
        elseif phaseTimer > 2.5 then
            Check("landed_midfield", false, "timeout waiting for grounded")
            phase, phaseTimer = "finish", 0
        end
        return
    end

    if phase == "settle" then
        if phaseTimer < 0.3 then return end
        phase, phaseTimer = "finish", 0
        return
    end

    if phase == "finish" then
        -- 等全部帽皮贴图异步就绪（最多 6 秒）。
        -- 注意：SpriteCache 是懒加载，没被画到的帽皮（其他付费皮肤）永远不会自己就绪，
        -- 所以这里必须先显式 Load 一遍，否则 hat_textures_ready 永远 FAIL。
        local missing = {}
        for path in pairs(hatSet) do
            SpriteCache.Load(path)
            if not SpriteCache.IsReady(path) then missing[#missing + 1] = path end
        end
        if #missing > 0 and readyWait < 30.0 then
            readyWait = readyWait + dt
            return
        end
        Check("hat_textures_ready", #missing == 0,
            #missing == 0 and string.format("%d/%d textures", uniqueCount, uniqueCount) or ("missing: " .. table.concat(missing, ",")))
        local all38 = true
        for path in pairs(hatSet) do
            local w, h = SpriteCache.Size(path)
            if w ~= 38 or h ~= 38 then all38 = false end
        end
        Check("hat_texture_size_38", all38, "actual pixel size")

        Check("picked_three_for_local", #picked == 3 and #me.wornHats == 3,
            string.format("picked=%d worn=%d", #picked, #me.wornHats))
        local ents = View.Collect()
        local icePath, baseCount, iceCount = "image/game/Hat_Ice.png", 0, 0
        for _, hat in ipairs(picked) do
            local hp = View.HatPathFor(ents, hat.node)
            if hp == icePath then iceCount = iceCount + 1 elseif hp == baseHat then baseCount = baseCount + 1 end
        end
        Check("local_carried_uses_equipped_hat", iceCount == 3 and baseCount == 0,
            string.format("ice=%d base=%d path=%s", iceCount, baseCount, tostring(View.HatPathFor(ents, picked[1] and picked[1].node))))
        Check("local_skin_equipped_ice", Profile.GetEquippedSkinId("lazi") == "lazi_ice")

        if freeHat ~= nil then
            Check("ground_hat_uses_base", View.HatPathFor(ents, freeHat.node) == baseHat,
                View.HatPathFor(ents, freeHat.node))
        else
            Check("ground_hat_uses_base", false, "no free hat found")
        end
        if otherHat ~= nil and otherPlayer ~= nil then
            -- 节点上模拟「其他玩家背着帽子」：即使其角色装备付费皮肤，也只画经典帽（与角色皮肤仅本地可见一致）
            local paid = nil
            for _, s in ipairs(Settings.Skins) do
                if s.charId == otherPlayer.charId and s.price > 0 then paid = s break end
            end
            if paid ~= nil then
                -- 付费皮肤按 v4 档位价：先按真实价格补够金币，否则 BuySkin 会因余额不足失败
                Profile.AddCoins((paid.price or 0) + 1000)
                Profile.BuySkin(paid.id)
                Profile.EquipSkin(paid.id)
            end
            otherHat.node:SetVar(Settings.VARS.Carried, Variant(true))
            otherHat.node:SetVar(Settings.VARS.Owner, Variant(otherPlayer.id))
            local ents2 = View.Collect()
            local hpOther = View.HatPathFor(ents2, otherHat.node)
            otherHat.node:SetVar(Settings.VARS.Carried, Variant(false))
            otherHat.node:SetVar(Settings.VARS.Owner, Variant(0))
            Check("other_player_hat_uses_base", hpOther == baseHat and otherPlayer.id ~= View.localPlayerId,
                string.format("path=%s other=%s local=%s", tostring(hpOther), tostring(otherPlayer.id), tostring(View.localPlayerId)))
        else
            Check("other_player_hat_uses_base", false, "no other hat/player found")
        end

        -- 切换装备皮肤后立即生效（只换绘制贴图，不改已背帽子数据）
        Profile.EquipSkin("lazi_classic")
        local pClassic = View.HatPathFor(ents, picked[1].node)
        Check("equip_classic_switches_to_base", pClassic == baseHat, tostring(pClassic))
        Profile.EquipSkin("lazi_ice")
        local pIceAgain = View.HatPathFor(ents, picked[1].node)
        Check("equip_ice_switches_back", pIceAgain == icePath, tostring(pIceAgain))

        if not done then
            done = true
            P("RESULT pass=%d fail=%d", pass, fail)
        end
        phase = "done"
        return
    end
end

P("entry loaded")
