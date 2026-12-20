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
