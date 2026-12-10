# AGGRESSION 2.0

A guild addon for **World of Warcraft: Forever** (interface 16001), styled after the
classic Guild window: dark dialog panel, gold headings, standard buttons and tabs.

Type **/agg** (or click the minimap button) to open it. There are no other commands.
The window has four tabs along the bottom:

## Ready Check
- Has its own **Ready Check** tab, and pops up by itself the moment a ready check starts.
- One row per player: ready answer, raid buffs, consumes (flask, elixirs and must-haves in bags), food, weapon oil/stone, durability and how many things they're missing.
- Totals count out of the raid size (10, 20 or 40), plus Battle Shout, Trueshot Aura and Totems.
- **Start Ready Check**, **Countdown 15** and **Report Missing** buttons. Countdowns show the AGGRESSION logo above WoW's countdown numbers.
- Bags, weapon and durability show for members with AGGRESSION.

## Summons
- A one-line hint under the request bar says what to do next.
- Type where you want to go, or pick a raid or your group leader's location from the list,
  and press **Request Summon**. Your location is shared and kept up to date while you wait.
- **Or just type `123` in guild, party or raid chat.** It works even without AGGRESSION: everyone
  with AGGRESSION sees the request, with the player's zone from the guild roster.
  Only a message that is exactly `123` counts.
- Warlocks see **Player, Where they are, Going to, Status** and press **Summon**: it takes the
  request, invites the player if needed and targets them, so you can cast Ritual of Summoning.
  Then press **Done** (or **Let Go** to give it back). Warlocks can also clear requests made in chat.
- Warlocks can tick **I can summon**; the Warlocks list on the right shows who is
  Ready / Online / Offline.
- Casting Ritual of Summoning marks the request "Being summoned"; for AGGRESSION users,
  accepting the summon and arriving completes it automatically.
- **Show finished requests** shows completed and cancelled ones.

## Attunements
- **Raids** view: Member, Level, Molten Core, Onyxia, Blackwing Lair, Naxxramas.
- **Reputations** view: Argent Dawn, Hydraxian Waterlords, Zandalar Tribe,
  Cenarion Circle, Brood of Nozdormu.
- Filters: Level 60 only, Online only, member search.
- Cells read **Complete**, a percentage / **Not started**, or **Unknown** (grey).
  Unknown means nobody has reported data for that member. Nothing is guessed.
- Data sources:
  - Guild members running AGGRESSION report their own attunement quests and
    reputations.
  - If you have the **Attune** addon (Cixi Delmont), AGGRESSION also reads Attune's
    saved guild survey data (`Attune_DB`). Members who only use Attune still show
    their real progress, and your own Attune progress is shared with guildmates who
    don't have Attune.
  - Attune's WoW Forever build doesn't track Molten Core, so MC comes only from
    AGGRESSION users.
- Hover a row to see each value and where it came from.

## Professions
- Directory with **Members, Profession 1 (Level), Profession 2 (Level), Status**.
- Search by name, profession or **item** (e.g. "flask" lists everyone who can craft a
  flask), filter by profession, show online members only.
- **Request a Craft**, **View Recipes**, **Whisper**, **My Professions**.
  Officers can also use **Set Professions** for members without the addon.
- Skills and recipes, including each recipe's materials, are shared automatically when
  a member opens their profession window.

## Crafting Market
- **New Request**:
  1. Pick the item from the recipes known in the guild.
  2. Check the required profession and the materials (with how many you have), tick
     **I have the materials**, optionally choose a crafter, and submit.
- Board columns: **Item, Required Profession, Requested By, Crafter, Status**.
- Filters: Open requests, Requests I can craft, My requests, Accepted by me, Completed.
- Crafters press **Accept**, then **Complete**. The requester can **Cancel**.
- Click a request to see its materials and note.

## Members
- Guild roster: Member, Class, Level, Rank, Status. Search by name, filter by class, level
  and online/offline.
- Click a member for their profile: rank, status, professions, attunements, main and alts.
- On your alt, open its profile and press **This is an Alt of...** to link it to your main.
  Officers can link any member.

## Consumes
1. Pick a class.
2. Pick a spec (the specs from the guild's consumables page, e.g. Warrior Fury / Arms / Protection).
3. Tick each consumable as you pack it.
- Every class and spec comes with its list already filled in: Consumable (with icon), Category,
  Quantity and Ready. Grey "(optional)" items are only needed for some fights.
- Ticks are saved per character and per spec.
- Officers use **Edit List** to change any list; changes sync to everyone. The built-in lists
  live in `Modules/ConsumesData.lua`.

## Install
Copy the `AGGRESSION` folder into
`World of Warcraft\_forever_\Interface\AddOns\` and `/reload`.
Everything syncs automatically between guild members who have the addon.
The **Options** button (top right of the window) has these settings:
- minimap button
- notices and sounds
- window scale
- Sync now
- reset the window position
