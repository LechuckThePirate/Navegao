local _, ns = ...

-- /navegao shots: takes the screenshots of the CurseForge page by itself, as Completao's /completao shots does. It
-- goes through the views one by one (the window following you, the whole route fitted in it, the world far out, the
-- search, the "Show" and options drop-downs, the arrow, the route on the world map and, with OpenMap, on its seamless
-- map framed to the whole route), takes a
-- screenshot of each with the game's own Screenshot() and notes in the account's saved variables (NavegaoDB.shots,
-- lines of "name|time|left|top|right|bottom") which part of the screen the view covers, as fractions of it. After a
-- /reload, tools/shots.mjs finds the screenshots, crops them to those parts and puts them in images/screencaps/.
-- What it shows is the player's own: the route they set up before (a few stops, a flight on the way, looks best).

local STEP = 1.5   -- seconds for a view to settle (the map's tiles to load) before it is photographed
local AFTER = 1.0  -- and for the game to write the file before the next one
local PAD = 10     -- room around the part of the screen a view covers, in the interface's units
-- The world far out: about a continent across. Farther, its tiles are a couple of pixels and the client does not
-- load them in time (both continents came out as bare pins); they also take longer to load than a near view.
local FAR_SPAN, FAR_WAIT = 20000, 6
-- The world map: OpenMap glides there and loads every zone it crosses, a while. ROUTE_MARGIN: room round the route.
local OPENMAP_WAIT, ROUTE_MARGIN = 6, 1.3
-- Round the world map: little above and below, where the names over heads and the quest tracker show through.
local MAP_PAD = { 20, 2, 20, 2 }

local running = false
local skipped = {}

local function say(text) print("|cff5fd3f0Navegao!!|r [shots] " .. text) end

-- Which part of the screen the shown frames cover, as fractions from the top-left corner: { left, top, right, bottom };
-- nil if none of them is shown.
local function rectOf(frames, pad)
    local sw, sh = GetScreenWidth(), GetScreenHeight()
    local ui = UIParent:GetEffectiveScale()
    local l, r, b, t
    for _, f in ipairs(frames) do
        if f and f.IsShown and f:IsShown() and f:GetLeft() and f:GetRight() and f:GetBottom() and f:GetTop() then
            -- the frame's units in the interface's (a text has its frame's scale)
            local s = (f.GetEffectiveScale and f or f:GetParent()):GetEffectiveScale() / ui
            l = math.min(l or math.huge, f:GetLeft() * s)
            r = math.max(r or -math.huge, f:GetRight() * s)
            b = math.min(b or math.huge, f:GetBottom() * s)
            t = math.max(t or -math.huge, f:GetTop() * s)
        end
    end
    if not l then return nil end
    pad = pad or { PAD, PAD, PAD, PAD }
    local function clamp(v) return math.max(0, math.min(1, v)) end
    return {
        clamp((l - pad[1]) / sw), clamp(1 - (t + pad[2]) / sh),
        clamp((r + pad[3]) / sw), clamp(1 - (b - pad[4]) / sh),
    }
end
ns.Shots_RectOf = rectOf

local function hasRoute()
    local route = ns.Route()
    return route and route.legs and #route.legs > 0
end

-- OpenMap's view that frames the whole route on its stitched map: centre u, v and zoom (1: the whole world fits, so
-- a view 1/zoom of it across), or nil. Its world points come from the canvas of the map under the view and back.
function ns.Shots_RouteView()
    local om = ns.OpenMap(2)
    local host = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not (om and host and om.WorldFromMap) then return nil end
    local u1, u2, v1, v2
    local function add(p)
        if not p then return end
        local x, y = ns.OpenMap_CanvasPos(p)
        if not x then return end
        local ok, u, v = pcall(om.WorldFromMap, host, x, y)
        if not (ok and u and v) then return end
        u1, u2 = math.min(u1 or u, u), math.max(u2 or u, u)
        v1, v2 = math.min(v1 or v, v), math.max(v2 or v, v)
    end
    add(ns.PlayerPoint())
    local route = ns.Route()
    for _, leg in ipairs(route and route.legs or {}) do
        if leg.kind == "fly" then
            for _, p in ipairs(ns.FlightLine(leg)) do add(p) end
        else
            for _, p in ipairs(leg.path or {}) do add(p) end
            add(leg.from)
        end
        add(leg.to)
    end
    for _, stop in ipairs(ns.Route_Stops()) do add(stop) end
    if not u1 then return nil end
    local across = math.max(u2 - u1, v2 - v1, 0.01) * ROUTE_MARGIN
    return (u1 + u2) / 2, (v1 + v2) / 2, math.max(1, 1 / across)
end

local function hideMenus()
    for _, menu in ipairs({ ns.Layers_MenuFrame(), ns.Options_MenuFrame() }) do
        if menu and menu:IsShown() then menu:Hide() end
    end
end

-- The window shown, following the player, with nothing open over it.
local function ensureScreen()
    ns.Screen_Show()
    hideMenus()
    ns.Screen_Center()
end

-- The scenes, in order: name (the file's), setup(ctx) (false to skip it), frames() (what to crop to; none: the whole
-- screen), pad (pixels around), wait (seconds to settle, STEP by default), cleanup().
local function scenes(ctx)
    local function window() return { ns.Screen_Frame() } end
    local list = {}
    local function add(scene) list[#list + 1] = scene end

    add({ name = "main_window", frames = window, setup = ensureScreen })
    -- (the zoom is put back by hand: with smart zoom held, a zoom by hand on the leg, centering keeps the fitted one)
    add({ name = "whole_route", frames = window, setup = function()
        ensureScreen()
        if not hasRoute() then return false end
        ctx.fitSpan, ctx.fitScale = ns.Option("screenSpan", nil), ns.Screen_View().scale
        return ns.Screen_FitRoute()
    end, cleanup = function()
        if ctx.fitScale then
            ns.Screen_View().scale = ctx.fitScale
            ns.SetOption("screenSpan", ctx.fitSpan)
        end
        ns.Screen_Center()
    end })
    add({ name = "world_far", frames = window, wait = FAR_WAIT, setup = function()
        ensureScreen()
        ctx.span = ns.Option("screenSpan", nil)
        ctx.scale = ns.Screen_View().scale
        local span = ns.Screen_Frame().map:GetWidth() / ctx.scale
        ns.Screen_Zoom(math.log(span / FAR_SPAN) / math.log(1.25))
    end, cleanup = function()
        ns.Screen_View().scale = ctx.scale
        ns.SetOption("screenSpan", ctx.span)
        ns.Screen_Update()
    end })
    add({ name = "search", setup = function()
        ensureScreen()
        local bar = ns.Search_Bar()
        if not bar then return false end
        ns.Search_Focus(GetZoneText() ~= "" and GetZoneText() or nil)
    end, frames = function()
        local _, results = ns.Search_Bar()
        return { ns.Screen_Frame(), results }
    end, cleanup = function()
        local bar = ns.Search_Bar()
        if bar then
            bar.box:SetText("")
            bar.box:ClearFocus()
        end
    end })
    add({ name = "show_menu", frames = function() return { ns.Screen_Frame(), ns.Layers_MenuFrame() } end, setup = function()
        ensureScreen()
        ns.Layers_Menu(ns.Screen_Frame().title.show)
    end, cleanup = hideMenus })
    add({ name = "options", frames = function() return { ns.Screen_Frame(), ns.Options_MenuFrame() } end, setup = function()
        ensureScreen()
        ns.Options_Menu(ns.Screen_Frame().title.options)
    end, cleanup = hideMenus })
    -- (with its texts: the leg's name under the arrow is wider than it)
    add({ name = "arrow", pad = { 20, 20, 20, 20 }, setup = function()
        if not hasRoute() then return false end
    end, frames = function()
        local arrow = ns.Arrow_UsesTomTom() and _G.TomTomCrazyArrow
        if arrow then return { arrow, arrow.title, arrow.status, arrow.tta } end
        arrow = ns.Arrow_Frame()
        return { arrow, arrow and arrow.dist, arrow and arrow.text }
    end })
    add({ name = "world_map", frames = function() return { WorldMapFrame } end, pad = MAP_PAD, wait = OPENMAP_WAIT, setup = function()
        if not (hasRoute() and WorldMapFrame and ShowUIPanel) then return false end
        ns.Screen_Frame():Hide() -- keep the picture to the map
        ShowUIPanel(WorldMapFrame)
        local map = C_Map.GetBestMapForUnit("player")
        if map and WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(map) end
    end, cleanup = function()
        if WorldMapFrame:IsShown() then pcall(HideUIPanel, WorldMapFrame) end
        ns.Screen_Show()
    end })
    -- With OpenMap: its seamless map, glided out to the whole route (every zone it crosses, the route drawn whole).
    add({ name = "openmap", frames = function() return { WorldMapFrame } end, pad = MAP_PAD, wait = OPENMAP_WAIT,
        setup = function()
            local om = ns.OpenMap(2)
            if not (om and om.ShowWorld and hasRoute() and WorldMapFrame and ShowUIPanel) then return false end
            ns.Screen_Frame():Hide()
            ShowUIPanel(WorldMapFrame)
            local map = C_Map.GetBestMapForUnit("player")
            if map and WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(map) end
            if not ns.OpenMap_Stitched() then return false end
            local u, v, zoom = ns.Shots_RouteView()
            if not u then return false end
            om.ShowWorld(u, v, zoom)
        end, cleanup = function()
            if WorldMapFrame:IsShown() then pcall(HideUIPanel, WorldMapFrame) end
            ns.Screen_Show()
        end })
    return list
end
ns.Shots_Scenes = scenes

-- Runs every scene, one after the other.
function ns.Shots_Run()
    if running then
        say("already running")
        return false
    end
    local list = scenes({})
    local wasShown = ns.Screen_Frame() and ns.Screen_Frame():IsShown()
    local oldFormat = GetCVar and GetCVar("screenshotFormat")
    if SetCVar then pcall(SetCVar, "screenshotFormat", "png") end
    ns.db.shots = {}
    skipped = {}
    running = true
    if not hasRoute() then say("no route: set one first (a few stops, a flight on the way) for the best pictures") end
    say(("%d scenes: don't touch anything until it says it is done"):format(#list))

    local index = 0
    local function finish()
        running = false
        if oldFormat and SetCVar then pcall(SetCVar, "screenshotFormat", oldFormat) end
        hideMenus()
        if not wasShown and ns.Screen_Frame() and ns.Screen_Frame():IsShown() then ns.Screen_Toggle() end
        say(("done: %d screenshots%s. /reload to save the list, then run: node tools/shots.mjs"):format(
            #ns.db.shots, #skipped > 0 and (" (skipped: " .. table.concat(skipped, ", ") .. ")") or ""))
    end
    local function nextScene()
        index = index + 1
        local scene = list[index]
        if not scene then return finish() end
        local ok, result = pcall(scene.setup)
        if not ok or result == false then
            skipped[#skipped + 1] = scene.name
            if scene.cleanup then pcall(scene.cleanup) end
            return nextScene()
        end
        C_Timer.After(scene.wait or STEP, function()
            local rect = { 0, 0, 1, 1 }
            if scene.frames then rect = rectOf(scene.frames(), scene.pad) end
            if rect then
                ns.db.shots[#ns.db.shots + 1] = ("%s|%d|%.5f|%.5f|%.5f|%.5f"):format(scene.name, time(), rect[1], rect[2],
                    rect[3], rect[4])
                Screenshot()
            else
                skipped[#skipped + 1] = scene.name
            end
            C_Timer.After(AFTER, function()
                if scene.cleanup then pcall(scene.cleanup) end
                nextScene()
            end)
        end)
    end
    nextScene()
    return true
end
