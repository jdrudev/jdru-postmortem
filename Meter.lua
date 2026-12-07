--[[ Jdru Postmortem: Meter.lua

Reads the game's own damage meter (C_DamageMeter) and death recap
(C_DeathRecap). The meter is secret in combat and readable shortly after.
]]

local _, ns = ...

local Plain, Tbl, Call, Raw = ns.Plain, ns.Tbl, ns.Call, ns.Raw

function ns.MeterAvailable()
    return C_DamageMeter ~= nil and C_DamageMeter.GetCombatSessionFromID ~= nil
        and Enum ~= nil and Enum.DamageMeterType ~= nil
end

-- "on", "off" (the player can turn it on) or "missing" (this game has none)
function ns.MeterState()
    if not ns.MeterAvailable() or Call(C_DamageMeter.IsDamageMeterAvailable) == false then return "missing" end
    return Call(C_CVar and C_CVar.GetCVar, "damageMeterEnabled") == "0" and "off" or "on"
end

-- Turns the game's damage meter on. Returns true if it's on now, or false and why not.
function ns.TurnMeterOn()
    if InCombatLockdown() then return false, "not in combat" end
    if ns.MeterState() == "off" then ns.Try(C_CVar.SetCVar, "damageMeterEnabled", "1") end
    if ns.MeterState() == "on" then return true end
    return false, "the game didn't allow it"
end

-- /pm meter, and the buttons: turns it on and says how that went
function ns.MeterButton()
    local ok, why = ns.TurnMeterOn()
    if ok then
        ns.Print("the damage meter is on. Your next fight will be recorded.")
    else
        ns.Print("couldn't turn the damage meter on (" .. why .. "). Turn it on in the game's options.")
    end
    ns.RefreshWindow()
end

-- Enemy nameplates off? Enemy casts, buffs and heals are only seen on your target,
-- your focus and nameplates, so most go unseen without them.
function ns.NameplatesOff()
    return Call(C_CVar and C_CVar.GetCVar, "nameplateShowEnemies") == "0"
end

-- The buttons: turns enemy nameplates on, out of combat
function ns.NameplatesButton()
    if InCombatLockdown() then return ns.Print("enemy nameplates can't be turned on in combat.") end
    ns.Try(C_CVar.SetCVar, "nameplateShowEnemies", "1")
    if ns.NameplatesOff() then
        ns.Print("couldn't turn enemy nameplates on. Turn them on in the game's options, under Nameplates.")
    else
        ns.Print("enemy nameplates are on: more of your enemies' casts will show from your next fight.")
    end
    ns.RefreshWindow()
    if ns.RefreshOptions then ns.RefreshOptions() end
end

-- A session is a number, or "current" for the one the meter is on
local function CurrentType()
    return Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
end

local function Session(id, key)
    local kind = Enum.DamageMeterType[key]
    if kind == nil then return nil end
    if id == "current" then return Tbl(Raw(C_DamageMeter.GetCombatSessionFromType, CurrentType(), kind)), kind end
    return Tbl(Raw(C_DamageMeter.GetCombatSessionFromID, id, kind)), kind
end

local function Source(id, kind, guid, creature)
    if id == "current" then return Tbl(Raw(C_DamageMeter.GetCombatSessionSourceFromType, CurrentType(), kind, guid, creature)) end
    return Tbl(Raw(C_DamageMeter.GetCombatSessionSourceFromID, id, kind, guid, creature))
end

-- The newest session's ID
function ns.LatestSession()
    if not ns.MeterAvailable() then return nil end
    local best
    for _, s in ipairs(Tbl(Raw(C_DamageMeter.GetAvailableCombatSessions)) or {}) do
        s = Tbl(s)
        local id = s and Plain(s.sessionID)
        if type(id) == "number" and (not best or id > best) then best = id end
    end
    return best
end

-- Your own spells in one meter view: a list, empty if you aren't in the view,
-- nil if it's secret
local function MySpells(id, key)
    local session, kind = Session(id, key)
    local sources = session and Tbl(session.combatSources)
    if not sources then return nil end
    for _, src in ipairs(sources) do
        src = Tbl(src)
        if src and Plain(src.isLocalPlayer) == true then
            local guid = Plain(src.sourceGUID) or UnitGUID("player")
            local d = Source(id, kind, guid, Plain(src.sourceCreatureID))
            return d and Tbl(d.combatSpells) or nil
        end
    end
    return {}
end

-- A meter spell and the details of the unit it names, or nils
local function Details(sp)
    sp = Tbl(sp)
    if sp then return sp, Tbl(sp.combatSpellDetails) end
