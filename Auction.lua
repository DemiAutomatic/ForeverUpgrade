-- Auction house upgrade scan.
-- Reads the client's full auction list, keeps the cheapest buyout of each
-- piece of gear, and scores it with the same weights as the tooltip.
-- The window lists every slot and keeps the pieces that fit the budget.
local _, ns = ...

local COOLDOWN = 15 * 60
local RESPONSE_TIMEOUT = 20
local LOAD_TIMEOUT = 12
local READ_BATCH = 400
local SCORE_SLICE_MS = 2
local SCORE_BATCH = 40
local OPTION_MAX = 24
local CELL_H = 46
local OPTION_H = 44
local OTHER_SCAN_SETTLE = 2

local GEAR_LOC = {
    INVTYPE_HEAD = true,
    INVTYPE_NECK = true,
    INVTYPE_SHOULDER = true,
    INVTYPE_CHEST = true,
    INVTYPE_ROBE = true,
    INVTYPE_WAIST = true,
    INVTYPE_LEGS = true,
    INVTYPE_FEET = true,
    INVTYPE_WRIST = true,
    INVTYPE_HAND = true,
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
    INVTYPE_CLOAK = true,
    INVTYPE_WEAPON = true,
    INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_SHIELD = true,
    INVTYPE_HOLDABLE = true,
    INVTYPE_2HWEAPON = true,
    INVTYPE_RANGED = true,
    INVTYPE_RANGEDRIGHT = true,
    INVTYPE_THROWN = true,
    INVTYPE_RELIC = true,
}

local SLOTS = {
    { key = "INVTYPE_HEAD", label = "Head" },
    { key = "INVTYPE_NECK", label = "Neck" },
    { key = "INVTYPE_SHOULDER", label = "Shoulder" },
    { key = "INVTYPE_CLOAK", label = "Back" },
    { key = "INVTYPE_CHEST", label = "Chest" },
    { key = "INVTYPE_WRIST", label = "Wrist" },
    { key = "INVTYPE_HAND", label = "Hands" },
    { key = "INVTYPE_WAIST", label = "Waist" },
    { key = "INVTYPE_LEGS", label = "Legs" },
    { key = "INVTYPE_FEET", label = "Feet" },
    { key = "INVTYPE_FINGER", label = "Rings" },
    { key = "INVTYPE_TRINKET", label = "Trinkets" },
    { key = "mainhand", label = "Main hand" },
    { key = "offhand", label = "Off hand" },
    { key = "twohand", label = "Two-hand" },
    { key = "ranged", label = "Ranged" },
}

local SLOT_KEY = {}
for i = 1, #SLOTS do
    SLOT_KEY[SLOTS[i].key] = true
end

-- Type filters are scoped to their category, so armor and weapon preferences
-- can coexist. Category is the control for showing only one kind of gear.
local FILTERS = {
    { key = "category", label = "Gear", width = 136, tip = "Show body armor, weapons (including shields, held off-hands and relics), or accessories (jewelry and cloaks).", options = {
        { "all", "All gear" }, { "armor", "Body armor" },
        { "weapon", "Weapons" }, { "accessory", "Accessories" },
    } },
    { key = "armor", label = "Armor", width = 116, tip = "Applies to body armor only. Weapons, shields, jewelry and cloaks keep their own filters.", options = {
        { "all", "Any armor" }, { "cloth", "Cloth" }, { "leather", "Leather" },
        { "mail", "Mail" }, { "plate", "Plate" },
    } },
    { key = "weapon", label = "Weapon", width = 190, tip = "Applies to weapons and off-hand items only. Armor and accessories remain visible unless you change Gear.", options = {
        { "all", "Any weapon / off-hand" }, { "onehand", "One-hand weapons" },
        { "twohand", "Two-hand weapons" }, { "ranged", "Ranged weapons" },
        { "axe1h", "One-hand axes" }, { "axe2h", "Two-hand axes" },
        { "mace1h", "One-hand maces" }, { "mace2h", "Two-hand maces" },
        { "sword1h", "One-hand swords" }, { "sword2h", "Two-hand swords" },
        { "dagger", "Daggers" }, { "fist", "Fist weapons" }, { "polearm", "Polearms" },
        { "staff", "Staves" }, { "bow", "Bows" }, { "crossbow", "Crossbows" },
        { "gun", "Guns" }, { "wand", "Wands" }, { "thrown", "Thrown" },
        { "shield", "Shields" }, { "held", "Held in off-hand" }, { "relic", "Relics" },
    } },
    { key = "quality", label = "Quality", width = 128, tip = "Minimum item quality. Filters existing upgrades immediately; no new scan is needed.", options = {
        { "all", "Any quality" }, { "2", "Uncommon+" }, { "3", "Rare+" }, { "4", "Epic+" },
    } },
}

local function FilterValue(definition)
    local saved = ns.char and ns.char.ahFilters
    local value = type(saved) == "table" and saved[definition.key]
    for _, option in ipairs(definition.options) do
        if value == option[1] then return value, option[2] end
    end
    return "all", definition.options[1][2]
end

local function ActiveFilters()
    local values, count = {}, 0
    for _, definition in ipairs(FILTERS) do
        local value = FilterValue(definition)
        values[definition.key] = value
        if value ~= "all" then count = count + 1 end
    end
    return values, count
end

local function GearCategory(row)
    local group = row.group
    if group == "mainhand" or group == "offhand" or group == "twohand" or group == "ranged" then
        return "weapon"
    end
    if group == "INVTYPE_NECK" or group == "INVTYPE_CLOAK" or group == "INVTYPE_FINGER" or group == "INVTYPE_TRINKET" then
        return "accessory"
    end
    return "armor"
end

local function MatchesFilters(row, filters)
    local category = GearCategory(row)
    if filters.category ~= "all" and filters.category ~= category then return false end
    if filters.quality ~= "all" and (not row.quality or row.quality < tonumber(filters.quality)) then return false end
    if category == "armor" and filters.armor ~= "all" and row.armorType ~= filters.armor then return false end
    if category == "weapon" and filters.weapon ~= "all" then
        local weapon = filters.weapon
        if weapon == "onehand" then
            return row.weaponType ~= nil and (row.equipLoc == "INVTYPE_WEAPON" or row.equipLoc == "INVTYPE_WEAPONMAINHAND" or row.equipLoc == "INVTYPE_WEAPONOFFHAND")
        elseif weapon == "twohand" then
            return row.equipLoc == "INVTYPE_2HWEAPON"
        elseif weapon == "ranged" then
            return row.weaponType ~= nil and row.group == "ranged" and row.equipLoc ~= "INVTYPE_RELIC"
        end
        return row.weaponType == weapon
    end
    return true
end

local scanner = { state = "idle" }
local candidates = {}
local scored = {}
local scoreDirty = true
local scoreToken = 0
local inventoryGen = 0
local loadedSaved = false
local savedWhen = nil
local scanKind = nil
local wantReads = false
local ahOpen = false
local statusText = "Open the auction house and press Scan."
local auctionFrame
local ahButton
local pendingSearch
local slotCells = {}
local optionRows = {}
local selectedSlot = "INVTYPE_HEAD"
local moneySetting = false
local moneyToken = 0
local statusChanged = 0

local StartScore
local RefreshList
local UpdateScanButton
local EnsureFrame
local PlaceScanButton

local function SetFilter(key, value)
    if not ns.char then return end
    if type(ns.char.ahFilters) ~= "table" then ns.char.ahFilters = {} end
    ns.char.ahFilters[key] = value ~= "all" and value or nil
    if auctionFrame then
        auctionFrame.selectFilteredSlot = true
        if auctionFrame.optScroll then auctionFrame.optScroll:SetVerticalScroll(0) end
        if auctionFrame.slotScroll then auctionFrame.slotScroll:SetVerticalScroll(0) end
    end
    if RefreshList then RefreshList() end
end

local function SetStatus(text, done, total)
    statusText = text or ""
    statusChanged = GetTime()
    if auctionFrame and auctionFrame.status then
        auctionFrame.status:SetText(statusText)
        if auctionFrame.progress then
            auctionFrame.progress:SetShown(total ~= nil and total > 0)
            if total and total > 0 then
                auctionFrame.progress:SetValue(math.min(1, (done or 0) / total))
            end
        end
    end
end

local function Budget()
    local n = ns.char and ns.char.ahBudget
    if not ns.IsFiniteNumber(n) or n < 0 then
        return 50 * 10000
    end
    return math.floor(n)
end

local function ValueMode()
    return not ns.char or ns.char.ahValue ~= false
end

local function TotalMode()
    return ns.char and ns.char.ahTotal == true
end

