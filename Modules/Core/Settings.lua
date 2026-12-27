local _, ns = ...

-- Saved variables. NavegaoDB is the account's: the flight times measured on any character (a flight lasts the same
-- for everyone). NavegaoCharDB is the character's: the flight masters it knows, where its hearthstone is bound, the
-- route it is following, where the windows are and its options.
function ns.InitSettings()
    NavegaoDB = NavegaoDB or {}
    NavegaoCharDB = NavegaoCharDB or {}
    NavegaoDB.flightTimes = NavegaoDB.flightTimes or {} -- ["from-to"] = seconds, whole trips as the game flew them
    NavegaoDB.zoneGrid = nil -- a grid of zones a development version kept: no longer used
    NavegaoCharDB.taxiKnown = NavegaoCharDB.taxiKnown or {} -- [nodeID] = true
    NavegaoCharDB.taxiSeen = NavegaoCharDB.taxiSeen or {}   -- [continent] = true: a flight map there was read once
    NavegaoCharDB.stops = NavegaoCharDB.stops or {}         -- the route: { c, x, y, title }, in order
    -- a home learnt up to 0.3.1 could be anywhere (any system message set it): only those marked sure are kept
    if NavegaoCharDB.bind and not NavegaoCharDB.bind.sure then NavegaoCharDB.bind = nil end
    NavegaoCharDB.options = NavegaoCharDB.options or {}
    ns.db, ns.char = NavegaoDB, NavegaoCharDB
end

-- An option with its default: what the character chose, or `default` when it never did.
function ns.Option(key, default)
    local v = ns.char and ns.char.options[key]
    if v == nil then return default end
    return v
end

function ns.SetOption(key, value)
    ns.char.options[key] = value
end
