-- AGGRESSION :: Core/Data.lua
-- Static game data. Item and spell IDs are Classic-era IDs; WoW Forever is built on the
-- original Azeroth so most still apply.
-- Used by Professions, Consumables, Summons (raid list) and Attunements (standings).
local _, ns = ...
local D = {}
ns.Data = D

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

-- "Well Fed" style food buff detection.
D.FOOD_BUFF_SPELLS = { 19705, 19706, 19708, 19709, 19710, 19711, 24799, 25661, 18191, 18192, 18193, 18194, 18222, 22730, 25694, 25941 }

---------------------------------------------------------------------------
-- Instances (the Summons destination list uses the raids).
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
    { key = "BARROW", name = "Barrow Deeps", type = "raid", size = 10, zone = "", level = 60, bosses = {}, note = "WoW Forever raid. Add bosses and notes in the Strategy library." },
    { key = "HYJAL", name = "Hyjal Summit", type = "raid", size = 20, zone = "Mount Hyjal", level = 60, bosses = {}, note = "WoW Forever raid. Add bosses and notes in the Strategy library." },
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

D.STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

---------------------------------------------------------------------------
-- Class spells
---------------------------------------------------------------------------
D.SPELL_RITUAL_OF_SUMMONING = 698

D.SOUNDS = {
    { key = "none", name = "None" },
    { key = "RAID_WARNING", name = "Raid Warning", id = 8959 },
    { key = "READY_CHECK", name = "Ready Check", id = 8960 },
    { key = "TELL_MESSAGE", name = "Whisper", id = 3081 },
    { key = "IG_QUEST_LIST_COMPLETE", name = "Quest Complete", id = 878 },
    { key = "IG_MAINMENU_OPEN", name = "Soft Click", id = 850 },
    { key = "AUCTION_WINDOW_OPEN", name = "Bell", id = 5274 },
}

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
