--[[ Jdru Postmortem: Friends.lua

Friends who have Postmortem too: their titles, and a popup when one dies to a player.

The handshake: soon after login, a HELLO with your title goes to each friend online
(in-game and Battle.net), and their Postmortem answers with theirs. Friends who log
in later send their own HELLO. A new title goes to the friends who answered. None
of it is saved: who has Postmortem, and their titles, last until /reload.

When a player kills you outside an instance, those friends are told who, their level
and class, and where you died. Toast.lua shows it to them.

All of it goes between the addons only. A friend's new title is put in your own chat
here, never sent to a channel.

Only friends are listened to, and only classes the addon knows and titles shaped like
title keys (Titles.lua) are taken. Nothing is sent in combat: it waits until combat ends.

Messages: fields split by tabs, the kind and the format version first.
  H 2 core special class                       hello: answered with R
  R 2 core special class                       the answer, never answered
  T 2 core special class                       a new title, never answered
  D 2 killer level class zone subzone map x y  you were killed (level "??": a skull)
Titles are keys. A core of "-" isn't shared; "?" means no fights yet. special is ""
when there's none.

Friends' deaths also feed two secret titles: killing a friend's killer soon after
marks the fight "avenged", and a fight with a friend with Postmortem in your group is
"withFriend" (both saved with the fight).
]]

local _, ns = ...
local Plain, Call = ns.Plain, ns.Call

local PREFIX = "JdruPM"
local VERSION = "2"
local SEP = "\t"
local HELLO_AT = { 5, 30 } -- seconds after login: the friends list may not be ready at the first
local DEATH_GAP = 30       -- seconds between death alerts, so a graveyard camp doesn't flood friends
local DEATH_FRESH = 60     -- a death the recap took longer than this to build isn't sent
local MAX_OUTBOX = 200
local AVENGE_TIME = 1800   -- seconds after a friend's death that killing their killer counts

local known = {}   -- key -> { name, core, special, class }: friends who have Postmortem
local killers = {} -- a friend's killer's name, without the realm -> time() they did it
local greeted = {} -- key -> true: sent a hello since login
local outbox = {}  -- { via, to, text }, oldest first
local pumping      -- a send is booked
local sentTitle    -- the title friends last heard: nil until the first hello
local lastAlert = -DEATH_GAP
local deathSpot    -- where you last died, from PLAYER_DEAD
local alerted = setmetatable({}, { __mode = "k" }) -- recaps already sent

local function Active() return ns.db and (ns.db.shareTitle or ns.db.shareDeaths) end

---------------------------------------------------------------------------
-- Names: "Name" on your realm, "Name-Realm" on another
---------------------------------------------------------------------------
local myRealm
local function Key(name, realm)
    if type(name) ~= "string" or name == "" then return nil end
    if type(realm) == "string" and realm ~= "" then
        realm = realm:gsub("[%s%-]", "")
        myRealm = myRealm or Call(GetNormalizedRealmName) or ""
        return realm == myRealm and name or (name .. "-" .. realm)
    end
    return Ambiguate(name, "none")
end

local function MyKey() return Key(Call(UnitName, "player")) end

-- Every friend online now: key -> { via = "WHISPER", to = name } or { via = "BN", to = gameAccountID }
local function OnlineFriends()
    local out = {}
    local list = C_FriendList
    for i = 1, list and Call(list.GetNumFriends) or 0 do
        local info = ns.Tbl(Call(list.GetFriendInfoByIndex, i))
        local name = info and Plain(info.name)
        if info and Plain(info.connected) and type(name) == "string" then
            local key = Key(name)
            if key then out[key] = { via = "WHISPER", to = name } end
        end
    end
    local bn = C_BattleNet
    if type(BNGetNumFriends) == "function" and BNSendGameData and bn and bn.GetFriendNumGameAccounts and bn.GetFriendGameAccountInfo then
        for i = 1, Call(BNGetNumFriends) or 0 do
            for j = 1, Call(bn.GetFriendNumGameAccounts, i) or 0 do
                local a = ns.Tbl(Call(bn.GetFriendGameAccountInfo, i, j))
                local project = a and Plain(a.wowProjectID)
                if a and Plain(a.isOnline) and Plain(a.clientProgram) == BNET_CLIENT_WOW
                    and (not WOW_PROJECT_ID or not project or project == WOW_PROJECT_ID) then
                    local key, id = Key(Plain(a.characterName), Plain(a.realmName)), Plain(a.gameAccountID)
                    if key and id and not out[key] then out[key] = { via = "BN", to = id } end
                end
            end
        end
    end
    out[MyKey() or ""] = nil
    return out
