# Implementation decisions (ADR log)

Add an entry for every decision a future developer would otherwise have to rediscover. Newest last.

## D1. Private namespace, no libraries (existing)
All code shares `local _, ns = ...`; the only global is `AGGRESSION_API` / `AGGRESSION_TEST_API`. No Ace3/LibStub. Keeps the addon self-contained on a client where library availability is unknown.

## D2. API looked up at call time with feature tests (existing)
WoW API functions are not cached as locals; calls use `C_X and C_X.Fn or Legacy` with pcall and `ns.Clean` for secret values. Forever runs on the Midnight Retail engine with many legacy globals missing, so this is deliberate. See `FOREVER-COMPAT.md`.

## D3. Custom menus instead of UIDropDownMenu (existing)
Avoids taint into Blizzard frames. Do not reintroduce `UIDropDownMenu`.

## D4. Last-writer-wins replicated stores with per-store authority (existing)
All shared data goes through `Sync:DefineStore` stores. Improvements tighten this model (validation, authority checks) rather than replacing it.

## D5. Live and test builds from one tree (2026-12-19)
The test build `AGGRESSION_Test` (`/aggr`) is generated from `AGGRESSION/` by `tools/make_test.py`; `ns.TEST` switches globals, SavedVariables, slash command and comm prefixes. Never hand-copy files into the test folder.

## D6. Audit first, no rewrites (2026-12-19)
The 2026-12-19 audit found the codebase consistent and lint-clean. Improvements are incremental; large files (RaidCheck.lua, RaidTeams.lua) are only split when a feature has to change them, with the harness passing before and after.

## D7. Old 2.0-era docs retired (2026-12-19)
Earlier 2.0-era design notes (outside this repo) described 21 modules and `/aggr` sub-commands that no longer exist. `docs/` is now the source of truth.

## D8. Only guild and group members are heard; free text is cleaned when stored (2026-12-20)
`Comm` drops messages from anyone who isn't in the guild roster or my group, after letting them wait 90 s (longer than the 60 s roster poll, and a roster refresh is requested) for a roster update so new members and a slow roster aren't lost. Free text in records is cleaned with `ns.SafeText` when it is stored (local and remote) rather than at every place it is shown, because the same fields feed tabs, toasts, chat lines and tooltips. Cleaning is idempotent, so a cleaned record is identical on every client that passes it on. Only top-level `V.str` fields are cleaned: profession recipes are stored as `|`-separated strings inside a list.

## D9. Raid-frame glow copies the frame's position instead of anchoring to it (2026-12-20)
The 2.7.0 summon glow used `SetAllPoints(raidFrame)` and copied the raid frame's strata every 0.5 s, and scanned ~3,200 global frame names per lit player each time (audit M8). An insecure frame anchored to a protected raid frame can no longer be moved or hidden in combat, and Forever can return secret strata. The glow is now a plain frame on UIParent, placed from the raid frame's `GetLeft`/`GetBottom`/`GetWidth`/`GetHeight` and effective scale (secret-guarded), re-read 10 times a second while shown. It trails a moving raid frame by up to 0.1 s, which is the accepted cost. Named frames are cached and rescanned only on group changes or, at most every 0.5 s, while a lit player has no visible frame. In the test copy the glow is skipped for players the live copy already lights.

## D10. Sync completion with SDONE, paced serving (2026-12-20)
Audit H3: a store was marked synced when the request went out, and a big first-login sync overflowed the 400-part send queue, so lost records were never asked for again. The server now ends each answer with SDONE (records sent per store, echoing the request id) and the requester marks a store synced only when that many have arrived; a stalled transfer from an SDONE-capable peer is asked again (at most twice). The server feeds its answers into the send queue at the rate it drains (below 48 bulk parts, one message per requester in turn) instead of queuing everything at once. Chosen over a bigger queue cap, which only moves the limit, and over per-record acknowledgements, which would add traffic. The change is additive: older clients ignore `id`, `sd` and SDONE, and records from older servers are still taken; only the "synced" mark waits for SDONE, for an older peer the store is marked synced once its answer goes quiet, as before. Known limits: the "already in step" rule (no peer has more and one has the same max revision and count) trusts two numbers from a digest, which is acceptable because it only applies when nobody offers more; and every requester picks the same best peer, so when more than 20 log in at once the extra ones rely on the automatic retry.

