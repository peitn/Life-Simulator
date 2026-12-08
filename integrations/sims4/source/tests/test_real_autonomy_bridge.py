# -*- coding: utf-8 -*-
"""Actual-API-shaped fake outcomes and opt-in autonomous action queue tests."""
import tempfile
import unittest
from lifesim_psyche.core import LifeSimPsychology
from lifesim_psyche.real_social_events import VerifiedSocialEventBridge
from lifesim_psyche.autonomy_director import PsychologicalAutonomy
from lifesim_psyche.ts4_live_bridge import Sims4LiveBridge
from lifesim_psyche import storage


class Info:
    def __init__(self, n):
        self.sim_id = n

class Sim:
    def __init__(self, n):
        self.sim_info = Info(n)

class Affordance:
    guid64 = 111000111

class Interaction:
    def __init__(self, actor=101, target=102):
        self.affordance = Affordance()
        self.sim = Sim(actor)
        self.target = Sim(target)

class Outcome:
    def __init__(self, interaction=None, success=True):
        self.interaction = interaction or Interaction()
        self.success = success
    def is_success(self):
        return self.success


class TestAutonomy(unittest.TestCase):
    def setUp(self):
        self.core = LifeSimPsychology()
        self.event_bridge = VerifiedSocialEventBridge(self.core)
        self.queued = []
        def queue(sim_info, tuning, target):
            self.queued.append((sim_info.sim_id, tuning, target.sim_info.sim_id))
            return True
        self.live = Sims4LiveBridge(lambda: self.core,
                                    lambda: self.event_bridge, queue)

    def test_no_configs_inert(self):
        self.assertFalse(self.live.completed_outcome(Outcome()))
        self.assertFalse(self.live.status()["enabled"])
        self.assertFalse(self.live.status()["auto_followup"])

    def test_cannot_activate_before_mapping(self):
        with self.assertRaises(ValueError):
            self.live.turn_on(True)
        with self.assertRaises(ValueError):
            self.live.bind("outcomes", "self_harm", 111000111)
        with self.assertRaises(ValueError):
            self.live.bind("actions", "argue", 200)
        with self.assertRaises(ValueError):
            self.live.bind("actions", "romance", 200)

    def test_tuning_mapping_and_real_completed_outcome(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.turn_on(True)
        obj = Outcome()
        self.assertTrue(self.live.completed_outcome(obj))
        self.assertGreater(self.core.person("101")["emotions"]["joy"], 0)
        self.assertEqual(len(self.core.person("101")["memories"]), 1)
        self.assertEqual(self.core.person("102")["memories"], [])
        self.assertFalse(self.live.completed_outcome(obj))
        self.assertEqual(len(self.core.person("101")["memories"]), 1)
        self.assertEqual(self.queued, [])

    def test_failed_is_ignored_and_never_queues(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.bind("actions", "chat", 222000222)
        self.live.turn_on(True, followup=True)
        self.assertFalse(self.live.completed_outcome(Outcome(success=False)))
        self.assertFalse(self.core.people)
        self.assertEqual(self.queued, [])

    def test_unknown_tuning_never_creates_event(self):
        self.live.bind("outcomes", "argument", 33333)
        self.live.turn_on(True)
        self.assertFalse(self.live.completed_outcome(Outcome()))
        self.assertEqual(self.live.status()["observed"], 0)

    def test_self_target_or_missing_target_rejected(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.turn_on(True)
        self.assertFalse(self.live.completed_outcome(Outcome(Interaction(101, 101))))
        bad = Interaction()
        bad.target = object()
        self.assertFalse(self.live.completed_outcome(Outcome(bad)))

    def test_psychological_personality_changes_choices(self):
        d = PsychologicalAutonomy(self.core)
        self.core.set_slider("101", "mind.social.understanding_willingness", 1.0)
        high = d.evaluate("101", "102")
        self.core.set_slider("101", "mind.social.understanding_willingness", 0.0)
        low = d.evaluate("101", "102")
        self.assertGreater(high["listen"], low["listen"])
        self.assertGreater(high["clarify"], low["clarify"])
        self.assertNotIn("self_harm", low)
        self.assertNotIn("sexual_intimacy", low)
        self.assertNotIn("argue", low)

    def test_high_distress_inhibits_aggression_and_prioritizes_support(self):
        d = PsychologicalAutonomy(self.core)
        orig = d.evaluate("101", "102", available=("chat", "support", "argue"),
                          include_conflict=True)
        self.core.person("101")["crisis"]["distress"]["needs_support"] = True
        changed = d.evaluate("101", "102", available=("chat", "support", "argue"),
                             include_conflict=True)
        self.assertGreater(changed["support"], orig["support"])
        self.assertEqual(changed.get("argue"), 0.0)

    def test_panic_inhibits_forced_social_actions(self):
        d = PsychologicalAutonomy(self.core)
        self.core.person("101")["crisis"]["panic"]["active"] = True
        self.assertEqual(d.evaluate("101", "102"), {})
        self.assertEqual(d.choose("101", "102", sim_minutes=60)[0], None)

    def test_cooldown_after_choice(self):
        d = PsychologicalAutonomy(self.core)
        first, reason = d.choose("101", "102", sim_minutes=120, chance=1.0)
        self.assertIn(first, ("chat", "listen", "clarify", "confide", "support"))
        again, reason = d.choose("101", "102", sim_minutes=125, chance=1.0)
        self.assertIsNone(again)
        self.assertEqual(reason, "cooldown")
        later, reason = d.choose("101", "102", sim_minutes=160, chance=1.0)
        self.assertIsNotNone(later)

    def test_native_queue_requires_optin_and_configured_safe_action(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.bind("actions", "chat", 222000222)
        self.live.settings["chance"] = 1.0
        self.live.turn_on(True, followup=True)
        self.assertTrue(self.live.completed_outcome(Outcome(), sim_minutes=300))
        self.assertEqual(self.queued, [(101, 222000222, 102)])
        self.assertEqual(self.live.status()["queued"], 1)

    def test_config_load_never_reenables_autonomy(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.bind("actions", "support", 222000222)
        self.live.turn_on(True, followup=True)
        with tempfile.TemporaryDirectory() as directory:
            storage.save_runtime_config(self.live.settings, directory)
            settings = storage.load_runtime_config(directory)
            new = Sims4LiveBridge(lambda: self.core, lambda: self.event_bridge)
            new.load_config(settings)
            self.assertFalse(new.status()["enabled"])
            self.assertFalse(new.status()["auto_followup"])
            self.assertEqual(new.settings["outcomes"]["friendly_chat"], "111000111")
            self.assertEqual(new.settings["actions"]["support"], "222000222")

    def test_invalid_config_guard(self):
        with self.assertRaises(ValueError):
            self.live.load_config({"version": 1, "outcomes": {"bad": "1"}})
        with self.assertRaises(ValueError):
            self.live.bind("outcomes", "friendly_chat", -1)
        with self.assertRaises(ValueError):
            self.live.bind("actions", "chat", 0)

    def test_fractional_or_noncanonical_tuning_never_binds(self):
        # Game tuning IDs are exact 64-bit integers, never rounded floats.
        for invalid in (111000111.75, float("nan"), float("inf"),
                        "111000111.75", True, False, " 111000111",
                        "+111000111", "１２３", "0" * 21 + "1",
                        "9" * 5000, [], {}):
            with self.subTest(value=repr(invalid)):
                with self.assertRaises(ValueError):
                    self.live.bind("actions", "chat", invalid)
                self.assertEqual(self.live.settings["actions"], {})
        self.assertEqual(self.live.bind("actions", "chat", "111000111"),
                         "111000111")
        self.assertEqual(self.live.bind("actions", "chat", (1 << 64) - 1),
                         str((1 << 64) - 1))
        with self.assertRaises(ValueError):
            self.live.bind("actions", "chat", 1 << 64)

    def test_fractional_config_fails_without_replacing_live_settings(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        before = dict(self.live.settings["outcomes"])
        with self.assertRaises(ValueError):
            self.live.load_config({"version": 1,
                                   "outcomes": {"friendly_chat": 111000111.75}})
        self.assertEqual(self.live.settings["outcomes"], before)
        self.assertFalse(self.live.status()["enabled"])

    def test_queue_failure_inert(self):
        self.live.queue_callback = lambda a, t, target: False
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.bind("actions", "chat", 222000222)
        self.live.turn_on(True, followup=True)
        self.live.settings["chance"] = 1.0
        self.assertTrue(self.live.completed_outcome(Outcome(), sim_minutes=200))
        self.assertEqual(self.live.status()["observed"], 1)
        self.assertEqual(self.live.status()["queued"], 0)

    def test_event_not_automatically_applies_vanilla_buff(self):
        self.live.bind("outcomes", "friendly_chat", 111000111)
        self.live.turn_on(True)
        self.live.completed_outcome(Outcome())
        self.assertFalse(hasattr(self.live, "add_buff"))
        self.assertEqual(self.live.status()["queued"], 0)


if __name__ == "__main__":
    unittest.main()
