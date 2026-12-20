"""2.6.5 hardening: player names in the summon button, records passed on by other players
(sync data), field checks on everything that arrives from the network, and message size."""
import sys
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

A = "AGGRESSION_API"
S = A + ".Sync"
# Gus = Guild Master, Olive = officer, Mel and Marco = members, Nia = member who logs in later
R = [("Gus", "WARLOCK", 0, True), ("Olive", "PRIEST", 1, True), ("Mel", "MAGE", 3, True),
     ("Marco", "WARRIOR", 4, True), ("Nia", "ROGUE", 4, True)]
g = Client("Gus", "WARLOCK", 0, R)
o = Client("Olive", "PRIEST", 1, R)
mel = Client("Mel", "MAGE", 3, R)
marco = Client("Marco", "WARRIOR", 4, R)
net = Network([g, o, mel, marco])
net.pump(30)
check(not any(errs(c) for c in (g, o, mel, marco)), "boot without errors")

def now(c): return c.eval("GetServerTime()")
def send(c, code): c.run(A + ".Comm:Send(" + code + ")")

print("== character names")
for name, ok in [("Mel Smith", True), ("Mel", True), ("Anne-Marie Smith", True), ("O'Neil Smith", True),
                 ("Mel\nSmith", False), ("Mel/Smith", False), ("Mel;Smith", False), ("Mel2 Smith", False),
                 ("", False), (" Mel", False), ("x" * 80, False)]:
    g.g["__n"] = name
    check(g.eval(A + ".ValidName(__n)") is ok, "%r is %s" % (name, "a name" if ok else "refused"))
check(g.eval(A + ".ValidName(42)") is False and g.eval(A + ".ValidName({})") is False, "non-strings refused")

print("== Summon button")
SM = A + ".modules.summons"
g.run(A + """.Guild.group = { ["Gus Smith"] = { name = "Gus Smith", unit = "player" },
  ["Mel Smith"] = { name = "Mel Smith", unit = "raid4" }, ["Odd Smith"] = { name = "Odd Smith", unit = "focus" } }""")
check(g.eval(SM + ".TargetMacro('Mel Smith')") == "/target raid4", "group member: their raid unit")
check(g.eval(SM + ".TargetMacro('Marco Smith')") == "/target Marco Smith", "not grouped: their name")
check(g.eval(SM + ".TargetMacro('Odd Smith')") == "/target Odd Smith", "only raid/party unit tokens are used")
g.g["__n"] = "Mel\nSmith"
check(g.eval(SM + ".TargetMacro(__n)") is None, "anything that isn't a name: no macro at all")
g.run(A + ".Guild.group = {}")

print("== summon requests from other players")
t = now(mel)
send(mel, "'PUT', { s = 'summon', r = { id = 'x1', ow = 'Mel\\nSmith', status = 'open', t = %d, expires = %d, rv = %d } }, 'GUILD'" % (t, t + 600, t))
net.pump(6)
check(g.eval(S + ":Get('summon', 'x1')") is None, "request with a malformed owner name refused")
send(mel, "'PUT', { s = 'summon', r = { id = 'x2', ow = 'Stranger Jones', chat = true, status = 'open', t = %d, expires = %d, rv = %d } }, 'GUILD'" % (t, t + 600, t))
net.pump(6)
check(g.eval(S + ":Get('summon', 'x2')") is None, "chat request for someone outside the guild and group refused")
send(mel, "'PUT', { s = 'summon', r = { id = 'x3', ow = 'Mel Smith', status = 'open', t = %d, expires = 'soon', rv = %d } }, 'GUILD'" % (t, t))
net.pump(6)
check(g.eval(S + ":Get('summon', 'x3')") is None, "request with a wrong-type field refused")
g.run(A + ".UI:Open() " + A + ".UI:ShowPage('summons')")
check(g.eval(SM + ":OpenCount()") == 0 and not errs(g), "Summons tab still works")
send(mel, "'PUT', { s = 'summon', r = { id = 'x4', ow = 'Mel Smith', status = 'open', dest = 'Molten Core', t = %d, expires = %d, rv = %d } }, 'GUILD'" % (t, t + 600, t))
net.pump(6)
check(g.eval(S + ":Get('summon', 'x4') ~= nil"), "a normal request still arrives")

print("== sync data nobody asked for")
g.run(S + ".asked = {}")
rv0 = g.eval("(%s:Get('prog', 'Marco Smith') or {}).rv" % S)
send(mel, "'PUTS', { s = 'prog', rs = { { id = 'Marco Smith', au = 'Marco Smith', rv = %d, att = {} } } }, 'WHISPER', 'Gus Smith'" % (now(mel) + 5))
net.pump(6)
check(g.eval("(%s:Get('prog', 'Marco Smith') or {}).rv" % S) == rv0, "unasked sync data is ignored")

