# -*- coding: utf-8 -*-
"""The Sims 4 console command proof-of-connection (early alpha).

Requires a real TS4 installation to verify registration. Every command acts
ONLY on an explicit Sim ID. This build does not alter vanilla interactions,
autonomy, gameplay relationship scores or HUD. No game-library binary shipped.
"""
from .core import LifeSimPsychology, SLIDERS, EMOTIONS, WORLDVIEW_TOPICS
from . import storage, profiles
from .real_social_events import VerifiedSocialEventBridge
from .ts4_live_bridge import Sims4LiveBridge
from . import ts4_s4cl_hooks as _S4CL

_STATE = LifeSimPsychology()
_EVENT_BRIDGE = VerifiedSocialEventBridge(_STATE)
_LIVE = Sims4LiveBridge(lambda: _STATE, lambda: _EVENT_BRIDGE)
_S4CL.connect_live(_LIVE)
try:
    _stored_runtime_config = storage.load_runtime_config()
    if _stored_runtime_config is not None:
        _LIVE.load_config(_stored_runtime_config)
except (OSError, ValueError, TypeError):
    # Safe disabled config on invalid, stale, or inaccessible file.
    pass

try:
    import sims4.commands as _commands
except ImportError:
    _commands = None


def _show(connection, message):
    if _commands is None:
        return
    _commands.output(str(message), connection)


