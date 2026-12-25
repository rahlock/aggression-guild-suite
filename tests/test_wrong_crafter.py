"""Wrong "Crafted by" names: a profession my character doesn't have is never shared as
mine, and records saved that way by versions before 2.7.2 are taken back guild-wide."""
import sys
from harness import Client, Network

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c):
    e = c.lua.eval("AGGRESSION_API.db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Bea", "MAGE", 3, True), ("Cid", "ROGUE", 3, True)]
API = "AGGRESSION_API"
PROF = API + ".modules.professions"
ITEM = 252486

def seed(c, prof, extra="auto = true,", recipes="{ '1|%d|Ironfeather Leggings|8170:20' }" % ITEM):
    c.run("%s.Sync:Put('prof', { id = %s.Me() .. ':%s', prof = '%s', skill = 300, max = 300, %s recipes = %s })"
          % (API, API, prof, prof, extra, recipes))

def has(c, prof, owner="Bea Smith"):
    return bool(c.eval("%s.Sync:Get('prof', '%s:%s') ~= nil" % (API, owner, prof)))

def crafters(c):
    return c.eval("#%s:CraftersOfItem(%d)" % (PROF, ITEM))

b, c = Client("Bea", "MAGE", 3, R), Client("Cid", "ROGUE", 3, R)
NET = Network([b, c])
NET.pump(40)

print("== a wrong record saved by an older version")
seed(b, "LEATHERWORKING")
NET.pump(20)
check(has(c, "LEATHERWORKING") and crafters(c) == 1, "the other member sees the wrong crafter")
b.run(PROF + ":DetectSkills()")
check(has(b, "LEATHERWORKING"), "one check alone removes nothing")
NET.pump(100)
check(not has(b, "LEATHERWORKING") and crafters(b) == 0, "removed on the owner's own client")
check(not has(c, "LEATHERWORKING") and crafters(c) == 0, "and on the other member's client")
check(has(b, "ALCHEMY") and has(b, "HERBALISM") and has(b, "COOKING"), "real professions stay")

print("== what is left alone")
seed(b, "FIRSTAID")
seed(b, "TAILORING", extra="", recipes="{}")
b.run(PROF + ":DetectSkills()")
check(has(b, "FIRSTAID"), "a secondary profession the game doesn't list")
check(has(b, "TAILORING"), "a profession entered by hand")
seed(b, "LEATHERWORKING")
b.run("__gp, __gi = GetProfessions, GetProfessionInfo")
b.run("GetProfessions = function() return 1, nil, nil, 3, 4 end")
b.run(PROF + ":DetectSkills()")
b.run("GetProfessions = __gp")
NET.pump(100)
check(has(b, "HERBALISM"), "a real profession missing from one partly loaded list")
seed(b, "LEATHERWORKING")
b.run("GetProfessionInfo = function(i) if i == 2 then return 'Kräuterkunde', 1, 300, 300 end return __gi(i) end")
for _ in range(2):
    b.run(PROF + ":DetectSkills()")
    NET.pump(100)
check(has(b, "LEATHERWORKING"), "nothing is removed while a primary profession isn't recognised")
b.run("GetProfessionInfo = __gi")

print("== a character with no professions, from saved data through the normal login check")
bank = Client("Cid", "ROGUE", 3, R)
bank.run("GetProfessions = function() end")
seed(bank, "LEATHERWORKING")
Network([bank]).pump(150)
check(not has(bank, "LEATHERWORKING", "Cid Smith"), "the wrong record is removed without opening anything")
b.run(PROF + ":DetectSkills()")
NET.pump(100)
check(not has(b, "LEATHERWORKING"), "removed once the list is complete")

print("== profession windows")
b.run("C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionName = 'Leatherworking', skillLevel = 300, maxSkillLevel = 300 } end")
b.run(PROF + ":ScanTradeSkill()")
check(not has(b, "LEATHERWORKING"), "a profession I don't have is never shared, even if the window looks like my own")
b.run("GetProfessionInfo = function(i) if i == 2 then return 'Leatherworking', 1, 300, 300 end return __gi(i) end")
b.run(PROF + ":ScanTradeSkill()")
check(has(b, "LEATHERWORKING"), "once really learned, it is shared again")
NET.pump(20)
check(has(c, "LEATHERWORKING"), "and reaches the other member again after the removal")
b.run("C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionName = 'Alchemy', skillLevel = 300, maxSkillLevel = 300 } end "
      "C_TradeSkillUI.GetAllRecipeIDs = function() return { 1, 2, 3 } end "
      "C_TradeSkillUI.IsTradeSkillGuildMember = function() return true end")
n = b.eval("#%s.Sync:Get('prof', 'Bea Smith:ALCHEMY').recipes" % API)
b.run(PROF + ":ScanTradeSkill()")
check(b.eval("#%s.Sync:Get('prof', 'Bea Smith:ALCHEMY').recipes" % API) == n, "another guild member's window isn't shared as mine")

check(not errs(b) and not errs(c), "no errors %s" % (errs(b) + errs(c))[:3])
print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
