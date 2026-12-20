# Development and testing procedures

## Repository layout
- `AGGRESSION/` is the addon (what goes in `Interface/AddOns`). Everything else is tooling.
- `tests/` headless tests: Lua 5.1 runtimes per simulated player via `lupa`, WoW API stub in `tests/wowstub.lua`.
- `tools/make_test.py` builds the side-by-side test copy `AGGRESSION_Test` (`/aggr`, own SavedVariables and comm prefixes) into `build/`.
- `tools/gen_*.py` regenerate the data files (recipes, consumables, prep groups). Don't hand-edit generated data.
- `.github/workflows/release.yml` builds and uploads to CurseForge **whenever a version tag is pushed**. Only the maintainer pushes tags.

## Branch and review flow
1. **Plan:** list the modules, stores, comm messages and APIs touched. Check `ARCHITECTURE.md` (dependants of anything shared) and `FOREVER-COMPAT.md` (every new API VERIFIED, or LIKELY with an in-game test planned).
2. **Implement** on `feature/<name>` or `fix/<name>` from `main`. Parallel agents use separate git worktrees, and only one agent edits a given file at a time. Changes to Init, Comm, Sync, Database, Widgets, Dialogs or MainFrame need an architecture check first.
3. **Automated gates** (below) pass, with no new luacheck warnings.
4. **Independent review** by someone (or an agent) who did not write the change: correctness, Forever API, comm input validation, live/test coexistence.
5. **In-game test** with `python3 tools/make_test.py` and the copy in `build/AGGRESSION_Test` installed next to the live addon.
6. **Release:** raise `## Version:` in `AGGRESSION/AGGRESSION.toc`, add the `CHANGELOG.md` section in the same PR, merge, then the maintainer tags the release.

## Automated gates
```sh
pip install lupa                      # once
for t in tests/test_*.py; do python3 "$t" || echo "FAILED $t"; done   # each must end "0 failure(s)"
for f in $(git ls-files 'AGGRESSION/*.lua'); do luac5.1 -p "$f" || echo "SYNTAX $f"; done
luacheck AGGRESSION -q                # baseline on 2.7.0: 0 errors; don't add warnings or globals
```
Add a test in `tests/` for each bug fix, including malformed or wrong-typed records for any store or comm handler you touch.

The stub is not the real client: taint, protected actions, secret values, real throttle limits and layout are only covered by the in-game test.

## In-game checklist (maintainer)
- `/reload` with the test copy, no Lua errors (`/console scriptErrors 1` or BugSack).
- Open every tab; nothing overlaps; ESC closes.
- For anything touching secure buttons, raid frames, invites, ready check or raid moves: test in and out of combat, in a party and a raid, and inside an instance.
- Two clients in the guild: data syncs both ways after `/reload`.
