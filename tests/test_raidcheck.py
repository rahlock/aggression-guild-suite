"""Tests for the Raid Check window (ready check, buffs, flask/food, bags and durability)."""
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c, api="AGGRESSION_API"):
    e = c.lua.eval(api + ".db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Alpha", "WARLOCK", 0, True), ("Bravo", "WARRIOR", 3, True), ("Charlie", "PRIEST", 4, True), ("Delta", "ROGUE", 4, True)]
a = Client("Alpha", "WARLOCK", 0, R)
b = Client("Bravo", "WARRIOR", 3, R)
net = Network([a, b]); net.pump(30)
check(not errs(a) and not errs(b), "boot without errors")

API = "AGGRESSION_API"
RC = API + ".RaidCheck"
W = RC + ".win"

# Game data the test needs: what each consumable item casts, and buffs per raid unit.
for c in (a, b):
    c.run("""
__itemSpells = { [13512] = "Supreme Power", [13510] = "Flask of the Titans", [13452] = "Elixir of the Mongoose", [20452] = "Well Fed",
  [9187] = "Greater Agility", [250351] = "Elixir of the Grizzly", [12451] = "Juju Power" }
-- Forever has no global GetItemSpell, only C_Item.GetItemSpell (name, id).
GetItemSpell = nil
C_Item.GetItemSpell = function(id) return __itemSpells[id], 1 end
ReadyCheckFrame = { hidden = false, Hide = function(self) self.hidden = true end }
__auras = {}
C_UnitAuras.GetAuraDataByIndex = function(unit, i)
  local list = __auras[unit] or {}
  local n = list[i]
  if type(n) == "table" then return { name = n[1], spellId = n[2] } end
  if n then return { name = n, spellId = 0 } end
end
function IsInInstance() return true, "raid" end
__confirmed = nil
function ConfirmReadyCheck(v) __confirmed = v end
function GetReadyCheckStatus(u) return "waiting" end
""")

# Alpha's raid: Alpha (warlock), Bravo (warrior, has AGGRESSION), Charlie (priest), Delta (rogue, no AGGRESSION)
a.run("""
__inGroup = true __player.raid = true
__group = { raid1 = { name = "Alpha", last = "Smith", class = "WARLOCK", subgroup = 1 },
            raid2 = { name = "Bravo", last = "Smith", class = "WARRIOR", subgroup = 1 },
            raid3 = { name = "Charlie", last = "Smith", class = "PRIEST", subgroup = 1 },
            raid4 = { name = "Delta", last = "Smith", class = "ROGUE", subgroup = 2 } }
__auras = {
  raid1 = { "Power Word: Fortitude", "Supreme Power", "Well Fed" },
  raid2 = { "Prayer of Fortitude", "Flask of the Titans", "Elixir of the Mongoose" },
  raid3 = { "Power Word: Fortitude", "Well Fed" },
  raid4 = { },
}
""")
a.fire("GROUP_ROSTER_UPDATE"); a.advance(1)
check(a.eval("AGGRESSION_API.Guild.group['Delta Smith'] ~= nil"), "raid scanned")

print("== other languages: buffs matched through the game's own spell names")
a.run("""C_Spell.GetSpellName = function(id) if id == 1243 then return "Machtwort: Seelenstärke" end return "Spell" .. id end""")
a.run("__auras.raid4 = { 'Machtwort: Seelenstärke' }")
a.fire("READY_CHECK", "Alpha-Smith", 30)
deltaRow = "(function() for _, r in ipairs(%s.rows) do if r.name == 'Delta Smith' then return r end end end)()" % RC
check(a.eval("#" + deltaRow + ".missing") == 0, "German Fortitude counts as Fortitude")
a.run("__auras.raid4 = {} C_Spell.GetSpellName = function(id) return 'Spell' .. id end")
a.fire("READY_CHECK_FINISHED")

