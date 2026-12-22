"""Tests for the Members tab icons (class icon, online dot) and the drag-resizable main window."""
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "WARRIOR", 3, True), ("Charlie", "PRIEST", 4, True), ("Delta", "ROGUE", 4, False)]
a = Client("Alpha", "WARLOCK", 0, R)
a.run("UIParent:SetSize(1920, 1080)")
net = Network([a]); net.pump(10)
check(not errs(a), "boot without errors")
M = "AGGRESSION_API.modules.members"
MP = M + ".page"

print("== class icons")
a.run("SlashCmdList.AGGRESSION('')")
a.run('AGGRESSION_API.UI:ShowPage("members") ' + MP + ".list:Render()")
check(a.eval("(%s.ClassIcon('WARLOCK'))" % M) == "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes", "class icon texture")
check(a.eval("select(2, %s.ClassIcon('PALADIN'))[3]" % M) == 0.5, "built-in coords when the client has no CLASS_ICON_TCOORDS")
a.run("CLASS_ICON_TCOORDS = { WARLOCK = { 0.1, 0.2, 0.3, 0.4 }, ROGUE = 'junk' }")
check(a.eval("select(2, %s.ClassIcon('WARLOCK'))[1]" % M) == 0.1, "Blizzard's CLASS_ICON_TCOORDS used when present")
check(a.eval("select(2, %s.ClassIcon('ROGUE'))[1]" % M) == 0.49609375, "a broken CLASS_ICON_TCOORDS entry falls back to the built-in coords")
a.run("CLASS_ICON_TCOORDS = nil")
check(a.eval(M + ".ClassIcon(nil)") is None and a.eval(M + ".ClassIcon('DEATHKNIGHT')") is None and a.eval(M + ".ClassIcon(5)") is None, "unknown class: no icon")
shown = a.eval("(function() local t = %s.list local n = 0 for i = 1, t.visible do local r = t.rows[i] if r.data and r.icons and r.icons[2] and r.icons[2]:IsShown() then n = n + 1 end end return n end)()" % MP)
check(shown == 4, "every row shows a class icon (%s)" % shown)
check(a.eval(MP + ".list.rows[1].cells[2]:GetText()") in ("Warlock", "Warrior", "Priest", "Rogue"), "class name still shown next to the icon")

print("== online dots")
check(a.eval("(%s.StatusDot({ online = true }))" % M) == "Interface\\FriendsFrame\\StatusIcon-Online", "online: green dot")
check(a.eval("select(3, %s.StatusDot({ online = false })).desat" % M) is True, "offline: greyed dot")
check(a.eval("select(3, %s.StatusDot({ online = true, status = 1 })).color[2]" % M) == 0.82, "away: yellow dot")
check(a.eval("select(3, %s.StatusDot({ online = true, status = 2 })).color[1]" % M) == 1, "busy: red dot")
check(a.eval("select(3, %s.StatusDot({ online = true, status = 'x' }))" % M) is None, "odd status value: plain online dot")
dots = a.eval("(function() local t = %s.list local n = 0 for i = 1, t.visible do local r = t.rows[i] if r.data and r.icons and r.icons[5] and r.icons[5]:IsShown() then n = n + 1 end end return n end)()" % MP)
check(dots == 4, "every row has a status dot (%s)" % dots)
check(not errs(a), "members page renders %s" % errs(a)[:2])

