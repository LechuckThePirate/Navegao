dofile("setupTests.lua")

describe("QuestieBridge", function()
    local ns
    local saved = {}
    local GLOBALS = { "Questie", "QuestieLoader", "NavegaoQuestieIcon1", "NavegaoQuestieIcon2", "NavegaoQuestieIcon3",
        "NavegaoQuestieIcon4", "NavegaoQuestieIcon5", "C_QuestLog" }

    -- Questie as it runs: a quest with two boars to slay on Testland (and the minimap twin of one), a bag to loot, and
    -- the "!" of a quest one could take (not an objective).
    local function fakeQuestie()
        local quest = { name = "The Boar Hunt" }
        local function icon(name, questID, iconType, x, y, target, minimap)
            _G[name] = { data = { Id = questID, Icon = iconType, Name = target, QuestData = quest }, UiMapID = 100,
                x = x, y = y, miniMapIcon = minimap or false }
            return name
        end
        local map = { questIdFrames = {
            [7] = {
                a = icon("NavegaoQuestieIcon1", 7, 1, 20, 30, "Young Boar"),
                b = icon("NavegaoQuestieIcon2", 7, 1, 80, 80, "Young Boar"),
                c = icon("NavegaoQuestieIcon3", 7, 1, 20, 30, "Young Boar", true),
                d = icon("NavegaoQuestieIcon4", 7, 2, 50, 10, "Boar Ribs"),
            },
            [9] = { e = icon("NavegaoQuestieIcon5", 9, 6, 40, 40, "Somebody") },
        } }
        _G.Questie = { usedIcons = { [1] = "slay.blp", [2] = "loot.blp", [6] = "available.blp" } }
        _G.QuestieLoader = { ImportModule = function(_, name) return name == "QuestieMap" and map or {} end }
    end

    before_each(function()
        WowMock.Reset()
        for _, g in ipairs(GLOBALS) do saved[g] = _G[g] end
        _G.C_QuestLog = nil
        ns = NewNavegao(0.5, 0.5)
        ns.Search_Forget()
    end)
    after_each(function()
        for _, g in ipairs(GLOBALS) do _G[g] = saved[g] end
    end)

    it("without Questie there is nothing, and its layer is greyed out", function()
        assert.is_false(ns.Questie_Available())
        assert.are.same({}, ns.Questie_Objectives())
    end)

    it("reads Questie's objective icons on the world map: where, which icon, the target and the quest", function()
        fakeQuestie()
        assert.is_true(ns.Questie_Available())
        local list = ns.Questie_Objectives()
        assert.are.equal(3, #list) -- the minimap twin and the "!" left out
        local loot
        for _, o in ipairs(list) do if o.target == "Boar Ribs" then loot = o end end
        assert.are.equal("The Boar Hunt", loot.quest)
        assert.are.equal("loot.blp", loot.point.pin.texture)
        assert.are.equal(At(0.5, 0.1).x, loot.point.x)
        assert.are.equal(At(0.5, 0.1).y, loot.point.y)
    end)

    it("skips a pooled frame that now belongs to another quest", function()
        fakeQuestie()
        _G.NavegaoQuestieIcon4.data.Id = 42
        assert.are.equal(2, #ns.Questie_Objectives())
    end)

    it("shows them on Navegao's map as a layer", function()
        fakeQuestie()
        local n = 0
        for _, p in ipairs(ns.Layers_Pins(0)) do if p.layer == "questie" then n = n + 1 end end
        assert.are.equal(3, n)
    end)

    it("finds each target once, at its spot nearest the player, by its name or its quest's", function()
        fakeQuestie()
        StandAt(0.75, 0.75)
        local found = ns.Search_Find("young boar")
        assert.are.equal(1, #found)
        assert.are.equal("objective", found[1].kind)
        assert.are.equal("The Boar Hunt", found[1].detail)
        assert.are.equal(At(0.8, 0.8).x, found[1].point.x) -- the nearer of the two
        assert.are.equal(2, #ns.Search_Find("boar hunt")) -- the boars and the ribs
    end)
end)
