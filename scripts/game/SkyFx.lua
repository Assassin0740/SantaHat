-- ============================================================================
-- SkyFx.lua — 夜空动态极光（夹在天空层与远山之间，山体挡住极光下缘）
-- 纯表现层：不读 View / Settings 全局，所需参数全部由 env 传入。
-- 贴图未就绪时逐条跳过，不报错、不黑屏。
-- ============================================================================

local SpriteCache = require("core.SpriteCache")

local SkyFx = {}

-- 每条极光帘幕的静态配置：
--   path    贴图路径（相对 assets/）
--   baseY   基准屏幕高度（屏高比例，0 = 屏幕顶，1 = 屏幕底）
--   height  带高（世界单位），横向按贴图原始比例换算
--   speed   横向流速（世界单位/秒，正值向右）
--   breath  明暗呼吸频率（赫兹）；呼吸周期 = 1 / breath（秒）
--   sway    上下摆动幅度（世界单位）
--   phase   呼吸 / 摆动初相位（弧度）
--   alpha   基础不透明度 0..1
--
-- 运动参数（本轮与新帘幕贴图配套）：
--   violet  后层薄紫帘幕：流得最快最淡，呼吸周期约 7.1s，摆动最小
--   green   主层翠绿帘幕：流速中等，呼吸周期约 10s，射线最清晰
--   teal    前层青蓝宽帘：流得最慢最宽，呼吸周期约 12.5s，摆动最大
local BANDS = {
    { path = "image/bg/aurora_violet.png", baseY = 0.28, height = 0.80, speed = 0.10, breath = 0.14, sway = 0.07, phase = 0.4, alpha = 0.62 },
    { path = "image/bg/aurora_green.png",  baseY = 0.40, height = 1.10, speed = 0.07, breath = 0.10, sway = 0.09, phase = 2.1, alpha = 0.80 },
    { path = "image/bg/aurora_teal.png",   baseY = 0.50, height = 1.25, speed = 0.05, breath = 0.08, sway = 0.11, phase = 4.0, alpha = 0.70 },
}

--- 绘制动态极光。
---@param ctx NVGContextWrapper 渲染上下文；为 nil 时直接 return
---@param env table 字段：
---   screenW  number 视口宽（像素）
---   screenH  number 视口高（像素）
---   ppu      number 每世界单位像素数
---   cameraX  number 相机世界 X（保留给后续视差锚定）
---   time     number 累计时间（秒），驱动横向流动 / 呼吸 / 摆动
---   toScreenX fun(worldX) 世界 X → 屏幕 X
---   toScreenY fun(worldY) 世界 Y → 屏幕 Y
function SkyFx.DrawAurora(ctx, env)
    if ctx == nil or env == nil then return end

    local screenW = tonumber(env.screenW) or 0
    local screenH = tonumber(env.screenH) or 0
    local ppu = tonumber(env.ppu) or 1
    local time = tonumber(env.time) or 0
    if screenW <= 0 or screenH <= 0 or ppu <= 0 then return end

    for i = 1, #BANDS do
        local band = BANDS[i]
        local path = band.path

        -- 贴图没加载好：触发按需加载并跳过这条带子（不报错、不黑屏）
        if not SpriteCache.IsReady(path) then
            SpriteCache.Get(path)
        else
            local nw, nh = SpriteCache.Size(path)
            if nw > 0 and nh > 0 then
                local targetH = band.height * ppu
                local scale = targetH / nh
                local tileW = nw * scale

                -- 横向流动：偏移随时间推进，按瓦片宽取模，不同带子速度不同
                local drift = (time * band.speed * ppu) % tileW
                -- 上下轻微波动（与呼吸同相位）
                local wave = math.sin(time * band.breath * math.pi * 2 + band.phase)
                local yc = screenH * band.baseY + wave * band.sway * ppu
                -- 明暗呼吸：alpha 在 0.72 * alpha .. alpha 之间起伏
                local alpha = band.alpha * (0.72 + 0.28 * wave)
                if alpha < 0 then alpha = 0 end

                -- 铺满视口的横向瓦片，两侧各留一片余量避免露边
                local x0 = -drift
                local n0 = math.floor((-tileW - x0) / tileW)
                local n1 = math.floor((screenW + tileW - x0) / tileW)
                for n = n0, n1 do
                    local cx = x0 + (n + 0.5) * tileW
                    SpriteCache.Draw(path, cx, yc, ppu, { scale = scale, alpha = alpha })
                end
            end
        end
    end
end

return SkyFx
