# AGGRESSION Guild Suite: notes for development sessions

World of Warcraft **WoW Forever** guild addon (`## Interface: 16001`), Lua 5.1. The addon is in `AGGRESSION/`; `tests/` and `tools/` are tooling. Published on CurseForge; this repository is **public**.

Read before changing code: `docs/ARCHITECTURE.md`, `docs/CONVENTIONS.md`, `docs/FOREVER-COMPAT.md`, `docs/KNOWN-ISSUES.md`, `docs/UI-GUIDELINES.md`. Process and test commands: `docs/TESTING.md`. Decisions: `docs/DECISIONS.md`.

## Rules
- Preserve existing functionality. Don't rebuild a working module without a clear technical reason, and record the reason in `docs/DECISIONS.md`.
- **Never assume Retail or Classic API exists on Forever.** It runs on the Midnight Retail engine with many legacy globals missing and secret values in combat. Verify each new API against `docs/FOREVER-COMPAT.md` or Blizzard's `forever` UI source branch and label it VERIFIED / LIKELY / UNVERIFIED.
- Follow `docs/CONVENTIONS.md`: `ns` namespace only, `ns:NewModule`, events via `RegisterEvent`, shared data only through `Sync` stores with an explicit `authority`, UI only through `ns.UI` widgets and `ns.Theme` colours, `ns.Try` around callbacks, `ns.Clean` on API values.
- Treat every addon message as hostile: check the sender, field types and sizes; never put remote text into macros, `RunScript` or chat output without sanitising it.
- Anything that acts on the world (invites, raid moves, ready check, notifications, secure buttons) must not run twice when `AGGRESSION` and `AGGRESSION_Test` are both loaded.
- Before editing a shared system (Init, Comm, Sync, Database, Widgets, Dialogs, MainFrame) check its dependants in `docs/ARCHITECTURE.md`. One agent per file at a time; parallel agents use separate worktrees.
- Work on a branch, never directly on `main`. Run the gates in `docs/TESTING.md`; a reviewer who didn't write the change reviews it.
- Regenerate data files with `tools/gen_*.py`; build the test copy with `tools/make_test.py`.
- Each release change raises `## Version:` and adds a `CHANGELOG.md` section in the same PR. Update `docs/` and `docs/KNOWN-ISSUES.md` with the code.
- **Never push a tag**: a tag push publishes to CurseForge. Ask the maintainer before merging or pushing to `main`.
- Don't put security exploit details in this public repo (commits, docs, issues, PR text) before a fix has shipped.
- Claude can't run the WoW client; list what the maintainer must test in game.
