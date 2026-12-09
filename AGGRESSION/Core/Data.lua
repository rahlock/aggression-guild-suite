-- AGGRESSION :: Core/Data.lua
-- Static game data. Item and spell IDs are Classic-era IDs; WoW Forever is built on the
-- original Azeroth so most still apply. Every list here can be extended in-game
-- (custom items, instances and attunement steps are stored in SavedVariables).
local _, ns = ...
local D = {}
ns.Data = D

D.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
D.CLASS_NAMES = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}
-- Roles each class can realistically fill.
D.CLASS_ROLES = {
    WARRIOR = { "TANK", "DPS" }, PALADIN = { "TANK", "HEALER", "DPS" }, HUNTER = { "DPS" },
    ROGUE = { "DPS" }, PRIEST = { "HEALER", "DPS" }, SHAMAN = { "HEALER", "DPS", "TANK" },
    MAGE = { "DPS" }, WARLOCK = { "DPS" }, DRUID = { "TANK", "HEALER", "DPS" },
}
D.ROLES = { "TANK", "HEALER", "DPS" }
D.ROLE_NAMES = { TANK = "Tank", HEALER = "Healer", DPS = "DPS" }
D.ROLE_ICONS = {
    TANK = "Interface\\Icons\\Ability_Defend",
    HEALER = "Interface\\Icons\\Spell_Holy_FlashHeal",
    DPS = "Interface\\Icons\\Ability_DualWield",
}

