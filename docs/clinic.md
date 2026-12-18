# The clinic (polyclinic) as a place in the city

Added 13 Dec 2026 (`scripts/sim/clinic.gd`, `scripts/sim/clinic_hooks.gd`, `tests/test_clinic.tscn`).

Therapy sessions and psychiatrist visits used to be abstract "off-lot" actions. They now happen at a concrete
place: **Poliklinika Na Vinici**, a polyclinic in the Vinice district. The building has three wings:

| Wing | Where | Hours |
|------|-------|-------|
| `therapy` – psychotherapy | 2nd floor | weekdays, office hours (`Therapy.is_office`) |
| `psychiatry` – psychiatric outpatient clinic | 2nd floor | weekdays, office hours |
| `crisis` – crisis centre | ground floor | 24/7, free, no appointment |

The city itself is not walkable yet; the clinic is the first off-lot venue modelled as a shared place. It is
deliberately data-driven so that later venues (bar, shop, job sites, rougher districts) can follow the same pattern.

## Data and authority

`Clinic` is pure data owned by `HouseholdDynamics.clinic` and saved in `dynamics.clinic` (strict validation: an
invalid or future snapshot is rejected as a whole and the clinic starts empty; saves without the section load as an
empty clinic). Only the authority (offline game or server) changes it. `ClinicHooks` applies effects to characters.

The crisis action `crisis_center` carries the catalogue flag `therapy`, so the server, HUD and `SimAgent` route it
exactly like therapy: the client sends only the action id, the server checks it with
`TherapyHooks.command_block` → `ClinicHooks.command_block`, and the result is applied on the server.
Clinic-specific block codes are prefixed with `crisis_` so they never collide with therapy codes.

## Presence and the waiting room

A character who starts a therapy session, a psychiatrist visit or a crisis-centre visit is registered as present in
the matching wing; they leave when the visit ends. A periodic tick removes any presence (or open crisis visit) that
no longer has a running visit action (interrupted load, disconnect).

When someone arrives, they may notice who is already there: 80 % on the same floor (shared waiting area), 30 %
across floors (corridor, entrance). A pair that has met at the clinic is remembered (`met_pairs`, capped at 512).

* Friends, family and neutral acquaintances: a small relationship bump and a quiet "I am not the only one" moodlet.
* People on bad terms (relationship ≤ −25): an awkward moment. A small stress bump is scaled only by the
  character's **own** fear of stigma (internalised stigma) – the game does not punish seeking help.
* With mental-health topics switched off, the encounter is recorded as a neutral "I ran into X at the polyclinic"
  (a polyclinic also has GPs and dentists).
* Someone who met you at the clinic always reacts supportively when you later tell them you are in therapy.
* Encounters never feed the gossip network.

## Crisis centre

* Available 24/7 without booking, free of charge, adults only, and only when the mental-health topics are enabled.
  A 12-hour cooldown applies after a visit; the refusal text points to the written plan and to people close to the
  character.
* A full visit gives **acute stabilisation**, not a cure: stress and arousal drop, but never below a floor that the
  visit itself cannot cross; support from someone who listens; slightly less hopelessness; a sense of hope.
* The first full visit produces a written plan ("what to do when it gets bad: whom to call, what helps, where to
  go"), shown only in the owner's private HUD lines.
* If the character is not already in a therapy course, they get a **referral**: for 14 days, booking public
  (insurance-covered) therapy has a 3–7 day wait instead of 14–35. Booking consumes the referral.
* Leaving early (less than 40 % of the visit) produces only a small note that one can come back.
* Nothing in the clinic texts describes methods of self-harm, and nothing about the crisis centre can be optimised
  for rewards; it is support, not an off switch.

## AI

An AI character considers the crisis centre only in an **acute** crisis (`ClinicHooks.acute_of` ≥ 0.7: panic or
very high arousal, extreme stress, strong hopelessness, a severe depressive episode, or active psychotic
experiences) and with a real need for help. It decides at most once every three hours. Depression (barrier) and fear
of stigma make it less likely, as does a therapy appointment within 24 hours or an existing crisis plan. Calibration:
in one day of sustained acute crisis roughly three in four characters go (fewer once they have a plan). Characters
who are not in crisis draw no random numbers for this.

## Privacy

Publicly the visit is "Running an errand in town" (`public_label` "Vyřizuje něco ve městě"); nothing is said aloud,
refusals are not spoken aloud either (the player receives the reason privately). Presence, encounters, plans and
referrals live only in server state and in the owner's private detail.

## Tests

`tests/test_clinic.tscn` (96 checks): place and hours, presence and encounters, the pair cap, crisis blocks,
cooldown, leaving early, plan, referral validity and consumption, AI calibration and lazy randomness,
`Therapy.book` with a referral, strict snapshots with 500 fuzzed variants, text sensitivity, and an in-world scene
(server command, neutral public label, effects and floor, cooldown, booking with a referral, waiting-room encounters
for friends, enemies and with topics off, telling someone who met you there, presence during therapy and psychiatrist
visits, cleanup, AI in crisis, save/load including old saves, privacy, performance).

See also [clinic-secret.md](clinic-secret.md): what happens when someone uses a waiting-room encounter against a rival.
