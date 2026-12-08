# Sims 4 Psychology Alpha 0.4 – S4CL completion events and social autonomy

## What is built now
An experimental genuine in-game **adapter** for
[Sims4CommunityLibrary (S4CL)](https://github.com/DeviantGameMods/Sims4CommunityLibrary)
has been added. It listens to the real `S4CLInteractionOutcomeEvent` class and
accepts only `event_data.is_success()`, with real SimInfo-derived actor/target
IDs, an **exact validated tuning GUID64** and a per-interaction duplicate
guard. Queued and unsuccessful interactions do not generate memories.

The portable `PsychologicalAutonomy` director proposes the following
non-intimate actions from each Sim's mood, traits, empathy, willingness to
understand, trust, grievances and remembered experiences:
`chat`, `listen`, `clarify`, `confide`, `support`.
Distress favors support and panic suppresses forced new social actions.
These are bounded scores, **not automatic hardcoded trait destiny**.
Out-of-scope autonomy remains with EA's normal The Sims 4 systems.
No SH action and no sexual or relationship consent is generated.

Real game interactions can be queued only if ALL of:
- S4CL is installed and the event hook loaded (game-side validation pending).
- The player maps an ACTUAL successful game interaction GUID64 to an
  allowed event (for example `friendly_chat`).
- The player maps one or more REAL, valid **safe super-interaction** tuning
  IDs to an allowed action (e.g. `chat`, `listen`, `support`).
- The player explicitly enables `lifesim.autonomy followup`.
- An actual mapped interaction successfully completes, with a known actor,
  actual target and no cooldown/panic suppression.
- The S4CL `CommonSimInteractionUtils.queue_super_interaction` operation
  accepts the target, interaction tuning and native gameplay conditions.

Auto-followup is **OFF by default and after every game restart**.
Only mappings are persisted locally; 35 game minute per-pair cooldown
and 12 minute global actor cooldown limit possible loops.
Native queue may reject actions (bad tuning, absent target, busy/blocked Sim).

### Console testing (ONLY once installed Sims4 + S4CL)
Install `LifeSimPsychologyAlpha.ts4script` in the Sims4 Mods folder, turn on
Script Mods Allowed and reboot the game. S4CL is a **separate mod dependency**
and is NOT bundled or redistributed. Test `lifesim.help`.
**This particular build was not tested inside an actual game installation.**

For discovering real tuning IDs locally:
- `lifesim.observe on`
- Make ONE harmless social interaction complete in The Sims 4.
- `lifesim.observe list` – lists the last successful GUID64 values; can
  also include non-social events; determine the exact one from a
  controlled one-at-a-time test.
- `lifesim.observe off`

Bind the IDs YOU verified rather than copying made-up values:
- `lifesim.bind outcome friendly_chat <ACTUAL_SOCIAL_TUNING_ID>`
- `lifesim.bind action chat <ACTUAL_SAFE_SUPER_INTERACTION_ID>`
- `lifesim.autonomy on`: read real completed interactions into private
  psychology, but **do not queue** new actions.
- `lifesim.autonomy followup`: opt into safe psychological
  follow-up queueing, with configured tuning IDs and S4CL only.
- `lifesim.autonomy off` disables all callback processing immediately.
- `lifesim.autonomy status` reports enabled, observed and queue counts.
- `lifesim.scores SIM_ID TARGET_ID` exposes current private scores.

Mapping IDs requires knowing which original interaction was performed;
observer alone does not recognize a social/argument distinction.
No tuning IDs ship as "verified" because none were tested inside the EA game.

### Sources
Source code: `integrations/sims4/source/lifesim_psyche/`:
- `ts4_s4cl_hooks.py` — conditional actual S4CL event subscription / queue.
- `ts4_live_bridge.py` — exact tuning, actor+target, dedupe, mapping, opt-in.
- `autonomy_director.py` — bounded trait/memory/social weights + cooldown.
- `real_social_events.py` — verified social event → emotion/memory.
- `core.py`, `crisis_states.py`, `storage.py` — persistent private state.
- `ts4_commands.py` — console controls, safe default off.
- tests: Python 3.7 syntax, mocked S4CL event dispatch and queue,
  all pre-existing emotion, memory, panic and 8-character tests.

### Status and known gaps
This release implements a **real S4CL-shaped runtime listener and opt-in
queue path in source**, with a fake-game integration test. It has NOT been
run in The Sims 4, so real S4CL import behavior and tuning compatibility
remain UNVERIFIED. The psychological simulator still does not replace
vanilla Sims autonomy or alter vanilla emotion Buffs/Statistics, and there is
no actual in-game slider UI yet. Native interaction choices must be validated
on the player's copy of Sims4. The standalone HTML editor is separate.

No NSFW interactions, coercion, self-harm gameplay, diagnosis of real people,
or private profile broadcasting are provided. This is a fictional adult
psychological simulator, with sensitive content off/muted by default.

The next milestone is game-side installation/verification, actual interaction
tuning mapping and a real interactive in-game test, followed by optional
supported custom Buff tuning and persistent native save-slot integration.
