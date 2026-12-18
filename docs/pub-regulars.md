# Pub regulars – people from other households of Podviaduktí

Added 17 Dec 2026 (evening, areas (d)/(c)). Code: `scripts/sim/pub_regulars.gd` (pure data, saved as
`dynamics.pub_regulars` v1), `scripts/sim/pub_regulars_hooks.gd` (effects on characters), wiring in
`scripts/sim/pub_hooks.gd`, `scripts/sim/pub.gd` (AI pull), `scripts/sim/household_dynamics.gd`,
`scripts/save/game_save.gd`. Test: `tests/test_pub_regulars.tscn` (102 checks).

## Why

Until now the pub "U Viaduktu" (see [pub.md](pub.md)) only had "four anonymous regulars". People do not go to a
neighbourhood pub for a building; they go for particular people, who have their own lives, debts and ways of talking.
Six named adults from *other* households of the district now sit there on their own schedule. This is the first
piece of the city that exists outside the player's lot.

## The cast

| Id | Name (age) | When | Role in play |
|---|---|---|---|
| `jarka` | Jarmila "Jarka" Pokorná (54) | Mon–Sat 17–21, 70 % | Six years sober, comes for the company. With her at the table nobody mocks a soft drink and craving stress is halved. Once, to someone she knows who got drunk, she says this is exactly how she started. |
| `mirek` | Miroslav "Mirek" Hájek (44) | daily 16–24, 80 % | Mover who talks about slot machines like a second job. Asks people he knows for a loan (300–800 Kč). Pays back… sometimes; after 21 days it is written off. |
| `vlasta` | Vlasta Krejčí (68) | Mon–Sat 14–20, 75 % | Widow by the window who knows everything. What she sees (someone drunk, an argument) the whole district knows for three days – except about people she likes. |
| `radek` | Radek Šimon (39) | Tue/Thu/Sat 19–23, 60 % | Former soldier, says little, hates shouting. Sits quietly with someone he trusts when they are struggling; once, when he trusts them, says that therapy was the one thing that helped him. |
| `tonda` | Antonín "Tonda" Kříž (31) | Thu–Sat 19–02, 70 % | Loud and funny until he has had too much. Mocks soft drinks, can get into a verbal argument with a drunk character (both get a 3-day ban). A round makes him a friend. |
| `helena` | Helena Marková (47) | Fri/Sat 18–23, 65 % | Czech teacher a year after a divorce. Black humour; listens when someone she knows is having a bad time; once tells her own story. |

None of them is a villain or a walking diagnosis: each has good and bad sides and remembers how they were treated.

## Mechanics

- **Presence is deterministic.** `present_at(id, t)` = schedule (weekday, hours; after midnight counts as the previous
  evening), pub opening hours, NPC ban, and `det_roll(world_seed, id, day) < p`, where `det_roll` is FNV-1a + MurmurHash3
  fmix32. No character RNG is consumed. `world_seed` is derived once from the household's names and per-character seeds
  and then saved. A visit sees everyone present at any 30-minute sample of `[arrival, departure]`.
- **Bonds** per character × regular: familiarity 0–100 (+6 per talk × share of the evening, at least +1),
  regard −100..100, loan, flags. At the end of a counted visit (≥ 30 %), the character talks to one regular chosen by
  weight (familiarity + 10); regulars with regard ≤ −40 avoid them. The regard change comes from personality fit
  (`PubRegulars.compat`, e.g. Tonda × hot-tempered = friction, Radek × loner/anxious = fit) plus noise −2..+2.
- **Real contact outside the household.** A *known* regular (familiarity ≥ 30, regard ≥ 20) counts as a shared
  contact for social deprivation and gives +6 social; strangers give nothing extra (the pub v1 "presence" contact
  still applies).
- **Loans (Mirek).** Asks at most every 7 days, only people he knows (familiarity ≥ 25) and only when no loan is open.
  The decision comes from regard, warm/cold traits and money: nobody lends if they would keep less than twice the
  amount (`funds < 3 × amount`). Money goes through the lot budget (ledger kind `pub_loan`). Repayment: never in the
  first 2 days, then 12 % per day (deterministic), written off after 21 days (regard −15). Roughly 3 of 4 loans come
  back.
- **District talk (Vlasta).** Kinds `drunk` (4+ beers) and `fight`, max 32 entries, 3-day lifetime, deduplicated. Shown to
  everyone else as "V Podviaduktí se povídá, že se Jana v hospodě pěkně zřídila." – never to the subject, never about
  friends of Vlasta (familiarity ≥ 40, regard ≥ 30).
- **Tonda.** Only with addiction topics on, not at closing time, from 3 beers; with neutral regard only a hot-tempered
  character (weight ≥ 0.5). Probability capped at 0.6. Verbal only; Tonda is banned 3 days, the character too if they
  had 5+ beers. Radek's regard drops after any shouting.
- **AI.** A character with a friend among the regulars who is there right now is 8 percentage points more likely to go
  to the pub in the evening ("I'm going to see Jarka").

## Content rules

- Addiction topics off (`k = 0`): no district talk about drinking, no Tonda argument, Jarka's mirror line never fires,
  Mirek gives "rent" as his reason instead of slot machines. Social bonds still work.
- Nothing rewards drinking: Jarka's support only lowers the cost of *not* drinking; Tonda's jokes give fun regardless of
  the glass; a round's goodwill is paid for with real money (as in pub v1).
- Radek's quiet company is his choice (only with regard ≥ 15) and mutual; his story is about getting help, without
  details of what happened.
- All regulars are adults; minors are never served (pub v1).

## Privacy and network

Everything runs on the authority (offline / server); there is no new client command. Private, owner-only HUD lines:
"Štamgasti U Viaduktu: Jarka (kamarádka), Mirek (nemusíme se)." and "Mirek mi dluží 600 Kč (už 3 dny)." Public lines:
district talk about other characters and "Tonda má zákaz v hospodě U Viaduktu." (the pub is a public place).

## Save format

`dynamics.pub_regulars` = `{version: 1, seed, bonds: {name: {id: {fam, regard, last_day, loan, loan_day, ask_day,
flags}}}, npc: {id: {ban_until}} (exactly six), talk: [{name, kind, day}] (≤ 32), stats}`. Strict validation: exact
keys, integer ranges, known ids and kinds, name length 1–64, ≤ 256 people. An invalid section rejects the whole save
(`bad_pub_regulars`); `from_dict` of an invalid snapshot resets to a clean state. Older saves without the section load
with nobody known. The `active` switch (tests only) is not saved.

## Known limitations

- The regulars are abstract (no 3D figures yet – the pub interior waits for the Blender connector).
- Regulars do not visit the lot, and their own lives outside the pub are not simulated.
- The player does not choose whether to lend to Mirek; the off-lot evening is simulated from personality and money,
  like the number of beers.
