dofile("setupTests.lua")

describe("Navegao", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.5, 0.5)
    end)

    local function lastPrinted()
        return WowMock.printed[#WowMock.printed]
    end

    it("/navegao add puts a stop on the player's map, named after the spot unless given a name", function()
        SlashCmdList.NAVEGAO("add 25 75")
        assert.are.equal("Testland (25, 75)", ns.Route_Stops()[1].title)
        assert.are.equal(At(0.25, 0.75).x, ns.Route_Stops()[1].x)
        SlashCmdList.NAVEGAO("add 40.5, 60 The mill")
        assert.are.equal("The mill", ns.Route_Stops()[2].title)
        assert.matches("Stop added: The mill", lastPrinted(), 1, true)
        assert.is_true(ns.Panel_Frame():IsShown())
    end)

    it("/navegao add without coordinates says how", function()
        SlashCmdList.NAVEGAO("add")
        assert.matches("Usage", lastPrinted(), 1, true)
        assert.are.equal(0, #ns.Route_Stops())
    end)

    it("/navegao clear forgets the route", function()
        SlashCmdList.NAVEGAO("add 25 75")
        SlashCmdList.NAVEGAO("clear")
        assert.are.equal(0, #ns.Route_Stops())
    end)

    it("/navegao arrow chooses the arrow", function()
        SlashCmdList.NAVEGAO("arrow own")
        assert.are.equal("own", NavegaoCharDB.options.arrow)
    end)

    it("anything else shows the commands", function()
        SlashCmdList.NAVEGAO("help")
        assert.matches("/navegao add", table.concat(WowMock.printed, "\n"), 1, true)
    end)

    it("times the flights taken from the flight map", function()
        OpenFlightMap({ [2] = true, [3] = true }, 1)
        TakeTaxiNode(3)
        assert.are.equal(3, WowMock.taxiTaken)
        WowMock.onTaxi = true
        Elapse(0.5)
        WowMock.time = 60
        WowMock.onTaxi = false
        Elapse(0.5)
        assert.is_not_nil(NavegaoDB.flightTimes["1-3"])
    end)
end)
