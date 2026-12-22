# Known issues

> From the multi-agent audit of 2026-12-19 (live 2.6.4 and 2.7.0 on `main`). File paths are relative to `AGGRESSION/`. Remove an entry in the same commit that fixes it. "Client" means the behaviour still has to be confirmed in game.

**Security findings are not listed here.** Several were found and are tracked privately by the maintainer until fixes ship. Do not open public issues with exploit details; report them to the maintainer directly.

## High
- None open.

## Medium
- **Ready / Not Ready buttons** call `C_PartyInfo.ConfirmReadyCheck` from an addon button, which may be blocked on Forever (`HasRestrictions`). Since 2.7.2 Blizzard's frame stays up until the game confirms the answer, so nothing is lost, but whether the buttons work at all still has to be checked. Client.
- **Professions index rebuild** costs 50–380 ms after every roster update; **Ready Check window** rebuilds all rows per record, per aura change and every second, with no debounce.
- **2.7.0 raid-frame glow** (Summons): the cost and combat problems found by the audit are fixed (frame cache, no anchoring to raid frames, secret-value guards; see DECISIONS D9). Still to check in game: the glow lines up with raid and party frames at different UI and raid-frame scales, shows in combat with no ADDON_ACTION_BLOCKED, and appears once with live and test copies loaded. Frame lists that skip numbers (HealBot, VuhDo unverified) would miss frames after a gap of 3. Client.
- **Team leaders matched by first name only** (RaidTeams). Forever names are "First Surname".

## Low
- 2.9.0 boss-kill notes still to check in game: `ENCOUNTER_END` or `BOSS_KILL` fires in the Forever raids, and the raid list shows the same zone for everyone inside. If either fails, members without AGGRESSION stay Unknown. The length of a lockout per raid (7 days assumed, so notes from the last lockout could count for a shorter new one if that last lockout was never read on this PC). Client.
- 2.9.0 Progression still to check in game: a running lockout (only an ended one has been seen so far), the map IDs of Hyjal Summit (2981) and The Barrow Deeps (3052) with the name as fallback, boss totals, The Watchers faction ID (2819), the zone the guild roster shows for a member inside a raid and after logging out there (expected: the raid's name; it makes them Unknown instead of Free), and that the filter row and summary line fit at the smallest window. Client.
- 2.8.0 Summons page still to check in game: long names fit the Status column at the smallest window, the Warlocks menu opens above its button and clicks on it never reach a Summon button underneath. Client.
- 2.8.0 four tabs still to check in game: the marked sub-tab is clear next to a page's own button row (Progression, Raid Teams), no Summon or Ready Check button stays behind when switching pages, and switching pages in combat causes no ADDON_ACTION_BLOCKED. Client.
- 2.7.3 interface fixes still to check in game: the gear icon (`Media/Gear.tga` since 2.9.0) and header sort arrows draw, notices wrap (`SetMaxLines`), Ready Check columns fit at full size, one Escape closes one dialog. Client.
- Addon Compartment right-click toggles the window instead of opening Options: Blizzard passes the button name as a string but the handler reads `info.buttonName`.
- Dialogs create a new frame every time they open.
- `CRAFT_SHOW` is a Classic-only event (dead registration). `ConvertToRaid` is called from a chat event (restricted; client).
- `SYNC_BOUND` fires before modules are enabled; harmless today because Attunements and Professions work around it.
- Dead plumbing: module enable/disable, officer and group store scopes, 9 internal messages without listeners. The protocol version is sent but never checked.
- `ns.Debounce` keeps the first call rather than the last, so a spec change can publish up to 20 s late.
- About 76 hard-coded colour codes bypass `UI/Theme.lua`.
