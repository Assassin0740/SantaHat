-- ============================================================================
-- validate_parallax.lua — 多层视差背景配置自动化验证
-- 断言覆盖：
--   1) 分层表存在且至少 4 层（天空/月亮、远山、中景树林、近景雪堆），另有 under
--      「底下地图」层
--   2) 由远到近视差系数严格递增（前面走得快、后面走得慢），under 层快于近景层；
--      所有系数落在 [0, 1)
--   3) 每层路径非空，SpriteCache.WorldSize / PixelSize 已登记，世界宽高 > 0
--   4) 旧回退链保留：BackdropPixel / BackdropWinter 路径仍在；跑若干 tick 背景绘制
--      不报错（贴图未就绪时跳过分层 / 回退渐变，不黑屏）
-- 运行：--entry validate_parallax.lua --network
-- ============================================================================
local Standalone = require("network.Standalone")
local Settings = require("config.Settings")
local SpriteCache = require("core.SpriteCache")

Standalone.Start()

local pass, fail = 0, 0
local function P(fmt, ...)
    print("[PARALLAX] " .. string.format(fmt, ...))
end
local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local P_ = Settings.Parallax
Check("parallax_table_exists", P_ ~= nil, "Settings.Parallax")
local layers = (P_ ~= nil) and P_.layers or {}
Check("layer_count_ge4", #layers >= 4, "layers=" .. tostring(#layers))
Check("under_layer_exists",
    P_ ~= nil and P_.under ~= nil and P_.under.path ~= nil,
    "under=" .. tostring(P_ and P_.under and P_.under.path))

local prev = -1
for i, layer in ipairs(layers) do
    local p = layer.parallax or 0
    Check("layer_" .. i .. "_parallax_in_range", p >= 0 and p < 1,
        string.format("p=%.2f", p))
    Check("layer_" .. i .. "_parallax_increasing", p > prev,
        string.format("p=%.2f prev=%.2f", p, prev))
    prev = p
end
if P_ and P_.under then
    local u = P_.under.parallax or 0
    Check("under_parallax_faster_than_near", u > prev,
        string.format("under=%.2f near=%.2f", u, prev))
end

local function check_layer(tag, layer)
    if layer == nil then
        Check(tag, false, "nil layer")
        return
    end
    Check(tag .. "_path", type(layer.path) == "string" and layer.path ~= "",
        tostring(layer.path))
    local ws = SpriteCache.WorldSize[layer.path]
    Check(tag .. "_worldsize", ws ~= nil and ws[1] > 0 and ws[2] > 0,
        ws and string.format("%.2fx%.2f", ws[1], ws[2]) or "missing")
    local ps = SpriteCache.PixelSize[layer.path]
    Check(tag .. "_pixelsize", ps ~= nil and ps[1] > 0 and ps[2] > 0,
        ps and string.format("%dx%d", ps[1], ps[2]) or "missing")
end
for i, layer in ipairs(layers) do
    check_layer("layer_" .. i, layer)
end
if P_ then
    check_layer("under", P_.under)
end

Check("fallback_pixel_path",
    Settings.Textures.BackdropPixel ~= nil and Settings.Textures.BackdropPixel ~= "",
    tostring(Settings.Textures.BackdropPixel))
Check("fallback_winter_path",
    Settings.Textures.BackdropWinter ~= nil and Settings.Textures.BackdropWinter ~= "",
    tostring(Settings.Textures.BackdropWinter))

local t = 0
local phase = "menu"
Standalone.onTick = function(dt)
    t = t + dt
    if phase == "menu" then
        if t > 0.5 then
            Standalone.StartMatch("qiezi")
            phase = "playing"
        end
        return
    end
    if phase == "playing" and t > 2.0 then
        P("RESULT pass=%d fail=%d", pass, fail)
        phase = "done"
    end
end

P("entry loaded")
