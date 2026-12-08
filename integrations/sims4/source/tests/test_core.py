# -*- coding: utf-8 -*-
"""Offline tests: psychology kernel and source-derived catalog, no EA binaries."""
import copy
import json
import math
import os
import tempfile
import unittest
from lifesim_psyche.core import (LifeSimPsychology, CATALOG, SLIDERS, EMOTIONS,
    WORLDVIEW_TOPICS, WORLDVIEW_VALUES, MEMORY_KINDS, EVENTS)
from lifesim_psyche import storage, profiles


class TestCatalog(unittest.TestCase):
    def test_mirrored_catalog(self):
        self.assertEqual(CATALOG["source_schema_version"], 20)
        self.assertEqual(len(SLIDERS), 108)
        self.assertEqual(len(CATALOG["slider_definitions"]), 113)
        self.assertEqual(len(EMOTIONS), 19)
        self.assertEqual(len(MEMORY_KINDS), 13)
        self.assertEqual(len(WORLDVIEW_TOPICS), 9)
        self.assertEqual(len(WORLDVIEW_VALUES), 7)

    def test_every_slider_has_in_bounds_default(self):
        for name, spec in SLIDERS.items():
            self.assertTrue(spec["min"] <= spec["default"] <= spec["max"], name)
            self.assertTrue(math.isfinite(float(spec["default"])), name)
            self.assertTrue(name.startswith(("personality.", "mind.", "identity.")), name)

    def test_emotional_event_axes_are_known(self):
        for event, modifiers in EVENTS.items():
            for axis in modifiers:
                self.assertIn(axis, EMOTIONS, event)

    def test_important_independent_axes(self):
        for path in ("mind.self_defectiveness",
                     "mind.dispositions.rejection_reactivity",
                     "mind.dispositions.regulation_capacity",
                     "personality.worldview.tradition",
                     "personality.values.fairness",
                     "mind.memory.retention",
                     "mind.accents.abandonment"):
            self.assertIn(path, SLIDERS)


