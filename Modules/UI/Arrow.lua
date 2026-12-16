local _, ns = ...
local L = ns.L

-- The arrow: where to go now (the end of the walk under way, or the flight master about to be used), how far, and
-- what to do there. Navegao's own small window, or TomTom's arrow when TomTom is installed (the option "arrow":
-- "own", "tomtom", or nil for TomTom when there is one): then TomTom is given each leg's end as its waypoint, so its
-- arrow follows the route instead of pointing straight at the destination.

local frame
local tomtomUid, tomtomKey

local function useTomTom()
    local choice = ns.Option("arrow", nil)
    local has = TomTom ~= nil and TomTom.AddWaypoint ~= nil
    if choice == "own" then return false end
    return has
end
ns.Arrow_UsesTomTom = useTomTom

local function create()
    frame = CreateFrame("Frame", "NavegaoArrowFrame", UIParent)
    frame:SetSize(190, 96)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.SetOption("arrowPos", { point, relPoint, x, y })
    end)
    local pos = ns.Option("arrowPos", nil)
    if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("TOP", 0, -120) end

    frame.arrow = frame:CreateTexture(nil, "ARTWORK")
    frame.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    frame.arrow:SetSize(48, 48)
    frame.arrow:SetPoint("TOP", 0, 0)
    frame.dist = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.dist:SetPoint("TOP", frame.arrow, "BOTTOM", 0, 2)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.text:SetPoint("TOP", frame.dist, "BOTTOM", 0, -2)
    frame.text:SetWidth(190)
    frame.text:SetWordWrap(true)

    local since = 0
    frame:SetScript("OnUpdate", function(_, dt)
        since = since + dt
        if since < 0.05 then return end
        since = 0
        ns.Arrow_Update()
    end)
    frame:Hide()
end

-- Points the arrow (rotation, distance, the instruction). Called often while it is shown.
function ns.Arrow_Update()
    if not frame then return end
    local target, here = ns.Route_Target(), ns.PlayerPoint()
    local bearing = ns.Bearing(here, target)
    local facing = ns.PlayerFacing()
    if bearing and facing and not ns.Route_InFlight() then
        frame.arrow:SetRotation(bearing - facing)
        frame.arrow:Show()
    else
        frame.arrow:Hide()
    end
    local yards = target and ns.Route_DistanceToTarget()
    frame.dist:SetText(yards and ns.FormatDistance(yards) or "")
    local leg = ns.Route_CurrentLeg()
    frame.text:SetText(ns.Route_InFlight() and L["Flying..."] or ns.Route_Instruction(leg))
end

local function clearTomTom()
    if tomtomUid and TomTom and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid) end
    tomtomUid, tomtomKey = nil, nil
end

-- TomTom's waypoint follows the leg: set again only when the leg's end moves.
local function updateTomTom()
    local target = ns.Route_Target()
    if not target then clearTomTom() return end
    local map, x, y = ns.ZoneOf(target)
    if not map then clearTomTom() return end
    local key = ("%d:%.4f:%.4f"):format(map, x, y)
    if key == tomtomKey then return end
    clearTomTom()
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, x, y, {
        title = "Navegao!!: " .. ns.Route_Instruction(), persistent = false, minimap = true, world = true,
        crazy = true, from = "Navegao",
    })
    if ok then tomtomUid, tomtomKey = uid, key end
end

-- The route changed: the arrow shows (or TomTom gets the new leg) while there is a route.
function ns.Arrow_Refresh(route)
    local active = route ~= nil and (route.legs[1] ~= nil or route.failed ~= nil)
    if useTomTom() then
        if frame then frame:Hide() end
        if active then updateTomTom() else clearTomTom() end
        return
    end
    clearTomTom()
    if not active then
        if frame then frame:Hide() end
        return
    end
    if not frame then create() end
    frame:Show()
    ns.Arrow_Update()
end

function ns.Arrow_Frame()
    return frame
end
