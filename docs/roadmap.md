# Roadmap

English version of the live `ROADMAP.md` used by the automated runs, as of 23 October 2026 (after run 23).

Legend: ✅ done · 🟡 in progress · ⬜ planned · ⭐ next step

## (0) Character creator, the current priority

Eight steps, each one complete and tested. Principles and details are in
[character-creator.md](character-creator.md).

| Step | Content | Acceptance |
|---|---|---|
| ✅ **C1** | Data model and networking: `CharacterData` (identity, body, face, skin, hair, eyes, make-up, accessories, outfits per situation, voice, personality, aspirations, story, private predispositions and traumas); schema and catalogues; codec (dict, JSON, share code `LSC1.` with zlib and CRC-32, limits); migration v0→v1; validator (strict for the server, repairing for imports; name filter); randomizer with locks; undo/redo; Czech grammatical gender; deterministic `AppearanceResolver`; multiplayer join with your own character | Round trips and migration, validator fuzzing, appearance determinism, randomizer distribution, locks, undo/redo, hidden sensitive choices, multiplayer join, rejection and privacy |
| ✅ **C2** | Body: one neutral mesh (868-vertex quad control mesh) with 10 shape keys; morphs as deformation fields fitted by least squares; LSX v4 with int8 delta morph targets; Catmull-Clark matching Blender (error 3.6e-7); GLB blend shapes; `BodyMorphs` (height, leg length, head ∝ √height); joints through rest pose and inverse bind | `test_body_morphs` 62/62 |
| ✅ **C3** | Face: procedural `HeadBuilder` (3,890 vertices; eyelids, lips, ears and eyeballs as geometry), 29 morphs plus 3 asymmetry axes, body fat and muscle in the face, 62 blend shapes incl. in-between and corrective shapes, morph transfer to hair, schema v2 | `test_head`, `test_character_v2` |
| ✅ **C3+ A2** (run 13) | Anatomical neck base (C7, trapezius and neck–shoulder point measured against adult proportions) and `body.neck_length` (±15 mm, schema v4 with migration, linear head blend shape, crown height kept, randomizer); `loop_hit` returns the nearest hit | `test_neck_length` (36), `test_neck_seam` (56: seam at neck ±1 × fat/muscle × ±30° bend, linearity, no flips, anatomy, Catmull-Rom invariants); Blender renders inspected |
| ✅ **C3+ A** | Neck and head–body seam: body neck cut above a 16-vertex loop (raised neck base at the back), head neck band fitted to a Catmull-Rom curve through the loop, body blend shapes carried by the head neck, blended bone weights, matched normals, convex quad diagonals in the band | `test_neck_seam` (no gap or overlap at rest, for 12 random bodies and with the neck bent; no flipped triangles; no collar); Blender renders from 5 angles inspected |
| ✅ **C3+ B** (run 18) | Face polish: chin and lower-face projection (11 mm, linear with all morphs), a 30 mm eye opening with the corners leaving the eyeball (inner corner 15 mm from the face midline), fuller lips and a 2 mm wider mouth, a smaller `eye_size` range (no slit at −1), a corrective shape for eye distance × eye depth, head size weakly tied to frame in the randomizer (r ≈ 0.24, independent of gender). The head height turned out to be within the adult range (22.5 cm), so it was not changed | `test_head` 43 (extremes 4.07 mm), `test_skin` 61 (make-up landmarks match the head), `test_character_v2` 43 (head size × frame); Blender renders of 12 faces from 3–4 angles inspected (`docs/images/c3b-face-run18-*.jpg`) |
| ✅ **C4b+** (run 19) | Hair details: finer shell edge at the temples (split triangles, longest edge across the hairline 18 → 8.6 mm), irregular braids and locs that frame the face (≥ 8.5 cm from the midline), a full beard that ends under the jaw, without vertical columns or a gap under the lip; damping of extremes as a soft zone in the editor sliders moves to C6 | `test_hair` 60; Blender render of braids, locs, undercut with full beard, short beard and short hair inspected (`docs/images/c4bp-hair-run19.jpg`) |
| ✅ **Mental health axis 1** (run 20) | `PsycheModel`: personality P (6 axes, optional in schema v5), 9 dispositions D, condition profiles as data with limited, explained modulations and an acyclic coupling graph; only the residual (individuality, explicit personality) drives four MentalState hooks, so nothing is counted twice; values deferred (see [mental-health.md](mental-health.md#psyche-model-axis-1-run-20)) | `test_psyche` 93/93 |
| ✅ **C3++** (run 21) | Facial details and expressions: eyelash cards on the lid margins (34 + 18 per eye), a deeper mouth cavity with 10 + 10 teeth, gums and a tongue, limbal ring and pupil size; schema v6 (`face.lash_*`, `face.teeth_*`, `makeup.mascara`) with migration; expressions as `ex_*` blend shapes (blinks with an in-between shape, smile, frown, raised brows, jaw rotation up to 9°, pupil) transferred to brows, beards and hair; `SimVisual` blinking, emotion-driven expression and speech; slider latency back under 4 ms (caches) | `test_face_detail` 55, full regression of 21 suites; character budget 20,000 triangles; Blender renders of 8 expressions × 4 views and a mouth/lash close-up after fixes (`docs/images/c3pp-*.jpg`). Open: squarish corners of a fully open mouth |
| ✅ **C3++ fixes + C4c** (run 22) | Fixes from the run 21 renders: lens-shaped open mouth with rounded corners (jaw rotation fades towards the corners), Duchenne smile (corners, nasolabial fold, cheeks, lower lids), fuller lips with a Cupid's bow, smoother neck profile with the jaw open (extra bend 50° → 29°), fewer and wider eyelash cards in clumps with a darker root, mouth cavity coloured from the skin. Skin micro detail: pores, skin lines and wrinkles as a derivative-based normal perturbation with LOD, vellus fuzz, zone-based sebum and dryness; schema v7 `skin.type` / `oiliness` / `dryness` with migration | `test_skin_micro` 50, new run 22 shape checks in `test_face_detail`, full regression; Blender renders of expressions and four skin types on light to dark skin (`docs/images/c4c-*.jpg`) |
| ✅ **Household scaling** (23 October, main chat + run 23) | Crowded-household tuning (sensory profile, noise once per cooldown per sleeper, daily patience, soft stress ceiling, alcohol within a 16-hour window, growing panic refractory time, recovery in sleep, emergency sleep). Run 23: a **household matrix** of 4 / 6 / 8 characters × 4 seeds × 30 days with determinism (`test_household_matrix`), `MentalState.stress_sources`, and two fixes it found: crowd stress only while awake, and only bodily needs add stress during sleep | `test_crowded_household` 50/50, `test_household_matrix` (see testing.md) |
| ⭐ next run | **C5 clothing** (categories, cuts that follow body morphs as separate surfaces, PBR, changing clothes by situation, multiplayer replication), rounder corners of the open mouth, small items from run 22. Then an integrated pass (creator → a few days in game). Follow-ups for the matrix: controlled scenarios (support vs. isolation, sleep, stress), more seeds, the distribution of episode length and severity; slider latency (the public snapshot validates again) goes to C6 | clothing follows body morphs, choice by situation, outfit replication |
| ✅ **C4a** | Skin: `SkinModel` (Beer–Lambert with melanin, haemoglobin and carotene), `SkinLayers` (freckles, moles, acne, vitiligo, wrinkles, age spots, scars, tattoos, make-up, eyebrows, stubble), `skin.gdshader` (SSS, rest-pose masks, 8 tattoo motifs, LOD), schema v3 | `test_skin` |
| ✅ **C4b** | Hair, beards and eyebrows as hair cards: 16 hairstyles (cards, braids and locs as tubes, cornrows, shells for buzz cut, undercut and afro, bun, ponytail), 6 eyebrow shapes, 5 beard styles, receding hairline, strand-by-strand greying, dyed hair; morph transfer, shared mesh per style, threaded first build in the game | `test_hair` 55: budgets, no head penetration, face clear, hair lies on chest and back, eyebrow coverage, determinism (also threaded versus synchronous), morphs and bones, SimVisual; Blender render reviewed |
| 🟡 **C5** | Blender-authored meshes via LSX: 11 top styles, 8 bottoms, 7 shoe styles, dress and skin helpers, all 10 body morphs, seven PNG PBR materials. Active outfit selection works from character snapshot. Remaining: animation intersection polish, live commands and multiplayer wardrobe updates. | Test real mesh, texture, bind mapping and eventual live replication |
| ⬜ **C6** | Editor I: in-engine preview, appearance tabs, instant sliders, basic and advanced modes, random with locks, neutral presets, undo/redo, cinematic muted UI, fallback for weak hardware | Slider timing, undo/redo through the UI, locks |
| 🟡 **C7** | Editor II: identity, personality, story, templates, accessibility. ✅ Voice section (27 Oct 2026): pitch/timbre/tempo/roughness with live preview, own synthesized voice in conversations (`test_voice` 86) | Navigation without a mouse, hidden sensitive choices, share code from the UI |
| ✅ **C8a** (1 Dec 2026) | Main menu → character creator → game (offline, host, join with own character); spawn-data whitelist; launch config; return to menu from the game | `test_main_menu_flow` 102/102: end-to-end offline and real ENet join, spawn privacy, appearance determinism across 3 peers |
| ✅ **C8b** (2 Dec 2026) | Menu polish: UI scale, keyboard/gamepad focus graph, edit the last character from the menu, threaded hair/clothing builds in the menu with the confirmation waiting for the preview, notice when a server with topics off strips private character parts | `test_main_menu_c8b` 87/87 |
| ⬜ **C8 visual QA** | Render inspection of the menu and the creator (needs a GPU / windowed run – headless runs cannot capture them) | screenshot review |

## (a) Simulation core

- ✅ GameClock, six needs, stress, 15 traits including negative ones, mood with 11 emotions and moodlets,
  utility AI, player commands, headless tests.
- ⬜ More traits: manipulative, cowardly, narcissistic traits (never as a diagnosis).
- 🟡 **Mental health**:
  - ✅ Done: three-component anxiety, involuntary panic attacks with no lock-out, 7 coping strategies
    with trade-offs, exposure, intrusive thoughts, witnesses, depression (wanting, liking, vigour,
    burden).
  - ✅ Therapy as a process (6 Dec 2026) and a psychiatrist with medication and side effects (6 Dec 2026, evening). ✅ The clinic as a place in the city (13 Dec 2026: polyclinic with waiting room, 24/7 crisis centre, referrals; see [clinic.md](clinic.md)).
  - ⬜ Stigma of depression.
  - ✅ Traumas and triggers (3 Dec 2026, `TraumaMemory`): story and in-play imprints, cues, intrusive memories, bad dreams, avoidance, grounding and recovery. ⬜ Place-bound triggers (rooms), therapy at a clinic.
  - ⬜ Personality disorders.
  - ⬜ Self-harm and eating disorders, only through emotions and consequences, hidden by default.
  - ⬜ Dialogue with narrowed choices.
  - 🟡 **Expansion, one axis per run** (see [mental-health.md](mental-health.md#plan-one-axis-per-run)):
    1. ✅ a framework of 9 dimensions (run 20);
    2. social anxiety and fear of rejection;
    3. burnout and anxious depression;
    4. OCD;
    5. ADHD/ADD;
    6. bipolar disorder;
    7. autistic traits as profile axes.
  - ⬜ **EmotionPresenter** after C8. Adaptive music layers come earlier, together with axis 1.
- ✅ Grudges, guilt, apologies, reconciliation.
- ✅ **Household dynamics** (run 15): balancing of gains and losses, frictions (noise, bathroom, dishes)
  with cooldowns and trait irritability, complaints as conversation tone, shared moments, life events,
  mood of both (±20 pp), de-escalation, soft stress ceiling for arguments, drift and neglect, memory text
  by direction. Fixes the "cold war": 32 % arguments over 16 seeds × 14 days, relationships differ by
  personality. See [relationships.md](relationships.md#household-dynamics-household_dynamicsgd).
- ⬜ Skills, ownership ("my bed"), habits and routines; pathfinding with NavigationServer3D.

## (b) World, building, buying

- 🟡 Procedural starting lot.
- ✅ Lot grid and buy mode, saving the lot (B1).
- 🟡 Build mode: walls with reachability check (B2); characters path around built walls, purchases may not cut off paths, walls may not trap a character (B3); doors and windows cut into walls, passable doors, closing a door may not cut off paths or shut anyone in (B4a). Next: Blender door/window assets, door locks, floors, wallpapers and rooms.
- ⬜ A city with districts, including dangerous ones: bar, gambling hall, pawn shop, therapist and clinic,
  job centre.

## (c) Relationships and NPCs
- ✅ Romantic relationships and breakups (19 Nov 2026, `romance.gd`): dating → partners → ex, per-person satisfaction, rejection, pushy rule, heartbreak, awkward exes, MP consent guard. Next: infidelity and jealousy, gossip about breakups, a HUD status line, a confirmation dialog between players.

- ✅ Relationships with labels, arguments, insults with anti-griefing, confiding, help versus stigma,
  jealousy, grudges and apologies; household dynamics (run 15).
- ✅ Infidelity, suspicion, jealousy and confrontation (20 Nov 2026, `infidelity.gd`): flirt and spark, implied secret dates, being caught, rumours that reach the partner, confess / deny / caught lying / jealous scene, lasting betrayal consequences; breakup news as a rumour; relationship status line in the HUD.
- ✅ Betrayal aftermath (21 Nov 2026, `betrayal_wound.gd`): rumination, withdrawal, self-worth, trust scar and recovery; private to the owner, verified over real ENet.
- 🟨 Rivalry (love/status), slander as a weapon, manipulation with defense ✅ (21 Nov); slander across players (listener's owner decides, victim cap) ✅ (23 Nov); still open: workplace rivalry (needs careers). Gossip, infidelity, break-ups; romance (fade-to-black); support versus
  toxicity.
- 🟡 Worldview and identity in context: ✅ "who knows what" v1 – coming out as an optional process with
  acceptance / needs time / rejection, outing as betrayal and the strain of hiding (8 Dec 2026,
  `test_disclosure` 105/105); ⬜ more opinion axes, "live openly" action, binary trans history in the schema,
  NPCs outside the household.
- ⬜ Neighbour NPCs; the FCCS brain for long-term goals and dialogue.

## (d) Multiplayer

- ✅ Authoritative ENet server, protocol v3, private state, validation, rate limits, server-owned time with
  voting and emergency pause, chat, roster, spectator, late join.
- ⬜ Lobby, a household per player, saving server state, reconnect.
- ⬜ WebSocket for the web, packet limits, latency tests.
- ✅ PvP consent and visible server rules (3 Dec 2026): per-player levels off / soft / open, server cap,
  effective level = min(actor, target, cap), slander judged by its victim, 90 s delay before a recent attacker
  can raise protection, held characters keep the level, AI respects it; clients get a strict public snapshot of
  the server's content rules on join and on change (see [multiplayer.md](multiplayer.md)).
- ✅ Proposals between players (4 Dec 2026): date, flirt, secret date and reconciliation towards another
  player's character wait for that player's answer (yes / not yet / no, reciprocate / brush off / uncomfortable,
  accept / refuse, refuse and block); silence is not a refusal; see [relationships.md](relationships.md).
- ✅ Rules snapshot inside the settings panel (7 Dec 2026).
- ✅ NPC proposals to players through the same dialog (9 Dec 2026): NPCs ask out, flirt, propose secret dates and
  reconciliation to player characters; the player answers, the AI never answers for them; anti-spam limits.

## (e) Visuals

- ✅ Forward+, SDFGI, SSAO, SSIL, volumetric fog, AgX, day/night, PsycheFX, Blender bridge, Blender
  character and furniture, grey depression filter.
- ✅ Basic facial expressions and blinking as blend shapes (run 21).
- ✅ Cinematic perception (`PsycheCinema`, 11 Dec 2026): film pass under the HUD and a camera that feels
  heavy in depression, restless in anxiety and elevated mood, and sways when drunk; film-look and reduce-motion
  settings.
- ✅ Psychological sound (`PsycheSound`, 11 Dec 2026): the world's sound follows the own character's state
  (muffled in depression, harsh in rising anxiety, closed in with quiet ringing in panic, smeared when drunk); setting
  *Zvuk podle psychiky* Full / Soft / Off.
- ⬜ More assets and the city; gestures; foot IK; clothing by situation.

## (f) Audio

- ✅ Custom synthesizer, 5 songs, ambience, 3D object sounds, UI sounds, melancholy by mood, anxiety
  low-pass and heartbeat.
- ✅ Apartment ambience, tension layer, wordless raised voices in arguments, door slams (design v2).
- ✅ Music design v3 (run 17): the original songs are back, the night song sets the tone, a new morning song
  in its spirit.
- ✅ Footsteps, action sounds and creator music from the Audio Engine connector; door slams by stress and
  temperament (27 Oct 2026).
- ✅ Adaptive household music "Tíha" (27 Nov 2026): five synchronised 32 s loops (bed, money, conflict, low mood,
  secret) weighted by the private household-pressure snapshot of your own character, with hysteresis, smooth
  fades and a settings toggle; sounds for letters home and for leaving / returning. See [audio.md](audio.md).
- ⭐ Replace the fallback stems with the real Audio Engine renders once its file endpoint stops returning HTTP 429.

## (g) UI, saving, economy, stories

- ✅ HUD, content settings, content warning, crisis help.
- 🟡 Offline save/load + 5-minute real-time autosave, game-day autosave, auto-resume, previous-save backup/recovery and manual slots; server persistence and multi-version migrations pending.
- ⬜ Legal and illegal careers; an economy with debt, enforcement and poverty.
- ⬜ Emergent stories with lasting consequences; a character diary.
- ⬜ Later blocks proposed in the room, not scheduled yet: a fictional currency with integer amounts, a
  ledger with a hash chain, loans, taxes and enforcement as processes; a social-protection model; values and
  worldview (layer V of the psyche model) once something consumes them.

## Web version

A separate JavaScript port of the core rules with a pure DOM and CSS interface (no canvas or WebGL),
playable on phones, is hosted at <https://lifesim.peiti.workers.dev/>. The GDScript rules in this
repository remain the source of truth. The web port's source is not part of this repository yet.


- 28 Oct 2026: `test_extreme_fictional_household` watchdog finding closed by sharding (see docs/reviews/extreme-household-sharding-20261028.md); simulation speed unchanged. Next: H3 second-creator preview parity.

- 7 Nov 2026: H3 – asynchronous C5 wardrobe with frame-spread mesh realisation, client visual prewarm, clean server shutdown; the three-process game-path test passes 17/17 (five consecutive runs). Next: rendered preview ↔ spawn parity, then H4 multiplayer reconnect.

- 8 Nov 2026: H3 – rendered preview ↔ spawn parity on the async asset path (Xvfb GPU framebuffer, 78 checks): finished characters are pixel-identical to the editor preview; placeholder clothes never leave missing body regions; the hair-shell placeholder colour now matches the strand cards (was light tan over dark hair). Known: a dress waits as shirt + trousers. Next: H4 multiplayer reconnect/persistence.

- 8 Nov 2026 (evening): H4a – multiplayer reconnect: a dropped player's character waits (game default 120 s) and the player resumes the same character with a one-time, rotated token (server stores only its SHA-256); held characters are not reassigned and count toward the own-character limit; intentional leave is not held; broadcasts skip peers without a live ENet transport (fixes the "max channels: 0" errors). New test_mp_reconnect 72/72. Next: H4b networked host/server persistence (held/owned characters across a server restart), then DTLS.

- 2026-11-09: **H4b server world persistence done** — host/dedicated autosave and restore after restart, players resume with their token, private data stays server-side (`test_h4b_server_persistence` 110/110). Next: DTLS for the transport, multiplayer economy/world systems.


- 2026-11-09 (evening): **(c) relationships — gossip and rumours**: rumours from witnessed events, belief and
  distortion along chains, invented rumours from dishonest characters with grudges, exposure of the source,
  debunking by personal experience, content settings and listener stigma, saved with the household
  (`test_gossip` 106/106). Next: rivalry and manipulation on top of the network, a player command to confront or
  deny a rumour, then DTLS for multiplayer.

- 10 Nov 2026: (c) gossip — confronting the source (admit / deny / escalate) and denying rumours, AI confrontation fix, kind handling of denied panic attacks; test_gossip_confront 97/97.

	- 2026-11-11: **(0) character creation – geometry QA after the realism pass**: the nostril concavities were the cause of
	  the blend-shape error and the folded faces under the nose (fixed, plus a `nose_length × nose_tip_angle` corrective);
	  LOD0 triangle budgets accepted (head 19,000, character 28,500, hairstyle 40,000). Open: crowd LOD. See `docs/reviews/head-realism-regressions-20261111.md`.
	- 2026-11-11 (evening): **(0) eye-socket cap rebuilt** – the conjunctival ring and the posterior cap now use an
	  azimuthal-equidistant map around the eye axis (the latitude/longitude map reversed the azimuth at the deep
	  corners), two rings plus a pole fan; the fornix no longer closes with a blink. `test_head` 44/44, new
	  `test_eye_socket_cap` 14/14. See `docs/reviews/eye-socket-cap-20261111.md`.
	- 2026-11-12: **(0) neck under a lateral bend** – the neck-length ramp now ends below the jaw edge (chin → 1.605 m at
	  the side → base of the skull), fitted hold 13 mm, body-morph band on the neck 12 cm; `test_neck_seam` 60/60 (no
	  flipped triangles for a short neck × ±25° lateral bend, no collar). See `docs/reviews/neck-bend-20261112.md`.
	- 2026-11-12 (evening): **(0)/(e) crowd LOD, step 1** – automatic index LODs for the GLB meshes (borders kept,
	  blend shapes and skinning unchanged; face down to 196 triangles), three detail tiers in `SimVisual` by screen share
	  (expressions at 10 Hz, then hair shell instead of strand cards and a frozen expression), "Detail postav v dálce"
	  setting; `test_character_lod` 76/76. Next: per-style low-poly hair proxy and LODs for strand cards. See
	  `docs/reviews/crowd-lod-20261112.md`.
	- 2026-11-13 (morning): **(0)/(e) crowd LOD, step 2** – per-style hair proxy (1,344-triangle envelope of the
	  strand cards with skin and morphs) replaces the shared GLB helmet in tier 2; silhouette IoU vs. cards 0.914
	  (helmet 0.733), never worse than the helmet. `test_hair_proxy`. Next: LODs for strand cards and procedural
	  parts, blend-shape pruning, GPU/web measurement. See `docs/reviews/hair-proxy-20261113.md`.
	- 2026-11-13 (evening): **(0)/(e) crowd LOD, step 3** – strand cards for tier 1: thinned and widened cards with
	  outline protection, simplified scalp/afro shells, compact mesh with the same skin and blend shapes (all styles
	  327 k → 190 k triangles, silhouette IoU ≥ 0.965); braids and dreads keep full geometry. `test_hair_lod1` 185/185.
	  Next: tube-aware LOD for braids/dreads, brows/beard and procedural parts, blend-shape pruning in tier 2, GPU
	  measurement. See `docs/reviews/hair-lod1-20261113.md`.
	- 2026-11-17 (morning): **(0)/(e) crowd LOD, step 4** – braids, dreads and cornrows in tier 1 drop rings along the
	  strand (Douglas–Peucker, cross-section unchanged, error ≤ min(4 mm, ½ radius)): 23 k → 15 k, 28 k → 14 k,
	  11 k → 4 k triangles; all styles 327 k → 166 k; concurrent builds verified. `test_hair_lod1_tubes` 44/44,
	  `test_hair_lod1` 205/205. Next: brows/beard LOD, blend-shape pruning in tier 2. See
	  `docs/reviews/hair-lod1-tubes-20261117.md`.
	- 2026-11-17 (evening): **(0)/(e) crowd LOD, step 5** – eyebrows and beards in tier 1: about half of the cards,
	  widened by 1/keep, strand random rescaled so the per-character density works identically at every distance
	  (fixes the unaudited fallback version, which made thin brows denser with distance); moustache stays full.
	  `test_facial_lod1`. Next: blend-shape pruning in tier 2, LOD of procedural parts, then rotation to (b) world /
	  (c) relationships. See `docs/reviews/facial-lod1-20261117.md`.

- 18 Nov 2026: crowd LOD step 6 – blend shapes baked into static meshes at tier 2 (worker thread, exact restore). Next: LOD of procedural parts, then rotation to (b) world / (c) relationships.
- 18 Nov 2026 (evening): crowd LOD step 7 – procedural fingers/feet/torso get index LODs and tier-2 baking; fixed wrong GPU normals of these parts (RELATIVE -> NORMALIZED blend shapes). Next: rotation to (b) world / (c) relationships.
- 19 Nov 2026: rotation to (c) relationships – household "cold war": pair-level tension/cold-war states with avoidance, same-room tension and bystander atmosphere, and the risky "clear the air" action (breakthrough / truce / blow-up, diminishing returns for repeated cycles). `test_cold_war` 72/72 + soak. Also: truncated-save recovery tested across two processes. Next: (b) world (lot grid / build-buy) or (c) rivalry and breakups.

- 20 Nov 2026 (evening): **(b) B1 lot grid and buy mode** ✅ – `LotGrid` (0.25 m grid, walls, door corridors, access zones, no access through walls, indoor/outdoor, rugs), 22-item catalogue with price tiers, item quality (sleep/comfort/fun) and appeal (mood), household budget with resale, save section with dry-run validation and refund cap, server-authoritative multiplayer with public snapshots, buy-mode UI (B). `test_lot_buy` 111/111. Next in (b): build mode (walls, doors, floors), Blender assets for catalogue items; then rotation to (c) rivalry/manipulation and betrayal → psyche.
- 21 Nov 2026 (morning): **(c) betrayal aftermath** ✅ – `BetrayalWound` psyche axis: acute pain, trust scar and processing; rumination and intrusive questions, withdrawal and avoidance of the partner who cheated and the affair partner, a self-worth hit scaled by the private self-belief slider (the slider itself never changes), alcohol numbs then rebounds (with tolerance), hypervigilance in the next relationship, reminders (seeing them together, gossip), recovery through confiding, journalling, therapy and accepted apologies. `test_betrayal_wound` 102/102, real two-client ENet privacy test 13/13. Next: rivalry and manipulation, then (b) B2 build mode.
- 21 Nov 2026 (evening): **(c) rivalry and manipulation** ✅ – `Rivalry`: directed love/status rivalries from real sources, server-picked slander through the gossip network with listener defense, exposure and payback, "bury the hatchet", manipulation defense in `SocialPressure`, save v1 (strict + tolerant), server validation, HUD lines. `test_rivalry` 152/152. Next: (b) B2 build mode and Blender catalogue assets.
- 22 Nov 2026 (morning): **(b) B2 walls** ✅ – walls in `LotGrid` v2 (edges of the 0.25 m grid, 0.5–20 m, no overlap/crossing, not through house walls, furniture or access, no sealing off use points – BFS from the street), 240 kr/m with 24 h full refund, save v2 + v1 migration, server authority with its own rate limit, wall nodes with collision, wall tool (T) in the furnishing panel; `test_lot_walls` 128/128. Next: B3 pathfinding + doors.
- 22 Nov 2026 (evening): **(b) B3 navigation around built walls** ✅ – `LotNav` (grid BFS + smoothing, only when a built wall blocks the straight line), unreachable targets abort and are remembered for 2 game hours, walled-in characters escape, purchases/moves are checked for reachability, walls cannot trap a character; `test_lot_nav` 85/85. Next: (c) rotation or B4 doors/windows.
- 24 Nov 2026 (morning): **(b) B4b door locks** ✅ – `LotGrid` format v4 lock per door (unlocked / everybody /
  one character), per-character navigation views, no trapping and no cut-off items for household-wide locks, key
  rules on the server (own character only, abandoned locks can be cleared), relationship and memory consequences
  of being locked out, door lamp, buy-mode buttons. Blender door/window assets remain open.
- 23 Nov 2026 (morning): **(b) B4a doors and windows** ✅ – openings as wall attributes (`LotGrid` format v3), doors passable for the reachability BFS, pathfinder and `LotNav`, windows solid but add appeal, door clearance, closing a door checked like building a wall, save v3 with v2 migration, server-authoritative `open`/`unopen`, wall nodes with frames, glass and a door leaf that swings open near a character, Door/Window tool in buy mode; fixed the reachability BFS so a wall along the lot boundary separates the lot from the street. `test_lot_doors` 147/147.
- 23 Nov 2026 (evening): **(c) slander across players** ✅ – when the listener belongs to another player the AI no longer decides whether they believe it: the impact is deferred and the owner chooses believe / don't believe / tell the victim (default after 12 game hours: half in doubt); at most 3 slanders a day about a player's character; server-validated verdict RPC, owner-only list, HUD commands (`test_slander_cross_player` 97/97).

## Update 24 November 2026 (evening)
- (c) Workplace rivalry ✅ via promotion contests and scheming (K1).
- (g) Legal careers K1 ✅ (five tracks, shifts off the lot, sick days, firing, job search, wages into the household budget). Next in (g): living costs and debt, illegal careers (K2).
- (g) Living costs and debt ✅ (25 Nov): rent, metered energy, food, autopay, tab/empty pantry, late fees, power cut, eviction notice, bailiff; bank loan and secret loan shark; unemployment benefit; financial stress and money arguments. Next in (g): illegal careers (K2), gambling tied to the addiction system, actual eviction/moving out.
- (g) Gambling with real money ✅ (26 Nov): stakes from the household budget, negative expected value, chasing losses, hidden losses discovered at home, confession, self-exclusion register with relapse, daily limit, server validation (docs/gambling.md). Next in (g): illegal careers (K2) and actual eviction.
- (g) Grey economy and petty crime K2 ✅ (27 Nov): cash-in-hand jobs, fencing, shoplifting off the lot; police attention, fines (unpaid → bill → bailiff), criminal record lowering job chances, benefit checks, secret income found out at home, confession, pledge to quit; AI only under financial pressure; server validation; private data. See [grey-economy.md](grey-economy.md).

## Update 25 November 2026 (evening)
- (b) **B4b-2** ✅: Blender door leaf and window models replace the procedural boxes (fallback kept); AI characters lock the door of a small room for privacy while showering, withdrawing into bed or sleeping, and unlock it themselves; knocking gets an answer that depends on the activity and the relationship, and a player's own character never answers automatically. Next in (b): B4b-3 forcing doors and break-ins, wall cut-away camera.

## Update 26 November 2026 (evening)
- (b)/(c) **B4b-3** ✅: sulking behind locked doors after arguments, forcing locked doors (players and, rarely, angry AI) with lasting consequences, broken doors that cannot be locked until repaired (budget or a locksmith when the household can pay). Save format `dynamics.privacy` v2 with v1 migration. `tests/test_door_force` 82/82.
- Remaining in B4b: wall cut-away by the camera, broken-door visuals and replication to clients, break-ins from outside.
- Next: (f) adaptive music driven by household tension (debt, arguments, depression); later in (g) actual eviction and a pawn shop / gambling venue in the city; in (b) wall cut-away by the camera.

## Update 28 November 2026 (morning)
- (c)/(g) **Money-secret gossip** ✅: true rumours `gambling` (gated by the addiction content setting, no detail when said aloud), `dirty_money` and `police` are created by the household members who discovered hidden gambling losses, hidden gig income or a police letter. Confessions create no rumour. A money rumour that reaches an adult at home can expose a still-hidden secret immediately (chance 0.5 × belief). Test `test_money_gossip` 53/53.
- Next: a `debt` rumour from loan-shark visits, actual eviction, relapse and how others react to it; camera wall cut-away in (b).

## Update 28 November 2026 (evening) — character creator re-planned

Character creation is the priority again until it is finished. Remaining runs, each one complete and tested:

1. ✅ **C7b** personality and story section (distinct traits with budget and conflicts, aspirations, family, childhood, past jobs, hometown, backstory, optional hard experiences gated by content settings, honest effect explanations) — `tests/test_story_editor` 106/106.
2. ✅ **C6a** editor shell: tabs Body / Face / Skin / Hair / Clothing / Identity / Personality / Story shared by creator and editor, basic/advanced mode, keyboard and gamepad tab switching and 5 % slider steps, UI scale 0.8–1.6, 320 px layout — `tests/test_editor_shell` 84/84.
3. ✅ **C6b** preview stage: studio/day/night/interior lights, still/idle/walk/phone/reading poses, smooth zoom body → face, yaw slider and drag, per-group slider apply budget — `tests/test_character_preview_stage` 126/126.
4. ✅ **C6c** random character with locks (groups and single fields, private mind never randomised), neutral body/face-outline presets, templates from the UI (file and share code; look-only by default, mental health only on explicit opt-in) — `tests/test_character_toolbox` 79/79.
5. ✅ **C5-fin** clothing in play (30 Nov 2026 evening): outfit by situation (sleep, sport, work shift, back to everyday by day), manual change in game (`dress_*`), depression can keep a character in pyjamas (never with the topics off), public `net_outfit` replication, save; test_outfit_situation. Still open from the original C5-fin list: sleeve-weight render QA and raised-arms / sitting poses in the preview.
6. ✅ **C7c** identity polish + aspirations as AI goals (1 Dec 2026 morning): addressee tokens and pronouns in dialogue, nickname only from close characters, multi-word first names, live name-filter feedback with suggestions in the creator (incl. nickname), aspirations as bounded AI goals with guards against rewarding harmful actions, daily fulfilment and drift moodlets, career drive — `tests/test_identity_aspiration.tscn` 85/85.
7. ⭐ **C8** (next run) integration (menu → editor → game, offline and multiplayer join) and sensitivity audit.

## Update 2 Dec 2026 (evening)

- ✅ **B5b rooms and daylight** (5 Dec 2026): `LotGrid.rooms_layout` (all doors closed, windows to the outside or a neighbouring room), daylight factor × sun, wall-aware appeal, *daylight* / *a whole day in the dark* moodlets with a small effect on depressive burden (capped by content settings), crowding, room info in buy mode (`scripts/world/room_atmosphere.gd`, `tests/test_room_atmosphere.tscn`). Next in B5: floors and wallpapers, lamps as artificial light.
- ✅ **B5c artificial light** (7 Dec 2026): bought lamps with lumens, watts and colour temperature; illuminance per room; lamps switch on in occupied rooms at dusk; a power cut darkens the whole house; mild evening moodlets (dark evening, no power, bare bulb, cosy warm light); running cost on the energy bill; server-driven lamp state replicated to clients; built rooms count as indoors for indoor items (`tests/test_room_lighting.tscn` 94/94). Next in (b): floors and wallpaper, ceiling fittings, light switches / forgotten lights.
- ✅ **B5d floors and wall finishes** (9 Dec 2026): five floors and six wall finishes bought per region (LotGrid v5 with anchors, newest wins on merge), price per m² computed by the server, flat appeal per room, wall reflectance changes lamp and daylight levels, damp and mould in wet rooms (strip for free or replace), procedural PBR textures, cutaway-aware wall overlays, buy-mode tool (`tests/test_surface_finish.tscn` 117/117). Next in (b): ceiling fittings and light switches, a cleaning action, footstep noise by floor, Blender light fittings.
- ✅ **B5 light fixtures from Blender** (18 Dec 2026): the four catalog lamps as GLB models (bare bulb on a stand, ceramic table lamp, floor lamp with a linen shade, LED uplighter; 1.8–2.3 k triangles, real sizes) with per-lamp emissive bulb/shade/diffuser and the light in the model's `LightSocket`; procedural fallback; lighting rules unchanged. Plus reusable clinic and pub props (not placed yet). `test_light_fixture_assets` 116/116, `test_venue_props` 68/68.
- ✅ **B5a wall cutaway**: walls between the camera and the selected character (or the camera's focus point)
  drop to 0.5 m; modes *Cut near character* / *Lowered* / *Full* (key C, Settings). Client-side presentation
  only. All house walls are now full height. Open: render inspection, cutting long walls per segment.

## Update 3 Dec 2026 (morning)

- (a) Core: trauma and triggers (`scripts/sim/trauma_memory.gd`, `tests/test_trauma_memory.tscn` 107/107). Story
  traumas from the character creator now have effects in play; strain in play can leave new imprints.
- Next: place-bound triggers and a therapist at the clinic (city), the narrowed dialogue choices under anxiety,
  render QA of the wall cutaway once Blender is reachable.


## Update 4 Dec 2026 (evening)

- ✅ (a) Core: **narrowed choices under anxiety** (`scripts/sim/choice_strain.gd`,
  `tests/test_choice_strain.tscn` 75/75). Hard sentences stay visible and selectable but are marked in words; a
  character may briefly freeze (never more than twice in a row); breaking up, withdrawing consent and seeking help
  are always free. See [mental-health.md](mental-health.md).
- Next: place-bound triggers (rooms), a therapist at the clinic (city), render QA of the wall cutaway once
  Blender is reachable; in multiplayer the server rules in the Settings panel.
- ✅ (a) Core: **place-bound triggers** (`scripts/world/places.gd`, `TraumaMemory` place, `tests/test_place_triggers.tscn`
  66/66). In-play imprints remember the room where they arose; entering it is a weaker cue, calm returns habituate,
  the planner prefers objects elsewhere (never a ban; critical needs first). Next: therapist/clinic once the city exists.

## Update 6 Dec 2026 (morning)
- ✅ (a) Core: **therapy as a process** (`scripts/sim/therapy.gd`, `scripts/sim/therapy_hooks.gd`,
  `tests/test_therapy.tscn` 144/144). Public (waiting list, covered course) or private (fee) route, off-lot sessions
  with a masked public label, therapeutic alliance with rupture and repair, focus-based homework, diminishing returns,
  telling the household (support or stigma). See [mental-health.md](mental-health.md).
- ✅ (a) Core: **psychiatrist and medication** (`scripts/sim/medication.gd`, `scripts/sim/medication_hooks.gd`,
  `tests/test_medication.tscn` 188/188): booking, neutral off-lot visits, decisions from the actual state, onset over weeks,
  personal response and switching, side effects and blunting, regularity and co-payments, abrupt stop vs. tapering,
  calming tablets with tolerance, dependence, rebound and the alcohol danger; therapy appointments can be cancelled ahead.
- Next: server rules in the Settings panel (d) or lamps, floors and wallpaper (b); the clinic as a place in the city.

## Update 7 Dec 2026 (morning)
- ✅ (d) Multiplayer: **server rules in the Settings panel** (`scripts/ui/settings_menu.gd`, `ServerRules` v2,
  `NetSession._s2c_pvp_state`, `tests/test_settings_server_rules.tscn` 78/78). A "Server and players" section shows
  who decides what (offline / hosting / client), the server's rules and the differences against your settings, notes
  under each content option, a locked cap on clients, and your confirmed protection level with the countdown of the
  delay after your own attack. See [multiplayer.md](multiplayer.md#server-rules-in-the-settings-panel-7-dec-2026).
- Next: (b) lamps, floors and wallpaper (Blender assets); (a) the clinic as a place in the city; in (d) NPC proposals to
  players through the same dialogue and persisting the PvP level of held characters across a server restart (H4b).

## Update 8 Dec 2026
- ✅ (a) Social deprivation from long isolation (see [mental-health.md](mental-health.md)).
- ✅ QA fixes from the ChatGPT native-export pass (#665): **Continue** after returning to the menu now finds the
  autosave (one save-directory rule in `scripts/save/save_paths.gd` shared by the menu and the world); leaving the world
  no longer triggers a `multiplayer_peer` error (the world and its characters disconnect from the `GameClock` autoload);
  the seated pelvis height is back at 0.50 m; the LOD test no longer reads script sources. New
  `tests/test_menu_save_directory.tscn` 31/31.
- Next: rotation to (c) relationships or (b) floors, wallpaper and Blender light fittings; split
  `test_household_resume` so it fits the tool time limit.

## Update 9 Dec 2026
- ✅ (b) B5d floors and wall finishes (see [world-building.md](world-building.md#floors-and-wall-finishes-b5d-9-dec-2026)).
- Next: rotation to (d) multiplayer or (e) visuals; in (c) the "prejudice" content switch and an ENet test of coming out.

## Update 10 Dec 2026
- ✅ (c) "Prejudice about identity" content setting (full / muted / off) for the coming-out system, decided by the server in multiplayer and shown in the server rules (ServerRules v2); first ENet test of coming out to another player's character. See [relationships.md](relationships.md#prejudice-about-identity-content-setting-10-december-2026).
- Next: (e) visuals when Blender is reachable (light fittings, visual QA of finishes); otherwise (a) the clinic as a place, (b) a "scrub the mould" action with costs, or (c) a "live openly" action.

## Update 10 Dec 2026 (evening)
- ✅ (a) What the household sees of someone's low mood: noticing from behaviour, support / brushed-off support /
  dismissal / avoidance, masking with a cost (see [mental-health.md](mental-health.md)).
- Blocked this run: (e) visuals (Blender connector unavailable), (f) transfer of the real Audio Engine score renders
  (HTTP 429 from the audio host to the game server).
## Update 12 Dec 2026
- ✅ (g) Emergent stories, step 1: a private life chronicle per character (beats → arcs → chapters with lasting
  scars) and a real diary written by the journaling action (see [life-chronicle.md](life-chronicle.md)).
- Known: `tests/test_multiplayer.tscn` check "client clocks take over the pause" fails in this environment also
  with the previous code (A/B run) – a timing flake of unreliable clock packets, tracked separately.
- Next: (g) consequences that feed back from chapters (reputation, gossip about known chapters), the clinic as a
  place, or (e) visuals when Blender is reachable.

## Update 12 Dec 2026 (evening)
- ✅ (a) Own places and habits: emergent "my bed" / "my spot on the sofa" from real use, partner sharing, intrusion
  seen / found out / displaced with understanding when there was no other option, worse sleep elsewhere, "no bed of
  my own" (see [territory.md](territory.md)).
- ✅ Multiplayer: clock speed changes are sent reliably with an epoch; the previously flaky pause check passes.
- Next: (b) the clinic as a place in the city, (e) visuals when Blender is reachable, (g) consequences that feed back
  from life chapters.

## Update 15 Dec 2026 (morning)
- ✅ (g) Career comeback (15 Dec 2026 evening): gap in the CV, positive reputation from rumours, asking for a
  reference (server picks the voucher; another player's character decides itself), lying in the interview with a
  trial-period check window, 10-shift trial period with the voucher sharing risk and gain, comeback with a true rumour
  and the earlier level restored (see [career-comeback.md](career-comeback.md)).
- ✅ (c) Clinic secret v1.1 (review Grok #710): a player-controlled listener can tell the victim (three tones, server
  validated); repeated outing of the same rival is damped; judging the victim brings the teller nothing.
- Next: (e) visuals when Blender is reachable (clinic model, waiting room); (g) comeback reputation in careers.

## Update 14 Dec 2026 (evening)
- ✅ (g)/(a) Learned silence after brush-offs: per person, per theme and general; fewer AI attempts to open up, harder
  acceptance of offers, a narrowed choice after repeated brush-offs; ways out through being heard, apologies, offers,
  therapy and time (see [learned-silence.md](learned-silence.md)).
- Next: (e) visuals when Blender is reachable; (c) "tell the victim" for a listener who is a player and diminishing
  returns for repeated outing of the same rival (Grok #710); (g) comeback reputation in careers.

## Update 14 Dec 2026 (morning)
- ✅ (c) Clinic secret: outing a rival met at the polyclinic as a dirty move in rivalry – mutual hostage, listener
  reactions (condemn / uneasy / rare stigma), victim learns only if told and can retaliate; no gossip rumour, no
  effect on therapy (see [clinic-secret.md](clinic-secret.md)).
- Next: (e) visuals when Blender is reachable (clinic model, waiting room); (g) comeback reputation in careers and
  learned silence after brush-offs; a player-listener action to tell the victim.

## Update 13 Dec 2026 (evening)
- ✅ (g) Chapter echo: closed life chapters feed back – wounds that the household knows about, offers to talk and
  talking about what happened (relief, processing, brush-offs), reputation through true gossip (never mind or
  identity), a positive comeback story for a resolved crisis (see [chapter-echo.md](chapter-echo.md)).
- ✅ Loneliness in hostile households: safe remote contact is preferred when the company need is low; loneliness does
  not grow during sleep.
- Next: (e) visuals when Blender is reachable (clinic model, waiting room); comeback reputation in careers; learned
  silence after brush-offs.

## Update 13 Dec 2026 (morning)
- ✅ (b) The polyclinic as a place in the city: shared building with wings, waiting-room encounters, a 24/7 crisis
  centre (acute stabilisation, a plan for bad moments, a referral that shortens the public wait for therapy); AI only in
  an acute crisis (see [clinic.md](clinic.md)).
- Next: (e) visuals when Blender is reachable (a polyclinic exterior/interior asset is a natural candidate), (g)
  consequences that feed back from life chapters, (c) whether a shared clinic secret can later be misused in rivalries.

- ✅ (b) 16 Dec 2026: pub "U Viaduktu" as a city place (see [pub.md](pub.md)). Next: 3D interior when the Blender connector is available; shared-place presence of other households' characters.

- 16 Dec 2026 (evening): (c) ClinicSecret v1.2 – tell the victim by text even when they are away or asleep (inbox,
  snapshot v2 with migration), open review points tested (cross-listener damping, bounded retaliation loop, save/load
  privacy), pub seed determinism test. Blender still unavailable → (e) postponed again.


- 17 Dec 2026: pub v1.1 (closing time, paid short visits, soft-drink streak relief, drinking-gossip cap, public ban line, snapshot v2).

- 17 Dec 2026 (evening): (d)/(c) pub regulars – six named people from other households of Podviaduktí with schedules, bonds, loans, district talk and rivalry (see [pub-regulars.md](pub-regulars.md)). Next: pub interior and 3D regulars when Blender is available; body composition driven by long-term behaviour (review Grok #728/2); regulars outside the pub.

### 18 Dec 2026 — (a) Body drift ✅
- Muscle and body fat drift slowly with long-term behaviour (exercise, walking, eating when not hungry, alcohol,
  short sleep, long stress) on top of the creator build, with a set point and fitness (less fatigue). Not eating never
  makes a body thinner; no numbers, no rewards, no penalty for body fat; can be switched off. See `docs/body-drift.md`.
- Next: physical jobs count as movement; gym / sport in the city; ageing of the body over game time.