end

-- Is this you? Some items hurt their user. Names can come with a surname or
-- realm, so the first part and the class are compared.
local function IsMe(name, class)
    local mine = Call(UnitName, "player")
    local first = type(mine) == "string" and mine:match("^[^%s%-]+")
    if not first or name:match("^[^%s%-]+") ~= first then return false end
    return not class or class == "" or class == select(2, UnitClass("player"))
end

-- Reads one session. Returns nil while the meter is still secret, else a table:
--   enemies       list of { name, class, guid, pet, spells, total, dealt, mine }
--   mySpells      list of { id, amount }, on everyone you hit
--   mySpellsAll   true if that includes others than the enemies, such as mobs
--   hidden        hits the game kept secret
--   unattributed  damage from attackers the meter didn't name
--   interrupts    how many casts you interrupted
--   mobs, own, unknown  hits from mobs, from yourself, and from who knows
--   unnamed       damage on enemies with no attacker named
local function ReadMeter(id)
    local taken = MySpells(id, "DamageTaken")
    if not taken then return nil end
    local out = { enemies = {}, mySpells = {}, hidden = 0, unattributed = 0, interrupts = 0, mobs = 0, unknown = 0, own = 0, unnamed = 0 }
    local byName = {}

    local function Enemy(name, class, pet)
        local key = (pet and "pet:" or "") .. name
        local e = byName[key]
        if not e then
            e = { name = name, pet = pet or nil, spells = {}, total = 0 }
            byName[key] = e
            out.enemies[#out.enemies + 1] = e
        end
        if class and class ~= "" then e.class = e.class or class end
        return e
    end

    -- Each spell has a total and ONE named attacker with their own share. Only
    -- that share is credited; the rest came from someone the meter didn't name.
    for _, raw in ipairs(taken) do
        local sp, who = Details(raw)
        local spell, amount, name = sp and Plain(sp.spellID), sp and Plain(sp.totalAmount), who and Plain(who.unitName)
        local isMob = who and Plain(who.isMob)
        local isPet = who ~= nil and Plain(who.isPet) == true
        if not (spell and amount and name) then
            out.hidden = out.hidden + 1
        elseif not isPet and IsMe(name, Plain(who.unitClassFilename)) then
            out.own = out.own + 1
        elseif isMob == false or (isPet and isMob ~= true) then
            local own = Plain(who.amount)
            local credited = (type(own) == "number" and own > 0 and own <= amount) and own or amount
            out.unattributed = out.unattributed + (amount - credited)
            local e = Enemy(name, Plain(who.unitClassFilename), isPet)
            e.spells[#e.spells + 1] = { id = spell, amount = credited, deadly = Plain(sp.isDeadly) == true or nil,
                shared = credited < amount or nil }
            e.total = e.total + credited
        elseif isMob == true then
            out.mobs = out.mobs + 1
        else
            out.unknown = out.unknown + 1
        end
    end

    -- Your damage on each enemy. The meter lists an enemy's damage taken by
    -- attacker, not by spell. This also finds enemies who never damaged you.
    local session, kind = Session(id, "EnemyDamageTaken")
    local onEnemies = 0
    for _, src in ipairs(session and Tbl(session.combatSources) or {}) do
        src = Tbl(src)
        local name, guid, class = src and Plain(src.name), src and Plain(src.sourceGUID), src and Plain(src.classFilename)
        if type(guid) ~= "string" or guid == "" then guid = nil end
        local isPlayer = guid ~= nil and guid:find("^Player%-") ~= nil
        if name and name ~= "" and (isPlayer or byName[name]) then
            local mine = 0
            local d = guid and Source(id, kind, guid, Plain(src.sourceCreatureID))
            for _, raw in ipairs(d and Tbl(d.combatSpells) or {}) do
                local sp, who = Details(raw)
                local amount, by = sp and Plain(sp.totalAmount), who and Plain(who.unitName)
                if not amount then
                    out.hidden = out.hidden + 1
                elseif by and by ~= "" and IsMe(by, Plain(who.unitClassFilename)) then
                    local own = Plain(who.amount)
                    mine = mine + ((type(own) == "number" and own > 0 and own <= amount) and own or amount)
                elseif not IsInGroup() and (not by or by == "" or Plain(who.isPet) == true) then
                    mine = mine + amount -- alone, so it's yours or your pet's
                elseif not by or by == "" then
                    out.unnamed = out.unnamed + 1
                end
            end
            if mine > 0 then Enemy(name, class) end
            local e = byName[name]
            if e then
                e.mine = mine
                e.dealt = Plain(src.totalAmount)
                e.guid = guid or e.guid
                if class and class ~= "" then e.class = e.class or class end
                onEnemies = onEnemies + mine
            end
        end
    end

    -- Your damage by spell, whoever it hit
    local bySpell, all = {}, 0
    for _, raw in ipairs(MySpells(id, "DamageDone") or {}) do
        local sp = Tbl(raw)
        local spell, amount = sp and Plain(sp.spellID), sp and Plain(sp.totalAmount)
        if spell and spell ~= 0 and amount and amount > 0 then
            all = all + amount
            if bySpell[spell] then
                bySpell[spell].amount = bySpell[spell].amount + amount
            else
                bySpell[spell] = { id = spell, amount = amount }
                out.mySpells[#out.mySpells + 1] = bySpell[spell]
            end
        end
    end
    out.mySpellsAll = all > onEnemies * 1.02 + 1 or nil

    for _, raw in ipairs(MySpells(id, "Interrupts") or {}) do
        local sp = Tbl(raw)
        out.interrupts = out.interrupts + (tonumber(sp and Plain(sp.totalAmount)) or 0)
    end

    return out
end

local function Sort(out)
    for _, e in ipairs(out.enemies) do
        table.sort(e.spells, function(a, b) return a.amount > b.amount end)
    end
    table.sort(out.enemies, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return (a.dealt or 0) > (b.dealt or 0)
    end)
    table.sort(out.mySpells, function(a, b) return a.amount > b.amount end)
    return out
end

---------------------------------------------------------------------------
-- What's new since a session was last read. The meter can keep one session
-- across several fights, so only what it gained belongs to the latest.
---------------------------------------------------------------------------
local read = {}   -- session -> its totals when last marked as read
local newest = {} -- session -> its totals when last looked at
local lastTotals -- the totals last marked, whichever session they came from

-- A flat list of amounts, by enemy and spell
local function Totals(data)
    local t = { interrupts = data.interrupts, unattributed = data.unattributed }
    local function add(key, n) t[key] = (t[key] or 0) + (n or 0) end
    for _, e in ipairs(data.enemies) do
        local who = (e.pet and "pet:" or "") .. e.name
        add("dealt:" .. who, e.dealt)
        add("did:" .. who, e.mine)
        for _, sp in ipairs(e.spells) do add("hit:" .. who .. ":" .. sp.id, sp.amount) end
    end
    for _, sp in ipairs(data.mySpells) do add("mine:" .. sp.id, sp.amount) end
    return t
end

local function Same(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- Does every amount in old still stand in now? If not, it's a different session.
local function Grew(now, old)
    for k, v in pairs(old) do
        if (now[k] or 0) < v then return false end
    end
    return true
end

-- Takes amounts already read off a list of spells, dropping those with nothing left
local function Subtract(spells, old, prefix)
    local out = {}
    for _, sp in ipairs(spells) do
        local key = prefix .. sp.id
        local used = math.min(old[key] or 0, sp.amount)
        old[key] = (old[key] or 0) - used
        sp.amount = sp.amount - used
        if sp.amount > 0 then out[#out + 1] = sp end
    end
    return out
end

-- Reads what a session gained since it was last marked as read. Returns the
-- data, or nil and why not.
function ns.ReadNew(id)
    local data = ReadMeter(id)
    if not data then return nil, "still hidden" end
    local totals = Totals(data)
    newest[id] = totals
    local any = next(totals) ~= nil and #data.enemies > 0
    if any and lastTotals and Same(totals, lastTotals) then return nil, "nothing new" end
    local old = read[id]
    if old and any and Grew(totals, old) then
        local left = {}
        for k, v in pairs(old) do left[k] = v end
        local enemies = {}
        for _, e in ipairs(data.enemies) do
            local who = (e.pet and "pet:" or "") .. e.name
            e.spells = Subtract(e.spells, left, "hit:" .. who .. ":")
            e.total = 0
            for _, sp in ipairs(e.spells) do e.total = e.total + sp.amount end
            if e.dealt then e.dealt = e.dealt - (old["dealt:" .. who] or 0) end
            if e.mine then e.mine = e.mine - (old["did:" .. who] or 0) end
            if e.total > 0 or (e.mine or 0) > 0 then enemies[#enemies + 1] = e end
        end
        data.enemies = enemies
        data.mySpells = Subtract(data.mySpells, left, "mine:")
        data.interrupts = data.interrupts - old.interrupts
        data.unattributed = data.unattributed - old.unattributed
        if #enemies == 0 then return nil, "nothing new" end
    end
    return Sort(data)
end

-- Did two sessions hold exactly the same when last looked at?
function ns.SameRead(a, b)
    return newest[a] ~= nil and newest[b] ~= nil and Same(newest[a], newest[b])
end

-- Marks a session's amounts, as ReadNew last saw them, as belonging to a fight
function ns.MarkRead(id)
    read[id] = newest[id]
    lastTotals = newest[id] or lastTotals
end

-- Marks everything the meter holds as read, so fights from before a /reload
-- aren't logged again
function ns.MarkAllRead()
    if not ns.MeterAvailable() then return end
    local ids = {}
    for _, s in ipairs(Tbl(Raw(C_DamageMeter.GetAvailableCombatSessions)) or {}) do
        s = Tbl(s)
        local id = s and Plain(s.sessionID)
        if type(id) == "number" then ids[#ids + 1] = id end
    end
    table.sort(ids)
    ids[#ids + 1] = "current"
    for _, id in ipairs(ids) do
        ns.ReadNew(id)
        ns.MarkRead(id)
    end
end

function ns.ForgetRead()
    wipe(read)
    wipe(newest)
    lastTotals = nil
end

---------------------------------------------------------------------------
-- Death recap
---------------------------------------------------------------------------
-- The latest death's ID, to tell a new death from an old one
function ns.DeathID()
    local link = Call(C_DeathRecap and C_DeathRecap.GetRecapLink)
    return type(link) == "string" and tonumber(link:match("death:(%d+)")) or nil
end

-- Who dealt a hit, from the combat log's unit flags: "player", "pet" (one a player
-- controls) or "mob". nil if the flags can't be read.
local TYPE_PLAYER, TYPE_PET, TYPE_GUARDIAN, CONTROL_PLAYER = 0x400, 0x1000, 0x2000, 0x100
local function By(flags)
    if type(flags) ~= "number" or not (bit and bit.band) then return nil end
    if bit.band(flags, TYPE_PLAYER) ~= 0 then return "player" end
    if bit.band(flags, TYPE_PET + TYPE_GUARDIAN) ~= 0 and bit.band(flags, CONTROL_PLAYER) ~= 0 then return "pet" end
    return "mob"
end

-- A player's class and name from their GUID, or nil. The death recap may hide the
-- name; the GUID still says who.
local playerInfo = {}
local function PlayerByGUID(guid)
    if type(guid) ~= "string" or not guid:find("^Player%-") or not GetPlayerInfoByGUID then return nil end
    local known = playerInfo[guid]
    if known == nil then
        local ok, _, class, _, _, _, name = ns.Try(GetPlayerInfoByGUID, guid)
        class, name = ok and Plain(class), ok and Plain(name)
        known = (type(class) == "string" or type(name) == "string") and { class = class, name = name } or false
        playerInfo[guid] = known
    end
    if known then return known.class, known.name end
end

local function Positive(v)
    v = Plain(v)
    return type(v) == "number" and v > 0 and v or nil
end

ns.PlayerByGUID = PlayerByGUID

-- One death recap hit as saved: see Fight.lua's deathHits
local function Hit(e, i)
    local at = Plain(e.timestamp)
    local event = Plain(e.event)
    local guid = Plain(e.sourceGUID)
    if type(guid) ~= "string" or guid == "" then guid = nil end
    local hit = {
        id = Plain(e.spellId), name = Plain(e.spellName), source = Plain(e.sourceName),
        amount = Plain(e.amount), overkill = Plain(e.overkill), hp = Plain(e.currentHP),
        at = type(at) == "number" and at or 0, order = i,
        guid = guid, by = By(Plain(e.sourceFlags)),
        crit = Plain(e.critical) == true or nil, glancing = Plain(e.glancing) == true or nil,
        crushing = Plain(e.crushing) == true or nil,
        absorbed = Positive(e.absorbed), blocked = Positive(e.blocked), resisted = Positive(e.resisted),
        dot = event == "SPELL_PERIODIC_DAMAGE" or nil, ranged = event == "RANGE_DAMAGE" or nil,
    }
    local school = Plain(e.school)
    if type(school) == "number" then hit.school = school end
    if event == "SWING_DAMAGE" then hit.id, hit.name = 6603, nil end
    if event == "ENVIRONMENTAL_DAMAGE" then
        local env = Plain(e.environmentalType)
        hit.env = type(env) == "string" and env or "Environment"
        hit.id, hit.by = nil, nil
    end
    local class, name = PlayerByGUID(guid)
    if class then hit.class, hit.by = class, "player" end
    if type(hit.source) ~= "string" or hit.source == "" then hit.source = name end
    return hit
end

-- The last hits before you died, oldest first, or nil. before: the latest death
-- ID as the fight started.
function ns.ReadDeath(before)
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end
    local id = ns.DeathID()
    if id and id == before then return nil end
    local out, last = {}, 0
    for i, e in ipairs(Tbl(Raw(C_DeathRecap.GetRecapEvents, id)) or {}) do
        e = Tbl(e)
        if e then
            local hit = Hit(e, i)
            if hit.at > last then last = hit.at end
            if hit.id or hit.name or hit.amount or hit.env then out[#out + 1] = hit end
        end
    end
    if #out == 0 then return nil end
    -- the game lists the newest first, which breaks ties
    table.sort(out, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.order > b.order
    end)
    for _, h in ipairs(out) do h.before, h.at, h.order = last - h.at, nil, nil end
    return out, Call(C_DeathRecap.GetRecapMaxHealth, id)
end

---------------------------------------------------------------------------
-- Probe: does the meter name a pet beside its owner? Kept until that's been
-- seen in game (a hunter or warlock pet hitting you), then removed. What the
-- last fight showed goes to /pm diag; nothing is saved with the fight.
---------------------------------------------------------------------------
local function Text(v)
    v = Plain(v)
    return type(v) == "string" and v ~= "" and v or nil
end

-- After a fight's sessions are read (Fight.lua). ids: its session IDs or "current".
function ns.ProbeMeter(ids)
    ns.Try(function()
        local spells, pets, named, example = 0, 0, 0, nil
        for _, id in ipairs(ids) do
            for _, raw in ipairs(MySpells(id, "DamageTaken") or {}) do
                local sp, who = Details(raw)
                if sp then
                    spells = spells + 1
                    local pet = who and Plain(who.isPet) == true
                    if pet then pets = pets + 1 end
                    local creature = Text(sp.creatureName)
                    if creature then
                        named = named + 1
                        example = example or (creature .. " / " .. tostring(who and Text(who.unitName)) .. (pet and " (isPet)" or ""))
                    end
                end
            end
        end
        ns.Diag("probe: pets in damage taken", string.format("%d spells, isPet %d, creatureName readable %d%s",
            spells, pets, named, example and ", e.g. " .. example or ""))
    end)
end

---------------------------------------------------------------------------
-- Duels: the game says who won in chat ("X has defeated Y in a duel"), and
-- the line is readable. Fight.lua matches it to the duel's fight.
---------------------------------------------------------------------------
ns.IsMe = IsMe

local lastDuel -- { winner, loser, at }: the latest duel's result

-- A chat line's template as a pattern, and which argument each capture is:
-- "%2$s has fled from %1$s in a duel" -> "^(.+) has fled from (.+) in a duel$", { 2, 1 }.
-- In both duel lines %1$s is the winner.
local function DuelPattern(template)
    if type(template) ~= "string" then return nil end
    local order = {}
    for n in template:gmatch("%%(%d)%$s") do order[#order + 1] = tonumber(n) end
    local p = template:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0") -- escape the magic characters
    p = p:gsub("%%%d%%%$s", "(.+)") -- "%1$s" (its $ escaped by now)
    p = p:gsub("%%s", function()
        order[#order + 1] = #order + 1 -- plain "%s": in order
        return "(.+)"
    end)
    return "^" .. p .. "$", order
end

-- The duel that ended at or after a time: true if you won, and your opponent's
-- name. nil if there's none.
function ns.DuelResult(since)
    if not lastDuel or lastDuel.at < since then return nil end
    local won = IsMe(lastDuel.winner)
    if not won and not IsMe(lastDuel.loser) then return nil end -- someone else's duel
    return won, won and lastDuel.loser or lastDuel.winner
end

local duelEvents = CreateFrame("Frame")
ns.RegisterEvents(duelEvents, "CHAT_MSG_SYSTEM")
duelEvents:SetScript("OnEvent", function(_, _, msg)
    local text = Plain(msg)
    if type(text) ~= "string" then return end
    for _, template in ipairs({ DUEL_WINNER_KNOCKOUT, DUEL_WINNER_RETREAT }) do
        local pattern, order = DuelPattern(template)
        local a, b = nil, nil
        if pattern then a, b = text:match(pattern) end
        if a and b and #order == 2 then
            local args = {}
            args[order[1]], args[order[2]] = a, b
            lastDuel = { winner = args[1], loser = args[2], at = GetTime() }
            if ns.DuelEnded then ns.DuelEnded() end
            return
        end
    end
end)
