"""Build the side-by-side test copy AGGRESSION_Test (/aggr) from the AGGRESSION source."""
import os, shutil, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "AGGRESSION")
DST = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "build", "AGGRESSION_Test")
shutil.rmtree(DST, ignore_errors=True)
shutil.copytree(SRC, DST)
toc = open(os.path.join(DST, "AGGRESSION.toc"), encoding="utf-8").read()
os.remove(os.path.join(DST, "AGGRESSION.toc"))
toc = (toc.replace("## Title: AGGRESSION", "## Title: AGGRESSION |cffff5050TEST|r")
          .replace("## SavedVariables: AggressionDB", "## SavedVariables: AggressionTestDB")
          .replace("## OptionalDeps: Attune", "## OptionalDeps: Attune, AGGRESSION")
          .replace("Interface\\AddOns\\AGGRESSION\\Media", "Interface\\AddOns\\AGGRESSION_Test\\Media")
          .replace("Aggression_OnCompartment", "AggressionTest_OnCompartment")
          .replace("## Notes: ", "## Notes: TEST BUILD (/aggr). "))
assert "AggressionTestDB" in toc and "AggressionTest_OnCompartmentClick" in toc
open(os.path.join(DST, "AGGRESSION_Test.toc"), "w", encoding="utf-8").write(toc)
print("built", DST)
