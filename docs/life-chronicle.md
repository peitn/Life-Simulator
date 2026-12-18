# Life chronicle and character diary

*Added 12 Dec 2026 (rotation (g), emergent stories). Code: `scripts/sim/life_chronicle.gd`,
`scripts/sim/diary_writer.gd`; integration in `scripts/sim/sim_agent.gd`, `scripts/save/game_save.gd`,
`scripts/ui/hud.gd`. Test: `tests/test_life_chronicle.tscn`.*

## What it is

Every character keeps a private **life chronicle** on the authority (offline game or server). It is a narrative
layer: it records what happened to the character and turns it into story arcs, chapters and diary entries. It does
**not** add gameplay effects of its own – stress, relationships, money and so on stay in the subsystems that already
model them – so nothing is counted twice.

## Inputs

- Every memory written through `SimAgent.remember()` (about 120 fixed templates across careers, bills, gambling,
  grey economy, therapy, medication, romance, gossip, coming out, witnesses of low mood, panic …). The text is
  already first person and in the character's grammatical gender.
- Crying (start of a crying episode) and a few completed actions: a beer "for the nerves", online betting, work
  shifts, a therapy session, cash-in-hand jobs, fencing, shoplifting. Actions tagged with a content category
  (addiction) are recorded only when that content is allowed.

## Classification

`LifeChronicle.classify()` maps a memory text to an event kind with an ordered list of regular expressions (first
match wins; verb gender forms are covered). Each kind has a theme (money, love, work, addiction, mind, conflicts,
law, identity, good moments, other), a default weight 0..1, and flags for "resolves an arc" and "good thing".
Sentences about other people are classified from the listener's point of view (e.g. a partner's hidden gambling is a
money betrayal for the listener, not the listener's addiction). The test scans **all** `remember()` templates in the
source tree and fails if any of them would fall into "other" without a reason. Results are cached (texts repeat).

A safety rule classifies anything that looks like self-harm or disordered eating as **sensitive**; sensitive events
are never quoted (see below).

## Beats, milestones, arcs, chapters

- **Beats** – events of the last 14 days `{day, minute, kind, weight, text, sensitive, count}`; the same text on the
  same day only increments the count; at most 24 per day (the lightest are dropped). Secret-related words ("nobody
  knows", "it came out", "behind my back") add weight.
- **Milestones** – beats with weight ≥ 0.7, kept long term (cap 80).
- **Arcs** per theme: *quiet → rising* (accumulated heat ≥ 0.8) *→ crisis* (heat ≥ 2 or a single blow ≥ 0.85)
  *→ resolving* (a resolving event: debt repaid, therapy, reconciliation, new job, self-exclusion …). Heat decays by
  15 % per day.
- **Chapters** – an arc that has been quiet for 5 days closes into a permanent chapter with an ending:
  *resolved*, *faded* (rose but never reached a crisis) or *scar* (a crisis that was never resolved). A scar makes
  later problems of the same theme weigh 30 % more – the past is not erased.

## The diary

The existing coping action *Píše si deník* (journaling) now actually writes an entry when it completes
(`SimAgent.write_diary()` → `DiaryWriter.compose()`): a first-person text built from the day's heaviest beats
("fact. reaction"), lines about ongoing arcs and closed chapters, an opening and a closing. A second entry on the
same day is appended as *Dodatek* (addendum). The style follows the character's private state:

| State | Style |
|---|---|
| panic or high stress | jumps between things, extra worries |
| low mood / anhedonia (only when conditions are enabled) | short and flat, at most two events, often no reflection |
| elevated mood (only when conditions are enabled) | many events, exclamation marks |
| drunk | rambling openings and closings |
| good mood | lighter tone |

The language is raw and may swear, matching the game's tone; profanity is censored only when displayed, according
to the viewing player's setting. Gender is applied through `Grammar.form` (no slash forms). The text is
deterministic (seed from the character name, day and entry number).

**Sensitive content.** Sensitive events are never quoted. When the self-harm / eating-disorder topic is enabled the
diary only says that it was a hard day inside and that the character wants to talk to someone; when the topic is off
it says nothing. Diary lines contain no suicidal content and no numbers about food or weight (checked by the test).
With mental-health topics off, the mind arc and the depression/elevated styles are not used.

## Privacy and multiplayer

The chronicle lives only on the authority. The owner of a character receives a small payload in the private
`net_detail` (`diary`: latest entry, active arcs, last five chapters); other players never receive it, and nothing
from it enters replicated public properties. The client re-sanitises the payload (types, lengths, row counts,
control and bidi characters) before rendering it in the HUD section *Deník* (with a *Celý deník a kapitoly* toggle).
There are no new client commands, so there is nothing new for the server to validate.

## Saving

Save key `chronicle` per character (`LifeChronicle` v2 since 13 Dec 2026 evening: adds `eased` per theme from
[chapter echo](chapter-echo.md); v1 snapshots still load). `validate_snapshot` is strict (exact keys at every level,
integer/float ranges, NaN/INF, text lengths, array caps, known kinds/themes/states/endings, chapter day order); an
invalid snapshot leaves the chronicle empty. Older saves without the key start with an empty chronicle.

## Known limits

- Arcs themselves do not feed back into the simulation; closed chapters do, through [chapter echo](chapter-echo.md)
  (wounds, talking about them, reputation through gossip, a lower weight for a processed scar).
- Classification depends on memory wording; new `remember()` templates must be covered (the test enforces it).
- Only the latest entry is sent to the owner's HUD; older entries stay on the authority and in the save.
