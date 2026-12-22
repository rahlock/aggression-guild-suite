# Troubleshooting

**The window does not open.** Make sure the folder is `Interface\AddOns\AGGRESSION`
(not nested twice) and that AGGRESSION is enabled on the character select AddOns list.

**Other members' data is missing.** Data arrives from guild members who are online with
AGGRESSION. Use **Options > Sync now**. Members without the addon show as *Unknown*.

**Attunements show Unknown for someone who uses Attune.** Their Attune addon only answers
while they are online. Press **Refresh** on Guild > Progression while they're online (at most once
a minute) and give it a few seconds. Data that arrives is kept, so they stay known after logging off.

**Nobody gets a team invite.** That team's toggle must be ON, and its leader (or an assistant)
must be online with AGGRESSION. The leader's name on the team card must match their character:
the card shows "not found in the guild" when it doesn't. Use **Edit** to fix it.

**Professions list "Unknown".** That member has not opened a profession window with
AGGRESSION installed yet. An officer can enter them with **Set Professions**.

**Materials say "not known yet".** Nobody in the guild has opened the profession window
for that recipe with this version. Once a crafter does, materials appear for everyone.

**Errors.** Turn on *Debug messages in chat* in Options, `/reload`, and note the message.
