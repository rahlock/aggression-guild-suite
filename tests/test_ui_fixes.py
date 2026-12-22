"""Tests for the 2.7.3 interface fixes (UI report F1-F22)."""
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

A = "AGGRESSION_API"
UI = A + ".UI"
R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "WARRIOR", 3, True), ("Charlie", "PRIEST", 4, True), ("Delta", "WARLOCK", 4, False)]
R += [("Guildie%s%s" % (chr(97 + i // 26), chr(97 + i % 26)), "MAGE", 4, True) for i in range(40)]
a = Client("Alpha", "WARLOCK", 0, R)
b = Client("Bravo", "WARRIOR", 3, R)
net = Network([a, b]); net.pump(20)
for c in (a, b):
    c.run("""UIParent:SetSize(1366, 768) SlashCmdList.AGGRESSION('')
function __press(parent, label)   -- presses the button with this label
  for _, o in pairs(__frames) do
    if o.__parent == parent and o.GetText and o:GetText() == label then o:GetScript('OnClick')(o, 'LeftButton') return true end
  end
end
-- what the game does on Escape
function __escape()
  local hit = false
  for _, n in pairs(UISpecialFrames) do local f = _G[n] if f and f:IsShown() then f:Hide() hit = true end end
  return hit
end""")
def names(t): return a.eval("(function() local o = {} for _, r in ipairs(%s.view) do o[#o + 1] = r.id end return table.concat(o, ',') end)()" % t)

print("== login message (F19)")
hello = lambda c: len([l for l in c.chat() if "loaded. Type" in l])
check(hello(a) == 1, "shown on login")
a.fire("PLAYER_LOGIN")
check(hello(a) == 2, "shown on later logins too")
a.run(A + ".db.global.settings.welcome = false"); a.fire("PLAYER_LOGIN")
check(hello(a) == 2, "not shown when turned off")

print("== lists sort by time (F1)")
a.run("""local S, U = %s.Sync, %s.U
S:Put('craft', { id = 'c1', ow = 'Alpha Smith', item = 'Old', prof = 'ALCHEMY', qty = 1, status = 'open', t = U.Now() - 7200, expires = U.Now() + 9999 })
S:Put('craft', { id = 'c2', ow = 'Alpha Smith', item = 'New', prof = 'ALCHEMY', qty = 1, status = 'open', t = U.Now() - 60, expires = U.Now() + 9999 })
%s:ShowPage('craft')""" % (A, A, UI))
CL = A + ".CraftRequests.page.view.list"
check(names(CL) == "c2,c1", "crafting: newest first (%s)" % names(CL))
arrow = lambda t, key: a.eval("(function() for _, h in ipairs(%s.headerButtons) do if h.col.key == '%s' then return h.arrow:IsShown() end end end)()" % (t, key))
check(arrow(CL, "t") is True and arrow(CL, "item") is False, "arrow on the sorted column only (F10)")
a.run("for _, h in ipairs(%s.headerButtons) do if h.col.key == 't' then h:GetScript('OnClick')(h) end end" % CL)
check(names(CL) == "c1,c2", "clicking the header turns the order round")
a.run("""local S, U = %s.Sync, %s.U
S:Put('summon', { id = 's1', ow = 'Alpha Smith', class = 'WARLOCK', status = 'open', t = U.Now() - 60, expires = U.Now() + 900 }, true)
S:Put('summon', { id = 's2', ow = 'Alpha Smith', class = 'WARLOCK', status = 'open', t = U.Now() - 600, expires = U.Now() + 900 }, true)
%s:ShowPage('summons')""" % (A, A, UI))
SP = A + ".modules.summons.page"
check(names(SP + ".list") == "s2,s1", "summons: longest waiting first (%s)" % names(SP + ".list"))
a.run("""local S, U = %s.Sync, %s.U
S:Put('summon', { id = 's0', ow = 'Alpha Smith', class = 'WARLOCK', status = 'done', t = U.Now() - 9000, closed = U.Now(), expires = U.Now() + 900 }, true)
%s.showDone:SetValue(true) %s.modules.summons:RefreshPage(%s)""" % (A, A, SP, A, SP))
check(names(SP + ".list") == "s2,s1,s0", "finished requests stay below the waiting ones (%s)" % names(SP + ".list"))
W = A + ".modules.summons.WaitText"
now = a.eval(A + ".U.Now()")
check([a.eval("%s(%d)" % (W, now - s)) for s in (5, 720, 7300)] == ["< 1m", "12m", "2h"], "waiting time text")
check(a.eval(W + "(nil)") == "< 1m", "a request without a time doesn't break it")

print("== warlocks button")
SMOD = A + ".modules.summons"
a.run("""__real = %s.Warlocks
%s.Warlocks = function() return {
  { name = "Zed Lock", level = 60, online = true, avail = true, zone = "Tanaris", addon = true },
  { name = "Ann Lock", level = 58, online = true, zone = "Moonglade" },
  { name = "Off Lock", level = 60 } } end""" % (SMOD, SMOD))
check(a.eval(SMOD + ":WarlocksText()") == "Warlocks: 1 ready, 2 online", "ready ones count as online (%s)" % a.eval(SMOD + ":WarlocksText()"))
menu = a.eval("(function() local o = {} for _, i in ipairs(%s:WarlocksMenu()) do o[#o+1] = i.text .. (i.disabled and '-' or '') end return table.concat(o, '|') end)()" % SMOD)
check(menu == "Ready to summon|Zed Lock|Online|Ann Lock|Offline|Off Lock-", "menu groups, offline not clickable (%s)" % menu)
check(a.eval("%s:WarlocksMenu()[2].tooltip" % SMOD) == "Level 60, Tanaris. Uses AGGRESSION.", "level, zone and addon use kept")
a.run(SMOD + ".Warlocks = function() local t = {} for i = 1, 20 do t[i] = { name = 'Lock ' .. i, online = true } end return t end")
check(a.eval("(function() local _, l = %s:WarlocksTip() return #l .. l[16] end)()" % SMOD) == "17+5 more", "long tooltip is cut")
a.run(SMOD + ".Warlocks = function() return {} end")
check(a.eval(SMOD + ":WarlocksText()") == "Warlocks: none online" and a.eval(SMOD + ":WarlocksMenu()[1].disabled") is True, "no warlocks")
a.run(SMOD + ".Warlocks = __real")
check(a.eval("%s:ZoneOf({ ow = 'Nobody Known', zone = 'Tanaris', loc = 'Gadgetzan, Tanaris (1, 2)' })" % SMOD) == "Tanaris", "the list shows the zone only")

a.run("%s.Guild.members['Gone Smith'] = { name = 'Gone Smith', online = false, zone = '', class = 'WARLOCK', level = 60 }" % A)
z = lambda ago: a.eval("%s:ZoneOf({ ow = 'Gone Smith', zone = 'Tanaris', rv = %s.U.Now() - %d })" % (SMOD, A, ago))
check(z(600) == "Offline" and z(10) == "Tanaris", "logged off shows Offline, but a fresh request beats an old guild roster (%s, %s)" % (z(600), z(10)))
a.run("%s.Guild.group['Gone Smith'] = { name = 'Gone Smith', unit = 'raid9', online = true }" % A)
check(z(600) == "Tanaris", "online in my group: not offline")
a.run("%s.Guild.group['Gone Smith'] = nil %s.Guild.members['Gone Smith'].online = true" % (A, A))
check(a.eval("(function() for _, i in ipairs(%s:WarlocksMenu()) do if i.text == 'Gone' or i.text == 'Gone Smith' then return i.tooltip end end end)()" % SMOD) == "Level 60, zone unknown. Does not use AGGRESSION yet.", "a warlock without a known zone reads well")
a.run("%s.Guild.members['Gone Smith'] = nil" % A)
a.run("%s:Request('Molten Core') %s:RefreshPage(%s)" % (SMOD, SMOD, SP))
check(a.eval(SP + ".cancelBtn:IsShown()") is True and "Molten Core" in a.eval(SP + ".mine:GetText()"), "my own request: Cancel and its status show")
a.run("while %s:MyRequest() do %s:Cancel(%s:MyRequest().id) end %s:RefreshPage(%s)" % (SMOD, SMOD, SMOD, SMOD, SP))
check(a.eval(SP + ".cancelBtn:IsShown()") is False and a.eval(SP + ".mine:GetText()") == "", "cancelled: both are gone")

print("== confirmations (F2)")
a.run("%s:ShowPage('craft') local acts = %s.CraftRequests:RowActions(%s.Sync:Get('craft', 'c1')) acts[1][2]()" % (UI, A, A))
status = lambda: a.eval(A + ".Sync:Get('craft', 'c1').status")
check(status() == "open" and a.eval(UI + ".lastConfirm:IsShown()") is True, "Cancel asks first")
a.run("__press(%s.lastConfirm, 'No')" % UI)
check(status() == "open", "No keeps the request")
a.run("local acts = %s.CraftRequests:RowActions(%s.Sync:Get('craft', 'c1')) acts[1][2]() __press(%s.lastConfirm, 'Yes')" % (A, A, UI))
check(status() == "cancelled", "Yes cancels it")
a.run("""local S, U = %s.Sync, %s.U
S:Put('craft', { id = 'c3', ow = 'Alpha Smith', item = 'Race', prof = 'ALCHEMY', qty = 1, status = 'open', t = U.Now(), expires = U.Now() + 9999 })
local acts = %s.CraftRequests:RowActions(S:Get('craft', 'c3')) acts[1][2]()
%s.CraftRequests:Done('c3') __press(%s.lastConfirm, 'Yes')""" % (A, A, A, A, UI))
check(a.eval(A + ".Sync:Get('craft', 'c3').status") == "done", "a request finished meanwhile isn't cancelled")
KEY = a.eval("(function() for k in pairs(%s.ConsumesDefaults) do if k:match('^%%u+:%%u+$') then return k end end end)()" % A)
a.run("__key = '%s' %s.Sync:Put('consumes', { id = __key, items = { { n = 'Test Flask', c = 'flask', q = 1, m = true } }, by = 'Alpha Smith' }) __ed = %s.modules.consumes:EditDialog(__key) __press(__ed, 'Use Built-in List')" % (KEY, A, A))
check(a.eval(A + ".Sync:Get('consumes', __key) ~= nil"), "Use Built-in List asks first")
a.run("__press(%s.lastConfirm, 'Yes')" % UI)
check(a.eval(A + ".Sync:Get('consumes', __key)") is None and a.eval("__ed:IsShown()") is False, "and then removes the guild's list")

print("== Escape and strata (F15)")
a.advance(1)
MAIN = UI + ".main"
check(a.eval(MAIN + ":IsShown()") is True, "main window open")
a.run("__d1 = %s:OptionsDialog() __d2 = %s:Confirm('Sure?')" % (UI, UI))
check(a.eval("__d1:GetFrameStrata()") == "FULLSCREEN", "dialogs sit above the secure buttons")
shown = lambda: (a.eval("__d2:IsShown()"), a.eval("__d1:IsShown()"), a.eval(MAIN + ":IsShown()"))
a.run("__escape()"); a.advance(0.1)
check(shown() == (False, True, True), "first Escape closes the top dialog only %s" % (shown(),))
a.run("__escape()"); a.advance(0.1)
check(shown() == (False, False, True), "second closes the other dialog %s" % (shown(),))
a.run("__escape()"); a.advance(0.1)
check(shown() == (False, False, False), "third closes the window %s" % (shown(),))
check(a.eval("(function() local n = 0 for _, v in ipairs(UISpecialFrames) do if v:find('Dialog') then n = n + 1 end end return n end)()") == 0, "closed dialogs leave nothing behind")
a.run("__d1 = %s:OptionsDialog() __d1:GetScript('OnHide')(__d1)" % UI); a.advance(0.1)
check(a.eval("(function() for _, v in ipairs(UISpecialFrames) do if v == __d1.escapeName then return true end end end)()") is True, "hiding the whole interface (Alt-Z) doesn't count as closing")

a.run("__d1.__shown = false %s.main:Hide() %s:Open('members')" % (UI, UI))
check(a.eval("(function() for _, v in ipairs(UISpecialFrames) do if v == %s.main:GetName() then return true end end end)()" % UI) is True, "a dialog lost while the interface was hidden doesn't block Escape")
a.run("__d1 = %s:OptionsDialog()" % UI)

print("== options (F16, F22)")
check(a.eval("%s:OptionsDialog() == __d1" % UI) is True, "Options opens once")
a.run("__d1:Close()"); a.advance(0.1)
check(a.eval("%s.SCALES[1]" % UI) == 0.7 and a.eval("%s.SCALES[#%s.SCALES]" % (UI, UI)) == 1.3, "every allowed scale can be picked")
a.run("%s:Open('members') local o = %s.main.optionsButton o:GetScript('OnClick')(o, 'LeftButton')" % (UI, UI))
check(a.eval(UI + ".optionsDialog:IsShown()") is True and a.eval(UI + ".main.optionsButton:GetText()") == "Options", "the Options button opens Options")
a.run(UI + ".optionsDialog:Close()"); a.advance(0.1)

print("== forms (F17)")
a.run("""__got = nil __numeric = {}
local mt = getmetatable(UIParent).__index
%s.Input = (function(orig) return function(self, ...) local e = orig(self, ...) e.SetNumeric = function(s, v) __numeric[s] = v end return e end end)(%s.Input)
__f = %s:Form({ title = 'T', fields = { { key = 'n', label = 'N', type = 'number' }, { key = 't', label = 'T', required = true } }, onSubmit = function(v) __got = v return true end })
__f.widgets.n:SetText('5') local w = __f.widgets.n w:GetScript('OnEnterPressed')(w)""" % (UI, UI, UI))
check(a.eval("__got") is None and "required" in a.eval("__f.error:GetText()"), "Enter runs the same checks as the button")
a.run("__f.widgets.t:SetText('x') local w = __f.widgets.t w:GetScript('OnEnterPressed')(w)")
check(a.eval("__got and __got.n") == 5 and a.eval("__f:IsShown()") is False, "Enter submits")
check(a.eval("__numeric[__f.widgets.n]") is True and a.eval("__numeric[__f.widgets.t]") is None, "number fields only take digits")
a.advance(0.1)

print("== notices (F14, F18)")
a.run("%s.modules.summons:Accept('nope')" % A)
a.run("__made = 0 local o = %s.Create %s.Create = function(...) __made = __made + 1 return o(...) end" % (UI, UI))
a.run("for i = 1, 8 do %s:Toast({ title = 't' .. i, text = 'x' }) end" % UI)
check(a.eval("#%s.toasts" % UI) == 3 and a.eval("__made") <= 4, "at most 3 notices, frames used again (%s made)" % a.eval("__made"))
a.run("__t = %s:Toast({ title = 'c', text = 'x', color = 'bad' })" % UI)
check(a.eval("__t.stripe ~= nil and __t.glow == nil") is True, "a notice colour shows as a stripe")
a.run("__t:GetScript('OnClick')(__t, 'RightButton') __t = %s:Toast({ title = 'p', text = 'x' })" % UI)
check(a.eval("__t.stripe") is None, "a frame used again doesn't keep the old colour")
a.run("__n = 0 __t = %s:Toast({ title = 'k', text = 'x', onClick = function() __n = __n + 1 %s:Toast({ title = 'again' }) end }) __t:GetScript('OnClick')(__t, 'LeftButton')" % (UI, UI))
check(a.eval("__n") == 1, "clicking runs the action once, even if it opens another notice")
a.run("""__place = nil
local f = { IsVisible = function() return true end, GetEffectiveScale = function() return 0.8 end, GetLeft = function() return 400 end, GetBottom = function() return 300 end, GetWidth = function() return 830 end, GetHeight = function() return 450 end }
%s.toastAvoid = f
for _, o in ipairs(__frames) do if o.__w == 300 and o.__h == 10 then o.SetPoint = function(_, _, _, _, x, y) __place = { x, y } end end end
%s:LayoutToasts()""" % (UI, UI))
x = a.eval("__place[1]")
check(x + 683 - 150 >= (400 + 830) * 0.8, "notices move beside the Ready Check window (%s)" % x)
a.run("%s.toastAvoid = nil %s:LayoutToasts()" % (UI, UI))
check(a.eval("__place[1]") == 0 and a.eval("__place[2]") == -140, "and back to the top centre")
before = len(a.chat())
a.run("""%s.modules.teams.SetOn = function() return nil, 'No.' end %s:ShowPage('teams')
local t = %s.modules.teams.page.toggle t:GetScript('OnClick')(t)""" % (A, UI, A))
check(a.eval("%s.toasts[1].title:GetText()" % UI) == "Raid Teams" and len(a.chat()) == before, "raid team errors are a notice, not a chat line")

print("== long menus and the main picker (F20)")
a.run("local it = {} for i = 1, 30 do it[i] = { text = 'i' .. i } end %s:Menu('cursor', it)" % UI)
PM = UI + ".popupMenu"
check(a.eval(PM + ".down:IsShown()") is True and a.eval(PM + ".down:IsEnabled()") is True and a.eval(PM + ".up:IsEnabled()") is False, "a long menu shows it can scroll down")
a.run("local d = %s.down d:GetScript('OnClick')(d) d:GetScript('OnClick')(d)" % PM)
check(a.eval(PM + ".offset") == 10 and a.eval(PM + ".down:IsEnabled()") is False and a.eval(PM + ".up:IsEnabled()") is True, "the arrow scrolls to the end")
a.run("%s:Menu('cursor', { { text = 'one' } })" % UI)
check(a.eval(PM + ".down:IsShown()") is False, "a short menu has no arrows")
a.run(UI + ":CloseMenu()")
MM = A + ".modules.members"
a.run("%s:SetMain('Charlie Smith', 'Bravo Smith') __p = %s:MainDialog('Delta Smith')" % (MM, MM))
check(a.eval("#__p.list.view") == len(R) - 2, "lists everyone but the alt itself and other alts (%s)" % a.eval("#__p.list.view"))
check(a.eval("__p.set:IsEnabled()") is False, "nothing picked yet")
a.run("__p.search:SetText('bravo') __p.search:GetScript('OnTextChanged')(__p.search, true)")
check(a.eval("#__p.list.view") == 1, "search narrows the list")
a.run("local r = __p.list.rows[1] r:GetScript('OnClick')(r, 'LeftButton') __p.set:GetScript('OnClick')(__p.set)")
check(a.eval(MM + ":MainOf('Delta Smith')") == "Bravo Smith" and a.eval("__p:IsShown()") is False, "Set Main saves it")
a.run(MM + ".profile:Close()"); a.advance(0.1)

print("== small layout helpers (F11, F12, F13)")
a.run("__s = %s:SubTabs(UIParent, { { key = 'a', text = 'A', width = 120 }, { key = 'b', text = 'B' } })" % UI)
check(a.eval("__s:GetWidth()") == 232, "sub-tabs use the real widths")
a.run("__tb = %s:Table(UIParent, { { key = 'a', title = 'A' } }) __tb.body:SetSize(162, 100)" % UI)
check(a.eval("__tb.empty:GetWidth()") == 122, "empty text fits its table")
check(a.eval("%s.Theme.colors.warn[2] ~= %s.Theme.colors.gold[2]" % (A, A)) is True, "warnings don't look like headings")

print("== ready check (F7, F8, F9)")
a.run("""__player.raid = true __inGroup = true __group = {}
for i = 1, 40 do local m = __roster[i] __group['raid' .. i] = { name = m.name .. ' Smith', class = m.class, subgroup = math.floor((i - 1) / 5) + 1 } end""")
a.fire("GROUP_ROSTER_UPDATE"); a.advance(2)
RC = A + ".RaidCheck"
a.run("%s:ShowPage('raidcheck') __v = %s.page.view __v.grid:SetHeight(260) %s:Refresh() %s:RenderRows(__v)" % (UI, RC, RC, RC))
total = a.eval("#%s.rows" % RC)
check(total >= 40, "a full raid is listed (%s)" % total)
check(a.eval("__v.bar:IsShown()") is True and a.eval("__v.more:GetText()") == "+%d more below" % (total - 10), "scroll bar and how many more (%s)" % a.eval("__v.more:GetText()"))
a.run("__v.bar:SetValue(5)")
check(a.eval("__v.offset") == 5 and a.eval("__v.rowFrames[1].data == %s.rows[6]" % RC) is True, "the scroll bar moves the list")
a.run("__v.grid:GetScript('OnMouseWheel')(__v.grid, -100)")
check(a.eval("__v.offset") == total - 10 and a.eval("__v.more:GetText()") == "" and a.eval("__v.bar:GetValue()") == total - 10, "wheel to the end moves the bar too")
a.run("__v.grid:SetHeight(26 * 60) %s:RenderRows(__v)" % RC)
check(a.eval("__v.bar:IsShown()") is False and a.eval("__v.rowFrames[%d]:IsShown()" % min(total, 40)) is True, "a tall window shows the full raid without a bar")
a.run("__v.grid:SetHeight(260) %s:RenderRows(__v)" % RC)
check(a.eval("__v.rowFrames[11]:IsShown()") is False, "and hides the extra rows again")
cross = a.eval("""(function() for _, rf in ipairs(__v.rowFrames) do for _, set in ipairs({ rf.buffs, rf.cons, rf.food }) do for _, t in ipairs(set) do
  if t.cross and t.cross:IsShown() and not t:IsShown() then return 'orphan' end
  if t.cross and t.cross:IsShown() then __crossed = true end end end end return __crossed end)()""")
check(cross is True, "missing things carry a red X, hidden ones don't (%s)" % cross)
menu = lambda who: a.eval("(function() local o = {} for _, i in ipairs(%s:RowMenu({ name = '%s', online = true }) or {}) do o[#o + 1] = i.text end return table.concat(o, ',') end)()" % (RC, who))
check(menu("Bravo Smith").endswith("Whisper,View profile"), "right-click opens a menu (%s)" % menu("Bravo Smith"))
check("Whisper" not in menu("Alpha Smith"), "no whisper to myself")
check(menu("Stranger Jones").endswith("Whisper"), "no guild profile for someone outside the guild (%s)" % menu("Stranger Jones"))
a.run("%s.page:SetSize(800, 452)" % RC)
check(a.eval("__v:GetScale()") == 1, "full size at the normal window size")
a.run("%s.page:SetSize(760, 352)" % RC)
check(0.9 < a.eval("__v:GetScale()") < 1, "a little smaller in the narrowest window")

for c in (a, b): check(not errs(c), "no errors %s" % errs(c)[:3])
print("%d failure(s)" % len(FAILS))
