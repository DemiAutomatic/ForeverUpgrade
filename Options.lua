local _, ns = ...

local boxes = {}
local UI = ns.UI

local function SavePosition(frame)
    if not ns.char then
        return
    end
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point and x and y then
        ns.char.window = { point = point, relPoint = relPoint, x = x, y = y }
    end
end

local function RestorePosition(frame)
    local window = ns.char and ns.char.window
    frame:ClearAllPoints()
    if window and window.point and window.x and window.y then
        frame:SetPoint(window.point, UIParent, window.relPoint or window.point, window.x, window.y)
    else
        frame:SetPoint("CENTER")
    end
end

function ns.RefreshOptions()
    local frame = ns.frame
    if not frame or not frame:IsShown() then
        return
    end
    local info = ns.GetSpecInfo()
    local class = ns.ClassFile()
    local weights = ns.MergedWeights(class, info.spec)
    frame.status:SetText(info.summary or "")
    frame.custom:SetChecked(info.custom and true or false)
    if frame.profile then
        frame.profile:SetText((info.label or info.spec or "Auto") .. "  /  " .. (info.phase == "max" and "Level 60" or "Leveling"))
        frame.weightMode:SetText(info.custom and "Custom weights active" or "Recommended weights active")
    end
    if frame.reset then frame.reset:SetText("Reset this phase"); frame.resetArmed = nil end
    if frame.toggles then
        for i = 1, #frame.toggles do
            local check = frame.toggles[i]
            check:SetChecked(ns.char and ns.char[check.key] ~= false)
        end
    end

    if frame.specButtons then
        for i = 1, #frame.specButtons do
            local button = frame.specButtons[i]
            local spec = button.spec
            local label = spec and (ns.SPEC_LABEL[spec] or spec) or "Auto"
            local selected = false
            if not spec and info.mode ~= "manual" then
                selected = true
            elseif spec and info.mode == "manual" and spec == info.spec then
                selected = true
            end
            if selected then
                UI.Selected(button, true)
            else
                UI.Selected(button, false)
            end
            button:SetText(label)
        end
    end

    if frame.phaseButtons then
        for i = 1, #frame.phaseButtons do
            local button = frame.phaseButtons[i]
            local selected = false
            if button.phase == nil then
                selected = info.phaseAuto and true or false
            else
                selected = (not info.phaseAuto) and button.phase == info.phase
            end
            if selected then
                UI.Selected(button, true)
            else
                UI.Selected(button, false)
            end
        end
    end

    if ns.RefreshGearSets then
        ns.RefreshGearSets()
    end

    for i = 1, #boxes do
        local box = boxes[i]
        if not box:HasFocus() then
            local value = weights[box.statKey]
            if value == nil then
                value = ns.ResolveWeight(weights, box.statKey) or 0
            end
            box.value = value
            box:SetText(ns.FormatNum(value))
        end
    end
end

local function CommitBox(box)
    if box.editGeneration and box.editGeneration ~= ns.cacheGen then
        -- A spec/phase/reset action changed the row while this field held focus.
        local weights = ns.MergedWeights()
        box.value = weights[box.statKey] or ns.ResolveWeight(weights, box.statKey) or 0
        box:SetText(ns.FormatNum(box.value))
        box.editGeneration = ns.cacheGen
        return
    end
    local text = (box:GetText() or ""):gsub(",", ".")
    if text == "" then
        text = "0"
    end
    local number = tonumber(text)
    if not ns.IsFiniteNumber(number) then
        box:SetText(ns.FormatNum(box.value or 0))
        return
    end
    -- Focus loss, Escape, and the second commit after Enter are not edits.
    -- Compare displayed text too: the UI rounds weights to two decimals.
    if number == box.value or text == ns.FormatNum(box.value or 0) then
        return
    end
    box.value = number
    ns.SetWeight(box.statKey, number)
end

local function Heading(parent, title, note)
    local heading = UI.Text(parent, title, 20)
    heading:SetPoint("TOPLEFT", 0, 0)
    local help = UI.Text(parent, note, 12, true)
    help:SetPoint("TOPLEFT", 0, -30)
    help:SetPoint("TOPRIGHT", 0, -30)
    help:SetJustifyV("TOP")
    help:SetWordWrap(true)
    help:SetHeight(38)
end

local function Section(parent, title, y)
    local text = UI.Text(parent, title, 12)
    text:SetTextColor(0.83, 0.69, 0.42)
    text:SetPoint("TOPLEFT", 0, y)
    return text
end

local function ClearEdits()
    for i = 1, #boxes do boxes[i]:ClearFocus() end
end

