local _, ns = ...
-- One command opens and closes the window: /agg (live) or /aggr (test copy).
if ns.TEST then
    SLASH_AGGRESSIONTEST1 = "/aggr"
    SlashCmdList.AGGRESSIONTEST = function() ns.UI:Toggle() end
else
    SLASH_AGGRESSION1 = "/agg"
    SlashCmdList.AGGRESSION = function() ns.UI:Toggle() end
end