class TestKernel(unittest.TestCase):
    def setUp(self):
        self.s = LifeSimPsychology()

    def test_known_axis_clamps_and_private(self):
        self.assertEqual(self.s.set_slider("1", "mind.self_defectiveness", 2.0), 1.0)
        self.assertNotIn("identity", self.s.person("1"))
        with self.assertRaises(KeyError):
            self.s.set_slider("1", "mind.fake_diagnosis", 0.5)
        with self.assertRaises(ValueError):
            self.s.set_slider("1", "mind.self_defectiveness", float("nan"))

    def test_independent_felt_belief_and_emotion(self):
        self.s.set_slider("1", "mind.self_defectiveness", 0.95)
        self.s.set_emotion("1", "sadness", 72)
        self.assertTrue(self.s.person("1")["crying"])
        self.s.set_emotion("1", "sadness", 58)
        self.assertTrue(self.s.person("1")["crying"])
        self.s.set_emotion("1", "sadness", 53)
        self.assertFalse(self.s.person("1")["crying"])
        self.assertEqual(self.s.person("1")["sliders"]["mind.self_defectiveness"], 0.95)

    def test_simultaneous_emotions(self):
        self.s.set_emotion("1", "sadness", 60)
        self.s.event("1", "chat", "2")
        self.assertGreater(self.s.emotion("1", "joy"), 8)
        self.assertEqual(self.s.emotion("1", "sadness"), 60)

    def test_event_emotion_modulated_by_disposition(self):
        low = LifeSimPsychology()
        high = LifeSimPsychology()
        low.set_slider("1", "mind.dispositions.rejection_reactivity", 0)
        high.set_slider("1", "mind.dispositions.rejection_reactivity", 1)
        low.event("1", "rejection_perceived", "2")
        high.event("1", "rejection_perceived", "2")
        self.assertGreater(high.emotion("1", "uncertainty"), low.emotion("1", "uncertainty"))
        self.assertTrue(low.person("1")["directed_emotions"].get("2"))

    def test_temporal_decay_is_frame_independent(self):
        a = LifeSimPsychology()
        b = LifeSimPsychology()
        for e in (a,b): e.event("1", "argue", "2")
        a.tick("1", 180)
        for n in range(6): b.tick("1", 30)
        for em in EMOTIONS:
            self.assertAlmostEqual(a.emotion("1", em), b.emotion("1", em), places=6)

    def test_memory_source_certainty_and_counterevent(self):
        self.s.memory("1", "2", "grievance", 0.8, "self")
        self.s.memory("3", "2", "grievance", 0.8, "told")
        direct = self.s.person("1")["memories"][0]
        hearsay = self.s.person("3")["memories"][0]
        self.assertGreater(direct["certainty"], hearsay["certainty"])
        old = direct["strength"]
        self.s.memory("1", "2", "apology", 0.9, "self")
        self.assertLess(direct["strength"], old)
        self.assertNotEqual(direct["kind"], "apology")

    def test_memory_upper_bound_and_decay(self):
        for i in range(100):
            self.s.memory("1", str(i+2), "insult", 0.8)
        self.assertLessEqual(len(self.s.person("1")["memories"]), 64)
        self.s.tick("1", 10080)
        self.assertLess(len(self.s.person("1")["memories"]), 65)

    def test_worldviews_do_not_force_relationship_and_bounded_shift(self):
        self.s.set_slider("1", "personality.worldview.tradition", 0.2)
        self.s.set_slider("2", "personality.worldview.tradition", -0.8)
        r = self.s.relationship("1", "2")
        r["trust"] = 90.0
        before = copy.deepcopy(r)
        self.assertAlmostEqual(self.s.worldview_agreement("1","2","tradition"), 0.5)
        for i in range(100):
            self.s.discuss("1", "2", "tradition")
        p = self.s.person("1")
        self.assertGreaterEqual(p["worldview"]["tradition"], -0.2)
        self.assertLessEqual(p["worldview"]["tradition"], 0.6)
        self.assertEqual(r, before)

    def test_social_scores_bounded_and_not_forced(self):
        self.s.event("1", "argue", "2")
        scores = self.s.social_scores("1", "2")
        self.assertEqual(set(scores), {"chat", "confide", "support", "listen", "clarify", "argue", "avoid"})
        self.assertTrue(all(0 <= v <= 1 for v in scores.values()))
        self.assertEqual(len(self.s.person("1")["memories"]), 1)

    def test_isolation_one_sims_emotions(self):
        a = self.s.person("A")
        b = self.s.person("B")
        self.s.event("A", "insulted", "B")
        self.assertNotEqual(a["emotions"], b["emotions"])
        self.assertEqual(b["memories"], [])

    def test_reject_nonfinite_values_and_unknown_event(self):
        with self.assertRaises(ValueError):
            self.s.set_emotion("1", "sadness", float("inf"))
        with self.assertRaises(KeyError):
            self.s.event("1", "unknown_miracle")
        with self.assertRaises(ValueError):
            self.s.set_flag("1", "mind.morning_worse", "yes")

    def test_save_roundtrip_and_private_state(self):
        self.s.set_slider("100", "mind.self_defectiveness", 0.92)
        self.s.event("100", "dismissed", "200")
        self.s.set_slider("100", "personality.worldview.family", 0.9)
        self.s.relationship("100", "200")["trust"] = 55
        original = self.s.serialize()
        other = LifeSimPsychology.restore(original)
        self.assertEqual(original, other.serialize())
        with tempfile.TemporaryDirectory() as d:
            storage.save(self.s, d)
            restored = storage.load(d)
            self.assertEqual(self.s.serialize(), restored.serialize())

    def test_hand_off_profile_patch(self):
        patch = {"format": "lifesim-ts4-profile-v1", "sim_id": "S1",
                 "sliders": {"mind.self_defectiveness": 0.78,
                             "mind.dispositions.regulation_capacity": 0.18},
                 "emotions": {"sadness": 82},
                 "worldview": {"tradition": -0.4},
                 "values": {"fairness": 1.0}}
        profiles.apply_patch(self.s, "S1", patch)
        p = self.s.person("S1")
        self.assertEqual(p["sliders"]["mind.self_defectiveness"], 0.78)
        self.assertEqual(p["emotions"]["sadness"], 82)
        self.assertEqual(p["worldview"]["tradition"], -0.4)
        self.assertEqual(p["values"]["fairness"], 1.0)
        with self.assertRaises(ValueError):
            profiles.apply_patch(self.s, "WRONG", patch)

    def test_no_diagnostic_or_self_harm_commands(self):
        self.assertNotIn("self_harm", EVENTS)
        self.assertNotIn("suicide", EVENTS)
        self.assertNotIn("self_harm", self.s.social_scores("1", "2"))


if __name__ == "__main__":
    unittest.main()