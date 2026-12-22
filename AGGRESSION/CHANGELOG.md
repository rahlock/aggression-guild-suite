# Changelog

## 2.9.0
Guild > Progression now answers "who can raid what this lockout?". 2.7.2 and later work together; members on older versions show Unknown for raid lockouts until they update.

### Progression
- One list with a column each for the **Onyxia attunement** and the **Onyxia**, **Hyjal** and **Barrow Deeps** lockouts: Free, Cleared, or bosses killed such as "5 of 13".
- The new **Show** filter lists who still needs the Onyxia attunement, or who is free for each raid. Only level 60s with a known lockout status are listed as free.
- Point at a member for a sorted overview: attunement, raids, the time their lockouts end and their standing with The Watchers and the Argent Dawn.
- **Members without AGGRESSION** can show up too: when a boss dies, raiders who have it note which guild members were there. Those show as, for example, "3+ of 8" until the lockout ends.
- Molten Core, Blackwing Lair and Naxxramas are hidden until they open on WoW Forever. The separate Reputations list is gone; reputations are still shared as before.

### Shared with the guild
- AGGRESSION now shares your raid lockouts (raid, bosses killed, end time) with guild members who use AGGRESSION. To stop, untick **Share my raid lockouts with the guild** in Options. Your AGGRESSION then also stops noting others, and nobody sees your lockouts from their notes.

### Interface
- Options is a button that says so again, instead of a gear.

## 2.8.0
A new layout. Every page is still there and nothing about shared data changes, so 2.7.2 and later work together.

### Four tabs instead of eight
- **Guild:** Members and Progression (was Attuned).
- **Crafting:** Crafters (was Professions) and Requests (was Crafting).
- **Raid:** Ready Check, Prep (was Consumables) and Summons.
- **Officer:** Raid Teams. Only officers see this tab.
- The pages of a tab are buttons under the guild name. Each tab opens on the page you used last there.
- The Raid tab counts summons: for warlocks the ones they can take or have taken, for everyone else their own request. Crafting still counts open requests.
- The minimap button's right-click menu lists the pages under their tab.

### Simpler Summons page
- The list of requests uses the full width. Each player's status and waiting time now sit right next to the name, followed by where they're going and their zone. Point at a row for the exact location.
- The Warlocks list is now a button at the bottom, such as "Warlocks: 2 ready, 5 online". Point at it to see who and where, click it to whisper one.
- The status of your own request moved to the bottom, and Cancel only shows while you have one.
- Players who have logged off are listed as Offline.

## 2.7.3
Interface fixes. Nothing about shared data changes, so 2.7.2 and 2.7.3 work together.

### Lists
- **Crafting** shows when each request was asked, newest first. **Summons** shows how long each player has been waiting, longest first. Both lists used to be in no particular order.
- The sorted column shows an arrow for the direction.
- **Members:** a click selects a member, a double-click opens the profile (a single click used to open it).
- **Set main character** opens a window with a search box instead of a menu with the whole guild in it. Other long menus show arrows when there is more to scroll.
- **Summons:** full names fit in the Warlocks list. A dot shows who is ready (green), online (white) or offline (grey).

### Ready Check
- The tab draws at full size and starts higher up, so more players fit. When not everyone fits there is a scroll bar and a "+N more below" note.
- Missing buffs and consumables also get a red X, so you don't have to tell them apart by colour.
- Right-clicking a player opens a menu (Whisper, View profile) instead of starting a whisper at once.

### Windows and notices
- Escape closes the dialog on top first and leaves the AGGRESSION window open; press it again to close the window.
- Dialogs always open above the Summon and Start Ready Check buttons.
- Pop-up notices show longer text on up to three lines and move aside when the Ready Check window is open.
- Options is now a gear button, opens only once, and offers window scales from 70% to 130%.
- Enter submits a form, and skill level fields only take numbers.
- Cancelling a crafting request and going back to the built-in consumables list now ask first.
- Errors on the Crafting and Raid Teams tabs show as a notice instead of a chat line.
- "Show login message" works on every login, not only the first one. Turn it off in Options if you don't want it.
- Tidier footers on Professions, Attuned and Summons.

## 2.7.2
Everyone in the guild should update: the sync fix works fully once the players you sync from have 2.7.2 too.