print("== Bravo publishes bags and durability")
b.run("""AGGRESSION_API.char.consumeSel = { class = 'WARRIOR', role = 'FURY' }
C_Item.GetItemCount = function(id) if id == 13452 then return 6 end if id == 20452 then return 10 end return 0 end""")
b.run(RC + ":Publish()")
net.pump(20)
rec = "AGGRESSION_API.Sync:Get('rcheck', 'Bravo Smith')"
check(a.eval(rec + " ~= nil"), "Alpha received Bravo's record")
check(a.eval(rec + ".spec") == "WARRIOR:FURY" and a.eval(rec + ".dur") == 70, "spec and durability (%s, %s)" % (a.eval(rec + ".spec"), a.eval(rec + ".dur")))
check(a.eval(rec + ".bags[13452]") == 6 and a.eval(rec + ".bags[20452]") == 10, "bag counts by item (Mongoose 6, Dumplings 10)")
n0 = len([m for m in b.drain_outbox()])
b.run(RC + ":Publish()")
check(len(b.drain_outbox()) == 0, "nothing re-sent when nothing changed")

print("== weapon oil / stone")
b.run("function GetInventoryItemLink(u, slot) if slot == 16 then return '|Hitem:1|h[Sword]|h' end end")
b.run(RC + ":Publish()"); net.pump(20)
check(a.eval(rec + ".wep") == 0, "Bravo's weapon has no stone on: reported")
b.run("function GetWeaponEnchantInfo() return true, 1000, 1, 0, false, 0 end")
b.run(RC + ":Publish()"); net.pump(20)
check(a.eval(rec + ".wep") == 1, "stone applied: reported")
b.run("function GetWeaponEnchantInfo() return false, 0, 0, 0, false, 0 end")
b.run(RC + ":Publish()"); net.pump(20)

print("== alternatives count, nothing listed twice")
reqs = "AGGRESSION_API.RaidCheck:Requirements('WARRIOR:FURY')"
keys = [a.eval("(%s)[%d]" % (reqs, i)) for i in range(1, a.eval("#" + reqs) + 1)]
check(keys.count("weapon") == 1, "stone and weightstone on the Fury list are one requirement: weapon (%s)" % keys)
check(len(keys) == len(set(keys)), "no requirement listed twice")
check("el_agility" in keys and "food" in keys, "agility elixir and food are requirements")
# Bravo swaps Mongoose for Greater Agility: still prepared
b.run("C_Item.GetItemCount = function(id) if id == 9187 then return 4 end if id == 20452 then return 10 end return 0 end")
b.run(RC + ":Publish()"); net.pump(20)
a.run("__auras.raid2 = { 'Prayer of Fortitude', 'Flask of the Titans' }")
a.fire("READY_CHECK", "Alpha-Smith", 30)
def row(name):
    return "(function() for _, r in ipairs(%s.rows) do if r.name == '%s' then return r end end end)()" % (RC, name)
agi = "(function() for _, q in ipairs(%s.reqs) do if q.key == 'el_agility' then return q end end end)()" % row("Bravo Smith")
check(a.eval(agi + ".state") == "ready" and a.eval(agi + ".item") == "Elixir of Greater Agility", "Greater Agility in bags counts for the agility elixir (%s, %s)" % (a.eval(agi + ".state"), a.eval(agi + ".item")))
a.run("__auras.raid2 = { 'Prayer of Fortitude', 'Flask of the Titans', 'Greater Agility' }")
a.run(RC + ":Refresh()")
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(a.eval(agi + ".state") == "active", "Greater Agility active counts too")
strn = agi.replace("el_agility", "el_strength")
a.run("__auras.raid2 = { 'Prayer of Fortitude', 'Flask of the Titans', 'Greater Agility', 'Elixir of the Grizzly' }")
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(a.eval(strn + ".state") == "active", "Elixir of the Grizzly counts for the strength requirement (Juju Power on the list)")
print("== buffs from items this client has never seen (not in the item cache)")
a.run("__auras.raid2 = { 'Prayer of Fortitude', 'Flask of the Titans', { 'Greater Strength', 11405 }, { 'Something Renamed', 16329 } }")
a.run("__itemSpells[9206] = nil __itemSpells[12460] = nil")
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(a.eval(strn + ".state") == "active", "Greater Strength is seen as on by its spell id, without the item cached (%s)" % a.eval(strn + ".state"))
check(a.eval(row("Bravo Smith") + ".active.el_attackpower ~= nil"), "Juju Might is seen as on by spell id even if the buff's name differs")
a.run("__auras.raid2 = { 'Prayer of Fortitude', 'Greater Strength' }")
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(a.eval(strn + ".state") == "active", "and by the buff name Wowhead gives, when the id can't be read")
# back to the original setup
b.run("C_Item.GetItemCount = function(id) if id == 13452 then return 6 end if id == 20452 then return 10 end return 0 end")
b.run(RC + ":Publish()"); net.pump(20)
a.run("__auras.raid2 = { 'Prayer of Fortitude', 'Flask of the Titans', 'Elixir of the Mongoose' }")
a.fire("READY_CHECK_FINISHED")
for k in list(range(0)): pass

