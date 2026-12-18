# Learned silence – after being brushed off

Status: implemented 14 Dec 2026 (evening). Code: `scripts/sim/learned_silence.gd` (pure data),
`scripts/sim/learned_silence_hooks.gd` (effects), test `tests/test_learned_silence.tscn` (103 checks).

When a character opens up and the other person brushes it off, the character learns to keep quiet next time. This is
modelled as a realistic defensive pattern, not as a penalty: nothing rewards silence and nothing punishes it directly.
The consequence is simply that a wound stays unprocessed for longer. It runs only on the authority (offline game,
host or dedicated server) and is on by default in the real game and on servers; isolated headless tests enable it
explicitly with `cfg["learned_silence"] = true`.

## Where it is learned

- A talk about a past wound ([chapter echo](chapter-echo.md)) where the listener's quality is below 0.3 ("brushed").
  This now also records a small grievance in the relationship ledger, so the person can apologise for it.
- "Confide" (`Svěřit se`) where the partner dismisses it (`SimAgent.dismisses_confide`).
- Minors never learn silence through these adult paths.

Three layers, each a value 0..1:

| Layer | Meaning | Gain per brush-off | Decay (τ) |
|---|---|---|---|
| `by[person]` | "I will not tell *them* again" | 0.5 × k × (1 − v) | 90 days |
| `th[theme]` | "money / my head is not something you talk about" | 0.3 × k × (1 − v) | 60 days |
| `g` | "Nobody cares anyway" | 0.12 × k × (1 − v), +0.12 when a *different* person brushed it off within 30 days | 45 days |

`k` is a sensitivity of 0.5–1.5 from HEXACO emotionality and the depression barrier, multiplied by 1.15 when the
person who brushed it off is close (relationship ≥ 50) and by 0.85 when the relationship was already negative.
Values are stored as `{v, t}` (value at the time of the last change) and decay lazily: reading never changes the
state, so the result does not depend on who looked when.

## What it changes

- **AI opening up** (`talk_past` via `ChapterEchoHooks.ai_choice`): candidates are weighted by
  `relationship × target_weight`, and the daily chance is multiplied by `target_weight`.
- **AI confiding** (`UtilityPlanner`, action `confide`): target weight `1 − 0.85 × reluctance`, never below 0.15.
- **Accepting an offer to talk** (`offer_talk`): the acceptance probability drops by up to 0.45 × reluctance towards
  the person offering (never below the existing floor of 0.05).
- **Narrowed choice**: when `by[person] ≥ 0.8` (typically after three brush-offs from the same person), `talk_past`
  to that person is not available to the player or the AI. The server rejects it through `echo_command_block` with
  "Tomuhle člověku to znovu neřeknu. Minule to dopadlo špatně." The HUD simply does not offer the command.
  Confiding (`confide`) is never blocked.

`reluctance = 1 − (1 − by) × (1 − 0.7 × th) × (1 − 0.5 × g)`.

Professional help (`seek_help`, therapy) is deliberately **not** dampened by learned silence – it is the safe space
and one of the ways out.

## Ways out (never closed)

- **Corrective experience**: a good talk or a confide that was heard (quality ≥ 0.6) lowers `g` and the theme; with
  the same person who brushed it off earlier it also lowers `by[person]`. The effect is scaled by the same sensitivity
  – people who feel rejection strongly also feel being heard strongly.
- **Apology** from the person who brushed it off: accepted ×0.4, "we'll see" ×0.75.
- **Offer from that person**: they can still offer to talk (`offer_talk`); acceptance is harder, but a good talk
  repairs.
- **Therapy** (a session with effect e, not a rupture): `g` ×(1 − 0.3e), themes ×(1 − 0.2e), people ×(1 − 0.1e).
- **Time**: all layers decay; a blocked choice opens again on its own.

Healing is multiplicative, never below zero, and cannot be farmed.

## Privacy and presentation

Only the owner sees private HUD lines, with no numbers:
"Mlčení: s Petrem o tom mluvit nebudu. Minule to odbyl. Ledaže by se něco změnilo.",
"Mlčení: o tom (peníze) se radši nemluví." (themes only when the content settings allow them), and the thought
"„Stejně to nikoho nezajímá.“ Přišla, když jsem narazil(a). Nemusí mít pravdu." Memories ("S Petrem o tom už mluvit
nebudu. Pokaždé to odbyde.", "Někoho to zajímalo. Nemusím to všechno nosit v sobě.") feed the
[life chronicle](life-chronicle.md) as `brushed_off` / `support`.

## Saving

Save section `dynamics.learned_silence` (version 1, strict: exact keys, values 0..1, finite times, names ≤ 64, a
person cannot be silent towards themselves, at most 64 subjects × 12 people × 8 recent brush-offs). An invalid
section rejects the save (`bad_learned_silence`); an older save without it starts with nobody silent.

## Known limits

- Learned silence does not yet affect the general "chat" action or texting.
- The player cannot yet choose to "say it anyway" against a blocked choice with a cost; the block lifts with time,
  an apology, an offer from that person or therapy.
