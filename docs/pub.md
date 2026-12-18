# The pub "U Viaduktu" (city place)

Added 16 Dec 2026 (area (b) – world). Code: `scripts/sim/pub.gd` (pure data, saved as `dynamics.pub` v2; v1 saves are migrated),
`scripts/sim/pub_hooks.gd` (effects on characters), wiring in `main.gd`, `scripts/sim/sim_agent.gd`,
`scripts/net/net_session.gd`, `scripts/ui/hud.gd`, `scripts/save/game_save.gd`. Tests: `tests/test_pub.tscn`, `tests/test_pub_v11.tscn`, `tests/test_pub_determinism.tscn`.

## Why

Drinking used to be only "a beer from the fridge to calm the nerves". A real neighbourhood pub is a place people
go to *for other people* – and where they drink more than they planned, because regulars are at the table, the
landlord pours without asking and "one more" is the cheapest sentence of the night. Going for a soft drink with
friends is equally part of ordinary life. The game neither celebrates nor punishes any of it; it computes the
consequences.

## Place and rules

- **Hours:** 10:00–24:00 daily; after Friday and Saturday until 02:00. New visits are blocked when strictly less than 30 in-game minutes remain before closing; exactly 30 minutes is allowed.
- **Adults only** (18+). Content settings apply (see below).
- **Off-lot visit** like a work shift or a hustle gig. Four player actions (all `player_only`, not interruptible,
  publicly shown only as "Je v hospodě"):

| Action | Mode | What happens |
|---|---|---|
| `pub_visit` | drink | 150 min, the simulation decides how many beers |
| `pub_visit_sober` | sober | 120 min, soft drinks only |
| `pub_round` | round | like drink, plus a round for everyone present and four anonymous regulars |
| `pub_pay_tab` | pay | 30 min, pays off the tab (allowed even while banned) |

- At most two visits per day (paying the tab does not count).

## How many beers

Decided once at arrival (`Pub.drinks_plan`): 1–2 by chance, + up to 3 from alcohol craving/dependence
(`Substances`), +1 for a regular, +1 when someone the character likes is already there; cap 6. "Cutting down"
caps it at 2; addiction topics switched off cap it at 2 and disable every drunk scene. Money limits it too.
Each beer goes through the existing `drink` coping (relief with tolerance and same-day diminishing returns,
blood alcohol, hangover in `MentalState`) and `Substances.on_use` (craving, tolerance, dependence). Nothing is
counted twice and the pub adds no bonus of its own for drinking.

## Money and the tab

Beer 52 Kč, soft drink 45 Kč, paid from the lot budget (ledger kind `pub`). What the budget cannot cover goes
on the tab ("na sekyru"). The landlord only extends credit to someone he knows (5+ visits) up to 600 Kč. A tab
unpaid for 14 days means a ban until it is paid (re-applied every 14 days). A round is never put on the tab:
it is paid only from what is left after the character's own bill.

## Company, recovery and scenes

- Someone the character likes at the same time → shared evening (relationship +2 both ways, social deprivation
  contact `shared`). Only anonymous regulars → superficial contact (`presence`): the pub does not cure loneliness.
- **Soft drinks:** a character with craving/dependence or who is cutting down feels the pull (stress), and
  regulars may mock them when no friend is there. Holding out gives mastery and pride. **The player's choice is
  never overridden**; only an AI character that chose the soft drink itself may give in (`relapse_p`, capped).
- **Regular:** 8 visit days in 30 → belonging ("the landlord pours without asking") and one more beer of
  pressure.
- **Argument at the table:** two characters who dislike each other (relationship ≤ −10) and have both *already*
  had 3+ beers (`drunk_so_far`, not the plan). Verbal only, one scene per departure; others present gossip about
  it (`fight`). Whoever had 5+ beers is thrown out with a 3-day ban. Between two players' characters this
  requires consent on both sides (`pvp_check`, same tier as an insult).
- Being seen drunk (4+ beers) → gossip `drinking` from one witness, rate-limited (see v1.1 below); paying a round → gossip `kind` and
  relationship +3 from everyone present.

## Privacy and network

The server validates every command (`main.pub_command_block`: hours, age, ban, money/tab, daily limit). Others
only see "Je v hospodě" and, while it lasts, "X má zákaz v hospodě U Viaduktu." (no amount, no reason). Tab amount, ban reason, soft-drink streak and craving appear only in the owner's private lines.

## Content settings

- Addiction topics **off**: at most 2 beers, no dependence dynamics, no drunk arguments, throw-outs or relapse.
- **Muted**: half-strength dynamics through `psy.k()`.
- Minors: never served.

## Known limitations

- No 3D pub interior yet (Blender connector unavailable during the run); the visit is off-lot.
- Named regulars from other households (Jarka, Mirek, Vlasta, Radek, Tonda, Helena) were added on 17 Dec 2026 – see
  [pub-regulars.md](pub-regulars.md). The round price still counts four regulars at the table.
- Overlap of two visits is approximated by presence at departure time.

## Seed determinism (16 Dec 2026, review Grok #720/5)

`tests/test_pub_determinism.tscn`: two independently built worlds with the same seed play 14 evenings of AI pub
decisions (`ai_choice` → `begin` → `finished`); decisions, beers, fights, the pub snapshot, relationships, budget and
substance state are identical. A different seed gives a different course. All randomness goes through each
character's seeded RNG.

	## v1.1 (17 Dec 2026, review Grok #722)
	
	- **Closing time with people inside:** `PubHooks.tick` (every 10 in-game minutes) ends every visit still running
	  once the pub is closed (`Pub.closing_names`). The visit finishes as interrupted, so only the share actually drunk
	  counts; there is no argument or throw-out at closing (`Pub.closing_out`, transient, never saved).
	- **Short visits are paid:** a visit under 30 % of its length still pays for (and applies coping/substance effects of)
	  the beers actually drunk. Previously they were silently dropped. It still does not count towards being a regular.
	- **Leaving early:** the player can cancel at any time; drinks, social and fun gains scale with the time spent.
	- **Soft-drink streak:** consecutive successful soft-drink visits reduce the stress of craving and the chance of
	  being mocked (`Pub.sober_ease`: ×(1 − 0.1·streak), floor 0.5). It only lowers the cost of the healthy choice and
	  adds nothing on top, so it cannot be farmed. Any beer at the pub resets the streak.
	- **Drinking gossip cap:** at most one `drinking` gossip per person per 3 days, from one witness (preferably someone
	  who knows them); 4+ beers, or 5+ for someone who is cutting down.
	- **Public ban line:** others see that someone is banned, never the tab amount or the reason.
	- **Snapshot v2** adds `drink_gossip_day` per record; `Pub.migrate` upgrades v1 snapshots before strict validation.
	- Cash vs tab: blood alcohol, hangover and substance state are identical; the only difference is the debt.
	