dofile("setupTests.lua")

describe("Hearth", function()
    local ns
    before_each(function()
        WowMock.Reset()
        ns = NewNavegao(0.2, 0.2)
    end)

    it("learns home where the player stands when the game announces a new one", function()
        assert.is_nil(ns.HearthPoint())
        WowMock.bind = "Goldshire"
        FireEvent("CHAT_MSG_SYSTEM", "Goldshire is now your home.")
        local home = ns.HearthPoint()
        assert.are.equal("Goldshire", home.title)
        assert.are.equal(ns.PlayerPoint().x, home.x)
    end)

    it("doesn't move home on other system messages", function()
        WowMock.bind = "Goldshire"
        FireEvent("CHAT_MSG_SYSTEM", "x")
        StandAt(0.8, 0.8)
        FireEvent("CHAT_MSG_SYSTEM", "y")
        assert.are.equal(At(0.2, 0.2).x, ns.HearthPoint().x)
    end)

    it("learns home where the hearthstone took the player", function()
        WowMock.bind = "Lakeshire"
        StandAt(0.7, 0.3)
        FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 8690)
        assert.are.equal("Lakeshire", ns.HearthPoint().title)
        assert.are.equal(At(0.7, 0.3).y, ns.HearthPoint().y)
    end)

    it("forgets the place when the home's name changes elsewhere", function()
        WowMock.bind = "Goldshire"
        FireEvent("CHAT_MSG_SYSTEM", "")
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
        WowMock.bind = "Lakeshire"
        FireEvent("CHAT_MSG_SYSTEM", "") -- home here, at the middle
        ns.Route_Add(At(0.5, 0.3))
        for _, leg in ipairs(ns.Route().legs) do assert.are_not.equal("hearth", leg.kind) end
    end)
end)