### Fixes, security and sync
- **Shared data no longer goes missing after a sync.** Before, AGGRESSION counted a sync as done as soon as it asked for the data, so records lost on the way (for example a big professions sync on first login) were never asked for again. Now a sync only counts as done once everything has arrived; if something is missing it asks again by itself.
- Big syncs are sent at the pace the game allows instead of all at once, so the send queue no longer overflows and throws data away.
- "Sync now" also lists the data that is still syncing.

- With the test copy (/aggr) loaded next to AGGRESSION, only AGGRESSION pops up the Ready Check window, shows the countdown logo, plays notification sounds and pop-ups, and turns a team group into a raid or moves raid members. The test copy still writes its own chat lines.

- Consumables: the bank count now reads every bank tab and no longer counts the keyring as bank; items in the reagent bag count as carried.
- Professions: a skill of 0 reported by the profession window no longer replaces your real skill level, and looking at someone else's linked or guild profession window never shares their recipes as yours.

### Ready Check
- In combat the game hides buffs from addons. The Ready Check window now says buffs can't be read right now and keeps showing the last buffs it saw, instead of showing everyone as missing everything.
- Flasks, elixirs, food and weapon oils are recognised again by the spell they cast (this lookup never worked on WoW Forever before).
- Ready / Not Ready: Blizzard's own ready-check window only closes once the game has confirmed your answer, so if the answer didn't go through you can still click it there. Your row turns green or red when the answer is confirmed.

## 2.7.1
Includes everything planned for 2.7.0, which was never released on its own. Everyone in the guild should update.

### New
- **Members:** each member's class icon is shown next to their class, and a dot in front of the Status column shows who is online (green), away (yellow), busy (red) or offline (grey).
- **Resizable window:** drag the grip in the bottom-right corner to make the AGGRESSION window bigger or smaller (from 800 x 440 up to 1400 x 900). The size is remembered, and Options > Reset position puts it back to normal. Window scale in Options still works as before.
- **Consumables:** warriors now have a flask on their list. Fury and Arms: Flask of Natural Aggression (its crit bonus works only in the Hyjal zones; elsewhere it gives 30 Stamina), with Flask of the Titans as the optional pick for raids outside Hyjal. Protection: Flask of the Titans, with Flask of Natural Precision as the optional Hyjal pick. Lists an officer already edited in game stay as they are.
- **Summons highlight:** when a summon request pops up, that player is highlighted in purple: their row on the Summons tab, and their raid or party frame (a purple border and soft glow laid over it). Several requests light up several players. The highlight goes away when the request is done, cancelled or taken by another warlock, or after 2 minutes; right-click the row and pick "Stop highlighting" to clear it sooner.
  - Works with Blizzard's raid and party frames (including the default party frames), ElvUI, Grid2, Cell, VuhDo, HealBot and pfUI, and with any raid-frame addon LibGetFrame knows (it comes with WeakAuras). The raid frames themselves are never changed: AGGRESSION only lays its own see-through frame on top, so nothing breaks or gets blocked in combat. If the player's frame isn't on screen, only the Summons tab row is highlighted.
- **Ready Check:** your own character is always at the top of the list, with a gold stripe and a light gold background. Everyone else keeps the raid-group order.

### Changed
- **Summons:** typing `123` asks for a summon in **guild chat only**. A 123 in say, yell, party, raid or a public channel no longer adds a request.
- **Summons:** typing `123` again while you're still waiting reminds the warlocks (at most once a minute) instead of doing nothing. Once a warlock has taken the request, a repeat stays quiet.
- **Summons:** the **Let Go** button is gone. A warlock who took a request just presses **Done** to end it. If they can't summon, the requester can press **Cancel** and ask again, and raid leads (or any warlock, for a request typed as 123 in chat) can still clear it.

