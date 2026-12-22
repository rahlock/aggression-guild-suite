# WoW Forever compatibility

> Based on the multi-agent audit of 2026-12-19 (AGGRESSION 2.6.4 / 2.7.0). File paths are relative to `AGGRESSION/`. Keep this file current when the code changes.

## 0. Evidence base and labels

| Label | Meaning |
|---|---|
| **VERIFIED** | Backed by at least one primary source below, or by the addon's own CHANGELOG reporting the behaviour working in game. |
| **LIKELY** | Present in Blizzard's Forever source or the API dump, but its runtime behaviour in this exact use was not confirmed. |
| **UNVERIFIED** | No Forever-specific evidence was found. Test in game before relying on it. |

Primary sources used:

- **[SRC]** Blizzard UI source for the Forever client: `Gethe/wow-ui-source`, branch `forever` (https://github.com/Gethe/wow-ui-source/tree/forever).
  - All 643 generated API documentation files (`Blizzard_APIDocumentationGenerated`) were downloaded to `scratch/api/dl/docs/` and queried for each API. The flags read were `SecretArguments`, `SecretWhen*`, `HasRestrictions`, `RequiresUnitAuraAccess` and so on.
  - Also read: deprecation shims (`Blizzard_DeprecatedChatInfo`, `Blizzard_DeprecatedPartyInfo`), `Blizzard_Minimap/Mainline/AddonCompartment.lua`, `Blizzard_FrameXMLBase/Constants.lua`, and the SharedXML/UIPanelTemplates XML.
- **[DUMP]** An in-game API dump from the Forever client, build 1.60.1.69893: `data/forever_api.json` in https://github.com/Thunderz96/forever-addon-kit. It holds 6,045 global functions, 11,417 named frames and 269 `C_*` namespaces with their member functions.
- **[KB]** The Forever knowledge base at https://github.com/ericosg/wow-forever-addons, files `kb/01-forever-essentials.md` and `kb/research/secret-values-and-restrictions.md`.
  - It was built against 1.60.1.71091, with in-game observations from builds 71091 to 71346.
  - Its claims are tagged as source-checked or observed, and I keep that tag when citing them.
- **[CL]** The addon's own `CHANGELOG.md`, `README.md` and code comments, used where they record in-game behaviour.
- **[QST]** Questie ships `Questie_Forever.toc` with `## Interface: 16001` (https://raw.githubusercontent.com/Questie/Questie/master/Questie_Forever.toc). This confirms the TOC number.

**Limitation.** Nothing here was run in game. I had no game client, and GitHub's API and code search were blocked for these repos, so only raw file downloads were possible. The dump comes from an earlier build (69893) than the live one (≥71346). The source branch is current.

## 1. What "WoW Forever" is (summary)

- **A Retail engine, not a Classic engine.** WoW Forever is a game type called `camelot`, alias `forever`, inside the **Mainline (Retail) code family**. Blizzard says it shares "the vast majority of APIs available in 12.1.5" (Midnight). **VERIFIED** by [KB] §1 and by [SRC]: its TOC directives use `[AllowLoadGameType camelot]` and `[ExcludeLoadGameType camelot]`, and Mainline files load unless they are excluded.
- **Version and client.** TOC interface `16001`, version 1.60.1, client folder `_forever_`, level cap 60, classic content, Lua 5.1. **VERIFIED** by [KB], [QST] and [DUMP] (`client.interface=16001`).
- **Detection.**
  - `select(4, GetBuildInfo())` returns a value in 16000–19999 (**VERIFIED** [KB]).
  - `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT` (18) was observed by [KB] at build 71091. The earlier dump at 69893 recorded `project: 1`, so the project ID is less stable than the build number.
  - The addon uses the build-number check, which is the right choice.
- **Namespaces.**
  - Present: the Retail `C_*` set, including `C_Timer`, `C_ChatInfo`, `C_GuildInfo`, `C_Container`, `C_UnitAuras`, `C_Spell`, `C_Item`, `C_AddOns`, `C_TooltipInfo`, `C_TradeSkillUI`, `C_PartyInfo`, `C_Secrets` and `C_RestrictedActions` (**VERIFIED** [DUMP]).
  - **Absent**: the legacy globals `GetSpellInfo`, `GetItemInfo`, `GetItemCount`, `GetItemSpell`, `UnitAura`, `IsAddOnLoaded`, `GetAddOnMetadata`, `GetContainerItemInfo`, `SendAddonMessage`, `RegisterAddonMessagePrefix`, `GuildRoster`, `CanViewOfficerNote`, `InviteUnit`, `ConvertToRaid`, `IsQuestFlaggedCompleted`, `GetTradeSkill*`, `GetMouseFocus` and `EasyMenu` (**VERIFIED** [DUMP] and [KB] §2.1).
- **Systems present** (**VERIFIED** [KB] §3 and [SRC]):
  - Settings API
  - `MenuUtil`
  - ScrollBox
  - Addon Compartment: `Blizzard_Minimap/Camelot/AddonCompartment.*`
  - `BackdropTemplate`: `Blizzard_SharedXML/Backdrop.xml`
  - `TooltipDataProcessor`
- **Midnight secret values are active.**
  - In combat, encounters and PvP, aura, cooldown and health data become opaque secrets.
  - Aura-by-index APIs **raise Lua errors** while auras are secret.
  - Chat and comm lockdown applies during encounters.
  - There is no combat log for addons.
  - (**VERIFIED** [KB] §2.2–2.3 and [SRC] doc flags.)
- **Names.**
  - Characters have "First Surname" names and no realm.
  - `UnitName` returns `name, surname`.
  - `GetRealmName()` and `GetNormalizedRealmName()` return `""`.
  - Realm suffixes were removed from sender strings by a server change around 2026-11-21.
  - (**VERIFIED** [KB] §2.4, observed.)
  - The format of sender and whisper-target strings is **UNVERIFIED** in [KB]. [CL] gives indirect evidence that the forms AGGRESSION uses work (see §3).
- **Deprecation shims.**
  - `SendChatMessage`, `ConfirmReadyCheck`, `DoReadyCheck`, `ChatFrame_OpenChat`, `ChatFrame_SendTell`, `ChatFrame_AddMessageEventFilter` and `ChatEdit_InsertLink` exist **only** through the `Blizzard_Deprecated*` shims.
  - Those shims load only when the CVar `loadDeprecationFallbacks` is on.
  - **VERIFIED** [SRC]: `Deprecated_ChatInfo.lua`, `Deprecated_ChatFrame.lua` and `Deprecated_PartyInfo.lua` each start with `if not GetCVarBool("loadDeprecationFallbacks") then return end`.
  - [KB] observed the CVar as `1` today. Blizzard can turn it off at any time.

## 3. Unit identities and names

| Item | Finding | Status |
|---|---|---|
| Unit tokens | Uses only `player`, `party1-4` and `raid1-40` (Guild:ScanGroup and RaidTeams). It uses no `target` or compound tokens, except `/target` inside a macro. Party and raid tokens are exempt from identity secrecy [KB §4.2]. | VERIFIED-safe |
| Name keys | Stores "First Last" (`ns.FullName`). Whispers and invites use "First-Last" (`ns.WhisperName`). Parsing accepts "First Last", "First-Last" and "First-Last-Label". It never relies on a realm. Works with Forever's realm-less names. | Logic VERIFIED against [KB] §2.4 |
| Whisper / invite target "First-Last" | [KB] marks the target format as **unconfirmed**. [CL 2.6.2] records game messages after AGGRESSION's whispers. That means whispers reach players, though it does not settle which format the server accepts. | LIKELY |
| `CHAT_MSG_GUILD` sender format | The "123" guild-chat summon works in game [CL 2.1.0, 2.6.3], so the parsed senders match roster names. | VERIFIED (by CL) |
| Default party frames | Blizzard's party frames are pooled and **have no global name**: `PartyFrame.PartyMemberFramePool` acquires them and `SetParentKey("MemberFrame"..i)` makes them `PartyFrame.MemberFrame1-4`; `UnitFrame_Initialize` sets `frame.unit`. `PartyMemberFrame%d` doesn't exist. `CompactPartyFrameMember%d` only exists with raid-style party frames. Summons' glow reads `PartyFrame.MemberFrameN` (read only, overlay of our own). | VERIFIED [SRC] `Blizzard_UnitFrame/Shared/PartyFrame.lua`, `Shared/UnitFrame.lua` |
| `Ambiguate` | Not used. It exists and accepts secrets [KB]. If added, use it for display only. | – |
| GUIDs | Not used. Player GUIDs are readable; NPC GUIDs are obfuscated per session [KB]. Name keys are acceptable because names are regionally unique. Do **not** persist NPC GUIDs. | OK |
| `GetRealmName()` returns `""` | Handled. `IsServerLabel` is then dead code, which is harmless. | VERIFIED |

## 4. Protected and restricted actions

| Action | Where | How it is called | Assessment |
|---|---|---|---|
| Start a ready check | RaidCheck:891 | `SecureActionButtonTemplate`, `type=macro`, `/readycheck` | VERIFIED pattern. [CL 2.3.0] and a code comment report that addon-called `DoReadyCheck` is blocked; `C_PartyInfo.DoReadyCheck` is `HasRestrictions`. The secure macro button is the right fix. |
| Countdown / pull | RaidCheck:894 | Secure macro: `/pull 15`, `/dbm pull 15` or `/countdown 15` | VERIFIED working [CL 2.6.1]. `C_PartyInfo.DoCountdown` is `HasRestrictions`. |
| **Answer a ready check** | RaidCheck `M:Answer` | `C_PartyInfo.ConfirmReadyCheck(isReady)` (falls back to the `ConfirmReadyCheck` shim). Blizzard's `ReadyCheckFrame` is hidden only when `READY_CHECK_CONFIRM` arrives for me within 10 s of our button (since 2.7.2). | **UNVERIFIED / risk R1.** `HasRestrictions`, `SecretArguments=AllowedWhenUntainted`. If the call is blocked, pcall does not catch it (`ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN`), but Blizzard's frame now stays up so the player can still answer there. Test in game: if it is blocked, remove the buttons or make them a secure macro. |
| Target the player to summon | Summons:138-186 | Secure overlay button, `type=macro`, `macrotext="/target <unit or name>"`. Placed and hidden only out of combat, and removed in `PLAYER_REGEN_DISABLED`. | VERIFIED pattern. `/target First Last` for players outside the group is UNVERIFIED. Prefer unit tokens over names in `macrotext`. |
| Invite | Notify:84, RaidTeams | `C_PartyInfo.InviteUnit` from a click (Summons) **and from the `CHAT_MSG_GUILD` event** (Raid Teams auto-invite; no hardware event) | LIKELY OK: no `HasRestrictions` flag [SRC]. Retail auto-invite addons work the same way. |
| Convert to raid | RaidTeams:261, :394 | `C_PartyInfo.ConvertToRaid` from `CHAT_MSG_GUILD` / `GROUP_ROSTER_UPDATE` | `HasRestrictions=true`: LIKELY blocked during chat or encounter lockdown. OK in the open world. Consider checking `InChatMessagingLockdown()` first. |
| Move raid members between subgroups | RaidTeams:368-375 | `SetRaidSubgroup` / `SwapRaidSubgroup`, guarded by `InCombatLockdown` and leader/assistant checks | VERIFIED runs [CL 2.6.2]. |
| Open chat with prefilled text | RaidCheck:581 | `ChatFrame_OpenChat("/ra ...")` (shim). The user presses Enter. | OK: the send is a hardware event. Add the `ChatFrameUtil.OpenChat` path. |
| `SendChatMessage` | – | **Never called.** The addon does not post to chat on its own. | Good. Keep it this way. On Forever, SAY, YELL and EMOTE need a hardware event [KB]. |
| Secure button placement | RaidCheck:884-918, Summons:160-190 | All `Show`, `Hide`, `SetPoint` and `SetAttribute` calls are gated by `InCombatLockdown()`. Buttons are hidden at `PLAYER_REGEN_DISABLED`, before lockdown starts, and re-placed at `PLAYER_REGEN_ENABLED`. Parent is `UIParent`. | VERIFIED-correct pattern. Note: the buttons are **anchored to insecure frames** (the window and list rows). This is fine because they are cleared before combat, but a future change must not leave them anchored into combat. |
| Taint surface | `UISpecialFrames` inserts; `hooksecurefunc` on `ChatFrameUtil.InsertLink`; `ReadyCheckFrame:Hide()` | Low risk. Do not replace Blizzard functions and do not write into Blizzard tables beyond `UISpecialFrames`. |

Dropdowns and menus:
- The addon uses a **custom tooltip-styled popup menu** (Widgets:195+): no `UIDropDownMenu` and no `EasyMenu`. That is good, because `EasyMenu` is absent on Forever.
- Any new menu should use the custom menu or `MenuUtil`. Never use `UIDropDownMenu`, which survives only as deprecated code.

Options:
- Options live in the addon's own dialog. There is no Settings panel and no `InterfaceOptions_AddCategory`, which is absent anyway.
- If a Blizzard options entry is wanted, use `Settings.RegisterCanvasLayoutCategory`.

Addon Compartment:
- The TOC fields and global functions are correct.
- **Bug B4:** right-click does not reach the Options dialog (details in §6).

Minimap button:
- Custom code that assumes a round minimap. LIKELY OK: the Forever minimap uses `Camelot/Minimap.lua`. Not verified visually.

## 5. Addon communication

| Topic | Finding | Status |
|---|---|---|
| API | `C_ChatInfo.SendAddonMessage(prefix, msg, chatType, target)` returns `Enum.SendAddonMessageResult`. Messages must never contain secrets. | VERIFIED [SRC] |
| Message size | Payload limit 255 bytes. AGGRESSION sends at most 1 tag character plus 240 bytes of payload (`MAX_PAYLOAD=240`), and chunks longer messages with F/M/L tags. The serializer is length-prefixed and strips `\0`. | VERIFIED-safe (limit from [KB] / Retail) |
| Prefixes | 2 control and 3 bulk prefixes per copy, plus `Attune_Channel`. All are ≤16 characters. | OK |
| Throttling | Token bucket per prefix (8 burst, 0.9/s). Sends are spread across a prefix pool. Back-off of 1.5 s on results 3, 8 or 9, with up to 6 retries. The limit is LIKELY the Retail one (about 10 per prefix, regenerating 1/s); Forever's exact limits are UNVERIFIED. Spreading across prefixes does not avoid the per-channel throttle (`ChannelThrottle=8`). | LIKELY |
| Lockdown | `InChatMessagingLockdown()` pauses the queue. Since 2.7.1 a send result of `AddOnMessageLockdown (11)` pauses that channel for 5 s and keeps the part (other channels keep sending; a part refused for 10 minutes is dropped), instead of dropping it, and `TargetOffline (12)` drops what is still queued for that whisper target. [CL 2.3.0] records that "WoW Forever blocks addon messages inside instances". Whether 11 is returned while the predicate is false, and for which channels, is UNVERIFIED (client). | Fixed (R2); client check |
| Channels | `GUILD`, `OFFICER`, `RAID`, `PARTY`, `INSTANCE_CHAT` and `WHISPER` are all used. Availability is checked (`IsInGuild`, `IsInRaid`, `IsInGroup(LE_PARTY_CATEGORY_*)`). `TargetOffline (12)` is handled through the roster plus the system-message filter. | VERIFIED working in game for GUILD and WHISPER [CL 2.1.0, 2.6.2] |
| Trial accounts | Cannot send addon messages at all on Forever [KB, Blizzard Beta 4 notes]. Not handled: such users will silently receive but never send. | UNVERIFIED impact |
| Incoming | `CHAT_MSG_ADDON` handlers drop secret text or sender. Senders are normalised through `ns.FullName`. Sync records are authority-checked on the receiving side. | OK |
| Attune interop | `SILENTSURVEY` is sent on `Attune_Channel`, bypassing AGGRESSION's own throttle and lockdown checks (Attunements:178-180). Only the pcall result is checked. Low volume (manual, or every 30 minutes by one elected client). | Minor |

## 6a. Raid lockouts (Attunements, since 2.9.0)

| Item | Finding | Status |
|---|---|---|
| `GetNumSavedInstances()`, `GetSavedInstanceInfo(i)`, `GetSavedInstanceEncounterInfo(i, e)` | Globals, seen in game 2026-12-22. `GetSavedInstanceInfo` returns 14 values: name, id, reset (seconds), difficulty, locked, extended, id part, isRaid, max players, difficulty name, encounters, encounters killed, extend disabled, instance map ID. | VERIFIED (client) |
| Ended lockouts | Stay in the list with reset 0 and locked false, and keep their old kill count. Count an entry only when it is locked or extended **and** reset > 0. | VERIFIED (client) |
| Running lockouts | locked true, reset > 0 as on Retail. Not seen in game yet. | LIKELY |
| `RequestRaidInfo()`, `UPDATE_INSTANCE_INFO` | Ask and answer. The list can be empty right after login. Never ask from the event's own handler. | LIKELY |
| Map IDs | Onyxia's Lair 249 | VERIFIED (client) |
| Map IDs | Hyjal Summit 2981 (13 bosses), The Barrow Deeps 3052 (8 bosses): from other Forever addons; the instance name is used as well. | LIKELY |
| `ENCOUNTER_END` (encounterID, name, difficulty, size, success), `BOSS_KILL` (encounterID, name) | In Blizzard's Forever event docs, without secret flags; Blizzard's own boss banner uses `BOSS_KILL`. Not seen firing in a Forever raid yet. | LIKELY |
| `GetRaidRosterInfo(i)` zone (7) and online (8), `GetInstanceInfo()` map ID (8) | Used by Blizzard's Forever raid UI; both exist in the in-game API dump. | LIKELY |
| Guild roster zone inside a raid | Expected to be the raid's name, and to stay after logging out there. | LIKELY |
| The Watchers | Faction ID 2819, from other Forever addons. | UNVERIFIED |

## 7. WoW Forever compatibility requirements (for all future development)

1. **Treat Forever as Midnight-era Retail (12.1.5), minus the Retail-only systems.** Never start from Classic Era code or habits. Before using any API, check it in two places:
   - The function exists in the in-game dump (`forever-addon-kit/data/forever_api.json`), or the generated docs on `Gethe/wow-ui-source@forever`. Re-run `scratch/api/tools/scan.py` and `lookup.py`.
   - Its doc flags allow use from addon (tainted) code. In particular check `HasRestrictions`, `SecretArguments`, `RequiresUnitAuraAccess` and `SecretWhen*`.
2. **No legacy globals.** Use the namespaced versions:

   | Instead of | Use |
   |---|---|
   | `GetSpellInfo` | `C_Spell.*` |
   | `GetItemInfo`, `GetItemCount`, `GetItemSpell` | `C_Item.*` |
   | `UnitAura` | `C_UnitAuras.*` |
   | `GetContainerItemInfo` | `C_Container.*` |
   | `IsAddOnLoaded`, `GetAddOnMetadata` | `C_AddOns.*` |
   | `SendAddonMessage` | `C_ChatInfo.*` |
   | `SendChatMessage` | `C_ChatInfo.SendChatMessage` |
   | `InviteUnit`, `ConvertToRaid`, `DoReadyCheck`, `ConfirmReadyCheck` | `C_PartyInfo.*` |
   | `GuildRoster` | `C_GuildInfo.*` |
   | `IsQuestFlaggedCompleted` | `C_QuestLog.*` |
   | `ChatFrame_*`, `ChatEdit_*` | `ChatFrameUtil.*` |
   | `UIDropDownMenu`, `EasyMenu` | `MenuUtil` (or the addon's own menu) |
   | `InterfaceOptions_*` | `Settings.*` |
   | `GetMouseFocus` | `GetMouseFoci` |

   Do not rely on the `loadDeprecationFallbacks` shims. Legacy fallbacks may stay, but only **behind** the modern call.
3. **Secret values.**
   - Every value from unit, aura, chat-event, map, tooltip or guild APIs goes through `ns.Clean` / `ns.IsSecret` before any comparison, arithmetic, table key or SavedVariables write.
   - Never infer secrecy from `InCombatLockdown()`. Use `issecretvalue`, `C_Secrets.Should*BeSecret()` and `C_RestrictedActions.IsAddOnRestrictionActive()`.
   - **Read auras, cooldowns and stats out of combat only.** Call `C_UnitAuras.*ByIndex` only when `C_Secrets.ShouldAurasBeSecret()` is false. When it is true, keep the last good snapshot and show "unknown", never "missing".
4. **No combat log.** Never register `COMBAT_LOG_EVENT_UNFILTERED`. Keep every `RegisterEvent` wrapped in pcall (`ns.RegisterEventFor`), because an unknown event throws.
5. **Names.**
   - Forever names are "First Surname" with no realm.
   - Store "First Last" through `ns.FullName`. Use `ns.WhisperName` for whisper and invite targets. Never build `name.."-"..GetRealmName()`.
   - Sender and target formats are still not fully confirmed: keep the parsing tolerant ("First Last", "First-Last", "First-Last-Label").
   - Never persist or share NPC GUIDs.
6. **Unit tokens.** Use only `player`, `partyN` and `raidN` for logic. Compound tokens (`raid1target`) and nameplate tokens are restricted, and `UnitIsUnit` on non-comparable tokens returns nil. Check `C_Secrets.CanCompareUnitTokens` where needed.
7. **Protected and restricted actions.**
   - Anything flagged `HasRestrictions` (ready check, countdown, convert to raid, promote, loot method, confirm ready check) is assumed blocked for addon code during chat or encounter lockdown, and possibly at any time.
   - Use **`SecureActionButtonTemplate` macro buttons** for player-initiated actions, as `/readycheck` and `/countdown` already do.
   - Secure frames may be created, shown, hidden, moved or have attributes set **only when `InCombatLockdown()` is false**. Tear them down in `PLAYER_REGEN_DISABLED` and restore them in `PLAYER_REGEN_ENABLED`. Never leave a secure frame anchored to an insecure frame going into combat.
   - Remember that `pcall` does **not** catch `ADDON_ACTION_BLOCKED`.
8. **Addon comms.**
   - Payload ≤255 bytes. The transport uses ≤241. Always go through `ns.Comm:Send` (throttle, chunking, lockdown queue).
   - Check the `SendAddonMessage` result. Treat `AddOnMessageLockdown (11)` and the throttle results (3, 8, 9) as "defer".
   - Expect no addon messages inside instances during encounters. Publish data before zone-in, as RaidCheck already does.
   - Never send secrets. Prefixes ≤16 characters. Trial accounts cannot send.
9. **Chat.** The addon must not auto-post to public chat. `SAY`, `YELL` and `EMOTE` need a hardware event outside instances. Prefill the chat box (`ChatFrameUtil.OpenChat`) and let the user press Enter.
10. **UI.**
    - Use `BackdropTemplate` for any `SetBackdrop`.
    - Feature-check templates with pcall and keep a fallback, as `MakeTab` does.
    - Do not hook or modify Blizzard frames beyond `hooksecurefunc` and `UISpecialFrames`.
    - Before anchoring to Blizzard Forever frames (minimap, unit frames), read their `Camelot/` definitions, because they were reskinned late in beta [KB].
    - Do not read `GetFrameStrata`, `GetFrameLevel` or geometry from secure or Blizzard frames without an `issecretvalue` guard.
11. **Bags and bank.** Use `Enum.BagIndex` (Backpack 0–4, ReagentBag 5, CharacterBankTab_1..9 = 6–14, Keyring -1) and `NUM_TOTAL_EQUIPPED_BAG_SLOTS`. Do not use `BANK_CONTAINER` or `NUM_BANKBAGSLOTS`.
12. **Item data.** `C_Item.*` returns partial data for uncached items. Call `RequestLoadItemDataByID`, retry on `GET_ITEM_INFO_RECEIVED` / `ITEM_DATA_LOAD_RESULT`, and never cache a value read before the data has loaded.
13. **`ReloadUI()` is protected on Forever** [forever-addon-kit]. Tell users to type `/reload`; never call it.
14. **After 100 Lua errors in a session the client stops delivering errors** [forever-addon-kit]. Keep `ns.Try`'s report-once-per-site behaviour.
15. **Testing.**
    - Run every change once in game, in each of these states: open world out of combat; open-world combat; inside a dungeon or raid out of combat; during a boss encounter.
    - Check the results with `/dump issecretvalue(...)`, `/dump C_ChatInfo.InChatMessagingLockdown()` and `/dump C_RestrictedActions.IsAddOnRestrictionActive(n)`.
    - The forced-restriction CVars (`addonCombatRestrictionsForced` and the others; not persisted) and `secretwrap(42)` simulate the restricted states out of combat.
    - Record each in-game finding in CHANGELOG or TROUBLESHOOTING as the evidence for future audits.

### Textures and frame API confirmed in game (2026-12-20)
- VERIFIED: `Interface\FriendsFrame\StatusIcon-Online` draws the green online dot (Members). Away, busy and offline reuse it desaturated and tinted, so the untested `StatusIcon-Away/-DnD/-Offline` files are not needed.
- VERIFIED: `Interface\Glues\CharacterCreate\UI-CharacterCreate-Classes` with `CLASS_ICON_TCOORDS` (tested with the warlock icon). Members keeps a Classic copy of the coordinates for a client without the global.
- VERIFIED: `Interface\LFGFrame\UI-LFG-ICON-PORTRAITROLES` (tank texcoords). Not used yet.
- VERIFIED (UI source): `SetResizable`, `SetResizeBounds`, `StartSizing` for the main window. LIKELY: the `Interface\ChatFrame\UI-ChatIM-SizeGrabber-Up/-Down/-Highlight` grip textures (Blizzard chat frames use them; not checked on Forever yet).

## 8. What could not be verified (needs in-game tests)

- Whether `ConfirmReadyCheck` / `C_PartyInfo.ConfirmReadyCheck` works from an addon button (R1).
- `C_Item.GetItemSpell(item)` returning `spellName, spellID` (LIKELY; used since 2.7.2 for prep-group buff names) and `C_Secrets.ShouldAurasBeSecret()` turning true in combat (LIKELY; the Ready Check stops reading auras while it is).
- Whether `InviteUnit` and `ConvertToRaid`, called from a `CHAT_MSG_GUILD` handler with no hardware event, succeed in the open world and inside instances.
- The exact whisper, invite and `/target` name format ("First-Last" vs "First Last") for players outside the group.
- Whether `SendAddonMessage` returns 11 inside instances outside encounters while `InChatMessagingLockdown()` is false (R2), and Forever's exact addon-message throttle numbers.
- Whether the `skillLevel=0` observation from `C_TradeSkillUI` still holds on the current build (B3). Since 2.7.2 a 0 skill is never published either way; `GetProfessionInfo`'s value is used.
- How many `Enum.BagIndex.CharacterBankTab_*` entries Forever defines and which a character owns (since 2.7.2 the bank scan reads every tab the enum lists).
- Whether `GetFrameStrata` on raid frames is secret in practice (R8). Since D9 the glow reads strata, level and geometry (`GetLeft`, `GetBottom`, `GetWidth`, `GetHeight`, `GetEffectiveScale`) from raid frames behind `ns.Clean` and falls back (MEDIUM strata, or no glow) when they are secret. Reading geometry of protected frames from addon code is LIKELY allowed in combat; check in game.
- The secrecy of other players' auras when out of combat inside raids.
- Whether `UICheckButtonTemplate`, `InputBoxTemplate`, `SearchBoxTemplate` and `GameTooltipTemplate` are defined on Forever. Their defining file was not fetched; they are only seen inherited by Blizzard XML, and the UI works per CL.
- Minimap button placement on the reskinned Camelot minimap.
