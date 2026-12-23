-- ============================================================================
-- lobby_runtime.lua — 圣诞帽大作战平台原生大厅（自建入口，模块依赖均为固定字面量）
-- 配置位置：.project/settings.json → @runtime.multiplayer.lobby_runtime
-- 职责：
--   1. 快速匹配：客户端匹配接口 → 平台分配公共游戏服 → main.lua（Menu 主界面）
--   2. 好友房：客户端建房 / 加房 / 列表接口 → 平台房间（跨进程有效）
--      房主开局 → 平台为该房分配专属游戏服 → 全员自动进入服内好友准备房
--      模式切换与 AI 人数在服内准备面板里由房主设置（Server.lua 权威执行）。
-- 隐私与约束：成员只显示房主/你/席位尾号，不请求用户昵称，不向外导出大厅客户端，
--   所有平台动作只通过入口参数传入的客户端对象发起；系统弹窗交回引擎默认弹窗处理。
-- ============================================================================

local UI = require("urhox-libs/UI")

-- 与游戏脚本跨运行实例传递进入来源：大厅只写，游戏端读取后立刻复位为 "none"
local FLAG_FILE = "snowhat_launch_flag.txt"
local function WriteLaunchFlag(kind)
    if kind ~= "none" and kind ~= "public" and kind ~= "friend_server" then kind = "none" end
    pcall(function()
        local f = File(FLAG_FILE, FILE_WRITE)
        if f == nil or not f:IsOpen() then return end
        f:WriteString(kind)
        f:Close()
    end)
end

-- 像素皮肤 props（参数与 config/UiSkin.lua 的 SmoothButton / CardPanel 保持一致，本文件不额外加载业务模块）
local PX = "image/ui/px/"
local BTN_SLICE = { 16, 16, 16, 16 }
local BTN_SHADOW = { { x = 3, y = 3, blur = 0, spread = 0, color = { 8, 12, 34, 190 } } }
local BTN_TONE_TEXT = {
    red = { 255, 250, 250, 255 },
    blue = { 255, 255, 255, 255 },
    green = { 255, 255, 255, 255 },
    gold = { 86, 38, 0, 255 },
}
local function SmoothButtonProps(tone, props)
    props = props or {}
    local key = tone or "blue"
    local tkey = BTN_TONE_TEXT[key] and key or "blue"
    props.backgroundColor = nil
    props.hoverBackgroundColor = nil
    props.pressedBackgroundColor = nil
    props.backgroundGradient = nil
    props.hoverBackgroundGradient = nil
    props.pressedBackgroundGradient = nil
    props.backgroundImage = PX .. "btn_" .. tkey .. "_normal.png"
    props.hoverBackgroundImage = PX .. "btn_" .. tkey .. "_hover.png"
    props.pressedBackgroundImage = PX .. "btn_" .. tkey .. "_pressed.png"
    props.disabledBackgroundImage = PX .. "btn_" .. tkey .. "_disabled.png"
    props.backgroundFit = "sliced"
    props.backgroundSlice = BTN_SLICE
    props.borderWidth = 0
    props.borderColor = nil
    props.borderRadius = 0
    props.boxShadow = BTN_SHADOW
    props.pressedBoxShadow = false
    props.textColor = props.textColor or BTN_TONE_TEXT[tkey]
    props.fontWeight = props.fontWeight or "bold"
    if props.height == nil then props.height = 48 end
    if props.width == nil and props.minWidth == nil then props.minWidth = 120 end
    if props.paddingHorizontal == nil then props.paddingHorizontal = 12 end
    return props
end

local function CardPanelProps(props)
    props = props or {}
    props.backgroundColor = nil
    props.backgroundGradient = nil
    props.backgroundImage = PX .. "card_light.png"
    props.backgroundFit = "sliced"
    props.backgroundSlice = { 36, 36, 36, 36 }
    props.borderRadius = 0
    props.borderWidth = 0
    props.borderColor = nil
    props.boxShadow = { { x = 4, y = 4, blur = 0, spread = 0, color = { 8, 14, 40, 190 } } }
    return props
end