### Fixes, security and sync
- AGGRESSION only listens to guild members and people in your group; messages from anyone else are ignored. Someone who just joined the guild is heard as soon as the guild list shows them.
- Text other players write (summon destinations, craft notes, team messages and the like) is shown as plain text: colour codes, links, icons and line breaks are removed. Notes saved by earlier versions are cleaned up automatically.
- The sync greeting sent to the whole guild no longer mentions officer-only data.
- Shared data is no longer lost when the game briefly blocks addon messages (for example inside an instance): AGGRESSION waits and sends it again.
- The raid-frame highlight costs almost nothing and keeps working in combat.
- With the test copy (/aggr) loaded next to AGGRESSION, a summon request pops up and glows once, not twice.
- Options: the Ready Check setting is now called "Pop up the Ready Check window in dungeons and raids", so it fits in the Options window at every scale.

## 2.6.5
Security and stability update. Everyone in the guild should update, officers first.
- Summons: the **Summon** button only ever targets a raid or party member, or a player with a normal character name. "123" summon requests are only taken from guild members and people in your group.
- Shared guild data is checked more carefully before it's saved. Officer-only settings (consumable lists, permissions, raid teams, and alt links or profession entries an officer made for someone) are only taken from officers.
- If your own data ever reaches someone in the wrong form, AGGRESSION sends your real data again so it's put right for everyone online.
- A damaged record from another player can no longer break the Professions, Attuned, Summons or Crafting tabs or the item tooltips. Damaged records saved by earlier versions are cleaned up automatically.
- Addon messages use less memory.
- After a login with nobody online to sync from, the next sync fetches everything instead of only recent changes.
- Until your officers update, alt links and profession entries made by officers may take a little longer to reach players who just joined.

## 2.6.4
- Item tooltips: the "Crafted by" names no longer keep switching while you hover an item. They're always in the same order: online first, then highest skill, then by name.
- Options: new "Show "Crafted by" on item tooltips" setting (on by default) to turn the AGGRESSION lines on item tooltips off.
- Item tooltips: with the test copy (/aggr) loaded next to AGGRESSION, the tooltip no longer shows a second AGGRESSION block from the test copy.