## D11. One "defer to live copy" helper (2026-12-20)
Audit M6: with `AGGRESSION` and `AGGRESSION_Test` loaded together both opened the Ready Check window and countdown logo, both notified, and both converted and rearranged the raid (the two copies undid each other's moves). Each module had grown its own check. `ns.DeferToLive(moduleKey)` (Init.lua) is now the single test: true only in the test copy, while the live copy is loaded and has that module enabled. Notifications from the test copy keep their chat line, so test-only events (from other testers on the `AGGT` prefixes) are still seen, without a second pop-up or sound.

## D12. One Escape, one dialog; dialogs on FULLSCREEN (2026-12-22)
The game hides every shown frame named in `UISpecialFrames` on one Escape, so a dialog took the main window with it. Only the newest open dialog is listed now, and the windows come back into the list one frame after the last dialog closes (the game may still be walking the list for that key press). Chosen over an `OnKeyDown` handler, which would need keyboard propagation calls that are restricted in combat. Dialogs moved from DIALOG to FULLSCREEN because the secure Summon and Ready Check buttons sit on DIALOG over the window and took clicks meant for a dialog; moving the secure buttons below the main window's strata was not possible without changing the window too.

## D13. Four tabs with sub-tabs (2026-12-22)
Eight bottom tabs left no room for another page. Pages are now grouped in `UI.GROUPS` under Guild, Crafting, Raid and Officer, like the bottom and top tabs of the classic Friends window. Only the navigation changed: page keys, module pages, `ShowPage`/`Open`/`Toggle` and the saved `lastTab` are the same, so no migration is needed and an older version can read the same saved data. The sub-tabs use the existing `UI:SubTabs` push buttons rather than `PanelTopTabButtonTemplate`, which is UNVERIFIED on Forever. The proposed "Classic flat tabs" option was left out: a second navigation would have to be tested and kept in step, and the change can be tried in the test copy first.

## D14. Summons page: one list, no side panel (2026-12-22)
The maintainer found the page bloated. The Warlocks table, the how-to line and the exact coordinates took space from the requests. The request list is now the only table; warlocks are a footer button with a tooltip and a menu, so no function was removed; the how-to line moved to the tooltips and the empty list. Location and Going to stay separate columns because a warlock needs both. The list stays a `UI:Table` because the secure Summon buttons are laid over its row buttons.

## D15. Progression page: raid lockouts instead of old attunements and reputations (2026-12-22)
The page listed attunements for three raids that aren't released and five reputations nobody used, so it was mostly empty or Unknown. It now shows who can raid what this lockout. Choices:
- **Extends the `prog` store** (`raids`, `raidsAt`) instead of adding one: same owner, same authority, and older versions store and relay the extra fields.
- **Hidden, not removed:** `hidden = true` on a raid in `M.RAIDS` only affects display. Scanning and the shared fields are unchanged, so nothing breaks for older versions and a raid returns by removing the flag.
- **Unknown is never Free.** A reading stops counting when the member was online more than 6 hours after it. An unchanged reading is confirmed every 4 hours so that members who play stay known; a new kill or an ended lockout is sent once. Members can't report from inside a raid and may log out there, so a reading also stops counting for a raid when the guild roster showed the member inside it afterwards (`meta.inRaid`, local only).
- **An empty raid list is believed only when it is empty twice**, and never over a lockout that is still running, because the list can be empty right after login.
- **Read and sent outside instances only**, 5 to 25 s after leaving, because addon messages are blocked inside and a raid leaves together. Reputation gained inside is shared once, after leaving.
- **Members without the addon** can't be looked up, so raiders with AGGRESSION note the guild members in their zone at each boss kill (`raidseen` store, one record per raider). It is published after leaving, once the raider's own lockout gives the end time, and only when it adds something the guild doesn't know yet, so a full raid sends one or two records instead of twenty. The count is a minimum. A member's own reading always wins while it counts, nobody else's notes change what I see about myself, and being seen never makes anyone Free. `noLocks` in a member's own record hides them from this too; a new PC takes that choice over from the record and keeps it as its own setting, so sharing has to be switched on again on each PC. Members without the addon have no switch, which the README says.
- **On by default, with a switch in Options**, disclosed in the changelog and README.

## D16. Own gear picture for the Options button (2026-12-22)
The game's `INV_Misc_Gear_01` is a grey photo-like item icon that is unreadable at 20 px, and the maintainer disliked it. `Media/Gear.tga` is drawn by `tools/gen_gear.py`, so it doesn't depend on which Blizzard textures exist on Forever.
