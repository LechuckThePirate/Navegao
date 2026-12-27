dofile("setupTests.lua")

describe("QuestieBridge", function()
    local ns
    local saved = {}
    local GLOBALS = { "Questie", "QuestieLoader", "NavegaoQuestieIcon1", "NavegaoQuestieIcon2", "NavegaoQuestieIcon3",
        "NavegaoQuestieIcon4", "NavegaoQuestieIcon5", "C_QuestLog",
        "LibQuestieDB", "GetNumQuestLogEntries", "GetQuestLogTitle" }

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
        _G.LibQuestieDB = nil
        ns = NewNavegao(0.5, 0.5)
        ns.Questie_Reset()
        ns.Search_Forget()
    end)
    after_each(function()
        for _, g in ipairs(GLOBALS) do _G[g] = saved[g] end
    end)

    -- QuestieDB as installed: "The Boar Hunt" (7) in the log asks to slay Young Boars (two spawns on Testland, area
    -- 12), to use a Boar Trap (done already) and for Boar Ribs, dropped by Old Boars (one spawn in area 13, a subzone
    -- of 12).
    local function fakeQuestieDB()
        local npcs = { [301] = { "Young Boar", { [12] = { { 20, 30 }, { 80, 80 } } } }, [302] = { "Old Boar", { [13] = { { 10, 10 } } } } }
        _G.LibQuestieDB = {
            RequireContract = function(v) return v == 4 end,
            Quest = {
                objectives = function(id) return id == 7 and { { { 301 } }, { { 401 } }, { { 501 } } } or {} end,
                triggerEnd = function() return nil end,
                name = function() return "The Boar Hunt" end,
            },
            Npc = { spawns = function(id) return npcs[id][2] end, name = function(id) return npcs[id][1] end },
            Object = { spawns = function() return { [12] = { { 50, 50 } } } end, name = function() return "Boar Trap" end },
            Item = { npcDrops = function() return { 302 } end, objectDrops = function() return nil end },
            ObjectiveFirst = {},
            Support = { Get = function(name)
                return name == "ZoneDB" and { private = { areaIdToUiMapId = "return { [12] = 100 }",
                    subZoneToParentZone = "return { [13] = 12 }" } } or nil
            end },
        }
        _G.GetNumQuestLogEntries = function() return 2 end
        _G.GetQuestLogTitle = function(i)
            if i == 1 then return "Elwynn", nil, nil, true end -- a header
            return "The Boar Hunt", 5, nil, false, nil, nil, nil, 7
        end
        _G.C_QuestLog = { GetQuestObjectives = function()
            return { { finished = false }, { finished = true }, { finished = false } }
        end }
    end

    it("with QuestieDB, works out where each objective still to do can be done", function()
        fakeQuestieDB()
        assert.are.equal("questiedb", ns.Questie_Source())
        local byTarget = {}
        for _, o in ipairs(ns.Questie_Objectives()) do
            byTarget[o.target] = byTarget[o.target] or {}
            table.insert(byTarget[o.target], o)
        end
        assert.are.equal(2, #byTarget["Young Boar"]) -- both spawns, a sword
        assert.are.equal("Interface\\Cursor\\Attack", byTarget["Young Boar"][1].point.pin.texture)
        assert.is_nil(byTarget["Boar Trap"]) -- done
        local ribs = byTarget["Old Boar"][1] -- the ribs: where their dropper spawns, a bag
        assert.are.equal("Interface\\Cursor\\Pickup", ribs.point.pin.texture)
        assert.are.equal("The Boar Hunt", ribs.quest)
        assert.are.equal(At(0.1, 0.1).x, ribs.point.x)
    end)

    it("/navegao objectives says what each step finds", function()
        fakeQuestieDB()
        SlashCmdList.NAVEGAO("objectives")
        local text = table.concat(WowMock.printed, "\n")
        assert.matches("source: questiedb", text, 1, true)
        assert.matches("areas with a map: 2", text, 1, true)
        assert.matches("7 The Boar Hunt: monster 301:2, object(done) 401:1, item 501:1", text, 1, true)
    end)

    it("reads the log through C_QuestLog.GetInfo where the client has it (Forever), IsComplete too", function()
        fakeQuestieDB()
        _G.GetQuestLogTitle, _G.GetNumQuestLogEntries = nil, nil
        local complete = false
        _G.C_QuestLog.GetNumQuestLogEntries = function() return 2 end
        _G.C_QuestLog.GetInfo = function(i)
            if i == 1 then return { title = "Elwynn", isHeader = true, questID = 0 } end
            return { title = "The Boar Hunt", questID = 7, isHeader = false }
        end
        _G.C_QuestLog.IsComplete = function() return complete end
        assert.are.equal(3, #ns.Questie_Objectives()) -- two boars, one dropper of the ribs
        complete = true
        ns.Questie_Reset()
        assert.are.same({}, ns.Questie_Objectives())
    end)

    it("with QuestieDB, Questie's own icons are used when it runs", function()
        fakeQuestieDB()
        _G.Questie = { usedIcons = { [1] = "slay.blp", [2] = "loot.blp" } }
        local o = ns.Questie_Objectives()[1]
        assert.matches("%.blp$", o.point.pin.texture)
    end)

    it("leaves out a quest already complete, and QuestieDB of another contract", function()
        fakeQuestieDB()
        _G.GetQuestLogTitle = function(i)
            if i == 1 then return "Elwynn", nil, nil, true end
            return "The Boar Hunt", 5, nil, false, nil, 1, nil, 7
        end
        assert.are.same({}, ns.Questie_Objectives())
        _G.LibQuestieDB.RequireContract = function() return false end
        ns.Questie_Reset()
        assert.is_nil(ns.Questie_Source())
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
        ns.Questie_Reset()
        assert.are.equal(2, #ns.Questie_Objectives())
    end)

    it("shows them on Navegao's map as a layer", function()
        fakeQuestie()
        local n = 0
        for _, p in ipairs(ns.Layers_Pins(0)) do if p.layer == "questie" then n = n + 1 end end
        assert.are.equal(3, n)
    end)

    it("reads Questie's \"!\": the quests one can take, where, who gives them, on their own layer", function()
        fakeQuestie()
        _G.NavegaoQuestieIcon5.data.Type = "available"
        _G.NavegaoQuestieIcon5.data.QuestData = { name = "Wanted: Hogger", level = 11 }
        assert.is_true(ns.Questie_GiversAvailable())
        local list = ns.Questie_Givers()
        assert.are.equal(1, #list)
        local g = list[1]
        assert.are.equal(9, g.questID)
        assert.are.equal("Wanted: Hogger", g.quest)
        assert.are.equal("Somebody", g.giver)
        assert.are.equal("available.blp", g.point.pin.texture)
        assert.are.equal(9, g.point.pin.questID)
        assert.matches("[11] Wanted: Hogger", g.point.pin.title, 1, true)
        assert.are.equal(At(0.4, 0.4).x, g.point.x)
        local givers, objectives = 0, 0
        for _, p in ipairs(ns.Layers_Pins(0)) do
            if p.layer == "givers" then givers = givers + 1 elseif p.layer == "questie" then objectives = objectives + 1 end
        end
        assert.are.equal(1, givers)
        assert.are.equal(3, objectives) -- the "!" is not an objective
        local found = ns.Search_Find("hogger")
        assert.are.equal("giver", found[1].kind)
        assert.are.equal("Somebody", found[1].detail)
        assert.are.equal(1, #ns.Search_Find("somebody"))
    end)

    describe("Alt-click on its icons", function()
        local icon, focus, wasShown, wasFoci
        before_each(function()
            wasShown, wasFoci = WorldMapFrame._shown, _G.GetMouseFoci
            WorldMapFrame._shown = true
            WowMock.alt = true
            icon = { GetName = function() return "QuestieFrame12" end, UiMapID = 100, x = 20, y = 30,
                data = { Id = 7, Type = "monster", Name = "Young Boar", QuestData = { name = "The Boar Hunt" } } }
            focus = icon
            _G.GetMouseFoci = function() return { focus } end
        end)
        after_each(function()
            WorldMapFrame._shown, _G.GetMouseFoci = wasShown, wasFoci
        end)
        local function click(button)
            FireEvent("GLOBAL_MOUSE_DOWN", button or "LeftButton")
            FireEvent("GLOBAL_MOUSE_UP", button or "LeftButton")
            return ns.Route_Stops()
        end

        it("adds a stop where the icon is, named after what is there", function()
            local stops = click()
            assert.are.equal(1, #stops)
            assert.are.equal("Young Boar", stops[1].title)
            assert.are.equal(At(0.2, 0.3).x, stops[1].x)
            assert.are.equal(At(0.2, 0.3).y, stops[1].y)
        end)

        it("names a quest to take after the quest, townsfolk after their tooltip", function()
            icon.data.Type = "available"
            assert.are.equal("The Boar Hunt", click()[1].title)
            icon.data = { Type = "manual", ManualTooltipData = { Title = "Innkeeper" } }
            assert.are.equal("Innkeeper", click()[2].title)
        end)

        it("adds nothing without Alt, with another button, or with the map closed", function()
            assert.are.equal(0, #click("RightButton"))
            WowMock.alt = false
            assert.are.equal(0, #click())
            WowMock.alt = true
            WorldMapFrame._shown = false
            assert.are.equal(0, #click())
        end)

        it("adds nothing on the minimap's icons, other frames, or a drag that ends on an icon", function()
            icon.miniMapIcon = true
            assert.are.equal(0, #click())
            icon.miniMapIcon = nil
            focus = { GetName = function() return "SomethingElse" end, data = {}, UiMapID = 100, x = 1, y = 1 }
            assert.are.equal(0, #click())
            FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
            focus = icon
            FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
            assert.are.equal(0, #ns.Route_Stops())
        end)
    end)

    it("without Questie there are no quests to take", function()
        assert.is_false(ns.Questie_GiversAvailable())
        assert.are.same({}, ns.Questie_Givers())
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
