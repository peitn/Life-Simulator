# Testing

Every system comes with an automated test. Tests are scenes in `tests/`, built on `test_base.gd`
(`check()`, wait for a condition, summary, exit code). A watchdog stops a test that hangs.

## Running

```bash
# one test
godot --headless --path . res://tests/test_head.tscn

# all tests
for t in tests/test_*.tscn; do godot --headless --path . "res://$t" || echo "FAILED: $t"; done

# long-run simulation of the household (N game days) with a per-character report
godot --headless --path . -- --test 14

# the same with the FCCS social-modulation experiment (needs the FCCS brain service)
godot --headless --path . -- --test 14 --fccs
```

Generate the audio first (`tools/build_audio.gd`). Some tests check that the sound files exist.

## Test suite

| Test | Checks | Last known |
|---|---|---|
| `test_money_gossip` | Money-secret gossip: catalogue (true only, addiction gate, no detail aloud), witnesses and content setting, spreading, no fabricated money rumours, snapshot validation, confessions create no rumour, discovery → witnesses, `rumor_tip` gates and distribution (~30 % at belief 0.6), exposure through `main._apply_gossip_event`, injected event with addiction off, HUD without numbers, performance | 53/53 (28 Nov 2026) |
| `test_household_score` | Adaptive music "Tíha": snapshot quantisation and sanitising (invalid input, fuzz 300), layer targets and cap, hysteresis, listening source offline / host / client (stubs), stem and SFX files (equal 32 s length, format, level, loop seam), real household scene (money, cold war, low mood with content settings, secrets from four systems, letters from reminders, eviction notices and police), private `net_detail` vs. public replication, director with the real AudioManager (entry, layers, letter cue only on change, smooth fades, settings toggle, exit, stop), leaving / returning sounds, performance | 114 |
| `test_lot_walls` | B2 walls: rules (types, geometry, surroundings, furniture, access, reachability/sealing, money, limit), items vs. walls, refunds and rewind, save v2 + v1 migration and invalid snapshots, restore with drops, public snapshot fuzz (300), performance, wall nodes and disk save on the starter lot, wall tool UI, real ENet (client builds via server, forged RPCs, wall rate limit, late join, demolition) | 128 |
| `test_lot_buy` | Lot grid rules on the starter lot (walls, doors, path, access zones, access through walls, indoor/outdoor, rugs), budget and item limit, resale and rewind, move, appeal moodlets, item quality during real sleep, performance, determinism, save round trip and old/corrupt saves, refund cap, snapshot fuzz, real ENet server with two clients (authority, replication, late join, forged requests, rate limit, object index parity), buy-mode UI | 111 ✅ |
| `test_betrayal_wound` | Betrayal aftermath: wound opening and repeat betrayal, time healing and rewind, alcohol numbing/rebound/tolerance, reminders, support/repair, intrusive questions and framed self-blame, bounded behaviour multipliers, content-off neutrality, save fuzzing, scene integration (on_betrayal, inner voice, gossip and seeing them together, confiding, apology, GameSave round trip) | 102/102 (21 Nov 2026) |
| `test_betrayal_privacy_enet` | Real ENet server + two clients: the wound exists only on the server, the owner gets words only, the other player gets nothing private about another character | 13/13 (21 Nov 2026) |
| `test_rivalry` | Rivalry: composition/decay/rewind, sources, slander gates, listener defense, hatchet, limits, strict snapshot (18 malformed variants), 300-case save fuzz, GossipNetwork.slander (truth first, fabrication, content gating, doubt, report), real household: player slander (seen through → reported → payback rivalry), credulous listener, server rejections, AI scores, hatchet, manipulation defense, betrayal → rival, disk save/load, performance | 152/152 (exit 0, ~17 s) |
| `test_slander_cross_player` | Slander across players: SlanderPolicy units (ownership, types, per-character and global limits, TTL boundary, rewind, victim cap, client sanitising), fuzz (400 verdicts, 300 packets), offline unchanged, real ENet (dedicated server + 2 clients: deferred impact, owner-only delivery, forged verdicts, believe / tell / default expiry, victim cap via `handle_command`) and a listen host – 97 checks |
| `test_mental_health` | Stress, three-component anxiety, involuntary panic with no player lock-out, coping trade-offs and non-dominance, anti-farming, exposure, intrusive thoughts, witnesses (help versus stigma), content settings | 95 ✅ |
| `test_depression` | Separate wanting, liking and vigour, prediction error, habituation with no ceiling, shared relief budget, episodes, relapse scar, commands never refused, content caps; episode severity bands (23 October) | 106 ✅ |
| `test_reconciliation` | Grudges slow warming, decay by personality, apology sincerity from behaviour, apology spam, AI apologies from guilt, healing over time | 58 ✅ |
| `test_household_dynamics` | Run 15: friction rules, cooldowns and irritability, complaints as conversation tone, mood weight and de-escalation, soft stress ceiling for arguments, memory text by direction, shared moments (cooldown, grudge gate), dishes only after real cooking, neglect and drift; **long run 16 seeds × 14 days** of the starting household with mean and spread (arguments 20–40 %, no all-hostile or all-idyllic seed, pairs differ, mood gradient, rare extreme stress, no critical needs) and determinism | 78 ✅ |
| `test_crowded_household` | Crowded household tuning (23 October): sensory profile, joy and anticipation threshold, soft stress ceiling, alcohol window, panic refractory time, noise rules; 7 characters × 2 seeds × 14 days | 50 ✅ |
| `test_household_matrix` | Run 23, slow: 4 / 6 / 8 characters × 4 seeds × 30 days with mean ± spread, extreme-stress streaks, depression saturation, drinking, relationship spiral and spread; determinism | 118 ✅ (27 October 2026; criteria remapped after H5, see below) |
| `test_withdrawal_avoidance` | Withdrawal by episode severity, the joy cap of severe episodes, conflict avoidance from stress and depression (topics off: stress only), the planner avoiding a person the character is sore at, apologies unaffected, swallowed complaints with their rumination cost | 22 ✅ |
| `test_neuro_profile` | Psyche A (27 October 2026): schema v9 `mind.neuro` validation and migration, mental-health off rejects the mind, neutral character exactly unchanged, continuous bounded effects of all 15 axes, full > muted > off, sensory channels and overload, social battery and masking, direct communication, tics, agency (a real player `cook` command runs), diversity of two same-label profiles, determinism, save/load, network privacy, editor sliders | 57 ✅ |
| `test_social_memory` | Psyche B (27 October 2026): schema v10 `mind.memory`, fading (strong traces slower), reinforcement with a severity cap, overwrite by apology, cue reactivation with cooldown and recall gating (no farming), grievance + apology + time monotone without oscillation, label hysteresis, fact versus interpretation, memory sliders (continuous, muted/off), uid keys, witnesses and confiding (seen/told only), bounded influence on partner choice and conversation chance, save/load, rejection of unknown kinds, network privacy, determinism, editor sliders | 41 ✅ |
| `test_mood_cycle` | Psyche C (27 October 2026): schema v11 `mind.mood`, neutral = no swings and no random numbers, phase confirmation delay, ceiling (hypomania only vs mania), muted without mania, recovery with sleep and support, sleep loss as a trigger, bounded effects of elevation (sleep, social, risk, irritability), persistent low mood floor without an episode, diversity (ceiling vs cycling), coupling of the depressive phase to depression, ADHD-like + high energy ≠ hypomania, agency, save/load, privacy, determinism, editor | 38 ✅ |
| `test_inner_voice` | Psyche I (27 October 2026): schema v12 `mind.thoughts`, no event = no thought, loops grow at night and fade with distraction, support, sleep and resolution, costs (sleep, energy, rumination), self-criticism from the self-defectiveness belief, warm/hopeful thoughts, bounded action costs, modes; passive hopelessness only with the opt-in setting, crisis lines for the owner, support and sleep reduce it, no harmful action exists, nothing in the thought stream or network detail, switching off clears it; `seek_help` gated for the AI but always available to the player; save/load, determinism, editor | 46 ✅ |
| `test_personality_accents` | Psyche D (27 October 2026): schema v13 `mind.accents`, not selectable as legacy traits or presets, private; continuous effects through existing trait parameters (chemistry, forgiveness, grudges, pride, jealousy, social appetite, irritability) and hooks (rejection reaction, intent appraisal, perceived rejection, trust growth, emotional amplitude, social cost, rumination, confiding, apologising); interpersonal patterns in a live household (more arguments, fewer apologies), agency, diversity, optional private labels, muted/off and runtime switch, save/load, network privacy, editor | 36 ✅ |
| `test_ocd_social_anxiety` | Psyche E (27 October 2026): schema v14, condition profiles load and move the intended dimensions (off = none), obsession → ritual → short relief → stronger habit, habit makes doubt return faster, resisting costs tension and weakens the habit, gated autonomous rituals that really happen in a live household, theme-specific triggers (diversity), modes, agency (resist command), social anxiety: anticipatory arousal for strangers vs close people, partner choice bounded, exposure raises mastery, player can always send to talk; save/load, network privacy, determinism, editor | 35 ✅ |
| `test_substances` | Psyche F (27 October 2026): schema v15, all substance actions behind the addiction setting, no dosing/route/real drug names, closed gates without habit, tolerance lowers liking, susceptibility speeds dependence, craving and withdrawal after abstinence, irritability, money worry, sleep effect of late coffee, crash, cutting down and support, recovery over weeks, faster relapse after recovery, stress as relapse cue, off/mode, diversity, live household use, agency (cut down), concern of close people, content off, save/load, privacy, determinism, editor | 40 ✅ |
| `test_eating_distress` | Psyche G (27 October 2026): not selectable at creation, no restricting action, no numbers; absent without opt-in, absent without a data source, emerges from belief/perfectionism/comparison, shared-meal avoidance bounded and overridden by hunger, guilt after eating, energy, support and recovery, switching off clears it; live household, agency (eat command), save/load, nothing in network detail or thought stream | 21 ✅ |
| `test_psychosis` | Psyche H (27 October 2026): schema v16, non-stigmatising text; no episodes without predisposition, more with sleep loss, extreme stress and substances, gradual onset, conviction up and insight down in the active phase, private perceptions, recovery faster with help, support and sleep; no increase of insults or pressure for any action, withdrawal not hostility; muted/off; diversity by belief kind; live world, agency (seek help), privacy, save/load, free text rejected, editor | 28 ✅ |
| `test_worldview` | Psyche J (27 October 2026): schema v17, generic topics without real parties/politicians/religions, private and not removed by mental-health off; small trust-weighted steps, no change without trust or after an argument, certainty resists, confirmation bias, drift bound and return; bounded warmth and conversation effects, no effect without opinions, public expression only with the option; household run without polarisation, bounded drift, save/load, privacy, unknown topic rejected, determinism, opposite views with a close relationship, editor | 27 ✅ |
| `test_player_commands` | Command queue, interruption, cancelling sleep, insult and its consequences, NetSession command validation, `player_only` actions | 40 ✅ |
| `test_psyche_presentation` | PsycheFX, low-pass music, heartbeat, distortion settings, HUD in words, thoughts | 19 ✅ |
| `test_net_protocol` | Sanitising, unique names, validation, rate limit, speed votes | 34 ✅ |
| `test_multiplayer` | Dedicated server plus clients in one process (separate `SceneMultiplayer` branches): spawn, sync, privacy, commands, chat, late join | 67 ✅ |
| `test_character` | C1: schema and defaults, round trips (dict, JSON, share code, file, Resource), migration, validator fuzzing, name filter, randomizer distribution and locks, undo/redo, hidden sensitive choices, grammar | 157 ✅ |
| `test_character_v2` | Schema v2 and review findings: `repaired()` contract, fatal inputs, 128-bit uid assigned by the server, Unicode name corpus, crown precision; run 18: head size in the randomizer (range, spread, weak link to frame, independence from gender) | 43 ✅ |
| `test_character_net` | Multiplayer join with your own character, strict validation, public snapshot replication, privacy, determinism across peers | 28 ✅ |
| `test_character_lod` | Crowd LOD step 1 (12 November 2026): detail tier logic, hysteresis and camera share; GLB with and without LODs identical apart from 16-bit normal quantisation (positions, UV, bones, weights, `CUSTOM0`, LOD0 indices, blend shapes); decreasing triangle counts; unchanged border of every LOD read back from the `RenderingServer` index buffer; shared meshes, leak-free cache, synthetic edge cases; `SimVisual` with a real camera (cards ↔ hair shell, mouth interior, shadows, frozen expression, forced tier, no camera, bald), the `crowd_detail` setting and its validation, switch and check cost | 76 ✅ |
| `test_body_morphs` | C2: Catmull-Clark versus Blender, LSX v4 morphs, GLB blend shapes, data → weights, bones and scales, normals, CPU skinning, performance | 62 ✅ |
| `test_head` | C3: every face field has a visible morph, weights match the data, in-between and corrective shapes (12 since run 18), symmetry, determinism, no skin–eye or lip intersections across extreme combinations, no folded visible faces (eye-socket cap slivers < 1 mm² counted separately, run of 11 Nov), LOD0 budget 19,000, GLB and SimVisual, server and client weights identical | 43/44 ⚠️ (eye-socket cap face, see `docs/reviews/head-realism-regressions-20261111.md`) |
| `test_neck_seam` | C3+: head–body seam on the real GLB: a single closed loop, no gap or overlap at rest, for random bodies and with the neck bent (CPU skinning), bone weights, normals and flipped triangles, neck width, no collar under body morphs; run 13: neck-base anatomy, neck length ±1 × fat/muscle × ±30° bend, linear `b_neck_len`, seam edge fixed, crown height, Catmull-Rom invariants and nearest-hit `loop_hit` | 60/60 ✅ (12 Nov: neck-length ramp follows the jaw edge, body-morph band 12 cm; new checks: short neck × 3 bodies × lateral bend ±20°/±25°, max fat + muscle × neck ±1 at rest, `nl_top`; collar step 2.2 mm) |
| `test_psyche` | Run 20, psyche model axis 1: profiles as data (the old anxiety and depression numbers exactly), limits and mandatory `why`, rejected invalid profiles, acyclic coupling graph and fixed order, P and D in range for 300 random characters, zero residual without individuality (no double counting), `explain()`, determinism through the share code, independence from name and gender, hooks in MentalState (bit-identical neutral regression, direction of each hook), content settings full/muted/off including a runtime switch, profiles without a legacy block, comorbidity clamp, coupling in MentalState, **diversity** (5 characters with the same profile differ in arousal and coping choices), **context** (support < neutral < conflict), **stability** 16 seeds × 14 days, agency, schema v5 privacy, validation, migration v4 → v5 and round trips, SimAgent integration, performance | 93 ✅ |
| `test_neck_length` | Run 13 data side of `body.neck_length`: schema v4+, migration v3 → current (and v1 → current), JSON / share code / file round trips, strict server validation with fuzzing, public snapshot, determinism, independence from gender and name, randomizer distribution and locks | 36 ✅ |
| `test_skin` | C4a: SkinModel continuity, spectrum, saturation and hue over 1,386 combinations, determinism, layer placement on the surface, shader compiles, CUSTOM0 holds the rest pose; run 18: make-up landmarks match the head | 61 ✅ |
| `test_assets` | LSX format (CRC, corrupted data), sources ↔ manifest ↔ GLB, furniture dimensions, orientation, winding and PBR, character skeleton, skin weights and variants, animations, SimVisual, primitive fallback; character LOD0 budget 28,500 | 154/155 ⚠️ (sitting pelvis height) |
| `test_hair` | C4b: every hairstyle, eyebrow shape and beard style has a mesh within budget, no head penetration, face clear, long hair lies on chest and back, eyebrow coverage, recession ranks, determinism (also threaded versus synchronous build), morph transfer (neck length, head width), bone weights, CUSTOM0, shader parameters, SimVisual cards instead of the GLB helmet, morph weights on the cards, independence from name and gender, corrupted values; run 19: penetration confirmed against the real skin triangles, temple shell edge, braids and locs away from the face, beard line and no gap under the lip; hairstyle LOD0 budget 40,000 | 60 ✅ |
| `test_face_detail` | Run 21, C3++: schema v6 and migration, detail and expression weights, eyelashes on the lid margins for every combination of eye extremes and while blinking, blinks close the eye opening (with the in-between shape), teeth inside the cavity and behind the lips, smile/frown/brows/jaw/pupil against the exact `HeadBuilder` shape, symmetry, determinism, GLB parts and `SimVisual` (blinking, speech, emotion, cost per frame); run 22: lens-shaped open mouth with rounded corners, Duchenne smile (corner, nasolabial fold, cheeks, lower lids), lip volume and Cupid's bow, neck profile bend with the jaw open, eyelash clumps and darker roots in the GLB | 66 ✅ |
| `test_skin_micro` | Run 22, C4c: schema v7 (`skin.type`, `oiliness`, `dryness`), migration v6 → v7 and v1 → v7, share code and JSON round trips, strict server validation with fuzzing (300 corrupted inputs), sebum and dryness zones per skin type, age, quantization, independence from skin tone, gender, identity and name, vellus colour from natural hair colour, randomizer distribution and locks, public snapshot, shader parameters and compilation, roughness formula against a CPU mirror, LOD, no melanin in the micro-detail code, performance | 50 ✅ |
| `test_audio_tone` | Music v3 data (the night song unchanged, the morning song in its spirit, no v2 instruments in music), brightness of the rendered morning song between night and day, synthesizer instruments, loop seams against each file's own sample-to-sample differences, rendered files, apartment ambience, argument voices and tension | 222 ✅ |
| `test_voice` | Character voice (27 October 2026): VoiceSynth ranges, untrusted-input sanitising, determinism, measurable pitch/timbre/tempo/roughness effects, whisper, independence from identity and body, performance; strict validation and randomizer distribution; Voice section in creator and live editor (draft, Undo/Redo, async preview, Create, Apply); conversation voices in AudioManager (worker thread, cache, cooldown, hearing range, no line for arguments or at fast speed) | 86 ✅ |
| `test_audio_engine_sfx` | Audio Engine sound set: file format, peak, clipping and silence, action mapping (no doubled object sounds), footstep surface and cadence, night clock, door-slam chance by stress and temperament, runtime loops and one-shots | 164 ✅ |
| `test_c16_root_alignment` (SceneTree, run with `-s`) | C16: each of the 10 finger-root bones sits on the playable hand reference (residual 0 mm) and within 10 mm of the palm skin (3.3–6.5 mm, was 42.6–49.4 mm), hierarchy preserved, proximal bend moves descendants | 66 ✅ |
| `test_c16_digit_pose` (SceneTree, `-s`) | C16: UI digit order index, middle, ring, little, thumb maps to atlas fingers 2, 3, 4, 5, 1 on both hands; only the thumb has two phalanges; third phalanx follows distal on the four long fingers; reset; neighbours untouched; invalid input rejected | 95 ✅ |
| `test_c16_live_attachment` (SceneTree, `-s`) | C16: live SimVisual skeletal finger mode, mapped proximal/distal bends move real bones, the subrig follows a rotated gameplay wrist, normal skin restored | 71 ✅ |
| `test_c16_body_morph` (SceneTree, `-s`) | C16: finger subrig stays finite and bendable across heights 145/172/205 cm × body fat 0/1 | 200 ✅ |
| `test_finger_phalange_subrig_c15` | C15 28-bone finger subrig (updated 28 Oct for the C16 UI→atlas digit mapping) | 54 ✅ |
| `test_anatomy_review_v9` (SceneTree, `-s`) | Anatomy v9 (28 Oct, schema field renumbered to v18): `body.hand_size` strict validation, share-code round trip, v8 → v18 and v17 → v18 migration without mutating the input, real hand-bone/vertex scaling, nail attachment under body morphs, extreme bodies and gestures, ankle flexion, UI draft/preview | 232 ✅ |
| `test_tts` | Czech TTS (28 Oct 2026): 30 G2P words (ch, ě, di/ti/ni, ů, ř, devoicing, assimilation, proclitics), numbers 0–9999 and digit runs, emoji/controls/NFD/500-character/odd input, first-syllable stress with prepositions and enclitics, phrase types, F0: statement final fall, yes/no final rise, wh-question fall, exclamation range, declination, pauses, style range; determinism; no clipping and audible for 6 styles × 3 voices; measured F0 vs pitch, brightness vs timbre, independence from identity/body; durations vs text length and tempo, long vowels 1.5–2×, phrase-final lengthening, render time; AudioManager worker/cache/cooldown/distance/speed/stale-drop, setting Vypnuto/Beze slov (default Beze slov until the reworked voice is approved), privacy spy (no private field read); creator Zkusit větu. Naturalness (29 Oct 2026): no isolated clicks at segment joins (2nd-difference transient detector, 5 lines × 3 voices, plosive releases excluded), silent utterance edges, calm HNR 10–28 dB (breath noise present), sad breathier than calm, whisper aperiodic, roughness lowers HNR, no perfectly flat F0 run > 50 ms in a vowel, no F0 jump ≥ 0.5 st / 5 ms, syllable F0 SD 0.8–6 st, highest angry voice under the F0 ceiling, formant bandwidth ranges, calm vowel 2–4 kHz band 12–32 dB below 0–1 kHz, angry brighter than sad, consonant levels re vowels, short vowels 70–110 ms / consonants 45–100 ms, pauses comma 150–250 / period 350–500 ms, angry peak ≈ −3 dBFS, determinism across interleaved renders at 16 kHz, ~3 s sentence at 22.05 kHz < 1 s | 82 ✅ |
| `test_world_enet_multiprocess` | H2b: production `Main`/`NetSession` in independent server and owner-client OS processes; hello/spawn, SimPuppet without private data, correlated private Read, Apply of public height and private belief, public-only revision | 11 ✅ |
| `tests/diagnostics/test_world_observer_repro.FAILING` | **Intentionally failing diagnostic, not a regression test**: an observer that joined before the owner does not receive the owner's later-spawned actor (13/15). Never counted in suites | 13/15 ❌ (known) |

