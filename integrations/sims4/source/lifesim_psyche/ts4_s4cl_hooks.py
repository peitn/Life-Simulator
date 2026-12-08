# -*- coding: utf-8 -*-
"""Optional *actual* Sims4CommunityLibrary outcome hook.

References (verify on installed version):
https://sims4communitylibrarywiki.readthedocs.io/en/latest/sims4communitylib.events.interaction.events.html
https://sims4communitylibrarywiki.readthedocs.io/en/latest/sims4communitylib.utils.sims.html

S4CL is NOT redistributed. If absent/incompatible, the psychology mod loads
without crashing or altering game behavior. No arbitrary Tuning IDs guessed.
"""
import traceback
import time

S4CL_AVAILABLE = False
S4CL_ERROR = ""
_queue = None

try:
    from sims4communitylib.events.event_handling.common_event_registry import CommonEventRegistry
    from sims4communitylib.events.interaction.events.interaction_outcome import S4CLInteractionOutcomeEvent
    from sims4communitylib.utils.sims.common_sim_interaction_utils import CommonSimInteractionUtils
    S4CL_AVAILABLE = True
except (ImportError, AttributeError) as err:
    S4CL_ERROR = str(err)

def _game_minutes(live):
    """Use S4CL's documented clock if available; fallback monotonically.

    No fixed guess at TS4 internal DateAndTime tick units.
    """
    try:
        from sims4communitylib.utils.time.common_time_utils import CommonTimeUtils
    except ImportError:
        try:
            from sims4communitylib.utils.time import CommonTimeUtils
        except ImportError:
            CommonTimeUtils = None
    if CommonTimeUtils is not None:
        try:
            day = CommonTimeUtils.get_total_days()
            minute = CommonTimeUtils.get_total_minutes()
            return live.normalized_clock(day, minute)
        except (ValueError, TypeError, AttributeError):
            pass
    return time.monotonic() / 60.0


if S4CL_AVAILABLE:
    def safe_queue_super(sim_info, tuning_id, target):
        if sim_info is None or target is None:
            return False
        # Uses real documented S4CL operation; only explicitly configured
        # non-harmful Super Interaction IDs are allowed by the caller.
        result = CommonSimInteractionUtils.queue_super_interaction(
            sim_info, tuning_id, target=target, skip_if_running=True)
        return bool(result)

    @CommonEventRegistry.handle_events("LifeSimPsychologyAlpha")
    def life_sim_verified_outcome(event_data: S4CLInteractionOutcomeEvent) -> bool:
        """Runs only when real S4CL dispatches a completed interaction."""
        try:
            from . import ts4_commands
            live = ts4_commands._LIVE
            if live is not None:
                live.completed_outcome(event_data, sim_minutes=_game_minutes(live))
        except Exception:
            # Never break / cancel a vanilla completed interaction.
            traceback.print_exc()
        return True


def connect_live(live):
    """Inject the actual S4CL action queue into enabled autonomous follow-ups."""
    if live is None:
        return False
    if S4CL_AVAILABLE:
        live.queue_callback = safe_queue_super
        return True
    live.last_error = ("Sims4CommunityLibrary not installed or has changed: "
                       + S4CL_ERROR)
    return False