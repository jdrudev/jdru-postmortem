--[[ Jdru Postmortem: Control.lua

Crowd control on you: which effects, and when you were under any. An effect's icon
and text are secret, so they're only kept to be drawn. Its type, length and spell are
saved if the game lets them be read.
]]

local _, ns = ...

local Plain, Call, Raw = ns.Plain, ns.Call, ns.Raw

local effects = {} -- { at, icon, text, drawable, type, len, spell }: icon and text may be secret, the rest never
local spans = {}   -- { from, to }: to is nil while it lasts

local function UpdateSpan()
    local n = Call(C_LossOfControl and C_LossOfControl.GetActiveLossOfControlDataCount)
    if type(n) ~= "number" then return end
    local last = spans[#spans]
    local open = last ~= nil and last.to == nil
    if n > 0 and not open then
        spans[#spans + 1] = { from = GetTime() }
    elseif n == 0 and open then
        last.to = GetTime()
    end
end

local function OnAdded(unit, index)
    if Plain(unit) ~= "player" or type(Plain(index)) ~= "number" then return end
    local data = Raw(C_LossOfControl and C_LossOfControl.GetActiveLossOfControlData, index)
    if type(data) ~= "table" then return end
    local entry = { at = GetTime() }
    -- the fields may be secret, and so may the table itself
    local minor = false
    local ok = ns.Try(function()
        minor = Plain(data.displayType) == 0 -- the game's own alert leaves these out
        entry.icon, entry.text = data.iconTexture, data.displayText
        entry.type, entry.len, entry.spell = Plain(data.locType), Plain(data.duration), Plain(data.spellID)
    end)
    if minor then return end
    entry.drawable = ok -- the icon and text can't be tested themselves
    if type(entry.type) ~= "string" then entry.type = nil end
    if type(entry.len) ~= "number" or entry.len <= 0 then entry.len = nil end
    if type(entry.spell) ~= "number" or entry.spell <= 0 then entry.spell = nil end
    effects[#effects + 1] = entry
    if not ok then return ns.DiagCount("CC on you (unreadable)") end
    ns.DiagCount(ns.IsSecret(entry.icon) and "CC on you (hidden spell)" or "CC on you (readable spell)")
    ns.Diag("CC type readable", entry.type or "no")
    ns.Diag("CC length readable", entry.len and "yes" or "no")
    ns.Diag("CC spell ID readable", entry.spell and "yes" or "no")
end
local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "LOSS_OF_CONTROL_ADDED", "LOSS_OF_CONTROL_UPDATE", "PLAYER_DEAD")
ev:SetScript("OnEvent", function(_, event, unit, index)
    if event == "LOSS_OF_CONTROL_ADDED" then OnAdded(unit, index) end
    UpdateSpan()
end)

-- The effects on you during a fight, the seconds you spent under any, and when:
-- { from, to, freed }. dur is how long until you were free, on a spell's first effect.
function ns.CollectControl(from, to)
    local list, total, when = {}, 0, {}
    for _, e in ipairs(effects) do
        if e.at >= from - 1 and e.at <= to then
            list[#list + 1] = { t = e.at - from, icon = e.icon, text = e.text, drawable = e.drawable, type = e.type, spell = e.spell, dur = e.len }
        end
    end
    for _, s in ipairs(spans) do
        local a, b = math.max(s.from, from - 1), math.min(s.to or to, to)
        if b > a then
            total = total + (b - a)
            when[#when + 1] = { from = a - from, to = b - from, freed = s.to ~= nil and s.to < to or nil }
            local first
            for _, c in ipairs(list) do
                local at = c.t + from
                if not first and at >= s.from - 0.2 and at <= (s.to or to) + 0.2 then first = c end
            end
            if first then
                first.dur = b - a
            else
                list[#list + 1] = { t = a - from, dur = b - a } -- the game gave no details
            end
        end
    end
    return list, total, when
end
-- Forgets what's older than a time
function ns.TrimControl(before)
    while effects[1] and effects[1].at < before do table.remove(effects, 1) end
    while spans[1] and spans[1].to and spans[1].to < before do table.remove(spans, 1) end
end
