"""Audit scenarios: saved-data upgrade from older versions, reloads, several teams at once,
toggles flipped mid-request, offline leaders and players, and message hygiene."""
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
C_PartyInfo.ConvertToRaid = function() __player.raid = true end
"""

print("== upgrading saved data from 2.4.x")
OLD = PRE + """
AggressionDB = { schema = 3,
  global = { settings = { scale = 1.1, debug = true, dashboard = { a = true }, dashboardOrder = {},
      notify = { summon = { toast = false, chat = true }, craft = { toast = true }, lfg = { toast = true } },
      modules = { market = true }, moduleSettings = { market = { x = 1 } }, frame = { w = 1040, h = 660, point = { "CENTER", "CENTER", 10, 20 } } },
    customInstances = { {} }, errors = {}, peersSeen = {} },
  guilds = { ["Test Guild@TestRealm"] = { meta = { daily = { ["2025-01-01"] = {} }, activity = { [1] = { 1, 1 } }, guildName = "Test Guild" },
      stores = { craftreq = { r1 = { id = "r1", rv = 1 } },
                 prof = { ["Alpha Smith:ALCHEMY"] = { id = "Alpha Smith:ALCHEMY", ow = "Alpha Smith", prof = "ALCHEMY", skill = 300, rv = 1, au = "Alpha Smith" } } } } },
  chars = { ["Alpha Smith"] = { lastTab = "market", playtime = { total = 5 }, deaths = { 1 }, checklist = {}, readiness = {}, consumes = { x = true } } },
}
"""
R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "PRIEST", 3, True), ("Marco", "WARRIOR", 3, True), ("Shifty", "ROGUE", 4, True),
     ("Tiki", "MAGE", 4, True), ("Patty", "PRIEST", 4, True), ("Rah", "WARLOCK", 3, True)]
a = Client("Alpha", "WARLOCK", 0, R, pre=OLD)
db = "AggressionDB"
check(a.eval(db + ".schema") == 5, "schema upgraded")
check(a.eval(db + ".guilds['Test Guild@TestRealm'].stores.craftreq") is None, "old craft requests removed")
check(a.eval(db + ".guilds['Test Guild@TestRealm'].stores.prof['Alpha Smith:ALCHEMY'].skill") == 300, "professions kept")
check(a.eval(db + ".global.settings.scale") == 1.1 and a.eval(db + ".global.settings.debug") is True, "user settings kept")
check(a.eval(db + ".global.settings.notify.summon.toast") is False, "notification choices kept")
check(a.eval(db + ".global.settings.notify.craft") is None and a.eval(db + ".global.settings.notify.lfg") is None, "notices for removed features dropped")
check(a.eval(db + ".global.settings.dashboard") is None and a.eval(db + ".global.customInstances") is None, "2.0 leftovers dropped")
check(a.eval("table.concat(%s.global.settings.frame.point, ',')" % db) == "CENTER,CENTER,10,20", "window position kept")
check(a.eval(db + ".guilds['Test Guild@TestRealm'].meta.daily") is None, "unused activity samples dropped")
c = db + ".chars['Alpha Smith']"
check(a.eval(c + ".playtime") is None and a.eval(c + ".lastTab") is None and a.eval(c + ".consumes.x") is True, "per-character leftovers dropped, ticks kept")
a.run('SlashCmdList.AGGRESSION("")')
check(a.eval("AGGRESSION_API.UI.current") == "members", "a remembered Crafting Market tab opens Members instead")
check(not errs(a), "upgrade without errors %s" % errs(a)[:2])

print("== teams saved by 2.5.0 (groups pre-filled from the sheet)")
a.run("""local r = AGGRESSION_API.Sync:Records('teams')
r.t2 = { id = 't2', name = 'Team Rah', leader = 'Rah', on = true, rv = 5, au = 'Alpha Smith',
  g1 = { 'Xenophon', 'Patty Smith', 'Hide Out', 'Rah', 'Cart Ridge' }, g2 = { 'Patty', 'Hulknasty', 'Polan', 'Bustin', 'Holy Malice' } }""")
check(a.eval("table.concat(AGGRESSION_API.RaidTeams:Team('t2').g1, ',')") == ",Patty Smith,,," and
      a.eval("table.concat(AGGRESSION_API.RaidTeams:Team('t2').g2, ',')") == ",,,,", "old sheet names dropped, the dragged-in player kept")
check(a.eval("AGGRESSION_API.RaidTeams:Team('t2').on") is True, "its toggle is kept")
a.run("AGGRESSION_API.Sync:Records('teams').t2 = nil")

print("== several teams, simultaneous requests")
m = Client("Marco", "WARRIOR", 3, R, pre=PRE)
r = Client("Rah", "WARLOCK", 3, R, pre=PRE)
net = Network([a, m, r])
net.pump(30)
TM = "AGGRESSION_API.RaidTeams"
def inv(c): return [c.eval("__invites[%d]" % i) for i in range(1, c.eval("#__invites") + 1)]
def clear():
    for x in (a, m, r): x.run("__invites = {}")
def say(text, sender):
    for x in (a, m, r): x.fire("CHAT_MSG_GUILD", text, sender)
a.run("%s:SetOn('t1', true) %s:SetOn('t2', true)" % (TM, TM)); net.pump(10)
check(m.eval("%s:Team('t1').on" % TM) is True and r.eval("%s:Team('t2').on" % TM) is True, "an officer turned Team Marco and Team Rah on; leaders see it")
clear()
say("Team Marco", "Shifty-Smith"); say("Team Rah", "Patty-Smith"); say("Team Marco", "Tiki-Smith")
net.pump(5)
check(inv(m) == ["Shifty-Smith", "Tiki-Smith"] and inv(r) == ["Patty-Smith"] and inv(a) == [],
      "each request goes to the right team's leader only (%s / %s / %s)" % (inv(m), inv(r), inv(a)))
clear()
say("Team Somburz", "Shifty-Smith"); say("Team Exigaet", "Shifty-Smith")
net.pump(5)
check(inv(m) == [] and inv(r) == [] and inv(a) == [], "teams that are off (and whose leaders are offline) invite nobody")
for x in (a, m, r): x.advance(40)

print("== toggled off while an assistant is waiting")
a.run("local t = %s:Team('t1') t.assists = { 'Rah' } %s:Save(t)" % (TM, TM)); net.pump(10)
# Marco goes offline: Rah (assistant) is next
for x in (a, r):
    x.run("for _, p in ipairs(__roster) do if p.name == 'Marco' then p.online = false end end AGGRESSION_API.Comm.peers['Marco Smith'] = nil")
    x.fire("GUILD_ROSTER_UPDATE"); x.advance(3)
clear()
r.fire("CHAT_MSG_GUILD", "Team Marco", "Bravo-Smith")
check(inv(r) == ["Bravo-Smith"], "assistant invites while the leader is offline (%s)" % inv(r))
r.advance(40); clear()
a.run("%s:SetOn('t1', false)" % TM); net.pump(10)
r.fire("CHAT_MSG_GUILD", "Team Marco", "Bravo-Smith")
check(inv(r) == [] and any("invites are OFF" in l for l in r.chat()), "turned off: no invite, assistant told")

print("== reload keeps teams and toggles")
saved_dump = r.lua.execute(r"""local function d(v) local t = type(v) if t == "string" then return string.format("%q", v) elseif t == "number" or t == "boolean" then return tostring(v)
elseif t == "table" then local p = {} for k, x in pairs(v) do if type(x) ~= "function" then p[#p+1] = "[" .. d(k) .. "]=" .. d(x) end end return "{" .. table.concat(p, ",") .. "}" end return "nil" end return d(AggressionDB)""")
r2 = Client("Rah", "WARLOCK", 3, R, pre=PRE + "AggressionDB = " + saved_dump)
check(r2.eval("%s:Team('t2').on" % TM) is True and r2.eval("%s:Team('t1').on" % TM) is False, "toggles survive a reload")
check(r2.eval("table.concat(%s:Team('t1').assists, ',')" % TM) == "Rah", "assistants survive a reload")
check(not errs(r2), "reloaded client clean %s" % errs(r2)[:2])

print("== message hygiene")
a.drain_outbox()
a.fire("CHAT_MSG_GUILD", "hello there", "Shifty-Smith"); a.fire("CHAT_MSG_GUILD", "123", "Shifty-Smith"); a.advance(2)
sent = [x for x in a.drain_outbox() if "TEAMINV" in x["text"]]
check(sent == [], "ordinary guild chat sends no team messages")
a.run("AGGRESSION_API.modules.attunements:Scan()"); a.drain_outbox()
a.run("AGGRESSION_API.modules.attunements:Scan()"); a.advance(2)
check(not [x for x in a.drain_outbox() if x["prefix"].startswith("AGG")], "rescanning unchanged attunements sends nothing")
print("== whispers to players who went offline")
x = Client("Alpha", "WARLOCK", 0, R, pre=PRE + "__filters = {} function ChatFrame_AddMessageEventFilter(ev, f) __filters[ev] = f end")
C = "AGGRESSION_API.Comm"
x.drain_outbox()
x.run(C + ":Send('PUTS', { s = 'prof', rs = { string.rep('x', 900) } }, 'WHISPER', 'Bravo Smith', true)")
x.advance(0.3)
first = [m_ for m_ in x.drain_outbox() if m_["dist"] == "WHISPER"]
check(len(first) >= 1, "whisper starts going out (%d parts)" % len(first))
hide = x.eval("__filters.CHAT_MSG_SYSTEM(nil, 'CHAT_MSG_SYSTEM', \"No player named 'Bravo-Smith' is currently playing.\")")
check(hide is True, "the game's 'no player named' line is hidden for our addon whisper")
x.advance(10)
check(not [m_ for m_ in x.drain_outbox() if m_["dist"] == "WHISPER"], "the rest of that message is dropped, not sent again and again")
x.run(C + ":Send('HI', { v = 1 }, 'WHISPER', 'Bravo Smith')"); x.advance(2)
check(not [m_ for m_ in x.drain_outbox() if m_["dist"] == "WHISPER"], "no more whispers to them for a while")
check(x.eval("__filters.CHAT_MSG_SYSTEM(nil, 'CHAT_MSG_SYSTEM', \"No player named 'Zed-Smith' is currently playing.\")") is not True,
      "the line still shows for names we didn't whisper (your own whispers)")
x.run("__roster[2].online = false"); x.fire("GUILD_ROSTER_UPDATE"); x.advance(2); x.drain_outbox()
x.run(C + ":Send('HI', { v = 1 }, 'WHISPER', 'Bravo Smith')"); x.advance(2)
check(not [m_ for m_ in x.drain_outbox() if m_["dist"] == "WHISPER"], "players the guild list shows offline aren't whispered")
x.run(C + ":Send('HI', { v = 1 }, 'WHISPER', 'Marco Smith')"); x.advance(2)
check([m_ for m_ in x.drain_outbox() if m_["dist"] == "WHISPER"], "online players still are")
check(not errs(x), "no errors %s" % errs(x)[:2])

for x in (a, m, r, r2):
    check(not errs(x), "%s: no errors %s" % (x.name, errs(x)[:2]))

print("\n%d failure(s)" % len(FAILS)); sys.exit(1 if FAILS else 0)