"Last known" is the state after run 23 (23 October 2026). All suites pass except two timing-related checks under machine load (slider latency in `test_character`, and an occasional `test_multiplayer` pause flake) and one open finding in `test_household_matrix` (see below); details are in `AUDIT.md`. The
slider-latency check in `test_character` (limit 4 ms) went to 5.8 ms after run 21 added about 90 blend shapes per head
surface; caches for the composed face fields, face weights and blend-shape names, and skipping unchanged writes, brought
it back to 3.7 ms. In run 22 it measured 4.1 ms while other suites ran in parallel and 3.94 ms on its own (the new skin
micro-detail parameters cost about 0.01 ms; the validator and the public snapshot dominate). Timing depends on the load
of the machine: run timing tests on their own. The slider path is a candidate for the C6 editor work.

The automated runs execute long suites (`test_head` takes about 4 minutes because it rebuilds the head ~100 times) as
background processes and collect their logs, because a single tool call is limited to 120 seconds.

`test_household_dynamics` takes about 75 seconds (16 simulated fortnights). The long run steps the clock
by 2 game minutes (`GameClock.MAX_STEP`), the same step the game uses at higher speeds.

Run 15 also fixed `test_base.gd`: the watchdog timer was created in `_enter_tree()`, before a test could
raise `watchdog_seconds` in `_ready()`, so every test had a 60-second watchdog. It is now started
deferred.

## Quality gate for every change

The automated development runs follow this gate (see [development-process.md](development-process.md)):

1. Self-review of every changed file.
2. `godot_check` over the whole project, plus the relevant tests and a regression of all existing tests.
3. An independent code audit by a second model (Gemini), with justified fixes or rebuttals.
4. Results logged in `AUDIT.md` and `DEVLOG.md`.

### Crowded household (`test_crowded_household`, 23 October 2026)

SensoryProfile (direction of traits, determinism, individual spread, habituation and its fading), joy capacity and the
anticipation threshold, soft stress ceiling, alcohol within a rolling window, growing refractory time after panic attacks,
anxiety waves only with a predisposition and never with the topics switched off, emergency sleep, noise at most once per
cooldown per sleeper, daily patience; long run 7 characters (healthy / with predispositions) × 2 seeds × 14 days:
arguments 10–40 %, nobody's needs permanently below 20, depression never frozen at the maximum, at most 2 drinks a day,
healthy characters rarely in extreme stress. 50 checks ✅ (about 45 s on a quiet machine, ~100 s under load).

Stress test from the command line: `godot --headless --path . -- --test 30 --daily --seed 1 --household res://tests/data/household_stress7.json`
(`--daily` prints a `DAYSTAT|…` line per character and day).

### Household matrix (`test_household_matrix`, run 23)

A slow suite (about 25 minutes on the shared server) that runs households of 4, 6 and 8 characters (the first N of
`household_stress7.json` plus `household_extra.json`) × 4 seeds × 30 days, sampling every game hour. Per run it checks:
arguments 10–40 %, nobody's needs below 20 for more than 10 % of the time, depression saturated (burden ≥ 0.95) for less
than 25 % of the time, at most 2 drinks a day, healthy characters above stress 85 for less than 10 % of the time and never
longer than 24 hours in a row, nobody above 85 for more than 72 hours in a row, fewer than half of all relationship values
at −50 or below (no universal spiral) and a spread of at least 15 between relationships (personalities still matter). It
prints mean ± standard deviation per household size and writes the full report to
`previews/testlogs/household_matrix.json`. It also checks determinism: the same seed gives the same final state, a
different seed a different one. Options after `--`: `--sizes 4,6,8 --seeds 4 --days 30`.

**Criteria after H5 (27 October 2026).** The matrix criteria were set in run 23, when every unsuccessful conversation
counted as an argument. Since H5, a conversation has four outcomes (good / argument / awkward silence /
misunderstanding). So the old bounds now apply to the share of *unpleasant* conversations (argument + awkward +
misunderstanding): 10–45 % per run and 15–40 % as the mean of a household size. Real arguments are checked separately:
they must neither disappear (≥ 5 %) nor dominate (≤ 45 %). Before this change the 6- and 8-character households failed
the old "argument" mean (13 %) although nothing in them had regressed.

Results after run 23 (with the two fixes below):

| Household | Conversations failing (arguments) | Healthy mood (mean ± sd) | Predisposed mood | Stress > 85 (predisposed, share of time) | Relationship mean |
|---|---|---|---|---|---|
| 4 characters | 41 % ± 2 | +7 ± 1 | +18 ± 12 | 0 % | +12 ± 4 |
| 6 characters | 19 % ± 3 | +26 ± 16 | +21 ± 6 | 0 % | +45 ± 6 |
| 8 characters | 24 % ± 2 | +28 ± 16 | +3 ± 29 | 2 % ± 7 | +35 ± 2 |

