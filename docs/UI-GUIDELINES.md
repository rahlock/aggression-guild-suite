# UI guidelines

> Based on the multi-agent audit of 2026-12-19 (AGGRESSION 2.6.4 / 2.7.0). File paths are relative to `AGGRESSION/`. Keep this file current when the code changes.

## 1. UI architecture

### 1.1 Load order and namespaces
In the TOC: Core → `UI\Theme.lua` (`ns.Theme`) → `UI\Widgets.lua` (creates `ns.UI`, `UI.MEDIA`) → `UI\Dialogs.lua` → `UI\MainFrame.lua` → `UI\Minimap.lua` → Modules → `Core\Commands.lua`. Every module gets `T, U, UI` from `ns`.

### 1.2 Main frame (`UI/MainFrame.lua`)
- `UI.GROUPS` is a static list of tabs `{key, text, officer, pages}`: Guild (Roster, Progression), Crafting (Crafters, Requests), Raid (Ready Check, My Prep, Summons), Officer (Raid Teams; `officer=true`).
- The window opens at **840×540** (19) and can be drag-resized from a grip in the bottom-right corner, between 800×440 and 1400×900 (`MIN_W…MAX_H`), never larger than the screen at the current scale and never narrower than the tab row (`UI:FitMainSize`, run on show, scale change, tab layout and grip press). The size is saved to `settings.frame.size` (`nil` = normal size) and "Reset position" clears it. It is built by `UI.DialogFrame` with the global name `AggressionMainFrame` (or `AggressionTestMainFrame`). Strata HIGH, toplevel (53–54). Scale is clamped to 0.7–1.3 (55), the choices in Options (`UI.SCALES`).
- Movable and clamped through DialogFrame (Dialogs.lua:15–19). The position is saved on drag stop to `settings.frame.point` (22–25, 56–62) and after a resize. Pages must keep working at the smallest size: the Ready Check view lowers its scale when the page is narrower than its grid, and Raid Teams narrows its guild list.
- ESC closes it through `UI:EscapeCloses(FRAME_NAME)`, while no dialog is open (see 1.8).
- Header: a 76 px round portrait (69–72), guild name and online count (74–75), and a peer/addon status line with a peer-list tooltip (76–92). A gear button (`f.optionsButton`) opens Options, top-right. The sub-tabs of the open tab (`f.pageTabs[tab key]`, a `UI:SubTabs` row per tab) sit at (74,-44); the marked one is the page title.
- Content area: `f.content`, TOPLEFT (20,-70) to BOTTOMRIGHT (-20,18), which is about **800×452** usable (98–100).
- Tabs (27–47, 169–189): first `PanelTabButtonTemplate`, then `CharacterFrameTabButtonTemplate`, then `UI:Button` as a last fallback. They sit along the bottom edge. `LayoutTabs` hides officer tabs without leaving a gap and returns to Roster when the player loses rank. `UpdateTabCounts` adds each module's `TabCount()` to its sub-tab and the sum to the tab, for example "(n)" to Crafting (151–166).
- Pages are built lazily (`ShowPage`, 202–229). Each module gets a full-size `page` frame under `f.content`. `m:BuildPage(page)` runs once inside `ns.Try`, and a failure shows a red message on the page (218–223). After that, `RefreshPage` runs every time the page is shown. `STORE_CHANGED` and `ROSTER_UPDATED` call `RefreshCurrent` through a 0.3 s debounce (245–255).
- `Toggle`/`Open` (231–242) and the last tab (`ns.char.lastTab`) are remembered per character.
- The Options dialog (260–313) is a Modal with 8 checkboxes, a scale dropdown, Sync now, Reset position and a version line.

### 1.3 Minimap and Compartment (`UI/Minimap.lua`)
- A 32 px button with the classic tracking ring, strata MEDIUM, level 8 (48–67). Dragging it around the ring saves `minimap.angle` (76–85). The TEST copy is offset by 28° (43–47).
- Left-click toggles the window. Right-click opens a QuickMenu that lists the allowed tabs, Options and "Hide minimap button" (27–38).
- An alert pip appears when `summons:NeedsMyAttention()` (90–97). The tooltip shows online count and waiting summons (15–25).
- Addon Compartment globals (106–120): left-click toggles, right-click opens Options.

