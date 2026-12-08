# -*- coding: utf-8 -*-
"""Simulate the documented S4CL outcome listener registration and dispatch.
Does NOT assert that Sims4 itself was launched; the S4CL API shape is mocked.
"""
import importlib
import sys
import types
import unittest

from lifesim_psyche.core import LifeSimPsychology
from lifesim_psyche.real_social_events import VerifiedSocialEventBridge
from lifesim_psyche.ts4_live_bridge import Sims4LiveBridge


class TestMockS4CL(unittest.TestCase):
    def test_s4cl_outcome_subscription_and_native_queue(self):
        registered = []
        queued = []
        names = [
            "sims4communitylib",
            "sims4communitylib.events",
            "sims4communitylib.events.event_handling",
            "sims4communitylib.events.event_handling.common_event_registry",
            "sims4communitylib.events.interaction",
            "sims4communitylib.events.interaction.events",
            "sims4communitylib.events.interaction.events.interaction_outcome",
            "sims4communitylib.utils",
            "sims4communitylib.utils.sims",
            "sims4communitylib.utils.sims.common_sim_interaction_utils"
        ]
        before = {name: sys.modules.get(name) for name in names}
        for name in names:
            module = types.ModuleType(name)
            module.__path__ = []
            sys.modules[name] = module

        class Events:
            @staticmethod
            def handle_events(identity):
                self.assertEqual(identity, "LifeSimPsychologyAlpha")
                def decorate(callback):
                    registered.append(callback)
                    return callback
                return decorate

        class OutcomeEvent:
            def __init__(self, interaction, success=True):
                self.interaction = interaction
                self.success = success
            def is_success(self):
                return self.success

        class Sim:
            def __init__(self, n):
                self.sim_info = types.SimpleNamespace(sim_id=n)

        class Interaction:
            def __init__(self):
                self.affordance = types.SimpleNamespace(guid64=90210)
                self.sim = Sim(42)
                self.target = Sim(43)

        class Interactions:
            @staticmethod
            def queue_super_interaction(sim_info, tuning_id, target, skip_if_running=True):
                queued.append((sim_info.sim_id, tuning_id, target.sim_info.sim_id))
                return True

        sys.modules[names[3]].CommonEventRegistry = Events
        sys.modules[names[6]].S4CLInteractionOutcomeEvent = OutcomeEvent
        sys.modules[names[9]].CommonSimInteractionUtils = Interactions

        from lifesim_psyche import ts4_s4cl_hooks, ts4_commands
        prev_live = ts4_commands._LIVE
        core = LifeSimPsychology()
        source = VerifiedSocialEventBridge(core)
        live = Sims4LiveBridge(lambda: core, lambda: source)
        try:
            hooks = importlib.reload(ts4_s4cl_hooks)
            self.assertTrue(hooks.S4CL_AVAILABLE)
            self.assertGreaterEqual(len(registered), 1)  # import + forced test reload
            self.assertTrue(hooks.connect_live(live))
            ts4_commands._LIVE = live
            live.bind("outcomes", "friendly_chat", 90210)
            live.bind("actions", "chat", 10203)
            live.settings["chance"] = 1.0
            live.turn_on(True, followup=True)
            event = OutcomeEvent(Interaction())
            self.assertTrue(registered[-1](event))
            self.assertEqual(live.status()["observed"], 1)
            self.assertEqual(queued, [(42, 10203, 43)])
            self.assertTrue(registered[0](event))
            self.assertEqual(len(queued), 1)
            self.assertEqual(live.status()["observed"], 1)
            self.assertFalse(registered[0](OutcomeEvent(Interaction(), success=False)) is False)
        finally:
            ts4_commands._LIVE = prev_live
            for name, module in before.items():
                if module is None:
                    sys.modules.pop(name, None)
                else:
                    sys.modules[name] = module
            importlib.reload(ts4_s4cl_hooks)


if __name__ == "__main__":
    unittest.main()