Determinism holds. The character with a very strong depression predisposition and two traumas has an episode in 4 of 12
runs. The first pass of the matrix found a real bug: an anxious character with depression stayed above stress 85 for up to
139 hours in an 8-person household, because crowding and loneliness kept adding stress during sleep (see
[mental-health.md](mental-health.md#stress-sources-and-sleep-run-23)). After the fix the longest such stretch in any run is
17 hours. Still open: the 4-character household (two grumpy characters out of four) fails about 41 % of its conversations,
with about three "dishes" frictions a day; the next step is to look at friction rates in small households and to separate a
failed conversation from an argument.

Acceptance follows the review in the shared room: healthy characters must stay out of extreme stress in every run, while a
long severe stretch (above 85 for more than 72 hours) for a predisposed character is allowed as a minority outcome (at most
about a quarter of the runs per household size). A single run may have 10–45 % arguments; the mean per size must be 15–40 %.

### Continuous personality and psyche sliders (23 October 2026)

`godot --headless --path . res://tests/test_personality_sliders.tscn` — **24/24 passed**. Covers schema v8, v7 migration/back-compat, weighted traits and opposing intensities, input validation including non-finite values, private serialization, direct disposition overrides, runtime `SimAgent` integration, reusable slider UI, and fractional strengths in random characters. Rechecked: character 157/157, psyche 93/93, mental health 95/95, depression 106/106, player commands 40/40, multiplayer 67/67. Three game days headless: TEST OK. The slower household dynamics regression needs a separate unloaded-server rerun before treating balancing as unchanged.

### Authored Blender C5 wardrobe regression — 23 October 2026

tests/test_clothing_authored.tscn: 14/14 PASS, checking authored style count, UV/tangent/morph/skin arrays, seven material groups with actual albedo+normal textures, source-to-avatar bone-bind index mapping, calf-to-leg bindings, runtime outfit swaps and morph application. tests/test_clothing_c5.tscn: 16/16 PASS (original fallbacks and authored meshes). tests/test_body_morphs.tscn: 62/62 PASS after preserving the original four-mesh body API and separately applying morphs to C5 assets. Other recorded PASS results after integration: test_character 157/157, test_character_net 28/28, test_assets 155/155, test_hair 60/60, test_character_v2 43/43, test_multiplayer 67/67. Syntax check: 60/60; three-day headless game run: TEST OK. The visuals themselves are not animation-ready; test clothing fit at motion extremes before marking C5 complete.

The Godot GLTF importer hangs on the Blender-exported GLB here (even an exported primitive cube), so runtime uses the existing tested LSX bridge instead. Important: Blender LSX skin bone order and original character's Skin bind order are not identical; ClothingWardrobe.C5_TO_CHARACTER_BIND remaps them and the dedicated test checks correspondence.



### Continuous trait regression (24 October 2026)

`tests/test_trait_continuity.tscn` checks order-independent parameter aggregation, boolean compatibility, fractional impulsivity and actual jealousy relationship/grudge consequences at 0, 0.1, 0.49, 0.50, 0.51 and 1. It must pass without runtime errors as well as with exit code 0.


### H4 offline persistence and autosave tests (2026-10-25)
- `res://tests/test_save_game.tscn` — **35/35** final exit0. Full authoritative three-agent snapshot including mental/pleasant arousal, RNG, needs, relationships, grudges, reservations/queues, manual save/load, actual HUD button presence, 5-real-minute timer trigger via injected elapsed state, checksum/backup/invalid quarantine, cold Main restart, invalid clock/needs/target/version rejection before mutation, stale offline editor cancellation and host/client denial. The test uses a **per-process isolated user://test-lifesim-save-PID** directory, not the player's save slots.
- `res://tests/test_save_continuation.tscn` — **12/12** final exit0. Save after 37 game minutes, advance 20 minutes uninterrupted, restore and advance the same 20 minutes; compare every serialized field (exact equality including RNG/dynamics), then simulate midnight to verify the real GameClock day-triggered autosave. Fixture also uses an isolated `user://test-lifesim-continuation-PID` directory.
- Existing regression suites tested: editor55, production character_net70, multiplayer67 (intentional rejected unauthorized RPC errors), mental_health95, psyche93, arousal_valence36, player_commands40 — **503/503** across all nine final successful suites. `godot_check` 60/60, and new classes tested directly. Existing ObjectDB leak-on-exit warnings are not new pass/fail logic.
- Long `test_crowded_household` run **timed out at 65s**, not certified. Earlier household dynamics matrix timed out70s; no end-to-end multi-hour/multi-day soak claim. Rendered HUD/narrow window screenshots, filesystem crash/power loss injection, future-version migration and authoritative multiplayer save/load were NOT tested and remain open.


### 2026-10-25 — household long-run / H4 resumability (actual Godot)
- `res://tests/test_crowded_household.tscn`: **50/50**, ~70.3s, 7 characters × two scenarios (healthy and stressed) × two seeds × 14d. Conflicts 34%,18%,29%,27% across four cases; numeric and behavioral thresholds passed.
- `res://tests/test_household_dynamics.tscn`: all **16 seeds ×14 days**, final aggregate analysis printed complete with positive unit checks and 1674 talks/conflict29.1%/relationships−58..+93, **but** remote invocation hit its 120-second HARD TIMEOUT just before its last deterministic replay step. **This monolithic suite is NOT a certified pass**. Requesting `seconds=280` did not override server cap.
- NEW `res://tests/test_household_determinism_split.tscn`: **5/5 exit0** (~24.3s). Mirrors original same-seed replay signature (14-day seed3 twice) and different seeds 3/4 two-day divergence. Seed3 had 105 talks and 23 arguments in both repeated 14-day runs.
- NEW `res://tests/test_household_resume.tscn`: **10/10 exit0** (~84.1s). 7 vulnerable characters × 30 days, physically save `manual.lss` to isolated `user://test-lifesim-soak-PID/` and cold-recreate/reload entire seven-agent scene every five days (six checkpoints). Each checkpoint exact snapshot equality. Additionally execute a separate uninterrupted 30-day reference run and assert **entire final snapshot** matches the repeatedly resumed state (passed); 606 conversations, 136 arguments, no bounds regressions. Tests current real H4 functionality without touching `user://saves/`.
- **65/65 certified across three completed suites.** Old crowded/household tool-timeouts stemmed from remote tool runtime, not from lack of save-game functionality. Avoid claiming crash tolerance beyond observed validations or calling the timed-out monolithic run PASS. Review `docs/reviews/household-soak-resume-20261025.md`.


### 2026-10-25 — extreme fictional psych-profile household stress
- `res://tests/data/extreme_profiles_fictional8.json` — **8 distinct adult characters, entirely fictional English-language names**, including a creative alt female Raven Vale loosely inspired by non-identifying user-described social/rejection/energy patterns; no real name, health record, medications, personal trauma or user secrets. Schema-v8 strict validated, 11 independent psyche dimensions, supported anxiety/depressive susceptibility only.
- `res://tests/test_extreme_fictional_household.tscn` — choose `--scenario=low_support|high_support`, `--seed=3|7`, optional `--days=30`, and `--control` (intended for one 14-day selected case only). Normal 14-day case checkpoints at day7, high-intensity 30-day case checkpoints at days7/14/21/28. Uses isolated `user://test-extreme-fictional-<PID>/`, no actual user saves.
- Four seeded 14-day cases: low3 195 talks/62 argues, low7 209/82, high3 215/77, high7 222/64. Final each **14/14 pass** exit0/no timeout. Every whole-household cold load EXACT match; support comparison descriptive, not causal or diagnostic.
- Independent `--control` low3 14-day baseline with **no save** versus an H4 day7 save/reload: final full snapshot **identical**, **16/16 exit0** (~55s). A 30-day low3 eight-agent run performed **four** real complete reload checkpoints with all exact states, 460 talks104 argues, **14/14 exit0** (~75s). High stress and severe negative mood present in some simulated personas without invalid numeric state.
- Found real old `MentalState.from_dict` bug: completed panic lasted26m when 2-minute step overshot25m limit; serialization wrote26.0 but restore clamped25.0, wrong full equality for Raven/Lucian. Source fixed to preserve finite nonnegative historical elapsed time and extra regression asserts exact26.0. Initial failing run was **NOT counted**. Regressions after fix: save46/46, continuation12/12, mental95/95, arousal36/36, syntax60/60.
- Headless/offline; does not establish psychological clinical validity, game UI performance, or multiplayer H4. See `docs/reviews/extreme-fictional-household-20261025.md`.


### 2026-10-25 — implemented H5 nuanced social outcomes / learned trust / private care
- NEW `res://tests/test_social_nuance.tscn`: **27/27**, exit0. Directed trust independent of affection, bounded longer interpersonal pattern counters, broken apology not instant repair, automatic per-person dependency growth vs stable other, decay, exact save/legacy restoration, four real conversational outcome classes, owner-only support vs opt-in SH concern/privacy.
- NEW `res://tests/test_household_dynamics_slice.tscn`: **63/63**, exit0 (~47.3s), original relationship/friction microchecks + four 14d seeds & seed3 replay. Seed0:108 talks/17 actual fights/8 misunderstandings/5 awkward; seed1:110/14/5/7; seed2:109/20/6/4; seed3:107/11/2/10. Adjusted original matrix criterion from20–40% (binary unsuccessful) to **10–40% (genuine arguments only)** with explicit histogram invariants. Original monolithic 16-seed script was NOT certified this run (previous 120s tool timeout).
- Real extended tests: crowded7 50/50 exit0 (~64s), true argument shares16/11/13/13%; extreme fictional8 low_support seed3 14/14 exit0 (~34.5s), 239 total=161 warm+45 real fight+13 awkward+20 misunderstandings; household_resume7×30d 10/10 exit0 (~72.6s), six disk cold-reload snapshots and uninterrupted30d control exact (643 talks75 arguments).
- Relevant regression sets completed during implementation: save_game46/46, save_continuation12/12, mental_health95/95, character_editor_ui55/55, attachment_sensitive_scene31/31, multiplayer67/67, arousal_valence36/36, rejection_hypersensitivity39/39. Combined **545/545 checks across 13 finished suites**, all final successful invocations exit0/no timeout. A first new compile type inference error and initial sparse trust-history restore mismatch were FIXED before passing final tests. Historical standard engine shutdown ObjectDB warnings remain; multiplayer includes expected rejected forged RPC logs.
- Emotional dependence is now a learned private **game state**, not a diagnosis. In extra 14d read-only live-life probe Raven naturally developed dependency to Iris~0.21, Juno~0.05, without reciprocal dependency in stable profiles. Rejection-specific safety-concern setting was not spontaneously reached in that short probe, even with SH opt-in; later generic high depression+stress support cue is separate and DOES NOT denote SH. No new SH actions, auto-incidents or methods. File docs/reviews/social-nuance-20261025.md.


### 2026-10-26 — FULL seeded household with current H5 mechanics
- New bounded reusable `tests/test_household_full_shard.tscn` calls unchanged `tests/test_household_dynamics.gd::_one_run` seeds0..15, 14 days each in four independent process runs to avoid120s connector deadline. Historical fixture has3 NPCs. Corrected four-shard checks: 21/21,19/20,20/20,20/20. **Seed4 hygiene<10 for32 simulated min while cooking, min7.861 before shower; one genuine failure.** Total1,745 conversations,265 actual arguments,83 awkward,78 misunderstandings,1,319 warm. All16 seed runs complete; seed3 replay exact, no NaN/other critical runs. Mood-gradient and relationship matrix acceptance preserved except zero-critical-needs invariant.
- Eight separately configured fictional NON-CZECH adult extreme agents: scenario low seed3 14/14 (239 talks/45 fights), low seed7 14/14 (233/51), high seed3 14/14 (239/48), high seed7 14/14 (233/32), each real mid-scenario save/reload; plus low seed3 **30d 14/14** (518/71,4 cold reloads). No claim of auto SH; flag disabled in fixture. Raven mean stress low/high seed3 49.2/37.8, seed7 43.5/32.1.
- Seven-agent 30d actual disk save + cold resume every5days `test_household_resume.tscn` 10/10, final entire snapshot exact to independent uninterrupted run (643 talks,75 real fights).
- Corrected current-run aggregate **160 assertions pass/1 fail** across the above tests; do not mark global suite PASS. Initial shard fixture 7-NPC assertion typo separately corrected then rerun seeds0..3. Original 16seed monolith NOT invoked. Existing18 ObjectDB cleanup warnings. Full root-cause probe and next step docs/reviews/full-household-regression-20261026.md.


### 2026-10-26 — 19-axis simultaneous emotional model integrated into live game
New `test_emotional_state.tscn`: **45/45** exit0, three full autonomous days with 8 fictional foreign-named NPCs, 19 finite axes, targeted empathy/fear/envy/safety, ambiguous perceived rejection, event impulses, soft action weighting, snapshot exact/legacy/invalid validation; no public replicated emotional values or SH actions. New `test_emotional_hud.tscn`: **11/11**, real offline private UI selected NPC, 19 numeric bars, simultaneous joy+sadness, per-person labels, expanding/closing, small mobile viewport helper. Initial HUD first run test assertion wrong target 8pass/1fail; fixed then11/11. 60 legacy script syntax OK, new scripts directly compiled/run.
Existing tested: save_game46/46, save_continuation12/12 exact, mental_health95/95, social_nuance27/27, arousal_valence36/36, psyche93/93, household_dynamics_slice63/63, multiplayer67/67 on retry (FIRST attempt failed one flaky client pause clock sync: 66/67), household_resume30d10/10 exact after6 real cold reloads versus uninterrupted, 14day extreme8 four variants each14/14 (low3 220talks/53 arguments, high3 223/42; low7 233/50, high7 259/41), 30d extreme8 low3 14/14 with four restores (500talks/80arguments). Final successful invocation aggregate **575/575**; not a claim of no intermittent issues. Full original16seed baseline not rerun; known old seed4 hygiene<10 for32min unresolved. Review docs/reviews/emotional-state-20261026.md. 19 emotions are private and NOT clinical predictions; never auto-trigger SH.


### 2026-10-26 — targeted hygiene seed4 repair
- `test_household_hygiene_preemption.tscn` **28/28 PASS** headless, real eight foreign-name adult NPCs, accessible shower/stove/treadmill; 24 initial checks plus4 exercising negative-hygiene preemption; verifies proactive hygiene priority at24, safe interruption at20, complete cook→walk→shower process above 10 threshold, no player override, no sleep interruption, busy shower no thrash, reservation release.
- Full canonical simulation method `test_household_dynamics.gd::_one_run` all 16×14 days re-executed after final code through `test_household_full_shard.tscn`: **critical-need time zero across16/16**, including seed4. 1740 talks275 actual fights. Seed3 exact deterministic replay. Four shards21/21,20/20,20/20,19/20: **one unrelated social-rate outlier seed13=6/103=5.83%** conflicts below *helper's per-seed8%* threshold; do NOT mark full overall matrix PASS. Original aggregate10–40% actual-argument band is satisfied (~15.8%), no criteria reduced.
- Regressions: save continuation12/12, social slice63/63, mental health95/95, extreme8 low_support3 14/14 including real day7 cold reload, seven-person30d save resume10/10 with6 disk reloads and final EXACT independent uninterrupted control; godot_check60/60 bundled syntax OK. Historical ObjectDB18 warnings persist.
- Historical pre-emotions seed4 failed 32min hygiene<10, min7.861. On current emotion version **seed4 already passed before** priority fix; new controlled fixture isolates and verifies original early scheduling vulnerability instead of claiming direct improvement in an unchanged seeded scenario. See docs/reviews/hygiene-early-preemption-20261026.md.


### 2026-10-26 — Adult intimacy and rare damaging social dynamics
- New `test_adult_social_integration.tscn` **55/55 PASS**: actual 8 fictional ADULT NPCs, server-owned 18+ ages and setting default-off, separate two-person consent and withdrawal/expiry, NPC refusal and coercion barrier, real simulated 45min fade-to-black sex action, true HUD fade and post-fade removal, new negative social actions and exact pressure subtype stats not polluting chats/fights, global+per-target cooldown, rare blackmail AI gating, private network details, H4 exact household save and legacy no-intimacy-slot compatibility, NaN/underage data rejection. No explicit graphics, no autonomous sexual behavior. Two early failed assertions were a fixture asking the *same coercive action within 120min*, corrected to a new target; final 55/55.
- New `test_adult_sexuality_editor.tscn` **24/24 PASS**: 5 private offline identity fields and live sliders/toggles, independent asexuality/libido/sexual vs romantic targets, staged Undo/Redo/Apply/Cancel, immediate IntimacyState configuration after commit, mental state preserved, network identity and rename denied, full H4 valid.
- After last offline editor code: `test_character_editor_ui`55/55, `test_character_edit_commit`28/28. Other suites this run: `test_multiplayer`67/67 (before editor-only extension), `test_character_net`70/70, `test_character_v2`43/43, `test_player_commands`40/40, `test_emotional_state`45/45, `test_emotional_hud`11/11, `test_save_game`46/46, `test_save_continuation`12/12 after autonomous behavioral update, `test_social_nuance`27/27, `test_household_dynamics_slice`63/63 after update, `test_mental_health`95/95, `test_psyche`93/93, `test_arousal_valence`36/36, `test_household_hygiene_preemption`28/28, `test_household_resume`30d 10/10 after final AI changes, six true cold saves and complete final state exactly equal to uninterrupted control (644 talks61 fights). `godot_check`60/60 built-in script checks; new tests compile/run.
- Extreme8 14d low3 14/14 completed at an intermediate integration stage; an attempted rerun after autonomous pressure addition was blocked by platform safety controls and thus must not be represented as executed. Historical 16seed seed13 low conflict-rate acceptance case remains open and was not rerun here. Dedicated multiplayer sexual consent between two **owned** avatars, private owner-only sexual HUD and rendered mobile screenshot are future tests/features; current implementation intentionally does NOT replicate private sexuality. Report docs/reviews/adult-social-intimacy-20261026.md.


2026-10-26 MAIN adult-social follow-up QA: same owned run, production sources unchanged. Real tests on final source: integration55/55, editor24/24, save continuation12/12, multiplayer67/67, social nuance27/27, save game46/46, 8-NPC14d14/14 (221 talks/54 arguments, day7 restore), syntax60/60. Extra 30d attempt at 115-sec limit printed 644 talks/61 arguments/6 saves but TIMED OUT before final exact-comparison checks; NOT counted as completed (earlier 30d10/10 remains separately documented). Details docs/reviews/adult-social-intimacy-20261026.md. Remaining network two-owner test and visual preview. Backup and owned lock release are final run steps.

### 28 October 2026 — rollback recovery (run main-claude-recover-1793208045)

Local Godot 4.7.2 headless on the merged tree (GitHub HEAD + post-rollback work), sequential runs on a 2-CPU sandbox.
93 suites; every assertion-counting suite passed except the pre-existing items listed below. Counts that changed with
the recovery: `test_voice` 99 (crying cue), `test_emotional_state` 55, `test_withdrawal_avoidance` 27 (compound
distress), `test_character_editor_ui` 68 (HEAD 61 + H2B footer/keyboard checks), `test_network_editor_live_enet` 77
(HEAD 75 + H2B in-flight lock), `test_full_playable_slice` 70 (HEAD 48 + two H3 runs), `test_appearance_slider_ui` 111
(hand-size control), `test_anatomy_review_v9` 232, `test_c16_root_alignment` 66, `test_finger_curl_pose` 157,
`test_world_enet_multiprocess` 11, `test_sleeve_extreme_matrix` 1012 (440 observations), `test_clothing_mesh_integrity`
7319, `test_cat_sleeve_weights` 166, `test_barefoot_geometry` 30.

Test changes made during the recovery (none loosens a numeric threshold):
- `test_c16_root_alignment`: the anatomy pass moved the playable finger roots slightly into the palm (embedded overlap),
  so they are 5–11 mm from the nearest palm *vertex* (2.9–10.6 mm from the surface). The check now passes when a root
  is within the original 10 mm **or** provably inside the closed body/palm volume (ray parity, 3 rays, majority). All
  10 roots are inside; the exact alignment to `HandDetailBuilder.finger_endpoints` (residual 0 mm) is unchanged.
- `test_finger_curl_pose`: the blend-shape count assertion predated C14; it now expects 10 body + 10 curl + 20 C14
  joint morphs (40). This was failing (155/157) on GitHub HEAD before the recovery.
- `test_anatomy_review_v9`: expects schema v18 (renumbered) and adds a v17 → v18 migration check.

Pre-existing, not caused by the recovery (identical on unmodified HEAD in the same sandbox): `test_extreme_fictional_household`
passes all 27 assertions but finishes right at its 110 s watchdog on this slow sandbox (watchdog counted as one
failure); `test_live_anatomy_overlay` passes 76/76 but its process does not exit before the 400 s runner timeout;
`test_character_garment_render` / `test_character_resync_render` are render tools that refuse to run without a lease
argument; `test_cat_hoodie_sleeve_gap.gd` is a helper class, not a runnable test. The local household-matrix shards
passed every simulation check (42/42 per size) but could not write their report (no `previews/testlogs` in the clone).

On the live server after upload: all listed suites pass with exit 0, including the household matrix **43/43 for each
size 4, 6 and 8** (4 seeds × 30 days). `test_extreme_fictional_household` still hits its 110 s watchdog on the server
(open, pre-existing on HEAD; see CHECKPOINT).

### Extreme fictional household: sharded (28 October 2026)

`test_extreme_fictional_household` is now run as five separate processes plus an aggregate, because one 14-day
8-NPC case costs ~47–53 s after psyche A–J and the cost is spread over ~15 per-agent systems (profile and reasoning in
`docs/reviews/extreme-household-sharding-20261028.md`). The watchdog is derived from that measurement
(35 s + 75 s per case per 14 days). Run sequentially, with the current main-lock run ID:

```
godot --headless --path . tests/test_extreme_fictional_household.tscn -- --scenario=low_support  --seed=3 --owner-run-id=<run>
godot --headless --path . tests/test_extreme_fictional_household.tscn -- --scenario=low_support  --seed=7 --owner-run-id=<run>
godot --headless --path . tests/test_extreme_fictional_household.tscn -- --scenario=high_support --seed=3 --owner-run-id=<run>
godot --headless --path . tests/test_extreme_fictional_household.tscn -- --scenario=high_support --seed=7 --owner-run-id=<run>
godot --headless --path . tests/test_extreme_fictional_household.tscn -- --scenario=low_support  --seed=3 --control-only --owner-run-id=<run>
godot --headless --path . tests/test_extreme_fictional_household.tscn -- --aggregate=<run>
```

Each shard: 15 checks (control: 12); aggregate: 12 checks, including source provenance and an identical final state
with and without the day-7 disk reload across processes. Running the test without arguments still executes all four
cases in one process (watchdog 335 s). Results of the latest server run are in `AUDIT.md`.


## Late observer + owner lifecycle (H3, 5 Nov 2026)
`tests/test_world_observer_late_owner.tscn` runs four OS processes: a dedicated production server, an observer
client that joins first (gets a household character), an owner client that joins later with its own CharacterData,
and the parent. It checks that the observer receives the owner's late-spawned puppet and only the public appearance
revision after the owner's Apply, that the observer's forged read/apply RPCs get no reply, and that when the owner
quits, its own character is despawned on the observer while the observer stays connected. 17 checks, ~8 s.

It replaces the intentionally failing diagnostic `tests/diagnostics/test_world_observer_repro.FAILING.gd` (13/15).
Root cause of that failure was the harness, not the server: the owner worker exited 0.3 s after its own success,
while the observer still needed a 450 ms window after seeing the public look; the owner's character was then
correctly despawned. Note: `MultiplayerSynchronizer.get_visibility_for()` only reports explicit
`set_visibility_for()` overrides, not the result of visibility filters, so `false` there is not evidence of a bug.


## Laboratoř (tools/lab, docs/lab)
- `tests/lab/test_lab_runner.tscn` – validace scénáře, stejný seed = shodný hash i snímky, jiný seed = jiný průběh, tvar snímků, žádné NaN (headless, ~40 s).
- Spuštění scénáře: `godot --headless --path . res://tools/lab/lab_cli.tscn -- --scenario=<json> --out=<json>`; analýza: `python3 tools/lab/analyze_experiment.py <adresář>`.
- `tests/lab/test_lab_valley.tscn` – rozšíření M1b (60 kontrol, ~30 s): data oblasti Údolí, validace scénáře, selektory, intervence moodlet/relation, ekonomika z populace, bloky, nastavení, checkpoint.
- Výzkumný běh „Údolí“ (100 agentů × 180 dní, 13 bloků po ≤ 8 obyvatelích, ~2 h na rameno): `python3 tools/lab/make_valley.py --seed 20310 --n 100 --out tools/lab/experiments` (data a scénář), `python3 tools/lab/run_valley.py <godot> <runs> --arms events,control --seeds 20310`, `python3 tools/lab/analyze_valley.py <runs> docs/lab/research_run_v1`. Výkon: `godot --headless --path . res://tools/lab/perf_probe.tscn -- --scenario=<json> --minutes=720`. Viz docs/lab/RESEARCH_RUN_v1.md.
- Dokumentace: docs/lab/M0_NAVRH.md (inventura), EVIDENCE.md (vědecké podklady), EXPERIMENT_social_support_v1.md.

## Kariéry × ekonomika (docs/career-economy.md)
- `tests/test_career_economy.tscn` (54 kontrol, headless ~10 s): příjem z kariéry zvedá rozpočet a snižuje tlak, vyhazov / nemocenská / výtky tlak zvyšují, dluh ⊕ výhled je sub-aditivní, jeden stresor a jeden moodlet `penize` (přesná denní dávka), ztlumený most fiktivní ekonomiky při účtech (se stubem jako kontrolou), fuzz 600 stavů (0..1, strop výhledu), determinismus a čistota, save/load bez nové sekce, výchozí vypnuto v izolovaných testech, HUD bez čísel, hustle/hazard výhled nečtou.

## Ekonomika E1 (scripts/sim/economy, docs/economy.md)
- `tests/test_economy_core.tscn` – kniha (dvojitý zápis, bez záporných zůstatků, hash řetězec a detekce manipulace), daně a zaokrouhlení, mzdy/povinnosti, půjčky (celočíselný úrok, default = jen skóre), vynucování, `financial_pressure`, Gini/chudoba, round trip (headless, ~1 s).
- `tests/test_economy_sim.tscn` – zachování peněz 365 dní × 8–20 agentů × více seedů, determinismus (stejný seed = stejný hash, jiný seed jiný), obnova z JSONu, demo CSV (headless, ~8 s).
- `tests/test_economy_bridge.tscn` – most ekonomika → psychika (opt-in): validace a ohraničenost mapování, krach vs klid, uložení/obnova, žádné akce, hash vypnutého stavu proti kódu před mostem, determinismus, drát do HouseholdDynamics, GameSave round-trip včetně starého savu a lab blok `economy` (headless, ~25 s; 79 kontrol).
- Demo/CSV: `godot --headless --path . res://tools/lab/economy_demo.tscn -- --seeds=1,2,3 --agents=8 --days=365 --out=<adresář>`.


### Async wardrobe and H3 game-path join (7 Nov 2026)
- `tests/test_wardrobe_async.tscn` (28 checks): threaded and synchronous garment builds are
  byte-identical, longest main-thread frame gap during a background build (22.7 ms vs a 1.5 s
  synchronous stall), one callback per kind, freed owners, `reset_cache()` during a build,
  SimVisual placeholder and outfit changes while waiting.
- `tests/test_h3_three_process_game.tscn` (17 checks, ~25 s): creator → owner-private read →
  spectator → reconnect across three Godot OS processes with the game's asynchronous asset path.
- Evening update: `test_wardrobe_async` now has 41 checks; the new section verifies the frame-spread
  realisation (several frames for the 118 top meshes, no realisation frame longer than the budget plus
  one mesh, pending-until-complete, an owner joining mid-realisation, a synchronous caller completing it,
  `reset_cache()` dropping it, byte-identical output with a 2 ms budget). `test_action_visual_consistency`
  waits for the asynchronous wardrobe of `Main` before inspecting garments.


### Rendered async-placeholder parity (8 Nov 2026)
- `tests/test_h3_async_placeholder_render.tscn` (78 checks, ~70 s). Needs a real display:
  `xvfb-run -a godot --path . --rendering-method gl_compatibility res://tests/test_h3_async_placeholder_render.tscn -- --lease=<v3 main lease>`.
  It reads the GPU framebuffer of the character-editor preview viewport and compares, for four
  fictional outfits, the editor preview (synchronous build) with a freshly spawned character on the
  game's asynchronous wardrobe/hair path: while waiting (placeholder clothes cover the torso/legs/feet
  regions, silhouette IoU > 0.80; a dress waits as shirt + trousers, IoU > 0.65 – known limitation)
  and after the build (identical garment pieces, mean RGB delta < 0.002, IoU > 0.98 – measured 0.0/1.0).
  A no-clothes control proves the region checks would fail without a placeholder. The last phase also
  makes hair asynchronous and compares the crown colour of the GLB hair shell with the finished strand
  cards (dark and grey hair). Screenshots: `res://previews/h3async-<lease>-*.png`.
- `tests/diagnostics/h3_three_process.FAILING.gd` is SHA-gated on `scripts/sim/sim_visual.gd`; any edit
  of that file requires updating `SOURCE_SHA` (the probe patches only `_build`/`_build_model`).


### H4a reconnect (8 November 2026)

`tests/test_mp_reconnect.tscn` — real ENet, dedicated server plus clients in one process
(same harness as `test_multiplayer`), server `reconnect_grace = 3 s`. **72/72** (two runs,
~22 s). Covers token format validation, hash-only server storage, token delivered only to its
owner, unplanned disconnect holds own and household characters (same instance), held
characters not reassigned, own-character limit counts held characters, broadcast filter skips
peers without a live ENet transport, resume to the same node with preserved relationships and
memories, original player name, ownership/edit ACL and private state, token rotation, reused /
random / expired tokens fall back to normal hello with a notice, expiry despawns an own
character for all clients and frees a household character, intentional leave is not held,
a second resume on an already welcomed connection is rejected, `resume_config()` contents and
the HUD reconnect button. Remaining stderr: three engine-level
"multiplayer instance isn't currently active" errors without a GDScript backtrace (also seen in
earlier H3 multi-process diagnostics).

### H4b server world persistence (9 November 2026)
`tests/test_h4b_server_persistence.tscn` — 110 checks, real ENet in one process: save/restart/resume with the same token (own and household characters), no plain tokens on disk, private record restored only on the server, forged/used tokens rejected, interval autosave, expiry after restart, grace 0, 19 tampered server-section cases, corrupted or truncated primary → `.bak`, both corrupted → fresh household, restore guards, listen host gets its character back. Expected stderr: `decode_variant` errors from the deliberately random save bytes.


### Gossip and rumours (9 November 2026)
`tests/test_gossip.tscn` — 106 checks: witnessed rumours only, belief formula, trust and plausibility,
social proof, distortion along a chain, daily caps (opinion and bonding), fabrication only with low honesty and
a grudge, content settings and listener stigma, generic spoken lines for sensitive kinds, exposure of the
immediate source, debunking, step-independent decay, limits, determinism, binary round-trip and identical
continuation, 24 forged snapshots and 300 random inputs, and integration in a real offline household
(hooks, GameSave section, legacy saves, 5-day run). Known pre-existing failure: `test_worldview`
polarisation check (fails identically with gossip disabled).

## QA audit 11/2026
- Výsledky, opravy a otevřené problémy: [QA_AUDIT_2026-11.md](QA_AUDIT_2026-11.md).
- `tests/test_async_shutdown.tscn` – evidence a vyzvednutí úloh stavby účesů, podřízený proces hry se po `quit` opravdu ukončí (18 kontrol, ~15 s).
- `tests/support/` – pomocné skripty testů (dřív `previews/diag/`, které nejsou ve verzování).
- Vizuální průchod: `tools/qa/qa_capture.gd` (Xvfb, viz audit).

### Gossip confrontation and denial (10 November 2026)
`tests/test_gossip_confront.tscn` — 97 checks: outcome odds (sum, monotonicity, 1500-sample empirical match),
suspect creation/consumption/expiry/limits, retraction factors and the five-listener cap, deny outcomes
(nothing / believed / doubted / caught / repeat, social proof, inventor of the lie, sensitive content, kind
witness of a panic attack), snapshot v2 round-trip, 17 forged suspect snapshots rejected, v1 migration,
integration in a real offline household (exposure → confrontation via SimAgent, escalation witnesses at ×0.6,
save/load), AI planner gating, and a 5-day maximal-intrigue soak (10 AI confrontations, mean grudge stays bounded).
`tests/test_gossip.tscn` now has 116 checks (v1 migration block fixed: a mis-indented block made the scene fail to parse).


### Eye-socket cap (11 November 2026)
`tests/test_eye_socket_cap.tscn` — 14 checks, ~40 s, without building blend shapes: cap recipes, closure and
consistent winding of every cap/ring-5 edge, all ring-5 and cap vertices on the sphere R + 1.2 mm, strictly
monotonic azimuth on every ring for 33 faces (incl. blink and smile), nested rings, no folded face of the whole head
in 24 eye-morph corners (exact and linear sum) and 24 random extremes of all fields, no degenerate socket triangle,
clearance from the eyeball at half and full blend weights, determinism and mirror symmetry.
`tests/test_head.tscn` now requires 0 folded cap slivers (the previous tolerance of 6 was removed); 44 checks.

## Hair proxy for crowd LOD (13 Nov 2026)
`tests/test_hair_proxy.tscn` – proxy geometry of all hairstyles (triangle budget, finite values, valid indices,
Godot clockwise winding with outward normals, minimum triangle area, skin weights summing to 1, key names),
silhouette IoU against the strand cards with an independent CPU rasteriser (proxy ≥ previous helmet in every
view, ≥ 0.65, mean ≥ 0.88), morph transfer, byte-identical rebuild, `SimVisual` integration (tier 2 shows the
proxy, helmet only while the cards build), switch cost. Render check: `tools/render_hair_proxy.tscn` (Xvfb).
`tests/test_character_lod.tscn` expects the proxy in tier 2.

## Hair cards for crowd LOD tier 1 (13 Nov 2026)
`tests/test_hair_lod1.tscn` (205 checks) – LOD1 of all hairstyles: savings (per style ≤ 75 %, all ≤ 60 %), styles
without LOD1 only with a recorded reason, compact vertices, valid indices, skin, identical blend-shape names and
format; exact width compensation of kept cards (also in blend targets) and unchanged outline segments; silhouette and
hair coverage IoU against the full cards (CPU raster 4 mm, 3 views); morph transfer; bitwise determinism; SimVisual
tier 0/1/2 switching with blend weights, hairstyle change in tier 1, bald character, switch cost and asynchronous
build. Render check: `tools/render_hair_lod1.tscn` (Xvfb).

## Tube hair in crowd LOD tier 1 (17 Nov 2026)
`tests/test_hair_lod1_tubes.tscn` (44 checks) – braids, dreads and cornrows: tube parsing from the index buffer with
exact rebuild, safe fallback on corrupted indices, independent error bound (every full-tube vertex within
min(4 mm, ½ radius) of the LOD1 surface), whole rings, ends and tip kept, front-face vertex order, `CUSTOM0` and
blend-shape displacement unchanged, and six styles built concurrently in `WorkerThreadPool` byte-identical to a
sequential build. CPU render check without a display: `tools/render_hair_tubes_cpu.tscn`.

## Eyebrows and beards in crowd LOD tier 1 (17 Nov 2026)
`tests/test_facial_lod1.tscn` – all brow and beard styles: savings, compact valid meshes, skin, identical blend-shape
names and format, skip reasons (no geometry, small mesh), exact density nesting (visible LOD1 cards at density d =
full-mesh cards with strand random < keep·d) with a sensitivity check against the unscaled variant, binomial 3σ
ratio check, front coverage and far-distance face darkening in a CPU render (0.85–1.15 of the full mesh), blend-shape
transfer, byte-identical rebuild and concurrent builds, `SimVisual` tier switching with shape-key weights and
unchanged density material, moustache fallback, non-blocking cache lookup and async build. CPU render:
`tools/render_facial_lod1_cpu.tscn`.

## tests/test_lod_bake (18 Nov 2026)
54 checks: baking accuracy against an independent dense formula (synthetic mesh and a real head), preserved arrays/LOD indices/materials, bake only after rest at tier 2, no repeated bakes, exact weight restore, rebake after look/expression changes, stale-job discard, node freed during a job, disabled switch, cache pruning. Run: `godot --headless res://tests/test_lod_bake.tscn`.

## tests/test_procedural_lod (18 Nov 2026, evening)
81 checks: LodBake in RELATIVE and NORMALIZED mode against analytic values and an independent reproduction of Godot's skinning shader; all nine procedural meshes NORMALIZED with unchanged GPU normals under active body morphs; curls move only their own digit; LOD levels of finger and foot skin decrease and keep the exact border; a real barefoot, topless character at tier 2 bakes hands/feet/torso equal to the shader formula, a hand pose at tier 2 un-bakes only the hands and re-bakes them, a shower bakes the newly visible feet, tier 0 restores the original meshes with exact weights. Run: `godot_run scene=res://tests/test_procedural_lod.tscn`. SceneTree-style tests (e.g. `test_finger_curl_pose.gd`) can be run with `godot_run_script` and the one-line code `extends "res://tests/<test>.gd"`.

## tests/test_cold_war (19 Nov 2026)
72 checks: ColdWar state machine (window, step-wise escalation, hysteresis, thaw times), avoidance weights and exemptions, shared-moment blocking, `clear_air` probability bounds and monotonicity, outcome distribution against p, repair-cycle penalty, save round-trip, 15 hostile `from_dict` inputs, a real offline household (same-room stress and moodlets, bystander atmosphere with cooldown, planner desire, player command including the "nothing to clear" path that never interrupts the other character), full game save/load and performance (780 pairs < 2 ms per step). `-- --soak`: 3 seeds × 10 days (argument rate, longest cold war) and a same-seed determinism check. Run: `godot_run scene=res://tests/test_cold_war.tscn`.

## tests/test_rel_clock_cold_process --truncate (19 Nov 2026)
Two OS processes. The writer creates a valid save twice (the first becomes `.bak`) and an autosave without a backup, truncates both primaries to half and records size + SHA-256. The reader verifies it sees exactly those bytes, then asserts: truncated autosave → `format` with no backup and an untouched world; payload bit flip → `checksum`; truncated manual → recovery from `.bak` with the older clock and bit-identical relationships; loading never rewrites the damaged primary. Run writer then reader with `-- --truncate --slot=<unique>` (reader adds `--reader`).

### Romance (19 November 2026)

`godot_run scene=res://tests/test_romance.tscn` covers:
- attraction and adult rules;
- the acceptance distribution;
- the state machine, cool-downs and the pushy rule;
- satisfaction dynamics, cold-war and neglect drain, promotion to partners;
- breakup and ex behaviour;
- save round-trip and hostile `from_dict` fuzzing (including monogamy repair);
- an in-world scene with player commands (orientation mismatch, taken target, breakup consequences);
- server `handle_command` validation;
- AI scores, including MP ownership;
- a real save/load;
- performance.

The run gives 113/113. `-- --soak` adds 3 seeds × 10 days, a warm-pair scenario (the AI asks on its own and never repeats an ask after a refusal) and a determinism check.

### Infidelity (20 November 2026)

`godot_run scene=res://tests/test_infidelity.tscn` (152 checks, ~15 s) covers: spark (diminishing returns, anti-spam gap, decay, rewind safety), flirt outcome distribution, betrayal detection, secret-date gates, intimacy outside the relationship, suspicion composition and decay, all confrontation outcomes, temptation, private HUD lines, JSON round-trip, 300 hostile saves, limits and eviction, new rumour kinds, and a real offline household scene (witness gossip, partner jealousy, rumour → suspicion, secret date, server validation including the 18+ guard and other players' characters, AI scores, confrontation with evidence, jealous scene without reason, being caught, breakup news, save/load). `tools/diag_tmp/diag_infidelity_soak.tscn -- <seed> <days>` prints how often infidelity emerges in a default household.

`tests/test_adult_social_integration` now waits until both characters are free before the second consented encounter (the AI choice order changes with the action catalogue; the rule itself is unchanged).

### Betrayal aftermath (21 November 2026)

`godot_run scene=res://tests/test_betrayal_wound.tscn` (102 checks, ~15 s) and `godot_run scene=res://tests/test_betrayal_privacy_enet.tscn` (13 checks, real ENet on localhost, ~16 s). The replication contract `tests/test_private_replication_contract.gd` now also asserts that `psy`, `betrayal`, `net_detail` and `net_needs` are not replicated properties (24 checks).

### Lot navigation (B3, 22 November 2026)

`tests/test_lot_nav.tscn` – 85 checks: `LotNav` on synthetic lots (detour around a wall end, route length, clearance,
furniture, full barrier, walled-in escape, cache and moving goal, stuck-on-corner replan, determinism, maze
performance), `reach_check` on buy and move (`blocks_path`, `access_unreachable`, rugs allowed), `wall_traps`, and a
real starter world where a `SimAgent` walks around a yard wall, gives up on a walled-in target, cannot be walled in
and escapes an enclosure. The older isolated tests `test_lot_pathfinder.gd` and `test_lot_pathfinder_walls.gd` run as
scripts: `godot --headless -s res://tests/test_lot_pathfinder.gd`.

### Door locks (B4b, 24 November 2026)

`tests/test_door_locks.tscn` – 119 checks: lock string validation (20 malformed variants), rules (doors only, same
lock, 16-lock cap, `lock_seals`, `lock_traps` with one and two doors, building checks from lock views), navigation
per character (pathfinder, wall segments, `LotNav`, `lock_blocker`, alternating views against the caches, escape),
save v4 / v3 migration / 9 malformed variants / 17-lock forgery, public snapshot (6 forgeries, old v3 server, 200
mutation fuzz), performance, the world (authority, `LotDoor` lamp and opening only for the key holder, the real
`SimAgent._walk` consequence: unreachable memory, relationship −2, mood, social memory, knocking, cooldown;
demolishing the last door a character may use is refused; disk save/load), the buy-mode UI (buttons, L, Shift+L)
and a real ENet server with two clients (own key, foreign key refused, lock for another character refused,
household-wide lock, spectator, 6 forged requests, abandoned lock, server save v4).
`tests/test_lot_doors.tscn` was updated for format v4 (154 checks).

### Doors and windows (B4a, 23 November 2026)

`tests/test_lot_doors.tscn` – 147 checks: opening rules (types, end clearance, spacing, T-junctions, door clearance,
money, 64-opening cap, determinism), navigation through doors (open BFS edges, cell path, `LotNav` never crossing a
solid segment, windows solid, closing a room, `seals_off` and trapped characters, rooms against the lot boundary),
items vs. door clearance, demolition and refunds, save v3 / v2 migration / 16 malformed variants / restore drops,
public snapshot fuzz (300 mutations), performance, world nodes and collision, door leaf animation, disk save/load,
`door_traps` through the world, the Door/Window UI and a real ENet server with two clients. The isolated B4 probes
`test_b4_wall_gap_contract.gd` and `test_b4_gap_navigation.gd` expose `static run()` and are called from a script.


### Slander across players (23 November 2026)
`tests/test_slander_cross_player.tscn` – 97 checks, real ENet. `tests/test_lot_doors.tscn` now waits for the server's actual rejection of the spectator RPC instead of a fixed 0.8 s delay (154 checks).

### Careers (K1, 24 November 2026)
`tests/test_career.tscn` (146 checks): track catalogue and gendered titles, weekday schedule and arrival window (+ walking grace), shift outcomes by mode and capacity, leaving early (panic: understanding vs stigma), slacking caught, workplace events, absences and warnings (once per day, no repeat after rewind), sick-day budget and boss reaction, firing and job search, forgiveness of warnings, quitting, promotion contests against NPC colleagues and real characters, scheming (works / caught / discovered, daily cap on harm), AI schedule decisions (once per day; sick call before unexcused absence), strict snapshot + JSON + 16 invalid variants + fuzz 300, private HUD lines without numbers; scene with a real offline world: server rejects invalid career commands, the character walks to the sidewalk and leaves the lot (hidden, ignored by lock/wall checks), save/load during a shift, return via the sidewalk, wage into the lot budget (`wage` ledger entry), AI absence and firing, AI goes to work in the morning (alarm clock), race/scheme consequences on characters, client puppet hides while away.

### Living costs and debt (25 November 2026)
`tests/test_bills.tscn` (144 checks): billing and autopay order, partial payments and late fee on the owed amount, corner-shop tab and empty pantry, power cut / eviction notice / bailiff, bank loan instalments and default to debt collection, loan shark escalation, secrecy (neutral ledger entry), interest cap, benefits, rewind and catch-up cap, pruning of expired records, AI money decisions, strict snapshot (22 invalid variants) + 300-mutation fuzz, and a real offline world scene (server refusals, player money actions, appliances blocked without power, loan shark visit exposing the debt to the household, bailiff seizing a purchased item, money friction, confession and repayment, save/load round trip, step cost).

`tests/test_gambling.tscn` (128 checks): action catalogue, house edge over 20 000 bets (about −10 %), stake rules (dependence, chasing, budget share, caps), anonymous ledger entries, daily bet limit, evening discovery of hidden losses, confession, self-exclusion and relapse, AI exit choices, HUD without odds, strict snapshot (17 malformed variants + 300 random mutations), and a real-world scene (server rejections, budget-paid bet, addiction counted once, empty budget closes the gate, discovery at home, register blocks direct commands, content off, owner-only HUD, save/load, performance).

`tests/test_hustle.tscn` (138 checks): gig catalogue and actions, blocks (age, opening hours, daily limit, away, rewind), gig resolution (earnings, police attention, catch, fines, record from the second shoplifting offence within 30 days, always for fencing, benefits check, early return), catch chance with cap and experience, decay and pruning of empty records, secret income / confession / pledge / relapse, record penalty in `Career.job_search`, the `fine` bill and bailiff, `revoke_benefits`, AI (one roll per day, only under financial pressure, honest characters never steal), number-free HUD, 17 broken snapshots + fuzz 300; world scene: server rejections, a player's cash-in-hand job off the lot with earnings in the budget ledger, daily limit, being caught with a fine larger than the budget, police letter home, benefits check, evening discovery, confession, pledge and relapse, AI window, grey economy off without bills, owner-only HUD, save/load, performance.

### Privacy locks and door/window models (B4b-2, 25 November 2026)
`tests/test_door_privacy.tscn` (89 checks): `DoorPrivacy` rules (activities, key validation, one lock per
character and door, limits, safety expiry and clock rewind, knock cooldown, notices), answers and their
distribution, snapshot round-trip / 20 corrupt variants / fuzz 300, `LotGrid.enclosing_door` (single room, nested
bathroom inside a flat, two entrances, size limit, invalid points, view restored, locks ignored, cache and
invalidation, performance), the game world through the real `SimAgent._begin_acting` and `_walk` (shower lock,
"just a moment", cooldown, unlock after the activity, player command, someone inside, partner at home, sleep
unheard/woken, 12 h safety, opening for a close person, refusal for an enemy, foreign lock change, leaving for
work, disk save/load, system switched off), a player-owned character in multiplayer (no automatic answer, HUD
notice) and the Blender models (sizes, triangle budget, door and window nodes in the world, glass material,
window collision, procedural fallback). `test_lot_doors` now accepts the glass of the Blender window model.

### Sulking and forced doors (B4b-3, 26 November 2026)
`tests/test_door_force.tscn` (82 checks): DoorPrivacy v2 rules (sulk lock with opponent, conflict memory and TTL,
rewind, broken doors, repair, daily AI limit), probabilities (sulk opening and forcing chance bounds and distributions),
version 2 snapshot round trip, v1 → v2 migration, 23 malformed variants and a 300-mutation fuzz, and a live offline
world: argument through `HouseholdDynamics._on_conversation`, utility weight of *hide*, sulk lock through the real
`SimAgent._begin_acting`, the opponent knocking, a player forcing the door through `NetSession.handle_lot_action`
(distance, malformed requests, unknown door), consequences for victim / witness / actor / ColdWar, locks refused on
broken doors, repair from the budget and the ledger entry, the locksmith only with money, AI forcing through the real
`SimAgent._walk → _locked_out` path (statistical), one force per day, no forcing for player commands or good
relationships, disk save/load and the disabled system.

### Personality and story section (C7b, 28 November 2026)

`tests/test_story_editor.tscn` (106 checks): trait budget and conflict rules, compared exhaustively with the button state and the strict validator on 2,000 random trait sets; sync with continuous trait levels in the rule and in the slider panel; capped sets; the `apply_changes` whitelist (identity, predispositions and unknown fields cannot pass); the live text filter plus 300 fuzzed strings; explanations for every trait, aspiration and past job (matching `Career.track_from_story`) and gender-neutral wording of texts and UI labels; keyboard focus, Tab in the backstory, screen-reader descriptions, forcing disabled buttons, content settings full/muted/off including live changes, locked editing; creator → game (undo/redo, persistence, starting career, public snapshot without story/aspirations/traumas, forged trauma dropped when topics are off); owner editor with Ctrl+Z/Y and Apply; timing (section load ~0.1 ms, one backstory keystroke ~10 ms per frame including the preview).

Note: `godot_check` only checks a fixed list of 60 scripts; new scripts are additionally compiled with `GDScript.reload()`. In Godot 4.7 `LineEdit.insert_text_at_caret()` does not emit `text_changed`, so tests emit it to simulate typing.

`tests/test_editor_shell.tscn` (84 checks): `GameSettings.ui_scale` / `editor_advanced` validation; the shell alone (8 tabs in order, one visible page, wrap-around, basic/advanced visibility and notes, 5 % keyboard step, font and control-height scaling at 0.8 / 1.6 / 1.0 with exact restore, late-added controls rescale, settings changes apply live); the real creator (every control in its tab, preview outside the tabs, Personality tab has its own explanation, basic mode hides advanced controls without touching the draft or undo history, every tab has something to focus); keyboard and gamepad (Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+PgDn / PgUp, L1 / R1, plain PgDn does not switch, Tab cycle in every tab never leaks into a hidden tab and visits every control, arrow moves a slider by 5 % into the draft, Ctrl+Z / Ctrl+Y, the clothing workshop blocks shortcuts); 320 px at scale 1.0 and 1.6 (no horizontal overflow in any tab, also with advanced sliders) and back to the wide layout; timing (tab switch < 8 ms, full rescale < 60 ms); the real owner editor through the HUD (tab mapping, arrow edit + Ctrl+Enter applies to the live character, 320 px, Esc). Note: the headless window is 64 × 64, so tests set 320 px and 1600 px explicitly.


### Character toolbox: random, presets, templates (C6c)

`tests/test_character_toolbox.tscn`: presets change only their own fields and have no gendered or ethnic names; locks hold over 500 seeds and every result passes the strict validator; plausible distribution (height mean/sd, hairstyles, uniform skin tone) and height independent of gender identity; `mind` is never randomised; canonical output; look-only templates contain no private data or uid; whole-character templates include `mind` only with the explicit option and never when topics are off; tampered/oversized codes rejected, 300 fuzzed codes never crash, bidi/control characters and out-of-range values repaired; file names stripped of paths; UI in the creator (random + undo, presets in tabs, code and file round trips, content setting, disabled gate, 320 px) and in the owner editor (identity protected, Apply); preview detail tools collapse on narrow windows.

### Character preview stage (C6b)

`tests/test_character_preview_stage.tscn` (126 checks): light presets and their exact parameters, the default studio setup unchanged, smooth monotonic zoom with the legacy framing at zoom 0, wheel and drag input, yaw slider sync and wrapping, NaN rejection, poses really moving bones over time (and not while hidden), props per pose, pose surviving a slider change, the preview visual staying `PROCESS_MODE_DISABLED`, per-group apply-time budgets on the game's async hair/clothing path, the stage controls collapsing below 520 px (the player's own toggle wins), and the creator draft and undo history staying bit-identical after every preview change. `tests/test_character_preview.tscn` also checks that the editor still fits 1280×900 and 360×800 with the new controls.
	
	### Outfit by situation (C5-fin, 30 Nov 2026)
	
	`tests/test_outfit_situation.tscn` (88 checks): situation rules (sleep / exercise / shift / day return / night
	unchanged / shower), manual choice and its end, default outfit changed by the editor, depression "stuck in
	pyjamas" (cap, once per day, overridden by work, cleared when the topics are switched off, player command always
	succeeds), snapshot v1 strict + JSON + 300-case fuzz, decision cost (≈ 3 µs), `SimVisual` five outfits with their
	own garments (≈ 3 ms warm), snapshot never mutated, live edit keeps the override; offline world through the real
	`_begin_acting` / `command` → `sim_tick` → `_finish`, owner HUD line, save/load from disk; real ENet (dedicated
	server + 2 clients): replication to puppets, `dress_sport` over RPC, another player's character refused, a target
	refused, invalid category ignored on the client, late join.

