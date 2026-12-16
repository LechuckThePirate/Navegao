local _, ns = ...

-- NavegaoAPI: for other addons (Completao's "Navigate!" button, for one). Spots are given as on the game's maps: a
-- uiMapID and x, y from 0 to 1 (from 0 to 100 is understood too). Keep it stable; bump `version` on a breaking change.
--
--   NavegaoAPI.NavigateTo(mapID, x, y, title)  -> true: the route becomes just that spot
--   NavegaoAPI.AddStop(mapID, x, y, title)     -> true: one more stop at the end of the route
--   NavegaoAPI.NavigateThrough(stops)          -> how many went in: the route becomes these spots, in order, each
--                                                 { mapID, x, y, title }; planned once in the background (better
--                                                 than NavigateTo then AddStop for each, which plans every time)
--   NavegaoAPI.Clear()
--   NavegaoAPI.GetStops()                      -> { { title = ... }, ... } in order
--   NavegaoAPI.IsNavigating()                  -> whether there is a route
--   NavegaoAPI.ShowPanel()                     -- the route window
--   NavegaoAPI.ShowScreen()                    -- the sat-nav's map

local function point(mapID, x, y, title)
    if type(mapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
    if x > 1 or y > 1 then x, y = x / 100, y / 100 end
    return ns.PointFromMap(mapID, x, y, title)
end

NavegaoAPI = {
    version = 1,
    NavigateTo = function(mapID, x, y, title)
        local p = point(mapID, x, y, title)
        if not (p and ns.char) then return false end
        return ns.Route_Set(p)
    end,
    AddStop = function(mapID, x, y, title)
        local p = point(mapID, x, y, title)
        if not (p and ns.char) then return false end
        return ns.Route_Add(p)
    end,
    NavigateThrough = function(stops)
        if not (ns.char and type(stops) == "table") then return 0 end
        local points = {}
        for _, s in ipairs(stops) do
            local p = type(s) == "table" and point(s[1], s[2], s[3], s[4])
            if p then points[#points + 1] = p end
        end
        return ns.Route_SetAll(points)
    end,
    Clear = function()
        if ns.char then ns.Route_Clear() end
    end,
    GetStops = function()
        local out = {}
        for i, s in ipairs(ns.Route_Stops()) do out[i] = { title = s.title } end
        return out
    end,
    IsNavigating = function()
        return #ns.Route_Stops() > 0
    end,
    ShowPanel = function()
        if ns.char then ns.Panel_Show() end
    end,
    ShowScreen = function()
        if ns.char then ns.Screen_Show() end
    end,
}
