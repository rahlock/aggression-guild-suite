"""Generates AGGRESSION/Modules/RaidCheckData.lua: raid preparation groups for the Ready Check.

Every item id comes from Wowhead's WoW Forever database (exact-name lookups saved in
prep_ids.txt) or from the spec lists (wowhead_ids.json). Nothing is typed in by hand.

A group is a set of items that do the same job, so any one of them counts:
  kind "buff"   - shows as a buff while active (flasks, elixirs, food, Blasted Lands, ...).
                  Active buff or the item in bags = prepared.
  kind "bags"   - used during the fight (potions, runes, explosives). In bags = prepared.
  kind "weapon" - weapon oils, stones, poisons, spellstones. Applied to the weapon (or a
                  spellstone/firestone held) = prepared; in bags = ready to apply.
Stacking (WoW Forever, see wowforever.be/kovarel.com raid consumables guides): one flask;
elixirs stack unless they give the same stat (only the strongest counts), so each stat is
one group; one Well Fed food; one Blasted Lands buff; per weapon one oil or stone plus one imbue
(spellstone, firestone, poison), which stack with each other.
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "AGGRESSION", "Modules", "RaidCheckData.lua")

# key, display name, column, kind, item names (best first)
GROUPS = [
    ("flask", "Flask", "consumes", "buff", ["Flask of the Titans", "Flask of Supreme Power", "Flask of Distilled Wisdom", "Flask of Chromatic Resistance", "Flask of Petrification", "Flask of Natural Accuracy", "Flask of Natural Aggression", "Flask of Natural Precision", "Flask of Natural Swiftness"]),
    ("el_strength", "Strength elixir", "consumes", "buff", ["Juju Power", "Elixir of the Grizzly", "Elixir of Greater Strength", "Elixir of Brute Force", "Elixir of Strength"]),
    ("el_agility", "Agility elixir", "consumes", "buff", ["Elixir of the Mongoose", "Elixir of Cunning", "Elixir of Greater Agility", "Elixir of Agility"]),
    ("el_attackpower", "Attack power elixir", "consumes", "buff", ["Juju Might", "Winterfall Firewater", "Distilled Firewater"]),
    ("el_spellpower", "Spell power elixir", "consumes", "buff", ["Greater Arcane Elixir", "Arcane Elixir"]),
    ("el_shadow", "Shadow power elixir", "consumes", "buff", ["Elixir of Shadow Power"]),
    ("el_fire", "Fire power elixir", "consumes", "buff", ["Elixir of Fire Power"]),
    ("el_frost", "Frost power elixir", "consumes", "buff", ["Elixir of Frost Power"]),
    ("el_nature", "Nature power elixir", "consumes", "buff", ["Elixir of Nature Power"]),
    ("el_holy", "Holy power elixir", "consumes", "buff", ["Elixir of Holy Power"]),
    ("el_healing", "Healing elixir", "consumes", "buff", ["Greater Cleric's Elixir", "Cleric's Elixir"]),
    ("el_intellect", "Intellect elixir", "consumes", "buff", ["Elixir of Greater Intellect", "Elixir of Intellect"]),
    ("el_spirit", "Spirit elixir", "consumes", "buff", ["Elixir of Greater Spirit", "Elixir of Spirit"]),
    ("el_crit", "Crit elixir", "consumes", "buff", ["Elixir of the Owl", "Elixir of Sages", "Elixir of the Whale"]),
    ("el_health", "Health elixir", "consumes", "buff", ["Elixir of the Phalanx", "Elixir of Greater Fortitude", "Elixir of Fortitude", "Elixir of Lesser Fortitude"]),
    ("el_armor", "Armor elixir", "consumes", "buff", ["Elixir of Greater Defense", "Elixir of Defense"]),
    ("el_manaregen", "Mana regen elixir", "consumes", "buff", ["Greater Mageblood Elixir", "Mageblood Elixir", "Elixir of Wicked Regeneration"]),
    ("el_hpregen", "Health regen elixir", "consumes", "buff", ["Major Troll's Blood Elixir", "Troll's Blood Elixir"]),
    ("el_force", "Physical damage elixir", "consumes", "buff", ["Elixir of Minor Force", "Bogling Root"]),
    ("el_gift", "Gift of Arthas", "consumes", "buff", ["Gift of Arthas"]),
    ("blasted", "Blasted Lands buff", "consumes", "buff", ["R.O.I.D.S.", "Ground Scorpok Assay", "Cerebral Cortex Compound", "Lung Juice Cocktail", "Gizzard Gum"]),
    ("juju_flurry", "Juju Flurry", "consumes", "bags", ["Juju Flurry"]),
    ("juju_resist", "Juju resistance", "consumes", "bags", ["Juju Ember", "Juju Chill"]),
    ("juju_other", "Juju (utility)", "consumes", "bags", ["Juju Escape", "Juju Guile"]),
    ("healing_potion", "Healing potion", "consumes", "bags", ["Major Healing Potion", "Major Discolored Healing Potion", "Superior Healing Potion", "Greater Healing Potion"]),
    ("mana_potion", "Mana potion", "consumes", "bags", ["Major Mana Potion", "Superior Mana Potion", "Greater Mana Potion"]),
    ("rejuv_potion", "Rejuvenation potion", "consumes", "bags", ["Major Rejuvenation Potion", "Wildvine Potion"]),
    ("rage_potion", "Rage potion", "consumes", "bags", ["Mighty Rage Potion", "Great Rage Potion"]),
    ("spellblasting", "Spellblasting potion", "consumes", "bags", ["Major Spellblasting Potion", "Superior Spellblasting Potion", "Greater Spellblasting Potion"]),
    ("frenzy", "Frenzy potion", "consumes", "bags", ["Major Frenzy Potion", "Superior Frenzy Potion", "Greater Frenzy Potion"]),
    ("menders", "Mender's potion", "consumes", "bags", ["Major Mender's Potion", "Superior Mender's Potion", "Greater Mender's Potion"]),
    ("aoe_potion", "Damage potion", "consumes", "bags", ["Potion of Venomous Blood", "Caustic Smog Potion", "Dragonfire Potion"]),
    ("slaying_potion", "Slaying potion", "consumes", "bags", ["Potion of Demon Slaying", "Potion of Beast Slaying"]),
    ("stoneshield", "Stoneshield potion", "consumes", "bags", ["Greater Stoneshield Potion"]),
    ("prot_fire", "Fire protection potion", "consumes", "bags", ["Greater Fire Protection Potion"]),
    ("prot_frost", "Frost protection potion", "consumes", "bags", ["Greater Frost Protection Potion"]),
    ("prot_nature", "Nature protection potion", "consumes", "bags", ["Greater Nature Protection Potion"]),
    ("prot_shadow", "Shadow protection potion", "consumes", "bags", ["Greater Shadow Protection Potion"]),
    ("prot_arcane", "Arcane protection potion", "consumes", "bags", ["Greater Arcane Protection Potion"]),
    ("prot_holy", "Holy protection potion", "consumes", "bags", ["Greater Holy Protection Potion"]),
    ("free_action", "Free Action potion", "consumes", "bags", ["Free Action Potion", "Living Action Potion"]),
    ("swiftness", "Swiftness potion", "consumes", "bags", ["Swiftness Potion"]),
    ("invisibility", "Invisibility potion", "consumes", "bags", ["Invisibility Potion", "Lesser Invisibility Potion"]),
    ("lip", "Limited Invulnerability Potion", "consumes", "bags", ["Limited Invulnerability Potion"]),
    ("purification", "Purification potion", "consumes", "bags", ["Purification Potion", "Restorative Potion"]),
    ("rune", "Demonic / Dark Rune", "consumes", "bags", ["Demonic Rune", "Dark Rune"]),
    ("healthstone", "Healthstone", "consumes", "bags", ["Major Healthstone", "Greater Healthstone", "Healthstone"]),
    ("mana_gem", "Mana gem", "consumes", "bags", ["Mana Ruby", "Mana Citrine", "Mana Jade"]),
    ("herb_heal", "Healing herb", "consumes", "bags", ["Whipper Root Tuber", "Night Dragon's Breath"]),
    ("thistle_tea", "Thistle Tea", "consumes", "bags", ["Thistle Tea"]),
    ("explosive", "Explosives", "consumes", "bags", ["Goblin Sapper Charge", "Dense Dynamite", "Thorium Grenade", "Dark Iron Bomb", "Arcane Bomb", "EZ-Thro Dark Bomb", "EZ-Thro Thorium Grenade", "EZ-Thro Mana Bomb", "SAF-T Clever Dynamite", "Ez-Thro Dynamite II"]),
    ("holy_water", "Stratholme Holy Water", "consumes", "bags", ["Stratholme Holy Water"]),
    ("frozen_rune", "Frozen Rune", "consumes", "bags", ["Frozen Rune"]),
    ("bandage", "Bandages", "consumes", "bags", ["Heavy Runecloth Bandage", "Runecloth Bandage"]),
    ("food", "Food buff", "food", "buff", ["Smoked Desert Dumplings", "Baked Salmon", "Lobster Stew", "Clam Linguine", "Savory Turtle Stew", "Bear Bruscitti", "Steaming Stag Steak", "Sage's Tea", "Wicked Smoothie", "Soaring Pamplona", "Bat Hachee", "Flank au Poivre", "Swiftstrike Steak", "Prehistoric Pulled Raptor", "Poached Sunscale Salmon", "Grilled Squid", "Nightfin Soup", "Runn Tum Tuber Surprise", "Monster Omelet", "Tender Wolf Steak", "Dirge's Kickin' Chimaerok Chops", "Sagefish Delight", "Spiced Chili Crab", "Heavy Kodo Stew", "Cooked Glossy Mightfish", "Alterac Manna Biscuit", "Sweetpaw Jam", "Blessed Sunfruit", "Blessed Sunfruit Juice"]),
    ("chili", "Dragonbreath Chili", "food", "buff", ["Dragonbreath Chili"]),
    ("alcohol", "Alcohol", "food", "buff", ["Rumsey Rum Black Label", "Rumsey Rum", "Kreeg's Stout Beatdown", "Gordok Green Grog"]),
    ("weapon", "Weapon oil / stone", "weapon", "weapon", ["Elemental Sharpening Stone", "Dense Sharpening Stone", "Consecrated Sharpening Stone", "Dense Weightstone", "Heavy Weightstone", "Brilliant Wizard Oil", "Wizard Oil", "Blessed Wizard Oil", "Lesser Wizard Oil", "Brilliant Mana Oil", "Lesser Mana Oil", "Shadow Oil", "Frost Oil"]),
    # Imbues stack with oils and stones (one of each per weapon).
    ("imbue", "Spellstone / firestone / poison", "weapon", "weapon", ["Major Spellstone", "Greater Spellstone", "Spellstone", "Major Firestone", "Greater Firestone", "Firestone", "Instant Poison VI", "Deadly Poison V", "Deadly Poison IV", "Crippling Poison II", "Mind-numbing Poison III", "Wound Poison IV", "Scroll of Imbue Greater Flame", "Scroll of Imbue Greater Frost", "Scroll of Imbue Precision"]),
]

# Spellstones and firestones: applied to the weapon in WoW Forever; listed as off-hand "Armor"
# in its item data, so holding one is also accepted.
HELD_STONES = ["Major Spellstone", "Greater Spellstone", "Spellstone", "Major Firestone", "Greater Firestone", "Firestone"]


def load_ids():
    ids = {}
    for line in open(os.path.join(HERE, "prep_ids.txt")):
        line = line.rstrip("\n")
        if not line:
            continue
        name, rest = line.split("=", 1)
        ids[name] = [(int(p.split(":")[0]), p.split(":")[1]) for p in rest.split(";")]
    spec = json.load(open(os.path.join(HERE, "wowhead_ids.json")))
    for name, (iid, icon) in spec.items():
        ids.setdefault(name, [(int(iid), icon)])
    return ids


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    ids = load_ids()
    lines = [
        "-- AGGRESSION :: Modules/RaidCheckData.lua",
        "-- GENERATED by tools/gen_prep.py - do not edit by hand.",
        "-- Raid preparation groups for the Ready Check. Item ids from Wowhead's WoW Forever",
        "-- database (exact-name lookups) and the spec lists. Any item in a group counts.",
        "local _, ns = ...",
        "",
        "-- ns.PrepGroups[key] = { name, col = consumes|food|weapon, kind = buff|bags|weapon, items = { itemID, ... } }",
        "-- ns.PrepItems[itemID] = { n = name, ic = icon, g = group key }",
        "ns.PrepGroups = {}",
        "ns.PrepItems = {}",
        "ns.PrepOrder = {}",
        "local function G(key, name, col, kind, items)",
        "    ns.PrepGroups[key] = { key = key, name = name, col = col, kind = kind, items = {} }",
        "    table.insert(ns.PrepOrder, key)",
        "    for _, it in ipairs(items) do",
        "        local id, n, ic = it[1], it[2], it[3]",
        "        table.insert(ns.PrepGroups[key].items, id)",
        "        ns.PrepItems[id] = ns.PrepItems[id] or { n = n, ic = ic, g = key }",
        "    end",
        "end",
        "",
    ]
    missing = []
    for key, name, col, kind, names in GROUPS:
        items = []
        for n in names:
            if n not in ids:
                missing.append(n)
                continue
            for iid, icon in ids[n]:
                items.append("{ %d, %s, %s }" % (iid, lua_str(n), lua_str(icon)))
        lines.append("G(%s, %s, %s, %s, {" % (lua_str(key), lua_str(name), lua_str(col), lua_str(kind)))
        for i in range(0, len(items), 3):
            lines.append("    " + ", ".join(items[i:i + 3]) + ",")
        lines.append("})")
    held = []
    for n in HELD_STONES:
        for iid, _ in ids.get(n, []):
            held.append(str(iid))
    lines.append("")
    lines.append("-- Off-hand items that count as the weapon enhancement when held (spellstones, firestones).")
    lines.append("ns.PrepHeldStones = { " + ", ".join("[%s] = true" % h for h in held) + " }")
    # The buff each item gives (its Use: spell on Wowhead WoW Forever), so an active buff is
    # recognised by spell id even when the item isn't in this client's item cache.
    # Food is left out: its Use: spell is the eating aura, not the Well Fed buff.
    spells = json.load(open(os.path.join(HERE, "prep_spells.json")))
    foodIds = set()
    for key, name, col, kind, names in GROUPS:
        if key == "food":
            for n in names:
                for iid, _ in ids.get(n, []):
                    foodIds.add(iid)
    lines.append("")
    lines.append("-- Buff spell each consumable applies (Wowhead WoW Forever): ns.PrepSpells[spellID] = { itemID, name }")
    lines.append("ns.PrepSpells = {")
    seen = set()
    for iid in sorted(spells, key=int):
        if int(iid) in foodIds:
            continue
        for sid, sname in spells[iid]:
            if sid in seen:
                continue
            seen.add(sid)
            lines.append("    [%d] = { %s, %s }," % (sid, iid, lua_str(sname)))
    lines.append("}")
    open(OUT, "w").write("\n".join(lines) + "\n")
    print("wrote", OUT, "groups:", len(GROUPS), "not found (skipped):", missing)


if __name__ == "__main__":
    main()
