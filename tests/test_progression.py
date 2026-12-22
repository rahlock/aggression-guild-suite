"""Guild > Progression: raid lockouts are read, shared, kept and shown correctly."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from harness import Client, Network

fails = 0


def check(cond, msg):
    global fails
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        fails += 1


R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "MAGE", 1, True), ("Charlie", "PRIEST", 2, True), ("Delta", "ROGUE", 3, False)]
# The game's raid list. Values as seen in game on 2026-12-22 (Onyxia, 14 values).
SAVED = """
__saved, __asked, __inside = {}, 0, false
function __lock(name, map, left, killed, total, extended)
    return { name, 1, left, 9, left > 0 and not extended, extended or false, 0, true, 40, "40 Player", total, killed, true, map }
end
function GetNumSavedInstances() return #__saved end
function GetSavedInstanceInfo(i) return unpack(__saved[i], 1, 14) end
function RequestRaidInfo() __asked = __asked + 1 end
function IsInInstance() if __inside then return true, "raid" end return false, "none" end
"""
AT = "AGGRESSION_API.modules.attunements"
S = "AGGRESSION_API.Sync"
AP = AT + ".page"


def client(name="Alpha", cls="WARLOCK", rank=0, saved="{}", extra=""):
    return Client(name, cls, rank, R, pre=SAVED + "__saved = %s\n%s" % (saved, extra))


def info(c):
    """The game answers a RequestRaidInfo."""
    c.fire("UPDATE_INSTANCE_INFO")
    c.advance(4)


def ask(c):
    c.run(AT + ":RequestLocks()")
    info(c)


def login(c):
    """First reading after login; an empty list is only believed when it is empty twice."""
    c.advance(30)
    info(c)
    c.advance(21)
    info(c)


def rec(c, expr, who="Alpha Smith"):
    return c.eval("(function() local r = %s:Get('prog', '%s') return r and %s end)()" % (S, who, expr))


def state(c, who, key):
    return c.eval("(function() for _, r in ipairs(%s:Rows()) do if r.name == '%s' then local s = r.locks['%s'] "
                  "return s.state .. (s.killed and (':' .. s.killed .. '/' .. s.total) or '') end end end)()" % (AT, who, key))


def cells(c, who):
    return c.eval("""(function() local t = %s.raidTable t:Render() for j = 1, t.visible do local r = t.rows[j]
        if r.data and r.data.name == '%s' then local o = {} for i = 3, 6 do o[#o + 1] = r.cells[i]:GetText() end
        return table.concat(o, '|') end end end)()""" % (AP, who))


def shown(c):
    return c.eval("(function() local o = {} for _, r in ipairs(%s.raidTable.view) do o[#o + 1] = r.name:match('^%%S+') end "
                  "table.sort(o) return table.concat(o, ',') end)()" % AP)


def progs(c):
    """Records my client sent to the guild since the last call (0 = nothing)."""
    c.advance(5)
    return len([m for m in c.drain_outbox() if m["prefix"].startswith("AGG")])


ONY = "{ __lock(\"Onyxia's Lair\", 249, 90000, 1, 1) }"

print("== reading the game's list")
a = client(saved=ONY)
login(a)
check(rec(a, "r.raids[249][2] .. '/' .. r.raids[249][3]") == "1/1", "active lockout stored under its map id")
check(abs(rec(a, "r.raids[249][1]") - a.eval("GetServerTime()") - 90000) < 120, "expiry is server time plus the reset time")
check(state(a, "Alpha Smith", "ony") == "locked:1/1" and state(a, "Alpha Smith", "hyjal") == "free", "locked to Onyxia, free for Hyjal")
e = client(saved="{ __lock(\"Onyxia's Lair\", 249, 0, 1, 1) }")
login(e)
check(rec(e, "next(r.raids) == nil") is True and state(e, "Alpha Smith", "ony") == "free", "an expired entry the game still lists doesn't count")
x = client(saved="{ __lock('Hyjal Summit', 2981, 90000, 5, 13, true) }")
login(x)
check(state(x, "Alpha Smith", "hyjal") == "locked:5/13", "an extended lockout counts")
n = client(saved="{ __lock('The Barrow Deeps', 9999, 90000, 2, 8), __lock('Blackrock Spire', 229, 90000, 2, 8) }")
login(n)
check(state(n, "Alpha Smith", "barrow") == "locked:2/8", "a raid is also recognised by name")
check(rec(n, "r.raids[229] == nil and r.raids[9999] == nil") is True, "other instances aren't shared")

n = client(saved="{ __lock('Hyjal Summit', 2981, 90000, 13, 13), __lock('Hyjal Summit', 2981, 90000, 1, 13) }")
login(n)
check(state(n, "Alpha Smith", "hyjal") == "locked:13/13", "a raid listed twice counts with the most kills")
n = client(saved="{ __lock('Hyjal Summit', 2981, 90000, 1, 13) }", extra="__saved[1][5] = nil")
login(n)
check(state(n, "Alpha Smith", "hyjal") == "unknown", "a hidden lock state isn't read as free")
n = client(saved="{ __lock('Hyjal Summit', 2981, 0, 1, 13) }", extra="__saved[1][5] = true")
login(n)
check(state(n, "Alpha Smith", "hyjal") == "free", "no time left means not locked")

print("== empty and incomplete answers")
c = client()
c.advance(30); info(c)
check(rec(c, "r.raidsAt == nil") is True and state(c, "Alpha Smith", "hyjal") == "unknown", "the first empty list isn't believed yet")
c.advance(21); info(c)
check(rec(c, "r.raidsAt ~= nil") is True and state(c, "Alpha Smith", "hyjal") == "free", "empty twice means no lockouts")
a = client(saved=ONY)
login(a)
a.run("__saved = {}")
ask(a); a.advance(21); info(a)
check(state(a, "Alpha Smith", "ony") == "locked:1/1", "an empty list never erases a running lockout")
a.advance(90100)
ask(a); a.advance(21); info(a)
check(rec(a, "next(r.raids) == nil") is True, "it goes once the lockout has ended")
g = client(extra="GetNumSavedInstances, GetSavedInstanceInfo, RequestRaidInfo = nil, nil, nil")
login(g)
check(rec(g, "r.raids == nil and r.att ~= nil") is True, "without the API attunements still work")
g = client(saved=ONY, extra="function GetSavedInstanceInfo() error('boom') end")
login(g)
check(rec(g, "r.raids == nil") is True and not g.errors(), "a failing API is ignored")

print("== only what changed is sent")
a = client(saved=ONY)
login(a); a.advance(60); a.drain_outbox()
a.run("__saved[1][3] = __saved[1][3] - 80")
ask(a)
check(progs(a) == 0, "a few seconds of clock jitter sends nothing")
a.run("__saved[2] = __lock('Hyjal Summit', 2981, 80000, 1, 13)")
ask(a)
check(progs(a) > 0, "a new boss kill is sent")
asked = a.eval("__asked")
info(a); info(a)
check(a.eval("__asked") == asked, "the answer never asks again")
a.advance(5); a.drain_outbox()
a.run("__saved[2] = __lock('Hyjal Summit', 2981, 80000, 9, 13)")
info(a)
check(rec(a, "r.raids[2981][2]") == 1, "an answer another addon asked for is left alone")
a.run("__saved[2] = __lock('Hyjal Summit', 2981, 80000, 1, 13)")
at = rec(a, "r.raidsAt")
for ev in ("QUEST_TURNED_IN", "UPDATE_FACTION", "PLAYER_LEVEL_UP", "BANKFRAME_OPENED"):
    a.fire(ev); a.advance(8)
    check(rec(a, "r.raids[2981] and r.raidsAt") == at, "lockouts survive a scan after " + ev)
a.run(AT + ":Scan()")
check(rec(a, "r.raids[2981] and r.raidsAt") == at, "and after Refresh")

print("== an unchanged reading is confirmed every few hours")
c = client(saved=ONY)
login(c); at0 = rec(c, "r.raidsAt")
def hours(c, h):
    for _ in range(int(h * 2)):
        c.run("__saved[1][3] = __saved[1][3] - 1800"); c.advance(1800); c.advance(30); info(c)
hours(c, 3)
check(rec(c, "r.raidsAt") == at0, "not before 4 hours")
hours(c, 2)
check(rec(c, "r.raidsAt") > at0 + 4 * 3600, "but after that")
c = client(saved="{ __lock('Hyjal Summit', 2981, 10 * 86400, 1, 13, true) }")
login(c); at0 = rec(c, "r.raidsAt")
hours(c, 2)
check(state(c, "Alpha Smith", "hyjal") == "locked:1/13" and rec(c, "r.raidsAt") == at0, "an extended lockout of 10 days shows and isn't sent again")

print("== inside a raid")
a.run(AT + ":RequestLocks() __inside = true __saved[2] = __lock('Hyjal Summit', 2981, 80000, 9, 13)")
info(a)
check(rec(a, "r.raids[2981][2]") == 1, "an answer that arrives after entering isn't used")
a.advance(30); a.drain_outbox()
a.run("__inside = true __saved[2] = __lock('Hyjal Summit', 2981, 80000, 2, 13)")
asked = a.eval("__asked")
a.fire("PLAYER_ENTERING_WORLD", False, False)
a.run("C_Reputation.GetFactionDataByID = function(id) return { factionID = id, name = 'x', reaction = 6, currentStanding = 1, currentReactionThreshold = 0, nextReactionThreshold = 10 } end")
for _ in range(5):
    a.fire("UPDATE_FACTION"); a.advance(10)
a.advance(1900)
check(a.eval("__asked") == asked and rec(a, "r.raids[2981][2]") == 1, "lockouts aren't read or sent inside")
check(rec(a, "r.rep[529][1]") == 5, "reputation from kills waits")
a.run("C_QuestLog.IsQuestFlaggedCompleted = function() return true end")
a.fire("QUEST_TURNED_IN"); a.advance(8)
check(rec(a, "r.att.ony") is True, "an attunement still goes out right away")
a.run("__inside = false")
a.fire("PLAYER_ENTERING_WORLD", False, False)
a.advance(26); info(a)
check(rec(a, "r.raids[2981][2]") == 2 and rec(a, "r.rep[529][1]") == 6, "both are shared after leaving")

at = rec(a, "r.raidsAt")
a.run("__inside = true"); a.fire("PLAYER_ENTERING_WORLD", False, False); a.advance(600)
a.run("__inside = false"); a.fire("PLAYER_ENTERING_WORLD", False, False); a.advance(26); info(a)
check(rec(a, "r.raidsAt") > at + 600, "leaving a raid without a kill also gives the guild a new check")
at = rec(a, "r.raidsAt")
ask(a)
check(rec(a, "r.raidsAt") == at, "once")

print("== between players")
a = client(saved="{ __lock('Hyjal Summit', 2981, 90000, 5, 13) }", extra="C_QuestLog.IsQuestFlaggedCompleted = function() return true end")
b = client("Bravo", "MAGE", 1)
net = Network([a, b])
net.pump(30)
login(a); login(b)
net.pump(40)
b.run('AGGRESSION_API.UI:Open("attunements")')
check(cells(b, "Alpha Smith").startswith("Attuned, free|5/13 killed|Free|"), "Bravo sees Alpha's row (%s)" % cells(b, "Alpha Smith"))
check(cells(b, "Bravo Smith").startswith("Not Attuned|Free|Free|"), "and his own (%s)" % cells(b, "Bravo Smith"))
check(cells(b, "Charlie Smith") == "Unknown|Unknown|Unknown|-", "no data is Unknown, not Free")


def pick(value):
    b.run("%s.filter:SetValue('%s') %s:RefreshPage(%s)" % (AP, value, AT, AP))
    return shown(b)


check(pick("ony") == "Alpha", "Free for Onyxia: attuned members only (%s)" % shown(b))
check(pick("hyjal") == "Bravo", "Free for Hyjal leaves out locked and Unknown members (%s)" % shown(b))
check(pick("barrow") == "Alpha,Bravo", "Free for Barrow Deeps (%s)" % shown(b))
check(pick("needony") == "Bravo", "Needs Onyxia attunement (%s)" % shown(b))
check(pick("all") == "Alpha,Bravo,Charlie,Delta", "Everyone")
leg = b.eval(AP + ".legend:GetText()")
check("Hyjal 1" in leg and "Onyxia 0" in leg and "2 of 4 level 60s share lockouts" in leg, "summary line (%s)" % leg)
tip = b.eval("""(function() local t = %s.raidTable for _, r in ipairs(t.view) do if r.name == 'Alpha Smith' then
    local title, lines = t.opts.tooltip(r) local o = {} for _, l in ipairs(lines) do o[#o + 1] = type(l) == 'table' and (l[1] .. '=' .. l[2]) or l end
    return table.concat(o, '\\n') end end end)()""" % AP)
check("resets in 1d" in tip and "The Watchers" in tip and "Argent Dawn" in tip and "Lockouts checked" in tip, "row tooltip")
check("Molten Core" not in tip and "Zandalar" not in tip, "unreleased raids and other factions aren't listed")
check(b.eval("%s:Get('prog', 'Alpha Smith').att.mc" % S) is True, "but Molten Core is still scanned and shared")

print("== how long a reading counts")
free = "{ id = 'Alpha Smith', raids = {}, raidsAt = %s, level = 60 }"
def ls(record, last="nil", key=2):
    return b.eval("(function() local now = GetServerTime() local s = %s:LockState(%s, %s.LOCKS[%d], %s) return s.state .. (s.killed and (':' .. s.killed .. '/' .. s.total) or '') end)()" % (AT, record, AT, key, last))
check(ls(free % "now - 86400", "now - 80000") == "free", "checked yesterday, offline since: still free")
check(ls(free % "now - 86400", "now") == "unknown", "online long after the last check: Unknown")
check(ls("{ raids = { [2981] = { now + 500, 3, 13 } }, raidsAt = now - 86400 }", "now") == "locked:3/13", "a running lockout stays, however old the check")
check(ls("{ raids = { [2981] = { now - 5, 3, 13 } }, raidsAt = now - 86400 }", "now - 80000") == "free", "an ended lockout is free again")
check(ls("nil") == "unknown" and ls("{ att = {} }") == "unknown", "older versions are Unknown")

print("== hostile and damaged values")
for raids, want in (("{ [2981] = { now + 500, -4, 13 } }", "locked:0/13"), ("{ [2981] = { now + 500, 1e300, 13 } }", "locked:13/13"),
                    ("{ [2981] = { now + 500, 2, 1e300 } }", "locked:2/13"), ("{ [2981] = { now + 500, 2, 0 } }", "locked:2/13"),
                    ("{ [2981] = { now + 500 } }", "locked:0/13"), ("{ [2981] = { now + 1e9, 2, 13 } }", "unknown"),
                    ("{ [2981] = {} }", "free"), ("{ [2981] = 'x' }", "free"), ("'x'", "unknown")):
    got = ls("{ raids = %s, raidsAt = now }" % raids)
    check(got == want, "%s reads %s (%s)" % (raids, want, got))
check(ls("{ raids = {}, raidsAt = now + 90000 }") == "unknown", "a check time in the future isn't believed")
valid = lambda r: b.eval("%s:Valid('prog', %s)" % (S, r))
check(valid("{ id = 'Alpha Smith', att = {}, rep = {}, raids = { [1] = { 1, 2, 3, 4 } }, raidsAt = 5 }") is True, "room for more values later")
check(valid("{ id = 'Alpha Smith', raids = { x = { 1 } } }") is False and valid("{ id = 'Alpha Smith', raids = { [1] = { 'x' } } }") is False
      and valid("{ id = 'Alpha Smith', raidsAt = 'x' }") is False, "wrong types are refused")
b.run("""local r = %s:Get('prog', 'Alpha Smith') r.raids = { [2981] = { GetServerTime() + 500, -1e300, 1e300 }, [5] = {} } r.raidsAt = GetServerTime()
    %s:RefreshPage(%s) local t = %s.raidTable for _, k in ipairs({ 'ony', 'hyjal', 'barrow', 'checked', 'level' }) do t.sortKey = k t:Refresh() t:Render() end
    for _, x in ipairs(t.view) do t.opts.tooltip(x) end""" % (S, AT, AP, AP))
check(not b.errors(), "page, sorting and tooltips handle them (%s)" % b.errors()[:1])

print("== seen inside the raid after the last check")
b.run("""local now = GetServerTime() local r = %s:Get('prog', 'Alpha Smith') r.raids, r.raidsAt = {}, now - 3 * 3600
    local m = AGGRESSION_API.Guild.members['Alpha Smith'] m.online, m.lastOnline, m.zone = false, now, 'Hyjal Summit' %s:NoteRaiders()""" % (S, AT))
check(state(b, "Alpha Smith", "hyjal") == "unknown", "logged out inside Hyjal: Unknown, not Free")
check(state(b, "Alpha Smith", "barrow") == "free", "the other raids still count")
b.run("AGGRESSION_API.Guild.members['Alpha Smith'].zone = 'Orgrimmar' %s:NoteRaiders()" % AT)
check(state(b, "Alpha Smith", "hyjal") == "unknown", "also after leaving, until the next check")
b.run("%s:Get('prog', 'Alpha Smith').raidsAt = GetServerTime()" % S)
check(state(b, "Alpha Smith", "hyjal") == "free", "a new check counts again")
check(ls("{ raids = {}, raidsAt = now - 86400 }") == "unknown", "no last-online time: an old check doesn't count")

print("== below level 60")
low = b.eval("""(function() for _, x in ipairs(%s.raidTable.view) do if x.name == 'Alpha Smith' then x.level = 55
    x.locks.ony = { state = 'free' } x.locks.hyjal = { state = 'free' } x.raids.ony = { state = 'done' } end end return true end)()""" % AP)
check(cells(b, "Alpha Smith").startswith("Attuned|-|-|"), "never shown as free (%s)" % cells(b, "Alpha Smith"))
low = b.eval("""(function() local r for _, x in ipairs(%s:Rows()) do if x.name == 'Bravo Smith' then r = x end end
    r.level = 45 return tostring(%s.IsFree(r, %s.LOCKS[2])) end)()""" % (AT, AT, AT))
check(low == "false", "never listed as free")

print("== sharing switched off")
a.advance(5); a.drain_outbox()
a.run(AT + ":SetShareLocks(false)"); a.advance(2)
check(rec(a, "r.raids == nil and r.raidsAt == nil and r.att.ony") is True, "lockouts leave the record, attunements stay")
net.pump(20)
check(rec(b, "r.raids == nil") is True, "others stop showing them")
asked = a.eval("__asked")
a.advance(2000); a.fire("PLAYER_ENTERING_WORLD", False, False); a.advance(30); info(a)
check(a.eval("__asked") == asked and rec(a, "r.raids == nil") is True, "and nothing is read any more")
a.run(AT + ":SetShareLocks(true)"); info(a)
check(rec(a, "r.raids[2981] ~= nil") is True, "switching it on shares them again")
a.run("__o = AGGRESSION_API.UI:OptionsDialog()")
check(a.eval("__o ~= nil") is True, "Options opens")

print("== a second PC or an older version")
a.run("local r = AGGRESSION_API.U.Copy(%s:Get('prog', 'Alpha Smith')) r.raids, r.raidsAt = nil, nil %s:Put('prog', r)" % (S, S))
ask(a)
check(rec(a, "r.raids and r.raids[2981] ~= nil") is True, "a record rewritten without lockouts is repaired")
a.run("""__saved = {} local r = AGGRESSION_API.U.Copy(%s:Get('prog', 'Alpha Smith')) local now = GetServerTime()
    r.raids, r.raidsAt = { [3052] = { now + 90000, 4, 8 } }, now + 10 %s:Put('prog', r)""" % (S, S))
a.advance(20); a.run(AT + ":Scan()")
check(state(a, "Alpha Smith", "barrow") == "locked:4/8", "a newer reading from another PC is kept")
a.run("""__saved = { __lock('Hyjal Summit', 2981, 90000, 6, 13) } local r = AGGRESSION_API.U.Copy(%s:Get('prog', 'Alpha Smith'))
    r.raids, r.raidsAt = {}, GetServerTime() + 1e8 %s:Put('prog', r)""" % (S, S))
ask(a)
check(state(a, "Alpha Smith", "hyjal") == "locked:6/13", "a check time far ahead doesn't block new readings")
for c in (a, b, e, x, n, g):
    check(not c.errors(), "no Lua errors on %s (%s)" % (c.name, c.errors()[:1]))

print("%d failure(s)" % fails)
sys.exit(1 if fails else 0)