local function FormatLeft(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function AgeText(when)
    if type(when) ~= "number" then
        return "the last scan"
    end
    local age = time() - when
    if age < 90 then
        return "just now"
    end
    if age < 3600 then
        return math.floor(age / 60) .. " min ago"
    end
    if age < 86400 then
        return math.floor(age / 3600) .. " hr ago"
    end
    return math.floor(age / 86400) .. " d ago"
end

local function MoneyText(copper)
    copper = math.floor(copper or 0)
    if copper <= 0 then
        return "0c"
    end
    if type(GetCoinTextureString) == "function" then
        local ok, text = pcall(GetCoinTextureString, copper)
        if ok and type(text) == "string" and text ~= "" then
            return text
        end
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = gold .. "g"
    end
    if silver > 0 then
        parts[#parts + 1] = silver .. "s"
    end
    if cop > 0 or (gold == 0 and silver == 0) then
        parts[#parts + 1] = cop .. "c"
    end
    if #parts == 0 then
        return "0c"
    end
    return table.concat(parts, " ")
end

local function BudgetLabel()
    if Budget() <= 0 then
        return "no gold limit"
    end
    return MoneyText(Budget())
end

local function MoneyFocused()
    local frame = auctionFrame
    if not frame then
        return false
    end
    local money = frame.money
    if money and money.GoldBox and (money.GoldBox:HasFocus() or money.SilverBox:HasFocus() or money.CopperBox:HasFocus()) then
        return true
    end
    if frame.goldBox and (frame.goldBox:HasFocus() or frame.silverBox:HasFocus() or frame.copperBox:HasFocus()) then
        return true
    end
    return false
end

local function SyncMoneyFields()
    local frame = auctionFrame
    if not frame or MoneyFocused() then
        return
    end
    local copper = Budget()
    moneySetting = true
    if frame.money and frame.money.SetAmount then
        pcall(frame.money.SetAmount, frame.money, copper)
    elseif frame.goldBox then
        frame.goldBox:SetText(tostring(math.floor(copper / 10000)))
        frame.silverBox:SetText(tostring(math.floor((copper % 10000) / 100)))
        frame.copperBox:SetText(tostring(copper % 100))
    end
    moneySetting = false
end

local function Ruleset()
    local rules = C_GameRules
    if rules and rules.IsHardcoreActive then
        local ok, hardcore = pcall(rules.IsHardcoreActive)
        if ok and hardcore then
            return "HC"
        end
    end
    local enum = Enum and Enum.GameRule
    local function active(rule)
        if not rule or not rules or not rules.IsGameRuleActive then
            return false
        end
        local ok, value = pcall(rules.IsGameRuleActive, rule)
        return ok and value and true or false
    end
    if enum then
        local pvp = active(enum.PvPRuleset)
        local rp = active(enum.RPRuleset)
        if pvp and rp then
            return "RPPvP"
        end
        if pvp then
            return "PvP"
        end
        if rp then
            return "RP"
        end
        if active(enum.HardcoreRuleset) then
            return "HC"
        end
    end
    return "PvE"
end

-- Forever's regional realms share one auction house per ruleset and faction.
local function AuctionKey()
    local faction = "Neutral"
    if UnitFactionGroup then
        local name = UnitFactionGroup("player")
        if type(name) == "string" and name ~= "" then
            faction = name
        end
    end
    local regional = false
    if type(RegionalUniqueNamesEnabled) == "function" then
        local ok, value = pcall(RegionalUniqueNamesEnabled)
        regional = ok and value and true or false
    end
    if regional then
        return Ruleset() .. "-" .. faction
    end
    local realm = (GetRealmName and GetRealmName()) or ""
    if realm == "" and GetNormalizedRealmName then
        realm = GetNormalizedRealmName() or ""
    end
    if realm == "" then
        realm = Ruleset()
    end
    return realm .. "-" .. faction
end

local function ItemString(link)
    if type(link) ~= "string" then
        return nil
    end
    return link:match("item:[%d:%-]+")
end

local function EquipLoc(itemID)
    local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not info or not itemID then
        return nil
    end
    local ok, _, _, _, equipLoc = pcall(info, itemID)
    if not ok then
        return nil
    end
    return equipLoc
end

local function GroupOf(equipLoc)
    if equipLoc == "INVTYPE_ROBE" then
        return "INVTYPE_CHEST"
    end
    if equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" then
        return "mainhand"
    end
    if equipLoc == "INVTYPE_WEAPONOFFHAND" or equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE" then
        return "offhand"
    end
    if equipLoc == "INVTYPE_2HWEAPON" then
        return "twohand"
    end
    if equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT" or equipLoc == "INVTYPE_THROWN" or equipLoc == "INVTYPE_RELIC" then
        return "ranged"
    end
    return equipLoc
end

local function IsMine(owner, ownerFull)
    local me = UnitName and UnitName("player")
    if type(me) ~= "string" or me == "" then
        return false
    end
    local function matches(name)
        if type(name) ~= "string" or name == "" then
            return false
        end
        if name == me then
            return true
        end
        local short = name:match("^([^%-]+)")
        return short == me
    end
    return matches(owner) or matches(ownerFull)
end

local function NumReplicate()
    if not C_AuctionHouse or not C_AuctionHouse.GetNumReplicateItems then
        return 0
    end
    local ok, n = pcall(C_AuctionHouse.GetNumReplicateItems)
    if not ok or type(n) ~= "number" then
        return 0
    end
    return n
end

function scanner:CooldownLeft()
    local last = ns.db and ns.db.ahLastScan or 0
    return math.max(0, COOLDOWN - (time() - last))
end

function scanner:HasData()
    return NumReplicate() > 0
end

function scanner:Busy()
    return self.state == "waiting" or self.state == "reading" or self.state == "scoring"
end

local function Compact(list)
    local out = {}
    for i = 1, #list do
        local row = list[i]
        if row.link and row.price then
            out[#out + 1] = row.link .. "#" .. math.floor(row.price)
        end
    end
    return out
end

local function Expand(items)
    local out = {}
    for i = 1, #items do
        local entry = items[i]
        if type(entry) == "string" then
            local link, price = entry:match("^(item:[%d:%-]+)#(%d+)$")
            price = tonumber(price)
            if link and price then
                out[#out + 1] = { link = link, price = price }
            end
        elseif type(entry) == "table" and type(entry.link) == "string" and type(entry.price) == "number" then
            out[#out + 1] = { link = entry.link, price = entry.price }
        end
    end
    return out
end

local function SavedBucket()
    ns.db.scans = ns.db.scans or {}
    return ns.db.scans
end

local function ReadSaved()
    local saved = SavedBucket()[AuctionKey()]
    if type(saved) ~= "table" then
        return nil
    end
    return saved
end

local function StoreScan(list, meta)
    SavedBucket()[AuctionKey()] = {
        time = meta.time or time(),
        total = meta.total or #list,
        source = meta.source,
        items = Compact(list),
    }
    savedWhen = meta.time or time()
    scanKind = meta.source
    loadedSaved = true
end

local function LoadSaved()
    if loadedSaved then
        return
    end
    loadedSaved = true
    local saved = ReadSaved()
    if not saved or type(saved.items) ~= "table" or #saved.items == 0 then
        return
    end
    if #candidates > 0 then
        return
    end
    candidates = Expand(saved.items)
    savedWhen = saved.time
    scanKind = saved.source
    scoreDirty = true
end

local function IdleStatus()
    local left = scanner:CooldownLeft()
    local clock = ""
    if left > 0 then
        clock = " New scan in " .. FormatLeft(left) .. "."
    end
    if #candidates == 0 then
        return "Open the auction house and press Scan." .. clock
    end
    if scanKind == "auctionator" and savedWhen then
        if left > 0 then
            return "Auctionator prices from " .. AgeText(savedWhen) .. ". Named items you have not opened can be missing. Full read in " .. FormatLeft(left) .. "."
        end
        return "Auctionator prices from " .. AgeText(savedWhen) .. ". Press Scan to read every listing."
    end
    if savedWhen then
        return "Saved scan from " .. AgeText(savedWhen) .. "." .. clock
    end
    return "Scan ready." .. clock
end

local QUICK_MIN_SAVED = 50
local QUICK_MIN_SHARE = 0.25

local function SummaryScan()
    local ref = Auctionator and Auctionator.State and Auctionator.State.IncrementalScanFrameRef
    if ref and ref.InitiateScan and not ref.doingFullScan then
        return ref
    end
    return nil
end

local function StartReplicate()
    if not C_AuctionHouse or not C_AuctionHouse.ReplicateItems then
        return nil, "This client has no auction house scan."
    end
    local ok, err = pcall(C_AuctionHouse.ReplicateItems)
    if not ok then
        return nil, err
    end
    return "Forever Upgrade"
end

-- Auctionator's summary scan hands over one row per item variant: itemKey plus
-- the lowest price. The game link is used when the client already has it.
-- Otherwise a random suffix is resolved from the wago suffix table. A suffix
-- that table does not know is left out.
local function LinkFromAuctionKey(itemKey)
    local id = type(itemKey) == "table" and itemKey.itemID
    if not id or id <= 0 or (itemKey.battlePetSpeciesID or 0) ~= 0 then
        return nil
    end
    local equipLoc = EquipLoc(id)
    if not equipLoc or not GEAR_LOC[equipLoc] then
        return nil
    end
    if C_TooltipInfo and C_TooltipInfo.GetItemKey then
        local ok, info = pcall(C_TooltipInfo.GetItemKey, id, itemKey.itemLevel or 0, itemKey.itemSuffix or 0)
        if ok and type(info) == "table" and type(info.hyperlink) == "string" then
            local link = ItemString(info.hyperlink)
            if link then
                return link
            end
        end
    end
    local suffix = itemKey.itemSuffix or 0
    if suffix == 0 then
        return "item:" .. id
    end
    if ns.SuffixLink then
        return ns.SuffixLink(id, suffix)
    end
    return nil
end

function scanner:Abort(reason)
    if self.state == "scoring" then
        scoreDirty = true
    end
    self.token = (self.token or 0) + 1
    scoreToken = scoreToken + 1
    self.viaSummary = nil
    ns.scanFast = false
    ns.scanQuiet = false
    ns.scoringAuction = false
    if ns.FlushDeferredItemLoads then
        ns.FlushDeferredItemLoads()
    end
    self.ignoreUntil = GetTime() + 5
    self.state = "idle"
    if RefreshList then RefreshList() end
    SetStatus(reason or "Scan cancelled.")
    if UpdateScanButton then
        UpdateScanButton()
    end
end

function scanner:Pause()
    ns.scanFast = false
    ns.scanQuiet = false
    local release = ns.scoringAuction
    ns.scoringAuction = false
    if self.state ~= "waiting" and self.state ~= "reading" and self.state ~= "scoring" then
        if release and ns.FlushDeferredItemLoads then
            ns.FlushDeferredItemLoads()
        end
        return
    end
    self.token = (self.token or 0) + 1
    scoreToken = scoreToken + 1
    self.viaSummary = nil
    self.state = "idle"
    scoreDirty = true
    if ns.FlushDeferredItemLoads then
        ns.FlushDeferredItemLoads()
    end
    if UpdateScanButton then
        UpdateScanButton()
    end
end

function scanner:ReadRows()
    self.state = "reading"
    local total = NumReplicate()
    local token = self.token
    local cand = {}
    local waiting = 0
    local done = false
    local read = 0
    local pendingLoads = {}
    self.read = 0
    self.total = total

    local function add(link, price)
        local item = ItemString(link)
        if not item or not price or price <= 0 then
            return
        end
        local key = (ns.ItemIdentity and ns.ItemIdentity(item)) or item
        local cur = cand[key]
        if not cur or price < cur.price then
            cand[key] = { link = item, price = price }
        end
    end

    local function finish()
        if done or self.token ~= token then
            return
        end
        done = true
        local list = {}
        for _, row in pairs(cand) do
            list[#list + 1] = row
        end
        self.state = "done"
        self.lastReadCount = total
        self.lastFinish = GetTime()
        if #list == 0 then
            local saved = ReadSaved()
            local kept = #candidates > 0 or (saved and type(saved.items) == "table" and #saved.items > 0)
            if kept then
                self.state = "idle"
                SetStatus("That scan had no gear. The saved scan is unchanged.")
                if UpdateScanButton then
                    UpdateScanButton()
                end
                return
            end
        end
        candidates = list
        StoreScan(list, { time = time(), total = total })
        SetStatus("Scoring " .. #list .. " items with your weights...")
        if UpdateScanButton then
            UpdateScanButton()
        end
        StartScore(true)
    end

    local function queueLoad(index, price, itemID)
        waiting = waiting + 1
        local rows = pendingLoads[itemID]
        if not rows then
            rows = {}
            pendingLoads[itemID] = rows
            if C_Item and C_Item.RequestLoadItemDataByID then
                pcall(C_Item.RequestLoadItemDataByID, itemID)
            elseif ns.RequestItem then
                ns.RequestItem(itemID)
            end
        end
        rows[#rows + 1] = { index = index, price = price }
    end

    function self:ResolveLoads(itemID)
        if self.token ~= token or done then
            return
        end
        local rows = pendingLoads[itemID]
        if not rows then
            return
        end
        pendingLoads[itemID] = nil
        for i = 1, #rows do
            local row = rows[i]
            local link
            if C_AuctionHouse.GetReplicateItemLink then
                local ok, value = pcall(C_AuctionHouse.GetReplicateItemLink, row.index)
                if ok then
                    link = value
                end
            end
            if link then
                add(link, row.price)
            end
            waiting = waiting - 1
        end
        if waiting <= 0 and read >= total then
            finish()
        end
    end

    local function batch(start)
        if self.token ~= token or done then
            return
        end
        local stop = math.min(start + READ_BATCH, total) - 1
        for i = start, stop do
            local packed = { pcall(C_AuctionHouse.GetReplicateItemInfo, i) }
            if packed[1] then
                local count = packed[4]
                local buyout = packed[11]
                local owner = packed[15]
                local ownerFull = packed[16]
                local itemID = packed[18]
                local hasAll = packed[19]
                if itemID and buyout and buyout > 0 and (count or 1) <= 1 and not IsMine(owner, ownerFull) then
                    local equipLoc = EquipLoc(itemID)
                    if equipLoc and GEAR_LOC[equipLoc] then
                        local link
                        if hasAll and C_AuctionHouse.GetReplicateItemLink then
                            local ok, value = pcall(C_AuctionHouse.GetReplicateItemLink, i)
                            if ok then
                                link = value
                            end
                        end
                        if link then
                            add(link, buyout)
                        else
                            queueLoad(i, buyout, itemID)
                        end
                    end
                end
            end
        end
        read = stop + 1
        self.read = read
        SetStatus(string.format("Reading auctions... %d / %d", math.min(read, total), total), read, total)
        if read < total then
            C_Timer.After(0.02, function()
                batch(read)
            end)
        elseif waiting <= 0 then
            finish()
        else
            C_Timer.After(LOAD_TIMEOUT, finish)
        end
    end

    if total == 0 then
        finish()
        return
    end
    batch(0)
end

function scanner:ReadExisting(message)
    self.token = (self.token or 0) + 1
    SetStatus(message or "Reading the last scan...")
    self:ReadRows()
end

function scanner:ReadQuickScan(rows)
    if type(rows) ~= "table" or #rows == 0 then
        return
    end
    if not auctionFrame or not auctionFrame:IsShown() then
        return
    end
    if self.state == "reading" or self.state == "scoring" then
        return
    end
    local gear = {}
    for i = 1, #rows do
        local row = rows[i]
        local key = row and row.itemKey
        local id = type(key) == "table" and key.itemID
        local equipLoc = id and EquipLoc(id)
        if equipLoc and GEAR_LOC[equipLoc] and type(row.minPrice) == "number" and row.minPrice > 0 and (row.totalQuantity or 1) > 0 then
            gear[#gear + 1] = row
        end
    end
    local saved = ReadSaved()
    local have = saved and type(saved.items) == "table" and #saved.items or 0
    if (#gear == 0 and have > 0) or (have >= QUICK_MIN_SAVED and #gear < have * QUICK_MIN_SHARE) then
        self.viaSummary = nil
        self.state = "idle"
        SetStatus("Auctionator's scan had " .. #gear .. " gear items. The saved scan has " .. have .. ", so it was kept.")
        if UpdateScanButton then
            UpdateScanButton()
        end
        return
    end

    self.token = (self.token or 0) + 1
    local token = self.token
    self.viaSummary = nil
    self.state = "reading"
    SetStatus("Reading Auctionator's scan...")
    if UpdateScanButton then
        UpdateScanButton()
    end
    local cand = {}
    local unknown = 0
    local index = 1

    local function finish()
        if self.token ~= token then
            return
        end
        local list = {}
        for _, row in pairs(cand) do
            list[#list + 1] = row
        end
        self.state = "done"
        self.lastFinish = GetTime()
        if #list == 0 and #candidates > 0 then
            self.state = "idle"
            SetStatus("Auctionator's scan had no gear this addon could read. The saved scan is unchanged.")
            if UpdateScanButton then
                UpdateScanButton()
            end
            return
        end
        candidates = list
        scanKind = "auctionator"
        StoreScan(list, { time = time(), total = #rows, source = "auctionator" })
        local note = ""
        if unknown > 0 then
            note = " " .. unknown .. " suffix items had no link and were left out."
        end
        SetStatus("Scoring " .. #list .. " items from Auctionator." .. note)
        StartScore(true)
    end

    local function step()
        if self.token ~= token then
            return
        end
        local started = (debugprofilestop and debugprofilestop()) or 0
        local n = 0
        while index <= #gear and n < 40 do
            local row = gear[index]
            index = index + 1
            n = n + 1
            local link = LinkFromAuctionKey(row.itemKey)
            if link then
                local price = math.floor(row.minPrice + 0.5)
                local ident = (ns.ItemIdentity and ns.ItemIdentity(link)) or link
                local cur = cand[ident]
                if not cur or price < cur.price then
                    cand[ident] = { link = link, price = price }
                end
            elseif (row.itemKey.itemSuffix or 0) ~= 0 then
                unknown = unknown + 1
            end
            if debugprofilestop and (debugprofilestop() - started) > 6 then
                break
            end
        end
        SetStatus(string.format("Reading Auctionator... %d / %d", math.min(index - 1, #gear), #gear), index - 1, #gear)
        if index <= #gear then
            C_Timer.After(0.05, step)
            return
        end
        finish()
    end

    if #gear == 0 then
        finish()
        return
    end
    step()
end

function scanner:Start(force)
    if not ns.db then
        ns.Print("Still loading. Enter the world, then try again.")
        return
    end
    if self:Busy() then
        ns.Print("A scan is already running.")
        return
    end
    if not ahOpen then
        SetStatus("Open the auction house first.")
        ns.Print("Open the auction house first.")
        return
    end
    -- A full read includes named items. Auctionator's price list does not,
    -- until each listing has been opened. Use that list only while the full
    -- read is on its 15 minute limit.
    local left = self:CooldownLeft()
    if not force and left > 0 then
        local ref = SummaryScan()
        if ref then
            self.token = (self.token or 0) + 1
            self.state = "waiting"
            self.viaSummary = true
            local ok = pcall(function()
                ref:InitiateScan()
            end)
            if ok then
                if RefreshList then RefreshList() end
                SetStatus("Refreshing Auctionator's prices. Named items you have not opened can be missing. Full read in " .. FormatLeft(left) .. ".")
                if UpdateScanButton then
                    UpdateScanButton()
                end
                local token = self.token
                C_Timer.After(90, function()
                    if self.token ~= token or self.state ~= "waiting" then
                        return
                    end
                    self.state = "idle"
                    self.viaSummary = nil
                    if RefreshList then RefreshList() end
                    SetStatus("Auctionator didn't finish. Shift-click Scan to read every listing.")
                    if UpdateScanButton then
                        UpdateScanButton()
                    end
                end)
                return
            end
            self.state = "idle"
            self.viaSummary = nil
        end
    end
    if left > 0 and not force then
        if self:HasData() then
            self:ReadExisting("Using the last scan. A new scan is ready in " .. FormatLeft(left) .. ".")
            return
        end
        local text = "A full scan is ready again in " .. FormatLeft(left) .. ". Shift-click Scan to try anyway."
        SetStatus(text)
        ns.Print(text)
        return
    end

    self.token = (self.token or 0) + 1
    self.viaSummary = nil
    self.state = "waiting"
    local previous = ns.db.ahLastScan
    ns.db.ahLastScan = time()
    local source, err = StartReplicate()
    if not source then
        self.state = "idle"
        ns.db.ahLastScan = previous
        SetStatus("Couldn't start a scan: " .. tostring(err))
        if UpdateScanButton then
            UpdateScanButton()
        end
        return
    end
    if RefreshList then RefreshList() end
    SetStatus("Scanning with " .. source .. ". Waiting for the server...")
    if UpdateScanButton then
        UpdateScanButton()
    end
    local token = self.token
    C_Timer.After(RESPONSE_TIMEOUT, function()
        if self.token ~= token or self.state ~= "waiting" then
            return
        end
        self.state = "idle"
        if self:HasData() then
            self:ReadExisting("The server refused a new scan. Using the last one...")
        else
            if RefreshList then RefreshList() end
            SetStatus("No answer. The scan is probably still on cooldown.")
            if UpdateScanButton then
                UpdateScanButton()
            end
        end
    end)
end

local function PercentText(row)
    local old = row.equipped
    if type(old) ~= "number" or old <= 0 then
        return "new"
    end
    local pct = (row.delta or 0) / old * 100
    if pct > 999 then
        return ">999%"
    end
    return string.format("+%.0f%%", pct)
end

local function RowFrom(entry, result)
    if result.verdict ~= "upgrade" or result.levelLocked then
        return nil
    end
    if type(result.delta) ~= "number" or result.delta <= 0 then
        return nil
    end
    local group = GroupOf(result.equipLoc)
    if not SLOT_KEY[group] then
        return nil
    end
    local name = result.name
    if type(name) ~= "string" or name == "" or name == "that item" then
        local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if info then
            local ok, itemName = pcall(info, entry.link)
            if ok and type(itemName) == "string" and itemName ~= "" and itemName ~= "that item" then
                name = itemName
            end
        end
    end
    if type(name) ~= "string" or name == "" or name == "that item" then
        return nil
    end
    local meta = ns.ItemMeta and ns.ItemMeta(entry.link) or {}
    local armorTypes = Enum and Enum.ItemArmorSubclass or {}
    local armorType
    if meta.subclassID == (armorTypes.Cloth or 1) then armorType = "cloth"
    elseif meta.subclassID == (armorTypes.Leather or 2) then armorType = "leather"
    elseif meta.subclassID == (armorTypes.Mail or 3) then armorType = "mail"
    elseif meta.subclassID == (armorTypes.Plate or 4) then armorType = "plate" end
    local weaponType = ns.WeaponType and ns.WeaponType(meta)
    if result.equipLoc == "INVTYPE_SHIELD" then weaponType = "shield"
    elseif result.equipLoc == "INVTYPE_HOLDABLE" then weaponType = "held"
    elseif result.equipLoc == "INVTYPE_RELIC" then weaponType = "relic" end
    local quality
    local qualityAPI = C_Item and C_Item.GetItemQualityByID
    if qualityAPI then
        local ok, value = pcall(qualityAPI, entry.link)
        if ok and type(value) == "number" then quality = value end
    end
    if quality == nil then
        local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if info then
            local ok, _, _, value = pcall(info, entry.link)
            if ok and type(value) == "number" then quality = value end
        end
    end
    return {
        link = entry.link,
        price = entry.price,
        delta = result.delta,
        score = result.score,
        equipped = result.equippedScore,
        name = name,
        group = group,
        slotText = result.slotText,
        equipLoc = result.equipLoc,
        armorType = armorType,
        weaponType = weaponType,
        quality = quality,
    }
end

local function Better(a, b)
    if ValueMode() then
        local ap = a.delta / math.max(a.price, 1)
        local bp = b.delta / math.max(b.price, 1)
        if ap ~= bp then
            return ap > bp
        end
    end
    if a.delta ~= b.delta then
        return a.delta > b.delta
    end
    return a.price < b.price
end

local function PickTotal(by, budget)
    for _, group in pairs(by) do
        group.pick = nil
    end
    if budget <= 0 then
        for _, group in pairs(by) do
            group.pick = group.items[1]
        end
        return
    end
    local pool = {}
    for _, group in pairs(by) do
        for i = 1, #group.items do
            pool[#pool + 1] = group.items[i]
        end
    end
    table.sort(pool, Better)
    local left = budget
    local taken = {}
    for i = 1, #pool do
        local row = pool[i]
        if not taken[row.group] and (row.price or 0) <= left then
            taken[row.group] = true
            by[row.group].pick = row
            left = left - (row.price or 0)
        end
    end
end

local function Bucket()
    local budget = Budget()
    local total = TotalMode()
    local by = {}
    local affordable = 0
    local slotsHit = 0
    local filters = ActiveFilters()
    for i = 1, #scored do
        local row = scored[i]
        if MatchesFilters(row, filters) then
            local group = by[row.group]
            if not group then
                group = { items = {} }
                by[row.group] = group
            end
            if total or budget <= 0 or row.price <= budget then
                group.items[#group.items + 1] = row
            elseif not group.over or row.price < group.over.price then
                group.over = row
            end
        end
    end
    for _, group in pairs(by) do
        table.sort(group.items, Better)
        if #group.items > 0 then
            slotsHit = slotsHit + 1
            affordable = affordable + #group.items
        end
    end
    if total then
        PickTotal(by, budget)
    end
    return by, affordable, slotsHit
end

local function SheetItem(group)
    if not group then
        return nil, false
    end
    if TotalMode() and Budget() > 0 then
        if group.pick then
            return group.pick, false
        end
        return group.items and group.items[1], group.items and group.items[1] ~= nil
    end
    local best = group.items and group.items[1]
    if best then
        return best, false
    end
    return group.over, group.over ~= nil
end

local function ItemTexture(link)
    local id = ns.LinkID(link)
    if C_Item and C_Item.GetItemIconByID and id then
        local ok, texture = pcall(C_Item.GetItemIconByID, id)
        if ok and texture then
            return texture
        end
    end
    if GetItemIcon then
        local ok, texture = pcall(GetItemIcon, link)
        if ok and texture then
            return texture
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function QualityColor(link)
    local quality
    if C_Item and C_Item.GetItemQualityByID then
        local ok, value = pcall(C_Item.GetItemQualityByID, link)
        if ok then
            quality = value
        end
    end
    if type(quality) ~= "number" and GetItemInfo then
        local ok, _, _, value = pcall(GetItemInfo, link)
        if ok then
            quality = value
        end
    end
    local colors = ITEM_QUALITY_COLORS
    local color = colors and type(quality) == "number" and colors[quality]
    if color then
        return color.r, color.g, color.b
    end
    return 1, 1, 1
end

local function TryOpenSearch()
    local pending = pendingSearch
    if not pending or not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then
        return
    end
    if GetTime() > pending.untilT then
        pendingSearch = nil
        return
    end
    if not C_AuctionHouse or not C_AuctionHouse.GetBrowseResults then
        return
    end
    local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
    if not ok or type(results) ~= "table" then
        return
    end
    local same = {}
    for i = 1, #results do
        local row = results[i]
        local key = row and row.itemKey
        if key and key.itemID == pending.id then
            same[#same + 1] = row
        end
    end
    local hit
    if #same == 1 then
        hit = same[1]
    else
        for i = 1, #same do
            local row = same[i]
            local infoName
            if C_AuctionHouse.GetItemKeyInfo then
                local named, value = pcall(C_AuctionHouse.GetItemKeyInfo, row.itemKey)
                if named and type(value) == "string" then
                    infoName = value
                end
            end
            if infoName == pending.name then
                hit = row
                break
            end
        end
    end
    if hit and AuctionHouseFrame.SelectBrowseResult then
        pendingSearch = nil
        pcall(AuctionHouseFrame.SelectBrowseResult, AuctionHouseFrame, hit)
    end
end

local function SearchAuction(link, name)
    if not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then
        ns.Print("Open the auction house, then click the item to search the Buy tab.")
        return
    end
    if type(name) ~= "string" or name == "" then
        return
    end
    name = name:gsub('"', "")
    pendingSearch = {
        id = ns.LinkID(link),
        name = name,
        untilT = GetTime() + 10,
    }
    local opened = pcall(function()
        if AuctionHouseFrameDisplayMode and AuctionHouseFrame.SetDisplayMode then
            AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
        end
        local bar = AuctionHouseFrame.SearchBar
        if bar and bar.SearchBox and bar.StartSearch then
            bar.SearchBox:SetText('"' .. name .. '"')
            bar:StartSearch()
        end
    end)
    if not opened then
        pendingSearch = nil
        ns.Print("Couldn't search the Buy tab. Look up " .. name .. " there.")
    end
end

local function InsertChatLink(link)
    if type(link) ~= "string" or not IsModifiedClick or not IsModifiedClick("CHATLINK") then
        return false
    end
    if not ChatEdit_InsertLink then
        return false
    end
    return ChatEdit_InsertLink(link) and true or false
end

local function ShowRowTip(owner, item, extra)
    if not item or not item.link then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local shown = pcall(GameTooltip.SetHyperlink, GameTooltip, item.link)
    if not shown then
        return
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Price in this list", MoneyText(item.price), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Score gain vs. equipped", "+" .. ns.FormatScore(item.delta or 0) .. " (" .. PercentText(item) .. ")", 0.8, 0.8, 0.8, 0.2, 1, 0.3)
    if owner.overBudget then
        GameTooltip:AddLine(TotalMode() and "This item is outside your shared budget picks." or "This item exceeds your maximum price.", 1, 0.82, 0, true)
    end
    if extra then
        GameTooltip:AddLine(extra, 0.75, 0.75, 0.75, true)
    end
    GameTooltip:Show()
end

local function DetailLine(item, over)
    local gain = "|cff33ee55+" .. ns.FormatScore(item.delta or 0) .. "|r"
    local pct = "|cffb5b5b5" .. PercentText(item) .. "|r"
    if over then
        return "|cffffd100" .. ((TotalMode() and Budget() > 0) and "Outside budget" or "Over max price") .. "|r"
    end
    return gain .. "  " .. pct
end

local function LayoutSlots()
    local sheet = auctionFrame and auctionFrame.sheet
    if not sheet or sheet.layingOut or #slotCells < #SLOTS then
        return
    end
    local width = sheet:GetWidth() or 0
    if width < 80 then
        return
    end
    local scroll, child = auctionFrame.slotScroll, auctionFrame.slotChild
    if not scroll or not child then return end
    sheet.layingOut = true
    local available = math.max(1, sheet:GetHeight() - 16)
    local cellHeight = math.min(CELL_H, math.max(36, (available - 8) / 8))
    local contentHeight = cellHeight * 8 + 8
    local overflow = contentHeight > available + 0.5
    scroll:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", overflow and -28 or -8, 8)
    local bar = scroll.ScrollBar or _G[scroll:GetName() .. "ScrollBar"]
    if bar then bar:SetShown(overflow) end
    local contentWidth = math.max(1, width - (overflow and 36 or 16))
    child:SetSize(contentWidth, contentHeight)
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), math.max(0, contentHeight - available)))
    local colW = (contentWidth - 12) / 2
    for i = 1, #SLOTS do
        local cell = slotCells[i]
        if not cell then
            sheet.layingOut = nil
            return
        end
        local x, y, cellW
        if i <= 6 then
            x, y, cellW = 0, -(i - 1) * cellHeight, colW
        elseif i <= 12 then
            x, y, cellW = 12 + colW, -(i - 7) * cellHeight, colW
        else
            x = ((i - 13) % 2) * (colW + 12)
            y = -8 - (6 + math.floor((i - 13) / 2)) * cellHeight
            cellW = colW
        end
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", child, "TOPLEFT", x, y)
        cell:SetSize(math.max(48, cellW), cellHeight - 4)
        local iconSize = math.min(34, cellHeight - 8)
        cell.border:SetSize(iconSize, iconSize)
        cell.icon:SetSize(iconSize - 2, iconSize - 2)
    end
    sheet.layingOut = nil
end

local function PaintCell(cell, slot, group, filterCount)
    local item, over = SheetItem(group)
    cell.item = item
    cell.overBudget = over
    cell.sel:SetShown(slot.key == selectedSlot)
    cell.marker:SetShown(slot.key == selectedSlot)
    cell.price:SetText(item and MoneyText(item.price) or "")
    if not item then
        cell.icon:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        cell.icon:SetDesaturated(true)
        cell.icon:SetAlpha(0.55)
        cell.border:SetColorTexture(0.28, 0.28, 0.28, 1)
        cell.name:SetText(slot.label)
        cell.name:SetTextColor(0.62, 0.62, 0.62)
        if scanner:Busy() then
            cell.sub:SetText("|cff9a9a9aChecking gear...|r")
        elseif #candidates == 0 then
            cell.sub:SetText("|cff9a9a9aNo scan yet|r")
        elseif filterCount > 0 then
            cell.sub:SetText("|cff9a9a9aNo matching upgrade|r")
        else
            cell.sub:SetText("|cff9a9a9aNo upgrade found|r")
        end
        return
    end
    cell.icon:SetTexture(ItemTexture(item.link))
    cell.icon:SetDesaturated(over and true or false)
    cell.icon:SetAlpha(over and 0.8 or 1)
    cell.border:SetColorTexture(QualityColor(item.link))
    cell.name:SetText(item.name)
    cell.name:SetTextColor(QualityColor(item.link))
    cell.sub:SetText(DetailLine(item, over))
end

local function PaintOptions(buckets, filterCount)
    local frame = auctionFrame
    if not frame then
        return
    end
    local slot = SLOTS[1]
    for i = 1, #SLOTS do
        if SLOTS[i].key == selectedSlot then
            slot = SLOTS[i]
            break
        end
    end
    local group = buckets[slot.key] or { items = {} }
    local list = group.items or {}
    local overOnly = false
    if #list == 0 and group.over then
        list = { group.over }
        overOnly = true
    end
    local shown = math.min(#list, OPTION_MAX)
    if frame.empty then
        frame.empty:SetShown(shown == 0)
        if scanner:Busy() then
            frame.empty:SetText("Finding your upgrades...\n\nResults appear here as gear is scored.")
        elseif #candidates == 0 then
            frame.empty:SetText("Find your next upgrade\n\nVisit an auctioneer, set a budget, and press Scan to get started.")
        elseif filterCount > 0 then
            frame.empty:SetText("No matching upgrades for " .. slot.label:lower() .. ".\n\nChange or reset your filters, or select another slot.")
        else
            frame.empty:SetText("No upgrades for " .. slot.label:lower() .. ".\n\nTry another slot or adjust your budget and scoring settings.")
        end
    end
    if frame.optTitle then
        if #candidates == 0 and not scanner:Busy() then
            frame.optTitle:SetText("|cff9a9a9aScan, then click a slot|r")
        elseif #list == 0 then
            frame.optTitle:SetText(slot.label .. (scanner:Busy() and "   |cff9a9a9achecking...|r" or "   |cff9a9a9ano upgrades|r"))
        elseif TotalMode() and Budget() > 0 and not group.pick then
            frame.optTitle:SetText(slot.label .. "   |cffffd100doesn't fit the total|r")
        elseif overOnly then
            frame.optTitle:SetText(slot.label .. "   |cffffd100cheapest is over the max price|r")
        elseif #list > OPTION_MAX then
            frame.optTitle:SetText(slot.label .. "   |cff9a9a9a" .. #list .. ", showing " .. OPTION_MAX .. "|r")
        else
            frame.optTitle:SetText(slot.label .. "   |cff9a9a9a" .. #list .. (#list == 1 and " upgrade|r" or " upgrades|r"))
        end
    end
    if frame.optChild then
        frame.optChild:SetHeight(math.max(1, shown * OPTION_H))
        local scroll = frame.optScroll
        scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), math.max(0, shown * OPTION_H - scroll:GetHeight())))
    end
    for i = 1, #optionRows do
        local row = optionRows[i]
        local item = i <= shown and list[i] or nil
        row.item = item
        if item then
            row.icon:SetTexture(ItemTexture(item.link))
            row.border:SetColorTexture(QualityColor(item.link))
            row.name:SetText(item.name)
            row.name:SetTextColor(QualityColor(item.link))
            row.price:SetText(MoneyText(item.price))
            local inTotal = TotalMode() and Budget() > 0 and item == group.pick
            local tag = ""
            if not overOnly and inTotal then
                tag = "|cffffd100In total|r   "
            elseif not overOnly and i == 1 and not (TotalMode() and Budget() > 0) then
                tag = "|cffffd100Best|r   "
            end
            local over = overOnly or (TotalMode() and Budget() > 0 and item.price > Budget())
            row.overBudget = over
            row.sub:SetText(tag .. DetailLine(item, over))
            row.sel:SetShown((inTotal or (not overOnly and i == 1 and not (TotalMode() and Budget() > 0))) and true or false)
            row:Show()
        else
            row:Hide()
        end
    end
end

local function FooterText(buckets, filterCount)
    local info = ns.GetSpecInfo and ns.GetSpecInfo()
    local who = (info and info.label) and (info.label .. ". ") or ""
    local count, total = 0, 0
    for i = 1, #SLOTS do
        local item, over = SheetItem(buckets[SLOTS[i].key])
        if item and not over then
            count = count + 1
            total = total + (item.price or 0)
        end
    end
    if #candidates == 0 then
        if scanner:Busy() then return who .. "Reading auction prices..." end
        return who .. "Press Scan. Each slot shows its best upgrade."
    end
    if scanner:Busy() then who = who .. "Results so far: " end
    if count == 0 then
        if filterCount > 0 and not scanner:Busy() then
            return who .. "No upgrades match your filters and budget. Try Reset filters."
        end
        return who .. (scanner:Busy() and "Still checking gear..." or ("No upgrades within " .. BudgetLabel() .. "."))
    end
    local word = count == 1 and "item" or "items"
    if TotalMode() and Budget() > 0 then
        return who .. count .. " " .. word .. " for " .. MoneyText(total) .. " within " .. BudgetLabel() .. "."
    end
    return who .. count .. " slot picks for " .. MoneyText(total) .. ". Weapon choices are alternatives."
end

RefreshList = function()
    if not auctionFrame or not auctionFrame.sheet then
        return
    end
    local buckets = Bucket()
    if auctionFrame.selectFilteredSlot then
        auctionFrame.selectFilteredSlot = nil
        if not SheetItem(buckets[selectedSlot]) then
            for _, slot in ipairs(SLOTS) do
                if SheetItem(buckets[slot.key]) then
                    selectedSlot = slot.key
                    break
                end
            end
        end
    end
    local _, filterCount = ActiveFilters()
    if auctionFrame.filterButtons then
        for i, definition in ipairs(FILTERS) do
            local value, label = FilterValue(definition)
            local button = auctionFrame.filterButtons[i]
            button:SetText(definition.label .. ": " .. (value == "all" and "Any" or label))
            ns.UI.Selected(button, value ~= "all")
        end
        auctionFrame.resetFilters:SetText(filterCount > 0 and ("Reset (" .. filterCount .. ")") or "Reset filters")
        auctionFrame.resetFilters:SetEnabled(filterCount > 0)
    end
    for i = 1, #SLOTS do
        local cell = slotCells[i]
        if cell then
            PaintCell(cell, SLOTS[i], buckets[SLOTS[i].key], filterCount)
        end
    end
    PaintOptions(buckets, filterCount)
    if auctionFrame.footer then
        auctionFrame.footer:SetText(FooterText(buckets, filterCount))
    end
    if auctionFrame.priceLabel then
        auctionFrame.priceLabel:SetText(TotalMode() and "Budget" or "Max price")
    end
    if auctionFrame.modeNote then
        local sort = ValueMode() and "Upgrade per gold" or "Largest upgrade"
        local spend = Budget() <= 0 and "No price limit" or (BudgetLabel() .. (TotalMode() and " shared across picks" or " per item"))
        auctionFrame.modeNote:SetText(sort .. "  |  " .. spend .. "  |  Score gain / % vs. equipped")
    end
    if scanner.state == "idle" or scanner.state == "done" then
        SetStatus(IdleStatus())
    end
    if UpdateScanButton then
        UpdateScanButton()
    end
end
StartScore = function(announce, fromStorm)
    if scanner.state == "waiting" or scanner.state == "reading" then
        scoreDirty = true
        return
    end
    if #candidates == 0 then
        scored = {}
        scoreDirty = false
        scanner.state = "idle"
        ns.scanFast = false
        ns.scanQuiet = false
        ns.scoringAuction = false
        RefreshList()
        return
    end
    scoreToken = scoreToken + 1
    local token = scoreToken
    local stamp = ns.evalStamp or 0
    local inventoryStamp = inventoryGen
    local partnerGen = ns.partnerGen or 0
    local bagSig = ns.bagSig
    local dataGen = ns.scanDataGen or 0
    local context = ns.NewScanContext()
    local pass = 1
    local index = 1
    local queue = candidates
    local built = {}
    local retries = {}
    local absorbed = false
    scanner.state = "scoring"
    ns.scoringAuction = true
    ns.scanFast = false
    ns.scanQuiet = false
    if UpdateScanButton then
        UpdateScanButton()
    end

    local function finish()
        if token ~= scoreToken then
            return
        end
        ns.scanFast = false
        ns.scanQuiet = false
        ns.scoringAuction = false
        local heldLoads = type(ns.deferredItemLoads) == "table" and next(ns.deferredItemLoads) ~= nil
        if ns.FlushDeferredItemLoads then
            ns.FlushDeferredItemLoads()
        end
        -- Bucket sorts each slot when painting; sorting the entire list here
        -- repeats that work and stalls the last scoring frame.
        scored = built
        -- Retries, a stamp storm, or item data that arrived during the score
        -- still need one clean pass the next time the list is shown.
        scoreDirty = #retries > 0 or absorbed or heldLoads
        scanner.state = "idle"
        RefreshList()
        if announce then
            local _, affordable, slotsHit = Bucket()
            local from = scanKind == "auctionator" and " from Auctionator" or ""
            local note = ""
            if scanKind == "auctionator" then
                local left = scanner:CooldownLeft()
                if left > 0 then
                    note = " Named items you have not opened can be missing until a full read in " .. FormatLeft(left) .. "."
                end
            end
            ns.Print("Auction scan: " .. #candidates .. " gear items" .. from .. ", " .. affordable .. " upgrades in " .. slotsHit .. " slots within " .. BudgetLabel() .. "." .. note)
        end
    end

    local lastPaint = 0
    local function paint()
        local now = GetTime()
        if now - lastPaint < 1 then
            return
        end
        lastPaint = now
        scored = built
        RefreshList()
    end

    local function consume(entry, keepPending)
        ns.scanFast = true
        ns.scanQuiet = true
        ns.scanContext = context
        local started = (debugprofilestop and debugprofilestop()) or 0
        local ok, result = pcall(ns.Evaluate, entry.link)
        ns.scanFast = false
        ns.scanQuiet = false
        ns.scanContext = nil
        ns.scoreSpec = nil
        ns.scoreWeapon = nil
        entry._ms = ((debugprofilestop and debugprofilestop()) or 0) - started
        if not ok then
            return
        end
        if not result or result.verdict == "pending" then
            if keepPending then
                retries[#retries + 1] = entry
            end
            return
        end
        local row = RowFrom(entry, result)
        if row then
            built[#built + 1] = row
        end
    end

    local function step()
        if token ~= scoreToken then
            return
        end
        if not auctionFrame or not auctionFrame:IsShown() then
            scanner:Pause()
            return
        end
        if (ns.evalStamp or 0) ~= stamp or inventoryGen ~= inventoryStamp
            or (ns.partnerGen or 0) ~= partnerGen or ns.bagSig ~= bagSig then
            -- One restart picks up a real bag, gear, or weight change.
            -- Item loads from the scan keep bumping those same stamps. Restarting
            -- on every bump sends the count back to zero until /reload.
            if fromStorm then
                stamp = ns.evalStamp or 0
                inventoryStamp = inventoryGen
                partnerGen = ns.partnerGen or 0
                bagSig = ns.bagSig
                absorbed = true
                dataGen = ns.scanDataGen or 0
                context = ns.NewScanContext()
            else
                scanner.state = "idle"
                StartScore(announce, true)
                return
            end
        end
        if (ns.scanDataGen or 0) ~= dataGen then
            dataGen = ns.scanDataGen or 0
            context = ns.NewScanContext()
        end
        local started = (debugprofilestop and debugprofilestop()) or 0
        local slow = false
        local n = 0
        while index <= #queue and n < SCORE_BATCH do
            local entry = queue[index]
            consume(entry, pass < 4)
            index = index + 1
            n = n + 1
            if entry._ms and entry._ms > 8 then
                slow = true
                break
            end
            if debugprofilestop and (debugprofilestop() - started) >= SCORE_SLICE_MS then
                break
            end
        end
        paint()
        local phase = pass > 1 and "Checking uncached gear" or "Scoring gear"
        SetStatus(string.format("%s... %d / %d", phase, math.min(index - 1, #queue), #queue), index - 1, #queue)
        if index <= #queue then
            -- Yield to the next frame, with a brief backoff after a slow
            -- client API call. Fixed delays penalize even cached items.
            C_Timer.After(slow and 0.05 or 0, step)
            return
        end
        if #retries > 0 and pass < 4 then
            queue = retries
            retries = {}
            index = 1
            pass = pass + 1
            context = ns.NewScanContext()
            C_Timer.After(0.6, step)
            return
        end
        finish()
    end

    RefreshList()
    SetStatus("Scoring " .. #candidates .. " items with your weights...", 0, #candidates)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, step)
    else
        while index <= #queue do
            consume(queue[index], false)
            index = index + 1
        end
        finish()
    end
end

function ns.SetAuctionBudget(copper)
    if not ns.char or not ns.IsFiniteNumber(copper) then
        return
    end
    copper = math.max(0, math.floor(copper))
    if copper == ns.char.ahBudget then
        return
    end
    ns.char.ahBudget = copper
    SyncMoneyFields()
    RefreshList()
end

function ns.AuctionWeightsChanged()
    scoreDirty = true
    if auctionFrame and auctionFrame:IsShown() and #candidates > 0 and scanner.state ~= "waiting" and scanner.state ~= "reading" then
        StartScore(false)
    end
end

local function SaveAuctionPosition(frame)
    if not ns.char then
        return
    end
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point and x and y then
        ns.char.ahWindow = { point = point, relPoint = relPoint, x = x, y = y }
    end
end

local function RestoreAuctionPosition(frame)
    local window = ns.char and ns.char.ahWindow
    frame:ClearAllPoints()
    if window and window.point and window.x and window.y then
        frame:SetPoint(window.point, UIParent, window.relPoint or window.point, window.x, window.y)
    else
        frame:SetPoint("CENTER")
    end
end

UpdateScanButton = function()
    local button = auctionFrame and auctionFrame.scanButton
    if not button then
        return
    end
    if scanner:Busy() then
        button:SetText("Cancel scan")
        return
    end
    if SummaryScan() then
        button:SetText("Scan")
        return
    end
    local left = scanner:CooldownLeft()
    if left > 0 then
        button:SetText("Scan " .. FormatLeft(left))
    else
        button:SetText("Scan")
    end
end

local ahHost, ahTabHolder, ahOwnTab
local ahTabReady = false
local ahOwnSelect
local ahDisplayHooked = false

local ESCAPE_FRAME = "ForeverUpgradeAuctionFrame"

local function EscapeStack(on)
    if type(UISpecialFrames) ~= "table" then
        return
    end
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == ESCAPE_FRAME then
            if not on then
                table.remove(UISpecialFrames, i)
            end
            return
        end
    end
    if on then
        table.insert(UISpecialFrames, ESCAPE_FRAME)
    end
end

local function LeaveAHTab()
    if not AuctionHouseFrame then
        return
    end
    local tabs = AuctionHouseFrame.Tabs
    local buy = type(tabs) == "table" and tabs[1]
    if buy and buy.Click then
        pcall(buy.Click, buy)
    elseif AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
        pcall(AuctionHouseFrame.SetDisplayMode, AuctionHouseFrame, AuctionHouseFrameDisplayMode.Buy)
    end
    if ahTabHolder and ahTabHolder:IsShown() then
        ahTabHolder:Hide()
    end
    if ahHost then
        ahHost:Hide()
    end
end

local function UndockAuction()
    local frame = auctionFrame
    if not frame or not frame.docked then
        return
    end
    frame.docked = nil
    frame:SetParent(UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetSize(920, 660)
    ns.UI.Fit(frame, 920, 660)
    EscapeStack(true)
    if frame.SetBackdrop and frame.dockBackdrop then
        ns.UI.Surface(frame)
    end
    if frame.titleDrag then
        frame.titleDrag:Show()
    end
    if frame.closeButton then
        frame.closeButton:Show()
    end
    RestoreAuctionPosition(frame)
    if PlaceScanButton then
        PlaceScanButton()
    end
    frame:Hide()
end

local function DockAuction(host)
    local frame = EnsureFrame()
    frame.docked = true
    frame:SetScale(1)
    frame:SetParent(host)
    frame:SetFrameStrata(host:GetFrameStrata() or "HIGH")
    frame:SetFrameLevel((host:GetFrameLevel() or 1) + 5)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", host, "TOPLEFT", 8, -4)
    frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -8, 8)
    EscapeStack(false)
    if frame.SetBackdrop then
        pcall(frame.SetBackdrop, frame, nil)
    end
    if frame.titleDrag then
        frame.titleDrag:Hide()
    end
    if frame.closeButton then
        frame.closeButton:Hide()
    end
    if PlaceScanButton then
        PlaceScanButton()
    end
    frame:Show()
end

local function SelectAHTab()
    if not ahTabReady or not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then
        return false
    end
    local lib = LibStub and LibStub("LibAHTab-1-0", true)
    if lib and lib.DoesIDExist and lib:DoesIDExist("ForeverUpgrade_upgrades") and lib.SetSelected then
        local ok = pcall(function()
            lib:SetSelected("ForeverUpgrade_upgrades")
        end)
        if ok then
            return true
        end
    end
    if ahOwnSelect then
        ahOwnSelect()
        return true
    end
    return false
end

local function AttachAHTab()
    if ahTabReady or not AuctionHouseFrame then
        return
    end
    EnsureFrame()
    ahHost = CreateFrame("Frame", "ForeverUpgradeAHHost", AuctionHouseFrame)
    ahHost:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 10)
    ahHost:EnableMouse(true)
    ahHost:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, 0)
    ahHost:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 27)
    -- The title bar stays clickable so the auction house can still be dragged.
    if ahHost.SetHitRectInsets then
        ahHost:SetHitRectInsets(0, 0, 22, 0)
    end
    local bg = ahHost:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 0, -22)
    bg:SetPoint("BOTTOMRIGHT", 0, 0)
    bg:SetColorTexture(0.06, 0.05, 0.04, 0.96)
    ahHost:Hide()
    for _, script in ipairs({ "OnMouseDown", "OnMouseUp" }) do
        ahHost:SetScript(script, function(_, button)
            local fn = AuctionHouseFrame.GetScript and AuctionHouseFrame:GetScript(script)
            if fn then
                pcall(fn, AuctionHouseFrame, button)
            end
        end)
    end

    ahTabHolder = CreateFrame("Frame", nil, AuctionHouseFrame)
    ahTabHolder:Hide()
    ahTabHolder:SetScript("OnShow", function()
        if auctionFrame and auctionFrame:IsShown() and not auctionFrame.docked then
            auctionFrame:Hide()
        end
        ahHost:Show()
        DockAuction(ahHost)
    end)
    ahTabHolder:SetScript("OnHide", function()
        C_Timer.After(0, function()
            if not ahTabHolder or ahTabHolder:IsShown() then
                return
            end
            if ahHost then
                ahHost:Hide()
            end
            UndockAuction()
        end)
    end)

    local lib = LibStub and LibStub("LibAHTab-1-0", true)
    if lib and lib.CreateTab then
        local ok = pcall(lib.CreateTab, lib, "ForeverUpgrade_upgrades", ahTabHolder, "Upgrades", "Forever Upgrade")
        if ok then
            ahTabReady = true
            return
        end
    end

    local blizz = type(AuctionHouseFrame.Tabs) == "table" and AuctionHouseFrame.Tabs or {}
    local root = CreateFrame("Frame", nil, AuctionHouseFrame)
    root:SetSize(10, 10)
    local last = blizz[#blizz]
    if last then
        root:SetPoint("TOPLEFT", last, "TOPRIGHT")
    else
        root:SetPoint("TOPLEFT", AuctionHouseFrame, "BOTTOMLEFT", 300, 2)
    end
    local tab = CreateFrame("Button", "ForeverUpgradeAHTab", root, "AuctionHouseFrameDisplayModeTabTemplate")
    tab:SetText("Upgrades")
    if PanelTemplates_TabResize then
        PanelTemplates_TabResize(tab, 20, nil, 70)
    end
    if PanelTemplates_DeselectTab then
        PanelTemplates_DeselectTab(tab)
    end
    tab:SetPoint("TOPLEFT", root, "TOPLEFT", 3, 0)
    ahOwnTab = tab
    ahOwnSelect = function()
        pcall(AuctionHouseFrame.SetDisplayMode, AuctionHouseFrame, {})
        AuctionHouseFrame.displayMode = nil
        for _, other in ipairs(blizz) do
            if PanelTemplates_DeselectTab then
                PanelTemplates_DeselectTab(other)
            end
        end
        if PanelTemplates_SelectTab then
            PanelTemplates_SelectTab(tab)
        end
        if AuctionHouseFrame.SetTitle then
            AuctionHouseFrame:SetTitle("Forever Upgrade")
        end
        ahTabHolder:Show()
    end
    tab:SetScript("OnClick", ahOwnSelect)
    if hooksecurefunc and not ahDisplayHooked then
        ahDisplayHooked = true
        hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function(_, mode)
            if type(mode) == "table" and #mode > 0 then
                if ahTabHolder then
                    ahTabHolder:Hide()
                end
                if ahOwnTab and PanelTemplates_DeselectTab then
                    PanelTemplates_DeselectTab(ahOwnTab)
                end
            end
        end)
    end
    ahTabReady = true
end

local function EnsureAHButton()
    AttachAHTab()
    if ahTabReady then
        if ahButton then
            ahButton:Hide()
        end
        return
    end
    if ahButton or not AuctionHouseFrame then
        return
    end
    local button = CreateFrame("Button", "ForeverUpgradeScanButton", AuctionHouseFrame, "UIPanelButtonTemplate")
    button:SetSize(88, 22)
    button:SetText("Upgrades")
    button:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 20)
    local close = AuctionHouseFrame.CloseButton or _G["AuctionHouseFrameCloseButton"]
    if close then
        button:SetPoint("RIGHT", close, "LEFT", -6, 0)
    else
        button:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -48, -6)
    end
    button:SetScript("OnClick", function()
        ns.ShowAuction()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Auction upgrades")
        GameTooltip:AddLine("Scan for upgrades in every slot, using your Forever Upgrade weights, within a budget.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    ahButton = button
end

PlaceScanButton = function()
    local frame = auctionFrame
    local scan = frame and frame.scanButton
    if not scan then
        return
    end
    -- The dock host extends behind the auction house title bar. Keep the
    -- toolbar below that chrome and position the remaining rows from it.
    local toolbarTop = frame.docked and 26 or 46
    scan:ClearAllPoints()
    scan:SetPoint("TOPLEFT", frame.docked and 72 or 16, -toolbarTop)
    local status = frame.status
    if not status then
        return
    end
    status:ClearAllPoints()
    status:SetPoint("LEFT", scan, "RIGHT", 10, 0)
    if frame.settingsButton then
        frame.settingsButton:ClearAllPoints()
        frame.settingsButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -toolbarTop)
        status:SetPoint("RIGHT", frame.settingsButton, "LEFT", -12, 0)
    end
    if frame.priceLabel then
        frame.priceLabel:ClearAllPoints()
        frame.priceLabel:SetPoint("TOPLEFT", 16, -toolbarTop - 54)
    end
    if frame.sheetHead then
        local top = -toolbarTop - 120
        frame.sheetHead:ClearAllPoints()
        frame.sheetHead:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, top)
        frame.sheetHead:SetPoint("TOPRIGHT", frame, "TOP", 60, top)
        if frame.optHead then
            frame.optHead:ClearAllPoints()
            frame.optHead:SetPoint("TOPLEFT", frame.sheetHead, "TOPRIGHT", 12, 0)
            frame.optHead:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, top)
        end
    end
    if frame.filterBar then
        frame.filterBar:ClearAllPoints()
        frame.filterBar:SetPoint("TOPLEFT", 16, -toolbarTop - 86)
        frame.filterBar:SetPoint("TOPRIGHT", -16, -toolbarTop - 86)
    end
end

local function ColumnHeader(parent, text)
    local header = CreateFrame("Frame", nil, parent)
    header:SetHeight(24)
    local label = ns.UI.Text(header, text, 12)
    label:SetPoint("LEFT", 4, 0)
    label:SetTextColor(0.83, 0.69, 0.42)
    return header
end

local function MakeInset(parent)
    local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    ns.UI.Surface(panel, true)
    return panel
end

local function MakeFilters(frame)
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetHeight(28)
    frame.filterBar = bar
    frame.filterButtons = {}

    -- A small scrollable picker avoids a screen-height weapon menu. The
    -- transparent dismiss button catches clicks outside the menu in this tab.
    local dismiss = CreateFrame("Button", "ForeverUpgradeAuctionFilterDismiss", frame)
    dismiss:SetAllPoints(frame)
    dismiss:SetFrameLevel(frame:GetFrameLevel() + 30)
    dismiss:Hide()
    dismiss:SetScript("OnClick", function(self) self:Hide() end)
    frame.filterDismiss = dismiss
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "ForeverUpgradeAuctionFilterDismiss")
    end
    local menu = MakeInset(dismiss)
    menu:EnableMouse(true)
    menu:SetSize(230, 240)
    menu:SetClampedToScreen(true)
    local caption = ns.UI.Text(menu, "", 12)
    caption:SetPoint("TOPLEFT", 10, -10)
    local scroll, content = ns.UI.Scroll(menu, "ForeverUpgradeFilterScroll")
    scroll:SetPoint("TOPLEFT", 6, -32)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local choices = {}
    local maxChoices = 0
    for _, definition in ipairs(FILTERS) do
        maxChoices = math.max(maxChoices, #definition.options)
    end
    for i = 1, maxChoices do
        local choice = ns.UI.Button(content, "", 190, 24)
        choice:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
        choice:SetPoint("TOPRIGHT", 0, -(i - 1) * 26)
        choice:GetFontString():SetJustifyH("LEFT")
        choice:SetScript("OnClick", function(self)
            dismiss:Hide()
            SetFilter(menu.definition.key, self.value)
        end)
        choices[i] = choice
    end
    local x = 0
    for i, definition in ipairs(FILTERS) do
        local button = ns.UI.Button(bar, definition.label, definition.width, 28)
        button:SetPoint("TOPLEFT", x, 0)
        button:GetFontString():SetJustifyH("LEFT")
        button:GetFontString():SetPoint("RIGHT", -20, 0)
        local arrow = button:CreateTexture(nil, "ARTWORK")
        arrow:SetSize(16, 16)
        arrow:SetPoint("RIGHT", -3, 0)
        arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
        ns.UI.Tip(button, definition.label .. " filter", definition.tip)
        button:SetScript("OnEnter", function(self)
            local _, label = FilterValue(definition)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(definition.label .. ": " .. label, 0.85, 0.7, 0.4)
            GameTooltip:AddLine(definition.tip, 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnClick", function(self)
            GameTooltip:Hide()
            if dismiss:IsShown() and menu.definition == definition then
                dismiss:Hide()
                return
            end
            menu.definition = definition
            menu:ClearAllPoints()
            menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -4)
            menu:SetHeight(40 + math.min(8, #definition.options) * 26)
            caption:SetText(definition.label)
            content:SetHeight(#definition.options * 26)
            content:SetWidth(196)
            local selected = FilterValue(definition)
            local selectedIndex = 1
            for n, choice in ipairs(choices) do
                local option = definition.options[n]
                choice:SetShown(option ~= nil)
                if option then
                    choice.value = option[1]
                    choice:SetText(option[2])
                    ns.UI.Selected(choice, option[1] == selected)
                    if option[1] == selected then selectedIndex = n end
                end
            end
            dismiss:Show()
            -- Keep the current selection in view when reopening a long list.
            scroll:SetVerticalScroll(math.min((selectedIndex - 1) * 26, math.max(0, (#definition.options - 8) * 26)))
        end)
        frame.filterButtons[i] = button
        x = x + definition.width + 8
    end
    local reset = ns.UI.Button(bar, "Reset filters", 96, 28)
    reset:SetPoint("TOPLEFT", x, 0)
    reset:SetScript("OnClick", function()
        dismiss:Hide()
        if ns.char then ns.char.ahFilters = {} end
        frame.optScroll:SetVerticalScroll(0)
        frame.slotScroll:SetVerticalScroll(0)
        RefreshList()
    end)
    ns.UI.Tip(reset, "Reset filters", "Show all gear types and qualities again. Your budget and scoring settings stay the same.")
    frame.resetFilters = reset
end

local function MakeSlotCell(parent, slot)
    local cell = CreateFrame("Button", nil, parent)
    cell.slotKey = slot.key
    local highlight = cell:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 0.86, 0.6, 0.08)
    cell.sel = cell:CreateTexture(nil, "BACKGROUND")
    cell.sel:SetAllPoints()
    cell.sel:SetColorTexture(0.8, 0.63, 0.3, 0.2)
    cell.sel:Hide()
    cell.marker = cell:CreateTexture(nil, "OVERLAY")
    cell.marker:SetPoint("TOPLEFT")
    cell.marker:SetPoint("BOTTOMLEFT")
    cell.marker:SetWidth(2)
    cell.marker:SetColorTexture(1, 0.78, 0.3, 1)
    cell.marker:Hide()
    cell.border = cell:CreateTexture(nil, "BORDER")
    cell.border:SetSize(34, 34)
    cell.border:SetPoint("LEFT", 3, 0)
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetSize(32, 32)
    cell.icon:SetPoint("CENTER", cell.border, "CENTER")
    cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cell.name = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cell.name:SetPoint("TOPLEFT", cell, "TOPLEFT", 43, -2)
    cell.name:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -4, -2)
    cell.name:SetHeight(13)
    cell.name:SetJustifyH("LEFT")
    cell.name:SetWordWrap(false)
    cell.price = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cell.price:SetPoint("BOTTOMRIGHT", -4, 2)
    cell.price:SetJustifyH("RIGHT")
    cell.price:SetWordWrap(false)
    cell.sub = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cell.sub:SetPoint("BOTTOMLEFT", cell, "BOTTOMLEFT", 43, 2)
    cell.sub:SetPoint("RIGHT", cell.price, "LEFT", -6, 0)
    cell.sub:SetHeight(13)
    cell.sub:SetJustifyH("LEFT")
    cell.sub:SetWordWrap(false)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell:SetScript("OnClick", function(self, button)
        local item = self.item
        if item and InsertChatLink(item.link) then
            return
        end
        if button == "RightButton" and item then
            SearchAuction(item.link, item.name)
            return
        end
        selectedSlot = self.slotKey
        if auctionFrame.optScroll then auctionFrame.optScroll:SetVerticalScroll(0) end
        RefreshList()
    end)
    cell:SetScript("OnEnter", function(self)
        if self.item then
            ShowRowTip(self, self.item, slot.label .. " - Left-click to compare options. Right-click to search the Buy tab. Shift-click to link in chat.")
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(slot.label)
        local message = scanner:Busy() and "Still checking gear. Results appear as items are scored."
            or (#candidates == 0 and "Scan the auction house to find upgrades for this slot." or "No upgrade found in the current scan with your scoring settings.")
        local _, filterCount = ActiveFilters()
        if not scanner:Busy() and #candidates > 0 and filterCount > 0 then
            message = "No upgrades match the current filters for this slot. Change or reset filters to broaden the results."
        end
        GameTooltip:AddLine(message, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return cell
end

local function MakeOptionRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(OPTION_H - 4)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, -(index - 1) * OPTION_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -2, -(index - 1) * OPTION_H)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.8, 0.63, 0.3, 0.15)
    row.sel:Hide()
    row.border = row:CreateTexture(nil, "BORDER")
    row.border:SetSize(30, 30)
    row.border:SetPoint("LEFT", 2, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("CENTER", row.border, "CENTER")
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 40, -4)
    row.name:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -4)
    row.name:SetHeight(13)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("BOTTOMRIGHT", -4, 4)
    row.price:SetJustifyH("RIGHT")
    row.price:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 40, 4)
    row.sub:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row.sub:SetHeight(13)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self)
        local item = self.item
        if not item or InsertChatLink(item.link) then
            return
        end
        SearchAuction(item.link, item.name)
    end)
    row:SetScript("OnEnter", function(self)
        ShowRowTip(self, self.item, "Click to search the Buy tab. Shift-click to link it in chat.")
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row:Hide()
    return row
end

function EnsureFrame()
    if auctionFrame then
        return auctionFrame
    end
    local frame = CreateFrame("Frame", "ForeverUpgradeAuctionFrame", UIParent, "BackdropTemplate")
    auctionFrame = frame
    frame:SetSize(920, 660)
    ns.UI.Fit(frame, 920, 660)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame.dockBackdrop = ns.UI.backdrop
    ns.UI.Surface(frame)
    frame:Hide()
    EscapeStack(true)
    RestoreAuctionPosition(frame)

    local titleDrag = CreateFrame("Frame", nil, frame)
    titleDrag:SetPoint("TOPLEFT", 12, -10)
    titleDrag:SetPoint("TOPRIGHT", -12, -10)
    titleDrag:SetHeight(24)
    titleDrag:EnableMouse(true)
    titleDrag:RegisterForDrag("LeftButton")
    titleDrag:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    titleDrag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SaveAuctionPosition(frame)
    end)
    frame.titleDrag = titleDrag

    local title = titleDrag:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", 8, 0)
    title:SetText("Forever Upgrade  /  Auction upgrades")

    local scan = ns.UI.Button(frame, "Scan", 120, 28)
    ns.UI.Selected(scan, true)
    scan:SetText("Scan")
    scan:SetScript("OnClick", function()
        if scanner:Busy() then
            local waiting = scanner.state == "waiting"
            local summary = scanner.viaSummary
            local note = "Scan cancelled."
            if waiting and not summary then
                note = "Scan cancelled. The 15 minute limit may still apply."
            end
            scanner:Abort(note)
            return
        end
        scanner:Start(IsShiftKeyDown())
    end)
    scan:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Scan the auction house")
        GameTooltip:AddLine("Reads every listing, so a named item is included before you open it. That read can run once every 15 minutes. While it is cooling down, Scan refreshes Auctionator's prices, and a named item you have not opened can be missing. Shift-click tries a full read anyway.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    scan:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    frame.scanButton = scan
    local settings = ns.UI.Button(frame, "Scoring settings", 128, 28)
    settings:SetScript("OnClick", function()
        ns.BuildOptions()
        ns.frame:Show()
        ns.frame.SelectPage("weights")
        ns.frame:Raise()
    end)
    frame.settingsButton = settings

    local status = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    status:SetJustifyH("LEFT")
    status:SetJustifyV("MIDDLE")
    status:SetWordWrap(true)
    status:SetHeight(32)
    status:SetText(statusText)
    frame.status = status
    local progress = CreateFrame("StatusBar", nil, frame)
    progress:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -2)
    progress:SetPoint("TOPRIGHT", status, "BOTTOMRIGHT", 0, -2)
    progress:SetHeight(3)
    progress:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    progress:SetStatusBarColor(0.83, 0.69, 0.42)
    progress:SetMinMaxValues(0, 1)
    local track = progress:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.08)
    progress:Hide()
    frame.progress = progress
    PlaceScanButton()

    local priceLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    priceLabel:SetPoint("TOPLEFT", 16, -90)
    priceLabel:SetSize(62, 14)
    priceLabel:SetJustifyH("LEFT")
    priceLabel:SetText("Max price")
    frame.priceLabel = priceLabel
    local limitHint = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    limitHint:SetPoint("TOPLEFT", priceLabel, "TOPLEFT", 0, -18)
    limitHint:SetText("0 = unlimited")

    local function QueueMoney()
        if moneySetting then
            return
        end
        moneyToken = moneyToken + 1
        local token = moneyToken
        if not C_Timer or not C_Timer.After then
            ns.SetAuctionBudget(frame.ReadMoney())
            return
        end
        C_Timer.After(0.3, function()
            if token ~= moneyToken or moneySetting then
                return
            end
            ns.SetAuctionBudget(frame.ReadMoney())
        end)
    end

    local function CommitMoney()
        if moneySetting then
            return
        end
        moneyToken = moneyToken + 1
        ns.SetAuctionBudget(frame.ReadMoney())
    end

    local function CancelMoney(box)
        moneyToken = moneyToken + 1
        -- ClearFocus fires OnEditFocusLost; suppress its commit on Escape.
        moneySetting = true
        box:ClearFocus()
        moneySetting = false
        SyncMoneyFields()
    end

    local function HookBox(box, nextBox)
        box:SetScript("OnTextChanged", function(_, userInput)
            if userInput then
                QueueMoney()
            end
        end)
        box:SetScript("OnEnterPressed", function(self)
            CommitMoney()
            self:ClearFocus()
        end)
        box:SetScript("OnEscapePressed", CancelMoney)
        box:SetScript("OnEditFocusLost", CommitMoney)
        if nextBox then
            box:SetScript("OnTabPressed", function()
                nextBox:SetFocus()
            end)
        end
    end

    local rightOf = priceLabel
    local made, money = pcall(CreateFrame, "Frame", nil, frame, "LargeMoneyInputFrameTemplate")
    if made and money and type(money.GoldBox) == "table" and money.GetAmount and money.SetAmount then
        frame.money = money
        money:SetSize(200, 28)
        money:SetPoint("LEFT", priceLabel, "RIGHT", 8, 0)
        frame.ReadMoney = function()
            local ok, amount = pcall(money.GetAmount, money)
            if ok and type(amount) == "number" then
                return math.max(0, math.floor(amount))
            end
            return Budget()
        end
        if money.SetOnValueChangedCallback then
            money:SetOnValueChangedCallback(function()
                if not moneySetting then
                    QueueMoney()
                end
            end)
        else
            for i = 1, 3 do
                local box = ({ money.GoldBox, money.SilverBox, money.CopperBox })[i]
                if box and box.HookScript then
                    box:HookScript("OnTextChanged", function(_, userInput)
                        if userInput and not moneySetting then
                            QueueMoney()
                        end
                    end)
                end
            end
        end
        local boxes = { money.GoldBox, money.SilverBox, money.CopperBox }
        for i = 1, #boxes do
            local box = boxes[i]
            if box and box.HookScript then
                box:HookScript("OnEnterPressed", function(self)
                    CommitMoney()
                    self:ClearFocus()
                end)
                box:HookScript("OnEscapePressed", CancelMoney)
            end
        end
        rightOf = money
    else
        if type(money) == "table" and money.Hide then
            money:Hide()
        end
        local icons = {
            "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t",
            "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t",
            "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t",
        }
        local widths = { 52, 28, 28 }
        local letters = { 6, 2, 2 }
        local boxes = {}
        local anchor = priceLabel
        for i = 1, 3 do
            local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
            box:SetSize(widths[i], 20)
            box:SetPoint("LEFT", anchor, "RIGHT", i == 1 and 10 or 6, 0)
            box:SetAutoFocus(false)
            box:SetNumeric(true)
            box:SetMaxLetters(letters[i])
            box:SetJustifyH("RIGHT")
            local coin = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            coin:SetPoint("LEFT", box, "RIGHT", 1, 0)
            coin:SetText(icons[i])
            boxes[i] = box
            anchor = coin
        end
        frame.goldBox, frame.silverBox, frame.copperBox = boxes[1], boxes[2], boxes[3]
        frame.ReadMoney = function()
            local function n(box, cap)
                local value = tonumber(box:GetText() or "") or 0
                if value < 0 then
                    value = 0
                end
                value = math.floor(value)
                if cap then
                    value = math.min(cap, value)
                end
                return value
            end
            return n(boxes[1]) * 10000 + n(boxes[2], 99) * 100 + n(boxes[3], 99)
        end
        HookBox(boxes[1], boxes[2])
        HookBox(boxes[2], boxes[3])
        HookBox(boxes[3], boxes[1])
        rightOf = anchor
    end
    if not frame.ReadMoney then
        frame.ReadMoney = Budget
    end

    local value = CreateFrame("CheckButton", "ForeverUpgradeValueCheck", frame, "UICheckButtonTemplate")
    value:SetPoint("LEFT", rightOf, "RIGHT", 14, 0)
    value:SetScript("OnClick", function(self)
        if ns.char then
            ns.char.ahValue = self:GetChecked() and true or false
        end
        RefreshList()
    end)
    local valueLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    valueLabel:SetPoint("LEFT", value, "RIGHT", 0, 0)
    valueLabel:SetText("Best value first")
    value:SetHitRectInsets(0, -valueLabel:GetStringWidth(), 0, 0)
    value:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Best value")
        GameTooltip:AddLine("On: the most upgrade per gold. Off: the largest upgrade. Either way it stays inside the amount above.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    value:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    frame.value = value

    local total = CreateFrame("CheckButton", "ForeverUpgradeTotalCheck", frame, "UICheckButtonTemplate")
    total:SetPoint("LEFT", valueLabel, "RIGHT", 12, 0)
    total:SetScript("OnClick", function(self)
        if ns.char then
            ns.char.ahTotal = self:GetChecked() and true or false
        end
        RefreshList()
    end)
    local totalLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    totalLabel:SetPoint("LEFT", total, "RIGHT", 0, 0)
    totalLabel:SetText("Shared budget")
    total:SetHitRectInsets(0, -totalLabel:GetStringWidth(), 0, 0)
    total:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Total cost")
        GameTooltip:AddLine("On: that amount is the most for the whole list. Each slot keeps one upgrade, and the picks have to fit together. Off: that amount is the most for a single item.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    total:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    total:SetChecked(TotalMode())
    frame.total = total

    MakeFilters(frame)

    local sheetHead = ColumnHeader(frame, "Best upgrade per slot")
    frame.sheetHead = sheetHead
    sheetHead:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -120)
    sheetHead:SetPoint("TOPRIGHT", frame, "TOP", 60, -120)

    local sheet = MakeInset(frame, false)
    sheet:SetPoint("TOPLEFT", sheetHead, "BOTTOMLEFT", 0, -4)
    sheet:SetPoint("BOTTOMLEFT", 16, 58)
    sheet:SetPoint("TOPRIGHT", sheetHead, "BOTTOMRIGHT", 0, -4)
    frame.sheet = sheet
    sheet:SetScript("OnSizeChanged", function()
        LayoutSlots()
    end)
    local slotScroll, slotChild = ns.UI.Scroll(sheet, "ForeverUpgradeSlotScroll")
    slotScroll:SetPoint("TOPLEFT", 8, -8)
    slotScroll:SetPoint("BOTTOMRIGHT", -8, 8)
    -- LayoutSlots owns the content size, including the optional scrollbar gutter.
    slotScroll:SetScript("OnSizeChanged", function() LayoutSlots() end)
    frame.slotScroll, frame.slotChild = slotScroll, slotChild
    for i = 1, #SLOTS do
        slotCells[i] = MakeSlotCell(slotChild, SLOTS[i])
    end

    local optHead = ColumnHeader(frame, "Compare upgrades")
    frame.optHead = optHead
    optHead:SetPoint("TOPLEFT", sheetHead, "TOPRIGHT", 12, 0)
    optHead:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -120)

    local options = MakeInset(frame, true)
    options:SetPoint("TOPLEFT", sheet, "TOPRIGHT", 12, 0)
    options:SetPoint("BOTTOMRIGHT", -16, 58)

    local optTitle = options:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    optTitle:SetPoint("TOPLEFT", options, "TOPLEFT", 10, -8)
    optTitle:SetPoint("TOPRIGHT", options, "TOPRIGHT", -10, -8)
    optTitle:SetJustifyH("LEFT")
    optTitle:SetWordWrap(false)
    optTitle:SetText("Click a slot")
    frame.optTitle = optTitle
    local empty = ns.UI.Text(options, "", 13, true)
    empty:SetPoint("TOPLEFT", 18, -44)
    empty:SetPoint("BOTTOMRIGHT", -18, 58)
    empty:SetJustifyV("MIDDLE")
    empty:SetJustifyH("CENTER")
    empty:SetWordWrap(true)
    frame.empty = empty

    local hint = options:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", options, "BOTTOMLEFT", 10, 8)
    hint:SetPoint("BOTTOMRIGHT", options, "BOTTOMRIGHT", -10, 8)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(true)
    hint:SetHeight(38)
    hint:SetText("Click a slot to compare. Click an option or right-click a slot to search Buy. Shift-click to link in chat.")

    local optScroll = CreateFrame("ScrollFrame", "ForeverUpgradeOptionScroll", options, "UIPanelScrollFrameTemplate")
    optScroll:SetPoint("TOPLEFT", 8, -30)
    optScroll:SetPoint("BOTTOMRIGHT", -28, 54)
    frame.optScroll = optScroll
    optScroll:EnableMouseWheel(true)
    optScroll:SetScript("OnMouseWheel", function(self, delta)
        if ns.Secret(delta) or type(delta) ~= "number" then
            return
        end
        local bar = self.ScrollBar or _G[self:GetName() .. "ScrollBar"]
        if not bar then
            return
        end
        pcall(function()
            bar:SetValue(bar:GetValue() - delta * OPTION_H)
        end)
    end)
    local optChild = CreateFrame("Frame", nil, optScroll)
    optChild:SetSize(220, 1)
    optScroll:SetScrollChild(optChild)
    frame.optChild = optChild
    if optScroll.HookScript then
        optScroll:HookScript("OnSizeChanged", function(_, width)
            optChild:SetWidth(math.max(80, (width or 80) - 4))
        end)
    end
    for i = 1, OPTION_MAX do
        optionRows[i] = MakeOptionRow(optChild, i)
    end

    local footer = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 32)
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 32)
    footer:SetJustifyH("LEFT")
    footer:SetWordWrap(false)
    frame.footer = footer

    local modeNote = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    modeNote:SetPoint("BOTTOMLEFT", 16, 14)
    modeNote:SetPoint("BOTTOMRIGHT", -16, 14)
    modeNote:SetJustifyH("LEFT")
    modeNote:SetWordWrap(false)
    frame.modeNote = modeNote

    local close = ns.UI.Button(titleDrag, "Close", 70, 24)
    close:SetPoint("RIGHT", -2, 0)
    close:SetText("Close")
    close:SetScript("OnClick", function()
        frame:Hide()
    end)
    frame.closeButton = close

    local tick = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        tick = tick + elapsed
        if tick < 1 then
            return
        end
        tick = 0
        if (scanner.state == "idle" or scanner.state == "done") and GetTime() - statusChanged >= 8 then
            if frame.status and frame.status:GetText() ~= IdleStatus() then
                SetStatus(IdleStatus())
            end
        end
        UpdateScanButton()
    end)

    frame:SetScript("OnHide", function()
        if frame.filterDismiss then frame.filterDismiss:Hide() end
        wantReads = false
        ns.scanFast = false
        ns.scanQuiet = false
        if scanner.Pause then
            scanner:Pause()
        end
    end)

    frame:SetScript("OnShow", function()
        wantReads = true
        SyncMoneyFields()
        PlaceScanButton()
        if frame.value then
            frame.value:SetChecked(ValueMode())
        end
        if frame.total then
            frame.total:SetChecked(TotalMode())
        end
        LoadSaved()
        if #candidates > 0 and scoreDirty and scanner.state ~= "waiting" and scanner.state ~= "reading" and scanner.state ~= "scoring" then
            StartScore(false)
        else
            RefreshList()
        end
    end)

    PlaceScanButton()
    SyncMoneyFields()
    LayoutSlots()
    return frame
end

function ns.ShowAuction()
    if not ns.ready then
        ns.Print("Enter the world first.")
        return
    end
    if ahOpen then
        AttachAHTab()
        if SelectAHTab() then
            return
        end
    end
    if auctionFrame and auctionFrame.docked then
        UndockAuction()
    end
    EnsureFrame():Show()
end

function ns.ToggleAuction()
    if not ns.ready then
        ns.Print("Enter the world first.")
        return
    end
    if ahOpen then
        AttachAHTab()
        if ahTabReady then
            if auctionFrame and auctionFrame.docked and auctionFrame:IsShown() then
                LeaveAHTab()
                return
            end
            if SelectAHTab() then
                return
            end
        end
    end
    if auctionFrame and auctionFrame.docked then
        UndockAuction()
    end
    local frame = EnsureFrame()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

function ns.StartAuctionScan(force)
    if not ns.ready then
        ns.Print("Enter the world first.")
        return
    end
    wantReads = true
    if ahOpen then
        AttachAHTab()
        if not SelectAHTab() then
            if auctionFrame and auctionFrame.docked then
                UndockAuction()
            end
            EnsureFrame():Show()
        end
    else
        if auctionFrame and auctionFrame.docked then
            UndockAuction()
        end
        EnsureFrame():Show()
    end
    scanner:Start(force and true or false)
end

local bagToken = 0
local function BagsChanged()
    if not auctionFrame or not auctionFrame:IsShown() or #candidates == 0 then
        return
    end
    -- Also track bags when the bag advisor is disabled and has no signature.
    inventoryGen = inventoryGen + 1
    if scanner.state == "waiting" or scanner.state == "reading" or scanner.state == "scoring" then
        scoreDirty = true
        return
    end
    scoreDirty = true
    bagToken = bagToken + 1
    local token = bagToken
    C_Timer.After(0.6, function()
        if token ~= bagToken then
            return
        end
        if auctionFrame and auctionFrame:IsShown() and scanner.state ~= "waiting" and scanner.state ~= "reading" and scanner.state ~= "scoring" then
            StartScore(false)
        end
    end)
end

local events = CreateFrame("Frame")
local function HookAuctionatorScan()
    if scanner.hookedSummary then
        return
    end
    local bus = Auctionator and Auctionator.EventBus
    local scanEvents = Auctionator and Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events
    if not (bus and bus.Register and scanEvents and scanEvents.ScanComplete) then
        return
    end
    scanner.hookedSummary = true
    bus:Register({
        ReceiveEvent = function(_, eventName, rawScan)
            if eventName ~= scanEvents.ScanComplete then
                return
            end
            if scanner.state == "reading" or scanner.state == "scoring" then
                return
            end
            if scanner.state == "waiting" and not scanner.viaSummary then
                return
            end
            scanner:ReadQuickScan(rawScan)
        end,
    }, { scanEvents.ScanComplete })
end

events:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" then
        HookAuctionatorScan()
        return
    end
    if event == "AUCTION_HOUSE_SHOW" then
        ahOpen = true
        EnsureAHButton()
        if ahButton and not ahTabReady then
            ahButton:Show()
        end
        return
    end
    if event == "AUCTION_HOUSE_CLOSED" then
        ahOpen = false
        pendingSearch = nil
        if ahButton then
            ahButton:Hide()
        end
        wantReads = false
        if scanner.state == "waiting" and not scanner.viaSummary then
            scanner:Abort("The auction house closed. The 15 minute limit may still apply.")
        else
            scanner:Pause()
        end
        if auctionFrame and auctionFrame.docked then
            UndockAuction()
        end
        return
    end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" or event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
        if pendingSearch then
            TryOpenSearch()
        end
        return
    end
    if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
        if scanner.state == "reading" and scanner.ResolveLoads then
            scanner:ResolveLoads(arg)
        end
        return
    end
    if event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED" then
        BagsChanged()
        return
    end
    if event ~= "REPLICATE_ITEM_LIST_UPDATE" then
        return
    end
    if not ahOpen or not ns.db then
        return
    end
    if scanner.ignoreUntil and GetTime() < scanner.ignoreUntil and scanner.state ~= "waiting" then
        return
    end
    if scanner.state == "waiting" then
        if scanner.viaSummary then
            return
        end
        if not scanner:HasData() then
            return
        end
        scanner:ReadRows()
        return
    end
    if scanner:Busy() or not wantReads then
        return
    end
    if scanner.lastFinish and GetTime() - scanner.lastFinish < 8 then
        return
    end
    local token = (scanner.otherToken or 0) + 1
    scanner.otherToken = token
    C_Timer.After(OTHER_SCAN_SETTLE, function()
        if scanner.otherToken ~= token or scanner:Busy() or not ahOpen or not wantReads then
            return
        end
        if not auctionFrame or not auctionFrame:IsShown() then
            return
        end
        local n = NumReplicate()
        if n == 0 or n == scanner.lastReadCount then
            return
        end
        ns.db.ahLastScan = time()
        scanner:ReadExisting("Reading an auction house scan from another addon...")
    end)
end)
pcall(events.RegisterEvent, events, "ADDON_LOADED")
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_SHOW")
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_CLOSED")
pcall(events.RegisterEvent, events, "REPLICATE_ITEM_LIST_UPDATE")
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
pcall(events.RegisterEvent, events, "ITEM_KEY_ITEM_INFO_RECEIVED")
pcall(events.RegisterEvent, events, "ITEM_DATA_LOAD_RESULT")
pcall(events.RegisterEvent, events, "GET_ITEM_INFO_RECEIVED")
pcall(events.RegisterEvent, events, "PLAYER_EQUIPMENT_CHANGED")
pcall(events.RegisterEvent, events, "BAG_UPDATE_DELAYED")
HookAuctionatorScan()

if ns.Changed then
    local changed = ns.Changed
    function ns.Changed(...)
        changed(...)
        if ns.AuctionWeightsChanged then
            ns.AuctionWeightsChanged()
        end
    end
end
