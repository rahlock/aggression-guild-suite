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
__itemSpells = { [13512] = "Supreme Power", [13510] = "Flask of the Titans", [13452] = "Elixir of the Mongoose", [20452] = "Well Fed" }
function GetItemSpell(id) return __itemSpells[id] end
__auras = {}
C_UnitAuras.GetAuraDataByIndex = function(unit, i)
  local list = __auras[unit] or {}
  local n = list[i]
  if n then return { name = n, spellId = 0 } end
end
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
check(a.eval(rec + ".mand") == 2 and a.eval(rec + ".mandT") > 2, "2 of the mandatory items in bags (%s/%s)" % (a.eval(rec + ".mand"), a.eval(rec + ".mandT")))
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
check(a.eval(W + ".status:GetText()").endswith("s|r") and "READY CHECK" in a.eval(W + ".status:GetText()"), "title says READY CHECK with the time left")

print("== countdown logo")
a.fire("START_PLAYER_COUNTDOWN", "Alpha-Smith", 15, 15)
check(a.eval(RC + ".cd:IsShown()"), "logo appears with the game's countdown")
check(a.eval(RC + ".cd.num") is None and a.eval(RC + ".cd.label") is None, "no second number or label: WoW's own countdown shows the numbers")
a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
check(a.eval(RC + ".cd:GetAlpha()") == 0, "hidden from 15 to 11 (WoW's numbers aren't in the middle yet)")
a.advance(6); a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
al = a.eval(RC + ".cd:GetAlpha()")
check(al and 0 < al <= 0.35, "see-through logo behind the big numbers from 10 (alpha %s)" % al)
a.advance(11); a.run("local f = %s.cd f:GetScript('OnUpdate')(f, 0)" % RC)
check(not a.eval(RC + ".cd:IsShown()"), "logo fades out after the countdown")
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
check("Weapon oil/stone: Bravo Smith" in txt, "weapon listed in the report")
check("Not ready: Charlie Smith" in txt and "Fortitude: Delta Smith" in txt and "Flask: Charlie Smith, Delta Smith" in txt and "Food: Bravo Smith, Delta Smith" in txt, "lists who is missing what")
check(len(txt) <= 255, "fits in one chat message")

print("== answering a ready check started by someone else")
a.fire("READY_CHECK", "Bravo-Smith", 30)
check(a.eval(W + ".readyBtn:IsShown()"), "Ready / Not Ready buttons while I'm waiting")
a.run("local b = %s.readyBtn b:GetScript('OnClick')(b, 'LeftButton')" % W)
check(a.eval("__confirmed") == 1 and a.eval(row("Alpha Smith") + ".ready") == "ready", "Ready answers the check")
check(not a.eval(W + ".readyBtn:IsShown()"), "buttons hide after answering")
a.fire("READY_CHECK_FINISHED")
check(a.eval(row("Delta Smith") + ".ready") == "notready", "no answer counts as not ready when it ends")

print("== option to not open automatically")
a.run(W + ":Hide() AGGRESSION_API.db.global.settings.raidCheckAuto = false")
a.fire("READY_CHECK", "Bravo-Smith", 30)
check(not a.eval(W + ":IsShown()"), "stays closed when turned off")
a.run("AGGRESSION_API.db.global.settings.raidCheckAuto = true")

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
check(a.eval(bravo + ".cons[1]:IsShown()") and a.eval(bravo + ".consN[1]:GetText()") == "6", "Bravo's must-have consumables as icons with counts")
check(not a.eval(bravo + ".noAddon:IsShown()"), "Bravo has AGGRESSION")
delta = bravo.replace("Bravo", "Delta")
check(not a.eval(delta + ".noAddon:IsShown()") and not a.eval(delta + ".wepUnknown:IsShown()"), "no 'no addon' or '?' text for Delta")
check(a.eval(delta + ".dur:GetText()") == "" and not a.eval(delta + ".cons[1]:IsShown()"), "Delta's bag and durability cells are just empty")
check(a.eval(bravo + ".dur:GetText()") == "70%", "durability shown")
check(a.eval(bravo + ".foodBN[1]:GetText()") == "10", "food column: Bravo's dumplings in bags")
check(a.eval(bravo + ".wep[1]:IsShown()"), "weapon column: Bravo's stones")
check(a.eval(delta + ".miss:GetText()") == "3", "Delta misses 3 (Fortitude, flask, food)")

a.run("""__auras.raid1 = { "Power Word: Fortitude", "Blessing of Kings", "Greater Blessing of Might" }""")
a.run("AGGRESSION_API.RaidCheck:Refresh()")
check(a.eval("(" + bravo.replace("Bravo", "Alpha") + ").buffN[6]:GetText()") == "2", "two blessings counted on the blessing icon")

check(not errs(a) and not errs(b), "no errors (%s)" % (errs(a) + errs(b))[:3])
print("%d failure(s)" % len(FAILS))
