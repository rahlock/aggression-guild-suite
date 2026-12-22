"""Tests for 10-man Raid Teams invites and reading the Attune addon's own guild messages."""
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
__converted = 0
C_PartyInfo.ConvertToRaid = function() __converted = __converted + 1 __player.raid = true end
"""
# Alpha = officer, Marco = Team Marco's leader (ordinary rank), Pez = on Team Marco, with AGGRESSION.
# Shifty, Echo, Foxtrot, Golf = guild members without AGGRESSION.
R = [("Alpha", "WARLOCK", 0, True), ("Marco", "WARRIOR", 3, True), ("Pez", "MAGE", 4, True),
     ("Shifty", "ROGUE", 4, True), ("Echo", "PRIEST", 4, True), ("Foxtrot", "DRUID", 4, True),
     ("Golf", "HUNTER", 4, True), ("Rah", "WARLOCK", 3, False)]
a = Client("Alpha", "WARLOCK", 0, R, pre=PRE)
m = Client("Marco", "WARRIOR", 3, R, pre=PRE)
p = Client("Pez", "MAGE", 4, R, pre=PRE)
net = Network([a, m, p])
net.pump(30)
check(not errs(a) and not errs(m) and not errs(p), "boot without errors %s" % (errs(a) + errs(m) + errs(p))[:2])

TM = "AGGRESSION_API.RaidTeams"
def invites(c): return [c.eval("__invites[%d]" % i) for i in range(1, c.eval("#__invites") + 1)]
def clear():
    for c in (a, m, p): c.run("__invites = {}")
def say(text, sender, clients=(a, m, p)):
    for c in clients:
        c.fire("CHAT_MSG_GUILD", text, sender)
def team(c, i, field): return c.eval("%s:Team('t%d').%s" % (TM, i, field))

print("== teams from the sheet")
check([team(a, i, "name") for i in range(1, 5)] == ["Team Marco", "Team Rah", "Team Somburz", "Team Exigaet"], "four teams")
check([team(a, i, "leader") for i in range(1, 5)] == ["Marco", "Rah", "Somburz", "Exigaet"], "leaders from the sheet (*)")
check(all(a.eval("table.concat(%s:Team('t%d').g1, ',') .. table.concat(%s:Team('t%d').g2, ',')" % (TM, i, TM, i)) == ",,,,,,,," for i in range(1, 5)),
      "every team starts with empty groups")
# an officer fills Team Marco by dragging players in (stored as they were placed)
a.run("local t = %s:Team('t1') t.g1 = { 'Shifty Smith', 'Jaylen', 'Marco', 'Tiki', 'Pez' } t.g2 = { 'Bigdam', 'Wrast', 'Howitzer', 'Greboso', 'BT' } %s:Save(t)" % (TM, TM))
net.pump(6)
check(m.eval("table.concat(%s:Team('t1').g1, ',')" % TM) == "Shifty Smith,Jaylen,Marco,Tiki,Pez", "placed players stay in their slots and sync")
check(all(team(a, i, "on") is False for i in range(1, 5)), "every team starts with invites OFF")
check(a.eval("%s.Matches('Marco', 'Marco Smith')" % TM) is True and a.eval("%s.Matches('Hide Out', 'Hide Out')" % TM) is True
      and a.eval("%s.Matches('Marco', 'Marcos Smith')" % TM) is False, "first-name and full-name roster entries")

print("== toggles")
check(m.eval("(%s:SetOn('t1', true))" % TM) is None, "Marco (team leader, not an officer) can't change his team")
check(a.eval("(%s:SetOn('t1', true))" % TM) is not None, "an officer turns Team Marco ON")
net.pump(10)
check(team(a, 1, "on") is True and team(p, 1, "on") is True, "toggle syncs to the guild")
check(m.eval("(%s:SetOn('t3', true))" % TM) is None, "Marco cannot toggle Team Somburz")
check(p.eval("(%s:SetOn('t1', false))" % TM) is None and team(p, 1, "on") is True, "a team member cannot toggle their team")
check(a.eval("(%s:SetOn('t3', true))" % TM) is not None, "an officer can toggle any team")
net.pump(10)
check(team(m, 3, "on") is True and team(m, 1, "on") is True and team(m, 2, "on") is False and team(m, 4, "on") is False,
      "each toggle is independent")

print("== invites from guild chat")
clear()
say("Team Marco", "Shifty-Smith")
net.pump(5)
check(invites(m) == ["Shifty-Smith"], "Marco's addon invites Shifty, who has no addon (%s)" % invites(m))
check(invites(a) == [] and invites(p) == [], "nobody else invites")
check(any("Invited Shifty Smith to Team Marco" in l for l in m.chat()), "Marco is told")
clear()
say("Team Marco", "Shifty-Smith")
say("team marco!", "Shifty-Smith")
net.pump(5)
check(invites(m) == [], "asking again right away sends no second invite")
clear()
say("Team Marcos", "Echo-Smith"); say("I love Team Marco", "Echo-Smith"); say("Team", "Echo-Smith")
check(invites(m) == [], "other messages are ignored")
say("Team Marco", "Marco-Smith")
check(invites(m) == [], "the leader typing it does nothing")

print("== off / already in / full / not leader")
a.run("%s:SetOn('t1', false)" % TM); net.pump(10)
m.advance(40); clear()
say("Team Marco", "Pez-Smith"); net.pump(5)
check(invites(m) == [], "OFF: no invite")
check(any("invites are turned off" in l for l in p.chat()), "requester with AGGRESSION is told the team is off")
check(any("its invites are OFF" in l for l in m.chat()), "leader sees the request was refused")
a.run("%s:SetOn('t1', true)" % TM); net.pump(10)
m.advance(40); clear()
m.run("__inGroup = true __player.raid = true __group = { raid1 = { name = 'Marco', last = 'Smith' }, raid2 = { name = 'Echo', last = 'Smith' } }")
m.fire("GROUP_ROSTER_UPDATE"); m.advance(1)
say("Team Marco", "Echo-Smith"); net.pump(3)
check(invites(m) == [], "already in the raid: no invite")
check(any("already in your group" in l for l in m.chat()), "leader told the player is already in")
m.run("__group = {} for i = 1, 10 do __group['raid' .. i] = { name = 'P' .. i, last = 'Smith' } end")
m.fire("GROUP_ROSTER_UPDATE"); m.advance(40); clear()
say("Team Marco", "Foxtrot-Smith"); net.pump(3)
check(invites(m) == [] and any("raid is full (10/10)" in l for l in m.chat()), "full raid: no invite, leader told")
m.run("__group = { party1 = { name = 'Echo', last = 'Smith' } } __player.raid = false UnitIsGroupLeader = function() return false end")
m.fire("GROUP_ROSTER_UPDATE"); m.advance(40); clear()
say("Team Marco", "Foxtrot-Smith"); net.pump(3)
check(invites(m) == [] and any("not the leader or an assistant" in l for l in m.chat()), "not group leader: no invite, leader told")
m.run("UnitIsGroupLeader = function(u) return u == 'player' and __inGroup end")
m.advance(40); clear()
say("Team Marco", "Foxtrot-Smith"); net.pump(3)
check(invites(m) == ["Foxtrot-Smith"] and m.eval("__converted") == 1, "party is turned into a raid, then the invite goes out")
m.run("__inGroup = false __player.raid = false __group = {}"); m.fire("GROUP_ROSTER_UPDATE"); m.advance(2)
m.run("%s.activeTeam = 't1' __inGroup = true __group = { party1 = { name = 'Golf', last = 'Smith' } }" % TM)
m.fire("GROUP_ROSTER_UPDATE"); m.advance(2)
check(m.eval("__converted") == 2, "the first player to join turns the party into a raid")
m.run("__inGroup = false __player.raid = false __group = {}"); m.fire("GROUP_ROSTER_UPDATE"); m.advance(40)
clear()
say("Team Marco", "Echo-Smith"); m.fire("CHAT_MSG_SYSTEM", "Echo-Smith is already in a group."); net.pump(3)
check(invites(m) == ["Echo-Smith"] and any("already in another group" in l for l in m.chat()), "invite refused by the game (in another group): leader told")
m.advance(40)

print("== leader and assistant never both invite")
a.run("local t = %s:Team('t1') t.assists = { 'Alpha' } %s:Save(t)" % (TM, TM)); net.pump(10)
check(a.eval("table.concat(%s:Team('t1').assists, ',')" % TM) == "Alpha", "assistant saved and synced")
check(a.eval("table.concat(%s:Candidates(%s:Team('t1')), ',')" % (TM, TM)) == "Marco Smith,Alpha Smith", "leader first, then assistant")
for c in (a, m, p): c.advance(40)
clear()
say("Team Marco", "Golf-Smith"); net.pump(4)
for c in (a, m, p): c.advance(5)
net.pump(4)
check(invites(m) == ["Golf-Smith"] and invites(a) == [], "only the leader invites while online (%s / %s)" % (invites(m), invites(a)))
# Marco logs off: the assistant takes over
for c in (a, p):
    c.run("for i, r in ipairs(__roster) do if r.name == 'Marco' then r.online = false end end AGGRESSION_API.Comm.peers['Marco Smith'] = nil")
    c.fire("GUILD_ROSTER_UPDATE"); c.advance(40)
clear()
say("Team Marco", "Golf-Smith", clients=(a, p)); a.advance(5)
check(invites(a) == ["Golf-Smith"], "assistant invites when the leader is offline (%s)" % invites(a))
for c in (a, p):
    c.run("for i, r in ipairs(__roster) do if r.name == 'Marco' then r.online = true end end"); c.fire("GUILD_ROSTER_UPDATE")
net.pump(20)

print("== settings")
a.run("%s:EditDialog('t2')" % TM)
F = "AGGRESSION_API.UI.lastForm"
a.run(F + '.widgets.name:SetValue("Team Marco")')
a.run("%s.submit:GetScript('OnClick')(%s.submit)" % (F, F))
check(a.eval(F + ":IsShown()") is True and "already uses" in a.eval(F + ".error:GetText()"), "two teams can't share a name")
a.run(F + '.widgets.name:SetValue("123")')
a.run("%s.submit:GetScript('OnClick')(%s.submit)" % (F, F))
check("longer team name" in a.eval(F + ".error:GetText()"), "a team can't be called 123 (the summon word)")
a.run(F + '.widgets.name:SetValue("Team Rah Night")')
a.run("%s.submit:GetScript('OnClick')(%s.submit)" % (F, F))
net.pump(10)
check(team(m, 2, "name") == "Team Rah Night", "officer renamed a team; synced")
check(m.eval("%s:FindByName('team rah night') ~= nil" % TM) is True, "the new name is what players type")
check(p.eval("(%s:Save(%s:Team('t2')))" % (TM, TM)) is None, "ordinary members can't edit teams")

print("== page (raid-window style, drag and drop)")
for c in (a, m, p):
    c.run('AGGRESSION_API.UI:ShowPage("teams")')
check(a.eval("AGGRESSION_API.UI.current") == "teams" and m.eval("AGGRESSION_API.UI.current") == "members" and p.eval("AGGRESSION_API.UI.current") == "members",
      "only officers can open Raid Teams")
check(a.eval("(function() for _, t in ipairs(AGGRESSION_API.UI.main.tabs) do if t.key == 'officer' then return t:IsShown() end end end)()") is True
      and m.eval("(function() for _, t in ipairs(AGGRESSION_API.UI.main.tabs) do if t.key == 'officer' then return t:IsShown() end end end)()") is False,
      "the Raid Teams tab is hidden from non-officers")
check(m.eval("AGGRESSION_API.UI.main.tabs[3]:IsShown()") is True, "the Raid tab is still there for them")
P = TM + ".page"
check([a.eval(P + ".tabs.buttons[%d]:GetText()" % i) for i in range(1, 5)][1] == "Team Rah Night", "one tab per team")
check("ON" in a.eval(P + ".tabs.buttons[1]:GetText()"), "tab shows when a team is ON")
check("ON" in a.eval(P + ".toggle.label:GetText()"), "toggle shows ON")
check("Marco" in a.eval(P + ".leader:GetText()"), "leader line (%s)" % a.eval(P + ".leader:GetText()"))
check(a.eval("#%s.slots" % P) == 10, "Group 1 and Group 2, five slots each")
check(a.eval(P + ".slots[1].name:GetText()") == "Shifty Smith" and a.eval(P + ".slots[1].info:GetText()").endswith("Rogue"), "slot shows name, level and class (%s / %s)" % (a.eval(P + ".slots[1].name:GetText()"), a.eval(P + ".slots[1].info:GetText()")))
check(a.eval(P + ".slots[3].crown:IsShown()") is True and a.eval(P + ".slots[1].crown:IsShown()") is False, "leader has the crown")
check("not in guild" in a.eval(P + ".slots[2].info:GetText()"), "names not in the guild are flagged (Jaylen)")
names = [a.eval("%s.list.data[%d].name" % (P, i)) for i in range(1, a.eval("#%s.list.data" % P) + 1)]
check("Golf Smith" in names and "Rah Smith" not in names, "list = online guild members (%s)" % names)
check(a.eval("(function() for _, r in ipairs(%s.list.data) do if r.name == 'Shifty Smith' then return r.team end end end)()" % P) == "Marco", "list shows each member's team")
# drag Golf from the list onto Group 2 slot 5 (BT)
a.run("%s:StartDrag('Golf Smith') %s.slots[10].IsMouseOver = function() return true end %s:EndDrag() %s.slots[10].IsMouseOver = nil" % (TM, P, TM, P))
net.pump(6)
check(a.eval("%s:Team('t1').g2[5]" % TM) == "Golf Smith" and m.eval("%s:Team('t1').g2[5]" % TM) == "Golf Smith", "dragging from the list fills the slot; synced")
check(a.eval(P + ".ghost") is None and (a.eval(TM + ".ghost") is None or a.eval(TM + ".ghost:IsShown()") is False), "drag image goes away")
# drag Shifty (G1 slot 1) onto Golf (G2 slot 5): they swap
a.run("%s:StartDrag('Shifty', 1, 1) %s.slots[10].IsMouseOver = function() return true end %s:EndDrag() %s.slots[10].IsMouseOver = nil" % (TM, P, TM, P))
check(a.eval("%s:Team('t1').g2[5]" % TM) == "Shifty Smith" and a.eval("%s:Team('t1').g1[1]" % TM) == "Golf Smith", "dragging onto someone swaps them")
# drag Shifty back to the list: removed
a.run("%s:StartDrag('Shifty Smith', 2, 5) %s.list.IsMouseOver = function() return true end %s:EndDrag() %s.list.IsMouseOver = nil" % (TM, P, TM, P))
check(a.eval("%s:Team('t1').g2[5]" % TM) == "", "dragging a player back to the list removes them")
# click-to-place
a.run("%s.list.selected = { name = 'Echo Smith' } local s = %s.slots[10] s:GetScript('OnClick')(s, 'LeftButton')" % (P, P))
check(a.eval("%s:Team('t1').g2[5]" % TM) == "Echo Smith", "click a member, then click a slot")
a.run("%s:SetLeader('t1', 'Echo Smith')" % TM)
check(a.eval("%s:Team('t1').leader" % TM) == "Echo Smith", "make leader")
a.run("%s:SetLeader('t1', 'Marco Smith')" % TM)
# a member without rights can't change rosters
p.run("%s:Place('t1', 'Golf Smith', 2, 4)" % TM)
net.pump(6)
check(p.eval("%s:Team('t1').g2[4]" % TM) == "Greboso", "members without rights can't change the roster")
check(a.eval(P + ".last:GetText()") != "", "last action shown (%s)" % a.eval(P + ".last:GetText()"))

print("== Attune addon messages (Alpha has no Attune installed)")
AT = "AGGRESSION_API.modules.attunements"
check(a.eval("Attune_DB") is None, "Alpha does not have the Attune addon")
a.run(AT + ".lastSurvey = nil")
a.drain_outbox()
check(a.eval(AT + ":AttuneSurvey(true)") is True, "survey sent")
out = [x for x in a.drain_outbox() if x["prefix"] == "Attune_Channel"]
check(out and out[0]["text"] == "SILENTSURVEY" and out[0]["dist"] == "GUILD", "Attune's own silent guild survey (%s)" % out)
check(a.eval(AT + ":AttuneSurvey()") is False, "not repeated right away")
def att(text, dist, sender): a.fire("CHAT_MSG_ADDON", "Attune_Channel", text, dist, sender)
# Echo: full reply, Onyxia done
att("Echo Smith|TOON|female|PRIEST|Human|60|0|Test Guild|16001-51|None|None", "WHISPER", "Echo-Smith")
att("Echo Smith|DONE|40-270", "WHISPER", "Echo-Smith")
att("Echo Smith|DONE|12-3", "WHISPER", "Echo-Smith")
att("Echo Smith|OVER", "WHISPER", "Echo-Smith")
# Foxtrot: reply cut off before OVER
att("Foxtrot Smith|TOON|male|DRUID|NightElf|60|0|Test Guild|16001-51|None|None", "WHISPER", "Foxtrot-Smith")
att("Foxtrot Smith|DONE|12-3", "WHISPER", "Foxtrot-Smith")
# Golf: pushed a newly completed step to the guild
att("Golf Smith|SILENTDONE|50-70", "GUILD", "Golf-Smith")
# Spoof: Pez claims a step for Echo
att("Echo Smith|DONE|60-90", "WHISPER", "Pez-Smith")
att("Echo Smith|SILENTDONE|60-90", "GUILD", "Pez-Smith")
a.advance(3)
st = lambda who, raid: a.eval("(function() for _, r in ipairs(%s:Rows()) do if r.name == '%s' then local s = r.raids['%s'] return s.state end end end)()" % (AT, who, raid))
check(st("Echo Smith", "ony") == "done", "Echo (Attune only) shows Attuned for Onyxia")
check(st("Echo Smith", "bwl") == "progress" and st("Echo Smith", "naxx") == "progress", "full reply without BWL/Naxx final step = Not Attuned")
check(st("Echo Smith", "mc") == "unknown", "MC stays Unknown (Attune doesn't track it on Forever)")
check(st("Echo Smith", "naxx") != "done", "nobody else can send steps for Echo")
check(st("Foxtrot Smith", "ony") == "unknown" and st("Foxtrot Smith", "bwl") == "unknown", "incomplete reply stays Unknown, not Not Attuned")
check(st("Golf Smith", "bwl") == "done" and st("Golf Smith", "ony") == "unknown", "pushed step marks BWL Attuned, the rest stays Unknown")
check(st("Shifty Smith", "ony") == "unknown", "no data = Unknown")
a.run('AGGRESSION_API.UI:ShowPage("attunements")')
AP = AT + ".page"
a.run(AP + ".raidTable:Render()")
texts = a.eval("""(function() local t = %s.raidTable for j = 1, t.visible do local r = t.rows[j] if r.data and r.data.name == 'Echo Smith' then
    return r.cells[3]:GetText() .. '|' .. r.cells[4]:GetText() .. '|' .. r.cells[5]:GetText() .. '|' .. r.cells[6]:GetText() end end end)()""" % AP)
check(texts == "Attuned|Unknown|Unknown|Unknown", "Echo's row: Attuned, lockouts Unknown, never checked (%s)" % texts)
check("2 guild members with the Attune addon" in a.eval("table.concat(%s.sourceLines, ' ')" % AP),
      "page counts Attune users (%s)" % a.eval("table.concat(%s.sourceLines, ' ')" % AP))
check(a.eval("AGGRESSION_API.Sync:Get('attheard', 'Echo Smith').complete") is True, "kept in saved data per guild")
check(a.eval("AGGRESSION_API.Sync:Get('attheard', 'Echo Smith').done['12-3']") is None, "only steps AGGRESSION uses are kept")
net.pump(10)
st_m = lambda who, raid: m.eval("(function() for _, r in ipairs(%s:Rows()) do if r.name == '%s' then return r.raids['%s'].state end end end)()" % (AT, who, raid))
check(st_m("Echo Smith", "ony") == "done" and st_m("Echo Smith", "bwl") == "progress" and st_m("Golf Smith", "bwl") == "done",
      "what Alpha heard is shared with other AGGRESSION users (Marco never surveyed)")
check(st_m("Foxtrot Smith", "ony") == "unknown", "unfinished replies are not shared as Not Attuned")
a.drain_outbox()
att("Echo Smith|TOON|female|PRIEST|Human|60|0|Test Guild|16001-51|None|None", "WHISPER", "Echo-Smith")
att("Echo Smith|DONE|40-270", "WHISPER", "Echo-Smith")
att("Echo Smith|OVER", "WHISPER", "Echo-Smith")
a.advance(3)
check(not [x for x in a.drain_outbox() if x["prefix"].startswith("AGG")], "hearing the same data again sends nothing")
att("Echo Smith|SILENTDONE|50-70", "GUILD", "Echo-Smith"); a.advance(3); net.pump(10)
check(st_m("Echo Smith", "bwl") == "done" and st_m("Echo Smith", "ony") == "done", "a newly completed step is added and shared, nothing lost")
att("Zed Smith|SILENTDONE|50-70", "GUILD", "Zed-Smith")
check(a.eval("AGGRESSION_API.Sync:Get('attheard', 'Zed Smith')") is None, "non-guild players are ignored")
# only one AGGRESSION user surveys on its own (the lowest name online)
for c in (a, m, p): c.run(AT + ".lastSurvey = nil"); c.drain_outbox()
for c in (a, m, p): c.run(AT + ":AttuneSurvey()")
sent = [c.name for c in (a, m, p) if [x for x in c.drain_outbox() if x["prefix"] == "Attune_Channel"]]
check(sent == ["Alpha"], "only one AGGRESSION user surveys automatically (%s)" % sent)
check(not errs(a) and not errs(m) and not errs(p), "no errors %s" % (errs(a) + errs(m) + errs(p))[:3])

print("== one team per player")
a.run("%s:Place('t3', 'Golf Smith', 1, 2)" % TM)
check(a.eval("%s:Team('t3').g1[2]" % TM) == "Golf Smith" and a.eval("%s:SlotOf(%s:Team('t1'), 'Golf Smith')" % (TM, TM)) is None,
      "moving Golf to Team Somburz takes him off Team Marco")
check(a.eval("%s:TeamsOf('Golf Smith')" % TM) == "Somburz", "list shows only the new team (%s)" % a.eval("%s:TeamsOf('Golf Smith')" % TM))
a.run("%s:Place('t1', 'Golf Smith', 1, 1)" % TM); net.pump(6)
a.run("local t = %s:Team('t3') t.g2[1] = 'Shifty' %s:Save(t)" % (TM, TM))
a.run("%s:Place('t2', 'Shifty Smith', 2, 1)" % TM)
check(a.eval("%s:Team('t3').g2[1]" % TM) == "", "a sheet entry that is clearly that player (Shifty) is cleared too")
a.run("local t = %s:Team('t3') t.g2[2] = 'Rah' %s:Save(t)" % (TM, TM))
check(a.eval("%s:TeamsOf('Rah Smith')" % TM) == "Somburz", "unique first-name entries count (%s)" % a.eval("%s:TeamsOf('Rah Smith')" % TM))
a.run("__roster[#__roster + 1] = { name = 'Rah', last = 'Teacup', class = 'MAGE', rank = 4, online = true }")
a.fire("GUILD_ROSTER_UPDATE"); a.advance(3)
check(a.eval("%s:TeamsOf('Rah Smith')" % TM) == "", "an entry that could be two members isn't shown as anyone's team (%s)" % a.eval("%s:TeamsOf('Rah Smith')" % TM))
check(a.eval("%s:TeamsOf('Golf Smith')" % TM) == "Marco", "and back")

print("== joining players go to their group")
def subs(c): return c.eval("(function() local t = {} for i = 1, 40 do local u = __group['raid' .. i] if u then t[#t+1] = u.name .. '=' .. (u.subgroup or 1) end end return table.concat(t, ',') end)()")
def settle(c):
    for _ in range(12):
        c.fire("GROUP_ROSTER_UPDATE"); c.advance(1.5)
m.run("""__inGroup = true __player.raid = true
__group = { raid1 = { name = 'Marco', last = 'Smith', subgroup = 1 }, raid2 = { name = 'Echo', last = 'Smith', subgroup = 1 },
            raid3 = { name = 'Golf', last = 'Smith', subgroup = 2 }, raid4 = { name = 'Stranger', last = 'Smith', subgroup = 2 } }""")
m.run("%s.activeTeam = 't1'" % TM)
settle(m)
check(subs(m) == "Marco=1,Echo=1,Golf=2,Stranger=2", "a raid leader without officer rank moves nobody (%s)" % subs(m))
check(not m.errors(), "and gets no errors")
# Marco is promoted to officer.
m.ns.Perm.IsOfficer = lambda *a: True
settle(m)
check(m.eval("%s:Team('t1').arrange" % TM) is False, "moving players is off by default")
check(subs(m) == "Marco=1,Echo=1,Golf=2,Stranger=2", "so even an officer moves nobody (%s)" % subs(m))
m.run("local t = %s:Team('t1') t.arrange = true %s:Save(t)" % (TM, TM))
check(m.eval("%s:Team('t1').arrange" % TM) is True, "the option is saved")
settle(m)
check(subs(m) == "Marco=1,Echo=2,Golf=1,Stranger=2", "Echo (Group 2) and Golf (Group 1) are moved to their groups (%s)" % subs(m))
m.run("""__group = { raid1 = { name = 'Marco', last = 'Smith', subgroup = 1 }, raid2 = { name = 'Echo', last = 'Smith', subgroup = 1 } }
for i = 3, 7 do __group['raid' .. i] = { name = 'Extra' .. i, last = 'Smith', subgroup = 2 } end""")
settle(m)
check(subs(m).startswith("Marco=1,Echo=2,Extra3=1"), "full group: swapped with someone who isn't on that group (%s)" % subs(m))
m.run("__combat = true __group.raid2.subgroup = 1")
settle(m)
check("Echo=1" in subs(m), "nothing is moved in combat")
m.run("__combat = false"); m.fire("PLAYER_REGEN_ENABLED"); settle(m)
check("Echo=2" in subs(m), "moved after combat")
m.run("""__group = { raid1 = { name = 'Marco', last = 'Smith', subgroup = 1 }, raid2 = { name = 'Echo', last = 'Smith', subgroup = 1 },
            raid3 = { name = 'Golf', last = 'Smith', subgroup = 3 } }
