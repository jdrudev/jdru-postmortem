--[[ Jdru Postmortem: Enemies.lua

What can be read about enemy players from their units: level, race, buffs just
before and after the fight, and worn items if the game lets you inspect them.
]]

local _, ns = ...

local Plain, Tbl, Call, Raw = ns.Plain, ns.Tbl, ns.Call, ns.Raw

local UNITS = { "target", "focus", "mouseover" }
for i = 1, 40 do UNITS[#UNITS + 1] = "nameplate" .. i end

function ns.NewSnapshot() return { info = {}, auras = {}, debuffs = {}, byName = {} } end

-- "Name-Realm" and "Name Realm" -> "Name"
function ns.ShortName(name) return type(name) == "string" and name:match("^[^%s%-]+") or nil end

local function ReadAuras(unit, filter, onEach)
    for i = 1, 40 do
        local aura = Tbl(Raw(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex, unit, i, filter))
        if not aura then return end
        local id = Plain(aura.spellId)
        if id then onEach(id, aura) end
    end
end

-- phase is "start" or "after"
function ns.TakeSnapshot(snap, phase)
    local seen = {}
    for _, u in ipairs(UNITS) do
        local guid = Call(UnitExists, u) and Call(UnitIsPlayer, u) and Call(UnitGUID, u)
        -- after a duel they can't be attacked any more, but they were seen at the start
        if type(guid) == "string" and not seen[guid] and (snap.info[guid] or Call(UnitCanAttack, "player", u)) then
            seen[guid] = true
            local info = snap.info[guid] or {}
            snap.info[guid] = info
            local level, race = Call(UnitLevel, u), Call(UnitRace, u)
            -- the level they were when first seen in this fight: it's what a kill is judged by
            if not info.level and type(level) == "number" and level > 0 then info.level = level end
            if type(race) == "string" and race ~= "" then info.race = race end
            local short = ns.ShortName(Call(UnitName, u))
            if short then
                local prev = snap.byName[short]
                snap.byName[short] = (prev == nil or prev == guid) and guid or false -- false: two share it
            end
            local mine = snap.auras[guid] or {}
            snap.auras[guid] = mine
            ReadAuras(u, "HELPFUL", function(id, aura)
                local dur = Plain(aura.duration)
                -- class abilities and short buffs like potions; not food, elixirs or mounts
                if not mine[id] and (ns.FindAbility(id) or (type(dur) == "number" and dur > 0 and dur <= 180)) then
                    mine[id] = phase
                    ns.Diag("enemy buffs readable (" .. phase .. ")", "yes")
                end
            end)
        end
    end
    if phase ~= "after" then return end
    local me = UnitGUID("player")
    ReadAuras("player", "HARMFUL", function(id, aura)
        for _, d in ipairs(snap.debuffs) do
            if d.id == id then return end
        end
        local src = Plain(aura.sourceUnit)
        local guid = src and Call(UnitIsPlayer, src) and Call(UnitGUID, src) or nil
        if guid ~= me and (guid or ns.FindAbility(id)) then snap.debuffs[#snap.debuffs + 1] = { id = id, source = guid } end
    end)
end

-- An enemy player's level as a snapshot has it, else read now from any unit that is
-- them (and kept in the snapshot). nil if it can't be read, or shows as "??".
function ns.LevelOf(snap, guid)
    local info = snap and snap.info[guid]
    if info and info.level then return info.level end
    for _, u in ipairs(UNITS) do
        if Call(UnitGUID, u) == guid then
            local level = Call(UnitLevel, u)
            if type(level) == "number" and level > 0 then
                if snap then
                    snap.info[guid] = info or {}
                    snap.info[guid].level = level
                end
                return level
            end
        end
    end
end

-- Copies a snapshot onto the recap's enemies. Safe to call again.
function ns.AttachSnapshot(recap, snap)
    local only = #recap.enemies == 1
    for _, e in ipairs(recap.enemies) do
        if not e.pet then
            e.guid = e.guid or snap.byName[ns.ShortName(e.name) or ""] or nil
            local info = e.guid and snap.info[e.guid]
            if info then e.level, e.race = e.level or info.level, info.race or e.race end -- the first level seen
            e.auras = e.guid and snap.auras[e.guid] or e.auras
            local debuffs = {}
            for _, d in ipairs(snap.debuffs) do
                if (d.source and d.source == e.guid) or (not d.source and only) then
                    debuffs[#debuffs + 1] = { id = d.id, mine = d.source ~= nil or nil }
                end
            end
            e.debuffs = #debuffs > 0 and debuffs or nil
        end
    end
end

---------------------------------------------------------------------------
-- Worn items: only if the game lets you inspect your target after the fight,
-- which in practice means your own faction (duels)
---------------------------------------------------------------------------
local waiting -- { recap, enemy }

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "INSPECT_READY")
ev:SetScript("OnEvent", function(_, _, guid)
    local w = waiting
    if not w or Plain(guid) ~= w.enemy.guid then return end
    waiting = nil
    if Call(UnitGUID, "target") ~= w.enemy.guid then return end
    local gear = {}
    for slot = 1, 18 do
        local link = slot ~= 4 and Call(GetInventoryItemLink, "target", slot) -- 4 is the shirt
        if type(link) == "string" then gear[#gear + 1] = link end
    end
    if #gear > 0 then
        w.enemy.gear = gear
        ns.Diag("enemy gear readable", "yes")
        ns.RefreshWindow(w.recap)
    end
    if not (InspectFrame and InspectFrame:IsShown()) and ClearInspectPlayer then ns.Try(ClearInspectPlayer) end
end)

function ns.RequestGear(recap)
    if InspectFrame and InspectFrame:IsShown() then return end -- don't disturb your own inspecting
    local guid = Call(UnitGUID, "target")
    if type(guid) ~= "string" or InCombatLockdown() then return end
    for _, e in ipairs(recap.enemies) do
        if e.guid == guid then
            if Call(CanInspect, "target") ~= true then return end
            waiting = { recap = recap, enemy = e }
            ns.Try(NotifyInspect, "target")
            return
        end
    end
end