print("== passed-on records")
# Gus asked Mel for data (as on login); Mel then passes on records that claim others wrote them.
def ask(c, who): c.run(S + ".asked['%s'] = GetServerTime()" % who)
ask(g, "Mel Smith"); ask(o, "Mel Smith"); ask(marco, "Mel Smith"); ask(marco, "Olive Smith")
before = marco.eval("#" + A + ".Consumes:List('MAGE:CASTER')")
send(mel, "'PUTS', { s = 'consumes', rs = { { id = 'MAGE:CASTER', au = 'Gus Smith', by = 'Gus Smith', rv = %d, items = { { k = 'x', n = 'Made Up Potion', q = 9 } } } } }, 'WHISPER', 'Marco Smith'" % (now(mel) + 5))
net.pump(6)
check(marco.eval(S + ":Get('consumes', 'MAGE:CASTER') == nil"), "officer list passed on by a member, said to be the Guild Master's: refused")
check(marco.eval("#" + A + ".Consumes:List('MAGE:CASTER')") == before, "consumables list unchanged")
send(o, "'PUTS', { s = 'consumes', rs = { { id = 'MAGE:CASTER', au = 'Gus Smith', by = 'Gus Smith', rv = %d, items = { { k = 'x', n = 'Officer Potion', q = 1 } } } } }, 'WHISPER', 'Marco Smith'" % (now(o) + 6))
net.pump(6)
check(marco.eval(S + ":Get('consumes', 'MAGE:CASTER') ~= nil"), "the same list passed on by an officer is taken")
send(mel, "'PUTS', { s = 'alts', rs = { { id = 'Marco Smith', au = 'Gus Smith', main = 'Mel Smith', rv = %d } } }, 'WHISPER', 'Gus Smith'" % (now(mel) + 5))
net.pump(6)
check(g.eval(S + ":Get('alts', 'Marco Smith') == nil"), "officer-only alt link passed on by a member: refused")
send(mel, "'PUTS', { s = 'prof', rs = { { id = 'Marco Smith:ALCHEMY', ow = 'Marco Smith', au = 'Olive Smith', manual = true, prof = 'ALCHEMY', skill = 1, rv = %d } } }, 'WHISPER', 'Gus Smith'" % (now(mel) + 5))
net.pump(6)
check(g.eval("(%s:Get('prof', 'Marco Smith:ALCHEMY') or {}).manual ~= true" % S), "officer's manual profession entry passed on by a member: refused")
# Records a member writes about themselves can still be passed on by anyone.
marco.run(A + ".modules.attunements:Scan()")
net.pump(6)
rec = marco.eval(S + ":Get('prog', 'Marco Smith')")
check(rec is not None, "member's own record exists")
nia = Client("Nia", "ROGUE", 4, R)
net.clients.append(nia)
ask(nia, "Mel Smith")
mel.run("local r = %s:Get('prog', 'Marco Smith') %s.Comm:Send('PUTS', { s = 'prog', rs = { r } }, 'WHISPER', 'Nia Smith')" % (S, A))
net.pump(6)
check(nia.eval(S + ":Get('prog', 'Marco Smith') ~= nil"), "a member's own record passed on by another member is taken")

print("== records that say I wrote them")
mine_rv = marco.eval(S + ":Get('prog', 'Marco Smith').rv")
ask(marco, "Mel Smith"); ask(g, "Mel Smith")
send(mel, "'PUTS', { s = 'prog', rs = { { id = 'Marco Smith', au = 'Marco Smith', rv = %d, att = {} } } }, 'WHISPER', 'Marco Smith'" % (now(mel) + 30))
net.pump(10)
check(marco.eval(S + ":Get('prog', 'Marco Smith').rv") != mine_rv + 30 and marco.eval(S + ":Get('prog', 'Marco Smith').att ~= nil"),
      "my client refuses a record in my name I didn't write")
send(mel, "'PUTS', { s = 'prog', rs = { { id = 'Marco Smith', au = 'Marco Smith', rv = %d, att = {} } } }, 'WHISPER', 'Gus Smith'" % (now(mel) + 40))
net.pump(4)
ask(marco, "Mel Smith")
send(mel, "'PUTS', { s = 'prog', rs = { { id = 'Marco Smith', au = 'Marco Smith', rv = %d, att = {} } } }, 'WHISPER', 'Marco Smith'" % (now(mel) + 50))
net.pump(20)
check(g.eval(S + ":Get('prog', 'Marco Smith').rv") > now(g) + 40 and g.eval(S + ":Get('prog', 'Marco Smith').au") == "Marco Smith"
      and g.eval("next(%s:Get('prog', 'Marco Smith').att) ~= nil" % S),
      "and sends my real record again, which puts it right for others")

