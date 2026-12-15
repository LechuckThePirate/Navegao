local _, ns = ...

-- Completao!! (a sibling addon: quest chains) opens a quest's detail through its public API, `CompletaoAPI`:
-- a click on a quest's pin (in the log, or an objective's) opens it there. Nothing happens without Completao, or for
-- a quest it doesn't know.

local function api()
    local a = CompletaoAPI
    return type(a) == "table" and type(a.HasQuest) == "function" and type(a.ShowQuest) == "function" and a or nil
end

-- Whether a click would open the quest in Completao.
function ns.Completao_Has(questID)
    local a = api()
    if not (a and type(questID) == "number") then return false end
    local ok, has = pcall(a.HasQuest, questID)
    return ok and has == true
end

-- Opens the quest in Completao's window; false when it can't.
function ns.Completao_ShowQuest(questID)
    if not ns.Completao_Has(questID) then return false end
    local ok, shown = pcall(CompletaoAPI.ShowQuest, questID)
    return ok and shown ~= false
end
