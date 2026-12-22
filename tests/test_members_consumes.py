"""Tests for the Members and Consumes sections and the side-by-side test build (/aggr)."""
import os, subprocess, sys
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

def click(c, expr):
    c.run("local b = %s b:GetScript('OnClick')(b, 'LeftButton')" % expr)

R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "WARRIOR", 3, True), ("Charlie", "PRIEST", 4, True), ("Delta", "ROGUE", 4, False)]
a = Client("Alpha", "WARLOCK", 0, R)
b = Client("Bravo", "WARRIOR", 3, R)
net = Network([a, b]); net.pump(30)
check(not errs(a) and not errs(b), "boot without errors")

print("== navigation")
a.run("SlashCmdList.AGGRESSION('')")
names = [a.eval("AGGRESSION_API.UI.main.tabs[%d]:GetText()" % i) for i in range(1, 9)]
check(names == ["Members", "Professions", "Crafting", "Consumables", "Summons", "Ready Check", "Attuned", "Raid Teams"], "tabs %s" % names)
for i, key in ((1, "members"), (4, "consumes"), (8, "teams")):
    a.run("local t = AGGRESSION_API.UI.main.tabs[%d] t:GetScript('OnClick')(t)" % i)
    check(a.eval("AGGRESSION_API.UI.current") == key and a.eval("AGGRESSION_API.modules.%s.page:IsShown()" % key) is True, "tab %d opens %s" % (i, key))

print("== members")
MP = "AGGRESSION_API.modules.members.page"
a.run('AGGRESSION_API.UI:ShowPage("members")')
a.run(MP + ".list:Render()")
heads = [a.eval("%s.list.headerButtons[%d].text:GetText()" % (MP, i)) for i in range(1, 6)]
check(heads == ["Member", "Class", "Level", "Rank", "Status"], "roster columns %s" % heads)
check(a.eval("#%s.list.view" % MP) == 4, "all guild members listed")
check(a.eval(MP + ".count:GetText()") == "4 members, 3 online", "member count")
a.run(MP + '.search:SetValue("char") AGGRESSION_API.modules.members:RefreshPage(%s)' % MP)
check(a.eval("#%s.list.view" % MP) == 1 and a.eval("%s.list.view[1].name" % MP) == "Charlie Smith", "search by name")
a.run(MP + '.search:SetValue("") ' + MP + '.class:SetValue("WARRIOR") AGGRESSION_API.modules.members:RefreshPage(%s)' % MP)
check(a.eval("#%s.list.view" % MP) == 1 and a.eval("%s.list.view[1].name" % MP) == "Bravo Smith", "class filter")
a.run(MP + '.class:SetValue("") ' + MP + '.status:SetValue("off") AGGRESSION_API.modules.members:RefreshPage(%s)' % MP)
check(a.eval("#%s.list.view" % MP) == 1 and a.eval("%s.list.view[1].name" % MP) == "Delta Smith", "offline filter")
a.run(MP + '.status:SetValue("on") AGGRESSION_API.modules.members:RefreshPage(%s)' % MP)
check(a.eval("#%s.list.view" % MP) == 3, "online filter")
a.run(MP + '.status:SetValue("") ' + MP + '.level:SetValue("50") AGGRESSION_API.modules.members:RefreshPage(%s)' % MP)
check(a.eval("#%s.list.view" % MP) == 0, "level filter (everyone is 60)")
a.run(MP + '.level:SetValue("60") AGGRESSION_API.modules.members:RefreshPage(%s)' % MP)
check(a.eval("#%s.list.view" % MP) == 4, "level 60 filter")
# profile via double-click; a single click only selects
a.fire("TRADE_SKILL_SHOW"); [c.advance(30) for c in (a, b)]; net.pump(25)
a.run("""local t = %s.list t:Render() for j = 1, t.visible do local r = t.rows[j] if r.data and r.data.name == 'Bravo Smith' then r:GetScript('OnClick')(r, 'LeftButton') end end""" % MP)
check(a.eval("AGGRESSION_API.modules.members.profile") is None and a.eval("%s.list.selected.name" % MP) == "Bravo Smith", "clicking a member selects them")
a.run("""local t = %s.list for j = 1, t.visible do local r = t.rows[j] if r.data and r.data.name == 'Bravo Smith' then r:GetScript('OnDoubleClick')(r) end end""" % MP)
check(a.eval("AGGRESSION_API.modules.members.profile and AGGRESSION_API.modules.members.profile.member") == "Bravo Smith", "double-clicking a member opens the profile")
a.run("AGGRESSION_API.modules.members:ProfileDialog('Alpha Smith')")
check(a.eval("#AGGRESSION_API.modules.members:ProfessionLines('Alpha Smith')") >= 2, "profile shows professions from existing data")
check(not errs(a), "profile renders %s" % errs(a)[:2])

