--[[ Jdru Postmortem: Spells.lua

Spell names and icons, and what each spell is for. Roles come from
Data/Abilities.lua, a copy of ClassCodex's file.
]]

local _, ns = ...

local ROLES = {
    { key = "core",      name = "Core damage" },
    { key = "bigcd",     name = "Big cooldown" },
    { key = "cc",        name = "Crowd control" },
    { key = "interrupt", name = "Interrupt" },
    { key = "healing",   name = "Healing" },
    { key = "defensive", name = "Defensive" },
    { key = "mobility",  name = "Mobility" },
    { key = "utility",   name = "Utility" },
    { key = "melee",     name = "Auto attack" },
    { key = "item",      name = "Item or proc" },
}
ns.ROLE_NAME = {}
for _, r in ipairs(ROLES) do ns.ROLE_NAME[r.key] = r.name end

local AUTO = { [1] = true, [6603] = true, [75] = true, [5019] = true } -- swing, Auto Attack, Auto Shot, Shoot

-- Damage that comes from a separate triggered spell -> first rank of its ability
local PROC_OF = {
    [19975] = 16689, [19974] = 16689, [19973] = 16689, -- Nature's Grasp roots
    [19972] = 16689, [19971] = 16689, [19970] = 16689,
}

-- What an enemy must have used for a spell to hit you, by first-rank ID
local IMPLIES = {
    [1082] = { 768 }, [1822] = { 768 }, [1079] = { 768 }, [5221] = { 768 }, [1328618] = { 768 }, -- Claw, Rake, Rip, Shred, Ferocious Bite: Cat Form
    [6785] = { 768, 5215 }, [9005] = { 768, 5215 },            -- Ravage, Pounce: Cat Form + Prowl
    [6807] = { 5487 }, [779] = { 5487 }, [5211] = { 5487 },    -- Maul, Swipe, Bash: Bear Form
    [8676] = { 1784 }, [703] = { 1784 },                       -- Ambush, Garrote: Stealth
    [7384] = { 2457 },                                         -- Overpower: Battle Stance
    [1680] = { 2458 }, [20252] = { 2458 }, [6552] = { 2458 },  -- Whirlwind, Intercept, Pummel: Berserker Stance
    [6572] = { 71 },                                           -- Revenge: Defensive Stance
}

local function Set(...)
    local t = {}
    for i = 1, select("#", ...) do t[(select(i, ...))] = true end
    return t
end

-- Common consumables, by the spell they cast or the buff they leave
local BANDAGE = Set(746, 1159, 3267, 3268, 7926, 7927, 10838, 10839, 18608, 18610)
local POTION = Set(439, 440, 441, 2024, 4042, 17534, 437, 438, 2023, 11903, 17530, 17531, -- healing, mana
    6615, 24364, 2379, 3169, 3680, 11392, 6612, 6613, 17528, 4941, 17540, 11359, 17624,    -- free action, swiftness, invulnerability...
    17543, 17544, 17545, 17546, 17548, 17549)                                             -- greater protection
local BUFF_TAG = { defensive = "defensive", bigcd = "cooldown", healing = "heal" }

-- What a buff or cast is, for a tag: "defensive", "potion"... or nil
function ns.BuffTag(id)
    if BANDAGE[id] then return "bandage" end
    if POTION[id] then return "potion" end
    local _, s = ns.FindAbility(id)
    return s and BUFF_TAG[s.role] or nil
end

function ns.SpellName(id)
    return ns.Call(C_Spell and C_Spell.GetSpellName, id) or ("Spell " .. tostring(id))
end

function ns.SpellIcon(id)
    return ns.Call(C_Spell and C_Spell.GetSpellTexture, id) or ns.UNKNOWN_ICON
end

local rankIndex

-- Any rank's spell ID -> class, ability entry; nil if no class has it
function ns.FindAbility(id)
    if not rankIndex then
        rankIndex = {}
        for class, tabs in pairs(ns.Abilities) do
            for _, tab in ipairs(tabs) do
                for _, s in ipairs(tab.spells) do
                    for i = 1, #s[1], 2 do
                        rankIndex[s[1][i]] = rankIndex[s[1][i]] or { class, s }
                    end
                end
            end
        end
    end
    local hit = id and rankIndex[id]
    if hit then return hit[1], hit[2] end
end

-- Role key of a spell, and the class it belongs to (or nil)
function ns.SpellRole(id)
    if AUTO[id] then return "melee" end
    local class, s = ns.FindAbility(PROC_OF[id] or id)
    if not class then return "item" end
    return ns.ROLE_NAME[s.role] and s.role or "utility", class
end

-- What an enemy used besides their hits: forms and stances the hits need, and
-- buffs and debuffs readable around the fight. List of { id, role, why }.
function ns.AlsoUsed(e)
    local out, seen = {}, {}
    local function key(id)
        local _, s = ns.FindAbility(id)
        return s and s[1][1] or id, s
    end
    local function add(id, why, exact)
        local k, s = key(id)
        if seen[k] then return end
        seen[k] = true
        local show = (exact or not s) and id or s[1][#s[1] - 1]
        out[#out + 1] = { id = show, role = (ns.SpellRole(show)), why = why }
    end
    for _, sp in ipairs(e.spells) do
        local k = key(sp.id)
        seen[k] = true
    end
    for _, sp in ipairs(e.spells) do
        local name = ns.SpellName(sp.id)
        if PROC_OF[sp.id] then add(PROC_OF[sp.id], name .. " hit you, which only it triggers.") end
        local _, s = ns.FindAbility(sp.id)
        for _, implied in ipairs(s and IMPLIES[s[1][1]] or {}) do
            add(implied, name .. " hit you, which needs it.")
        end
    end
    local ids = {}
    for id in pairs(e.auras or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        add(id, e.auras[id] == "start" and "It was on them when the fight started. A friend may have cast it."
            or "It was on them right after the fight. A friend may have cast it.", true)
    end
    for _, d in ipairs(e.debuffs or {}) do
        add(d.id, d.mine and "They put it on you; it was still there after the fight."
            or "It was on you after the fight, and they were the only enemy player.", true)
    end
    return out
end

---------------------------------------------------------------------------
-- More info in ClassCodex, when it's installed. It has no public functions, so
-- this goes through its /codex command, which takes a class.
---------------------------------------------------------------------------
function ns.HasCodex() return type(SlashCmdList.JDRUCLASSCODEX) == "function" end

function ns.OpenCodex(class)
    if not (class and ns.HasCodex()) then return end
    local ok, err = pcall(SlashCmdList.JDRUCLASSCODEX, class:lower())
    if not ok then ns.Print("couldn't open ClassCodex: " .. tostring(err)) end
end

function ns.LinkSpell(id)
    local link = ns.Call(C_Spell and C_Spell.GetSpellLink, id)
    if not link or (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) then return end
    if ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
end
