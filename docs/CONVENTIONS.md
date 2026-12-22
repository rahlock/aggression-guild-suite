# Coding conventions

> Based on the multi-agent audit of 2026-12-19 (AGGRESSION 2.6.4 / 2.7.0). File paths are relative to `AGGRESSION/`. Keep this file current when the code changes.

## 2. De-facto coding conventions (match these in new work)

1. **File header**: `-- AGGRESSION :: <Dir>/<File>.lua` followed by a prose paragraph on purpose and data sources.
   Every file has one.
2. **Namespace**: `local addonName, ns = ...` (Init) / `local _, ns = ...` (all others). No library globals.
   The only exported global is `AGGRESSION_API` (or `AGGRESSION_TEST_API`) = `ns`.
3. **Upvalue aliases at file top**: `local T, U, UI = ns.Theme, ns.U, ns.UI` and `local Sync, D, P = ns.Sync, ns.Data, ns.Player`.
   WoW API functions are **not** cached as locals. They are looked up as globals at call time, usually with a feature
   test (`C_X and C_X.Fn or LegacyFn`). This is deliberate for Forever compatibility. Keep it.
4. **Subsystem tables**: `local X = {}; ns.X = X` with colon methods (`function Sync:Put`). Pure helpers use dot
   (`P.ItemID`, `M.ListKey`). There is no class hierarchy. The only metatable OOP is `Module` (Init.lua:395-425).
5. **Modules**: `local M = ns:NewModule("key", { title=, icon=, order=, core=true })` plus `ns.<Name> = M` for
   cross-module access. Lifecycle is `OnEnable` (at PLAYER_LOGIN), `BuildPage(page)` (lazy, first open) and `RefreshPage(page)`.
   Modules call `M:Refresh()` (debounced 0.15 s, only if the page is visible) after data changes.
6. **Events**: never create your own event frame. Use `self:RegisterEvent(ev, fn)` (module) or `ns:RegisterEvent` (core).
   Handler signature is `fn(owner, event, ...)`, which is why handlers start with `function(_, _, arg1, ...)`.
   Every dispatch is wrapped in `ns.Try`.
7. **Internal bus**: `ns.On(owner, "MSG", fn)` / `ns.Emit("MSG", ...)`. Upper-snake message names. The hub is
   `STORE_CHANGED(store, rec, old, sender)`, where `sender == nil` means a local write and `store == "*"` means a rebind.
8. **Timers**: `ns.After`, `ns.Ticker`, `ns.Debounce(key, delay, fn)` (all pcall-wrapped). Use raw `C_Timer` only for
   cancellable tickers (RaidCheck.lua:1304).
9. **Error handling**: wrap anything user-triggered or remote-triggered in `ns.Try(site, fn, ...)`. Errors print once per
   site and go into `db.global.errors` (capped at 50). Every UI callback in Widgets goes through `ns.Try`.
10. **Secret-value / nil safety**: every value from the WoW API goes through `ns.Clean(v, fallback)` or `ns.IsSecret(v)`.
    Risky API calls go through `pcall`. Names always go through `ns.FullName` (storage key "First Last"),
    `ns.WhisperName` (chat/invite) and `ns.Short` (display).
11. **Data writes**: shared data only through `Sync:Put / Update / Delete` on a store declared with `Sync:DefineStore`.
    Each store has an `authority(sender, new, old)` rule. Per-character data goes in `ns.char`, account data in `ns.db.global`.
12. **UI**: build with `UI:Text/Button/Check/Input/Dropdown/Table/Toolbar/Modal/Form/Toast` and `T:Wrap(colorKey, text)`.
    Colour keys come from `ns.Theme.colors`. Never use Blizzard `UIDropDownMenu` (taint). Secure buttons only for
    `/target`, `/readycheck` and the countdown, parented to `UIParent`, hidden in `PLAYER_REGEN_DISABLED`.
13. **Naming**: PascalCase for functions and methods, camelCase for fields and locals, UPPER for constants
    (`M.SIZE`, `EXPIRY`). Store names are short lowercase strings (`"prof"`, `"rcheck"`). Comm message types are short
    UPPER (`PUT`, `TEAMINV`).
14. **Formatting**: 4-space indent. Single-line `if … then … end` is common. Comments explain *why* and the data source
    ("Wowhead: spell 433"). Lines are long (724 lines > 120 chars).
15. **Live/test isolation**: anything global or persistent must branch on `ns.TEST` / use `ns.G`, `ns.SV`, and the
    Comm prefix (Init.lua:9-12, Comm.lua:13).
16. **Defer to the live copy**: anything that acts on the world or pops up (pop-ups, sounds, logos, invites, raid
    conversion or moves, surveys, secure buttons) returns early when `ns.DeferToLive("<module key>")` is true. It is
    only ever true in the test copy while the live copy is loaded with that module on. `ns.Notify` already does this
    (the test copy keeps only its chat line).

