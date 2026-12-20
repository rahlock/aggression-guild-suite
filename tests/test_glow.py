"""Raid-frame glow for summon requests (Summons highlight): cost, combat safety, secret values,
and live + test copies loaded together.

Audit item M8: the 2.7.0 glow looked up ~3,200 global frame names per lit player every 0.5 s and
re-anchored itself to secure raid frames (copying their strata) in combat.
"""
import os
import subprocess
import sys
from harness import Client

FAILS = []


def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]


SM = "AGGRESSION_API.modules.summons"
# A secret value stand-in: issecretvalue says so, and arithmetic on it raises, like the client.
PRE = """
__SECRET = setmetatable({}, { __add = function() error("attempt to perform arithmetic on a secret value") end,
  __mul = function() error("attempt to perform arithmetic on a secret value") end,
  __div = function() error("attempt to perform arithmetic on a secret value") end })
function issecretvalue(v) return v == __SECRET end
function UnitIsUnit(x, y) return x == y end
"""
MISSES = """
__miss = 0
local mt = getmetatable(_G) or {}
local old = mt.__index
__missed = {}
mt.__index = function(t, k)
  if k ~= "LibStub" and k ~= "PartyFrame" then __miss = __miss + 1 __missed[#__missed + 1] = tostring(k) end
  if type(old) == "function" then return old(t, k) elseif type(old) == "table" then return old[k] end
end
setmetatable(_G, mt)
"""
R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "MAGE", 3, True), ("Charlie", "PRIEST", 4, True), ("Delta", "ROGUE", 4, True)]


def lit_glows(c, mod=SM):
    return c.eval("(function() local o = {} for _, g in ipairs(%s.glows) do if g:IsShown() then o[#o+1] = g.who end end "
                  "table.sort(o) return table.concat(o, ',') end)()" % mod)


def raid(c, names, protected=True):
    """Puts the named players in raid1..N with Blizzard raid frames CompactRaidFrame1..N."""
    lines = ["__inGroup = true __player.raid = true __group = {}"]
    for i, n in enumerate(names, 1):
        first, last = n.split(" ")
        lines.append('__group["raid%d"] = { name = "%s", last = "%s", class = "MAGE", subgroup = 1 }' % (i, first, last))
        lines.append('if not CompactRaidFrame%d then CreateFrame("Button", "CompactRaidFrame%d", UIParent) end' % (i, i))
        lines.append('CompactRaidFrame%d.unit = "raid%d" CompactRaidFrame%d:Show() CompactRaidFrame%d.__protected = %s'
                     % (i, i, i, i, "true" if protected else "false"))
        lines.append('CompactRaidFrame%d.__left = %d CompactRaidFrame%d.__bottom = 300' % (i, 100 + 80 * i, i))
    c.run("\n".join(lines))
    c.fire("GROUP_ROSTER_UPDATE")
    c.advance(1)


print("== the glow finds raid frames without scanning thousands of names")
a = Client("Alpha", "WARLOCK", 0, R, pre=PRE)
raid(a, ["Bravo Smith", "Charlie Smith", "Delta Smith"])
a.run(MISSES)
a.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith")
a.advance(0.6)
check(lit_glows(a) == "Charlie Smith", "Charlie's raid frame glows (%s)" % lit_glows(a))
check(a.eval(SM + ".glows[1].target == CompactRaidFrame2"), "on the frame that shows Charlie")
first = a.eval("__miss")
check(first < 400, "one full scan is a few hundred lookups, not thousands (%d)" % first)
a.run("__miss = 0")
a.advance(10)  # 20 checks
check(a.eval("__miss") == 0, "while Charlie's frame is on screen, the half-second checks look up no names (%d)" % a.eval("__miss"))
check(lit_glows(a) == "Charlie Smith", "and the glow stays")
check(a.eval("__miss") < 400, "(the scan counter ignores the two library globals checked per player)")
# the frame moves (out of combat): the glow follows without being anchored to it
a.run("CompactRaidFrame2.__left = 700")
a.advance(0.6)
check(a.eval(SM + ".glows[1].pl") == 700, "the glow follows the frame when it moves (%s)" % a.eval(SM + ".glows[1].pl"))
# a lit player with no frame on screen: rescans, but at most every half second
a.run("CompactRaidFrame2:Hide() __miss = 0")
a.advance(5)
per = a.eval("__miss") / 10.0
check(lit_glows(a) == "", "no glow while Charlie's frame is hidden")
check(per < 400, "and at most one scan per half second while it's missing (%d lookups per check)" % per)
a.run("CompactRaidFrame2:Show()")
a.advance(0.6)
check(lit_glows(a) == "Charlie Smith", "the glow comes back when the frame is shown again")
# a new raid frame made after the scan (raid grew): found on the next check
a.fire("CHAT_MSG_GUILD", "123", "Delta-Smith")
a.run("""CompactRaidFrame3.unit = "raid8"
CreateFrame("Button", "CompactRaidFrame4", UIParent).unit = "raid3" CompactRaidFrame4.__protected = true""")
a.advance(0.6)
check(lit_glows(a) == "Charlie Smith,Delta Smith", "a frame made after the last scan is found (%s)" % lit_glows(a))
# the group changes: the cache is dropped and rebuilt
a.run("__cacheBefore = %s.frameCache AGGRESSION_API.Emit('GROUP_UPDATED')" % SM)
check(a.eval("__cacheBefore ~= nil and %s.frameCache ~= __cacheBefore" % SM), "group change drops the frame cache and scans again")
a.advance(0.6)
check(lit_glows(a) == "Charlie Smith,Delta Smith", "and the glows are still right after it")
check(not errs(a), "no errors %s" % errs(a)[:2])

