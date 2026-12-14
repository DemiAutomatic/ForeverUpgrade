local _, ns = ...

-- One point of the main stat is about 1.
-- Each spec has two rows: leveling (below 60) and max (level 60).
-- A character follows its level unless /fu phase overrides it.
-- Hit and crit weights are per 1%. The launch client stores 10 hit or 14
-- crit for that same 1%, and parsing converts those points before the weight
-- is applied.
-- Weapon DPS is per point of DPS. Weapon speed is per second above 2.0,
-- so a negative off-hand speed weight favors a fast off-hand.
-- Agility is priced from the crit and dodge weights already in that row.
-- At 60, 20 agility is 1% crit for a warrior, paladin, shaman or druid,
-- and 53 agility is 1% for a hunter. Hunters also get 2 ranged AP per agility.
-- Checked against The Forever Era class tables (October 2026), Warcraft
-- Tavern's Forever stat guide, Wowhead's phase-1 cat weights, and ForeverDB's
-- level-30 arms sim. The 15 October 2026 beta notes change three rows.
-- Arcane intellect is 0.85 because Arcane Blast grants 15% of intellect as
-- spell damage per stack, and Arcane Wrath adds spell power equal to 5% of
-- maximum mana. Flat mana keeps its own weight, because it does not get the
-- Arcane Blast conversion. Retribution intellect in the level-60 row is
-- 0.20. Champion of the Light converts 60% of intellect into spell damage,
-- about 0.33 at that row's spell power, so 0.20 stays on the low side.
-- 12 Nov 2026 retune, from ForeverDB's level-60 PvE gear weights (client
-- 1.60.1.70888) and the 3 Nov Mental Dexterity change. Haste is per 1%.
-- Tank armor is per point of armor. Survival is melee. Protection paladin
-- spell power matches that gear list. These rows are not a full simulation.
-- 6 Dec 2026 check against the 1 Dec stamina hotfix and the 4-5 Dec class
-- pass. Flat health converts at 15 health per stamina. Rows retuned below:
-- Elemental mana, Enhancement Maelstrom, Protection seal speed, Assassination
-- Mutilate, and bear threat. A flat damage buff or nerf that does not reorder
-- stats is left alone.

ns.TREE_ORDER = {
    WARRIOR = { "arms", "fury", "protection" },
    PALADIN = { "holy", "protection", "retribution" },
    HUNTER = { "beastmastery", "marksmanship", "survival" },
    ROGUE = { "assassination", "combat", "subtlety" },
    PRIEST = { "discipline", "holy", "shadow" },
    SHAMAN = { "elemental", "enhancement", "restoration" },
    MAGE = { "arcane", "fire", "frost" },
    WARLOCK = { "affliction", "demonology", "destruction" },
    DRUID = { "balance", "feral", "restoration" },
}

ns.MAX_LEVEL = 60

ns.PHASE_LABEL = {
    leveling = "Leveling",
    max = "Level 60",
}

-- Below 60 the leveling row is on. At 60 the max row is on.
-- char.phase "leveling" or "max" overrides that.
function ns.WeightPhase()
    local choice = ns.char and ns.char.phase
    if choice == "leveling" or choice == "max" then
        return choice
    end
    local level = ns.PlayerLevel and ns.PlayerLevel()
    if type(level) == "number" and level >= ns.MAX_LEVEL then
        return "max"
    end
    return "leveling"
end

function ns.PhaseAuto()
    local choice = ns.char and ns.char.phase
    return choice ~= "leveling" and choice ~= "max"
end

local function IsStatMap(entry)
    if type(entry) ~= "table" then
        return false
    end
    if type(entry.leveling) == "table" or type(entry.max) == "table" then
        return false
    end
    for _, value in pairs(entry) do
        if type(value) == "number" then
            return true
        end
    end
    return false
end

-- Older saves stored one stat map per spec. Copy it onto both phases.
function ns.MigrateCustom()
    local char = ns.char
    if not char then
        return
    end
    if type(char.custom) == "table" then
        for _, specs in pairs(char.custom) do
            if type(specs) == "table" then
                for spec, entry in pairs(specs) do
                    if IsStatMap(entry) then
                        specs[spec] = { leveling = entry, max = ns.Copy(entry) }
                    end
                end
            end
        end
    end
    if type(char.customOn) == "table" then
        for _, specs in pairs(char.customOn) do
            if type(specs) == "table" then
                for spec, flag in pairs(specs) do
                    if type(flag) ~= "table" then
                        local on = flag and true or false
                        specs[spec] = { leveling = on, max = on }
                    end
                end
            end
        end
    end
end

ns.LEVELING = {
    WARRIOR = "arms",
    PALADIN = "retribution",
    HUNTER = "beastmastery",
    ROGUE = "combat",
    PRIEST = "shadow",
    SHAMAN = "enhancement",
    MAGE = "frost",
    WARLOCK = "affliction",
    DRUID = "feral",
}

ns.SPEC_LABEL = {
    arms = "Arms",
    fury = "Fury",
    protection = "Protection",
    holy = "Holy",
    retribution = "Retribution",
    beastmastery = "Beast Mastery",
    marksmanship = "Marksmanship",
    survival = "Survival",
    assassination = "Assassination",
    combat = "Combat",
    subtlety = "Subtlety",
    discipline = "Discipline",
    shadow = "Shadow",
    elemental = "Elemental",
    enhancement = "Enhancement",
    restoration = "Restoration",
    arcane = "Arcane",
    fire = "Fire",
    frost = "Frost",
    affliction = "Affliction",
    demonology = "Demonology",
    destruction = "Destruction",
    balance = "Balance",
    feral = "Feral",
    feraltank = "Feral Bear",
}

ns.SPEC_ALIAS = {
    arms = "arms",
    fury = "fury",
    prot = "protection",
    protection = "protection",
    holy = "holy",
    ret = "retribution",
    retribution = "retribution",
    bm = "beastmastery",
    beast = "beastmastery",
    beastmastery = "beastmastery",
    ["beast mastery"] = "beastmastery",
    mm = "marksmanship",
    marks = "marksmanship",
    marksmanship = "marksmanship",
    survival = "survival",
    surv = "survival",
    assassination = "assassination",
    assassin = "assassination",
    combat = "combat",
    subtlety = "subtlety",
    sub = "subtlety",
    disc = "discipline",
    discipline = "discipline",
    shadow = "shadow",
    elemental = "elemental",
    ele = "elemental",
    ["elemental combat"] = "elemental",
    enhancement = "enhancement",
    enh = "enhancement",
    resto = "restoration",
    restoration = "restoration",
    arcane = "arcane",
    fire = "fire",
    frost = "frost",
    affliction = "affliction",
    aff = "affliction",
    demonology = "demonology",
    demo = "demonology",
    destruction = "destruction",
    destro = "destruction",
    balance = "balance",
    boomkin = "balance",
    feral = "feral",
    cat = "feral",
    ["feral combat"] = "feral",
    bear = "feraltank",
    feraltank = "feraltank",
    ["feral tank"] = "feraltank",
    ["feral bear"] = "feraltank",
    guardian = "feraltank",
}

