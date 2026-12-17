-- ============================================================================
-- validate_team_outline.lua — 角色像素描边（蓝方蓝 / 红方红 / 本地玩家自己金色）验证
-- 覆盖：
--   1) #Skins×3 张描边图集（各角色/皮肤 × 蓝/红/金）预加载就绪
--   2) 路径助手：经典与皮肤图集 → _Blue / _Red / _Yellow，中立不描边
--   3) 对局实绘：本地玩家自己用 _Yellow 图集、其余蓝方用 _Blue、红方用 _Red；
--      帧格 36x36、世界尺寸 36/32 等比（屏幕像素大小不变）、无未描边角色残留
--   4) 皮肤描边：本地玩家临时装备皮肤后绘制 Lazi_Ice_Yellow（随后还原）
--   5) 把双方角色摆到同一画面截图核对蓝/红像素描边
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Entities = require("game.Entities")
local SpriteCache = require("core.SpriteCache")
local Profile = require("core.Profile")
local World = require("core.World")
local Menu = require("ui.Menu")

local passCount, failCount = 0, 0
local function P(fmt, ...)
    print("[OUTLINE] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    if cond then passCount = passCount + 1 else failCount = failCount + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

-- 拦截角色帧绘制调用，记录每帧实际使用的图集与帧格参数
local draws = {}
local origDrawRect = SpriteCache.DrawRect
SpriteCache.DrawRect = function(path, rect, sx, sy, worldW, worldH, ppu, opts)
    if type(path) == "string" and path:find("image/character/", 1, true) ~= nil then
        local d = draws[path]
        if d == nil then
            d = { count = 0 }
            draws[path] = d
        end
        d.count = d.count + 1
        d.rectX, d.rectW, d.worldW = rect.x, rect.w, worldW
    end
    return origDrawRect(path, rect, sx, sy, worldW, worldH, ppu, opts)
end

Standalone.Start()

local sim = Standalone.GetSim()
local me = Standalone.GetLocalPlayer()

local t, phase, phaseTimer = 0, "menu", 0
local pass, fail = 0, 0
local lastDraws = {}
local resultPrinted = false
local observeTicks = 0
local skinDraws = {}
local origEquip = nil
local skinCharId = nil

local function PrintResult()
    if resultPrinted then return end
    resultPrinted = true
    P("RESULT pass=%d fail=%d blue=%d red=%d elapsed=%.2f",
        passCount, failCount, sim.blueScore, sim.redScore, sim.elapsed or 0)
end

local function AllPlayers()
    local out = {}
    for _, p in pairs(Entities.Players) do out[#out + 1] = p end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function BaseSheetPath(p)
    local charId = p.charId or "lazi"
    local skinPath = nil
    if p.id == me.id then
        local skin = Settings.GetSkin(charId, Profile.GetEquippedSkinId(charId))
        if skin ~= nil then skinPath = skin.path end
    end
    return skinPath or Settings.CharacterSheet.Path(charId)
end

local function RestoreSkin()
    if origEquip ~= nil then
        Profile.GetEquippedSkinId = origEquip
        origEquip = nil
    end
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt
    local frame = draws
    draws = {}
    lastDraws = frame

    if phase == "menu" then
        if t > 1.5 then
            Profile.SetTutorialSeen(true)
            Menu.HideHelp()
            Standalone.StartMatch("lazi")
            phase, phaseTimer = "countdown", 0
        end
        return
    end

    if phase == "countdown" then
        if sim.state == sim.STATE.Playing then
            sim.bots = {}
            for _, p in pairs(Entities.Players) do
                p.input.moveX = 0
                p.input.chargeHeld = false
                p.input.jumpHeld = false
                p.body.linearVelocity = Vector2(0, 0)
            end
            phase, phaseTimer = "observe", 0
        end
        return
    end

    if phase == "observe" then
        observeTicks = observeTicks + 1
        if observeTicks < 3 then return end
        -- 等全部描边图集异步加载就绪（最多 8s），避免首帧加载慢时误报
        local loaded = true
        for _, skin in ipairs(Settings.Skins) do
            for _, camp in ipairs({ Settings.Camp.Blue, Settings.Camp.Red }) do
                if not SpriteCache.IsReady(SpriteCache.TeamSheetPath(skin.path, camp)) then loaded = false end
            end
            if not SpriteCache.IsReady(SpriteCache.SelfSheetPath(skin.path)) then loaded = false end
        end
        if not loaded and phaseTimer < 8.0 then return end

        local cs = Settings.CharacterSheet
        local players = AllPlayers()
        local blueOk, redOk, selfOk, allOutlined, geomOk = true, true, true, true, true
        local blueN, redN, selfN = 0, 0, 0
        local detail = {}
        for _, p in ipairs(players) do
            local base = BaseSheetPath(p)
            local isSelf = (p.id == me.id)
            local want = isSelf and SpriteCache.SelfSheetPath(base) or SpriteCache.TeamSheetPath(base, p.camp)
            local d = lastDraws[want]
            local has = d ~= nil and d.count >= 1
            local suffix = isSelf and "_Yellow.png" or (p.camp == Settings.Camp.Blue and "_Blue.png" or "_Red.png")
            local expectPath = base:gsub("%.png$", suffix)
            if not isSelf and (want ~= expectPath or not has) then
                if p.camp == Settings.Camp.Blue then blueOk = false else redOk = false end
                detail[#detail + 1] = string.format("id=%d camp=%d want=%s got=%s", p.id, p.camp, want, tostring(has))
            elseif isSelf then
                if want ~= expectPath or not has then selfOk = false end
                detail[#detail + 1] = string.format("self id=%d want=%s got=%s", p.id, want, tostring(has))
            end
            if isSelf then selfN = selfN + 1
            elseif p.camp == Settings.Camp.Blue then blueN = blueN + 1
            else redN = redN + 1 end
        end
        for path, d in pairs(lastDraws) do
            local outlined = path:find("_Blue%.png$") ~= nil or path:find("_Red%.png$") ~= nil
                or path:find("_Yellow%.png$") ~= nil
            if not outlined then allOutlined = false; detail[#detail + 1] = "unoutlined=" .. path end
            if d.rectW ~= cs.OutlinedFrameSize or (d.rectX % cs.OutlinedFrameSize) ~= 0
                or math.abs(d.worldW - cs.OutlinedWorldSize) > 1e-6 or math.abs(1.6 - cs.OutlinedWorldSize) > 1e-6 then
                geomOk = false
                detail[#detail + 1] = string.format("geom %s rectW=%s rectX=%s worldW=%s",
                    path, tostring(d.rectW), tostring(d.rectX), tostring(d.worldW))
            end
        end
        Check("blue_players_blue_outline", blueOk and blueN >= 1, string.format("blueN=%d %s", blueN, table.concat(detail, "; ")))
        Check("red_players_red_outline", redOk and redN >= 1, string.format("redN=%d", redN))
        Check("self_player_yellow_outline", selfOk and selfN == 1,
            string.format("selfN=%d %s", selfN, table.concat(detail, "; ")))
        Check("all_character_draws_outlined", allOutlined and next(lastDraws) ~= nil,
            string.format("paths=%d", (function() local n = 0 for _ in pairs(lastDraws) do n = n + 1 end return n end)()))
        Check("outlined_geometry_matches_original_pixel_size", geomOk,
            string.format("frame=%d world=%.4f", cs.OutlinedFrameSize, cs.OutlinedWorldSize))

        -- 描边图集就绪（#Skins 张经典/皮肤图集 × 蓝/红/金）
        local readyN, readyTotal, miss = 0, 0, {}
        for _, skin in ipairs(Settings.Skins) do
            for _, camp in ipairs({ Settings.Camp.Blue, Settings.Camp.Red }) do
                local pth = SpriteCache.TeamSheetPath(skin.path, camp)
                readyTotal = readyTotal + 1
                if SpriteCache.IsReady(pth) then readyN = readyN + 1 else miss[#miss + 1] = pth end
            end
            local selfPth = SpriteCache.SelfSheetPath(skin.path)
            readyTotal = readyTotal + 1
            if SpriteCache.IsReady(selfPth) then readyN = readyN + 1 else miss[#miss + 1] = selfPth end
        end
        Check("outlined_atlases_ready", readyN == readyTotal and readyTotal == #Settings.Skins * 3,
            string.format("ready=%d/%d miss=%s", readyN, readyTotal, table.concat(miss, ",")))

        -- 路径助手：经典/皮肤/本地金色/中立
        local h1 = SpriteCache.TeamSheetPath("image/character/Lazi.png", Settings.Camp.Blue)
        local h2 = SpriteCache.TeamSheetPath("image/character/Lazi.png", Settings.Camp.Red)
        local h3 = SpriteCache.TeamSheetPath("image/character/Lazi_Ice.png", Settings.Camp.Blue)
        local h4 = SpriteCache.TeamSheetPath("image/character/Leizi_Thunder.png", Settings.Camp.Red)
        local h5 = SpriteCache.TeamSheetPath("image/character/Qiezi.png", Settings.Camp.Middle)
        local h6 = SpriteCache.SelfSheetPath("image/character/Lazi.png")
        Check("team_path_helper", h1 == "image/character/Lazi_Blue.png" and h2 == "image/character/Lazi_Red.png"
            and h3 == "image/character/Lazi_Ice_Blue.png" and h4 == "image/character/Leizi_Thunder_Red.png"
            and h5 == "image/character/Qiezi.png" and h6 == "image/character/Lazi_Yellow.png",
            string.format("%s %s %s %s %s %s", h1, h2, h3, h4, h5, h6))

        -- 皮肤描边实绘：临时让本地玩家用冰霜垃圾桶皮肤（不改存档），核对绘制本地金色 Lazi_Ice_Yellow
        skinCharId = me.charId
        origEquip = Profile.GetEquippedSkinId
        Profile.GetEquippedSkinId = function(charId)
            if charId == skinCharId then return "lazi_ice" end
            return origEquip(charId)
        end
        phase, phaseTimer = "skin_observe", 0
        return
    end

    if phase == "skin_observe" then
        if phaseTimer < 0.05 then return end
        local wantSkin = "image/character/Lazi_Ice_Yellow.png"
        local d = lastDraws[wantSkin]
        Check("skin_uses_outlined_atlas", d ~= nil and d.count >= 1 and d.rectW == 36,
            string.format("want=%s count=%s rectW=%s", wantSkin, tostring(d and d.count), tostring(d and d.rectW)))
        RestoreSkin()

        -- 6 人全部摆在右侧平地（避开 ±4.4 跳台区域），镜头跟随本地玩家 x=9.6 全部可见
        -- 间距 1.6（角色世界宽 1.42，贴合会互相推挤导致脚底接触抖动）
        local gy = World.GroundTop()
        local blueSlots = { 6.4, 8.0 }
        local redSlots = { 11.2, 12.8, 14.4 }
        local meX = 9.6
        local bi, ri = 1, 1
        for _, p in ipairs(AllPlayers()) do
            p.body.linearVelocity = Vector2(0, 0)
            local x
            if p.id == me.id then
                x = meX
            elseif p.camp == Settings.Camp.Blue then
                x = blueSlots[bi] or 8.4
                bi = bi + 1
            else
                x = redSlots[ri] or 10.8
                ri = ri + 1
            end
            p.node:SetPosition2D(x, gy + 1.2)
            p.facing = (x < meX) and 1 or -1
        end
        phase, phaseTimer = "pose", 0
        return
    end

    if phase == "pose" then
        -- 等角色落地站稳后保持约 0.3s 再出结果（截图帧在更后，保持站立即可）
        if phaseTimer > 0.9 and not resultPrinted then
            local grounded = 0
            for _, p in ipairs(AllPlayers()) do
                if p.isGrounded then grounded = grounded + 1 end
            end
            if grounded < 6 and phaseTimer < 3.0 then return end
            Check("all_six_grounded_for_shot", grounded == 6, string.format("grounded=%d/6", grounded))
            PrintResult()
        end
    end
end

P("entry loaded")
