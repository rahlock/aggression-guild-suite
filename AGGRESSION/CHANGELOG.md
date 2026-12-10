# Changelog

## 2.3.0
- New **Ready Check** window. It opens by itself when a ready check starts (Options can turn that off), or from the **Ready Check** button on the Consumables tab. One row per player, with icons:
  - **Player** with their ready answer, and big Ready / Not Ready buttons for your own answer
  - **Raid buffs**: Fortitude, Mark of the Wild, Arcane Intellect, Divine Spirit, Shadow Protection and paladin blessings (shaded when not on)
  - **Consumes**: flask and elixirs on, plus their spec's must-haves in their bags with counts
  - **Food**: food buff on, plus their food in bags
  - **Weapon**: oil / stone applied, plus how many in bags
  - **Durability** and **Missing** (how many things they're missing)
  - Totals (Ready, Buffs, Flasks, Food, Consumes) count out of the raid size (10, 20 or 40) in a raid, and a line shows Battle Shout, Trueshot Aura and Totems with how many classes can give them
  - The Battle Shout / Trueshot Aura / Totems line uses class colours
  - Countdowns show the AGGRESSION logo with a big number and "PULL!" at zero (Options can turn it off)
  - **Start Ready Check** and **Countdown 15** buttons (raid leader or assistant), and **Report Missing**, which puts a short "who is missing what" list in your chat box
  - Bags, weapon and durability come from members with AGGRESSION; WoW Forever blocks addon messages inside instances, so these are sent before zoning in.
- **Summons:** clicking **I'll Summon** now invites the player to your group if they aren't in it, and a **Summon** button appears on your screen once they join. Click it to cast Ritual of Summoning on them, then click **Done** in AGGRESSION when they arrive.
  - The Summon button is separate from the AGGRESSION window (WoW only lets addons change spell buttons out of combat), so you can close the window and still use it.

## 2.2.0
- **Consumables** now count what you have: the Quantity column is now **Have**, counting your bags and your bank (red at 0, green once you have some). How many to bring is up to you.
  - The bank is counted each time you open it (WoW only lets addons read it while it is open) and remembered for that character.
  - Items you have tick themselves as Ready; you can still tick the rest yourself.

## 2.1.0
- "Sync now" (Options) prints a short report: who is online with the addon, whose professions
  you have, and message counts, to help find sync problems.
- The header now reads "N online with the AGGRESSION addon".
- **Summons** made easier:
  - a one-line hint says what to do next (different for warlocks)
  - quick pick for raids and the group leader's location; plainer buttons (I'll Summon, Done, Let Go)
  - typing `123` or `agg` in guild chat adds a summon request, even for players without AGGRESSION
- New **Members** tab:
  - guild roster with Member, Class, Level, Rank and Status
  - search plus class, level and online/offline filters
  - click a member to open their profile: rank, status, professions, attunements and main/alt links
  - a character can mark itself as an alt of a main; officers can do it for anyone
- New **Consumes** tab:
  - pick a class, then a spec, and tick off consumables as you pack them
  - all 37 class/spec lists come preconfigured from the guild's consumables page:
    - recommended items are mandatory, with the page's quantity
    - items the page lists at 0 are optional
  - shows Consumable (with icon), Category, Quantity and Ready; no prices or DPS figures
  - ticks are saved per character and per spec
  - officers can edit, add or remove items, change quantity, category, mandatory/optional and notes; changes sync to the guild
  - officers can switch a list back to the built-in version
- The addon can run as a separate test copy (folder AGGRESSION_Test, command /aggr) next to the
  live addon (/agg), with its own saved data and sync channel.

## 2.0.0 - classic redesign
- New look based on the classic Guild window:
  - dialog border and gold title plate
  - bottom tabs
  - standard red buttons, check boxes and input boxes
  - Who-list column headers and classic scroll bars
  - no gradients or animations
  - solid backgrounds
- New AG logo: round portrait on the main window, plus the minimap button, the AddOns list
  icon, the Options dialog and pop-up notices.
- Command Center (dashboard) and the Settings page were removed. The addon opens straight
  into Summons; a small Options dialog holds the few remaining settings.
- Summons: one simple board (Request, Accept, Complete, Cancel) with live location and a
  warlock list. Clickers, raid summon and the history tabs were removed.
- Attunements:
  - raid table (MC, Onyxia, BWL, Naxxramas) and raid reputation table
  - filters for level 60, online and member search
  - reads the Attune addon's saved data
  - members without any data show as Unknown, never as missing; manual "mark done" was removed
- Professions: one directory table (Members, Profession 1, Profession 2, Status) with
  item search. Coverage, rare recipes and leveling statistics were removed.
- Crafting Market:
  - new request dialog: item, required profession, materials, "I have the materials"
  - board columns: Item, Required Profession, Requested By, Crafter, Status
  - Accept / Complete flow
- Recipe materials now sync with professions, so everyone can see what an item needs.

## 1.1.1
- `/agg` is now the only command; it opens and closes AGGRESSION. All `/aggr` sub-commands were removed.
- Guild chat commands (`!summon`, `!profs`, `!craft`, `!request`, ...) were removed; the addon never posts or replies in guild chat on its own.

## 1.1.0 — focused build
- AGGRESSION now covers three areas: **Summons**, **Crafting** (Professions + Crafting Market) and **Attunements**. The other modules were removed.
- Professions: new **Members** tab listing each guild member's two professions plus secondary skills, with a **Request** button.
- Officers can set professions for members who don't have the addon. Members without the addon can use `!profs Alchemy 300 Herbalism 275`.
- Attunements: the page opens on a **guild attunement grid** (Molten Core, Onyxia, Blackwing Lair, Naxxramas, plus optional dungeon keys). It lists every guild member and marks those without the addon, with per-raid attuned counts.
- The dashboard tiles now show crafters online and Onyxia-attuned level 60s.

## 1.0.0 — initial release
Target: World of Warcraft: Forever 1.60.x (interface 16001).

### Core
- Modular architecture: 21 feature modules, each of which can be disabled.
- Shared stores synced over addon messages: last-writer-wins, rank-based permission checks, a separate officer channel, and login, group and full resync.
- Transport:
  - pools of 2 control and 3 bulk prefixes, each with its own throttle
  - chunking for long messages
  - message queueing during encounter lockdown
  - retries when sending fails
  - version checks between users
- Guild-chat command bridge for members without the addon: `!summon !craft !crafters !request !events !signup !lfg !where !help`.
- Secret-value guards throughout; no combat-log use; nothing called from protected (combat-locked) code paths.

### Interface
- Command center with sidebar navigation, global search, sync status, a resizable and movable window, and Esc to close.
- Custom widget set:
  - sortable virtual tables
  - tabs, cards, stat tiles, progress bars
  - forms, menus, toasts
- Minimap button with a quick menu, plus addon compartment integration.
- Info bar, raid assignment HUD, Auction House shopping panel.

### Modules
- Command Center
- Summons
- Raid Planner
- Readiness
- Assignments
- Strategy Library
- Buff Coverage
- Loot & Wishlists
- Attendance
- Professions
- Crafting Market
- Quartermaster
- Announcements
- Guild Directory
- Group Finder
- Progression
- Travel
- Class Tools
- Utilities
- Officer Tools
- Settings
