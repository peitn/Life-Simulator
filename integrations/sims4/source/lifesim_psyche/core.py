# -*- coding: utf-8 -*-
"""Life Simulator: psychology domain kernel for The Sims 4 (Python 3.7 compatible).
NO game imports; robust, deterministic simulation designed to work in a TS4 script mod.
Not a medical or diagnostic tool. No player data is collected or transmitted.
"""
from __future__ import division

import copy
import json
import math
import pkgutil

from . import crisis_states

CATALOG = json.loads(pkgutil.get_data("lifesim_psyche", "catalog.json").decode("utf-8"))
SLIDERS = {item["path"]: item for item in CATALOG["slider_definitions"] if item["kind"] == "slider"}
BOOL_FIELDS = {item["path"]: item for item in CATALOG["slider_definitions"] if item["kind"] == "bool"}
EMOTIONS = {item["id"]: item for item in CATALOG["emotions"]}
METERS = {item["id"]: item for item in CATALOG.get("dynamic_meters", [])}
EVENTS = dict(CATALOG["emotion_events"])
EVENTS.update(CATALOG.get("added_emotion_events", {}))
MEMORY_KINDS = CATALOG["memory_kinds"]
WORLDVIEW_TOPICS = CATALOG["worldview_topics"]
WORLDVIEW_VALUES = CATALOG["worldview_values"]
COUNTERS = CATALOG["memory_counters"]
POSITIVE_EVENTS = {"chat", "shared", "confided", "helped", "apology_accepted",
                   "life_good", "activity_good", "comforted_other", "active_listening",
                   "perspective_taken", "clarified", "excited_positive"}
NEGATIVE_EVENTS = {"argue", "insulted", "dismissed", "rejection_real",
                   "misunderstanding", "apology_rejected", "friction", "panic_start"}
MEMORY_EVENT_MAP = {
    "chat": "pleasant_talk", "shared": "shared_moment",
    "argue": "grievance", "insulted": "insult", "dismissed": "trust_breach",
    "rejection_real": "rejection", "misunderstanding": "misunderstanding",
    "apology_accepted": "apology", "helped": "support",
    "confided": "support", "friction": "complaint"
}
RELATION_DELTA = {
    "chat": 2.5, "shared": 4.0, "argue": -7.0, "insulted": -8.0,
    "dismissed": -6.0, "rejection_real": -8.0, "misunderstanding": -2.0,
    "apology_accepted": 4.0, "helped": 7.0, "confided": 4.0,
    "friction": -3.0,
    **CATALOG.get("added_relation_events", {})
}
MAX_MEMORIES = 64
MAX_RELATIONS = 128
MAX_SIMS = 1024
FORMAT = 1


def clamp(value, lo, hi):
    return min(max(value, lo), hi)


def numeric(value, lo, hi):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError("Expected finite number")
    out = float(value)
    if not math.isfinite(out):
        raise ValueError("Non-finite numeric input")
    return clamp(out, float(lo), float(hi))


def key(value):
    text = str(value)
    if not text or len(text) > 96 or any(ord(c) < 32 for c in text):
        raise ValueError("Invalid stable Sim identifier")
    return text


def default_person(sim_id):
    person = {
        "sim_id": key(sim_id),
        "adult_age": None,   # Only verified adults may enable intimate simulation.
        "meters": {m: float(spec["default"]) for m, spec in METERS.items()},
        "sliders": {p: float(s["default"]) for p, s in SLIDERS.items()},
        "flags": {p: bool(s["default"]) for p, s in BOOL_FIELDS.items()},
        "emotions": {p: float(s["default"]) for p, s in EMOTIONS.items()},
        "directed_emotions": {},
        "worldview": {p: 0.0 for p in WORLDVIEW_TOPICS},
        "worldview_base": {p: 0.0 for p in WORLDVIEW_TOPICS},
        "opinion_certainty": {p: 0.5 for p in WORLDVIEW_TOPICS},
        "values": {p: 0.5 for p in WORLDVIEW_VALUES},
        "relationships": {},
        "memories": [],
        "time": 0.0,
        "memory_next_id": 1,
        "crying": False,
        "crisis": crisis_states.initial_state()
    }
    # Align worldview/values fields with actual source-of-truth schema defaults.
    for topic in WORLDVIEW_TOPICS:
        p = "personality.worldview." + topic
        if p in person["sliders"]:
            person["worldview"][topic] = person["sliders"][p]
            person["worldview_base"][topic] = person["sliders"][p]
    for val in WORLDVIEW_VALUES:
        p = "personality.values." + val
        if p in person["sliders"]:
            person["values"][val] = person["sliders"][p]
    return person


