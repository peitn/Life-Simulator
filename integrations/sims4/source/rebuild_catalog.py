# -*- coding: utf-8 -*-
"""Rebuild the TS4 companion catalogue from an UNMODIFIED Godot schema export.

Extras are explicitly marked `source='sims4_extension'` and never pretend
the original GDScript CharacterSchema already contains them. Reproducible.
"""
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parent
BASE = ROOT / "godot_psyche_source_v20.json"
GENERATED = ROOT / "lifesim_psyche_catalog.json"

ADDED_SLIDERS = [
    ("mind.social.understanding_willingness",
     "Ochota porozumět druhému i při nesouhlasu", 0.5, "social"),
    ("mind.social.perspective_taking",
     "Schopnost zvažovat pohled druhého člověka", 0.5, "social"),
    ("mind.social.empathic_concern",
     "Empatický zájem o prožívání druhého", 0.5, "social"),
    ("identity.libido", "Libido (dlouhodobá sexuální touha)", 0.5, "adult_intimacy"),
    ("identity.drive_dysregulation",
     "Obtíže s regulací sexuálního puzení (není diagnóza)", 0.0, "adult_intimacy"),
]
ADDED_FLAGS = [
    ("identity.asexual", "Asexualita (nezávislá na libidu)", False),
    ("identity.aromantic", "Aromanticita (nezávislá na sexualitě)", False)
]
DYNAMIC_METERS = [
    {"id": "general_arousal", "label": "Celková tělesná aktivace – arousal",
     "min": 0, "max": 100, "default": 8, "tau_minutes": 40, "section": "physiology"},
    {"id": "positive_arousal", "label": "Příjemná aktivace / vzrušení (ne sexuální)",
     "min": 0, "max": 100, "default": 0, "tau_minutes": 90, "section": "physiology"},
    {"id": "stress", "label": "Stres",
     "min": 0, "max": 100, "default": 0, "tau_minutes": 220, "section": "physiology"},
    {"id": "perceived_threat", "label": "Subjektivní vnímaná hrozba",
     "min": 0, "max": 1, "default": 0, "tau_minutes": 25, "section": "physiology"},
    {"id": "sexual_arousal", "label": "Sexuální vzrušení (není souhlas)",
     "min": 0, "max": 100, "default": 0, "tau_minutes": 160,
     "section": "adult_intimacy", "adult_only": True},
    {"id": "sexual_preoccupation", "label": "Zaměstnání mysli sexuálními podněty",
     "min": 0, "max": 100, "default": 0, "tau_minutes": 220,
     "section": "adult_intimacy", "adult_only": True},
]
EXTRA_EVENTS = {
    "active_listening": {"calm": 5.0, "safety": 8.0, "hope": 5.0,
                         "uncertainty": -5.0},
    "perspective_taken": {"compassion": 8.0, "anger": -3.0,
                          "frustration": -3.0},
    "clarified": {"uncertainty": -8.0, "frustration": -5.0},
    "excited_positive": {"joy": 9.0, "excitement": 14.0},
}
EXTRA_RELATION_EVENTS = {
    "active_listening": 4.0,
    "perspective_taken": 2.0,
    "clarified": 2.0,
}


def rebuild():
    base = json.loads(BASE.read_text(encoding="utf-8"))
    catalogue = json.loads(json.dumps(base))
    existing = {x["path"] for x in catalogue["slider_definitions"]}
    for path, label, default, section in ADDED_SLIDERS:
        if path in existing:
            raise ValueError("Extension conflicts with original GDScript field: " + path)
        catalogue["slider_definitions"].append({
            "path": path, "kind": "slider", "label": label,
            "min": 0.0, "max": 1.0, "default": default,
            "private": True, "source": "sims4_extension",
            "section": section, "adult_only": section == "adult_intimacy"
        })
    for path, label, default in ADDED_FLAGS:
        if path in existing:
            raise ValueError("Extension conflicts with original field: " + path)
        catalogue["slider_definitions"].append({
            "path": path, "kind": "bool", "label": label, "default": default,
            "private": True, "source": "godot_identity", "section": "adult_intimacy",
            "adult_only": True
        })
    catalogue["dynamic_meters"] = DYNAMIC_METERS
    catalogue["added_emotion_events"] = EXTRA_EVENTS
    catalogue["added_relation_events"] = EXTRA_RELATION_EVENTS
    catalogue["extension_version"] = 2
    catalogue["catalog_provenance"] = {
        "core": "original Godot v20 schema+original psyche models",
        "extra_social": "new independent Sims 4 integration controls",
        "identity_intimacy": "mirrors original CharacterSchema.identity fields",
        "dynamic": "mirrors separate MentalState and IntimacyState axes; first portable approximation"
    }
    GENERATED.write_text(json.dumps(catalogue, ensure_ascii=False,
                                    sort_keys=True, indent=2), encoding="utf-8")
    numeric = sum(x["kind"] == "slider" for x in catalogue["slider_definitions"])
    toggles = sum(x["kind"] == "bool" for x in catalogue["slider_definitions"])
    print("Rebuilt", len(catalogue["slider_definitions"]), "fields:",numeric,"numeric;",
          toggles,"switches;",len(catalogue["dynamic_meters"]),"dynamic meters.")
    return catalogue


if __name__ == "__main__":
    rebuild()
