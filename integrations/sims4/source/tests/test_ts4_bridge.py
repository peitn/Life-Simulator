# -*- coding: utf-8 -*-
"""Mock The Sims4 command loader, checking registrations but NOT gameplay API."""
import importlib
import os
import sys
import tempfile
import types
import unittest


class TestSims4ConsoleCommands(unittest.TestCase):
    def test_all_commands_register_and_run_in_mock_game(self):
        registered = {}
        output = []
        parent = types.ModuleType("sims4")
        parent.__path__ = []
        module = types.ModuleType("sims4.commands")

        class CommandType(object):
            Live = 1

        module.CommandType = CommandType

        def register(name, command_type=None):
            def decorator(fn):
                registered[name] = fn
                return fn
            return decorator

        module.Command = register
        module.output = lambda message, conn: output.append(str(message))
        parent.commands = module
        old1 = sys.modules.get("sims4")
        old2 = sys.modules.get("sims4.commands")
        try:
            sys.modules["sims4"] = parent
            sys.modules["sims4.commands"] = module
            from lifesim_psyche import ts4_commands, storage
            importlib.reload(ts4_commands)
            expected = {"lifesim.help", "lifesim.list", "lifesim.inspect",
                        "lifesim.set", "lifesim.emotion", "lifesim.event",
                        "lifesim.link", "lifesim.talk", "lifesim.tick",
                        "lifesim.save", "lifesim.load", "lifesim.import",
                        "lifesim.meter", "lifesim.adult", "lifesim.social",
                        "lifesim.crisis", "lifesim.support", "lifesim.content",
                        "lifesim.bind", "lifesim.autonomy", "lifesim.scores",
                        "lifesim.observe"}
            self.assertEqual(set(registered), expected)
            registered["lifesim.help"]()
            registered["lifesim.list"]()
            registered["lifesim.set"]("1234", "mind.self_defectiveness", 0.89)
            registered["lifesim.emotion"]("1234", "sadness", 75.0)
            registered["lifesim.event"]("1234", "chat", "4567")
            registered["lifesim.link"]("1234", "4567")
            registered["lifesim.tick"]("1234", 90.0)
            registered["lifesim.adult"]("1234", 24)
            registered["lifesim.meter"]("1234", "sexual_arousal", 15.0)
            registered["lifesim.social"]()
            registered["lifesim.autonomy"]("status")
            registered["lifesim.observe"]("list")
            registered["lifesim.scores"]("1234", "4567")
            registered["lifesim.bind"]("outcome", "friendly_chat", "111000111")
            registered["lifesim.bind"]("action", "chat", "222000222")
            registered["lifesim.autonomy"]("on")
            registered["lifesim.autonomy"]("off")
            registered["lifesim.crisis"]("1234")
            registered["lifesim.support"]("1234", "grounding")
            registered["lifesim.content"]("1234", "full")
            registered["lifesim.inspect"]("1234")
            self.assertEqual(ts4_commands._STATE.person("1234")["sliders"]["mind.self_defectiveness"], 0.89)
            with tempfile.TemporaryDirectory() as tmp:
                old_path = storage.data_path
                storage.data_path = lambda: tmp
                try:
                    registered["lifesim.save"]()
                    registered["lifesim.load"]()
                finally:
                    storage.data_path = old_path
                self.assertTrue(os.path.isfile(os.path.join(tmp, "state.json")))
            self.assertFalse(any(o.lower().startswith("lifesim ") and " error:" in o.lower() for o in output), output)
        finally:
            if old1 is None:
                sys.modules.pop("sims4", None)
            else:
                sys.modules["sims4"] = old1
            if old2 is None:
                sys.modules.pop("sims4.commands", None)
            else:
                sys.modules["sims4.commands"] = old2
            sys.modules.pop("lifesim_psyche.ts4_commands", None)