print("== main / alt")
b.run("AGGRESSION_API.modules.members:SetMain('Bravo Smith', 'Charlie Smith')")
net.pump(10)
check(a.eval("AGGRESSION_API.modules.members:MainOf('Bravo Smith')") == "Charlie Smith", "alt link synced")
check(a.eval("AGGRESSION_API.modules.members:AltsOf('Charlie Smith')[1]") == "Bravo Smith", "main lists the alt")
a.run('AGGRESSION_API.modules.members:RefreshPage(%s) %s.level:SetValue("") AGGRESSION_API.modules.members:RefreshPage(%s)' % (MP, MP, MP))
a.run(MP + ".list:Render()")
txt = a.eval("""(function() local t = %s.list for j = 1, t.visible do local r = t.rows[j] if r.data and r.data.name == 'Bravo Smith' then return r.cells[1]:GetText() end end end)()""" % MP)
check("(alt)" in (txt or ""), "roster marks alts (%s)" % txt)
check(b.eval("(AGGRESSION_API.modules.members:SetMain('Delta Smith', 'Charlie Smith')) == nil"), "members cannot link other people's characters")
a.run("AGGRESSION_API.modules.members:SetMain('Delta Smith', 'Charlie Smith')"); net.pump(10)
check(b.eval("AGGRESSION_API.modules.members:MainOf('Delta Smith')") == "Charlie Smith", "officers can link any member")
check(a.eval("(AGGRESSION_API.modules.members:SetMain('Charlie Smith', 'Bravo Smith')) == nil"), "cannot pick an alt as a main")
a.run("AGGRESSION_API.modules.members:ProfileDialog('Charlie Smith')")
check(a.eval("AGGRESSION_API.modules.members.profile.setMain ~= nil"), "officer sees the main/alt button")
b.run("AGGRESSION_API.modules.members:ProfileDialog('Charlie Smith')")
check(b.eval("AGGRESSION_API.modules.members.profile.setMain == nil"), "members don't get the button on other people's profiles")
b.run("AGGRESSION_API.modules.members:SetMain('Bravo Smith', nil)"); net.pump(10)
check(a.eval("AGGRESSION_API.modules.members:MainOf('Bravo Smith')") is None, "alt link can be cleared")

print("== consumes: have counts from bags and bank")
H = "AGGRESSION_API.modules.consumes"
b.run("__it = { n = 'Major Healing Potion', i = 13446, q = 10 }")
check(b.eval("(" + H + ".HaveText(__it))") == "5" and b.eval(H + ".HasEnough(__it)"), "bags only before the bank is seen")
b.run("__none = { n = 'Nothing', i = 999999, q = 4 }")
check(b.eval("(" + H + ".HaveText(__none))") == "0" and b.eval("({" + H + ".HaveText(__none)})[2]") == "bad" and not b.eval(H + ".HasEnough(__none)"), "0 shows red and is not ready")
check(b.eval("({" + H + ".HaveText(__it)})[2]") == "good", "1 or more shows green")
# open the bank: 7 more in the main bank slot
b.run("""__oldInfo = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function(bag, slot)
  if bag == -1 and slot == 2 then return { itemID = 13446, stackCount = 7 } end
  return __oldInfo(bag, slot) end""")
