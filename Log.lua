--[[ Jdru Postmortem: Log.lua

The game's own combat log, filtered. Addons can't read log entries, but the
game can be asked to filter its log, and sends the finished lines. Those are
protected text: they can be shown, not searched, compared or saved.

One load: set a filter, ask for a refilter, collect the lines that arrive
(newest first, about one per frame), then put the chat tab's filter back.
]]

local addonName, ns = ...

local Plain, Call = ns.Plain, ns.Call
local TIMEOUT = 20 -- seconds

local DAMAGE = { "SWING_DAMAGE", "RANGE_DAMAGE", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "SPELL_BUILDING_DAMAGE", "DAMAGE_SHIELD", "DAMAGE_SPLIT" }

-- "chat" shows whatever the chat tab's filter is, and changes nothing.
ns.LOG_FILTERS = {
    { key = "chat",      name = "As in chat" },
    { key = "all",       name = "Everything",     both = true },
    { key = "damage",    name = "Damage",         both = true, events = DAMAGE },
    { key = "heals",     name = "Heals",          events = { "SPELL_HEAL", "SPELL_PERIODIC_HEAL", "SPELL_ABSORBED" } },
    { key = "casts",     name = "Casts",          events = { "SPELL_CAST_START", "SPELL_CAST_SUCCESS", "SPELL_CAST_FAILED" } },
    { key = "interrupt", name = "Interrupts",     events = { "SPELL_INTERRUPT", "SPELL_DISPEL", "SPELL_STOLEN" } },
    { key = "buffs",     name = "Buffs, potions", events = { "SPELL_AURA_APPLIED", "SPELL_AURA_REFRESH" }, hideDebuffs = true },
    { key = "debuffs",   name = "CC, debuffs",    events = { "SPELL_AURA_APPLIED", "SPELL_AURA_REFRESH" }, hideBuffs = true },
}

local pending -- { recap, key, lines, done, started, filtered }
local frame = CreateFrame("Frame")

local function Definition(key)
    for _, d in ipairs(ns.LOG_FILTERS) do
        if d.key == key then return d end
    end
end