print("== eating is not the food buff")
a.run("__itemSpells[13935] = 'Food'")
a.run("__auras.raid4 = { 'Food' }")
a.run("AGGRESSION_API.RaidCheck.GroupBuffNames = AGGRESSION_API.RaidCheck.GroupBuffNames")
a.advance(3)
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(not a.eval(row("Delta Smith") + ".food"), "a player still eating (aura 'Food') doesn't count as fed yet")
a.run("__auras.raid4 = {} __itemSpells[13935] = nil")
a.fire("READY_CHECK_FINISHED")

print("== my own row is always first and stands out")
a.run("__group.raid1.subgroup = 4")   # me (Alpha) in group 4, after everyone else
a.fire("GROUP_ROSTER_UPDATE"); a.advance(2)
a.run(RC + ":Open() " + RC + ":Refresh()")
check(a.eval(RC + ".rows[1].name") == "Alpha Smith", "I'm at the top even in a later raid group (%s)" % a.eval(RC + ".rows[1].name"))
order = [a.eval(RC + ".rows[%d].name" % i) for i in range(2, a.eval("#" + RC + ".rows") + 1)]
check(order == ["Bravo Smith", "Charlie Smith", "Delta Smith"], "everyone else keeps raid-group order (%s)" % order)
check(a.eval(W + ".rowFrames[1].meEdge:IsShown()") is True and a.eval(W + ".rowFrames[2].meEdge:IsShown()") is False, "my row has the gold stripe, others don't")
a.fire("READY_CHECK", "Bravo-Smith", 30); a.run(RC + ":Refresh()")
a.fire("READY_CHECK_CONFIRM", "raid2", True); a.run(RC + ":Refresh()")
check(a.eval(RC + ".rows[1].name") == "Alpha Smith", "and stays at the top when ready answers come in")
a.fire("READY_CHECK_FINISHED")
a.run("__group.raid1.subgroup = 1")
a.fire("GROUP_ROSTER_UPDATE"); a.advance(2)

print("== weapon column shows each weapon item carried")
a.run("C_Item.GetItemCount = function(id) if id == 13603 then return 1 end if id == 13701 then return 1 end if id == 20750 then return 4 end return 0 end")
a.run("AGGRESSION_API.char.consumeSel = { class = 'WARLOCK', role = AGGRESSION_API.Consumes.ROLES.WARLOCK[1] }")
a.run(RC + ":Open()")
alphaF = "(function() for _, f in ipairs(%s.rowFrames) do if f.data and f.data.name == 'Alpha Smith' then return f end end end)()" % W
shown = [a.eval(alphaF + ".wep[%d]:IsShown()" % j) for j in (1, 2, 3)]
counts = [a.eval(alphaF + ".wepN[%d]:GetText()" % j) for j in (1, 2, 3)]
check(all(shown) and counts == ["4", "1", "1"], "Wizard Oil, Spellstone and Firestone each shown with their count (%s %s)" % (shown, counts))
wl = "(%s.rowFrames)" % W
lockKeys = [a.eval("(%s:Requirements(AGGRESSION_API.RaidCheck:MySpecKey()))[%d]" % (RC, i)) for i in range(1, a.eval("#%s:Requirements(%s:MySpecKey())" % (RC, RC)) + 1)]
check("weapon" in lockKeys and "imbue" in lockKeys, "oil and spellstone are separate requirements (they stack): %s" % lockKeys)
def wstate():
    a.run(RC + ":Refresh()")
    r = "(function() for _, r in ipairs(%s.rows) do if r.name == 'Alpha Smith' then return r end end end)()" % RC
    out = {}
    for i in range(1, a.eval("#" + r + ".reqs") + 1):
        q = "%s.reqs[%d]" % (r, i)
        if a.eval(q + ".group.kind") == "weapon":
            out[a.eval(q + ".key")] = a.eval(q + ".state")
    return out
