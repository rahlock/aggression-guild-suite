"""Raid Teams access control: Guild Master and officers only, checked against the live guild
roster everywhere (UI, internal functions and incoming addon messages)."""
import sys
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

PRE = """
__invites = {}
C_PartyInfo.InviteUnit = function(n) __invites[#__invites + 1] = n end
"""
# Gus = Guild Master (rank 0), Olive = officer (rank 1), Mel = member (rank 3), Marco = member and Team Marco's leader
R = [("Gus", "WARRIOR", 0, True), ("Olive", "PRIEST", 1, True), ("Mel", "MAGE", 3, True), ("Marco", "WARRIOR", 4, True),
     ("Shifty", "ROGUE", 4, True)]
g = Client("Gus", "WARRIOR", 0, R, pre=PRE)
o = Client("Olive", "PRIEST", 1, R, pre=PRE)
mel = Client("Mel", "MAGE", 3, R, pre=PRE)
marco = Client("Marco", "WARRIOR", 4, R, pre=PRE)
net = Network([g, o, mel, marco])
net.pump(30)
TM = "AGGRESSION_API.RaidTeams"
UI = "AGGRESSION_API.UI"
def tab_shown(c): return c.eval("(function() for _, t in ipairs(%s.main.tabs) do if t.key == 'teams' then return t:IsShown() end end end)()" % UI)
def open_teams(c):
    c.run("%s:ShowPage('teams')" % UI)
    return c.eval("%s.current" % UI) == "teams"
def set_rank(name, rank):
    for c in (g, o, mel, marco):
        c.run("for _, p in ipairs(__roster) do if p.name == '%s' then p.rank = %d end end" % (name, rank))
        c.fire("GUILD_ROSTER_UPDATE"); c.advance(2)
for c in (g, o, mel, marco): c.run("%s:Open()" % UI)

print("== 1-3: who sees Raid Teams")
check(open_teams(g) and tab_shown(g), "1. Guild Master: tab shown, page opens")
check(open_teams(o) and tab_shown(o), "2. Officer: tab shown, page opens")
check(not tab_shown(mel) and not open_teams(mel), "3. Member: tab hidden, page won't open")
check(mel.eval("%s.page" % TM) is None, "   nothing of the page (rosters, leaders, toggles) is ever built for a member")
check(mel.eval("AGGRESSION_API.UI.main.tabs[5]:IsShown()") is True and mel.eval("AGGRESSION_API.UI.main.tabs[8]:IsShown()") is False,
      "   other tabs unaffected")

print("== 4: other ways in")
mel.run("%s.main:Hide() AGGRESSION_API.char.lastTab = 'teams'" % UI)
mel.run('SlashCmdList.AGGRESSION("")')
check(mel.eval("%s.current" % UI) == "members", "4. /agg with Raid Teams as the last tab opens Members")
mel.run("%s:Open('teams')" % UI); mel.run("%s:Toggle('teams')" % UI); mel.run("%s:Toggle('teams')" % UI)
check(mel.eval("%s.current" % UI) == "members", "   UI:Open / UI:Toggle('teams') refused")
check(mel.eval("(function() for _, t in ipairs(%s.TABS) do if t.key == 'teams' then return %s:TabAllowed(t.key) end end end)()" % (UI, UI)) is False,
      "   minimap menu leaves it out (same check)")
mel.run("%s:EditDialog('t1')" % TM)
check(mel.eval("%s.lastForm" % UI) is None or "Settings" not in (mel.eval("%s.lastForm.titleText:GetText()" % UI) or ""), "   Team Settings won't open")

print("== internal functions")
for fn in ["SetOn('t1', true)", "Place('t1', 'Mel Smith', 1, 1)", "Remove('t1', 1, 1)", "SetLeader('t1', 'Mel Smith')"]:
    check(mel.eval("(%s:%s)" % (TM, fn)) is None, "   member can't %s" % fn.split("(")[0])
mel.run("%s:StartDrag('Mel Smith')" % TM)
check(mel.eval("%s.drag" % TM) is None, "   member can't start a drag")
net.pump(5)
check(g.eval("%s:Team('t1').on" % TM) is False and g.eval("%s:Team('t1').leader" % TM) == "Marco", "   nothing changed for anyone")

print("== 5: forged addon messages")
mel.run("AGGRESSION_API.Comm:Send('PUT', { s = 'teams', r = { id = 't1', on = true, leader = 'Mel Smith', rv = GetServerTime() + 5, g1 = {}, g2 = {} } }, 'GUILD')")
net.pump(8)
check(all(c.eval("%s:Team('t1').on" % TM) is False for c in (g, o, marco)), "5. member's direct team update rejected by everyone")
mel.run("AGGRESSION_API.Comm:Send('PUTS', { s = 'teams', rs = { { id = 't1', on = true, leader = 'Mel Smith', rv = GetServerTime() + 6, au = 'Gus Smith', g1 = {}, g2 = {} } } }, 'WHISPER', 'Olive Smith')")
net.pump(8)
check(o.eval("%s:Team('t1').on" % TM) is False and o.eval("%s:Team('t1').leader" % TM) == "Marco",
      "   record pretending the Guild Master wrote it is rejected")
