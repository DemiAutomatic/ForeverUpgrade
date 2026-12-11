local _, ns = ...

-- Shared, texture-free widgets for the settings and auction windows.
local UI = {}
ns.UI = UI
UI.backdrop = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
}

function UI.Surface(frame, inset)
    frame:SetBackdrop(UI.backdrop)
    if inset then
        frame:SetBackdropColor(0.065, 0.075, 0.09, 0.98)
    else
        frame:SetBackdropColor(0.035, 0.042, 0.055, 0.98)
    end
    frame:SetBackdropBorderColor(0.24, 0.25, 0.28, 1)
end

function UI.Text(parent, text, size, muted)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetFont("Fonts\\FRIZQT__.TTF", size or 12, "")
    label:SetTextColor(muted and 0.65 or 0.91, muted and 0.68 or 0.91, muted and 0.73 or 0.9)
    label:SetJustifyH("LEFT")
    label:SetText(text)
    return label
end

function UI.Selected(button, selected)
    button.selected = selected
    button:SetBackdropColor(selected and 0.22 or 0.095, selected and 0.18 or 0.11, selected and 0.1 or 0.135, 1)
    button:SetBackdropBorderColor(selected and 0.7 or 0.26, selected and 0.55 or 0.28, selected and 0.29 or 0.32, 1)
end

function UI.Button(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width or 120, height or 28)
    button:SetBackdrop(UI.backdrop)
    button:SetFontString(UI.Text(button, text, 12))
    button:GetFontString():SetPoint("CENTER")
    button:GetFontString():SetPoint("LEFT", 6, 0)
    button:GetFontString():SetPoint("RIGHT", -6, 0)
    button:GetFontString():SetJustifyH("CENTER")
    button:GetFontString():SetWordWrap(false)
    UI.Selected(button, false)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 0.86, 0.6, 0.08)
    button:SetScript("OnDisable", function(self) self:SetAlpha(0.45) end)
    button:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    return button
end

function UI.Edit(parent, width)
    local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    box:SetSize(width or 90, 26)
    box:SetAutoFocus(false)
    box:SetFontObject(GameFontHighlightSmall)
    box:SetTextInsets(8, 8, 0, 0)
    UI.Surface(box, true)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

function UI.Tip(widget, title, text)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 0.85, 0.7, 0.4)
        GameTooltip:AddLine(text, 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function UI.Scroll(parent, name)
    local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(520, 1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        if ns.Secret(delta) or type(delta) ~= "number" then return end
        local bar = self.ScrollBar or _G[name .. "ScrollBar"]
        if bar then bar:SetValue(bar:GetValue() - delta * 32) end
    end)
    scroll:SetScript("OnSizeChanged", function(self, width)
        content:SetWidth(math.max(1, width))
    end)
    return scroll, content
end

function UI.Fit(frame, width, height)
    local scale = math.min(1, (UIParent:GetWidth() - 32) / width, (UIParent:GetHeight() - 32) / height)
    frame:SetScale(math.max(0.1, scale))
end