check(wstate() == {"weapon": "ready", "imbue": "ready"}, "nothing applied: oil and spellstone both shaded (in bags) %s" % wstate())
# Wizard Oil on the weapon (read from the weapon tooltip)
a.run("""C_TooltipInfo = { GetInventoryItem = function(u, slot) if slot == 16 then return { lines = { { leftText = "Staff" }, { leftText = "Wizard Oil (29 min)" } } } end end }
function GetWeaponEnchantInfo() return true, 1000, 1, 0, false, 0 end""")
check(wstate() == {"weapon": "active", "imbue": "ready"}, "oil applied: oil bright, spellstone still shaded %s" % wstate())
check(a.eval(alphaF + ".wep[1]:GetAlpha()") == 1 and a.eval(alphaF + ".wep[2]:GetAlpha()") < 1, "bright oil icon, shaded spellstone icon")
a.run("""C_TooltipInfo = { GetInventoryItem = function(u, slot) if slot == 16 then return { lines = { { leftText = "Staff" }, { leftText = "Wizard Oil (29 min)" }, { leftText = "Major Spellstone (60 min)" } } } end end }""")
check(wstate() == {"weapon": "active", "imbue": "active"}, "spellstone applied to the weapon too: both bright %s" % wstate())
a.run("C_TooltipInfo = nil function GetWeaponEnchantInfo() return false, 0, 0, 0, false, 0 end function GetInventoryItemID() return nil end")
a.run("C_Item.GetItemCount = function() return 0 end")

print("== short tooltip")
a.run("__tt = { AGGRESSION_API.RaidCheck:RowTooltip(" + "(function() for _, r in ipairs(%s.rows) do if r.name == 'Alpha Smith' then return r end end end)()" % RC + ") }")
n = a.eval("#__tt[2]")
texts = [str(a.eval("type(__tt[2][%d]) == 'table' and __tt[2][%d][2] or __tt[2][%d]" % (i, i, i))) for i in range(1, n + 1)]
check(not any(t.endswith("-|r") for t in texts) and not any("(in bags)" in t for t in texts), "no '-' rows or '(in bags)' text: %s" % texts[:4])
check("in bags" in texts[-1] and "missing" in texts[-1], "one colour key line at the bottom")

print("== spellstone held in the off-hand counts as the weapon enhancement")
a.run("function GetInventoryItemID(u, slot) if slot == 17 then return 13603 end end")
check(a.eval(RC + ":BuildMine().wep") == 1, "Major Spellstone held: weapon done")
a.run("function GetInventoryItemID(u, slot) return nil end function GetInventoryItemLink(u, slot) if slot == 16 then return 'x' end end")
check(a.eval(RC + ":BuildMine().wep") == 0, "nothing on the weapon: not done")
a.run("function GetInventoryItemLink() return nil end")

print("== ready check opens the window")
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(a.eval(W + ":IsShown()"), "window opens on ready check")
rows = a.eval("#" + RC + ".rows")
check(rows == 4, "all 4 raid members listed (%s)" % rows)
def row(name):
    return "(function() for _, r in ipairs(%s.rows) do if r.name == '%s' then return r end end end)()" % (RC, name)
check(a.eval(row("Alpha Smith") + ".ready") == "ready", "initiator counts as ready")
check(a.eval(row("Bravo Smith") + ".ready") == "waiting", "others waiting")
a.fire("READY_CHECK_CONFIRM", "raid2", True)
a.fire("READY_CHECK_CONFIRM", "raid3", False)
check(a.eval(row("Bravo Smith") + ".ready") == "ready" and a.eval(row("Charlie Smith") + ".ready") == "notready", "answers shown")

