-- ============================================================================
-- validate_resilience.lua — 资源缺失/创建失败注入验证（无引擎错误日志）
-- 在 Lua 边界替换资源回调 / 图像与字体创建函数来模拟失败：
--   缺失贴图回调 nil、nvgCreateImage 失败、字体加载失败、未知音效，注入后恢复。
-- 注入均为进程内临时替换，结束后恢复，正常渲染不受影响且报告无引擎错误。
-- ============================================================================

local Standalone = require("network.Standalone")
local SpriteCache = require("core.SpriteCache")
local Sfx = require("core.Sfx")
local Telemetry = require("core.Telemetry")
local Util = require("core.Util")
local Profile = require("core.Profile")
local Menu = require("ui.Menu")

Standalone.Start()

local sim = Standalone.GetSim()
local nvg = Standalone.GetNvg()
local pass, fail = 0, 0
local t = 0
local phase = "phase1"
local pt = 0

local function P(fmt, ...)
    print("[RESIL] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function HasResourceError(kind, pathOrName)
    for _, e in ipairs(Telemetry.History()) do
        if e.event == "resource_error" and e.fields.kind == kind then
            if pathOrName == nil or e.fields.path == pathOrName or e.fields.name == pathOrName then
                return true
            end
        end
    end
    return false
end

local MISSING_TEX = "image/__mock_missing__.png"
local CREATE_FAIL_TEX = "image/__mock_create_fail__.png"

local function TestMissingTexture()
    local origCache = cache
    local injectOk = pcall(function()
        _G.cache = {
            GetResourceAsync = function(_, _type, _path, cb) cb(nil) end,
        }
    end)
    local ok = pcall(function() SpriteCache.Load(MISSING_TEX) end)
    pcall(function() _G.cache = origCache end)
    local drawOk = pcall(function()
        SpriteCache.Draw(MISSING_TEX, 120, 120, 1)
        SpriteCache.DrawRect(MISSING_TEX, { x = 0, y = 0, w = 8, h = 8 }, 120, 120, 1, 1, 1)
    end)
    local sw, sh = SpriteCache.Size(MISSING_TEX)
    Check("missing_texture_no_crash",
        injectOk and ok and drawOk and SpriteCache.IsReady(MISSING_TEX) == false
            and sw == 0 and sh == 0 and HasResourceError("texture", MISSING_TEX),
        string.format("inject=%s load=%s draw=%s ready=%s size=%dx%d event=%s",
            tostring(injectOk), tostring(ok), tostring(drawOk),
            tostring(SpriteCache.IsReady(MISSING_TEX)), sw, sh,
            tostring(HasResourceError("texture", MISSING_TEX))))
end

local function TestTextureCreateFail()
    local origCache, origCreate = cache, nvgCreateImage
    local injectOk = pcall(function()
        _G.cache = {
            GetResourceAsync = function(_, _type, _path, cb) cb({}) end,
        }
        _G.nvgCreateImage = function() return -1 end
    end)
    local ok = pcall(function() SpriteCache.Load(CREATE_FAIL_TEX) end)
    pcall(function()
        _G.cache = origCache
        _G.nvgCreateImage = origCreate
    end)
    local drawOk = pcall(function() SpriteCache.Draw(CREATE_FAIL_TEX, 160, 160, 1) end)
    Check("texture_create_fail_fallback",
        injectOk and ok and drawOk and SpriteCache.IsReady(CREATE_FAIL_TEX) == false
            and HasResourceError("texture", CREATE_FAIL_TEX),
        string.format("inject=%s load=%s draw=%s ready=%s event=%s",
            tostring(injectOk), tostring(ok), tostring(drawOk),
            tostring(SpriteCache.IsReady(CREATE_FAIL_TEX)),
            tostring(HasResourceError("texture", CREATE_FAIL_TEX))))
end

local function TestFontFail()
    local origFont = nvgCreateFont
    local injectOk = pcall(function()
        _G.nvgCreateFont = function() return -1 end
    end)
    local okCall, okLoad = pcall(function()
        return Util.CreateFont(nvg, "sans", "Fonts/__mock_missing_font__.ttf")
    end)
    pcall(function() _G.nvgCreateFont = origFont end)
    Check("missing_font_no_crash",
        injectOk and okCall and okLoad == false
            and HasResourceError("font", "Fonts/__mock_missing_font__.ttf"),
        string.format("inject=%s call=%s loaded=%s event=%s",
            tostring(injectOk), tostring(okCall), tostring(okLoad),
            tostring(HasResourceError("font", "Fonts/__mock_missing_font__.ttf"))))

    -- 字体接口抛错同样被 pcall 兜底
    local injectThrow = pcall(function()
        _G.nvgCreateFont = function() error("mock font explode") end
    end)
    local okThrow, loadedThrow = pcall(function()
        return Util.CreateFont(nvg, "sans", "Fonts/__mock_throw_font__.ttf")
    end)
    pcall(function() _G.nvgCreateFont = origFont end)
    Check("font_throw_guard", injectThrow and okThrow and loadedThrow == false,
        string.format("inject=%s call=%s loaded=%s", tostring(injectThrow), tostring(okThrow),
            tostring(loadedThrow)))
end

Standalone.onTick = function(dt)
    t = t + dt
    pt = pt + dt

    if phase == "phase1" then
        if t > 0.35 then
            TestMissingTexture()
            TestTextureCreateFail()
            TestFontFail()

            -- 未知音效：内部 pcall 兜底并记录资源错误
            local okSfx = pcall(function() Sfx.Play("__mock_missing_sound__") end)
            Check("missing_sound_no_crash",
                okSfx and HasResourceError("sound", "__mock_missing_sound__"),
                "pcall ok=" .. tostring(okSfx) .. " event="
                    .. tostring(HasResourceError("sound", "__mock_missing_sound__")))

            -- 音量边界钳制
            Sfx.SetVolume(-5)
            local v0 = Sfx.GetVolume()
            Sfx.SetVolume(2)
            local v1 = Sfx.GetVolume()
            Sfx.SetVolume(0.7)
            Sfx.SetMuted(false)
            Check("sfx_volume_clamp", v0 == 0 and v1 == 1, string.format("neg->%.2f big->%.2f", v0, v1))

            phase = "phase2"
            pt = 0
        end
        return
    end

    if phase == "phase2" then
        if pt > 0.5 then
            Check("resource_errors_logged", HasResourceError("texture", MISSING_TEX)
                and HasResourceError("texture", CREATE_FAIL_TEX)
                and HasResourceError("font", "Fonts/__mock_missing_font__.ttf")
                and HasResourceError("sound", "__mock_missing_sound__"),
                "telemetry history has texture/font/sound resource_error")

            local okPlay = pcall(function()
                Profile.SetTutorialSeen(true)
                Menu.HideHelp()
                Standalone.StartMatch("lazi")
            end)
            Check("start_match_after_inject", okPlay, "StartMatch ok=" .. tostring(okPlay))
            phase = "phase3"
            pt = 0
        end
        return
    end

    if phase == "phase3" then
        if sim.state == sim.STATE.Playing then
            phase = "recover"
            pt = 0
        end
        return
    end

    if phase == "recover" then
        if pt > 0.6 then
            Check("sprite_normal_ready", SpriteCache.IsReady("image/game/Hat.png") == true,
                "Hat ready=" .. tostring(SpriteCache.IsReady("image/game/Hat.png")))
            Check("backdrop_normal_ready", SpriteCache.IsReady("image/game/BackdropWinter.png") == true,
                "Backdrop ready=" .. tostring(SpriteCache.IsReady("image/game/BackdropWinter.png")))
            Check("game_still_playing", sim.state == sim.STATE.Playing,
                "state=" .. tostring(sim.state))
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
