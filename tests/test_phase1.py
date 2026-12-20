"""Phase 1 follow-up to 2.6.5: only guild and group members are heard, text from other players
is cleaned before it is stored or shown, sync greetings say nothing about officer data to
members, and sends the game refuses during a lockdown are kept and sent later."""
import sys
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

A = "AGGRESSION_API"
S = A + ".Sync"
C = A + ".Comm"

def errs(c):
    e = c.lua.eval(A + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Gus", "WARLOCK", 0, True), ("Olive", "PRIEST", 1, True), ("Mel", "MAGE", 3, True)]
g = Client("Gus", "WARLOCK", 0, R)
o = Client("Olive", "PRIEST", 1, R)
mel = Client("Mel", "MAGE", 3, R)
net = Network([g, o, mel])
net.pump(30)
check(not any(errs(c) for c in (g, o, mel)), "boot without errors")

def now(c): return c.eval("GetServerTime()")

def raw(c, sender, msg_type, data_code, dist="GUILD"):
    """Deliver a message to c as if `sender` (a WoW sender string) had sent it."""
    c.run("__raw = 'S' .. %s.Serializer:Serialize({ t = '%s', p = 1, d = %s })" % (A, msg_type, data_code))
    c.fire("CHAT_MSG_ADDON", "AGGR", c.g["__raw"], dist, sender)

def safe(c, s, n=None):
    c.g["__s"] = s
    return c.eval(A + ".SafeText(__s%s)" % ("" if n is None else ", %d" % n))

print("== text cleaner")
cases = [
    ("Molten Core", "Molten Core"),
    ("|cffff0000Red|r text", "Red text"),
    ("|cnRED_FONT_COLOR:Red|r", "Red"),
    ("see |cffffffff|Hitem:13446::::|h[Major Healing Potion]|h|r now", "see [Major Healing Potion] now"),
    ("icon |TInterface\\Icons\\Spell_Shadow_Twilight:0|t here", "icon here"),
    ("atlas |A:raidicon:16:16|a here", "atlas here"),
    ("two\nlines\r\tand tab", "two lines and tab"),
    ("pipes || and | alone", "pipes and alone"),
    ("  spaced   out  ", "spaced out"),
    ("|Hunfinished link", ""),
]
for s, want in cases:
    got = safe(g, s)
    check(got == want, "%r -> %r (got %r)" % (s, want, got))
check(safe(g, "x" * 300, 120) == "x" * 120, "cut to the limit")
cut = safe(g, "ab\u00e9\u00e9", 5)  # a b e-acute(2 bytes) e-acute(2 bytes): 6 bytes
check(cut == "ab\u00e9", "a character cut in half is dropped (got %r)" % cut)
for s, _ in cases:
    once = safe(g, s)
    check(safe(g, once) == once, "cleaning is stable for %r" % s)
check(safe(g, None) == "" and safe(g, 42) == "42", "non-strings")

print("== text in shared records")
t = now(mel)
mel.run(A + ".Comm:Send('PUT', { s = 'summon', r = { id = 'p1', ow = 'Mel Smith', status = 'open', "
        "dest = '|cffff0000Molten|r Core|n|TInterface\\\\Icons\\\\X:0|t', t = %d, expires = %d, rv = %d } }, 'GUILD')"
        % (t, t + 600, t))
net.pump(6)
check(g.eval("(%s:Get('summon', 'p1') or {}).dest" % S) == "Molten Core", "summon destination from another player is cleaned")
chat = [l for l in g.chat() if "Summon request" in l]
check(chat and "|T" not in chat[-1] and "ff0000" not in chat[-1], "the summon pop-up line has no escape codes from the record")
mel.run(S + ":Put('craft', { id = 'c1', ow = 'Mel Smith', item = 'Flask', status = 'open', qty = 1, note = 'please\\n|cff00ff00fast|r', t = GetServerTime() })")
check(mel.eval("%s:Get('craft', 'c1').note" % S) == "please fast", "my own text is cleaned before it is sent")
net.pump(6)
check(g.eval("(%s:Get('craft', 'c1') or {}).note" % S) == "please fast", "and arrives the same for everyone")
# A record saved by an older version keeps its codes until the next cleanup.
g.run("%s:Records('craft').old1 = { id = 'old1', ow = 'Mel Smith', item = 'Flask', status = 'open', qty = 1, "
      "note = '|cffff0000old|r', rv = GetServerTime(), au = 'Mel Smith' }" % S)
g.run(S + ":PruneAll()")
check(g.eval("%s:Records('craft').old1.note" % S) == "old", "saved records are cleaned on the next cleanup")
check(g.eval("%s:Records('prof')" % S) is not None, "profession records keep their recipe encoding")

print("== messages from outside the guild")
peers_before = g.eval("%s.peers['Evil Doer'] == nil" % C)
raw(g, "Evil-Doer-TestRealm", "HELLO", "{ v = '99.0.0', c = 'MAGE', rq = true }")
check(peers_before and g.eval("%s.peers['Evil Doer'] == nil" % C), "a stranger's HELLO doesn't make them a peer")
check(g.eval(A + ".db.global.peersSeen['Evil Doer'] == nil"), "and isn't saved")
check(not any("99.0.0" in l for l in g.chat()), "no newer-version line for a stranger")
g.drain_outbox()
g.advance(4)
check(not any(m["dist"] == "WHISPER" and (m["target"] or "").startswith("Evil") for m in g.drain_outbox()),
      "nothing is whispered back to a stranger")
check(g.eval("#%s._held" % C) >= 1, "the message waits for a roster update")
g.advance(91)
g.run(C + ":ExpireHeld()")
check(g.eval("#%s._held" % C) == 0, "and is thrown away after 90 s")

# A new member whose roster entry hasn't arrived yet is heard once it does.
raw(g, "Nia-Smith-TestRealm", "HELLO", "{ v = '2.7.1', c = 'ROGUE' }")
check(g.eval("%s.peers['Nia Smith'] == nil" % C), "not heard before the roster knows them")
g.run("__roster[#__roster + 1] = { name = 'Nia', class = 'ROGUE', rank = 4, online = true }")
g.fire("GUILD_ROSTER_UPDATE")
g.advance(2)
check(g.eval("%s.peers['Nia Smith'] ~= nil" % C), "heard once the roster lists them")

# Someone in my group who isn't in the guild may still use group sync.
raw(g, "Pug-Person-TestRealm", "GHELLO", "{ v = '2.7.1' }", "PARTY")
check(g.eval(A + ".Guild.groupPeers['Pug Person'] == nil"), "a stranger's group hello is ignored")
g.run(A + ".Guild.group['Pug Person'] = { name = 'Pug Person', unit = 'party1' }")
raw(g, "Pug-Person-TestRealm", "GHELLO", "{ v = '2.7.1' }", "PARTY")
check(g.eval(A + ".Guild.groupPeers['Pug Person'] == true"), "a group member's group hello is heard")
g.run(A + ".Guild.group['Pug Person'] = nil " + A + ".Guild.groupPeers['Pug Person'] = nil")

# Flood from strangers: the waiting list stays small, and one sender can't take all of it.
for i in range(150):
    raw(g, "Spam-Bot%s-TestRealm" % chr(97 + i % 26), "HELLO", "{ v = '1.0.0' }")
check(g.eval("#%s._held" % C) <= 100, "at most 100 messages wait")
g.run("for i = #%s._held, 1, -1 do table.remove(%s._held, i) end" % (C, C))
g.run(C + ":ExpireHeld()")
for i in range(50):
    raw(g, "Loud-Stranger-TestRealm", "HELLO", "{ v = '1.0.%d' }" % i)
n_loud = g.eval("(function() local n = 0 for _, m in ipairs(%s._held) do if m.sender == 'Loud Stranger' then n = n + 1 end end return n end)()" % C)
check(n_loud <= 10, "one sender keeps at most 10 messages waiting (%d)" % n_loud)
raw(g, "Kai-Smith-TestRealm", "HELLO", "{ v = '2.7.1', c = 'DRUID' }")
g.run("__roster[#__roster + 1] = { name = 'Kai', class = 'DRUID', rank = 4, online = true }")
g.fire("GUILD_ROSTER_UPDATE")
g.advance(2)
check(g.eval("%s.peers['Kai Smith'] ~= nil" % C), "a new member is still heard after a noisy stranger")

print("== what peers say about themselves")
raw(g, "Mel-Smith-TestRealm", "HELLO", "{ v = '|cffff0000evil|r', c = 'not a class\\n' }")
check(g.eval("%s.peers['Mel Smith'].ver" % C) != "|cffff0000evil|r", "a version that isn't a version is ignored")
check(g.eval("%s.peers['Mel Smith'].class" % C) == "MAGE", "a class that isn't a class token is ignored")
g.run(A + ".db.global.peersSeen['Bad Entry'] = '|cff00ff00x' " + A + ".db.global.peersSeen['x\\ny'] = '2.6.0'")
g.run(C + ".ready = nil " + C + ":Init()")
check(g.eval(A + ".db.global.peersSeen['Bad Entry'] == nil"), "bad saved versions are cleaned at login")

print("== team messages")
g.run("for i = #__chatlog, 1, -1 do __chatlog[i] = nil end")
raw(g, "Mel-Smith-TestRealm", "TEAMINV", "{ id = 't1', who = 'Gus Smith', res = 'nolead', msg = '|cffff0000Officer|r says |Hurl:x|hclick|h' }")
lines = [l for l in g.chat() if "Officer says" in l]
check(lines and "|cffff0000Officer" not in lines[-1] and "|H" not in lines[-1] and "click" in lines[-1],
      "team message text is shown without escape codes (%r)" % (lines[-1:] or None))

print("== officer data in sync greetings")
def capture(c):
    c.run("__sent = {} local orig = %s.Send __origSend = orig "
          "%s.Send = function(self, t, d, dist, target, bulk) __sent[#__sent + 1] = { t = t, d = d, dist = dist, target = target } "
          "return orig(self, t, d, dist, target, bulk) end" % (C, C))
def sent(c, t):
    n = c.eval("#__sent")
    return [c.eval("__sent[%d]" % i) for i in range(1, n + 1) if c.eval("__sent[%d].t" % i) == t]
for c in (g, o, mel):
    capture(c)
    # No store is officer-only today; this one stands in for the officer stores planned later.
    c.run(S + ":DefineStore('offtest', { scope = 'officer', authority = " + S + ".Auth.Officer })")
officer_stores = [k for k in g.eval("(function() local o = {} for n, d in pairs(%s.stores) do if d.scope == 'officer' then o[#o + 1] = n end end return o end)()" % S).values()]
o.run(S + ":Hello(true)")
net.pump(12)
hello = sent(o, "HELLO")
check(hello and all(hello[-1].d.dg[s] is None for s in officer_stores) and hello[-1].d.dg["prof"] is not None,
      "HELLO on the guild channel lists only guild stores (officer stores: %s)" % officer_stores)
hi_mel = sent(mel, "HI")
check(hi_mel and all(hi_mel[-1].d.dg[s] is None for s in officer_stores), "a member's HI lists only guild stores")
hi_g = sent(g, "HI")
check(hi_g and hi_g[-1].d.dg["prof"] is not None, "an officer's HI to an officer is sent")
check(officer_stores == ["offtest"], "test officer store defined")
if officer_stores:
    check(all(hi_g[-1].d.dg[s] is not None for s in officer_stores), "and includes officer stores")
mel.run("__sent = {}")
mel.run(S + ":Hello(true)")
net.pump(12)
hi_to_mel = [m for m in sent(g, "HI") if (m.target or "").startswith("Mel")]
check(hi_to_mel and all(hi_to_mel[-1].d.dg[s] is None for s in officer_stores), "an officer's HI to a member leaves officer stores out")
check(not any(errs(c) for c in (g, o, mel)), "sync still runs without errors")

print("== sends refused during a lockdown")
g.drain_outbox()
g.run("__realSend = C_ChatInfo.SendAddonMessage __refuse = 11 "
      "C_ChatInfo.SendAddonMessage = function(...) if __refuse then return __refuse end return __realSend(...) end")
g.run(C + ":Send('PUT', { s = 'x' }, 'GUILD')")
g.advance(2)
q = g.eval("(function() local n = 0 for _, q in pairs(%s._queues) do n = n + #q end return n end)()" % C)
check(q >= 1, "a part refused with 'lockdown' stays queued")
check(len(g.drain_outbox()) == 0, "and isn't sent while refused")
g.run("__realSend2 = C_ChatInfo.SendAddonMessage "
      "C_ChatInfo.SendAddonMessage = function(p, t, d, ...) if d == 'GUILD' and __refuse then return __refuse end return __realSend(p, t, d, ...) end")
g.run(C + ":Send('HI', { v = '3' }, 'WHISPER', 'Olive Smith')")
g.advance(2)
check(any(m["dist"] == "WHISPER" for m in g.drain_outbox()), "other channels keep going while the guild channel is locked")
g.run("__refuse = nil")
g.advance(8)
check(any(m["dist"] == "GUILD" for m in g.drain_outbox()), "the guild part goes out once sends work again")
g.run("__refuse = 11")
g.run(C + ":Send('PUT', { s = 'y' }, 'GUILD')")
g.advance(605)
g.run(C + ":Pump()")
q = g.eval("(function() local n = 0 for _, q in pairs(%s._queues) do for _, m in ipairs(q) do if m.dist == 'GUILD' then n = n + 1 end end end return n end)()" % C)
check(q == 0, "a part still refused after 10 minutes is dropped")
g.run("__refuse = nil")
g.run("__refuse = 12")
g.run(C + ":Send('HI', { v = '1' }, 'WHISPER', 'Mel Smith') " + C + ":Send('HI', { v = '2' }, 'WHISPER', 'Mel Smith')")
g.advance(2)
q = g.eval("(function() local n = 0 for _, q in pairs(%s._queues) do for _, m in ipairs(q) do if m.target and m.target:find('Mel') then n = n + 1 end end end return n end)()" % C)
check(q == 0, "'target offline' drops everything still queued for that player")
g.run("__refuse = nil C_ChatInfo.SendAddonMessage = __realSend")
check(not errs(g), "no errors")

print()
print("%d failure(s)" % len(FAILS))
for f in FAILS: print("  -", f)
sys.exit(1 if FAILS else 0)
