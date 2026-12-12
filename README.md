# AGGRESSION Guild Suite

Guild addon for WoW Forever: members, professions, attunements (incl. Attune addon users), raid consumables, ready check, 10-man raid team invites and summons.

Download: https://www.curseforge.com/wow/addons/aggression-guild-suite

Type `/agg` in game to open it. See [AGGRESSION/README.md](AGGRESSION/README.md) for what each tab does.

## Repository layout

- `AGGRESSION/` – the addon itself (this folder is what goes in `Interface/AddOns`).
- `tests/` – automated tests that run the addon outside the game (`python3 tests/test_v2.py`, needs `pip install lupa`).
- `tools/make_test.py` – builds the side-by-side test copy `AGGRESSION_Test` (`/aggr`).
- `tools/gen_consumes.py` – regenerates the built-in consumable lists.
- `tools/gen_recipes.py` – regenerates the built-in recipe list (`Modules/RecipeData.lua`) from Wowhead's WoW Forever data.

## Releasing an update

1. Raise `## Version:` in `AGGRESSION/AGGRESSION.toc` and add a `## <version>` section at the top of `AGGRESSION/CHANGELOG.md`.
2. Create a tag with exactly that version (for example `2.2.0`), from GitHub's **Releases → Draft a new release** or `git tag 2.2.0 && git push origin 2.2.0`.
3. The **Release** workflow builds `AGGRESSION-<version>.zip`, uploads it to CurseForge and attaches it to a GitHub release. CurseForge then reviews the file before it goes public.

The workflow needs the repository secret `CF_API_KEY` (a CurseForge API token).