---------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------
D.PROFESSIONS = {
    { key = "ALCHEMY", name = "Alchemy", icon = "Interface\\Icons\\Trade_Alchemy", craft = true },
    { key = "BLACKSMITHING", name = "Blacksmithing", icon = "Interface\\Icons\\Trade_BlackSmithing", craft = true,
        specs = { "Armorsmith", "Weaponsmith", "Master Swordsmith", "Master Hammersmith", "Master Axesmith" } },
    { key = "ENGINEERING", name = "Engineering", icon = "Interface\\Icons\\Trade_Engineering", craft = true,
        specs = { "Gnomish Engineer", "Goblin Engineer" } },
    { key = "ENCHANTING", name = "Enchanting", icon = "Interface\\Icons\\Trade_Engraving", craft = true },
    { key = "TAILORING", name = "Tailoring", icon = "Interface\\Icons\\Trade_Tailoring", craft = true },
    { key = "LEATHERWORKING", name = "Leatherworking", icon = "Interface\\Icons\\Trade_LeatherWorking", craft = true,
        specs = { "Dragonscale Leatherworking", "Elemental Leatherworking", "Tribal Leatherworking" } },
    { key = "COOKING", name = "Cooking", icon = "Interface\\Icons\\INV_Misc_Food_15", craft = true, secondary = true },
    { key = "FIRSTAID", name = "First Aid", icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", craft = true, secondary = true },
    { key = "FISHING", name = "Fishing", icon = "Interface\\Icons\\Trade_Fishing", secondary = true },
    { key = "HERBALISM", name = "Herbalism", icon = "Interface\\Icons\\Trade_Herbalism" },
    { key = "MINING", name = "Mining", icon = "Interface\\Icons\\Trade_Mining", craft = true },
    { key = "SKINNING", name = "Skinning", icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" },
}
D.PROF_BY_KEY = {}
D.PROF_BY_NAME = {}
for _, p in ipairs(D.PROFESSIONS) do
    D.PROF_BY_KEY[p.key] = p
    D.PROF_BY_NAME[string.lower(p.name)] = p
end
-- Aliases seen from different clients/locales of the profession API.
D.PROF_BY_NAME["first aid"] = D.PROF_BY_KEY.FIRSTAID
D.PROF_BY_NAME["smelting"] = D.PROF_BY_KEY.MINING

-- Specialisation spells, detected with IsPlayerSpell where the client supports it.
D.PROF_SPEC_SPELLS = {
    [9788] = { "BLACKSMITHING", "Armorsmith" }, [9787] = { "BLACKSMITHING", "Weaponsmith" },
    [17039] = { "BLACKSMITHING", "Master Swordsmith" }, [17040] = { "BLACKSMITHING", "Master Hammersmith" },
    [17041] = { "BLACKSMITHING", "Master Axesmith" }, [20219] = { "ENGINEERING", "Gnomish Engineer" },
    [20222] = { "ENGINEERING", "Goblin Engineer" }, [10656] = { "LEATHERWORKING", "Dragonscale Leatherworking" },
    [10658] = { "LEATHERWORKING", "Elemental Leatherworking" }, [10660] = { "LEATHERWORKING", "Tribal Leatherworking" },
}

function D.ProfessionFromName(name)
    if not name then return nil end
    return D.PROF_BY_NAME[string.lower(name)]
end

---------------------------------------------------------------------------
-- Consumables catalogue. cat: flask/elixir/potion/food/protection/weapon/utility/reagent/ammo
-- buff: spell IDs whose aura proves the consumable is active.
---------------------------------------------------------------------------
D.ITEMS = {
    -- Flasks
    [13510] = { name = "Flask of the Titans", cat = "flask", buff = { 17626 } },
    [13511] = { name = "Flask of Distilled Wisdom", cat = "flask", buff = { 17627 } },
    [13512] = { name = "Flask of Supreme Power", cat = "flask", buff = { 17628 } },
    [13513] = { name = "Flask of Chromatic Resistance", cat = "flask", buff = { 17629 } },
    -- Elixirs
    [13452] = { name = "Elixir of the Mongoose", cat = "elixir", buff = { 17538 } },
    [9206] = { name = "Elixir of Giants", cat = "elixir", buff = { 11405 } },
    [13454] = { name = "Greater Arcane Elixir", cat = "elixir", buff = { 17539 } },
    [9264] = { name = "Elixir of Shadow Power", cat = "elixir", buff = { 11474 } },
    [21546] = { name = "Elixir of Greater Firepower", cat = "elixir", buff = { 26276 } },
    [17708] = { name = "Elixir of Frost Power", cat = "elixir", buff = { 21920 } },
    [13445] = { name = "Elixir of Superior Defense", cat = "elixir", buff = { 11348 } },
    [3825] = { name = "Elixir of Fortitude", cat = "elixir", buff = { 3593 } },
    [20007] = { name = "Mageblood Potion", cat = "elixir", buff = { 24363 } },
    [20004] = { name = "Major Troll's Blood Potion", cat = "elixir", buff = { 24361 } },
    [9187] = { name = "Elixir of Greater Agility", cat = "elixir", buff = { 11334 } },
    [13453] = { name = "Elixir of Brute Force", cat = "elixir", buff = { 17537 } },
    [9088] = { name = "Gift of Arthas", cat = "elixir", buff = { 11371 } },
    [12451] = { name = "Juju Power", cat = "elixir", buff = { 16323 } },
    [12460] = { name = "Juju Might", cat = "elixir", buff = { 16329 } },
    [12820] = { name = "Winterfall Firewater", cat = "elixir", buff = { 17038 } },
    [8410] = { name = "R.O.I.D.S.", cat = "elixir", buff = { 10667 } },
    [20079] = { name = "Spirit of Zanza", cat = "elixir", buff = { 24382 } },
    [13455] = { name = "Greater Stoneshield Potion", cat = "elixir", buff = { 17540 } },
    -- Potions
    [13446] = { name = "Major Healing Potion", cat = "potion" },
    [13444] = { name = "Major Mana Potion", cat = "potion" },
    [18253] = { name = "Major Rejuvenation Potion", cat = "potion" },
    [5634] = { name = "Free Action Potion", cat = "potion" },
    [3387] = { name = "Limited Invulnerability Potion", cat = "potion" },
    [9030] = { name = "Restorative Potion", cat = "potion" },
    [13442] = { name = "Mighty Rage Potion", cat = "potion" },
    [12662] = { name = "Demonic Rune", cat = "potion" },
    [20520] = { name = "Dark Rune", cat = "potion" },
    [9421] = { name = "Major Healthstone", cat = "potion" },
    -- Protection potions
    [13457] = { name = "Greater Fire Protection Potion", cat = "protection" },
    [13456] = { name = "Greater Frost Protection Potion", cat = "protection" },
    [13458] = { name = "Greater Nature Protection Potion", cat = "protection" },
    [13459] = { name = "Greater Shadow Protection Potion", cat = "protection" },
    [13461] = { name = "Greater Arcane Protection Potion", cat = "protection" },
    [6049] = { name = "Fire Protection Potion", cat = "protection" },
    -- Food
    [13928] = { name = "Grilled Squid", cat = "food" },
    [20452] = { name = "Smoked Desert Dumplings", cat = "food" },
    [21023] = { name = "Dirge's Kickin' Chimaerok Chops", cat = "food" },
    [13931] = { name = "Nightfin Soup", cat = "food" },
    [18254] = { name = "Runn Tum Tuber Surprise", cat = "food" },
    [18045] = { name = "Tender Wolf Steak", cat = "food" },
    [13935] = { name = "Baked Salmon", cat = "food" },
    [8079] = { name = "Conjured Crystal Water", cat = "drink" },
    [8076] = { name = "Conjured Sweet Roll", cat = "food" },
    [13724] = { name = "Enriched Manna Biscuit", cat = "drink" },
    [8766] = { name = "Morning Glory Dew", cat = "drink" },
    -- Weapon enhancements
    [12404] = { name = "Dense Sharpening Stone", cat = "weapon" },
    [18262] = { name = "Elemental Sharpening Stone", cat = "weapon" },
    [12643] = { name = "Dense Weightstone", cat = "weapon" },
    [20749] = { name = "Brilliant Wizard Oil", cat = "weapon" },
    [20748] = { name = "Brilliant Mana Oil", cat = "weapon" },
    [8928] = { name = "Instant Poison VI", cat = "weapon" },
    [20844] = { name = "Deadly Poison V", cat = "weapon" },
    [9186] = { name = "Mind-numbing Poison III", cat = "weapon" },
    [3776] = { name = "Crippling Poison II", cat = "weapon" },
    -- Utility / bandages
    [14530] = { name = "Heavy Runecloth Bandage", cat = "utility" },
    [13180] = { name = "Stratholme Holy Water", cat = "utility" },
    [10646] = { name = "Goblin Sapper Charge", cat = "utility" },
    [15993] = { name = "Thorium Grenade", cat = "utility" },
    -- Class reagents
    [6265] = { name = "Soul Shard", cat = "reagent" },
    [17020] = { name = "Arcane Powder", cat = "reagent" },
    [17031] = { name = "Rune of Teleportation", cat = "reagent" },
    [17032] = { name = "Rune of Portals", cat = "reagent" },
    [17029] = { name = "Sacred Candle", cat = "reagent" },
    [17026] = { name = "Wild Thornroot", cat = "reagent" },
    [17038] = { name = "Ironwood Seed", cat = "reagent" },
    [17030] = { name = "Ankh", cat = "reagent" },
    [21177] = { name = "Symbol of Kings", cat = "reagent" },
    [5140] = { name = "Flash Powder", cat = "reagent" },
    [16583] = { name = "Demonic Figurine", cat = "reagent" },
    -- Ammo
    [18042] = { name = "Thorium Headed Arrow", cat = "ammo" },
    [15997] = { name = "Thorium Shells", cat = "ammo" },
    [11285] = { name = "Jagged Arrow", cat = "ammo" },
    [11284] = { name = "Accurate Slugs", cat = "ammo" },
}

D.ITEM_CATEGORIES = {
    { key = "flask", name = "Flasks" }, { key = "elixir", name = "Elixirs" }, { key = "potion", name = "Potions" },
    { key = "protection", name = "Protection Potions" }, { key = "food", name = "Food" }, { key = "drink", name = "Drink" },
    { key = "weapon", name = "Weapon Oils, Stones & Poisons" }, { key = "utility", name = "Utility" },
    { key = "reagent", name = "Class Reagents" }, { key = "ammo", name = "Ammunition" }, { key = "material", name = "Materials" },
}

-- "Well Fed" style food buff detection.
D.FOOD_BUFF_SPELLS = { 19705, 19706, 19708, 19709, 19710, 19711, 24799, 25661, 18191, 18192, 18193, 18194, 18222, 22730, 25694, 25941 }
D.FOOD_BUFF_NAME = "Well Fed"

D.WORLD_BUFFS = {
    { key = "ony", name = "Rallying Cry of the Dragonslayer", spells = { 22888 } },
    { key = "zg", name = "Spirit of Zandalar", spells = { 24425 } },
    { key = "rend", name = "Warchief's Blessing", spells = { 16609 } },
    { key = "song", name = "Songflower Serenade", spells = { 15366 } },
    { key = "dmt1", name = "Fengus' Ferocity", spells = { 22817 } },
    { key = "dmt2", name = "Mol'dar's Moxie", spells = { 22818 } },
    { key = "dmt3", name = "Slip'kik's Savvy", spells = { 22820 } },
    { key = "dmf", name = "Sayge's Dark Fortune", spells = { 23768, 23769, 23766, 23738, 23737, 23735, 23736, 23767 } },
}

---------------------------------------------------------------------------
-- Raid buffs and who provides them
---------------------------------------------------------------------------
D.RAID_BUFFS = {
    { key = "fort", name = "Fortitude", class = "PRIEST", spells = { 1243, 21562 }, names = { "Power Word: Fortitude", "Prayer of Fortitude" } },
    { key = "int", name = "Arcane Intellect", class = "MAGE", spells = { 1459, 23028 }, names = { "Arcane Intellect", "Arcane Brilliance" }, manaOnly = true },
    { key = "motw", name = "Mark of the Wild", class = "DRUID", spells = { 1126, 21849 }, names = { "Mark of the Wild", "Gift of the Wild" } },
    { key = "spirit", name = "Divine Spirit", class = "PRIEST", spells = { 14752, 27681 }, names = { "Divine Spirit", "Prayer of Spirit" }, manaOnly = true, talent = true },
    { key = "shadowprot", name = "Shadow Protection", class = "PRIEST", spells = { 976, 27683 }, names = { "Shadow Protection", "Prayer of Shadow Protection" }, optional = true },
    { key = "kings", name = "Blessing of Kings", class = "PALADIN", spells = { 20217, 25898 }, names = { "Blessing of Kings", "Greater Blessing of Kings" }, talent = true },
    { key = "might", name = "Blessing of Might", class = "PALADIN", spells = { 19740, 25782 }, names = { "Blessing of Might", "Greater Blessing of Might" }, physical = true },
    { key = "wisdom", name = "Blessing of Wisdom", class = "PALADIN", spells = { 19742, 25894 }, names = { "Blessing of Wisdom", "Greater Blessing of Wisdom" }, manaOnly = true },
    { key = "salv", name = "Blessing of Salvation", class = "PALADIN", spells = { 1038, 25895 }, names = { "Blessing of Salvation", "Greater Blessing of Salvation" }, optional = true },
    { key = "light", name = "Blessing of Light", class = "PALADIN", spells = { 19977, 25890 }, names = { "Blessing of Light", "Greater Blessing of Light" }, optional = true },
    { key = "trueshot", name = "Trueshot Aura", class = "HUNTER", spells = { 19506 }, names = { "Trueshot Aura" }, talent = true, optional = true },
    { key = "thorns", name = "Thorns", class = "DRUID", spells = { 467 }, names = { "Thorns" }, optional = true },
}
D.MANA_CLASSES = { PALADIN = true, HUNTER = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true }
D.PHYSICAL_CLASSES = { WARRIOR = true, ROGUE = true, HUNTER = true, PALADIN = true, SHAMAN = true, DRUID = true }

---------------------------------------------------------------------------
-- Instances. type: raid/dungeon. Players and officers can add custom instances.
---------------------------------------------------------------------------
D.INSTANCES = {
    -- Raids
    { key = "MC", name = "Molten Core", type = "raid", size = 40, zone = "Blackrock Mountain", level = 60,
        bosses = { "Lucifron", "Magmadar", "Gehennas", "Garr", "Shazzrah", "Baron Geddon", "Golemagg the Incinerator", "Sulfuron Harbinger", "Majordomo Executus", "Ragnaros" },
        attune = "mc", note = "Bring fire resistance gear for Ragnaros. Hydraxian Waterlords rep (Aqual Quintessence) needed to summon Majordomo." },
    { key = "ONY", name = "Onyxia's Lair", type = "raid", size = 40, zone = "Dustwallow Marsh", level = 60,
        bosses = { "Onyxia" }, attune = "ony", note = "Fire resistance helps for Deep Breath. Drakefire Amulet required." },
    { key = "BWL", name = "Blackwing Lair", type = "raid", size = 40, zone = "Blackrock Mountain", level = 60,
        bosses = { "Razorgore the Untamed", "Vaelastrasz the Corrupt", "Broodlord Lashlayer", "Firemaw", "Ebonroc", "Flamegor", "Chromaggus", "Nefarian" },
        attune = "bwl", note = "Onyxia Scale Cloak required for Nefarian. Blackhand's Command attunement." },
    { key = "ZG", name = "Zul'Gurub", type = "raid", size = 20, zone = "Stranglethorn Vale", level = 60,
        bosses = { "High Priest Venoxis", "High Priestess Jeklik", "High Priestess Mar'li", "Bloodlord Mandokir", "High Priest Thekal", "High Priestess Arlokk", "Jin'do the Hexxer", "Hakkar" } },
    { key = "AQ20", name = "Ruins of Ahn'Qiraj", type = "raid", size = 20, zone = "Silithus", level = 60,
        bosses = { "Kurinnaxx", "General Rajaxx", "Moam", "Buru the Gorger", "Ayamiss the Hunter", "Ossirian the Unscarred" } },
    { key = "AQ40", name = "Temple of Ahn'Qiraj", type = "raid", size = 40, zone = "Silithus", level = 60,
        bosses = { "The Prophet Skeram", "Silithid Royalty", "Battleguard Sartura", "Fankriss the Unyielding", "Viscidus", "Princess Huhuran", "Twin Emperors", "Ouro", "C'Thun" } },
    { key = "NAXX", name = "Naxxramas", type = "raid", size = 40, zone = "Eastern Plaguelands", level = 60,
        bosses = { "Anub'Rekhan", "Grand Widow Faerlina", "Maexxna", "Noth the Plaguebringer", "Heigan the Unclean", "Loatheb", "Instructor Razuvious", "Gothik the Harvester", "The Four Horsemen", "Patchwerk", "Grobbulus", "Gluth", "Thaddius", "Sapphiron", "Kel'Thuzad" } },
    { key = "BARROW", name = "Barrow Deeps", type = "raid", size = 20, zone = "", level = 60, bosses = {}, note = "WoW Forever raid. Add bosses and notes in the Strategy library." },
    { key = "HYJAL", name = "Hyjal Summit", type = "raid", size = 40, zone = "Mount Hyjal", level = 60, bosses = {}, note = "WoW Forever raid. Add bosses and notes in the Strategy library." },
    -- Dungeons
    { key = "RFC", name = "Ragefire Chasm", type = "dungeon", min = 13, max = 18, zone = "Orgrimmar" },
    { key = "WC", name = "Wailing Caverns", type = "dungeon", min = 15, max = 25, zone = "The Barrens" },
    { key = "DM", name = "The Deadmines", type = "dungeon", min = 17, max = 26, zone = "Westfall" },
    { key = "SFK", name = "Shadowfang Keep", type = "dungeon", min = 22, max = 30, zone = "Silverpine Forest" },
    { key = "BFD", name = "Blackfathom Deeps", type = "dungeon", min = 24, max = 32, zone = "Ashenvale" },
    { key = "STOCKS", name = "The Stockade", type = "dungeon", min = 24, max = 32, zone = "Stormwind City" },
    { key = "GNOMER", name = "Gnomeregan", type = "dungeon", min = 29, max = 38, zone = "Dun Morogh", key_item = "Workshop Key (back entrance)" },
    { key = "RFK", name = "Razorfen Kraul", type = "dungeon", min = 29, max = 38, zone = "The Barrens" },
    { key = "SMGY", name = "Scarlet Monastery: Graveyard", type = "dungeon", min = 28, max = 38, zone = "Tirisfal Glades" },
    { key = "SMLIB", name = "Scarlet Monastery: Library", type = "dungeon", min = 29, max = 39, zone = "Tirisfal Glades" },
    { key = "SMARM", name = "Scarlet Monastery: Armory", type = "dungeon", min = 32, max = 42, zone = "Tirisfal Glades" },
    { key = "SMCATH", name = "Scarlet Monastery: Cathedral", type = "dungeon", min = 35, max = 45, zone = "Tirisfal Glades" },
    { key = "RFD", name = "Razorfen Downs", type = "dungeon", min = 36, max = 46, zone = "The Barrens" },
    { key = "ULDA", name = "Uldaman", type = "dungeon", min = 42, max = 52, zone = "Badlands" },
    { key = "ZF", name = "Zul'Farrak", type = "dungeon", min = 44, max = 54, zone = "Tanaris", key_item = "Mallet of Zul'Farrak (Gahz'rilla)" },
    { key = "MARA", name = "Maraudon", type = "dungeon", min = 46, max = 55, zone = "Desolace", key_item = "Scepter of Celebras (inner portal)" },
    { key = "ST", name = "Sunken Temple", type = "dungeon", min = 50, max = 60, zone = "Swamp of Sorrows" },
    { key = "BRD", name = "Blackrock Depths", type = "dungeon", min = 52, max = 60, zone = "Blackrock Mountain", key_item = "Shadowforge Key" },
    { key = "LBRS", name = "Lower Blackrock Spire", type = "dungeon", min = 55, max = 60, zone = "Blackrock Mountain" },
    { key = "UBRS", name = "Upper Blackrock Spire", type = "dungeon", min = 58, max = 60, zone = "Blackrock Mountain", size = 10, key_item = "Seal of Ascension" },
    { key = "DME", name = "Dire Maul: East", type = "dungeon", min = 55, max = 60, zone = "Feralas" },
    { key = "DMW", name = "Dire Maul: West", type = "dungeon", min = 57, max = 60, zone = "Feralas", key_item = "Crescent Key" },
    { key = "DMN", name = "Dire Maul: North", type = "dungeon", min = 57, max = 60, zone = "Feralas", key_item = "Crescent Key" },
    { key = "STRATL", name = "Stratholme: Live", type = "dungeon", min = 58, max = 60, zone = "Eastern Plaguelands" },
    { key = "STRATUD", name = "Stratholme: Undead", type = "dungeon", min = 58, max = 60, zone = "Eastern Plaguelands", key_item = "Key to the City (service entrance)" },
    { key = "SCHOLO", name = "Scholomance", type = "dungeon", min = 58, max = 60, zone = "Western Plaguelands", key_item = "Skeleton Key" },
}

---------------------------------------------------------------------------
-- Raid preparation presets. Quantities are recommended minimums.
-- role-specific lists merge onto "all"; protection lists are encounter driven.
---------------------------------------------------------------------------
D.PRESETS = {
    GENERIC = {
        name = "Generic Raid Night", durability = 80, bagSlots = 6,
        all = { { 13446, 5 } },
        TANK = { { 13445, 2 }, { 13455, 2 }, { 3825, 2 } },
        HEALER = { { 13444, 5 }, { 20007, 2 } },
        DPS = {},
        MELEE = { { 13452, 2 }, { 9206, 2 }, { 12404, 2 } },
        CASTER = { { 13454, 2 }, { 13444, 3 }, { 20749, 1 } },
        buffs = { flask = false, food = true, elixir = true },
    },
    MC = {
        name = "Molten Core", durability = 85, bagSlots = 8, base = "GENERIC",
        all = { { 13457, 3 } }, buffs = { flask = false, food = true, elixir = true },
        note = "Fire protection for Ragnaros and Baron Geddon. Decursers for Lucifron and Shazzrah.",
    },
    ONY = { name = "Onyxia's Lair", durability = 80, base = "GENERIC", all = { { 13457, 1 } } },
    BWL = {
        name = "Blackwing Lair", durability = 90, bagSlots = 8, base = "GENERIC",
        all = { { 13457, 3 }, { 13446, 8 } }, buffs = { flask = true, food = true, elixir = true },
        note = "Onyxia Scale Cloak equipped for Nefarian. Fire protection for Vaelastrasz and Ebonroc.",
    },
    ZG = { name = "Zul'Gurub", durability = 80, base = "GENERIC", all = { { 13458, 1 } } },
    AQ40 = {
        name = "Temple of Ahn'Qiraj", durability = 90, bagSlots = 10, base = "GENERIC",
        all = { { 13458, 4 }, { 13446, 8 } }, buffs = { flask = true, food = true, elixir = true },
        note = "Nature protection for Huhuran and Viscidus. Frost weapons/wands for Viscidus.",
    },
    NAXX = {
        name = "Naxxramas", durability = 95, bagSlots = 10, base = "GENERIC",
        all = { { 13459, 3 }, { 13456, 2 }, { 13446, 10 } }, buffs = { flask = true, food = true, elixir = true },
        note = "Frost resistance for Sapphiron, shadow protection for Loatheb.",
    },
}

---------------------------------------------------------------------------
-- Attunements / key progression. auto: quest IDs (completed) or item IDs (owned).
---------------------------------------------------------------------------
D.ATTUNEMENTS = {
    { key = "mc", name = "Molten Core attunement", raid = "MC", quests = { 7848 },
        guide = "Quest 'Attunement to the Core' from Lothos Riftwaker at the Molten Core portal in Blackrock Mountain. Retrieve a Core Fragment from Blackrock Depths (near the end of the Lothos quest area). Officers can also summon players inside once one person is attuned." },
    { key = "ony", name = "Onyxia: Drakefire Amulet", raid = "ONY", quests = { 6502, 6602 }, items = { 16309 },
        guide = "Alliance: Marshal Windsor / Great Masquerade chain starting in Burning Steppes. Horde: Warlord Rexxar chain in Desolace leading to 'Blood of the Black Dragon Champion' (UBRS). Ends with the Drakefire Amulet." },
    { key = "bwl", name = "Blackwing Lair: Blackhand's Command", raid = "BWL", quests = { 7761 },
        guide = "Loot 'Blackhand's Command' from Scarshield Quartermaster in Lower Blackrock Spire (outside, near the UBRS door). Read it to receive the quest, then touch the orb at the BWL entrance." },
    { key = "ubrs", name = "Seal of Ascension (UBRS key)", items = { 12344 },
        guide = "Quest 'Seal of Ascension' from Vaelan in LBRS. Collect three gemstones from LBRS bosses, then forge the seal at the Altar of Thorns (General Drakkisath's Brand in Blackrock Mountain)." },
    { key = "scholo", name = "Skeleton Key (Scholomance)", quests = { 5505, 5511 }, items = { 13704 },
        guide = "Alliance: Chillwind Camp chain ending with 'The Key to Scholomance'. Horde: Bulwark chain. Requires Viewing Room quest and the Imp Delivery to Leonid Barthalomew." },
    { key = "brd", name = "Shadowforge Key (BRD)", quests = { 3802 }, items = { 11000 },
        guide = "Quest 'Dark Iron Legacy' from Franclorn Forgewright's ghost in Blackrock Mountain. Kill Fineous Darkvire in BRD for Ironfel, place it at the Shrine of Thaurissan." },
    { key = "strat", name = "Key to the City (Stratholme)", items = { 12382 },
        guide = "Drops from Magistrate Barthilas in Stratholme Live. Opens the service entrance to Undead side." },
    { key = "dm", name = "Crescent Key (Dire Maul)", items = { 18249 },
        guide = "Drops from Pusillin in Dire Maul East after the chase. Opens Dire Maul West and North doors." },
    { key = "naxx", name = "Naxxramas attunement", raid = "NAXX",
        guide = "Argent Dawn: Honored or higher, then pay at the Archmage Angela Dosantos at Light's Hope Chapel (gold cost scales with reputation; Exalted is free)." },
}

D.REPUTATIONS = {
    { id = 529, name = "Argent Dawn" }, { id = 576, name = "Timbermaw Hold" }, { id = 609, name = "Cenarion Circle" },
    { id = 749, name = "Hydraxian Waterlords" }, { id = 270, name = "Zandalar Tribe" }, { id = 910, name = "Brood of Nozdormu" },
    { id = 59, name = "Thorium Brotherhood" },
}
D.STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

---------------------------------------------------------------------------
-- Class spells
---------------------------------------------------------------------------
D.SPELL_RITUAL_OF_SUMMONING = 698
D.MAGE_PORTALS = {
    { spell = 10059, name = "Portal: Stormwind", city = "Stormwind" },
    { spell = 11416, name = "Portal: Ironforge", city = "Ironforge" },
    { spell = 11419, name = "Portal: Darnassus", city = "Darnassus" },
    { spell = 11417, name = "Portal: Orgrimmar", city = "Orgrimmar" },
    { spell = 11418, name = "Portal: Undercity", city = "Undercity" },
    { spell = 11420, name = "Portal: Thunder Bluff", city = "Thunder Bluff" },
}
D.REZ_CLASSES = { PRIEST = "Resurrection", PALADIN = "Redemption", SHAMAN = "Ancestral Spirit", DRUID = "Rebirth" }

D.ASSIGN_CATEGORIES = {
    { key = "TANK", name = "Tanks", color = { 0.45, 0.65, 1 } },
    { key = "HEAL", name = "Healers", color = { 0.35, 0.95, 0.5 } },
    { key = "INT", name = "Interrupts", color = { 1, 0.75, 0.3 } },
    { key = "DISPEL", name = "Dispels / Decurse", color = { 0.7, 0.5, 1 } },
    { key = "CC", name = "Crowd Control", color = { 0.4, 0.85, 0.95 } },
    { key = "MARK", name = "Target Marks", color = { 1, 0.9, 0.3 } },
    { key = "RES", name = "Resurrection", color = { 1, 1, 0.75 } },
    { key = "MECH", name = "Mechanics", color = { 0.95, 0.35, 0.35 } },
    { key = "BUFF", name = "Buffs / Blessings / Auras", color = { 0.95, 0.65, 0.85 } },
    { key = "CURSE", name = "Curses", color = { 0.6, 0.3, 0.9 } },
    { key = "CD", name = "Cooldowns (Innervate, Soulstone, Totems)", color = { 0.55, 0.9, 0.8 } },
}
D.ASSIGN_BY_KEY = {}
for _, c in ipairs(D.ASSIGN_CATEGORIES) do D.ASSIGN_BY_KEY[c.key] = c end

D.RAID_MARKS = { "{star}", "{circle}", "{diamond}", "{triangle}", "{moon}", "{square}", "{cross}", "{skull}" }
D.RAID_MARK_NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

D.SOUNDS = {
    { key = "none", name = "None" },
    { key = "RAID_WARNING", name = "Raid Warning", id = 8959 },
    { key = "READY_CHECK", name = "Ready Check", id = 8960 },
    { key = "TELL_MESSAGE", name = "Whisper", id = 3081 },
    { key = "IG_QUEST_LIST_COMPLETE", name = "Quest Complete", id = 878 },
    { key = "IG_MAINMENU_OPEN", name = "Soft Click", id = 850 },
    { key = "AUCTION_WINDOW_OPEN", name = "Bell", id = 5274 },
}

function D.InstanceByKey(key)
    for _, i in ipairs(D.INSTANCES) do if i.key == key then return i end end
    if ns.db then
        for _, i in ipairs(ns.db.global.customInstances or {}) do if i.key == key then return i end end
    end
end

function D.AllInstances(kind)
    local out = {}
    for _, i in ipairs(D.INSTANCES) do if not kind or i.type == kind then out[#out + 1] = i end end
    if ns.db then
        for _, i in ipairs(ns.db.global.customInstances or {}) do if not kind or i.type == kind then out[#out + 1] = i end end
    end
    return out
end

function D.ItemName(id)
    id = tonumber(id)
    if not id then return "?" end
    local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
    if name and not ns.IsSecret(name) then return name end
    if D.ITEMS[id] then return D.ITEMS[id].name end
    local custom = ns.db and ns.db.global.itemNames[id]
    if custom then return custom end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return "item:" .. id
end

function D.ItemIcon(id)
    if not id then return 134400 end
    if C_Item and C_Item.GetItemIconByID then
        local icon = C_Item.GetItemIconByID(id)
        if icon then return icon end
    end
    return 134400 -- question mark
end