-- leveling is below 60. max is the level-60 list. Leveling orders follow
-- the Icy Veins Forever leveling pages through 20 Nov 2026. Enhancement
-- at 60 is the 13 Nov 2026 Mental Dexterity note.
-- Hit, crit, expertise, dodge, parry, block, and haste are per 1%.
ns.WEIGHTS = {
    WARRIOR = {
        arms = {
            leveling = {
                dps2h = 8, speed2h = 6, dpsMH = 3,
                hit = 12, expertise = 12, crit = 10,
                agi = 0.8, str = 0.75, ap = 0.4, sta = 0.2,
            },
            max = {
                dps2h = 6.5, speed2h = 8, dpsMH = 3,
                hit = 14, expertise = 14, crit = 12,
                str = 1, ap = 0.5, agi = 0.55, haste = 5, sta = 0.25,
            },
        },
        fury = {
            leveling = {
                dpsMH = 7, dpsOH = 3.5, dps2h = 5, speedMH = 2, speedOH = -4,
                hit = 12, expertise = 12,
                str = 1, ap = 0.5, agi = 0.55, crit = 9, sta = 0.2,
            },
            max = {
                dpsMH = 6, dpsOH = 3, dps2h = 4,
                hit = 16, expertise = 14, crit = 14,
                str = 1, ap = 0.5, agi = 0.55, haste = 6, sta = 0.25,
            },
        },
        -- Leveling: highest DPS, no speed bonus. Revenge and Shield Slam
        -- ignore weapon damage. Two-hand stays under main-hand so the shield
        -- stays on. Agility is 8/20 crit + 2/20 dodge + 2*0.03 armor.
        -- Level 60 offense is expertise, hit, agility, strength, stamina.
        -- Defense is stamina, armor, agility, avoidance, then defense.
        protection = {
            leveling = {
                dpsMH = 8, dps2h = 3,
                hit = 12, expertise = 12,
                str = 1, ap = 0.5,
                crit = 8, agi = 0.56,
                armor = 0.03, sta = 0.25, hp5 = 0.1,
                dodge = 2, parry = 2, block = 2, def = 0.35, blockValue = 0.15,
            },
            max = {
                expertise = 16, hit = 14,
                agi = 0.9, str = 0.75, ap = 0.38, crit = 8,
                sta = 1, armor = 0.06,
                parry = 7, dodge = 6, block = 3, def = 0.4, blockValue = 0.3,
                dpsMH = 2.5, dps2h = 1.5, hp5 = 0.1,
            },
        },
    },
    PALADIN = {
        -- Leveling: healing, intellect, MP5, crit, haste, spirit.
        -- Spell power is the damage-mode stat and stays under healing.
        -- Early weapon damage and hit still score. Expertise is not listed.
        holy = {
            leveling = {
                heal = 1, int = 0.7, mp5 = 0.55, crit = 4, haste = 3, spi = 0.22,
                sp = 0.5, sta = 0.12, hit = 3, dpsMH = 1.5, dps2h = 1.5,
            },
            max = {
                heal = 1, sp = 0.35, int = 0.65, spi = 0.5, mp5 = 1.1, crit = 4,
                haste = 3, sta = 0.15,
            },
        },
        -- Leveling: stamina, spell power, strength, block, hit, defense,
        -- armor, intellect, agility. A bear piece (strength and stamina)
        -- loses to the same points of spell power. Expertise is unlisted
        -- and stays under hit so it does not copy hit. Seal of Fury deals
        -- more with a faster one-hander; a 2 DPS upgrade still wins.
        -- Level 60 is one list: stamina, defense to 440, spell power,
        -- intellect, strength. Agility is avoided. Armor stays at 0.07 so a
        -- plate gap does not drown stamina. Two-hand stays under main-hand.
        -- 6 Dec 2026: Righteous Fury threat is 80% (was 33%). Seal damage
        -- is about 18% lower and the absorb is the whole hit (was half).
        -- Spell power stays third because that absorb replaced threat.
        -- Both phases keep the fast one-hander. At 60, 2 DPS still beats
        -- one second.
        protection = {
            leveling = {
                sta = 1, sp = 0.9, holyDmg = 0.75, str = 0.45, ap = 0.22,
                block = 4, blockValue = 0.2, hit = 3, expertise = 2,
                def = 0.2, armor = 0.03, int = 0.28, agi = 0.12,
                dpsMH = 3.5, dps2h = 1.5, speedMH = -6, crit = 2,
            },
            max = {
                sta = 1, def = 1.1, sp = 0.7, holyDmg = 0.55,
                int = 0.45, str = 0.35, ap = 0.3,
                block = 3, parry = 2, dodge = 2, blockValue = 0.15,
                armor = 0.07, hit = 3, crit = 2, mp5 = 0.4, agi = 0.12,
                dpsMH = 1.5, dps2h = 1, speedMH = -2,
            },
        },
        -- Unsealed Wrath, the first build on the page. Holy Shock wants more
        -- spell power, crit, and a fast two-hander. Either speed is fine, so
        -- speed is unweighted.
        retribution = {
            leveling = {
                dps2h = 7, dpsMH = 3, hit = 12, expertise = 12,
                sp = 0.75, holyDmg = 0.6, int = 0.55, crit = 6,
                str = 0.45, ap = 0.22, agi = 0.25, sta = 0.15,
            },
            max = {
                dps2h = 6.5, dpsMH = 2.5, hit = 14, expertise = 12,
                str = 1, ap = 0.5, sp = 0.55, holyDmg = 0.45,
                agi = 0.35, crit = 6, int = 0.2, sta = 0.2,
            },
        },
    },
    HUNTER = {
        -- Slow ranged weapon: damage per shot, not the highest DPS. Expertise
        -- stays 0 because a shot cannot be dodged or parried. Careful Aim puts
        -- intellect between agility and attack power, off the stacked list.
        beastmastery = {
            leveling = {
                dpsRanged = 7, speedRanged = 12, hit = 10, agi = 1, crit = 7,
                int = 0.55, spi = 0.2, sta = 0.12, rap = 0.35, ap = 0.2,
                expertise = 0, dpsMH = 0.3, dps2h = 0.3,
            },
            max = {
                dpsRanged = 6, speedRanged = 14, hit = 14, crit = 12, agi = 1.15,
                int = 0.55, rap = 0.42, ap = 0.3, sta = 0.15, expertise = 0,
                dpsMH = 0.4, dpsOH = 0.2, dps2h = 0.4,
            },
        },
        marksmanship = {
            leveling = {
                dpsRanged = 7, speedRanged = 12, hit = 10, agi = 1, crit = 7,
                int = 0.55, spi = 0.2, sta = 0.12, rap = 0.35, ap = 0.2,
                expertise = 0, dpsMH = 0.3, dps2h = 0.3,
            },
            max = {
                dpsRanged = 6, speedRanged = 14, hit = 14, crit = 13, agi = 1.15,
                int = 0.55, rap = 0.42, ap = 0.3, sta = 0.15, expertise = 0,
                dpsMH = 0.4, dpsOH = 0.2, dps2h = 0.4,
            },
        },
        -- Auto Shot is the bulk. Melee is also viable: slow bow, slow two-hand,
        -- or slow main-hand. Fast off-hand is the leveling dual-wield note.
        survival = {
            leveling = {
                dpsRanged = 7, speedRanged = 10, dpsMH = 6, dpsOH = 3, dps2h = 6,
                speedMH = 5, speed2h = 6, speedOH = -4,
                agi = 1, crit = 8, int = 0.5, spi = 0.2, sta = 0.12,
                str = 0.25, ap = 0.3, rap = 0.3, hit = 6, expertise = 4,
            },
            max = {
                dpsRanged = 6, speedRanged = 10, dpsMH = 5, dpsOH = 2.5, dps2h = 5,
                speedMH = 4, speed2h = 6,
                hit = 12, expertise = 8, crit = 12, agi = 1.05,
                ap = 0.4, rap = 0.35, str = 0.3, int = 0.45, sta = 0.15,
            },
        },
    },
    ROGUE = {
        -- Two daggers. A slower dagger is the higher top end, so speed is a
        -- small plus on both hands. 1 agility is 1 attack power; raw attack
        -- power has to be more than twice the agility to win.
        -- 6 Dec 2026: Mutilate is 100% weapon damage and 50% more against a
        -- poisoned target (was 90% and 20%). Weapon DPS and the slow-dagger
        -- plus both rise. Poison damage rose too, so the speed plus stays small.
        assassination = {
            leveling = {
                dpsMH = 7, dpsOH = 3.5, speedMH = 4.5, speedOH = 2.5,
                hit = 12, expertise = 12, agi = 1, crit = 8,
                str = 0.4, ap = 0.4, sta = 0.2,
            },
            max = {
                expertise = 16, hit = 15, agi = 1, ap = 0.45, str = 0.4,
                dpsMH = 5.5, dpsOH = 2.7, speedMH = 3.5, speedOH = 2.5,
                crit = 9, sta = 0.2,
            },
        },
        combat = {
            leveling = {
                dpsMH = 6, dpsOH = 3, speedMH = 8,
                hit = 12, expertise = 12, agi = 1, crit = 8,
                str = 0.4, ap = 0.4, sta = 0.22,
            },
            max = {
                expertise = 16, hit = 15, agi = 1, ap = 0.45, str = 0.4,
                dpsMH = 5, dpsOH = 2.5, crit = 9, sta = 0.2,
            },
        },
        -- Leveling attack power is 0.55 so more than twice the attack power
        -- beats one agility, matching the 4 Nov page. Max speed stays:
        -- 90 DPS at 2.8 beats 100 DPS at 1.9, about 11 times the DPS weight.
        -- Hemorrhage, Rupture, and Garrote rose together on 4-5 Dec 2026,
        -- so that ratio stays.
        subtlety = {
            leveling = {
                dpsMH = 6.5, dpsOH = 3, speedMH = 9, speedOH = 5,
                hit = 12, expertise = 12, agi = 1, ap = 0.55,
                crit = 4, str = 0.3, sta = 0.15,
            },
            max = {
                dpsMH = 3.5, dpsOH = 2, speedMH = 40, speedOH = 23,
                expertise = 15, hit = 14, agi = 1, ap = 0.45, str = 0.4,
                crit = 5, sta = 0.25,
            },
        },
    },
    PRIEST = {
        -- Leveling: healing, MP5, intellect, spirit, crit. Wands stay.
        discipline = {
            leveling = {
                heal = 1, sp = 0.25, mp5 = 0.75, int = 0.55, spi = 0.4, crit = 3,
                dpsRanged = 2.5, sta = 0.12,
            },
            max = {
                heal = 1, sp = 0.3, mp5 = 1.8, spi = 0.5, int = 0.4, crit = 4,
                sta = 0.2, dpsRanged = 0.4,
            },
        },
        -- Leveling: healing, MP5, spirit, intellect, crit. Wands stay.
        holy = {
            leveling = {
                heal = 1, sp = 0.25, mp5 = 0.75, spi = 0.55, int = 0.4, crit = 2,
                dpsRanged = 2.5, sta = 0.12,
            },
            max = {
                heal = 1, sp = 0.3, mp5 = 1.8, spi = 0.55, int = 0.4, crit = 4,
                sta = 0.15, dpsRanged = 0.4,
            },
        },
        -- Leveling: spell power, crit, a little hit, intellect, spirit,
        -- stamina, then MP5. Same-level fights need very little hit.
        -- Spell pierce is on the level-60 list and has no stat key.
        shadow = {
            leveling = {
                sp = 1, shadow = 0.9, crit = 6, hit = 4, int = 0.4, spi = 0.28,
                sta = 0.18, mp5 = 0.1, dpsRanged = 2.5,
            },
            max = {
                hit = 15, sp = 1, shadow = 0.9, crit = 9, spi = 0.35,
                int = 0.25, mp5 = 0.4, sta = 0.2, haste = 2, dpsRanged = 0.4,
            },
        },
    },
    SHAMAN = {
        -- Leveling: spell damage, crit, a little hit, intellect, MP5,
        -- spirit, stamina. Same-level fights do not need much hit.
        -- 6 Dec 2026: Call of Thunder halves the mana cost of Lightning Bolt
        -- and Chain Lightning. Intellect and MP5 drop. Intellect stays above
        -- MP5 on a real piece: 10 intellect beats 6 mana per 5.
        elemental = {
            leveling = {
                sp = 1, nature = 0.85, fire = 0.4, crit = 7, hit = 5,
                int = 0.4, mp5 = 0.2, spi = 0.12, sta = 0.12,
            },
            max = {
                sp = 1, nature = 0.9, fire = 0.35, hit = 14, crit = 11,
                int = 0.4, mp5 = 0.5, spi = 0.06, sta = 0.2, haste = 3,
            },
        },
        -- Mental Dexterity is 100% of intellect as attack power after the
        -- 13 Nov 2026 hotfix, so intellect stays under strength at 60.
        -- Speed 20 keeps a 3.3 two-hander unless the faster one is about 2 DPS higher.
        -- 6 Dec 2026: Maelstrom Weapon at 5/5 gives 9% spell hit and 15%
        -- Lightning Bolt damage per stack. Hit moves next to expertise.
        -- Spell hit on gear is worth less than melee hit. Haste sits just
        -- under crit, from the 22 Nov stat page.
        enhancement = {
            leveling = {
                dps2h = 8, dpsMH = 4, speed2h = 22,
                int = 1, str = 0.85, ap = 0.42, spi = 0.35, agi = 0.3, sta = 0.2,
                hit = 8, expertise = 8, spellHit = 4, sp = 0.3, nature = 0.25, crit = 6,
            },
            max = {
                dps2h = 7, dpsMH = 4, speed2h = 20,
                hit = 13, expertise = 12, spellHit = 8, str = 1, ap = 0.5, int = 0.75,
                sp = 0.45, nature = 0.35, agi = 0.3, crit = 6, haste = 5, sta = 0.25,
            },
        },
        -- Leveling: healing, crit, intellect, spirit, MP5, stamina.
        restoration = {
            leveling = {
                heal = 1, sp = 0.4, crit = 6, int = 0.55, spi = 0.4, mp5 = 0.32, sta = 0.12,
            },
            max = {
                heal = 1, sp = 0.35, crit = 8, int = 0.6, spi = 0.4, mp5 = 0.9,
                sta = 0.15, haste = 3,
            },
        },
    },
    MAGE = {
        -- Leveling: spell power, intellect, spirit, crit, stamina. Crit is
        -- a perk, so 1% loses to a handful of spirit. No hit on the page.
        -- School damage equals spell power. Haste is not three times hit.
        arcane = {
            leveling = {
                sp = 1, arcane = 1, frost = 0.3, int = 0.65, spi = 0.4,
                crit = 2, sta = 0.12, dpsRanged = 2.5, mp5 = 0.3,
            },
            max = {
                hit = 15, sp = 1, arcane = 1, frost = 0.35, crit = 10, int = 0.85,
                spi = 0.35, mp5 = 0.5, sta = 0.15, haste = 4, dpsRanged = 0.4,
            },
        },
        -- Leveling: spell power, crit whenever it shows up, intellect,
        -- spirit, stamina. 1% crit loses to 9 spell power. No hit on the page.
        fire = {
            leveling = {
                sp = 1, fire = 1, crit = 8, int = 0.4, spi = 0.3, sta = 0.12,
                dpsRanged = 2.2,
            },
            max = {
                hit = 15, sp = 1, fire = 1, crit = 12, int = 0.45, spi = 0.3,
                mp5 = 0.4, sta = 0.15, haste = 4, dpsRanged = 0.4,
            },
        },
        frost = {
            leveling = {
                hit = 12, sp = 1, frost = 0.85, crit = 9, spi = 0.4, int = 0.35,
                sta = 0.12, dpsRanged = 2.5,
            },
            max = {
                hit = 15, sp = 1, frost = 1, crit = 12, int = 0.4, mp5 = 0.9,
                spi = 0.25, sta = 0.2, haste = 3, dpsRanged = 0.5,
            },
        },
    },
    WARLOCK = {
        -- Leveling keeps general spell power first. A school sits under it
        -- because it also covers the other school. Crit stays under a real
        -- spell power piece. Affliction already has Suppression, so hit is
        -- last. Demonology and Destruction want a little hit before crit.
        -- Spell pierce has no stat key.
        affliction = {
            leveling = {
                sp = 1, shadow = 0.85, fire = 0.25, crit = 6, spi = 0.4,
                int = 0.3, sta = 0.3, hit = 2, dpsRanged = 2,
            },
            max = {
                hit = 14, sp = 1, shadow = 0.9, fire = 0.25, crit = 8, haste = 7,
                int = 0.4, spi = 0.15, sta = 0.2, dpsRanged = 0.3,
            },
        },
        demonology = {
            leveling = {
                sp = 1, shadow = 0.5, fire = 0.45, crit = 6, hit = 5,
                int = 0.4, sta = 0.4, spi = 0.25, dpsRanged = 2.2,
            },
            max = {
                hit = 14, sp = 1, shadow = 0.7, fire = 0.45, crit = 8, haste = 7,
                int = 0.45, sta = 0.3, spi = 0.15, dpsRanged = 0.3,
            },
        },
        destruction = {
            leveling = {
                sp = 1, fire = 0.9, shadow = 0.2, hit = 6, crit = 5,
                int = 0.35, sta = 0.3, spi = 0.2, dpsRanged = 2,
            },
            max = {
                hit = 14, sp = 1, fire = 0.85, shadow = 0.3, haste = 9, crit = 8,
                int = 0.35, spi = 0.1, sta = 0.2, dpsRanged = 0.3,
            },
        },
    },
    DRUID = {
        -- Leveling: intellect is common, spell power is the priority stat,
        -- then crit, haste, spirit, MP5. Hit is not on the page.
        balance = {
            leveling = {
                sp = 1, nature = 0.85, arcane = 0.65, int = 0.7, crit = 4,
                haste = 3, spi = 0.3, mp5 = 0.2, sta = 0.12,
            },
            max = {
                hit = 15, crit = 13, sp = 1, nature = 0.9, arcane = 0.75,
                int = 0.5, haste = 4, spi = 0.15, mp5 = 0.4, sta = 0.2,
            },
        },
        -- Cat form swing is fixed, so speed is unweighted. Crit and attack
        -- power are about as much as agility and strength.
        feral = {
            leveling = {
                dpsMH = 8, dps2h = 8, hit = 14, expertise = 12, crit = 12,
                agi = 0.8, str = 0.7, ap = 0.35, fap = 0.4, sta = 0.3,
            },
            max = {
                dpsMH = 7, dps2h = 7, expertise = 16, hit = 15,
                agi = 1.15, str = 1, ap = 0.5, fap = 0.55, crit = 10, sta = 0.25,
            },
        },
        -- Bear blends the threat list with armor, defense to 440, stamina,
        -- agility, and dodge. Armor is 0.10. Crushing blows cannot be removed.
        -- 6 Dec 2026: Lacerate's weapon damage per stack doubled, and the
        -- threat multipliers on Maul, Lacerate, and Primal Bite dropped.
        -- Weapon DPS is a little lower because each point of it makes less
        -- threat. The extra dodge and armor are talents, not gear weights.
        feraltank = {
            leveling = {
                dpsMH = 5.5, dps2h = 5.5, expertise = 13, hit = 12, crit = 10,
                agi = 0.85, str = 0.65, ap = 0.32, fap = 0.38, sta = 0.4,
                armor = 0.04, dodge = 2, def = 0.3,
            },
            max = {
                dpsMH = 3.5, dps2h = 3.5, expertise = 14, hit = 12,
                armor = 0.10, def = 1.1, sta = 1, agi = 0.9, dodge = 6,
                str = 0.6, ap = 0.3, fap = 0.35, crit = 8, int = 0.05,
            },
        },
        -- Leveling: spell power, healing, intellect, crit, haste, spirit, MP5.
        restoration = {
            leveling = {
                sp = 1, heal = 0.9, int = 0.6, crit = 4, haste = 3,
                spi = 0.28, mp5 = 0.2, sta = 0.12,
            },
            max = {
                heal = 1, sp = 0.3, int = 0.6, spi = 0.45, mp5 = 1, crit = 3.5,
                haste = 3, sta = 0.2,
            },
        },
    },
}