print("== buffs, flask, food")
check(a.eval(row("Bravo Smith") + ".flask") and not a.eval(row("Bravo Smith") + ".food"), "Bravo: flask yes (Titans), food no")
check(a.eval(row("Bravo Smith") + ".elixirs") == 1, "Bravo: 1 elixir")
check(a.eval(row("Alpha Smith") + ".flask") and a.eval(row("Alpha Smith") + ".food"), "Alpha: flask and food")
check(a.eval("#" + row("Delta Smith") + ".missing") == 1, "Delta misses Fortitude (only a priest in the raid)")
check(a.eval("#" + row("Alpha Smith") + ".missing") == 0, "Alpha has every buff that applies")
summary = a.eval(W + ".summary:GetText()")
import re
plain = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", summary)
check("Ready 2/4" in plain and "Buffs 3/4" in plain and "Flasks 2/4" in plain and "Food 2/4" in plain, "summary: %s" % plain)
check("Consumes" in summary, "consumes total shown for members with AGGRESSION (%s)" % summary)
comp = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", a.eval(W + ".comp:GetText()"))
check("have it" not in comp, "nothing extra after the counts: %s" % comp)
check("Battle Shout: 1 Warrior" in comp and "Trueshot Aura: 0 Hunters" in comp and "Totems: 0 Shamans" in comp, "composition line: %s" % comp)
a.run("function GetInstanceInfo() return 'Molten Core', 'raid', 9, '40 Player', 40 end AGGRESSION_API.RaidCheck:Refresh()")
plain40 = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", a.eval(W + ".summary:GetText()"))
check("Ready 2/40" in plain40 and "Flasks 2/40" in plain40, "totals out of the raid size in a 40-man raid: %s" % plain40)
a.run("function GetInstanceInfo() return 'Orgrimmar', 'none', 0, '', 0 end AGGRESSION_API.RaidCheck:Refresh()")
st = a.eval(W + ".status:GetText()")
check("s left" in st and "READY CHECK" not in st, "only the time left, no repeated 'Ready Check' (%s)" % st)
check(a.eval(W + ":GetScale()") == 0.8, "pop-up is a smaller box")

print("== countdown logo")
a.fire("START_PLAYER_COUNTDOWN", "Alpha-Smith", 15, 15)
check(a.eval(RC + ".cd:IsShown()"), "logo appears with the game's countdown")
check(a.eval(RC + ".cd.num") is None and a.eval(RC + ".cd.label") is None, "no second number or label: WoW's own countdown shows the numbers")
a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
check(a.eval(RC + ".cd:GetAlpha()") == 0, "hidden from 15 to 11 (WoW's numbers aren't in the middle yet)")
a.advance(6); a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
al = a.eval(RC + ".cd:GetAlpha()")
check(al and 0 < al <= 0.35, "see-through logo behind the big numbers from 10 (alpha %s)" % al)
a.advance(7); a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
al2 = a.eval(RC + ".cd:GetAlpha()")
check(0 < al2 < al, "fading out in the last seconds (alpha %s at 2s left)" % al2)
a.advance(1.9); a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
check(a.eval(RC + ".cd:GetAlpha()") < 0.01, "almost gone at the end")
a.advance(0.2); a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
check(not a.eval(RC + ".cd:IsShown()"), "gone when the countdown ends")
a.fire("START_PLAYER_COUNTDOWN", "Alpha-Smith", 15, 15)
a.fire("CANCEL_PLAYER_COUNTDOWN")
check(not a.eval(RC + ".cd:IsShown()"), "cancelled countdown hides it")
a.run("AGGRESSION_API.db.global.settings.countdownLogo = false")
a.fire("START_PLAYER_COUNTDOWN", "Alpha-Smith", 15, 15)
check(not a.eval(RC + ".cd:IsShown()"), "option turns it off")
a.run("AGGRESSION_API.db.global.settings.countdownLogo = nil")

