# -*- coding: utf-8 -*-
"""Private, non-graphic mental-crisis state for fictional Life Simulator adults.

Panic is a time-bounded episode produced by *multiple* current states; fear
alone does not mean a panic attack. This is a gameplay model, not medical
diagnosis or advice.

Self-harm is represented through a distress / urge *signal* with available
support, never a selectable autonomous action or simulation of methods.
Off-screen incident recording requires both explicit player opt-in and a
verified external game narrative event. Nothing promotes or rewards an
incident. No injuries, gore, "techniques", or numerical achievement bonuses.
"""
import math

PANIC_MIN = 5.0
PANIC_MAX = 25.0
PANIC_COOLDOWN = 360.0
PANIC_RECOVERY = 180.0
ALLOWED_CONTENT = ("off", "muted", "full")
SUPPORT_ACTIONS = ("grounding", "trusted_person", "quiet_space",
                   "professional_support")
NOTICE = "Postava zažila závažnou psychickou epizodu. Může potřebovat podporu."
PANIC_NOTICE = "Postava prožívá panickou ataku. Pomoci může klid a podpora."


def clamp(v, lo=0.0, hi=100.0):
    return min(max(float(v), lo), hi)


def initial_state():
    return {
        "panic": {"active": False, "elapsed": 0.0, "cooldown": 0.0,
                  "recovery": 0.0, "episodes": 0},
        "distress": {"urge": 0.0, "support": 0.0, "notice": "",
                     "incidents": 0, "cooldown": 0.0,
                     "needs_support": False},
        "content_level": "muted",
    }


def validate_restore(obj):
    """Versioned, small serialized state with strict numeric bounds."""
    if not isinstance(obj, dict):
        raise ValueError("Crisis state must be a dict")
    defaults = initial_state()
    if obj.get("content_level", "muted") not in ALLOWED_CONTENT:
        raise ValueError("Unknown content mode")
    defaults["content_level"] = obj.get("content_level", "muted")
    for group, keys in (("panic", {"elapsed": 1000000.0, "cooldown": 1000000.0,
                                   "recovery": 1000000.0, "episodes": 1000000.0}),
                        ("distress", {"urge": 100.0, "support": 100.0,
                                      "cooldown": 1000000.0, "incidents": 1000000.0})):
        source = obj.get(group, {})
        if not isinstance(source, dict):
            raise ValueError("Invalid crisis state " + group)
        for name, hi in keys.items():
            v = source.get(name, defaults[group][name])
            if isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v):
                raise ValueError("Invalid crisis numeric value")
            defaults[group][name] = clamp(v, 0, hi)
    panic = obj.get("panic", {})
    if "active" in panic and not isinstance(panic["active"], bool):
        raise ValueError("Invalid panic active flag")
    defaults["panic"]["active"] = panic.get("active", False)
    distress = obj.get("distress", {})
    if "needs_support" in distress and not isinstance(distress["needs_support"], bool):
        raise ValueError("Invalid support flag")
    defaults["distress"]["needs_support"] = distress.get("needs_support", False)
    text = distress.get("notice", "")
    if not isinstance(text, str) or len(text) > 280:
        raise ValueError("Invalid private notice")
    defaults["distress"]["notice"] = text
    return defaults


