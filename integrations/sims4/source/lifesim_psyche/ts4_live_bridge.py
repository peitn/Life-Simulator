# -*- coding: utf-8 -*-
"""Opt-in The Sims 4 S4CL interaction bridge.

When installed with Sims4CommunityLibrary, a verified successful interaction
is mapped to one of our psychology events using an EXPLICIT tuning id (never
class-name/substring guessing). All writes are private to LifeSim psychology.
A safe autonomous follow-up can be QUEUED with an explicitly configured
TS4 super-interaction tuning, never a random or harmful action.

Without S4CL, verified IDs, and an opt-in switch this module is inert.
The mod's actual TS4 functionality still requires an in-game smoke test.
"""
from __future__ import division
import json
import os
from .core import key
from .real_social_events import EVENT_MAP
from .autonomy_director import PsychologicalAutonomy, SAFE_ACTIONS

CONFIG_VERSION = 1
MAX_TUNINGS = 60
DEFAULT_SETTINGS = {
    "version": CONFIG_VERSION,
    "enabled": False, "auto_followup": False,
    "outcomes": {}, "actions": {}, "chance": 0.35,
}
OUTCOME_KINDS = frozenset(EVENT_MAP)
ACTION_KINDS = frozenset(SAFE_ACTIONS)


def _tuning(value):
    """Accept only exact positive uint64 IDs; never truncate a float.

    A silently rounded game tuning could bind an unrelated native action.
    ASCII decimal strings are supported for console commands and saved JSON.
    """
    if isinstance(value, bool) or not isinstance(value, (int, str)):
        raise ValueError("A tuning ID must be an exact integer")
    if isinstance(value, str) and (
            not value or len(value) > 20 or
            any(ch < "0" or ch > "9" for ch in value)):
        raise ValueError("Tuning ID must be at most 20 ASCII decimal digits")
    number = int(value)
    if number <= 0 or number > (1 << 64) - 1:
        raise ValueError("Invalid tuning ID")
    return str(number)


def _id(obj):
    if obj is None:
        return None
    if isinstance(obj, int) and obj > 0:
        return str(obj)
    if hasattr(obj, "sim_info"):
        obj = obj.sim_info
    val = getattr(obj, "sim_id", None)
    if val is None:
        val = getattr(obj, "id", None)
    if not isinstance(val, int) or val <= 0:
        return None
    return str(val)


def _affordance_id(interaction):
    if interaction is None:
        return None
    affordance = getattr(interaction, "affordance", None)
    if affordance is None:
        affordance = getattr(interaction, "get_interaction_tuning", None)
        if callable(affordance):
            affordance = affordance()
    if affordance is None:
        return None
    value = getattr(affordance, "guid64", None)
    if value is None:
        value = getattr(affordance, "guid", None)
    if value is None:
        return None
    try:
        return _tuning(value)
    except (ValueError, TypeError, OverflowError):
        return None


