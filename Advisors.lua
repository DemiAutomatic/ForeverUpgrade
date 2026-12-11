local _, ns = ...

-- Bag, loot, quest, and character-sheet markers. The green arrow means the
-- item beats what you have equipped for the current spec. The red rim on the
-- character sheet is the equipped piece helping the least. A full bag scan
-- also remembers the best item you currently own in each slot, so a tooltip
-- can point at it.

local marked = {}
local bagMarked = {}
local questMarked = {}
local weakShown = {}
local running = false
local queued = false
local lastBagSig = nil
local bagSnapshot, snapshotSig
local snapshotDirty = true
local bagWork

local function BagCount()
    local n = NUM_BAG_SLOTS
    if type(n) == "number" and not ns.Secret(n) and n >= 0 then
        return n
    end
    return 4
end

local function ContainerLink(bag, slot)
    local fn = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
    if type(fn) ~= "function" then
        return nil
    end
    local ok, link = pcall(fn, bag, slot)
    if ok and type(link) == "string" and not ns.Secret(link) then
        return link
    end
    return nil
end

local function ContainerSize(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if type(fn) ~= "function" then
        return 0
    end
    local ok, n = pcall(fn, bag)
    if ok and type(n) == "number" and not ns.Secret(n) and n > 0 then
        return n
    end
    return 0
end

local function ButtonValue(button, method)
    if type(button) ~= "table" or type(button[method]) ~= "function" then return nil end
    local ok, value = pcall(button[method], button)
    if ok and not ns.Secret(value) then return value end
end

local function ButtonBagSlot(button)
    local slot = ButtonValue(button, "GetContainerSlotID") or ButtonValue(button, "GetSlotID")
    if type(slot) ~= "number" or slot <= 0 then slot = ButtonValue(button, "GetID") end
    if type(slot) ~= "number" or slot <= 0 then return nil end
    local name = ButtonValue(button, "GetName")
    if type(name) == "string" and name:match("^BankFrameItem%d+$") then
        return -1, slot
    end
    local bag = ButtonValue(button, "GetBankTabID") or ButtonValue(button, "GetBagID")
    if type(bag) ~= "number" and type(button.bag) == "number" and not ns.Secret(button.bag) then
        bag = button.bag
    end
    if type(bag) ~= "number" then
        bag = ButtonValue(ButtonValue(button, "GetParent"), "GetID")
    end
    if type(bag) == "number" then return bag, slot end
end

local function Arrow(button, anchor)
    local arrow = button._fuArrow
    if not arrow then
        -- A child frame draws above Bagnon's junk coin, which is a texture on the button itself.
        local host = CreateFrame("Frame", nil, button)
        host:SetAllPoints(button)
        host:EnableMouse(false)
        arrow = host:CreateTexture(nil, "OVERLAY", nil, 7)
        arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
        -- The stock texture points down. Flip it so an upgrade points up.
        arrow:SetTexCoord(0, 1, 1, 0)
        if arrow.SetDesaturated then
            pcall(arrow.SetDesaturated, arrow, true)
        end
        button._fuArrowHost = host
        button._fuArrow = arrow
    end
    local host = button._fuArrowHost
    if host then
        if host.SetFrameStrata then
            pcall(host.SetFrameStrata, host, "HIGH")
        end
        if host.SetFrameLevel then
            local level = 200
            if button.GetFrameLevel then
                local ok, buttonLevel = pcall(button.GetFrameLevel, button)
                if ok and type(buttonLevel) == "number" then
                    level = buttonLevel + 50
                end
            end
            pcall(host.SetFrameLevel, host, level)
        end
        host:Show()
    end
    arrow:ClearAllPoints()
    -- Quest rows pass the item icon. That arrow is larger and sits in the
    -- bottom-left of the icon. Bags and other slots keep the small bottom-right corner.
    if type(anchor) == "table" and anchor.GetObjectType and anchor ~= button then
        arrow:SetSize(32, 32)
        arrow:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 2, 2)
    else
        arrow:SetSize(24, 24)
        arrow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 4, -4)
    end
    return arrow
end

local function JunkIcon(button)
    local junk = button.JunkIcon
    if junk then
        return junk
    end
    local name = button.GetName and button:GetName()
    if type(name) == "string" then
        return _G[name .. "JunkIcon"]
    end
end

local function RestoreJunk(button)
    local junk = JunkIcon(button)
    local info = button.info
    if junk and junk.Show and info and info.quality == 0 and not info.hasNoValue then
        junk:Show()
    end
end

local function SuppressJunk(button)
    local junk = JunkIcon(button)
    if junk and junk.Hide then
        junk:Hide()
    end
end

-- Bagnon calls JunkIcon:SetShown again from UpdateBorder after we hide it.
local function HookBorder(button)
    if button._fuBorderHook or type(hooksecurefunc) ~= "function" or type(button.UpdateBorder) ~= "function" then
        return
    end
    button._fuBorderHook = true
    hooksecurefunc(button, "UpdateBorder", function(self)
        if self._fuArrow and self._fuArrow.IsShown and self._fuArrow:IsShown() then
            SuppressJunk(self)
        end
    end)
end

local function HideJunk(button)
    HookBorder(button)
    local junk = JunkIcon(button)
    if junk and not junk._fuHooked and type(hooksecurefunc) == "function" then
        junk._fuHooked = true
        local function cover(self)
            local parent = self.GetParent and self:GetParent()
            local arrow = parent and parent._fuArrow
            if arrow and arrow.IsShown and arrow:IsShown() and self.IsShown and self:IsShown() then
                self:Hide()
            end
        end
        if junk.SetShown then
            hooksecurefunc(junk, "SetShown", cover)
        end
        if junk.Show then
            hooksecurefunc(junk, "Show", cover)
        end
    end
    SuppressJunk(button)
end

local function HideMarked(group)
    group = group or marked
    for button in pairs(group) do
        if button._fuArrow then
            button._fuArrow:Hide()
        end
        RestoreJunk(button)
        group[button] = nil
    end
end

local function ShowArrow(button, red, green, blue, anchor, coin, group)
    if not button or not button.CreateTexture then
        return
    end
    local arrow = Arrow(button, anchor)
    if coin then
        arrow:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        arrow:SetTexCoord(0, 1, 0, 1)
        if arrow.SetDesaturated then
            pcall(arrow.SetDesaturated, arrow, false)
        end
        arrow:SetVertexColor(1, 1, 1)
        -- The coin fills its quad. The green arrow does not, so the shared
        -- 32px box covers the item. Keep the coin in that same icon corner.
        if type(anchor) == "table" and anchor.GetObjectType and anchor ~= button then
            arrow:SetSize(16, 16)
        end
    elseif group == bagMarked then
        -- Use our shipped texture rather than depending on a client UI asset.
        arrow:SetTexture("Interface\\AddOns\\ForeverUpgrade\\Media\\UpgradeArrow")
        arrow:SetTexCoord(0, 1, 0, 1)
        if arrow.SetDesaturated then pcall(arrow.SetDesaturated, arrow, false) end
        arrow:SetVertexColor(1, 1, 1)
        arrow:ClearAllPoints()
        arrow:SetSize(16, 16)
        arrow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    else
        arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
        arrow:SetTexCoord(0, 1, 1, 0)
        if arrow.SetDesaturated then
            pcall(arrow.SetDesaturated, arrow, true)
        end
        arrow:SetVertexColor(red or 1, green or 1, blue or 1)
    end
    arrow:Show()
    HideJunk(button)
    group = group or marked
    group[button] = true
end

local function EachContainerFrame(visit)
    local seen = {}
    local function add(frame)
        if type(frame) ~= "table" or seen[frame] then return end
        seen[frame] = true
        visit(frame)
    end
    add(ContainerFrameCombinedBags)
    if type(ContainerFrameUtil_EnumerateContainerFrames) == "function" then
        for _, frame in ContainerFrameUtil_EnumerateContainerFrames() do add(frame) end
    end
    if ContainerFrameContainer and type(ContainerFrameContainer.ContainerFrames) == "table" then
        for _, frame in pairs(ContainerFrameContainer.ContainerFrames) do add(frame) end
    end
    local count = NUM_CONTAINER_FRAMES
    if type(count) ~= "number" or ns.Secret(count) or count < 1 then count = 13 end
    for i = 1, count do add(_G["ContainerFrame" .. i]) end
end

