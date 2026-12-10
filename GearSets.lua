local _, ns = ...

-- Named equipment sets from the game's equipment manager.
-- Pawn's extra tooltip lines are other stat scales against the gear you are
-- wearing, and its advanced tracker remembers the best item it has seen for
-- a scale. Neither one is a saved set. The percent here is against the piece
-- saved in the named set, scored with the spec and phase assigned to it.
-- C_EquipmentSet.GetItemLocations can close this client, and a Lua error
-- does not stop it. Links come from the worn item or a single bag match.

local SLOT_COUNT = 19
local pendingFollow = nil

local function Chain(event, fn)
    local prev = ns.handlers[event]
    ns.On(event, function(...)
        if prev then
            prev(...)
        end
        fn(...)
    end)
end

local function Api()
    if type(C_EquipmentSet) ~= "table" then
        return nil
    end
    return C_EquipmentSet
end

local function Call(method, ...)
    local api = Api()
    if not api or type(api[method]) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(api[method], ...)
    if not ok then
        return nil
    end
    return a, b, c, d
end

local function ReadSlot(map, slot)
    if type(map) ~= "table" then
        return nil
    end
    local value = map[tostring(slot)]
    if value == nil then
        value = map[slot]
    end
    return value
end

local function WriteSlot(map, slot, value)
    map[slot] = nil
    map[tostring(slot)] = value
end

local function CleanName(name)
    if type(name) ~= "string" then
        return "Set"
    end
    name = name:gsub("|", "")
    if name == "" then
        return "Set"
    end
    return name
end

local function EnsureChar()
    if not ns.char then
        return nil
    end
    if type(ns.char.gearSets) ~= "table" then
        ns.char.gearSets = {}
    end
    if type(ns.char.gearSetMemory) ~= "table" then
        ns.char.gearSetMemory = {}
    end
    return ns.char
end

local function Remember(set)
    local char = EnsureChar()
    if not char or type(set) ~= "table" or type(set.name) ~= "string" then
        return
    end
    if type(set.spec) == "string" and set.spec ~= "" then
        char.gearSetMemory[set.name] = { spec = set.spec, phase = set.phase }
    else
        char.gearSetMemory[set.name] = nil
    end
end

local function ApplyMemory(set)
    local char = EnsureChar()
    if not char or type(set.spec) == "string" and set.spec ~= "" then
        return
    end
    local remembered = char.gearSetMemory[set.name]
    if type(remembered) ~= "table" then
        return
    end
    if ns.SpecAllowed(ns.ClassFile(), remembered.spec) then
        set.spec = remembered.spec
        if remembered.phase == "leveling" or remembered.phase == "max" then
            set.phase = remembered.phase
        else
            set.phase = nil
        end
    end
end

