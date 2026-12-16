local _, ns = ...

-- Long work (a replan over the terrain takes a tenth of a second or more) run in slices of BUDGET_MS a frame, so the
-- game never stalls on it: a coroutine resumed every frame (ns.Work_Step) that gives way (ns.Work_Yield, called now and
-- then from inside the long loops) once its slice is spent. Outside such a run ns.Work_Yield does nothing, so the
-- same code also runs straight through when called at once. One run at a time: a new one drops the old.
local BUDGET_MS = 4

local function now()
    if debugprofilestop then return debugprofilestop() end
    return GetTime() * 1000
end

local job, sliceStart, startedAt

function ns.Work_Yield()
    if job and coroutine.running() == job and now() - sliceStart > BUDGET_MS then coroutine.yield() end
end

function ns.Work_Busy()
    return job ~= nil
end

-- How long the run under way has been going (GetTime seconds), nil with none.
function ns.Work_Age()
    return job and startedAt and GetTime() - startedAt or nil
end

-- Drops the run under way, if any.
function ns.Work_Cancel()
    job = nil
end

-- One more slice of the run under way.
function ns.Work_Step()
    local co = job
    if not co then return end
    sliceStart = now()
    local ok, err = coroutine.resume(co)
    if job == co and coroutine.status(co) == "dead" then job = nil end
    if not ok then
        if job == co then job = nil end
        if geterrorhandler then geterrorhandler()(err) else error(err) end
    end
end

-- Starts f in slices (its first one now).
function ns.Work_Start(f)
    job = coroutine.create(f)
    startedAt = GetTime()
    ns.Work_Step()
end
