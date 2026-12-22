"""The four tabs and their sub-tabs: every page reachable, last page remembered, officer rules, counts."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from harness import Client, Network

fails = 0
def check(ok, msg):
    global fails
    print(("  ok   " if ok else "  FAIL ") + msg)
    if not ok: fails += 1

UI = "AGGRESSION_API.UI"
R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "WARRIOR", 3, True)]
a, b = Client("Alpha", "WARLOCK", 0, R), Client("Bravo", "WARRIOR", 3, R)
net = Network([a, b]); net.pump(30)
def errs(c): return [l for l in c.chat() if "error in" in l]
def cur(c): return c.eval(UI + ".current")
def tab(c, key): c.run("for _, t in ipairs(%s.main.tabs) do if t.key == '%s' then t:GetScript('OnClick')(t) end end" % (UI, key))
def sub(c, group, key): c.run("for _, t in ipairs(%s.main.pageTabs.%s.buttons) do if t.key == '%s' then t:GetScript('OnClick')(t) end end" % (UI, group, key))
def tab_text(c, i): return c.eval("%s.main.tabs[%d]:GetText()" % (UI, i))
def sub_text(c, group, i): return c.eval("%s.main.pageTabs.%s.buttons[%d]:GetText()" % (UI, group, i))
def rows(c): return c.eval("(function() local t = {} for _, g in ipairs(%s.GROUPS) do if %s.main.pageTabs[g.key]:IsShown() then t[#t+1] = g.key end end return table.concat(t, ',') end)()" % (UI, UI))

print("== structure")
for c in (a, b): c.run(UI + ":Open()")
check(a.eval("(function() for _, m in ipairs(AGGRESSION_API.moduleList) do if m.BuildPage and not %s:FindPage(m.key) then return m.key end end end)()" % UI) is None,
      "every module page is on a tab")
check(a.eval("(function() for _, g in ipairs(%s.GROUPS) do for _, p in ipairs(g.pages) do local m = AGGRESSION_API.modules[p.key] if not (m and m.BuildPage) then return p.key end end end end)()" % UI) is None,
      "every sub-tab has a module page")
check(cur(a) == "members" and rows(a) == "guild", "opens on Guild > Members, one row of sub-tabs")

print("== remembered pages")
tab(a, "raid"); check(cur(a) == "raidcheck" and rows(a) == "raid", "Raid opens on Ready Check")
sub(a, "raid", "summons"); check(cur(a) == "summons", "sub-tab opens Summons")
tab(a, "crafting"); check(cur(a) == "professions" and rows(a) == "crafting", "Crafting opens on Crafters")
tab(a, "raid"); check(cur(a) == "summons", "Raid comes back to Summons")
a.run(UI + ":Open('consumes')"); check(cur(a) == "consumes" and rows(a) == "raid", "opening a page by key selects its tab")
check(a.eval(UI + ".main.pageTabs.raid.selected") == "consumes" and a.eval(UI + ".main.selectedTab") == 3, "tab and sub-tab marked")
for junk in ("'nope'", "5", "{}"):
    a.run("AGGRESSION_API.char.lastPages.raid = %s" % junk)
    tab(a, "guild"); tab(a, "raid")
    check(cur(a) == "raidcheck", "bad remembered page %s: first page instead" % junk)
a.run("AGGRESSION_API.char.lastPages.raid = 'members'"); tab(a, "guild"); tab(a, "raid")
check(cur(a) == "raidcheck", "a remembered page from another tab is ignored")
a.run(UI + ":ShowPage('nope')"); check(cur(a) == "members", "unknown page: Members")

print("== officers")
check(b.eval(UI + ".main.tabs[4]:IsShown()") is False and a.eval(UI + ".main.tabs[4]:IsShown()") is True, "Officer tab only for officers")
b.run(UI + ":ShowGroup('officer')"); check(cur(b) == "members", "a member can't open the Officer tab")
MENU = "(function() %s.minimapButton:GetScript('OnClick')(%s.minimapButton, 'RightButton') local t = {} for _, i in ipairs(%s.popupMenu.items) do t[#t+1] = i.text end %s:CloseMenu() return table.concat(t, '|') end)()" % (UI, UI, UI, UI)
ma, mb = a.eval(MENU), b.eval(MENU)
check("Guild|Members|Progression|Crafting|Crafters|Requests|Raid|Ready Check|Prep|Summons|Officer|Raid Teams" in ma, "minimap menu lists the pages under their tab")
check("Officer" not in mb and "Raid Teams" not in mb and "Summons" in mb, "no officer pages in a member's menu")

print("== counts")
check(tab_text(a, 3) == "Raid" and sub_text(a, "raid", 3) == "Summons", "no count while nothing waits")
b.run("AGGRESSION_API.modules.summons:Request('Molten Core')"); net.pump(10)
check(tab_text(a, 3) == "Raid (1)" and sub_text(a, "raid", 3) == "Summons (1)", "a warlock sees the waiting summon: %s, %s" % (tab_text(a, 3), sub_text(a, "raid", 3)))
check(tab_text(b, 3) == "Raid (1)", "so does the player who asked")
c3 = b.eval("(function() local M = AGGRESSION_API.modules.summons local f = M.MyRequest M.MyRequest = function() end local n = M:TabCount() M.MyRequest = f return n end)()")
check(c3 == 0, "a non-warlock without a request sees no count")

a.run(UI + ":ShowPage('summons')"); a.advance(46 * 60); a.fire("GUILD_ROSTER_UPDATE"); a.advance(3)
check(tab_text(a, 3) == "Raid", "an expired request leaves the count while the window stays open: %s" % tab_text(a, 3))

print("== a refused page is not remembered")
b.run(UI + ":ShowPage('attunements') " + UI + ":ShowPage('teams')")
check(cur(b) == "members" and b.eval("AGGRESSION_API.char.lastPages.guild") == "attunements", "refused: Members shows, the Guild tab still remembers Progression")

print("== a saved 2.7 character")
c = Client("Alpha", "WARLOCK", 0, R, pre='AggressionDB = { schema = 5, chars = { ["Alpha Smith"] = { lastTab = "summons" } } }')
c.run("SlashCmdList.AGGRESSION('')")
check(cur(c) == "summons" and rows(c) == "raid", "the last tab from before the redesign still opens")
for x in (a, b, c): check(not errs(x), "no errors %s" % errs(x)[:2])
print("\n%d failure(s)" % fails)
sys.exit(1 if fails else 0)
