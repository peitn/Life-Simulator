# -*- coding: utf-8 -*-
"""Additional acceptance tests for independent mental/sexual activation and understanding."""
import math
import unittest
from lifesim_psyche.core import LifeSimPsychology, SLIDERS, BOOL_FIELDS, METERS, EVENTS
from lifesim_psyche.real_social_events import VerifiedSocialEventBridge
from lifesim_psyche import profiles


class TestExpandedPsychology(unittest.TestCase):
    def setUp(self):
        self.core = LifeSimPsychology()

    def test_catalog_coverage(self):
        self.assertEqual(len(SLIDERS), 108)
        self.assertEqual(len(BOOL_FIELDS), 5)
        self.assertEqual(len(METERS), 6)
        self.assertIn("mind.social.understanding_willingness", SLIDERS)
        self.assertIn("mind.social.perspective_taking", SLIDERS)
        self.assertIn("mind.social.empathic_concern", SLIDERS)
        self.assertIn("identity.libido", SLIDERS)
        self.assertIn("sexual_arousal", METERS)
        self.assertIn("general_arousal", METERS)

    def test_willingness_distinct_from_perspective_and_empathy(self):
        self.core.set_slider("a", "mind.social.understanding_willingness", 0.98)
        self.core.set_slider("a", "mind.social.perspective_taking", 0.02)
        self.core.set_slider("a", "mind.social.empathic_concern", 0.10)
        p = self.core.person("a")["sliders"]
        self.assertEqual(p["mind.social.understanding_willingness"], 0.98)
        self.assertEqual(p["mind.social.perspective_taking"], 0.02)
        self.assertEqual(p["mind.social.empathic_concern"], 0.1)
        low = self.core.social_scores("a", "b")["listen"]
        self.core.set_slider("a", "mind.social.understanding_willingness", 0.01)
        self.assertGreater(low, self.core.social_scores("a", "b")["listen"] + 0.4)

    def test_willingness_affects_conflicts_but_does_not_remove_facts(self):
        a, b = LifeSimPsychology(), LifeSimPsychology()
        a.set_slider("a", "mind.social.understanding_willingness", 1)
        a.set_slider("a", "mind.social.perspective_taking", 1)
        b.set_slider("a", "mind.social.understanding_willingness", 0)
        b.set_slider("a", "mind.social.perspective_taking", 0)
        a.event("a", "misunderstanding", "b")
        b.event("a", "misunderstanding", "b")
        self.assertLess(a.emotion("a", "uncertainty"), b.emotion("a", "uncertainty"))
        self.assertEqual(a.person("a")["memories"][0]["kind"], "misunderstanding")

    def test_nonsexual_activation_never_becomes_sexual(self):
        self.core.event("a", "excited_positive", "b")
        p = self.core.person("a")
        self.assertGreater(p["meters"]["general_arousal"], 8)
        self.assertGreater(p["meters"]["positive_arousal"], 0)
        self.assertEqual(p["meters"]["sexual_arousal"], 0)
        self.assertEqual(p["meters"]["sexual_preoccupation"], 0)
        self.core.tick("a", 240)
        self.assertGreaterEqual(p["meters"]["general_arousal"], 0.0)
        self.assertEqual(p["meters"]["sexual_arousal"], 0)

    def test_adult_guard(self):
        with self.assertRaises(ValueError):
            self.core.set_slider("a", "identity.libido", 0.8)
        with self.assertRaises(ValueError):
            self.core.set_meter("a", "sexual_arousal", 30)
        with self.assertRaises(ValueError):
            self.core.sexual_stimulus("a", 10)
        with self.assertRaises(ValueError):
            self.core.set_adult_age("a", 17)
        with self.assertRaises(ValueError):
            self.core.set_adult_age("a", 200)
        self.assertIsNone(self.core.person("a")["adult_age"])

    def test_adult_arousal_and_libido_independent(self):
        self.core.set_adult_age("a", 25)
        self.core.set_slider("a", "identity.libido", 0.9)
        self.core.set_slider("a", "identity.drive_dysregulation", 0.35)
        self.core.set_flag("a", "identity.asexual", True)
        self.core.set_meter("a", "sexual_arousal", 75)
        self.assertEqual(self.core.meter("a", "sexual_arousal"), 75)
        self.assertEqual(self.core.person("a")["sliders"]["identity.libido"], 0.9)
        self.assertTrue(self.core.person("a")["flags"]["identity.asexual"])
        self.assertEqual(self.core.meter("a", "general_arousal"), 8)
        self.core.event("a", "chat", "b")
        self.assertEqual(self.core.meter("a", "sexual_arousal"), 75)
        self.core.tick("a", 60)
        self.assertLess(self.core.meter("a", "sexual_arousal"), 75)
        self.assertGreater(self.core.meter("a", "sexual_preoccupation"), 0)

    def test_no_action_derived_from_arousal_or_automatic_consent(self):
        self.core.set_adult_age("a", 22)
        self.core.set_meter("a", "sexual_arousal", 100)
        self.core.set_meter("a", "general_arousal", 0)
        scores = self.core.social_scores("a", "b")
        self.assertNotIn("sexual_intimacy", scores)
        self.assertNotIn("consent", scores)
        self.assertFalse(hasattr(self.core, "grant_consent"))
        self.assertNotIn("sexual", str(EVENTS).lower())

    def test_expanded_round_trip(self):
        self.core.set_adult_age("a", 27)
        self.core.set_slider("a", "identity.libido", 0.71)
        self.core.set_flag("a", "identity.aromantic", True)
        self.core.set_meter("a", "sexual_arousal", 46)
        self.core.set_meter("a", "stress", 78)
        self.core.set_slider("a", "mind.social.understanding_willingness", 0.86)
        blob = self.core.serialize()
        self.assertEqual(LifeSimPsychology.restore(blob).serialize(), blob)

    def test_nonadult_round_trip_does_not_enable_sexual(self):
        original = self.core.serialize()
        self.core.person("a")
        raw = self.core.serialize()
        self.assertIsNone(raw["people"]["a"]["adult_age"])
        self.assertEqual(LifeSimPsychology.restore(raw).serialize(), raw)
        raw["people"]["a"]["sliders"]["identity.libido"] = 0.99
        with self.assertRaises(ValueError):
            LifeSimPsychology.restore(raw)

    def test_companion_profile_adult_and_nonadult_import(self):
        patch = {"format": profiles.FORMAT, "sim_id": "a",
                 "sliders": {"mind.social.understanding_willingness": 0.4,
                             "identity.libido": 0.86},
                 "flags": {"identity.asexual": True},
                 "meters": {"general_arousal": 55, "sexual_arousal": 28}}
        profiles.apply_patch(self.core, "a", patch)
        self.assertEqual(self.core.person("a")["sliders"]["mind.social.understanding_willingness"], 0.4)
        self.assertEqual(self.core.person("a")["meters"]["sexual_arousal"], 0)
        patch["adult_age"] = 26
        profiles.apply_patch(self.core, "a", patch)
        self.assertEqual(self.core.person("a")["meters"]["sexual_arousal"], 28)
        self.assertEqual(self.core.person("a")["sliders"]["identity.libido"], 0.86)

    def test_social_bridge_only_verified_completed(self):
        bridge = VerifiedSocialEventBridge(self.core)
        self.assertFalse(bridge.completed("a", "b", "friendly_chat", "tx1", verified=False))
        self.assertEqual(self.core.person("a")["memories"], [])
        self.assertTrue(bridge.completed("a", "b", "friendly_chat", "tx1", verified=True))
        self.assertFalse(bridge.completed("a", "b", "friendly_chat", "tx1", verified=True))
        self.assertEqual(len(self.core.person("a")["memories"]), 1)
        self.assertTrue(bridge.completed("a", "b", "active_listen", "tx2", verified=True))
        self.assertTrue(self.core.person("a")["emotions"]["hope"] > 22)
        self.assertFalse(bridge.completed("a", "b", "unverified_unknown", "tx3", verified=True))

    def test_meter_finite_and_bounds(self):
        self.core.set_adult_age("a", 18)
        self.assertEqual(self.core.set_meter("a", "stress", 300), 100.0)
        self.assertEqual(self.core.set_meter("a", "perceived_threat", 50), 1.0)
        with self.assertRaises(ValueError):
            self.core.set_meter("a", "sexual_arousal", float("nan"))


if __name__ == "__main__":
    unittest.main()