### Identity in speech and aspirations (C7c, 1 Dec 2026)

`tests/test_identity_aspiration.tscn` (85 checks): pronoun tables; IdentitySpeech endings and pronouns for 4 × 4 speaker/listener genders, literal nickname insertion, token removal without a listener; no addressee-token line is ever drawn without a listener and the RNG is drawn once either way; every addressee line resolves cleanly; NameField agrees with the strict server validator in 11 cases and its suggestion always passes strict validation; aspiration multipliers are exactly 1.0 without aspirations, stay within 0.8–1.4 for all 45 combinations × 81 actions, never boost harmful actions and never dampen help-seeking; daily fulfilment, drift, strict snapshot + JSON + 17 invalid snapshots + fuzz 300; career drive; offline world: multi-word first name, nickname by closeness, measurable change of the planner's choice (reading 35 → 61 of 200 with *Career*), gender/name do not change utility, fulfilment moodlet via real action completion, save/load from disk.

The same run fixed a pre-existing save/reload determinism bug found by `test_household_resume`: `Rivalry` did not save the time of its last clean-up (`last_gc`) or the rival-nearby pauses (`near`), so after a cold reload the clean-up ran at once and the household drifted away from the never-saved control. Both are now saved as optional keys of snapshot v1 (older saves still load); `test_rivalry` 154/154 and `test_household_resume` 10/10 (30 days with six reloads identical to the control). `tools/diag_c7c_resume.tscn` compares hourly snapshots of a reloaded run against a control and prints the first divergence.


