# Own places and habits (Territory)

Status: implemented 12 Dec 2026 (evening) — `scripts/sim/territory.gd`, `scripts/sim/territory_hooks.gd`,
`tests/test_territory.tscn` (110 checks).

## Idea

People in a shared home quickly have "my bed" and "my spot on the sofa". Nobody assigns these places; they grow out
of habit. When someone else lies down in my bed, it irritates me — unless it was my partner, or the other person had
nowhere else to go. Someone who has to sleep on the sofa night after night feels they do not really live here.

The system models exactly this and nothing more. Ownership is never set by the player or by a script; it emerges from
behaviour.

## Model

- **Habit (familiarity 0..1)** per character and object. It grows with minutes of real use (lying in a bed, sitting
  or lying on the sofa; standing next to it does not count) and saturates: `f += (1 − f)(1 − e^(−minutes/τ))`,
  τ = 20 h for beds, 15 h for the sofa. Without use it fades: × e^(−minutes/14 days). Values below 0.002 are pruned.
- **Claim.** The character with the strongest habit owns the object when it is at least 0.45 and at least 0.12 above
  everyone who is not their partner. Two flatmates who use the same bed about equally → contested, nobody owns it.
  A partner (Romance: dating or partners) co-owns once their own habit reaches 0.2, and is never an intruder.
- **Object keys.** Bought furniture: `tag#u<lot uid>`. Default furniture: `tag#d<x>,<z>` (position in decimetres).
  A moved default piece is a new place with a new habit. Objects outside the scene tree get no key.

## Effects (authority only)

| Effect | Where | Value |
|---|---|---|
| AI prefers its own place | `UtilityPlanner.choose` → `SimAgent.territory_object_weight` | own × 1.2, someone else's bed × 0.45, sofa spot × 0.85; when the action solves a critical need ≥ 0.85; never a ban |
| Sleeping elsewhere is worse | `SimAgent._act` sleep quality | someone else's bed, or another bed while owning one: × 0.9 energy recovery; a newcomer without a bed is not penalised |
| Intrusion | `TerritoryHooks.on_action_started` (sleep / nap / hide in a bed) | the owner sees it now (awake, same room or ≤ 4 m), finds out when lying down within 24 h, or is displaced from their own bed |
| Reaction | `TerritoryHooks.react` → `HouseholdDynamics.apply_friction(…, "territory")` | chance 0.8 seen / 0.6 found out / 0.9 displaced × irritability × daily dampening; × 0.35 if the intruder had nowhere else to go (exhausted, own bed taken, no free bed); × 0.6 for a close relationship; × 1.3 with a grudge; 12 h cooldown per pair |
| Consequences | existing friction pipeline | stress, small grudge, "annoyed" moodlet, complaint carried into the next conversation, memory ("X mi vlezl do postele."), a short line said aloud, a small moodlet for the intruder |
| No bed of one's own | sleeping on the sofa / floor 2 of the last 3 nights without owning a bed | moodlet "Nemám tu ani vlastní postel" and a memory |

Memories flow into the life chronicle (`territory` → conflict theme, `rootless` → money theme) and the diary has
lines for both.

## Privacy and multiplayer

- Everything runs on the authority (offline or server). Clients never send anything to this system.
- The owner gets one private line in `net_detail` (words, no numbers): "Moje místo: postel (ložnice)." plus the latest
  annoyance for three days. The HUD cleans control and bidi characters again on the client.
- Other players see only public behaviour (who sleeps where, spoken lines).

## Saving

`dynamics.territory` in the household save: `{v, fam, pending, rough, recent, stats}`. Strict validation on load
(names, keys, ranges, sizes, finite numbers); a non-empty invalid section rejects the save, an older save without the
section starts clean. Limits: 32 characters, 16 objects per character, 32 pending intrusions, 160-character texts.

## Not yet

- An explicit "let's agree about the bed" action, chairs at the table once they exist, guests from outside the
  household, kids' rooms.