print("== wrong-type fields")
t = now(mel)
send(mel, "'PUT', { s = 'prof', r = { id = 'Mel Smith:ALCHEMY', ow = 'Mel Smith', prof = 'ALCHEMY', recipes = 'x', rv = %d } }, 'GUILD'" % t)
send(mel, "'PUT', { s = 'craft', r = { id = 'c9', ow = 'Mel Smith', item = 'Thing', qty = 'x', status = 'open', rv = %d } }, 'GUILD'" % t)
send(mel, "'PUT', { s = 'prog', r = { id = 'Mel Smith', att = {}, ap = 7, rv = %d } }, 'GUILD'" % t)
send(mel, "'PUT', { s = 'prof', r = { id = 'Gus Smith:ALCHEMY', ow = 'Mel Smith', prof = 'ALCHEMY', recipes = {}, rv = %d } }, 'GUILD'" % t)
net.pump(8)
check(g.eval("type((%s:Get('prof', 'Mel Smith:ALCHEMY') or {}).recipes) ~= 'string'" % S), "profession with a broken recipe list refused")
check(g.eval(S + ":Get('craft', 'c9') == nil"), "crafting request with a broken quantity refused")
check(g.eval(S + ":Get('prog', 'Mel Smith') == nil or type(" + S + ":Get('prog', 'Mel Smith').ap) ~= 'number'"), "attunement record with a broken field refused")
check(g.eval("(%s:Get('prof', 'Gus Smith:ALCHEMY') or {}).ow ~= 'Mel Smith'" % S), "profession record filed under someone else's name refused")
g.run(A + ".modules.professions.indexDirty = true " + A + ".modules.professions:Index()")
check(not errs(g), "Professions index still builds")
send(mel, "'PUT', { s = 'craft', r = { id = 'c10', ow = 'Mel Smith', item = 'Thing', note = string.rep('n', 20000), status = 'open', rv = %d } }, 'GUILD'" % t)
net.pump(30)
check(g.eval(S + ":Get('craft', 'c10') == nil"), "oversized record refused")

print("== bad records saved by an older version are cleaned up")
g.run(S + ":Records('prof')['Bad Smith:ALCHEMY'] = { id = 'Bad Smith:ALCHEMY', ow = 'Bad Smith', prof = 'ALCHEMY', recipes = 'x', rv = 1 }")
g.run(S + ":Records('summon')['bad'] = { id = 'bad', ow = 'Bad Smith', status = 'open', expires = 'y', rv = 1 }")
g.run(S + ":PruneAll()")
check(g.eval(S + ":Records('prof')['Bad Smith:ALCHEMY'] == nil and " + S + ":Records('summon')['bad'] == nil"), "removed on the next clean-up")
check(g.eval(S + ":Get('summon', 'x4') ~= nil"), "good records kept")

print("== login sync still works")
g.run(S + ":Put('consumes', { id = 'PRIEST:HEALER', items = { { k = 'mana', n = 'Mana Potion', q = 5 } }, by = 'Gus Smith' })")
g.run(S + ":Put('alts', { id = 'Mel Smith', main = 'Marco Smith' })")
net.pump(10)
late = Client("Nia", "ROGUE", 4, R)
net.clients = [c for c in net.clients if c is not nia] + [late]
net.pump(80)
check(late.eval(S + ":Get('consumes', 'PRIEST:HEALER') ~= nil"), "newcomer gets the officers' consumables list")
check(late.eval(S + ":Get('alts', 'Mel Smith') ~= nil"), "newcomer gets an alt link an officer set")
check(late.eval(S + ":Get('summon', 'x4') ~= nil"), "newcomer gets members' records")
check(late.eval(S + ":Get('prog', 'Marco Smith') ~= nil"), "newcomer gets attunements")

print("== message size")
C = A + ".Comm"
d0 = g.eval(C + ".stats.dropped")
g.fire("CHAT_MSG_ADDON", "AGGRS", "F" + "x" * 200, "WHISPER", "Mel-Smith-TestRealm")
for i in range(405):
    g.fire("CHAT_MSG_ADDON", "AGGRS", "M" + "x" * 200, "WHISPER", "Mel-Smith-TestRealm")
check(g.eval(C + ".stats.dropped") > d0, "a message with too many parts is thrown away")

for c in (g, o, mel, marco, late):
    check(not errs(c), "%s: no errors %s" % (c.name, errs(c)[:2]))
print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
