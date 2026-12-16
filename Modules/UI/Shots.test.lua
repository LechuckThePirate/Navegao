dofile("setupTests.lua")

describe("Shots (/navegao shots)", function()
    local ns, taken
    local GLOBALS = { "Screenshot", "GetScreenWidth", "GetScreenHeight", "time", "ShowUIPanel", "HideUIPanel", "print" }
    local saved = {}

    before_each(function()
        WowMock.Reset()
        for _, g in ipairs(GLOBALS) do saved[g] = _G[g] end
        ns = NewNavegao(0.2, 0.3)
        taken = 0
        _G.Screenshot = function() taken = taken + 1 end
        _G.GetScreenWidth = function() return 1000 end
        _G.GetScreenHeight = function() return 500 end
        _G.time = function() return 1234 end
        _G.ShowUIPanel = function(f) f:Show() end
        _G.HideUIPanel = function(f) f:Hide() end
        _G.print = function() end
    end)
    after_each(function()
        for _, g in ipairs(GLOBALS) do _G[g] = saved[g] end
    end)

    local function names()
        local list = {}
        for _, line in ipairs(ns.db.shots) do list[#list + 1] = line:match("^([^|]+)") end
        return table.concat(list, ",")
    end

    it("works out which part of the screen a frame covers, as fractions from the top-left, with some room around", function()
        local f = CreateFrame("Frame")
        f.GetLeft = function() return 100 end
        f.GetRight = function() return 300 end
        f.GetBottom = function() return 50 end
        f.GetTop = function() return 250 end
        assert.are.same({ 0.1, 0.5, 0.3, 0.9 }, ns.Shots_RectOf({ f }, { 0, 0, 0, 0 }))
        local rect = ns.Shots_RectOf({ f }, { 10, 10, 10, 10 })
        assert.near(0.09, rect[1], 1e-9)
        assert.near(0.48, rect[2], 1e-9)
        f:Hide()
        assert.is_nil(ns.Shots_RectOf({ f })) -- not shown: nothing to photograph
    end)

    it("with a route, photographs every view and notes each one's name, time and part of the screen", function()
        ns.Route_Add(At(0.8, 0.8))
        assert.is_true(ns.Shots_Run())
        assert.are.equal("main_window,whole_route,world_far,search,show_menu,options,arrow,world_map", names())
        assert.are.equal(#ns.db.shots, taken)
        assert.truthy(ns.db.shots[1]:match("^main_window|1234|[%d.]+|[%d.]+|[%d.]+|[%d.]+$"))
    end)

    it("leaves things as they were: the window closed if it was, no drop-down open, the world map shut, the zoom back", function()
        ns.Route_Add(At(0.8, 0.8))
        ns.Screen_Show()
        local scale = ns.Screen_View().scale
        ns.Screen_Toggle()
        ns.Shots_Run()
        assert.is_false(ns.Screen_Frame():IsShown())
        assert.is_false(ns.Layers_MenuFrame():IsShown())
        assert.is_false(ns.Options_MenuFrame():IsShown())
        assert.is_false(WorldMapFrame:IsShown())
        assert.are.equal(scale, ns.Screen_View().scale)
        assert.are.equal("", ns.Search_Bar().box:GetText())
    end)

    it("frames the world far out at about a continent across, not as far as the zoom goes", function()
        local spans = {}
        _G.Screenshot = function()
            local last = ns.db.shots[#ns.db.shots]
            spans[last:match("^([^|]+)")] = ns.Screen_Frame().map:GetWidth() / ns.Screen_View().scale
        end
        ns.Shots_Run()
        assert.near(20000, spans.world_far, 1)
    end)

    it("with smart zoom held (zoomed by hand), puts the zoom back after the whole route", function()
        ns.Route_Add(At(0.8, 0.8))
        ns.Screen_Show()
        ns.Screen_Zoom(2)
        local scale, scales = ns.Screen_View().scale, {}
        _G.Screenshot = function()
            local last = ns.db.shots[#ns.db.shots]
            scales[last:match("^([^|]+)")] = ns.Screen_View().scale
        end
        ns.Shots_Run()
        assert.are.equal(scale, scales.search)
        assert.are.equal(scale, scales.options)
    end)

    it("without a route, skips the views that need one", function()
        ns.Shots_Run()
        assert.are.equal("main_window,world_far,search,show_menu,options", names())
    end)

    it("with OpenMap, frames the whole route on its seamless map", function()
        local glide
        WorldMapFrame.GetMapID = function() return 100 end
        -- the canvas is the world as it is: canvas x, y = world u, v
        _G.OpenMapAPI = {
            major = 1, version = 7,
            IsStitched = function() return true end,
            CanvasFromWorldPos = function(c, x, y)
                local _, mx, my = ns.MapFromPoint(ns.Point(c, x, y), 100)
                return mx, my
            end,
            WorldFromMap = function(_, x, y) return x, y end,
            ShowWorld = function(u, v, zoom) glide = { u, v, zoom } end,
        }
        ns.Route_Add(At(0.8, 0.3))
        ns.Shots_Run()
        _G.OpenMapAPI, WorldMapFrame.GetMapID = nil, nil
        assert.are.equal("main_window,whole_route,world_far,search,show_menu,options,arrow,world_map,openmap", names())
        assert.near(0.5, glide[1], 0.01) -- between the player (0.2, 0.3) and the stop (0.8, 0.3)
        assert.near(0.3, glide[2], 0.01)
        assert.near(1 / (0.6 * 1.3), glide[3], 0.01)
        assert.is_false(WorldMapFrame:IsShown())
    end)

    it("/navegao shots runs it", function()
        SlashCmdList.NAVEGAO("shots")
        assert.is_true(taken > 0)
    end)
end)