### 1.4 Widget toolkit (`UI/Widgets.lua`)
| API | Line | Notes |
|---|---|---|
| `UI.Create(type,name,parent,template,fallback)` | 13 | Wraps template creation in pcall and falls back gracefully. |
| `UI:Text(parent,text,font,color,justify)` | 34 | Font keys come from `T.fonts`. **Word wrap is always off.** |
| `UI:Wrap(...)` | 43 | Wrapping Text, justified TOP. |
| `UI:Icon`, `UI:Inset` | 50, 57 | |
| `UI:Tooltip(frame,title|fn,lines)` | 63 | Hooks OnEnter/OnLeave and supports `{left,right}` double lines. |
| `UI:Button(parent,text,w,h,onClick)` | 82 | `UIPanelButtonTemplate`; auto-width when no w; click runs in `ns.Try`. |
| `UI:Check(parent,label,value,onChange)` | 98 | Has `layoutWidth` for toolbars and Get/Set/SetLabel. |
| `UI:Input(parent,w,placeholder,onChange,onEnter)` | 155 | `InputBoxTemplate`. Placeholder, Esc clears focus, link insertion (117–122). |
| `UI:SearchBox(parent,w,onChange,placeholder)` | 163 | `SearchBoxTemplate`, falls back to InputBox. |
| `UI:MultiLine(parent,w,h)` | 171 | Scroll frame plus edit box. |
| `UI:Menu(anchor|"cursor",items,point,rel)` / `CloseMenu` | 276 / 222 | Tooltip-styled popup on FULLSCREEN_DIALOG with a click-away blocker. Shows at most 20 rows; longer menus scroll by wheel or the arrows above and below. |
| `UI:Dropdown(parent,w,options|fn,value,onChange)` | 298 | Classic artwork, opens through `UI:Menu`. `placeholderText`, SetOptions, SetEnabled. |
| `UI:ScrollBar(parent,onChange)` | 371 | Integer offset; hidden when nothing to scroll. |
| `UI:Table(parent,cols,opts)` | 443 | Who-frame headers; sort on header click (gold text marks the sorted column); filter; virtual rows; striping; selection; `actions` (button pool), `check` columns, `header` rows; opts `onClick/onDoubleClick/menu/tooltip/tooltipItem/emptyText/defaultSort/noSort/selectable/rowHeight`. 2.7.0 adds `rowTint(row)` with a wash and a 3 px left edge (test_copy Widgets.lua:525–535, 726–732), and a column `icon(row) -> texture, texcoords, { desat, color }` that draws a small icon in front of the cell text (`iconSize`, default rowHeight - 2, at most 16). |
| `UI:Toolbar(parent,h)` with `:Add(w,gap)` / `:AddRight` | 730 | Left/right flow. |
| `UI:Label` | 759 | Alias for small gold text. |
| `UI:SubTabs(parent,tabs,onSelect)` | 765 | Push-button sub-tabs. |

### 1.5 Dialogs (`UI/Dialogs.lua`)
- `UI.DialogFrame` (10–35): dialog border, header plate, gold title, `UIPanelCloseButton`; movable and clamped.
- `UI.Modal(title,w,h)`: strata FULLSCREEN (above the secure overlays), toplevel, CENTER (0,60). Only the newest open dialog is listed in UISpecialFrames. **Every call creates a new globally named frame (`AggressionDialog<n>`); frames are never reused.** Enter submits a `UI:Form`; `number` fields take digits only.
- `UI:Form(spec)` (69–149): field types text/number/multiline/dropdown/check/label, a `required` flag, an inline red error line and Submit/Cancel. `onSubmit` returns true or an error string.
- `UI:Confirm(text,onYes,yesText)` (151–163).
- `UI:Toast(spec)`: 300 wide, 46 high or more (text wraps to 3 lines), strata HIGH, anchored at TOP −140, or beside the Ready Check pop-up (`UI.toastAvoid`) when that is in the way. At most 3 stacked, frames are reused, 8 s default, the timer pauses while the mouse is over it. `highlight` = pulsing border, glow and stripe; `color` (theme key or rgb) = stripe only.