function ns.BuildOptions()
    if ns.frame then return end
    local frame = CreateFrame("Frame", "ForeverUpgradeFrame", UIParent, "BackdropTemplate")
    ns.frame = frame
    frame:SetSize(820, 640)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    UI.Surface(frame)
    UI.Fit(frame, 820, 640)
    frame:Hide()
    tinsert(UISpecialFrames, "ForeverUpgradeFrame")
    RestorePosition(frame)

    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 16, -8)
    drag:SetPoint("TOPRIGHT", -100, -8)
    drag:SetHeight(48)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() frame:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition(frame)
    end)
    local title = UI.Text(drag, "Forever Upgrade", 20)
    title:SetPoint("LEFT", 4, 0)
    local close = UI.Button(frame, "Close", 70)
    close:SetPoint("TOPRIGHT", -16, -18)
    close:SetScript("OnClick", function() frame:Hide() end)

    local sidebar = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    sidebar:SetPoint("TOPLEFT", 12, -68)
    sidebar:SetPoint("BOTTOMLEFT", 12, 46)
    sidebar:SetWidth(170)
    UI.Surface(sidebar, true)
    local navTitle = UI.Text(sidebar, "YOUR CHARACTER", 10, true)
    navTitle:SetPoint("TOPLEFT", 14, -18)
    local profile = UI.Text(sidebar, "", 12)
    profile:SetPoint("TOPLEFT", 14, -42)
    profile:SetWidth(142)
    profile:SetHeight(42)
    profile:SetJustifyV("TOP")
    profile:SetWordWrap(true)
    frame.profile = profile
    local saved = UI.Text(sidebar, "Settings save automatically\non this character.", 11, true)
    saved:SetPoint("BOTTOMLEFT", 14, 18)
    saved:SetWidth(142)
    saved:SetWordWrap(true)

    frame.pages, frame.nav = {}, {}
    local pageInfo = { { "overview", "Overview" }, { "weights", "Stat weights" }, { "gear", "Gear sets" } }
    local function SelectPage(key)
        ClearEdits()
        if frame.search then frame.search:ClearFocus() end
        frame.activePage = key
        for name, page in pairs(frame.pages) do page:SetShown(name == key) end
        for name, button in pairs(frame.nav) do UI.Selected(button, name == key) end
        ns.RefreshOptions()
    end
    frame.SelectPage = SelectPage
    for i = 1, #pageInfo do
        local key, label = pageInfo[i][1], pageInfo[i][2]
        local page = CreateFrame("Frame", nil, frame)
        page:SetPoint("TOPLEFT", 206, -82)
        page:SetPoint("BOTTOMRIGHT", -28, 60)
        page:Hide()
        frame.pages[key] = page
        local button = UI.Button(sidebar, label, 146, 34)
        button:SetPoint("TOPLEFT", 12, -100 - (i - 1) * 42)
        button:SetScript("OnClick", function() SelectPage(key) end)
        frame.nav[key] = button
    end
    local auction = UI.Button(sidebar, "Auction upgrades", 146, 34)
    auction:SetPoint("TOPLEFT", 12, -244)
    auction:SetScript("OnClick", function() if ns.ShowAuction then ns.ShowAuction() end end)
    UI.Tip(auction, "Auction upgrades", "Find gear within your budget. Visit an auctioneer to scan current listings.")

    local overview = frame.pages.overview
    Heading(overview, "Make every upgrade count", "Choose how gear is scored and where upgrade suggestions appear.")
    Section(overview, "SPECIALIZATION", -78)
    local specs = ns.SpecsForClass(ns.ClassFile())
    local choices = { { label = "Auto" } }
    for i = 1, #specs do choices[#choices + 1] = { spec = specs[i], label = ns.SPEC_LABEL[specs[i]] or specs[i] } end
    frame.specButtons = {}
    local width = (586 - (#choices - 1) * 6) / #choices
    for i = 1, #choices do
        local choice = choices[i]
        local button = UI.Button(overview, choice.label, width, 30)
        button:SetPoint("TOPLEFT", (i - 1) * (width + 6), -102)
        button.spec = choice.spec
        button:SetScript("OnClick", function(self) ns.SetManualSpec(self.spec) end)
        frame.specButtons[i] = button
    end
    Section(overview, "PROGRESSION", -154)
    frame.phaseButtons = {}
    local phases = { { label = "Auto" }, { label = "Leveling", phase = "leveling" }, { label = "Level 60", phase = "max" } }
    for i = 1, #phases do
        local button = UI.Button(overview, phases[i].label, 120, 30)
        button.phase = phases[i].phase
        button:SetPoint("TOPLEFT", (i - 1) * 128, -178)
        button:SetScript("OnClick", function(self) ns.SetPhase(self.phase) end)
        frame.phaseButtons[i] = button
    end
    local status = UI.Text(overview, "", 11, true)
    status:SetPoint("TOPLEFT", 0, -220)
    status:SetPoint("TOPRIGHT", 0, -220)
    status:SetHeight(54)
    status:SetJustifyV("TOP")
    status:SetWordWrap(true)
    frame.status = status
    Section(overview, "UPGRADE SUGGESTIONS", -288)
    local toggleInfo = {
        { key = "bagAdvisor", label = "Bags", note = "Mark upgrades in your bags." },
        { key = "lootAdvisor", label = "Loot", note = "Highlight useful loot drops." },
        { key = "questAdvisor", label = "Quest rewards", note = "Compare rewards before choosing." },
        { key = "otherSpecs", label = "Other specializations", note = "Include your other specs in tooltips." },
    }
    frame.toggles = {}
    for i = 1, #toggleInfo do
        local info = toggleInfo[i]
        local x, y = ((i - 1) % 2) * 298, -314 - math.floor((i - 1) / 2) * 66
        local check = CreateFrame("CheckButton", nil, overview, "UICheckButtonTemplate")
        check:SetPoint("TOPLEFT", x - 4, y)
        check.key = info.key
        local label = UI.Text(overview, info.label, 12)
        label:SetPoint("LEFT", check, "RIGHT", 4, 0)
        local note = UI.Text(overview, info.note, 11, true)
        note:SetPoint("TOPLEFT", x + 32, y - 30)
        note:SetWidth(246)
        note:SetWordWrap(true)
        check:SetScript("OnClick", function(self)
            if ns.char then ns.char[self.key] = self:GetChecked() and true or false; ns.Changed() end
        end)
        frame.toggles[i] = check
    end
    local tip = UI.Text(overview, "Hold Shift over an item for the scoring breakdown.", 12, true)
    tip:SetPoint("BOTTOMLEFT", 0, 8)

    local weights = frame.pages.weights
    Heading(weights, "Stat weights", "Higher weights make a stat more valuable. Editing a value enables custom weights for the current specialization and phase.")
    local mode = UI.Text(weights, "", 12)
    mode:SetPoint("TOPLEFT", 0, -78)
    frame.weightMode = mode
    local custom = CreateFrame("CheckButton", "ForeverUpgradeCustomCheck", weights, "UICheckButtonTemplate")
    custom:SetPoint("TOPLEFT", -4, -100)
    custom:SetScript("OnClick", function(self)
        local enabled = self:GetChecked() and true or false
        ClearEdits()
        ns.SetCustomEnabled(enabled)
    end)
    local customLabel = UI.Text(weights, "Use my weights for this phase", 12)
    customLabel:SetPoint("LEFT", custom, "RIGHT", 4, 0)
    frame.custom = custom
    local searchLabel = UI.Text(weights, "Find a stat", 11, true)
    searchLabel:SetPoint("TOPLEFT", 0, -146)
    local search = UI.Edit(weights, 260)
    search:SetPoint("TOPLEFT", 84, -140)
    search:SetMaxLetters(60)
    frame.search = search
    local clear = UI.Button(weights, "Clear", 64, 26)
    clear:SetPoint("LEFT", search, "RIGHT", 8, 0)
    clear:SetScript("OnClick", function() search:SetText(""); search:ClearFocus() end)
    local scroll, content = UI.Scroll(weights, "ForeverUpgradeScroll")
    scroll:SetPoint("TOPLEFT", 0, -182)
    scroll:SetPoint("BOTTOMRIGHT", -24, 72)
    frame.weightScroll = scroll
    local groups = {}
    for g = 1, #ns.STAT_GROUPS do
        local group = ns.STAT_GROUPS[g]
        local entry = { header = UI.Text(content, group.title, 12), rows = {} }
        entry.header:SetTextColor(0.83, 0.69, 0.42)
        for r = 1, #group.stats do
            local stat = group.stats[r]
            local row = CreateFrame("Frame", nil, content)
            row:SetHeight(32)
            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(1, 1, 1, r % 2 == 0 and 0.035 or 0.01)
            local label = UI.Text(row, stat.label, 12)
            label:SetPoint("LEFT", 8, 0)
            label:SetPoint("RIGHT", -112, 0)
            label:SetWordWrap(false)
            local box = UI.Edit(row, 88)
            box:SetPoint("RIGHT", -6, 0)
            box:SetJustifyH("RIGHT")
            box:SetMaxLetters(10)
            box.statKey = stat.key
            box:SetScript("OnEditFocusGained", function(self)
                self.editGeneration = ns.cacheGen
                local top, view = self.rowTop or 0, scroll:GetVerticalScroll()
                if top < view then
                    scroll:SetVerticalScroll(top)
                elseif top + 32 > view + scroll:GetHeight() then
                    scroll:SetVerticalScroll(top + 32 - scroll:GetHeight())
                end
            end)
            box:SetScript("OnEnterPressed", function(self) CommitBox(self); self:ClearFocus(); ns.RefreshOptions() end)
            box:SetScript("OnEditFocusLost", function(self) CommitBox(self); ns.RefreshOptions() end)
            box:SetScript("OnEscapePressed", function(self) self:SetText(ns.FormatNum(self.value or 0)); self:ClearFocus() end)
            boxes[#boxes + 1] = box
            entry.rows[#entry.rows + 1] = { frame = row, box = box, search = (stat.label .. " " .. stat.key .. " " .. group.title):lower() }
        end
        groups[#groups + 1] = entry
    end
    local empty = UI.Text(content, "No matching stats. Try a different name or clear the search.", 12, true)
    empty:SetPoint("TOPLEFT", 8, -12)
    empty:SetWidth(490)
    empty:SetWordWrap(true)
    local function FilterWeights()
        local query, y, count = (search:GetText() or ""):lower(), 0, 0
        for _, group in ipairs(groups) do
            local matches = 0
            for _, row in ipairs(group.rows) do
                row.visible = query == "" or row.search:find(query, 1, true) ~= nil
                if row.visible then matches = matches + 1 end
            end
            group.header:SetShown(matches > 0)
            if matches > 0 then
                group.header:ClearAllPoints()
                group.header:SetPoint("TOPLEFT", 8, y - 6)
                y = y - 30
            end
            for _, row in ipairs(group.rows) do
                if not row.visible then row.box:ClearFocus() end
                row.frame:SetShown(row.visible)
                if row.visible then
                    row.frame:ClearAllPoints()
                    row.frame:SetPoint("TOPLEFT", 0, y)
                    row.frame:SetPoint("TOPRIGHT", 0, y)
                    row.box.rowTop = -y
                    y, count = y - 32, count + 1
                end
            end
            if matches > 0 then y = y - 12 end
        end
        empty:SetShown(count == 0)
        content:SetHeight(math.max(48, -y))
        scroll:SetVerticalScroll(0)
    end
    search:SetScript("OnTextChanged", FilterWeights)
    FilterWeights()
    -- Tab only through currently visible rows, keeping keyboard editing useful after filtering.
    for i = 1, #boxes do
        boxes[i]:SetScript("OnTabPressed", function(self)
            self:ClearFocus()
            local step = IsShiftKeyDown() and -1 or 1
            for offset = 1, #boxes do
                local nextBox = boxes[((i - 1 + offset * step) % #boxes) + 1]
                if nextBox:IsVisible() then nextBox:SetFocus(); break end
            end
        end)
    end
    local note = UI.Text(weights, "Per 1%: 10 hit / 14 crit / 12 dodge / 15 parry. Enter saves; Escape cancels an edit.", 11, true)
    note:SetPoint("BOTTOMLEFT", 0, 42)
    note:SetWidth(560)
    note:SetWordWrap(true)
    local reset = UI.Button(weights, "Reset this phase", 166)
    reset:SetPoint("BOTTOMLEFT", 0, 0)
    reset:SetScript("OnClick", function(self)
        if frame.resetArmed then
            frame.resetArmed = nil
            ns.ResetCustom()
            ClearEdits()
            ns.RefreshOptions()
        else
            ClearEdits()
            frame.resetArmed = true
            self:SetText("Click again to reset")
        end
    end)
    frame.reset = reset
    UI.Tip(reset, "Reset this phase", "Restore recommended weights for the current specialization and phase. Other saved weights are kept.")

    local gear = frame.pages.gear
    Heading(gear, "Gear sets", "Assign a specialization to each saved equipment set. Item tooltips can then compare against the right gear.")
    if ns.BuildGearSets then ns.BuildGearSets(frame, gear) end

    local footer = UI.Text(frame, " /fu  -  Open settings     |     /fu ah  -  Auction upgrades", 11, true)
    footer:SetPoint("BOTTOMLEFT", 16, 18)
    frame:SetScript("OnShow", function() UI.Fit(frame, 820, 640); ns.RefreshOptions() end)
    frame:SetScript("OnHide", function()
        ClearEdits()
        search:ClearFocus()
        frame.resetArmed = nil
        reset:SetText("Reset this phase")
    end)
    SelectPage("overview")
end

function ns.ToggleOptions()
    if not ns.ready then
        ns.Print("Enter the world first.")
        return
    end
    if not ns.ClassFile() then
        ns.Print("Enter the world first.")
        return
    end
    ns.BuildOptions()
    if ns.frame:IsShown() then
        ns.frame:Hide()
    else
        RestorePosition(ns.frame)
        ns.frame:Show()
    end
end
