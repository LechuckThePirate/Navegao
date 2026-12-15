local _, ns = ...

-- /navegao shots: takes the screenshots of the CurseForge page by itself, as Completao's /completao shots does. It
-- goes through the views one by one (the window following you, the whole route fitted in it, the world far out, the
-- search, the "Show" and options drop-downs, the arrow, the route on the world map and the minimap button), takes a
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
            local s = f:GetEffectiveScale() / ui -- the frame's units in the interface's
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
    add({ name = "whole_route", frames = window, setup = function()
        ensureScreen()
        if not hasRoute() then return false end
        return ns.Screen_FitRoute()
    end, cleanup = function() ns.Screen_Center() end })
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
    add({ name = "arrow", pad = { 30, 30, 30, 30 }, setup = function()
        if not hasRoute() then return false end
    end, frames = function()
        return { ns.Arrow_UsesTomTom() and _G.TomTomCrazyArrow or ns.Arrow_Frame() }
    end })
    add({ name = "world_map", frames = function() return { WorldMapFrame } end, pad = { 20, 20, 20, 20 }, setup = function()
        if not (hasRoute() and WorldMapFrame and ShowUIPanel) then return false end
        ns.Screen_Frame():Hide() -- keep the picture to the map
        ShowUIPanel(WorldMapFrame)
        local map = C_Map.GetBestMapForUnit("player")
        if map and WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(map) end
    end, cleanup = function()
        if WorldMapFrame:IsShown() then pcall(HideUIPanel, WorldMapFrame) end
        ns.Screen_Show()
    end })
    add({ name = "minimap_button", frames = function() return { _G.Minimap, _G.NavegaoMinimapButton } end,
        pad = { 16, 16, 16, 16 }, setup = function()
            if not ns.Minimap_IsShown() then return false end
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
