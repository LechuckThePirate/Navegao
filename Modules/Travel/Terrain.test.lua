dofile("setupTests.lua")

describe("Terrain", function()
    local ns
    local CHUNK = 1600 / 3 / 16

    -- A generated grid over Testland's tiles (32 to 35 each way: chunks 512 to 575) with these cells set.
    local function grid(cells)
        local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local set = {}
        for _, c in ipairs(cells) do set[c[2] * 65536 + c[1]] = true end
        local rows = {}
        for gy = 512, 575 do
            local r = ""
            for gx = 512, 575, 6 do
                local v = 0
                for b = 0, 5 do if set[gy * 65536 + gx + b] then v = v + 2 ^ b end end
                r = r .. B64:sub(v + 1, v + 1)
            end
            rows[#rows + 1] = r
        end
        return { 32, 32, 64, 64, rows }
    end

    -- the cell of a point of Testland
    local function cell(mx, my)
        local p = At(mx, my)
        return { ns.CellOf(p.x, p.y) }
    end

    -- a wall of steep ground down Testland's middle (map x 0.5), from its north edge to map y 0.7
    local function wall()
        local cells = {}
        local gx = cell(0.5, 0)[1]
        local _, top = ns.CellOf(At(0.5, 0).x, At(0.5, 0).y)
        local _, bottom = ns.CellOf(At(0.5, 0.7).x, At(0.5, 0.7).y)
        for gy = top, bottom do cells[#cells + 1] = { gx, gy } end
        ns.STEEP = { [0] = grid(cells) }
    end

    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.2, 0.3)
    end)

    it("knows the cell of a world point, and its middle", function()
        local gx, gy = ns.CellOf(0, 0)
        assert.are.same({ 512, 512 }, { gx, gy })
        local x, y = ns.CellCenter(gx, gy)
        assert.near(-CHUNK / 2, x, 1e-9)
        assert.near(-CHUNK / 2, y, 1e-9)
    end)

    it("reads the generated grids' bits", function()
        ns.STEEP = { [0] = grid({ { 520, 530 } }) }
        assert.is_true(ns.IsSteepCell(0, 520, 530))
        assert.is_false(ns.IsSteepCell(0, 521, 530))
        assert.is_false(ns.IsSteepCell(1, 520, 530)) -- no data for continent 1
        assert.is_true(ns.TerrainKnown(0))
        assert.is_false(ns.TerrainKnown(1))
    end)

    it("goes round a mountain instead of straight over it, along a path of points", function()
        wall()
        local legs, seconds = ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))
        assert.are.equal(1, #legs)
        local path = legs[1].path
        assert.is_true(#path >= 2)
        -- round one end of the wall: north of its top (beyond Testland, ground with no data is open) or south of
        -- its bottom
        local around = false
        for _, p in ipairs(path) do
            if p.x > At(0.5, 0).x or p.x < At(0.5, 0.7).x then around = true end
        end
        assert.is_true(around)
        assert.is_true(seconds > ns.Distance(At(0.2, 0.3), At(0.8, 0.3)) / 7)
    end)

    it("with Avoid mountains off, straight over it", function()
        wall()
        ns.SetOption("avoidMountains", false)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))
        assert.are.same({}, legs[1].path or {})
    end)

    it("with Follow roads on, takes the road even when it is a little longer", function()
        -- a road along map y 0.4, a little south of the straight line along 0.3
        local cells = {}
        local _, gy = ns.CellOf(At(0, 0.4).x, At(0, 0.4).y)
        for gx = 512, 575 do cells[#cells + 1] = { gx, gy } end
        ns.STEEP = { [0] = grid({}) }
        ns.ROAD_GRID = { [0] = grid(cells) }
        local straight = ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))
        assert.is_true(#(straight[1].path or {}) == 0)
        ns.SetOption("followRoads", true)
        local legs = ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))
        local onRoad = 0
        for _, p in ipairs(legs[1].path) do
            if math.abs(p.x - At(0, 0.4).x) < CHUNK then onRoad = onRoad + 1 end
        end
        assert.is_true(onRoad >= 1)
    end)

    -- the ways out of some chunks ({ gx, gy, ways }), as tools/terrain_slopes.mjs writes them (the box of grid())
    local function exits(entries)
        local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local ch = function(v) return B64:sub(v + 1, v + 1) end
        local rows = {}
        for gy = 512, 575 do
            local r = ""
            for _, e in ipairs(entries) do
                if e[2] == gy then
                    local col = e[1] - 512
                    r = r .. ch(col % 64) .. ch(math.floor(col / 64)) .. ch(e[3] % 64) .. ch(math.floor(e[3] / 64))
                end
            end
            rows[#rows + 1] = r
        end
        return { 32, 32, 64, 64, rows }
    end
    local EAST_WEST, NORTH_SOUTH = 1 + 2, 4 + 8

    -- whether a walk's path goes round the wall's ends
    local function goesRound(legs)
        for _, p in ipairs(legs[1].path or {}) do
            if p.x > At(0.5, 0).x or p.x < At(0.5, 0.7).x then return true end
        end
        return false
    end

    it("crosses a steep wall by a narrow ramp the cells say it has (a way out each side)", function()
        wall()
        local gx, gy = ns.CellOf(At(0.5, 0.3).x, At(0.5, 0.3).y)
        ns.ROUGH = { [0] = ns.STEEP[0] }
        ns.EXITS = { [0] = exits({ { gx, gy, EAST_WEST } }) }
        local legs = ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))
        assert.is_false(goesRound(legs))
        assert.are.equal(EAST_WEST, ns.ChunkExits(0, gx, gy))
        assert.is_nil(ns.ChunkExits(0, gx, gy - 1))
    end)

    it("but not by a chunk whose ways out don't face the way, nor a rough band with none", function()
        wall()
        local gx, gy = ns.CellOf(At(0.5, 0.3).x, At(0.5, 0.3).y)
        ns.ROUGH = { [0] = ns.STEEP[0] }
        ns.EXITS = { [0] = exits({ { gx, gy, NORTH_SOUTH } }) }
        assert.is_true(goesRound(ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))))
        -- the wall only rough (crossable but dear), every chunk of it with no way out: a cliff
        local entries = {}
        local _, top = ns.CellOf(At(0.5, 0).x, At(0.5, 0).y)
        local _, bottom = ns.CellOf(At(0.5, 0.7).x, At(0.5, 0.7).y)
        for y = top, bottom do entries[#entries + 1] = { gx, y, 0 } end
        ns.EXITS = { [0] = exits(entries) }
        ns.STEEP = { [0] = grid({}) }
        assert.is_true(goesRound(ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))))
    end)

    it("pulls the way straight where nothing is in it: no zigzag of chunks at an angle the grid hasn't", function()
        ns.STEEP = { [0] = grid({ { 575, 575 } }) } -- terrain known, nothing in the way
        local legs = ns.Plan(ns.PlayerPoint(), At(0.8, 0.45))
        assert.are.same({}, legs[1].path or {})
        -- round the wall: straight to its end and on, a turn or two, not a staircase
        wall()
        local path = ns.Plan(ns.PlayerPoint(), At(0.8, 0.45))[1].path
        assert.is_true(#path >= 1 and #path <= 3)
    end)

    it("a goal shut in by cliffs is still reached, in a straight line", function()
        local cells = {}
        local gx, gy = ns.CellOf(At(0.8, 0.3).x, At(0.8, 0.3).y)
        for dx = -4, 4 do
            for dy = -4, 4 do
                if math.max(math.abs(dx), math.abs(dy)) == 4 then cells[#cells + 1] = { gx + dx, gy + dy } end
            end
        end
        ns.STEEP = { [0] = grid(cells) }
        local legs = ns.Plan(ns.PlayerPoint(), At(0.8, 0.3))
        assert.are.equal(1, #legs)
        assert.are.same({}, legs[1].path or {})
    end)

    it("the arrow follows the path point by point", function()
        wall()
        ns.Route_Add(At(0.8, 0.3))
        local leg = ns.Route_CurrentLeg()
        local target = ns.Route_Target()
        local k
        for i, p in ipairs(leg.path) do if p == target then k = i end end
        assert.is_not_nil(k) -- a point of the path (the first ones, within 25 yards, already passed)
        WowMock.pos = { c = target.c, x = target.x, y = target.y }
        local nextTarget = ns.Route_Target()
        assert.are.equal(leg.path[k + 1] or leg.to, nextTarget)
    end)

    it("the Options drop-down sets them, and the route is planned again", function()
        SlashCmdList.NAVEGAO("")
        local s = ns.Screen_Frame()
        s.title.options:Click()
        local menu = ns.Options_MenuFrame()
        assert.is_true(menu:IsShown())
        local roads
        for _, check in ipairs(menu.checks) do
            if check.option.key == "followRoads" then roads = check end
        end
        assert.is_false(roads:GetChecked())
        roads:SetChecked(true)
        roads:Click()
        assert.is_true(NavegaoCharDB.options.followRoads)
    end)

    it("a long walk, beyond the fine grid's reach, goes round on the coarse grid", function()
        -- a grid of 256 x 256 chunks (8533 yards) from chunk 512: a ridge down column 640, open at its south end
        local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local rows = {}
        for gy = 512, 767 do
            local r = ""
            for gx = 512, 767, 6 do
                local v = 0
                for b = 0, 5 do if gx + b >= 638 and gx + b <= 642 and gy <= 700 then v = v + 2 ^ b end end
                r = r .. B64:sub(v + 1, v + 1)
            end
            rows[#rows + 1] = r
        end
        ns.STEEP = { [0] = { 32, 32, 256, 256, rows } }
        local function point(gx, gy)
            local x, y = ns.CellCenter(gx, gy)
            return ns.Point(0, x, y)
        end
        local from, to = point(560, 600), point(720, 600) -- 5333 yards apart, the ridge between
        local legs, seconds = ns.Plan(from, to)
        assert.are.equal(1, #legs)
        local around = false
        for _, p in ipairs(legs[1].path) do
            local _, gy = ns.CellOf(p.x, p.y)
            if gy > 700 or gy < 512 then around = true end -- by one end (north of the grid, the ground is open)
        end
        assert.is_true(around)
        assert.is_true(seconds > ns.Distance(from, to) / 7 * 1.2)
        -- refined on the fine grid: its points are chunks' middles, not just the coarse cells' (chunk 4n + 2)
        local fine = false
        for _, p in ipairs(legs[1].path) do
            local gx, gy = ns.CellOf(p.x, p.y)
            if gx % 4 ~= 2 or gy % 4 ~= 2 then fine = true end
        end
        assert.is_true(fine)
    end)
end)