## 2.6.3
- Summons: a request made by typing 123 in chat no longer shows "wants a summon to nil" in the pop-up; it says "typed 123 for a summon".
- Ready Check: elixirs, flasks, Jujus, Blasted Lands buffs and other consumables someone has on are now recognised even when that item isn't in your game's item cache (e.g. a warlock checking a warrior's Elixir of Greater Strength). They're matched by the buff's spell id from Wowhead WoW Forever, so they show as on instead of "in bags" or missing.
- Ready Check: the Ready Check window only pops up by itself inside a dungeon or raid. Elsewhere the ready check works as normal and the window is still on the Ready Check tab.
- Summons: the "Summon request" pop-up is highlighted (purple border, stripe and a soft pulsing glow) so it stands out from other notices.

## 2.6.2
- No more "No player named ... is currently playing" spam: AGGRESSION no longer keeps sending sync whispers to someone who just logged off, skips players the guild list shows offline, and hides that line when it was caused by its own background whisper (your own whispers still show it).
- Raid Teams: moving players into raid group 1 / 2 is now an option per team (Team Settings, off by default). When on, it only happens in a 10-man raid. In a 20- or 40-man raid nobody is moved, and only officers / GM move anyone, so members without officer rank no longer get errors from it.

## 2.6.1
- Countdown logo fades out smoothly over the last 4 seconds and is gone at 0, instead of staying until the pull.
- Ready Check: **Countdown 15** now starts your boss-mod pull timer when you use one: BigWigs (`/pull 15`) or DBM (`/dbm pull 15`), so everyone gets the pull bar and sounds. Without either it is WoW's own countdown, as before.
- Ready Check: "Everyone is ready!" no longer overlaps the Ready / Buffs / Flasks totals in the pop-up; it now sits on the left of the top row.

## 2.6.0
- **Tabs reordered:** Members, Professions, Crafting, Consumables, Summons, Ready Check, Attuned, Raid Teams (officers only).
- **Crafting requests are back, slimmer**, on the new **Crafting** tab: one list (Item, From, Crafter, Status) with one or two buttons per row, a search box and "Only mine / for me". The tab shows how many are open, e.g. "Crafting (2)".
- To ask: press **New Request** on the Crafting tab, pick the item from every recipe in the game - all 2,166 Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring, Cooking and First Aid recipes from Wowhead's WoW Forever database (type to narrow it down); choose quantity and crafter (or anyone who can make it) and add a short note. The materials are shown like the profession window: item icons with have/need on them. **Request** on Professions (after searching an item) and next to a recipe in someone's recipe list open the same box, already filled in.
- The Crafters column shows how many guild members have shared that recipe. For recipes nobody has shared yet, members with that profession at the skill it needs get the notice and can accept it.
- Crafters who can make it get a pop-up notice, then press **Accept** and **Done** (or **Let Go**). The requester can **Cancel** and is told when it's accepted and done. Finished requests drop off the list; old ones clear after 14 days.

## 2.5.1
- **Raid Teams start empty.** Groups are no longer pre-filled from the sheet; officers drag players in, and a player stays in their slot until an officer swaps or removes them. Sheet names saved by 2.5.0 are cleared; players an officer already dragged in are kept.
- **Raid Teams is officers only.** The tab (and its minimap menu entry) is hidden from everyone else, and only officers can turn a team's invites on or off, move players or change team settings. Team leaders who aren't officers still send the invites when their team is on.
- Officers are worked out from the live guild roster: the Guild Master, plus the ranks your guild has set up with officer chat. (If the game doesn't share rank settings, the top two ranks count, as before.) Promotions, demotions and leaving the guild take effect on the next roster update, no reload needed.
- Every client checks the sender's real guild rank before accepting a team change. Members can no longer pass on made-up team or permission records that claim an officer wrote them.

## 2.5.0
- **New: Raid Teams tab** for the four 10-man teams (Team Marco, Team Rah, Team Somburz, Team Exigaet), pre-filled from the guild's 10-man sheet: two groups of five, the raid leader, optional assistants and an **Invites ON / OFF** toggle per team (all start OFF).
- Typing a team's name (e.g. `Team Marco`) in guild chat gets that one player a raid invite from the team leader's AGGRESSION, if that team is ON. The player doesn't need the addon; the leader (or an assistant, when the leader is offline) does. Only one person ever invites; nobody is invited twice in 30 seconds; players already in the raid, a full raid (10/10) and a leader who isn't group leader/assistant are handled and explained. A party is turned into a raid automatically.
- The tab looks like the raid window: pick a team at the top, then **Group 1** and **Group 2** with five slots each (class colour, level, class, crown on the leader) and the guild list on the right. Drag online members into a slot, drag between slots to swap, drag a player back to the list to remove them, right-click to make someone leader. (Or click a member, then click a slot.)
- A player is on one team at a time: dragging them into a team takes them off their old team.
- When team players join the raid, the leader's AGGRESSION moves them into raid group 1 or 2 to match the team sheet (swapping out someone who doesn't belong there if the group is full). Never in combat; needs raid leader or assistant.
- Officers, raid-lead ranks and each team's own leader/assistants can flip the toggle, edit the rosters and open **Team Settings** (name, leader, assistants, "only invite players on this roster").
- **Attuned tab:** members who use the **Attune** addon now show up even if you don't have Attune and they don't have AGGRESSION. AGGRESSION asks Attune users for their data the same silent way Attune's own guild survey does, and picks up steps Attune shares when they complete. Cells read **Attuned**, **Not Attuned** or **Unknown** (no data yet). Partial or missing data is never shown as Not Attuned.
- When the game drops part of a long sync message, the rest of that message is no longer sent (the receiver could only throw it away). The debug line for it now says what happened.
- Attune data that one AGGRESSION user hears is shared with the rest of the guild's AGGRESSION users, so members stay known after they log off. Only one AGGRESSION user (the first by name who is online) asks Attune users automatically, every 30 minutes, because every ask makes each Attune user send back all their steps. **Refresh** on the Attuned tab still asks right away.
- Raid Teams: a team party becomes a raid as soon as the first player joins; a team can't be named "123".
- Code clean-up: removed unused 2.0 leftovers (old data tables, helper functions, activity sampling and the activity feed) and their saved data. Your settings, ticks, professions and window position are kept.
- Attunement rescans no longer re-send unchanged data to the guild.
- **Crafting Market removed** completely (tab, requests, notices, saved requests and the "Request a Craft" buttons on Professions).

## 2.4.2
- Fixed: "Updated your <profession>... shared with the guild" was printed, and your recipes re-sent to the guild, every time a profession window updated (every craft). Now it only happens when your skill or recipes really change, and the "Updated your…" chat message is gone entirely.

## 2.4.1
- **Ready Check, Weapon column:** an oil or stone and an imbue (spellstone, firestone or poison) stack, so they are now two separate requirements. Spellstones and firestones are applied to the weapon like oils. Each item a player carries is shown: bright when it is applied, shaded when it is only in bags. AGGRESSION reads which enhancements are on from the weapon itself.
- Everything that is in bags but not used yet is shaded (grey) in the Ready Check; things in use are bright.
- The Ready Check pop-up is a smaller box near the top of the screen (drag it anywhere; it remembers where). No more repeated "Ready Check" titles: the top line just shows the time left, with Ready / Not Ready in the middle.
- Shorter player tooltip: only buffs they have or are missing, one line per requirement coloured green (on), grey (in bags) or red (missing).

## 2.4.0
- **Ready Check understands every kind of raid preparation** and accepts any valid alternative:
  - 58 preparation groups covering 190+ WoW Forever items (ids checked against Wowhead's WoW Forever database): flasks (including the Natural flasks), elixirs by stat, Blasted Lands buffs, jujus, every raid food, alcohol, Dragonbreath Chili, weapon oils, stones, poisons, spellstones and firestones, healing / mana / rage / spellblasting / frenzy / mender's / protection / utility potions, runes, healthstones, mana gems, explosives and more.
  - Elixirs follow WoW Forever's rules: no Battle / Guardian split, one per stat. Elixir of the Mongoose, Elixir of Cunning or Elixir of Greater Agility all count for "Agility elixir"; Juju Power or Elixir of the Grizzly for "Strength elixir"; any raid food for "Food buff"; any oil, stone, poison or held spellstone for "Weapon oil / stone".
  - Each player's requirements come from the must-haves on their spec's Consumables list, merged into groups so nothing is asked for twice.
  - The Weapon column shows each oil, stone, spellstone or firestone a player carries, with counts (bright when applied).
  - Every requirement shows as active (green count), in bags (count) or missing (red). The tooltip lists each one by name, what they use, and any extra buffs they have on.
  - Bags are counted from bags only (the bank doesn't come to the raid). A player still eating isn't counted as fed until the buff is on.
  - **Report Missing** puts the most important first (not ready, raid buffs, flask, food, weapon) and sums the rest up per player, so it fits in one chat line.

## 2.3.0
- New **Ready Check** tab, and a Ready Check window that pops up by itself the moment a ready check starts (Options can turn that off). One row per player, with icons:
  - **Player** with their ready answer, and big Ready / Not Ready buttons for your own answer
  - **Raid buffs**: Fortitude, Mark of the Wild, Arcane Intellect, Divine Spirit, Shadow Protection and paladin blessings (shaded when not on)
  - **Consumes**: flask and elixirs on, plus their spec's must-haves in their bags with counts
  - **Food**: food buff on, plus their food in bags
  - **Weapon**: oil / stone applied, plus how many in bags
  - **Durability** and **Missing** (how many things they're missing)
  - Raid buffs are recognised in any game language (matched through the game's own spell names)
  - Totals (Ready, Buffs, Flasks, Food, Consumes) count out of the raid size (10, 20 or 40) in a raid, and a line shows Battle Shout, Trueshot Aura and Totems with how many classes can give them
  - The Battle Shout / Trueshot Aura / Totems line uses class colours
  - Countdowns show a see-through AGGRESSION logo behind WoW's big countdown numbers from 10 seconds (Options can turn it off)
  - **Start Ready Check** and **Countdown 15** buttons (raid leader or assistant), and **Report Missing**, which puts a short "who is missing what" list in your chat box
  - Bags, weapon and durability come from members with AGGRESSION; WoW Forever blocks addon messages inside instances, so these are sent before zoning in.
- **Summons:** warlocks click **Summon** next to a player: it takes the request, invites them if they aren't in your group, and targets them so you can cast Ritual of Summoning yourself. Click **Done** when they arrive.
  - Typing `123` in guild, party or raid chat asks for a summon (`agg` no longer does).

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
  - typing `123` in guild chat adds a summon request, even for players without AGGRESSION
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