# a raid frame drawn at another scale than UIParent: the glow is placed in UIParent's coordinates
a.run("CompactRaidFrame2.GetEffectiveScale = function() return 0.5 end CompactRaidFrame2.__left = 800")
a.advance(0.6)
g = a.eval("(function() for _, g in ipairs(%s.glows) do if g.who == 'Charlie Smith' and g:IsShown() then return g.pl .. ',' .. g.pb .. ',' .. g.pw end end end)()" % SM)
check(g == "400,150,200", "scaled raid frames: position and size are converted (%s)" % g)
a.run("CompactRaidFrame2.GetEffectiveScale = nil")
a.advance(0.6)
print("== combat: nothing of ours is tied to a protected raid frame")
anchored = a.eval("""(function() for _, g in ipairs(%s.glows) do
  for _, p in ipairs(g.__points or {}) do if p.__protected then return true end end end return false end)()""" % SM)
check(anchored is False, "the glow is never anchored to a raid frame")
check(a.eval(SM + ".glows[1]:GetParent() == UIParent"), "and is parented to UIParent")
a.run("__combat = true")
a.fire("PLAYER_REGEN_DISABLED")
# in combat the raid frames are reused for other players and move around
a.run("CompactRaidFrame2.unit = 'raid8' CompactRaidFrame3.unit = 'raid2' CompactRaidFrame3.__left = 900")
a.advance(0.6)
check(a.eval("(function() for _, g in ipairs(%s.glows) do if g.who == 'Charlie Smith' and g:IsShown() then return g.target == CompactRaidFrame3 end end end)()" % SM),
      "in combat the glow still follows Charlie to the reused frame")
a.run("local r = %s:ActiveFor('Charlie Smith') r.status = 'done' AGGRESSION_API.Emit('STORE_CHANGED', 'summon', r, r, 'Charlie Smith')" % SM)
a.advance(0.6)
check(lit_glows(a) == "Delta Smith", "and goes away in combat when the request is done (%s)" % lit_glows(a))
a.run("__combat = false")
a.fire("PLAYER_REGEN_ENABLED")
check(not errs(a), "no blocked actions or errors in combat %s" % errs(a)[:2])

print("== secret values: geometry, strata and level are guarded")
a.run("CompactRaidFrame4.GetLeft = function() return __SECRET end")
a.advance(0.6)
check(lit_glows(a) == "", "a secret position hides the glow instead of placing it wrong")
a.run("CompactRaidFrame4.GetLeft = nil CompactRaidFrame4.GetFrameStrata = function() return __SECRET end "
      "CompactRaidFrame4.GetFrameLevel = function() return __SECRET end "
      "for _, g in ipairs(%s.glows) do g.target = nil end" % SM)
a.advance(0.6)
check(lit_glows(a) == "Delta Smith", "a secret strata or level still shows the glow")
check(a.eval(SM + ".glows[1].__strata") == "MEDIUM", "with a safe default strata (%s)" % a.eval(SM + ".glows[1].__strata"))
a.run("CompactRaidFrame4.GetFrameStrata = function() return 'SOMETHING' end for _, g in ipairs(%s.glows) do g.target = nil end" % SM)
a.advance(0.6)
check(a.eval(SM + ".glows[1].__strata") == "MEDIUM", "and an unknown strata isn't copied")
a.run("CompactRaidFrame4.unit = __SECRET")
a.advance(0.6)
check(lit_glows(a) == "", "a frame whose unit is secret is skipped")
check(not errs(a), "no errors %s" % errs(a)[:2])
a.advance(130)
check(a.eval(SM + ".hlTicker") is None and lit_glows(a) == "", "everything stops after the highlight runs out")

print("== live and test copies loaded together draw one glow")
build = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "AGGRESSION_Test")
subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools", "make_test.py"), build],
               check=True, capture_output=True)
both = Client("Alpha", "WARLOCK", 0, R, pre=PRE,
              addons=[("AGGRESSION", os.path.join(os.path.dirname(__file__), "..", "AGGRESSION")), ("AGGRESSION_Test", build)])
raid(both, ["Bravo Smith", "Charlie Smith"])
both.fire("CHAT_MSG_GUILD", "123", "Charlie-Smith")
both.advance(0.6)
TSM = "AGGRESSION_TEST_API.modules.summons"
check(both.eval(TSM + ":IsHighlighted('Charlie Smith')") is True, "the test copy highlights Charlie's row too")
check(lit_glows(both) == "Charlie Smith", "the live copy draws the glow")
check(lit_glows(both, TSM) == "", "the test copy doesn't draw a second one on the same frame")
check(not errs(both) and not errs(both, "AGGRESSION_TEST_API"), "no errors %s" % (errs(both) + errs(both, "AGGRESSION_TEST_API"))[:2])

print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
