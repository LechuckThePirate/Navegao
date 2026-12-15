local _, ns = ...

-- Navegao's buttons are icons, each saying what it does in a tooltip: a square of dark glass with the icon inside,
-- lit under the mouse, pressed down a pixel, greyed out when disabled.
--
-- An icon is { texture = path | fileID, coords = { l, r, t, b }, atlas = name, rotation = radians, color = { r, g, b } }.

local ICON_TRIM = { 0.08, 0.92, 0.08, 0.92 } -- the border of the game's spell and item icons, cut off
ns.ICON_TRIM = ICON_TRIM

local function showTip(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(self.tip, 1, 1, 1)
    if self.tipLine then GameTooltip:AddLine(self.tipLine, nil, nil, nil, true) end
    GameTooltip:Show()
end

local function setIcon(self, icon)
    local t = self.icon
    icon = icon or {}
    if icon.atlas and t.SetAtlas then
        t:SetTexCoord(0, 1, 0, 1)
        t:SetAtlas(icon.atlas)
    else
        t:SetTexture(icon.texture)
        local cd = icon.coords
        if cd then t:SetTexCoord(cd[1], cd[2], cd[3], cd[4]) else t:SetTexCoord(0, 1, 0, 1) end
    end
    t:SetRotation(icon.rotation or 0)
    local c = icon.color
    t:SetVertexColor(c and c[1] or 1, c and c[2] or 1, c and c[3] or 1)
    self.iconSpec = icon
end

-- The tooltip: its title and, under it, a line that can say how things stand ("on", "off"...).
local function setTip(self, tip, line)
    self.tip, self.tipLine = tip, line
    if GameTooltip:IsOwned(self) then showTip(self) end
end

-- A button `size` pixels square showing `icon`, saying `tip` on hover.
function ns.IconButton(parent, size, icon, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0.02, 0.06, 0.08, 0.7)
    b.edge = b:CreateTexture(nil, "BORDER")
    b.edge:SetPoint("TOPLEFT", -1, 1)
    b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
    b.edge:SetColorTexture(0.37, 0.83, 0.94, 0.45)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.light = b:CreateTexture(nil, "HIGHLIGHT")
    b.light:SetAllPoints()
    b.light:SetColorTexture(0.37, 0.83, 0.94, 0.25)
    b.SetIcon, b.SetTip = setIcon, setTip
    b:SetIcon(icon)
    b.tip = tip
    b:SetScript("OnEnter", showTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnMouseDown", function(self)
        if self:IsEnabled() then self.icon:SetPoint("TOPLEFT", 3, -3) end
    end)
    b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("TOPLEFT", 2, -2) end)
    b:SetScript("OnEnable", function(self) self.icon:SetDesaturated(false) self.icon:SetAlpha(1) end)
    b:SetScript("OnDisable", function(self) self.icon:SetDesaturated(true) self.icon:SetAlpha(0.4) end)
    b:SetScript("OnClick", onClick)
    return b
end
