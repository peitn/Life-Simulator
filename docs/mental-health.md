# Mental health

Mental health is a core system, not a label or a debuff. Conditions are modelled as realistic states.
They have triggers, good and bad days, episodes and relapses, healthy and unhealthy coping, support from
others and stigma. **The path to recovery is never closed.** Inspiration: *Hellblade*, *Celeste*,
*Disco Elysium*.

## Ground rules

- **A diagnosis is a predisposition** with a severity (`conditions`). It is never a script and never a
  personality template.
- **Symptoms can be involuntary, but the player is never locked out.** During a panic attack the player
  can still breathe, confide in someone or ask for help, even with a full command queue.
- **No dominant choice.** Every coping strategy has trade-offs, and repeating one in a short window loses
  effect (anti-farming). This is verified by a non-dominance test across contexts.
- **No numbers in the HUD.** The mental state is described in words.
- **Content rules** are in [vision.md](vision.md#content-rules-non-negotiable). Self-harm and eating
  disorders appear only through emotions, relationships and consequences, and are hidden by default.
  Suicide is not a playable action. Intrusive and depressive thoughts never contain suicidal content.

## Stress

Stress accumulates from unmet needs, arguments, insults, stigma, jealousy and crowding. Sleep, calm,
support and coping discharge it. High stress raises the risk of arguments.

## Anxiety: three components

Anxiety is the interplay of three components:

| Component | Meaning | Dynamics |
|---|---|---|
| `threat` | Perceived threat or uncertainty in the situation, distorted by personality | rises and falls quickly |
| `arousal` | Bodily activation (heart, breath, tension) | rises quickly, falls slowly |
| `sensitivity` | Sensitivity to triggers | slow (weeks): rises with avoidance and chronic stress, falls with mastery experiences and support |

Two kinds of resources work against it:
- `regulation`: the current capacity to regulate, reduced by tiredness, hunger and alcohol;
- `support` and `mastery`: recent support from close people, and the long-term sense that situations are
  manageable.

**Panic attacks** are involuntary symptoms. Witnesses can help, which shortens the attack and strengthens
the relationship, or stigmatise, which hurts and lowers the relationship. Exposure is an experience, not
a guaranteed reward. **Intrusive thoughts** are private, always framed as "a thought, not a fact". They
also bias the interpretation of conversations.

## Depression: four separate components

| Component | Meaning |
|---|---|
| `burden` | Depressive load over days to weeks. Raised by chronic stress, isolation, losses, conflicts, rumination and sleeplessness. Lowered by activity, contact, support and sleep. |
| `wanting` | The *learned* expectation of reward per action, distorted by pessimism. Decisions are made on this. |
| `liking` | Hedonic capacity: how much joy an action actually brings when performed. |
| `vigour` | Energy to *start*. The initiation barrier is `(1 − vigour) × effort` of the action. |

The model learns from **prediction error**. A positive surprise ("it was better than I expected") eases
things a little, but no action is a guaranteed cure.

Behavioural activation is subject to:
- habituation with no ceiling (100 repetitions really do almost nothing);
- a shared "relief budget" across all activities, `1 / (1 + (R / R0)³)`, so that cycling through many
  activities helps no more than a varied, normal day.

Episodes start only after the burden stays above a threshold. As a deliberate game compression, two game
days stand for the clinical two weeks. An episode leaves a fading scar that makes relapse faster.
Predisposition allows endogenous dips. Morning worsening exists only as an individual pattern.

A player command is never refused. The character may only "not be able to get going", and that can be
cancelled. Visual feedback is a grey PsycheFX filter.

## Coping

There are seven coping strategies with trade-offs and habituation:
- breathing;
- going for a walk;
- journaling;
- confiding in someone;
- doomscrolling;
- hiding away;
- a "beer for the nerves", with tolerance and a morning rebound.

Some of them also work as ordinary leisure.

## Content settings

| Setting | Values |
|---|---|
| Mental-health themes | full / muted / off. Muted caps depressive burden below episodes. Off leaves only ordinary situational low mood. |
| Intrusive thoughts | off / gentle / normal / strong |
| Perceptual distortion | on/off plus strength (PsycheFX, PsycheCinema, low-pass music, heartbeat) |
| Film look | on/off: subtle grain, edge aberration and vignette over the 3D view (never over text) |
| Reduce camera motion | accessibility: no shake, no sway, no FOV change, no double vision, view lag capped at 0.2 s |
| Addiction, profanity | on/off (profanity can be censored) |
| Self-harm / eating-disorder topics | off by default |

The server applies its own content settings: it rejects predispositions and traumas when themes are off,
and refuses content forbidden by server settings.

## Psyche model (axis 1, run 20)

`scripts/psyche/psyche_model.gd` is the shared framework the later axes build on. Full design:
[design/psyche-model.md](design/psyche-model.md).

- **P, personality:** six HEXACO-like axes (−1..1). They are stored optionally in
  `CharacterData.personality.hexaco`. A missing axis is derived from the traits through an offset table,
  so traits stay as presets and descriptions on top of the vector.
- **D, dispositions:** nine named dimensions (0..1, 0.5 = population average), computed from P, direct
  trait effects and condition profiles, never typed in. `PsycheModel.explain()` lists every contribution
  with its size and reason.
- **Condition profiles are data:** `res://data/conditions/anxiety.json` and `depression.json`. Each
  modulation (`add`, `mul`, `threshold`, `couple`) has a limit and a mandatory `why`. Couplings must form
  an acyclic graph and run once per game hour in a fixed topological order. Several profiles together
  are clamped to the limit of one, so comorbidity cannot create a death spiral. A profile that fails
  validation is not loaded.
- **No double counting:** the existing mechanics (MentalState, Depression, traits) still carry the effect
  of traits and of profiles with a `legacy` block (the old numbers, identical to before). Only the
  **residual** `D − D_legacy` drives four hooks in MentalState: regulation capacity (how fast arousal
  decays), threat sensitivity (threat from stressors), social threat (cost of social actions, crowds) and
  impulsivity (appeal of unhealthy versus healthy coping). The residual comes from per-character
  individuality (`personality.psyche_seed`: ±20 % on every contribution plus a small own offset per
  dimension), from an explicit personality that differs from the traits, and from future profiles without
  a legacy block. Every hook is a multiplier clamped to 0.7–1.3, so it changes costs and rates and never
  removes an option.
- **Content settings:** off removes all profile effects, muted caps severity at 0.5. MentalState keeps
  hooks for all three modes and picks one from the current settings, so switching at runtime works.
- **Privacy:** P, D, the seed and profiles are owner/server only and never appear in spawn data.
- Values and worldview (layer V of the design) are **deferred** until something in the game consumes them.

## Plan: one axis per run

The expansion agreed with the reviewers adds one axis per development run. Each step must include agency
tests, a full/muted/off switch and a **diversity test**: two characters with the same label must behave
measurably differently.

1. **Shared framework of 9 interpretable dimensions** (done in run 20, see above):
   - threat sensitivity;
   - social threat / expected rejection;
   - impulsivity;
   - regulation capacity;
   - need for predictability;
   - sensory sensitivity;
   - energy with a personal baseline;
   - reward from activities;
   - cognitive flexibility.

   Modulations come in four kinds, each with limits and an auditable "what / how much / why":
   - additive shift of up to ±0.3;
   - multiplicative ×0.5–×2;
   - threshold shift of up to ±0.2;
   - coupling with |w| ≤ 0.5 and no cycles.
2. Social anxiety and fear of rejection or abandonment, linked to relationships, grudges and apologies.
3. Burnout and anxious depression: chronic anxiety leading into depression.
4. OCD: obsession → compulsion → short relief → reinforcement.
5. ADHD/ADD: working memory, task initiation, impulsivity, hyperfocus.
6. Bipolar disorder: episodic dynamics. Hypomania is distinguished from ADHD hyperactivity by its time
   course, reduced need for sleep and change against the person's own baseline.
7. Autistic traits as optional profile axes (sensory sensitivity, need for predictability, communication
   style, monotropic interests). They are never a single stereotype.

Later steps:
- therapy and a clinic;
- medication with side effects;
- traumas and long-term memory (PTSD);
- personality disorders, never as villain templates;
- dialogue with narrowed choices, where choices stay visible but feel "heavy";
- the **EmotionPresenter** layer (posture, face, breath, micro-actions, adaptive music).

## Tuning after the crowded-household stress test (23 October 2026)

- **Soft stress ceiling:** above 70, new stress counts only partly (down to 15 %); sleep calms more (0.05 → 0.07).
- **Unmet needs** weigh by type in stress: hunger and energy fully, social 0.5, hygiene, fun and comfort 0.4.
- **Depression:** recovery in sleep ×2.0 (was ×1.6) and under stress ×0.6 (was ×0.4); growth slows near the cap, so a long
  episode no longer freezes at 1.0. Strong predispositions keep a mild floor of low mood (0.35 × (vulnerability − 0.3)) and
  have more frequent endogenous dips (rate 0.1 × (vulnerability − 0.2) per day).
- **Anxiety:** occasional waves “out of the blue” for an anxiety predisposition (0.18 × severity² per day, lower with
  mastery); a wave can turn into a panic attack depending on severity, mastery and sensitivity. The refractory time after an
  attack grows with repeated attacks in the last 3 days (6 h → at most 24 h), followed by exhaustion with lower arousal.
  Content settings off → no waves and no attacks.
- **Alcohol:** each further drink within ~16 hours gives less relief (1 / (1 + 0.5 n)) and appeals much less
  (1 / (1 + 1.2 n²)), on top of tolerance and the next-day rebound.

## Stress sources and sleep (run 23)

`MentalState.stress_sources` records where stress came from (`needs`, `crowd`, `argue`, `friction`, `witness_conflict`,
`stigma`, `life` …) as the amount actually added. `take_stress_sources()` returns and clears it. It is not saved or sent
over the network; it serves diagnostics now and a future "what is stressing me" explanation in the UI.

The household matrix (`test_household_matrix`) found a character with a strong anxiety and a moderate depression
predisposition stuck above stress 85 for 20 game days in an 8-person household. The sources showed why:
- crowd stress was applied while asleep (with 3 beds for 8 people, characters slept on the floor next to each other);
- from about day 10, unmet needs added about 40 points a day, and loneliness (social need at 0) kept adding stress during
  sleep (about 17 points a night), so the night never brought relief.

Now crowding counts only while awake, and during sleep only bodily needs add stress (hunger at half weight; loneliness,
boredom, hygiene and comfort do not). Disturbance in sleep is handled by noise (`HouseholdDynamics`). On the same seed the
character now has a hard week (stress around 70–77, burden up to 0.47) and then recovers. Discomfort of sleeping on the
floor should reduce sleep quality rather than add stress; that belongs to the furniture and housing work.

## Severity range of depressive episodes (23 October 2026)

A depressive episode is no longer a single state. It has three severities, shown only in words, never as numbers:

| Severity | HUD label | When |
|---|---|---|
| Mild | Mírná depresivní epizoda (mild depressive episode) | Every episode starts here (burden above 0.6 for 2 game days) |
| Moderate | Středně těžká depresivní epizoda (moderate depressive episode) | Burden above 0.70; drops back below 0.64 |
| Severe | Těžká depresivní epizoda (severe depressive episode) | Burden above 0.82 for at least half a game day (depth reached during onset counts); drops back below 0.76 |

The bands use hysteresis, so the label does not flip back and forth near a boundary.

**Vulnerability decides how deep an episode can go.** Burden growth slows near a soft ceiling of
`0.72 + 0.28 × vulnerability`:
- a character with no predisposition reaches at most a mild episode, even under long stress and isolation;
- moderate predisposition leads to moderate episodes;
- strong predisposition (or the scar left by earlier episodes) can lead to severe ones.

Large life events (`on_event`) can still push anyone past the ceiling.

**Effects scale with severity:**
- Burden already drives anhedonia, pessimism, low vigour, fatigue and poor sleep.
- A moderate episode adds the mood entry "Všechno je těžké" ("Everything is hard").
- A severe episode adds "Sotva zvládám den" ("I can barely get through the day"), plus extra fatigue, worse sleep and a stronger pull to bed and sofa.

**Recovery:**
- Recovery is faster from a mild episode (×1.15) and slower from a severe one (×0.75), but always possible.
- The scar after an episode is `0.03 + 0.02 × peak severity` and fades over time.
- Episodes are counted by peak severity (`severity_counts`), which is saved and validated on load.

With the mental-health topics turned off there are still no episodes and no diagnostic names, only "Skleslost" or "Sklíčenost" (low mood / dejection).

Tests: `test_depression` section "Rozpětí deprese" (depression range; 14 checks) covers:
- the three predisposition levels and the label;
- the mood entry and the stronger effects;
- the delayed onset of severe episodes and the hysteresis;
- recovery and scar by severity, and save/load including garbage input.

## Slider-driven psychological differences (23 October 2026, schema v8)

The character-creation back-end now allows an independent slider for each of the nine dispositions in `PsycheModel.DIMS` (`mind.dispositions`, 0..1) and a slider for each supported condition's susceptibility (`mind.predispositions`, 0..1). A discrete diagnosis or a stereotyped disorder template is not required to define a character's behaviour. The original derived disposition model remains the default for axes the user has not overridden, while overrides feed the bounded residual hooks. Traits have separate continuous strengths, and an optional six-axis HEXACO-like personality description remains editable. `personality_slider_editor.gd` exposes these controls, currently as a reusable panel for the upcoming character editor.

**Distinction:** Traits and dispositions describe enduring tendencies, conditions describe optional susceptibility, while stress, arousal, reward anticipation, hedonic capacity, and episode state are dynamic simulation variables. The editor should never turn a high slider into a fixed scripted fate or mistake it for a clinical diagnosis. Private slider maps are not included in the public multiplayer snapshot; the content-off validation path clears psychological dispositions together with mental-health predispositions.


## Rejection sensitivity / hypersensitivity integration (24 October 2026)

New `rejection_reactivity` slider is separate from `social_threat` (expectations),
`threat_sensitivity` (meaning assigned to ambiguous signals) and
`hypervigilance` (attentional scanning). Transient rejection distress responds
differently to actual versus *perceived* rejection, relational significance,
regulation and support, and can fade without a new event. Perceived rejection
after a good conversation does **not** prove objective rejection.

Sensory `sensory_sensitivity` is now labelled broad "Hypersenzitivita":
audio/noise and nearby crowding are the current live consumers, touch and bright
light have separately addressable gains for later world interactions. Original
noise-specific variability and habituation are preserved.

High cumulative rejection distress plus strain can optionally create a **private,
non-graphic concern** that motivates support-aware future presentation; neither
self-harm nor suicide is a player or AI action, and no method is represented.
Concern is OFF by default under `sh_ed_topics=false`, suppressed when mental
health content is muted/off, and never replicated to other peers or assigned a
reward/score. It is a gameplay safety signal, not a predictor or diagnosis.
Tests: `test_rejection_hypersensitivity` plus original mental-health and
character-editor regression. Recovery remains possible.


## Fully obscured optional implied incident presentation (24 October 2026)

A **presentation-only prototype** now exists for an optional *completed*
self-harm-related narrative incident. It is neither an ActionLibrary action
nor generated from the rejection distress threshold. The independent
`scripts/sim/sensitive_privacy_mask.gd` completely hides the character
visual, replacing it with a neutral **opaque tiled mosaic box**; after the
short transition, the visual is restored and a **local private HUD notice**
says a self-harm episode occurred and support may be needed.
No body part, act, tool, method, animation, injury detail or score is shown.

The internal `SimAgent.present_implied_sensitive_incident()` hook is
**guarded** by adult-sensitive content opt-in (`sh_ed_topics=true`),
`mental_health=full`, offline local world with HUD and no active mask.
The default setting blocks it. It fails closed in networked worlds and
neither the hook nor the notice is added to player commands,
`net_detail`, shared snapshots or a reward system.

**Important limitations:** no autonomous self-harm incident is currently
simulated, no plot director calls the presentation hook in normal
gameplay, and there is no live-rendered visual screenshot audit yet.
Future integration requires independently reviewed non-graphic,
non-inevitable incident logic, positive support/recovery pathways,
full save/resume and dedicated privacy/accessibility controls. Relationship
dependency alone cannot force an incident, and there must never be a
playable harm action or reward. The system models adult character
experiences; it is not a psychiatric prediction.

## Withdrawal and conflict avoidance (27 October 2026)

Two follow-ups to Grok's review (#169) of the severity range: severe depression now visibly changes behaviour, not just
the HUD label, and a stressed household gets a way out of escalating frictions.

**Withdrawal (`Depression.withdrawal()`, 0..0.35).** The value is 0 / 0.06 / 0.16 / 0.30 for no / mild / moderate /
severe episode, plus a small part from the burden itself. It shifts preferences only; nothing is ever forbidden:
- ordinary social actions are less appealing (× (1 − w));
- confiding is affected less (× (1 − 0.4 w)), so the path to support stays open;
- demanding chores (exercise, repairs, cooking) × (1 − 0.5 w);
- quiet activities and hiding under the duvet become more appealing (× (1 + w)).

A severe episode also dampens joy from favourite things beyond what the burden alone does
(`joy_severity_mult()`: 1 / 1 / 0.9 / 0.75 applied to `SimAgent.joy_capacity()`).

**Conflict avoidance (`MentalState.avoidance()`, 0..0.7).** It is high stress (above 55) plus withdrawal. With the
mental-health topics turned off only the stress part remains. Two effects:
- *Avoiding the person.* When choosing a social target, a character avoids the person they are sore at (a grudge or a
  fresh complaint): `UtilityPlanner.avoidance_weight()` lowers the score by up to the avoidance value. Apologies and the
  pressure actions keep their own rules.
- *Swallowing a complaint.* When a conversation would start with a complaint, the character sometimes keeps it to
  themselves (probability 0.6 × avoidance), so the talk does not turn into an argument. This is not free: rumination
  rises and the mood entry "Radši jsem mlčel(a)" ("I'd rather have kept quiet") appears.

The default healthy 3-person household is unaffected (identical argument rates in all 16 seeds of
`test_household_dynamics`); the effects show only under stress or depression.

Tests: `tests/test_withdrawal_avoidance.gd` (22 checks).

## Psyche expansion (27 October 2026 onwards)

The owner asked to finish the psyche system with sliders for neurodivergent profiles, a better social
memory, mood disorders, personality difficulties, OCD, substances and addiction, eating difficulties
and psychotic states. The work is split into vertical slices A–H, each finished (code, UI, tests,
documentation) before the next one starts. All slices share one coordinator,
`scripts/sim/psyche_ext.gd` (`SimAgent.psy`), and the same rules:

- a diagnosis is a predisposition over dimensions, never a switch or a template; two characters with the
  same label must behave measurably differently (diversity test);
- symptoms may be involuntary, but a player command is never refused (agency test);
- content modes: full = 1, muted = 0.5, off = 0 (every multiplier is exactly 1.0, no state change);
  with mental-health topics off the validator does not accept any `mind` field (each falls back to its
  default, including `self_defectiveness`);
- the extension has its **own RNG** seeded from the character, so a character without sliders consumes
  no random numbers from the main stream: the default household is bit-identical to before
  (`test_household_dynamics` output identical in all 16 seeds);
- private: nothing goes into the public snapshot, spawn data or `net_detail`; the owner sees short
  word descriptions only in the offline HUD (`hud_info().psyche_lines`), never numbers;
- the state is saved in the household save (`state.psyche_ext`, strictly validated; older saves load with
  a clean state) and old characters are migrated (`CharacterCodec`).

### A. Neurodivergent profile (schema v9)

`CharacterData.mind.neuro` holds 15 independent 0..1 sliders (0 = no notable difference) plus
`mind.interest_focus` (where a deep interest points: books, cooking, exercise, screens, nature). They are
edited in the creator and the editor in the section "Neurodivergentní profil". Strengths are axes just
like difficulties. The need for routine is the existing `dispositions.predictability_need` slider; it
now has a live consumer, but only when set explicitly (the derived value had no consumer before and
default characters must not change).

| Axis | Effect (continuous, bounded) |
|---|---|
| `attention_drift` | Long quiet/focus tasks are a little less appealing; an autonomous one may "fizzle out" early (hazard per minute, never a player command, never the interest activity). Fun gets a small pull. |
| `working_memory` | Cooking takes longer, an occasional "I forgot something again" moodlet; journaling relieves more stress (external memory aid as a strength). |
| `task_initiation` | Effortful chores (cooking, hygiene, exercise, repairs) are less appealing in proportion to effort; a player command may start with the existing cancellable hesitation, then runs. Fun and the interest are exempt. |
| `action_impulsivity` | More pull to fun and quick-relief coping. Separate from the emotional `impulsivity` disposition. |
| `hyperfocus` | The interest activity (and, less, other fun) lasts longer when chosen autonomously; protects against attention drift. |
| `time_blindness` | A weaker evening pull to bed and fun running over time; "I lost track of time again" when a need got low meanwhile. |
| `sens_sound`, `sens_light`, `sens_touch` | Per-channel gains on top of the broad hypersensitivity (`SensoryProfile.channel_gain`): noise, bright/morning light, crowding and touch. Exposure accumulates **sensory overload**, which adds stress, pulls to quiet/rest/hiding, lowers the appeal of socialising and TV, and fades in quiet and sleep. |
| `social_energy` | Each conversation drains a "social battery" and some energy; solitude and quiet recharge it. A flat battery lowers social appeal and raises the pull to quiet. |
| `interest_depth` | The interest activity is much more appealing and, when finished, regulates: less stress and overload, some battery. A long absence of it shows as "I miss my interest". |
| `direct_communication` | With close people a small bonus to a good conversation (valued honesty), with strangers a small extra risk of misunderstanding; complaints are swallowed less often (they get said and can be resolved). |
| `masking_cost` | Conversations with people who are not close cost stress and build "tiredness from adapting"; with close people no cost; the planner slightly prefers close people. |
| `tic_tendency` | Harmless involuntary tics, more frequent under stress and overload; near others a brief self-conscious moodlet. Nothing public. |
| `reading_effort` | Reading and journaling are less appealing (more effort). |

Interrupted plans (an occupied object, being pulled into a conversation) add a little stress to a
character with a high explicit `predictability_need`.

Tests: `tests/test_neuro_profile.gd` (57 checks: schema/migration/validation, neutral = exactly 1.0,
monotonic continuous effects, full > muted > off, channels and overload, social battery and masking,
direct communication, tics, agency with a real `cook` command, diversity of two "ADHD-like" profiles over
three game days, determinism, save/load round trip, network privacy, editor sliders).

### B. Social and affective memory (schema v10)

`scripts/sim/social_memory.gd` (`SimAgent.psy.memory`) keeps structured traces of what happened between
people. It is not free text and not an autobiography: every trace comes from a fixed catalogue
(grievance, insult, complaint, misunderstanding, breach of trust, rejection, humiliation, pressure,
apology, support, shared moment, pleasant talk, conflict seen) and stores:

- `who` (the stable uid of the person who acted, never the name) and `whom` (empty = me; for something
  seen or heard, the uid of the person it happened to);
- game time, emotional charge, severity, **certainty** and the source: experienced (`self`), seen
  (`witnessed`, lower certainty) or told by someone (`told`, lowest);
- the **interpretation** separately from the fact: "on purpose", "unclear", "by accident" (derived from
  the existing vigilance appraisal); "on purpose" weighs more, "by accident" less;
- the current strength and an optional place (the object the event is tied to).

Dynamics:
- traces fade with a time constant by kind × severity × the memory slider, so strong traces fade more
  slowly; after a long time without new events everything is forgotten (no permanent labels);
- the same kind from the same person reinforces one trace instead of adding duplicates, capped by
  severity (a hundred small things never become one big one);
- an opposite event overwrites: an apology weakens insults and grievances, support weakens a breach of
  trust, an insult weakens pleasant memories;
- cue reactivation: meeting the person or using the same object revives traces a little, at most once
  per six hours and more only when the trace has not been recalled for days, so everyday living together
  without new harm lets things heal (tested: grievance + apology + time moves monotonically back towards
  zero, without oscillation, even with regular meetings);
- relationship labels with hysteresis for the private HUD ("blízký / přátelský / neutrální / napjatý /
  nepřátelský vztah"): a label changes only after crossing a boundary by four points; updated once per
  game hour, independent of the HUD.

Influence is bounded and probabilistic only: choosing a partner for a chat or confiding ×0.85–1.15,
the chance of a good conversation ±0.04 per side, forgiveness when evaluating an apology ±0.08. Memory
never selects or blocks an action.

Private versus shared: a witness of an argument or insult gets a `witnessed` trace about what they saw;
someone who is confided in gets a `told` version of the confider's strongest grievance about a third
person; nobody else knows. Traces never leave the authority (no `net_detail`, no snapshot); the owner sees
a short word summary in the offline relationship list ("pamatuje si: urazil mě jistě, živě, myslím, že
schválně"). The aggressor does not record the victim as a grievance.

Memory abilities (`mind.memory`, 0..1, 0.5 = average, section "Paměť na lidi a události" in the creator
and editor): `retention` (how long; time constant ×0.45–×1.8), `precision` (certainty of recall) and
`emotional_weight` (how strongly the emotional charge is encoded). Muted halves the deviation from
average, off uses average abilities; the memory itself always runs because it is ordinary cognition,
not a mental-health topic.

Because memory runs for every character, the default household is no longer bit-identical after slice B;
the household suites stay within their unchanged bounds (see testing.md).

Tests: `tests/test_social_memory.gd` (41 checks).

### C. Mood course over time: bipolar spectrum and persistent low mood (schema v11)

`scripts/sim/mood_cycle.gd` (`SimAgent.psy.mood`) models the course of mood. There is no "bipolar I/II"
switch: `mind.mood` has five 0..1 sliders and the familiar patterns emerge from their combination.

| Slider | Meaning |
|---|---|
| `bipolar_tendency` | Susceptibility to episodes up and down (episode hazard `1 − e^(−λ·dm)`). |
| `elevation_ceiling` | How high an elevated phase can go: low = hypomania only (type-II-like), high = mania possible (type-I-like). |
| `cycling` | Faster, shallower and more frequent swings (cyclothymia-like): shorter episodes, lower ceiling. |
| `chronic_low` | Persistent low mood without episodes (dysthymia-like): a floor of depressive burden below the episode threshold. |
| `sleep_sensitivity` | How strongly sleep loss shakes the mood. |

The state `pole` (−1..1) is measured against the character's **own normal**, not a population average.
Phases with hysteresis and confirmation time (half a game day above the boundary; mania one more day):
depressive ↔ euthymic ↔ hypomanic ↔ manic. Triggers: sleep debt (awake at night) raises the hazard and
pushes towards elevation, high stress raises the hazard and pushes down. An episode has a duration of a
few game days (the same compression as depression), shortened by support and sleep, lengthened by sleep
debt; then the mood returns to the character's normal.

Effects of an elevated phase (bounded multipliers): less tiredness and a reduced need for sleep (sleep
refreshes faster, weaker pull to bed at night), more appetite for people, fun and exercise, more pull to
risky quick relief (drinking, doomscrolling), faster, overflowing speech lines, and irritability that grows
with stress and lowers the chance of a good conversation. A depressive phase pushes the existing
depressive burden towards and past the episode threshold, so withdrawal, anhedonia, the HUD wording and
recovery of the existing depression model apply. `chronic_low` sets `Depression.chronic_floor`: the burden
stays near a floor below the episode threshold ("Skleslost / Sklíčenost"), never an episode by itself.

Distinction from ADHD-like hyperactivity and from a naturally energetic person: without mood sliders
there is no episode at all, and a character with strong ADHD-like axes and a very high energy baseline
stays euthymic (tested). Modes: muted caps elevation at mild hypomania (no mania) and weakens depth and
the chronic floor; off removes everything. The player is never locked out (sending an elevated character
to sleep works). Private word lines only ("Nálada a energie jsou výš než moje obvyklé já…").

Tests: `tests/test_mood_cycle.gd` (38 checks).

### I. Inner voice: rumination, worry, self-criticism, hope (schema v12)

`scripts/sim/inner_voice.gd` (`SimAgent.psy.voice`) builds a private thought stream on top of the
existing intrusive thoughts (`MentalState.thoughts`) and rumination (`Depression.rumination`). A thought
is never random filler: it comes from an appraised event (insult, argument, breach of trust, rejected
apology, humiliation, a better-than-expected experience, support, reconciliation, a shared moment), from
the state (worry appears from high stress or perceived threat, once per game hour) or from traits (the
stable `self_defectiveness` belief turns failure and rejection into self-critical thoughts). Templates
are chosen by topic; the name is only the label of the person the thought is about.

Rumination loops (at most four: grievance about a person, failure, worry, self-criticism) have a
strength that grows while idle, in quiet activities and especially awake at night, and fades with
distraction (fun, exercise, people, reading, cooking), support, sleep and problem-solving (an accepted
apology releases the loop about that person for both sides, journaling and seeking help release all a
little). Costs: worse sleep quality, faster energy drain, feeding the existing depressive rumination, a
mood entry ("Pořád na to myslím", "Starosti se točí dokola", "Vnitřní kritik nedá pokoj"). Effects on
choice are bounded (×0.5–2.5): confiding, journaling, a walk and seeking help become more appealing.
Hopeful and warm thoughts come from data too (support, reconciliation, shared moments). The sliders in
`mind.thoughts` (rumination, worry, hope; 0.5 = average) only scale how strongly thoughts return.

New action `seek_help` ("Vyhledá odbornou pomoc", off-screen helpline/counselling, coping with support,
mastery and habituation): the player can always command it; the AI chooses it only with a reason
(`psyche_gate`: strong rumination or hopelessness; later also addiction and psychotic states).

**Passive hopelessness.** Represented ONLY as a private, non-graphic thought state, and only when the
existing opt-in sensitive-content setting (`sh_ed_topics`, default off) is on and mental-health topics are
full. Intensity comes from severe depressive burden, the self-defectiveness belief, rejection distress,
strong rumination and very high stress, reduced by support; it fades with support, sleep, lower stress and
recovery, and switching the setting off clears it immediately. It never produces an action or autonomous
behaviour (no such action exists), never enters `mental.thoughts`/`net_detail`, and is never visible to
other characters or players. It raises the utility of confiding and seeking help. When it appears the
owning player sees, in the offline HUD only, a notice and the crisis lines from `GameSettings.CRISIS_LINES`
(116 123, findahelpline.com). Texts contain no methods, plans or numbers.

Modes: full; muted = weaker loops and no hopelessness; off = nothing.

Tests: `tests/test_inner_voice.gd` (46 checks).

### D. Personality accents (schema v13)

Personality difficulties are a configurable personality with accentuated traits, not a "disorder
switch". `mind.accents` holds eight 0..1 sliders: sensitivity to abandonment and emotional swings,
suspiciousness, need for attention, perfectionism and rigidity, avoidance and inhibition (fear of
criticism), dependency, grandiosity and need for admiration, detachment and emotional coolness.

They act through the existing systems, so interpersonal patterns emerge instead of a script:
- each accent is an entry in `Traits.ACCENTS` with the same parameters as traits (chemistry, argument
  bias, grudge and guilt time, forgiveness, pride, stigma, jealousy, social need decay, appetite for
  social or solitary actions, irritability, novelty, mood bias, joy from social contact) and is added to
  the simulation trait profile as a weight `acc_<id>` (scaled by the content mode, rebuilt when the mode
  changes at runtime). Accents are not legacy traits: they cannot be chosen as presets, are not in the
  random generator, are never sent over the network and never appear in the public trait list;
- hooks (`scripts/sim/personality_accents.gd`): the strength of reactions to rejection (abandonment,
  attention, avoidance up; detachment down), appraisal of ambiguous intent (suspiciousness reads more
  "on purpose"), perceived rejection after a good chat, how fast trust grows (`RelLedger.trust_gain_mult`),
  the amplitude of emotional impulses (`EmotionalState.amplitude`: swings vs. blunting), learning of
  emotional dependency on a person, the cost of social actions (avoidance, `MentalState.accent_social_cost`),
  rumination loops (perfectionism ruminates failures, suspiciousness grievances), the pull to confide
  (dependency) or to apologise (grandiosity less), a rejection turning into anger (grandiosity), and mood
  entries when attention-seeking or dependent characters are alone.

An interpretive label ("rysy emoční nestability (hraniční styl)", "paranoidní rysy" …) is an optional,
private layer only: it appears in the owner's offline description only when `mind.accent_labels` is
switched on in the editor, and it never changes behaviour. Without accents the trait profile and all
hooks are exactly unchanged. Muted halves the accents, off removes them.

Tests: `tests/test_personality_accents.gd` (36 checks).

### E. OCD loop and social anxiety (schema v14)

Two new predispositions in `mind.predispositions`, both as condition profiles over the shared
dimensions (`data/conditions/ocd.json`, `social_anxiety.json`, no legacy block, so they act through the
residual hooks and the dispositions used by vigilance, rejection and emotions):
- `ocd`: more need for certainty (`predictability_need`), more threat reading, less cognitive flexibility;
- `social_anxiety`: higher expected rejection (`social_threat`), stronger reaction to real or perceived
  rejection and abandonment (`rejection_reactivity`), slightly more threat reading.

**OCD loop** (`scripts/sim/ocd_loop.gd`, theme `mind.ocd_theme`: checking, contamination, order — the
theme only says what the doubt is about). An obsession (0..1) is triggered by data: the stove after
cooking or the evening check (checking), eating and contact with people (contamination), cooking and
social disorder (order), plus stress and perceived threat; it returns by itself while idle, faster the
stronger the learned habit, and fades with distraction and sleep. Unresolved, it costs stress. The AI may
choose the compulsion (`compulsion`, labelled by theme, gated so that it is never chosen without an
obsession): short relief, but the habit grows (reinforcement). `resist_urge` (exposure and response
prevention, available to the player, chosen by the AI more often with mastery and support) costs brief
tension now and weakens the habit; it is acknowledged with "Odolal(a) jsem nutkání". Many rituals in a
day near others bring shame. Nothing is forced: the player can cancel a ritual or command resisting at
any time; no option dominates. Private thoughts follow the theme ("Vypnul jsem ten sporák?").

**Social anxiety**: before a conversation with a less close person arousal and perceived threat rise
(more for strangers, almost nothing with close people); a conversation that goes well then feeds the
existing exposure learning (mastery up, sensitivity down). After conversations the character briefly
replays them (a worry loop about that person). Less close partners are slightly less likely to be
chosen (×0.7–1.0); the player can always send the character to talk.

Modes: muted halves the loop, off removes everything (the validator also drops the predispositions).
`Grammar.form` now also replaces `{a}` (older thought templates displayed it literally).

Tests: `tests/test_ocd_social_anxiety.gd` (35 checks).

### F. Psychoactive substances and addiction (schema v15)

`scripts/sim/substances.gd` (`SimAgent.psy.subs`) models generic, game-abstract categories: coffee,
cigarettes, alcohol (the existing "beer for the nerves" drink, now also tracked for dependence),
three invented substances — **Mlha** (sedative, cannabis-like), **Jiskra** (stimulant), **Útlum**
(opioid-like painkiller) — and two behavioural ones, gaming and online betting. There is no real-world
dosing, preparation, administration route or combination advice: an action is only "has / uses X", and
the model works with states, not amounts. No glamorisation: the pleasure is modest and falls with
tolerance, while consequences are always modelled.

Per category: craving (wanting, rises with time since use in proportion to dependence and with cues —
stress, morning coffee time, people nearby using; support lowers it), liking (falls with tolerance),
tolerance, slow dependence (rate × susceptibility: the new predisposition `addiction` plus the habit),
withdrawal discomfort after a category-specific onset (mood entry with words such as "Všechno bolí a
nemůžu spát", stress, irritability that lowers the chance of a good conversation), and a recovery scar
that makes relapse faster. Occasional use without dependence creates no craving, so ordinary characters
who sometimes drink do not slide into a loop.

Consequences: worse sleep after coffee, Jiskra or late gaming; a crash after Jiskra/Útlum/betting
(tiredness, low mood); "money worries" (abstract, there is no budget in the game) from expensive
substances and betting, which add stress; close people who repeatedly see use feel worry ("Bojím se o …",
no judgement, no extra action); Jiskra pushes the mood course up during its effect (slice C) and some
substances raise a pressure on psychotic experiences used by slice H. The game has no separate health
statistic; energy and comfort carry the bodily effects.

Recovery: `cut_down` ("Rozhodne se to omezit", player always, AI with dependence) lowers the pull for
three game days while withdrawal is briefly more noticeable; confiding and support lower craving;
`seek_help` opens with strong dependence; dependence fades over weeks without use.

Habits (`mind.substances`, 0..1) say how much the character usually does something; 0 means the AI
never starts it. All actions carry `content: addiction` (the existing setting); off = no actions and no
dynamics; mental-health muted halves the dynamics. Substance actions appear in the command list only for
characters with a habit or craving.

Tests: `tests/test_substances.gd` (40 checks).

### G. Eating and body-image difficulties (opt-in only)

`scripts/sim/eating_distress.gd` (`SimAgent.psy.eating`) follows the established content rules strictly:
depicted only through emotions, thoughts and consequences; no numbers (no calories, weights, BMI or
durations), no methods, no instructions, no restricting action and no reward for one. It is **not
selectable at character creation** (no predisposition, no slider — the existing `test_character` rule is
kept) and exists only when the opt-in sensitive-content setting (`sh_ed_topics`, default off) is on and
mental-health topics are full; switching either off clears it immediately.

The state only emerges from data: body-image distress grows from the stable self-defectiveness belief,
the perfectionism accent, social comparison (envy) and rejection distress, scaled by stress and reduced
by support; food-related anxiety follows it. Consequences: eating in front of others is less appealing
(avoiding shared meals, ×0.6–1.0; hunger always wins, the effect vanishes when hungry), guilt after
eating (an emotion, not a number, at most every few hours), a little less energy, and close people who
eat together feel worry. Recovery: confiding (when heard) and seeking help relieve it, support speeds
recovery, and `seek_help` opens when it is strong. The owner sees only a gentle private sentence offline
(with the crisis lines when it is strong); nothing enters the thought stream, `net_detail` or snapshots.

Tests: `tests/test_eating_distress.gd` (21 checks).

### H. Psychotic states (schema v16)

`scripts/sim/psychosis_state.gd` (`SimAgent.psy.psychosis`), predisposition `psychosis` (profile
`data/conditions/psychosis.json`: more threat reading, hypervigilance and sensory intensity) and the
private sliders `mind.psychosis`: proneness to unusual perceptions, persecutory / grandiose / reference
beliefs, and baseline insight (0.5 = average). Respectful and non-stereotyped; never linked to violence.

- Triggers: sleep loss (awake at night), extreme stress (above 75) and the pressure of some substances
  from slice F (Jiskra, Mlha) raise the episode hazard `1 − e^(−λ·dm)` (own RNG). An episode starts
  gradually (prodrome: "Svět je nějak zvláštní"), lasts a few game days and fades; support, sleep, a
  recent `seek_help` and low stress shorten it, sleep debt lengthens it.
- Unusual perceptions are private events ("Slyší hlas, který komentuje, co dělá … (vjem, který ostatní
  nevnímají)"), shown only to the owner offline, never in the thought stream or network detail; the
  catalogue is fixed (no free text).
- A belief of the strongest kind has a conviction that grows with activity and falls with insight and
  support; insight falls with activity and returns with support, sleep and help.
- Effects are bounded multipliers: persecutory beliefs mean more withdrawal (social appeal down) and
  vigilance, reference beliefs make the TV unpleasant and raise perceived threat, grandiose beliefs a
  little more social and fun appeal and "Mám důležité poslání"; quiet and rest are more appealing; with
  insight, confiding and seeking help become more appealing. Insults, pressure tactics and argument
  appeal are **never** increased (tested over all actions). The player is never locked out.
- Modes: muted = only mild strange feelings (no perceptions, no beliefs), off = nothing.

Tests: `tests/test_psychosis.gd` (28 checks).

### J. Worldview, opinions and values (schema v17)

`scripts/sim/worldview.gd` (`SimAgent.psy.worldview`). Stances (−1..1) on nine generic in-game topics —
change ↔ tradition, distrust ↔ trust in institutions and rules, everyone for themselves ↔ community,
experiences ↔ material security, self-made meaning ↔ deeper spiritual meaning, the world is getting worse
↔ better, work is not everything ↔ work as duty, family need not be the basis ↔ family is the basis,
caution ↔ risk — and seven core values (0..1): honesty, loyalty, fairness, freedom, security,
achievement, care. No real parties, politicians or religions are named (tested). They live in the
private `personality` group (`worldview`, `values`, `opinion_certainty`, `voice_opinions`), not in
`mind`, so the mental-health setting does not remove them; they are edited in the section "Světonázor a
hodnoty".

- An opinion has strength (|stance|) and certainty (per topic, starting from `opinion_certainty`).
- Slow drift: after a good conversation the listener moves a small step towards the speaker's most
  salient topic, more with trust, less with certainty; very distant views move much less (confirmation
  bias, no backfire); agreement with a trusted person raises certainty, strong disagreement lowers it a
  little. Experiences move stances too (being helped: community and optimism up; a breach of trust:
  optimism down). Bounds: at most ±0.4 from the character's own stance, with a slow return towards it
  (about 20 game days), so a household does not polarise (tested: average extremity does not grow).
- Relationships: agreement on the most salient topic, weighted by the related value, shifts the chance of
  a good conversation by at most ±0.03 and the warmth gained from it ×0.93–1.07, plus a little for shared
  values — one factor among many; opposite views coexist with a close relationship (tested).
- Private by default: nothing in snapshots or `net_detail`; the owner sees a short private line. With
  `voice_opinions` the character sometimes says its opinion aloud during a good conversation (a public
  speech line), which is the only way others learn it.

Tests: `tests/test_worldview.gd` (27 checks).

## Crying and compounded distress (28 October 2026)

Crying is an expression of the 19-axis emotional model (hysteresis on sadness), not a 20th emotion and not the
private, stable `mind.self_defectiveness` belief. Its onset raises a local `crying_changed` signal that the audio layer
may voice offline (see [audio.md](audio.md)); it is never serialised or replicated. A regression in
`test_withdrawal_avoidance` combines maximal inner defectiveness, a severe depressive episode, stress 95, high threat
and a recent hurt: social initiative drops (chat score 32.7 → 17.0) but never to zero, confiding remains possible, and
rumination opens a voluntary professional-help option. High distress never creates an automatic dangerous action;
self-harm and suicide remain non-playable.

## Betrayal aftermath (21 November 2026)

`scripts/sim/betrayal_wound.gd` is a psyche axis (`PsycheExt.betrayal`) for the character who was cheated on. `Infidelity` decides what happened and `SimAgent.on_betrayal` applies the immediate relationship damage; this axis carries the long tail.

- **One wound per person who betrayed** (keyed by the private character uid, at most four). `acute` pain fades over about two weeks, faster once it is processed; the `scar` (caution in trust) fades over months; `processed` is recovery progress. A repeat betrayal by the same person hurts more and halves earlier progress.
- **Rumination:** discovery opens a grievance loop in the inner voice. While the pain is strong, an intrusive question appears at most once per game hour, mostly when idle or awake at night.
- **Self-worth:** the pain can turn inward. Its strength scales with the private `self_defectiveness` belief, which is only read and never changed. Self-blame thoughts are worded as intrusive thoughts with distance, and the owner's text says plainly that feeling it does not make it true.
- **Withdrawal:** less appetite for ordinary socialising, flirting and dating; more appetite for confiding, journalling, walks and seeking help. The character avoids the person who cheated and the affair partner. Nothing is forced or forbidden (multipliers are bounded).
- **Unhealthy coping:** alcohol numbs the pain for three hours and then it comes back stronger. Drinking again while numb helps less each time and the rebound accumulates, so it cannot be drunk away.
- **Reminders:** seeing them together, meeting the affair partner, or hearing gossip about the affair reopens the wound (at most once per six hours per person).
- **Hypervigilance:** the scar makes suspicion grow faster in a later relationship.
- **Recovery is never closed:** confiding in someone else, journalling, therapy and an accepted (or partly accepted) apology all help. Forgiving does not erase the scar, but time eventually does.
- **Content settings:** with mental-health topics off, every multiplier is exactly 1 and there are no lines, moodlets or thoughts. Time still heals in the background.
- **Privacy and authority:** computed only on the server. The owner sees words (moodlet labels, private lines), never numbers or uids. Nothing is replicated publicly; a real ENet test confirms that another player receives nothing.

## Trauma and triggers (3 December 2026)

Until now the "difficult experiences" chosen in the character creator (`mind.traumas`) were story text only.
`scripts/sim/trauma_memory.gd` (`TraumaMemory`, owned by `PsycheExt` as `psy.trauma`, saved under the
`trauma` key) gives them a body in play. It is inspired by post-traumatic stress, but it is not a diagnosis and
the game never shows a label.

**Imprints.** Each experience is an imprint with a profile of cues. Imprints come from the character's story
(up to three, sensitivity `0.3 + 0.35 × vulnerability`, partly processed) or arise in play from repeated or
severe strain: a door forced open while the character is inside, being fired, an eviction notice. Strain
accumulates per kind (`pending`, decays over ~30 days); usually one event is not enough, but a severe event
under very high stress can leave an imprint in a vulnerable character. Vulnerability is
`0.2 + 0.5 × anxiety + 0.3 × depression` predisposition. Imprints from play can be tied to a person.

| Experience | Cues |
|---|---|
| loss of someone close | quiet nights alone, betrayal |
| painful break-up or betrayal | betrayal, sharp arguments, humiliation |
| bullying | insults, shouting |
| serious accident | loud bangs, a door forced open |
| sudden job loss | reprimands at work, money letters |
| long-term poverty or debt enforcement | reminders, debt letters, power cut-off |
| domestic violence in the family | shouting, a door forced open, bangs, insults |
| a door forced open (play only) | forced doors, bangs, shouting, the person who did it |

**Cues and reactions.** `SimAgent.trauma_cue(kind, intensity, who)` is called by the authority from existing
events: arguments (both sides, and witnesses), insults, betrayal, forced doors (people inside and witnesses),
bill events, reprimands and dismissal, the proximity of a linked person (hourly) and a quiet night alone. The
strength depends on intensity, sensitivity, processing and avoidance. A wave raises stress, fear and threat (the
existing panic system picks that up) and the shared arousal (decays over hours). A strong wave brings an
intrusive memory written as a feeling, never as a detail ("Křik za stěnou a najednou je to zase tehdy doma.");
very strong waves make the character ask for a moment. How often intrusive memories come follows the
existing "intrusive thoughts" setting. When strain turns into an imprint, the character's memory names what
caused it (for example a forced door). A full reaction of the same imprint happens at most every
90 minutes, an intrusive memory at most every two hours.

**Sleep and avoidance.** Bad dreams come at most once a night, decided by a hash of the day (deterministic);
they worsen sleep and leave a mood entry. Avoidance grows from lived arousal without processing (the integral
of arousal over time), makes reactions stronger and slows processing — short-term relief that keeps fear
alive. Behaviour changes only through bounded multipliers (0.4–2.5): arousal pulls towards breathing, confiding
and journaling but also towards numbing (drinking, scrolling, hiding); avoidance lowers outings after an
accident, flirting after a betrayal, ordinary social contact after loss or bullying, and contact with a linked
person (never below 0.1). A strong unprocessed imprint opens the autonomous "seek help" gate.

**Recovery is always open.** Sensitivity always decays (180-day time constant, up to 2.5× faster with
processing; long-term avoidance without processing slows the decay by at most 60 % but never stops it);
imprints from play dissolve completely. A test checks that two weeks of active coping (a few therapy sessions,
confiding, weak cues in safety) reduce a strong imprint by roughly three quarters, far more than time alone. Breathing exercise grounds a wave; confiding (not to the
linked person), journaling and professional help process it; a weak cue in a safe context (support ≥ 0.4,
stress < 50) habituates, while a strong cue without safety slightly sensitises.

**Content settings and privacy.** Full / muted / off scale everything by 1 / 0.5 / 0; off means exact neutral
multipliers, no reactions, no new imprints and no lines (time still heals). Nothing is replicated: the owner's
local HUD gets words only, never numbers. The character creator's Story section now explains honestly what each
experience can do in play and what can remind the character of it. A debug print of the state reveals only
counts.

Tests: `tests/test_trauma_memory.tscn` (see testing.md).


## Narrowed choices under anxiety (`ChoiceStrain`, 4 Dec 2026)

Inspired by Disco Elysium and Celeste: anxiety, social fear, depression and a history with a specific person make
some sentences harder to say than others. Calling a friend is possible; telling your partner "we need to talk"
or asking for help may not be. The game shows this without taking choices away.

**Kinds of sentences** (`scripts/sim/choice_strain.gd`):

| Kind | Player commands | Mostly driven by |
|---|---|---|
| contact | chat | social difficulty, some arousal |
| expose (open up) | confide, ask out, flirt, apologise, bury the hatchet, show intimate interest, confess debts / gambling losses / hustling | social difficulty, depression burden ("I'm not worth it"), arousal |
| assert (stand up) | clear the air, confront about cheating or gossip, deny gossip, reproach | bodily arousal (pounding heart), social difficulty |

A specific person adds load on top (soft-or): a trauma imprint linked to that person (sensitivity × avoidance) or
a betrayal wound (felt pain, or 60 % of the scar). So a sentence to the person who hurt the character can be hard
even when the character is otherwise calm.

**Tiers** (strain 0..1 → 0 free / 1 uneasy / 2 hard / 3 barely possible) are shown to the owner as words only
(*uneasy*, *hard – may freeze*, *can barely get it out*). Tier 3 is greyed out but stays selectable. When anything
is hard, the command menu offers *Breathe first* at the top.

**Freezing ("the words won't come")**, decided only by the authority (offline / server):

- chance 0 / 12 / 30 / 50 % by tier – never a certainty;
- every further attempt with the same person and kind within 2 game hours halves the chance, and after two freezes
  the third attempt always goes through – the path is never closed;
- a freeze is a short cancellable moment (publicly just "stops and says nothing"), a small stress bump, a short
  mood penalty and a private thought without self-blame that points forward ("Next time I'll say it – one sentence
  is enough");
- getting a hard sentence out (tier 2+) is exposure: a small mastery gain and a good moodlet, at most once per
  2 hours per person and kind (no farming by spamming the command);
- preparation helps: finishing breathing, a walk or journaling lowers strain by 0.15 for 45 game minutes.

**Always free** – never marked, never frozen: seeking professional help, **withdrawing consent to intimacy**,
**breaking up** (leaving a relationship, even a toxic one, must always work on the first try), answers to
another player's proposal, anything usable during a panic attack, calming someone in an attack, solo coping.
Manipulative or hurtful actions (insults, guilt trips, blackmail, slander) are outside the module entirely –
anxiety neither protects nor helps them.

**Content settings:** mental health *off* → nothing is marked or frozen; *muted* → strain × 0.5 and words only,
no freezing; *full* → words and freezing.

**Multiplayer and privacy:** tiers are computed on the server and sent only to the owning player inside the
private detail, as integers 0–3 (no anxiety values, no experience ids, no uids). Other players only see the
public "stops and says nothing" moment. A calm character draws no random numbers, so existing simulations are
bit-identical.

Known limit: the attempt log is runtime state and is not saved; after loading a game the normal chance applies
again (nobody gets locked out, the halving just starts over).

Tests: `tests/test_choice_strain.tscn` (see testing.md).

## Daylight and depressive burden (5 December 2026)

Rooms now have daylight (see `docs/world-building.md`, B5b). Awake characters in daylight get a small *Denní světlo* moodlet and a slight reduction of depressive burden (never below baseline); three or more daytime hours in a dark room (e.g. a windowless bathroom) give *Celý den v šeru* and a slight increase, stopped at the content-settings cap. Characters already in a depressive episode respond 1.5× in both directions (a seasonal pattern). The effect is deliberately small and slow, the way out is always available (go outside, a brighter room), the streak resets every night, and it cannot be farmed: the moodlet does not stack and relief stops at baseline.

## Place-bound triggers (5 December 2026)

Some experiences are remembered with a *place*: the room where a door was forced open, the bedroom where a character
caught their partner. `scripts/world/places.gd` (`Places`, pure functions) turns a world point into a stable place key
and a Czech name: fixed zones of the starter house (bathroom, kitchen, living room, bedroom, front room), the annex of
the eight-person household (corridor and four rooms, only when it is built), garden, street, `away` (off the lot) and
rooms built by the player (walls + a door, `LotGrid.enclosing_door`) as `built:<door id>`. The open-plan house uses
furniture corners as zones; this is enough for memory, not for physics.

`TraumaMemory` (see above) now stores `place`/`place_name` on an imprint:

- Only imprints that arise **in play** and only for profiles marked `place_bound` (forced door, betrayal caught in
  the act, domestic violence, accident, bullying). Debt letters or being fired are not tied to a room. Street and off-lot
  places are never remembered.
- **Story imprints get no place.** The game does not infer from a backstory that "home" or "the bedroom" is dangerous.
  A story imprint that is later hit by an in-play event at a place receives that place.
- An imprint keeps the place where it **arose**; a repeat elsewhere deepens it but does not move the avoidance.
- Catching a partner in the act (`on_betrayal` with `caught`) now also adds load to the `rozchod` imprint, with the
  place where it happened.

Effects (all bounded multipliers, never a ban, nothing at all with mental-health topics off):

- New cue `place`: **entering** the remembered place (not staying there) gives a weaker wave than the original stimulus
  (intensity 0.55 × place weight 0.8), with the usual 90-minute gap, stress, fear and possibly an intrusive line such as
  "Tady se to stalo. Tělo si to pamatuje líp než hlava." – feelings and body, no details of the event.
- Returning calmly and with support (low stress, support ≥ 0.4) gives weak reactions that **habituate**: processing
  grows and waves weaken. This is the in-game path of gradual exposure; avoidance keeps fear alive.
- **Avoidance in the planner:** for object actions the AI prefers the same kind of object in another place
  (`trauma_place_weight`, 0.35–1 depending on sensitivity, processing and avoidance). If it is the only object, the
  character still goes there. When the action addresses a critical need (hunger, exhaustion, hygiene) the place weight
  is floored at 0.85 – the body comes first.
- The owner's private panel names the place in words: "Na místo, kde se to stalo (ložnice), se chodí těžko…".
  No numbers, nothing replicated; public spawn data contains no place data.

Saving: the two keys are optional (saves from 4 Dec load unchanged), validated strictly (known key or `built:<int>`,
never `away`, name length); the stored name is ignored and re-derived from the key; a place on a profile that is
not place-bound (e.g. after a profile change in an update) is dropped on load instead of rejecting the snapshot.
Known limitation: `built:<id>` keys could alias a new door if the whole lot is reset to a fresh grid (door ids restart).

## Therapy as a process (6 Dec 2026)

`scripts/sim/therapy.gd` (pure data, stored with the household) and `scripts/sim/therapy_hooks.gd` (effects on the
character) turn the old one-off "seek help" action into a course of psychotherapy with its own logistics and uncertainty.

- **Two routes.** Through public insurance: free, a waiting time of 14–35 days, a session every 14 days, a covered
  course of 12 sessions, removal after two missed sessions in a row. Privately: 2–5 days, 900 kr per session from the
  household budget (a neutral `cash_out` entry without a name), a 450 kr fee for a missed session. Booking is a phone
  call on weekdays 8:00–18:00.
- **Sessions happen off the lot** like a work shift (90 minutes). Leaving is possible from 45 minutes before to 20
  minutes after the appointment. Other players only see "Vyřizuje něco ve městě" (running an errand in town); the
  public label and action id are masked while walking out too.
- **Therapeutic alliance** grows with attendance and with how well the therapist fits (a deterministic value per
  person × therapist × course). A rupture lowers it; coming back next time repairs it and makes it stronger. A poor fit
  shows a hint that trying another therapist is fine (quitting and booking again gives a different therapist).
- **Therapist specialties.** Each therapist has one focus (anxiety, trauma, depression, addiction, betrayal, general);
  a session whose focus matches it is 10 % more useful. No therapist is best for everyone.
- **Focus and homework.** Each session takes its focus from the character's real state (trauma, betrayal, depression,
  anxiety, addiction, or general) and sets homework to do at home (grounding, a small daily activity, an unsent
  letter, a craving log, writing). Done homework makes the next session a little more useful.
- **Effects** are modest and cumulative and go through existing systems: support and sense of control (the
  `seek_help` coping with habituation), lower trigger sensitivity, lower depressive burden and pessimism, processing of
  trauma and betrayal imprints, less hopelessness and rumination, help with psychotic experiences, support for eating
  distress (no numbers), fewer cravings. Later sessions in a course consolidate rather than remove more (diminishing
  returns), sensitivity and burden never drop below a floor, and a hard session (trauma or betrayal work) can feel worse
  for a few hours. A completed course lowers the depressive "scar" (relapse risk) in proportion to real progress; the
  end of a covered course is not presented as being cured.
- **Telling the household** is an optional action. Each adult who hears it reacts according to their stigma trait,
  the relationship and their stress: support ("To je dobře, že na sebe myslíš") or dismissal ("Na cvokaře?"). Stigma
  is a character's reaction, never the game's verdict.
- **Agency.** The player's command is never blocked by depression. The AI books only with a real need (help gate,
  depressive burden, anxiety under stress), at most one decision a day, and may skip an appointment when depression
  and fear of stigma win (never always). The way back is always open: quitting, removal or completion can be followed
  by a new booking.
- **Settings.** Mental-health topics off: no therapy actions, no effects, no HUD lines. Muted: half-strength effects.
- **Privacy.** Everything about therapy stays on the authority and in the owner's private HUD lines; nothing enters the
  public snapshot. The server validates every therapy command (`main.therapy_command_block`).
- Tests: `tests/test_therapy.tscn` (144 checks). Medication: see the next section. Not yet: the therapist as
  a place or NPC in the city.

	
	## Psychiatrist and medication (6 Dec 2026, evening)
	
	`scripts/sim/medication.gd` (pure data, stored with the household) and `scripts/sim/medication_hooks.gd` (effects)
	add the second common route to help next to therapy. It is a game abstraction: there are no real drug names and no
	doses anywhere, and every number is game balance, not clinical data.
	
	- **Booking and visits.** By phone on weekdays 8–18: public insurance (free, 10–42 days of waiting) or private
	  (2–7 days, 1,500 per visit, booked neutrally in the household ledger). The visit is an off-lot action shown to others
	  only as "running an errand in town".
	- **The psychiatrist decides from the character's actual state.** Low need and no psychotic experiences: no
	  medication, therapy recommended (worded as an assessment, not a rejection). Otherwise an antidepressant (depression or
	  anxiety) or an antipsychotic (psychotic experiences). A short "calming" prescription is added only for acute anxiety
	  and never when there is a risk of dependence (substances, alcohol tolerance or gambling).
	- **It takes time and it is personal.** The antidepressant starts working after one to four weeks (energy and sleep
	  improve a few days before mood); about two thirds respond to the first medication. A medication that does not work
	  is common, and the HUD says so: it can be changed at the next check-up. Check-ups after 21 days, then every 42 / 28
	  days; the doctor switches the medication for persistent side effects or no effect after six weeks of regular use,
	  or talks about regularity when doses are being skipped.
	- **Side effects** (nausea, worse sleep, restlessness at the start; sedation or restlessness on the antipsychotic) are
	  strongest early and usually fade within two weeks; for about 30 % they persist. About a quarter feel "behind glass"
	  on the antidepressant – less sadness but also less joy – which the HUD suggests telling the doctor.
	- **Regularity matters.** One dose a day; regularity is a running average over days. A prescription is 30 days of
	  supply for a co-payment; with no money it is not picked up and the medication runs out.
	- **Stopping.** Four days without a dose, running out, or stopping on purpose after three or more weeks causes
	  discontinuation symptoms for 5–10 days (dizziness, irritability). Stopping abruptly soon after feeling better slightly
	  raises the risk of depression returning; the HUD explains that doctors advise keeping it a few months and tapering.
	  Tapering after a phone call with the doctor takes two weeks and has no symptoms.
	- **Calming tablets** bring fast relief (and drowsiness) but at most twice a day, four hours apart, for 14 days with one
	  renewal. Tolerance reduces the relief; with addiction topics enabled, regular use builds dependence, the doctor refuses
	  a renewal, and when the prescription ends anxiety rebounds for a few days. Taking one after drinking is shown as a
	  dangerous combination: heavy sedation, a clear warning, and worried housemates. There is no overdose or death mechanic
	  and nothing rewards the combination.
	- **Floors.** The medication never pushes anxiety sensitivity below 70 % of the character's baseline or depressive
	  burden below 0.05 – it does not delete a vulnerability.
	- **AI.** Characters take their dose with a probability lowered by the depressive barrier, side effects and fear of
	  stigma; some stop "because I'm better" or because of side effects; they book a psychiatrist when the need is high.
	- **Settings and privacy.** Mental-health topics off: nothing is offered or computed, and switching them off mid-course
	  freezes the medication bookkeeping (no missed doses or forced stops). Muted: weaker effects. Everything stays on the
	  authority and in the owner's private HUD lines; publicly a dose is just "taking a pill".
	- **Therapy v2:** an appointment can be cancelled by phone at least 24 hours ahead (once per covered course, any
	  number of times privately) without counting as an absence or a fee. AI characters who would probably skip now
	  sometimes cancel instead. Saves from v1 migrate automatically.
	- Tests: `tests/test_medication.tscn` (188 checks).
	
## Social deprivation (`SocialDeprivation`, 8 Dec 2026)

`scripts/sim/social_deprivation.gd` (`psy.socdep`, part of `PsycheExt`) models **chronic** social deprivation. It is
deliberately separate from the immediate `social` need: the need is hunger for people over hours and one chat fills
it; deprivation builds up over *days* without good-quality contact and goes away just as slowly. Before this change the
game only had the acute need, the "Osamělý" moodlet, the `loneliness` emotion and a small isolation term inside
`Depression` (all kept unchanged).

- **Contact reservoirs.** Quality contact (`deep`, τ 36 h): a good conversation (1.0), confiding and being heard (1.3),
  a shared moment on the sofa or cooking together (0.8), support during a crisis (0.8), a date / flirt that went well
  (0.8), intimacy (0.9), making up (0.6), a therapy session (0.5). Superficial contact (`sup`, τ 12 h): texting a
  friend (0.35), colleagues during a work shift (0.12 per hour), just having awake people around (0.05 per hour – not
  through a locked door, not while asleep or away), a conversation that went badly (0.15). Insults and pressure tactics
  count as nothing. **Superficial contact can cover at most 40 % of the need** – living with people you never really
  talk to is still lonely, only more slowly.
- **Satiation** `s = (deep + min(sup, 0.4·T)) / T`, `T = 0.8 × personal need for people`. The personal need is the
  trait-based decay of the social need (loner 0.55 … sociable 1.45, other accents in between, clamped 0.4–1.8): an
  introvert needs less contact and becomes lonely later, but complete isolation still leads all the way to deprivation
  (no immunity).
- **Loneliness load** (0–1) grows while `s < 1`, faster with vulnerability (anxiety/depression predispositions and
  temperament) and under aggravating circumstances checked every game hour: a heated cold war with someone in the
  household (×1.15), being locked in one's room (×1.1), a whole day alone in a dim room (B5b "Celý den v šeru", ×1.1).
  Asleep it grows at 30 %. While `s > 1` it falls, faster with support, slower with rusty social skills. Recovery is
  slower than onset (about 4 days of regular contact from deprivation back to none).
- **Stages with hysteresis:** 0 none · 1 loneliness (load ≥ 0.35 held for 6 h) · 2 social isolation (≥ 0.6 for
  12 h) · 3 social deprivation (≥ 0.8 for 24 h); a stage drops only below 0.25 / 0.48 / 0.68. With complete isolation
  an average character is lonely after ~1.4 game days, isolated after ~3 and deprived after ~5 (the same game time
  compression as depressive episodes).
- **Rusty social skills** (`rust` 0–1) grow in stage ≥ 2 and drop with every quality contact (more with a sense of
  mastery) and with therapy.

**Effects** (all bounded, all × content mode; stage 0 is exactly neutral):

| Effect | Where | Bound |
| --- | --- | --- |
| Chronic loneliness moodlet ("Chybí mi blízkost" / "Dlouho jsem s nikým pořádně nemluvil(a)" / "Odtržený/á od lidí") | `Mood` | −3 / −6 / −10 |
| Uncertainty in conversations (rust + stage) | `MentalState.social_difficulty` → planner, `ChoiceStrain` | ≤ +0.2 |
| Fewer smooth conversations (rusty skills; partner half) | `talk_success_chance` | ≤ −0.08 |
| Rejection hurts more; more good chats misread as rejection | `_on_rejection_cue`, `perceived_rejection_chance` | ×1–1.45; ≤ +0.05 (cap 0.3 kept) |
| Paradoxical withdrawal: longing for people in stage 1, avoidance in 2–3; texting, seeking help, hiding and screens more appealing; a close, safe person preferred | `PsycheExt.action_weight` / `target_weight` | 0.6–1.6; 0.75–1.2 |
| Worse sleep | sleep quality | ≥ ×0.92 |
| Higher vulnerability to depression | `MentalState.dep_vulnerability` | ≤ +0.14 |
| AI opens the "seek help" route, therapy focus "samota a odtržení od lidí" | `psyche_gate("help")`, `TherapyHooks.focus_of` | ≤ 0.7 |
| Private thoughts in stage ≥ 2 (some of them point the way out) | thought stream (respects the intrusive-thoughts setting) | 1 per 5 h |

**Recovery is always possible.** First contacts after a long isolation can feel awkward (a short −2 moodlet
"Odvykl(a) jsem lidem – bylo to nejisté") but they always count; from stage 2 a good contact also gives "Bylo to těžké,
ale dobře mi to udělalo" (+5, once a day). Even from the maximum (load 1, rust 1) regular contact leads back to
stage 0 (tested). Therapy sessions count as human contact and reduce rust and withdrawal; the new focus `isolation`
(homework: get in touch with someone you have not talked to for a long time) helps more, but therapy does not replace
relationships – the loneliness load itself mostly heals through people. Nothing is ever refused: player commands go
through unchanged, seeking help and contacting others are always available, and no effect leads to self-harm,
dangerous, illegal or violent actions.

**Content settings.** Off: no effects and no texts, the load does not grow (it may still recover). Muted: every effect
at half strength and a soft private line without the names of the states.

**Privacy.** The state is private. The owner sees one sentence in words (no numbers) in the private detail
(`net_detail["isolation"]`, which the server sends only to the owning player; the HUD shows it as a string of at most
400 characters). Nothing goes to the public snapshot, spawn data, public labels or other players.

**Determinism and saves.** The module uses no RNG (thoughts are chosen deterministically), so a character without
deprivation behaves bit-for-bit as before. The state is saved as a strict `psyche_ext.socdep` snapshot (exact keys,
types and ranges, version 1); saves from before 8 December 2026 load with a clean state. Derived values in
`MentalState` (`isolation_social_cost`, `isolation_dep_vuln`) are recomputed right after loading.

Tests: `tests/test_social_deprivation.tscn`.

## What the household sees of someone's low mood (10 Dec 2026)

`scripts/sim/seen_struggle.gd` (data, `HouseholdDynamics.seen`, saved) and `scripts/sim/seen_struggle_hooks.gd`
(effects, authority only).

- **Behaviour, not diagnosis.** Housemates see only what can be seen: lying in bed or on the sofa during the day
  (10:00–18:00), neglected hygiene, crying, withdrawal from people and a downcast face (the *Downcast* emotion).
  These count only while the character's depressive burden is above 0.3, so a night-shift worker sleeping at noon
  is not "depressed". Observers never learn a label.
- **Noticing.** Adults who are awake, at home and within 12 m accumulate "noticed" (full signs for ~4 hours =
  noticed); it fades with a 3-day time constant once the signs are gone.
- **Reactions.** An observer who has noticed reacts at most once every two days per pair, at most one reaction per
  subject per tick: *support* ("I made you tea. I'm next door if you need anything."), *support brushed off* by
  the subject ("I'm fine."), *dismissal* ("Pull yourself together.", "That's not an illness, that's laziness.") or
  *avoidance* (pretending not to see). Probabilities depend on the relationship, the observer's stigma trait,
  care value, own stress, **own experience with low mood** (less judgement) and how much the observer already
  believes it is real. Nothing is certain: the kindest person sometimes avoids, the harshest sometimes helps.
- **Masking.** Dismissal (and, a little, avoidance) teaches the character to pretend to be fine. Masking hides up
  to 65 % of the visible signs (crying cannot be fully hidden), so less support arrives, and keeping up the act
  around people costs stress and energy. Accepted support reduces masking strongly, brushed-off support a little,
  and it fades by itself over a few weeks without new dismissals. Recovery is never closed.
- **Effects.** Support is a quality contact (`Depression.on_connection`, with the usual habituation), relief
  and trust. Dismissal brings shame, stress, a small increase in depressive burden, a grudge and a private
  thought marked as a thought ("Maybe they're right and I'm just lazy.").
- **Settings.** Mental health *off*: the module does nothing for that character. *Muted*: no new dismissals
  (they become avoidance) and effects scaled by 0.5.
- **Multiplayer.** Another player's character never reacts on its own (it only notices); a character busy with a
  player command does not react either. Private lines go only to the owner: the subject sees who noticed and how
  (words, no numbers); an observer sees only "X has been down lately".
- **Safety of saved data.** Strict snapshot (exact keys, finite ranges, name limits, 256 pairs, 64 people);
  invalid data is discarded. Records of characters who left the world are pruned daily.

Tests: `tests/test_seen_struggle.tscn` (112 checks). Diagnostic: `tools/diag_tmp/diag_seen_soak.tscn`
(10 days, one character held in low mood: about one reaction per day in a household of three).

## Cinematic perception (PsycheCinema, 11 December 2026)

The own character's private state now also changes how the camera and image *feel*, not only their colour.
Everything is presentation for the player who owns the character; nothing is simulated, saved or rewarded.

| State (private input) | Image | Camera |
|---|---|---|
| Depression (`low`) | lower contrast, lifted blacks, cooler tone, coarser grain (plus the existing grey filter) | view lag up to ~0.45 s, slower pan and zoom, view sinks 6° towards the floor, FOV 5° narrower |
| Anxiety (`aversive_arousal`, panic) | edge aberration (plus the existing vignette and heartbeat) | a small hand-held shake (≤ 0.6° with panic) |
| Elevated mood (`elev`, hypomania/mania) | more saturated and warmer, blown-out highlights | wider FOV and a restless drift; pan and zoom are **not** faster, so the phase is never a control advantage |
| Alcohol (`drunk`) | double vision above moderate intoxication | horizon sway up to 2.2°, view lag |

- Inputs travel only in the private mind detail that the server sends to the character's owner (`elev` and
  `drunk` rounded to 0.05). `elev` is sent only when conditions are allowed; `drunk` only when addiction content is on.
- Psychological effects scale with the distortion strength (muted = 0.4×, mental-health topics off = none).
  Intoxication follows the distortion switch and the addiction setting, independently of the mental-health mode.
- **Reduce camera motion** removes shake, sway, FOV changes and double vision immediately and caps the lag at 0.2 s; colour
  changes stay. **Film look** can be turned off; with no film look and no active state the pass is hidden.
- The film pass is a separate canvas layer below the HUD, so grain never covers text. It uses a handful of
  screen-texture samples per pixel and no mipmaps.
- Known limit: verified headless only (parameters, camera maths, shader parsing); a visual check in a real
  window is still open.

## Psychological sound (PsycheSound, 11 December 2026)

The world's sound now follows the own character's private state, alongside the image (PsycheFX, PsycheCinema):
depression muffles and distances the world and flattens music (more with anhedonia), rising anxiety makes sounds harsh
and intrusive with a fast shallow breath, a panic attack closes the world in with a quiet ringing in the ears, elevated
mood brightens perception and alcohol smears it. It is perception only – no reward, no advantage, no extra information.
It respects the mental-health content mode (off = nothing, muted = 0.4×), the distortion switch and strength, the
addiction switch (alcohol) and its own setting *Zvuk podle psychiky* (Full / Soft without ringing / Off, effective
immediately). Details: [audio.md](audio.md#psychological-sound-psychesound-11-december-2026).

## Crisis centre and the polyclinic (13 Dec 2026)

The polyclinic gives help a place: therapy and psychiatrist visits happen in a shared building, and a 24/7 crisis
centre offers help without appointment. A visit stabilises an acute crisis (stress and arousal down to a floor, support,
a little less hopelessness), produces a written plan for bad moments and, outside an existing therapy course, a referral
that shortens the public waiting list. It is never a cure or an off switch, nothing about it is rewarded or optimisable,
and it is unavailable when the mental-health topics are switched off. Meeting someone in the waiting room is private
shared knowledge, never gossip; stress from such a meeting comes only from the character's own internalised stigma.
See [clinic.md](clinic.md).

## Body drift and eating disorders (18 Dec 2026)
The body changes slowly with how a character lives (`docs/body-drift.md`). To keep this safe next to eating and
body-image distress: not eating never makes a body thinner (fat goes down only through movement), body fat does not
go down at all while `EatingDistress` is active, there are no numbers, no moodlets and no rewards for body changes,
and higher body fat has no gameplay penalty. The private HUD line mentions fitness only.
