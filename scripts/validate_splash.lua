-- ============================================================================
-- validate_splash.lua — 启动页「白坠工作室」+ 改名「圣诞帽大作战」+ 左上角头像点击切换 验证
-- 1) 初始进入：启动页全屏显示（LOGO 来自 White Jade 的 image/ui/splash_logo.png），
--    短暂停留后自动关闭；再次显示后停留在启动页供截图核对；
-- 2) 游戏名改为「圣诞帽大作战」、商店标题「角色商店」；
-- 3) 左上角头像：不再有木质头像框遮挡（hasWoodFrame=false），可命中点击（真实的 UI 命中测试），
--    点击后循环切换到下一个已拥有皮肤头像并同步当前角色/角色名。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Text = require("config.Text")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")
local UI = require("urhox-libs/UI")

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "init"
local phaseTimer = 0
local avatar0, avatar1, avatar2 = nil, nil, nil

local function P(fmt, ...)
    print("[SPLASH] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Snapshot()
    return Menu.GetHomeAvatarState()
end

local function ClickAvatar()
    local st = Snapshot()
    if st.rect == nil then return false, "no-rect" end
    local cx, cy = st.rect.x + st.rect.w * 0.5, st.rect.y + st.rect.h * 0.5
    local w = UI.FindWidgetAt(cx, cy)
    if w == nil then return false, "no-widget" end
    if w.props == nil or type(w.props.onClick) ~= "function" then
        return false, "widget-no-onClick:" .. tostring(w.props and w.props.id or w._className)
    end
    w:OnClick(nil)
    return true, tostring(w.props.id or w._className)
end

Standalone.onTick = function(dt)
    t = t + dt
    phaseTimer = phaseTimer + dt

    if phase == "init" then
        if phaseTimer < 0.05 then return end
        local sp = Menu.GetSplashState()
        Check("splash_initial_visible", sp.visible == true and sp.logoPath == "image/ui/splash_logo.png"
            and sp.duration >= 0.5 and sp.elapsed < 0.5,
            string.format("visible=%s logo=%s dur=%s elapsed=%.2f", tostring(sp.visible),
                tostring(sp.logoPath), tostring(sp.duration), sp.elapsed))
        Check("title_renamed", Text.gameTitle == "圣诞帽大作战" and Text.shopTitle == "角色商店"
            and string.find(Text.exitConfirmHint, "圣诞帽大作战", 1, true) ~= nil,
            string.format("game=%s shop=%s", tostring(Text.gameTitle), tostring(Text.shopTitle)))

        -- 等待启动页自动关闭（也可点击关闭）
        phase = "wait_autohide"
        phaseTimer = 0
        return
    end

    if phase == "wait_autohide" then
        if phaseTimer >= 1.6 then
            local sp = Menu.GetSplashState()
            Check("splash_autohide", sp.visible == false and sp.elapsed >= sp.duration - 0.01,
                string.format("visible=%s elapsed=%.2f dur=%.2f", tostring(sp.visible), sp.elapsed, sp.duration))

            -- 首次进入会弹新手说明：先关掉，避免盖住主界面头像（也验证启动页在弹窗之上/之下都不影响）
            if Menu.IsHelpVisible() then Menu.HideHelp() end

            -- 头像区：无木框遮挡 + 可点击命中
            avatar0 = Snapshot()
            Check("avatar_clean_box", avatar0.hasWoodFrame == false and avatar0.portraitPointersNone == true
                and avatar0.portraitImage == "image/ui/skin_" .. avatar0.skinId .. ".png",
                string.format("frame=%s img=%s", tostring(avatar0.hasWoodFrame), tostring(avatar0.portraitImage)))
            Check("avatar_clickable", avatar0.clickable == true and avatar0.rect ~= nil
                and avatar0.rect.w >= 40 and avatar0.rect.h >= 40,
                string.format("clickable=%s rect=%s", tostring(avatar0.clickable),
                    avatar0.rect and string.format("%.0f,%.0f %.0fx%.0f", avatar0.rect.x, avatar0.rect.y,
                        avatar0.rect.w, avatar0.rect.h) or "nil"))

            -- 真实命中测试 + 点击：循环切到下一个已拥有皮肤头像
            local ok, info = ClickAvatar()
            avatar1 = Snapshot()
            Check("avatar_click_switches", ok == true
                and (avatar1.selected ~= avatar0.selected or avatar1.skinId ~= avatar0.skinId)
                and avatar1.portraitImage ~= avatar0.portraitImage
                and avatar1.portraitImage == "image/ui/skin_" .. avatar1.skinId .. ".png",
                string.format("ok=%s hit=%s %s/%s -> %s/%s", tostring(ok), tostring(info),
                    avatar0.selected, avatar0.skinId, avatar1.selected, avatar1.skinId))
            -- 再点一次：继续轮换并保持在已拥有皮肤列表内（10 个角色经典款循环）
            -- 先回到第一个角色（买一个付费皮肤让同一角色有 2 个头像可切）
            Profile.EquipSkin("lazi_classic")
            Menu.RefreshSelection()
            local ownOk = ClickAvatar()
            avatar2 = Snapshot()
            Check("avatar_cycle_consistent", ownOk == true and avatar2.portraitImage ~= avatar1.portraitImage
                and avatar2.portraitImage == "image/ui/skin_" .. avatar2.skinId .. ".png",
                string.format("ok=%s now=%s/%s", tostring(ownOk), avatar2.selected, avatar2.skinId))

            -- 再次显示启动页，停留供截图核对
            Menu.ShowSplash()
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "pin_splash"
            phaseTimer = 0
        end
        return
    end

    if phase == "pin_splash" then
        -- 截图前保持启动页可见（自动关闭逻辑已在上面验证过）
        if not Menu.IsSplashVisible() then Menu.ShowSplash() end
        return
    end
end

P("entry loaded")
