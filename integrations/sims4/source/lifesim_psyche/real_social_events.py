# -*- coding: utf-8 -*-
"""Safe social-event ingestion boundary.

This is a *gameplay adapter*, NOT a hooked Sims4 interaction callback yet.
Only an external TS4 integration that confirms a completed real interaction
may pass verified=True. Prevents invented events and duplicate processing.
"""
from collections import deque

EVENT_MAP = {
    "friendly_chat": "chat",
    "shared_activity": "shared",
    "argument": "argue",
    "insult": "insulted",
    "rejection": "rejection_real",
    "comfort": "helped",
    "confide": "confided",
    "apology": "apology_accepted",
    "active_listen": "active_listening",
    "clarification": "clarified",
    "perspective_taking": "perspective_taken",
    "misunderstanding": "misunderstanding",
}
MAX_HANDLED = 512


class VerifiedSocialEventBridge(object):
    """One event per successful genuine Sims4 interaction completion."""

    def __init__(self, core):
        self.core = core
        self._seen = set()
        self._order = deque()

    def completed(self, actor_id, target_id, kind, event_token,
                  verified=False):
        if not verified:
            return False
        if kind not in EVENT_MAP or actor_id == target_id:
            return False
        token = str(event_token)
        if not token or len(token) > 128 or token in self._seen:
            return False
        # Validate IDs against core's whitelist before mutating.
        from .core import key
        key(actor_id)
        key(target_id)
        self.core.event(actor_id, EVENT_MAP[kind], target_id)
        self._seen.add(token)
        self._order.append(token)
        if len(self._order) > MAX_HANDLED:
            self._seen.remove(self._order.popleft())
        return True
