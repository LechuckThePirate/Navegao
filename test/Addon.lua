-- Loading the addon in tests: the files of Navegao.toc in order (like the game), each with ("Navegao", ns).
-- LoadAddon() loads everything; StartAddon(ns, db, charDB) simulates entering the game with those saved variables.

function TocFiles()
    local files = {}
    for line in io.lines("Navegao.toc") do
        line = line:gsub("%s+$", "") -- also drops the CR of CRLF files
        if line ~= "" and not line:match("^##") then files[#files + 1] = (line:gsub("\\", "/")) end
    end
    return files
end

function LoadAddon()
    local ns = {}
    NavegaoAPI = nil
    for _, f in ipairs(TocFiles()) do
        local chunk = assert(loadfile(f))
        chunk("Navegao", ns)
    end
    return ns
end

-- Every frame that registered the event and has an OnEvent receives it (as if the game fired it).
function FireEvent(event, ...)
    for _, f in ipairs(WowMock.frames) do
        local handler = f._scripts.OnEvent
        if handler and f._events and f._events[event] then handler(f, event, ...) end
    end
end

-- ADDON_LOADED + PLAYER_ENTERING_WORLD, with fresh saved variables (or the ones passed in).
function StartAddon(ns, db, charDB)
    NavegaoDB, NavegaoCharDB = db, charDB
    FireEvent("ADDON_LOADED", "Navegao")
    FireEvent("PLAYER_ENTERING_WORLD")
    return ns
end

-- Runs the frames' OnUpdate handlers as if `seconds` had passed (the game's clock moves too).
function Elapse(seconds)
    WowMock.time = (WowMock.time or 0) + seconds
    for _, f in ipairs(WowMock.frames) do
        local h = f._scripts.OnUpdate
        if h then h(f, seconds) end
    end
end

-- A small world for the tests: map 100 ("Testland", continent 0) and map 200 ("Farland", continent 1), each
-- 2000 x 2000 yards with its top-left corner at world x = 0, y = 0: map (mx, my) is world x = -my * 2000, y = -mx * 2000.
function TestWorld()
    WowMock.maps[100] = { name = "Testland", mapType = 3, c = 0, top = 0, left = 0, h = 2000, w = 2000 }
    WowMock.maps[200] = { name = "Farland", mapType = 3, c = 1, top = 0, left = 0, h = 2000, w = 2000 }
    WowMock.playerMap = 100
end

-- A point of Testland (or of `c`'s map) at map coordinates (0-1).
function At(mx, my, c)
    return { c = c or 0, x = -my * 2000, y = -mx * 2000 }
end

-- Puts the player there.
function StandAt(mx, my, c)
    WowMock.pos = At(mx, my, c)
end

-- The innkeeper makes the place where the player stands their home.
function BindHere(name)
    WowMock.bind = name
    FireEvent("CHAT_MSG_SYSTEM", name .. " is now your home.")
end

-- Three Alliance flight masters on Testland (1 top-left, 3 top-right, 2 bottom-right; legs 1-3 and 3-2, both ways,
-- 1600 yards each) and a Horde one (4), instead of the real data.
function TestTaxi(ns)
    local a, b, c = At(0.1, 0.1), At(0.9, 0.9), At(0.9, 0.1)
    ns.TAXI_NODES = {
        [1] = { 0, a.x, a.y, false, true, "Alpha" },
        [2] = { 0, b.x, b.y, false, true, "Bravo" },
        [3] = { 0, c.x, c.y, false, true, "Charlie" },
        [4] = { 0, b.x, b.y, true, false, "Horde Post" },
    }
    ns.TAXI_PATHS = {
        { 1, 3, 100, 1600, 0 }, { 3, 1, 100, 1600, 0 }, { 3, 2, 100, 1600, 0 }, { 2, 3, 100, 1600, 0 },
        { 4, 3, 100, 1600, 0 },
    }
    ns.TAXI_CAPITALS = {} -- no capital taken as known, unless a test says which
    ns.TRANSPORTS = {} -- none, unless a test adds one (TestBoat)
    ns.TAXI_LINES = {} -- the legs fly straight, unless a test says how
    ns.STEEP, ns.ROUGH, ns.ROAD_GRID, ns.EXITS = {}, {}, {}, {} -- no terrain data: straight walks, unless a test gives some
    ns.MINIMAP_TILES = {} -- no land data: land everywhere, unless a test says where
end

-- A boat between Testland's east coast (0.95, 0.5) and Farland's west coast (0.05, 0.5), 3000 yards each way,
-- stopping 60 s at each end: a loop of 6000 / 30 + 120 = 320 s.
function TestBoat(ns, kind)
    local a, b = At(0.95, 0.5), At(0.05, 0.5, 1)
    ns.TRANSPORTS = { { 999, kind or "boat", true, true, { { 0, a.x, a.y, 3000, 60 }, { 1, b.x, b.y, 3000, 60 } } } }
end

-- The addon loaded, started and standing at (mx, my) of Testland, with the test flight masters.
function NewNavegao(mx, my, charDB)
    TestWorld()
    StandAt(mx or 0.5, my or 0.5)
    local ns = LoadAddon()
    TestTaxi(ns)
    StartAddon(ns, nil, charDB)
    return ns
end

-- The flight map of Testland opened with these known masters (ids), the player at `current`.
function OpenFlightMap(known, current)
    local list = {}
    for slot, id in ipairs({ 1, 2, 3 }) do
        local state = id == current and 0 or (known[id] and 1 or 2)
        list[#list + 1] = { nodeID = id, slotIndex = slot, state = state, name = "Node " .. id }
    end
    WowMock.taxiNodes[1415] = list
    FireEvent("TAXIMAP_OPENED")
end
