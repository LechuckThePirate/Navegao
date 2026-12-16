local _, ns = ...
local L = ns.L

-- OpenMap (a seamless world map addon for Forever, optional) through its public OpenMapAPI (docs/api.md in its
-- repository; major 1). Its stitched map shows the neighbour zones of the one under the view, so the route is placed
-- by world position (CanvasFromWorldPos) instead of on WorldMapFrame:GetMapID(); Alt-click asks it what is under
-- the cursor; and Navegao gets a switch in its menu and button tray: the route on the map, right-click the window.

local registered, listening = false, false

-- OpenMapAPI when it is there and speaks major 1 (version `min` or later), else nil.
function ns.OpenMap(min)
    local om = rawget(_G, "OpenMapAPI")
    if type(om) ~= "table" or om.major ~= 1 or (om.version or 0) < (min or 1) then return nil end
    return om
end

-- Whether the world map shows OpenMap's stitched map now (placing by world position needs version 2).
function ns.OpenMap_Stitched()
    local om = ns.OpenMap(2)
    if not om then return false end
    local ok, stitched = pcall(om.IsStitched)
    return ok and stitched and true or false
end

-- Where a point falls on the world map's canvas under OpenMap's stitched view: 0-1 of it, outside where the view
-- shows past the map underneath. nil off the stitched world (another continent, an instance).
function ns.OpenMap_CanvasPos(p)
    local om = ns.OpenMap(2)
    if not (om and p) then return nil end
    local ok, x, y = pcall(om.CanvasFromWorldPos, p.c, p.x, p.y)
    if ok and x and y then return x, y end
    return nil
end

-- The highest frame level OpenMap's art takes on the canvas (what is drawn there goes above it), or nil.
function ns.OpenMap_ArtTop()
    local om = ns.OpenMap(2)
    if not (om and om.ArtTopLevel) then return nil end
    local ok, level = pcall(om.ArtTopLevel)
    return ok and tonumber(level) or nil
end

-- What is under the cursor on the stitched map: a uiMapID and x, y on it (0-1). nil when not over it.
function ns.OpenMap_CursorMapPos()
    local om = ns.OpenMap(3)
    if not (om and ns.OpenMap_Stitched()) then return nil end
    local ok, u, v = pcall(om.CursorPosition)
    if not (ok and u and v) then return nil end
    local okMap, map = pcall(om.MapAt, u, v)
    if not (okMap and map) then return nil end
    local okPos, x, y = pcall(om.MapFromWorld, map, u, v)
    if not (okPos and x and y) then return nil end
    return map, x, y
end

-- Once OpenMap is there (PLAYER_ENTERING_WORLD): the switch in its menu, and a redraw when its view moves.
function ns.OpenMap_Setup()
    local om = ns.OpenMap()
    if not om then return end
    if not listening and om.RegisterCallback then
        listening = true
        pcall(om.RegisterCallback, ns, "OpenMap_ViewChanged", function() ns.Map_Refresh() end)
        pcall(om.RegisterCallback, ns, "OpenMap_StitchedChanged", function() ns.Map_Refresh() end)
    end
    if not registered and om.RegisterMenuToggle then
        registered = true
        pcall(om.RegisterMenuToggle, "Navegao", {
            id = "route",
            label = L["Navegao!! route"],
            get = function() return ns.Option("mapRoute", true) end,
            set = function(on)
                ns.SetOption("mapRoute", on and true or false)
                ns.Map_Refresh()
            end,
            icon = "Interface\\AddOns\\Navegao\\Icons\\Navegao.png",
            tab = "show",
            section = "Navegao!!",
            onRightClick = function() ns.Screen_Toggle() end,
            rightClickTip = L["open Navegao!!'s window"],
        })
    end
end
