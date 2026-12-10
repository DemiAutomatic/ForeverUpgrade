-- Weapon procs with a Forever number.
-- Source: https://github.com/wowsims/forever/issues/964
-- Measured rows are the 2026-11-30 import.
-- Later rows are log fits that are still observed or temporary.
-- The rate is the latest issue 964 PPM when that table names one.
-- A measured rate replaces the fit when it lands.
-- Vanilla and TBC carry-overs with no Forever count stay out.
-- Damage per second is the average hit times the proc rate.
-- A hit that grows by level is the spell base plus its per-level gain.
-- A damage-over-time hit is its tick times the number of ticks.
-- An extra attack is one more swing of this weapon.
-- A stat buff is the amount times how often it is up.
-- Uptime is 1 - exp(-procs per minute * seconds / 60).
-- Creature bonuses, execute bonuses, and stacks stay at the base hit.
-- Pets, channels, and effects on the target are not scored.
local _, ns = ...

ns.ITEM_PROCS = {
    [754] = { name = "Holy Smite", ppm = 1, dmg = 30.0 }, -- Shortsword of Vengeance
    [809] = { name = "Rend", ppm = 1, dmg = 155.0 }, -- Bloodrazor
    [811] = { name = "Wrath", ppm = 1.9, dmg = 126.0 }, -- Axe of the Deep Woods
    [937] = { name = "Shadow Bolt", ppm = 1, dmg = 125.0 }, -- Black Duskwood Staff
    [1263] = { name = "Brain Hacker", ppm = 0.95, dmg = 250.0 }, -- Brain Hacker
    [1265] = { name = "Poison", ppm = 0.95, dmg = 65.0 }, -- Scorpion Sting
    [1481] = { name = "Shadow Bolt", ppm = 2.05, dmg = 42.0 }, -- Grimclaw
    [2164] = { name = "Wound", ppm = 1.5, dmg = 105.0 }, -- Gut Ripper
    [2291] = { name = "Rend", ppm = 1, dmg = 500.0 }, -- Kang the Decapitator
    [2299] = { name = "Fireball", ppm = 0.95, dmg = 116.0 }, -- Burning War Axe
    [2825] = { name = "Searing Arrow", ppm = 4.9, dmg = 28.0 }, -- Bow of Searing Arrows
    [2912] = { name = "Shadow Bolt", ppm = 1.05, dmg = 35.0 }, -- Claw of the Shadowmancer
    [2942] = { name = "Pummel", ppm = 1.95, dmg = 25.0 }, -- Iron Knuckles
    [5243] = { name = "Firebelch", ppm = 4.05, dmg = 28.0 }, -- Firebelcher
    [5756] = { name = "Frost Blast", ppm = 2, dmg = 63.0 }, -- Sliverblade
    [6220] = { name = "Firebolt", ppm = 1.55, dmg = 42.0 }, -- Meteor Shard
    [6472] = { name = "Poison", ppm = 1.75, dmg = 28.0 }, -- Stinging Viper
    [6622] = { name = "Zeal", ppm = 2, swing = 10.0, duration = 15.0, stats = { armor = 150.0 } }, -- Sword of Zeal
    [6831] = { name = "Shadow Bolt", ppm = 2, dmg = 77.0 }, -- Black Menace
    [6904] = { name = "Poison", ppm = 1.45, dmg = 42.0 }, -- Bite of Serra'kis
    [6953] = { name = "Holy Forgefire", ppm = 2.2, dmg = 49.0 }, -- Verigan's Fist
    [7710] = { name = "Tough Love", ppm = 1.95, dmg = 91.0 }, -- Loksey's Training Stick
    [7753] = { name = "Rend", ppm = 0.9, dmg = 250.0 }, -- Bloodspiller
    [8006] = { name = "Lightning Bolt", ppm = 3.55, dmg = 15.0 }, -- The Ziggler
    [8225] = { name = "Corruption", ppm = 2.05, dmg = 63.0 }, -- Tainted Pierce
    [9372] = { name = "Rage of Sul'thraze", ppm = 1.45, dmg = 159.0 }, -- Sul'thraze the Lasher
    [9379] = { name = "Deflecting", ppm = 2.05, duration = 9.0, stats = { parry = 2.0 } }, -- Sang'thraze the Deflector
    [9418] = { name = "Strength of Stone", ppm = 1.95, dmg = 196.0 }, -- Stoneslayer
    [9425] = { name = "Fatal Wound", ppm = 0.95, dmg = 311.0 }, -- Pendulum of Doom
    [9446] = { name = "Lightning Bolt", ppm = 3.95, dmg = 28.0 }, -- Electrocutioner Leg
    [9453] = { name = "Poison Cloud", ppm = 1.8, dmg = 56.0 }, -- Toxic Revenger
    [9467] = { name = "Gahz'rilla Fang", ppm = 2, dmg = 84.0 }, -- Gahz'rilla Fang
    [9475] = { name = "Fatal Wound", ppm = 1.8, dmg = 174.0 }, -- Diabolic Skiver
    [9477] = { name = "Farraki Enforcement", ppm = 1, dmg = 294.0 }, -- The Chief's Enforcer
    [9478] = { name = "Wound", ppm = 2, dmg = 70.0 }, -- Ripsaw
    [9486] = { name = "Lightning Bolt", ppm = 1.85, dmg = 105.0 }, -- Supercharger Battle Axe
    [9639] = { name = "Thunder Clap", ppm = 2, dmg = 42.0 }, -- The Hand of Antu'sul
    [9651] = { name = "Lightning Bolt", ppm = 1.9, dmg = 91.0 }, -- Gryphon Rider's Stormhammer
    [10623] = { name = "Frostbolt", ppm = 2.95, dmg = 50.0 }, -- Winter's Bite
    [10758] = { name = "Holy Cleaver", ppm = 1.95, dmg = 42.0 }, -- X'caliboar
    [10761] = { name = "Frostbolt", ppm = 2.95, dmg = 42.0 }, -- Coldrage Dagger
    [10772] = { name = "Rend", ppm = 2, dmg = 70.0 }, -- Glutton's Cleaver
    [10797] = { name = "Fireball", ppm = 2.05, dmg = 91.0 }, -- Firebreather
    [10803] = { name = "Corruption", ppm = 2, dmg = 90.0 }, -- Blade of the Wretched
    [10804] = { name = "Drain Life", ppm = 3.05, dmg = 56.0 }, -- Fist of the Damned
    [10805] = { name = "Corpse Eater", ppm = 1.8, dmg = 21.0 }, -- Eater of the Dead
    [11121] = { name = "Shadow Bolt", ppm = 2.95, dmg = 28.0 }, -- Darkwater Talwar
    [11684] = { name = "Fury of Forgewright", chance = 0.03, swings = 2.0 }, -- Ironfoe
    [11744] = { name = "Wound", ppm = 3.2, dmg = 35.0 }, -- Bloodfist
    [11803] = { name = "Firebolt", ppm = 2, dmg = 182.0 }, -- Force of Magma
    [11809] = { name = "Flame Wrath", ppm = 1.9, dmg = 154.0 }, -- Flame Wrath
    [11816] = { name = "Slaughter", ppm = 2, dmg = 109.0 }, -- Angerforge's Battle Axe
    [11817] = { name = "Lord General's Sword", ppm = 2, duration = 10.0, stats = { ap = 84.0 } }, -- Lord General's Sword
    [11920] = { name = "Drain Life", ppm = 3.8, dmg = 49.0 }, -- Wraith Scythe
    [12463] = { name = "Rend", ppm = 1.5, dmg = 161.0 }, -- Drakefang Butcher
    [12582] = { name = "Numbing Pain", ppm = 1.7, dmg = 100.0 }, -- Keris of Zul'Serak
    [12590] = { name = "Felstriker", ppm = 0.5, duration = 3.0, stats = { crit = 100.0, hit = 100.0 } }, -- Felstriker
    [12974] = { name = "Shadow Bolt", ppm = 0.6, dmg = 40.0 }, -- The Black Knight
    [12992] = { name = "Fireball", ppm = 1.9, dmg = 98.0 }, -- Searing Blade
    [13016] = { name = "Rend", ppm = 1, dmg = 100.0 }, -- Killmaim
    [13032] = { name = "Corruption", ppm = 1, dmg = 30.0 }, -- Sword of Corruption
    [13035] = { name = "Poison", ppm = 1, dmg = 80.0 }, -- Serpent Slicer
    [13040] = { name = "Shadowbolt", ppm = 2.7, dmg = 16.0 }, -- Heartseeking Crossbow
    [13183] = { name = "Poison", ppm = 1.7, dmg = 105.0 }, -- Venomspitter
    [13246] = { name = "Argent Avenger", ppm = 1.05, duration = 10.0, stats = { ap = 100.0 } }, -- Argent Avenger
    [13285] = { name = "Wound", ppm = 1.95, dmg = 230.0 }, -- The Blackrock Slicer
    [13348] = { name = "Shadow Bolt", ppm = 1.1, dmg = 252.0 }, -- Demonshear
    [13361] = { name = "Skullforge Brand", ppm = 1.9, dmg = 210.0 }, -- Skullforge Reaver
    [13401] = { name = "Hand of Timmy", ppm = 2.05, dmg = 85.0 }, -- The Cruel Hand of Timmy
    [13952] = { name = "Iceblade Hacker", ppm = 2, dmg = 145.7 }, -- Iceblade Hacker
    [13983] = { name = "Creeping Mold", ppm = 1.9, dmg = 168.0 }, -- Gravestone War Axe
    [14487] = { name = "Frost Blast", ppm = 1.95, dmg = 105.0 }, -- Bonechill Hammer
    [14541] = { name = "Siphon Health", ppm = 1.9, dmg = 245.0 }, -- Barovian Family Sword
    [14555] = { name = "Firebolt", ppm = 1.95, dmg = 105.0 }, -- Alcor's Sunrazor
    [14576] = { name = "Corruption", ppm = 1.95, dmg = 84.0 }, -- Ebon Hilt of Marduk
    [17705] = { name = "Thrash", ppm = 1, swings = 1.0 }, -- Thrash Blade
    [17730] = { name = "Rend", ppm = 1.2, dmg = 210.0 }, -- Gatorbite Axe
    [17753] = { name = "Keeper's Sting", ppm = 3.5, dmg = 28.0 }, -- Verdant Keeper's Aim
    [17766] = { name = "Wound", ppm = 1.8, dmg = 168.0 }, -- Princess Theradras' Scepter
    [18324] = { name = "Waveslicer", ppm = 1.95, dmg = 70.0 }, -- Waveslicer
    [18388] = { name = "Stoneshatter", ppm = 1.7, dmg = 49.0 }, -- Stoneshatter
    [267369] = { name = "Blazewind Blast", ppm = 2.25, dmg = 49.0 }, -- Wolfsbane
    [272999] = { name = "Wound", ppm = 3.05, dmg = 14.0 }, -- Barbaric Crossbow
    [273819] = { name = "Wound", ppm = 2.95, dmg = 70.0 }, -- Boneslicer
    [273841] = { name = "Lightning Bolt", ppm = 1.8, dmg = 70.0 }, -- Twilight Maul
    [274265] = { name = "Grass Killer", ppm = 2, dmg = 63.0 }, -- Brush Cutter
    [274270] = { name = "Grass Killer", ppm = 1.1, dmg = 126.0 }, -- Weed Whacker
    [274293] = { name = "Spellsever", ppm = 1, dmg = 36.0 }, -- Spellsever Crossbow
    [274484] = { name = "Wound", ppm = 2.05, dmg = 168.0 }, -- Axe of Inevitable Ruin
    [274963] = { name = "Rot", ppm = 1.45, dmg = 168.0 }, -- Rot-Covered Harpoon
    [275441] = { name = "Cremate", ppm = 2.3, dmg = 56.0 }, -- Cremation Longbow
    [276419] = { name = "Smite", ppm = 3.6, dmg = 105.0 }, -- Lightcrest Hammer
    [279480] = { name = "Bigger Rock to the Face", ppm = 1.5, dmg = 140.0 }, -- Bigger Rock on Bigger Stick
    [279852] = { name = "Rock to the Face", ppm = 1.85, dmg = 70.0 }, -- Rock on Stick
    [279895] = { name = "Firebolt", ppm = 2.9, dmg = 42.0 }, -- Ironforge Greathammer
    [281665] = { name = "Forge Blast", ppm = 2.95, dmg = 51.0 }, -- Twilight Forgehammer
    [286430] = { name = "Toofbreak", ppm = 2, dmg = 42.0 }, -- Toofbreaker
    [286650] = { name = "Ablaze", ppm = 1.95, dmg = 90.0 }, -- Pyromancer's Baton
    [287005] = { name = "Dismember", ppm = 0.6, dmg = 670.0 }, -- Sword of Dismemberment

    -- Observed and temporary log fits. The issue 964 PPM wins over the older sim rate.
    [647] = { name = "Destiny", ppm = 1.05, duration = 12, stats = { str = 200 } }, -- Destiny
    [810] = { name = "Frostbolt", ppm = 4.6, dmg = 50 }, -- Hammer of the Northern Wind
    [870] = { name = "Fireball", ppm = 0.9, dmg = 322 }, -- Fiery War Axe
    [871] = { name = "Flurry Axe", ppm = 1.75, swings = 1 }, -- Flurry Axe
    [899] = { name = "Poison", ppm = 1.1, dmg = 15 }, -- Venom Web Fang
    [1318] = { name = "Shadow Bolt", ppm = 1.7, dmg = 84 }, -- Night Reaver
    [1482] = { name = "Shadow Bolt", ppm = 1.95, dmg = 42 }, -- Shadowfang
    [1726] = { name = "Poison", ppm = 0.85, dmg = 150 }, -- Poison-tipped Bone Spear
    [1982] = { name = "Shadow Bolt", ppm = 1.8, dmg = 231 }, -- Nightblade
    [2000] = { name = "Arcane Blast", ppm = 0.9, dmg = 85, ppl = 1 }, -- Archeus
    [2099] = { name = "Flaming Cannonball", ppm = 4, dmg = 49 }, -- Dwarven Hand Cannon
    [2163] = { name = "Shadow Bolt", ppm = 1, dmg = 125 }, -- Shadowblade
    [2256] = { name = "Shadow Bolt", ppm = 0.95, dmg = 30 }, -- Skeletal Club
    [2915] = { name = "Fireball", ppm = 1, dmg = 400 }, -- Taran Icebreaker
    [3078] = { name = "Pierce Heart", ppm = 2.1, dmg = 42 }, -- Naga Heartpiercer
    [3194] = { name = "Shadow Bolt", ppm = 1.85, dmg = 70 }, -- Black Malice
    [3336] = { name = "Rend", ppm = 0.95, dmg = 30 }, -- Flesh Piercer
    [3822] = { name = "Shadow Bolt", ppm = 2, dmg = 35 }, -- Runic Darkblade
    [4446] = { name = "Poison", ppm = 3.9, dmg = 25 }, -- Blackvenom Blade
    [4449] = { name = "Poison", ppm = 2.1, dmg = 30 }, -- Naraxis' Fang
    [5752] = { name = "Poison", ppm = 2.1, dmg = 30 }, -- Wyvern Tailspike
    [6469] = { name = "Venom Shot", ppm = 1.85, dmg = 28 }, -- Venomstrike
    [6681] = { name = "Thornspike", ppm = 3.1, dmg = 45 }, -- Thornspike
    [6738] = { name = "Rend", ppm = 1, dmg = 85 }, -- Bleeding Crescent
    [6909] = { name = "Corrosive Poison", ppm = 2, dmg = 28 }, -- Strike of the Hydra
    [7730] = { name = "Frost Blast", ppm = 2, dmg = 133 }, -- Cobalt Crusher
    [7959] = { name = "Blight", ppm = 0.9, dmg = 460 }, -- Blight
    [8190] = { name = "Wound", ppm = 1, dmg = 75 }, -- Hanzo Sword
    [8708] = { name = "Forging Strike", ppm = 1.85, dmg = 112 }, -- Hammer of Expertise
    [9412] = { name = "Fire Blast", ppm = 4, dmg = 28 }, -- Galgann's Fireblaster
    [10567] = { name = "Quill Shot", ppm = 2.85, dmg = 33 }, -- Quillshooter
    [10626] = { name = "Enrage", ppm = 2, duration = 15, stats = { ap = 102 } }, -- Ragehammer
    [10627] = { name = "Bludgeon", ppm = 2.85, dmg = 126 }, -- Bludgeon of the Grinning Dog
    [11635] = { name = "Corrosive Poison", ppm = 1.95, dmg = 91 }, -- Hookfang Shanker
    [11902] = { name = "Lightning Bolt", ppm = 1.95, dmg = 98 }, -- Linken's Sword of Mastery
    [12531] = { name = "Searing Blast", ppm = 2.8, dmg = 56 }, -- Searing Needle
    [12583] = { name = "Fatal Wound", ppm = 1, dmg = 448 }, -- Blackhand Doomsaw
    [12777] = { name = "Blaze", ppm = 1, dmg = 200 }, -- Blazing Rapier
    [12791] = { name = "Rend", ppm = 1.95, dmg = 98 }, -- Barman Shanker
    [12792] = { name = "Fireball", ppm = 1, dmg = 264 }, -- Volcanic Hammer
    [12794] = { name = "Chain Lightning", ppm = 0.9, dmg = 125 }, -- Masterwork Stormhammer
    [12969] = { name = "Seeping Willow", ppm = 0.9, dmg = 255 }, -- Seeping Willow
    [13051] = { name = "Shadow Bolt", ppm = 1, dmg = 150 }, -- Witchfury
    [13053] = { name = "Shadow Bolt", ppm = 0.75, dmg = 231 }, -- Doombringer
    [13054] = { name = "Wound", ppm = 0.9, dmg = 130 }, -- Grim Reaper
    [13057] = { name = "Rend", ppm = 0.9, dmg = 98 }, -- Bloodpike
    [13146] = { name = "Flaming Shell", ppm = 3.75, dmg = 38.5 }, -- Shell Launcher Shotgun
    [13399] = { name = "Rend", ppm = 2.05, dmg = 140 }, -- Gargoyle Shredder Talons
    [13408] = { name = "Soul Breaker", ppm = 1.85, dmg = 100 }, -- Soul Breaker
    [13984] = { name = "Frost Blast", ppm = 2, dmg = 105 }, -- Darrowspike
    [14531] = { name = "Weakening Disease", ppm = 3, dmg = 105 }, -- Frightskull Shaft
    [15418] = { name = "Lightning Bolt", ppm = 2.05, dmg = 252 }, -- Shimmering Platinum Warhammer
    [15814] = { name = "Rend", ppm = 1.05, dmg = 80 }, -- Hameya's Slayer
    [17738] = { name = "Poison", ppm = 2.05, dmg = 91 }, -- Claw of Celebras
    [17752] = { name = "Shadow Bolt", ppm = 1.95, dmg = 70 }, -- Satyr's Lash
    [18498] = { name = "Hedgecutter", ppm = 1.95, dmg = 42 }, -- Hedgecutter
    [19099] = { name = "Frost Blast", ppm = 1.35, dmg = 45 }, -- Glacial Blade
    [19100] = { name = "Lightning Bolt", ppm = 1.35, dmg = 45 }, -- Electrified Dagger
    [19324] = { name = "Brain Damage", ppm = 0.5, dmg = 250 }, -- The Lobotomizer
    [274271] = { name = "Grass Killer", ppm = 1.9, dmg = 63 }, -- Deadhead Blade
    [274952] = { name = "Bolder'ok Boulder", ppm = 1.85, dmg = 98 }, -- Jom-jom's Gabbar
    [275439] = { name = "Blunderflame", ppm = 1.95, dmg = 56 }, -- Blunderflame Bone Bow
    [279876] = { name = "Poison", ppm = 1.95, dmg = 20 }, -- Plaguefang
    [282561] = { name = "Burning Shell", ppm = 5.25, dmg = 21 }, -- Siegebreaker's Blaster
    [282703] = { name = "Puncture", ppm = 4, dmg = 21 }, -- Needletooth's Needletooth
    [284386] = { name = "Fire Blast", ppm = 0.75, dmg = 84 }, -- Whipfang's Skinsearer
    [285102] = { name = "Poison", ppm = 3.65, dmg = 24 }, -- Darkmist Dirk
    [285332] = { name = "Puncture", ppm = 2.45, dmg = 90 }, -- Puncturing Spear

}

ns.ENCHANT_PROCS = {
    [36] = { name = "Fiery Blaze", chance = 0.15, dmg = 11.0 }, -- Enchant: Fiery Blaze
    [803] = { name = "Fiery Weapon", ppm = 6, dmg = 40.0 }, -- Enchant Weapon - Fiery Weapon
    [1900] = { name = "Holy Strength", ppm = 1, duration = 15.0, stats = { str = 100.0 } }, -- Enchant Weapon - Crusader

}