### `test_main_menu_flow` (C8a, 1 Dec 2026) – 102 checks
Main menu without a window redirect in headless runs, pages, crisis help, address and share-code validation, New game →
creator in submit mode → launch configuration, last character (and a damaged file), pasted code with line breaks,
content settings off, online configuration, spawn-data whitelist, offline launch through `Main.launch_config` with own
character, save + Continue + overwrite confirmation (double click ignored), host and client launched from the menu over
real ENet, server-assigned UID, puppets without private fields, private details only for the owner, identical public
snapshot and appearance signature on three peers (non-trivial: two different characters differ).

### `test_main_menu_c8b` (C8b, 2 Dec 2026) – 87 checks
Menu UI scale (1.0 / 1.4 / 0.8, limits, NaN, no inflation on repeated changes, creator not scaled twice); focus graph
driven by real `ui_down` / `ui_accept` / `ui_cancel` actions and D-pad joypad events (wrap, page entry, back to the page
button, SpinBox line edit, Tab order, disabled controls skipped, build time); Edit character offline and as host,
content settings off, overwrite confirmation, invalid address; confirmation waiting for the preview (disabled button,
no double submit, edit cancels, completes when the build finishes, time limit, cancel while waiting); a real threaded
hairstyle build in the creator (selection time and wait measured); the last-character file keeps the player's own
mind data for the same character when topics are off, a new character inherits nothing; ENet: server with topics off
accepts a character with traumas, strips them and notifies only that client; a client with hidden topics joins a full
server without a notice.
Known: `test_main_menu_flow`'s "creator opens within 6 s" uses the synchronous headless asset path (5.3–5.9 s alone,
8.7 s when two test batches run in parallel) – run it on its own.

