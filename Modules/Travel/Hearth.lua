local _, ns = ...

-- The hearthstone: a way home when it is off cooldown. The game only says the name of the place it is bound to
-- (GetBindLocation), so where that is gets learnt: where the player stands when the game announces a new home (by
-- the innkeeper), or where the hearthstone just took them. Until then, the flight master of the town
-- with that name stands in for it.

local HEARTHSTONE, HEARTH_SPELL = 6948, 8690
ns.HEARTH_TIME = 20 -- the cast and the loading screen

local function bindName()
    return GetBindLocation and GetBindLocation() or nil
end

-- The flight master of the town with that name ("Orgrimmar" for "Orgrimmar, Durotar"): close enough to its inn.
local function townPoint(name)
    for id, n in pairs(ns.TAXI_NODES or {}) do
        if ns.TaxiUsable(id) and ns.TaxiName(id):match("^[^,]+") == name then
            return ns.Point(n[1], n[2], n[3], name)
        end
    end
end

-- Where the hearthstone takes the character, when that is known for its current home.
function ns.HearthPoint()
    local name = bindName()
    if not (ns.char and name) then return nil end
    local bind = ns.char.bind
    if bind and bind.name == name then return ns.Point(bind.c, bind.x, bind.y, name) end
    return townPoint(name)
end

local function cooldownLeft()
    local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not f then return 0 end
    local start, duration = f(HEARTHSTONE)
    if not start or start == 0 or not duration then return 0 end
    return math.max(0, start + duration - GetTime())
end

-- When it was last used (GetTime): right after the loading screen the game can still tell no cooldown, and a plan
-- made then would use it again.
local usedAt
local JUST_USED = 120

-- The hearthstone can be used now (in the bags and off cooldown).
function ns.HearthReady()
    if GetItemCount and GetItemCount(HEARTHSTONE) == 0 then return false end
    if usedAt and GetTime() - usedAt < JUST_USED then return false end
    return cooldownLeft() == 0
end

local function remember()
    local p, name = ns.PlayerPoint(), bindName()
    if not (p and name) then return end
    ns.char.bind = { c = p.c, x = p.x, y = p.y, name = name, sure = true }
    if ns.Route_Replan then ns.Route_Replan() end
end

-- Whether a system message is the game's "X is now your home.", in the client's language.
local function isNewHome(text)
    text = ns.Plain(text)
    if not (text and ERR_DEATHBIND_SUCCESS_S) then return false end
    local before, after = ERR_DEATHBIND_SUCCESS_S:match("^(.-)%%[%d$]*s(.*)$")
    return before ~= nil and #text > #before + #after
        and text:sub(1, #before) == before and text:sub(#text - #after + 1) == after
end

-- A new home: the player is by the innkeeper. Any other system message says nothing about where home is (taking
-- them all for it put home wherever the first one came). A moment later, for GetBindLocation to be up to date.
function ns.Hearth_SystemMessage(text)
    if isNewHome(text) then C_Timer.After(1, remember) end
end

local MOVED_YARDS = 100
local hearthed = false
function ns.Hearth_SpellSucceeded(unit, spellID)
    if unit == "player" and spellID == HEARTH_SPELL then
        hearthed, usedAt = true, GetTime()
        local from = ns.PlayerPoint()
        -- without a loading screen; still where it was cast, the jump is yet to come (or was no jump)
        C_Timer.After(3, function()
            local at = ns.PlayerPoint()
            if hearthed and from and at and (ns.Distance(from, at) or math.huge) > MOVED_YARDS then
                hearthed = false
                remember()
            end
        end)
    end
end

-- After a loading screen: if the hearthstone was what brought the player here, here is home.
function ns.Hearth_EnteredWorld()
    if hearthed then
        hearthed = false
        if GetTime() - usedAt < JUST_USED then C_Timer.After(1, remember) end
    end
end