class Sims4LiveBridge(object):
    def __init__(self, state_getter, outcome_getter, queue_callback=None):
        self.state_getter = state_getter
        self.outcome_getter = outcome_getter
        self.queue_callback = queue_callback
        self.settings = dict(DEFAULT_SETTINGS)
        self.settings["outcomes"] = {}
        self.settings["actions"] = {}
        self.director = PsychologicalAutonomy(state_getter())
        self.seen = []
        self.seen_set = set()
        self.event_count = 0
        self.queue_count = 0
        self.last_error = ""
        self.inspect_tunings = False
        self.recent_tunings = []
        self._last_raw_clock = None
        self._clock_offset = 0.0
        self._last_person_minute = {}

    def reset_core(self):
        self.director = PsychologicalAutonomy(self.state_getter())
        self._last_person_minute = {}

    def normalized_clock(self, day, minute):
        """Season/zone travel clock rollover never enables queue spam."""
        from .core import numeric
        raw = numeric(day, 0, 1e9) * 1440 + numeric(minute, 0, 1439)
        if self._last_raw_clock is not None and raw < self._last_raw_clock - 1:
            self._clock_offset += self._last_raw_clock + 1.0
        self._last_raw_clock = raw
        return raw + self._clock_offset

    def _advance_actor(self, actor_id, now):
        prev = self._last_person_minute.get(actor_id)
        self._last_person_minute[actor_id] = now
        if prev is not None and now > prev:
            # Bounded CPU and reaction: no huge unseen-sim time jump.
            self.state_getter().tick(actor_id, min(60.0, now - prev))

    def bind(self, group, kind, tuning_id):
        if group not in ("outcomes", "actions"):
            raise ValueError("Expected outcomes or actions")
        if kind not in (OUTCOME_KINDS if group == "outcomes" else ACTION_KINDS):
            raise ValueError("Unsupported mapped social event/action")
        if len(self.settings[group]) >= MAX_TUNINGS and kind not in self.settings[group]:
            raise ValueError("Too many tunings")
        self.settings[group][kind] = _tuning(tuning_id)
        return self.settings[group][kind]

    def unbind(self, group, kind):
        if group not in ("outcomes", "actions"):
            raise ValueError("Unsupported mapping group")
        return self.settings[group].pop(kind, None) is not None

    def turn_on(self, enabled, followup=False):
        if not isinstance(enabled, bool) or not isinstance(followup, bool):
            raise ValueError("Expected bools")
        if enabled and not self.settings["outcomes"]:
            raise ValueError("Map at least one actual game interaction first")
        if followup and not self.settings["actions"]:
            raise ValueError("Map safe autonomous action tunings first")
        self.settings["enabled"] = enabled
        self.settings["auto_followup"] = enabled and followup
        return self.status()

    def load_config(self, settings):
        if not isinstance(settings, dict) or settings.get("version") != CONFIG_VERSION:
            raise ValueError("Unknown runtime config")
        updated = dict(DEFAULT_SETTINGS)
        updated["outcomes"] = {}
        updated["actions"] = {}
        for group in ("outcomes", "actions"):
            val = settings.get(group, {})
            if not isinstance(val, dict):
                raise ValueError("Invalid mappings")
            for kind, tune in val.items():
                if kind not in (OUTCOME_KINDS if group == "outcomes" else ACTION_KINDS):
                    raise ValueError("Unknown mapped tuning")
                if len(updated[group]) >= MAX_TUNINGS:
                    raise ValueError("Too many mapped IDs")
                updated[group][kind] = _tuning(tune)
        # Loading a config NEVER automatically enables in-game autonomous
        # interactions, even if the previous session opted in.
        updated["enabled"] = False
        updated["auto_followup"] = False
        from .core import numeric
        updated["chance"] = numeric(settings.get("chance", 0.35), 0.0, 0.60)
        self.settings = updated

    def status(self):
        return {
            "enabled": self.settings["enabled"],
            "auto_followup": self.settings["auto_followup"],
            "outcome_count": len(self.settings["outcomes"]),
            "action_count": len(self.settings["actions"]),
            "observed": self.event_count,
            "queued": self.queue_count,
            "last_error": self.last_error,
            "inspect_tunings": self.inspect_tunings,
        }

    def observe(self, mode):
        if mode == "on":
            self.inspect_tunings = True
        elif mode == "off":
            self.inspect_tunings = False
        elif mode != "list":
            raise ValueError("Modes: on, off, list")
        return list(self.recent_tunings)

    def _mark_seen(self, token):
        if token in self.seen_set:
            return False
        self.seen.append(token)
        self.seen_set.add(token)
        if len(self.seen) > 1024:
            expired = self.seen.pop(0)
            self.seen_set.remove(expired)
        return True

    def _queue(self, actor_sim_info, target_sim, kind):
        if self.queue_callback is None:
            return False
        tuning = self.settings["actions"].get(kind)
        if tuning is None:
            return False
        try:
            result = self.queue_callback(actor_sim_info, int(tuning), target_sim)
            return bool(result)
        except Exception as ex:
            self.last_error = "%s: %s" % (type(ex).__name__, str(ex)[:160])
            return False

    def autonomy_for_pair(self, actor_id, target_id, actor_info, target_sim,
                          sim_minutes):
        if not (self.settings["enabled"] and self.settings["auto_followup"]):
            return None
        enabled = tuple(x for x in SAFE_ACTIONS if x in self.settings["actions"])
        kind, reason = self.director.choose(
            actor_id, target_id, available=enabled, sim_minutes=sim_minutes,
            chance=self.settings["chance"])
        if kind is None:
            return None
        if self._queue(actor_info, target_sim, kind):
            self.queue_count += 1
            return kind
        return None

    def completed_outcome(self, event, sim_minutes=0.0):
        """S4CL interaction outcome handler; fail closed on unknown game APIs."""
        if event is None:
            return False
        result = getattr(event, "is_success", None)
        if not callable(result) or not bool(result()):
            return False
        interaction = getattr(event, "interaction", None)
        tuning = _affordance_id(interaction)
        if tuning is None:
            return False
        if self.inspect_tunings and tuning not in self.recent_tunings:
            self.recent_tunings.append(tuning)
            self.recent_tunings = self.recent_tunings[-24:]
        if not self.settings["enabled"]:
            return False
        matches = [kind for kind, tune in self.settings["outcomes"].items()
                   if tune == tuning]
        if len(matches) != 1:
            return False
        actor_sim = getattr(interaction, "sim", None)
        target = getattr(interaction, "target", None)
        actor_id, target_id = _id(actor_sim), _id(target)
        if not actor_id or not target_id or actor_id == target_id:
            return False
        # Identifies same object while still in memory; never uses wall-time
        # as evidence that an action actually completed.
        token = (id(interaction), actor_id, target_id, tuning)
        if token in self.seen_set:
            return False
        if sim_minutes > 0.0:
            self._advance_actor(actor_id, sim_minutes)
        bridge = self.outcome_getter()
        if not bridge.completed(actor_id, target_id, matches[0],
                                repr(token), verified=True):
            return False
        self._mark_seen(token)
        self.event_count += 1
        actor_info = getattr(actor_sim, "sim_info", actor_sim)
        now = sim_minutes
        if now <= 0:
            now = self.state_getter().person(actor_id)["time"]
        # Never queue on no target, invalid game ID or unknown interaction.
        self.autonomy_for_pair(actor_id, target_id, actor_info, target, now)
        return True