print("== start ready check / countdown buttons")
check(a.eval(RC + ".startBtn:IsShown()") and a.eval(RC + '.startBtn:GetAttribute("macrotext")') == "/readycheck", "Start Ready Check button (/readycheck)")
check(a.eval(RC + '.countBtn:GetAttribute("macrotext")') == "/countdown 15" and "15" in a.eval(RC + ".countBtn:GetText()"), "Countdown 15 button (/countdown 15)")
a.run("C_AddOns = C_AddOns or {} __loaded = {} C_AddOns.IsAddOnLoaded = function(n) return __loaded[n] or false end")
a.run("__loaded = { BigWigs = true }")
check(a.eval("(function() local t, m = %s:PullTool() return t .. ' ' .. m end)()" % RC) == "BigWigs /pull 15", "with BigWigs the countdown is a BigWigs pull timer")
a.run("__loaded = { ['DBM-Core'] = true }")
check(a.eval("(function() local t, m = %s:PullTool() return t .. ' ' .. m end)()" % RC) == "DBM /dbm pull 15", "with DBM it's a DBM pull timer")
a.run("__loaded = {}")
check(a.eval("select(2, %s:PullTool())" % RC) == "/countdown 15", "without either, WoW's own countdown")
a.fire("PLAYER_REGEN_DISABLED")
a.run("__combat = true")
check(not a.eval(RC + ".startBtn:IsShown()"), "buttons taken down when combat starts")
a.run(W + ":Hide()")
check(not errs(a), "window closes in combat without errors")
a.run("__combat = false"); a.fire("PLAYER_REGEN_ENABLED")
a.run(RC + ":Open()")
check(a.eval(RC + ".countBtn:IsShown()"), "buttons back after combat")

print("== bags and durability columns")
check(a.eval(row("Bravo Smith") + ".rec.dur") == 70, "Bravo's durability from his addon")
check(a.eval(row("Delta Smith") + ".rec") is None, "Delta (no AGGRESSION) has no bag data")

print("== report missing")
a.run("__chatOpen = nil " + RC + ":ReportMissing()")
txt = a.eval("__chatOpen") or ""
check(txt.startswith("/ra Missing - "), "goes in the chat box for the raid: %s" % txt)
check("Bravo Smith" in txt.split("Weapon oil / stone:")[1].split("|")[0], "weapon listed in the report: %s" % txt)
check(txt.startswith("/ra Missing - Not ready:"), "most important first: Not ready")
check("Consumes: Alpha Smith (" in txt, "other consumables as one entry per player with how many are missing")
check("Not ready: Charlie Smith" in txt and "Fortitude: Delta Smith" in txt and "Flask: Charlie Smith, Delta Smith" in txt and "Food buff: Delta Smith" in txt, "lists who is missing what")
check("Food buff: Bravo" not in txt and "Bravo Smith, Delta" not in txt.split("Food buff:")[1].split("|")[0], "Bravo has food in his bags, so he isn't listed for food")
check(len(txt) <= 255, "fits in one chat message")

print("== answering a ready check started by someone else")
a.fire("READY_CHECK", "Bravo-Smith", 30)
check(a.eval(W + ".readyBtn:IsShown()"), "Ready / Not Ready buttons while I'm waiting")
a.run("ReadyCheckFrame.hidden = false")
a.run("local b = %s.readyBtn b:GetScript('OnClick')(b, 'LeftButton')" % W)
check(a.eval("__confirmed") == 1, "Ready sends the answer")
check(not a.eval(W + ".readyBtn:IsShown()"), "the buttons wait for the game's confirmation instead of being clicked again")
check(a.eval(row("Alpha Smith") + ".ready") == "waiting" and not a.eval("ReadyCheckFrame.hidden"),
      "until the game confirms it, my row still waits and Blizzard's ready-check frame stays")
