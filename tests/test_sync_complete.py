"""Sync completion (audit H3): a store only counts as synced once every record the peer
sent for it has arrived. A transfer that loses parts on the way is asked for again, a
large first-login sync is sent at the pace the queue can take instead of overflowing it,
and malformed end-of-sync messages are ignored."""
import sys
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

A = "AGGRESSION_API"
S = A + ".Sync"
C = A + ".Comm"
META = S + ".guildBucket.meta"

def errs(c):
    e = c.lua.eval(A + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Gus", "WARLOCK", 0, True), ("Mel", "MAGE", 3, True), ("Nat", "DRUID", 3, True)]

def define(c):
    # A plain guild store for the test, sent on the bulk prefixes like professions.
    c.run(S + ":DefineStore('tst', { scope = 'guild', bulk = true })")

def fill(c, n, size=200):
    c.run("""
    local recs = %s:Records('tst')
    local now = GetServerTime()
    for i = 1, %d do
        local id = 'r' .. i
        recs[id] = { id = id, rv = now - 1000 + (i %% 50), au = 'Gus-TestRealm', ow = 'Gus-TestRealm', x = string.rep('a', %d) .. i }
    end""" % (S, n, size))

def count(c):
    return c.eval(S + ":Count('tst')")

def last_sync(c):
    return c.eval("(%s.lastSync or {}).tst or 0" % META)

class Lossy(Network):
    """Drops whisper parts from `src` to `dst` for which `drop(i)` is true (i counts them)."""
    def __init__(self, clients, src, dst, drop):
        super().__init__(clients)
        self.src, self.dst, self.drop, self.i = src, dst, drop, 0
    def pump(self, rounds=40, dt=0.5):
        for _ in range(rounds):
            for c in self.clients:
                c.advance(dt)
            for sender in self.clients:
                for m in sender.drain_outbox():
                    for rcv in self.clients:
                        if rcv is sender:
                            continue
                        if m["dist"] == "WHISPER":
                            if (m["target"] or "").split("-")[0] != rcv.name:
                                continue
                            if sender is self.src and rcv is self.dst and m["prefix"].startswith("AGGRS"):
                                self.i += 1
                                if self.drop(self.i, m):
                                    continue
                        rcv.fire("CHAT_MSG_ADDON", m["prefix"], m["text"], m["dist"], sender.name + "-Smith-TestRealm")

print("== a transfer that loses parts is not marked synced, and is asked for again")
g = Client("Gus", "WARLOCK", 0, R)
define(g)
fill(g, 120)
mel = Client("Mel", "MAGE", 3, R)
define(mel)
# Lose the 3rd and 7th bulk part of the first transfer only.
net = Lossy([g, mel], g, mel, lambda i, m: i in (3, 7))
net.pump(60)   # 30 s: login, request, transfer
got_first = count(mel)
check(0 < got_first < 120, "some records were lost on the way (%d of 120 arrived)" % got_first)
check(last_sync(mel) == 0, "the store is not marked synced while records are missing")
net.pump(600)  # 5 minutes: stall noticed, asked again
check(count(mel) == 120, "the missing records arrive after the automatic retry (%d of 120)" % count(mel))
check(last_sync(mel) > 0, "the store is marked synced once everything arrived")
check(not errs(g) and not errs(mel), "no errors (%r %r)" % (errs(g), errs(mel)))

print("== a lost end-of-sync message from an up-to-date peer is also asked for again")
g4 = Client("Gus", "WARLOCK", 0, R)
define(g4)
fill(g4, 20)
m4 = Client("Mel", "MAGE", 3, R)
define(m4)
seen = {"n": 0}
def drop_first_done(i, m):
    if "SDONE" in m["text"] and seen["n"] == 0:
        seen["n"] = 1
        return True
    return False
net5 = Lossy([g4, m4], g4, m4, drop_first_done)
net5.pump(80)
check(seen["n"] == 1 and count(m4) == 20 and last_sync(m4) == 0, "records arrived but without the end message the store isn't marked synced")
net5.pump(600)
check(last_sync(m4) > 0 and m4.eval("%s.retries" % S) == 1, "asked once more, then marked synced")

print("== a complete transfer is marked synced at once")
nat = Client("Nat", "DRUID", 3, R)
define(nat)
net2 = Network([g, nat])
net2.pump(240)
check(count(nat) == 120, "all records arrived (%d)" % count(nat))
check(last_sync(nat) > 0, "marked synced")
check(nat.eval(S + ".retries or 0") == 0, "no retry was needed")

print("== a big first-login sync is paced instead of overflowing the send queue")
g2 = Client("Gus", "WARLOCK", 0, R)
define(g2)
fill(g2, 3000, 150)
m2 = Client("Mel", "MAGE", 3, R)
define(m2)
net3 = Network([g2, m2])
dropped0 = g2.eval(C + ".stats.dropped")
peak = 0
for _ in range(400):  # up to 2000 s
    net3.pump(10)
    q = g2.eval("(function() local n = 0 for _, q in pairs(%s._queues) do n = n + #q end return n end)()" % C)
    peak = max(peak, q)
    if count(m2) == 3000 and last_sync(m2) > 0:
        break
check(count(m2) == 3000, "all 3000 records arrived (%d)" % count(m2))
check(g2.eval(C + ".stats.dropped") == dropped0, "the server dropped nothing from its queue")
check(peak < 400, "the server's send queue stayed well under its cap (peak %d parts)" % peak)
check(last_sync(m2) > 0, "marked synced")
check(not errs(g2) and not errs(m2), "no errors")

print("== an older peer that never says it is done")
g3 = Client("Gus", "WARLOCK", 0, R)
define(g3)
fill(g3, 30)
# Older versions ignore the request id and send no SDONE.
g3.run("local S = %s local serve = S.ServeRequest S.ServeRequest = function(self, a, b, c) return serve(self, a, b, c) end" % S)
g3.run("local C = %s local send = C.Send C.Send = function(self, t, d, ...) if t == 'HI' then d.sd = nil end return send(self, t, d, ...) end" % C)
m3 = Client("Mel", "MAGE", 3, R)
define(m3)
net4 = Network([g3, m3])
net4.pump(600)
check(count(m3) == 30, "its records are still taken (%d)" % count(m3))
check(last_sync(m3) > 0, "once its answer goes quiet the store counts as synced, as before 2.8.0")
check(m3.eval("%s.retries or 0" % S) == 0, "and it is not asked again")
check(not m3.eval("next(%s.requests or {})" % S), "the request was given up")

print("== end-of-sync messages are checked")
def raw(c, sender, msg_type, data_code, dist="WHISPER"):
    c.run("__raw = 'S' .. %s.Serializer:Serialize({ t = '%s', p = 1, d = %s })" % (A, msg_type, data_code))
    c.fire("CHAT_MSG_ADDON", "AGGR", c.g["__raw"], dist, sender)

x = Client("Mel", "MAGE", 3, R)
define(x)
x.run("%s.lastSync = nil" % META)
# Pretend a request is open to Gus for tst.
x.run("""local S = %s
local gus = AGGRESSION_API.FullName('Gus-Smith-TestRealm')
S.syncing = { tst = { t = GetServerTime(), waiting = { [gus] = true } } }
S.requests = { [gus] = { id = 'abc', t = GetServerTime(), last = GetServerTime(), stores = { tst = true }, got = {}, want = {} } }""" % S)
for bad in ["'x'", "{ id = 'nope', n = { tst = 0 } }", "{ id = 'abc', n = 'x' }", "{ id = 'abc', n = { tst = -1 } }",
            "{ id = 'abc', n = { tst = '5' } }", "{ id = 'abc', n = { tst = 2.5 } }", "{ id = 'abc', n = { tst = 1e12 } }", "{ id = {}, n = {} }"]:
    raw(x, "Gus-Smith-TestRealm", "SDONE", bad)
check(last_sync(x) == 0, "malformed or foreign end-of-sync messages change nothing")
raw(x, "Nat-Smith-TestRealm", "SDONE", "{ id = 'abc', n = { tst = 0 } }")
check(last_sync(x) == 0, "an end-of-sync from someone we didn't ask changes nothing")
raw(x, "Gus-Smith-TestRealm", "SDONE", "{ id = 'abc', n = { tst = 0 } }", dist="GUILD")
check(last_sync(x) == 0, "an end-of-sync on the guild channel changes nothing")
raw(x, "Gus-Smith-TestRealm", "SDONE", "{ id = 'abc', n = { tst = 0 } }")
check(last_sync(x) > 0, "the right one marks the store synced")
x.run("""local S = %s
%s.lastSync = nil
local gus = AGGRESSION_API.FullName('Gus-Smith-TestRealm')
S.syncing = { tst = { t = GetServerTime(), waiting = { [gus] = true } } }
S.requests = { [gus] = { id = 'abd', t = GetServerTime(), last = GetServerTime(), stores = { tst = true }, got = {}, want = {} } }""" % (S, META))
raw(x, "Gus-Smith-TestRealm", "SDONE", "{ id = 'abd', n = {} }")
check(last_sync(x) == 0 and not x.eval("next(%s.requests)" % S), "a store the peer left out ends that request but isn't marked synced")
check(not errs(x), "no errors (%r)" % errs(x))

print("== serving requests is bounded")
s = Client("Gus", "WARLOCK", 0, R)
define(s)
fill(s, 50)
for i in range(5):
    raw(s, "Mel-Smith-TestRealm", "SREQ", "{ s = { tst = 0 }, id = 'q%d' }" % i)
check(s.eval("#%s.serveOrder" % S) == 1, "repeated requests from one player make one answer")
check(s.eval("%s.serving[AGGRESSION_API.FullName('Mel-Smith-TestRealm') .. '\\001sync'].id" % S) == "q0",
      "a repeat within a few seconds is ignored")
s.run("%s.serving[AGGRESSION_API.FullName('Mel-Smith-TestRealm') .. '\\001sync'].t = GetServerTime() - 11" % S)
raw(s, "Mel-Smith-TestRealm", "SREQ", "{ s = { tst = 0 }, id = string.rep('x', 200) }")
MEL = "%s.serving[AGGRESSION_API.FullName('Mel-Smith-TestRealm') .. '\\001sync']" % S
check(s.eval(MEL) is not None and s.eval(MEL + ".id") is None,
      "an oversized request id is not echoed back")
check(s.eval("#%s.serveOrder" % S) == 1, "a later request replaces the earlier answer")
s.run("%s:Queue(AGGRESSION_API.FullName('Mel-Smith-TestRealm') .. '\\001group', AGGRESSION_API.FullName('Mel-Smith-TestRealm'), { { store = 'tst', recs = { %s:Records('tst').r1 } } })" % (S, S))
check(s.eval("#%s.serveOrder" % S) == 2 and s.eval(MEL) is not None, "group data for the same player doesn't replace their sync answer")
raw(s, "Mel-Smith-TestRealm", "SREQ", "{ s = 'x' }")
raw(s, "Mel-Smith-TestRealm", "SREQ", "{ s = { tst = 'x' }, o = 5 }")
check(not errs(s), "malformed requests don't throw (%r)" % errs(s))

print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