local function EachBagButton(fn)
    local seen, visit = {}, fn
    fn = function(button)
        if type(button) ~= "table" or seen[button] then return end
        seen[button] = true
        local visible = button.IsVisible or button.IsShown
        if type(visible) ~= "function" then return end
        local ok, shown = pcall(visible, button)
        if not ok or ns.Secret(shown) or not shown then return end
        visit(button)
    end
    local function frameButtons(frame)
        if not frame then
            return
        end
        -- Forever can expose pooled, unnamed buttons only through this
        -- iterator. Nil buttons during layout are holes, not the end.
        if type(frame.EnumerateValidItems) == "function" then
            local ok, iter, state, start = pcall(frame.EnumerateValidItems, frame)
            if ok and type(iter) == "function" then
                for _, button in iter, state, start do fn(button) end
                return
            end
        end
        if type(frame.Items) == "table" then
            for _, button in pairs(frame.Items) do fn(button) end
        end
        local name = frame.GetName and frame:GetName()
        if type(name) ~= "string" then
            return
        end
        local maxSlots = MAX_CONTAINER_ITEMS
        if type(maxSlots) ~= "number" or ns.Secret(maxSlots) or maxSlots < 1 then
            maxSlots = 36
        end
        for i = 1, maxSlots do
            local button = _G[name .. "Item" .. i]
            if button then
                fn(button)
            end
        end
    end
    EachContainerFrame(frameButtons)
    local function walkList(list)
        if type(list) ~= "table" then
            return
        end
        for i = 1, #list do
            local button = list[i]
            if type(button) == "table" then
                fn(button)
            end
        end
    end
    local function walkFrame(frame)
        if type(frame) ~= "table" then
            return
        end
        walkList(frame.buttons)
        walkList(frame.Items)
        if type(frame.ItemGroup) == "table" then
            walkList(frame.ItemGroup.buttons)
        end
    end
    local prefixes = { "BagBrotherInventory", "BagBrotherBank", "BagnonInventory", "BagnonBank" }
    for p = 1, #prefixes do
        for n = 1, 2 do
            walkFrame(_G[prefixes[p] .. n])
        end
    end
    for i = 1, 28 do
        local button = _G["BankFrameItem" .. i]
        if button then
            fn(button)
        end
    end
end

