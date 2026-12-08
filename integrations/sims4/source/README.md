# Life Simulator Psychology for The Sims 4 — ALPHA 0.4

**Status:** Portable Python psychology engine, Sims4 script-command prototype,
verified-completion social-event adapter, and stand-alone browser editor.
**It is NOT YET a fully integrated Sims 4 gameplay mod.** The actual EA game
was not available for testing. No current game-patch compatibility asserted.

## Source and exact catalog
Generated from the real Godot Life Simulator CharacterSchema v20 and
EmotionalState, SocialMemory, Worldview, Traits, PsycheModel:
- **103 original numeric psychological sliders and 3 original switches**;
- **3 NEW explicitly separate social sliders:** willingness to understand others,
  perspective-taking capacity, and empathic concern;
- **2 original adult identity sliders mirrored into the TS4 plugin:**
  libido and drive dysregulation;
- **2 original adult identity switches:** asexual and aromantic (separate
  dimensions, not tied to libido);
- **19 concurrent emotion gauges** from the original EmotionalState;
- **6 dynamic meters**: bodily arousal, pleasant arousal, stress, perceived
  threat, sexual arousal, and sexual preoccupation;
- **13 kinds of structured social memory**, nine worldview topics, seven
  personal values, independent relationship trust/grudge/warmth.

Overall: **108 numeric sliders + 5 boolean switches = 113 configurable
character fields**, alongside 19 emotions and 6 state meters.

The 3 new social sliders live in `rebuild_catalog.py` as
`sims4_extension`; they were not already explicit in the original Godot
character schema. The base schema snapshot is
`godot_psyche_source_v20.json`. The catalogue builder is idempotent.

## Implemented in Python 3.7-compatible portable code
Independent person-specific traits, mental predispositions and currently
active emotions; social/targeted affect; source-aware social memory (lived,
witnessed or told); personal values; evolving worldviews; relationship
warmth/trust and grudges; bounded social action scores (chat, listen, clarify,
confide, support, avoid, argue). Willingness to understand changes listening
weights and mitigates (does NOT magically erase) misunderstandings.

Bodily/pleasant arousal and sexual arousal are separate. Baseline libido,
asexual/aromantic identity and temporary arousal do not cause consent.
Explicit 18+ character age is required before adult-only values can be
activated in the prototype. Future real game binding MUST read the
actual TS4 SimInfo life stage instead of trusting editor-entered age.
No coerced or nonconsensual adult interactions, no diagnostic/self-harm
autonomous actions. Symptoms and labels are strictly fictional abstractions.

## New opt-in Sims 4 event and autonomy adapter — Alpha 0.4

Created a conditionally loadable **Sims4CommunityLibrary (S4CL)**
`S4CLInteractionOutcomeEvent` listener using the actual class module path,
and `CommonSimInteractionUtils.queue_super_interaction` for genuine
autonomous game-action queueing. S4CL is a separate install dependency.
Only successful, real, precisely whitelisted tuning events are accepted.
Unknown/failed/duplicate events are ignored.

`PsychologicalAutonomy` weighs 5 safe follow-up categories from continuous
mind/personality sliders, current emotions, per-target trust/grudges,
willingness to understand, memory and acute panic. No generated self-harm,
sexual/intimate activity, coerced interaction or automatic conflict.
A bounded queue requires explicit tuning mappings, per-pair cooldowns
and a separate manual `lifesim.autonomy followup` opt-in.
The S4CL script hook exists, but **has not been run inside EA The Sims 4**.
Current Python mock tests confirm event filtering, listener registration,
S4CL queue call and rate limits.

Detailed gameplay test guide and limitations:
`docs/s4cl-autonomy-alpha04.md`.

## Newly implemented crisis model (portable, not yet active in the Sims game)
`lifesim_psyche/crisis_states.py` models panic episodes (5–25 game-minutes)
triggered by sufficiently high concurrent **fear + aversive bodily arousal +
perceived threat + stress**, adjusted by personal anxiety sensitivity and
self-regulation. Fear alone or happy excitement does not cause panic.
Episodes naturally end and have a cooldown and temporary exhaustion.
A character can benefit from grounding, a trusted person, quiet space or
professional support without that instantly "curing" the episode.