ns.STAT_GROUPS = {
    {
        title = "Attributes",
        stats = {
            { key = "str", label = "Strength", short = "Str" },
            { key = "agi", label = "Agility", short = "Agi" },
            { key = "sta", label = "Stamina", short = "Sta" },
            { key = "int", label = "Intellect", short = "Int" },
            { key = "spi", label = "Spirit", short = "Spi" },
            { key = "health", label = "Health (else Stamina / 15)", short = "Health" },
            { key = "mana", label = "Mana (else Intellect / 15)", short = "Mana" },
        },
    },
    {
        title = "Offense",
        stats = {
            { key = "ap", label = "Attack power", short = "AP" },
            { key = "rap", label = "Ranged attack power (else AP)", short = "RAP" },
            { key = "fap", label = "Feral attack power (else AP)", short = "FAP" },
            { key = "sp", label = "Spell power", short = "SP" },
            { key = "heal", label = "Healing", short = "Heal" },
            { key = "fire", label = "Fire damage", short = "Fire" },
            { key = "frost", label = "Frost damage", short = "Frost" },
            { key = "arcane", label = "Arcane damage", short = "Arcane" },
            { key = "nature", label = "Nature damage", short = "Nature" },
            { key = "shadow", label = "Shadow damage", short = "Shadow" },
            { key = "holyDmg", label = "Holy damage", short = "Holy" },
            { key = "hit", label = "Hit per 1%", short = "Hit" },
            { key = "expertise", label = "Expertise per 1% (else hit)", short = "Expertise" },
            { key = "crit", label = "Critical strike per 1%", short = "Crit" },
            { key = "spellHit", label = "Spell hit per 1% (else hit)", short = "Spell hit" },
            { key = "spellCrit", label = "Spell crit per 1% (else crit)", short = "Spell crit" },
            { key = "haste", label = "Haste per 1%", short = "Haste" },
            { key = "mp5", label = "Mana per 5 sec", short = "Mp5" },
            { key = "hp5", label = "Health per 5 sec", short = "Hp5" },
        },
    },
    {
        title = "Defense",
        stats = {
            { key = "armor", label = "Armor", short = "Armor" },
            { key = "def", label = "Defense", short = "Def" },
            { key = "dodge", label = "Dodge per 1%", short = "Dodge" },
            { key = "parry", label = "Parry per 1%", short = "Parry" },
            { key = "block", label = "Block chance per 1%", short = "Block" },
            { key = "blockValue", label = "Block value", short = "Block value" },
        },
    },
    {
        title = "Weapon",
        stats = {
            { key = "dps2h", label = "Two-hand DPS", short = "2H DPS" },
            { key = "dpsMH", label = "Main-hand DPS", short = "MH DPS" },
            { key = "dpsOH", label = "Off-hand DPS", short = "OH DPS" },
            { key = "dpsRanged", label = "Ranged DPS", short = "Ranged DPS" },
            { key = "speed2h", label = "Two-hand speed above 2.0", short = "2H speed" },
            { key = "speedMH", label = "Main-hand speed above 2.0", short = "MH speed" },
            { key = "speedOH", label = "Off-hand speed above 2.0", short = "OH speed" },
            { key = "speedRanged", label = "Ranged speed above 2.0", short = "Ranged speed" },
        },
    },
    {
        title = "Resistance",
        stats = {
            { key = "resFire", label = "Fire resistance", short = "Fire res" },
            { key = "resFrost", label = "Frost resistance", short = "Frost res" },
            { key = "resNature", label = "Nature resistance", short = "Nature res" },
            { key = "resShadow", label = "Shadow resistance", short = "Shadow res" },
            { key = "resArcane", label = "Arcane resistance", short = "Arcane res" },
        },
    },
}