print("== resize")
F = "AGGRESSION_API.UI.main"
check(a.eval(F + ".sizeGrip ~= nil"), "size grip in the corner")
# The stub gives every frame 400 px; real tabs are about 90 px wide.
a.run("local f = %s for _, t in ipairs(f.tabs) do t:SetWidth(90) end f:SetSize(840, 540) AGGRESSION_API.UI:FitMainSize()" % F)
check(a.eval(F + ":GetWidth()") == 840 and a.eval(F + ":GetHeight()") == 540, "normal size fits the limits")
a.run("local f = %s local g = f.sizeGrip g:GetScript('OnMouseDown')(g, 'LeftButton') f:SetSize(1000, 600) g:GetScript('OnMouseUp')(g, 'LeftButton')" % F)
sz = a.eval("AGGRESSION_API.db.global.settings.frame.size")
check(sz is not None and sz[1] == 1000 and sz[2] == 600, "new size saved")
a.run("local f = %s local g = f.sizeGrip g:GetScript('OnMouseDown')(g, 'LeftButton') f:SetSize(100, 5000) g:GetScript('OnMouseUp')(g, 'LeftButton')" % F)
check(a.eval(F + ":GetWidth()") == 800 and a.eval(F + ":GetHeight()") == 900, "size kept within the limits")
a.run("local f = %s local g = f.sizeGrip g:GetScript('OnMouseDown')(g, 'RightButton') f:SetSize(1200, 700) g:GetScript('OnMouseUp')(g, 'RightButton')" % F)
sz = a.eval("AGGRESSION_API.db.global.settings.frame.size")
check(sz[1] == 800 and sz[2] == 900, "right-click on the grip does not resize")
a.run("local f = %s f:SetSize(800, 440) AGGRESSION_API.modules.raidcheck.page = nil AGGRESSION_API.UI:ShowPage('raidcheck')" % F)
check(not errs(a), "Ready Check builds at the smallest size %s" % errs(a)[:2])
a.run("AGGRESSION_API.UI:ShowPage('teams')")
check(not errs(a), "Raid Teams builds at the smallest size %s" % errs(a)[:2])

print("== screen and tab limits")
a.run("local f = %s f:SetSize(1400, 900) UIParent:SetSize(1024, 768) f:SetScale(1.2) AGGRESSION_API.UI:FitMainSize()" % F)
check(a.eval(F + ":GetHeight()") <= 640 and a.eval(F + ":GetWidth()") <= 854, "never bigger than the screen at 120%% scale (%sx%s)" % (a.eval(F + ":GetWidth()"), a.eval(F + ":GetHeight()")))
a.run("local f = %s f:SetScale(1) UIParent:SetSize(1920, 1080) for _, t in ipairs(f.tabs) do t:SetWidth(260) end f:SetSize(800, 440) AGGRESSION_API.UI:FitMainSize()" % F)
check(a.eval(F + ":GetWidth()") >= 4 * 260 - 3 * 16 + 12 + 24 - 1, "never narrower than the tab row (%s)" % a.eval(F + ":GetWidth()"))

print("== reset and saved data")
a.run("AGGRESSION_API.UI:OptionsDialog()")
a.run("AGGRESSION_API.db.global.settings.frame.size = { 1000, 600 }")
# Press "Reset position" (found by its label).
a.run("""local d = AGGRESSION_API.UI.optionsDialog
for _, o in pairs(__frames) do
  if o.__parent == d and o.GetText and o:GetText() == 'Reset position' then o:GetScript('OnClick')(o, 'LeftButton') end
end""")
check(a.eval("AGGRESSION_API.db.global.settings.frame.size") is None and a.eval(F + ":GetWidth()") == 840, "Reset position also resets the size")

# A damaged or hand-edited saved size must not break the window.
for bad in ("{ 'x', 'y' }", "'big'", "{ 99999, -5 }", "{ 0/0, 600 }"):
    b = Client("Alpha", "WARLOCK", 0, R, pre="AGGRESSION_DB = nil PanelTemplates_TabResize = function(t) t:SetWidth(90) end")
    b.run("UIParent:SetSize(1920, 1080) AGGRESSION_API.db.global.settings.frame.size = %s" % bad)
    b.run("SlashCmdList.AGGRESSION('')")
    w, h = b.eval("AGGRESSION_API.UI.main:GetWidth()"), b.eval("AGGRESSION_API.UI.main:GetHeight()")
    expect = {"{ 'x', 'y' }": (840, 540), "'big'": (840, 540), "{ 99999, -5 }": (1400, 440), "{ 0/0, 600 }": (840, 540)}[bad]
    check(not b.errors() and (w, h) == expect, "saved size %s -> %sx%s" % (bad, w, h))

print("%d failure(s)" % len(FAILS))
