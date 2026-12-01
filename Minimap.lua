local _, ns = ...

local function Position(button)
    local angle = ns.char.minimapAngle
    -- Saved positions are in radians; the initial position is bottom-left.
    if not ns.IsFiniteNumber(angle) then angle = math.rad(225) end
    local x, y = math.cos(angle), math.sin(angle)
    if type(GetMinimapShape) == "function" and GetMinimapShape() == "SQUARE" then
        local edge = math.max(math.abs(x), math.abs(y))
        x, y = x / edge, y / edge
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER",
        x * (Minimap:GetWidth() / 2 + 8), y * (Minimap:GetHeight() / 2 + 8))
end

local function Drag(button)
    local cx, cy = Minimap:GetCenter()
    if not cx or not cy then return end
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    x, y = x / scale - cx, y / scale - cy
    if x == 0 and y == 0 then return end
    ns.char.minimapAngle = math.atan2(y, x)
    Position(button)
end

function ns.RefreshMinimap()
    if not ns.char or not Minimap then return end
    local button = ns.minimapButton
    if not button then
        button = CreateFrame("Button", "ForeverUpgradeMinimapButton", Minimap)
        ns.minimapButton = button
        button:SetSize(31, 31)
        button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:RegisterForDrag("LeftButton")
        button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("TOPLEFT", 9, -7)
        icon:SetTexture("Interface\\AddOns\\ForeverUpgrade\\Media\\UpgradeArrow")
        local background = button:CreateTexture(nil, "BACKGROUND")
        background:SetSize(26, 26)
        background:SetPoint("CENTER", icon, "CENTER")
        background:SetColorTexture(0.035, 0.042, 0.055, 1)
        local mask = button:CreateMaskTexture()
        mask:SetAllPoints(background)
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        background:AddMaskTexture(mask)
        local border = button:CreateTexture(nil, "OVERLAY")
        border:SetSize(54, 54)
        border:SetPoint("TOPLEFT")
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

        button:SetScript("OnMouseDown", function(self) self.dragged = false end)
        button:SetScript("OnClick", function(self, mouseButton)
            if self.dragged then return end
            if mouseButton == "RightButton" then
                ns.ToggleAuction()
            else
                ns.ToggleOptions()
            end
        end)
        button:SetScript("OnDragStart", function(self)
            self.dragged = true
            GameTooltip:Hide()
            self:SetScript("OnUpdate", Drag)
        end)
        button:SetScript("OnDragStop", function(self)
            self:SetScript("OnUpdate", nil)
            Drag(self)
        end)
        button:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
        ns.UI.Tip(button, "Forever Upgrade",
            "Left-click: open settings.\nRight-click: auction upgrades.\nDrag: move around the minimap.\n/fu minimap: hide or show this button.")
        Minimap:HookScript("OnSizeChanged", function() Position(button) end)
    end
    Position(button)
    button:SetShown(not ns.char.minimapHidden)
end