mel.run("AGGRESSION_API.Comm:Send('PUTS', { s = 'config', rs = { { id = 'perm', officerRank = 4, rv = GetServerTime() + 7, au = 'Gus Smith' } } }, 'WHISPER', 'Olive Smith')")
mel.run("AGGRESSION_API.Comm:Send('PUT', { s = 'config', r = { id = 'perm', officerRank = 4, rv = GetServerTime() + 8 } }, 'GUILD')")
net.pump(8)
check(o.eval("AGGRESSION_API.Perm:Config().officerRank") == 1 and o.eval("AGGRESSION_API.Perm:IsOfficer('Mel Smith')") is False,
      "   forged permission settings ('everyone is an officer') rejected")
mel.run("AGGRESSION_API.Comm:Send('TEAMINV', { id = 't1', who = 'Shifty Smith', res = 'invited', msg = 'x' }, 'GUILD')")
net.pump(4)
check(g.eval("%s.recent['Shifty Smith']" % TM) is None, "   fake invite notices from non-leaders ignored")
# an officer's real change still goes through, also relayed by another officer
g.run("%s:SetOn('t1', true)" % TM); net.pump(8)
check(all(c.eval("%s:Team('t1').on" % TM) is True for c in (o, mel, marco)), "   Guild Master's change reaches everyone")
check(o.eval("AGGRESSION_API.Sync:CanWrite('teams', { id = 't1' }, nil, 'Olive Smith')") is True, "   officers can write")

print("== invites still work for a leader who isn't an officer")
for c in (g, o, mel, marco): c.run("__invites = {}"); c.fire("CHAT_MSG_GUILD", "Team Marco", "Shifty-Smith")
net.pump(4)
check(marco.eval("#__invites") == 1 and sum(c.eval("#__invites") for c in (g, o, mel)) == 0, "Marco (member rank) still sends his team's invite")
check(not tab_shown(marco), "   but he can't see or change the team")

print("== 6-8: rank changes")
set_rank("Olive", 3)
check(not tab_shown(o) and o.eval("%s.current" % UI) == "members", "6. Officer demoted: tab hidden and page closed")
check(o.eval("(%s:SetOn('t2', true))" % TM) is None, "   can't change teams any more")
o.run("AGGRESSION_API.Comm:Send('PUT', { s = 'teams', r = { id = 't2', on = true, rv = GetServerTime() + 20, g1 = {}, g2 = {} } }, 'GUILD')")
net.pump(6)
check(g.eval("%s:Team('t2').on" % TM) is False, "   others reject her changes now")
set_rank("Mel", 1)
check(tab_shown(mel) and open_teams(mel), "7. Member promoted to officer: tab appears and page opens")
check(mel.eval("#%s.page.slots" % TM) == 10, "   page is built on promotion")
check(mel.eval("(%s:SetOn('t2', true))" % TM) is not None, "   can change teams")
net.pump(6)
check(g.eval("%s:Team('t2').on" % TM) is True, "   and others accept it")
mel.run("__player.guild = false __roster = {}"); mel.fire("PLAYER_GUILD_UPDATE"); mel.fire("GUILD_ROSTER_UPDATE"); mel.advance(4)
check(not tab_shown(mel) and mel.eval("%s.current" % UI) == "members", "8. Left the guild: access gone")
check(mel.eval("AGGRESSION_API.Perm:IsOfficer()") is False, "   not an officer outside the guild")

print("== 9: someone outside the guild")
x = Client("Xeno", "MAGE", 0, R + [("Xeno", "MAGE", 0, True)], pre=PRE)  # claims rank 0 in their own roster
net2 = Network([g, x])
x.run("AGGRESSION_API.Comm:Send('PUT', { s = 'teams', r = { id = 't3', on = true, rv = GetServerTime() + 30, g1 = {}, g2 = {} } }, 'GUILD')")
net2.pump(6); g.advance(200); g.fire("GUILD_ROSTER_UPDATE"); g.advance(2)
check(g.eval("%s:Team('t3').on" % TM) is False, "9. non-guild player's team update rejected")
check(g.eval("AGGRESSION_API.Perm:IsOfficer('Xeno Smith')") is False, "   non-guild players are never officers")

print("== officer ranks from the guild's own rank settings")
g.run("""C_GuildInfo.GuildControlGetRankFlags = function(i) local t = {} for k = 1, 20 do t[k] = false end
  if i == 1 or i == 3 then t[3] = true end return t end
  AGGRESSION_API.Perm.officerRanks = nil""")
check(g.eval("AGGRESSION_API.Perm:IsOfficer('Gus Smith')") is True and g.eval("AGGRESSION_API.Perm:IsOfficer('Mel Smith')") is False
      and g.eval("AGGRESSION_API.Perm:IsOfficer('Marco Smith')") is False, "only ranks set up with officer chat count (rank 1 doesn't here)")
g.run("for _, p in ipairs(__roster) do if p.name == 'Marco' then p.rank = 2 end end"); g.fire("GUILD_ROSTER_UPDATE"); g.advance(2)
check(g.eval("AGGRESSION_API.Perm:IsOfficer('Marco Smith')") is True, "moving someone into that rank makes them an officer")
g.run("C_GuildInfo.GuildControlGetRankFlags = function() local t = {} for k = 1, 20 do t[k] = false end return t end AGGRESSION_API.Perm.officerRanks = nil")
check(g.eval("AGGRESSION_API.Perm:IsOfficer('Marco Smith')") is False and g.eval("AGGRESSION_API.Perm:IsOfficer('Gus Smith')") is True,
      "unreadable rank settings fall back to the top two ranks; the Guild Master always counts")

for c in (g, o, mel, marco, x):
    check(not errs(c), "%s: no errors %s" % (c.name, errs(c)[:2]))
print("\n%d failure(s)" % len(FAILS)); sys.exit(1 if FAILS else 0)
