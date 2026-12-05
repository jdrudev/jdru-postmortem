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
            local at = Plain(e.timestamp)
            local hit = {
                id = Plain(e.spellId), name = Plain(e.spellName), source = Plain(e.sourceName),
                amount = Plain(e.amount), overkill = Plain(e.overkill), hp = Plain(e.currentHP),
                at = type(at) == "number" and at or 0, order = i,
            }
            if Plain(e.event) == "SWING_DAMAGE" then hit.id, hit.name = 6603, nil end
            if hit.at > last then last = hit.at end
            if hit.id or hit.name or hit.amount then out[#out + 1] = hit end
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
