-- ============================================================================
-- validate_friend_room.lua — 好友房端到端验证（跑在真实远端测试服构建上）
-- 覆盖：建房 -> 推送房号/模式/AI -> 改模式为乱斗 -> 房间列表 -> 错误房号
--       -> 改单挑 1v1 -> 房主开局 -> 对局中禁改配置 -> 离房清状态。
-- ============================================================================

local Client = require("network.Client")
local Menu = require("ui.Menu")
local World = require("core.World")

Client.Start()

local pass, fail = 0, 0
local t = 0
local phase = "boot"
local phaseWall = 0
local code = ""
local startWall = 0

local function Wall()
    if os and os.time then return os.time() end
    return math.floor(os.clock())
end

local function P(fmt, ...)
    print("[FRIENDROOM] " .. string.format(fmt, ...))
end

local function Check(name, cond, detail)
    if cond then pass = pass + 1 else fail = fail + 1 end
    P("CHECK %s %s %s", name, cond and "PASS" or "FAIL", detail or "")
end

local function Enter(next)
    phase = next
    phaseWall = Wall()
end

local function Timeout(sec)
    return Wall() - phaseWall > (sec or 20)
end

local function Fr()
    return Client.friendRoom
end

local function Msg()
    local fr = Menu._ui and Menu._ui.fr
    local lbl = fr and fr.msgLabel
    return (lbl and (lbl.props and lbl.props.text or lbl.text)) or ""
end

Client.onTick = function(dt)
    t = t + dt

    if phase == "boot" then
        if t > 1.2 then
            Client.RoomCreate("team", 4)
            Enter("wait_create")
        end
        return
    end

    if phase == "wait_create" then
        local fr = Fr()
        if fr ~= nil and fr.code ~= "" then
            code = fr.code
            Check("room_created", fr.me == true and fr.count == 1 and fr.max == 6
                and fr.mode == "team" and fr.bots == 4 and fr.status == "waiting",
                string.format("code=%s mode=%s bots=%d count=%d max=%d me=%s",
                    code, fr.mode, fr.bots, fr.count, fr.max, tostring(fr.me)))
            Check("room_state_in_menu", Menu.GetFriendRoomState() ~= nil
                and Menu.GetFriendRoomState().code == code, "menu code")
            Client.RoomConfig("brawl", 2)
            Enter("wait_brawl_cfg")
        elseif Timeout(20) then
            Check("room_created", false, "timeout, fr=" .. tostring(Fr() ~= nil))
            phase = "done"
        end
        return
    end

    if phase == "wait_brawl_cfg" then
        local fr = Fr()
        if fr ~= nil and fr.mode == "brawl" then
            Check("config_brawl_bots", fr.bots == 2 and fr.max == 6 and fr.me == true,
                string.format("mode=%s bots=%d max=%d", fr.mode, fr.bots, fr.max))
            Client.RoomList()
            Enter("wait_list")
        elseif Timeout(20) then
            Check("config_brawl_bots", false, "timeout")
            phase = "done"
        end
        return
    end

    if phase == "wait_list" then
        local list = Menu._ui and Menu._ui.fr and Menu._ui.fr.roomList or {}
        local found = false
        for _, item in ipairs(list) do
            if item.code == code then found = true end
        end
        if found then
            Check("room_list_contains_own", true, "code=" .. code)
            Client.RoomJoin("9999")
            Enter("wait_bad_join")
        elseif Timeout(12) then
            Check("room_list_contains_own", false, "list size=" .. tostring(#list))
            phase = "done"
        end
        return
    end

    if phase == "wait_bad_join" then
        local msg = Msg()
        if string.find(msg, "房间不存在", 1, true) ~= nil then
            Check("bad_code_error", true, msg)
            Client.RoomConfig("duel", 0)
            Enter("wait_duel_cfg")
        elseif Timeout(12) then
            Check("bad_code_error", false, "msg=" .. msg)
            phase = "done"
        end
        return
    end

    if phase == "wait_duel_cfg" then
        local fr = Fr()
        if fr ~= nil and fr.mode == "duel" then
            Check("config_duel", fr.bots == 0 and fr.max == 2,
                string.format("mode=%s bots=%d max=%d", fr.mode, fr.bots, fr.max))
            startWall = Wall()
            Client.RoomStart("lazi")
            Enter("wait_duel_start")
        elseif Timeout(20) then
            Check("config_duel", false, "timeout")
            phase = "done"
        end
        return
    end

    if phase == "wait_duel_start" then
        local fr = Fr()
        if fr ~= nil and fr.status == "playing" and Menu.GetState() >= 1 then
            local waited = Wall() - startWall
            Check("friend_match_started", waited <= 15 and Menu.IsFriendRoomVisible() == false,
                string.format("waited=%ds state=%d level=%s", waited, Menu.GetState(),
                    tostring(World.levelKey)))
            Check("duel_uses_team_level", World.levelKey == "team", tostring(World.levelKey))
            Client.RoomConfig("brawl", 2)
            Enter("wait_cfg_blocked")
        elseif Timeout(20) then
            Check("friend_match_started", false,
                string.format("state=%d status=%s", Menu.GetState(), fr and fr.status or "nil"))
            phase = "done"
        end
        return
    end

    if phase == "wait_cfg_blocked" then
        local msg = Msg()
        if string.find(msg, "对局中不能修改", 1, true) ~= nil then
            Check("config_blocked_while_playing", true, msg)
            Client.RoomLeave()
            Enter("wait_leave")
        elseif Timeout(12) then
            Check("config_blocked_while_playing", false, "msg=" .. msg)
            Client.RoomLeave()
            Enter("wait_leave")
        end
        return
    end

    if phase == "wait_leave" then
        if Fr() == nil then
            Check("leave_clears_room", Menu.GetFriendRoomState() == nil,
                "friendRoom=nil")
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        elseif Timeout(12) then
            Check("leave_clears_room", false, "still in room")
            P("RESULT pass=%d fail=%d", pass, fail)
            phase = "done"
        end
        return
    end
end

P("entry loaded")