---

## 5. Safe integration points for future features

### 5.1 Adding a module / tab
1. Create `Modules/<Name>.lua` with the standard header, `local _, ns = ...`, the alias line, and
   `local M = ns:NewModule("<key>", { title=, icon=, order=, core=true })`, then `ns.<Name> = M`.
2. Add it to the TOC after its dependencies. Everything in `Core\*` and `UI\*` loads first, and `Core\Commands.lua`
   must stay last. Also add it to `AGGRESSION_Test.toc`.
3. Add `{ key = "<key>", text = "<Sub-tab>" [, officer = true] }` to the `pages` of the closest tab in `UI.GROUPS`
   (MainFrame.lua). The key must equal the module key; `ShowPage` falls back to Roster otherwise. A module that wants a
   count on its sub-tab and tab defines `M:TabCount()` (a number); `UpdateTabCounts` runs on changes of the `craft`
   and `summon` stores, so add your store there.
4. Implement `BuildPage(page)` (runs once, lazily) and `RefreshPage(page)`. Register events in `OnEnable`. Subscribe
   with `ns.On(M, "STORE_CHANGED", fn)` and call `M:Refresh()` (debounced, visibility-gated). Don't override `Refresh`.
5. Use `UI:*` widgets and `T` colours only. Secure actions need the overlay pattern (Summons.lua:134-194) and a
   `PLAYER_REGEN_DISABLED` hide.

### 5.2 Adding shared data
- `Sync:DefineStore("<name>", { scope="guild"|"officer", authority=fn(sender,new,old), maxAge=, expireField=, bulk=, alsoGroup=, strictRelay= })`
  at file scope.
- Always give an explicit `authority` and `maxAge`. Set `strictRelay = true` if the rule mentions rank.
- Write only via `Sync:Put/Update/Delete`. Read via `Sync:Get/All`.
- Never put remote strings into macrotext, `RunScript` or `loadstring`.
- Give every field a check in `fields =`. Free text uses `V.str(max)`, which also cleans it (`ns.SafeText`) when it is stored, so it is safe to show. Text inside lists or maps is not cleaned: clean it with `ns.SafeText` where it is shown.
- Officer-only data goes in `scope = "officer"` stores; the sync greeting on the guild channel never describes them.

### 5.3 Adding a comm message
- Register at file scope: `ns.Comm:RegisterHandler("TYPE", function(sender, d, dist, proto) … end)`.
  Existing types: `PUT PUTS HELLO HI SREQ GHELLO TEAMINV`. The namespace is flat, so pick a unique UPPER name.
- Always check `type(d) == "table"` and every field type. Check `dist`. Authorize the sender against
  `ns.Perm` / `ns.Guild`, not against message contents. Comm only delivers messages from guild members and people
  in my group; check which of the two your handler needs.
- Text from a message that is shown or printed goes through `ns.SafeText(text, max)` first.
- Send with `ns.Comm:Send(type, data, dist, target, bulk)`. Use `dist="GROUP"` to auto-pick the group channel.
  Bulk (`true`) is for large or background data.
- Messages are dropped during instance lockdown and when the target is offline. Design for loss: syncs repeat, so
  state should be idempotent and revision-based.
- Bump `ns.PROTOCOL` only with a compatibility plan. `env.p` is received but never checked today (Comm.lua:311).

### 5.4 Adding settings / per-character data
- Account settings: add a default in `DB.globalDefaults` (Database.lua:13). New keys merge automatically via
  `U.Defaults`.
- Per character: add it to `DB.charDefaults` or lazily create `ns.char.x`.
- Renames or removals: add a `DB.SCHEMA` bump and a `Migrate` step (Database.lua:70-106).

### 5.5 Hooks available but unused
`OnInitialize` (at ADDON_LOADED), `Module:Setting`, and the bus messages `DB_READY`, `LOGOUT`, `GROUP_LEFT`,
`MOTD_CHANGED`, `PEER_HELLO`, `SYNC_REQUESTED`, `COMM_LOCKDOWN_ENDED`, `PRESENCE_CHANGED`, `MODULE_UPDATED`.
Use these before adding new plumbing.

### 5.6 Shared-system blast radius (review before touching)
| System | Dependents |
|---|---|
| `Core/Init` (`FullName`, `Try`, `Debounce`, `RegisterEventFor`) | everything |
| `Sync` (`Apply`/`Newer`/`CanWrite`) | all 10 stores |
| `Comm:Send/Pump` | Sync + RaidTeams |
| `UI:Table` | 9 tables across 7 modules |
| `ns.Guild.members` / `group` shape | Perm, Summons, RaidCheck, RaidTeams, Members, Professions |

---