-- A copy of the game's default filter, narrowed to these events and enemies
local function BuildSettings(recap, def)
    if not (DEFAULT_COMBATLOG_FILTER_TEMPLATE and CopyTable and COMBATLOG_FILTER_HOSTILE_PLAYERS) then return nil end
    local s = CopyTable(DEFAULT_COMBATLOG_FILTER_TEMPLATE)
    s.settings.timestamp = "%H:%M:%S "
    s.settings.fullText = true
    s.settings.hideBuffs = def.hideBuffs or false
    s.settings.hideDebuffs = def.hideDebuffs or false

    local events = {}
    if def.events then
        for _, e in ipairs(def.events) do events[e] = true end
    else
        for e in pairs(s.filters[1].eventList) do events[e] = true end
    end
    -- a filter per enemy whose ID is known, else all hostile players
    local who = {}
    for _, e in ipairs(recap.enemies) do
        if e.guid then who[#who + 1] = e.guid end
    end
    if #who == 0 then who[1] = COMBATLOG_FILTER_HOSTILE_PLAYERS end
    s.filters = {}
    for _, w in ipairs(who) do
        s.filters[#s.filters + 1] = { eventList = events, sourceFlags = { [w] = true } }
        if def.both then s.filters[#s.filters + 1] = { eventList = events, destFlags = { [w] = true } } end
    end
    return s
end

-- Puts the chat tab's own filter back
local function Restore()
    if Blizzard_CombatLog_CurrentSettings then pcall(C_CombatLog.ApplyFilterSettings, Blizzard_CombatLog_CurrentSettings) end
    -- the tab refilters itself when it's next shown
    if COMBATLOG and COMBATLOG:IsShown() then pcall(C_CombatLog.RefilterEntries) end
end

local function Finish(problem)
    local p = pending
    if not p then return end
    pending = nil
    frame:UnregisterEvent("COMBAT_LOG_MESSAGE")
    if p.filtered then Restore() end
    if not problem then ns.Diag("log lines (" .. p.key .. ")", #p.lines) end
    p.done(not problem and p.lines or nil, problem)
end

frame:SetScript("OnEvent", function(_, event, a, b, c, d, order)
    if event == "COMBAT_LOG_MESSAGE" then
        -- lines for new events arrive here too; only the refiltered ones count
        local oldest = Enum.CombatLogMessageOrder and Enum.CombatLogMessageOrder.Oldest or 1
        if pending and Plain(order) == oldest then pending.lines[#pending.lines + 1] = { a, b, c, d } end
    elseif pending and Plain(a) == addonName then -- ADDON_ACTION_FORBIDDEN, ADDON_ACTION_BLOCKED
        local what = tostring(Plain(b))
        ns.Diag("log blocked by the game", what)
        if pending.filtered then
            ns.Diag("log filters", "blocked")
            pending.filtered = nil
            Finish("The game doesn't let addons filter its combat log. \"As in chat\" may still work.")
        else
            Finish("The game doesn't let addons show its combat log.")
        end
    end
end)
ns.RegisterEvents(frame, "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED")

if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("OnCombatLogRefilterStarted", function()
        if pending then
            pending.started = true
            wipe(pending.lines)
        end
    end, frame)
    EventRegistry:RegisterCallback("OnCombatLogRefilterFinished", function()
        if pending and pending.started then Finish() end
    end, frame)
end

-- Were filters refused on this game build? Then they aren't tried again.
function ns.LogFiltersBlocked() return ns.db.diag["log filters"] == "blocked" end

-- Seconds the game keeps log entries
function ns.LogRetention()
    local n = Call(C_CombatLog and C_CombatLog.GetEntryRetentionTime)
    return type(n) == "number" and n > 0 and n or 300
end

-- Loads lines for a recap. done(lines) gets { text, r, g, b }, newest first;
-- done(nil, problem) when it can't be done.
function ns.LoadLog(recap, key, done)
    if pending then return done(nil, "Still loading. Try again in a moment.") end
    if not (C_CombatLog and C_CombatLog.RefilterEntries and C_CombatLog.ApplyFilterSettings) then
        return done(nil, "This game version has no combat log for addons.")
    end
    if InCombatLockdown() then return done(nil, "The log can't be loaded in combat. Try again when it ends.") end
    if key ~= "chat" and ns.LogFiltersBlocked() then
        return done(nil, "The game doesn't let addons filter its combat log. \"As in chat\" may still work.")
    end
    ns.Diag("log restricted here", tostring(Call(C_CombatLog.IsCombatLogRestricted)))

    local def = Definition(key)
    local p = { recap = recap, key = key, lines = {}, done = done }
    pending = p
    local ok = pcall(frame.RegisterEvent, frame, "COMBAT_LOG_MESSAGE")
    if not ok or pending ~= p then return Finish("The game doesn't let addons show its combat log.") end

    if key ~= "chat" then
        local settings = BuildSettings(recap, def)
        if not settings then return Finish("The game's combat log isn't loaded.") end
        p.filtered = true
        local applied, err = pcall(C_CombatLog.ApplyFilterSettings, settings)
        if pending ~= p then return end -- blocked: already reported
        if not applied then
            ns.Diag("log filter error", tostring(err):sub(1, 160))
            return Finish("The filter couldn't be set: " .. tostring(err):sub(1, 120))
        end
        ns.Diag("log filters", "accepted")
    end
    local asked, err = pcall(C_CombatLog.RefilterEntries)
    if pending ~= p then return end
    if not asked then
        ns.Diag("log refilter error", tostring(err):sub(1, 160))
        return Finish("The log couldn't be loaded: " .. tostring(err):sub(1, 120))
    end
    C_Timer.After(TIMEOUT, function()
        if pending == p then Finish(not p.started and "The game didn't answer." or nil) end
    end)
end