## Wall cutaway (B5a, 2 Dec 2026)

`tests/test_wall_cutaway.tscn` (124 checks): the pure occlusion rule (wall between camera and focus, lateral band
and exit hysteresis, hidden floor depth, symmetry over 400 random cases), synthetic walls (smooth monotonic height
animation, originals switch to shadows-only, the clone spans exactly 0–0.5 m, dark cap, header and window glass
above the cut disappear, rotated non-box pieces, collision unchanged), hold time and invalid input, lifecycle
(re-registration, restore, freed walls, freeing the cutaway), performance (200 walls, under 1 ms per frame in
headless runs), and the real main scene (house walls registered at full height, front wall and front door cut
from the garden while the back wall stays, a player-built wall with a door re-registered after rebuild and
removed after demolition, characters at work are not a focus, key C and settings, the eight-bed annex).
`tools/cutaway_export.tscn` exports the visible geometry after the cutaway for an external render.

## Trauma and triggers (3 Dec 2026)

`tests/test_trauma_memory.tscn` (107 checks; includes an agency check: active coping reduces a strong imprint
within two weeks): configuration from the story and live editor edits, cues (strength
by intensity, muted and off modes, the 90-minute gap, the linked person), accumulated strain and imprint caps,
recovery (time always heals, support, grounding, safe habituation vs. sensitisation, avoidance growing from lived
arousal and amplifying reactions), deterministic bad dreams once per night, intrusive memories every two hours at
most, bounded multipliers over all 81 actions, strict snapshot with JSON round trip, 19 malformed variants and a
300-case fuzz, `PsycheExt` with old saves, text checks (no violent detail, no numbers), performance, and the
real world: argument, insult, witness, bill reminder, eviction notice, dismissal, forced entry, proximity, the
breathing exercise through the real `_finish`, 24 simulated hours, the off mode, `GameSave` capture/apply and a
public spawn without any trace of it.

## PvP consent and server rules (3 Dec 2026)

`tests/test_pvp_consent.tscn` (122 checks; incl. protected players keeping the always-allowed actions): action tiers and list consistency with `ActionLibrary`, the full
`ServerRules.block` matrix (81 combinations) with the fixed reason order and texts, the public rules snapshot
(strict validation, 13 malformed variants, 300-case fuzz), differences and the join notice, `GameSettings` values,
the planner filter, offline unchanged; real ENet (dedicated server + 2 clients): rules on join and on change,
roster levels, rejection through the real command RPC with an explanation, mild vs. harsh, the server cap, own
protection, the 90 s delay driven by `_process`, NPCs unaffected, slander judged by the victim, forcing a locked
door, forged choices and the RPC rate limit, a held character of a disconnected player; listen host: own level from
Settings, content changes broadcast to clients, the cap applies to the host too; `pvp_check` cost (~14 µs).
`tests/test_multiplayer.tscn` now sets both players to `open` before its player-vs-player insult check.

## Proposals between players (4 Dec 2026)