local DARK = { 18, 38, 92, 255 }
local TEXT = { 40, 68, 132, 255 }
local LIGHT = { 240, 248, 255, 255 }
local GOLD = { 255, 217, 77, 255 }

local MODE_ORDER = { "team", "duel", "brawl" }
local MODE_TEXT = {
    team = "3v3 团队",
    duel = "单挑 1v1",
    brawl = "乱斗 3v3",
}

return function(ctx)
    local client = ctx.client
    local root = ctx.root

    local input = GetInput and GetInput()
    if input then input.mouseVisible = true end

    local state = {
        screen = "main",          -- main | friend | room | connecting
        createMode = "team",
        joinInput = "",
        room = nil,               -- { id, maxPlayers, players, masterId, isCreator }
        roomList = nil,           -- LobbyRoomInfo[]
        joinBusy = false,
        match = { progress = 0, statusText = "正在连接…" },
        toast = nil,              -- { msg, ttl }
    }

    local myId = 0
    pcall(function() myId = client:GetMyUserId() or 0 end)

    -- 更新标记：进房期间写 friend_server（非房主被 StartGame 自动连服时也要用），
    -- 离开房间 / 被踢 / 回主页时写回 none。stop 里不清它（切游戏脚本时会调 stop，不能抹掉标记）。
    local function MarkFriendServer()
        WriteLaunchFlag("friend_server")
    end
    local function MarkNormal()
        WriteLaunchFlag("none")
    end

    local L = {}
    local stopped = false
    local updateSubs = {}
    local toastDirty = false

    local function toast(msg)
        state.toast = { msg = tostring(msg or "操作失败"), ttl = 3.0 }
        toastDirty = true
        L.render()
    end

    local function roomMaxPlayers()
        local r = state.room
        if r and r.maxPlayers and r.maxPlayers > 0 then return r.maxPlayers end
        local ok, v = pcall(function() return client:GetMaxPlayers() end)
        if ok and type(v) == "number" and v > 0 then return v end
        return 6
    end

    local function isHost()
        local r = state.room
        if not r then return false end
        if r.masterId and r.masterId ~= 0 then return r.masterId == myId end
        -- 首帧 onPlayersChanged 未到前：建房者当房主占位（仅 UI 占位，平台仍以 masterId 为准）
        return r.isCreator == true
    end

    -- ------------------------------------------------------------------
    -- 平台动作
    -- ------------------------------------------------------------------
    local function doStartMatch()
        WriteLaunchFlag("public")
        client:StartMatch {
            onStarted = function()
                state.match.statusText = "匹配已受理，正在寻找对手…"
                L.render()
            end,
            onMatchFound = function()
                state.match.statusText = "匹配成功，正在连接游戏服…"
                L.render()
            end,
            onProgress = function(p, s)
                state.match.progress = math.max(state.match.progress or 0, tonumber(p) or 0)
                if s and s ~= "" then state.match.statusText = s end
                L.render()
            end,
            onError = function(code, message)
                MarkNormal()
                state.screen = "main"
                toast("匹配失败 (" .. tostring(message or code) .. ")")
            end,
        }
    end

    function L.quickMatch()
        if state.screen == "connecting" then return end
        state.screen = "connecting"
        state.match = { progress = 0, statusText = "正在匹配公共 3v3…" }
        L.render()
        -- 从好友专属服返回大厅后，平台侧可能仍缓存在原好友房间；先离房再进公共匹配，避免「已在房间中」被拒
        local inRoom = false
        pcall(function() inRoom = client:IsInRoom() == true end)
        if inRoom and client.LeaveRoom then
            local launched = false
            local function go()
                if launched or stopped then return end
                launched = true
                doStartMatch()
            end
            client:LeaveRoom { onLeft = go, onError = go }
            return
        end
        doStartMatch()
    end

    function L.refreshList()
        client:GetRoomList {
            onSuccess = function(rooms)
                local list = {}
                for _, r in ipairs(rooms or {}) do
                    list[#list + 1] = r
                end
                state.roomList = list
                if state.screen == "friend" then L.render() end
            end,
            onError = function(code, message)
                toast("拉取房间列表失败 (" .. tostring(message or code) .. ")")
            end,
        }
    end

    local function onRoomPlayers(players, masterId)
        local r = state.room
        if r == nil then r = { id = nil, isCreator = false } end
        r.players = players or {}
        r.masterId = masterId or r.masterId
        state.room = r
        if state.screen == "room" then L.render() end
    end

    local function onRoomKicked()
        MarkNormal()
        state.room = nil
        state.joinBusy = false
        if state.screen == "room" or state.screen == "friend" then
            state.screen = "friend"
            toast("你已离开该房间（或房间已解散）")
            L.refreshList()
        else
            L.render()
        end
    end

    function L.createRoom()
        if state.screen == "connecting" then return end
        local mode = state.createMode
        local maxP = (mode == "duel") and 2 or 6
        MarkFriendServer()
        state.joinBusy = true
        state.room = { id = nil, maxPlayers = maxP, players = {}, masterId = myId, isCreator = true }
        client:CreateRoom {
            maxPlayers = maxP,
            onCreated = function(roomId)
                state.joinBusy = false
                if state.room == nil then
                    state.room = { maxPlayers = maxP, isCreator = true }
                end
                state.room.id = roomId
                MarkFriendServer()
                state.screen = "room"
                L.render()
            end,
            onPlayersChanged = onRoomPlayers,
            onKicked = onRoomKicked,
            onError = function(code, message)
                state.joinBusy = false
                MarkNormal()
                state.room = nil
                state.screen = "friend"
                toast("创建房间失败 (" .. tostring(message or code) .. ")")
            end,
        }
    end

    function L.joinRoom(roomId, maxPlayers)
        local idNum = tonumber(roomId)
        if idNum == nil or idNum <= 0 then
            toast("请输入有效的房间号")
            return
        end
        local rid = math.tointeger and math.tointeger(idNum) or math.floor(idNum)
        if state.joinBusy then return end
        state.joinBusy = true
        MarkFriendServer()
        state.room = { id = rid, maxPlayers = maxPlayers or 6, players = {}, masterId = nil, isCreator = false }
        client:JoinRoom {
            roomId = rid,
            onJoined = function()
                state.joinBusy = false
                MarkFriendServer()
                state.screen = "room"
                L.render()
            end,
            onPlayersChanged = onRoomPlayers,
            onKicked = onRoomKicked,
            onError = function(code, message)
                state.joinBusy = false
                MarkNormal()
                state.room = nil
                local tip = "加入房间失败 (" .. tostring(message or code) .. ")"
                if tonumber(code) == 3 then tip = "房间不存在或已结束，请核对房号" end
                state.screen = "friend"
                toast(tip)
            end,
        }
    end

    function L.joinByInput()
        local clean = string.gsub(state.joinInput or "", "%s", "")
        if not string.match(clean, "^%d+$") then
            toast("房间号应为纯数字")
            return
        end
        L.joinRoom(tonumber(clean), 6)
    end

    function L.leaveRoom(nextScreen)
        MarkNormal()
        local target = nextScreen or "friend"
        state.room = nil
        state.joinBusy = false
        state.screen = target
        client:LeaveRoom {
            onLeft = function() end,
            onError = function() end,
        }
        L.render()
        if target == "friend" then L.refreshList() end
    end

    function L.startGame()
        local r = state.room
        if r == nil or r.id == nil then
            toast("房间尚未就绪，请稍候")
            return
        end
        if not isHost() then
            toast("只有房主可以开始游戏")
            return
        end
        MarkFriendServer()
        state.screen = "connecting"
        state.match = { progress = 0, statusText = "正在进入好友房专属服务器…" }
        L.render()
        client:StartGame {
            onMatchFound = function()
                state.match.statusText = "房间已分配服务器，正在连接…"
                L.render()
            end,
            onProgress = function(p, s)
                state.match.progress = math.max(state.match.progress or 0, tonumber(p) or 0)
                if s and s ~= "" then state.match.statusText = s end
                L.render()
            end,
            onError = function(code, message)
                MarkFriendServer()
                state.screen = "room"
                toast("开局失败 (" .. tostring(message or code) .. ")")
            end,
        }
    end

    -- ------------------------------------------------------------------
    -- UI 组件小工具
    -- ------------------------------------------------------------------
    local function label(text, size, color, props)
        local p = {
            text = tostring(text or ""), fontSize = size or 16,
            fontColor = color or DARK, textAlign = "center",
            whiteSpace = "normal", lineHeight = 1.3,
        }
        for k, v in pairs(props or {}) do p[k] = v end
        return UI.Label(p)
    end

    local function btn(tone, props)
        return UI.Button(SmoothButtonProps(tone, props))
    end

    local function card(props)
        return UI.Panel(CardPanelProps(props))
    end

    local function clearRoot()
        local children = {}
        for _, ch in ipairs(root.children or {}) do children[#children + 1] = ch end
        for _, ch in ipairs(children) do
            if ch.Destroy then pcall(function() ch:Destroy() end) end
        end
    end

    local function baseScreen(children)
        local rootPanel = UI.Panel {
            width = "100%", height = "100%",
            backgroundColor = { 16, 30, 66, 255 },
            justifyContent = "center", alignItems = "center",
            padding = 24,
        }
        if rootPanel and children then
            for _, ch in ipairs(children) do rootPanel:AddChild(ch) end
        end
        return rootPanel
    end

    -- ------------------------------------------------------------------
    -- 各页面渲染
    -- ------------------------------------------------------------------
    local function renderMain()
        return baseScreen({
            card {
                width = "92%", maxWidth = 520, padding = 26, gap = 16, alignItems = "stretch",
                children = {
                    label("圣诞帽大作战", 34, DARK, { fontWeight = "bold" }),
                    label("像素雪球大乱斗 · 联机对战", 15, TEXT),
                    btn("green", {
                        id = "lobbyQuickMatchBtn", text = "快速匹配 (3v3)", fontSize = 20, height = 56,
                        onClick = function() L.quickMatch() end,
                    }),
                    btn("blue", {
                        id = "lobbyFriendHubBtn", text = "好友房（开房 / 输房号加入）", fontSize = 18, height = 54,
                        onClick = function()
                            state.screen = "friend"
                            MarkNormal()
                            L.render()
                            L.refreshList()
                        end,
                    }),
                    label("快速匹配进入公共对局大厅；好友房由房主开局，全房进同一专属服务器。",
                        13, TEXT, { lineHeight = 1.4 }),
                },
            },
        })
    end

    local function roomListWidget()
        local items = {}
        local list = state.roomList
        if list == nil then
            items[#items + 1] = label("正在获取房间列表…", 13, TEXT)
        elseif #list == 0 then
            items[#items + 1] = label("当前没有可加入的房间", 13, TEXT)
        else
            for _, r in ipairs(list) do
                local rid = r.id
                local st = tonumber(r.status) or 1
                local stText = (st == 1) and "等待中" or ((st == 3) and "游戏中" or "匹配中")
                local txt = string.format("#%s  %s  %d/%d", tostring(rid), stText,
                    tonumber(r.playerCount) or 0, tonumber(r.maxPlayers) or 6)
                if st == 1 then
                    items[#items + 1] = btn("blue", {
                        text = txt, fontSize = 14, height = 40,
                        onClick = function() L.joinRoom(rid, tonumber(r.maxPlayers) or 6) end,
                    })
                else
                    items[#items + 1] = label(txt, 13, TEXT, { height = 28 })
                end
            end
        end
        return UI.Panel {
            width = "100%", flexDirection = "column", gap = 6, alignItems = "stretch",
            children = items,
        }
    end

    local function renderFriendHub()
        local modeText = MODE_TEXT[state.createMode] or MODE_TEXT.team
        local children = {
            label("好友房", 28, DARK, { fontWeight = "bold" }),
            label("创建一个跨服房间，把平台房号告诉好友；或在下方输入好友的房号加入。",
                13, TEXT, { lineHeight = 1.4 }),
            btn("gold", {
                id = "frModeCycleBtn", text = "建房人数/模式：" .. modeText, fontSize = 16, height = 44,
                onClick = function()
                    local idx = 1
                    for i, m in ipairs(MODE_ORDER) do if m == state.createMode then idx = i break end end
                    state.createMode = MODE_ORDER[idx % #MODE_ORDER + 1]
                    L.render()
                end,
            }),
            btn("green", {
                id = "frCreateBtn", text = (state.joinBusy and "处理中…") or "创建房间",
                fontSize = 18, height = 50,
                onClick = function() L.createRoom() end,
            }),
            UI.Panel {
                width = "100%", flexDirection = "row", gap = 8, alignItems = "center",
                children = {
                    UI.TextField {
                        id = "frJoinField", flex = 1, minWidth = 0, height = 44, fontSize = 16,
                        value = state.joinInput or "", placeholder = "输入数字房号",
                        maxLength = 12, textColor = DARK,
                        backgroundColor = { 255, 255, 255, 240 }, borderRadius = 6,
                        borderWidth = 2, borderColor = { 90, 130, 205, 255 }, paddingHorizontal = 10,
                        onChange = function(_, v) state.joinInput = v or "" end,
                        onSubmit = function() L.joinByInput() end,
                    },
                    btn("blue", {
                        id = "frJoinBtn", text = "加入", fontSize = 16, height = 44, minWidth = 96,
                        onClick = function() L.joinByInput() end,
                    }),
                },
            },
            UI.Panel {
                width = "100%", flexDirection = "row", justifyContent = "space-between", alignItems = "center",
                children = {
                    label("可加入的房间", 15, DARK, { fontWeight = "bold" }),
                    btn("blue", {
                        id = "frRefreshListBtn", text = "刷新", fontSize = 13, height = 34, minWidth = 80,
                        onClick = function() L.refreshList() end,
                    }),
                },
            },
            roomListWidget(),
            btn("blue", {
                id = "frBackBtn", text = "返回主界面", fontSize = 15, height = 42, variant = "secondary",
                onClick = function()
                    state.screen = "main"
                    MarkNormal()
                    L.render()
                end,
            }),
        }
        return baseScreen({
            card { width = "92%", maxWidth = 540, padding = 22, gap = 12, alignItems = "stretch", children = children },
        })
    end

    local function renderRoom()
        local r = state.room or { id = "----" }
        local players = r.players or {}
        local maxP = roomMaxPlayers()
        local memberLabels = {}
        local ordered = {}
        for i, p in ipairs(players) do ordered[i] = p end
        table.sort(ordered, function(a, b) return (tonumber(a.userId) or 0) < (tonumber(b.userId) or 0) end)
        for i, p in ipairs(ordered) do
            local tags = {}
            if r.masterId and tonumber(p.userId) == tonumber(r.masterId) then tags[#tags + 1] = "房主" end
            if myId ~= 0 and tonumber(p.userId) == myId then tags[#tags + 1] = "你" end
            local tagStr = (#tags > 0) and ("（" .. table.concat(tags, " · ") .. "）") or ""
            memberLabels[#memberLabels + 1] = label(string.format("席位 %d  ·  玩家 #%s%s",
                i, string.sub(tostring(p.userId or i), -4), tagStr), 15, DARK, { textAlign = "left" })
        end
        if #memberLabels == 0 then
            memberLabels[#memberLabels + 1] = label("正在同步房间成员…", 14, TEXT)
        end

        local children = {
            label("好友房 · 等待大厅", 26, DARK, { fontWeight = "bold" }),
            UI.Panel {
                padding = 12, backgroundColor = { 226, 238, 255, 255 }, borderRadius = 6, alignItems = "center",
                children = {
                    label("房号：" .. tostring(r.id), 30, DARK, { fontWeight = "bold" }),
                },
            },
            label("把上面的平台房号发给好友：对方点「好友房」→ 输入房号加入；也可在「可加入的房间」里直接点你的房间进入。",
                13, TEXT, { lineHeight = 1.4 }),
            label(string.format("当前真人 %d / %d（房主开始后全房进入专属服，在准备界面选模式和 AI 数）",
                #players, maxP), 14, TEXT),
            card { padding = 14, gap = 6, alignItems = "stretch", backgroundColor = { 245, 249, 255, 255 }, children = memberLabels },
        }
        if isHost() then
            children[#children + 1] = btn("green", {
                id = "roomStartBtn", text = "开始游戏（全房进入）", fontSize = 19, height = 52,
                onClick = function() L.startGame() end,
            })
        else
            children[#children + 1] = label("等待房主开始游戏…", 16, TEXT, { fontWeight = "bold" })
        end
        children[#children + 1] = btn("red", {
            id = "roomLeaveBtn", text = "离开房间", fontSize = 15, height = 44,
            onClick = function() L.leaveRoom("friend") end,
        })
        return baseScreen({
            card { width = "92%", maxWidth = 540, padding = 22, gap = 12, alignItems = "stretch", children = children },
        })
    end

    local function renderConnecting()
        local pct = math.floor(math.min(1, math.max(0, state.match.progress or 0)) * 100)
        return baseScreen({
            card {
                width = "88%", maxWidth = 480, padding = 26, gap = 18, alignItems = "stretch",
                children = {
                    label("正在进入对局", 26, DARK, { fontWeight = "bold" }),
                    UI.Panel {
                        width = "100%", height = 22, backgroundColor = { 16, 34, 80, 255 }, padding = 3,
                        children = {
                            UI.Panel { width = math.max(2, pct) .. "%", height = 16, backgroundColor = GOLD },
                        },
                    },
                    label(state.match.statusText, 15, TEXT),
                },
            },
        })
    end

    local function renderToast()
        if not state.toast then return nil end
        return UI.Panel {
            position = "absolute", left = 0, right = 0, bottom = 40, alignItems = "center", pointerEvents = "none",
            children = {
                UI.Panel {
                    maxWidth = 560, padding = 12, backgroundColor = { 16, 28, 64, 235 }, borderRadius = 8,
                    children = { label(state.toast.msg, 15, LIGHT) },
                },
            },
        }
    end

    function L.render()
        if stopped or state.screen == "local_game" then return end
        clearRoot()
        local view
        if state.screen == "friend" then
            view = renderFriendHub()
        elseif state.screen == "room" then
            view = renderRoom()
        elseif state.screen == "connecting" then
            view = renderConnecting()
        else
            view = renderMain()
        end
        root:AddChild(view)
        local tv = renderToast()
        if tv then root:AddChild(tv) end
    end

    -- ------------------------------------------------------------------
    -- 全局错误与系统通知（不取昵称；回调与 opts.onError 可能重复，全局这里只做提示性去重兜底）
    -- ------------------------------------------------------------------
    client:OnError(function(errorType, errorCode)
        -- 具体 toast 已由对应动作的 opts.onError 展示；这里只兜 MATCH_STATUS_CHANGED 等被动错误
        if errorType == "MATCH_STATUS_CHANGED" then
            MarkNormal()
            if state.screen == "connecting" then
                state.screen = "main"
                toast("匹配未完成 (" .. tostring(errorCode) .. ")")
            end
        elseif errorType == "GAME_START" and state.screen == "connecting" then
            -- 好友房开局已被受理但后续开局通知失败：回到房内界面，仍在房内所以保留好友服标记
            state.screen = (state.room ~= nil and state.room.id ~= nil) and "room" or "friend"
            if state.screen == "room" then MarkFriendServer() else MarkNormal() end
            toast("开局通知失败 (" .. tostring(errorCode) .. ")，请重试")
        end
    end)

    updateSubs[#updateSubs + 1] = SubscribeToEvent("Update", function(_, data)
        if stopped then return end
        local dt = data["TimeStep"]:GetFloat()
        local dirty = false
        if state.toast then
            state.toast.ttl = (state.toast.ttl or 3) - dt
            if state.toast.ttl <= 0 then state.toast = nil; dirty = true end
        end
        if state.screen == "connecting" then
            local cur = state.match.progress or 0
            if cur < 0.92 then
                state.match.progress = math.min(0.92, cur + dt * 0.25)
                dirty = true
            end
        end
        if dirty then L.render() end
        toastDirty = false
    end)

    -- 若冷启动时客户端仍卡在旧房间状态，先确保标记干净
    MarkNormal()
    L.render()

    return {
        stop = function()
            stopped = true
            pcall(function() client:OnError(nil) end)
            for _, s in ipairs(updateSubs) do pcall(function() UnsubscribeFromEvent(s) end) end
            updateSubs = {}
        end,
        getState = function() return state end,
    }
end
