dofile("setupTests.lua")

describe("Work", function()
    local ns, clock

    before_each(function()
        WowMock.Reset()
        ns = LoadAddon()
        clock = 0
        _G.debugprofilestop = function()
            clock = clock + 3 -- every look at the clock, 3 ms gone
            return clock
        end
    end)

    after_each(function()
        _G.debugprofilestop = nil
    end)

    it("runs long work a slice a frame, giving way once the slice is spent", function()
        local steps = 0
        ns.Work_Start(function()
            for _ = 1, 4 do
                steps = steps + 1
                ns.Work_Yield()
            end
        end)
        assert.is_true(steps < 4)
        assert.is_true(ns.Work_Busy())
        for _ = 1, 10 do ns.Work_Step() end
        assert.are.equal(4, steps)
        assert.is_false(ns.Work_Busy())
    end)

    it("runs straight through outside a run", function()
        local steps = 0
        for _ = 1, 4 do
            steps = steps + 1
            ns.Work_Yield()
        end
        assert.are.equal(4, steps)
    end)

    it("drops the run under way when told to, or when another starts", function()
        local first, second = 0, 0
        ns.Work_Start(function()
            for _ = 1, 4 do first = first + 1; ns.Work_Yield() end
        end)
        ns.Work_Start(function() second = 1 end)
        for _ = 1, 10 do ns.Work_Step() end
        assert.is_true(first < 4)
        assert.are.equal(1, second)
        ns.Work_Start(function()
            for _ = 1, 4 do first = first + 1; ns.Work_Yield() end
        end)
        ns.Work_Cancel()
        assert.is_false(ns.Work_Busy())
    end)
end)
