"""run_all.ps1 runs modules/*/tests/test_*.py; the simulator's tests live in firmware/sim (SPEC)."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "firmware" / "sim"))

from test_sim import SimulatorScans  # noqa: E402,F401