ns.STAT_LABEL = {}
ns.STAT_INDEX = {}
for g = 1, #ns.STAT_GROUPS do
    local group = ns.STAT_GROUPS[g]
    for r = 1, #group.stats do
        local stat = group.stats[r]
        ns.STAT_LABEL[stat.key] = stat.short
        ns.STAT_INDEX[stat.key:lower()] = stat.key
    end
end

ns.STAT_ALIAS = {
    strength = "str",
    agility = "agi",
    stamina = "sta",
    intellect = "int",
    spirit = "spi",
    health = "health",
    mana = "mana",
    attackpower = "ap",
    ap = "ap",
    rap = "rap",
    fap = "fap",
    spellpower = "sp",
    sp = "sp",
    healing = "heal",
    heal = "heal",
    hit = "hit",
    crit = "crit",
    expertise = "expertise",
    spellhit = "spellHit",
    spellcrit = "spellCrit",
    haste = "haste",
    mp5 = "mp5",
    hp5 = "hp5",
    armor = "armor",
    defence = "def",
    defense = "def",
    dodge = "dodge",
    parry = "parry",
    block = "block",
    blockvalue = "blockValue",
    dps2h = "dps2h",
    dpsmh = "dpsMH",
    dpsoh = "dpsOH",
    dpsranged = "dpsRanged",
    speed2h = "speed2h",
    speedmh = "speedMH",
    speedoh = "speedOH",
    speedranged = "speedRanged",
    fire = "fire",
    frost = "frost",
    arcane = "arcane",
    nature = "nature",
    shadow = "shadow",
    holydmg = "holyDmg",
    holy = "holyDmg",
    resfire = "resFire",
    resfrost = "resFrost",
    resnature = "resNature",
    resshadow = "resShadow",
    resarcane = "resArcane",
}

