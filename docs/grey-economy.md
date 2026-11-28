# Grey economy and petty crime (K2)

Status: implemented 27 Nov 2026 (`scripts/sim/hustle.gd`, `scripts/sim/hustle_hooks.gd`, `tests/test_hustle.tscn`).

When money runs out, people find other ways to get it. The grey economy gives adult characters three
off-the-books "gigs". The game neither forbids nor rewards them: the money is real but small and
uncertain, risk grows with every gig, getting caught has lasting consequences, and secret money can be
found out at home. There are no instructions or "tips" – a gig is an abstract action with an outcome.

## Gigs

| Gig | Action | When (start hour) | Time away | Earnings | Risk |
|---|---|---|---|---|---|
| Cash-in-hand job | `hustle_cash_job` | 7–15 | 4 h | 550–950 kr | Only a benefits check if the character is on unemployment benefit |
| Fencing stolen goods | `hustle_fence` | 10–21 | 2 h | 500–1700 kr (less when police attention is high) | Police |
| Shoplifting | `hustle_shoplift` | 8–20 | 1 h | 120–380 kr | Police (highest base risk) |

* A character leaves the lot for a gig the same way as for a work shift (`away`), so walls and locked
  doors can prevent leaving and the character is not at home while away.
* At most one gig per day; adults (18+) only. A workday spent on a gig instead of a shift counts as an
  absence in the career system.
* A gig only counts if the character stayed away for at least half of its duration.

## Risk and consequences

* **Police attention** (`heat`, 0..1) rises with every criminal gig and falls by 0.035 a day.
  Catch chance = (base + 0.35 × heat), reduced by experience by at most 30 %, capped at 0.6.
* **Caught:** no earnings, a fine (shoplifting 1 200 kr, fencing 3 000 kr), shame and stress. Fencing
  always creates a criminal record; shoplifting only on the second offence within 30 days. Police
  attention jumps up.
* **Fines** are paid from the household budget; what the budget cannot cover becomes a `fine` bill in
  `HouseholdBills` (due in 14 days, late fee, and a bailiff 28 days after the due date, like rent).
* **Benefits check:** a cash-in-hand job while receiving unemployment benefit has a 12 % chance of being
  discovered: the benefit is revoked immediately (`HouseholdBills.revoke_benefits`, a new claim only
  after twice the usual cooldown) and a 2 500 kr fine is issued. No criminal record.
* **Criminal record:** each record lowers the chance of finding a legal job (`Career.job_search`
  `record_penalty`, 7 percentage points per record, at most 20). Records never disappear.
* **Letter home:** when a character is caught, adults at home learn about it (relationship and grudge
  hit, partners more, a cold-war argument with a partner), and any secret income is exposed with it.

### Risk versus earnings (no experience)

| Police attention | Fencing: catch chance | Fencing: earnings | Shoplifting: catch chance | Shoplifting: earnings |
|---|---|---|---|---|
| 0.0 | 0.05 | 500–1700 kr | 0.12 | 120–380 kr |
| 0.3 | 0.15 | 455–1547 kr | 0.22 | 120–380 kr |
| 0.7 | 0.29 | 395–1343 kr | 0.36 | 120–380 kr |

Experience lowers the catch chance by up to 30 % after 12 gigs; it never removes it. A cash-in-hand job pays less than a shift at the higher career levels (1 450–2 200 kr).

## Secret income, confession and quitting

* Money from criminal gigs goes into the household budget, but where it came from stays a secret.
  Every evening (from 18:00) there is a chance that an adult who is at home and awake notices
  (4 % + 12 % × secret income / weekly household cost, at most 30 %).
* `confess_hustle` needs a listener (the partner, or any adult at home and awake when there is no
  partner). It hurts relationships less than being found out.
* `go_straight` is a 14-day pledge. A gig during the pledge is a relapse with shame – and a new pledge is
  always possible afterwards.
* Honest characters feel guilt and stress after a criminal gig; dishonest or impulsive characters get a
  short adrenaline mood. Listeners react according to their own honesty (0.5×–1.5×).

## AI

The AI decides at most once per day, inside a 10:00–15:00 window when all gigs are open. Without
financial pressure (overdue bills, an empty budget, or bill strain > 0.35) it never hustles. Under
pressure, honest characters only take cash-in-hand jobs (and not on a day with a shift); dishonest and
impulsive characters sometimes steal or fence. A pledge strongly suppresses crime. Honest characters
with a secret sometimes confess; characters who were caught or are well known to the police sometimes
decide to quit. Records with no history are pruned every evening so the 256-person cap never fills up
in long multiplayer sessions.

## Multiplayer and save

* The server is authoritative: `NetSession` rejects every gig, confession or pledge through
  `main.hustle_command_block` (age, opening hours, daily limit, nothing to confess, already pledged,
  grey economy disabled when household bills are off). The gig is validated again when the character
  actually leaves the lot.
* All data is private: nothing is replicated; the owner sees number-free HUD lines (police attention,
  criminal record, secret income, pledge).
* Save section `dynamics.hustle` (version 1) with a strict `validate_snapshot` (exact keys, types,
  ranges, name rules) and a tolerant `from_dict` (sanitises, drops future versions; an old save without
  the section means nobody ever hustled).

## Not yet

* Bigger illegal careers (dealing networks, organised theft) and police investigations.
* Actual eviction and a gambling venue / pawn shop in the city.

## Gossip (28 November 2026)

Whoever finds out about hidden gig money becomes the witness of a true `dirty_money` rumour; a police letter creates a `police` rumour for everyone at home. A confession creates none. A rumour that reaches someone at home can expose hidden income immediately. See [relationships.md](relationships.md#money-secret-gossip-28-november-2026).