b.fire("BANKFRAME_OPENED"); b.advance(2)
check(b.eval("(" + H + ".HaveText(__it))") == "12" and b.eval(H + ".HasEnough(__it)"), "bank counted when opened (%s)" % b.eval("(" + H + ".HaveText(__it))"))
b.fire("BANKFRAME_CLOSED"); b.run("C_Container.GetContainerItemInfo = __oldInfo"); b.advance(2)
check(b.eval("(" + H + ".HaveText(__it))") == "12", "bank count remembered after closing")
check(b.eval("({%s.Have(__it)})[2]" % H) == 7, "bank part kept separately for the tooltip")
b.run("AGGRESSION_API.char.bank = nil")
print("== consumes: client that knows the bank without opening it")
b.run("""__oldCount = C_Item.GetItemCount
C_Item.GetItemCount = function(id, bank) if id == 13446 then return bank and 9 or 5 end return __oldCount(id) end""")
check(b.eval("(" + H + ".HaveText(__it))") == "9" and b.eval(H + ".liveBank") == True, "bank counted with the bank closed (%s)" % b.eval("(" + H + ".HaveText(__it))"))
b.run("C_Item.GetItemCount = __oldCount " + H + ".liveBank = nil")

print("== consumes")
CP = "AGGRESSION_API.modules.consumes.page"
C = "AGGRESSION_API.modules.consumes"
b.run('AGGRESSION_API.UI:ShowPage("consumes")')
check(b.eval(CP + ".class:GetValue()") == "WARRIOR", "defaults to my class")
check(b.eval(CP + ".role:GetValue()") == "FURY", "first spec selected")
check(b.eval("table.concat(%s.ROLES.WARRIOR, ',')" % C) == "FURY,ARMS,PROTECTION", "warrior specs from the page")
check(b.eval("table.concat(%s.ROLES.PRIEST, ',')" % C) == "SHADOW,HOLY_DISCIPLINE" and b.eval("table.concat(%s.ROLES.DRUID, ',')" % C) == "BALANCE,FERAL_CAT,RESTORATION,FERAL_BEAR", "specs per class")
nspec = b.eval("(function() local n, empty = 0, 0 for cls, roles in pairs(%s.ROLES) do for _, r in ipairs(roles) do n = n + 1 if #%s:List(cls .. ':' .. r) == 0 then empty = empty + 1 end end end return n * 1000 + empty end)()" % (C, C))
check(nspec == 37000, "all 37 class/spec lists are preconfigured (%s)" % nspec)
check(b.eval("#%s.list.view" % CP) == 24, "Fury checklist loads automatically (%s items)" % b.eval("#%s.list.view" % CP))
check(b.eval("%s.list.view[1].item.n" % CP) == "Flask of Natural Aggression", "first item: the warrior flask")
check(b.eval("(function() for _, x in ipairs(%s:List('WARRIOR:FURY')) do if x.n == 'Flask of the Titans' then return tostring(x.m) .. x.q end end end)()" % C) == "false0", "Fury: Flask of the Titans optional (outside Hyjal)")
check(b.eval("(function() local l = %s:List('WARRIOR:PROTECTION') return l[1].n .. '|' .. tostring(l[1].m) .. l[1].q end)()" % C) == "Flask of the Titans|true2", "Protection: Flask of the Titans x2")
check("Built-in" in b.eval(CP + ".source:GetText()"), "source shown")
check(b.eval(CP + ".edit:IsShown()") is False, "members do not get Edit List")
b.run("C_Item.GetItemIconByID = function(id) return 135000 + (id or 0) end " + CP + ".list:Render()")
heads = [b.eval("%s.list.headerButtons[%d].text:GetText()" % (CP, i)) for i in range(1, 5)]
check(heads == ["Consumable", "Category", "Have", "Ready"], "checklist columns %s" % heads)
check(b.eval("#%s.list.headerButtons" % CP) == 4, "no cost/price columns")
row1 = [b.eval("%s.list.rows[1].cells[%d]:GetText()" % (CP, i)) for i in (1, 2, 3)]
check("Flask of Natural Aggression" in row1[0] and "|T" in row1[0] and row1[1] == "Flask" and row1[2] == "0", "icon, name, category, quantity (%s)" % row1)
flurry = b.eval("(function() local t = %s.list for i, r in ipairs(t.view) do if r.item.n == 'Juju Flurry' then t.offset = i - 1 t:Render() return t.rows[1].cells[1]:GetText() .. '|' .. t.rows[1].cells[3]:GetText() end end end)()" % CP)
check(flurry and "(optional)" in flurry and flurry.endswith("|0"), "optional items marked, 'only when needed' quantity (%s)" % flurry)
b.run("local t = %s.list t.offset = 0 t:Render() local cb = t.rows[1].checks[4] cb:SetChecked(true) cb:GetScript('OnClick')(cb)" % CP)
check(b.eval('AGGRESSION_API.char.consumes["WARRIOR:FURY"]["flask of natural aggression"]') is True, "ticking saves progress for this character")
b.advance(1)
check("Ready: 1 / 24" in b.eval(CP + ".progress:GetText()"), "progress shown (%s)" % b.eval(CP + ".progress:GetText()"))
b.run(CP + '.role:SetValue("PROTECTION") %s:RefreshPage(%s)' % (C, CP))
check(b.eval("#%s.list.view" % CP) > 0 and b.eval("%s.list.view[1].item.n" % CP) != None, "switching spec loads the Protection list")
check(b.eval("(function() for _, r in ipairs(%s.list.view) do if r.item.n == 'Gift of Arthas' then return r.item.q end end end)()" % CP) == 6, "Protection list differs (Gift of Arthas x6)")
b.run(CP + '.role:SetValue("FURY") %s:RefreshPage(%s)' % (C, CP))
check(b.eval("(%s:Count('WARRIOR:FURY'))" % C) == 1, "Fury progress kept when switching specs")
check("(1/24)" in b.eval("(function() for _, o in ipairs(%s.role.options()) do if o.value == 'FURY' then return o.text end end end)()" % CP), "spec menu shows progress per spec")
check(b.eval("AGGRESSION_API.char.consumeSel.role") == "FURY", "selection remembered")
# officer customises the preloaded list
a.run('AGGRESSION_API.UI:ShowPage("consumes") %s.class:SetValue("WARRIOR") %s.role:SetValue("FURY") %s:RefreshPage(%s)' % (CP, CP, C, CP))
check(a.eval(CP + ".edit:IsShown()") is True, "officers get Edit List")
click(a, CP + ".edit")
E = C + ".editor"
check(a.eval("#%s.items" % E) == 24, "editor opens prepopulated")
a.run("local f = %s local it for _, x in ipairs(f.items) do if x.n == 'Elixir of the Mongoose' then it = x end end f.load(it)" % E)
a.run('%s.qty:SetValue("5") %s.note:SetValue("guild bank has spares")' % (E, E))
click(a, E + ".add")
a.run('%s.name:SetValue("Test Flask") %s.cat:SetValue("flask") %s.qty:SetValue("1") %s.mand:SetValue(true)' % (E, E, E, E))
click(a, E + ".add")
a.run('%s.name:SetValue("Test Flask") ' % E); click(a, E + ".add")
a.run("local f = %s for _, x in ipairs(f.items) do if x.n == 'Bogling Root' then table.remove(f.items, (function() for i, y in ipairs(f.items) do if y == x then return i end end end)()) break end end" % E)
check(a.eval("#%s.items" % E) == 24, "edit, add (no duplicates) and remove")
click(a, E + ".save"); net.pump(30)   # the bigger list needs more message parts than the burst allows
check(b.eval('#%s:List("WARRIOR:FURY")' % C) == 24, "officer changes synced to members")
check(b.eval('(function() for _, x in ipairs(%s:List("WARRIOR:FURY")) do if x.n == "Elixir of the Mongoose" then return x.q .. "|" .. (x.note or "") end end end)()' % C) == "5|guild bank has spares", "quantity and note change synced")
check(b.eval("(%s:Count('WARRIOR:FURY'))" % C) == 1, "member's tick survives the edit")
check(b.eval('#%s:List("WARRIOR:ARMS")' % C) > 0 and b.eval('(%s:List("WARRIOR:ARMS"))[1].n' % C) == "Flask of Natural Aggression", "other specs keep their built-in list")
check(b.eval('(AGGRESSION_API.Sync:Put("consumes", {id="WARRIOR:ARMS", items={{n="x",c="flask",q=1,m=true}}})) == nil'), "members cannot change requirements")
b.advance(1)
check("List set by" in b.eval(CP + ".source:GetText()"), "page says who set the list")
a.run("AGGRESSION_API.Sync:Delete('consumes', 'WARRIOR:FURY')"); net.pump(10)
check(b.eval('(function() for _, x in ipairs(%s:List("WARRIOR:FURY")) do if x.n == "Elixir of the Mongoose" then return x.q end end end)()' % C) == 6, "officer can go back to the built-in list")