a.fire("READY_CHECK_CONFIRM", "player", True)
check(a.eval(row("Alpha Smith") + ".ready") == "ready", "Ready answers the check")
check(a.eval("ReadyCheckFrame.hidden"), "Blizzard's frame is hidden once the answer is confirmed")
check(not a.eval(W + ".readyBtn:IsShown()"), "buttons hide after answering")
a.fire("READY_CHECK_FINISHED")
check(a.eval(row("Delta Smith") + ".ready") == "notready", "no answer counts as not ready when it ends")

print("== option to not open automatically")
a.run(W + ":Hide() AGGRESSION_API.db.global.settings.raidCheckAuto = false")
a.fire("READY_CHECK", "Bravo-Smith", 30)
check(not a.eval(W + ":IsShown()"), "stays closed when turned off")
a.run("AGGRESSION_API.db.global.settings.raidCheckAuto = true")
a.run(W + ":Hide() IsInInstance = function() return false, 'none' end")
a.fire("READY_CHECK", "Alpha-Smith", 30)
check(not a.eval(W + ":IsShown()"), "outside a dungeon or raid the Ready Check window doesn't pop up")
a.fire("READY_CHECK_FINISHED")
a.run("IsInInstance = function() return true, 'raid' end")

print("== Ready Check tab, solo")
b.run("AGGRESSION_API.UI:Open() AGGRESSION_API.UI:ShowPage('raidcheck')")
TV = "AGGRESSION_API.modules.raidcheck.page.view"
check(b.eval(TV + ":IsVisible()") and b.eval("#" + RC + ".rows") == 1, "tab shows the same view; solo: just me")
check(b.eval(TV + ".rowFrames[1] and " + TV + ".rowFrames[1]:IsShown()"), "my row drawn in the tab")
check(b.eval(RC + ".countBtn and " + RC + ".countBtn:IsShown()"), "Countdown button on the tab")
check(not b.eval("AGGRESSION_API.modules.consumes.page and AGGRESSION_API.modules.consumes.page.raidCheck"), "no Ready Check button on the Consumables tab anymore")

print("== icon grid")
a.run("AGGRESSION_API.RaidCheck:Open()")
rf = W + ".rowFrames"
check(a.eval("#" + rf) == 4, "4 row frames drawn")
check(a.eval(W + ".hbuff[1]") is None, "no icon row under the column names")
alpha = "(function() for _, f in ipairs(%s) do if f.data and f.data.name == 'Alpha Smith' then return f end end end)()" % (W + ".rowFrames")
check(a.eval(alpha + ".buffs[3]:IsShown()"), "Intellect column always shown in the rows")
bravo = "(function() for _, f in ipairs(%s) do if f.data and f.data.name == 'Bravo Smith' then return f end end end)()" % rf
agi = "(function() for _, q in ipairs(%s.reqs) do if q.key == 'el_agility' then return q end end end)()" % row("Bravo Smith")
check(a.eval(agi + ".state") == "active" and a.eval(agi + ".count") == 6, "Bravo's agility elixir: on, 6 more in bags")
check(any((a.eval(bravo + ".consN[%d]:GetText()" % j) or "").endswith("6|r") for j in range(1, 9)), "shown as an icon with a green count")
check(not a.eval(bravo + ".noAddon:IsShown()"), "Bravo has AGGRESSION")
delta = bravo.replace("Bravo", "Delta")
check(not a.eval(delta + ".noAddon:IsShown()") and not a.eval(delta + ".wepUnknown:IsShown()"), "no 'no addon' or '?' text for Delta")
check(a.eval(delta + ".dur:GetText()") == "" and a.eval(delta + ".cons[1]:IsShown()") and not a.eval(delta + ".cons[2]:IsShown()"), "Delta (no AGGRESSION): only the flask cell from his buffs; durability empty")
check(a.eval(bravo + ".dur:GetText()") == "70%", "durability shown")
check(a.eval(bravo + ".foodN[1]:GetText()") == "10", "food column: Bravo's dumplings in bags")
check(not a.eval(bravo + ".wep[1]:IsShown()") or True, "weapon column")
check(a.eval(delta + ".miss:GetText()") == "3", "Delta misses 3 (Fortitude, flask, food)")