High distress produces a private **SH urge / need-for-support signal**,
not a scripted action, injury depiction or diagnosis. Repeated high scores
NEVER autonomously execute SH. A serious incident can only be recorded as
an **off-screen narrative note**, requiring all of: an explicitly verified
adult, content mode `full` (default `muted`), opt-in and verified local
private event; repeated incidents are cooldown-limited and never grant
benefits, achievements or improvements. Content modes are `off`, `muted`
and `full (offscreen)`. The web editor includes this content switch. The complete alpha was also
exercised by a deterministic 8-character, 7-day offline stress test: no
fabricated SH incident and all stored values remained bounded.
No self-harm "technique", tools, animation or graphic assets are included.
All crisis state is per-character and private.

Commands added to the unverified game-console bootstrap:
`lifesim.crisis SIM` (read-only), `lifesim.support SIM grounding`,
`lifesim.content SIM off|muted|full`. There is intentionally NO player
console command to execute SH. All values are gameplay approximations,
not a clinical prediction or advice.


`real_social_events.py` implements a deduplicating event adapter that
accepts events only when an external TS4 hook has verified successful real
interaction completion. **No real Sims4 interaction callback has been
installed yet**. Offline unit tests use a mocked confirmation boundary.

## Downloaded alpha bundle
- `LifeSimPsychologyAlpha.ts4script`: unverified candidate packaged as
  the conventional TS4 Python script ZIP. Not a tuning package.
- `editor.html`: standalone companion editor, not an in-game CAS tab.
  Search, edit/export/import all 113 numeric/boolean fields and 25 dynamic/
  emotional meters; adult fields disabled unless adult age explicitly checked, plus mature topic visibility switches.
- Source code, tests, catalog, generation script and integration roadmap.

Web editor:
https://peiti-godot-mcp.hf.space/play/lifesim/LifeSimPsychologyEditor.html
ZIP:
https://peiti-godot-mcp.hf.space/play/lifesim/LifeSimPsychologyAlpha.zip

## Experimental Sims 4 command flow — NOT GAME-TESTED
Place unpacked `LifeSimPsychologyAlpha.ts4script` directly in the Mods
directory (or one folder deep), enable Script Mods Allowed and restart game.
Try `lifesim.help` or `lifesim.list` in the cheat console. Existing
commands include lifesim.inspect/set/emotion/event/link/talk/tick/save/load/
import; extra alpha: `lifesim.meter SIM NAME VALUE`,
`lifesim.adult SIM AGE`, `lifesim.social` (informational), plus
`lifesim.observe`, `lifesim.bind`, `lifesim.autonomy` and
`lifesim.scores` for experimental S4CL-backed social autonomy. Console
registration has been verified only against a fake Python Sims4 commands API.
Do NOT yet assume these commands run on patch 1.129.39 or that Sims will
change native game behavior. No `.package` tuning or in-game slider UI.

Each Sim ID is stored locally. `lifesim.adult` is an ALPHA
manual declaration only, not proof of in-game Sim adulthood.
The offline editor downloads `profile_patch.json`; manually transfer it to
the local LifeSimPsychology data folder before `lifesim.import SIM`.
No external telemetry or cloud account access.

## Gameside integration pointers

Sims4CommunityLibrary documentation describes an
`S4CLInteractionOutcomeEvent` whose `is_success()` can distinguish an
interaction that really happened from one only queued or cancelled, and
`CommonEventRegistry.handle_events()` to subscribe to these events.
Reference: https://sims4communitylibrarywiki.readthedocs.io/en/latest/sims4communitylib.events.interaction.events.html
A real integration requires a mod identity, game-owned SimInfo identifiers,
interaction tuning IDs, S4CL dependency verification, game build and
test session. **This release does not install that hook.** Python standalone
and mocked console registration do not certify runtime compatibility.

## Tests and development
Build:
  python build_mod.py
Run:
  python -m unittest discover -s tests -v
Current verification: 60 unit tests passed including mocked Sims4 command
imports, social-event validation, separate bodily/sexual arousal, adult
gating and save/load. All relevant sources parse as Python 3.7 syntax.
No actual Sims4 binary test or complete browser UI click test available.

Further milestones: real current TS4 Game/SimInfo hooks; emotion-to-native
Buff/Statistic linking; in-game menu for 113 axes with Apply/Cancel/Undo;
FCCS/autonomy integration; save-slot hooks, compatibility and performance.
See docs/integration-roadmap.md.

The old standalone Godot Life Simulator remains unchanged. This mod does
not distribute The Sims 4 or EA assets.