class LifeSimPsychology(object):
    """Bounded, single-authority psychological state; never writes to Sims internals.

    A future *separately validated* integration translates actual Sims events into
    this domain layer and translates suggested actions to allowed Sims interactions.
    """
    def __init__(self):
        self.people = {}

    def person(self, sim_id):
        sim_id = key(sim_id)
        if sim_id not in self.people:
            if len(self.people) >= MAX_SIMS:
                raise ValueError("Too many Sims")
            self.people[sim_id] = default_person(sim_id)
        return self.people[sim_id]

    def set_adult_age(self, sim_id, age):
        """Marks character as adult only after explicit age validation.

        Future TS4 integration MUST use real SimInfo age/age-stage, never
        blindly trust a JSON profile age for enabling gameplay.
        """
        if isinstance(age, bool) or not isinstance(age, int) or age < 18 or age > 95:
            raise ValueError("Adult character must be 18..95")
        p = self.person(sim_id)
        p["adult_age"] = age
        return age

    def _needs_adult(self, p, spec):
        if spec.get("adult_only") and p.get("adult_age") is None:
            raise ValueError("Adult-only field requires verified adult character age")

    def set_meter(self, sim_id, name, value):
        if name not in METERS:
            raise KeyError("Unknown physiological/intimate meter")
        p = self.person(sim_id)
        spec = METERS[name]
        self._needs_adult(p, spec)
        p["meters"][name] = numeric(value, spec["min"], spec["max"])
        return p["meters"][name]

    def meter(self, sim_id, name):
        if name not in METERS:
            raise KeyError("Unknown meter")
        p = self.person(sim_id)
        self._needs_adult(p, METERS[name])
        return p["meters"][name]

    def sexual_stimulus(self, sim_id, amount):
        """PRIVATE meter-only stimulus, never consent nor a gameplay action."""
        p = self.person(sim_id)
        self._needs_adult(p, METERS["sexual_arousal"])
        change = numeric(amount, -100, 100)
        return self.set_meter(sim_id, "sexual_arousal",
                              p["meters"]["sexual_arousal"] + change)

    def set_slider(self, sim_id, path, value):
        if path not in SLIDERS:
            raise KeyError("Unknown psychological slider: " + str(path))
        spec = SLIDERS[path]
        value = numeric(value, spec["min"], spec["max"])
        p = self.person(sim_id)
        self._needs_adult(p, spec)
        p["sliders"][path] = value
        if path.startswith("personality.worldview."):
            topic = path.split(".")[-1]
            p["worldview_base"][topic] = value
            p["worldview"][topic] = value
        elif path.startswith("personality.values."):
            p["values"][path.split(".")[-1]] = value
        return value

    def set_flag(self, sim_id, path, value):
        if path not in BOOL_FIELDS or not isinstance(value, bool):
            raise ValueError("Expected a known boolean psychological field")
        p = self.person(sim_id)
        self._needs_adult(p, BOOL_FIELDS[path])
        p["flags"][path] = value

    def emotion(self, sim_id, emotion):
        if emotion not in EMOTIONS:
            raise KeyError("Unknown emotion")
        return self.person(sim_id)["emotions"][emotion]

    def set_emotion(self, sim_id, emotion, value):
        if emotion not in EMOTIONS:
            raise KeyError("Unknown emotion")
        p = self.person(sim_id)
        p["emotions"][emotion] = numeric(value, 0.0, 100.0)
        self._crying(p)
        return p["emotions"][emotion]

    def _crying(self, p):
        sadness = p["emotions"]["sadness"]
        if p["crying"]:
            p["crying"] = sadness >= 55.0
        else:
            p["crying"] = sadness >= 70.0

    def relationship(self, sim_id, other_id):
        p = self.person(sim_id)
        other_id = key(other_id)
        if other_id == key(sim_id):
            raise ValueError("Self-relationship")
        if other_id not in p["relationships"]:
            if len(p["relationships"]) >= MAX_RELATIONS:
                raise ValueError("Too many relationships")
            p["relationships"][other_id] = {
                "warmth": 0.0, "trust": 0.0, "grudge": 0.0, "closeness": 0.0}
        return p["relationships"][other_id]

    def worldview_agreement(self, sim_a, sim_b, topic):
        if topic not in WORLDVIEW_TOPICS:
            raise KeyError("Unknown worldview axis")
        a = self.person(sim_a)["worldview"][topic]
        b = self.person(sim_b)["worldview"][topic]
        return clamp(1.0 - abs(a - b) * 0.5, 0.0, 1.0)

    def discuss(self, listener, speaker, topic):
        """Bounded gradual belief update; disagreements do not imply hostility."""
        if key(listener) == key(speaker) or topic not in WORLDVIEW_TOPICS:
            raise ValueError("Distinct Sims and known worldview topic required")
        p = self.person(listener)
        q = self.person(speaker)
        trust = self.relationship(listener, speaker)["trust"]
        trust_factor = clamp((trust - 30.0) / 70.0, 0.0, 1.0)
        diff = q["worldview"][topic] - p["worldview"][topic]
        certainty = p["opinion_certainty"][topic]
        bias = 1.0 if abs(diff) <= 1.0 else 0.2
        delta = 0.03 * diff * trust_factor * (1.0 - certainty) * bias
        base = p["worldview_base"][topic]
        p["worldview"][topic] = clamp(p["worldview"][topic] + delta,
                                      max(-1.0, base - 0.4), min(1.0, base + 0.4))
        if abs(diff) < 0.3:
            p["opinion_certainty"][topic] = clamp(certainty + 0.01 * trust_factor, 0.05, 0.95)
        elif abs(diff) > 1.0:
            p["opinion_certainty"][topic] = clamp(certainty - 0.005 * trust_factor, 0.05, 0.95)
        return delta

    def memory(self, sim_id, other_id, kind, severity=0.6, source="self",
               interpretation="unclear", place=""):
        """Fact, interpretation and evidence source remain distinct."""
        if kind not in MEMORY_KINDS:
            raise KeyError("Unknown social memory event")
        if source not in ("self", "witnessed", "told"):
            raise ValueError("Unknown source")
        if interpretation not in ("intended", "unclear", "accidental", "none"):
            raise ValueError("Unknown interpretation")
        p = self.person(sim_id)
        other_id = key(other_id)
        if other_id == key(sim_id):
            raise ValueError("Cannot store a social event targeting self")
        severity = numeric(severity, 0, 1)
        certainty = clamp((0.65 + 0.35 * self._slider(p, "mind.memory.precision", 0.5)) *
                          {"self": 1.0, "witnessed": 0.6, "told": 0.4}[source], 0.05, 1.0)
        weight = self._slider(p, "mind.memory.emotional_weight", 0.5)
        strength = min(0.35 + 0.65 * severity, max(0.05, severity * (0.7 + 0.55 * weight)))
        for tr in p["memories"]:
            if tr["who"] == other_id and tr["kind"] in COUNTERS.get(kind, []):
                tr["strength"] *= (1.0 - 0.5 * severity * certainty)
        for tr in p["memories"]:
            if tr["who"] == other_id and tr["kind"] == kind and tr["source"] == source:
                tr["strength"] = min(0.35 + 0.65 * max(tr["severity"], severity),
                                     max(tr["strength"], tr["strength"] + strength * (1.0 - tr["strength"]) * 0.8))
                tr["severity"] = max(tr["severity"], severity)
                tr["certainty"] = max(tr["certainty"], certainty)
                tr["time"] = p["time"]
                return tr["id"]
        tr = {"id": p["memory_next_id"], "who": other_id, "kind": kind, "source": source,
              "interpretation": interpretation, "place": str(place)[:24],
              "severity": severity, "strength": strength, "certainty": certainty,
              "charge": float(MEMORY_KINDS[kind]["charge"]), "time": p["time"]}
        p["memory_next_id"] += 1
        p["memories"].append(tr)
        if len(p["memories"]) > MAX_MEMORIES:
            p["memories"].sort(key=lambda m: (m["strength"], m["time"]))
            del p["memories"][:-MAX_MEMORIES]
        return tr["id"]

    @staticmethod
    def _slider(p, path, fallback=0.5):
        return float(p["sliders"].get(path, fallback))

    def event(self, sim_id, event_name, other_id=None, intensity=1.0):
        """Emotions change in parallel. No psych condition forces an action."""
        if event_name not in EVENTS:
            raise KeyError("Unknown emotion event: " + str(event_name))
        intensity = numeric(intensity, 0.0, 3.0)
        p = self.person(sim_id)
        if event_name in ("rejection_perceived", "rejection_real", "dismissed"):
            intensity *= 0.7 + 0.6 * self._slider(p, "mind.dispositions.rejection_reactivity")
        elif event_name in ("misunderstanding", "argue"):
            # Willingness to listen and take another person's perspective are
            # distinct, and reduce escalation but NEVER erase a real event.
            willingness = self._slider(p, "mind.social.understanding_willingness")
            perspective = self._slider(p, "mind.social.perspective_taking")
            intensity *= 1.12 - 0.12 * willingness - 0.08 * perspective
        elif event_name in ("active_listening", "perspective_taken", "clarified"):
            willingness = self._slider(p, "mind.social.understanding_willingness")
            intensity *= 0.55 + 0.65 * willingness
        elif event_name in POSITIVE_EVENTS:
            intensity *= 0.7 + 0.6 * self._slider(p, "mind.dispositions.reward_sensitivity")
        for emo, delta in EVENTS[event_name].items():
            p["emotions"][emo] = clamp(p["emotions"][emo] + float(delta) * intensity, 0.0, 100.0)
            if other_id is not None and emo in ("anger", "fear", "sadness", "joy", "safety",
                                                   "shame", "jealousy", "hope", "compassion"):
                directed = p["directed_emotions"].setdefault(key(other_id), {})
                directed[emo] = clamp(directed.get(emo, 0.0) + float(delta) * intensity * 0.7, 0.0, 100.0)
        # General activation is not sexual excitement and not panic.
        m = p["meters"]
        if event_name in NEGATIVE_EVENTS:
            m["stress"] = clamp(m["stress"] + 4.0 * intensity, 0.0, 100.0)
            m["perceived_threat"] = clamp(m["perceived_threat"] + 0.05 * intensity, 0.0, 1.0)
            m["general_arousal"] = clamp(m["general_arousal"] + 6.0 * intensity, 0.0, 100.0)
        elif event_name in POSITIVE_EVENTS:
            m["positive_arousal"] = clamp(m["positive_arousal"] + 9.0 * intensity, 0.0, 100.0)
            m["general_arousal"] = clamp(m["general_arousal"] + 5.0 * intensity, 0.0, 100.0)
            m["stress"] = clamp(m["stress"] - 1.5 * intensity, 0.0, 100.0)
        self._crying(p)
        if other_id is not None and key(other_id) != key(sim_id):
            rel = self.relationship(sim_id, other_id)
            delta = RELATION_DELTA.get(event_name, 0.0) * clamp(intensity, 0.0, 2.0)
            rel["warmth"] = clamp(rel["warmth"] + delta, -100.0, 100.0)
            rel["trust"] = clamp(rel["trust"] + delta * 0.65, -100.0, 100.0)
            if delta < 0:
                rel["grudge"] = clamp(rel["grudge"] + abs(delta) * 0.75, 0.0, 100.0)
            elif delta > 0:
                rel["grudge"] = max(0.0, rel["grudge"] - delta * 0.3)
            kind = MEMORY_EVENT_MAP.get(event_name)
            if kind:
                self.memory(sim_id, other_id, kind, clamp(abs(delta) / 10.0, 0.1, 1.0))
        return dict(p["emotions"])

    def social_scores(self, sim_id, other_id):
        """Suggestions, NOT forced Sim4 autonomous interactions."""
        a = self.person(sim_id)
        r = self.relationship(sim_id, other_id)
        reg = self._slider(a, "mind.dispositions.regulation_capacity")
        willingness = self._slider(a, "mind.social.understanding_willingness")
        perspective = self._slider(a, "mind.social.perspective_taking")
        concern = self._slider(a, "mind.social.empathic_concern")
        social_threat = self._slider(a, "mind.dispositions.social_threat")
        avoidance = self._slider(a, "mind.accents.avoidance", 0.0)
        abandonment = self._slider(a, "mind.accents.abandonment", 0.0)
        shame = a["emotions"]["shame"] / 100.0
        fear = a["emotions"]["fear"] / 100.0
        anger = a["emotions"]["anger"] / 100.0
        warmth = (r["warmth"] + 100.0) / 200.0
        memory_tone = self.memory_tone(sim_id, other_id)
        agreement = sum(self.worldview_agreement(sim_id, other_id, t) for t in WORLDVIEW_TOPICS) / len(WORLDVIEW_TOPICS)
        return {
            "chat": clamp(0.35 + 0.42 * warmth - 0.22 * social_threat - 0.12 * shame +
                          0.07 * (agreement - 0.5) + 0.09 * memory_tone, 0.05, 0.95),
            "confide": clamp(0.18 + 0.42 * max(0, r["trust"]) / 100.0 -
                             0.24 * fear + 0.12 * abandonment, 0.02, 0.80),
            "support": clamp(0.28 + 0.3 * warmth + 0.16 * reg +
                             0.11 * concern, 0.05, 0.9),
            "listen": clamp(0.20 + 0.52 * willingness +
                            0.10 * perspective + 0.08 * warmth -
                            0.10 * anger, 0.02, 0.98),
            "clarify": clamp(0.12 + 0.40 * willingness +
                             0.26 * perspective + 0.10 * max(0.0, r["trust"]) / 100.0 -
                             0.11 * anger, 0.02, 0.95),
            "argue": clamp(0.04 + 0.48 * anger + 0.12 * r["grudge"] / 100.0 -
                           0.16 * reg - 0.08 * max(0.0, memory_tone), 0.01, 0.8),
            "avoid": clamp(0.08 + 0.3 * fear + 0.25 * avoidance + 0.18 * social_threat -
                           0.1 * warmth, 0.02, 0.90)
        }

    def memory_tone(self, sim_id, other_id):
        p = self.person(sim_id)
        weighted = 0.0
        total = 0.0
        for m in p["memories"]:
            if m["who"] == key(other_id):
                w = float(m["strength"]) * float(m["certainty"])
                weighted += w * float(m["charge"])
                total += w
        return weighted / total if total else 0.0

    def set_crisis_content(self, sim_id, mode):
        """Mature-topic display: default muted; never publicly replicated."""
        p = self.person(sim_id)
        if mode == "full" and p.get("adult_age") is None:
            raise ValueError("Full sensitive topics require verified adult age")
        return crisis_states.set_content(p, mode)

    def support_crisis(self, sim_id, action):
        """Safer support/help options for panic and severe distress."""
        p = self.person(sim_id)
        return crisis_states.support(p, action)

    def implied_sensitive_incident(self, sim_id, kind, opted_in=False,
                                    verified=False, local_private=False):
        """Recorded OFFSCREEN solely from a verified, opted-in narrative event.

        Never invoked by social_scores, tick, autonomic decision logic or
        the standard Sims4 command interface.
        """
        p = self.person(sim_id)
        if p.get("adult_age") is None:
            return False
        return crisis_states.record_implied_incident(
            p, kind, opted_in=opted_in, verified=verified,
            local_private=local_private)

    def crisis_status(self, sim_id):
        """Private indicators; should not be synced to other multiplayer users."""
        import copy
        return copy.deepcopy(self.person(sim_id)["crisis"])

    def tick(self, sim_id, minutes):
        minutes = numeric(minutes, 0.0, 10080.0)
        p = self.person(sim_id)
        p["time"] += minutes
        for k, spec in EMOTIONS.items():
            baseline = float(spec["default"])
            # Multiple feelings coexist; exponential relaxation is time-step-independent.
            p["emotions"][k] = baseline + (p["emotions"][k] - baseline) * math.exp(
                -minutes / max(1.0, float(spec["tau_minutes"])))
        m = p["meters"]
        # Source MentalState distinguishes threat-driven from pleasant arousal.
        for meter_name in ("stress", "perceived_threat", "positive_arousal"):
            spec = METERS[meter_name]
            m[meter_name] = (m[meter_name] * math.exp(
                -minutes / float(spec["tau_minutes"])))
        reg = self._slider(p, "mind.dispositions.regulation_capacity")
        negative = m["stress"] * 0.3 + m["perceived_threat"] * 75.0
        target = clamp(8.0 + max(negative, m["positive_arousal"]) -
                       5.0 * (reg - 0.5), 0.0, 100.0)
        tau = 6.0 if target > m["general_arousal"] else 40.0 / (0.6 + reg)
        m["general_arousal"] = clamp(target + (m["general_arousal"] - target) *
                                     math.exp(-minutes / tau), 0.0, 100.0)
        if p.get("adult_age") is None:
            m["sexual_arousal"] = 0.0
            m["sexual_preoccupation"] = 0.0
        else:
            libido = self._slider(p, "identity.libido")
            dys = self._slider(p, "identity.drive_dysregulation", 0.0)
            safety = p["emotions"]["safety"] / 100.0
            desired = clamp(libido * 21.0 * safety *
                            (1.0 - 0.006 * m["stress"]), 0.0, 24.0)
            m["sexual_arousal"] = clamp(desired + (m["sexual_arousal"] - desired) *
                math.exp(-minutes / 160.0), 0.0, 100.0)
            preoccupation = clamp(dys * (10.0 + 0.3 * m["stress"]), 0.0, 45.0)
            m["sexual_preoccupation"] = clamp(preoccupation +
                (m["sexual_preoccupation"] - preoccupation) *
                math.exp(-minutes / 220.0), 0.0, 100.0)
        # Panic and severe distress are a separate, bounded, private layer.
        # It does not create actions or auto-commit sensitive incidents.
        crisis_states.update(p, minutes)
        self._crying(p)
        for target, moods in list(p["directed_emotions"].items()):
            for emo, v in list(moods.items()):
                moods[emo] = v * math.exp(-minutes / max(1.0, EMOTIONS[emo]["tau_minutes"]))
            if all(v < 0.5 for v in moods.values()):
                del p["directed_emotions"][target]
        retention = self._slider(p, "mind.memory.retention", 0.5)
        kept = []
        for tr in p["memories"]:
            tau = (float(MEMORY_KINDS[tr["kind"]]["tau_days"]) * 1440.0 *
                   (0.5 + tr["severity"]) * (0.45 + 1.35 * retention))
            tr["strength"] *= math.exp(-minutes / max(tau, 1.0))
            if tr["strength"] >= 0.02:
                kept.append(tr)
        p["memories"] = kept
        for topic in WORLDVIEW_TOPICS:
            p["worldview"][topic] = (p["worldview_base"][topic] +
                                     (p["worldview"][topic] - p["worldview_base"][topic]) *
                                     math.exp(-minutes / (20.0 * 1440.0)))
        for r in p["relationships"].values():
            r["grudge"] *= math.exp(-minutes / (7.0 * 1440.0))

    def serialize(self):
        return {"format": FORMAT, "source_schema_version": CATALOG["source_schema_version"],
                "people": copy.deepcopy(self.people)}

    @classmethod
    def restore(cls, data):
        if not isinstance(data, dict) or data.get("format") != FORMAT:
            raise ValueError("Unknown save version")
        people = data.get("people")
        if not isinstance(people, dict) or len(people) > MAX_SIMS:
            raise ValueError("Invalid people")
        app = cls()
        for name, snap in people.items():
            ident = key(name)
            if not isinstance(snap, dict):
                raise ValueError("Invalid person")
            p = app.person(ident)
            p["crisis"] = crisis_states.validate_restore(snap.get("crisis", {}))
            age = snap.get("adult_age")
            if age is not None:
                app.set_adult_age(ident, age)
            for axis, value in snap.get("sliders", {}).items():
                if axis in SLIDERS:
                    if SLIDERS[axis].get("adult_only") and p.get("adult_age") is None:
                        # Old/unknown-age saves carry default template values.
                        # Do not treat their presence as consent to enable adult systems.
                        if value != SLIDERS[axis]["default"]:
                            raise ValueError("Adult-only save value without verified adult age")
                        continue
                    app.set_slider(ident, axis, value)
            for meter_name, value in snap.get("meters", {}).items():
                if meter_name in METERS:
                    try:
                        app.set_meter(ident, meter_name, value)
                    except ValueError:
                        pass
            for emo, value in snap.get("emotions", {}).items():
                if emo in EMOTIONS:
                    app.set_emotion(ident, emo, value)
            for t in WORLDVIEW_TOPICS:
                # Both current stance and base are private, explicitly validated.
                p["worldview_base"][t] = numeric(snap.get("worldview_base", {}).get(
                    t, p["worldview_base"][t]), -1.0, 1.0)
                p["worldview"][t] = numeric(snap.get("worldview", {}).get(
                    t, p["worldview_base"][t]), -1.0, 1.0)
                p["opinion_certainty"][t] = numeric(snap.get("opinion_certainty", {}).get(
                    t, 0.5), 0.0, 1.0)
            p["values"] = {t: numeric(snap.get("values", {}).get(t, 0.5), 0, 1)
                           for t in WORLDVIEW_VALUES}
            p["time"] = numeric(snap.get("time", 0.0), 0.0, 1.0e10)
            p["memory_next_id"] = max(1, min(1000000, int(snap.get("memory_next_id", 1))))
            for m in snap.get("memories", [])[:MAX_MEMORIES]:
                if not isinstance(m, dict) or m.get("kind") not in MEMORY_KINDS:
                    continue
                try:
                    p["memories"].append({
                        "id": int(m["id"]), "who": key(m["who"]),
                        "kind": m["kind"], "source": m["source"] if m.get("source") in
                            ("self", "witnessed", "told") else "self",
                        "interpretation": m.get("interpretation", "unclear"),
                        "place": str(m.get("place", ""))[:24],
                        "severity": numeric(m["severity"], 0, 1),
                        "strength": numeric(m["strength"], 0, 1),
                        "certainty": numeric(m["certainty"], 0, 1),
                        "charge": numeric(m["charge"], -1, 1),
                        "time": numeric(m["time"], 0, 1e10)})
                except (KeyError, ValueError, TypeError):
                    continue
            for other, emotions in list(snap.get("directed_emotions", {}).items())[:32]:
                if not isinstance(emotions, dict):
                    continue
                try:
                    key(other)
                except ValueError:
                    continue
                directed = {}
                for emotion, amount in emotions.items():
                    if emotion in EMOTIONS:
                        directed[emotion] = numeric(amount, 0.0, 100.0)
                if directed:
                    p["directed_emotions"][other] = directed
            for other, rel in list(snap.get("relationships", {}).items())[:MAX_RELATIONS]:
                if not isinstance(rel, dict) or other == ident:
                    continue
                link = app.relationship(ident, other)
                for k, lo, hi in (("warmth", -100, 100), ("trust", -100, 100),
                                  ("grudge", 0, 100), ("closeness", 0, 100)):
                    link[k] = numeric(rel.get(k, 0.0), lo, hi)
            for axis, value in snap.get("flags", {}).items():
                if axis in BOOL_FIELDS and isinstance(value, bool):
                    try:
                        app.set_flag(ident, axis, value)
                    except ValueError:
                        pass
            # Saved sensitive-content mode must still obey verified adult age.
            if p.get("adult_age") is None and p["crisis"]["content_level"] == "full":
                raise ValueError("Adult-only sensitive content in unknown-age save")
            app._crying(p)
        return app