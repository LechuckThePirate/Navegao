dofile("setupTests.lua")

describe("Search", function()
    local ns
    local saved = {}
    local GLOBALS = { "C_QuestLog", "C_AreaPoiInfo", "C_EncounterJournal", "C_DeathInfo", "IsShiftKeyDown", "IsControlKeyDown" }

    before_each(function()
        WowMock.Reset()
        for _, g in ipairs(GLOBALS) do saved[g] = _G[g] end
        _G.C_AreaPoiInfo, _G.C_EncounterJournal, _G.C_DeathInfo = nil, nil, nil
        ns = NewNavegao(0.5, 0.5)
        WowMock.maps[1415] = { name = "Eastern Kingdoms", mapType = 2, c = 0, top = 0, left = 0, h = 2000, w = 2000 }
        C_Map.GetMapChildrenInfo = function(map) return map == 1415 and { { mapID = 100 } } or {} end
        -- one place drawn on Testland's map: a 100 x 100 pixel piece whose middle is at (0.5, 0.6) of the map
        ns.MAP_OVERLAYS = { [100] = { { 100, 100, 451, 350.8, 55, {} } } }
        C_Map.GetAreaInfo = function(area) return area == 55 and "Campamento Taurajo" or nil end
        _G.C_QuestLog = {
            GetQuestsOnMap = function(map)
                return map == 100 and { { questID = 7, x = 0.2, y = 0.3 }, { questID = 8, x = 0.8, y = 0.8 } } or {}
            end,
            ReadyForTurnIn = function(id) return id == 8 end,
            GetTitleForQuestID = function(id) return id == 7 and "The Boar Hunt" or "Taurajo's Supplies" end,
        }
        ns.DrawnMap_Reset()
        ns.Search_Forget()
    end)
    after_each(function()
        for _, g in ipairs(GLOBALS) do _G[g] = saved[g] end
        C_Map.GetMapChildrenInfo, C_Map.GetAreaInfo = nil, nil
        ns.DrawnMap_Reset()
    end)

    local function names(list)
        local out = {}
        for i, e in ipairs(list) do out[i] = e.name end
        return out
    end

    it("folds names: lower case, no accents, no punctuation", function()
        assert.are.equal("campamento taurajo", ns.Search_Fold("  Campamento  Taurajo "))
        assert.are.equal("cima del trueno", ns.Search_Fold("Cima del Truéno"))
        assert.are.equal("gromgol", ns.Search_Fold("Grom'gol")) -- ("grom'g" finds it too: typed the same way)
        assert.are.equal("sentinel hill westfall", ns.Search_Fold("Sentinel Hill, Westfall"))
    end)

    it("finds flight masters of the player's faction, quests, places and zones", function()
        assert.are.same({ "Alpha" }, names(ns.Search_Find("alp")))
        assert.are.same({}, names(ns.Search_Find("horde post"))) -- the other faction's
        assert.are.same({ "Campamento Taurajo" }, names(ns.Search_Find("campamento")))
        assert.are.same({ "Testland" }, names(ns.Search_Find("testl")))
        assert.are.same({ "The Boar Hunt" }, names(ns.Search_Find("boar")))
    end)

    it("puts a quest at the spot the game's map shows for it", function()
        local quest = ns.Search_Find("boar")[1]
        assert.are.equal("quest", quest.kind)
        assert.are.equal(At(0.2, 0.3).x, quest.point.x)
        assert.are.equal(At(0.2, 0.3).y, quest.point.y)
    end)

    it("ranks the start of the name first, then a word's start, then quests before places", function()
        -- "Taurajo's Supplies" starts with it; "Campamento Taurajo" only has a word that does
        assert.are.same({ "Taurajo's Supplies", "Campamento Taurajo" }, names(ns.Search_Find("taurajo")))
        assert.are.same({ "Campamento Taurajo" }, names(ns.Search_Find("taurajo campamento"))) -- every word, any order
    end)

    it("with nothing typed, lists the quests, the nearest first", function()
        StandAt(0.75, 0.75)
        assert.are.same({ "Taurajo's Supplies", "The Boar Hunt" }, names(ns.Search_Find("")))
    end)

    it("names the docks by where the boat goes", function()
        TestBoat(ns)
        WowMock.maps[200] = { name = "Farland", mapType = 3, c = 1, top = 0, left = 0, h = 2000, w = 2000 }
        ns.Search_Forget()
        assert.are.same({ "Boat to Farland" }, names(ns.Search_Find("boat to far")))
    end)

    it("knows the hearthstone's home", function()
        WowMock.bind = "Goldshire"
        ns.char.bind = { name = "Goldshire", c = 0, x = -100, y = -100 }
        ns.Search_Forget()
        assert.are.same({ "Goldshire" }, names(ns.Search_Find("gold")))
    end)

    it("goes to a result: the route becomes it, Shift adds a stop", function()
        ns.Search_Go(ns.Search_Find("alpha")[1])
        assert.are.equal(1, #ns.Route_Stops())
        assert.are.equal("Alpha", ns.Route_Stops()[1].title)
        ns.Search_Go(ns.Search_Find("boar")[1], "stop")
        assert.are.equal(2, #ns.Route_Stops())
        assert.are.equal("The Boar Hunt", ns.Route_Stops()[2].title)
    end)

    describe("the box", function()
        local bar, results, rows

        before_each(function()
            ns.Screen_Show()
            bar, results, rows = ns.Search_Bar()
            bar.box.HasFocus = function() return true end
        end)

        it("sits at the top of the window with a magnifying glass", function()
            assert.are.equal("Interface\\Common\\UI-Searchbox-Icon", bar.glass._set.SetTexture[1])
            assert.are.equal(ns.Screen_Frame(), bar:GetParent())
        end)

        it("shows the matches as one types, and Enter goes to the selected one", function()
            bar.box:SetText("alp")
            WowMock.Fire(bar.box, "OnTextChanged")
            assert.is_true(results:IsShown())
            assert.are.equal("Alpha", rows[1].name:GetText())
            WowMock.Fire(bar.box, "OnEnterPressed")
            assert.are.equal("Alpha", ns.Route_Stops()[1].title)
            assert.are.equal("", bar.box:GetText())
        end)

        it("moves the selection with the arrows; Shift+Enter adds a stop", function()
            bar.box:SetText("taurajo")
            WowMock.Fire(bar.box, "OnTextChanged")
            WowMock.Fire(bar.box, "OnArrowPressed", "DOWN")
            _G.IsShiftKeyDown = function() return true end
            WowMock.Fire(bar.box, "OnEnterPressed")
            assert.are.equal("Campamento Taurajo", ns.Route_Stops()[1].title)
        end)

        it("a right-click on a result only shows it on the map", function()
            bar.box:SetText("alpha")
            WowMock.Fire(bar.box, "OnTextChanged")
            rows[1]:Click("RightButton")
            assert.are.equal(0, #ns.Route_Stops())
            assert.is_false(ns.Screen_IsFollowing())
        end)

        it("says so when nothing matches", function()
            bar.box:SetText("zzzz")
            WowMock.Fire(bar.box, "OnTextChanged")
            assert.is_true(results.empty:IsShown())
        end)
    end)
end)
