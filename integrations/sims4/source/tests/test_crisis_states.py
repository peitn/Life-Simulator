# -*- coding: utf-8 -*-
"""Panic and implied-sensitive-event acceptance; non-graphic by design."""
import copy
import unittest
from lifesim_psyche.core import LifeSimPsychology
from lifesim_psyche import crisis_states, profiles


class TestCrisisSimulation(unittest.TestCase):
    def setUp(self):
        self.s = LifeSimPsychology()

    def trigger_panic(self, sim="a"):
        self.s.set_emotion(sim, "fear", 97)
        self.s.set_meter(sim, "general_arousal", 97)
        self.s.set_meter(sim, "stress", 80)
        self.s.set_meter(sim, "perceived_threat", 0.90)
        self.s.tick(sim, 1.0)

    def test_high_fear_alone_not_panic(self):
        self.s.set_emotion("a", "fear", 99)
        self.s.tick("a", 1)
        self.assertFalse(self.s.crisis_status("a")["panic"]["active"])

    def test_positive_arousal_is_not_panic(self):
        self.s.set_emotion("a", "fear", 2)
        self.s.set_meter("a", "general_arousal", 100)
        self.s.set_meter("a", "positive_arousal", 90)
        self.s.tick("a", 1)
        self.assertFalse(self.s.crisis_status("a")["panic"]["active"])

    def test_panic_episode_on_multiple_high_signals(self):
        self.trigger_panic()
        status = self.s.crisis_status("a")
        self.assertTrue(status["panic"]["active"])
        self.assertEqual(status["panic"]["episodes"], 1)
        self.assertEqual(status["distress"]["notice"], crisis_states.PANIC_NOTICE)

    def test_panic_bounded_ends_and_cools_down(self):
        self.trigger_panic()
        self.s.tick("a", 26)
        status = self.s.crisis_status("a")
        self.assertFalse(status["panic"]["active"])
        self.assertGreater(status["panic"]["cooldown"], 300)
        self.trigger_panic()
        self.assertFalse(self.s.crisis_status("a")["panic"]["active"])
        self.assertEqual(self.s.crisis_status("a")["panic"]["episodes"], 1)

    def test_support_relief_does_not_cure_instantly(self):
        self.trigger_panic()
        before = self.s.crisis_status("a")["distress"]["urge"]
        panic_before = self.s.crisis_status("a")["panic"]["active"]
        self.s.support_crisis("a", "trusted_person")
        after = self.s.crisis_status("a")["distress"]["urge"]
        self.assertLessEqual(after, before)
        self.assertTrue(panic_before)
        self.assertTrue(self.s.crisis_status("a")["panic"]["active"])
        with self.assertRaises(ValueError):
            self.s.support_crisis("a", "unsafe_method")

    def test_high_distress_urge_never_auto_executes(self):
        for k in ("sadness", "shame", "overload", "loneliness"):
            self.s.set_emotion("a", k, 100)
        self.s.set_meter("a", "stress", 100)
        self.s.tick("a", 150)
        s = self.s.crisis_status("a")
        self.assertGreater(s["distress"]["urge"], 0)
        self.assertEqual(s["distress"]["incidents"], 0)
        self.assertNotIn("self_harm", self.s.social_scores("a", "b"))

    def test_explicit_offscreen_requires_all_conditions(self):
        self.s.set_adult_age("a", 23)
        self.assertFalse(self.s.implied_sensitive_incident(
            "a", "self_harm", opted_in=True, verified=True, local_private=True))
        self.s.set_crisis_content("a", "full")
        for options in (
                {"opted_in": False, "verified": True, "local_private": True},
                {"opted_in": True, "verified": False, "local_private": True},
                {"opted_in": True, "verified": True, "local_private": False}):
            self.assertFalse(self.s.implied_sensitive_incident("a", "self_harm", **options))
        self.assertTrue(self.s.implied_sensitive_incident("a", "self_harm",
                                                        opted_in=True, verified=True,
                                                        local_private=True))
        status = self.s.crisis_status("a")
        self.assertEqual(status["distress"]["incidents"], 1)
        self.assertTrue(status["distress"]["needs_support"])
        self.assertIn("podporu", status["distress"]["notice"])
        self.assertFalse(self.s.implied_sensitive_incident("a", "self_harm",
                                                         opted_in=True, verified=True,
                                                         local_private=True))
        self.assertNotIn("damage", str(status))
        self.assertNotIn("method", str(status))

    def test_muted_off_and_age_gate(self):
        with self.assertRaises(ValueError):
            self.s.set_crisis_content("a", "full")
        with self.assertRaises(ValueError):
            self.s.set_crisis_content("a", "unsafe")
        self.assertFalse(self.s.implied_sensitive_incident("a", "self_harm",
                                                         opted_in=True, verified=True,
                                                         local_private=True))
        self.assertEqual(self.s.set_crisis_content("a", "off"), "off")
        self.s.set_adult_age("a", 25)
        self.assertFalse(self.s.implied_sensitive_incident("a", "self_harm",
                                                         opted_in=True, verified=True,
                                                         local_private=True))

    def test_no_positive_reward_from_sensitive_incident(self):
        self.s.set_adult_age("a", 24)
        self.s.set_crisis_content("a", "full")
        p = self.s.person("a")
        before = (copy.deepcopy(p["emotions"]), copy.deepcopy(p["relationships"]),
                  copy.deepcopy(p["sliders"]))
        self.assertTrue(self.s.implied_sensitive_incident("a", "self_harm",
                              opted_in=True, verified=True, local_private=True))
        self.assertEqual(before, (p["emotions"], p["relationships"], p["sliders"]))

    def test_privacy_and_save_restore(self):
        self.s.set_adult_age("a", 22)
        self.s.set_crisis_content("a", "full")
        self.trigger_panic()
        before = self.s.serialize()
        self.assertEqual(LifeSimPsychology.restore(before).serialize(), before)
        self.assertFalse(self.s.crisis_status("b")["panic"]["active"])
        leaked = self.s.crisis_status("a")
        leaked["panic"]["active"] = False
        self.assertTrue(self.s.crisis_status("a")["panic"]["active"])
        old = copy.deepcopy(before)
        del old["people"]["a"]["crisis"]
        restored = LifeSimPsychology.restore(old)
        self.assertFalse(restored.crisis_status("a")["panic"]["active"])

    def test_bad_snapshot_rejected(self):
        self.s.person("a")
        original = self.s.serialize()
        invalid = copy.deepcopy(original)
        invalid["people"]["a"]["crisis"]["panic"]["elapsed"] = float("nan")
        with self.assertRaises(ValueError):
            LifeSimPsychology.restore(invalid)

    def test_import_content_mode_is_opt_in(self):
        p = {"format": profiles.FORMAT, "sim_id": "a",
             "crisis_content": "full"}
        profiles.apply_patch(self.s, "a", p)
        self.assertEqual(self.s.crisis_status("a")["content_level"], "muted")
        p["adult_age"] = 24
        profiles.apply_patch(self.s, "a", p)
        self.assertEqual(self.s.crisis_status("a")["content_level"], "full")


if __name__ == "__main__":
    unittest.main()
