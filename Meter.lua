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

local function Session(id, key)
    local kind = Enum.DamageMeterType[key]
    if kind == nil then return nil end
    return Tbl(Raw(C_DamageMeter.GetCombatSessionFromID, id, kind)), kind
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
            local d = Tbl(Raw(C_DamageMeter.GetCombatSessionSourceFromID, id, kind, guid, Plain(src.sourceCreatureID)))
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

-- Reads one fight. Returns nil while the meter is still secret, else a table:
--   enemies       list of { name, class, guid, pet, spells, total, dealt }
--   mySpells      list of { id, amount, target }
--   hidden        hits the game kept secret
--   unattributed  damage from attackers the meter didn't name
--   interrupts    how many casts you interrupted
function ns.ReadMeter(id)
    local taken = MySpells(id, "DamageTaken")
    if not taken then return nil end
    local out = { enemies = {}, mySpells = {}, hidden = 0, unattributed = 0, interrupts = 0 }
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
        elseif isMob == false or (isPet and isMob ~= true) then
            local own = Plain(who.amount)
            local credited = (type(own) == "number" and own > 0 and own <= amount) and own or amount
            out.unattributed = out.unattributed + (amount - credited)
            local e = Enemy(name, Plain(who.unitClassFilename), isPet)
            e.spells[#e.spells + 1] = { id = spell, amount = credited, deadly = Plain(sp.isDeadly) == true or nil,
                shared = credited < amount or nil }
            e.total = e.total + credited
        end
    end

    -- What you did. This also finds enemies who never damaged you.
    for _, raw in ipairs(MySpells(id, "DamageDone") or {}) do
        local sp, who = Details(raw)
        local spell, amount, name = sp and Plain(sp.spellID), sp and Plain(sp.totalAmount), who and Plain(who.unitName)
        if spell and amount and name and name ~= "" and name ~= UnitName("player")
            and Plain(who.isMob) == false and Plain(who.isPet) ~= true then
            Enemy(name, Plain(who.unitClassFilename))
            out.mySpells[#out.mySpells + 1] = { id = spell, amount = amount, target = name }
        end
    end

    -- Damage done to each enemy, and their GUIDs
    local session = Session(id, "EnemyDamageTaken")
    for _, src in ipairs(session and Tbl(session.combatSources) or {}) do
        src = Tbl(src)
        local name = src and Plain(src.name)
        local e = name and byName[name]
        if e then
            e.dealt = Plain(src.totalAmount)
            local guid, class = Plain(src.sourceGUID), Plain(src.classFilename)
            if type(guid) == "string" and guid ~= "" then e.guid = guid end
            if class and class ~= "" then e.class = e.class or class end
        end
    end

    for _, raw in ipairs(MySpells(id, "Interrupts") or {}) do
        local sp = Tbl(raw)
        out.interrupts = out.interrupts + (tonumber(sp and Plain(sp.totalAmount)) or 0)
    end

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
