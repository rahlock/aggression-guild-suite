"""Headless test harness for AGGRESSION.

Spins up independent Lua 5.1 runtimes (one per simulated player), loads the WoW API stub
and every addon file in TOC order, fires the login events and routes addon messages
between clients so synchronisation can be tested end to end.
"""
import os
import sys
from lupa import lua51

ROOT = os.path.join(os.path.dirname(__file__), "..", "AGGRESSION")
STUB = os.path.join(os.path.dirname(__file__), "wowstub.lua")


def toc_files(allow_missing=False, root=None, addon="AGGRESSION"):
    root = root or ROOT
    files = []
    with open(os.path.join(root, addon + ".toc"), encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            path = os.path.join(root, line.replace("\\", "/"))
            if not os.path.exists(path):
                if allow_missing:
                    continue
                raise FileNotFoundError(path)
            files.append(path)
    return files


class Client:
    def __init__(self, name, cls="WARLOCK", rank=0, roster=None, allow_missing=False, guild=True, pre=None, addons=None):
        self.name = name
        self.rank = rank
        self.lua = lua51.LuaRuntime(unpack_returned_tuples=True)
        g = self.lua.globals()
        self.lua.execute(
            '__player = { name = "%s", last = "Smith", realm = "TestRealm", class = "%s", level = 60, rank = %d, guild = %s }'
            % (name, cls, rank, "true" if guild else "false")
        )
        roster = roster or []
        tbl = self.lua.table()
        for i, (n, c, r, online) in enumerate(roster, 1):
            tbl[i] = self.lua.table_from({"name": n, "class": c, "rank": r, "online": online})
        g["__roster"] = tbl
        with open(STUB, encoding="utf-8") as fh:
            self.lua.execute(fh.read())
        if pre:
            self.lua.execute(pre)
        loader = self.lua.eval(
            "function(code, name, addon, ns) local f, err = loadstring(code, '@' .. name) "
            "if not f then error(err) end f(addon, ns) end"
        )
        addons = addons or [("AGGRESSION", ROOT)]
        self.nss = []
        for addon, root in addons:
            ns = self.lua.table()
            self.nss.append(ns)
            for path in toc_files(allow_missing, root, addon):
                with open(path, encoding="utf-8") as fh:
                    code = fh.read()
                rel = addon + "/" + os.path.relpath(path, root)
                loader(code, rel, addon, ns)
        self.ns = self.nss[0]
        for addon, _ in addons:
            self.fire("ADDON_LOADED", addon)
        self.fire("PLAYER_LOGIN")
        self.fire("PLAYER_ENTERING_WORLD", True, False)
        self.fire("GUILD_ROSTER_UPDATE")

    @property
    def g(self):
        return self.lua.globals()

    def fire(self, event, *args):
        self.g["__fire"](event, *args)

    def advance(self, dt):
        self.g["__advance"](dt)

    def run(self, code):
        return self.lua.execute(code)

    def eval(self, expr):
        return self.lua.eval(expr)

    def errors(self):
        errs = self.g["__errors"]
        return [errs[i] for i in range(1, len(errs) + 1)]

    def chat(self):
        log = self.g["__chatlog"]
        return [log[i] for i in range(1, len(log) + 1)]

    def drain_outbox(self):
        out = self.g["__outbox"]
        msgs = [dict(out[i]) for i in range(1, len(out) + 1)]
        self.lua.execute("__outbox = {}")
        return msgs


class Network:
    def __init__(self, clients):
        self.clients = clients

    def pump(self, rounds=40, dt=0.5):
        delivered = 0
        for _ in range(rounds):
            for c in self.clients:
                c.advance(dt)
            moved = 0
            for sender in self.clients:
                for m in sender.drain_outbox():
                    for rcv in self.clients:
                        if rcv is sender:
                            continue
                        if m["dist"] == "OFFICER" and rcv.rank > 1:
                            continue  # officer chat is only readable by officer ranks
                        if m["dist"] == "WHISPER":
                            tgt = m["target"] or ""
                            if tgt.split("-")[0].split(" ")[0] != rcv.name:
                                continue
                        rcv.fire("CHAT_MSG_ADDON", m["prefix"], m["text"], m["dist"], sender.name + "-Smith-TestRealm")
                        moved += 1
            delivered += moved
        return delivered


if __name__ == "__main__":
    c = Client("Tester", allow_missing=True)
    print("errors:", c.errors())
    print("\n".join(c.chat()))
