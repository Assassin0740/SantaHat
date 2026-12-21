-- ============================================================================
-- validate_splash.lua — 启动页「白坠工作室」动效 + 改名「圣诞帽大作战」+ 左上角头像点击切换 验证
-- 1) 初始进入：启动页全屏显示（LOGO 来自 White Jade 的 image/ui/splash_logo.png），
--    入场动画（底板淡入 + LOGO 淡入/上浮/缩放回弹）→ 停留呼吸 → 退场动画（上移放大淡出）→ 自动关闭；
-- 2) 点击启动页可跳过入场直接进入退场动画，退场结束才隐藏；
-- 3) 游戏名改为「圣诞帽大作战」、商店标题「角色商店」；
-- 4) 左上角头像：不再有木质头像框遮挡（hasWoodFrame=false），可命中点击（真实的 UI 命中测试），
--    点击后循环切换到下一个已拥有皮肤头像并同步当前角色/角色名。
-- ============================================================================

local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local Text = require("config.Text")
local Profile = require("core.Profile")
local Viewport = require("core.Viewport")
local Menu = require("ui.Menu")
local UI = require("urhox-libs/UI")

Standalone.Start()

local pass, fail = 0, 0
local t = 0
local phase = "init"
local phaseTimer = 0
local avatar0, avatar1, avatar2 = nil, nil, nil
local obs = {
    enterFrames = 0, enterEarly = false, enterStarted = false,
    holdFrames = 0, holdPulse = false, holdSteady = false,
    outFrames = 0, outDrop = false, outLift = false, outFade = false, outGrow = false,
}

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

--- 采样一帧启动页状态，累积动画过程证据
local function SampleSplash(sp)
    if sp.phase == "in" then
        obs.enterFrames = obs.enterFrames + 1
        if sp.panelVisible and sp.logoOpacity < 0.999 then
            obs.enterEarly = true
            if sp.logoTranslateY > 0.5 and sp.logoScale < 0.995 then obs.enterStarted = true end
        end
    elseif sp.phase == "hold" then
        obs.holdFrames = obs.holdFrames + 1
        if sp.logoOpacity >= 0.999 and sp.panelOpacity >= 0.999 and math.abs(sp.logoTranslateY) <= 3.0 then
            obs.holdSteady = true
            if sp.logoScale > 1.002 and sp.logoScale <= 1.04 then obs.holdPulse = true end
        end
    elseif sp.phase == "out" then
        obs.outFrames = obs.outFrames + 1
        if sp.panelOpacity < 0.995 then obs.outDrop = true end
        if sp.logoTranslateY < -1.0 then obs.outLift = true end
        if sp.logoOpacity < 0.995 then obs.outFade = true end
        if sp.logoScale > 1.005 then obs.outGrow = true end
    end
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
        Check("splash_enter_anim", sp.phase == "in" and sp.panelVisible == true and sp.logoOpacity < 1
            and sp.logoOpacity >= 0 and sp.logoTranslateY > 0 and sp.logoScale < 1.02,
            string.format("phase=%s panel=%s logoA=%.2f ty=%.1f scale=%.3f", tostring(sp.phase),
                tostring(sp.panelVisible), sp.logoOpacity or -1, sp.logoTranslateY or 0, sp.logoScale or 0))
        Check("title_renamed", Text.gameTitle == "圣诞帽大作战" and Text.shopTitle == "角色商店"
            and string.find(Text.exitConfirmHint, "圣诞帽大作战", 1, true) ~= nil,
            string.format("game=%s shop=%s", tostring(Text.gameTitle), tostring(Text.shopTitle)))

        -- 逐帧观察入场 → 停留 → 退场 → 自动关闭
        phase = "wait_autohide"
        phaseTimer = 0
        return
    end

    if phase == "wait_autohide" then
        local sp = Menu.GetSplashState()
        if sp.visible then SampleSplash(sp) end
        if phaseTimer >= 1.85 then
            Check("splash_hold_anim", obs.holdFrames > 0 and obs.holdSteady and obs.holdPulse,
                string.format("frames=%d steady=%s pulse=%s", obs.holdFrames,
                    tostring(obs.holdSteady), tostring(obs.holdPulse)))
            Check("splash_exit_anim", obs.outFrames > 0 and obs.outDrop and obs.outLift
                and obs.outFade and obs.outGrow,
                string.format("frames=%d drop=%s lift=%s fade=%s grow=%s", obs.outFrames,
                    tostring(obs.outDrop), tostring(obs.outLift), tostring(obs.outFade), tostring(obs.outGrow)))
            Check("splash_autohide", sp.visible == false and sp.panelVisible == false
                and sp.elapsed >= sp.duration - 0.01,
                string.format("visible=%s panel=%s elapsed=%.2f dur=%.2f", tostring(sp.visible),
                    tostring(sp.panelVisible), sp.elapsed, sp.duration))

            -- 点击跳过：重新显示后在入场/停留阶段点击启动页 → 应进入退场动画而不是瞬间消失
            Menu.ShowSplash()
            phase = "wait_skip_click"
            phaseTimer = 0
            return
        end
        return
    end

    if phase == "wait_skip_click" then
        if phaseTimer < 0.25 then return end
        local sp0 = Menu.GetSplashState()
        Check("splash_enter_replay", sp0.visible == true and sp0.panelVisible == true
            and (sp0.phase == "in" or sp0.phase == "hold") and sp0.logoOpacity > 0.3,
            string.format("phase=%s logoA=%.2f scale=%.3f", tostring(sp0.phase),
                sp0.logoOpacity or -1, sp0.logoScale or 0))
        -- 真实 UI 命中：启动页中央命中 splashPanel（LOGO 不拦截）并触发 onClick
        local vw, vh = Viewport.Refresh()
        local cx, cy = vw * 0.5, vh * 0.5
        local w = UI.FindWidgetAt(cx, cy)
        local hitId = w and w.props and w.props.id or (w and w._className) or "nil"
        local clicked = false
        if w ~= nil and w.props ~= nil and type(w.props.onClick) == "function" then
            w:OnClick(nil)
            clicked = true
        end
        local sp1 = Menu.GetSplashState()
        Check("splash_click_skip_out", clicked and sp1.phase == "out" and sp1.visible == true
            and sp1.panelVisible == true,
            string.format("hit=%s clicked=%s phase=%s visible=%s", tostring(hitId), tostring(clicked),
                tostring(sp1.phase), tostring(sp1.visible)))
        phase = "wait_skip_finish"
        phaseTimer = 0
        return
    end

    if phase == "wait_skip_finish" then
        if phaseTimer < 0.65 then return end
        local sp = Menu.GetSplashState()
        Check("splash_click_skip_finish", sp.visible == false and sp.panelVisible == false
            and sp.phase == "done",
            string.format("visible=%s panel=%s phase=%s elapsed=%.2f", tostring(sp.visible),
                tostring(sp.panelVisible), tostring(sp.phase), sp.elapsed))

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

        -- 再次显示启动页并定格在停留段（轻呼吸中段）供截图核对
        Menu.ShowSplash()
        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "pin_splash"
        phaseTimer = 0
        return
    end

    if phase == "pin_splash" then
        -- 定格在停留段中段（0.72s），避免截图抓到入场/退场过渡帧
        if Menu.IsSplashVisible() then
            Menu._ui.splashPhase = "hold"
            Menu._ui.splashT = 0.72
        else
            Menu.ShowSplash()
        end
        return
    end
end

P("entry loaded")
