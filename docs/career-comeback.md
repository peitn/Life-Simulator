# Career comeback – getting back to work after a fall

Status: implemented 15 Dec 2026 (evening). Code: `scripts/sim/career_comeback.gd` (pure data and rules, lives in
`HouseholdDynamics.career_comeback`), `scripts/sim/career_comeback_hooks.gd` (effects on characters, called from
`CareerHooks`). Test: `tests/test_career_comeback.tscn` (145 checks).

Being fired or out of work for weeks is not the end of a working life, but the way back is not free. A recruiter sees
the gap in the CV, a fresh dismissal and a criminal record. What helps most is someone who puts in a word for you – and
who then vouches with their own name. Lying in the interview raises the odds, but it can come out during the trial
period. A character who survives the trial period after a fall has a real comeback. Nothing in this system is
certain and nothing is rewarded automatically.

It runs only on the authority (offline game, host, dedicated server). It is on in the windowed game and on a
dedicated server; isolated headless tests opt in with `cfg["career_comeback"] = true` (and need `cfg["careers"]`).

## Setbacks and the gap in the CV

Every adult with a career record gets a comeback record. When they lose their job a **setback** is stored with its
cause – `fired`, `quit`, `burnout_quit`, `probation` (let go during the trial period), `lie_caught` (the interview lie
came out) or `long_gap` (14 days without work) – together with the track and level before the fall and the best level
ever reached.

* **Gap in the CV:** after 7 days without work, each further day lowers the job-search chance by 1 percentage point,
  at most 12.
* **Reputation:** true positive rumours about the character (`GossipNetwork.reputation(...).positive`, mostly the
  `comeback` rumour) add up to 6 points.

The owner's private HUD shows the setback and the gap in words only ("Za sebou: vyhazov", "Životopis: dlouhá díra").

## Asking for a reference (`ask_reference`, `vouch_job`)

An unemployed character can ask for a reference. The **server** picks the voucher: an employed adult with relationship
≥ 15 from the candidate and ≥ 20 towards the candidate (highest sum, ties alphabetical). The client sends no target.

* An **AI voucher** decides immediately. Probability 0.15 + relationship/120 + boss opinion/250, clamped 0.05–0.9.
  A voucher whose boss opinion is below −15 has no standing and never vouches. A voucher who knows about a criminal
  record hesitates (more so when honest).
* A character **owned by another player** is never decided for. They get a private request (HUD line and memory) and
  decide themselves with `vouch_job` ("Přimluvit se"). An unanswered request expires after one day.
* A refused request hurts a little (mood −4, relationship −1). Asking again is possible after 2 days.

A granted reference lasts 5 days and gives +15 points plus a job in the **voucher's track**.

## Lying in the interview (`job_search_lie`)

Only allowed when there is something to hide (fresh dismissal, record, gap in the CV, or a previous lie / failed
trial period). The lie removes the record penalty, the gap penalty and the fresh-dismissal penalty and adds 5 points.
During the first 5 shifts of the trial period each shift carries a risk that it comes out: 5 % base, +8 % with a
criminal record, +4 % after a fresh dismissal (with a record this is about a 50 % chance over the check window). When
it comes out the character is let go at once (setback `lie_caught`, mood −20, stress). Honest characters (honesty
≥ 0.5) feel guilty after starting a job on a lie.

The AI lies only when it is dishonest (honesty < 0.35), has something to hide and is under financial pressure
(≥ 0.4, otherwise a 30 % roll).

## Trial period and comeback

Every job found through job search starts a **trial period** of 10 shifts (a shift counts when at least half of it is
worked). The second warning during the trial period ends it (setback `probation`).

The voucher shares the risk and the gain:

| Event | Voucher |
|---|---|
| warning during trial period | boss −3 |
| let go during trial period / fired | boss −8, relationship to candidate −5, small grievance, "made me look bad" mood |
| the lie came out | boss −10, relationship −8 (in multiplayer, if the voucher belongs to another player: boss only −3, so a lie cannot be used to wreck another player's career) |
| trial period passed | boss +3, relationship +3 both ways (+4 from the candidate), "didn't let me down" mood |

Passing the trial period **after a setback** is a **comeback**: mood +12, stress −8, a memory ("Po tom všem zase stojím
na nohou"), the life chronicle records it as `work_comeback` (resolves the work arc), and each adult household member
who does not dislike the character spreads a true `comeback` rumour with probability 0.6 (the character's own RNG).
With performance ≥ 60 and a level below the best one reached before, the character gets the earlier level back
(`Career.reinstate`, one level, not counted as a promotion contest).

## Multiplayer and server validation

All three actions are `player_only`, `career`, without a target; they pass through `main.career_command_block` →
`CareerHooks.command_block` → `CareerComebackHooks.command_block` and are checked again when the action finishes.
Block codes: `minor`, `busy` (away), `no_record`, `employed`, `has_reference`, `ref_pending`, `ask_cooldown`,
`no_voucher`, `nothing_to_hide`, `no_job`, `no_request`, `cand_employed` (plus Career's own codes for job search).
All data is private; nothing is replicated. Only generic lines are spoken aloud.

## Saving

Save section `dynamics.career_comeback` (version 1). `validate_snapshot` is strict (exact keys, types, ranges, track
from the career catalogue, nobody vouches for themselves, `lied` only during a trial period); an invalid section
rejects the save. `from_dict` is tolerant (sanitises records, drops a future version). An older save without the
section starts with no setbacks. The `Career` snapshot (v1) did not change shape; `Career.job_search` gained two
optional parameters (`bonus`, `ignore_fresh`) and `dismiss`, `reinstate` and `fresh_fired` helpers.

## Known limits

* `vouch_job` answers the oldest pending request; a voucher with several requests cannot pick whom to help.
* A player who is connected but idle can hold a candidate's request for one day.
* NPC colleagues (names inside the career module) never vouch; only world characters do.
* There is no 3D interview or workplace scene; everything happens off the lot as with shifts.
