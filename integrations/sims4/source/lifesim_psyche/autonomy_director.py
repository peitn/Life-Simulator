# -*- coding: utf-8 -*-
"""Controlled, opt-in autonomous social decision model.

Unlike a raw random event generator, this layer weighs each character's
actual stored private traits, current feelings, relationship history and
directed memory. It NEVER creates an in-game action by itself: the
game adapter must explicitly queue a verified, configured, allowed tuning.

No coercion, adult-intimacy action, self-injury, or forced gameplay. Uses
soft probabilistic choices and per-pair cooldown so the native Sims
autonomy remains the default when no safe candidate exists.
"""
from __future__ import division
import hashlib
import random

SAFE_ACTIONS = ("chat", "listen", "clarify", "confide", "support")
PASSIVE_ACTIONS = ("avoid",)
ALL_SCORED_ACTIONS = SAFE_ACTIONS + PASSIVE_ACTIONS + ("argue",)
MIN_SCORE = 0.18
PER_PAIR_COOLDOWN = 35.0
GLOBAL_COOLDOWN = 12.0


class PsychologicalAutonomy(object):
    """A bounded per-Sim action proposer. Does not mutate core on selection."""

    def __init__(self, core):
        self.core = core
        self._last_pair = {}
        self._last_actor = {}
        self._nonce = 0

    def evaluate(self, actor_id, target_id, available=SAFE_ACTIONS,
                 include_conflict=False, forced_panic=False):
        """Return weighted, inspectable suggestions with independent causes."""
        actor_id, target_id = str(actor_id), str(target_id)
        if not actor_id or not target_id or actor_id == target_id:
            return {}
        opts = tuple(x for x in available if x in SAFE_ACTIONS)
        if include_conflict and "argue" in available:
            opts += ("argue",)
        p = self.core.person(actor_id)
        r = self.core.social_scores(actor_id, target_id)
        if forced_panic or p["crisis"]["panic"]["active"]:
            # No forced conversation during acute panic.
            return {}
        if p["crisis"]["distress"]["needs_support"]:
            # High distress shifts priorities towards safe supportive connection.
            for k in ("support", "listen", "confide"):
                r[k] = min(0.98, r.get(k, 0.0) + 0.16)
            r["argue"] = 0.0
        # Directed emotions and past memories are already included in
        # social_scores / relationships; avoid a second unbounded multiplier.
        return {k: max(0.0, min(1.0, r[k])) for k in opts if k in r}

    def choose(self, actor_id, target_id, available=SAFE_ACTIONS,
               sim_minutes=0.0, include_conflict=False, chance=0.60):
        """Return (kind, rationale) or (None, reason); no actual game action."""
        from .core import numeric, key
        actor_id, target_id = key(actor_id), key(target_id)
        now = numeric(sim_minutes, 0, 1.0e10)
        chance = numeric(chance, 0, 1)
        if actor_id == target_id:
            return None, "self-target"
        if (now - self._last_actor.get(actor_id, -1e10) < GLOBAL_COOLDOWN or
                now - self._last_pair.get((actor_id, target_id), -1e10) <
                PER_PAIR_COOLDOWN):
            return None, "cooldown"
        options = self.evaluate(actor_id, target_id, available,
                                include_conflict)
        filtered = {k: v for k, v in options.items() if v >= MIN_SCORE}
        if not filtered:
            return None, "no-safe-choice"
        self._nonce += 1
        token = ("%s:%s:%d:%d" % (actor_id, target_id, int(now * 1000),
                                   self._nonce)).encode("utf-8")
        rng = random.Random(int(hashlib.sha256(token).hexdigest()[:15], 16))
        if rng.random() > chance:
            return None, "native-autonomy"
        total = sum(filtered.values())
        draw = rng.random() * total
        selected = None
        for action in sorted(filtered):
            draw -= filtered[action]
            if draw <= 0:
                selected = action
                break
        if selected is None:
            selected = sorted(filtered)[-1]
        self._last_actor[actor_id] = now
        self._last_pair[(actor_id, target_id)] = now
        return selected, "psychological-score:%.3f" % filtered[selected]

    def status(self):
        return {"pair_cooldowns": len(self._last_pair),
                "actor_cooldowns": len(self._last_actor)}