function ns.CanonStat(name)
    if type(name) ~= "string" then
        return nil
    end
    local lower = name:lower()
    if ns.STAT_ALIAS[lower] then
        return ns.STAT_ALIAS[lower]
    end
    return ns.STAT_INDEX[lower]
end

local function RowForPhase(specRow, phase)
    if type(specRow) ~= "table" then
        return nil
    end
    if type(specRow[phase]) == "table" then
        return specRow[phase]
    end
    if type(specRow.leveling) == "table" or type(specRow.max) == "table" then
        return specRow.max or specRow.leveling
    end
    return specRow
end

function ns.DefaultWeights(class, spec, phase)
    local byClass = class and ns.WEIGHTS[class]
    if not byClass then
        return {}
    end
    phase = phase or ns.WeightPhase()
    if spec and byClass[spec] then
        return RowForPhase(byClass[spec], phase) or {}
    end
    -- A spec you add has no built-in row. Reset falls back to the spec it was copied from.
    local base = ns.CustomSpecBase and ns.CustomSpecBase(class, spec)
    if base and base ~= spec and byClass[base] then
        return RowForPhase(byClass[base], phase) or {}
    end
    local leveling = ns.LEVELING[class]
    if leveling and byClass[leveling] then
        return RowForPhase(byClass[leveling], phase) or {}
    end
    return {}