print("== saved progress")
DUMP = r"""local function d(v) local t = type(v) if t == "string" then return string.format("%q", v) elseif t == "number" or t == "boolean" then return tostring(v)
elseif t == "table" then local p = {} for k, x in pairs(v) do if type(x) ~= "function" then p[#p+1] = "[" .. d(k) .. "]=" .. d(x) end end return "{" .. table.concat(p, ",") .. "}" end return "nil" end return d(AggressionDB)"""
saved = b.lua.execute(DUMP)
b2 = Client("Bravo", "WARRIOR", 3, R, pre="AggressionDB = " + saved)
check(b2.eval('AGGRESSION_API.char.consumes["WARRIOR:FURY"]["flask of natural aggression"]') is True, "ticks survive a reload")
check(b2.eval('#AGGRESSION_API.modules.consumes:List("WARRIOR:FURY")') == 24, "list survives a reload")
check(b2.eval("AGGRESSION_API.modules.members:MainOf('Delta Smith')") == "Charlie Smith", "alt links survive a reload")
check(not errs(b2), "reloaded client clean")


TIP = """__tip = {} 
GameTooltip.AddLine = function(_, t) __tip[#__tip + 1] = tostring(t) end
GameTooltip.AddDoubleLine = function(_, l, r) __tip[#__tip + 1] = tostring(l) .. ' = ' .. tostring(r) end
for _, fn in ipairs(__tipCalls) do fn(GameTooltip, { id = %d }) end
"""
print("== test build (/aggr) next to live (/agg)")
build = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "AGGRESSION_Test")
subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools", "make_test.py"), build], check=True, capture_output=True)
live = Client("Echo", "MAGE", 0, R, addons=[("AGGRESSION", os.path.join(os.path.dirname(__file__), "..", "AGGRESSION")), ("AGGRESSION_Test", build)],
              pre="AggressionDB = " + saved)
