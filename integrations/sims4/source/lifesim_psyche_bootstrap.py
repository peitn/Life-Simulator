# -*- coding: utf-8 -*-
"""Autoload candidate for The Sims 4 .ts4script; game-side smoke test required."""
try:
    import lifesim_psyche.ts4_commands  # noqa: F401
except Exception:
    # Import exceptions must not prevent other Sims4 mods from loading.
    import traceback
    traceback.print_exc()
