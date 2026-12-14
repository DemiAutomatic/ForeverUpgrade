local addonName, ns = ...

ns.addonName = addonName
ns.cacheGen = 1
ns.ready = false
ns.handlers = {}

function ns.Secret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) or false
end

function ns.IsFiniteNumber(value)
    return type(value) == "number" and not ns.Secret(value)
        and value == value and value > -math.huge and value < math.huge
end

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cffd4b15aForever Upgrade|r  " .. tostring(msg))
    end
end

function ns.Copy(src)
    local out = {}
    if src then
        for key, value in pairs(src) do
            out[key] = value
        end
    end
    return out
end

function ns.FormatNum(n)
    if type(n) ~= "number" then
        return "0"
    end
    local text = string.format("%.2f", n)
    text = text:gsub("(%..-)0+$", "%1")
    text = text:gsub("%.$", "")
    if text == "-0" then
        text = "0"
    end
    return text
end

function ns.FormatScore(n)
    if type(n) ~= "number" then
        return "0"
    end
    local text = string.format("%.1f", n)
    text = text:gsub("%.0$", "")
    if text == "-0" then
        text = "0"
    end
    return text
end

function ns.Changed()
    ns.cacheGen = (ns.cacheGen or 0) + 1
    if ns.InvalidateScores then
        ns.InvalidateScores()
    end
    if ns.RefreshOptions then
        ns.RefreshOptions()
    end
    if ns.RefreshTooltip then
        ns.RefreshTooltip()
    end
    if ns.RefreshAdvisors then
        ns.RefreshAdvisors()
    end
end

function ns.InitDB()
    if type(ForeverUpgradeDB) ~= "table" then
        ForeverUpgradeDB = {}
    end
    if type(ForeverUpgradeCharDB) ~= "table" then
        ForeverUpgradeCharDB = {}
    end
    ns.db = ForeverUpgradeDB
    ns.char = ForeverUpgradeCharDB
    local char = ns.char
    if char.enabled == nil then
        char.enabled = true
    end
    if type(char.custom) ~= "table" then
        char.custom = {}
    end
    if type(char.customOn) ~= "table" then
        char.customOn = {}
    end
    if type(char.customSpecs) ~= "table" then
        char.customSpecs = {}
    end
    if type(char.margin) ~= "number" then
        char.margin = 0.5
    end
    if char.bagAdvisor == nil then
        char.bagAdvisor = true
    end
    if char.lootAdvisor == nil then
        char.lootAdvisor = true
    end
    if char.questAdvisor == nil then
        char.questAdvisor = true
    end
    if char.otherSpecs == nil then
        char.otherSpecs = true
    end
    if type(char.window) ~= "table" then
        char.window = {}
    end
    if not ns.IsFiniteNumber(char.ahBudget) or char.ahBudget < 0 then
        char.ahBudget = 50 * 10000
    end
    if char.ahValue == nil then
        char.ahValue = true
    end
    if char.ahTotal == nil then
        char.ahTotal = false
    end
    if type(char.gearSets) ~= "table" then
        char.gearSets = {}
    end
    if type(char.gearSetMemory) ~= "table" then
        char.gearSetMemory = {}
    end
    if char.gearSetFollow == nil then
        char.gearSetFollow = true
    end
    if ns.MigrateCustom then
        ns.MigrateCustom()
    end
    ns.ready = true
    if ns.RefreshMinimap then ns.RefreshMinimap() end
end

function ns.ClassFile()
    if type(UnitClass) ~= "function" then
        return nil
    end
    local _, classFile = UnitClass("player")
    if type(classFile) ~= "string" or ns.Secret(classFile) then
        return nil
    end
    return classFile
end

function ns.PlayerLevel()
    if type(UnitLevel) ~= "function" then
        return nil
    end
    local level = UnitLevel("player")
    if type(level) ~= "number" or ns.Secret(level) then
        return nil
    end
    return level
end

local events = CreateFrame("Frame")
ns.events = events
events:SetScript("OnEvent", function(_, event, ...)
    local handler = ns.handlers[event]
    if handler then
        handler(...)
    end
end)

function ns.On(event, handler)
    ns.handlers[event] = handler
    pcall(events.RegisterEvent, events, event)
end

function ForeverUpgrade_OnCompartmentClick()
    if ns.ToggleOptions then
        ns.ToggleOptions()
    end
end

