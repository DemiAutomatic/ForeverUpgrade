local _, ns = ...

-- Passive racials that change an item comparison.
-- Flat crit, hit, and haste are the same on every piece, so they are left out.
-- On-use racials are left out too. This client has no weapon-skill racials.

local FACTOR = {
    Human = { spi = 1.10 },
    Tauren = { sta = 1.05, health = 1.05 },
}

-- Hit on these rows is physical. Caster rows use the same key for spell hit.
local MELEE = {
    WARRIOR = { arms = true, fury = true, protection = true },
    PALADIN = { protection = true, retribution = true },
    ROGUE = { assassination = true, combat = true, subtlety = true },
    SHAMAN = { enhancement = true },
    DRUID = { feral = true, feraltank = true },
}

local HUNTER = {
    beastmastery = true, marksmanship = true, survival = true,
}

-- Against a mob 3 levels up, with weapon skill at the level cap:
-- miss falls from 8% to 6% and the extra 1% hit suppression drops, so the
-- hit cap falls by 3%. Melee dodge falls from 6.5% to 6%. Ranged is not dodged.
-- Glancing stays 40% of white swings, and those swings go from 65% damage to 85%.
-- Skill above the level cap does not add crit against a higher-level mob.
-- The connect percents are priced with the level-60 hit weight, then multiplied
-- by level/60. That weight is 1% of a level-60 character's damage, so a level-8
-- sword must not collect the full price. Glancing is already 8% of this weapon.
local MELEE_CONNECT = 3.5
local RANGED_HIT = 3
local GLANCE = 0.08

local function LevelScale()
    local level = ns.PlayerLevel and ns.PlayerLevel()
    if type(level) ~= "number" then
        return 1
    end
    if level >= 60 then
        return 1
    end
    if level < 1 then
        return 0
    end
    return level / 60
end

function ns.RaceFile()
    if type(UnitRace) ~= "function" then
        return nil
    end
    local _, race = UnitRace("player")
    if type(race) ~= "string" or ns.Secret(race) then
        return nil
    end
    return race
end

function ns.RacialFactor(key)
    if type(key) ~= "string" then
        return nil
    end
    local race = ns.RaceFile()
    local row = race and FACTOR[race]
    local factor = row and row[key]
    if type(factor) ~= "number" or factor == 1 then
        return nil
    end
    return factor
end

local function WeightOf(weights, key)
    local value = ns.ResolveWeight(weights, key)
    if type(value) ~= "number" then
        return 0
    end
    return value
end

-- Value of `amount` weapon skill against a mob 3 levels up. Item bonuses here
-- are smaller than a full +5, and a +2 weapon is two fifths of that price.
-- Casters get nothing: their hit is spells.
function ns.WeaponSkillValue(weights, kind, dps, amount)
    if type(amount) ~= "number" or amount == 0 or type(kind) ~= "string" then
        return 0
    end
    local class = ns.ClassFile()
    local spec = ns.scoreSpec or (ns.GetSpec and ns.GetSpec())
    if not class or not spec then
        return 0
    end
    local weaponDps = type(dps) == "number" and dps or 0
    local scale = LevelScale()
    local perFive = 0
    if kind == "ranged" then
        if class ~= "HUNTER" or not HUNTER[spec] then
            return 0
        end
        perFive = RANGED_HIT * WeightOf(weights, "hit") * scale
    elseif kind == "mh" or kind == "2h" or kind == "oh" then
        local melee = MELEE[class]
        if not melee or not melee[spec] then
            return 0
        end
        local dpsKey = "dpsMH"
        if kind == "2h" then
            dpsKey = "dps2h"
        elseif kind == "oh" then
            dpsKey = "dpsOH"
        end
        local dpsWeight = WeightOf(weights, dpsKey)
        if kind == "oh" then
            perFive = weaponDps * dpsWeight * (MELEE_CONNECT / 100 + GLANCE)
        else
            perFive = MELEE_CONNECT * WeightOf(weights, "hit") * scale
            if class ~= "DRUID" then
                perFive = perFive + weaponDps * dpsWeight * GLANCE
            end
        end
    else
        return 0
    end
    return perFive * (amount / 5)
end
