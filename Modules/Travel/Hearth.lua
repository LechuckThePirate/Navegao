local _, ns = ...

-- The hearthstone: a way home when it is off cooldown. The game only says the name of the place it is bound to
-- (GetBindLocation), so where that is gets learnt: where the player stands when the game announces a new home (by
-- the innkeeper), or where the hearthstone just took them.

local HEARTHSTONE, HEARTH_SPELL = 6948, 8690
ns.HEARTH_TIME = 20 -- the cast and the loading screen

local function bindName()
    return GetBindLocation and GetBindLocation() or nil
end

-- Where the hearthstone takes the character, when that is known for its current home.
function ns.HearthPoint()
    local bind = ns.char and ns.char.bind
    if not bind or bind.name ~= bindName() then return nil end
    return ns.Point(bind.c, bind.x, bind.y, bind.name)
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
    ns.char.bind = { c = p.c, x = p.x, y = p.y, name = name }
    if ns.Route_Replan then ns.Route_Replan() end
end

-- A system message: the one that says "X is now your home" changes the bind's name; the player is by the innkeeper.
function ns.Hearth_SystemMessage()
    local name = bindName()
    if name and not (ns.char.bind and ns.char.bind.name == name) then remember() end
end

local hearthed = false
function ns.Hearth_SpellSucceeded(unit, spellID)
    if unit == "player" and spellID == HEARTH_SPELL then
        hearthed, usedAt = true, GetTime()
        C_Timer.After(3, function()
            if hearthed then hearthed = false; remember() end
        end)
    end
end

-- After a loading screen: if the hearthstone was what brought the player here, here is home.
function ns.Hearth_EnteredWorld()
    if hearthed then
        hearthed = false
        C_Timer.After(1, remember)
    end
end
