dofile("setupTests.lua")

describe("Hearth", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.2, 0.2)
    end)

    it("learns home where the player stands when the game announces a new one", function()
        assert.is_nil(ns.HearthPoint())
        BindHere("Goldshire")
        local home = ns.HearthPoint()
        assert.are.equal("Goldshire", home.title)
        assert.are.equal(ns.PlayerPoint().x, home.x)
    end)

    it("doesn't move home on other system messages", function()
        BindHere("Goldshire")
        StandAt(0.8, 0.8)
        FireEvent("CHAT_MSG_SYSTEM", "y")
        assert.are.equal(At(0.2, 0.2).x, ns.HearthPoint().x)
    end)

    it("doesn't take any place for home by another system message, with none known yet", function()
        WowMock.bind = "Lakeshire"
        FireEvent("CHAT_MSG_SYSTEM", "You receive 5 copper.")
        FireEvent("CHAT_MSG_SYSTEM", " is now your home.")
        assert.is_nil(ns.HearthPoint())
    end)

    it("learns home in a language that numbers the name", function()
        local text = ERR_DEATHBIND_SUCCESS_S
        _G.ERR_DEATHBIND_SUCCESS_S = "Home (%1$s) set."
        WowMock.bind = "Lakeshire"
        FireEvent("CHAT_MSG_SYSTEM", "Home (Lakeshire) set.")
        _G.ERR_DEATHBIND_SUCCESS_S = text
        assert.are.equal("Lakeshire", ns.HearthPoint().title)
    end)

    it("takes the flight master of the town with home's name until the place is learnt", function()
        ns.TAXI_NODES[1][6] = "Alpha, Testland"
        ns.Taxi_Changed()
        WowMock.bind = "Alpha"
        assert.are.equal(At(0.1, 0.1).x, ns.HearthPoint().x)
        BindHere("Alpha")
        assert.are.equal(At(0.2, 0.2).x, ns.HearthPoint().x)
    end)

    it("drops a home saved by an older version, keeps one learnt since", function()
        WowMock.bind = "Lakeshire"
        local bind = { c = 0, x = -5, y = -5, name = "Lakeshire" }
        assert.is_nil(NewNavegao(0.2, 0.2, { bind = bind }).HearthPoint())
        bind.sure = true
        assert.are.equal(-5, NewNavegao(0.2, 0.2, { bind = bind }).HearthPoint().x)
    end)

    it("learns home where the hearthstone took the player without a loading screen", function()
        WowMock.bind = "Lakeshire"
        local after, late = C_Timer.After, nil
        C_Timer.After = function(_, f) late = f end
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 8690)
        C_Timer.After = after
        StandAt(0.7, 0.3)
        late()
        assert.are.equal(At(0.7, 0.3).y, ns.HearthPoint().y)
    end)

    it("learns home where the hearthstone took the player", function()
        WowMock.bind = "Lakeshire"
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 8690)
        assert.is_nil(ns.HearthPoint()) -- still where it was cast: not home
        StandAt(0.7, 0.3)
        FireEvent("PLAYER_ENTERING_WORLD")
        assert.are.equal("Lakeshire", ns.HearthPoint().title)
        assert.are.equal(At(0.7, 0.3).y, ns.HearthPoint().y)
    end)

    it("forgets the place when the home's name changes elsewhere", function()
        BindHere("Goldshire")
        WowMock.bind = "Elsewhere"
        assert.is_nil(ns.HearthPoint())
    end)

    it("is ready with a hearthstone off cooldown only", function()
        assert.is_true(ns.HearthReady())
        WowMock.time = 100
        WowMock.hearthCooldown = { 50, 3600 }
        assert.is_false(ns.HearthReady())
        WowMock.hearthCooldown = { 0, 0 }
        WowMock.hearthstones = 0
        assert.is_false(ns.HearthReady())
    end)

    it("just used, is not ready even while the game tells no cooldown yet (the loading screen)", function()
        WowMock.bind = "Lakeshire"
        WowMock.time = 100
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 8690)
        assert.is_false(ns.HearthReady())
        WowMock.time = 300
        assert.is_true(ns.HearthReady())
    end)

    it("is no way from home itself", function()
        BindHere("Lakeshire") -- home here, at the middle
        ns.Route_Add(At(0.5, 0.3))
        for _, leg in ipairs(ns.Route().legs) do assert.are_not.equal("hearth", leg.kind) end
    end)
end)