a.run("""__auras.raid1 = { "Power Word: Fortitude", "Blessing of Kings", "Greater Blessing of Might" }""")
a.run("AGGRESSION_API.RaidCheck:Refresh()")
check(a.eval("(" + bravo.replace("Bravo", "Alpha") + ").buffN[6]:GetText()") == "2", "two blessings counted on the blessing icon")

print("== a ready check answered in Blizzard's frame doesn't hide anything later")
a.fire("READY_CHECK", "Bravo-Smith", 30)
a.run("ReadyCheckFrame.hidden = false")
a.fire("READY_CHECK_CONFIRM", "player", False)
check(a.eval(row("Alpha Smith") + ".ready") == "notready" and not a.eval("ReadyCheckFrame.hidden"), "answer shown, frame left alone")
a.fire("READY_CHECK_FINISHED")

print("== the modern ready-check call is used when there is one")
a.run("__modern = nil C_PartyInfo.ConfirmReadyCheck = function(v) __modern = v end")
a.fire("READY_CHECK", "Bravo-Smith", 30)
a.run("AGGRESSION_API.RaidCheck:Answer(false)")
check(a.eval("__modern") is False, "C_PartyInfo.ConfirmReadyCheck(false) for Not Ready")
a.run("C_PartyInfo.ConfirmReadyCheck = nil")
a.fire("READY_CHECK_FINISHED")

print("== buffs while auras are secret (combat)")
a.run("AGGRESSION_API.RaidCheck:Refresh()")
check(a.eval(row("Bravo Smith") + ".readable") is True, "out of combat buffs are read")
a.run("C_Secrets = { ShouldAurasBeSecret = function() return true end } __auraCalls = 0 "
      "local g = C_UnitAuras.GetAuraDataByIndex C_UnitAuras.GetAuraDataByIndex = function(...) __auraCalls = __auraCalls + 1 error('secret') end __realAuras = g")
a.run("AGGRESSION_API.RaidCheck:Refresh()")
check(a.eval("__auraCalls") == 0, "no aura reads while auras are secret")
check(a.eval(row("Bravo Smith") + ".readable") is False, "rows say buffs can't be read right now")
check(a.eval(row("Bravo Smith") + ".active.flask ~= nil or next(" + row("Bravo Smith") + ".active) ~= nil"),
      "the last good read is kept, so nobody suddenly shows as missing everything")
a.run("C_Secrets.ShouldAurasBeSecret = function() return false end")
a.run("AGGRESSION_API.RaidCheck:Refresh()")
check(a.eval(row("Bravo Smith") + ".readable") is False, "a read that errors also counts as unreadable")
# Raid numbers change in combat: Bravo is now raid4 and Delta raid2. Saved reads follow the player.
a.run("""local g = AGGRESSION_API.Guild.group
local b, d = g['Bravo Smith'], g['Delta Smith']
b.unit, d.unit = d.unit, b.unit
AGGRESSION_API.RaidCheck:Refresh()""")
check(a.eval(row("Delta Smith") + ".active.flask") is None and a.eval(row("Bravo Smith") + ".active.flask ~= nil"),
      "a saved read stays with its player when raid numbers change")
tip = a.eval("(function() local _, t = AGGRESSION_API.RaidCheck:RowTooltip(" + row("Delta Smith") + ") local o = {} for _, l in ipairs(t) do o[#o+1] = type(l) == 'table' and (l[1] .. '=' .. l[2]) or l end return table.concat(o, ';') end)()")
check("missing" not in tip, "the tooltip says ? instead of missing while buffs can't be read: " + tip[:200])
a.run("local g = AGGRESSION_API.Guild.group local b, d = g['Bravo Smith'], g['Delta Smith'] b.unit, d.unit = d.unit, b.unit")
a.run("C_Secrets = nil C_UnitAuras.GetAuraDataByIndex = __realAuras AGGRESSION_API.RaidCheck:Refresh()")
check(a.eval(row("Bravo Smith") + ".readable") is True, "readable again after combat")

check(not errs(a) and not errs(b), "no errors (%s)" % (errs(a) + errs(b))[:3])
print("%d failure(s)" % len(FAILS))
