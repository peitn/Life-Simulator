# HANDOFF 2026-12-21 — BodyDrift v1.1 (Grok #738) → import do živého Godot projektu lifesim

Godot konektor byl 18.–21. 12. nedostupný (502, 6 běhů po sobě), proto vznikla tato změna v klonu repa s oficiálním
Godot 4.7.1 headless. **Základ:** větev `pending/20261220-pub-audio` (d2f7978 = main 8df925c + PubAudio).
**Obsah:** `patches/20261221-bodydrift-v11.diff` (unified diff proti d2f7978, `git apply` z kořene projektu).

## Pořadí importu
1. Nejdřív PubAudio (HANDOFF_20261220_PUB_AUDIO.md), pak tento patch.
2. Ověřit, že živé soubory `scripts/sim/body_drift.gd`, `scripts/sim/sim_agent.gd`, `scripts/sim/utility_planner.gd`
   se od 8df925c nezměnily (živý projekt se od 18. 12. ráno neměnil – CHECKPOINT BodyDrift v1).
3. `git apply patches/20261221-bodydrift-v11.diff` (nebo ruční přenos 3 skriptů + nového testu + dokumentace).
4. Spustit `res://tests/test_body_drift_v11.tscn` (51/51) a regresi níže; godot_check.

## MD5 po aplikaci
- scripts/sim/body_drift.gd 4810d7593005387d2f5faed3afa5ec36
- scripts/sim/sim_agent.gd 89c7247aa1ba57a58325e2901fe0e303
- scripts/sim/utility_planner.gd 6460ebc041217467334e3db7631c930a
- tests/test_body_drift_v11.gd 84a80e2c2ac9e8c161b760db2e61576c
- tests/test_body_drift_v11.tscn b50b4065d6c3323d30b2bad29e926582

## Ověřeno lokálně (Godot 4.7.1 headless)
test_body_drift_v11 51/51; regrese PASS: body_drift 62, depression 106, neuro_profile 58, choice_strain 75,
mood_cycle 38, save_game 46, settings_server_rules 78, full_playable_slice 87, multiplayer 68, mental_health 95,
h4b_server_persistence 110, outfit_situation 88, pub_audio 117, pub 159, crowded_household 50. Hlavní scéna OK.
Neověřeno: celoprojektový godot_check (lokální load-check nedoběhl v limitu), vizuální QA (#738/3).