end

---------------------------------------------------------------------------
-- Sending: one message at a time, never in combat, slower when the game throttles
---------------------------------------------------------------------------
local function Locked()
    return UnitAffectingCombat("player") or Call(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) == true
end

local function Pump()
    pumping = nil
    if #outbox == 0 then return end
    if Locked() then -- try again shortly: combat or the game's lockdown may be over
        pumping = true
        return C_Timer.After(2, Pump)
    end
    local m = table.remove(outbox, 1)
    local throttled = false
    if m.via == "BN" then
        ns.Try(BNSendGameData, m.to, PREFIX, m.text)
    else
        local ok, result = ns.Try(C_ChatInfo.SendAddonMessage, PREFIX, m.text, "WHISPER", m.to)
        local codes = Enum and Enum.SendAddonMessageResult
        throttled = ok and codes ~= nil and result == codes.AddonMessageThrottle
    end
    if throttled then table.insert(outbox, 1, m) end
    pumping = true
    C_Timer.After(throttled and 1 or 0.2, Pump)
end

-- first: ahead of what's waiting (a death alert can't wait behind hellos)
local function Send(f, text, first)
    if #outbox >= MAX_OUTBOX then return end
    local m = { via = f.via, to = f.to, text = text }
    if first then table.insert(outbox, 1, m) else outbox[#outbox + 1] = m end
    if not pumping then Pump() end
end

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then ns.Try(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end

---------------------------------------------------------------------------
-- Titles
---------------------------------------------------------------------------
-- Your titles as sent: core, special
local function TitleFields()
    if not ns.db.shareTitle then return "-", "" end
    local core, special = ns.MyTitles()
    return core or "?", special or ""
end

local function TitleField()
    local core, special = TitleFields()
    return core .. SEP .. special
end

local function Hello(kind)
    local core, special = TitleFields()
    return table.concat({ kind, VERSION, core, special, Plain((select(2, UnitClass("player")))) or "" }, SEP)
end

local function GreetAll()
    if not Active() then return end
    sentTitle = sentTitle or TitleField()
    for key, f in pairs(OnlineFriends()) do
        if not greeted[key] then
            greeted[key] = true
            Send(f, Hello("H"))
        end
    end
end

-- Your title may have changed (after a fight, or a clear): tell friends who have Postmortem
function ns.CheckFriendsTitle()
    if not sentTitle or not Active() then return end
    local t = TitleField()
    if t == sentTitle then return end
    sentTitle = t
    local online = OnlineFriends()
    for key in pairs(known) do
        if online[key] then Send(online[key], Hello("T")) end
    end
end

-- After either box on the options page changes
function ns.FriendsOptionsChanged()
    if not Active() then
        sentTitle = nil
        return
    end
    if sentTitle then return ns.CheckFriendsTitle() end
    wipe(greeted) -- turned back on: say hello again
    GreetAll()
end

local function ClassOrNil(class)
    return type(class) == "string" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] and class or nil
end

-- Friends with Postmortem who are online, by name
function ns.FriendsWithPostmortem()
    local online, out = OnlineFriends(), {}
    for key, f in pairs(known) do
        if online[key] then out[#out + 1] = f end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- A friend's titles as they show: core, then special or nil
function ns.FriendTitleText(f)
    if f.core == "-" then return "|cff999999Not shared|r" end
    if f.core == "?" then return "|cff999999No fights yet|r" end
    if f.core == "chicken" then return "|cffff5050" .. ns.TitleText(f.core) .. "|r" end
    return ns.TitleText(f.core), f.special ~= "" and ns.TitleText(f.special) or nil
end

-- A friend's new title, in your own chat. Titles this version doesn't know aren't
-- said, and nor is a secret title lost.
local function SayNewTitle(f, oldCore, oldSpecial)
    if not ns.db.friendTitles then return end
    local who = "|c" .. ns.ClassHex(f.class) .. f.name .. "|r"
    if f.core ~= oldCore and ns.IsKnownTitle(f.core) then
        if f.core == "chicken" then
            ns.Print(who .. " is now a |cffff5050Certified Chicken|r.")
        else
            ns.Print(who .. " is now |cffffd100" .. ns.TitleText(f.core) .. "|r.")
        end
    end
    if f.special ~= "" and f.special ~= oldSpecial and ns.IsKnownTitle(f.special) then
        ns.Print(who .. " earned a secret title: |cffffd100" .. ns.TitleText(f.special) .. "|r.")
    end
end

---------------------------------------------------------------------------
-- Secret titles from friends: Avenger and Wingman (Titles.lua)
---------------------------------------------------------------------------
local function BaseName(name) return type(name) == "string" and (name:match("^([^%-]+)") or name) or nil end

-- Is a friend with Postmortem in your group?
local function FriendInGroup()
    local n = Call(GetNumGroupMembers) or 0
    if n == 0 or not next(known) then return false end
    local raid = Call(IsInRaid)
    for i = 1, n do
        local ok, name, realm = ns.Try(UnitName, (raid and "raid" or "party") .. i)
        local key = ok and Key(Plain(name), Plain(realm))
        if key and known[key] then return true end
    end
    return false
end

-- After a fight's recap is built, and again when late details arrive (Fight.lua)
function ns.MarkSocial(recap)
    if recap.sample or recap.imported then return end
    if not recap.withFriend and FriendInGroup() then recap.withFriend = true end
    if recap.avenged then return end
    for _, e in ipairs(recap.enemies) do
        local at = e.killedByYou and not e.pet and killers[BaseName(e.name) or ""]
        if at and time() - at <= AVENGE_TIME then
            recap.avenged = true
            return
        end
    end
end

---------------------------------------------------------------------------
-- Deaths
---------------------------------------------------------------------------
-- Where you are now, for a map pin: zone, subzone, map ID, x, y (0 to 1). The game
-- may keep the position from addons; then map, x and y are nil.
function ns.WhereAmI()
    local spot = { zone = Call(GetZoneText) or "", subzone = Call(GetSubZoneText) or "" }
    local map = C_Map and Call(C_Map.GetBestMapForUnit, "player")
    if type(map) == "number" then
        spot.map = map
        local pos = Call(C_Map.GetPlayerMapPosition, map, "player")
        if type(pos) == "table" and pos.GetXY then
            local ok, x, y = ns.Try(pos.GetXY, pos)
            x, y = ok and Plain(x), ok and Plain(y)
            if type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then spot.x, spot.y = x, y end
        end
    end
    return spot
end

local function Clean(s, max)
    if type(s) ~= "string" then return "" end
    return (s:gsub("[|\t\r\n]", "")):sub(1, max)
end

-- The enemy player who killed you, a pet's owner for a pet
local function Killer(recap)
    for _, e in ipairs(recap.enemies) do
        if not e.pet and e.name == recap.killer then return e end
    end
    return ns.PetOwner and ns.PetOwner(recap, recap.killer) or nil
end

-- After a fight's recap is built, and again when late details arrive (Fight.lua)
function ns.TellFriends(recap)
    if not (ns.db.shareDeaths and recap.outcome == "died" and recap.killer) or recap.sample or alerted[recap] then return end
    local spot = deathSpot
    if not spot or GetTime() - spot.at > DEATH_FRESH then return end -- none in an instance
    local e = Killer(recap)
    if not (e and e.name) then return end -- a guard or a creature landed the last hit
    alerted[recap] = true
    deathSpot = nil
    if GetTime() - lastAlert < DEATH_GAP then return end
    lastAlert = GetTime()
    local x, y = spot.x and string.format("%.4f", spot.x) or "", spot.y and string.format("%.4f", spot.y) or ""
    local text = table.concat({ "D", VERSION, Clean(e.name, 48), e.level and tostring(e.level) or "??", e.class or "",
        Clean(spot.zone, 60), Clean(spot.subzone, 60), spot.map and tostring(spot.map) or "", x, y }, SEP)
    local online = OnlineFriends()
    for key in pairs(known) do
        if online[key] then Send(online[key], text, true) end
    end
end

local function OnDeathAlert(key, p)
    local level = p[4] == "??" and "??" or tonumber(p[4])
    if type(level) == "number" and (level < 1 or level > 200 or level % 1 ~= 0) then level = nil end
    local killer = Clean(p[3], 48)
    if killer == "" or not level or (p[5] ~= "" and not ClassOrNil(p[5])) then return end
    local x, y, map = tonumber(p[9]), tonumber(p[10]), tonumber(p[8])
    if not (x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1) then x, y = nil, nil end
    if map and not (C_Map and C_Map.GetMapInfo and Call(C_Map.GetMapInfo, map)) then map, x, y = nil, nil, nil end
    killers[BaseName(killer)] = time() -- kill them soon for Avenger
    ns.FriendDied({ friend = key, friendClass = known[key].class, killer = killer, level = level, class = ClassOrNil(p[5]),
        zone = Clean(p[6], 60), subzone = Clean(p[7], 60), map = map, x = x, y = y })
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function OnMessage(text, key, reply)
    local p = { strsplit(SEP, text) }
    if p[2] ~= VERSION then return end
    local kind = p[1]
    if kind == "H" or kind == "R" or kind == "T" then
        local core, special = p[3], p[4] or ""
        if not (core == "-" or core == "?" or ns.IsTitleKey(core)) then return end
        if not (special == "" or ns.IsTitleKey(special)) then special = "" end
        local f = known[key]
        local oldCore, oldSpecial = f and f.core, f and f.special
        f = f or { name = key }
        known[key] = f
        f.core, f.special, f.class = core, special, ClassOrNil(p[5])
        if kind == "T" then SayNewTitle(f, oldCore, oldSpecial) end
        if kind == "H" and Active() then
            greeted[key] = true
            Send(reply, Hello("R"))
        end
        if ns.RefreshFriendsPage then ns.RefreshFriendsPage() end
    elseif kind == "D" and known[key] then
        OnDeathAlert(key, p)
    end
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_DEAD", "CHAT_MSG_ADDON", "BN_CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(_, event, prefix, text, channel, sender)
    if event == "CHAT_MSG_ADDON" or event == "BN_CHAT_MSG_ADDON" then
        prefix, text, channel, sender = Plain(prefix), Plain(text), Plain(channel), Plain(sender)
        if prefix ~= PREFIX or type(text) ~= "string" then return end
        local key, reply
        if event == "CHAT_MSG_ADDON" then
            if channel ~= "WHISPER" or type(sender) ~= "string" then return end
            key = Key(sender)
            reply = key and OnlineFriends()[key] -- only friends
        else
            -- Battle.net game data comes only from Battle.net friends; sender is their game account
            local a = type(sender) == "number" and C_BattleNet and ns.Tbl(Call(C_BattleNet.GetGameAccountInfoByID, sender))
            key = a and Key(Plain(a.characterName), Plain(a.realmName))
            reply = key and { via = "BN", to = sender }
        end
        if key and reply and key ~= MyKey() then OnMessage(text, key, reply) end
    elseif event == "PLAYER_DEAD" then
        deathSpot = nil
        if Call(IsInInstance) then return end -- battlegrounds and arenas: no alerts
        deathSpot = ns.WhereAmI()
        deathSpot.at = GetTime()
    elseif event == "PLAYER_LOGIN" then
        if C_FriendList and C_FriendList.ShowFriends then ns.Try(C_FriendList.ShowFriends) end
        for _, at in ipairs(HELLO_AT) do C_Timer.After(at, GreetAll) end
    end
end)