local function BagIds()
    local ids = {}
    local last = BagCount()
    for bag = 0, last do
        ids[#ids + 1] = bag
    end
    ids[#ids + 1] = -1
    local bank = NUM_BANKBAGSLOTS
    if type(bank) ~= "number" or ns.Secret(bank) or bank < 1 then
        bank = 7
    end
    for i = 1, bank do
        ids[#ids + 1] = last + i
    end
    if Enum and Enum.BagIndex and type(Enum.BagIndex.ReagentBag) == "number" then
        ids[#ids + 1] = Enum.BagIndex.ReagentBag
    end
    return ids
end

local function Consider(link, best, pending)
    if type(link) ~= "string" then
        return pending
    end
    local result = ns.Evaluate(link)
    if result.verdict == "pending" then
        return true
    end
    if result.verdict == "ignore" or result.verdict == "cannot" or result.levelLocked or result.healerHold or not result.family or type(result.score) ~= "number" then
        return pending
    end
    local current = best[result.family]
    if not current or result.score > current.score then
        best[result.family] = {
            score = result.score,
            name = result.name or "that item",
            link = result.link or link,
        }
    end
    return pending
end

local function BagSignature()
    if not snapshotDirty and bagSnapshot then
        return snapshotSig, bagSnapshot
    end
    local bits = {}
    local links, seen = {}, {}
    local ids = BagIds()
    for i = 1, #ids do
        local bag = ids[i]
        local n = ContainerSize(bag)
        bits[#bits + 1] = tostring(bag) .. "#" .. tostring(n)
        for slot = 1, n do
            local link = ContainerLink(bag, slot)
            if type(link) == "string" then
                local identity = (ns.ItemIdentity and ns.ItemIdentity(link)) or link
                bits[#bits + 1] = identity
                if not seen[identity] then
                    seen[identity] = true
                    links[#links + 1] = link
                end
            else
                bits[#bits + 1] = "-"
            end
        end
    end
    snapshotSig, bagSnapshot = table.concat(bits, "/"), links
    snapshotDirty = false
    return snapshotSig, bagSnapshot
end

-- Commit a complete snapshot only. Cold tooltip parses can be expensive, so
-- stop between items after 2 ms (or 12 items without a profiling clock).
local function ScanBags(links, sig, stamp)
    if not bagWork or bagWork.sig ~= sig or bagWork.stamp ~= stamp then
        bagWork = { sig = sig, stamp = stamp, links = links, index = 1, best = {}, pending = false }
    end
    local work = bagWork
    local started = debugprofilestop and debugprofilestop()
    local count = 0
    while work.index <= #work.links do
        work.pending = Consider(work.links[work.index], work.best, work.pending)
        work.index = work.index + 1
        count = count + 1
        if C_Timer and C_Timer.After and work.index <= #work.links
            and (count >= 12 or (started and debugprofilestop() - started >= 2)) then
            return false, true
        end
    end
    ns.bagBest = work.best
    bagWork = nil
    return work.pending, false
end

local bagPaintRunning = false
local bagPaintAgain = false
local bagPaintReport
local RefreshBaganator

local function HideBagArrow(button)
    if not bagMarked[button] then return end
    if button._fuArrow then button._fuArrow:Hide() end
    RestoreJunk(button)
    bagMarked[button] = nil
end

local function PaintBagButton(button, report)
    local visible = button.IsVisible or button.IsShown
    if not visible or not visible(button) then
        HideBagArrow(button)
        return
    end
    local ok, bag, slot = pcall(ButtonBagSlot, button)
    if not ok or not bag then
        report.unresolved = report.unresolved + 1
        HideBagArrow(button)
        return
    end
    report.slots = report.slots + 1
    local link = ContainerLink(bag, slot)
    if not link then
        HideBagArrow(button)
        return
    end
    -- A pooled button may now represent a different item. Only retain the
    -- last marker across pending data when it still belongs to this link.
    if bagMarked[button] and bagMarked[button] ~= link then HideBagArrow(button) end
    report.links = report.links + 1
    local result = ns.Evaluate(link)
    if result.verdict == "pending" then
        report.pending = report.pending + 1
    elseif result.verdict == "upgrade" and not result.levelLocked then
        report.upgrades = report.upgrades + 1
        local arrow, host = button._fuArrow, button._fuArrowHost
        if bagMarked[button] ~= link or not arrow or not arrow:IsShown()
            or not host or not host:IsShown() then
            ShowArrow(button, 0.25, 1, 0.45, nil, false, bagMarked)
            bagMarked[button] = link
        end
    else
        HideBagArrow(button)
    end
    if bagMarked[button] and button._fuArrow and button._fuArrow:IsShown() then
        report.painted = report.painted + 1
    end
end

-- Visible markers are independent of the full inventory/best-item scan.
-- Finish each small pass even when item-load events keep arriving; then
-- repaint current state. One faulty item must not suppress every bag arrow.
local function RequestBagRefresh()
    bagPaintAgain = true
    if bagPaintRunning then return end
    bagPaintRunning = true
    local work, report, index
    local attempts = 0
    local function step()
        if not ns.ready or not ns.char or ns.char.enabled == false or ns.char.bagAdvisor == false then
            HideMarked(bagMarked)
            bagPaintReport = nil
            bagPaintRunning = false
            bagPaintAgain = false
            if RefreshBaganator then RefreshBaganator() end
            return
        end
        if not work then
            bagPaintAgain = false
            attempts = attempts + 1
            report = { buttons = 0, slots = 0, links = 0, upgrades = 0, painted = 0,
                pending = 0, unresolved = 0, errors = 0 }
            work, index = {}, 1
            local seen = {}
            local ok, err = pcall(EachBagButton, function(button)
                work[#work + 1] = button
                seen[button] = true
            end)
            if not ok then report.errors = 1; report.error = tostring(err) end
            report.buttons = #work
            -- Do not blank all arrows before a multi-frame pass. Only clear
            -- released/hidden buttons here; each live slot updates in place.
            if ok then
                for button in pairs(bagMarked) do
                    if not seen[button] then HideBagArrow(button) end
                end
            end
        end
        local started = debugprofilestop and debugprofilestop()
        local count = 0
        while index <= #work do
            local ok, err = pcall(PaintBagButton, work[index], report)
            if not ok then
                report.errors = report.errors + 1
                report.error = report.error or tostring(err)
            end
            index = index + 1
            count = count + 1
            if C_Timer and C_Timer.After and index <= #work
                and (count >= 12 or (started and debugprofilestop() - started >= 2)) then
                C_Timer.After(0, step)
                return
            end
        end
        bagPaintReport = report
        if RefreshBaganator then RefreshBaganator() end
        local retry = report.pending > 0 and attempts < 10
        work = nil
        if (bagPaintAgain or retry) and C_Timer and C_Timer.After then
            C_Timer.After(0.2, step)
        else
            bagPaintRunning = false
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, step) else step() end
end

function ns.DebugBags()
    local report = bagPaintReport
    ns.Print("Bag arrows: addon=" .. tostring(ns.char and ns.char.enabled ~= false)
        .. ", bags=" .. tostring(ns.char and ns.char.bagAdvisor ~= false)
        .. ", painting=" .. tostring(bagPaintRunning) .. ", inventory scan=" .. tostring(bagWork ~= nil))
    if report then
        ns.Print(string.format("Last paint: %d visible buttons, %d slots, %d links, %d upgrades, %d arrows; %d pending, %d unresolved, %d errors.",
            report.buttons, report.slots, report.links, report.upgrades, report.painted,
            report.pending, report.unresolved, report.errors))
        if report.error then ns.Print(report.error) end
    else
        ns.Print("No visible-bag paint completed yet.")
    end
    local shown, visible = 0, 0
    for button in pairs(bagMarked) do
        local arrow = button._fuArrow
        if arrow and arrow:IsShown() then shown = shown + 1 end
        if arrow and arrow.IsVisible and arrow:IsVisible() then visible = visible + 1 end
    end
    ns.Print("Arrow textures now: " .. shown .. " shown, " .. visible .. " visible. Requesting a fresh paint.")
    local link = ns.HoveredLink and ns.HoveredLink()
    if type(link) == "string" then
        local ok, result = pcall(ns.Evaluate, link)
        if ok and type(result) == "table" then
            ns.Print("Hovered item, bag comparison: " .. tostring(result.verdict)
                .. ", score=" .. tostring(result.score) .. ", equipped=" .. tostring(result.equippedScore)
                .. ", level locked=" .. tostring(result.levelLocked == true))
        end
    end
    RequestBagRefresh()
end

local function MarkLootButton(button, slot, pending)
    if type(slot) ~= "number" or ns.Secret(slot) then
        return pending
    end
    local link = GetLootSlotLink(slot)
    if type(link) ~= "string" or ns.Secret(link) then
        return pending
    end
    local result = ns.Evaluate(link)
    if result.verdict == "pending" then
        return true
    end
    if result.verdict == "upgrade" and not result.levelLocked and button then
        ShowArrow(button, 0.25, 1, 0.45)
    end
    return pending
end

local function MarkLoot()
    if not ns.char or ns.char.lootAdvisor == false then
        return false
    end
    if type(GetNumLootItems) ~= "function" or type(GetLootSlotLink) ~= "function" then
        return false
    end
    local count = GetNumLootItems()
    if type(count) ~= "number" or ns.Secret(count) or count < 1 then
        return false
    end
    local pending = false
    for i = 1, count do
        pending = MarkLootButton(_G["LootButton" .. i], i, pending)
    end
    local scroll = LootFrame and LootFrame.ScrollBox
    if scroll and scroll.ForEachFrame then
        pcall(function()
            scroll:ForEachFrame(function(button)
                local slot = button.slotIndex
                if type(slot) ~= "number" and button.GetSlotIndex then
                    slot = button:GetSlotIndex()
                end
                pending = MarkLootButton(button, slot, pending)
            end)
        end)
    end
    return pending
end

-- The reward button is the wide row. The inventory image is the square on the left.
local function QuestIcon(button)
    if not button then
        return nil
    end
    local icon = button.Icon or button.icon
    if type(icon) == "table" and icon.GetObjectType then
        return icon
    end
    local name = button.GetName and button:GetName()
    if type(name) == "string" then
        icon = _G[name .. "Icon"] or _G[name .. "IconTexture"]
        if type(icon) == "table" and icon.GetObjectType then
            return icon
        end
    end
    local nested = button.itemButton or button.ItemButton or button.IconButton
    if type(nested) == "table" then
        icon = nested.Icon or nested.icon
        if type(icon) == "table" and icon.GetObjectType then
            return icon
        end
        if nested.CreateTexture then
            return nested
        end
    end
    if not button.GetRegions then
        return nil
    end
    local leftOk, left = pcall(button.GetLeft, button)
    local widthOk, width = pcall(button.GetWidth, button)
    local mid = nil
    if leftOk and widthOk and type(left) == "number" and type(width) == "number" and not ns.Secret(left) and not ns.Secret(width) and width > 0 then
        mid = left + (width * 0.45)
    end
    local regions = { button:GetRegions() }
    for i = 1, #regions do
        local region = regions[i]
        if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "Texture" then
            local wOk, w = pcall(region.GetWidth, region)
            local hOk, h = pcall(region.GetHeight, region)
            local lOk, regionLeft = pcall(region.GetLeft, region)
            if wOk and hOk and type(w) == "number" and type(h) == "number" and not ns.Secret(w) and not ns.Secret(h) then
                local square = w >= 24 and w <= 48 and h >= 24 and h <= 48 and math.abs(w - h) <= 4
                local onLeft = true
                if mid and lOk and type(regionLeft) == "number" and not ns.Secret(regionLeft) then
                    onLeft = regionLeft < mid
                end
                if square and onLeft then
                    return region
                end
            end
        end
    end
    return nil
end

local function QuestRewardButton(kind, index, choices)
    local frame = QuestInfoRewardsFrame
    if frame and type(frame.RewardButtons) == "table" then
        for _, button in pairs(frame.RewardButtons) do
            if button.type == kind and button.GetID and button:GetID() == index then
                return button
            end
        end
    end
    local position = kind == "reward" and choices + index or index
    local button = _G["QuestRewardItem" .. position] or _G["QuestInfoRewardsFrameQuestInfoItem" .. position]
    if button then
        return button
    end
    if frame and type(frame.RewardButtons) == "table" then
        return frame.RewardButtons[position]
    end
    return nil
end

local function QuestVisible()
    if QuestFrame and QuestFrame.IsShown and QuestFrame:IsShown() then
        return true
    end
    if QuestInfoRewardsFrame and QuestInfoRewardsFrame.IsShown and QuestInfoRewardsFrame:IsShown() then
        return true
    end
    return false
end

local function ItemSellPrice(link)
    if type(link) ~= "string" or ns.Secret(link) then
        return nil, false
    end
    local function read(fn)
        if type(fn) ~= "function" then
            return nil, false
        end
        local ok, first, _, _, _, _, _, _, _, _, _, sell = pcall(fn, link)
        if not ok or ns.Secret(first) then
            return nil, false
        end
        if type(first) == "table" then
            local value = first.sellPrice
            if type(value) == "number" and not ns.Secret(value) then
                return value, true
            end
            return nil, false
        end
        if type(first) == "string" then
            if type(sell) == "number" and not ns.Secret(sell) then
                return sell, true
            end
            return 0, true
        end
        return nil, false
    end
    local price, known = read(C_Item and C_Item.GetItemInfo)
    if not known then
        price, known = read(GetItemInfo)
    end
    if not known then
        if ns.RequestItem and ns.LinkID then
            ns.RequestItem(ns.LinkID(link))
        end
        return nil, false
    end
    return price, true
end

-- Worn gear is checked first. A reward that loses to what is equipped can
-- still beat the piece saved in another equipment set. That arrow wins over
-- the vendor coin. The coin is only the choice that sells for the most when
-- no choice is an upgrade for worn gear or any assigned set.
local function RowUpgrade(row)
    if not row.link then return "pending" end
    local result = row.result
    if result and result.verdict == "pending" then
        return "pending"
    end
    if result and result.verdict == "upgrade" and not result.levelLocked then
        return "upgrade"
    end
    if type(row.link) ~= "string" or type(ns.GearSetUpgrade) ~= "function" then
        return nil
    end
    return ns.GearSetUpgrade(row.link)
end

local function PaintQuestRewards(rows)
    local pending = false
    local choiceUpgrade = false
    local choicePending = false
    for i = 1, #rows do
        local row = rows[i]
        local state = RowUpgrade(row)
        if state == "pending" or (state == "upgrade" and not row.button) then
            pending = true
            if row.kind ~= "reward" then
                choicePending = true
            end
        elseif state == "upgrade" and row.button then
            ShowArrow(row.button, 0.25, 1, 0.45, QuestIcon(row.button), false, questMarked)
            if row.kind ~= "reward" then
                choiceUpgrade = true
            end
        end
    end
    if choiceUpgrade or choicePending then
        return pending
    end
    local bestValue = 0
    local bestButton = nil
    local waiting = false
    for i = 1, #rows do
        local row = rows[i]
        if row.kind ~= "reward" and row.button and type(row.link) == "string" then
            local price, known = ItemSellPrice(row.link)
            if not known then
                waiting = true
            elseif type(price) == "number" and price > bestValue then
                bestValue = price
                bestButton = row.button
            end
        end
    end
    if waiting then
        return true
    end
    if bestButton then
        ShowArrow(bestButton, 1, 1, 1, QuestIcon(bestButton), true, questMarked)
    end
    return pending
end

local function MarkQuest()
    if not ns.char or ns.char.questAdvisor == false or not QuestVisible() then
        return false
    end
    if type(GetNumQuestChoices) ~= "function" or type(GetQuestItemLink) ~= "function" then
        return false
    end
    local count = GetNumQuestChoices()
    if type(count) ~= "number" or ns.Secret(count) or count < 0 then
        return false
    end
    local rows = {}
    local function add(kind, i)
        local link = GetQuestItemLink(kind, i)
        if type(link) ~= "string" or ns.Secret(link) then
            link = nil
        end
        local result = link and ns.Evaluate(link) or nil
        rows[#rows + 1] = {
            button = QuestRewardButton(kind, i, count),
            kind = kind,
            result = result,
            link = link,
        }
    end
    for i = 1, count do add("choice", i) end
    local rewards = type(GetNumQuestRewards) == "function" and GetNumQuestRewards() or 0
    if type(rewards) == "number" and not ns.Secret(rewards) then
        for i = 1, rewards do add("reward", i) end
    end
    return PaintQuestRewards(rows)
end

local function FrameShown(frame)
    return frame and frame.IsShown and frame:IsShown()
end

-- The quest log is not the turn-in window. Log rewards live on the map details pane.
local function QuestLogRewardsVisible()
    if FrameShown(QuestFrame) and not (QuestInfoFrame and QuestInfoFrame.questLog) then
        return false
    end
    if FrameShown(MapQuestInfoRewardsFrame) then
        return true
    end
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    if details and FrameShown(details) then
        return true
    end
    if QuestInfoFrame and QuestInfoFrame.questLog and FrameShown(QuestInfoRewardsFrame) then
        return true
    end
    return false
end

local function LogItemLink(kind, index)
    if kind == "choice" and type(GetQuestLogChoiceInfo) == "function" then
        pcall(GetQuestLogChoiceInfo, index)
    elseif kind == "reward" and type(GetQuestLogRewardInfo) == "function" then
        pcall(GetQuestLogRewardInfo, index)
    end
    if type(GetQuestLogItemLink) == "function" then
        local ok, link = pcall(GetQuestLogItemLink, kind, index)
        if ok and type(link) == "string" and not ns.Secret(link) and link:find("item:", 1, true) then
            return link
        end
    end
    local itemID = nil
    if kind == "choice" and type(GetQuestLogChoiceInfo) == "function" then
        local ok, _, _, _, _, _, id = pcall(GetQuestLogChoiceInfo, index)
        if ok then
            itemID = id
        end
    elseif kind == "reward" and type(GetQuestLogRewardInfo) == "function" then
        local ok, _, _, _, _, _, id = pcall(GetQuestLogRewardInfo, index)
        if ok then
            itemID = id
        end
    end
    if type(itemID) == "number" and not ns.Secret(itemID) and itemID > 0 then
        return "item:" .. itemID
    end
    return nil
end

local function AddLogButton(list, seen, button)
    if type(button) ~= "table" or seen[button] or not button.IsShown or not button:IsShown() then
        return
    end
    local kind = button.type
    if kind ~= "choice" and kind ~= "reward" then
        return
    end
    if button.objectType and button.objectType ~= "item" then
        return
    end
    if button.rewardType and button.rewardType ~= "item" then
        return
    end
    local index = button.GetID and button:GetID()
    if type(index) ~= "number" or ns.Secret(index) or index < 1 then
        return
    end
    seen[button] = true
    list[#list + 1] = { button = button, kind = kind, index = index }
end

local function AddLogFrameButtons(list, seen, frame)
    if not frame then
        return
    end
    if type(frame.RewardButtons) == "table" then
        for i = 1, #frame.RewardButtons do
            AddLogButton(list, seen, frame.RewardButtons[i])
        end
    end
    if type(frame.activeRewardElements) == "table" then
        for i = 1, #frame.activeRewardElements do
            AddLogButton(list, seen, frame.activeRewardElements[i])
        end
    end
end

local function QuestLogButtons()
    local list = {}
    local seen = {}
    AddLogFrameButtons(list, seen, MapQuestInfoRewardsFrame)
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    if details then
        AddLogFrameButtons(list, seen, details.RewardsFrame)
        if details.RewardsFrameContainer then
            AddLogFrameButtons(list, seen, details.RewardsFrameContainer.RewardsFrame)
        end
    end
    if QuestInfoFrame and QuestInfoFrame.questLog then
        AddLogFrameButtons(list, seen, QuestInfoFrame.rewardsFrame)
        AddLogFrameButtons(list, seen, QuestInfoRewardsFrame)
    end
    return list
end

local function MarkQuestLog()
    if not ns.char or ns.char.questAdvisor == false or not QuestLogRewardsVisible() then
        return false
    end
    local buttons = QuestLogButtons()
    if #buttons < 1 then
        return false
    end
    local rows = {}
    for i = 1, #buttons do
        local row = buttons[i]
        local link = LogItemLink(row.kind, row.index)
        local result = link and ns.Evaluate(link) or nil
        rows[#rows + 1] = { button = row.button, kind = row.kind, result = result, link = link }
    end
    return PaintQuestRewards(rows)
end

-- Quest markers have their own small, coalesced job. A cold bag scan can span
-- many frames or restart on incoming data; it must not hold up reward arrows.
local questWaiting = false
local function RequestQuestRefresh()
    if questWaiting then return end
    questWaiting = true
    local attempts = 0
    local function paint()
        attempts = attempts + 1
        HideMarked(questMarked)
        local ok, pending = pcall(function()
            if not ns.ready or not ns.char or ns.char.enabled == false then return false end
            local turnIn = MarkQuest()
            local questLog = MarkQuestLog()
            return turnIn or questLog
        end)
        if ok and pending and attempts < 10 and C_Timer and C_Timer.After then
            C_Timer.After(0.2, paint)
        else
            questWaiting = false
            if not ok and not ns.questAdvisorReported then
                ns.questAdvisorReported = true
                ns.Print("Quest advisor error: " .. tostring(pending))
            end
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, paint)
    else
        paint()
    end
end

local function MarkMerchant()
    if not ns.char or ns.char.lootAdvisor == false then
        return false
    end
    if type(GetMerchantNumItems) ~= "function" or type(GetMerchantItemLink) ~= "function" then
        return false
    end
    if MerchantFrame and MerchantFrame.IsShown and not MerchantFrame:IsShown() then
        return false
    end
    local num = GetMerchantNumItems()
    if type(num) ~= "number" or ns.Secret(num) or num < 1 then
        return false
    end
    local per = MERCHANT_ITEMS_PER_PAGE
    if type(per) ~= "number" or ns.Secret(per) or per < 1 then
        per = 10
    end
    local page = MerchantFrame and MerchantFrame.page
    if type(page) ~= "number" or ns.Secret(page) or page < 1 then
        page = 1
    end
    local offset = (page - 1) * per
    local pending = false
    for i = 1, per do
        local index = offset + i
        if index <= num then
            local link = GetMerchantItemLink(index)
            if type(link) == "string" and not ns.Secret(link) then
                local result = ns.Evaluate(link)
                if result.verdict == "pending" then
                    pending = true
                elseif result.verdict == "upgrade" and not result.levelLocked then
                    ShowArrow(_G["MerchantItem" .. i .. "ItemButton"], 0.25, 1, 0.45)
                end
            end
        end
    end
    return pending
end

local PAPER = {
    { name = "CharacterHeadSlot", slot = "HEAD", families = { "INVTYPE_HEAD" } },
    { name = "CharacterNeckSlot", slot = "NECK", families = { "INVTYPE_NECK" } },
    { name = "CharacterShoulderSlot", slot = "SHOULDER", families = { "INVTYPE_SHOULDER" } },
    { name = "CharacterBackSlot", slot = "BACK", families = { "INVTYPE_CLOAK" } },
    { name = "CharacterChestSlot", slot = "CHEST", families = { "INVTYPE_CHEST" } },
    { name = "CharacterWristSlot", slot = "WRIST", families = { "INVTYPE_WRIST" } },
    { name = "CharacterHandsSlot", slot = "HAND", families = { "INVTYPE_HAND" } },
    { name = "CharacterWaistSlot", slot = "WAIST", families = { "INVTYPE_WAIST" } },
    { name = "CharacterLegsSlot", slot = "LEGS", families = { "INVTYPE_LEGS" } },
    { name = "CharacterFeetSlot", slot = "FEET", families = { "INVTYPE_FEET" } },
    { name = "CharacterFinger0Slot", slot = "FINGER1", families = { "INVTYPE_FINGER" } },
    { name = "CharacterFinger1Slot", slot = "FINGER2", families = { "INVTYPE_FINGER" } },
    { name = "CharacterTrinket0Slot", slot = "TRINKET1", families = { "INVTYPE_TRINKET" } },
    { name = "CharacterTrinket1Slot", slot = "TRINKET2", families = { "INVTYPE_TRINKET" } },
    { name = "CharacterRangedSlot", slot = "RANGED", families = { "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT" } },
}

local function MarkPaper()
    if not ns.char or ns.char.bagAdvisor == false or type(ns.bagBest) ~= "table" then
        return false
    end
    if CharacterFrame and CharacterFrame.IsShown and not CharacterFrame:IsShown() then
        return false
    end
    local slots = ns.Slots()
    local pending = false
    for i = 1, #PAPER do
        local row = PAPER[i]
        local button = _G[row.name]
        local slotId = slots[row.slot]
        local equipped = slotId and ns.EquippedLink(slotId) or nil
        local equippedScore = 0
        local equippedLink = nil
        if equipped then
            local result = ns.Evaluate(equipped)
            if result.verdict == "pending" then
                pending = true
            elseif type(result.score) == "number" and result.verdict ~= "cannot" and result.verdict ~= "ignore" then
                equippedScore = result.score
                equippedLink = result.link or equipped
            end
        end
        local best = nil
        for f = 1, #row.families do
            local candidate = ns.bagBest[row.families[f]]
            if type(candidate) == "table" and type(candidate.score) == "number" and (not best or candidate.score > best.score) then
                best = candidate
            end
        end
        if best and button and best.score > equippedScore and best.link ~= equippedLink then
            ShowArrow(button, 0.25, 1, 0.45)
        end
    end
    return pending
end

-- Chest is 1. Head and legs match it. Shoulders, hands, waist, and feet are
-- 3/4. Neck, cloak, wrist, rings, trinkets, and off-hands are 9/16. Weapon
-- rows add the spec's DPS weight times a same-tier DPS-to-primary ratio, so a
-- matched weapon and chest land near each other instead of the weapon always
-- winning on raw score or the ring always losing.
local STAT_BUDGET = {
    INVTYPE_HEAD = 1,
    INVTYPE_NECK = 0.5625,
    INVTYPE_SHOULDER = 0.75,
    INVTYPE_CLOAK = 0.5625,
    INVTYPE_CHEST = 1,
    INVTYPE_ROBE = 1,
    INVTYPE_WRIST = 0.5625,
    INVTYPE_HAND = 0.75,
    INVTYPE_WAIST = 0.75,
    INVTYPE_LEGS = 1,
    INVTYPE_FEET = 0.75,
    INVTYPE_FINGER = 0.5625,
    INVTYPE_TRINKET = 0.5625,
    INVTYPE_SHIELD = 0.5625,
    INVTYPE_HOLDABLE = 0.5625,
    INVTYPE_RELIC = 0.5625,
    INVTYPE_WEAPON = 0.45,
    INVTYPE_WEAPONMAINHAND = 0.45,
    INVTYPE_2HWEAPON = 0.55,
    INVTYPE_WEAPONOFFHAND = 0.35,
    INVTYPE_RANGED = 0.3,
    INVTYPE_RANGEDRIGHT = 0.3,
    INVTYPE_THROWN = 0.3,
}

local DPS_KEY = { ["2h"] = "dps2h", mh = "dpsMH", oh = "dpsOH", ranged = "dpsRanged" }
local DPS_PER_PRIMARY = { ["2h"] = 2.4, mh = 1.6, oh = 1.5, ranged = 2.1 }

local WEAK_SLOTS = {
    { name = "CharacterHeadSlot", inspect = "InspectHeadSlot", slot = "HEAD", loc = "INVTYPE_HEAD" },
    { name = "CharacterNeckSlot", inspect = "InspectNeckSlot", slot = "NECK", loc = "INVTYPE_NECK" },
    { name = "CharacterShoulderSlot", inspect = "InspectShoulderSlot", slot = "SHOULDER", loc = "INVTYPE_SHOULDER" },
    { name = "CharacterBackSlot", inspect = "InspectBackSlot", slot = "BACK", loc = "INVTYPE_CLOAK" },
    { name = "CharacterChestSlot", inspect = "InspectChestSlot", slot = "CHEST", loc = "INVTYPE_CHEST" },
    { name = "CharacterWristSlot", inspect = "InspectWristSlot", slot = "WRIST", loc = "INVTYPE_WRIST" },
    { name = "CharacterHandsSlot", inspect = "InspectHandsSlot", slot = "HAND", loc = "INVTYPE_HAND" },
    { name = "CharacterWaistSlot", inspect = "InspectWaistSlot", slot = "WAIST", loc = "INVTYPE_WAIST" },
    { name = "CharacterLegsSlot", inspect = "InspectLegsSlot", slot = "LEGS", loc = "INVTYPE_LEGS" },
    { name = "CharacterFeetSlot", inspect = "InspectFeetSlot", slot = "FEET", loc = "INVTYPE_FEET" },
    { name = "CharacterFinger0Slot", inspect = "InspectFinger0Slot", slot = "FINGER1", loc = "INVTYPE_FINGER" },
    { name = "CharacterFinger1Slot", inspect = "InspectFinger1Slot", slot = "FINGER2", loc = "INVTYPE_FINGER" },
    { name = "CharacterTrinket0Slot", inspect = "InspectTrinket0Slot", slot = "TRINKET1", loc = "INVTYPE_TRINKET" },
    { name = "CharacterTrinket1Slot", inspect = "InspectTrinket1Slot", slot = "TRINKET2", loc = "INVTYPE_TRINKET" },
    { name = "CharacterMainHandSlot", inspect = "InspectMainHandSlot", slot = "MAINHAND", hand = "mh" },
    { name = "CharacterSecondaryHandSlot", inspect = "InspectSecondaryHandSlot", slot = "OFFHAND", hand = "oh" },
    { name = "CharacterRangedSlot", inspect = "InspectRangedSlot", slot = "RANGED", hand = "ranged" },
}

local function WeightNum(weights, key)
    if not weights or not key or type(ns.ResolveWeight) ~= "function" then
        return 0
    end
    local value = ns.ResolveWeight(weights, key)
    if type(value) ~= "number" or ns.Secret(value) or value <= 0 then
        return 0
    end
    return value
end

local function SlotBudget(loc, kind, weights)
    local stat = STAT_BUDGET[loc] or 0.75
    local ratio = kind and DPS_PER_PRIMARY[kind] or 0
    local budget = stat + WeightNum(weights, kind and DPS_KEY[kind]) * ratio
    if budget <= 0 then
        return 1
    end
    return budget
end

local function PiecePlace(row, meta)
    local loc = meta and meta.equipLoc
    if row.hand == "mh" then
        if loc == "INVTYPE_2HWEAPON" then
            return "2h", "INVTYPE_2HWEAPON"
        end
        return "mh", loc or "INVTYPE_WEAPONMAINHAND"
    end
    if row.hand == "oh" then
        if loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_WEAPONMAINHAND" then
            return "oh", loc
        end
        return nil, loc or "INVTYPE_HOLDABLE"
    end
    if row.hand == "ranged" then
        if loc and loc ~= "INVTYPE_RELIC" then
            return "ranged", loc
        end
        return nil, loc or "INVTYPE_RELIC"
    end
    return nil, row.loc
end

local function ItemLevelOf(link)
    if type(link) ~= "string" then
        return nil
    end
    local function take(fn)
        if type(fn) ~= "function" then
            return nil
        end
        local ok, level = pcall(fn, link)
        if ok and type(level) == "number" and not ns.Secret(level) and level > 0 then
            return level
        end
        return nil
    end
    local detailed = C_Item and C_Item.GetDetailedItemLevelInfo
    return take(detailed) or take(GetDetailedItemLevelInfo)
end

-- A proc-only trinket or relic has no priced stats. A thrown weapon the spec
-- does not use scores nothing. Neither should win just for being small.
local function SkipWeak(row, result, weights)
    local score = result and type(result.score) == "number" and result.score or 0
    local relic = result and result.equipLoc == "INVTYPE_RELIC"
    local unpriced = result and (result.hasProc or result.hasUse) and score < 1
    if unpriced and (row.slot == "TRINKET1" or row.slot == "TRINKET2" or relic) then
        return true
    end
    if row.hand == "ranged" and not relic and WeightNum(weights, "dpsRanged") < 1 and score < 2 then
        return true
    end
    return false
end

local function ButtonOnScreen(button)
    if not button then
        return false
    end
    local probe = button.IsVisible or button.IsShown
    if not probe then
        return false
    end
    local ok, shown = pcall(probe, button)
    if not ok or shown == nil or ns.Secret(shown) then
        return false
    end
    return shown and true or false
end

local function GearButton(button, slotId)
    if not ButtonOnScreen(button) or not button.GetID then
        return false
    end
    local okId, id = pcall(button.GetID, button)
    if not okId or ns.Secret(id) or id ~= slotId then
        return false
    end
    local name = button.GetName and button:GetName()
    if type(name) == "string" and name:find("Slot", 1, true) then
        return true
    end
    if button.icon then
        return true
    end
    return false
end

local function FindGearButton(root, slotId, depth)
    if not root or depth > 5 then
        return nil
    end
    if GearButton(root, slotId) then
        return root
    end
    if not root.GetChildren then
        return nil
    end
    local ok, children = pcall(function()
        return { root:GetChildren() }
    end)
    if not ok or type(children) ~= "table" then
        return nil
    end
    for n = 1, #children do
        local found = FindGearButton(children[n], slotId, depth + 1)
        if found then
            return found
        end
    end
    return nil
end

local function SlotButton(globalName, slotId)
    local named = _G[globalName]
    if GearButton(named, slotId) or ButtonOnScreen(named) then
        return named
    end
    local roots = {
        PaperDollItemsFrame, PaperDollFrame, CharacterFrame,
        InspectPaperDollItemsFrame, InspectFrame,
    }
    for i = 1, #roots do
        local found = FindGearButton(roots[i], slotId, 0)
        if found then
            return found
        end
    end
    return named
end

local function HideWeak()
    for button in pairs(weakShown) do
        if button._fuWeakMark then
            button._fuWeakMark:Hide()
        end
    end
    weakShown = {}
end

-- The paper-doll slot art draws over anything parented to the button, and
-- the slot can be protected. The mark is its own frame, anchored to the slot,
-- so the red rim sits on top of the gold border.
local function ShowWeak(button)
    if not ButtonOnScreen(button) then
        return
    end
    local host = button._fuWeakMark
    if not host then
        local created, frame = pcall(CreateFrame, "Frame", nil, UIParent)
        if not created or not frame then
            return
        end
        host = frame
        host:SetFrameStrata("DIALOG")
        host:EnableMouse(false)
        if host.SetMouseClickEnabled then
            pcall(host.SetMouseClickEnabled, host, false)
        end
        if host.SetMouseMotionEnabled then
            pcall(host.SetMouseMotionEnabled, host, false)
        end
        local function edge()
            local tex = host:CreateTexture(nil, "OVERLAY")
            if tex.SetColorTexture then
                tex:SetColorTexture(1, 0.18, 0.06, 1)
            else
                tex:SetTexture("Interface\\Buttons\\WHITE8x8")
                tex:SetVertexColor(1, 0.18, 0.06, 1)
            end
            return tex
        end
        local thick = 3
        local top = edge()
        top:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
        top:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, 0)
        top:SetHeight(thick)
        local bottom = edge()
        bottom:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, 0)
        bottom:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
        bottom:SetHeight(thick)
        local left = edge()
        left:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -thick)
        left:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, thick)
        left:SetWidth(thick)
        local right = edge()
        right:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, -thick)
        right:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, thick)
        right:SetWidth(thick)
        local wash = host:CreateTexture(nil, "BACKGROUND")
        wash:SetAllPoints(host)
        if wash.SetColorTexture then
            wash:SetColorTexture(1, 0.12, 0.04, 0.28)
        else
            wash:SetTexture("Interface\\Buttons\\WHITE8x8")
            wash:SetVertexColor(1, 0.12, 0.04, 0.28)
        end
        if not button._fuWeakHook and button.HookScript then
            button._fuWeakHook = true
            button:HookScript("OnHide", function(self)
                if self._fuWeakMark then
                    self._fuWeakMark:Hide()
                end
            end)
        end
        button._fuWeakMark = host
    end
    host:ClearAllPoints()
    host:SetPoint("TOPLEFT", button, "TOPLEFT", -1, 1)
    host:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
    local level = 200
    if button.GetFrameLevel then
        local ok, buttonLevel = pcall(button.GetFrameLevel, button)
        if ok and type(buttonLevel) == "number" then
            level = buttonLevel + 80
        end
    end
    if host.SetFrameLevel then
        pcall(host.SetFrameLevel, host, level)
    end
    host:Show()
    weakShown[button] = true
end

local function RememberWeak(link, guid)
    if link == ns.weakLink and guid == ns.weakGUID then
        return
    end
    ns.weakLink = link
    ns.weakGUID = guid
    ns.weakGen = (ns.weakGen or 0) + 1
    if ns.RefreshTooltip then
        ns.RefreshTooltip()
    end
end

function ns.IsWeakPiece(link, guid)
    if type(ns.weakGUID) == "string" and type(guid) == "string" then
        return guid == ns.weakGUID
    end
    if type(ns.weakLink) == "string" and type(link) == "string" then
        return link == ns.weakLink
    end
    return false
end

local function InspectingSelf()
    if not InspectFrame or not InspectFrame.IsShown or not InspectFrame:IsShown() then
        return false
    end
    local unit = InspectFrame.unit
    if type(unit) ~= "string" or ns.Secret(unit) or unit == "" then
        return false
    end
    if unit == "player" then
        return true
    end
    if type(UnitIsUnit) ~= "function" then
        return false
    end
    local ok, same = pcall(UnitIsUnit, unit, "player")
    if not ok or same == nil or ns.Secret(same) then
        return false
    end
    return same and true or false
end

local function WorsePiece(quality, score, ilvl, budget, best)
    if not best then
        return true
    end
    local scale = math.max(best.quality, quality, 1)
    local gap = (best.quality - quality) / scale
    if gap > 0.12 then
        return true
    end
    if gap < -0.12 then
        return false
    end
    if type(ilvl) == "number" and type(best.ilvl) == "number" and ilvl ~= best.ilvl then
        return ilvl < best.ilvl
    end
    if quality ~= best.quality then
        return quality < best.quality
    end
    if score ~= best.score then
        return score < best.score
    end
    return budget > best.budget
end

local function MarkWeak()
    local slots = ns.Slots()
    if not slots or type(ns.Evaluate) ~= "function" then
        return false
    end
    local weights = ns.MergedWeights and ns.MergedWeights(ns.ClassFile()) or nil
    local pending = false
    local best = nil
    for i = 1, #WEAK_SLOTS do
        local row = WEAK_SLOTS[i]
        local slotId = slots[row.slot]
        local link = slotId and ns.EquippedLink(slotId) or nil
        if link then
            local guidOk, guid = pcall(ns.EquippedGUID, slotId)
            if not guidOk or type(guid) ~= "string" then
                guid = nil
            end
            local evalOk, result = pcall(ns.Evaluate, link, guid)
            if not evalOk then
                result = nil
            end
            if result and result.verdict == "pending" then
                pending = true
            elseif not SkipWeak(row, result, weights) then
                local meta = ns.ItemMeta(link)
                local score = 0
                if result and type(result.score) == "number" then
                    score = result.score
                end
                local kind, loc = PiecePlace(row, meta)
                local budget = SlotBudget(loc, kind, weights)
                local quality = score / budget
                local ilvl = ItemLevelOf(link)
                if WorsePiece(quality, score, ilvl, budget, best) then
                    best = {
                        row = row,
                        quality = quality,
                        score = score,
                        ilvl = ilvl,
                        budget = budget,
                        link = (result and result.link) or link,
                        guid = guid,
                    }
                end
            end
        end
    end
    -- A slot that is still loading must not hide the piece we can already score.
    if not best then
        if pending then
            return true
        end
        HideWeak()
        RememberWeak(nil, nil)
        return false
    end
    HideWeak()
    if FrameShown(CharacterFrame) or FrameShown(PaperDollFrame) then
        ShowWeak(SlotButton(best.row.name, slots[best.row.slot]))
    end
    if InspectingSelf() then
        ShowWeak(SlotButton(best.row.inspect, slots[best.row.slot]))
    end
    RememberWeak(best.link, best.guid)
    return pending
end

local function BestKey(best)
    if type(best) ~= "table" then
        return ""
    end
    local bits = {}
    for family, row in pairs(best) do
        bits[#bits + 1] = tostring(family) .. "=" .. tostring(row and row.score) .. tostring(row and row.link or "")
    end
    table.sort(bits)
    return table.concat(bits, ";")
end

-- True when the bag arrow should show. Nil is not used: a pending item
-- stays false until the next advisor pass, which asks Baganator to redraw.
local function BagUpgrade(itemLink)
    if not ns.ready or not ns.char or ns.char.enabled == false or ns.char.bagAdvisor == false then
        return false
    end
    if type(itemLink) ~= "string" or ns.Secret(itemLink) then
        return false
    end
    local result = ns.Evaluate(itemLink)
    if not result or result.verdict == "pending" then
        return false
    end
    return result.verdict == "upgrade" and not result.levelLocked
end

RefreshBaganator = function()
    if type(Baganator) ~= "table" or type(Baganator.API) ~= "table" or type(Baganator.API.RequestItemButtonsRefresh) ~= "function" then
        return
    end
    local reason = Baganator.Constants and Baganator.Constants.RefreshReason
    if type(reason) == "table" then
        Baganator.API.RequestItemButtonsRefresh({ reason.ItemWidgets, reason.Searches })
    else
        Baganator.API.RequestItemButtonsRefresh()
    end
end

-- Baganator owns the button layout, so the arrow is one of its corner icons.
-- Top-left and first in line, ahead of the junk coin, which is the same
-- overlap the Bagnon buttons needed a child frame to cover.
local function RegisterBaganator()
    if ns._fuBaganator or type(Baganator) ~= "table" or type(Baganator.API) ~= "table" then
        return
    end
    if type(Baganator.API.RegisterCornerWidget) ~= "function" then
        return
    end
    ns._fuBaganator = true
    local ok, err = pcall(function()
        Baganator.API.RegisterCornerWidget("Forever Upgrade", "forever_upgrade", function(_, details)
            return BagUpgrade(details and details.itemLink)
        end, function(itemButton)
            local arrow = itemButton:CreateTexture(nil, "OVERLAY")
            arrow:SetTexture("Interface\\AddOns\\ForeverUpgrade\\Media\\UpgradeArrow")
            arrow:SetSize(16, 16)
            return arrow
        end, { corner = "top_left", priority = 1 })
        if type(Baganator.API.RegisterUpgradePlugin) == "function" then
            Baganator.API.RegisterUpgradePlugin("Forever Upgrade", "forever_upgrade", function(itemLink)
                return BagUpgrade(itemLink)
            end)
        end
    end)
    if not ok and not ns.baganatorReported then
        ns.baganatorReported = true
        ns.Print("Baganator: " .. tostring(err))
    end
end

-- Auctionator's name column clips. The percent is its own text, pinned to the
-- right edge, so a long item name does not cut off "+36%".
local auctionCells = setmetatable({}, { __mode = "k" })

local function AuctionRowLink(row)
    if type(row) ~= "table" then
        return nil
    end
    local link = row.itemLink
    if type(link) == "string" and not ns.Secret(link) and link:find("item:", 1, true) then
        return link
    end
    link = row.itemString
    if type(link) == "string" and not ns.Secret(link) and link:find("item:", 1, true) then
        return link
    end
    local entries = row.entries
    local first = type(entries) == "table" and entries[1] or nil
    link = type(first) == "table" and first.itemLink or nil
    if type(link) == "string" and not ns.Secret(link) and link:find("item:", 1, true) then
        return link
    end
    local key = row.itemKey
    if type(key) ~= "table" then
        return nil
    end
    local id = key.itemID
    if type(id) ~= "number" or ns.Secret(id) or id <= 0 then
        return nil
    end
    local suffix = key.itemSuffix
    if type(suffix) == "number" and not ns.Secret(suffix) and suffix ~= 0 then
        if ns.SuffixLink then
            return ns.SuffixLink(id, suffix)
        end
        return nil
    end
    return "item:" .. id
end

local function AuctionPercent(link)
    if not ns.ready or not ns.char or ns.char.enabled == false or type(ns.Evaluate) ~= "function" then
        return nil
    end
    local ok, result = pcall(ns.Evaluate, link)
    if not ok or type(result) ~= "table" then
        return nil
    end
    if result.verdict ~= "upgrade" and result.verdict ~= "downgrade" then
        return nil
    end
    local pct = ns.UpgradePercent(result.score, result.equippedScore)
    if not pct then
        return nil
    end
    if result.verdict == "upgrade" then
        return "|cff00ff00+" .. pct .. "%|r"
    end
    return "|cffff6666-" .. pct .. "%|r"
end

local function AuctionPercentText(cell)
    local pct = cell._fuPct
    if pct then
        return pct
    end
    pct = cell:CreateFontString(nil, "OVERLAY", "ChatFontNormal")
    pct:SetJustifyH("RIGHT")
    if pct.SetWordWrap then
        pct:SetWordWrap(false)
    end
    cell._fuPct = pct
    return pct
end

local function PaintAuctionCell(cell)
    local text = cell.Text
    if not text or not text.SetPoint then
        return
    end
    local tag = nil
    if ns.ready and ns.char and ns.char.enabled ~= false then
        local link = AuctionRowLink(cell.rowData)
        if link then
            tag = AuctionPercent(link)
        end
    end
    local pct = AuctionPercentText(cell)
    text:ClearAllPoints()
    if cell.Icon then
        text:SetPoint("LEFT", cell.Icon, "RIGHT", 4, -1)
    else
        text:SetPoint("LEFT", cell, "LEFT", 18, -1)
    end
    if tag then
        pct:ClearAllPoints()
        pct:SetPoint("RIGHT", cell, "RIGHT", -1, -1)
        pct:SetText(tag)
        pct:Show()
        text:SetPoint("RIGHT", pct, "LEFT", -4, 0)
    else
        pct:Hide()
        pct:SetText("")
        text:SetPoint("RIGHT", cell, "RIGHT", 1, 0)
    end
end

-- The Buy tab is Blizzard's browse list. The name cell resets its own right
-- edge whenever the item name arrives, so the percent is applied after that
-- and kept in a side table. A field on the cell would ride along into
-- Blizzard's layout and taint the auction house.
local browseCells = setmetatable({}, { __mode = "k" })
local browseText = setmetatable({}, { __mode = "k" })
local browseTouched = setmetatable({}, { __mode = "k" })
local browsePainting = false

local function BrowsePercentText(cell)
    local pct = browseText[cell]
    if pct then
        return pct
    end
    pct = cell:CreateFontString(nil, "OVERLAY", "Number14FontWhite")
    pct:SetJustifyH("RIGHT")
    if pct.SetWordWrap then
        pct:SetWordWrap(false)
    end
    browseText[cell] = pct
    return pct
end

local function PaintBrowseCell(cell)
    if browsePainting or type(cell) ~= "table" then
        return
    end
    local text = cell.Text
    if not text or not text.SetPoint then
        return
    end
    browsePainting = true
    local tag = nil
    if ns.ready and ns.char and ns.char.enabled ~= false then
        local link = AuctionRowLink(cell.rowData)
        if link then
            tag = AuctionPercent(link)
        end
    end
    local pct = BrowsePercentText(cell)
    local extra = cell.ExtraInfo
    if tag then
        pct:ClearAllPoints()
        pct:SetPoint("RIGHT", cell, "RIGHT", -1, 0)
        pct:SetText(tag)
        pct:Show()
        if extra and extra.IsShown and extra:IsShown() then
            extra:SetPoint("RIGHT", pct, "LEFT", -4, 0)
            text:SetPoint("RIGHT", extra, "LEFT", 0, 0)
        else
            text:SetPoint("RIGHT", pct, "LEFT", -4, 0)
        end
        browseTouched[cell] = true
    else
        pct:Hide()
        pct:SetText("")
        if browseTouched[cell] then
            text:SetPoint("RIGHT", cell, "RIGHT", 1, 0)
            if extra and extra.SetPoint then
                extra:SetPoint("RIGHT", cell, "RIGHT", 1, 0)
            end
            browseTouched[cell] = nil
            if extra and cell.GetWidth and text.IsTruncated and cell:GetWidth() ~= 0 and text:IsTruncated() then
                text:SetPoint("RIGHT", extra, "LEFT")
                extra:Show()
            elseif extra and extra.Hide then
                extra:Hide()
            end
        end
    end
    browsePainting = false
end

local function PaintAuctionNames()
    for cell in pairs(auctionCells) do
        if ButtonOnScreen(cell) then PaintAuctionCell(cell) end
    end
    for cell in pairs(browseCells) do
        if ButtonOnScreen(cell) then PaintBrowseCell(cell) end
    end
end

-- Cells copy the mixin function when they are built. Hooking the mixin
-- afterwards does not change cells that already exist, so each name cell is
-- hooked on its own once the browse list has created it.
local browseHooked = setmetatable({}, { __mode = "k" })

local function RestoreBrowseCell(cell)
    local pct = browseText[cell]
    if pct then
        pct:Hide()
        pct:SetText("")
    end
    if browseTouched[cell] and cell.Text and cell.Text.SetPoint then
        cell.Text:SetPoint("RIGHT", cell, "RIGHT", 1, 0)
        if cell.ExtraInfo and cell.ExtraInfo.SetPoint then
            cell.ExtraInfo:SetPoint("RIGHT", cell, "RIGHT", 1, 0)
        end
    end
    browseTouched[cell] = nil
end

local function HookBrowseCell(cell)
    if browseHooked[cell] or type(cell) ~= "table" or type(cell.HandleItemNameTruncation) ~= "function" then
        return
    end
    if not cell.Text or not cell.ExtraInfo then
        return
    end
    browseHooked[cell] = true
    browseCells[cell] = true
    hooksecurefunc(cell, "HandleItemNameTruncation", function(self)
        PaintBrowseCell(self)
    end)
    if type(cell.ClearDisplay) == "function" then
        hooksecurefunc(cell, "ClearDisplay", function(self)
            RestoreBrowseCell(self)
        end)
    end
end

local function HookBrowseRows(builder)
    local rows = type(builder) == "table" and rawget(builder, "rows") or nil
    if type(rows) ~= "table" then
        return
    end
    for i = 1, #rows do
        local cells = rawget(rows[i], "cells")
        if type(cells) == "table" then
            for c = 1, #cells do
                local cell = cells[c]
                if type(cell) == "table" and rawget(cell, "Text") and rawget(cell, "ExtraInfo") then
                    HookBrowseCell(cell)
                    PaintBrowseCell(cell)
                end
            end
        end
    end
end

local function HookBrowse()
    if type(hooksecurefunc) ~= "function" then
        return
    end
    local mixin = AuctionHouseTableCellItemDisplayMixin
    if not ns._fuBrowseMixin and type(mixin) == "table" and type(mixin.HandleItemNameTruncation) == "function" then
        ns._fuBrowseMixin = true
        hooksecurefunc(mixin, "HandleItemNameTruncation", function(self)
            browseCells[self] = true
            PaintBrowseCell(self)
        end)
        if type(mixin.ClearDisplay) == "function" then
            hooksecurefunc(mixin, "ClearDisplay", function(self)
                RestoreBrowseCell(self)
            end)
        end
    end
    if ns._fuBrowseBuilder then
        return
    end
    local frame = AuctionHouseFrame
    local browse = frame and frame.BrowseResultsFrame
    local list = browse and browse.ItemList
    local builder = list and rawget(list, "tableBuilder")
    if type(builder) ~= "table" or type(builder.AddRow) ~= "function" then
        if list and not ns._fuBrowseInit and type(list.Init) == "function" then
            ns._fuBrowseInit = true
            hooksecurefunc(list, "Init", function()
                HookBrowse()
            end)
        end
        return
    end
    ns._fuBrowseBuilder = true
    hooksecurefunc(builder, "AddRow", function(self)
        HookBrowseRows(self)
    end)
    if type(builder.Arrange) == "function" then
        hooksecurefunc(builder, "Arrange", function(self)
            HookBrowseRows(self)
        end)
    end
    HookBrowseRows(builder)
end

local function HookAuctionator()
    if ns._fuAuctionHook or type(hooksecurefunc) ~= "function" then
        return
    end
    local mixin = AuctionatorItemKeyCellTemplateMixin
    if type(mixin) ~= "table" or type(mixin.Populate) ~= "function" then
        return
    end
    ns._fuAuctionHook = true
    hooksecurefunc(mixin, "Populate", function(self)
        auctionCells[self] = true
        PaintAuctionCell(self)
    end)
end

local function DoRefresh()
    if not ns.ready or not ns.char or ns.char.enabled == false then
        HideMarked()
        HideWeak()
        local had = type(ns.bagBest) == "table"
        ns.bagBest = nil
        local hadWeak = ns.weakLink ~= nil or ns.weakGUID ~= nil
        ns.weakLink = nil
        ns.weakGUID = nil
        if hadWeak then
            ns.weakGen = (ns.weakGen or 0) + 1
        end
        if had then
            ns.bagGen = (ns.bagGen or 0) + 1
        end
        if had or hadWeak then
            if ns.RefreshTooltip then
                ns.RefreshTooltip()
            end
        end
        RefreshBaganator()
        PaintAuctionNames()
        lastBagSig = nil
        ns.bagSig = nil
        ns.bagsSettled = false
        bagWork = nil
        return
    end
    -- Moving around loads other people's items and can fire bag updates that
    -- do not change your bags. Scoring every slot again on those events is
    -- what stutters a bag tooltip. A real bag change still rescans, and a
    -- merchant, loot, or weight change sets advisorFull so it is not skipped.
    local sig, links = BagSignature()
    local stamp = tostring(ns.evalStamp or 0) .. "|" .. tostring(ns.cacheGen or 0)
    local full = ns.advisorFull
    if not full and ns.bagsSettled and sig == lastBagSig and stamp == ns.bagStamp then
        return
    end
    local bagsChanged = sig ~= ns.bagSig
    ns.bagSig = sig
    if bagsChanged and ns.DropWeaponScores then
        ns.DropWeaponScores()
    end
    local before = BestKey(ns.bagBest)
    local pending = false
    if ns.char.bagAdvisor ~= false then
        if not ns.bagsSettled or sig ~= lastBagSig or stamp ~= ns.bagStamp then
            local waiting, working = ScanBags(links, sig, stamp)
            if working then
                return true
            end
            pending = waiting
        end
    else
        ns.bagBest = nil
        bagWork = nil
    end
    lastBagSig = sig
    ns.bagStamp = stamp
    ns.advisorFull = false
    HideMarked()
    if MarkLoot() then
        pending = true
    end
    if MarkMerchant() then
        pending = true
    end
    if MarkPaper() then
        pending = true
    end
    if MarkWeak() then
        pending = true
    end
    if pending then
        queued = true
    end
    if BestKey(ns.bagBest) ~= before then
        ns.bagGen = (ns.bagGen or 0) + 1
        if ns.RefreshTooltip then
            ns.RefreshTooltip()
        end
    end
    RefreshBaganator()
    PaintAuctionNames()
    ns.bagsSettled = not pending
end

local HookFrames

function ns.RefreshAdvisors(reason)
    RequestBagRefresh()
    if reason ~= "bag" and reason ~= "layout" then RequestQuestRefresh() end
    snapshotDirty = true
    if reason ~= "bag" then
        ns.advisorFull = true
        -- Item loads/gear/weights can change scores halfway through a pass.
        if reason ~= "layout" then bagWork = nil end
    end
    queued = true
    if running then
        return
    end
    running = true
    local attempts = 0
    local function pump()
        if not queued then
            running = false
            return
        end
        queued = false
        local ok, more = pcall(function()
            if HookFrames then
                HookFrames()
            end
            return DoRefresh()
        end)
        if not ok and not ns.advisorReported then
            ns.advisorReported = true
            ns.Print("Advisor error: " .. tostring(more))
            bagWork = nil
        end
        if ok and more and C_Timer and C_Timer.After then
            queued = true
            C_Timer.After(0, pump)
            return
        end
        attempts = attempts + 1
        -- A missing server item must not rescan every bag five times a second
        -- forever. Item-load/bag/UI events can start a fresh attempt later.
        if queued and attempts < 10 and C_Timer and C_Timer.After then
            C_Timer.After(attempts < 3 and 0.2 or 1, pump)
        else
            queued = false
            running = false
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.2, pump)
    else
        pump()
    end
end

local function Wrap(event, reason)
    local prev = ns.handlers[event]
    ns.On(event, function(...)
        if prev then
            prev(...)
        end
        ns.RefreshAdvisors(reason)
    end)
end

Wrap("BAG_UPDATE_DELAYED", "bag")
Wrap("PLAYER_EQUIPMENT_CHANGED")

local function OnAdvisorEvent()
    ns.RefreshAdvisors()
end

ns.On("LOOT_OPENED", OnAdvisorEvent)
ns.On("LOOT_SLOT_CHANGED", OnAdvisorEvent)
ns.On("LOOT_CLOSED", OnAdvisorEvent)
ns.On("QUEST_DETAIL", RequestQuestRefresh)
ns.On("QUEST_COMPLETE", RequestQuestRefresh)
ns.On("QUEST_ITEM_UPDATE", RequestQuestRefresh)
ns.On("QUEST_FINISHED", RequestQuestRefresh)
ns.On("BANKFRAME_OPENED", OnAdvisorEvent)
ns.On("BANKFRAME_CLOSED", OnAdvisorEvent)
ns.On("MERCHANT_SHOW", OnAdvisorEvent)
ns.On("MERCHANT_UPDATE", OnAdvisorEvent)
ns.On("MERCHANT_CLOSED", OnAdvisorEvent)
ns.On("INSPECT_READY", OnAdvisorEvent)

local function HookFrame(frame)
    if not frame or frame._fuAdvisor or not frame.HookScript then
        return
    end
    frame._fuAdvisor = true
    frame:HookScript("OnShow", function()
        ns.RefreshAdvisors()
    end)
end

local function HookQuestLog()
    if ns._fuQuestLogHook or type(hooksecurefunc) ~= "function" then
        return
    end
    ns._fuQuestLogHook = true
    if type(QuestInfo_Display) == "function" then
        hooksecurefunc("QuestInfo_Display", RequestQuestRefresh)
    end
    if type(QuestFrameItems_Update) == "function" then
        hooksecurefunc("QuestFrameItems_Update", RequestQuestRefresh)
    end
end

local bagShownHooks = setmetatable({}, { __mode = "k" })
local bagUpdateHooks = setmetatable({}, { __mode = "k" })
local bagGenerateHooked = false
local bagGlobalHooks = {}
local function BagLayoutChanged()
    ns.RefreshAdvisors("layout")
end

local function HookBagFrame(frame)
    if type(frame) ~= "table" then return end
    if not bagShownHooks[frame] and type(frame.HookScript) == "function" then
        bagShownHooks[frame] = true
        frame:HookScript("OnShow", BagLayoutChanged)
    end
    if not bagUpdateHooks[frame] and type(frame.UpdateItems) == "function"
        and type(hooksecurefunc) == "function" then
        bagUpdateHooks[frame] = true
        hooksecurefunc(frame, "UpdateItems", BagLayoutChanged)
    end
end

HookFrames = function()
    HookBrowse()
    HookAuctionator()
    RegisterBaganator()
    HookQuestLog()
    EachContainerFrame(HookBagFrame)
    for _, name in ipairs({ "ContainerFrame_Update", "OpenAllBags", "ToggleAllBags", "OpenBackpack", "ToggleBackpack" }) do
        if not bagGlobalHooks[name] and type(_G[name]) == "function" and type(hooksecurefunc) == "function" then
            bagGlobalHooks[name] = true
            hooksecurefunc(name, BagLayoutChanged)
        end
    end
    if not bagGenerateHooked and type(ContainerFrame_GenerateFrame) == "function"
        and type(hooksecurefunc) == "function" then
        bagGenerateHooked = true
        hooksecurefunc("ContainerFrame_GenerateFrame", function(frame)
            HookBagFrame(frame)
            BagLayoutChanged()
        end)
    end
    HookFrame(LootFrame)
    HookFrame(MerchantFrame)
    HookFrame(CharacterFrame)
    HookFrame(PaperDollFrame)
    HookFrame(InspectFrame)
    if PaperDollFrame and not PaperDollFrame._fuWeakHide and PaperDollFrame.HookScript then
        PaperDollFrame._fuWeakHide = true
        PaperDollFrame:HookScript("OnHide", function()
            HideWeak()
        end)
    end
    HookFrame(QuestFrame)
    HookFrame(QuestMapFrame)
    HookFrame(BankFrame)
end

ns.On("PLAYER_ENTERING_WORLD", function()
    HookFrames()
    ns.RefreshAdvisors()
end)

-- Blizzard_AuctionHouseUI loads the first time the auction house opens.
local auctionHouseWatch = CreateFrame("Frame")
auctionHouseWatch:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "Blizzard_AuctionHouseUI" then
        return
    end
    HookBrowse()
    HookAuctionator()
end)
pcall(auctionHouseWatch.RegisterEvent, auctionHouseWatch, "ADDON_LOADED")
pcall(auctionHouseWatch.RegisterEvent, auctionHouseWatch, "AUCTION_HOUSE_SHOW")

RegisterBaganator()