`tests/test_proposals.tscn` (211 checks since 9 Dec 2026; the NPC section checks the server gate – owned actor,
uncontrolled target, kind, client side – an NPC reconciliation accepted, an NPC date answered *yes* by the player only,
a flirt muted per NPC with the AI score dropping to 0, the 180 s / 6 h / one-pending limits, a taken-over NPC making the
answer stale, cleanup when a character leaves and bounded memory): `ProposalPolicy` units (types, choices per kind, ownership, double answer,
deep copy of data, per-asker / per-target / server limits, pair pause after refusal and expiry but not after
acceptance or withdrawal, TTL and clock rewind, mute/unmute and its cap, dropping a leaving character, client packet
sanitisation incl. bidi and control characters), a 600-step resolve fuzz and 300 random packets,
`SimAgent._consent_answer` guards, `Romance.resolve_ask(force_fit)` incl. the 18+ guard, HUD rows (local content
off → a neutral line with declining choices only, no content or hint), mutual proposals in the same instant; real ENet (dedicated server + 2 clients): no answer → the AI does not decide,
forged consent keys do not help, flirt reciprocated / uncomfortable, reconciliation refused, date *not yet* then
*yes*, forged answers over RPC (foreign peer, string/float pid, wrong kind, wrong type), expiry without penalty,
withdrawal via *cancel*, target leaving, mute and unmute (incl. the asker trying to lift it), an accepted proposal
the target cannot carry out right now (both players told), an answer from a peer that no longer controls the
target; listen host as the target of a secret date with the private infidelity hint, and a structurally decided
date to a taken character without any dialog. `tests/test_rivalry.tscn` now expects a proposal instead of a
rejection for reconciliation with another player's character.


### Narrowed choices under anxiety (4 Dec 2026, evening)

`tests/test_choice_strain.tscn` (75 checks): kinds of sentences and the always-free list (seek help, withdraw
consent, break up, answers to proposals, panic-usable actions, manipulative actions outside the module; every
mapped action exists in `ActionLibrary`), strain ranges and monotonicity, muted/off scaling, preparation relief,
person-bound load, a 3000-input fuzz (NaN, INF, wrong types), tier edges and freeze chances (cap 50 %, halving,
guaranteed pass after two freezes), the attempt log (window, rewind, caps, reward once per window), a 20,000-series
Monte Carlo (never more than two freezes in a row, ~50 % first-attempt freeze at tier 3), texts (no digits, no
self-blame, Czech forms for all four grammatical genders), HUD hints (words, greyed tier 3, everything still
selectable, *Breathe first* row, malformed server data), and the live world: calm character draws no RNG, anxious
character freezes at most twice, determinism, mastery without farming, exempt actions under maximum anxiety,
trauma and betrayal tied to one person, private detail contains only integers, breathing via the real `_finish`,
a real `command()`, content modes muted/off, performance (`strain_hud` ~0.2 ms, freeze decision ~0.1 ms) and a
24-hour simulation without NaN.

## Rooms and daylight (B5b, 5 Dec 2026)

`tests/test_room_atmosphere.tscn` (80 checks): sun curve and region classification (open-plan house, bathroom, annex, outside, away, NaN), daylight factor, the pure hourly effect (sleep/night/away do nothing, the dark streak resets at night but not during a nap, moodlet from the third dark hour with bounded strength, burden relief never below baseline, 1.5× in a depressive episode), crowding (three people under 3 m² each, two under 1.5 m² each), `LotGrid.rooms_layout` with two adjoining rooms (doors do not merge rooms, windows outside = full, into the other room = half, removing walls merges/opens rooms), wall-aware appeal, identical rooms on authority and client (`public_snapshot`) and after save/load, cache kept when only money changes, world integration (`room_light` off by default in headless tests, bathroom at noon, garden, night, away, burden cap, crowding, back house wall blocks garden appeal, `room_info` text, cleanup, real `_lot_appeal_tick`) and performance (full flood fill on 80 × 80 cells ≈ 10 ms, hourly tick ≈ 0.1 ms).

## Place-bound triggers (5 Dec 2026)

`tests/test_place_triggers.tscn` (66 checks): zones for every piece of starter furniture, annex only when built,
NaN/INF, `away`, key validation and labels (no digits in names); imprint remembers the place only for place-bound
profiles and only in play; story imprints have none; `place` cue only on entering, weaker than the original stimulus,
gap, muted/off modes; safe calm returns habituate (processing up, waves down); avoidance bounded 0.35..1 and relaxed by
processing; place of origin kept; pending load carries the place; strict snapshot (round trip through JSON, saves
without places, 7 invalid variants, sanitised non-place-bound place, stored name ignored, 400-variant fuzz); texts
(no template markers, no violent details, no numbers); performance (`zone_at` ≈ 0.5 µs, `place_weight` ≈ 1 µs);
real world: `trauma_acquire` in the bedroom, real `_trauma_tick` entry/stay/away, `Planner.choose` picks the other bed,
a character without an imprint still picks the nearest bed, critical exhaustion floors avoidance, the only bed is still
used, a room built with real `lot_apply_action` is `built:<oid>` and the SimAgent place cache refreshes after the door is
bricked up, catching a partner in the bedroom, topics off, GameSave round trip, public spawn data, 12 h simulation.

## Therapy as a process (6 Dec 2026)
`tests/test_therapy.tscn` – 144 checks: action catalogue and texts; booking (waiting times, office hours, weekday slots,
therapist rotation, fit distribution); session window and neutral payment; alliance, rupture and repair, hard
sessions, homework bonus, cut-short sessions; completion (12 covered sessions / by agreement privately); missed
sessions (fee, removal, no backlog after a long gap); AI (one decision per appointment, daily roll, lazy RNG so calm
characters keep their random stream, skip rate rises with depression but is never certain); HUD lines; strict snapshot
with JSON round trip and 18 mutations; real world: server rejects nonsense, booking, leaving for a session with masked
public label/action, direct effects with floors, diminishing returns, partial-course ending, muted vs full topics,
homework, telling the household (support or stigma), missed session in the tick, private lines only for the owner,
topics off, the AI books under real need, save/load, performance.

	
	## Psychiatrist and medication (6 Dec 2026, evening)
	`tests/test_medication.tscn` – 188 checks: action catalogue and private public labels; booking (waits, office hours,
	weekday slots); visit decisions (no medication, antidepressant, antipsychotic, calming bridge and its refusal with an
	addiction risk, co-payment, cut-short visit); onset (energy before mood), response distribution, side effects fading or
	persisting, emotional blunting; regularity, abrupt stop with discontinuation symptoms, running out, tapering without
	symptoms, switching at a check-up; calming tablets (daily limit, gap across midnight, tolerance, dependence only with
	addiction topics, rebound, one renewal); missed check-ups; AI decisions and their distributions; therapy cancellation
	(notice, office hours, once per covered course, AI uses it instead of skipping, v1 → v2 migration); strict snapshot and
	a 400-case fuzz. Scene with a real world: server validation, masked off-lot visit, neutral ledger, daily dose and its
	effect on depression over a month, alcohol combination, abrupt stop, owner-only HUD lines, topics off (also mid-course),
	AI booking, save/load, performance.
	

## Server rules in the Settings panel (7 Dec 2026)
`tests/test_settings_server_rules.tscn` – 78 checks: `pvp_state` construction and normalisation (never a pending
*lower* protection), 18 hand-made forged packets and a 3,000-case fuzz of `validate_pvp_state` (accepted packets keep
the invariants and are fixed points), the scope matrix (offline / host / client / dedicated) and its notes,
`panel_lines` (offline, waiting for rules, differences in both directions, server cap, countdown, last second,
"waiting for confirmation" vs. "does not apply", Czech plural forms, incomplete or forged views), the offline panel and
its refresh cost. Real ENet listen host + client: the panel finds the game's `NetSession` (and explicit `bind_net`),
player counts on both sides, the locked cap on the client, live update of an open panel when the host changes a
rule, the confirmed state through join, lowering, a delay after an attack, its extension by another attack, its
expiry, the server rate limit and the honest warning, cancelling a delay, five forged packets and forgetting the state
on disconnect.


## Artificial light (B5c, 7 Dec 2026)

`tests/test_room_lighting.tscn` (94 checks): catalogue consistency and light parameters, colour from temperature, fittings in built rooms with wall shielding, illuminance of built and fixed regions (with and without power, zero/NaN area), merged rooms after demolishing a wall, switching by occupancy (day, night, empty, sleeping, no power), the pure evening effect (dark streak, power cut, bare bulb, warm lamp, cool LED, over-lit, default house neutral, NaN state), running cost and the energy bill, `DayNight.apply_lamps` (per-lamp state, power cut, freed lights), world integration (`_lamp_tick`, `room_atmosphere_hour`, `room_info`, room_light switch off), strict validation of the server's lamp packet, and a real ENet server/client run (lamp on/off and power cut replicated, late join, no resend without change, a client cannot send lamp state to the server). Built rooms now count as indoors for indoor items (checked in the same test).

## Social deprivation (8 Dec 2026)

`tests/test_social_deprivation.tscn` (127 checks): onset from complete isolation (loneliness → isolation →
deprivation in the expected windows), one chat a day keeps a character well, sparse and superficial-only contact
(capped at 40 % of the need), work shifts, dwell before a stage rises and hysteresis on the way down, aggravating
circumstances, vulnerability, sleep, rejection; personality (sociable earlier, loner later but not immune, a loner is
fine with a chat every two days); recovery (awkward first contact, relief, rust, support, therapy with and without the
`isolation` focus, recovery slower than onset, way back even from the maximum); bounds of every effect for all stages ×
rust × content modes, paradoxical withdrawal with texting / seeking help still appealing, insults unchanged, private
lines and moodlets without numbers or template markers in all grammatical genders, deterministic thoughts without
harmful content; content modes (off = nothing, muted = half); strict snapshot, PsycheExt migration of older saves,
3000-case fuzz; a real world (moodlet, private detail and HUD, AI weights and planner ratio chat : text, conversation
chance, rejection, help gate, depression vulnerability, therapy focus, player command not blocked, contact through
`socdep_contact`, shared moments, therapy and a real conversation through `_finish`, off / muted in the world); five
game days alone vs. in a pair; GameSave to disk and back bit-for-bit with derived effects restored and deterministic
continuation, an old save without the key; no extra RNG draws; real ENet (dedicated server + 2 clients: the owner sees
the private line, another player learns nothing, public spawn data clean, topics off on the server removes the line);
performance (module step and action weight in microseconds).

## Menu and world save directory (8 Dec 2026)

`res://tests/test_menu_save_directory.tscn` (31 checks) covers ChatGPT QA #665. The offline save directory is decided by
one rule, `scripts/save/save_paths.gd` (`SavePaths.offline_save_directory`): an explicit `save_directory` wins, otherwise
the eight-adult household (default in a real window) uses `user://saves_extreme8` and the classic small household uses
`user://saves`. The test checks the rule, that a menu without an explicit directory uses it and passes it to the world,
an end-to-end eight-person household (New game, save, back to menu, Continue, the same residents), that old small
households stay separate, and that a clock tick after the world has left the tree produces no engine or script error
(caught with a `Logger`, with a control check that the logger really catches errors) and leaves no character connected
to the `GameClock` autoload.

