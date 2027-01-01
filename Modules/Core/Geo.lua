local _, ns = ...

-- Places. A point is { c = continent, x = north, y = west, title = text }: the world's own coordinates (yards),
-- as UnitPosition and the client's flight tables give them, so a stop stays put whatever map it was picked on.
-- Continents are the world map ids of the game's flight tables: 0 the Eastern Kingdoms, 1 Kalimdor.

local YARD = 0.9144

function ns.Point(c, x, y, title)
    return { c = c, x = x, y = y, title = title }
end

-- A spot on a map (0-1 coordinates, like the game's maps) as a point; nil where the client can't place it.
function ns.PointFromMap(mapID, mx, my, title)
    if not (mapID and mx and my and C_Map.GetWorldPosFromMapPos) then return nil end
    local ok, c, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(mx, my))
    if not (ok and c and pos) then return nil end
    local x, y = pos:GetXY()
    if not x or x ~= x then return nil end
    return ns.Point(c, x, y, title)
end

-- A point on a map: the map it falls in (or the one asked for, `mapID`) and where on it (0-1, can be outside on a
-- map asked for). nil, nil, nil when the client can't tell.
function ns.MapFromPoint(p, mapID)
    if not (p and C_Map.GetMapPosFromWorldPos) then return nil end
    local ok, map, pos = pcall(C_Map.GetMapPosFromWorldPos, p.c, CreateVector2D(p.x, p.y), mapID)
    if not (ok and map and pos) then return nil end
    local x, y = pos:GetXY()
    return map, x, y
end

-- A value the addon may use: nil for a "secret" one, the kind the client hands out in combat that no addon may
-- compare or count with (it errors).
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Where the player is; nil inside instances (the game tells no position there), or while the client keeps it secret.
function ns.PlayerPoint()
    local x, y, _, instance = UnitPosition("player")
    x, y, instance = ns.Plain(x), ns.Plain(y), ns.Plain(instance)
    if not (x and y and instance) then return nil end
    return ns.Point(instance, x, y)
end

-- Which way the player faces (radians), or nil (unknown, or secret in combat).
function ns.PlayerFacing()
    return ns.Plain(GetPlayerFacing and GetPlayerFacing() or nil)
end

-- Whether a world point is on land: the game ships no minimap tile for the open sea. A continent with no tiles in the
-- data (one the client added) counts as land everywhere.
local TILE = 1600 / 3
function ns.IsLand(c, x, y)
    local tiles = ns.MINIMAP_TILES and ns.MINIMAP_TILES[c]
    if not tiles or next(tiles) == nil then return true end
    return tiles[math.floor(32 - y / TILE) * 100 + math.floor(32 - x / TILE)] ~= nil
end

-- Whether one can walk (or swim along a coast) straight from a to b: no stretch of open sea longer than SEA_GAP on the
-- way, looked at every STEP yards.
local STEP, SEA_GAP = 150, 450
function ns.WalkableLine(a, b)
    if not (a and b) or a.c ~= b.c then return false end
    local d = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
    local steps = math.max(1, math.ceil(d / STEP))
    local sea = 0
    for i = 0, steps do
        local t = i / steps
        if ns.IsLand(a.c, a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t) then
            sea = 0
        else
            sea = sea + d / steps
            if sea > SEA_GAP then return false end
        end
    end
    return true
end

-- Yards between two points; nil on different continents.
function ns.Distance(a, b)
    if not (a and b) or a.c ~= b.c then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- (math.atan2 is the game's Lua 5.1; later ones, where the tests may run, take both arguments in math.atan)
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end -- luacheck: ignore 143

-- Which way `to` lies from `from`: radians counterclockwise from north, as GetPlayerFacing counts, so
-- (bearing - facing) is how far to turn. nil on different continents or on the same spot.
function ns.Bearing(from, to)
    if not (from and to) or from.c ~= to.c then return nil end
    local north, west = to.x - from.x, to.y - from.y
    if north == 0 and west == 0 then return nil end
    return atan2(west, north)
end

-- Meters except on the US region's realms (as the game's own waypoint and TomTom do; as Completao!! does), yards
-- there; where the client can't tell the region, by its language (US and UK English read in yards). The option
-- "units" ("m" | "yd"; nil automatic, the options menu) forces one.
local REGION_US = 1
function ns.UseMetric()
    local unit = ns.Option("units", nil)
    if unit then return unit == "m" end
    local region = GetCurrentRegion and GetCurrentRegion()
    if region and region > 0 then return region ~= REGION_US end
    local locale = GetLocale()
    return locale ~= "enUS" and locale ~= "enGB"
end

function ns.FormatDistance(yards)
    if not yards then return "" end
    local metric = ns.UseMetric()
    local d = metric and yards * YARD or yards
    local small, big = metric and "%d m" or "%d yd", metric and "%.1f km" or "%.1fk yd"
    return d < 1000 and small:format(math.floor(d)) or big:format(d / 1000)
end

-- "45 s", "3 min", "1 h 05 min".
function ns.FormatTime(seconds)
    if not seconds then return "" end
    seconds = math.floor(seconds + 0.5)
    if seconds < 60 then return ("%d s"):format(seconds) end
    local minutes = math.floor(seconds / 60 + 0.5)
    if minutes < 60 then return ("%d min"):format(minutes) end
    return ("%d h %02d min"):format(math.floor(minutes / 60), minutes % 60)
end

-- Whether a map is a zone's: the one map of a continent that is a single zone (Zephras Isle).
function ns.IsZoneMap(mapID)
    local info = C_Map.GetMapInfo(mapID)
    return info ~= nil and info.mapType == Enum.UIMapType.Zone
end

-- The zone a point is in, and where on its map: the client's own answer for its continent's map at that spot
-- (C_Map.GetMapInfoAtPosition); a world position alone only gives the continent. mapID, x, y (0-1), or nil.
function ns.ZoneOf(p)
    local continent = ns.CONTINENT_MAPS and ns.CONTINENT_MAPS[p.c]
    if continent and ns.IsZoneMap(continent) then
        local _, x, y = ns.MapFromPoint(p, continent)
        if x then return continent, x, y end
    end
    if continent and C_Map.GetMapInfoAtPosition then
        local _, cx, cy = ns.MapFromPoint(p, continent)
        local info = cx and C_Map.GetMapInfoAtPosition(continent, cx, cy)
        if info and info.mapID and info.mapID ~= continent then
            local _, x, y = ns.MapFromPoint(p, info.mapID)
            if x then return info.mapID, x, y end
        end
    end
    return ns.MapFromPoint(p)
end

-- The name of the zone a point is in ("Wetlands"), in the client's language; kept, as places don't move.
local zoneNames = {}
function ns.ZoneName(p)
    local key = ("%d:%d:%d"):format(p.c, math.floor(p.x), math.floor(p.y))
    if zoneNames[key] == nil then
        local map = ns.ZoneOf(p)
        local info = map and C_Map.GetMapInfo(map)
        zoneNames[key] = info and info.name or false
    end
    return zoneNames[key] or nil
end

-- A name for a point: the zone it is in and where on its map, "Elwynn Forest (42, 65)".
function ns.PointTitle(p)
    local map, x, y = ns.ZoneOf(p)
    local info = map and C_Map.GetMapInfo(map)
    if not (info and x) then return ns.L["Map"] end
    return ("%s (%.0f, %.0f)"):format(info.name, x * 100, y * 100)
end