for i = 4, 20 do __group['raid' .. i] = { name = 'Big' .. i, last = 'Smith', subgroup = 2 + (i % 3) } end""")
settle(m)
check(subs(m).startswith("Marco=1,Echo=1,Golf=3"), "a 20-man raid is never rearranged (%s)" % subs(m)[:40])
for i in range(21, 41): m.run("__group['raid%d'] = { name = 'Huge%d', last = 'Smith', subgroup = 5 }" % (i, i))
settle(m)
check(subs(m).startswith("Marco=1,Echo=1,Golf=3"), "nor a 40-man raid")
m.run("__inGroup = false __player.raid = false __group = {}"); m.fire("GROUP_ROSTER_UPDATE"); m.advance(2)
check(m.eval(TM + ".activeTeam") is None, "leaving the group forgets the team")

print("== damaged messages")
p.drain_outbox()
p.run("""__calls = 0 local orig = C_ChatInfo.SendAddonMessage
C_ChatInfo.SendAddonMessage = function(...) __calls = __calls + 1 if __calls == 2 then return 99 end return orig(...) end
AGGRESSION_API.Comm:Send('PING', { x = string.rep('a', 900) }, 'GUILD')""")
p.advance(10)
sent = p.drain_outbox()
check(len(sent) == 1 and sent[0]["text"][0] == "F", "a lost part stops the rest of that message being sent (%d parts went out)" % len(sent))
p.run("AGGRESSION_API.Comm:Send('PING', { x = 'b' }, 'GUILD')"); p.advance(3)
check(len(p.drain_outbox()) == 1, "later messages still go out")
check(not errs(p), "no errors")

print("%d failure(s)" % len(FAILS))
