"""Live and test copies loaded together (audit M6): the test copy leaves pop-ups, sounds,
the countdown logo, raid conversion and raid moves to the live copy, so nothing happens
twice. On its own the test copy still does all of it."""
import os
import subprocess
import sys
from harness import Client

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

HERE = os.path.dirname(os.path.abspath(__file__))
LIVE = os.path.join(HERE, "..", "AGGRESSION")
BUILD = os.path.join(HERE, "..", "build", "AGGRESSION_Test")
subprocess.run([sys.executable, os.path.join(HERE, "..", "tools", "make_test.py"), BUILD], check=True, capture_output=True)

def errs(c, api):
    e = c.lua.eval(api + ".db.global.errors")
    return ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "WARRIOR", 3, True)]
PRE = """
function IsInInstance() return true, "raid" end
function GetReadyCheckStatus(u) return "waiting" end
__sounds = 0
PlaySound = function() __sounds = __sounds + 1 end
"""
L, T = "AGGRESSION_API", "AGGRESSION_TEST_API"
both = Client("Alpha", "WARLOCK", 0, R, pre=PRE, addons=[("AGGRESSION", LIVE), ("AGGRESSION_Test", BUILD)])
alone = Client("Alpha", "WARLOCK", 0, R, pre=PRE, addons=[("AGGRESSION_Test", BUILD)])

print("== the helper")
check(both.eval(L + ".DeferToLive()") is False, "the live copy never defers")
check(both.eval(T + ".DeferToLive()") is True, "the test copy defers when the live copy is loaded")
check(both.eval(T + ".DeferToLive('raidcheck')") is True, "... and has that module on")
both.run(L + ".modules.raidcheck.enabled = false")
check(both.eval(T + ".DeferToLive('raidcheck')") is False, "a module the live copy has turned off isn't deferred")
both.run(L + ".modules.raidcheck.enabled = true")
check(alone.eval(T + ".DeferToLive()") is False and alone.eval(T + ".DeferToLive('teams')") is False, "the test copy alone never defers")

print("== ready check window and countdown logo")
for c in (both, alone):
    c.run("__inGroup = true __player.raid = true __group = { raid1 = { name = 'Alpha', last = 'Smith', class = 'WARLOCK', subgroup = 1 }, raid2 = { name = 'Bravo', last = 'Smith', class = 'WARRIOR', subgroup = 1 } }")
    c.fire("GROUP_ROSTER_UPDATE"); c.advance(1)
    c.fire("READY_CHECK", "Bravo-Smith", 30)
    c.fire("START_PLAYER_COUNTDOWN", "Bravo-Smith", 10)
shown = lambda c, api: c.eval("(function() local w = %s.RaidCheck.win return w ~= nil and w:IsShown() end)()" % api)
logo = lambda c, api: c.eval("(function() local f = %s.RaidCheck.cd return f ~= nil and f:IsShown() end)()" % api)
check(shown(both, L) is True, "the live copy pops up its Ready Check window")
check(shown(both, T) is False, "the test copy doesn't pop up a second one")
check(logo(both, L) is True and logo(both, T) is False, "one countdown logo, from the live copy")
check(shown(alone, T) is True and logo(alone, T) is True, "the test copy alone pops up and shows the logo")

print("== notifications")
def toasts(c, api):
    return c.eval("(function() local n = 0 for _ in pairs(%s.UI.toasts or {}) do n = n + 1 end return n end)()" % api)
for c, api in ((both, L), (both, T), (alone, T)):
    c.run("__sounds = 0 __toast = 0 local UI = %s.UI local t = UI.Toast UI.Toast = function(...) __toast = __toast + 1 return t(...) end" % api)
    c.run(api + ".db.global.settings.notify.summon = { toast = true, chat = true, sound = 'RAID_WARNING' }")
    before = len(c.chat())
    c.run(api + ".Notify('summon', 'Summon request', 'Bravo at Molten Core')")
    c.run("__res = { __toast, __sounds }")
    res = (c.eval("__res[1]"), c.eval("__res[2]"), len(c.chat()) - before)
    if c is both and api == L:
        check(res[0] == 1 and res[1] == 1 and res[2] == 1, "the live copy: pop-up, sound and chat line %r" % (res,))
    elif c is both:
        check(res[0] == 0 and res[1] == 0 and res[2] == 1, "the test copy next to it: chat line only %r" % (res,))
    else:
        check(res[0] == 1 and res[1] == 1, "the test copy alone: pop-up and sound %r" % (res,))

print("== a module the live copy has off, or a live copy that failed to load")
both.run(L + ".modules.summons.enabled = false __toast = 0")
both.run(T + ".Notify('summon', 'Summon request', 'x')")
check(both.eval("__toast") == 1 and both.eval(T + ".modules.summons.Shadowed()") is False,
      "with Summons off in the live copy, the test copy pops up summons itself")
both.run(L + ".modules.summons.enabled = true")
both.run("__saved = " + L + ".modules " + L + ".modules = {}")
check(both.eval(T + ".DeferToLive('raidcheck')") is False and both.eval(T + ".RaidTeams:Deferred()") is False,
      "a live copy whose modules never loaded doesn't silence the test copy")
both.run(L + ".modules = __saved")

print("== raid moves and raid conversion")
check(both.eval(T + ".RaidTeams:Deferred()") is True and both.eval(L + ".RaidTeams:Deferred()") is False, "the live copy handles teams")
both.run("__moves = 0 SetRaidSubgroup = function() __moves = __moves + 1 end SwapRaidSubgroup = SetRaidSubgroup")
check(both.eval(T + ".RaidTeams:ArrangeRaid()") is False and both.eval("__moves") == 0, "the test copy never moves raid members")
both.run("__converted = 0 C_PartyInfo.ConvertToRaid = function() __converted = __converted + 1 end "
         "__player.raid = false UnitIsGroupLeader = function() return true end "
         + T + ".RaidTeams.activeTeam = 't1' " + L + ".RaidTeams.activeTeam = 't1'")
both.fire("GROUP_ROSTER_UPDATE")
check(both.eval("__converted") == 1, "the party is turned into a raid once, not twice (%s)" % both.eval("__converted"))

check(not errs(both, L) and not errs(both, T) and not errs(alone, T),
      "no errors %s" % (errs(both, L) + errs(both, T) + errs(alone, T))[:3])
print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
