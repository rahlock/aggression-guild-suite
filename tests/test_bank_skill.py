"""Forever bag layout (audit API-R5) and profession skill 0 (audit B3).

Forever has Enum.BagIndex (Backpack 0-4, ReagentBag 5, CharacterBankTab_1.. from 6,
Keyring -1) and no BANK_CONTAINER / NUM_BANKBAGSLOTS. The reagent bag is carried, the
keyring isn't the bank, and every bank tab is counted. A trade skill window that reports
skill 0 doesn't overwrite the real skill."""
import sys
from harness import Client

FAILS = []
def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: FAILS.append(msg)

def errs(c):
    e = c.lua.eval("AGGRESSION_API.db.global.errors")
    return c.errors() + ["%s: %s" % (e[i].site, e[i].err) for i in range(1, len(e) + 1)]

R = [("Bea", "MAGE", 3, True)]
FOREVER = """
Enum.BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
  CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8, CharacterBankTab_4 = 9,
  CharacterBankTab_5 = 10, CharacterBankTab_6 = 11, CharacterBankTab_7 = 12, Keyring = -1 }
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
BANK_CONTAINER = nil NUM_BANKBAGSLOTS = nil
"""
b = Client("Bea", "MAGE", 3, R, pre=FOREVER)
P = "AGGRESSION_API.Player"
H = "AGGRESSION_API.modules.consumes"

print("== bag lists")
b.run("__c, __b = %s.BagLists()" % P)
carried = [b.eval("__c[%d]" % i) for i in range(1, b.eval("#__c") + 1)]
bank = [b.eval("__b[%d]" % i) for i in range(1, b.eval("#__b") + 1)]
check(carried == [0, 1, 2, 3, 4, 5], "carried: backpack, 4 bags and the reagent bag %r" % carried)
check(bank == list(range(6, 13)), "bank: all 7 character bank tabs %r" % bank)
check(b.eval(P + ".IsBankBag(-1)") is False and b.eval(P + ".IsBankBag(5)") is False and b.eval(P + ".IsBankBag(12)") is True,
      "the keyring and reagent bag aren't the bank; tab 7 is")

print("== bank snapshot")
b.run("""C_Container.GetContainerItemInfo = function(bag, slot)
  if slot ~= 1 then return nil end
  if bag == -1 then return { itemID = 13446, stackCount = 50 } end   -- keyring: not the bank
  if bag == 5 then return { itemID = 13446, stackCount = 2 } end     -- reagent bag: carried
  if bag == 6 then return { itemID = 13446, stackCount = 3 } end     -- bank tab 1
  if bag == 12 then return { itemID = 13446, stackCount = 4 } end    -- bank tab 7
end
C_Item.GetItemCount = function(id, bank) if id == 13446 then return 2 end return 0 end""")
b.fire("BANKFRAME_OPENED"); b.advance(2)
check(b.eval("AGGRESSION_API.char.bank.counts[13446]") == 7, "bank = tabs 1 and 7 only (%s)" % b.eval("AGGRESSION_API.char.bank.counts[13446]"))
b.fire("BANKFRAME_CLOSED")

print("== profession skill 0 from the trade skill window")
b.run("""C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionName = 'Alchemy', skillLevel = 0, maxSkillLevel = 0 } end""")
b.run("AGGRESSION_API.modules.professions:ScanTradeSkill()")
me = b.eval("AGGRESSION_API.Me()")
rec = "AGGRESSION_API.Sync:Get('prof', '%s:ALCHEMY')" % me
check(b.eval(rec + ".skill") == 275 and b.eval(rec + ".max") == 300, "the real skill from GetProfessionInfo is kept (%s/%s)" % (b.eval(rec + ".skill"), b.eval(rec + ".max")))
check(b.eval("#" + rec + ".recipes") == 2, "recipes are still shared")
# No skill anywhere: nothing is published for it, the old value stays.
b.run("GetProfessionInfo = function(i) return 'Alchemy', 134400, 0, 0 end")
b.run("AGGRESSION_API.modules.professions:ScanTradeSkill()")
check(b.eval(rec + ".skill") == 275, "a 0 skill never overwrites a known one")
b.run("AGGRESSION_API.modules.professions:DetectSkills()")
check(b.eval(rec + ".skill") == 275, "nor does a 0 from GetProfessionInfo")
hist = b.eval("(function() local h = AGGRESSION_API.char.profHistory.ALCHEMY or {} for _, e in ipairs(h) do if e.skill == 0 then return true end end return false end)()")
check(hist is False, "no 0 in the levelling history")

print("== someone else's profession window")
b.run("C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionName = 'Alchemy', skillLevel = 300, maxSkillLevel = 300 } end "
      "C_TradeSkillUI.GetAllRecipeIDs = function() return { 17187, 17552, 17553 } end "
      "C_TradeSkillUI.IsTradeSkillLinked = function() return true end")
b.run("AGGRESSION_API.modules.professions:ScanTradeSkill()")
check(b.eval("#" + rec + ".recipes") == 2 and b.eval(rec + ".skill") == 275, "a linked profession window is not shared as mine")
b.run("C_TradeSkillUI.IsTradeSkillLinked = nil C_TradeSkillUI.IsTradeSkillGuild = function() return true end")
b.run("AGGRESSION_API.modules.professions:ScanTradeSkill()")
check(b.eval("#" + rec + ".recipes") == 2, "nor a guild profession window, when the first check doesn't exist")
b.run("C_TradeSkillUI.IsTradeSkillGuild = nil")

check(not errs(b), "no errors %s" % errs(b)[:3])
print("\n%d failure(s)" % len(FAILS))
sys.exit(1 if FAILS else 0)
