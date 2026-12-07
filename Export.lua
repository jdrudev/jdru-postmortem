--[[ Jdru Postmortem: Export.lua

Copies a saved fight as JSON, or as a share string another player can paste into
Import, and the diagnostics report. Only what's saved: hidden spells can't be
exported. An imported fight is shown, never saved: it's gone when its window is.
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
        outcome = recap.outcome, killer = recap.killer, victim = recap.victim, duel = recap.duel, duelWith = recap.duelWith,
        ccEffects = recap.ccCount, ccSeconds = recap.ccSeconds, yourInterrupts = recap.interrupts,
        hiddenHits = recap.hidden, unattributedDamage = recap.unattributed,
        enemies = {}, yourDamage = {}, yourCasts = {}, enemyCasts = {}, interruptsOnYou = {}, lastHits = {},
    }
    for _, e in ipairs(recap.enemies) do
        local x = { name = e.name, class = e.class, level = e.level, race = e.race, pet = e.pet, died = e.dead,
            damageToYou = e.total, damageToThem = e.dealt, yourDamage = e.mine, hits = {}, alsoUsed = {}, gear = e.gear,
            buffsHiddenInCombat = e.buffsHidden, seenNoDamage = e.seen }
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
        out.lastHits[#out.lastHits + 1] = { spellID = h.id, spell = Spell(h.id) or h.name or h.env, source = h.source,
            sourceClass = h.class, sourceKind = h.by, amount = h.amount, overkill = h.overkill, crit = h.crit,
            glancing = h.glancing, crushing = h.crushing, absorbed = h.absorbed, blocked = h.blocked, resisted = h.resisted,
            school = h.school, overTime = h.dot, ranged = h.ranged, environment = h.env, secondsBefore = h.before, hp = h.hp }
    end
    return out
end

function ns.ShowExport(recap)
    if not recap then return ns.Print("no fights to export yet.") end
    ns.ShowCopy("Export fight", Json(Expand(recap), ""))
end

---------------------------------------------------------------------------
-- Share strings: "PM1:" and the recap, packed and then base64, so the text
-- survives chat, Discord and the edit box (no "|", no line breaks). Packed:
--   t / f   true / false
--   d<number>;
--   s<length>:<bytes>
--   { key value key value ... }
-- Reading one never runs it: the parser takes only those, and Clean() keeps
-- only fields of the right type.
---------------------------------------------------------------------------
local PREFIX = "PM1:"
local MAX_TEXT = 400000 -- characters pasted
local MAX_DEPTH = 12
local MAX_NODES = 100000

local function Finite(n) return n == n and n ~= math.huge and n ~= -math.huge end

local function Pack(v, out)
    local kind = type(v)
    if kind == "boolean" then
        out[#out + 1] = v and "t" or "f"
    elseif kind == "number" then
        out[#out + 1] = "d" .. string.format("%.14g", v) .. ";"
    elseif kind == "string" then
        out[#out + 1] = "s" .. #v .. ":" .. v
    elseif kind == "table" then
        out[#out + 1] = "{"
        for k, x in pairs(v) do
            local tk, tx = type(k), type(x)
            local keyOK = tk == "string" or (tk == "number" and Finite(k))
            local valueOK = tx == "string" or tx == "boolean" or tx == "table" or (tx == "number" and Finite(x))
            if keyOK and valueOK then
                Pack(k, out)
                Pack(x, out)
            end
        end
        out[#out + 1] = "}"
    end
end

local function Unpack(s)
    local pos, nodes = 1, 0
    local function Value(depth)
        if depth > MAX_DEPTH then error("too deep") end
        nodes = nodes + 1
        if nodes > MAX_NODES then error("too big") end
        local c = s:sub(pos, pos)
        pos = pos + 1
        if c == "t" then return true end
        if c == "f" then return false end
        if c == "d" then
            local stop = s:find(";", pos, true)
            local n = stop and tonumber(s:sub(pos, stop - 1))
            if not n then error("bad number") end
            pos = stop + 1
            return n
        end
        if c == "s" then
            local len, from = s:match("^(%d+):()", pos)
            len = tonumber(len)
            if not len then error("bad string") end
            local text = s:sub(from, from + len - 1)
            if #text ~= len then error("short string") end
            pos = from + len
            return text
        end
        if c == "{" then
            local t = {}
            while s:sub(pos, pos) ~= "}" do
                if pos > #s then error("unfinished table") end
                local k = Value(depth + 1)
                if type(k) ~= "string" and not (type(k) == "number" and Finite(k)) then error("bad key") end
                t[k] = Value(depth + 1)
            end
            pos = pos + 1
            return t
        end
        error("bad value")
    end
    local v = Value(0)
    if pos ~= #s + 1 then error("text after the end") end
    return v
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_VALUE = {}
for i = 1, 64 do B64_VALUE[B64:sub(i, i)] = i - 1 end

local function Encode(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local d1, d2 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64
        local d3, d4 = math.floor(n / 64) % 64, n % 64
        out[#out + 1] = B64:sub(d1 + 1, d1 + 1) .. B64:sub(d2 + 1, d2 + 1)
            .. (b and B64:sub(d3 + 1, d3 + 1) or "=") .. (c and B64:sub(d4 + 1, d4 + 1) or "=")
    end
    return table.concat(out)
end

local function Decode(s)
    if #s % 4 ~= 0 then error("bad length") end
    local out = {}
    for i = 1, #s, 4 do
        local chunk = s:sub(i, i + 3)
        local pad = chunk:match("=*$")
        if #pad > 2 or (#pad > 0 and i + 3 ~= #s) then error("bad padding") end
        local n = 0
        for j = 1, 4 do
            local ch = chunk:sub(j, j)
            local v = ch == "=" and 0 or B64_VALUE[ch]
            if not v or (ch == "=" and j <= 4 - #pad) then error("bad character") end
            n = n * 64 + v
        end
        local a, b, c = math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
        out[#out + 1] = string.char(a) .. (#pad < 2 and string.char(b) or "") .. (#pad < 1 and string.char(c) or "")
    end
    return table.concat(out)
end

-- What each field may hold. Anything else is dropped. Fields not named here may
-- hold a number, a string or true/false.
local NUMBER, STRING, BOOL, LIST, MAP = "number", "string", "boolean", "list", "map"
local FIELDS = {
    when = NUMBER, duration = NUMBER, myLevel = NUMBER, diedAt = NUMBER, maxHealth = NUMBER,
    ccCount = NUMBER, ccSeconds = NUMBER, interrupts = NUMBER, unattributed = NUMBER,
    t = NUMBER, seq = NUMBER, id = NUMBER, spell = NUMBER, amount = NUMBER, school = NUMBER, dur = NUMBER,
    from = NUMBER, to = NUMBER, before = NUMBER, hp = NUMBER, overkill = NUMBER, enemy = NUMBER,
    total = NUMBER, dealt = NUMBER, level = NUMBER, absorbed = NUMBER, blocked = NUMBER, resisted = NUMBER,
    zone = STRING, outcome = STRING, killer = STRING, victim = STRING, name = STRING, guid = STRING, killerGUID = STRING,
    class = STRING, race = STRING, kind = STRING, action = STRING, source = STRING, type = STRING, partial = STRING,
    by = STRING, env = STRING, duel = STRING, duelWith = STRING,
    pet = BOOL, dead = BOOL, killedByYou = BOOL, buffsHidden = BOOL, crit = BOOL, you = BOOL, bySpell = BOOL,
    glancing = BOOL, crushing = BOOL, dot = BOOL, ranged = BOOL, seen = BOOL,
    enemies = LIST, spells = LIST, mySpells = LIST, mySpellsAll = LIST, myCasts = LIST, casts = LIST,
    deathHits = LIST, cc = LIST, ccSpans = LIST, interrupted = LIST, debuffs = LIST, gear = LIST,
    auras = MAP,
}
-- A number in a recap and true in a cast ("hidden"), or a number on an enemy and
-- true on a debuff ("mine")
local EITHER = { hidden = true, mine = true, shared = true, freed = true }
local NOT_SHARED = { record = true, sample = true, imported = true } -- a made-up fight's, or ours

local ITEM_LINK = "^|c[^|]+|Hitem:[%-%d:]+|h%[[^|%]]+%]|h|r$" -- |cff...| or |cnIQ4:|

local function Scalar(v)
    local kind = type(v)
    if kind == "number" then return Finite(v) and v or nil end
    if kind == "string" then return (v:gsub("|", "/")) end -- no colour codes or links
    if kind == "boolean" then return v end
end

local Clean

-- 1..n, tables only (or strings only, for gear)
local function CleanList(v, key)
    if type(v) ~= "table" then return nil end
    local out = {}
    for _, x in ipairs(v) do
        if key == "gear" then
            if type(x) == "string" and x:match(ITEM_LINK) then out[#out + 1] = x end
        elseif type(x) == "table" then
            out[#out + 1] = Clean(x)
        end
    end
    return out
end

function Clean(t)
    local out = {}
    -- numbered keys are dropped: lists are read by CleanList
    for k, v in pairs(t) do
        if type(k) == "string" and not NOT_SHARED[k] then
            local rule = FIELDS[k]
            if rule == LIST then
                out[k] = CleanList(v, k)
            elseif rule == MAP then -- spell ID -> when it was seen
                if type(v) == "table" then
                    out[k] = {}
                    for id, phase in pairs(v) do
                        if type(id) == "number" and Finite(id) then out[k][id] = Scalar(phase) end
                    end
                end
            elseif rule then
                if type(v) == rule then out[k] = Scalar(v) end
            elseif EITHER[k] then
                if type(v) == "number" or type(v) == "boolean" then out[k] = Scalar(v) end
            elseif type(v) ~= "table" then
                out[k] = Scalar(v)
            end
        end
    end
    -- so they never match your own rivals, while the fight's own parts still match each other
    if out.guid then out.guid = "shared-" .. out.guid end
    if out.killerGUID then out.killerGUID = "shared-" .. out.killerGUID end
    return out
end

-- A recap from a share string, or nil and why not
local function Read(text)
    text = type(text) == "string" and text:gsub("%s", "") or ""
    if text == "" then return nil, "paste a fight first." end
    if #text > MAX_TEXT then return nil, "that's too long to be a fight." end
    if text:sub(1, #PREFIX) ~= PREFIX then return nil, "that isn't a fight from Postmortem." end
    local ok, recap = ns.Try(function() return Unpack(Decode(text:sub(#PREFIX + 1))) end)
    if not ok or type(recap) ~= "table" then return nil, "that fight couldn't be read. Was all of it copied?" end
    recap = Clean(recap)
    if not (recap.enemies and #recap.enemies > 0) then return nil, "that fight has no enemies in it." end
    for _, e in ipairs(recap.enemies) do
        e.name = e.name or "?"
        e.spells = e.spells or {}
    end
    recap.when = recap.when or time()
    recap.duration = recap.duration or 0
    if recap.outcome ~= "died" and recap.outcome ~= "killed" then recap.outcome = "fought" end
    recap.imported = true
    return recap
end

-- The share string for a fight: only what's saved, so not hidden spells
function ns.ShowShare(recap)
    if not recap then return ns.Print("no fight to export.") end
    local out = {}
    Pack(recap, out)
    ns.ShowCopy("Export fight", PREFIX .. Encode(table.concat(out)))
end

-- A box to paste a share string into. The fight opens in its own window and isn't saved.
function ns.ShowImport()
    ns.ShowCopy("Import a fight", "", { "Show fight", function(text)
        local recap, why = Read(text)
        if not recap then return ns.Print(why) end
        ns.HideCopy()
        ns.ShowWindow(recap)
    end })
end

-- What the game let the addon see, to paste into a bug report
function ns.ShowDiag()
    local out, keys = { ns.TITLE .. " " .. tostring(ns.VERSION) .. " diagnostics" }, {}
    local version, build, _, interface = GetBuildInfo()
    out[#out + 1] = string.format("game: %s.%s (interface %s)", tostring(version), tostring(build), tostring(interface))
    out[#out + 1] = "damage meter API: " .. tostring(ns.MeterAvailable())
        .. ", available: " .. tostring(ns.Call(C_DamageMeter and C_DamageMeter.IsDamageMeterAvailable))
        .. ", turned on: " .. tostring(ns.Call(C_CVar and C_CVar.GetCVar, "damageMeterEnabled"))
    out[#out + 1] = "enemy nameplates: " .. tostring(ns.Call(C_CVar and C_CVar.GetCVar, "nameplateShowEnemies"))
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
