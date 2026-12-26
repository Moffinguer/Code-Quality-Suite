"""Stand-in for the quality gate: fails when a given file holds the failure marker."""

import sys
from pathlib import Path

bad = [name for name in sys.argv[1:] if "SIMULATED_FAIL" in Path(name).read_text("utf-8")]
for name in bad:
    print(f"{name}: simulated finding")
sys.exit(1 if bad else 0)
