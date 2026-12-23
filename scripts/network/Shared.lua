-- ============================================================================
-- Shared.lua — 双端共用：事件名、变量名、注册函数、输入位定义
-- ============================================================================

local Settings = require("config.Settings")

local Shared = {}

-- 联机协议版本：客户端开局请求携带，服务器不一致时回 VersionMismatch
Shared.PROTOCOL = 3
Shared.VERSION = "2026.12.16.2"

-- 输入位（connection.controls.buttons）
Shared.CTRL = {
    JUMP   = 1,   -- 脉冲：跳跃
    CHARGE = 2,   -- 持续：蓄力
}

-- 远程事件名
Shared.EVENTS = {
    -- 客户端 -> 服务器
    CLIENT_READY   = "SnowHat_ClientReady",
    SELECT_CHAR    = "SnowHat_SelectChar",
    START_MATCH    = "SnowHat_StartMatch",
    CANCEL_MATCH   = "SnowHat_CancelMatch",
    REQUEST_RESTART = "SnowHat_RequestRestart",
    -- 客户端上报自身外观（段位 id / 头像框 id / 皮肤 id，仅用于显示，不参与结算）
    REPORT_APPEARANCE = "SnowHat_ReportAppearance",
    -- 好友房：建房 / 凭房号加入 / 离房 / 房主改模式与 AI 数 / 房主开局 / 拉取房间列表
    ROOM_CREATE  = "SnowHat_RoomCreate",
    ROOM_JOIN    = "SnowHat_RoomJoin",
    ROOM_LEAVE   = "SnowHat_RoomLeave",
    ROOM_CONFIG  = "SnowHat_RoomConfig",
    ROOM_START   = "SnowHat_RoomStart",
    ROOM_LIST    = "SnowHat_RoomList",
    -- 服务器 -> 客户端
    ASSIGN_PLAYER  = "SnowHat_AssignPlayer",
    FX             = "SnowHat_Fx",
    MATCH_EVENT    = "SnowHat_MatchEvent",
    -- 外观同步：个人外观变更广播 / 新加入与重连客户端的全量补发
    APPEARANCE_SYNC = "SnowHat_AppearanceSync",
    -- 倒地 / 复活表现事件（复用 FX 通道，随 HitPlayer 同一组字段下发）
    PLAYER_DOWN    = "SnowHat_PlayerDown",
    PLAYER_RESPAWN = "SnowHat_PlayerRespawn",
}

-- 服务器接收的事件
Shared.SERVER_EVENTS = {
    Shared.EVENTS.CLIENT_READY,
    Shared.EVENTS.SELECT_CHAR,
    Shared.EVENTS.START_MATCH,
    Shared.EVENTS.CANCEL_MATCH,
    Shared.EVENTS.REQUEST_RESTART,
    Shared.EVENTS.REPORT_APPEARANCE,
    Shared.EVENTS.ROOM_CREATE,
    Shared.EVENTS.ROOM_JOIN,
    Shared.EVENTS.ROOM_LEAVE,
    Shared.EVENTS.ROOM_CONFIG,
    Shared.EVENTS.ROOM_START,
    Shared.EVENTS.ROOM_LIST,
}

-- 客户端接收的事件
Shared.CLIENT_EVENTS = {
    Shared.EVENTS.ASSIGN_PLAYER,
    Shared.EVENTS.FX,
    Shared.EVENTS.MATCH_EVENT,
    Shared.EVENTS.APPEARANCE_SYNC,
}

function Shared.RegisterServerEvents()
    for _, name in ipairs(Shared.SERVER_EVENTS) do
        network:RegisterRemoteEvent(name)
    end
end

function Shared.RegisterClientEvents()
    for _, name in ipairs(Shared.CLIENT_EVENTS) do
        network:RegisterRemoteEvent(name)
    end
end

-- 节点变量名（复用 Settings.VARS，另加网络专用项）
Shared.VARS = Settings.VARS

return Shared
