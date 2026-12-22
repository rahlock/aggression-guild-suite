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
        if r.data and r.data.name == '%s' then local o = {} for i = 3, 7 do o[#o + 1] = r.cells[i]:GetText() end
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
check(cells(b, "Alpha Smith").startswith("Attuned|Free|5 of 13|Free|"), "Bravo sees Alpha's row (%s)" % cells(b, "Alpha Smith"))
check(cells(b, "Bravo Smith").startswith("Not Attuned|-|Free|Free|"), "and his own (%s)" % cells(b, "Bravo Smith"))
check(cells(b, "Charlie Smith") == "Unknown|Unknown|Unknown|Unknown|-", "no data is Unknown, not Free")


def pick(value):
    b.run("%s.filter:SetValue('%s') %s:RefreshPage(%s)" % (AP, value, AT, AP))
    return shown(b)


check(pick("ony") == "Alpha", "Free for Onyxia: attuned members only (%s)" % shown(b))
check(pick("hyjal") == "Bravo", "Free for Hyjal leaves out locked and Unknown members (%s)" % shown(b))
check(pick("barrow") == "Alpha,Bravo", "Free for Barrow Deeps (%s)" % shown(b))
check(pick("needony") == "Bravo", "Needs Onyxia attunement (%s)" % shown(b))
check(pick("all") == "Alpha,Bravo,Charlie,Delta", "Everyone")
leg = b.eval(AP + ".legend:GetText()")
check("Hyjal locked|r  1" in leg and "Onyxia locked|r  0" in leg and "Sharing  2 of 4" in leg, "summary line (%s)" % leg)
tip = b.eval("""(function() local t = %s.raidTable for _, r in ipairs(t.view) do if r.name == 'Alpha Smith' then
    local title, lines = t.opts.tooltip(r) local o = {} for _, l in ipairs(lines) do o[#o + 1] = type(l) == 'table' and (l[1] .. '=' .. l[2]) or l end
    return table.concat(o, '\\n') end end end)()""" % AP)
check(all(x in tip for x in ("Resets in", "1d", "The Watchers", "Argent Dawn", "Last checked", "5 of 13")), "row tooltip")
check("," not in tip + leg + cells(b, "Alpha Smith"), "no commas in the wording")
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
check(cells(b, "Alpha Smith").startswith("Attuned|-|-|-|"), "never shown as free (%s)" % cells(b, "Alpha Smith"))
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

print("== seen in a boss kill (members without AGGRESSION)")
RAID = """
__zones = {}
function GetInstanceInfo() return __inst[1], "raid", 9, "20 Player", 20, 0, false, __inst[2], 20 end
function IsInRaid() return true end
function IsInGroup() return true end
function GetNumGroupMembers() local n = 0 for _ in pairs(__group) do n = n + 1 end return n end
function GetRaidRosterInfo(i) local g = __group["raid" .. i] if g then return g.name, 0, 1, 60, "Class", g.class, g.zone, g.online ~= false, false end end
__inst = { "Hyjal Summit", 2981 }
__group = { raid1 = { name = "%s", last = "Smith", class = "MAGE", zone = "Hyjal Summit" },
    raid2 = { name = "Charlie", last = "Smith", class = "PRIEST", zone = "Hyjal Summit" },
    raid3 = { name = "Delta", last = "Smith", class = "ROGUE", zone = "Orgrimmar" },
    raid4 = { name = "Pug", last = "Person", class = "ROGUE", zone = "Hyjal Summit" } }
"""
HY = "{ __lock('Hyjal Summit', 2981, 90000, 2, 13) }"


def kill(c, enc, ok=1):
    c.fire("ENCOUNTER_END", enc, "Boss", 9, 20, ok, None)
    c.advance(1.5)


def leave(c, saved=HY):
    c.run("__inside = false __saved = %s" % saved)
    ask(c); c.advance(125)


a, b = client(extra=RAID % "Alpha"), client("Bravo", "MAGE", 1, extra=RAID % "Bravo")
net = Network([a, b]); net.pump(20)
login(a); login(b); net.pump(20)
a.run("__inside = true"); b.run("__inside = true")
kill(a, 3337); kill(a, 3338); kill(a, 3338); kill(a, 3339, 0)
a.fire("BOSS_KILL", 3338, "Boss"); a.advance(1.5)
kill(b, 3337); kill(b, 3338)
check(a.eval("%s:Get('raidseen', 'Alpha Smith') == nil" % S) is True, "nothing is sent from inside")
leave(a); net.pump(10)
check(state(b, "Charlie Smith", "hyjal") == "locked:2/13", "Charlie (no addon) is locked for everyone, wipes and repeats not counted (%s)" % state(b, "Charlie Smith", "hyjal"))
check(state(b, "Delta Smith", "hyjal") == "unknown", "in the group but elsewhere: not counted")
check(b.eval("%s:Get('raidseen', 'Alpha Smith').seen['Pug Person'] == nil" % S) is True, "only guild members")
check(state(b, "Charlie Smith", "barrow") == "unknown", "other raids stay Unknown")
b.run('AGGRESSION_API.UI:Open("attunements")')
check(cells(b, "Charlie Smith") == "Unknown|Unknown|2+ of 13|Unknown|-", "shown as at least 2 (%s)" % cells(b, "Charlie Smith"))
leave(b); net.pump(10)
rv = b.eval("%s:Get('raidseen', 'Alpha Smith').rv" % S)
for _ in range(3): leave(a)
check(a.eval("%s:Get('raidseen', 'Alpha Smith').rv" % S) == rv, "the same notes aren't sent again")
check(b.eval("%s:Get('raidseen', 'Bravo Smith') == nil" % S) is True, "a second raider who saw the same sends nothing")
b.run("__inside = true"); kill(b, 3340); leave(b); net.pump(10)
check(state(a, "Charlie Smith", "hyjal") == "locked:3/13", "but does with more kills")
idx = "{ state = 'locked', killed = 2, total = 13, expiry = now + 500, at = now - 1000, seen = 'X Y' }"
own = lambda p: b.eval("(function() local now = GetServerTime() local s = %s:LockState(%s, %s.LOCKS[2], now, nil, %s) return s.state .. ':' .. tostring(s.killed) end)()" % (AT, p, AT, idx))
check(own("{ raids = {}, raidsAt = now }") == "free:nil", "their own later check wins")
check(own("{ raids = {}, raidsAt = now - 1000 }") == "free:nil", "any check they made that still counts wins")
check(own("{ raids = {}, raidsAt = now - 30000 }") == "locked:2", "a check too old to trust doesn't")
check(own("{ raids = { [2981] = { now + 500, 5, 13 } }, raidsAt = now - 5000 }") == "locked:5", "their own kill count wins")
check(own("{ raids = { [2981] = { now + 500, 1, 13 } }, raidsAt = now - 5000 }") == "locked:1", "also when lower")
check(own("{ id = 'Bravo Smith' }") == "unknown:nil", "nobody else can set what I see about myself")
check(own("{ noLocks = true }") == "unknown:nil", "a member who switched sharing off isn't shown")
b.run("""%s:Records('raidseen')['Zed Smith'] = { id = 'Zed Smith', rv = 1, raids = { [2981] = { 1e300, 1e300, 0 }, [249] = { GetServerTime() + 500, -5, 0 }, [3052] = {} },
    seen = { ['Delta Smith'] = { [2981] = 5, [249] = 1e300, [3052] = 1 }, ['Nobody Here'] = { [249] = 2 } } } %s:RefreshPage(%s)""" % (S, AT, AP))
check(state(b, "Delta Smith", "ony") == "locked:1/1" and state(b, "Delta Smith", "hyjal") == "unknown", "damaged values are limited or ignored")
b.run("%s:Records('raidseen')['Zed Smith'] = nil" % S)
a.run(AT + ":SetShareLocks(false)"); net.pump(10)
check(b.eval("%s:Get('raidseen', 'Alpha Smith') == nil and %s:Get('prog', 'Alpha Smith').noLocks" % (S, S)) is True, "switching sharing off takes back what I saw")
a.run("__inside = true"); kill(a, 3341)
check(a.eval("AGGRESSION_API.char.raidKills == nil") is True, "and records nothing more")
a.run(AT + ":SetShareLocks(true)")
check(rec(a, "r.noLocks == nil") is True, "switching it on clears that")
# opted out elsewhere: a new PC without the setting keeps the choice
a.run("""local r = AGGRESSION_API.U.Copy(%s:Get('prog', 'Alpha Smith')) r.noLocks = true r.raids, r.raidsAt = nil, nil %s:Put('prog', r)
    AGGRESSION_API.db.global.settings.shareLocks = nil %s:Scan()""" % (S, S, AT))
check(rec(a, "r.noLocks") is True and a.eval(AT + ":SharesLocks()") is False, "the choice made on another PC is kept")
b.run("__inside = true"); b.run("local r = AGGRESSION_API.U.Copy(%s:Get('prog', 'Charlie Smith') or { id = 'Charlie Smith' }) r.noLocks = true r.rv = 1 %s:Records('prog')['Charlie Smith'] = r" % (S, S))
b.run("__inside = false __saved = %s" % HY); leave(b)
check(b.eval("%s:Get('raidseen', 'Bravo Smith').seen['Charlie Smith'] == nil" % S) is True, "also without a new kill")
b.run("__inside = true __group.raid3.zone = 'Hyjal Summit'"); kill(b, 3341); leave(b)
check(b.eval("%s:Get('raidseen', 'Bravo Smith').seen['Charlie Smith'] == nil and %s:Get('raidseen', 'Bravo Smith').seen['Delta Smith'] ~= nil" % (S, S)) is True, "someone who opted out is dropped from the notes")
b.run("%s:Records('prog')['Charlie Smith'] = nil" % S)
b.advance(90100)
check(state(b, "Charlie Smith", "hyjal") == "unknown", "it ends with the lockout: Unknown, not Free")
c = client(extra=RAID % "Alpha"); login(c)
c.run("__inside = true __inst = { \"Onyxia's Lair\", 249 } for _, g in pairs(__group) do g.zone = 'x' end"); kill(c, 1084); kill(c, 1085)
leave(c, ONY.replace("90000", "50000"))
check(state(c, "Charlie Smith", "ony") == "locked:1/1", "never more kills than bosses")
c.advance(50100); c.run("__inside = true __group.raid2 = nil"); kill(c, 1084)
c.run("__group.raid2 = __group.raid4"); leave(c, ONY)
check(state(c, "Charlie Smith", "ony") == "unknown", "notes from the last lockout don't count for the new one")
c = client(extra=RAID % "Alpha"); login(c)
c.run("__inside = true"); kill(c, 3337); leave(c, "{}")
check(c.eval("%s:Get('raidseen', 'Alpha Smith') == nil" % S) is True, "without a lockout of my own nothing is claimed")
c.run("__inside = true __inst = { 'Blackrock Spire', 229 }"); kill(c, 1)
check(c.eval("AGGRESSION_API.char.raidKills[229] == nil") is True, "other instances aren't recorded")
check(not c.errors(), "no errors (%s)" % c.errors()[:1])

for c in (a, b, e, x, n, g):
    check(not c.errors(), "no Lua errors on %s (%s)" % (c.name, c.errors()[:1]))

print("%d failure(s)" % fails)
sys.exit(1 if fails else 0)