### 1.6 Theme tokens (`UI/Theme.lua`)
- Colours (11–22): gold, text, muted, faint, good, bad, warn (same value as gold), orange, info, bronze. Helpers are `T:C`, `T:Hex`, `T:Wrap`.
- Fonts (37–45): normal, highlight, small, smallHighlight, disable, large, huge. All are stock GameFont objects.
- Backdrops: DIALOG (solid "Forged Iron" 0.173/0.141/0.118), INSET (0.086/0.071/0.059), TOOLTIP (48–86).
- `T:ApplyInset(f)` is always solid.
- `warn` is orange, so a warning does not look like a gold heading.

### 1.7 Strata and level map
| Frame | Strata | Where |
|---|---|---|
| Countdown logo | BACKGROUND | RaidCheck.lua:1249 |
| Minimap button | MEDIUM / lvl 8 | Minimap.lua:51–52 |
| Main window, Ready Check pop-up, Toasts | HIGH | MainFrame.lua:53, RaidCheck.lua:715, Dialogs.lua:186 |
| Modals | FULLSCREEN | Dialogs.lua |
| Summon secure overlays, Start Ready Check / Countdown secure buttons | DIALOG | Dialogs.lua:44, Summons.lua:141, RaidCheck.lua:871 |
| Menu and blocker | FULLSCREEN_DIALOG | Widgets.lua:204, 210 |
| Raid Teams drag ghost | TOOLTIP | RaidTeams.lua:537 |

### 1.8 ESC, positions, scale
- **ESC:** the stock `CloseSpecialWindows` hides *every* shown frame named in UISpecialFrames at once. So only the newest open dialog is listed; windows registered with `UI:EscapeCloses(name)` (main window, Ready Check pop-up) are listed while no dialog is open. Never `tinsert` into UISpecialFrames directly. Popup menus are not registered; an open minimap QuickMenu survives ESC.
- **Saved positions:** main window (`settings.frame.point`), Ready Check pop-up (`readyPos`), minimap angle. Modals always reopen at CENTER.
- **Scale:** applies to the main window only. The pop-up is fixed at 0.8 (RaidCheck.lua:718), the Ready Check tab view draws at 1, lower only when the window is narrower than its grid, and Modals and Toasts are unscaled. At 120 % the dialogs look smaller than the window they come from.

---

## 5. How new features should integrate

1. **Don't add top-level tabs lightly.** Put a new page in the `pages` of the closest tab in `UI.GROUPS`; a row holds up to 5 sub-tabs at the smallest window. Views of one page are **SubTabs inside the page** (pattern: Attuned Raids/Reputations, Attunements.lua:436; Raid Teams team picker, RaidTeams.lua:667), or as a dialog launched from a footer button.
2. **Officer-only features:** use `officer = true` in `UI.GROUPS` for whole tabs or single pages. Inside a page, hide controls with `ns.Perm:IsOfficer()` checked in `RefreshPage` (pattern: Consumes.lua:502), and enforce it again in the action (pattern: RaidTeams.lua:795).
3. **Page template (keep it identical for new pages):**
   - `UI:Toolbar` at y=0: search, filters, count on the right.
   - `UI:Table` from y −32 (or −50 with one status line), down to bottom 30.
   - Footer: hint (font `disable`) on the left, at most 3 buttons on the right.
   - Build once in `BuildPage`; fill only in `RefreshPage`; react to `STORE_CHANGED` through the existing debounce.
4. **Reuse, don't re-implement:**
   - `UI:Table`: columns, `actions`, `check`, `menu`, `tooltip`, `tooltipItem`, `emptyText`, `rowTint`.
   - `UI:Form` for settings and edit dialogs; `UI:Confirm` for anything destructive or synced.
   - `ns.Notify(category, …)` for pop-ups; never call `UI:Toast` directly for alerts.
   - `UI:Tooltip` for all hover help.
5. **Design rules:**
   - Colours only through `T:Wrap`/`T:C`, using semantic keys good/bad/faint/info/gold.
   - Fonts only through `T.fonts`.
   - Every list has an `emptyText` that says *why* it's empty and *what to do next*.
   - Row interaction: left-click selects; double-click or a "View" button opens; right-click opens a menu titled with the name plus Whisper/Invite.
   - Errors: inline red inside dialogs; a Toast for page-level actions; never chat-only.
   - Wording: name column "Member" (or "Player" in group contexts), "Level", "Online/Offline".
   - Combat: anything protected follows the existing overlay pattern (Summons.lua:135–200, RaidCheck.lua:864–918) and is hidden on `PLAYER_REGEN_DISABLED`.

---

