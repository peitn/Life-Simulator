# -*- coding: utf-8 -*-
"""Strict transfer of companion-editor JSON profiles into private Sims4 kernel."""
import json
import os
from .core import SLIDERS, EMOTIONS, METERS, BOOL_FIELDS, WORLDVIEW_TOPICS, WORLDVIEW_VALUES

FORMAT = "lifesim-ts4-profile-v1"
MAX_PROFILE = 128 * 1024


def apply_patch(core, sim_id, patch):
    if not isinstance(patch, dict) or patch.get("format") != FORMAT:
        raise ValueError("Unrecognized profile patch")
    if patch.get("sim_id") not in (sim_id, None, ""):
        raise ValueError("Profile belongs to a different Sim ID")
    age = patch.get("adult_age")
    if age is not None:
        core.set_adult_age(sim_id, age)
    mode = patch.get("crisis_content", "muted")
    if mode != "full" or age is not None:
        core.set_crisis_content(sim_id, mode)
    for axis, value in patch.get("sliders", {}).items():
        if axis in SLIDERS and (not SLIDERS[axis].get("adult_only") or age is not None):
            core.set_slider(sim_id, axis, value)
    for axis, value in patch.get("flags", {}).items():
        if axis in BOOL_FIELDS and (not BOOL_FIELDS[axis].get("adult_only") or age is not None):
            core.set_flag(sim_id, axis, value)
    for axis, value in patch.get("meters", {}).items():
        if axis in METERS and (not METERS[axis].get("adult_only") or age is not None):
            core.set_meter(sim_id, axis, value)
    for axis, value in patch.get("emotions", {}).items():
        if axis in EMOTIONS:
            core.set_emotion(sim_id, axis, value)
    for axis, value in patch.get("worldview", {}).items():
        if axis in WORLDVIEW_TOPICS and "personality.worldview." + axis in SLIDERS:
            core.set_slider(sim_id, "personality.worldview." + axis, value)
    for axis, value in patch.get("values", {}).items():
        if axis in WORLDVIEW_VALUES and "personality.values." + axis in SLIDERS:
            core.set_slider(sim_id, "personality.values." + axis, value)
    return core.person(sim_id)


def import_file(core, sim_id, folder):
    file = os.path.join(folder, "profile_patch.json")
    if os.path.getsize(file) > MAX_PROFILE:
        raise ValueError("Profile patch too large")
    with open(file, "r", encoding="utf-8") as source:
        patch = json.load(source)
    return apply_patch(core, sim_id, patch)