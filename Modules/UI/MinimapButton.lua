local ADDON, ns = ...
local L = ns.L

-- The button on the minimap's rim: a click shows or hides Navegao's window, a right click opens the options, and a
-- drag moves it round the rim. Where it sits and whether it shows are the character's (NavegaoCharDB.minimap).
-- Its default angle (DEFAULT_ANGLE, degrees from east, counter-clockwise) leaves room for Completao's, at 225.

local ICON = "Interface\\AddOns\\" .. ADDON .. "\\Icons\\Navegao.png"
local DEFAULT_ANGLE = 190
local button

local function place()
    local angle = math.rad(ns.char.minimap.angle)
    local radius = Minimap:GetWidth() / 2 + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function follow()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    ns.char.minimap.angle = math.deg((math.atan2 or math.atan)(cy / scale - my, cx / scale - mx))
    place()
end

local function create()
    button = CreateFrame("Button", "NavegaoMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetHighlightTexture(136477) -- Interface\Minimap\UI-Minimap-ZoomButton-Highlight

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 6, -5)
    background:SetTexture(136467) -- Interface\Minimap\UI-Minimap-Background

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(21, 21)
    icon:SetPoint("TOPLEFT", 5, -4)
    icon:SetTexture(ICON)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetPoint("TOPLEFT")
    border:SetTexture(136430) -- Interface\Minimap\MiniMap-TrackingBorder

    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(self, mouseButton)
        GameTooltip:Hide()
        if mouseButton == "RightButton" then
            ns.Options_Menu(self, true)
        else
            ns.Screen_Toggle()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", follow)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self:UnlockHighlight()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Navegao!!")
        local leg = ns.Route_CurrentLeg and ns.Route_CurrentLeg()
        if leg then GameTooltip:AddLine(ns.Route_Instruction(leg), 0.37, 0.83, 0.94, true) end
        GameTooltip:AddLine(L["Left-click: show or hide the window"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: options"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag: move"], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ns.Minimap_Init()
    if not Minimap then return end
    ns.char.minimap = ns.char.minimap or { angle = DEFAULT_ANGLE, hide = false }
    if not button then create() end
    place()
    button:SetShown(not ns.char.minimap.hide)
end

function ns.Minimap_IsShown()
    return not (ns.char and ns.char.minimap and ns.char.minimap.hide)
end

-- Shows or hides the button (/navegao minimap); says which.
function ns.Minimap_Toggle()
    if not button then return end
    ns.char.minimap.hide = not ns.char.minimap.hide
    button:SetShown(not ns.char.minimap.hide)
    return not ns.char.minimap.hide
end
