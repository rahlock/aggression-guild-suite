# Known issues

> From the multi-agent audit of 2026-12-19 (live 2.6.4 and 2.7.0 on `main`). File paths are relative to `AGGRESSION/`. Remove an entry in the same commit that fixes it. "Client" means the behaviour still has to be confirmed in game.

**Security findings are not listed here.** Several were found and are tracked privately by the maintainer until fixes ship. Do not open public issues with exploit details; report them to the maintainer directly.

## High
- **Sync can lose data permanently.** A first-login profession sync can overflow the 400-part send queue, and a store is marked synced when the request is sent rather than when data arrives, so dropped records are never asked for again (`Core/Comm.lua:182`, `Core/Sync.lua:338-341`). (Since 2.7.1, sends the game refuses with 11, addon-message lockdown, are kept and retried.)

## Medium
- **Aura reads in combat.** On Forever, auras read by index are secret in combat; the scan catches the error but still reports its data as valid, so the Ready Check can show everyone missing everything. Gate on `C_Secrets.ShouldAurasBeSecret()`. Client.
- **`GetItemSpell` does not exist on Forever** (`Modules/RaidCheck.lua:113,275`); use `C_Item.GetItemSpell`.
- **Ready / Not Ready buttons** call `ConfirmReadyCheck` (reached only through a deprecation shim) and then always hide Blizzard's ready-check frame, so a blocked answer is lost while the grid shows "ready". Client.
- **Live and test copies together** both open the Ready Check window and countdown logo, both notify, and both run raid auto-arrange, which can undo each other's swaps. Needs one "defer to live copy" helper. Until then, don't run both in a real raid.
- **Professions index rebuild** costs 50–380 ms after every roster update; **Ready Check window** rebuilds all rows per record, per aura change and every second, with no debounce.
- **2.7.0 raid-frame glow** (Summons): the cost and combat problems found by the audit are fixed (frame cache, no anchoring to raid frames, secret-value guards; see DECISIONS D9). Still to check in game: the glow lines up with raid and party frames at different UI and raid-frame scales, shows in combat with no ADDON_ACTION_BLOCKED, and appears once with live and test copies loaded. Frame lists that skip numbers (HealBot, VuhDo unverified) would miss frames after a gap of 3. Client.
- **Team leaders matched by first name only** (RaidTeams). Forever names are "First Surname".
- **Bank scan works by accident.** `BANK_CONTAINER` / `NUM_BANKBAGSLOTS` are undefined on Forever; reagent-bag items count as bank and bank tabs 6–7 are not scanned.
- **Profession skill may publish as 0** if `C_TradeSkillUI` reports 0 on Forever (reported by a Forever knowledge base). Client.

## Low
- Addon Compartment right-click toggles the window instead of opening Options: Blizzard passes the button name as a string but the handler reads `info.buttonName`.
- Summons and Crafting lists never sort: `defaultSort="t"` names a column that doesn't exist (`Modules/Summons.lua:409`, `Modules/CraftRequests.lua:312`).
- Consumables "Use Built-in List" and Crafting Cancel have no confirmation.
- Professions footer runs under the buttons; the search placeholder and the 170 px Warlocks panel truncate.
- Modals share DIALOG strata with the secure Summon/Ready buttons; toasts overlap the Ready Check pop-up; one ESC closes a dialog and the main window together.
- Dialogs and toasts create a new frame every time; Options can open twice.
- "Show login message" option does nothing after the first login (`Core/Init.lua:468`).
- `CRAFT_SHOW` is a Classic-only event (dead registration). `ConvertToRaid` is called from a chat event (restricted; client).
- `SYNC_BOUND` fires before modules are enabled; harmless today because Attunements and Professions work around it.
- Dead plumbing: module enable/disable, officer and group store scopes, 9 internal messages without listeners. The protocol version is sent but never checked.
- `ns.Debounce` keeps the first call rather than the last, so a spec change can publish up to 20 s late.
- About 76 hard-coded colour codes bypass `UI/Theme.lua`; `T:ApplyInset` ignores its alpha argument.
