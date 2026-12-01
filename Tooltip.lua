local _, ns = ...

local function TooltipItem(tooltip, data)
    if not tooltip then
        return nil, nil
    end
    local link, guid = nil, nil
    if type(data) == "table" then
        if type(data.hyperlink) == "string" and not ns.Secret(data.hyperlink) then
            link = data.hyperlink
        end
        if data.guid and not ns.Secret(data.guid) and type(data.guid) == "string" then
            guid = data.guid
        end
        if not link and guid and C_Item and C_Item.GetItemLinkByGUID then
            local byGuid = C_Item.GetItemLinkByGUID(guid)
            if type(byGuid) == "string" and not ns.Secret(byGuid) then
                link = byGuid
            end
        end
    end
    if not link and TooltipUtil and TooltipUtil.GetDisplayedItem then
        local ok, name, itemLink = pcall(TooltipUtil.GetDisplayedItem, tooltip)
        if ok then
            if type(name) == "string" and type(itemLink) == "string" then
                link = itemLink
            elseif type(name) == "table" then
                link = name.hyperlink or name.link
            end
        end
    end
    if not link and tooltip.GetItem then
        local ok, _, itemLink = pcall(tooltip.GetItem, tooltip)
        if ok and type(itemLink) == "string" then
            link = itemLink
        end
    end
    return link, guid
end

-- RareScanner never puts rare loot on GameTooltip. The map pin, the alert
-- button, and the explorer each use their own GameTooltip, then append the
-- drop chance after SetHyperlink. Those frames need the comparison too.
-- Refreshing them with SetHyperlink again would wipe that drop chance.
local RARE_TIP_NAMES = {
    RSMapItemToolTip = true,
    LootBarToolTip = true,
    ExplorerTooltip = true,
}

local advisorList = {}
local advisorSeen = {}

