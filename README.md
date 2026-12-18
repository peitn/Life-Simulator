# Life Simulator

> **Working title.** The final name is still undecided.

Life Simulator is a realistic, **adult** life simulation with multiplayer, built in **Godot 4.7** (Forward+).
It is not a family-friendly dollhouse. Characters live a raw, believable life: arguments and break-ups,
debt, addiction with real consequences, petty crime, morally grey choices, illness, dark humour and swearing.
Intimacy happens only by implication (fade-to-black). Nothing involving minors appears in adult themes.

Its defining system is a **deep, carefully handled model of mental health**, inspired by *Hellblade*,
*Celeste* and *Disco Elysium*. It covers stress, a three-component anxiety model with panic attacks,
depression built on separate *wanting*, *liking* and *vigour*, intrusive thoughts and coping strategies
with trade-offs. Every sensitive theme can be muted or switched off, and crisis resources are always one
click away.

> ⚠️ **Content warning.** The game depicts mental illness, addiction, conflict and other difficult themes.
> If you are struggling, please reach out: **116 123** (Czech Republic, free, non-stop) or
> **[findahelpline.com](https://findahelpline.com)** (international).

---

## Status

- **17 Dec 2026 (evening):** pub regulars (`scripts/sim/pub_regulars.gd`, `scripts/sim/pub_regulars_hooks.gd`,
  `tests/test_pub_regulars.tscn` 102/102): six named people from other households of the district sit in the pub on
  their own schedule – a sober regular who makes a soft drink easier, a borrower who pays back only sometimes, a gossip
  whose talk the whole district hears, a quiet former soldier, a provocateur and a divorced teacher with black humour.
  Known regulars are real social contact outside the household. See [docs/pub-regulars.md](docs/pub-regulars.md).
- **16–17 Dec 2026:** the pub "U Viaduktu" as a city place with tab, bans, regulars and soft drinks (see
  [docs/pub.md](docs/pub.md)).
- **15 Dec 2026 (evening):** career comeback (`tests/test_career_comeback.tscn` 145/145): gap in the CV, references
  with a voucher who shares the risk, lying in the interview, trial period and comeback. See
  [docs/career-comeback.md](docs/career-comeback.md).
- **15 Dec 2026 (morning):** clinic secret v1.1 (`tests/test_clinic_tell.tscn` 82/82, `tests/test_clinic_secret.tscn`
  137/137): a listener – including a player-controlled one – can tell the victim who is behind it, in one of three
  tones (stand up for them / matter-of-fact / with distance); the server checks that the listener really heard it and
  has not told them yet. Repeatedly outing the same rival is damped (3-day gap, listeners see through it more often,
  less rivalry self-feed, less AI temptation), and a listener who judges the victim still thinks less of the teller.
  See [docs/clinic-secret.md](docs/clinic-secret.md).
- **14 Dec 2026 (evening):** learned silence (`scripts/sim/learned_silence.gd`, `scripts/sim/learned_silence_hooks.gd`,
  `tests/test_learned_silence.tscn` 103/103): a character who was brushed off when opening up (a talk about a past
  wound, or confiding) learns to keep quiet – towards that person, about that theme and, after several people, in
  general ("nobody cares anyway"). The AI opens up and accepts offers to talk less; after repeated brush-offs the
  player can no longer start that talk with that person (checked by the server). Ways out stay open: being heard by
  someone, an apology, an offer from that person, therapy and time. Professional help is never dampened. See
  [docs/learned-silence.md](docs/learned-silence.md).
- **14 Dec 2026 (morning):** clinic secret (`scripts/sim/clinic_secret.gd`, `scripts/sim/clinic_secret_hooks.gd`,
  `tests/test_clinic_secret.tscn` 120/120): a character can tell someone that their rival goes to the polyclinic – a
  dirty move that tends to backfire. The meeting was mutual (the rival saw them there too), listeners mostly condemn
  the teller, the victim learns only if someone tells them and can retaliate; no gossip-network rumour, nothing said
  aloud, and seeking help is never punished. Harsh PvP action judged by the victim's consent. See
  [docs/clinic-secret.md](docs/clinic-secret.md).
- **13 Dec 2026 (evening):** chapter echo (`scripts/sim/chapter_echo.gd`, `scripts/sim/chapter_echo_hooks.gd`,
  `tests/test_chapter_echo.tscn` 141/141): closed life chapters come back – a scar the household knows about, offers
  to talk and talking about what happened (relief and slow processing, or being brushed off), and reputation through
  true gossip (never about mental health or identity). The planner now prefers texting a friend when a character is
  lonely in a hostile household. See [docs/chapter-echo.md](docs/chapter-echo.md).
- **13 Dec 2026 (morning):** the polyclinic as a place in the city (`scripts/sim/clinic.gd`,
  `scripts/sim/clinic_hooks.gd`, `tests/test_clinic.tscn` 96/96): therapy and psychiatrist visits now happen in a
  shared building with a waiting room where characters can run into each other (a quiet "I am not the only one", or an
  awkward moment with someone they dislike), and a 24/7 crisis centre without appointment: acute stabilisation (not a
  cure), a written plan for bad moments and a referral that shortens the public waiting list for therapy. The AI goes
  only in an acute crisis; nothing about it is public or spoken aloud. See [docs/clinic.md](docs/clinic.md).
- **12 Dec 2026 (evening):** own places and habits (`scripts/sim/territory.gd`, `scripts/sim/territory_hooks.gd`,
  `tests/test_territory.tscn` 110/110): characters grow attached to the bed and sofa spot they actually use; the
  clear favourite becomes "my bed" (shared with a partner). The AI prefers its own place, sleeps a little worse
  elsewhere, and owners react when someone else lies in their bed (seen, found out later, or displaced) – with
  understanding when the other person had nowhere else to go. Sleeping on the sofa night after night without a bed of
  one's own hurts. Also: clock speed changes in multiplayer are now sent reliably with an epoch (fixes the flaky
  pause test). See [docs/territory.md](docs/territory.md).
- **12 Dec 2026 (morning):** life chronicle and character diary (`scripts/sim/life_chronicle.gd`,
  `scripts/sim/diary_writer.gd`, `tests/test_life_chronicle.tscn` 101/101): every memory becomes a beat in the
  character's private chronicle; beats build story arcs per theme (money, love, work, addiction, mind, conflicts, law,
  identity) that rise, peak and close into permanent chapters (resolved / faded / scar). The journaling action now
  writes a real first-person diary entry whose style follows the character's state; sensitive topics are never quoted.
  HUD section *Deník*, owner-only in multiplayer, saved with the game. See [docs/life-chronicle.md](docs/life-chronicle.md).
- **11 Dec 2026 (evening):** psychological sound (`scripts/audio/psyche_sound.gd`, `tests/test_psyche_sound.tscn`
  91/91): the world sounds the way the own character feels – muffled and distant in depression (flat music with
  anhedonia), harsh with a fast breath in rising anxiety, closed in with a quiet ringing during panic, smeared when
  drunk. New Inner bus for heartbeat, breath and ringing; setting *Zvuk podle psychiky* (Full / Soft / Off).
- **11 Dec 2026 (morning):** cinematic perception (`scripts/world/psyche_cinema.gd`, `tests/test_psyche_cinema.tscn`
  73/73): a subtle film pass under the HUD and a camera that follows the own character's private state – heavy
  and lagging in depression, slightly shaky in anxiety, restless (never faster) in elevated mood, swaying when
  drunk. New settings: *Film look* and the accessibility option *Reduce camera motion*. Verified headless; a visual
  check in a real window is still open. See [docs/mental-health.md](docs/mental-health.md#cinematic-perception-psychecinema-11-december-2026).

- **10 Dec 2026 (evening):** housemates now notice someone's low mood from behaviour only (bed during the day,
  neglected hygiene, crying, withdrawal, a downcast face) and react with support, support that gets brushed off,
  dismissal or avoidance; dismissal teaches the character to mask, which hides the signs and costs energy
  (`tests/test_seen_struggle.tscn` 112/112). See [docs/mental-health.md](docs/mental-health.md).

