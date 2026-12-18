# Clinic secret: the waiting room as a weapon in rivalry

Added 14 Dec 2026 (rotation (c), relationships). Code: `scripts/sim/clinic_secret.gd` (pure data),
`scripts/sim/clinic_secret_hooks.gd` (effects), actions `out_clinic` and `tell_victim_defend` / `tell_victim_neutral` /
`tell_victim_cold`. Tests: `tests/test_clinic_secret.tscn`, `tests/test_clinic_tell.tscn`.
Updated 15 Dec 2026 (v1.1, after review Grok #710): telling the victim as a player action, damping of repeated
disclosure about the same rival, and no gain for the teller when the listener judges the victim.

## Why

Characters who run into each other at the polyclinic ([clinic.md](clinic.md)) share a private piece of knowledge.
Most people keep it to themselves – partly out of decency, partly because the meeting was **mutual**: whoever tells
others where their rival goes also reveals that they were there themselves. Some rivals do it anyway. The system
models this as a dirty move that tends to come back at the person who makes it. The game never rewards it.

## Who can do it

* Only against a **rival** (`Rivalry`, heat ≥ 0.25) whom the actor actually met at the clinic (`Clinic.met`).
  The victim is chosen by the authority (offline / server), never by the client: the strongest such rival other than
  the listener. Minor rivals and rivals with mental-health topics switched off are skipped.
* Only adults (actor, listener, victim), and only when mental-health topics are allowed for all three.
* Not to a listener who already knows; one disclosure per actor per 12 game hours, and the **same rival** again only
  after 3 game days (`again`).
* Block codes: `self`, `minor`, `content`, `no_rival`, `no_secret`, `already_knows`, `not_now`, `again`, `busy`. The texts
  shown to the player never mention the clinic.

## What happens

**Listener reaction** (`ClinicSecret.listener_p`): condemns the teller ("that's a low blow"), stays uneasy, or
judges the victim (stigma). Condemnation grows with the listener's care value, their own experience of getting help
(therapy, crisis centre, having been at the clinic), their relationship with the victim and dislike of the teller;
judgement grows only with the listener's stigma trait and is cancelled by own experience. Bounds: condemnation is
always at least 20 %, judgement (rare: strong stigma, little care, no own experience) at most 35 %, and the two never sum above 1.

**Self-reveal**: often (35–60 %) the listener works out that the teller must have been there too.

**Victim**: learns about it only if the listener tells them (most likely when the listener condemned the teller and
likes the victim; rarely when the listener judged the victim). Then: shame and stress (scaled by the mental-health
intensity, minimum 0.3), a trust breach and grudge, a relationship drop, and rivalry back towards the teller. If the
listener stood up for them, the victim also gets support and a warmer relationship with that listener. The victim's
HUD shows who is behind it and who told them – not everyone the teller talked to.

**Teller**: feeds their own rivalry; an honest-ish teller feels guilt; being seen through costs them standing with the
listener. When the listener judges the victim instead, the teller still gains nothing: the listener also thinks less of
the person who brings such things (relationship −3, more than the −2 of an uneasy listener). If such a listener later
tells the victim, the victim notices that the listener sided with the stigma (relationship −5, private memory).

## Repeated disclosure about the same rival

Telling on the same person again looks like a campaign. Each previous disclosure by the same teller about the same
victim adds 0.12 to the listener's chance of seeing through the teller (at most 3 times, cap 0.9). The teller's own
rivalry is fed less each time (`SELF_FEED / (1 + n)`), and the AI is less tempted (`p / (1 + n)`). Together with the
3-day gap this keeps the action from becoming a way to farm rivalry.

## Telling the victim

A listener who heard it **from someone** (not a self-reveal guess) can tell the victim who is behind it. This is
mainly the agency a player-controlled listener lacked: the AI never decides this for a player. Three tones:

| Action | Effect on the victim | Effect on the listener |
|---|---|---|
| `tell_victim_defend` | learns who did it (shame, stress, grudge, rivalry back) plus support and a warmer relationship with the listener | thinks less of the teller (−3) |
| `tell_victim_neutral` | learns who did it | – |
| `tell_victim_cold` | learns who did it and that the listener sided with the stigma (−5) | distances themselves from the victim (−2) |

The server checks everything (`ClinicSecretHooks.tell_command_block`): the listener really heard it from a teller who
is still in the game, has not told this victim before, both are adults with mental-health topics allowed, and the
victim is present and awake. Block codes: `self`, `minor`, `content`, `nothing`, `told`, `busy`. No dice roll – the
player decides. The victim gains the knowledge needed to retaliate (`exposed`). If the victim already knew, they also
remember hearing it a second time. Public label "Whispering with X"; spoken lines only say that "someone is saying
things about you". `tell_victim_cold` is a **soft** PvP action judged by the victim's consent level; the other two
tones are not conflicts.

**Mutual hostage**: because the meeting was mutual, the victim can do the same in return (`retaliation` is counted).

## What it never does

* No rumour enters the gossip network – the knowledge stays with the listener. Mental health is still never gossip.
* Seeking help is never punished: therapy, psychiatrist and crisis-centre state of the victim do not change.
* Nothing is said aloud: public lines are generic ("I'll tell you something, but you didn't hear it from me"), and
  the public label is "Whispering with X". The listener's private memory records stigma as an attitude, not a slur.

## AI

At most one consideration per day, and only for a character who met a strong rival (heat ≥ 0.5) at the clinic.
Only very dishonest characters (HEXACO honesty < 0.35; < 0.5 for revenge after being outed themselves) are tempted.
The probability (cap 0.3) is reduced by the character's own fear of stigma ("they saw me there too") and by how
vindictive the victim is. The AI picks a listener who likes the victim and tolerates the teller, never the victim, and
never a character owned by another player.

## Multiplayer

* `out_clinic` is a **harsh** PvP action, judged by the consent level of the **victim** (like slander).
* A listener owned by another player only "hears" it: a private memory, no reaction decided by the AI, no automatic
  report to the victim; that player can tell the victim with one of the `tell_victim_*` actions.
* Strict snapshot `dynamics.clinic_secret` v1 in saves (exact keys, bounded maps, names, times, own RNG state). The
  `told` counter added in v1.1 is optional in older snapshots.
* Known limitation: the list of people who told a victim keeps at most 8 names; in a very large group the oldest
  entry drops out and that listener could tell the same victim again (harmless repetition, no new knowledge).

## Tests

`tests/test_clinic_secret.tscn` (120 checks): block order, listener probabilities (monotonic, bounded, grid sum ≤ 1),
2,000-roll distribution, reporting, "hears only" with identical RNG advance, revenge/mutual hostage, `forget`, AI
probability and daily gate, public lines without disclosure, private HUD lines, strict snapshot with 13 targeted
corruptions and a fuzz, and a real world: server-chosen victim, NetSession command with neutral public label,
cooldown/already-knows, no rumour in the gossip network, victim effects, therapy state unchanged, topics off, minor victim skipped, PvP tier, AI,
save/load (corrupt and older saves), performance.

`tests/test_clinic_tell.tscn` (82 checks): telling-the-victim block order (self-reveal guesses are not passed on,
teller gone, already told), no dice roll, rebuilt record after eviction, limits, damping (listener probability,
1,000 paired rolls first vs second disclosure, AI probability, 3-day gap vs general gap order), snapshot v1 with and
without `told`, and a real world: server validation through NetSession (did not hear it, wrong victim, foreign
action, nonsense targets, minor, topics off, victim away), defend and cold tones with their effects, no leak to
public labels, no rumour, therapy unchanged, judged listener costs the teller standing, decreasing rivalry self-feed,
private lines only for those involved, save/load, performance.

## v1.2 – telling the victim by text (16 Dec 2026, review Grok #716)

- **New action `tell_victim_text`** ("Píše zprávu, kdo za tím stojí"): player-only, target = victim, `remote: true`.
  The listener does not walk to the victim and no conversation starts; publicly it looks like ordinary texting
  ("Píše si na mobilu", `public_id` `text_friend`). Tone = neutral (same effects as `tell_victim_neutral`, plus the
  victim remembers it came by text).
- **Works when the victim is away** (work, pub, therapy): delivered at once. If the victim is **asleep**, the message
  waits in `ClinicSecret.inbox` and `ClinicSecretHooks.tick` delivers it after they wake up.
- Server rules: the writer must be home and awake (`self_busy`), must have contact with the victim (relationship in
  either direction or same lot – `no_contact`), at most `MAX_PENDING_PER_SENDER` = 3 unread messages per writer
  (`pending_cap`), one message per listener–victim pair (`told`). The global inbox is capped at 64; an evicted or
  expired message (TTL 3 days) is counted as `text_lost` and the listener may try again.
- If the victim switches mental-health topics off, their pending messages are dropped (no delayed hit after re-enabling).
- **Snapshot v2** adds `inbox`; v1 snapshots load and migrate to an empty inbox. Validation stays strict (exact keys
  per version, inbox size, names, finite times, writer ≠ victim/listener).
- Explicitly tested now (#716/3, 4, 5): the repeat damping is per teller→victim **across listeners** (a new listener
  within 3 days gets `again`); the out ↔ retaliation loop is bounded (≤ 1 per 3 days per direction, never twice a day);
  the "cold" relationship drops (−5/−2), memories and the inbox survive save/load, and an uninvolved character sees
  nothing before or after loading.
- Test: `tests/test_clinic_text.tscn` (106 checks).