if _commands is not None:
    @_commands.Command("lifesim.help", command_type=_commands.CommandType.Live)
    def ls_help(_connection=None):
        _show(_connection,
              "lifesim.list / lifesim.inspect SIM / lifesim.set SIM AXIS VALUE / "
              "lifesim.emotion SIM NAME VALUE / lifesim.event SIM KIND TARGET / "
              "lifesim.link SIM TARGET / lifesim.talk SIM TARGET TOPIC / "
              "lifesim.tick SIM MINUTES / lifesim.save / lifesim.load / lifesim.import SIM / lifesim.meter SIM AXIS VALUE / lifesim.adult SIM AGE / lifesim.crisis SIM / lifesim.support SIM ACTION / lifesim.content SIM MODE / lifesim.bind outcome|action KIND TUNING_ID / lifesim.autonomy status|on|followup|off / lifesim.observe on|off|list")
        _show(_connection, "S4CL event observer: %s. Automatic safe action queue: OFF until "
                           "verified interaction tunings are mapped AND opted in." %
              ("available" if _S4CL.S4CL_AVAILABLE else "unavailable"))
        _show(_connection, "The Sims gameplay integration is experimental; "
                           "no vanilla autonomy rewrite or native mood buffs are installed.")

    @_commands.Command("lifesim.list", command_type=_commands.CommandType.Live)
    def ls_list(_connection=None):
        _show(_connection, "Slider axes: %d | emotional meters: %d | tracked Sims: %d" %
              (len(SLIDERS), len(EMOTIONS), len(_STATE.people)))
        _show(_connection, "Example: lifesim.set 1234 mind.self_defectiveness 0.8")
        _show(_connection, "Worldview: " + ", ".join(WORLDVIEW_TOPICS))

    @_commands.Command("lifesim.inspect", command_type=_commands.CommandType.Live)
    def ls_inspect(sim_id: str = None, _connection=None):
        try:
            p = _STATE.person(sim_id)
            top = sorted(p["emotions"], key=lambda x: p["emotions"][x],
                         reverse=True)[:5]
            _show(_connection, "ID=%s | emotions=%s | memories=%d | links=%d" %
                  (sim_id, [(t, round(p["emotions"][t], 1)) for t in top],
                   len(p["memories"]), len(p["relationships"])))
        except Exception as ex:
            _show(_connection, "LifeSim inspect error: " + str(ex))

    @_commands.Command("lifesim.set", command_type=_commands.CommandType.Live)
    def ls_set(sim_id: str = None, axis: str = None, value: float = 0.5,
               _connection=None):
        try:
            v = _STATE.set_slider(sim_id, axis, value)
            _show(_connection, "Private slider %s for %s = %.3f" % (axis, sim_id, v))
        except Exception as ex:
            _show(_connection, "LifeSim set error: " + str(ex))

    @_commands.Command("lifesim.emotion", command_type=_commands.CommandType.Live)
    def ls_emotion(sim_id: str = None, axis: str = None, value: float = 0.0,
                   _connection=None):
        try:
            v = _STATE.set_emotion(sim_id, axis, value)
            _show(_connection, "Emotion %s for %s = %.1f/100" % (axis, sim_id, v))
        except Exception as ex:
            _show(_connection, "LifeSim emotion error: " + str(ex))

    @_commands.Command("lifesim.event", command_type=_commands.CommandType.Live)
    def ls_event(sim_id: str = None, kind: str = None, target: str = "",
                 _connection=None):
        try:
            vals = _STATE.event(sim_id, kind, target or None)
            _show(_connection, "Event=%s, emotion(s): %s" % (kind, str(
                sorted(vals.items(), key=lambda x: x[1], reverse=True)[:4])))
        except Exception as ex:
            _show(_connection, "LifeSim event error: " + str(ex))

    @_commands.Command("lifesim.link", command_type=_commands.CommandType.Live)
    def ls_link(sim_id: str = None, target: str = None, _connection=None):
        try:
            _show(_connection, "Social dynamics: " +
                  str(_STATE.social_scores(sim_id, target)))
        except Exception as ex:
            _show(_connection, "LifeSim link error: " + str(ex))

    @_commands.Command("lifesim.talk", command_type=_commands.CommandType.Live)
    def ls_talk(listener: str = None, speaker: str = None,
                topic: str = None, _connection=None):
        try:
            delta = _STATE.discuss(listener, speaker, topic)
            _show(_connection, "Belief shifted by %.5f (bounded)" % delta)
        except Exception as ex:
            _show(_connection, "LifeSim talk error: " + str(ex))

    @_commands.Command("lifesim.tick", command_type=_commands.CommandType.Live)
    def ls_tick(sim_id: str = None, minutes: float = 60.0, _connection=None):
        try:
            _STATE.tick(sim_id, minutes)
            _show(_connection, "Advanced psyche clock %s by %.1f minutes" %
                  (sim_id, minutes))
        except Exception as ex:
            _show(_connection, "LifeSim tick error: " + str(ex))

    @_commands.Command("lifesim.save", command_type=_commands.CommandType.Live)
    def ls_save(_connection=None):
        try:
            _show(_connection, "Private JSON written: " + storage.save(_STATE))
        except Exception as ex:
            _show(_connection, "LifeSim save error: " + str(ex))

    @_commands.Command("lifesim.load", command_type=_commands.CommandType.Live)
    def ls_load(_connection=None):
        global _STATE, _EVENT_BRIDGE
        try:
            _STATE = storage.load()
            _EVENT_BRIDGE = VerifiedSocialEventBridge(_STATE)
            _LIVE.reset_core()
            _show(_connection, "Private psychology records loaded: %d" %
                  len(_STATE.people))
        except Exception as ex:
            _show(_connection, "LifeSim load error: " + str(ex))
    @_commands.Command("lifesim.import", command_type=_commands.CommandType.Live)
    def ls_import(sim_id: str = None, _connection=None):
        try:
            profiles.import_file(_STATE, sim_id, storage.data_path())
            _show(_connection, "Imported verified psychological slider patch for " + str(sim_id))
        except Exception as ex:
            _show(_connection, "LifeSim import error: " + str(ex))
    @_commands.Command("lifesim.meter", command_type=_commands.CommandType.Live)
    def ls_meter(sim_id: str = None, axis: str = None, value: float = 0.0,
                 _connection=None):
        try:
            v = _STATE.set_meter(sim_id, axis, value)
            _show(_connection, "Private state meter %s for %s = %.2f" % (axis, sim_id, v))
        except Exception as ex:
            _show(_connection, "LifeSim meter error: " + str(ex))

    @_commands.Command("lifesim.adult", command_type=_commands.CommandType.Live)
    def ls_adult(sim_id: str = None, age: int = 0, _connection=None):
        try:
            _STATE.set_adult_age(sim_id, int(age))
            _show(_connection, "Prototype adult age configured (unverified by TS4 SimInfo): " + str(age))
        except Exception as ex:
            _show(_connection, "LifeSim age error: " + str(ex))

    @_commands.Command("lifesim.social", command_type=_commands.CommandType.Live)
    def ls_social(_connection=None):
        _show(_connection, "Real social-event bridge is available in Python, "
            "but no actual TS4 completed-interaction hook is installed. "
            "Simulated social scores via lifesim.link; do not claim native autonomy.")
    @_commands.Command("lifesim.crisis", command_type=_commands.CommandType.Live)
    def ls_crisis(sim_id: str = None, _connection=None):
        try:
            state = _STATE.crisis_status(sim_id)
            # Only a local command in the game: never publish to another user.
            _show(_connection, "Private crisis state %s: panic=%s, support_needed=%s, mode=%s" %
                  (sim_id, state["panic"]["active"],
                   state["distress"]["needs_support"], state["content_level"]))
        except Exception as ex:
            _show(_connection, "LifeSim crisis read error: " + str(ex))

    @_commands.Command("lifesim.support", command_type=_commands.CommandType.Live)
    def ls_support(sim_id: str = None, action: str = None, _connection=None):
        try:
            response = _STATE.support_crisis(sim_id, action)
            _show(_connection, "Support offered to %s: %s" % (sim_id, str(response)))
        except Exception as ex:
            _show(_connection, "LifeSim support error: " + str(ex))

    @_commands.Command("lifesim.content", command_type=_commands.CommandType.Live)
    def ls_content(sim_id: str = None, mode: str = None, _connection=None):
        try:
            level = _STATE.set_crisis_content(sim_id, mode)
            _show(_connection, "Private mental-health content setting for %s: %s" %
                  (sim_id, level))
        except Exception as ex:
            _show(_connection, "LifeSim content error: " + str(ex))
    @_commands.Command("lifesim.bind", command_type=_commands.CommandType.Live)
    def ls_bind(group: str = None, kind: str = None, tuning_id: str = None,
                _connection=None):
        """Explicitly map a VERIFIED game tuning id to a safe event or action."""
        try:
            if group == "outcome":
                group = "outcomes"
            elif group == "action":
                group = "actions"
            result = _LIVE.bind(group, kind, tuning_id)
            storage.save_runtime_config(_LIVE.settings)
            _show(_connection, "Mapped %s:%s -> %s. No game actions queued." %
                  (group, kind, result))
        except Exception as ex:
            _show(_connection, "LifeSim bind error: " + str(ex))

    @_commands.Command("lifesim.autonomy", command_type=_commands.CommandType.Live)
    def ls_autonomy(mode: str = "status", _connection=None):
        """Live actions require S4CL, exact trusted tuning mappings and opt-in."""
        try:
            if mode == "on":
                _LIVE.turn_on(True, followup=False)
            elif mode == "followup":
                if not _S4CL.S4CL_AVAILABLE:
                    raise RuntimeError("Sims4CommunityLibrary is unavailable")
                _LIVE.turn_on(True, followup=True)
            elif mode == "off":
                _LIVE.turn_on(False)
            elif mode != "status":
                raise ValueError("Modes: status, on, followup, off")
            _show(_connection, "LifeSim TS4 real outcome bridge: " +
                  str(_LIVE.status()) + " (S4CL=%s)" % _S4CL.S4CL_AVAILABLE)
        except Exception as ex:
            _show(_connection, "LifeSim autonomy error: " + str(ex))

    @_commands.Command("lifesim.scores", command_type=_commands.CommandType.Live)
    def ls_scores(sim_id: str = None, target: str = None, _connection=None):
        try:
            ratings = _LIVE.director.evaluate(sim_id, target)
            _show(_connection, "Private psychological autonomy scores %s -> %s: %s" %
                  (sim_id, target, str(ratings)))
        except Exception as ex:
            _show(_connection, "LifeSim scores error: " + str(ex))
    @_commands.Command("lifesim.observe", command_type=_commands.CommandType.Live)
    def ls_observe(mode: str = "list", _connection=None):
        """Discover safe game Tuning IDs locally, without guessing them."""
        try:
            if mode == "on" and not _S4CL.S4CL_AVAILABLE:
                raise RuntimeError("Sims4CommunityLibrary is unavailable")
            recent = _LIVE.observe(mode)
            _show(_connection, "Successful actual interaction tuning IDs (recent only): "
                  + str(recent) + " | inspection=%s" % _LIVE.inspect_tunings)
        except Exception as ex:
            _show(_connection, "LifeSim observe error: " + str(ex))
