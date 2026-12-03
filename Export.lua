--[[ Jdru Postmortem: Export.lua

Copies a saved fight as JSON, and the diagnostics report. Only what's saved:
hidden spells can't be exported.
]]

local _, ns = ...

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function Quote(v)
    return '"' .. tostring(v):gsub('[%c"\\]', function(c)
        return ESCAPES[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

-- Is every key 1..n? A table with [1] and named keys too isn't a list, or the named
-- keys would be lost from the export.
local function IsList(v)
    if v[1] == nil then return false end
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    return n == #v
end

-- Lists (including empty tables) become arrays, other tables objects with sorted keys
local function Json(v, pad)
    if v == nil then return "null" end
    if type(v) == "boolean" then return tostring(v) end
    if type(v) == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "null" end
        if v == math.floor(v) then return string.format("%.0f", v) end
        return string.format("%.2f", v)
    end
    if type(v) ~= "table" then return Quote(v) end
    local inner, parts = pad .. "  ", {}
    if next(v) == nil or IsList(v) then
        for _, x in ipairs(v) do parts[#parts + 1] = inner .. Json(x, inner) end
        if #parts == 0 then return "[]" end
        return "[\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do parts[#parts + 1] = inner .. Quote(k) .. ": " .. Json(v[k], inner) end
    return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
end

local function Spell(id) return id and ns.SpellName(id) or nil end
local function Role(id) return id and ns.ROLE_NAME[(ns.SpellRole(id))] or nil end

-- A recap with spell names and roles filled in
local function Expand(recap)
    local out = {
        when = date("%Y-%m-%d %H:%M:%S", recap.when), zone = recap.zone, duration = recap.duration, yourLevel = recap.myLevel,
        outcome = recap.outcome, killer = recap.killer, victim = recap.victim,
        ccEffects = recap.ccCount, ccSeconds = recap.ccSeconds, yourInterrupts = recap.interrupts,
        hiddenHits = recap.hidden, unattributedDamage = recap.unattributed,
        enemies = {}, yourDamage = {}, yourCasts = {}, enemyCasts = {}, interruptsOnYou = {}, lastHits = {},
    }
    for _, e in ipairs(recap.enemies) do
        local x = { name = e.name, class = e.class, level = e.level, race = e.race, pet = e.pet, died = e.dead,
            damageToYou = e.total, damageToThem = e.dealt, yourDamage = e.mine, hits = {}, alsoUsed = {}, gear = e.gear,
            buffsHiddenInCombat = e.buffsHidden }
        for _, sp in ipairs(e.spells) do
            x.hits[#x.hits + 1] = { spellID = sp.id, spell = Spell(sp.id), role = Role(sp.id), amount = sp.amount, othersToo = sp.shared }
        end
        for _, u in ipairs(ns.AlsoUsed(e)) do
            x.alsoUsed[#x.alsoUsed + 1] = { spellID = u.id, spell = Spell(u.id), role = Role(u.id), reason = u.why }
        end
        out.enemies[#out.enemies + 1] = x
    end
    for _, sp in ipairs(recap.mySpells or {}) do
        out.yourDamage[#out.yourDamage + 1] = { spellID = sp.id, spell = Spell(sp.id), amount = sp.amount }
    end
    for _, c in ipairs(recap.myCasts or {}) do
        out.yourCasts[#out.yourCasts + 1] = { at = c.t, spellID = c.spell, spell = Spell(c.spell) }
    end
    for _, c in ipairs(recap.casts or {}) do
        if c.kind == "avoid" then -- an attack that didn't land, on them or on you
            local a = ns.AVOIDED[c.action]
            local text = a and (c.you and a.you or string.format(a.named, ns.ShortName(c.name) or "them"))
            out.enemyCasts[#out.enemyCasts + 1] = { at = c.t, on = c.you and "you" or c.name, kind = "avoid",
                result = text or c.action, spell = c.bySpell }
        elseif c.kind == "hitThem" or c.kind == "struck" then -- the game hides the spell and the amount
            out.enemyCasts[#out.enemyCasts + 1] = { at = c.t, on = c.kind == "struck" and "you" or c.name, kind = "hit",
                school = c.school, crit = c.crit, partly = c.partial }
        else
            out.enemyCasts[#out.enemyCasts + 1] = { at = c.t, by = c.name, kind = c.kind or "cast", spellID = c.spell, spell = Spell(c.spell) or "hidden" }
        end
    end
    for _, s in ipairs(recap.interrupted or {}) do
        local e = recap.enemies[s.enemy]
        out.interruptsOnYou[#out.interruptsOnYou + 1] = { at = s.t, spellID = s.id, spell = Spell(s.id), by = e and e.name }
    end
    for _, h in ipairs(recap.deathHits or {}) do
        out.lastHits[#out.lastHits + 1] = { spellID = h.id, spell = Spell(h.id) or h.name, source = h.source, amount = h.amount,
            secondsBefore = h.before, hp = h.hp }
    end
    return out
end

function ns.ShowExport(recap)
    if not recap then return ns.Print("no fights to export yet.") end
    ns.ShowCopy("Export fight", Json(Expand(recap), ""))
end

-- What the game let the addon see, to paste into a bug report
function ns.ShowDiag()
    local out, keys = { ns.TITLE .. " " .. tostring(ns.VERSION) .. " diagnostics" }, {}
    local version, build, _, interface = GetBuildInfo()
    out[#out + 1] = string.format("game: %s.%s (interface %s)", tostring(version), tostring(build), tostring(interface))
    out[#out + 1] = "damage meter API: " .. tostring(ns.MeterAvailable())
        .. ", available: " .. tostring(ns.Call(C_DamageMeter and C_DamageMeter.IsDamageMeterAvailable))
        .. ", turned on: " .. tostring(ns.Call(C_CVar and C_CVar.GetCVar, "damageMeterEnabled"))
    out[#out + 1] = "secret values in this game: " .. tostring(ns.Call(C_Secrets and C_Secrets.HasSecretRestrictions))
    out[#out + 1] = "ClassCodex: " .. tostring(ns.HasCodex())
    out[#out + 1] = "saved fights: " .. #ns.db.recaps
    out[#out + 1] = ""
    for k in pairs(ns.db.diag) do
        if k ~= "build" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    for _, k in ipairs(keys) do out[#out + 1] = k .. ": " .. tostring(ns.db.diag[k]) end
    if #keys == 0 then out[#out + 1] = "Nothing yet: fight an enemy player first." end
    out[#out + 1] = ""
    out[#out + 1] = "Last fights read, newest first:"
    for _, a in ipairs(ns.db.attempts) do out[#out + 1] = a end
    ns.ShowCopy("Diagnostics", table.concat(out, "\n"))
end