local function SlashHelp()
    ns.Print("Hover gear for an upgrade line. Hold Shift for the stat breakdown.")
    ns.Print("The character sheet marks the equipped piece helping the least.")
    ns.Print("/fu  opens weights.  /fu spec fury  or  /fu auto")
    ns.Print("/fu spec add Frost/Fire from frost.  /fu spec rename.  /fu spec remove")
    ns.Print("/fu phase leveling,  /fu phase max,  or  /fu phase auto")
    ns.Print("/fu weight hit 16   /fu import str=1,hit=16   /fu export")
    ns.Print("/fu reset   /fu on   /fu off   /fu list   /fu debug")
    ns.Print("/fu pin compares the hovered item with the next one.  /fu pin clear")
    ns.Print("/fu ah  opens the auction scan.  /fu scan  starts it.  /fu ah budget 50")
    ns.Print("/fu minimap  hides or shows the minimap button.")
    ns.Print("/fu bags  reports bag-arrow status and refreshes visible bags.")
end

function ns.Slash(msg)
    if not ns.ready then
        ns.Print("Still loading. Enter the world, then try again.")
        return
    end
    msg = msg or ""
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    rest = rest or ""

    if cmd == "" or cmd == "show" or cmd == "options" or cmd == "config" then
        if ns.ToggleOptions then
            ns.ToggleOptions()
        end
        return
    end
    if cmd == "help" then
        SlashHelp()
        return
    end
    if cmd == "bags" then
        if ns.DebugBags then ns.DebugBags() end
        return
    end
    if cmd == "minimap" then
        ns.char.minimapHidden = not ns.char.minimapHidden
        if ns.RefreshMinimap then ns.RefreshMinimap() end
        ns.Print(ns.char.minimapHidden and "Minimap button hidden. /fu minimap shows it again." or "Minimap button shown.")
        return
    end
    if cmd == "on" then
        ns.char.enabled = true
        ns.Changed()
        ns.Print("Upgrade lines are on.")
        return
    end
    if cmd == "off" then
        ns.char.enabled = false
        ns.Changed()
        ns.Print("Upgrade lines are off.")
        return
    end
    if cmd == "phase" or cmd == "mode" then
        local name = rest:lower()
        if name == "" or name == "auto" then
            ns.SetPhase(nil)
        elseif name == "leveling" or name == "level" or name == "lv" then
            ns.SetPhase("leveling")
        elseif name == "max" or name == "60" or name == "cap" then
            ns.SetPhase("max")
        else
            ns.Print("Usage: /fu phase auto, /fu phase leveling, or /fu phase max.")
            return
        end
        local info = ns.GetSpecInfo()
        ns.Print(info.summary or "Weights updated.")
        return
    end
    if cmd == "auto" then
        ns.SetManualSpec(nil)
        local info = ns.GetSpecInfo()
        ns.Print(info.summary or "Spec set to automatic.")
        return
    end
    if cmd == "spec" then
        local class = ns.ClassFile()
        local sub, more = rest:match("^(%S+)%s*(.-)$")
        sub = (sub or ""):lower()
        more = more or ""
        if sub == "add" or sub == "new" then
            if more == "" then
                if ns.ShowNewSpec then
                    ns.ShowNewSpec()
                else
                    ns.Print("Usage: /fu spec add Frost/Fire from frost")
                end
                return
            end
            local name, baseName = more:match("^(.-)%s+[Ff][Rr][Oo][Mm]%s+(%S+)$")
            if not name or name == "" then
                name = more
            end
            local base = baseName and ns.MatchSpecName(class, baseName) or nil
            local id, err = ns.AddCustomSpec(name, base)
            if not id then
                ns.Print(err or "Could not add that spec.")
                return
            end
            ns.SetManualSpec(id)
            local info = ns.GetSpecInfo()
            ns.Print("Added " .. (info.label or name) .. ". Its weights start from " .. ns.SpecLabel(ns.CustomSpecBase(class, id)) .. ". " .. (info.summary or ""))
            return
        end
        if sub == "rename" then
            if more == "" then
                ns.Print("Usage: /fu spec rename Shockadin")
                return
            end
            local ok, err = ns.RenameCustomSpec(ns.GetSpec(), more)
            if not ok then
                ns.Print(err or "Could not rename that spec.")
                return
            end
            ns.Print("Spec renamed. " .. (ns.GetSpecInfo().summary or ""))
            return
        end
        if sub == "remove" or sub == "delete" then
            local target = ns.GetSpec()
            if more ~= "" then
                target = ns.MatchSpecName(class, more) or target
            end
            local removed, err = ns.RemoveCustomSpec(target)
            if not removed then
                ns.Print(err or "Could not remove that spec.")
                return
            end
            ns.Print(removed .. " removed. " .. (ns.GetSpecInfo().summary or ""))
            return
        end
        local name = rest:lower()
        if name == "" or name == "auto" then
            ns.SetManualSpec(nil)
        else
            local spec = ns.MatchSpecName(class, rest) or ns.SPEC_ALIAS[name]
            if not spec or not ns.SpecAllowed(class, spec) then
                ns.Print("Unknown spec for this class. Try /fu spec arms, /fu spec add Frost/Fire from frost, or /fu auto.")
                return
            end
            ns.SetManualSpec(spec)
        end
        local info = ns.GetSpecInfo()
        ns.Print(info.summary or "Spec updated.")
        return
    end
    if cmd == "margin" then
        ns.Print("Any higher score counts as an upgrade. /fu margin is no longer used.")
        return
    end
    if cmd == "reset" then
        if ns.ResetCustom then
            ns.ResetCustom()
            ns.Print("Custom weights cleared for this phase. Built-in weights are active.")
        end
        return
    end
    if cmd == "list" then
        local info = ns.GetSpecInfo()
        local weights = ns.MergedWeights()
        ns.Print((info.summary or "Weights") .. (info.custom and " Custom weights:" or " Built-in weights:"))
        local bits = {}
        for i = 1, #ns.STAT_GROUPS do
            local group = ns.STAT_GROUPS[i]
            for r = 1, #group.stats do
                local stat = group.stats[r]
                local value = weights[stat.key]
                if type(value) == "number" and value ~= 0 then
                    bits[#bits + 1] = stat.key .. "=" .. ns.FormatNum(value)
                end
            end
        end
        if #bits == 0 then
            ns.Print("No non-zero weights.")
        else
            ns.Print(table.concat(bits, ", "))
        end
        return
    end
    if cmd == "export" then
        if ns.ExportWeights then
            ns.Print(ns.ExportWeights())
        end
        return
    end
    if cmd == "import" then
        if ns.ImportWeights then
            local count, skipped = ns.ImportWeights(rest)
            ns.Print("Imported " .. tostring(count) .. " weights." .. (skipped > 0 and (" Skipped " .. skipped .. ".") or ""))
        end
        return
    end
    if cmd == "weight" or cmd == "w" then
        local statName, numberText = rest:match("^(%S+)%s+([%+%-]?%d+[%d%.,]*)$")
        if not statName then
            ns.Print("Usage: /fu weight hit 16")
            return
        end
        local key = ns.CanonStat(statName)
        local number = tonumber((numberText:gsub(",", ".")))
        if not key or not ns.IsFiniteNumber(number) then
            ns.Print("Unknown stat. Example keys: str, agi, hit, crit, sp, heal, dps2h, dpsMH, speedOH.")
            return
        end
        ns.SetWeight(key, number)
        ns.Print(key .. " set to " .. ns.FormatNum(number) .. " for this phase.")
        return
    end
    if cmd == "pin" then
        if rest == "clear" or rest == "none" or rest == "off" then
            ns.char.pin = nil
            ns.Changed()
            ns.Print("Pinned item cleared.")
            return
        end
        local link = ns.HoveredLink and ns.HoveredLink()
        if type(link) ~= "string" then
            ns.Print("Hover an item, then /fu pin. /fu pin clear removes it.")
            return
        end
        ns.char.pin = link
        ns.Changed()
        local name = link:match("%[(.-)%]") or "that item"
        ns.Print("Pinned " .. name .. ". Hover another item of the same slot to compare.")
        return
    end
    if cmd == "scan" then
        if ns.StartAuctionScan then
            ns.StartAuctionScan(rest == "force" or rest == "now")
        end
        return
    end
    if cmd == "ah" or cmd == "auction" then
        local sub, arg = rest:match("^(%S*)%s*(.-)$")
        sub = (sub or ""):lower()
        arg = arg or ""
        if sub == "scan" then
            if ns.StartAuctionScan then
                ns.StartAuctionScan(arg == "force" or arg == "now")
            end
            return
        end
        if sub == "budget" or sub == "gold" then
            local text = arg:lower():gsub(",", "."):gsub("%s+", ""):gsub("gold$", ""):gsub("g$", "")
            local gold = tonumber(text)
            if not ns.IsFiniteNumber(gold) or not ns.IsFiniteNumber(gold * 10000) or gold < 0 or not ns.SetAuctionBudget then
                ns.Print("Usage: /fu ah budget 50")
                return
            end
            ns.SetAuctionBudget(math.floor(gold * 10000 + 0.5))
            if ns.ShowAuction then
                ns.ShowAuction()
            end
            ns.Print("Auction budget is " .. text .. " gold. 0 means no limit.")
            return
        end
        if ns.ToggleAuction then
            ns.ToggleAuction()
        end
        return
    end
    if cmd == "debug" then
        if ns.DebugTooltip then
            ns.DebugTooltip()
        end
        return
    end
    SlashHelp()
end

SLASH_FOREVERUPGRADE1 = "/fu"
SLASH_FOREVERUPGRADE2 = "/foreverupgrade"
SlashCmdList.FOREVERUPGRADE = function(msg)
    ns.Slash(msg)
end

ns.On("ADDON_LOADED", function(loaded)
    if loaded ~= addonName then
        return
    end
    ns.InitDB()
    ns.events:UnregisterEvent("ADDON_LOADED")
end)