check(live.eval("AGGRESSION_API ~= AGGRESSION_TEST_API"), "two separate addon instances")
check(live.eval("SLASH_AGGRESSION1") == "/agg" and live.eval("SLASH_AGGRESSIONTEST1") == "/aggr", "/agg = live, /aggr = test")
live.run("SlashCmdList.AGGRESSIONTEST('')")
check(live.eval("AGGRESSION_TEST_API.UI.main:IsShown()") is True and live.eval("AGGRESSION_API.UI.main and AGGRESSION_API.UI.main:IsShown()") in (None, False), "/aggr opens only the test window")
check(live.eval("AggressionTestMainFrame ~= nil and AggressionTestMainFrame ~= AggressionMainFrame"), "separate frame names")
check(live.eval("AggressionTestDB ~= AggressionDB and AggressionTestDB ~= nil"), "separate saved variables")
check(live.eval("AGGRESSION_TEST_API.modules.members:MainOf('Delta Smith')") == "Charlie Smith", "test copy starts with a copy of the live data")
live.run("AGGRESSION_TEST_API.Comm:Send('HELLO', {}, 'GUILD')")
live.advance(5)
pref = set(m["prefix"] for m in live.drain_outbox())
check(all(p.startswith("AGGT") for p in pref if "T" in p[:4]) and any(p.startswith("AGGT") for p in pref), "test copy talks on its own channel (%s)" % sorted(pref))
check(live.eval("AGGRESSION_TEST_API.UI.MEDIA") == "Interface\\AddOns\\AGGRESSION_Test\\Media\\", "test copy uses its own logo files")
live.run("__invites = {} C_PartyInfo.InviteUnit = function(n) __invites[#__invites + 1] = n end "
         "for _, api in ipairs({AGGRESSION_API, AGGRESSION_TEST_API}) do api.RaidTeams.DEFAULTS[1].leader = 'Echo' api.Sync:Records('teams').t1 = { id = 't1', on = true } end")
