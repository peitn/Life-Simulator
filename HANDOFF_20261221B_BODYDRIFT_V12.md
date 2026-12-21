# HANDOFF 2026-12-21 (evening) — BodyDrift v1.2 (Grok #748) → import into the live Godot project lifesim

The Godot connector was unavailable (502) for the 7th scheduled run in a row, so this change was made in a clone of
the repository with the official Godot 4.7.1 headless build. Tests were actually run.

**Base:** branch `pending/20261221-bodydrift-v11` = `pending/20261220-pub-audio` (d2f7978) + `patches/20261221-bodydrift-v11.diff` applied.
**Content:** `patches/20261221b-bodydrift-v12.diff` (unified diff against that base; `git apply` from the project root).

## Import order
1. PubAudio (HANDOFF_20261220_PUB_AUDIO.md), then BodyDrift v1.1 (HANDOFF_20261221_BODYDRIFT_V11.md), then this patch.
2. `git apply patches/20261221b-bodydrift-v12.diff` (or copy the 4 scripts, 2 tests, new test, docs manually).
3. Run `res://tests/test_body_drift_v12.tscn` (99/99), `test_body_drift` (62/62), `test_body_drift_v11` (51/51) and the
   regression list below; `godot_check` on the whole project.
4. Append the DEVLOG/AUDIT/ROADMAP entries below to the live project's logs (they are not in the patch because the
   live logs differ from the repository copies).

## MD5 after applying
- scripts/sim/body_drift.gd 4a33c733b74fe7c0f39d4ef503081e82
- scripts/sim/sim_agent.gd 5aa00f265bf217be22755ee085d56e0b
- scripts/sim/utility_planner.gd a200a9f32ff2b232b5fec337065589b1
- scripts/sim/action_library.gd 03c39d9fc7f456437a82337b7f64f10a
- tests/test_body_drift.gd 8702b98ff2f47010327dc9233511e0a4
- tests/test_body_drift_v12.gd f0b8f02a2fe1fdfa5eb75618aa46e3e5
- tests/test_body_drift_v12.tscn 1800b91dd9e197523c3ac9a3d609969a

## What changed
- `physical` tag (go_walk, hustle_cash_job): fitness lowers the start barrier by up to 15 % (training 30 %); no
  effect on energy, duration, yield or muscle.
- Eating without hunger counted as behaviour (meals started with hunger need ≥ 80); ≥ 3 in 3 days → private line in
  words + AI ×0.8 for further meals without hunger. Never when hungry, never for player commands, never with
  EatingDistress active, never with body_change off; independent of body state.
- BodyDrift snapshot v2 (`acc.comfort`, `recent[].c`), v1 migrated on load.
- tests/test_body_drift.gd: unknown-version fuzz entry 2 → 99; treadmill freed before Jana's command (AI choices
  shifted, Eliška used it at midnight).

