# Chapter echo – the past keeps coming back

Status: implemented 13 Dec 2026 (evening). Code: `scripts/sim/chapter_echo.gd` (pure data),
`scripts/sim/chapter_echo_hooks.gd` (effects), test `tests/test_chapter_echo.tscn`.

The [life chronicle](life-chronicle.md) turns what a character lives through into arcs and closed chapters
(resolved / faded / scar). Chapter echo is the step where closed chapters feed back into the world instead of only
being written down. It runs only on the authority (offline game, host or dedicated server).

## What happens when a chapter closes

`SimAgent._on_day_changed` passes the chapters closed that day to `main.echo_chapters_closed` →
`ChapterEchoHooks.on_closed`.

- **Scar** (a crisis that ended without a resolution): a *wound* is stored for the character `{theme, days, eased,
  offers, talked, knowers}`. Each adult in the household knew about it with probability 0.85 (the character's own
  random generator is saved, so loading continues identically). Minors never become witnesses.
- **Resolved crisis**: no wound; witnesses (probability 0.6) may spread a positive "comeback" story.
- **Faded** chapters and resolved chapters that never reached a crisis have no echo.

## Reputation through gossip

Witnesses carry the story into the existing [gossip network](relationships.md) as a true rumour (never fabricated):
`past_money`, `past_love` (news, does not change opinions), `past_work`, `past_addiction`, `past_conflict`, `past_law`,
and the positive `comeback`. Mental-health and identity chapters are **never** gossip: what others see of someone's
mental state is handled by `SeenStruggle`, identity by `Disclosure`. The addiction story exists only with the
addiction topics enabled and is spoken aloud without any detail.

A close witness (relationship ≥ 30) keeps a private memory ("I know what X went through"), only for themes allowed by
the content settings.

## Talking about it

Two player actions (also chosen by the AI at most once a day):

- **Offer to talk** (`offer_talk`) – someone who knows about the wound offers to talk. The subject accepts with a
  probability based on the relationship, extraversion, the depression barrier and, for mind/addiction themes, the
  fear of stigma (0.05–0.9, never certain). At most 3 offers per wound and one offer per pair every 2 days; after that
  it is up to the subject. A declined offer is not punished; from a close person it still feels like being noticed.
- **Talk about what happened** (`talk_past`) – the character opens up about their own wound to anyone. Only the
  character can open the identity theme.

The listener's quality depends on their relationship to the speaker, their care value and, for mind/addiction themes,
their stigma. A good talk gives relief (less stress, social support, relationship +3/+2, a short good moodlet) and
*processes* the wound (`eased` += 0.34 × quality; the same listener again gives half). A listener who brushes it off
(quality < 0.3) hurts: relationship −2, a sad moodlet, a "brushed off" memory, and almost no processing.

Processing changes the chronicle: `LifeChronicle` v2 stores `eased` per theme and the weight of a returning problem
in that theme falls from ×1.3 to ×1.1 at full processing – never to ×1.0, because the past is not erased.

In multiplayer, a character owned by another player is never answered by the AI: an offer to them becomes a private
note (no mood effect without their own decision), and as a listener they "hear" with a neutral quality.

## Privacy

Spoken lines are generic ("Do you want to talk about it sometime? About what happened."); the public action label is
"Mluví od srdce / Naslouchá / Nabízí rozhovor". The theme appears only in the owner's private HUD lines
("Scar – money (day 3–8): I talked about it with Jana. It is a bit lighter.") and in private memories.

## Server validation

Clients send only `{action, target}`. `NetSession` rejects echo actions unless `echo_command_block` returns "":
adults only, an actual unprocessed wound (one the offerer knows about for `offer_talk`), allowed theme, offer cap and
cooldown, target present and awake.

## Saving

Save section `dynamics.chapter_echo` (version 1, strict validation: exact keys, types, ranges, name lengths ≤ 64,
lists ≤ 12, `eased` 0..1, the random state as a string). An invalid section rejects the save; an older save without the
section starts clean. The chronicle snapshot is now version 2 (`eased`); version 1 snapshots load with nothing
processed.

## Loneliness fix in the planner (same run)

The open finding from 13 Dec (critical "company" need in two seeds of the 16×14-day household soak) came from
characters in a hostile household with no successful contact for days. Below a social need of 25, safe *remote*
contact (texting a friend, tag `solo`) gets a bounded pull (×2.2 → ×1.0); conversations at home are deliberately not
boosted, because that turned one seed into a cold war. Loneliness also no longer grows during sleep (`social` decay
0 while sleeping instead of 0.15).

## Known limits

- ~~The comeback reputation does not yet affect careers~~ (15 Dec 2026: positive reputation adds up to 6 points to
  job search, see [career-comeback.md](career-comeback.md)); landlords still ignore it.
- ~~A brushed-off talk does not yet teach the character to stay silent next time.~~ Done 14 Dec 2026 (evening):
  see [learned-silence.md](learned-silence.md). A brushed-off talk now also records a small grievance, so the listener
  can apologise.
- The AI considers only the first close candidate for an offer per day.