local function Finger(set)
    local bits = { CleanName(set and set.name) }
    for slot = 1, SLOT_COUNT do
        bits[#bits + 1] = tostring(ReadSlot(set.ids, slot) or "")
        bits[#bits + 1] = tostring(ReadSlot(set.slots, slot) or "")
        bits[#bits + 1] = ReadSlot(set.ignored, slot) and "1" or "0"
    end
    return table.concat(bits, "\n")
end

local function WornLink(slot)
    if type(GetInventoryItemLink) ~= "function" then
        return nil
    end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    if ok and type(link) == "string" and link ~= "" and not ns.Secret(link) then
        return link
    end
    return nil
end

local function BagCount()
    local n = NUM_BAG_SLOTS
    if type(n) == "number" and not ns.Secret(n) and n >= 0 then
        return n
    end
    return 4
end

local function BagSize(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if type(fn) ~= "function" then
        return 0
    end
    local ok, n = pcall(fn, bag)
    if not ok or type(n) ~= "number" or ns.Secret(n) or n < 0 then
        return 0
    end
    return n
end

local function ContainerLink(bag, slot)
    if C_Container and type(C_Container.GetContainerItemLink) == "function" then
        local ok, link = pcall(C_Container.GetContainerItemLink, bag, slot)
        if ok and type(link) == "string" and link ~= "" and not ns.Secret(link) then
            return link
        end
    end
    if type(GetContainerItemLink) == "function" then
        local ok, link = pcall(GetContainerItemLink, bag, slot)
        if ok and type(link) == "string" and link ~= "" and not ns.Secret(link) then
            return link
        end
    end
    return nil
end

local function BankOpen()
    return BankFrame and BankFrame.IsShown and BankFrame:IsShown() and true or false
end

-- One distinct link per item id. Two different suffixes of the same id stay
-- unresolved until that set is what you are wearing.
local function VisibleLinks()
    local found = {}
    local function add(link)
        local id = ns.LinkID(link)
        if not id or id <= 0 then
            return
        end
        local bucket = found[id]
        if not bucket then
            bucket = {}
            found[id] = bucket
        end
        bucket[link] = true
    end
    for slot = 1, SLOT_COUNT do
        add(WornLink(slot))
    end
    for bag = 0, BagCount() do
        local n = BagSize(bag)
        for slot = 1, n do
            add(ContainerLink(bag, slot))
        end
    end
    if BankOpen() then
        local bags = { BANK_CONTAINER or -1 }
        local extra = NUM_BANKBAGSLOTS
        if type(extra) ~= "number" or ns.Secret(extra) or extra < 0 then
            extra = 7
        end
        for i = 1, extra do
            bags[#bags + 1] = i + 4
        end
        for i = 1, #bags do
            local bag = bags[i]
            local n = BagSize(bag)
            for slot = 1, n do
                add(ContainerLink(bag, slot))
            end
        end
    end
    return found
end

local function OnlyLink(found, id)
    local bucket = found[id]
    if not bucket then
        return nil
    end
    local link = nil
    for candidate in pairs(bucket) do
        if link then
            return nil
        end
        link = candidate
    end
    return link
end

local function SetIDs()
    local raw = Call("GetEquipmentSetIDs")
    if type(raw) ~= "table" then
        return nil
    end
    local list = {}
    local seen = {}
    for _, id in ipairs(raw) do
        if type(id) == "number" and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    if #list == 0 then
        for _, id in pairs(raw) do
            if type(id) == "number" and not seen[id] then
                seen[id] = true
                list[#list + 1] = id
            end
        end
    end
    return list
end

local function ItemIDs(setID)
    local raw = Call("GetItemIDs", setID)
    local ids = {}
    if type(raw) ~= "table" then
        return ids
    end
    for slot = 1, SLOT_COUNT do
        local id = raw[slot]
        if type(id) ~= "number" then
            id = tonumber(id)
        end
        if id and id > 0 then
            ids[slot] = id
        end
    end
    return ids
end

local function IgnoredSlots(setID)
    local raw = Call("GetIgnoredSlots", setID)
    local ignored = {}
    if type(raw) ~= "table" then
        return ignored
    end
    for slot = 1, SLOT_COUNT do
        if raw[slot] then
            ignored[slot] = true
        end
    end
    return ignored
end

local function NormalizeMaps(set)
    set.slots = type(set.slots) == "table" and set.slots or {}
    set.ids = type(set.ids) == "table" and set.ids or {}
    set.ignored = type(set.ignored) == "table" and set.ignored or {}
end

local function UpdateSet(set, setID, equipped, visible)
    local before = Finger(set)
    local name = Call("GetEquipmentSetInfo", setID)
    if type(name) == "string" and name ~= "" then
        set.name = CleanName(name)
    elseif type(set.name) ~= "string" or set.name == "" then
        set.name = "Set"
    end
    local ids = ItemIDs(setID)
    local ignored = IgnoredSlots(setID)
    local _, _, _, isEquipped = Call("GetEquipmentSetInfo", setID)
    if isEquipped == nil then
        isEquipped = equipped
    end
    NormalizeMaps(set)
    for slot = 1, SLOT_COUNT do
        if ignored[slot] then
            WriteSlot(set.ignored, slot, true)
            WriteSlot(set.ids, slot, nil)
            WriteSlot(set.slots, slot, nil)
        else
            WriteSlot(set.ignored, slot, nil)
            local id = ids[slot]
            WriteSlot(set.ids, slot, id)
            local stored = ReadSlot(set.slots, slot)
            if type(stored) ~= "string" or stored == "" or (id and ns.LinkID(stored) ~= id) or (not id) then
                stored = nil
            end
            local worn = WornLink(slot)
            if isEquipped and id and worn and ns.LinkID(worn) == id then
                WriteSlot(set.slots, slot, worn)
            elseif stored then
                WriteSlot(set.slots, slot, stored)
            elseif id then
                WriteSlot(set.slots, slot, OnlyLink(visible(), id))
            else
                WriteSlot(set.slots, slot, nil)
            end
        end
    end
    local specBefore, phaseBefore = set.spec, set.phase
    ApplyMemory(set)
    local assigned = set.spec ~= specBefore or set.phase ~= phaseBefore
    return Finger(set) ~= before or assigned, isEquipped and true or false
end

-- Equipping a set can switch the active spec and phase to the ones saved on it.
-- A set with no spec leaves the current weights alone.
function ns.FollowGearSet(setID)
    local char = EnsureChar()
    if not char or char.gearSetFollow == false or setID == nil then
        return true
    end
    local set = char.gearSets[tostring(setID)]
    if type(set) ~= "table" then
        return false
    end
    local spec = set.spec
    if type(spec) ~= "string" or spec == "" or not ns.SpecAllowed(ns.ClassFile(), spec) then
        return true
    end
    local phase = set.phase
    if phase ~= "leveling" and phase ~= "max" then
        phase = nil
    end
    local pinned = char.phase
    if pinned ~= "leveling" and pinned ~= "max" then
        pinned = nil
    end
    local specChanged = char.manualSpec ~= spec
    local phaseChanged = pinned ~= phase
    if specChanged and ns.SetManualSpec then
        ns.SetManualSpec(spec)
    end
    if phaseChanged and ns.SetPhase then
        ns.SetPhase(phase)
    end
    if specChanged or phaseChanged then
        local label = (ns.SPEC_LABEL and ns.SPEC_LABEL[spec]) or spec
        local extra = phase == "leveling" and ", Leveling" or phase == "max" and ", Level 60" or ""
        ns.Print(CleanName(set.name) .. " weights: " .. label .. extra .. ".")
    end
    return true
end

function ns.SyncGearSets(mode)
    local char = EnsureChar()
    if not char or not ns.ready then
        return
    end
    local list = SetIDs()
    if not list then
        return
    end
    ns.gearSetsApi = true
    if #list == 0 then
        if mode == "event" and ns.gearSetsSeen then
            if next(char.gearSets) then
                char.gearSets = {}
                ns.Changed()
            end
            ns.gearSetOrder = {}
        end
        if ns.RefreshGearSets then
            ns.RefreshGearSets()
        end
        return
    end
    ns.gearSetsSeen = true
    -- Most sets already remember every link. Only walk bags when a missing
    -- piece actually needs resolving; share that walk across all sets.
    local found
    local function visible()
        if not found then found = VisibleLinks() end
        return found
    end
    local keep = {}
    local order = {}
    local changed = false
    local equippedKey, equippedCount = nil, 0
    for i = 1, #list do
        local setID = list[i]
        local key = tostring(setID)
        keep[key] = true
        order[#order + 1] = key
        local set = char.gearSets[key]
        if type(set) ~= "table" then
            set = {}
            char.gearSets[key] = set
            changed = true
        end
        local updated, worn = UpdateSet(set, setID, false, visible)
        if updated then
            changed = true
        end
        if worn then
            equippedCount = equippedCount + 1
            equippedKey = key
        end
    end
    ns.gearSetEquipped = equippedCount == 1 and equippedKey or nil
    if mode == "event" or mode == "login" then
        for key in pairs(char.gearSets) do
            if not keep[tostring(key)] then
                char.gearSets[key] = nil
                changed = true
            end
        end
    end
    ns.gearSetOrder = order
    if pendingFollow then
        local followID = pendingFollow
        pendingFollow = nil
        if followID == true then
            followID = ns.gearSetEquipped
        end
        if followID then
            ns.FollowGearSet(followID)
        end
    end
    if changed then
        ns.Changed()
    elseif ns.RefreshGearSets then
        ns.RefreshGearSets()
    end
end

local queuedMode = nil
local waiting = false

local function ModeRank(mode)
    if mode == "event" then
        return 3
    end
    if mode == "login" then
        return 2
    end
    return 1
end

function ns.ScheduleGearSync(mode)
    if not queuedMode or ModeRank(mode) > ModeRank(queuedMode) then
        queuedMode = mode
    end
    if waiting then
        return
    end
    waiting = true
    local function fire()
        waiting = false
        local picked = queuedMode or "links"
        queuedMode = nil
        ns.SyncGearSets(picked)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, fire)
    else
        fire()
    end
end

local function EachSet()
    local char = EnsureChar()
    if not char then
        return {}
    end
    local list = {}
    local order = ns.gearSetOrder
    if type(order) == "table" and #order > 0 then
        for i = 1, #order do
            local set = char.gearSets[order[i]]
            if type(set) == "table" then
                set.id = order[i]
                list[#list + 1] = set
            end
        end
        return list
    end
    for id, set in pairs(char.gearSets) do
        if type(set) == "table" then
            set.id = tostring(id)
            list[#list + 1] = set
        end
    end
    table.sort(list, function(a, b)
        if (a.name or "") == (b.name or "") then
            return (a.id or "") < (b.id or "")
        end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

function ns.GearSetsAssigned()
    local list = EachSet()
    for i = 1, #list do
        local spec = list[i].spec
        if type(spec) == "string" and spec ~= "" and ns.SpecAllowed(ns.ClassFile(), spec) then
            return true
        end
    end
    return false
end

local function SlotState(set, slot)
    if ReadSlot(set.ignored, slot) then
        return "ignored"
    end
    local id = tonumber(ReadSlot(set.ids, slot)) or 0
    local link = ReadSlot(set.slots, slot)
    if type(link) ~= "string" or link == "" then
        link = nil
    elseif id > 0 and ns.LinkID(link) ~= id then
        link = nil
    end
    if id <= 0 then
        return "empty"
    end
    if not link then
        return "unread"
    end
    return "link", link
end

local function RelevantSlots(plan)
    if plan.slots then
        return plan.slots
    end
    local slot = ns.Slots()
    return { slot.MAINHAND, slot.OFFHAND }
end

local function Line(name, body, color)
    return "|cffffffff" .. name .. ":|r |cff" .. color .. body .. "|r"
end

local function ScoreLine(name, alt)
    if alt.verdict == "pending" then
        return Line(name, "reading", "b3b3b3")
    end
    if alt.verdict == "setskip" or alt.verdict == "ignore" or alt.verdict == "cannot" or alt.verdict == "info" then
        return nil
    end
    if alt.verdict == "equipped" then
        return Line(name, "in set", "b3b3b3")
    end
    if alt.verdict == "upgrade" and (alt.equippedScore or 0) <= 0 then
        return Line(name, "empty", "b3b3b3")
    end
    if alt.healerHold then
        local held = ns.UpgradePercent(alt.score, alt.equippedScore)
        return Line(name, held and ("+" .. held .. "% healer") or "healer", "b3b3b3")
    end
    local pct = ns.UpgradePercent(alt.score, alt.equippedScore)
    if alt.verdict == "upgrade" then
        return Line(name, pct and ("+" .. pct .. "%") or "upgrade", "00ff00")
    end
    if alt.verdict == "downgrade" then
        return Line(name, pct and ("-" .. pct .. "%") or "downgrade", "ff6666")
    end
    return Line(name, "same", "b3b3b3")
end

local function SetPhase(set)
    local phase = set.phase
    if phase ~= "leveling" and phase ~= "max" then
        return nil
    end
    return phase
end

-- One view per assigned set that uses this item's slots.
-- kind is inset, unread, empty, or scored. scored carries the Evaluate result.
local function SetViews(link)
    local views = {}
    if type(link) ~= "string" or not ns.ready or not ns.ItemMeta or not ns.Plan then
        return views
    end
    local meta = ns.ItemMeta(link)
    local plan = meta and ns.Plan(meta)
    if not plan then
        return views
    end
    local relevant = RelevantSlots(plan)
    local hovered = ns.ItemIdentity(link) or link
    local list = EachSet()
    for i = 1, #list do
        local set = list[i]
        local spec = set.spec
        if type(spec) == "string" and ns.SpecAllowed(ns.ClassFile(), spec) then
            local comparable = 0
            local unread = false
            local linked = 0
            local inSet = false
            local gear = {}
            local ignored = nil
            for s = 1, #relevant do
                local slot = relevant[s]
                local state, piece = SlotState(set, slot)
                if state ~= "ignored" then
                    comparable = comparable + 1
                end
                if state == "ignored" then
                    ignored = ignored or {}
                    ignored[slot] = true
                elseif state == "unread" then
                    unread = true
                elseif state == "link" then
                    linked = linked + 1
                    gear[slot] = piece
                    local ident = ns.ItemIdentity(piece) or piece
                    if ident == hovered then
                        inSet = true
                    end
                end
            end
            if comparable > 0 then
                local view = {
                    name = CleanName(set.name),
                    spec = spec,
                    phase = SetPhase(set),
                    gear = gear,
                    ignored = ignored,
                }
                if inSet then
                    view.kind = "inset"
                elseif unread then
                    view.kind = "unread"
                elseif linked == 0 then
                    view.kind = "empty"
                else
                    view.kind = "scored"
                    view.alt = ns.Evaluate(link, nil, view.spec, view.phase, gear, ignored)
                end
                views[#views + 1] = view
            end
        end
    end
    return views
end

function ns.GearSetLines(link)
    local lines = {}
    local views = SetViews(link)
    for i = 1, #views do
        local view = views[i]
        local text = nil
        if view.kind == "inset" then
            text = Line(view.name, "in set", "b3b3b3")
        elseif view.kind == "unread" then
            text = Line(view.name, "equip once", "b3b3b3")
        elseif view.kind == "empty" then
            text = Line(view.name, "empty", "b3b3b3")
        elseif view.kind == "scored" then
            text = ScoreLine(view.name, view.alt)
        end
        if text then
            lines[#lines + 1] = text
        end
    end
    return lines
end

local function SetAlt(link, view)
    if view.kind == "scored" then
        return view.alt
    end
    if view.kind == "empty" then
        return ns.Evaluate(link, nil, view.spec, view.phase, view.gear or {}, view.ignored)
    end
    return nil
end

-- "upgrade" when any assigned set would take this over its saved piece,
-- including a set whose slot is empty. "pending" when a set is still loading
-- and none is already an upgrade. Already owning it, or a set that has not
-- been equipped yet, is not an upgrade.
function ns.GearSetUpgrade(link)
    local views = SetViews(link)
    local pending = false
    for i = 1, #views do
        local alt = SetAlt(link, views[i])
        if alt then
            if alt.verdict == "pending" then
                pending = true
            elseif alt.verdict == "upgrade" and not alt.levelLocked and not alt.healerHold then
                return "upgrade"
            end
        end
    end
    if pending then
        return "pending"
    end
    return nil
end

local function FindSet(id)
    local char = EnsureChar()
    if not char then
        return nil
    end
    return char.gearSets[tostring(id)]
end

function ns.CycleGearSetSpec(id)
    local set = FindSet(id)
    if not set then
        return
    end
    local specs = ns.SpecsForClass(ns.ClassFile()) or {}
    local current = set.spec
    if current == "" then
        current = nil
    end
    local index = 0
    for i = 1, #specs do
        if specs[i] == current then
            index = i
            break
        end
    end
    local nextIndex = index + 1
    if nextIndex > #specs then
        set.spec = nil
    else
        set.spec = specs[nextIndex]
    end
    Remember(set)
    ns.Changed()
end

function ns.CycleGearSetPhase(id)
    local set = FindSet(id)
    if not set then
        return
    end
    local order = { "leveling", "max" }
    local current = set.phase
    if current ~= "leveling" and current ~= "max" then
        current = nil
    end
    local index = 0
    for i = 1, #order do
        if order[i] == current then
            index = i
            break
        end
    end
    local nextIndex = index + 1
    if nextIndex > #order then
        set.phase = nil
    else
        set.phase = order[nextIndex]
    end
    Remember(set)
    ns.Changed()
end

local function NeedsEquip(set)
    for slot = 1, SLOT_COUNT do
        if SlotState(set, slot) == "unread" then
            return true
        end
    end
    return false
end

local function SpecText(spec)
    if type(spec) ~= "string" or spec == "" then
        return "Choose spec"
    end
    return (ns.SPEC_LABEL and ns.SPEC_LABEL[spec]) or spec
end

local function PhaseText(phase)
    if phase == "leveling" then
        return "Leveling"
    end
    if phase == "max" then
        return "Level 60"
    end
    return "Auto"
end

local function EnsureRow(content, index)
    local rows = content.rows
    local row = rows[index]
    if row then
        return row
    end
    local y = -8 - (index - 1) * 42
    row = {}
    local name = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    name:SetPoint("TOPLEFT", 8, y - 6)
    name:SetWidth(210)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name
    local spec = ns.UI.Button(content, "Choose spec", 170, 30)
    spec:SetSize(170, 30)
    spec:SetPoint("TOPLEFT", 232, y)
    spec:SetScript("OnClick", function(self)
        ns.CycleGearSetSpec(self.setID)
    end)
    row.spec = spec
    local phase = ns.UI.Button(content, "Auto", 120, 30)
    phase:SetSize(120, 30)
    phase:SetPoint("TOPLEFT", 414, y)
    phase:SetScript("OnClick", function(self)
        ns.CycleGearSetPhase(self.setID)
    end)
    row.phase = phase
    rows[index] = row
    return row
end

function ns.BuildGearSets(frame, parent)
    parent = parent or frame
    if frame.gearHeader then
        return
    end
    local header = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", 8, -160)
    header:SetText("Equipment set")
    frame.gearHeader = header

    local follow = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    follow:SetPoint("TOPLEFT", -4, -76)
    follow:SetScript("OnClick", function(self)
        if ns.char then
            ns.char.gearSetFollow = self:GetChecked() and true or false
        end
    end)
    local followLabel = ns.UI.Text(parent, "Swap my weights when I equip a set", 12)
    followLabel:SetPoint("LEFT", follow, "RIGHT", 4, 0)
    if ns.UI.Tip then
        ns.UI.Tip(follow, "Swap my weights when I equip a set", "Equipping a set switches your specialization and progression to the ones saved on it. A set with no specialization leaves your current weights alone.")
    end
    frame.gearFollow = follow

    local note = parent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 0, -108)
    note:SetPoint("TOPRIGHT", -12, -108)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(true)
    note:SetHeight(44)
    note:SetJustifyV("TOP")
    frame.gearNote = note

    local specHeader = ns.UI.Text(parent, "Specialization", 12, true)
    specHeader:SetPoint("TOPLEFT", 232, -160)
    local phaseHeader = ns.UI.Text(parent, "Progression", 12, true)
    phaseHeader:SetPoint("TOPLEFT", 414, -160)
    local scroll, content = ns.UI.Scroll(parent, "ForeverUpgradeGearScroll")
    scroll:SetPoint("TOPLEFT", 0, -184)
    scroll:SetPoint("BOTTOMRIGHT", -24, 54)
    local help = ns.UI.Text(parent, "Click a specialization or progression to cycle through choices. Sets marked 'equip once' need to be equipped before their items can be compared.", 11, true)
    help:SetPoint("BOTTOMLEFT", 0, 8)
    help:SetWidth(560)
    help:SetWordWrap(true)
    content.rows = {}
    scroll:SetScrollChild(content)
    frame.gearScroll = scroll
    frame.gearContent = content
end

function ns.RefreshGearSets()
    local frame = ns.frame
    if not frame or not frame.gearNote or not frame:IsShown() then
        return
    end
    if frame.gearFollow and ns.char then
        frame.gearFollow:SetChecked(ns.char.gearSetFollow ~= false)
    end
    local list = EachSet()
    if #list == 0 then
        frame.gearScroll:Hide()
        if ns.gearSetsApi then
            frame.gearNote:SetText("No saved equipment sets yet. Open your character window and save a set in the equipment manager to get started.")
        else
            frame.gearNote:SetText("Save a set in the equipment manager, then return here to choose its specialization.")
        end
        return
    end
    frame.gearNote:SetText("Pick a spec. Tooltips compare against that set.")
    frame.gearScroll:Show()
    local content = frame.gearContent
    for i = 1, #list do
        local set = list[i]
        local row = EnsureRow(content, i)
        row.spec.setID = set.id
        row.phase.setID = set.id
        local label = CleanName(set.name)
        if NeedsEquip(set) then
            label = label .. " (equip once)"
        end
        row.name:SetText(label)
        row.spec:SetText(SpecText(set.spec))
        row.phase:SetText(PhaseText(set.phase))
        row.name:Show()
        row.spec:Show()
        row.phase:Show()
    end
    for i = #list + 1, #content.rows do
        local row = content.rows[i]
        row.name:Hide()
        row.spec:Hide()
        row.phase:Hide()
    end
    content:SetHeight(math.max(72, #list * 42 + 8))
end

Chain("PLAYER_ENTERING_WORLD", function()
    ns.ScheduleGearSync("login")
end)
Chain("PLAYER_EQUIPMENT_CHANGED", function()
    ns.ScheduleGearSync("links")
end)
Chain("BAG_UPDATE_DELAYED", function()
    ns.ScheduleGearSync("links")
end)
Chain("BANKFRAME_OPENED", function()
    ns.ScheduleGearSync("links")
end)
ns.On("EQUIPMENT_SETS_CHANGED", function()
    ns.ScheduleGearSync("event")
end)
ns.On("EQUIPMENT_SWAP_FINISHED", function(result, setID)
    if result ~= false then
        local id = setID
        if type(result) == "number" and id == nil then
            id = result
        end
        if type(id) ~= "number" and type(id) ~= "string" then
            pendingFollow = true
        elseif not ns.FollowGearSet(id) then
            pendingFollow = id
        end
    end
    ns.ScheduleGearSync("links")
end)