live.fire("CHAT_MSG_GUILD", "Team Marco", "Charlie-Smith")
check(live.eval("#__invites") == 1, "with both copies loaded only one invite goes out (%s)" % live.eval("#__invites"))
live.run("AGGRESSION_API.modules.attunements.lastSurvey = nil AGGRESSION_TEST_API.modules.attunements.lastSurvey = nil")
live.drain_outbox()
live.run("AGGRESSION_API.Attunements:AttuneSurvey(true) AGGRESSION_TEST_API.Attunements:AttuneSurvey(true)")
check(len([m for m in live.drain_outbox() if m["prefix"] == "Attune_Channel"]) == 1, "only one Attune survey with both copies loaded")
lock = Client("Alpha", "WARLOCK", 0, R, addons=[("AGGRESSION", os.path.join(os.path.dirname(__file__), "..", "AGGRESSION")), ("AGGRESSION_Test", build)])
lock.run("__toasts = 0 for _, api in ipairs({AGGRESSION_API, AGGRESSION_TEST_API}) do local t = api.UI.Toast api.UI.Toast = function(...) __toasts = __toasts + 1 return t(...) end end")
lock.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith"); lock.advance(1)
check(lock.eval("__toasts") == 1, "with both copies loaded a guild 123 pops up once (%s)" % lock.eval("__toasts"))
check(lock.eval("AGGRESSION_TEST_API.modules.summons:ActiveFor('Charlie Smith') ~= nil"), "the test copy still lists the request")
check(not errs(lock), "no errors %s" % errs(lock)[:2])
prof = "AGGRESSION_API.Sync:Records('prof')"
live.run("""local M = AGGRESSION_API.modules.professions
local recs = AGGRESSION_API.Sync:Records('prof')
local idx = M:Index()
idx.byItem[9999] = { { name = 'Zulu Smith', skill = 300 }, { name = 'Alpha Smith', skill = 300 }, { name = 'Mike Smith', skill = 300 },
  { name = 'Bravo Smith', skill = 300 }, { name = 'Kilo Smith', skill = 300 }, { name = 'Lima Smith', skill = 300 }, { name = 'Oscar Smith', skill = 250 } }
M.Index = function() return idx end""")
lines = []
for _ in range(6):
    live.run(TIP % 9999)
    lines.append([live.eval("__tip[%d]" % i) for i in range(1, live.eval("#__tip") + 1)])
check(all(l == lines[0] for l in lines), "the 'Crafted by' names stay the same each time the tooltip refreshes (%s)" % lines[0][-1:])
check(sum(1 for l in lines[0] if "AGGRESSION" in l) == 1, "only one AGGRESSION block with the test copy loaded too (%s)" % lines[0])
check("+2" in lines[0][-1], "shows 5 names and +2")
live.run("AGGRESSION_API.db.global.settings.itemTooltip = false")
live.run(TIP % 9999)
check(live.eval("#__tip") == 0, "turned off in Options: nothing added to item tooltips")
live.run("AGGRESSION_API.db.global.settings.itemTooltip = nil")
live.run("AGGRESSION_API.UI:OptionsDialog()")
check(not errs(live), "Options window opens with the new setting")
check(not errs(live) and not errs(live, "AGGRESSION_TEST_API"), "both copies run together without errors %s" % (errs(live) + errs(live, "AGGRESSION_TEST_API"))[:3])
check(not errs(a) and not errs(b), "no runtime errors overall %s" % (errs(a) + errs(b))[:3])
print("\n%d failure(s)" % len(FAILS)); sys.exit(1 if FAILS else 0)