end

function ns.ResolveWeight(weights, key)
    if not weights then
        return nil
    end
    if weights[key] ~= nil then
        return weights[key]
    end
    if key == "rap" or key == "fap" then
        return weights.ap
    end
    if key == "spellHit" then
        return weights.hit
    end
    if key == "spellCrit" then
        return weights.crit
    end
    if key == "expertise" then
        local physical = (type(weights.str) == "number" and weights.str >= 0.4)
            or (type(weights.agi) == "number" and weights.agi >= 0.5)
        if physical then
            return weights.hit
        end
        return 0
    end
    -- 1 Dec 2026: 1 stamina is 15 health above 20 stamina. Flat health uses
    -- that ratio. Stamina point weights are not scaled, because armor and
    -- avoidance multiply the same larger pool.
    if key == "health" and weights.sta then
        return weights.sta / 15
    end
    if key == "mana" and weights.int then
        return weights.int / 15
    end
    -- Every spec wants some armor. Tanks set their own, higher, value.
    -- 0.005 keeps a cloth-to-leather jump visible without beating a real stat.
    if key == "armor" then
        return 0.005
    end
    return nil
end

function ns.UsingCustom(class, spec, phase)
    local char = ns.char
    if not char or not class or not spec then
        return false
    end
    phase = phase or ns.WeightPhase()
    local byClass = char.customOn and char.customOn[class]
    local flag = byClass and byClass[spec]
    if type(flag) == "table" then
        return flag[phase] and true or false
    end
    return flag and true or false
end

function ns.MergedWeights(class, spec, phase)
    class = class or ns.ClassFile()
    spec = spec or (ns.GetSpec and ns.GetSpec())
    phase = phase or ns.WeightPhase()
    local merged = ns.Copy(ns.DefaultWeights(class, spec, phase))
    if class and spec and ns.UsingCustom(class, spec, phase) then
        local bySpec = ns.char.custom[class] and ns.char.custom[class][spec]
        local custom = bySpec
        if type(bySpec) == "table" and type(bySpec[phase]) == "table" then
            custom = bySpec[phase]
        end
        if type(custom) == "table" then
            for key, value in pairs(custom) do
                if ns.IsFiniteNumber(value) then
                    merged[key] = value
                end
            end
        end
    end
    return merged
end

function ns.EnsureCustom()
    local class = ns.ClassFile()
    local spec = ns.GetSpec and ns.GetSpec()
    local phase = ns.WeightPhase()
    if not class or not spec or not ns.char then
        return
    end
    ns.char.custom[class] = ns.char.custom[class] or {}
    ns.char.customOn[class] = ns.char.customOn[class] or {}
    local bucket = ns.char.custom[class][spec]
    if IsStatMap(bucket) then
        ns.char.custom[class][spec] = { leveling = bucket, max = ns.Copy(bucket) }
    elseif type(bucket) ~= "table" then
        ns.char.custom[class][spec] = {}
    end
    if type(ns.char.custom[class][spec][phase]) ~= "table" then
        ns.char.custom[class][spec][phase] = ns.Copy(ns.DefaultWeights(class, spec, phase))
    end
    local flag = ns.char.customOn[class][spec]
    if type(flag) ~= "table" then
        local on = flag and true or false
        ns.char.customOn[class][spec] = { leveling = on, max = on }
    end
    ns.char.customOn[class][spec][phase] = true
end

function ns.SetWeight(key, value, quiet)
    if not ns.char or not ns.IsFiniteNumber(value) or type(key) ~= "string" then
        return false
    end
    ns.EnsureCustom()
    local class = ns.ClassFile()
    local spec = ns.GetSpec()
    local phase = ns.WeightPhase()
    if not class or not spec then
        return
    end
    ns.char.custom[class][spec][phase][key] = value
    if quiet then
        return true
    end
    if ns.InvalidateSpec then
        ns.InvalidateSpec()
    end
    ns.Changed()
    return true