Related fixes in the same run: the canonical `sit` clip puts the pelvis at 0.50 m (ankle about 8 cm above the floor, the
target of SimVisual's foot-contact solver), so `test_assets` passes 155/155 again; `test_anatomy_hq_posture` simulates a
floating start by offsetting the body pivot; `test_character_lod` verifies the "distant character detail" option on a
built settings menu instead of reading the `.gd` source, which is not readable in an exported build.

## Who knows what: coming out (8 Dec 2026)

`tests/test_disclosure.tscn` (105 checks): facets derived only from identity (including nonsense types), public lines
never naming a facet; reaction probabilities (close / neutral / prejudice combined with a bad relationship / traditional
but close and caring, NaN/INF inputs), outing probability bounds; coming out and the record (minors, self, no facet,
already known, another player's character only hears), the distribution of reactions for close people; the initial
state (≈40 % open, partner always knows, distant people never, determinism, limits); settling "needs time", at most
four reconsiderations of a rejection, outing rules, hiding strain; strict snapshot with 17 corrupted variants and binary
round trip; and a real world: server rejections, a player's coming out through `NetSession` with only "Confiding: X"
public, effects of acceptance and rejection, content off (relationships yes, stress no), outing as betrayal, the daily
settling step, hiding strain over three days and its fading, AI (cooldown, never towards a listener who voices firm
traditional views), private lines per owner, save/load through `GameSave`, performance (~0.06 ms per step).

## Floors and wall finishes (B5d, 9 Dec 2026)

`tests/test_surface_finish.tscn` (117 checks): catalogue consistency, prices per m² (rounding, area cap, NaN), reflectance multipliers for lamps and daylight, flat appeal and mould penalty, the pure damp model (carpet in a windowless bathroom moulds after 10 days, 17 with a window, tiles never, drying, mould does not dry, caps, NaN), moodlets; LotGrid v5 (anchor checks, invalid kinds/ids/prices, atomic replacement with 24-hour refunds, money unchanged when funds are short, stripping, limit 64, damp bands and revision bumps); regions (finishes belong to their room only, wall areas from cells and window glass, fixed-region areas, dark walls ≈70 % lux, wet regions incl. a bought shower, outside rejected); split and merge of rooms (newest wins, dormant records, split restores each part); save v5 JSON round trip, v4 migration, nine corrupted variants, invalid anchors dropped with capped refund; public snapshot (client copy, identical finish map, eleven forged mutations, limit, older v4 server); world integration (`finish_quote`, actions, `finish_same`/`finish_outside`, eleven days of damp → mould → moodlet and room info, replacement removes mould, fresh-room moodlet, visual floors and wall overlays registered with the cutaway, no rebuild without change, deterministic procedural textures, game save validation); NetSession validation (eleven malformed requests); a real ENet run (a client orders a finish, the server prices it from the house area, the snapshot reaches the client and a late joiner, a forged RPC is rejected, the client never computes damp); performance (finish map, cached region lookup, cached wall area, visual build).

### Prejudice about identity setting (10 Dec 2026)

`tests/test_prejudice_setting.tscn` (87 checks): `GameSettings.prejudice` validation (eleven invalid values, default, reset, content warning); `Disclosure.reaction_p` per mode (full identical with and without the key, muted never rejects and never accepts less than full, off always accepts), distribution over 400 coming-outs per mode and identical outcomes and RNG state for full; `settle` (muted: "need time" always accepts, rejection softens more easily; off: even permanent rejection accepts without an RNG draw), `due_entries(all)`, `outing_p` (full unchanged, muted half, off never); ServerRules v2 (snapshot, nine malformed snapshots, fuzz 300, description, differences both ways, scope and note, join notice); the settings panel (option, sync, "mute sensitive topics"); a real household (hostile listeners: rejection only in full, settling after switching to off with joy and an improved relationship, outing per mode in the daily step, strain of hiding 0.95 / 0.48 / 0, AI confides only when no rejection is expected); real ENet with a dedicated server and two clients (rules with `prejudice` after joining and after a change, coming out to another player's character is only "heard" in full and off, the daily step does not change it, the facet stays out of the public label and only the owner receives the private detail).

### What the household sees of low mood (10 Dec 2026)

`tests/test_seen_struggle.tscn` (112 checks): signs only from behaviour with a cause gate, masking hides most but
not all, noticing and fading, the two-day cooldown, reaction probabilities (sum to one, monotonic in stigma,
relationship, care, own experience, stress and belief; neither extreme is certain; muted = no dismissal),
acceptance of support, distributions and determinism, masking dynamics (no trap: brushed support loosens it),
limits and pruning of a full table, strict snapshot + 300-mutation fuzz, lines without numbers or suicide
content; in a real world: noticing (near / far / away / asleep), a reaction in a real step, the effects of all four
reactions, masking costs, mental-health off/muted, another player's character does not react, private lines,
the main-loop hook, save/load and step cost.

### Cinematic perception (PsycheCinema, 11 Dec 2026)

`tests/test_psyche_cinema.tscn` (73 checks): the pure mapping (calm and empty mind neutral, film look only adds grain/aberration/vignette, depression lag/pitch/FOV/pan/zoom/contrast/tone and monotonic lag, anxiety and panic shake, elevated mood without any pan/zoom advantage, intoxication sway and double vision), settings (mental health off/muted, body off, reduce motion: no shake/sway/FOV/double vision, lag ≤ 0.2 s, and with everything off exactly the default image and camera), determinism and blending, `GameSettings.cinema_opts` and type validation, a fuzz of 3,000 malformed inputs (NaN/INF/strings/arrays) that must stay finite and within bounds, `CameraRig` (neutral parameters reproduce the original camera formula exactly, measured lag convergence, pitch −6° and FOV 45°, delayed yaw, bounded roll and shake, reduce motion keeps the horizon level, sanitising of NaN/INF/text), integration in a real `Main` (film layer below the HUD, private `elev`/`drunk` in the mind detail gated by content settings, smooth transitions, camera receives the parameters, reduce motion applies immediately), per-frame cost and shader parsing with all uniforms.

### Psychological sound (PsycheSound, 11 Dec 2026)

`tests/test_psyche_sound.tscn` (91 checks): pure mapping (calm/empty mind neutral; depression low-pass, level, reverb,
music cut and level, anhedonia; monotonic cut; anxiety as mild harshness + breath without ringing below 0.75; extreme
arousal ringing; panic closes the world and rings; elevated mood; alcohol chorus), determinism, octave blending and
junk-safe blend, modes and content settings (off, soft, invalid mode, MH off/muted, addiction off), GameSettings
validation, a 3000-input fuzz with bounds and timing, deterministic seamless synthesis of the ringing (≈ 6.8 kHz) and
breath loops, bus integration (effects added exactly once and idempotent, disabled when neutral, smooth transition,
target cut/levels/reverb, music combined with the anxiety low-pass and in the Music bus level, steady state writes
nothing, inner sounds on the Inner bus with the −27 dB cap, fast-time attenuation, soft/off fade within 0.2 s, chorus
off in soft), frame cost, the settings menu option and the in-game PsycheFX → AudioManager path.
### Life chronicle and diary (12 Dec 2026)

`tests/test_life_chronicle.tscn` (101 checks): classification of 46 sample memories and of **every** `remember()`
template found in the source tree (none may fall into "other"), the sensitive safety rule, beats (merging, day cap
keeps heavy events, pruning after 14 days while milestones stay, secret weight, minute bounds, control/bidi cleaning),
arcs and chapters (rising → crisis → resolving → resolved; scar after an unresolved crisis and heavier recurrence;
faded; idempotent day roll), the diary (style per state incl. content settings, determinism, flat vs elevated length,
empty day, crisis and chapter lines, gender markers, no slash forms, sensitive events never quoted, no suicidal or
food/weight wording), strict snapshot with JSON round trip, 26 targeted corruptions and a 300-mutation fuzz, the HUD
payload (sanitising junk from the network, row caps, profanity censoring), and a real world: memory → chronicle,
actions with the addiction setting, the real completion of the journaling action (entry, interrupted = nothing,
addendum), owner-only `net_detail`, no leak into public properties, day roll, save/load and timing.

### Own places and habits (12 Dec 2026, evening)

`tests/test_territory.tscn` (110 checks): object keys (bought vs default furniture, outside the tree, invalid keys),
habit growth/saturation/fading/pruning and limits, claims (clear, contested between flatmates, partner sharing, after
a break-up), AI weights (own / someone else's / critical need / sofa vs bed) and sleep quality, intrusion bookkeeping
(partner is never an intruder, one record per pair, discovery window, witnessed closes the record, caps), nights
without a bed, the private line (words only, no digits, control/bidi cleaned, length cap), strict snapshot with JSON
round trip, 18 targeted corruptions and a 300-structure fuzz, timing, and a real world: habit from the real household
step, owner sees / finds out / is displaced, exhausted intruders are forgiven more often, partner may lie in the bed,
cooldown, the real planner sends a tired owner to her own bed although another one is closer, sleep multiplier, sofa
nights, save/load (incl. rejected invalid section and older saves), and three days of real simulation.

The existing pause checks in `tests/test_multiplayer.tscn` exercise the reliable speed change (pause/emergency pause reach clients through
`_s2c_clock_speed` with an epoch, so a late unreliable clock packet cannot revert them).

### Chapter echo (13 Dec 2026, evening)

`tests/test_chapter_echo.tscn` (141 checks): wounds and witnesses from closed chapters (adults only, notice rate,
subject cap), gossip only for public themes (never mind or identity; addiction only with the topic enabled), comeback
for a resolved crisis, command blocks (self, minor, no wound, identity not offerable, cooldown, offer cap, topics off),
acceptance probability and listening quality (monotonic, never certain, NaN-safe, stigma only for mind/addiction),
processing with diminishing returns and the brush-off case, `LifeChronicle` v2 (scar boost 1.3 → 1.1, v1 migration,
strict snapshot), classification of every new memory template, diary reaction, generic public lines, strict snapshot
with 12 targeted corruptions and a 200-variant fuzz, and a real world: chapter closed by a day change → wound,
gossip line; server rejections; a player command through `NetSession` with neutral public labels; good and brushed-off
talks; an offer with its cooldown explained by the server; mental-health topics off; AI once a day and never towards an
enemy; save/load including corrupted and older saves; performance.

`tests/test_household_dynamics.tscn` now runs to the end in a subprocess (about 260 s); the loneliness fix in the
planner and the sleep decay change were made for its "no critical needs" criterion.

### The polyclinic (13 Dec 2026)

`tests/test_clinic.tscn` (96 checks): wings and opening hours, presence and waiting-room encounters (deterministic order,
symmetry, repeated meetings, the 512-pair cap, forgetting a person), crisis-centre blocks (topics off, minors,
already there, cooldown), leaving early, plan, referral validity/expiry/consumption, AI calibration (acute only, once per
three hours, barrier and stigma fear, appointment soon, existing plan; lazy randomness), `Therapy.book` with a referral,
strict snapshot with JSON round trip, 13 targeted corruptions and a 500-variant fuzz, text sensitivity, and a real world:
server command at 2 a.m. on a Saturday, neutral public label, acute relief with a floor, cooldown, booking with a referral,
waiting-room encounters (friends, enemies, topics off), telling someone who met you there, presence during therapy and
psychiatrist visits, cleanup of stale presence, AI in crisis vs calm, save/load (including saves without the section),
privacy and performance.

### Learned silence (14 Dec 2026, evening)

`tests/test_learned_silence.tscn` (103 checks): sensitivity bounds and NaN safety, learning per person / theme /
general with diminishing gains, spread when a second person brushes off within 30 days, the block threshold after three
brush-offs, lazy exponential decay (exact 1/e at τ, reads never change state, blocks lift with time), healing
(quality threshold, corrective experience with others vs. the same person, apology ×0.4 / ×0.75, therapy, sensitivity-
scaled healing, never below zero, pruning), weights (never below 0.15, acceptance penalty ≤ 0.45, clipped / NaN-safe),
caps (people, recent, subjects – a new subject is never evicted on insert), private lines (no numbers, themes hidden
when the content is off, nobody sees another character's silence), strict snapshot with 12 manual corruptions and a
300-mutation fuzz, and a real world: brushed talk through `ChapterEchoHooks` → silence and a ledger grievance → server
rejection via `NetSession` with an explanation, owner-only HUD lines, harder acceptance of an offer from that person,
AI opens up only to others, planner confide weight, corrective talk, apology, confide dismissals through
`SimAgent._start_confide`, therapy, save/load (corrupt and older saves), performance, and the module switched off.

### Clinic secret v1.1: telling the victim, damping (15 Dec 2026)

`tests/test_clinic_tell.tscn` (82 checks): telling-the-victim block order (self-reveal guesses are not passed on,
teller gone, already told), no dice roll, rebuilt record after eviction, limits, damping of repeated disclosure
(listener probability, 1,000 paired rolls, AI probability, 3-day gap vs general gap), snapshot v1 with and without the
`told` counter, and a real world: server validation through `NetSession` (did not hear it, wrong victim, foreign
action, nonsense targets, minor, topics off, victim away), defend and cold tones with their effects, no leak to public
labels, no rumour, therapy unchanged, a judging listener costs the teller standing, decreasing rivalry self-feed,
private lines only for those involved, save/load, performance. `tests/test_clinic_secret.tscn` was updated for the
3-day same-rival gap (now 137 checks).

### Clinic secret (14 Dec 2026, morning)

`tests/test_clinic_secret.tscn` (120 checks at the time): block order (self, minor listener or victim, content, no rival, not
met, already knows, cooldown), listener reaction probabilities (monotonic, bounded, sum ≤ 1 over a grid, rare
victim judgement), a 2,000-roll distribution, reporting to the victim, a listener owned by another player only
"hears" (no AI decision, identical RNG advance), revenge and the mutual hostage, `forget`, AI probability and the
daily gate, generic public lines, private HUD lines (the victim sees only who told them), strict snapshot with 13
corruptions and an exact fuzz, and a real world: server-chosen victim (minors skipped), a player command through
`NetSession` with a neutral public label, no gossip-network rumour, therapy and crisis state unchanged, victim
effects, mental-health topics off, PvP tier, AI, save/load (corrupt and older saves), performance.

### Career comeback (15 Dec 2026)

`tests/test_career_comeback.tscn` (145 checks): gap-in-CV and reputation maths, search adjustments (honest / lie /
reference), Career `bonus`/`ignore_fresh`/`dismiss`/`reinstate`, trial period (counting, warnings, lie check window,
statistical catch rate over 2000 runs), voucher choice and AI decision, requests to another player's character
(MP ownership), expiry and long gap on day change, private HUD lines without digits, strict snapshot (17 hostile
variants) + 300-mutation fuzz + tolerant load, life-chronicle classification of all new memory templates, a real
household scene (server rejections, ask → reference → hire → trial period → comeback with level restored, lie caught
with voucher consequences, MP mitigation, save/load, `GameSave` rejects a forged section), tick cost.

- `tests/test_pub.tscn` – pub "U Viaduktu" (16 Dec 2026): hours, blocks, beer plan distribution, tab and bans, regulars, table arguments only from beers already drunk, AI relapse vs. player choice (never overridden), round never on the tab, content settings, server validation, privacy, save/load, snapshot fuzz (147 checks).

- `tests/test_clinic_text.tscn` – ClinicSecret v1.2: telling the victim by text (away / asleep inbox, delivery on wake,
  contact and pending caps, content off drops messages), snapshot v2 + v1 migration, cross-listener damping,
  bounded out ↔ retaliation loop, save/load after "cold" with privacy checks (106 checks, 16 Dec 2026).
- `tests/test_pub_determinism.tscn` – pub seed determinism across two worlds, different seed differs (8 checks).


- `tests/test_pub_v11.tscn` (17 Dec 2026): pub v1.1 – snapshot v2 migration, soft-drink streak, drinking-gossip cap, forced leave at closing time (no scene, drunk share paid), short visits paid, leaving early, public ban line without amount, cash vs tab effects. 64 checks.

- `tests/test_pub_regulars.tscn` (17 Dec 2026, 102 checks): pub regulars from other households – cast (all adults), deterministic presence and its distribution vs. schedule (±15 % over 700 days), after-midnight evenings, NPC bans, bonds/partner choice/personality fit, Mirek's loans (ask rules, rent-first refusal, repayment or 21-day write-off through the lot budget, ~3 of 4 repaid), Vlasta's district talk (TTL, cap, dedupe, silence about friends, owner never sees it, topics off), Tonda (argument with bans, never with topics off, round goodwill), Jarka at the table (no mocking, support), Radek's choice and story, AI pull, privacy of HUD lines, strict snapshot with 300-mutation fuzz, GameSave round trip and rejection, two-world determinism, timing. `tests/test_pub_v11.tscn` disables the regulars (`active = false`) to isolate v1.1 mechanics.
- `tests/test_light_fixture_assets.tscn` (18 Dec 2026, 116 checks): Blender light fixtures – GLB files and manifest
  (MD5, size, source), catalog references, import through `AssetLibrary` (`<model>`, `<model>_glow`, `LightSocket`),
  height = catalog, floor contact, whole model inside the footprint, triangle budget 3,000, Godot winding, PBR
  prefixes, the right glowing part per lamp kind; `LotFurnisher` with the model (no primitives, light in the socket,
  colour/range/energy/shadows/`lamp_on` identical to the procedural lamp, per-instance emissive copies, glow without
  shadow), fallback (library disabled, failed load, model without conventions), `DayNight` dimming of bulb and shade,
  cache and build time for 40 lamps.
- `tests/test_venue_props.tscn` (18 Dec 2026, 68 checks): clinic and pub props from `venue_props.py` – files =
  manifest, sizes in metres, floor contact, centred origin, budgets, winding, material prefixes, transparent mug
  glass, orientation (customer side +Z, taps / monitor / backrests at −Z) and that the catalog does not use them yet.

## test_body_drift (18 Dec 2026)
`res://tests/test_body_drift.tscn` – 62 checks: training vs. sedentary life, age, saturation, detraining, a year of
sedentary life without runaway, comfort eating/alcohol/sleep/stress, starving gives the same body as normal eating,
eating-distress guard, private line without numbers or body judgements, snapshot round trip + 400× fuzz, public offset
quantisation and clamping, offset → body blend shape weights, a real 14-day world (treadmill vs. none), save/load
including a corrupted body state, instant switch-off, multiplayer puppet clamping.