- **10 Dec 2026 (morning):** "prejudice about identity" content setting (`tests/test_prejudice_setting.tscn` 87/87): players can choose how the surroundings react to coming out – *full* (rejection and outing are possible), *muted* (no rejection, at most "I need time", which always ends in acceptance) or *off* (acceptance, no outing, hiding is no strain). It changes only reactions, never which identities exist. In multiplayer the server's setting applies and is shown in the server rules (v2). See [docs/relationships.md](docs/relationships.md#prejudice-about-identity-content-setting-10-december-2026).
- **9 Dec 2026 (evening):** NPC proposals to players (`scripts/net/net_session.gd`, `tests/test_proposals.tscn` 211/211): in multiplayer, characters that no player controls can now ask a player's character out, flirt with it, propose a secret date or offer to bury the hatchet through the same proposal dialog players use. The player answers; the AI never answers on a human's behalf (before, an NPC reconciliation got an automatic "not now"). Limits keep it from becoming pestering: one waiting NPC proposal per character, 180 s between NPC proposals to a character, six game hours between one NPC's proposals of the same kind, and *refuse and block* per NPC.
- **9 Dec 2026 (morning):** floors and wall finishes B5d (`scripts/world/surface_finish.gd`, `scripts/world/finish_visual.gd`, `tests/test_surface_finish.tscn` 117/117): five floors and six wall finishes bought for a whole room in buy mode (key F), priced per m² by the server; each finish adds appeal to its own room, dark walls swallow lamp light, and carpet or paper wallpaper in a wet bathroom goes damp and then mouldy (stripping is free, replacing costs money). Save format v5 with migration from v4; finishes replicate in the public lot snapshot. See [docs/world-building.md](docs/world-building.md#floors-and-wall-finishes-b5d-9-dec-2026).
- **8 Dec 2026 (evening):** "who knows what" – coming out as an optional process (`scripts/sim/disclosure.gd`, `scripts/sim/disclosure_hooks.gd`, `tests/test_disclosure.tscn` 105/105): a character whose orientation or non-binary gender identity is not known to everyone can tell a housemate (*Tell who I am: X*), or the AI does so itself when it trusts someone and expects no rejection. Close people almost always accept – with joy and relief for both; some need time and usually come round; rejection needs a combination of firm traditional views, stigma and a weak relationship and can soften over weeks. Someone who knows may pass it on without consent, which the character experiences as a betrayal. Hiding from loved ones at home is a mild, lasting strain. Facets come only from identity (never body, name or voice); the graph is private to its owner and publicly the action is only "Confiding: X". See [docs/relationships.md](docs/relationships.md#who-knows-what-coming-out-8-december-2026).
- **4 Dec 2026 (morning):** proposals between players (`scripts/net/proposal_policy.gd`, `tests/test_proposals.tscn` 165/165): asking another player's character out, flirting, proposing a secret date or burying the hatchet now waits for that player's own answer instead of being rejected — yes / not yet / no, reciprocate / brush off / *this makes me uncomfortable*, accept / refuse, or refuse and block further proposals. The answer replaces the AI's roll; silence is not a refusal; the target may get a private hint (no attraction, this would be cheating); limits stop pestering.
- **3 Dec 2026 (evening):** player-vs-player consent and visible server rules (`scripts/net/server_rules.gd`, `tests/test_pvp_consent.tscn` 122/122): every player chooses which deliberate conflicts their character accepts from other players (none / mild / full), the host sets a cap, and the effective level is the lowest of the three — a protected player cannot attack either. Slander is judged by its victim, a recent attacker waits 90 s before raising protection, and the AI of players' characters respects it too. On joining, clients receive the server's content rules with an honest note on what their own settings still control.
- **3 Dec 2026 (morning):** trauma and triggers (`scripts/sim/trauma_memory.gd`, `tests/test_trauma_memory.tscn` 107/107): the difficult experiences from the character creator now echo in play — arguments, insults, bangs, debt letters or a specific person can bring a wave of tension and an intrusive memory without detail, bad dreams and avoidance; breathing, confiding, journaling, professional help and safe exposure help, and recovery is always possible. Private, deterministic, respects the content settings.
- **2 Dec 2026 (evening):** wall cutaway B5a (`scripts/world/wall_cutaway.gd`, `tests/test_wall_cutaway.tscn` 124/124): walls between the camera and the selected character drop to half a metre with a dark cut on top, smoothly and without flicker; modes *Cut near character* / *Lowered* / *Full* on key C or in Settings. Purely visual and per player — collision, the lot and multiplayer are unchanged. The house walls are now full height. Render inspection is still open.
- **2 Dec 2026 (morning):** character creator C8b – main-menu polish (`scripts/ui/main_menu.gd`, `tests/test_main_menu_c8b.tscn` 87/87): the menu follows the UI scale setting live, has an explicit keyboard/gamepad focus graph (tested with real input events), can open the last own character in the creator (*Edit character…*, offline or online, respecting content settings), builds hair and clothing in worker threads and waits for the preview before confirming; a server with mental-health topics off now tells the joining player that predispositions and traumas are not used there. With C8b the character creator is functionally complete; render inspection of the menu and creator still needs a windowed run.
- **1 Dec 2026 (morning):** character creator C7c (`scripts/character/identity_speech.gd`, `scripts/sim/aspiration_goals.gd`, `scripts/ui/name_field.gd`, `tests/test_identity_aspiration.tscn` 85/85): characters address each other by name in arguments, apologies, support and romance — by nickname only when they are close — with endings and pronouns in the listener's grammatical gender; the creator explains invalid names live and offers a cleaned suggestion; life aspirations now steer the AI within 0.8–1.4 (never towards alcohol, gambling or other harm, never away from seeking help) and give a daily *living by my values* moodlet. See [docs/character-creator.md](docs/character-creator.md).
- **30 Nov 2026 (evening):** clothing in play (`scripts/sim/outfit_situation.gd`, `tests/test_outfit_situation.tscn`): characters change into sleepwear for bed, sportswear for exercise and work clothes for a shift, and back to their default outfit during the day; the player can change clothes manually (`dress_*` commands); on a bad depressive morning a character may stay in pyjamas (never with mental-health topics off). Only the outfit category is replicated (`net_outfit`). See [docs/character-creator.md](docs/character-creator.md#clothing-in-play-c5-fin-30-nov-2026).
- **30 Nov 2026 (morning):** character creator — random character with group/field locks, neutral body and face-outline presets, templates as files or share codes (`scripts/character/character_presets.gd`, `scripts/ui/character_toolbox.gd`, `tests/test_character_toolbox.tscn` 79/79). Look-only templates by default; the private mental-health group is never randomised and is shared only on explicit opt-in.
- **29 Nov 2026 (evening):** character creator — preview stage (`scripts/ui/preview_stage.gd`, `tests/test_character_preview_stage.tscn` 126/126): light presets Studio / Day / Night / Interior, poses (still, breathing idle, walk in place, phone, reading), smooth zoom from full body to face, yaw slider and mouse drag, and per-group budgets for applying a slider change (medians ~1–2 ms). The preview never changes the character draft; a first-time hairstyle build runs in a worker in the game while the preview says it is preparing.
- **29 Nov 2026 (morning):** character creator — editor shell (`scripts/ui/editor_shell.gd`, `tests/test_editor_shell.tscn` 84/84): the creator and the owner editor now use tabs Body / Face / Skin / Hair / Clothing / Identity / Personality / Story with the 3D preview always visible, a basic / advanced mode, tab switching from the keyboard (Ctrl+Tab, Ctrl+PgUp/PgDn) and gamepad (L1/R1), 5 % slider steps from arrows / D-pad, a UI scale of 0.8–1.6 (editor and Settings) and a layout that fits a 320 px window.
- **28 Nov 2026 (evening):** character creator — personality and story section (`scripts/ui/story_editor.gd`, `scripts/character/story_effects.gd`, `tests/test_story_editor.tscn` 106/106): distinct traits with a point budget and conflicts kept in sync with the continuous sliders, aspirations, family, childhood, past jobs (starting career), hometown and backstory, optional hard experiences only when mental-health topics are on, and an honest “what it does” explanation for every choice. Character creation is the current priority; the remaining runs are listed in [docs/roadmap.md](docs/roadmap.md). See [docs/character-creator.md](docs/character-creator.md).
- **28 Nov 2026 (morning):** money-secret gossip (`tests/test_money_gossip.tscn` 53/53): discovered gambling losses, hidden gig income and police letters become true rumours told by those who found out (gambling only with the addiction topic on, no detail said aloud); confessions create none; a rumour reaching someone at home can expose a still-hidden secret.
- **27 Nov 2026 (evening):** adaptive household music "Tíha" (`scripts/sim/score_snapshot.gd`, `scripts/audio/household_score.gd`, `tests/test_household_score.tscn` 114/114): five synchronised loops (bed, money, conflict, low mood, secret) mixed from a private household-pressure snapshot of your own character (overdue bills, cold war, depression or low mood, carried secrets); entry and exit with hysteresis, smooth fades, a settings toggle. Letters home and leaving / returning have their own sounds. The stems in the repository are a fallback rendered by the project's synthesiser in the same composition; the Audio Engine renders could not be transferred in this run (HTTP 429).
- **23 Nov 2026 (evening):** slander across players (`scripts/net/slander_policy.gd`, `tests/test_slander_cross_player.tscn` 97/97): if a slander reaches another player's character, its owner decides whether to believe it, dismiss it or tell the victim (default after 12 game hours: half in doubt); at most 3 slanders a day about a player's character; server-validated verdicts, owner-only delivery.
- **21 Nov 2026 (evening):** rivalry, slander and manipulation defense (`scripts/sim/rivalry.gd`, `tests/test_rivalry.tscn` 152/152): directed rivalries (love / status) from competing for the same person, fights, a revealed lover and exposed slander; "Slander a rival" (the server picks the rival, the listener may see through it and tell the victim) and "Bury the hatchet"; manipulation now meets the target's defense (healthy self-worth, support, recognising the pattern). Never rewarded, private to the owner, saved with the household.
- **21 Nov 2026:** betrayal aftermath (`scripts/sim/betrayal_wound.gd`, `tests/test_betrayal_wound.tscn` 102/102, `tests/test_betrayal_privacy_enet.tscn` 13/13): rumination, withdrawal, a self-worth hit scaled by the private self-belief, alcohol that numbs then rebounds, hypervigilance in the next relationship and recovery through support, therapy and apologies. Private to the owner, verified over real ENet.
- **22 Nov 2026 (morning):** build mode – walls (`LotGrid` v2, wall tool T in the furnishing panel; `tests/test_lot_walls.tscn` 128/128): grid-edge walls with rules against crossing, blocking furniture or sealing off rooms (reachability search from the street), money and 24 h refund, save v2 with v1 migration, server-authoritative multiplayer.
- **20 Nov 2026 (evening):** lot grid and buy mode (`scripts/world/lot_grid.gd`, `buy_catalog.gd`, `lot_furnisher.gd`, `scripts/ui/buy_mode.gd`; `tests/test_lot_buy.tscn` 111/111): 22 items, placement rules, household budget with resale, item quality and appeal affecting sleep and mood, saving, server-authoritative multiplayer. Press **B** in game. See [docs/world-building.md](docs/world-building.md).
- **20 Nov 2026:** infidelity, suspicion and jealousy (`scripts/sim/infidelity.gd`, `tests/test_infidelity.tscn` 152/152): flirting, implied secret dates, being caught, rumours, confrontation and lasting betrayal consequences. See [docs/relationships.md](docs/relationships.md).
- **24 Nov 2026 (evening):** careers and workplace rivalry K1 (`scripts/sim/career.gd`, `scripts/sim/career_hooks.gd`, `tests/test_career.tscn` 146/146): five tracks × five levels with weekday schedules, shifts off the lot (characters walk down the sidewalk and leave; an alarm clock wakes them), performance and boss opinion shaped by depression/stress/fatigue/burnout as capacity, workplace events, absences and warnings, sick days with boss understanding or stigma, firing and job search, promotion contests against NPC colleagues or real characters, scheming with a risk of being caught and discovered (status rivalry), wages into the household budget, server-validated commands, save section `dynamics.career`. See [docs/careers.md](docs/careers.md).
- **25 Nov 2026 (morning):** living costs, bills and debt (`scripts/sim/household_bills.gd`, `scripts/sim/bills_hooks.gd`, `tests/test_bills.tscn` 144/144): weekly rent and metered energy, daily food per adult, autopay from the household budget, corner-shop tab and empty pantry, late fees, power cuts that block appliances, eviction notice and bailiff seizures, bank loans (job required, instalments, debt collection) and a secret loan shark (threatening calls, home visit that exposes the debt, seized belongings – no physical violence), unemployment benefit, confessing debt, daily financial stress and arguments about money. Server-validated commands; see [docs/household-bills.md](docs/household-bills.md).
- **26 Nov 2026 (morning):** gambling with real money (`scripts/sim/gambling.gd`, `scripts/sim/gambling_hooks.gd`, `tests/test_gambling.tscn` 128/128): online bets are paid from the household budget (anonymous ledger entries), negative expected value, chasing losses raises stakes, near misses and rare big wins feed the addiction, hidden losses can be discovered at home (relationships, grievances, cold war), confession, 60-day self-exclusion register with relapse risk, daily bet limit, server-side validation. See [docs/gambling.md](docs/gambling.md).
- **27 Nov 2026 (morning):** grey economy and petty crime K2 (`scripts/sim/hustle.gd`, `scripts/sim/hustle_hooks.gd`, `tests/test_hustle.tscn` 138/138): cash-in-hand jobs, fencing and shoplifting off the lot, police attention, fines (unpaid ones become a bill), a criminal record that hurts job search, benefit checks, secret income found out at home, confession and a pledge to quit; server-validated, private. See [docs/grey-economy.md](docs/grey-economy.md).
- **19 Nov 2026:** romantic relationships and breakups (`scripts/sim/romance.gd`, `tests/test_romance.tscn` 113/113). See [docs/relationships.md](docs/relationships.md).

The project is in **active early development**. It is built in small, fully tested steps by an
automated development process (see [Development process](docs/development-process.md)).

| Area | State |
|---|---|
| Simulation core: needs, mood, 15 traits, utility AI, player commands | ✅ playable |
| Mental health: stress, anxiety, panic, depression, coping, intrusive thoughts; psyche model (personality, 9 dispositions, conditions as data, run 20) | ✅ base done, ✅ axis 1, 🟡 expanding |
| Relationships: grudges, guilt, apologies, reconciliation, jealousy, gossip and rumours (witnessed and invented, belief, distortion, exposure of the source, confronting the source and denying rumours), household dynamics (frictions, shared moments, life events, de-escalation), crowded households up to 8 characters (sensory profiles, household matrix, run 23) | ✅ |
| Multiplayer: authoritative ENet server, private state, validation | ✅ |
| World: lot grid, buy mode (22 items, budget, resale, quality, appeal), save and multiplayer authority | ✅ B1 + B2 walls + B3 wall-aware pathfinding + B4a doors and windows + B4b door locks + B4b-2 privacy locks, knocking and Blender door/window models (floors, rooms planned) + B4b-3 sulking and forced/broken doors |
| Multiplayer reconnect: dropped player resumes the same character (one-time token, 120 s grace) | ✅ (H4a) |
| Multiplayer server persistence: host/dedicated world autosave, restore after restart, players resume with their token | ✅ (H4b) |
| Character creator: data model (C1), body (C2), face (C3), skin (C4a, C4c), hair, beards and eyebrows (C4b) | ✅ C1–C3 (neck, seam, neck length, face polish; eyelashes, teeth and facial expressions in run 21; mouth, smile, lip and eyelash fixes in run 22), ✅ C4a, ✅ C4c (skin micro detail and skin type, run 22), ✅ C4b (+ hair details, run 19), 🟡 crowd LOD steps 1–4 (geometry LODs, detail tiers, setting, per-style hair proxy, tier-1 hair cards and tubes; 12–17 Nov 2026) |
| Character creator: clothing (C5), editor UI (C6–C7), integration (C8) | ✅ functionally complete (C5-fin, C6a–c, C7b–c, C8a–b): tabbed editor shell, preview stage, random with locks, presets, templates, story and personality, clothing by situation, main menu → creator → game offline/host/join, edit-from-menu, UI scale and gamepad focus. 🟡 Render inspection of menu and creator, cuff deformation and full visual QA pending. |
| Visuals: Blender asset pipeline, day/night cycle, PsycheFX | ✅ |
| Audio: custom synthesizer, 5 songs (music v3), apartment ambience, tension layer, argument voices, 3D object sounds, anxiety audio | ✅ |
| Character voice: pitch/timbre/tempo/roughness sliders with live preview in the creator and editor; every character speaks in its own synthesized voice in conversations (`test_voice`, 86 checks) | ✅ |
| City, careers, economy | ⬜ planned |
| Saving/loading | 🟡 Offline save/load, automatic save every 5 real minutes and at game-day rollover, auto-resume, manual slots and backup recovery (H4 partial) |

The current implementation queue and completion gates are in [docs/implementation-sequence.md](docs/implementation-sequence.md). The wider plan is in [docs/roadmap.md](docs/roadmap.md).

## Quick start

Requirements: **Godot 4.7** (standard build; GDScript only, no C#).

```bash
git clone https://github.com/peitn/Life-Simulator.git
cd Life-Simulator

# 1. Generate the audio. WAV files are not stored in git: they are rendered by the game's own synthesizer.
godot --headless -s res://tools/build_audio.gd

# 2. Open the project in the editor, or run it directly
godot --path .
```

### Launch options

Pass these after `--` on the command line, for example `godot --path . -- --host`.

| Option | Meaning |
|---|---|
| *(none)* | Opens the **main menu** (Continue, New game with your own character, Play with others, Settings, crisis help). |
| `--no-menu` | Offline single player straight away. You control the whole household. |
| `--host [port]` | Listen server: simulate and play at the same time. |
| `--server [port]` | Dedicated headless server. |
| `--join <address[:port]>` | Join a server as a client. The default port is `24565`. |
| `--name <name>` | Player name shown to others. |
| `--character <code>` | Join with your own character (an `LSC1.` share code from the character creator). |
| `--test <days>` | Headless simulation of N game days, with a report. |

## Playable offline starter loop (live Godot project, 26 October 2026)

1. Launch in offline mode (or open the exported browser build). The starter household and its furnished home are already present.
2. In the right-hand HUD, choose **Vytvořit vlastní postavu** (Create your own character). Set an adult character's name, age, independent grammatical gender and identity, hair, clothing preset and personality. Use **Zpět / Znovu** to undo/redo. **Zrušit** discards the draft without adding a resident.
3. Set body proportions, face (including cheeks, chin, nose and lips), skin melanin/undertone and eye/hair details with the **Podrobný vzhled** (Detailed appearance) category selector (72 appearance sliders + 4 choices). Select **Vytvořit a hrát** to add the new character and play as them. Use the HUD action list to interact with objects and household members. The right-hand panel scrolls in narrow windows.
4. Choose **Upravit postavu** (Edit character) for subsequent offline wardrobe/personality changes, **Uložit hru** (Save game) or F5 to save, and F9/Shift+F9 or the HUD buttons to reload. Automatic saves restore the same user-created character and simulation on restart.

This is a **verified offline starter vertical slice**, not the completed game: it adds a character to the prebuilt household rather than offering empty-lot/house construction. Multiplayer character **creation** and network-owned save/load are not enabled; owner-only native ENet **editing** is implemented. City, advanced assets, exported GUI hands-on visual QA and broad release testing remain in progress. The Godot server source currently differs from GitHub because publication approval is pending. The executable web debug export is ~108 MB and its real browser performance has not been certified.

Validation: `tests/test_full_playable_slice.tscn` 45/45 including 390×720 scroll layout, 18+ and forged-name rejection, creator Cancel/Undo/Redo, preview/live appearance identity, live TV command, exact save/reload continuation and actual fresh Main startup from autosave.

## Native multiplayer owner editor (26 October 2026)

On desktop ENet host/client builds, a player with their **own player-created character** can open **Upravit postavu** (Edit character) from the game HUD. The owner receives an authenticated private draft; Apply validates identity/ownership on the authoritative server, accepts only strict current-schema data, returns a correlated private acknowledgement, and refreshes the owner from a canonical private snapshot. The public appearance is replicated to other clients without private mind/personality history or UID. Conflicting revisions fail closed; identity and private sexuality changes remain disabled in network mode. A listen host can also edit their own explicitly created player-character; neither the host nor a guest can edit arbitrary household NPCs.

The web export runs **offline** because ENet multiplayer is unavailable there. The web build is served by the Godot Hugging Face Space at `https://peiti-godot-mcp.hf.space/play/lifesim/`; official hosting page `https://huggingface.co/spaces/peiti/godot-mcp`. These endpoints returned HTTP 200 in the server environment on October 26, 2026, but a user's browser reported an address/typo error. That end-device access issue has not been reproduced or fixed; server reachability is not proof of mobile browser compatibility.

Real ENet client UI tests `tests/test_network_editor_live_enet.gd` 27/27; listen-host `tests/test_host_character_editor.tscn` 10/10; existing ENet staged authority/public look test 97/97. See `docs/reviews/h2b-native-network-ui-20261026.md`. Full GUI click-through, long-term reconnect soak, and final garment cuffs/joins QA are still pending; arm skin weights were repaired and a shoulder join corrective was added on 26 October 2026.

## Detailed 3D appearance editor and garment seam tests (26 October 2026)

Both the native owner-only editor and offline new-character creator now expose schema-backed actual model controls via the category dropdown **Podrobný vzhled** (Detailed appearance): 72 independent numeric sliders (11 body, 38 face, 10 skin, 6 hair, 2 eyes, 5 makeup) plus 4 hair/skin enum selectors. Existing 18–95 age and 145–205 cm height controls have been aligned with strict schema boundaries. Separate identity, grammatical gender, private mental history, and wardrobe remain untouched by these public face/body/skin sliders. The preview is isolated and changes remain transactional until Apply; Undo/Redo/Cancel work.

The Blender C5 sleeve source was adjusted and a narrowly topology-checked legacy LSX migration shifts the two upper sleeve rings (+45 mm/+12 mm) while preserving relative body morphs, the original arm skinning, and recalculating face/morph normals. This reduces the default shirt-to-sleeve actual median surface separation in rest pose from ~20.94 mm to ~10.63 mm, measured by triangle distances. A subsequent upper-arm/forearm skinning correction fixed the moving shoulder rim: elbow-bent median is now **~12.03 mm**, down from ~16.6 mm, and the maximum in the default cat hoodie is ~21.28 mm rather than ~30.07 mm. A 5-profile × 11-long-sleeve-style × 4-arm-pose × 2-side regression (440 observations) found a remaining **worst maximum 27.90 mm**. These are *surface-proximity measurements*, not a closed/watertight fit; cuff sculpting and full animations remain.

Actual tests: `tests/test_appearance_slider_ui.tscn` **108/108**, surface/default two-pose diagnostics, `tests/test_cat_hoodie_sleeve_gap.gd` 20/20 characterization, `test_body_morphs` 62/62, `test_face_detail` 66/66, `test_character_preview` 13/13, wardrobe C5 16/16, existing offline creation45/45, offline editor55/55, native network editor27/27 and character network70/70. A newer full-body hand/finger/toe and nail/nipple/navel morph mesh does **not** follow from adding sliders alone and is **not claimed implemented**. Detailed evidence: `docs/reviews/character-anatomy-ui-sleeve-20261026.md` and the newer `docs/reviews/h2b-sleeve-weight-bend-matrix-20261026.md`.

## Clothing geometry regression and sleeve pose matrix (26 October 2026)

Full C5 source audit: all **20 tops, 17 bottoms and 16 shoes** compose into **5,440 nonempty outfit combinations**. New `tests/test_clothing_mesh_integrity.gd` inspected 172 authored parts (42,664 vertices, 80,579 triangles) with geometry, normal, UV, skin-weight and 10-morph integrity. Its first run found **36 collapsed triangles** in the waist chains on punk/metal/visual-kei bottoms; a topology-guarded 6 mm chain-midpoint repair fixed them, and the final run passed **7,046 checks** with no degenerate rest triangles.

The shoulder sleeve ring no longer follows the forearm on elbow bend; a new matrix across five body shapes, eleven real sleeve styles, four arm poses and two sides passed **1,012 checks**, with an unresolved 27.90 mm maximum rim-to-shell surface separation. A real 480×480 software-rendered Godot rest/bend preview was produced; cuff geometry still looks angular. Source Blender generators were updated but no new binary LSX asset was exported in this run. See `docs/reviews/h2b-sleeve-weight-bend-matrix-20261026.md`.

## Modeled anatomy: fingers, nails, bare feet and toes (26 October 2026)

The live character model now has **ten separate finger meshes (including both thumbs), ten fingernail plates, barefoot soles, ten toes, and ten toenails**. Unlike decorative UI labels, these are actual triangle surfaces generated by `scripts/assets/hand_detail_builder.gd` and `scripts/assets/foot_detail_builder.gd`, with 10 original Blender body morphs transferred to the additions. They are skinned to existing left/right hand and foot bones, and their colors follow continuous public skin melanin/undertone without using gender or identity. Bare toes/soles only render if the character chooses **bosy** (barefoot), never through sneakers/boots/platform shoes.

The 17-bone source does **not** include distinct finger/toe articulation: digit curling, individual finger/foot-width/nail-length sliders, detailed nails/skin shader, photorealistic anatomy, and nipple/navel geometry remain unfinished. There is a visible ankle/junction seam in actual graphical captures; no claim of a watertight or production-ready mesh. Headless tests: `tests/test_hand_detail_geometry.gd` **53/53**, `tests/test_barefoot_geometry.gd` **30/30**; two true graphical Godot test runs produced five screenshots, without releasing private character state. See `docs/reviews/h2b-real-hands-barefeet-20261026.md`.

## Independent finger pose deformation and interactive hand preview (26 October 2026)

Both modeled hands now support **10 independently addressable per-finger curl morphs** with the same deformations on the corresponding 10 physical nail plates. They are per-character GPU mesh targets, not separate knuckle bones. The character creator and local/native owner editor previews now have a **Ruce** (Hands) dropdown (relaxed, open, fist, pointing, pinch) and **Detail ruky** camera zoom. These are render-only demonstrations; they do not persist in CharacterData or bypass network authority.

The procedural mesh skinning/morph builder was corrected from wrongly absolute positions in RELATIVE blend targets to actual **relative displacements** (also benefiting bare feet), verified by genuinely rendered before/after captures and automated tests. New `tests/test_finger_curl_pose.gd` passed **157/157** headless and **162/162** GUI assertions; existing `test_hand_detail_geometry.gd` now passes **73/73** with 20 body + digit morphs per hand part. The fist is stylized and partial, not collision-correct grasping or 3-joint skeletal animation. See `docs/reviews/h2b-finger-poses-20261026.md`.

## Anatomical skeleton, cartilage, muscle and physics groundwork in Blender (26 October 2026)

The Blender library now contains a new **standalone editable anatomical prototype** named `lifesim-anatomy-skeleton-v1`, with `anatomy_skeleton_v1.blend`, `anatomy_skeleton_v1.glb`, `anatomy_musculature_v1.glb`, two real rendered PNG previews and model/physics manifests. It does **not** overwrite `lifesim-character`, change the in-game 17-bone rig or activate ragdoll physics for live NPCs.

This first body-wide prototype has **194 anatomical rig bones**, **201 bone mesh pieces**, 24 vertebra proxies, 24 ribs, **60 joint/costal/intervertebral/nasal/auricular cartilage meshes**, **60 muscle volume bundles**, 136 tendon/ligament attachments, **17 actual Blender Bullet rigid bodies (nominal 63 kg total)** and **16 actual angular-limited Generic constraints**. Joint positions and 17 canonical production bone names are compatible with the existing game character's reference coordinates. The Blender mesh deform armature was actually posed and its upper-arm surface vertices moved 21.5 mm; saved BLEND and separate GLBs were reopened/imported in fresh Blender processes.

These are **approximate modeling/physics scaffolds, not a medically exact 206-bone reconstruction or realistic active muscle/soft-tissue solver**. Bullet proxies are not yet driven by the render rig or coupled to in-game Godot physics. Godot retains the source generators `tools/blender/anatomy_skeleton_v1.py` and `tools/blender/anatomy_export_musculature_v1.py`; physics metadata and 17-skeleton compatibility are checked by `tests/test_blender_anatomy_contract.gd` (**117/117**). Full details and next integration gate: `docs/anatomy/README.md`.

## ElmerSolver 26.2 offline mechanics and independent Gemini review (26 October 2026)

Real structural mechanics studies were **actually solved** in the connected ElmerFEM 26.2 environment for two simplified 2D plane-stress reference materials. The cortical-like cantilever case (15 GPa) converged under a 100 Pa traction from **0.3344 µm (14×4) → 0.3858 µm (30×8) → 0.3989 µm (60×16)**, close to **0.4000 µm** Euler–Bernoulli theory. The articular-cartilage-like rectangular compression case (5 MPa, 20 kPa top pressure) converged globally **14.8176 µm → 14.9233 µm → 14.9443 µm** at 40×8, 80×16 and 120×24 mesh. Independent Elmer runs verified that doubling pressure or halving the cartilage modulus doubles the displacement in this idealized linear model. **Corner peak stress did not converge** and is never used as an injury threshold.

Gemini was consulted for an independent numerical-methods critique, SI unit consistency and risks. Source SIFs: `tools/elmer/{bone_cantilever_v1,cartilage_compression_v1}.sif`; solved VTU case IDs, SI values and mesh-refinement data: `docs/anatomy/elmer-fem-results-v1.json`. A bounded strictly offline Godot reader `scripts/physics/anatomy_fem_atlas.gd` exposes this data (Elmer validation **69/69**). The persisted separate Blender anatomy `lifesim-anatomy-skeleton-v1` now includes the FEM JSON and explicit reference metadata in its **editable** `.blend`, with verified fresh-process reopen and unchanged 194-bone rig.

**Important:** Elmer is NOT running in the 60Hz game loop. The FEM patches are idealized **2D rectangles**, not simulations of the actual 3D sculpted joint, cartilage fluid flow, muscle activation, fracture, or live multiplayer ragdoll physics. Full actual methods, cases, results and caveats: `docs/anatomy/ELMER_FEM.md`.

## Elmer muscle/fat and transient thermodynamics — Blender visual pass (26 October 2026)

A new *real standalone Blender* visual upgrade adds **24 sculpturally curved rib meshes, 72 vertebral processes, 60 smoothed muscle bundles with fibrous materials, six manifold volumetric skin-fat envelopes**, two fascia reference strips and five actual Cycles rendered diagrams (including a separately labeled muscle/fat thermal cutaway). See the persisted **`lifesim-anatomy-skeleton-v1`** model asset, `tools/blender/anatomy_visual_soft_tissue_v2.py` and `tools/blender/anatomy_attach_musclefat_thermal_v1.py`. All existing 194 anatomy bones, 17 Bullet bodies and 16 joint constraints remain unchanged. These are stylized art/physics reference shapes rather than patient-specific anatomical segmentation.

ElmerSolver 26.2 **actually solved six** separate conforming **2D muscle+fat** FEM cases (not the above 3D mesh): steady two-layer heat conduction with metabolic sources, Robin heat loss, a 12-minute time-dependent BDF thermal run with tissue specific heats, 2D passive linear elastic tissue compression, and sensitivity to activity, fat thickness and grid refinement. Reference tissue skin-facing surface: **28.741°C at rest, 30.085°C at higher illustrative muscle heat generation, 27.023°C with double the fat thickness** (fixed core 37°C, ambient 20°C, no perfusion/sweat). Transient after 12 min from uniform 37°C: **31.535°C** exposed surface (not yet equilibrium); passive compression under 100 Pa produced **0.285811 mm** maximum displacement norm. The steady-state 2D FEM outputs agree with independent 1D multi-layer analytical heat balance within ~0.001 K.

Reproducible two-body mesh and exact solver inputs: `tools/elmer/build_muscle_fat_v1.py` and `tools/elmer/muscle_fat_*.sif`; solver evidence: `docs/anatomy/elmer_muscle_fat_v1.json`; bounded **offline-only** Godot inspector `scripts/physics/muscle_fat_thermal_reference.gd`; actual **90/90** unit checks in `tests/test_muscle_fat_fem_thermal.gd`; technical report `docs/anatomy/MUSCLE_FAT_THERMAL_V1.md`.

**Not in live game physics:** muscle contractions, nonlinear fat mechanics, blood perfusion, sweating, a complete 3D joint FEM or a medically validated temperature model. Existing production gameplay/network authority remains unchanged.

## Real 3D finite-element muscle-fat study (27 October 2026)

The latest anatomy reference now includes **five genuine 3D ElmerSolver 26.2 runs** on a **shared-node conforming 3D two-volume Hex8 mesh** (muscle 25 mm, fat 10 mm, 12 mm × 10 mm cross-section), converted from Gmsh 2.2 by ElmerGrid. This advances the previous flat **2D** benchmarks to actual three-dimensional FE elements; it is **still only a flat two-material laboratory reference**, **not** FEA on the anatomical Blender human model. The standard Rest thermal 3D simulation resolves **301.89125 K (28.74125°C) skin temperature** on 208/900-node coarse/refined grids and matches the independent 1D steady-state analytic solution. The active-muscle-heat scenario resolves **303.235 K**, a 720-second BDF1 transient resolves **304.684 K**, and 3D three-displacement-DOF linear elastic stress yields **0.282131 mm** max displacement under 100 Pa skin-side traction (not 100 N). None of these results imply clinical thermoregulation, joint injury, actual muscle actuation, blood perfusion, or running Elmer per game frame.

A **true 3D Elmer thermal VTU field**, with all 208 source node temperatures and 108 Hex8 cell geometries, has been transferred into the persisted standalone Blender model asset `lifesim-anatomy-skeleton-v1` as an explicitly labeled, **hidden-by-default diagnostic 3D collection**. Original source nodes/temperatures are available in `elmer_mfat_3d_field_v1.json`. A Cycles render `anatomy_elmer_actual_3d_temperature_v1.png` and an independently reimported vertex-colored `anatomy_elmer_actual_3d_temperature_v1.glb` show two sealed muscle/fat surfaces using the actual solved Kelvin vertex data. Original human anatomy 194-bone rig/60 muscle references/6 fat volumes/17 rigid bodies/16 constraints remain unchanged.

Reproduction: `tools/elmer/build_muscle_fat_3d_v1.py` (actual verified runnable Hex8 Gmsh/SIF generator); the visualization source `tools/blender/anatomy_elmer_3d_field_visual_v1.py`; numerical record `docs/anatomy/elmer_muscle_fat_3d_v1.json`; **88/88** automated assertions `tests/test_muscle_fat_3d_fem.gd`. All 5 remote cases and complete technical/validation limitations: `docs/anatomy/ELMER_3D_HEAT_AND_STRESS_V1.md`. **Live Godot body/physics and authenticated multiplayer are not modified.**

## Anatomical skeleton, muscle, cartilage and fat layers on the ACTUAL character in game (27 October 2026)

**Playable visual integration delivered.** Select a character in the game and click the new right-hand HUD button **Anatomie: Vypnuto** (Anatomy: Off) to switch its in-world model to animated **Kostra → Svaly → Chrupavky → Tuk → Všechny vrstvy → Vypnuto** (Skeleton → Muscles → Cartilage → Fat → All layers → Off). An independent `Anatomie` chooser exists in both the creator and editor's 3D character preview. These modes are *client-local and purely visual*: the underlying authenticated player/NPC, hair/clothing/skin and gameplay skeleton remain intact, and turning anatomy off restores the original appearance. The extra geometry is not loaded for normal characters unless explicitly chosen.

This uses **real coordinates extracted from the persisted 194-bone Blender anatomy asset** `lifesim-anatomy-skeleton-v1/anatomy_skeleton_v1.blend`, together with 60 measured original muscle endpoints, 60 cartilage locations, six fat volumes and their 17-driver mapping. Source data `assets/anatomy/anatomy_runtime_proxy_v1.json` are converted Blender Z-up → Godot Y-up and drive **320 low-detail 3D render proxies bound to the 17 real animated BoneAttachment3D drivers** of each individual player's actual `character.glb`. Arms and other modeled sections genuinely follow the existing idle/walk/sit/lie animation and character morphs. Importantly, **this is NOT yet the original high-detail 201 sculpted bone meshes nor 194 independently physical joints**: muscles and fat are approximated on screen as anchored cylinders/ellipsoids, not fully joint-deforming soft tissue or active Elmer physics. The original Blender sculpt remains available as a separate source asset.

New code: `scripts/assets/anatomy_overlay.gd`, `scripts/sim/sim_visual.gd` local mode, `scripts/ui/hud.gd` live HUD button and `scripts/ui/character_preview.gd` selector. An actual playable household/real Skeleton3D integration test `tests/test_live_anatomy_overlay.tscn` **76/76 PASS** checked all 320 parts, 17 bone attachments, actual arm-pose animation following, layer switches, restoring original clothing and isolated per-character rendering; all creator/editor/world/network regression tests remain green. Full evidence and remaining modeling/physics caveats: `docs/anatomy/IN_GAME_ANATOMY_OVERLAY_V1.md`. No gameplay physics, savegame, privacy fields or network authority changed.

## C15: genuine 28-phalange Godot subrig on an animated person (27 October 2026)

The optional anatomical hand diagnostic now has **two separately articulated fourteen-bone Godot Skeleton3D subrigs** (28 true *runtime bone transforms* total), using the original real Blender anatomical hand landmarks in `assets/anatomy/anatomy_runtime_proxy_v1.json`. Each follows an existing animated **hand_l/hand_r** bone of the actual 17-bone game avatar through `BoneAttachment3D`. There are 28 individually bone-attached procedural 3D surfaces, each following their own proximal/middle/distal skeletal joint; in opt-in **Kostra článků prstů: zapnuto**, the pre-existing combined or proximal/distal controls animate the actual new skeleton. Opt-out restores the original finger skin and nail visibility and does not alter the production 17-bone rig.

This is a **real hierarchical in-game finger skeleton, but still an optional local anatomy visualization**. The detailed standalone Blender bone GLB remains separate; these 28 shapes are simple 3D bone proxies, and there are **no 28 live physics rigid bodies, collisions, force-controlled grasp, IK, Elmer skin stress or network API changes**. Feature source `scripts/assets/finger_phalange_subrig_c15.gd`, engine integration `scripts/sim/sim_visual.gd`, UI `scripts/ui/character_preview.gd`, verification `tests/test_finger_phalange_subrig_c15.tscn` **39/39 PASS**, full scope `docs/anatomy/C15_REAL_GODOT_FINGER_SUBRIG.md`.

## C14: independent finger bends, 20 new channels and Blender bone animation (27 October 2026)

Character creator/editor 3D preview now supports **two independently configurable bend regions for each of ten fingers**, in addition to the previous ten combined curl sliders. Expand `Prsty: jednotlivě` then `Klouby prstů: základní / střední` to edit new 20 independent 0.01-step channels. This actually deforms both the GPU-skinned finger mesh and corresponding nail plates, without bending other fingers or breaking five preset gestures. Each hand mesh now has **40 blend shapes** (10 public body morphs, 10 legacy digit curls, 20 newly added independent joint-region bends). Exact bone mechanics are **not** simulated in Godot; this is still a two-region additive approximation of knuckle and interphalangeal bending, preserving the original gameplay 17-bone Skeleton3D and authenticated multiplayer.

**Separately in editable Blender**, the original **194-bone anatomy** truly has 28 individually skinned/animatable finger phalange bones. A new 28-mesh bone-following demonstration and real 6-keyframe pose action (`Anatomy_C14_IndependentFingerJoints`) were persisted and exported as `anatomy_independent_finger_joints_c14.glb` (500,796 bytes). Fresh-process Blender inspection verified all 28 3D phalanx meshes, 194-bone GLB reimport and actual animated bone pose movement, while preserving all previous anatomy and constraints. **The Blender multi-bone hand is not yet live-retargeted into the game's 17-bone rig.**

New `tests/test_independent_finger_joints_c14.tscn` **35/35 passed**, previous hand surface/nails **113/113**, torso details **63/63**, actual anatomical overlay **76/76**, editor **61/61**, multiplayer **67/67**, live ENet owner **56/56** and playable **48/48**. Reproducible Blender script: `tools/blender/anatomy_finger_joint_animation_c14.py`; full results and limitations: `docs/anatomy/C14_INDEPENDENT_FINGER_JOINTS.md`. No new save/network schema or server gameplay hand physiology.

## C13: sculpted closed torso skin and real 3D navel relief (27 October 2026)

For the playable game, `scripts/assets/anatomical_torso_surface.gd` now constructs an **independent 2162-vertex, 4320-triangle watertight skin torso** rather than reusing the original 830-vertex clothing shirt as the bare skin surface. It has proper separate chest/flank/back geometry, softly weighted original spine/chest animation joints, ten public body morphs, continuous surface color, and a genuinely **recessed 3D navel** rather than an unchanged flat skin surface with a shaded dot. Previous paired areolae, projecting nipples and other anatomical overlays remain compatible. **Performance:** this cost is lazy, incurred only upon an explicit `Bez vrchního dílu (anatomie)` selection, then shared as cached geometry; dressed NPCs no longer allocate an unused separate skin mesh.

The persistent independent Blender `lifesim-anatomy-skeleton-v1` asset now also contains `Torso_Skin_C13`: a matching **new editable 2162-vertex / 4320-triangle** closed and spine/chest-weighted anatomical torso mesh with a genuine sculptural umbilical recess. A separate `anatomy_torso_skin_c13.glb` (198,788 bytes) was genuinely exported and reimport verified with the unchanged 194-bone anatomy rig, and a corrected `anatomy_torso_skin_c13_review.png` Cycles render was visually reviewed after fixing overexposed lighting. Blender creation source: `tools/blender/anatomy_torso_skin_c13.py`. The independent Blender GLB is *not* yet substituted for production `character.glb`; this matching in-game surface is generated procedurally using original production morphs.

New `tests/test_torso_surface_c13.tscn` **24/24 passed**, checking manifold closed topology, UVs, normalized spine/chest weights, >4.5mm true inward navel relief, morphs, animations, visibility restoration. Previous C12 anatomy-fingers **63/63**, live overlay **76/76**, appearance editor **61/61**, body morph **62/62**, full playable **48/48**, multiplayer **67/67**, ENet owner **56/56** and syntax **60/60** passed. Still *not* fully detailed clinical skin, separately articulated fingers, tissue contact, or live ElmerFEM. See `docs/anatomy/C13_CLOSED_TORSO_NAVEL.md`.

## C12: fingers, nipples and navel — live in-game model (27 October 2026)

Added actual skinned body details to the playable 17-bone character in Godot, independently of character gender: a new skin-colored anatomical trunk proxy from the real Blender-authored **830-vertex/10-body-morph** top mesh, **two 3D areolae, two gently protruding papillae, a raised umbilical rim and darker centered navel relief**. They share the original `Skin`, update with existing fat/chest/bust/height and skin-color morphs, and are **hidden under every normal top garment**; to reveal, select **`Bez vrchního dílu (anatomie)`** in the character editor's active outfit. Normal gameplay appearance and clothing remain unchanged. These are visual anatomy, not simulated physiological nipples or a topologically cut body cavity.

The character creator/editor's isolated 3D preview now has expandable **`Prsty: jednotlivě`** (Fingers: individually) with ten independent 0–1 finger bend sliders and .01 precision. Each uses the existing GPU finger and corresponding nail morph; the five gesture presets still work and synchronize the sliders. Existing ten toes and toenails, hand/foot animation, 17 production animation bones and owner-only authenticated multiplayer remain untouched.

Blender editable `lifesim-anatomy-skeleton-v1` additionally contains 26 fully modeled rigged skin-detail objects: paired chest features, ringed navel, ten independent fingernail plates and ten toenail plates, exported as `anatomy_skin_and_nails_v1.glb` and verified via fresh-process reimport and 194-bone rig. No 3D FEM is yet attached to those surfaces.

**62/62 new integration assertions passed**, alongside actual in-game anatomy 76/76, first-playable 45/45, character editor 55/55, native network editor 56/56, network schema 70/70, morphs 62/62, syntax 60/60. Sources `scripts/assets/torso_detail_builder.gd`, `scripts/assets/hand_detail_builder.gd`, `scripts/sim/sim_visual.gd`, `scripts/ui/character_preview.gd`, `tools/blender/anatomy_skin_and_digit_nails_v1.py`; full scope and limitations `docs/anatomy/TORSO_FINGERS_NAVEL_C12.md`.

## Saving and loading (offline mode)
In the actual single-player GUI, the household **autosaves every 5 real minutes** and each game-day rollover. The latest autosave loads automatically at the next launch. Use **F5** or HUD **Save game** to write a separate manual save; **F9** loads the autosave, **Shift+F9** loads the manual save, and the HUD offers both Load buttons. A close-window event also attempts one final save. Files remain local under `user://saves_extreme8/` for the default eight-adult household (`user://saves/` for the classic small household; usually your operating system's Godot app data path), with a previous-valid `.bak` fallback if the primary is corrupt. Saves contain private character and psychological data and are **not encrypted**; do not publish them. Dedicated servers, multiplayer hosts and clients are **not yet supported** by this first H4 offline version. Headless test sessions never auto-load real user saves by default. See `docs/reviews/h4-save-autosave-20261025.md`.

## Running the tests

Every system has an automated test in `tests/`. Each test is a scene that exits with code 0 on success.

```bash
godot --headless --path . res://tests/test_mental_health.tscn
godot --headless --path . res://tests/test_character.tscn
godot --headless --path . res://tests/test_character_lod.tscn   # crowd LOD (76 checks)
godot --headless --path . res://tests/test_hair_lod1.tscn      # hair cards for crowd LOD tier 1 (205 checks)
godot --headless --path . res://tests/test_hair_lod1_tubes.tscn # braids/dreads/cornrows in LOD tier 1 (44 checks)
godot --headless --path . res://tests/test_facial_lod1.tscn     # eyebrows and beards in LOD tier 1
godot --headless --path . res://tests/test_lot_doors.tscn       # doors and windows in walls (154 checks)
godot --headless --path . res://tests/test_door_locks.tscn      # door locks, per-character navigation, ENet (119 checks)
godot --headless --path . res://tests/test_career.tscn           # careers, shifts off the lot, promotion contests, scheming (146 checks)
godot --headless --path . res://tests/test_bills.tscn            # living costs, bills, loans, loan shark, benefits (144 checks)
godot --headless --path . res://tests/test_gambling.tscn         # gambling with real money, discovery, self-exclusion (128 checks)
godot --headless --path . res://tests/test_hustle.tscn           # grey economy, petty crime, fines, record, secret income (138 checks)
godot --headless --path . res://tests/test_money_gossip.tscn     # gossip about gambling, gigs and police letters (53 checks)
godot --headless --path . res://tests/test_slander_cross_player.tscn  # slander across players, real ENet (97 checks)
# ...see docs/testing.md for the full list

# Render check of the crowd LOD (needs a display; writes only with a live main lease)
xvfb-run godot --rendering-driver opengl3 --path . res://tools/render_crowd_lod.tscn -- --lease=<main lease>

# Long-run simulation check (14 game days)
godot --headless --path . -- --test 14

# Household balance across 16 seeds × 14 days (about 75 s)
godot --headless --path . res://tests/test_household_dynamics.tscn

# Crowded households: 4 / 6 / 8 characters × 4 seeds × 30 days (slow, ~25 min)
godot --headless --path . res://tests/test_household_matrix.tscn
```

## Documentation

| Document | Contents |
|---|---|
| [Vision & content policy](docs/vision.md) | Tone, design pillars, what the game does and does not depict |
| [Architecture](docs/architecture.md) | Autoloads, simulation loop, agents, planner, scenes, folder layout |
| [Character creator](docs/character-creator.md) | Data model, schema, validation, body, face and skin systems, C1–C8 plan |
| [Mental health](docs/mental-health.md) | Stress, anxiety, panic, depression, coping, safety rules, content settings |
| [Relationships](docs/relationships.md) | Social interactions, grudges, guilt, apologies, household dynamics and its measured balance, gossip and rumours |
- [docs/careers.md](docs/careers.md) – careers, shifts, sick days, firing, promotion contests and workplace rivalry
- [docs/household-bills.md](docs/household-bills.md) – living costs, bills, escalation, loans, loan shark, benefits
- [docs/gambling.md](docs/gambling.md) – gambling with real money, hidden losses, confession, self-exclusion
- [docs/grey-economy.md](docs/grey-economy.md) – cash-in-hand jobs, fencing, shoplifting, police attention, criminal record
| [Multiplayer](docs/multiplayer.md) | Authoritative server, protocol, privacy, validation, rate limits |
| [Asset pipeline](docs/asset-pipeline.md) | Blender bridge, LSX format, GLB import, visual verification |
| [Audio](docs/audio.md) | Synthesizer, music, ambience, anxiety audio, building the WAVs |
| [Testing](docs/testing.md) | Test suite, how to run it, what each test covers |
| [Roadmap](docs/roadmap.md) | Done, in progress and planned work |
| [Development process](docs/development-process.md) | Automated runs, checkpoints, review by multiple AIs, audits |

## Repository layout

```
main.gd / main.tscn     Main scene: builds the lot, household, camera, HUD; network session; headless test
scripts/core/           Autoloads: GameClock, GameSettings (content settings), Czech grammar helper
scripts/sim/            Simulation: agents, needs, mood, traits, utility AI, mental state, depression, relationships
scripts/psyche/         Psyche model: personality, dispositions, condition profiles, modulations, explanations
data/conditions/        Mental-health condition profiles as data (JSON)
scripts/character/      Character creator back-end: data, schema, validator, codec, randomizer, morphs, skin
scripts/assets/         Runtime asset library, LSX decoder, procedural head, character assembly, animations
scripts/net/            Multiplayer session and protocol validation
scripts/audio/          Synthesizer, music data, sound recipes, AudioManager
scripts/world/          World builder, smart objects, camera, day/night, PsycheFX
scripts/ui/             HUD, settings menu (content settings, crisis help)
shaders/                Skin shader (subsurface scattering, procedural skin layers)
assets/src/             Source meshes from Blender in the LSX transfer format
assets/models/          Imported GLB models and manifest
audio/                  Rendered music and SFX (generated, not in git)
tools/                  Build tools: audio render, LSX import, preview rasterizer, Blender scripts
tests/                  Automated tests (one scene per system)
DEVLOG.md, AUDIT.md,    Working journals of the automated development runs (currently in Czech)
ROADMAP.md, CHECKPOINT.md
```

## Language

- Documentation, repository metadata and commit messages are in **English**.
- The game's player-facing text is in **Czech**, and so are most code comments. The Czech grammar system
  generates verb and adjective forms from each character's chosen grammatical gender.
- `DEVLOG.md`, `AUDIT.md`, `ROADMAP.md` and `CHECKPOINT.md` in the root are the live working journals of
  the automated development runs and stay in Czech for now. [docs/roadmap.md](docs/roadmap.md) is the
  maintained English version of the roadmap.
- Translating the code comments and adding an English localisation of the game are planned.

## License

No license has been chosen yet. Until one is added, all rights are reserved by the author.

- 18 Nov 2026: crowd LOD step 6 – baked blend shapes for distant characters (`tests/test_lod_bake` 54/54).
- 18 Nov 2026 (evening): crowd LOD step 7 – procedural fingers, feet and torso in the crowd LOD; fixed their lighting under body-shape morphs (`tests/test_procedural_lod` 81/81).
- 19 Nov 2026: household "cold war" between pairs of housemates and the "clear the air" action (`tests/test_cold_war` 72/72); truncated-save recovery tested across two processes.
- 4 Dec 2026 (evening): narrowed choices under anxiety – hard sentences are marked in words and a character may briefly freeze, never more than twice in a row; breaking up, withdrawing consent and seeking help are always free (`tests/test_choice_strain` 75/75).
- 5 Dec 2026 (evening): rooms and daylight B5b – built rooms are detected with all doors closed, windows bring daylight (full to the outside, half into a neighbouring room), appeal no longer leaks through walls, a sunny garden lifts the mood and a whole day in a windowless room weighs on it a little (capped by content settings), crowding in tiny rooms; buy mode shows room, area, brightness and appeal (`scripts/world/room_atmosphere.gd`, `tests/test_room_atmosphere.tscn` 80/80).
- 5 Dec 2026 (morning): place-bound triggers – in-play trauma imprints remember the room where they arose; entering it is a weaker cue, calm returns with support habituate, the AI prefers the same object elsewhere but is never banned (`scripts/world/places.gd`, `tests/test_place_triggers.tscn` 66/66).
- 6 Dec 2026 (morning): therapy as a process – booking through insurance (waiting list) or privately (fee), sessions off the lot shown publicly only as an errand, therapeutic alliance with ruptures and repairs, homework, diminishing returns, telling the household (support or stigma) (`tests/test_therapy` 144/144).
- 6 Dec 2026 (evening): a psychiatrist and medication – personal response, onset over weeks, side effects that usually fade, regular doses and co-payments, discontinuation symptoms when stopping abruptly vs. tapering, calming tablets with tolerance and dependence and a clear alcohol danger; therapy appointments can be cancelled ahead (`tests/test_medication.tscn` 188/188).
- 7 Dec 2026 (morning): server rules in the Settings panel – a "Server and players" section (offline / hosting / client), the server's rules and the differences against your own settings, a locked server cap on clients, and your confirmed protection level from the server including the countdown after your own attack (`tests/test_settings_server_rules` 78/78).
- 9 Dec 2026 (morning): floors and wall finishes B5d – per-room floors and wall finishes, reflectance-aware lighting, damp and mould in wet rooms, LotGrid v5 (`tests/test_surface_finish.tscn` 117/117).
- 7 Dec 2026 (evening): artificial light B5c – lamps with lumens, watts and colour temperature (bare bulb, table lamp, floor lamp, cool LED), lit only in occupied rooms after dusk, a power cut from unpaid energy darkens the house, mild evening moodlets, lamp running cost on the energy bill, server-driven lamp state in multiplayer; indoor items can now be placed in self-built rooms (`tests/test_room_lighting.tscn` 94/94).

- **Body drift (18 Dec 2026):** a character's muscle and body fat change slowly with how they live, on top of the
  creator build; can be switched off in Settings. See `docs/body-drift.md`; test `tests/test_body_drift.tscn`.