end

function ns.SetCustomEnabled(enabled)
    local class = ns.ClassFile()
    local spec = ns.GetSpec and ns.GetSpec()
    local phase = ns.WeightPhase()
    if not class or not spec or not ns.char then
        return
    end
    if enabled then
        ns.EnsureCustom()
    else
        ns.char.customOn[class] = ns.char.customOn[class] or {}
        local flag = ns.char.customOn[class][spec]
        if type(flag) ~= "table" then
            ns.char.customOn[class][spec] = { leveling = false, max = false }
        end
        ns.char.customOn[class][spec][phase] = false
    end
    ns.InvalidateSpec()
    ns.Changed()
end

function ns.ResetCustom()
    local class = ns.ClassFile()
    local spec = ns.GetSpec and ns.GetSpec()
    local phase = ns.WeightPhase()
    if not class or not spec or not ns.char then
        return
    end
    local bucket = ns.char.custom[class] and ns.char.custom[class][spec]
    if type(bucket) == "table" then
        if type(bucket[phase]) == "table" or type(bucket.leveling) == "table" or type(bucket.max) == "table" then
            bucket[phase] = nil
        else
            ns.char.custom[class][spec] = nil
        end
    end
    local flag = ns.char.customOn[class] and ns.char.customOn[class][spec]
    if type(flag) == "table" then
        flag[phase] = nil
    elseif ns.char.customOn[class] then
        ns.char.customOn[class][spec] = nil
    end
    ns.InvalidateSpec()
    ns.Changed()
end

