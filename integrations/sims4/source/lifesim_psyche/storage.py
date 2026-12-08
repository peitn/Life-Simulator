# -*- coding: utf-8 -*-
"""Local-only, atomic JSON save of opt-in fictional psychology state."""
import json
import os
from .core import LifeSimPsychology

MAX_FILE = 8 * 1024 * 1024


def data_path():
    override = os.environ.get("LIFESIM_TS4_DATA_DIR", "")
    if override:
        return override
    candidate = os.path.join(os.path.expanduser("~"), "Documents",
                             "Electronic Arts", "The Sims 4")
    if os.path.isdir(candidate):
        return os.path.join(candidate, "LifeSimPsychology")
    return os.path.join(os.path.expanduser("~"), "LifeSimPsychology")


def save(psyche, folder=None):
    dest_dir = folder or data_path()
    if not os.path.isdir(dest_dir):
        os.makedirs(dest_dir)
    output = os.path.join(dest_dir, "state.json")
    tmp = output + ".tmp"
    text = json.dumps(psyche.serialize(), ensure_ascii=False, sort_keys=True,
                      separators=(",", ":"), allow_nan=False)
    if len(text.encode("utf-8")) > MAX_FILE:
        raise ValueError("Exceeded maximum state file size")
    with open(tmp, "w", encoding="utf-8") as stream:
        stream.write(text)
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, output)
    return output


def load(folder=None):
    output = os.path.join(folder or data_path(), "state.json")
    if not os.path.isfile(output):
        return LifeSimPsychology()
    if os.path.getsize(output) > MAX_FILE:
        raise ValueError("State file too large")
    with open(output, "r", encoding="utf-8") as stream:
        return LifeSimPsychology.restore(json.load(stream))

def save_runtime_config(settings, folder=None):
    """Store mappings but NOT automatic opt-in across game restarts."""
    dest_dir = folder or data_path()
    if not os.path.isdir(dest_dir):
        os.makedirs(dest_dir)
    payload = dict(settings)
    payload["enabled"] = False
    payload["auto_followup"] = False
    raw = json.dumps(payload, ensure_ascii=False, sort_keys=True, allow_nan=False)
    if len(raw.encode("utf-8")) > 16 * 1024:
        raise ValueError("Runtime config is too large")
    output = os.path.join(dest_dir, "runtime_config.json")
    tmp = output + ".tmp"
    with open(tmp, "w", encoding="utf-8") as file:
        file.write(raw)
        file.flush()
        os.fsync(file.fileno())
    os.replace(tmp, output)
    return output


def load_runtime_config(folder=None):
    path = os.path.join(folder or data_path(), "runtime_config.json")
    if not os.path.exists(path):
        return None
    if os.path.getsize(path) > 16 * 1024:
        raise ValueError("Runtime config file too large")
    with open(path, "r", encoding="utf-8") as file:
        return json.load(file)
