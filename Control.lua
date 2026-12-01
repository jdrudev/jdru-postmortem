--[[ Jdru Postmortem: Control.lua

Crowd control on you: how many effects, and how long you were under any. The
effect's icon and text are secret, so they're only kept to be drawn.
]]

local _, ns = ...

local Plain, Call, Raw = ns.Plain, ns.Call, ns.Raw

local effects = {} -- { at, icon, text }: icon and text may be secret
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
    local ok = pcall(function()
        minor = Plain(data.displayType) == 0 -- the game's own alert leaves these out
        entry.icon, entry.text = data.iconTexture, data.displayText
    end)
    if not ok then return ns.DiagCount("CC on you (unreadable)") end
    if minor then return end
    effects[#effects + 1] = entry
    ns.DiagCount(ns.IsSecret(entry.icon) and "CC on you (hidden spell)" or "CC on you (readable spell)")
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "LOSS_OF_CONTROL_ADDED", "LOSS_OF_CONTROL_UPDATE", "PLAYER_DEAD")
ev:SetScript("OnEvent", function(_, event, unit, index)
    if event == "LOSS_OF_CONTROL_ADDED" then OnAdded(unit, index) end
    UpdateSpan()
end)

-- The effects on you during a fight, and the seconds you spent under any
function ns.CollectControl(from, to)
    local list, total = {}, 0
    for _, e in ipairs(effects) do
        if e.at >= from - 1 and e.at <= to then
            list[#list + 1] = { t = e.at - from, icon = e.icon, text = e.text }
        end
    end
    for _, s in ipairs(spans) do
        local a, b = math.max(s.from, from - 1), math.min(s.to or to, to)
        if b > a then total = total + (b - a) end
    end
    return list, total
end

-- Forgets what's older than a time
function ns.TrimControl(before)
    while effects[1] and effects[1].at < before do table.remove(effects, 1) end
    while spans[1] and spans[1].to and spans[1].to < before do table.remove(spans, 1) end
end