function ns.ExportWeights()
    local weights = ns.MergedWeights()
    local bits = {}
    for g = 1, #ns.STAT_GROUPS do
        local group = ns.STAT_GROUPS[g]
        for r = 1, #group.stats do
            local stat = group.stats[r]
            local value = weights[stat.key]
            if type(value) ~= "number" then
                value = ns.ResolveWeight(weights, stat.key) or 0
            end
            if value ~= 0 then
                bits[#bits + 1] = stat.key .. "=" .. string.format("%.15g", value)
            end
        end
    end
    if #bits == 0 then
        return "No non-zero weights for this spec."
    end
    return table.concat(bits, ",")
end

function ns.ImportWeights(text)
    local count = 0
    local skipped = 0
    if type(text) ~= "string" or text == "" then
        return 0, 0
    end
    -- Consume the whole value: str=1oops must not silently become str=1.
    -- tonumber also accepts leading decimals and exported exponent notation.
    for key, numberText in text:gmatch("([%w_]+)%s*=%s*([^,%s]+)") do
        local canon = ns.CanonStat(key)
        local number = tonumber(numberText)
        if canon and ns.IsFiniteNumber(number) and ns.SetWeight(canon, number, true) then
            count = count + 1
        else
            skipped = skipped + 1
        end
    end
    if count > 0 then
        if ns.InvalidateSpec then
            ns.InvalidateSpec()
        end
        ns.Changed()
    end
    return count, skipped
end

local PERCENT = {
    hit = true, crit = true, spellHit = true, spellCrit = true,
    dodge = true, parry = true, block = true, haste = true, expertise = true,
}

-- Launch client 1.60.1.70707 (rechecked 2 Nov 2026) stores these as points:
-- 10 hit, 14 crit, 12 dodge, 15 parry, and 10 expertise for 1%. ForeverDB's
-- 11 Nov 2026 client extract adds 10 haste and 5 block rating for 1%. The
-- character sheet formula is still unpublished. The ratio is the same from
-- low item levels through 78, so it is not the old rating curve.
local FOREVER_POINTS = {
    hit = 10, spellHit = 10,
    crit = 14, spellCrit = 14,
    dodge = 12, parry = 15, expertise = 10,
    haste = 10, block = 5,
}

function ns.FromRating(key, amount)
    if type(amount) ~= "number" then
        return amount
    end
    local per = FOREVER_POINTS[key]
    if not per then
        return amount
    end
    return amount / per
end

-- Procs.lua holds the rows. A hit is priced from the weapon in hand:
-- procs per minute, or a chance times 60 / speed. Damage per second is that
-- rate times the average hit, over 60. An extra attack is another swing.
-- A buff is the amount times how often it is up.
-- A per-level gain uses the player's level. With no level yet, that is 60.
local PROC_STAT_ORDER = {
    "str", "agi", "sta", "int", "spi", "ap", "rap", "armor",
    "hit", "crit", "parry", "dodge", "haste",
}
local PROC_STAT_NAME = {
    str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit",
    ap = "Attack Power", rap = "Ranged AP", armor = "Armor",
    hit = "hit", crit = "crit", parry = "parry", dodge = "dodge", haste = "haste",
}
local PROC_PERCENT = {
    hit = true, crit = true, parry = true, dodge = true, haste = true,
}

local function ProcRate(entry, speed)
    if type(entry.ppm) == "number" and entry.ppm > 0 then
        return entry.ppm
    end
    if type(entry.chance) == "number" and entry.chance > 0 and type(speed) == "number" and speed > 0 then
        return entry.chance * 60 / speed
    end
end

local function ProcUptime(rate, duration)
    if type(rate) ~= "number" or type(duration) ~= "number" or rate <= 0 or duration <= 0 then
        return 0
    end
    return 1 - math.exp(-rate * duration / 60)
end

local function ProcDamage(entry)
    local dmg = entry.dmg
    if type(dmg) ~= "number" or dmg <= 0 then
        return 0
    end
    local gain = entry.ppl
    if type(gain) ~= "number" or gain == 0 then
        return dmg
    end
    local level = ns.PlayerLevel and ns.PlayerLevel()
    if type(level) ~= "number" then
        level = 60
    end
    local base = entry.baseLevel
    if type(base) ~= "number" then
        base = 0
    end
    if level < base then
        level = base
    end
    local cap = entry.maxLevel
    if type(cap) == "number" and cap > 0 and level > cap then
        level = cap
    end
    return dmg + gain * (level - base)
end

function ns.ApplyProcEntry(entry, stats, flags)
    if type(entry) ~= "table" or type(stats) ~= "table" or type(flags) ~= "table" then
        return false
    end
    local rate = ProcRate(entry, stats.speed)
    if not rate then
        return false
    end
    local procDps = 0
    local hit = ProcDamage(entry)
    if hit > 0 then
        procDps = procDps + hit * rate / 60
    end
    if type(entry.swings) == "number" and entry.swings > 0
        and type(stats.dps) == "number" and type(stats.speed) == "number" and stats.speed > 0 then
        procDps = procDps + stats.dps * stats.speed * entry.swings * rate / 60
    end
    local up = ProcUptime(rate, entry.duration)
    if type(entry.swing) == "number" and entry.swing > 0
        and type(stats.speed) == "number" and stats.speed > 0 and up > 0 then
        procDps = procDps + entry.swing / stats.speed * up
    end
    if type(entry.stats) == "table" and up > 0 then
        for key, amount in pairs(entry.stats) do
            if type(amount) == "number" and amount ~= 0 then
                stats[key] = (stats[key] or 0) + amount * up
            end
        end
    end
    if procDps > 0 then
        stats.procDps = (stats.procDps or 0) + procDps
    end

    local bits = {}
    if procDps > 0 then
        bits[#bits + 1] = ns.FormatNum(procDps) .. " DPS"
    end
    if type(entry.stats) == "table" and up > 0 then
        for i = 1, #PROC_STAT_ORDER do
            local key = PROC_STAT_ORDER[i]
            local amount = entry.stats[key]
            if type(amount) == "number" and amount ~= 0 then
                local shown = ns.FormatNum(amount * up)
                if PROC_PERCENT[key] then
                    bits[#bits + 1] = shown .. "% " .. PROC_STAT_NAME[key]
                else
                    bits[#bits + 1] = shown .. " " .. (PROC_STAT_NAME[key] or key)
                end
            end
        end
    end
    if #bits == 0 then
        return false
    end
    local name = type(entry.name) == "string" and entry.name ~= "" and entry.name or "Proc"
    flags.procLines = flags.procLines or {}
    flags.procLines[#flags.procLines + 1] = name .. " is scored at " .. table.concat(bits, " and ") .. "."
    if not flags.procName then
        flags.procName = name
        stats.procName = name
    end
    flags.procScored = true
    return true
end

function ns.ApplyItemProc(itemId, stats, flags)
    local entry = ns.ITEM_PROCS and itemId and ns.ITEM_PROCS[itemId]
    if not entry then
        return false
    end
    return ns.ApplyProcEntry(entry, stats, flags)
end

function ns.LinkEnchant(link)
    if type(link) ~= "string" then
        return nil
    end
    local id = tonumber(link:match("item:%d+:(%d+)"))
    if id and id > 0 then
        return id
    end
end

function ns.ApplyEnchantProc(link, stats, flags)
    local id = ns.LinkEnchant(link)
    local entry = id and ns.ENCHANT_PROCS and ns.ENCHANT_PROCS[id]
    if not entry then
        return false
    end
    return ns.ApplyProcEntry(entry, stats, flags)
end

function ns.Score(stats, weights, kind, weaponKey)
    local total = 0
    local parts = {}

    local function add(key, amount, text)
        if type(amount) ~= "number" or amount == 0 then
            return
        end
        local weight = ns.ResolveWeight(weights, key)
        if type(weight) ~= "number" or weight == 0 then
            return
        end
        local factor
        if ns.RacialFactor then
            factor = ns.RacialFactor(key)
            if type(factor) == "number" and factor ~= 1 then
                weight = weight * factor
                local pct = math.floor(factor * 100 + 0.5) - 100
                text = text .. " +" .. tostring(pct) .. "% racial"
            end
        end
        local contrib = amount * weight
        total = total + contrib
        if math.abs(contrib) >= 0.05 then
            local part = { text = text, contrib = contrib }
            if type(factor) == "number" and factor ~= 1 then
                part.racial = true
            end
            parts[#parts + 1] = part
        end
    end

    for key, amount in pairs(stats) do
        -- Weapon skill is priced later, against the weapon it actually helps.
        if key ~= "dps" and key ~= "speed" and key ~= "procDps" and key ~= "procName" and type(amount) == "number" and not key:match("^skill_") then
            local label = ns.STAT_LABEL[key] or key
            local shown
            if PERCENT[key] then
                shown = ns.FormatNum(amount) .. "% " .. label
            else
                shown = ns.FormatNum(amount) .. " " .. label
            end
            add(key, amount, shown)
        end
    end

    local dps = stats.dps
    local speed = stats.speed
    if kind == "2h" then
        add("dps2h", dps, ns.FormatNum(dps or 0) .. " 2H DPS")
        if speed then
            add("speed2h", speed - 2, ns.FormatNum(speed) .. " speed")
        end
    elseif kind == "mh" then
        add("dpsMH", dps, ns.FormatNum(dps or 0) .. " MH DPS")
        if speed then
            add("speedMH", speed - 2, ns.FormatNum(speed) .. " speed")
        end
    elseif kind == "oh" then
        add("dpsOH", dps, ns.FormatNum(dps or 0) .. " OH DPS")
        if speed then
            add("speedOH", speed - 2, ns.FormatNum(speed) .. " speed")
        end
    elseif kind == "ranged" then
        add("dpsRanged", dps, ns.FormatNum(dps or 0) .. " ranged DPS")
        if speed then
            add("speedRanged", speed - 2, ns.FormatNum(speed) .. " speed")
        end
    end

    local procDps = stats.procDps
    if type(procDps) == "number" and procDps > 0 then
        local dpsKey = kind == "2h" and "dps2h" or kind == "mh" and "dpsMH" or kind == "oh" and "dpsOH" or kind == "ranged" and "dpsRanged"
        local procLabel = type(stats.procName) == "string" and stats.procName ~= "" and stats.procName or "proc"
        if dpsKey then
            add(dpsKey, procDps, ns.FormatNum(procDps) .. " " .. procLabel)
        end
    end

    if weaponKey and ns.WeaponSkillValue then
        local amount = stats["skill_" .. weaponKey]
        if type(amount) == "number" and amount > 0 then
            local contrib = ns.WeaponSkillValue(weights, kind, dps, amount)
            if type(contrib) == "number" and math.abs(contrib) >= 0.05 then
                total = total + contrib
                local label = weaponKey:gsub("1h$", ""):gsub("2h$", "")
                parts[#parts + 1] = { text = "+" .. ns.FormatNum(amount) .. " " .. label .. " skill", contrib = contrib }
            end
        end
    end

    table.sort(parts, function(a, b)
        return math.abs(a.contrib) > math.abs(b.contrib)
    end)
    return total, parts
end