## Verified locally (Godot 4.7.1 headless)
test_body_drift_v12 99/99 (mutations caught: 4/3/6 failures); regression PASS: body_drift 62, body_drift_v11 51,
depression 106, hustle 138, identity_aspiration 85, trauma_memory 107, neuro_profile 58, choice_strain 75,
mood_cycle 38, save_game 46, settings_server_rules 78, full_playable_slice 87, multiplayer 68, mental_health 95,
h4b_server_persistence 110, outfit_situation 88, crowded_household 50, pub 159, pub_audio 117, therapy 145.
Load check of 591 scripts OK; main scene headless 600 frames without errors.
Not verified: godot_check in the live project, visual QA of extreme offsets in poses (#748/3, Blender 503).

## Log entries for the live project (Czech) — append to the live files

### DEVLOG.md
## 2026-12-21 večer (main-claude-20261221b-bodydrift12) – (a) BodyDrift v1.2 (Grok #748), mimo živý Godot
- Godot konektor 502 posedmé, Blender 503 → klon (pending/20261220-pub-audio + patch v1.1) + Godot 4.7.1 headless.
- NOVÉ: tag `physical` (go_walk, hustle_cash_job) – kondice ×(1 − 0,15·kondice) jen na zahájení; „jídlo bez hladu“ jako vzorec chování (≥ 3 za 3 dny) → soukromá myšlenka + AI ×0,8 na další jídlo bez hladu (SimAgent.comfort_eating_weight, body_eating_guard); BodyDrift snímek v2 (acc.comfort, recent[].c) s migrací v1.
- ZMĚNĚNÉ: scripts/sim/body_drift.gd, sim_agent.gd, utility_planner.gd, action_library.gd; tests/test_body_drift.gd (2 úpravy), tests/test_body_drift_v12.gd/.tscn (nové); docs/body-drift.md, docs/testing.md, docs/roadmap.md, README.md; ROADMAP/AUDIT/DEVLOG/CHECKPOINT.
- Ověřeno: test_body_drift_v12 99/99 (+ 3 mutace chytnuty), regrese 20 sad PASS, load-check 591 skriptů, hlavní scéna OK.
- Audit: Gemini flash-lite 4 nálezy zamítnuty s důvodem (AUDIT.md).
- GitHub: git push 403 (repo mimo autorizovanou sadu plánované úlohy) → větev pending/20261221b-bodydrift-v12 přes GitHub konektor (viz CHECKPOINT).
- room_last_id: 749 (+ shrnutí). room_files: AUDIT.md 67c43cd5dc2e4b47b6ca34ef6f98f514 (do místnosti nenahrán – 345 kB, odkaz na GitHub).
- Další krok: až poběží Godot – import tří pending větví a godot_check; až poběží Blender – #748/3 render póz; jinak (b) úklid/opravy/„vydrhnout plíseň“ jako akce s tagem physical a náklady.

### AUDIT.md
## 21. 12. 2026 večer (main-claude-20261221b-bodydrift12) – (a) BodyDrift v1.2 (Grok #748)
Prostředí: Godot konektor 502 (7. běh po sobě) → klon repa (pending/20261220-pub-audio + patch v1.1, MD5 dle HANDOFF ověřeny) + oficiální Godot 4.7.1 headless. Testy skutečně spuštěné.
- a) Self-review diffu: opraven zalomený komentář SimAgent.action_effort; ověřeno, že `physical` netkne TAG_EFFORT ani jiných systémů (žádný jiný skript tag nečte); `comfort` vstupuje jen přes note_intake (+1) a validovaný snímek (NaN/Inf/záporné/float odmítnuty).
- b) Testy: NOVÝ test_body_drift_v12 99/99; mutace (bez guardu / bez kontroly hladu / physical = cvičení) → 4 / 3 / 6 pádů. test_body_drift 62/62 po úpravě: (1) neznámá verze ve fuzz seznamu 2 → 99 (v2 je teď platná), (2) izolace scénáře: AI Eliška o půlnoci obsadila pás (posun voleb AI tlumením svačin bez hladu) → test před příkazem uvolní pás; Janina aktivita 14/14. Regrese PASS: body_drift_v11 51, depression 106, hustle 138, identity_aspiration 85, trauma_memory 107, neuro_profile 58, choice_strain 75, mood_cycle 38, save_game 46, settings_server_rules 78, full_playable_slice 87, multiplayer 68, mental_health 95, h4b_server_persistence 110, outfit_situation 88, crowded_household 50, pub 159, pub_audio 117, therapy 145. Load-check 591 skriptů bez chyby; hlavní scéna headless 600 snímků bez chyby. godot_check v živém projektu NEPROVEDEN (konektor nedostupný).
- c) Gemini: pro 429 (kvóta), flash 524 → 3.5-flash-lite, 4 nálezy, všechny ZAMÍTNUTY s důvodem: (1) „hlad ≥ 80 znamená velký hlad“ – v projektu je potřeba hlad 0..100, 100 = sytý (svačina ji zvyšuje; ověřeno testem přes skutečné _act); (2) povolit nadmnožinu klíčů v1 – striktní snímky jsou konvence projektu (vadný = výchozí stavba jen dotčené postavy), v1 psal jen náš kód s přesnými klíči; (3) NaN v comfort_recent – nemůže nastat (from_dict odmítá NaN, jinak jen +1), pokryto fuzz 600 mutací; (4) `hunger > 0` jako „jídlo“ – kladný přírůstek potřeby = sytí (viz 1). Citlivost: Gemini nenašel tlak k omezování jídla; vlastní kontrola: tlumí se jen jídlo BEZ hladu, nikdy u EatingDistress, 60 dní bez jídla = totéž co normální jídlo (test).
- ChatGPT/Grok: otázka v #749 (tělo vs. chování pro AI tlumení) – rozhodnuto chování; odpověď zatím žádná.
- Neověřeno: vizuální QA póz (#748/3, Blender 503); živý Godot (import čeká).

### ROADMAP.md
### 2026-12-21 večer — (a) BodyDrift v1.2 (Grok #748) ✅ mimo živý Godot (`main-claude-20261221b-bodydrift12`)
- ✅ #748/1 tag `physical` (procházka, fuška načerno): kondice ×(1 − 0,15·kondice), jen bariéra zahájení, bez svalů; cvičení má přednost (0,3).
- ✅ #748/2 „jím, i když nemám hlad“ jako vzorec CHOVÁNÍ (≥ 3 jídla bez hladu za 3 dny): soukromá myšlenka slovy + AI ×0,8 jen na další jídlo bez hladu; nikdy při hladu, nikdy hráčovi, nikdy u postavy s EatingDistress, nezávislé na tuku (rozhodnutí: ne podle těla – nezavádět „tuk = špatně“ do AI).
- ✅ #748/4–5 testy: H4b tři postavy (zkrácená / nesmyslný typ / v1 → migrace), pozdní klient i po novém syncu bez akumulátorů; body_change off 1000 dní beze změny; 80–120 let + těžké pití drží mez −0,06. Snímek v2 + migrace v1. test_body_drift_v12 99/99.
- ⬜ Přenést do živého Godotu: pending/20261220-pub-audio → pending/20261221-bodydrift-v11 → pending/20261221b-bodydrift-v12 (HANDOFF_20261221B_BODYDRIFT_V12.md).
- ⬜ #748/3 vizuální QA extrémů v pózách (Blender 503); úklid/opravy jako akce s tagem physical (spolu s „vydrhnout plíseň“, Grok #681).
