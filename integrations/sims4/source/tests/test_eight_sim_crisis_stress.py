# -*- coding: utf-8 -*-
"""Fictional 8-character bounded simulation: social events, panic, private distress."""
import math
import random
import unittest
from lifesim_psyche.core import LifeSimPsychology, EMOTIONS


class TestEightSimStress(unittest.TestCase):
    def test_eight_sim_seven_days_no_harm_actions_or_cross_leak(self):
        app = LifeSimPsychology()
        rng = random.Random(221113)
        names = ["fictional-%d" % x for x in range(8)]
        for i, name in enumerate(names):
            app.set_adult_age(name, 18 + i)
            app.set_slider(name, "mind.dispositions.regulation_capacity", (i + 1) / 9.0)
            app.set_slider(name, "mind.dispositions.rejection_reactivity", (8 - i) / 9.0)
            app.set_slider(name, "mind.social.understanding_willingness", i / 7.0)
            app.set_crisis_content(name, "full" if i == 0 else "muted")
        for hour in range(7 * 24):
            for i, name in enumerate(names):
                other = names[(i + 1 + hour % 2) % 8]
                event = rng.choice(["chat", "helped", "argue", "misunderstanding",
                                    "rejection_perceived", "comforted_other"])
                app.event(name, event, other)
                app.tick(name, 60)
                state = app.person(name)
                for emo in EMOTIONS:
                    self.assertTrue(0 <= state["emotions"][emo] <= 100)
                self.assertTrue(0 <= state["meters"]["general_arousal"] <= 100)
                self.assertTrue(0 <= state["crisis"]["distress"]["urge"] <= 100)
                self.assertEqual(state["crisis"]["distress"]["incidents"], 0)
                self.assertLessEqual(len(state["memories"]), 64)
                self.assertTrue(all(math.isfinite(v) for v in state["emotions"].values()))
        self.assertEqual(len(app.people), 8)
        self.assertEqual(app.serialize(), LifeSimPsychology.restore(app.serialize()).serialize())
        self.assertEqual(app.person(names[1])["crisis"]["content_level"], "muted")


if __name__ == "__main__":
    unittest.main()