local function TrackTooltip(tooltip, rare)
    if not tooltip then
        return
    end
    if not advisorSeen[tooltip] then
        advisorSeen[tooltip] = true
        advisorList[#advisorList + 1] = tooltip
    end
    if rare then
        tooltip._fuRareTip = true
    end
end

local function IsAdvisorTooltip(tooltip)
    return advisorSeen[tooltip] == true
end

local function ShownRareLink()
    local i
    for i = 1, #advisorList do
        local tip = advisorList[i]
        if tip._fuRareTip and tip.IsShown then
            local ok, shown = pcall(tip.IsShown, tip)
            if ok and shown then
                local link = TooltipItem(tip, nil)
                if type(link) == "string" and not ns.Secret(link) and link:find("item:", 1, true) then
                    return link
                end
            end
        end
    end
    return nil
end

function ns.HoveredLink()
    local link = TooltipItem(GameTooltip, nil)
    if type(link) == "string" then
        return link
    end
    link = ShownRareLink()
    if type(link) == "string" then
        return link
    end
    if ItemRefTooltip and ItemRefTooltip.IsShown and ItemRefTooltip:IsShown() then
        link = TooltipItem(ItemRefTooltip, nil)
        if type(link) == "string" then
            return link
        end
    end
    return nil
end

local function ShiftDown()
    if type(IsShiftKeyDown) ~= "function" then
        return false
    end
    local down = IsShiftKeyDown()
    if ns.Secret(down) then
        return false
    end
    return down and true or false
end

-- Half of the 32px arrow. The Blizzard micro-stream points down, and a
-- tex-coord flip in the text tag blew the line apart, so these point the
-- right way already. :0 falls back to that full 32px and sits on the next line.
local ARROW_UP = "|TInterface\\AddOns\\ForeverUpgrade\\Media\\UpgradeArrow:16|t"
local ARROW_DOWN = "|TInterface\\AddOns\\ForeverUpgrade\\Media\\DowngradeArrow:16|t"

-- Whole percent versus the equipped piece. 36 means the item is 36% higher.
-- No number when the equipped score is 0, because there is no baseline.
function ns.UpgradePercent(score, equipped)
    if type(score) ~= "number" or type(equipped) ~= "number" or equipped <= 0 then
        return nil
    end
    local pct = (score - equipped) / equipped * 100
    local rounded = tonumber(string.format("%.0f", math.abs(pct))) or 0
    if rounded < 1 and math.abs(pct) > 0 then
        rounded = 1
    end
    return rounded
end

local function LineCount(tooltip)
    if not tooltip.NumLines then
        return nil
    end
    local count = tooltip:NumLines()
    if type(count) ~= "number" or ns.Secret(count) then
        return nil
    end
    return count
end

local function LineString(tooltip, index)
    local name = tooltip.GetName and tooltip:GetName()
    if type(name) ~= "string" then
        return nil
    end
    local row = _G[name .. "TextLeft" .. index]
    if not row or not row.GetText then
        return nil
    end
    local ok, text = pcall(row.GetText, row)
    if not ok or type(text) ~= "string" or ns.Secret(text) then
        return nil
    end
    return text
end

local function RowAt(tooltip, index)
    local name = tooltip.GetName and tooltip:GetName()
    if type(name) ~= "string" then
        return nil
    end
    return _G[name .. "TextLeft" .. index]
end

-- wrap stays on, same as before the phase rows. Show() in ResizeIfShown is
-- what grows the box. Do not SetWidth or SetWordWrap on TextLeft.
local function AddWrapped(tooltip, text, r, g, b)
    if type(text) ~= "string" or text == "" or not tooltip or type(tooltip.AddLine) ~= "function" then
        return {}
    end
    tooltip:AddLine(text, r, g, b, true)
    return { text }
end

local function SpecLine(label, verdict, score, equipped, healerHold)
    local name = "|cffffffff" .. (label or "Spec") .. ":|r "
    local pct = ns.UpgradePercent(score, equipped)
    if verdict == "upgrade" then
        local body = pct and ("+" .. pct .. "% upgrade") or "upgrade"
        return name .. ARROW_UP .. " |cff00ff00" .. body .. "|r"
    end
    if verdict == "downgrade" then
        local body = pct and ("-" .. pct .. "% downgrade") or "downgrade"
        return name .. ARROW_DOWN .. " |cffff6666" .. body .. "|r"
    end
    if healerHold then
        local body = pct and ("+" .. pct .. "% healer item") or "healer item"
        return name .. "|cffb3b3b3" .. body .. "|r"
    end
    return name .. "|cffc0c0c0similar|r"
end

local function AddSpecLine(tooltip, label, verdict, score, equipped, healerHold)
    if verdict ~= "upgrade" and verdict ~= "downgrade" and verdict ~= "similar" then
        return
    end
    AddWrapped(tooltip, SpecLine(label, verdict, score, equipped, healerHold), 1, 1, 1)
end

local function AddGearSetLines(tooltip, link)
    local assigned = ns.GearSetsAssigned and ns.GearSetsAssigned()
    if type(ns.GearSetLines) == "function" then
        local lines = ns.GearSetLines(link)
        if type(lines) == "table" then
            for i = 1, #lines do
                AddWrapped(tooltip, lines[i], 1, 1, 1)
            end
        end
    end
    return assigned and true or false
end

local function AddOtherSpecs(tooltip, link, guid, result)
    if not ns.char or ns.char.otherSpecs == false or not result.spec then
        return
    end
    local specs = ns.SpecsForClass(ns.ClassFile())
    if type(specs) ~= "table" then
        return
    end
    for i = 1, #specs do
        local spec = specs[i]
        if spec ~= result.spec then
            local alt = ns.Evaluate(link, guid, spec)
            if alt and alt.verdict ~= "pending" and alt.verdict ~= "ignore" and alt.verdict ~= "cannot" then
                local label = ns.SPEC_LABEL[spec] or spec
                AddSpecLine(tooltip, label, alt.verdict, alt.score, alt.equippedScore, alt.healerHold)
            end
        end
    end
end

local function AddPin(tooltip, result)
    local pin = ns.char and ns.char.pin
    if type(pin) ~= "string" or pin == result.link then
        return
    end
    local other = ns.Evaluate(pin, nil, result.spec)
    local name = pin:match("%[(.-)%]") or "that item"
    if other.verdict == "pending" then
        AddWrapped(tooltip, "Pinned item is still loading.", 0.7, 0.7, 0.7)
        return
    end
    if other.name then
        name = other.name
    end
    if other.verdict == "ignore" then
        AddWrapped(tooltip, "Pinned " .. name .. " is not gear.", 0.7, 0.7, 0.7)
        return
    end
    if other.verdict == "cannot" then
        AddWrapped(tooltip, "Pinned " .. name .. " cannot be equipped.", 0.7, 0.7, 0.7)
        return
    end
    if not result.family or other.family ~= result.family or type(other.score) ~= "number" or type(result.score) ~= "number" then
        AddWrapped(tooltip, "Pinned " .. name .. " is a different slot.", 0.7, 0.7, 0.7)
        return
    end
    local delta = result.score - other.score
    local pct = ns.UpgradePercent(result.score, other.score)
    local text
    local r, g, b = 0.75, 0.75, 0.75
    if delta > 0 then
        r, g, b = 0.2, 1, 0.35
        text = pct and ("+" .. pct .. "% vs pinned " .. name) or ("Upgrade vs pinned " .. name)
    elseif delta < 0 then
        r, g, b = 1, 0.4, 0.35
        text = pct and ("-" .. pct .. "% vs pinned " .. name) or ("Downgrade vs pinned " .. name)
    else
        text = "Similar to pinned " .. name
    end
    AddWrapped(tooltip, text, r, g, b)
end

local function AddBagBest(tooltip, result)
    local best = ns.bagBest and result.family and ns.bagBest[result.family]
    -- A bag weapon's score already includes its partner. An equipped shield
    -- or main hand does not, so compare those against the whole setup.
    local baseline = result.loadout or result.score
    if type(best) ~= "table" or type(best.score) ~= "number" or type(baseline) ~= "number" then
        return
    end
    if best.link and result.link and best.link == result.link then
        return
    end
    if best.score <= baseline then
        return
    end
    local pct = ns.UpgradePercent(best.score, baseline)
    local text = "Better in your bags: " .. (best.name or "an item")
    if pct then
        text = text .. ", +" .. pct .. "%"
    end
    AddWrapped(tooltip, text, 0.45, 0.9, 0.55)
end

local function BreakdownText(result)
    if not result or type(result.parts) ~= "table" or #result.parts == 0 then
        return nil
    end
    local bits = {}
    local seen = {}
    local i
    for i = 1, #result.parts do
        if result.parts[i].racial and #bits < 4 then
            bits[#bits + 1] = result.parts[i].text
            seen[i] = true
        end
    end
    for i = 1, #result.parts do
        if not seen[i] and #bits < 4 then
            bits[#bits + 1] = result.parts[i].text
        end
    end
    if #bits == 0 then
        return nil
    end
    return table.concat(bits, ", ")
end

local function AddBreakdown(tooltip, result)
    local text = BreakdownText(result)
    if not text then
        return false
    end
    local before = LineCount(tooltip) or 0
    local lines = AddWrapped(tooltip, text, 0.8, 0.78, 0.62)
    if #lines == 0 then
        return false
    end
    tooltip._fuShiftFirst = before + 1
    tooltip._fuShiftLines = lines
    tooltip._fuShiftLine = before + 1
    tooltip._fuShiftText = text
    return true
end

local function AddHealerLabel(tooltip, result)
    if result.healerGear then
        AddWrapped(tooltip, "This is Healing Gear", 0.55, 0.9, 0.7)
    end
end

local function AddNote(tooltip, result, link, guid)
    local procOpen = result.hasProc and not result.procScored
    if type(result.procLines) == "table" then
        for i = 1, #result.procLines do
            AddWrapped(tooltip, result.procLines[i], 0.8, 0.78, 0.62)
        end
    elseif result.procScored and type(result.procDps) == "number" then
        local name = type(result.procName) == "string" and result.procName ~= "" and result.procName or "Proc"
        AddWrapped(tooltip, name .. " is scored at " .. ns.FormatNum(result.procDps) .. " DPS.", 0.8, 0.78, 0.62)
    end
    if procOpen and result.hasSet then
        AddWrapped(tooltip, "Proc and set bonus are not scored.", 0.65, 0.65, 0.65)
    elseif procOpen then
        AddWrapped(tooltip, "Proc is not scored.", 0.65, 0.65, 0.65)
    elseif result.hasSet then
        AddWrapped(tooltip, "Set bonus is not scored.", 0.65, 0.65, 0.65)
    end
    if result.hasUse then
        AddWrapped(tooltip, "On-use effect is not scored.", 0.65, 0.65, 0.65)
    end
    if result.note then
        AddWrapped(tooltip, result.note, 0.75, 0.75, 0.75)
    end
    if result.socketIdle then
        AddWrapped(tooltip, "Empty socket. The socket bonus is not in the score.", 0.75, 0.75, 0.75)
    end
    if link then
        AddPin(tooltip, result)
        AddBagBest(tooltip, result)
    end
    if ShiftDown() then
        AddBreakdown(tooltip, result)
    end
end

local function Header(result)
    local text = "Forever Upgrade"
    if result.phaseLabel then
        text = text .. " - " .. result.phaseLabel
    end
    if result.custom then
        text = text .. " - custom"
    end
    return text
end

local function ActiveLabel(result)
    local label = result.specLabel or "Spec"
    if result.lowConfidence then
        label = label .. "?"
    end
    return label
end

-- The client rebuilds item tooltips shortly after they open (TOOLTIP_DATA_UPDATE)
-- and that clears every line an addon appended. A later pass has to add the
-- comparison again. Trust the line only while it is still on screen.
local function HasUpgradeLine(tooltip)
    local count = LineCount(tooltip)
    if not count then
        return false
    end
    for i = count, 1, -1 do
        local text = LineString(tooltip, i)
        if text and text:sub(1, 15) == "Forever Upgrade" then
            return true
        end
    end
    return false
end

local function StillShown(tooltip, stamp)
    return tooltip._fuStamp == stamp and HasUpgradeLine(tooltip)
end

function ns.Annotate(tooltip, data, explicitLink)
    if not ns.ready or not ns.char or ns.char.enabled == false then
        return
    end
    if not IsAdvisorTooltip(tooltip) then
        return
    end
    local link, guid = TooltipItem(tooltip, data)
    -- Trainer recipes are spell tooltips. The crafted piece is passed in
    -- because GetItem has nothing to return.
    if type(explicitLink) == "string" and not ns.Secret(explicitLink) and explicitLink:find("item:", 1, true) then
        if type(link) ~= "string" or ns.Secret(link) or link:find("item:", 1, true) == nil then
            link = explicitLink
            guid = nil
        end
    end
    if not link then
        return
    end
    local shift = ShiftDown() and "s" or "n"
    local info = ns.GetSpecInfo()
    local stamp = table.concat({
        link,
        tostring(guid or ""),
        info.spec or "",
        info.phase or "",
        info.custom and "c" or "d",
        tostring(ns.cacheGen or 0),
        tostring(ns.bagGen or 0),
        tostring(ns.weakGen or 0),
        tostring(ns.char.pin or ""),
        shift,
    }, "|")
    if StillShown(tooltip, stamp) or StillShown(tooltip, stamp .. "|p") then
        return
    end

    local result = ns.Evaluate(link, guid)
    tooltip._fuShiftLine = nil
    tooltip._fuShiftText = nil
    tooltip._fuShiftFirst = nil
    tooltip._fuShiftLines = nil
    if result.verdict == "ignore" then
        tooltip._fuStamp = nil
        return
    end
    if result.verdict == "pending" then
        tooltip._fuStamp = stamp .. "|p"
        AddWrapped(tooltip, "Forever Upgrade - reading item...", 0.7, 0.7, 0.7)
        return
    end

    tooltip._fuStamp = stamp
    AddWrapped(tooltip, Header(result), 0.83, 0.69, 0.35)
    AddHealerLabel(tooltip, result)

    if result.verdict == "cannot" then
        AddWrapped(tooltip, result.reason or "Cannot equip.", 1, 0.35, 0.3)
        return
    end
    if result.levelLocked then
        AddWrapped(tooltip, result.reason or "Requires a higher level.", 1, 0.35, 0.3)
    end
    if result.verdict == "equipped" then
        AddWrapped(tooltip, "Equipped", 0.75, 0.75, 0.75)
        if ns.IsWeakPiece and ns.IsWeakPiece(link, guid) then
            AddWrapped(tooltip, "Helping the least right now.", 1, 0.62, 0.12)
        end
        AddGearSetLines(tooltip, link)
        AddNote(tooltip, result, link, guid)
        return
    end
    if result.verdict == "info" then
        AddGearSetLines(tooltip, link)
        AddNote(tooltip, result, link, guid)
        return
    end

    AddSpecLine(tooltip, ActiveLabel(result), result.verdict, result.score, result.equippedScore, result.healerHold)
    if not AddGearSetLines(tooltip, link) then
        AddOtherSpecs(tooltip, link, guid, result)
    end
    AddNote(tooltip, result, link, guid)
end

local function OnItem(tooltip, data, explicitLink)
    if not tooltip or tooltip._fuBusy then
        return
    end
    tooltip._fuBusy = true
    local ok, err = pcall(ns.Annotate, tooltip, data, explicitLink)
    tooltip._fuBusy = false
    if not ok and not ns.reported then
        ns.reported = true
        ns.Print("Tooltip error: " .. tostring(err))
    end
end

local function HookHide(tooltip)
    if not tooltip or tooltip._fuHooked then
        return
    end
    tooltip._fuHooked = true
    tooltip:HookScript("OnHide", function(self)
        self._fuStamp = nil
        self._fuRebuilding = nil
        self._fuShiftLine = nil
        self._fuShiftText = nil
        self._fuShiftFirst = nil
        self._fuShiftLines = nil
        self._fuTrainerIndex = nil
        self._fuTrainerLink = nil
    end)
end

-- Pawn writes its lines from hooksecurefunc on the Set* methods, after those
-- methods return, then calls Show() so the box includes the new text. Show
-- and ProcessInfo run inside Set*, before Pawn and the vendor lines, so
-- appending there leaves Forever Upgrade in the middle. These hooks are
-- registered one frame after PLAYER_LOGIN, after Pawn. AddLine stays on that
-- same call. Show() runs only when the tooltip is already visible.
local SETTERS = {
    "SetAuctionItem",
    "SetAuctionSellItem",
    "SetBagItem",
    "SetBuybackItem",
    "SetExistingSocketGem",
    "SetGuildBankItem",
    "SetHeirloomByItemID",
    "SetHyperlink",
    "SetInboxItem",
    "SetInventoryItem",
    "SetItemByID",
    "SetItemInteractionItem",
    "SetItemKey",
    "SetLootItem",
    "SetLootRollItem",
    "SetMerchantItem",
    "SetQuestItem",
    "SetQuestLogItem",
    "SetRecipeResultItem",
    "SetSendMailItem",
    "SetSocketGem",
    "SetTradePlayerItem",
    "SetTradeSkillItem",
    "SetTradeTargetItem",
    "SetTrainerService",
    "SetVoidDepositItem",
    "SetVoidItem",
    "SetVoidWithdrawalItem",
    "SetWeeklyReward",
}

local function IsItemLink(link)
    return type(link) == "string" and not ns.Secret(link) and link:find("item:", 1, true) ~= nil
end

-- The box is sized in OnShow. Lines added after that stay outside it until
-- Show() runs again. Only do that when the tooltip is already visible.
local function ResizeIfShown(tooltip)
    if not tooltip or tooltip._fuShowGuard or type(tooltip.Show) ~= "function" or type(tooltip.IsShown) ~= "function" then
        return
    end
    local ok, shown = pcall(tooltip.IsShown, tooltip)
    if not ok or not shown then
        return
    end
    tooltip._fuShowGuard = true
    pcall(tooltip.Show, tooltip)
    tooltip._fuShowGuard = false
end

local function AnnotateIfItem(tooltip, data)
    if not tooltip or tooltip._fuBusy or tooltip._fuShowGuard then
        return
    end
    if not IsAdvisorTooltip(tooltip) then
        return
    end
    tooltip._fuTrainerIndex = nil
    tooltip._fuTrainerLink = nil
    local link = TooltipItem(tooltip, data)
    if not IsItemLink(link) then
        return
    end
    local had = HasUpgradeLine(tooltip)
    OnItem(tooltip, data)
    if not had and HasUpgradeLine(tooltip) then
        ResizeIfShown(tooltip)
    end
end

-- The trainer row is a spell tooltip (SetTrainerService). GetItem stays empty,
-- so the crafted gear has to come from GetTrainerServiceItemLink. Class spells
-- and rank training have no item, and those rows stay unmarked.
local function TrainerItemLink(index)
    if type(index) ~= "number" or ns.Secret(index) or type(GetTrainerServiceItemLink) ~= "function" then
        return nil
    end
    local ok, link = pcall(GetTrainerServiceItemLink, index)
    if not ok or not IsItemLink(link) then
        return nil
    end
    return link
end

local function ClearTrainer(tooltip)
    tooltip._fuTrainerIndex = nil
    tooltip._fuTrainerLink = nil
end

local function AnnotateTrainer(tooltip, index)
    if not tooltip or tooltip._fuBusy or tooltip._fuShowGuard then
        return
    end
    if not IsAdvisorTooltip(tooltip) then
        return
    end
    local link = TrainerItemLink(index)
    if not link then
        ClearTrainer(tooltip)
        return
    end
    tooltip._fuTrainerIndex = index
    tooltip._fuTrainerLink = link
    local had = HasUpgradeLine(tooltip)
    OnItem(tooltip, nil, link)
    if not had and HasUpgradeLine(tooltip) then
        ResizeIfShown(tooltip)
    end
    -- Not gear, or the addon is off. Do not replay this spell tooltip later.
    if not HasUpgradeLine(tooltip) then
        ClearTrainer(tooltip)
    end
end

local function HookSetters(tooltip)
    if not tooltip or type(hooksecurefunc) ~= "function" then
        return false
    end
    local hooked = false
    local i
    for i = 1, #SETTERS do
        local method = SETTERS[i]
        if type(tooltip[method]) == "function" then
            if method == "SetTrainerService" then
                hooksecurefunc(tooltip, method, function(self, index)
                    AnnotateTrainer(self, index)
                end)
            else
                hooksecurefunc(tooltip, method, function(self)
                    AnnotateIfItem(self, nil)
                end)
            end
            hooked = true
        end
    end
    if hooked then
        HookHide(tooltip)
    end
    return hooked
end

-- RareScanner adds its own lines after SetHyperlink returns, and the final
-- Show can drop lines that were appended inside the setter. One frame later
-- the drop chance is already on the tooltip, so a missing comparison can be
-- added without rebuilding the item.
local function ReapplyRareTip(tooltip)
    if not tooltip or not tooltip._fuRareTip or tooltip._fuBusy or tooltip._fuShowGuard or tooltip._fuRebuilding then
        return
    end
    if not tooltip.IsShown then
        return
    end
    local ok, shown = pcall(tooltip.IsShown, tooltip)
    if not ok or not shown or HasUpgradeLine(tooltip) then
        return
    end
    AnnotateIfItem(tooltip, nil)
end

local function HookRareTip(tooltip)
    if not tooltip or advisorSeen[tooltip] or type(hooksecurefunc) ~= "function" then
        return
    end
    if not HookSetters(tooltip) then
        return
    end
    TrackTooltip(tooltip, true)
    if not C_Timer or not C_Timer.After or type(tooltip.SetHyperlink) ~= "function" then
        return
    end
    hooksecurefunc(tooltip, "SetHyperlink", function(self)
        C_Timer.After(0, function()
            ReapplyRareTip(self)
        end)
    end)
end

local function HookNamedRareTips()
    for name in pairs(RARE_TIP_NAMES) do
        HookRareTip(_G[name])
    end
end

local hooksInstalled = false

local function InstallTooltipHooks()
    if hooksInstalled then
        return
    end
    hooksInstalled = true
    TrackTooltip(GameTooltip, false)
    TrackTooltip(ItemRefTooltip, false)
    local game = HookSetters(GameTooltip)
    local ref = HookSetters(ItemRefTooltip)
    HookNamedRareTips()
    if type(hooksecurefunc) == "function" then
        hooksecurefunc("CreateFrame", function(_, name)
            if type(name) == "string" and RARE_TIP_NAMES[name] then
                HookRareTip(_G[name])
            end
        end)
    end
    if C_TradeSkillUI and type(C_TradeSkillUI.SetTooltipRecipeResultItem) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc(C_TradeSkillUI, "SetTooltipRecipeResultItem", function()
            AnnotateIfItem(GameTooltip, nil)
        end)
        game = true
    end
    ns.tooltipOK = (game or ref) and true or false
end

local prevLogin = ns.handlers.PLAYER_LOGIN
ns.On("PLAYER_LOGIN", function(...)
    if prevLogin then
        prevLogin(...)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, InstallTooltipHooks)
    else
        InstallTooltipHooks()
    end
end)

-- RefreshData rebuilds the tooltip from addon code. On this client that
-- drops the frame until the mouse leaves and comes back. Replay the secure
-- setter for equipment and item-load updates, and never call RefreshData.
-- Shift does not come through here.
local function IsItemTooltip(tooltip)
    if not tooltip or not tooltip.GetPrimaryTooltipData or not Enum or not Enum.TooltipDataType then
        return false
    end
    local ok, isItem = pcall(function()
        local data = tooltip:GetPrimaryTooltipData()
        if type(data) ~= "table" then
            return false
        end
        local tooltipType = data.type
        if tooltipType == nil or ns.Secret(tooltipType) then
            return false
        end
        return tooltipType == Enum.TooltipDataType.Item
    end)
    return ok and isItem or false
end

local function ReshowItem(tooltip)
    if not tooltip.GetPrimaryTooltipInfo then
        return false
    end
    local ok, info = pcall(tooltip.GetPrimaryTooltipInfo, tooltip)
    if not ok or type(info) ~= "table" then
        return false
    end
    local getterName = info.getterName
    if type(getterName) ~= "string" or ns.Secret(getterName) or getterName:sub(1, 3) ~= "Get" then
        return false
    end
    local setter = tooltip["Set" .. getterName:sub(4)]
    if type(setter) ~= "function" then
        return false
    end
    local args = info.getterArgs
    if type(args) ~= "table" then
        return pcall(setter, tooltip)
    end
    if SafeUnpack then
        return pcall(setter, tooltip, SafeUnpack(args))
    end
    local count = args.n
    if type(count) ~= "number" or ns.Secret(count) then
        count = #args
    end
    return pcall(setter, tooltip, unpack(args, 1, count))
end

local function Rerender(tooltip)
    if not tooltip or not tooltip.IsShown or not tooltip:IsShown() then
        return
    end
    if tooltip._fuRebuilding then
        return
    end
    if IsItemTooltip(tooltip) then
        ClearTrainer(tooltip)
        tooltip._fuStamp = nil
        tooltip._fuRebuilding = true
        local ok, refreshed = pcall(ReshowItem, tooltip)
        tooltip._fuRebuilding = false
        if ok and refreshed then
            return
        end
    end
    -- A trainer recipe stays a spell tooltip after the item loads. Replay the
    -- service so the pending line can become the real comparison.
    local trainerIndex = tooltip._fuTrainerIndex
    if type(trainerIndex) == "number" and not ns.Secret(trainerIndex) and type(tooltip.SetTrainerService) == "function" then
        local keep = true
        if tooltip.GetPrimaryTooltipInfo then
            local infoOk, info = pcall(tooltip.GetPrimaryTooltipInfo, tooltip)
            local getterName = infoOk and type(info) == "table" and info.getterName
            if type(getterName) == "string" and not ns.Secret(getterName) and getterName ~= "GetTrainerService" then
                keep = false
            end
        end
        if not keep then
            ClearTrainer(tooltip)
        else
            tooltip._fuStamp = nil
            tooltip._fuRebuilding = true
            pcall(tooltip.SetTrainerService, tooltip, trainerIndex)
            tooltip._fuRebuilding = false
            return
        end
    end
    -- No tooltip-data accessor. Re-set the item when this tooltip is already
    -- showing gear, so equipment updates redraw.
    if not tooltip.GetItem or not tooltip.SetHyperlink then
        return
    end
    local ok, _, itemLink = pcall(tooltip.GetItem, tooltip)
    if not ok or type(itemLink) ~= "string" or ns.Secret(itemLink) then
        return
    end
    tooltip._fuStamp = nil
    tooltip._fuRebuilding = true
    pcall(tooltip.SetHyperlink, tooltip, itemLink)
    tooltip._fuRebuilding = false
end

local READING_LINE = "Forever Upgrade - reading item..."

local function HideTooltipLine(tooltip, index)
    local name = tooltip.GetName and tooltip:GetName()
    if type(name) ~= "string" then
        return
    end
    local left = _G[name .. "TextLeft" .. index]
    if left then
        if left.SetText then
            left:SetText("")
        end
        if left.Hide then
            left:Hide()
        end
    end
    local right = _G[name .. "TextRight" .. index]
    if right then
        if right.SetText then
            right:SetText("")
        end
        if right.Hide then
            right:Hide()
        end
    end
end

local function HideReadingLine(tooltip)
    local count = LineCount(tooltip)
    if not count then
        return
    end
    local i
    for i = count, 1, -1 do
        if LineString(tooltip, i) == READING_LINE then
            HideTooltipLine(tooltip, i)
            return
        end
    end
end

local function RefreshRareTip(tooltip)
    if not tooltip or not tooltip._fuRareTip or tooltip._fuBusy or tooltip._fuShowGuard or tooltip._fuRebuilding then
        return
    end
    if not tooltip.IsShown then
        return
    end
    local shownOk, shown = pcall(tooltip.IsShown, tooltip)
    if not shownOk or not shown then
        return
    end
    local link = TooltipItem(tooltip, nil)
    if not IsItemLink(link) then
        return
    end
    local reading = type(tooltip._fuStamp) == "string" and tooltip._fuStamp:find("|p", 1, true) ~= nil
    if HasUpgradeLine(tooltip) and not reading then
        return
    end
    if reading then
        HideReadingLine(tooltip)
        tooltip._fuStamp = nil
    end
    local had = HasUpgradeLine(tooltip)
    OnItem(tooltip, nil)
    if HasUpgradeLine(tooltip) and (not had or reading) then
        ResizeIfShown(tooltip)
    end
end

function ns.RefreshTooltip()
    Rerender(GameTooltip)
    Rerender(ItemRefTooltip)
    local i
    for i = 1, #advisorList do
        RefreshRareTip(advisorList[i])
    end
end

function ns.DebugTooltip()
    local link = TooltipItem(GameTooltip, nil)
    if not link then
        link = ShownRareLink()
    end
    if not link and ItemRefTooltip and ItemRefTooltip:IsShown() then
        link = TooltipItem(ItemRefTooltip, nil)
    end
    if not link then
        ns.Print("Hover an item, then run /fu debug.")
        return
    end
    local parsed = ns.ParseItem(link)
    local bits = {}
    for key, value in pairs(parsed.stats) do
        if type(value) == "number" then
            bits[#bits + 1] = key .. "=" .. ns.FormatNum(value)
        end
    end
    table.sort(bits)
    ns.Print(link)
    ns.Print(#bits > 0 and table.concat(bits, ", ") or "No stats parsed.")
    if not parsed.flags.complete then
        ns.Print("Item data is not fully loaded yet.")
    end
    if parsed.flags.cannot then
        ns.Print(parsed.flags.reason or "Marked as not equippable.")
    end
end

local function ShiftLines(tooltip)
    local first = tooltip._fuShiftFirst
    local lines = tooltip._fuShiftLines
    if type(first) ~= "number" or type(lines) ~= "table" or #lines == 0 then
        return nil
    end
    return first, lines
end

local function ShiftLinesShown(tooltip)
    local first, lines = ShiftLines(tooltip)
    if not first then
        return false
    end
    for i = 1, #lines do
        local row = RowAt(tooltip, first + i - 1)
        if not row or not row.GetText or not row.IsShown then
            return false
        end
        local textOk, text = pcall(row.GetText, row)
        local shownOk, rowShown = pcall(row.IsShown, row)
        if not textOk or not shownOk or not rowShown or text ~= lines[i] then
            return false
        end
    end
    return true
end

local function PaintShiftLines(tooltip, show)
    local first, lines = ShiftLines(tooltip)
    if not first then
        return false
    end
    for i = 1, #lines do
        local row = RowAt(tooltip, first + i - 1)
        if not row or not row.SetText then
            return false
        end
        if show then
            row:SetText(lines[i])
            if row.Show then
                row:Show()
            end
        else
            row:SetText("")
            if row.Hide then
                row:Hide()
            end
        end
    end
    return true
end

-- Rebuilding the item on Shift hides the tooltip until the cursor leaves
-- and comes back. The breakdown lines are edited in place.
local function ApplyShift(tooltip)
    if not tooltip or tooltip._fuBusy or tooltip._fuShowGuard or not tooltip.IsShown then
        return
    end
    local ok, shown = pcall(tooltip.IsShown, tooltip)
    if not ok or not shown or not HasUpgradeLine(tooltip) then
        return
    end
    if ShiftDown() then
        if ShiftLinesShown(tooltip) then
            return
        end
        if PaintShiftLines(tooltip, true) then
            ResizeIfShown(tooltip)
            return
        end
        local link = TooltipItem(tooltip, nil)
        if not IsItemLink(link) then
            link = tooltip._fuTrainerLink
        end
        if not IsItemLink(link) then
            return
        end
        local result = ns.Evaluate(link)
        if result and AddBreakdown(tooltip, result) then
            ResizeIfShown(tooltip)
        end
        return
    end
    if not ShiftLinesShown(tooltip) then
        return
    end
    if PaintShiftLines(tooltip, false) then
        ResizeIfShown(tooltip)
    end
end

ns.On("MODIFIER_STATE_CHANGED", function(key)
    if ns.Secret(key) then
        return
    end
    if key == "LSHIFT" or key == "RSHIFT" then
        local i
        for i = 1, #advisorList do
            ApplyShift(advisorList[i])
        end
    end
end)