def update(person, minutes):
    """Pure bounded update, called by the main simulation tick."""
    state = person["crisis"]
    pan = state["panic"]
    d = state["distress"]
    e = person["emotions"]
    m = person["meters"]
    axes = person["sliders"]
    minutes = max(0.0, min(float(minutes), 10080.0))
    if not minutes:
        return None

    anxiety = axes.get("mind.predispositions.anxiety", 0.0)
    regulation = axes.get("mind.dispositions.regulation_capacity", 0.5)
    fear = e.get("fear", 0.0)
    activation = m.get("general_arousal", 0.0)
    threat = m.get("perceived_threat", 0.0)
    stress = m.get("stress", 0.0)

    if pan["active"]:
        pan["elapsed"] += minutes
        # Early disengagement is impossible; high fear can persist and remain
        # subjectively frightening, without locking a Sim in infinite panic.
        if ((pan["elapsed"] >= PANIC_MIN and
             (fear < 48.0 or activation < 48.0 or threat < 0.16)) or
                pan["elapsed"] >= PANIC_MAX):
            pan["active"] = False
            pan["elapsed"] = 0.0
            pan["cooldown"] = PANIC_COOLDOWN
            pan["recovery"] = PANIC_RECOVERY
            e["fear"] = clamp(e["fear"] - 6.0)
            e["calm"] = clamp(e["calm"] + 5.0)
            ended = "panic_end"
        else:
            ended = None
    else:
        pan["cooldown"] = max(0.0, pan["cooldown"] - minutes)
        pan["recovery"] = max(0.0, pan["recovery"] - minutes)
        ended = None
        if (pan["cooldown"] <= 0.0 and
                fear >= 84.0 - 6.0 * anxiety + 5.0 * regulation and
                activation >= 76.0 - 5.0 * anxiety and
                threat >= 0.48 and stress >= 35.0):
            pan["active"] = True
            pan["elapsed"] = 0.0
            pan["episodes"] = min(1000000.0, pan["episodes"] + 1.0)
            e["overload"] = clamp(e["overload"] + 10.0)
            e["fear"] = clamp(e["fear"] + 6.0)
            d["notice"] = PANIC_NOTICE
            ended = "panic_start"

    # URGES do not constitute intent, completed self-harm or a diagnosis.
    # Multiple distress sources and available support matter more than a label.
    distress = (0.29 * e.get("sadness", 0.0) +
                0.21 * e.get("shame", 0.0) +
                0.19 * e.get("overload", 0.0) +
                0.16 * e.get("loneliness", 0.0) +
                0.15 * stress)
    rejection = axes.get("mind.dispositions.rejection_reactivity", 0.5)
    capacity = axes.get("mind.dispositions.regulation_capacity", 0.5)
    amplified = distress * (0.72 + 0.38 * rejection) * (1.08 - 0.30 * capacity)
    target = clamp(amplified * (1.0 - 0.75 * d["support"] / 100.0))
    d["urge"] = clamp(target + (d["urge"] - target) *
                      math.exp(-minutes / 75.0))
    d["support"] *= math.exp(-minutes / 360.0)
    d["cooldown"] = max(0.0, d["cooldown"] - minutes)
    d["needs_support"] = d["urge"] >= 65.0
    # Surface supportive information rather than a selectable harmful action.
    if d["needs_support"] and state["content_level"] != "off":
        if not d["notice"]:
            d["notice"] = "Postava prožívá silnou tíseň; pomoci může důvěryhodná osoba nebo odborná podpora."
    return ended


def support(person, action):
    """Different non-harmful supports alleviate distress; never a cure switch."""
    if action not in SUPPORT_ACTIONS:
        raise ValueError("Unknown supportive action")
    d = person["crisis"]["distress"]
    p = person["crisis"]["panic"]
    e = person["emotions"]
    m = person["meters"]
    power = {"grounding": 8.0, "trusted_person": 15.0,
             "quiet_space": 7.0, "professional_support": 19.0}[action]
    d["support"] = clamp(d["support"] + power)
    d["urge"] = clamp(d["urge"] - power * 0.65)
    e["fear"] = clamp(e["fear"] - power * 0.45)
    e["overload"] = clamp(e["overload"] - power * 0.35)
    m["perceived_threat"] = clamp(m["perceived_threat"] - power * 0.006, 0.0, 1.0)
    m["general_arousal"] = clamp(m["general_arousal"] - power * 0.50)
    if p["active"]:
        # State transition still occurs naturally after minimum episode length.
        p["recovery"] = min(PANIC_RECOVERY, p["recovery"] + 5.0)
    d["needs_support"] = d["urge"] >= 65
    d["notice"] = "Postava dostává podporu."
    return {"support": d["support"], "panic": p["active"], "urge": d["urge"]}


def set_content(person, mode):
    if mode not in ALLOWED_CONTENT:
        raise ValueError("Unknown content mode")
    person["crisis"]["content_level"] = mode
    return mode


def record_implied_incident(person, kind, opted_in=False,
                            verified=False, local_private=False):
    """OFFSCREEN only; not a choice issued by the model or by NPC autonomy.

    The game would render a neutral privacy fade and a support prompt. There
    is no animation, description, object, damage number or reward.
    """
    if kind != "self_harm" or not opted_in or not verified or not local_private:
        return False
    if person["crisis"]["content_level"] != "full":
        return False
    state = person["crisis"]["distress"]
    if state["cooldown"] > 0:
        return False
    state["incidents"] = min(1000000.0, state["incidents"] + 1.0)
    state["cooldown"] = 1440.0
    state["needs_support"] = True
    state["notice"] = NOTICE
    # Absolutely NO improvement in needs, relationships, rank or emotion is
    # awarded for a harmful episode. Only a private need-for-support marker.
    return True
