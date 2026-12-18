# Life Simulator – Roadmap

Working title: **Life Simulator** (final name later).

**Goal:** the most realistic adult life sim possible, with multiplayer, in Godot 4.7 (Forward+).
- **Tone:** raw, believable life including its dark sides: conflicts, breakups, infidelity, debt, addictions with
  real consequences, petty crime, illness and death, black humour, profanity.
- **Limits:** intimacy only implied / fade-to-black; nothing involving minors in adult themes; no glorification of
  violence.
- **Mental health:** a deep, sensitively handled system (inspired by Hellblade, Celeste, Disco Elysium).

> Note: this roadmap reflects the plan up to run 23 (23 October 2026). Current work order and status are in
> [docs/implementation-sequence.md](docs/implementation-sequence.md) and `CHECKPOINT.md`.

Legend: ✅ done · 🟡 in progress · ⬜ planned · ⭐ next step

## (0) CHARACTER CREATION – current priority (split into 8 runs, each complete and tested)

Principles (including ChatGPT's comments, message 38):
- **CharacterData is the single source of truth** (appearance, identity, personality, history). It is versioned and
  migrated.
- Appearance is an explicit attribute, **never derived from the name**.
- Body, identity, pronouns, orientation, voice and clothing are **independent axes**:
  - no "race" option and no ethnic archetypes;
  - no coupling of sex ↔ height ↔ hair ↔ voice ↔ clothing;
  - no link from identity to personality or diagnosis.
- Data is normalised (0..1 / −1..1) or in physical units (cm, years), and the UI has soft limits.
- Characters are 18+.
- Sensitive options (traumas, predispositions) appear only according to the content settings. Leaving them empty
  means default, and they are never a bonus or penalty for a particular identity.
- Czech grammar:
  - Grammatical gender (on/ona/ono/oni) is a separate choice, and verb forms are generated from it.
  - ono/oni are opt-in only, and the editor shows a sentence preview (`Grammar.preview`).
  - A "neutral paraphrase" mode (no gendered participle) comes in C7 (ChatGPT review 49).

| Run | Contents | Acceptance tests |
|---|---|---|
| ✅ **C1** (run 7) | **Data model and network**:<br>• `CharacterData` v1: identity, body, face, skin, hair, eyes, make-up, accessories, clothing by situation, voice, personality, aspirations, backstory, private predispositions and traumas.<br>• Catalogues and ranges (`character_schema.gd`).<br>• Codec: dictionary, JSON file, share code `LSC1.` with zlib + CRC-32, limits.<br>• Migration v0 → v1 (old household: sex/colour → explicit attributes).<br>• Validator: strict for the server, repairing for import; name filter for control/bidi/invisible characters, lengths and scripts.<br>• Sensible random generator with locks, undo/redo history, Czech grammatical gender, deterministic `AppearanceResolver`.<br>• Integration: household from CharacterData; SimVisual from appearance (no longer from a hash of the name); MP: the client sends its character code in hello, the server validates it, the public snapshot is replicated and private data goes only to the owner. | Round-trip and migration, validator fuzzing, appearance determinism, generator distribution, locks, undo/redo, hiding of sensitive options, MP join with own character + rejection of invalid data + privacy |
| ✅ **C2** (run 8) | **Body**:<br>• One neutral mesh (868-vertex quad control mesh) with 10 shape keys: linear frame/shoulders/chest/bust/waist/hips (weight −1..1 around the default) + asymmetric muscle/fat pairs.<br>• Morphs are deformation fields over a node tree, computed on the fine mesh and transferred by least squares.<br>• **LSX v4**: int8 delta-coded morph targets, quad part + per-face material, limits; v3 stays readable.<br>• Import: Catmull-Clark (= Blender, error 3.6e-7) + normals for every morph → GLB with blend shapes (NORMALIZED).<br>• `BodyMorphs`: data → weights; crown height = height_cm; leg length by thigh scaling; head ∝ √height.<br>• SimVisual: blend shapes; shoulder/hip joints through rest + inverse bind (no double offset). | test_body_morphs 62/62: blend shape values = data, height/legs/head, budget (character 10,800 tris), normals after morphing, CPU skinning, v3 compatibility, corrupted data, performance 0.11 ms |
| ✅ **C3** (run 9; visually run 10b, with reservations) | **Face**:<br>• Procedural head (`HeadBuilder`, fixed topology of 3,890 vertices): skull; eyelids and lips as real geometry; ears with helix and concha; eyeballs with cornea.<br>• 29 morphs + **3 asymmetry axes** (eyes / nose and mouth / jaw), plus body fat and muscle in the face.<br>• 62 blend shapes: linear, ±, **in-betweens** for nose length, **corrective shapes** nose×bridge and nose×tip.<br>• Hair takes over skull morphs by transfer; the body neck is narrowed under the head neck.<br>• `FaceMorphs` (data → weights), SimVisual.<br>• **Schema v2** (head_size, hidden flag on scars/tattoos, dimple 0..1) with migration v1→v2.<br>• ChatGPT review 48/49: snapshot allowlist, 128-bit uid assigned by the server, `repaired()` never {}, Unicode XID, [ ] in texts, crown precision. | test_head 43/43 (blend × exact shape typically ≤ 1.2 mm, 48 extreme combinations without skin–eye or lip penetration, 0 folded faces, symmetry, server×client determinism, 0.17 ms), test_character_v2 39/39 (corpus of 42 names, crown over 6,405 combinations ≤ 0.0013 mm) |
| 🟡 **C4a** (run 10) | **Skin**:<br>• SkinModel: Beer–Lambert melanin/haemoglobin/carotene, one continuous function.<br>• SkinLayers: freckles, moles, acne with post-inflammatory pigmentation, vitiligo; wrinkles and age spots from age + weathering; scars and tattoos at calibrated surface points; make-up, eyebrows, stubble.<br>• `skin.gdshader`: SSS, masks in rest coordinates (CUSTOM0), 8 tattoo motifs, LOD.<br>• Schema v3 `skin.detail_seed` + migration.<br>• C3 follow-up: in-betweens/quantisation by test; rasterised sheet `res://previews/c3_face_sheet.png` (awaiting human review). | test_skin 57/57: continuity, spectrum, saturation/hue over 1,386 combinations, determinism across the network, position on the surface, shader compiles, CUSTOM0 = rest |
| ✅ **C3+ A** (runs 11–12) | **Neck and head–body seam**:<br>• The body neck is cut above a loop (16 vertices; neck base raised at the back – trapezius, C7).<br>• The head's neck band is fitted onto a Catmull-Rom curve through the loop.<br>• Body blend shapes on the head neck: the seam follows fat, muscles, shoulders and morphs of the whole neck tube.<br>• Bone weights blended with the body, normals matched to the body, convex diagonals in the band. | test_neck_seam 32/32: no hole or penetration in the base, for 12 random bodies or when bending the neck; 0 inverted triangles; no collar. Blender render 8 characters × 5 views inspected by eye (docs/images/c3-neck-seam-run12-*.jpg) |
| ✅ **C3+ A2** (run 13) | **Neck – anatomy and length**:<br>• Neck base and trapezius raised by a direction-dependent field (front 4 / sides 30 / back 46 mm), based on GLB measurements against anthropometry (C7 0.868 H, neck–shoulder point, jugulum 0.82 H).<br>• Slider `body.neck_length` −1..1 (±15 mm ≈ ±16 % of the front neck) as the linear head blend shape `b_neck_len`: a ramp from the seam to the chin/occiput; eyes, mouth and hair move with the head; the seam edge does not move.<br>• Schema **v4** + migration v3→v4; crown still = height_cm; randomiser N(0; 0.3).<br>• Robust `loop_hit` (review #111). | test_neck_length 36/36, test_neck_seam 56/56 (seam at ±1 × fat/muscle × bend ±30°, linearity, 0 flips, anatomy, Catmull-Rom); Blender render 6 characters × 5 views inspected (docs/images/c3-neck-length-run13-*.jpg) |
| ✅ **C3+ B** (run 18) | **Face polish**:<br>• Chin and sub-lip projection 11 mm (weight from the default head → linear with morphs).<br>• Eye opening 30 mm with the corners outside the eyeball (inner corner 15 mm from the centre, lacrimal lake).<br>• Fuller lips and a 2 mm wider mouth.<br>• Smaller eye_size range (−1 is no longer a slit); corrective shape for eye distance × depth.<br>• Generator: head size weakly correlated with frame (r ≈ 0.24, independent of gender).<br>• Head height measured at 22.5 cm = within norm (unchanged). | test_head 43/43 (extremes 4.07 mm), test_skin 61/61 (make-up = head), test_character_v2 43/43; Blender render 12 faces × 3–4 views inspected (docs/images/c3b-face-run18-*.jpg) |
| ✅ **C4b+** (run 19) | **Hair detail**:<br>• Shell edge at the temples: triangles split along the line, longest edge 18 → 8.6 mm.<br>• Irregular braids and dreadlocks that frame the face (≥ 8.5 cm from the centre).<br>• A full beard ends under the jaw, with no columns and no gap under the lip.<br>• The soft zone for slider extremes moved to the C6 editor. | test_hair 60/60; Blender render of braids, dreadlocks, undercut with full beard, goatee and short hair inspected (docs/images/c4bp-hair-run19.jpg) |
| ✅ **Psyche axis 1** (run 20) | `PsycheModel` (scripts/psyche/):<br>• Personality P: 6 HEXACO-like axes, optionally in schema **v5** `personality.hexaco`, otherwise derived from traits.<br>• 9 dispositions D.<br>• Anxiety and depression profiles as data (`data/conditions/*.json`; legacy numbers unchanged).<br>• Modulations add/mul/threshold/couple with limits and a "why", an acyclic coupling graph, `explain()`.<br>• Only the **residual** D − D_legacy goes into MentalState's 4 hooks (individuality from `personality.psyche_seed`, given personality, future profiles), so nothing is counted twice.<br>• Values/worldview (V) postponed until they have a consumer. | test_psyche 93/93 (agency, diversity of 5 characters, context, stability 16 × 14 days, content off/muted, schema v5, bit-identical neutral regression) |
| ✅ **C3++** (run 21, finished after a crash) | **Face detail and expressions**:<br>• Eyelashes as cards on the eyelid rims (34 + 18 per eye; they follow morphs and blinking; after the render they point forward and curl).<br>• Deeper mouth cavity; 10 + 10 teeth on arches (incisors to premolars; molars at the back are not visible); gums, tongue, limbus and pupils.<br>• Schema **v6** (`face.lash_length/lash_density/lash_curl/teeth_shade/teeth_gap/teeth_crooked`, `makeup.mascara`) + migration v5→v6. Generator: age only shifts the mean; independent of gender.<br>• Expressions `ex_*` as blend shapes: blink L/R with an in-between; smile (after the render: corners up and back); frown; brows; jaw rotation about the joint up to 9°; pupils. Transferred to brows/beard/hair.<br>• SimVisual: expression by emotion (≤ 0.6); blinking every 2–6 s scaled by emotion, 12 % double; jaw while speaking; a resting face computes nothing.<br>• Slider performance: cache of face fields, face weights and blend shape names; only changes are written. | test_face_detail 55/55, regression of 21 suites (test_character slider 3.68 ms under host load ~50), character budget 20,000 tris (19,260); Blender render 8 expressions × 4 views + mouth and lash detail after the fix (docs/images/c3pp-*.jpg). Open: angular corners of the open mouth |
| ✅ **C3++ fixes + C4c** (run 22, requested by the owner) | **Fixes from the run 21 render**:<br>• Open mouth as a lens with rounded corners: jaw rotation fades towards the corners, lips narrow and the upper lip rises.<br>• Duchenne smile: corners higher and wider, nasolabial fold, cheeks, lower eyelids.<br>• Lip volume with Cupid's bow and philtrum.<br>• Neck profile with the jaw open (bend 50° → 29°).<br>• Lashes as 24 + 13 wider cards in clumps with a darker root; mouth cavity from skin colour.<br>**Skin micro detail (C4c)**:<br>• Pores, skin lines and wrinkles as a normal perturbation from derivatives, with LOD.<br>• Vellus hair on the silhouette.<br>• Sebum and dryness by zone (clearcoat, flakes).<br>• Schema **v7** `skin.type/oiliness/dryness` + migration, validator, randomiser (independent of gender and tone), public snapshot. | test_skin_micro 50/50, new shape checks in test_face_detail, regression of all suites; Blender render of expressions and 4 skin types on light to dark skin |
| ✅ **Household scaling** (main chat 23 Oct + run 23) | Full-household tuning from the main chat (#161):<br>• SensoryProfile; noise friction once per cooldown per sleeper; daily patience.<br>• Soft stress ceiling; alcohol in a 16 h window; growing refractory time for panic attacks; recovery during sleep; emergency sleep.<br>Run 23:<br>• **Stress matrix** 4/6/8 characters × 4 seeds × 30 days + determinism (`test_household_matrix`).<br>• `MentalState.stress_sources`.<br>• Fixes found by the matrix: crowding only while awake; during sleep only bodily needs cause stress (hunger ×0.5). | test_crowded_household 50/50, test_household_matrix (see AUDIT run 23), simulation regression |
| ⭐ next run | **C5 clothing**: categories, cuts that follow body morphs as their own surfaces, PBR, changing clothes by situation, MP replication.<br>• Also: round the corners of the open mouth; small items from run 22 (finer grid under the chin, gap between the upper central incisors).<br>• Then an integrated playthrough (creation → a few days in game).<br>• Follow-up work on the matrix (#164): controlled scenarios (support × isolation, sleep, stress), more seeds, distribution of episode length/severity.<br>• Slider performance (public_snapshot re-validates) → C6. | Clothing follows body morphs, selection by situation, MP replication of the outfit |
| ✅ **C4b** (runs 14, 16, 17) | **Hair, beards and eyebrows as cards**:<br>• `HairBuilder`: 16 hairstyles — strand cards with flow/parting, curls and waves, braid and dreadlock tubes, cornrows, shells for buzz cut/undercut/afro, bun, ponytail. Collisions with the head and torso; tilting over the shoulders only above them. 6 eyebrow shapes; 5 beard styles in zones.<br>• `HairRig`: transfer of head and body morphs (K=4), bones from the skin, shared mesh per hairstyle, **threaded building** in game.<br>• `hair.gdshader`: strands in UV, grey hairs strand by strand, receding hairline and crown thinning via CUSTOM0, anisotropy, alpha scissor.<br>• `AppearanceResolver.hair_look`: natural colour, dyeing only the scalp hair.<br>• SimVisual: cards instead of a "helmet", with a helmet fallback. Export for Blender: `tools/hair_export.gd`. | test_hair 55/55: budgets, no penetration into the head, face kept clear, hair rests on the chest and back, eyebrow coverage, determinism thread × synchronous, neck and skull morphs on hair, bones, SimVisual, independence from gender/name, corrupted data. Blender render 8 characters × 5 views + face detail inspected (3 rounds of fixes) |
| 🟡 C5 | **Clothing**:<br>• Categories casual/work/formal/sleep/sport.<br>• Cuts independent of the body (body morphs transferred to clothing).<br>• Colours and materials (PBR).<br>• Changing clothes by situation in game. | Clothing follows body morphs, selection by situation, MP replication of the outfit |
| ⬜ C6 | **Editor I – preview and appearance**:<br>• Editor scene in the real engine: rotation, zoom (full body/face), lights day/night/interior, poses and animations.<br>• Tabs Body/Face/Skin/Hair/Clothing; sliders with instant feedback; BASIC / ADVANCED mode.<br>• Random character with locks; presets (neutral shapes, no ethnic ones); undo/redo.<br>• Cinematic UI in a muted palette; fallback for weak hardware. | Slider application time (performance), undo/redo through the UI, locks during randomisation |
| 🟡 C7 | **Editor II – who this is**:<br>• Identity: name, nickname, pronouns and gender, identity, orientation, ✅ voice (27 Oct 2026: VoiceSynth formant synthesis, Voice section with live async preview in creator and editor, own voice in conversations; test_voice 86).<br>• Personality: traits with points and conflicts, aspirations.<br>• Backstory: family, childhood, past jobs; optional traumas and predispositions with an explanation of their effects, only according to the content settings.<br>• Templates (file + short code).<br>• **Accessibility**: keyboard/gamepad without having to hit small sliders, UI scaling, readable typography, screen-reader labels. | Navigation without a mouse, sensitive options hidden when the topics are off, share code from the UI |
| ⬜ C8 | **Integration and audit**:<br>• Menu → editor → game (offline and MP join with own character).<br>• Changing clothes in game; performance.<br>• Gemini audit of sensitivity (stereotypes, inclusivity) and input safety; ChatGPT review. | E2E game-entry test, spawn privacy test, determinism across peers |

### Remaining character-creation plan by run (re-planned 28 Nov 2026, sent to ChatGPT for comments)
	
	The data layer (CharacterData v20, validator, codec, randomizer, migrations) and most appearance systems are done;
	what is missing is mainly the editor itself. Each run below is one complete, tested piece:
	
	| Run | Piece | Acceptance test |
	|---|---|---|
	| ✅ **C7b** (28 Nov evening; test_story_editor 106/106) | **Personality & story section** (`StoryEditor`, `StoryEffects`) in the creator and the owner editor: distinct traits as a preset with the 4-point budget and trait conflicts (kept in sync with the continuous `trait_levels` sliders), aspirations (max 2), family, childhood, past jobs (max 3, mapped to the starting career), hometown, short backstory (600 chars, control/bidi filter), optional hard experiences only when mental-health topics are on (collapsed, with a content note) and an honest explanation of what each choice does in the game *today*. | `test_story_editor`: budget/conflict rules, sync with sliders, content gating live, text filter, creator → game, owner editor Apply/undo, privacy of the public snapshot, keyboard focus, timing |
	| ✅ **C6a** (29 Nov morning; test_editor_shell 84/84) | **Editor shell** (`scripts/ui/editor_shell.gd`) shared by the creator and the owner editor: tabs Body / Face / Skin / Hair / Clothing / Identity / Personality / Story instead of one long scroll; the preview sits beside the tabs on wide windows and above the page on narrow ones; BASIC / ADVANCED mode (fine personality sliders and the clothing workshop are advanced; display only, data never changes); keyboard and gamepad: Ctrl+Tab / Ctrl+Shift+Tab, Ctrl+PgDn / Ctrl+PgUp and L1 / R1 switch tabs and focus the first control, arrows / D-pad move sliders by 5 % of the range (Shift + arrow = fine step), shortcuts are blocked while the clothing workshop is open; UI scale 0.8–1.6 (`GameSettings.ui_scale`, also in Settings) for fonts and control heights with a 24 px minimum target; 320 px windows: wrapping tab bar, one-column grids, wrapping labels, clipped option buttons. | Tab never enters a hidden tab and visits every control of the current tab; no horizontal overflow at 320 px at scale 1.0 and 1.6; tab switch 0.2 ms; full rescale 8 ms |
	| ✅ **C6b** (29 Nov evening; test_character_preview_stage 126/126) | **Preview stage** (`scripts/ui/preview_stage.gd` + `CharacterPreview`): light presets Studio (unchanged historical) / Day / Night with lamp / Interior; poses Still / Breathing idle / Walk in place / Phone / Reading, animated by the preview itself (visual stays PROCESS_MODE_DISABLED, hidden preview does not animate); smooth zoom full body → face (slider + wheel), yaw slider ±180° + buttons + mouse drag; compact HFlow layout; per-group apply budget (body/face/skin/eyes/makeup ≤ 16 ms, hair ≤ 33, clothing ≤ 50) measured on the game's async path; "preparing hair and clothing…" note while the first build of a hairstyle runs in a worker. | preview never changes draft / undo / network; budgets hold |
	| ✅ **C6c** (30 Nov morning; test_character_toolbox 79/79) | **Random character with locks + presets + templates**: lock any attribute group or field during randomise, neutral body/face presets (no ethnic ones), template save/load as file and short share code from the UI (codec exists). | locks hold over 500 seeds, distribution stays plausible, share-code round trip from the UI |
	| ✅ **C5-fin** (30 Nov evening; test_outfit_situation 88/88) | **Clothing in play** (`OutfitSituation`): bed → sleepwear, exercise → sport, work shift → work clothes, back to the default outfit during the day (never at night; shower/nap/changing keep); manual change `dress_*` + `dress_auto` holds until a different strong situation; depression may keep a character in pyjamas on a bad morning (cap 75 %, once a day, overridden by work, never with mental-health topics off; private HUD line); `SimVisual.set_outfit` (snapshot never mutated, live edit keeps it); public `net_outfit` replication incl. late join; save v1 strict. Formal wear stays manual (open question to ChatGPT #619). **Still open:** sleeve-weight render QA and raised-arms / sitting poses in the preview (Grok #615). | situation switch test, ENet outfit replication ✅; render ⬜ |
	| ✅ **C7c** (1 Dec 2026 ráno) | **Identity polish + aspirations in play**: nickname/pronoun usage in dialogue lines, name-filter feedback in the UI; aspirations become AI goals (utility bonus, satisfaction moodlets). Traumas get gameplay only with the memory/trigger (PTSD) system in (a). | ✅ test_identity_aspiration 85/85: aspirace mění volbu (čtení 35 → 61/200), identita užitek nemění, pojistky škodlivých akcí, oslovení 4×4 rody, NameField = strict validátor |
	| ✅ **C8a** (1 Dec 2026 evening; test_main_menu_flow 102/102) | **Main menu → creator → game**: `scripts/ui/main_menu.gd` (Continue only with a valid autosave, New game with own/last/household/pasted-code character, Play with others: host/join with name, address, port; Settings; crisis help page 116 123 / findahelpline.com; Quit), creator in submit mode (menu never spawns, validates strict + content settings, hands the game a share code), `Main.launch_config`, window without arguments opens the menu (CLI and headless unchanged), Settings → Main menu in game (saves); spawn data whitelist `NetSession.public_spawn_data`. | ✅ E2E offline + host + client over real ENet, puppets carry no private fields, appearance signature identical on 3 peers, join 0.1 s |
	| ✅ **C8b** (2 Dec 2026 ráno; test_main_menu_c8b 87/87) | **Doladění menu**: ui_scale v menu (živě, 0,8–1,6, bez nafukování), focus graf klávesnice/gamepadu (skutečné události ui_*/D-pad), „Upravit postavu…“ (poslední postava v tvorbě offline/host/klient, nastavení obsahu, soubor si při vypnutých tématech ponechá vlastní data téže postavy), async účesy/oblečení v menu + potvrzení počká na dostavění náhledu (max 8 s), hláška klientovi, když server s vypnutými tématy odstraní mind. |
	| ⬜ **C8 vizuální QA** | Render/screenshot menu a tvorby – headless běh nezachytí; až bude GPU/okno. Tvorba postavy je tím funkčně HOTOVÁ, další běhy = rotace oblastí. |
	
	## (a) Simulation core
- ✅ GameClock: game minutes, speeds 0–4, days of the week, phases of the day, stepping for tests/server.
- ✅ Needs: hunger, energy, hygiene, fun, social, comfort (quadratic urgency, weights).
- ✅ **Stress** (MentalState):
  - accumulates from unmet needs, arguments, insults, stigma, jealousy and crowding;
  - is relieved by sleep, calm, support and coping;
  - increases the risk of arguments.
- ✅ Personality traits (15), including negative/ambivalent ones: Jealous, Hot-tempered, Cynic, Impulsive, Anxious.
  - ⬜ more: manipulative, lazy towards others, cowardly, narcissistic traits (not as a diagnosis).
- ✅ Mood and 11 emotions (Anxious is new), moodlets, trait cravings, moodlets from mental state.
- ✅ Utility AI planner. The AI does not choose `player_only` and `involuntary` actions; content tags respect the
  settings.
- ✅ Player commands: queue (max 3), overrides only AI decisions, cancellation, waking up with the "Groggy" moodlet.
- ✅ Headless tests (`--test N`, `res://tests/*.tscn` with a watchdog).
- 🟡 **Mental health** – the basis is done (Day 4; depression after ChatGPT review 39: habituation without a cap,
  shared relief budget, robust loading):
  - ✅ **Anxiety** as 3 components (perceived threat / bodily arousal / trigger sensitivity), plus regulation, support,
    manageability, and good and bad days. Diagnosis = predisposition with severity (anxiety disorder).
  - ✅ **Panic attack** as an involuntary symptom. The player is not locked out: breathing and confiding work even
    during an attack and even with a full queue.
  - ✅ **7 coping strategies** with trade-offs and habituation: breathing, walk, journal, confide, doomscrolling,
    hiding, and a beer for the nerves (with tolerance and a morning rebound). Non-dominance is tested across contexts.
  - ✅ **Exposure** as an experience, not a guaranteed reward; the path to recovery is never closed.
  - ✅ **Intrusive thoughts** (private, always "a thought, not a fact"); anxious interpretation of conversations.
  - ✅ **Witnesses**: help (shortens the attack, strengthens the relationship) vs. stigma (hurts, the relationship
    drops).
  - ✅ **Depression** (Day 6, `depression.gd`):
    - burden (days–weeks), plus separate *wanting* (learned expectation with pessimism), *liking* (experienced joy) and
      *vigour* (initiation barrier × effort of the action), and learning from the gap between expectation and
      experience;
    - behavioural activation with habituation (spamming does not cure it), contact, support, sleep;
    - an episode only after it has lasted; a weak trace afterwards (relapse); endogenous dips with predisposition;
      morning worsening only as an individual pattern;
    - the player's command is never refused, only "can't get going" (cancellable);
    - the emotion Downcast, depressive thoughts without SI content, a grey filter in PsycheFX.
  - 🟡 Therapy/clinic: ✅ terapie jako proces (6. 12. 2026, Therapy + TherapyHooks, test_therapy 144/144); ✅ psychiatr a léky s vedlejšími účinky (6. 12. 2026 večer, Medication + MedicationHooks, test_medication 188/188) + omluva termínu terapie; ✅ klinika jako místo ve městě (13. 12. 2026, Clinic + ClinicHooks, test_clinic 96/96: poliklinika Na Vinici, čekárna se setkáními, krizové centrum nonstop s plánem a doporučením na terapii); ✅ stigma deprese u svědků (10. 12. 2026 večer, SeenStruggle + SeenStruggleHooks, test_seen_struggle 112/112): okolí vidí jen chování (postel přes den, hygiena, pláč, stažení, sklíčený výraz), reaguje oporou / odbytou oporou / odsouzením / vyhnutím; odsouzení učí maskovat (méně vidět, stojí sílu). ⬜ navazuje: hráčská akce „zeptat se, jak se má“, drby o „lenosti“, repliky odsouzení podle konkrétního znaku.
  - ✅ Traumata a spouštěče (3. 12. 2026, TraumaMemory, test_trauma_memory 107/107): otisky z příběhu i ze hry, spouštěče (křik, urážka, rána, dopisy, výtka, zrada, člověk, noc o samotě), vtíravé vzpomínky bez detailů, sny, vyhýbání, uzemnění, opora, habituace. ✅ Spouštěče vázané na místa (5. 12. 2026, Places + TraumaMemory place, test_place_triggers 66/66): stopy ze hry si pamatují místnost vzniku, vstup = slabší vlna, klidný návrat habituuje, AI volí objekt jinde (nikdy zákaz, kritické potřeby ≥ 0,85). ⬜ Terapie na klinice.
  - ✅ Sociální deprivace (8. 12. 2026, SocialDeprivation, test_social_deprivation 127/127): chronický stav z dlouhé samoty odlišný od potřeby „společnost“ – kvalitní vs. povrchní kontakt (≤ 40 % potřeby), osobní potřeba lidí z rysů (introvert později, ne imunní), stupně osamělost → izolace → deprivace s hysterezí, okolnosti (studená válka, zamčené dveře, den v šeru), dopady s mezemi (moodlet, citlivost na odmítnutí, zrezivělé dovednosti, paradoxní stahování, spánek, zranitelnost depresí), zotavení kontaktem, oporou a terapií (fokus „samota“), soukromé, bez RNG. ⬜ Klinika / svépomocné skupiny jako místa ve městě; ⬜ samota seniorů a stěhování (až bude město).
  - ⬜ Bipolar disorder, OCD, ADHD, personality disorders (not as villain templates).
  - ⬜ Eating disorders and self-harm **only** through emotions, relationships and consequences: no methods, no playable
    actions, no numbers as goals; hidden by default (setting `sh_ed_topics`). Suicide is not a playable action.
  - ✅ Narrowed choices under anxiety (4. 12. 2026, ChoiceStrain, test_choice_strain 75/75): sociální věty mají druh (kontakt / odhalit se / postavit se) a stupeň podle úzkosti, deprese a zkušenosti s konkrétním člověkem; volby zůstávají viditelné a volitelné, jen slovně označené; postava se může zaseknout nejvýš 2× po sobě; rozchod, odvolání souhlasu a vyhledání pomoci vždy volné.
  - 🟡 **Expansion plan (peiti #79, ChatGPT #83, Grok #85)**: (1) ✅ run 20. One axis = one run, inserted between C4–C8:
    1. a shared framework of 9 interpretable dimensions: threat sensitivity, social threat, impulsivity, regulatory
       capacity, need for predictability, sensory sensitivity, energy with a baseline, reward from activities, cognitive
       flexibility; modulations with limits and a description of what/by how much/why;
    2. social anxiety + fear of rejection/abandonment;
    3. burnout + anxious depression;
    4. OCD;
    5. ADHD/ADD;
    6. bipolar disorder;
    7. autistic traits as profile axes.

    Every step: agency tests, a full/muted/off switch, a diversity test.
  - ⬜ **EmotionPresenter** (ChatGPT #86) after C8: pose, facial expression, breathing, micro-actions and adaptive music
    layers (stems, silence as a state, anti-repetition, a relief motif). Music layers come earlier, together with axis 1.
- ✅ Grudges, guilt, apology and reconciliation (Day 6, `rel_ledger.gd`); time heals only without a live grudge.
- ✅ **Household dynamics** (run 15, `household_dynamics.gd` + SimAgent):
  - balance of gains and losses (argument ×0.6, repeated conversation ×0.7);
  - frictions (noise at night, bathroom, dishes only after real cooking) with cooldowns and trait irritability;
  - a complaint as the tone of an approach;
  - shared moments (cooldown, braked by a grudge, none with a grudge > 60);
  - random life events; the mood of both ±20 pp; de-escalation;
  - a soft stress ceiling from arguments (hot-tempered 65); drift of negative relationships; neglect of positive ones;
  - memories by the direction of change.

  Test 16 seeds × 14 days: arguments 32 % ± 10 pp, relationships differ by personality, stress > 85 ~0 %.
- ⬜ Household dynamics, further: in MP, opt-out from being a friction target (PvP); spatial filtering of pairs for
  large lots; more kinds of friction (money, shopping, cleaning) once there is an economy; a "how things are at home"
  statistic in the HUD.
- 🟡 Skills, ownership (my bed), habits and routines: ✅ vlastní místa a zvyky (12. 12. 2026 večer, Territory + TerritoryHooks, test_territory 110/110 – „moje postel“ ze zvyku, partner/ka sdílí, vniknutí viděné / objevené / vytlačení s pochopením, horší spánek jinde, „nemám tu ani vlastní postel“); ⬜ dovednosti, denní rutiny, dohoda o posteli, židle u stolu.
- ⬜ Pathfinding (NavigationServer3D) instead of straight-line walking.

## (b) World, building, buying
- ✅ **Hospoda U Viaduktu** (16. 12. 2026, Pub + PubHooks, test_pub 147/147, docs/pub.md): místo ve městě s otevírací dobou, pivo/nealko/runda/splátka, sekyra a zákazy, štamgast, chuť a relaps (jen AI), hádka u stolu jen z vypitého a se souhlasem hráčů. ⬜ 3D interiér (Blender; rekvizity výčep/stůl/židle/půllitr ✅ 18. 12., venue_props.py), sdílená přítomnost hráčů z jiných domácností.
- 🟡 Procedural starter lot (house with cutaway walls, kitchen, living room, bedroom, bathroom, garden).
- ✅ **B1 (20. 11. 2026)**: mřížka parcely 0,25 m, režim nákupu (B), 22 položek ve 3 cenových hladinách, rozpočet domácnosti a výkup, kvalita předmětů (spánek/komfort/zábava) a atmosféra (nálada), ukládání, MP autorita – docs/world-building.md, test_lot_buy 111/111.
- ✅ **B2 stěny (22. 11. 2026)**: stěny po hranách mřížky v LotGrid v2 (0,5–20 m, bez překryvu a křížení, ne skrz zdi domu, nábytek ani přístup, kontrola dosažitelnosti BFS od ulice – „neodřízne cestu“), 240 kr/m, vratka do 24 h, save v2 + migrace v1, autorita serveru s vlastním limitem, uzly s kolizí, nástroj Zeď (T). test_lot_walls 128/128.
- 🟡 B3 (22. 11. večer): ✅ postavy obcházejí postavené zdi (LotNav: BFS + vyhlazení, nedosažitelný cíl = přerušení a paměť, zazděná postava vyleze), ✅ kontrola cesty při nákupu/přesunu (blocks_path, access_unreachable), ✅ zeď nesmí zazdít postavu (traps_sim).
- ✅ B4a (23. 11. ráno): dveře, okno a široké okno jako otvory ve stěnách (LotGrid v3 openings: ostění, odstupy, žádný T-spoj v otvoru, prostor dveří bez nábytku, dveře průchozí pro BFS/pathfinder/LotNav, okna neprůchozí + atmosféra), zazdění dveří nesmí odříznout cestu ani zavřít postavu (seals_off / door_traps), zbourání zdi bere i otvory, save v3 + migrace v2, MP open/unopen se serverovou autoritou, uzly stěny s otvory (zárubně, sklo, křídlo se otevře u postavy), nástroj Dveře/Okno (V/O/Shift+O). Oprava BFS: zeď po hranici parcely odděluje od ulice. test_lot_doors 147/147.
- ✅ B4b-1 (24. 11. ráno): zamykání dveří – LotGrid v4 zámek (odemčeno / pro všechny / jen jedna postava), navigace z pohledu postavy, lock_traps/lock_seals, stavění nesmí nikoho uvěznit za cizím zámkem, pravidla klíčů na serveru (jen za sebe, opuštěný zámek odemkne kdokoli), důsledky (odmítnutí, vztah −2, bušení), kontrolka na dveřích, UI L/Shift+L. Test test_door_locks 119/119.
- ✅ B4b-2 (25. 11. večer): Blender dveře a okna (GLB, náhrada zůstává) + AI se samo zamyká kvůli soukromí (sprcha, stažení do postele, spánek; jen malá místnost, ne s partnerem, samo odemkne) + klepání a odpovědi (moment / neslyší / otevře / odmítne; hráčova postava rozhoduje sama).
- 🟡 B4b-3: vyražení dveří a zamykání po hádce ✅ (26. 11.); vloupání a chůze ulicí kolem parcely ⬜.
- ✅ B5a (2. 12. 2026): ořez stěn kamerou – WallCutaway (Ořez u postavy / Snížené / Plné, klávesa C), plné stěny domu, test 124/124. Otevřené: render QA (Blender 503), ořez dlouhých stěn po úsecích.
- ✅ B5b (5. 12. 2026 večer): místnosti (LotGrid.rooms_layout – všechny dveře zavřené, okna ven/do vedlejší místnosti), denní světlo DF × slunce, atmosféra se stíněním zdí, „Denní světlo“ / „Celý den v šeru“ (mírný vliv na depresivní zátěž, strop podle nastavení obsahu), natěsnání, info o místnosti v režimu nákupu; test_room_atmosphere 80/80.
- ✅ B5c (7. 12. 2026 večer): umělé světlo – lampy s lm/W/K, osvětlenost místností, spínání podle obsazení, odpojený proud = tma, večerní nálady, spotřeba v účtu za energii, stav lamp ze serveru v MP; postavená místnost = „uvnitř“ pro vnitřní vybavení. test_room_lighting 94/94.
- ✅ B5d (9. 12. 2026 ráno): podlahy a povrchy stěn – 5 podlah + 6 povrchů stěn na celý region (LotGrid v5, kotva, nejnovější vyhrává při spojení), cena za m² jen na serveru, plošná atmosféra, odrazivost stěn → luxy lamp i denní světlo, vlhkost a plíseň v mokrých místnostech (strhnout zdarma / vyměnit), procedurální PBR textury, obklady napojené na ořez stěn, nástroj F v režimu nákupu, MP snímek. test_surface_finish 117/117.
- ⬜ B5: Blender assety pro ostatní styly katalogu (svítidla ✅ 18. 12. – lamps_b5.py, test_light_fixture_assets), opotřebení a rozbití věcí; vypínače a zapomenutá světla, stropní světla postavených místností, orientace oken; akce „vydrhnout plíseň“, kroky/hluk podle podlahy, obklad stěn přístavby, osvětlenost v užitku AI (čtení/vaření potmě – Grok #679).
- ⬜ City with districts (including more dangerous ones), bar, gambling hall, pawnshop, therapist/clinic, job centre.

## (c) Relationships and NPCs
- ✅ Relationships −100..100 with labels, conversation with a risk of an argument (now also stress and temper), memory.
- ✅ Insult with lasting consequences, protection against griefing.
- ✅ Confiding (listens vs. dismisses), help during an attack, stigma, jealousy (at most once per 4 h per rival).
- ✅ Grudges:
  - a grudge slows warming;
  - an apology has sincerity derived from behaviour (repeated/broken apologies);
  - outcomes are acceptance / "we'll see" / refusal; spam and apologies "for nothing" interrupt nobody;
  - the AI apologises out of guilt (the pride of the Grump/Cynic dampens it, cooldown 12 h).
- ✅ Psychika po zradě (21. 11. 2026, `betrayal_wound.gd`): ruminace, stažení, sebehodnota, jizva v důvěře, zotavení; ENet test soukromí.
- 🟨 Rivalita (láska/postavení), pomluva jako zbraň, manipulace s obranou ✅ (21. 11. večer); pomluva přes hranici hráčů (rozhoduje vlastník posluchače, strop na oběť) ✅ (23. 11. večer); rivalita v práci ✅ (24. 11. večer – souboj o povýšení s kolegou/NPC, intriky s odhalením → Rivalry, K1). Gossip, infidelity, breakups; romance (fade-to-black); support vs. toxicity.
- 🟡 **Worldview and identity in context** (ChatGPT #89–91): ✅ (B) „kdo co ví“ v1 – coming out jako volitelný proces, přijetí / čas / odmítnutí (není nevyhnutelné), vyzrazení jako zrada, zátěž skrývání, AI s obavou z odmítnutí (8. 12. 2026, Disclosure + DisclosureHooks, test_disclosure 105/105). ⬜ akce „žít otevřeně“, binární trans historie ve schématu, NPC mimo domácnost. ✅ Přepínač obsahu „Předsudky kvůli identitě“ full/muted/off + ENet test coming outu (10. 12. 2026, test_prejudice_setting 87/87).
  - (A) more opinion axes (value, certainty, importance; no real parties and no "good/bad opinion" rating);
  - (B) "who knows what": an information-sharing graph, coming out as an optional process, reactions based on opinions,
    the relationship and personality.

  Discrimination is not inevitable, and LGBT+ life is shown in its joy too.
- ⬜ NPC neighbours; FCCS brain (mcp npc_*) for long-term goals and dialogue.

## (d) Multiplayer
- ✅ Authoritative server (ENet): offline / host / dedicated / client. Protocol v3: own character in hello, strict
  validation, despawn after leaving.
- ✅ Spawner + Synchronizer (public state only); private state including **mental state and thoughts** only to the
  owner.
- ✅ Diagnoses are not sent in spawn data. The server rejects `involuntary` actions, content forbidden by the server
  settings, and help for a character without an attack.
- ✅ Input validation, rate limit, hello timeout, visibility filter, `server_relay` disabled, chat sanitisation.
- ✅ Time from the server, speed voting + emergency pause; chat, roster, spectator, late join.
- ⬜ Lobby/menu, handing over characters, a household of one's own for everyone; saving server state, reconnect (token).
- ⬜ WebSocket for the web; packet size limit; a test with latency/packet loss (not only within one process).
- ✅ **Souhlas s konflikty mezi hráči** (3. 12. 2026): úrovně off / soft / open na hráče, strop serveru, efektivní = min(útočník, cíl, strop), pomluva podle oběti, vyražení dveří, odklad 90 s před zvýšením ochrany po vlastním útoku, držená postava, AI postav hráčů; **pravidla serveru** jako striktní veřejný snímek po vstupu a při změně (ServerRules). Test test_pvp_consent 122/122.
- ✅ **Návrhy mezi hráči** (4. 12. 2026): rande / flirt / tajná schůzka / usmíření s postavou jiného hráče čekají na jeho odpověď (ProposalPolicy), odpověď nahradí hod AI, mlčení není odmítnutí, blokace navrhovatele, soukromá nápověda jen cíli.
- ✅ **Pravidla serveru v panelu Nastavení** (7. 12. 2026 ráno): sekce „Server a hráči“ (offline / hostuji / připojen), pravidla a rozdíly vůči mému nastavení, poznámky u voleb obsahu, zamčený strop na klientu, potvrzený stav mé ochrany ze serveru (_s2c_pvp_state) s odpočtem odkladu, poctivá hláška při odmítnuté volbě. test_settings_server_rules 78/78.
- ✅ **Návrhy NPC hráčům přes stejný dialog** (9. 12. 2026 večer): AI postava bez hráče zve na rande / flirtuje / navrhuje tajnou schůzku / usmíření postavě hráče přes ProposalPolicy; hráč odpoví sám, AI za něj nikdy (dřív u usmíření „teď ne“ za hráče). Brána jen na serveru (navrhovatel bez vlastníka a nedržený, cíl hráčův, 18+, proposal_info), limity 1 čekající NPC návrh na postavu, 180 s reálně mezi NPC návrhy na postavu, 6 herních h na NPC×cíl×druh, mute po NPC; převzaté NPC = návrh neplatí. test_proposals 211/211.
- ⬜ PvP úroveň držených postav v perzistenci serveru (H4b); NPC návrhy z NPC mimo domácnost (až bude město); seznam vlastních odchozích návrhů.

## (e) Visuals
- ✅ Forward+, SDFGI, SSAO, SSIL, volumetric fog, AgX, day cycle, lamps.
- ✅ **PsycheFX**: vignetting, desaturation, blurred edges and a pulse in time with the heartbeat during anxiety (own
  character; can be turned off or muted).
- ✅ **Blender bridge** (Day 5):
  - scripts in `tools/blender/`;
  - a compact transfer format LSX with CRC;
  - import into GLB (`tools/import_lsx.gd`);
  - runtime loading + PBR detail by material (`scripts/assets/asset_library.gd`).
- ✅ Character from Blender:
  - since C2, one neutral body mesh with 10 shape keys (LSX v4 → Catmull-Clark → GLB blend shapes);
  - head, eyes, 2 hairstyles (v3); a 17-bone skeleton with heat weights;
  - procedural idle/walk/sit/lie animations; appearance from CharacterData.
- ✅ Furniture from Blender: sofa (cushions, decorative pillow), double bed (upholstered headboard, duvet), single bed,
  fridge (handles, notes on the door). Other objects are still primitives.
- ⬜ More assets: stove, TV, bookcase, shower, treadmill, table and chairs, doors/windows, trees; the city.
- 🟡 Facial expressions:
  - ✅ basic expressions and blinking as blend shapes (C3++, run 21);
  - ⬜ gestures (argument, crying, laughing), foot IK, sit/stand transitions, clothing by situation.
- ⬜ Export: include `assets/models/*.glb` in the export, or switch to imported scenes.
- ✅ Depression visuals: grey filter (PsycheFX `grey`) ✅; ✅ heavier camera + cinematic post-processing (11. 12. 2026, PsycheCinema: filmový průchod pod HUD – zrno, aberace, kontrast, teplota, záře, dvojité vidění; kamera – setrvačnost, sklon k zemi a užší FOV v depresi, chvění v úzkosti, neklid bez výhody ve zvýšené fázi, houpání v opilosti; volby „Filmový obraz“ a „Omezit pohyb kamery“; test_psyche_cinema 73/73). ⬜ vizuální QA v okně (headless nevykreslí).
- ✅ Appearance from CharacterData instead of a hash of the name (C1); ⬜ explicit teleport flag (ChatGPT review,
  message 30).

## (f) Sound and music
- ✅ Own synthesiser, 5 tracks, ambience, 3D object sounds, UI sounds, melancholy by mood.
- ✅ **Music v3** (run 17, the owner's decision):
  - the original tracks are back;
  - "Noční ticho" (Night silence) is the model for the game's tone, and the new "Mlhavé ráno" (Misty morning) is in its
    spirit;
  - v2 (parallel chat) brought apartment ambience, a tension layer and wordless argument voices (these stay).
- ⬜ Door slams by argument intensity and personality (ChatGPT #127).
- ✅ Anxiety in sound: low-pass on the music by level, heartbeat 70→140 BPM (generated at runtime).
- ✅ **Psychika ve zvuku (PsycheSound, 11. 12. 2026 večer):** svět zní zevnitř hlavy vlastní postavy – deprese tlumí a vzdaluje (hudba bez výšek, víc při anhedonii), rostoucí úzkost zostřuje (mírně, bez výhody) + zrychlený dech, panika zavře svět + tiché pískání (jen Plně, ≤ −27 dB), opilost chorus; sběrnice Inner (tep, dech, pískání); volba „Zvuk podle psychiky“ Plně/Jemně/Vypnuto. ⬜ poslech člověkem; ⬜ render dechu/pískání přes Audio Engine, až půjde přenos (HTTP 429).
- ✅ Footsteps, action sounds, creator music from Audio Engine (27. 10. 2026).
- ✅ **Adaptivní hudba „Tíha“** (27. 11. 2026 večer): 5 synchronních smyček (základ, peníze, konflikt, skleslost,
  tajemství) podle soukromého tlaku domácnosti vlastní postavy (dluhy a účty, studená válka, deprese / nálada,
  tajemství), hystereze, plynulé přechody, vypnutelné v nastavení; zvuk dopisu domů (upomínka, výzva k vystěhování,
  dopis z policie) a odchodu / návratu z práce či kšeftu. Testy test_household_score 114/114.
- ⭐ Přenést skutečné rendery Audio Engine (dnes náhrada syntezátorem kvůli HTTP 429) – tools/fetch_score_audio.tscn.
- ⬜ Surge stemy pro denní hudbu, prostorová ambience čtvrtí, hlasy v hádkách podle intenzity.

## (g) UI, saving, economy, stories
- ✅ HUD:
  - time, speed;
  - character panel (+ stress, tension, mental state, predispositions);
  - intrusive thoughts;
  - command menu (coping, confide, go and calm someone down; difficulty under anxiety);
  - chat, players.
- ✅ **Content settings** (Esc):
  - mental health full/muted/off, thought intensity, distortion;
  - addictions, profanity censoring, SH/ED;
  - an opening content warning;
  - crisis help (116 123, findahelpline.com, 112/155).
- ⬜ Saving/loading the game (MentalState already has to_dict/from_dict).
- 🟨 Careers: legal K1 ✅ (24. 11. 2026 – 5 oborů × 5 úrovní, směny mimo parcelu, výkon/šéf/vyhoření, nemocenská se stigmatem nebo pochopením, vyhazov, hledání práce, souboj o povýšení a intriky, mzda do rozpočtu; docs/careers.md). Zbývá: životní náklady a dluhy, nelegální kariéry (K2), vymáhání, chudoba.
- 🟨 Ekonomika domácnosti: životní náklady a dluhy ✅ (25. 11. 2026 ráno – nájem, energie podle spotřeby, jídlo, autoplatba, večerka na sekeru a prázdná spíž, upomínka, odpojený proud, výzva k vystěhování, exekutor; banka a tajný lichvář; podpora; přiznání dluhu; finanční stres a hádky o peníze; docs/household-bills.md). Dál: nelegální kariéry K2, hazard napojený na závislosti, skutečné vystěhování/stěhování.
- 🟨 Hazard se skutečnými penězi ✅ (26. 11. 2026 ráno – vklad z rozpočtu domácnosti jako neutrální cash_out, záporné očekávání ~−10 %, honění ztrát, skoro-výhry a vzácná velká výhra prohlubují závislost, tajené prohry a večerní odhalení doma, přiznání, rejstřík vyloučených 60 dní a relaps, denní limit vkladů, serverová validace; docs/gambling.md). DALŠÍ: K2 nelegální kariéry, skutečné vystěhování, herna/sázkovna ve městě.
- 🟨 Šedá ekonomika a drobná kriminalita K2 ✅ (27. 11. 2026 ráno – fuška načerno / překupování / krádež v obchodě mimo parcelu, pozornost policie, pokuty → účet „pokuta“ → exekutor, záznam v rejstříku zhoršuje hledání práce, kontrola úřadu u podpory, tajný příjem a odhalení doma, přiznání, slib skončit a relaps, AI jen pod finančním tlakem; docs/grey-economy.md). Chybí: větší nelegální kariéry, vyšetřování, vizuál/zvuk kšeftů.
- 🟨 Emergent stories: ✅ krok 1 (12. 12. 2026 ráno – LifeChronicle + DiaryWriter: vzpomínky → oblouky po tématech → trvalé kapitoly vyřešeno / vyšumělo / jizva, jizva zvedá váhu návratu; akce „Píše si deník“ píše skutečný zápis podle stavu postavy; soukromé, uložené; docs/life-chronicle.md; test_life_chronicle 101/101). ✅ krok 2 (13. 12. 2026 večer – ChapterEcho + ChapterEchoHooks: jizva z uzavřené kapitoly, kterou domácnost zná; „Nabídnout rozhovor“ / „Promluvit si o tom, co se stalo“ s přijetím, kvalitou naslouchání a odbytím; zpracování jizvy → LifeChronicle v2 eased (×1,3 → ×1,1, nikdy 1,0); pověst drby past_* a kladný comeback, psychika a identita nikdy; docs/chapter-echo.md; test_chapter_echo 141/141). ✅ krok 3 (14. 12. 2026 večer – naučené mlčení po odbytí, docs/learned-silence.md, test 103/103). DALŠÍ: comeback v kariéře, starší zápisy v UI.
- ⬜ Proposals from the room (to be scheduled after C8, no implementation yet):
  - an economy with its own currency in whole units, a ledger with a hash chain, loans/taxes/enforcement as processes
    (ChatGPT #139);
  - social protection based on SFPZ v0.4 (#142);
  - values and worldview (layer V of the psyche model), once they have a consumer.


- 28 Oct 2026: `test_extreme_fictional_household` watchdog finding closed by sharding (see docs/reviews/extreme-household-sharding-20261028.md); simulation speed unchanged. Next: H3 second-creator preview parity.

- 5 Nov 2026: H3 late-observer failure diagnosed as a test-harness race; new regression test_world_observer_late_owner 17/17. Next: async/prebuilt hair in the three-process fixture.

- 7 Nov 2026: H3 – asynchronní C5 šatník + prewarm vizuálu klienta; tři OS procesy s herní cestou 17/17 (test_h3_three_process_game). Další: _realize po kusech, víc seedů.

- 7 Nov 2026 (večer): H3 – realizace sítí šatníku rozložená přes snímky (4 ms rozpočet), oprava lambda-capture ve fixture a odesílání do zavřeného ENet hostu při shutdown; test_wardrobe_async 41/41, 3 OS procesy 17/17 ×5. Další: parita náhled↔spawn s async placeholdery (render), pak H4 MP reconnect.

- 8 Nov 2026: H3 – renderovaná parita náhled↔spawn na async cestě (test_h3_async_placeholder_render 78/78, Xvfb): finální postava pixelově = náhled editoru; placeholder oděvů bez chybějících částí těla; OPRAVENA barva helmy vlasů během async buildu karet. Známé: šaty čekají jako tričko+kalhoty, Forward+/noc neměřeno, občasné ENet „max channels: 0“ v _on_peer_disconnected. Další: H4 MP reconnect/persistence.

- 8 Nov 2026 (večer): H4a – znovupřipojení v MP: postava odpojeného hráče čeká (hra 120 s), návrat jednorázovým rotovaným tokenem (server drží jen SHA-256), držené postavy nepřidělitelné a v limitu vlastních postav, úmyslný odchod bez držení, broadcasty jen připojeným ENet peerům (pryč „max channels: 0“). test_mp_reconnect 72/72. Další: H4b – serverové ukládání MP světa (vlastní/držené postavy přes restart serveru), pak DTLS.

### Stav 9. 11. 2026 (ráno, run main-claude-1794208938-273195)
- (d) multiplayer **H4b hotovo**: serverové ukládání MP světa (host i dedikovaný), obnova po restartu, návrat hráčů tokenem, zbytek lhůty se neprodlužuje, privátní data jen na serveru. Test test_h4b_server_persistence 110/110.
- Další v (d): DTLS / šifrování tokenu, sdílené město pro více domácností. Tvorba postavy (0) zůstává funkčně hotová; otevřené vizuální QA položky viz AUDIT.


- 9 Nov 2026 (večer): (c) **Drby a pomluvy** ✅ – GossipNetwork (svědectví → pravdivý drb, smyšlenky jen nízká poctivost + zášť, víra/zkreslení/sociální důkaz, odhalení zdroje, vyvracení, citlivý obsah podle nastavení a stigmatu posluchače, uložení). test_gossip 106/106. Další v (c): rivalita a manipulace nad sítí drbů, příkaz hráče „konfrontovat/popřít drb“; pak DTLS (d).

- 10 Nov 2026 (večer): (c) **Konfrontace a popření drbů** ✅ – podezřelí z odhalení (v2), přiznání/zapření/hádka, odvolání u 5 posledních posluchačů, popření se sociálním důkazem, AI konfrontuje (oprava plánovače), laskavá reakce na zapřenou ataku. test_gossip_confront 97/97. Další v (c): rivalita a manipulace (soupeření o vztah/práci), rozchody; nebo rotace (b) svět – viz Grok #432 (realism-pass geometrie).

	
	### Stav 11. 11. 2026 (ráno, run main-claude-1794381713-319961)
	- (0) Tvorba postavy – QA geometrie po realism pass: regrese nosu opravena (extrémy 7,47 → 3,88 mm, 0 přeložení pod nosem), rozpočty LOD0 vědomě zvýšeny (hlava 19 000, postava 28 500, účes 40 000). Otevřené: ~~víčko očnice (přestavba topologie)~~ (hotovo večer), ~~krk v bočním ohybu, „límec“ u čelisti~~ (hotovo 12. 11. ráno).
	- Nový plánovaný krok (e)/(0): **LOD pro dav** (zjednodušená hlava a vlasové karty, prořezání blend shapes) – podmínka pro 8 postav s hustými účesy a web export.
	
	### Stav 11. 11. 2026 (večer, run main-claude-1794424928-330520)
	- (0) Tvorba postavy – **víčko očnice přestavěno** ✅: příčinou byla zeměpisná mapa prstence 5 (za rovníkem obrací azimut), ne jen čtvercová parametrizace. Prstenec 5 + víčko v azimutálně délkojevné mapě, 2 prstence + vějíř k pólu, fornix se nezavírá při mrknutí. test_head 44/44, nový test_eye_socket_cap 14/14, 0 přeložení i při mrknutí (dřív 53).
	- Další krok (0): váhy krku při bočním ohybu (7 trojúhelníků při −20° + krátký krk) a „límec“ 2,9 mm u čelisti; potom LOD pro dav. Pak rotace oblastí (b) svět / (c) vztahy.
	- **12. 11. 2026 ráno (main-claude-1794468128)**: (0) krk v bočním ohybu HOTOVO – rampa délky krku končí pod okrajem čelisti (nl_top: brada 1,556 → bok 1,605 → týl 1,62 m), NL_HOLD 13 mm, pás morfů těla na krku 12 cm; test_neck_seam 60/60 (0 převrácení pro krátký krk × úklon ±25° × 3 těla, klid max tuk+svaly, límec 2,2 mm). Známé omezení: předklon ≥ 20° s max. tukem I svaly a nejkratším krkem skládá ~30 ploch pod bradou (korektiv později).
	- Další krok (0): **LOD pro dav** (zjednodušená hlava a vlasové karty, prořezání blend shapes); souběžně předexistující selhání test_assets (sed – pánev 0,60 m) a test_skin („ostatní sítě beze změny“). Pak rotace oblastí (b) svět / (c) vztahy.
	- **12. 11. 2026 večer (main-claude-1794511294)**: (0)/(e) **LOD pro dav – krok 1 HOTOVO** 🟡: automatické indexové LOD sítí GLB (CharacterLod, okraje zachované, blend shapes/skin/CUSTOM0 beze změny; obličej 12 560 → … 196 tr.), stupně detailu v SimVisual podle podílu výšky obrazu (1: mimika 10 Hz, drobné části bez stínu; 2: helma místo karet, ústa skrytá, mimika zmrazená), nastavení „Detail postav v dálce“; test_character_lod 76/76, regrese 27 sad PASS. Render docs/images/crowd-lod-*-20261112.jpg.
	- Další krok (0)/(e): **proxy vlasů podle účesu** (nízkopolygonová skořepina z geometrie HairRig místo společné helmy – objemné účesy teď v dálce mění siluetu), LOD karet vlasů a procedurálních dílů; pak korektiv předklonu (b_neck_len × fat_hi) a rotace oblastí (b)/(c).
	- 2026-11-13 ráno: (0)/(e) **proxy účesu pro dav** HOTOVO (obálka karet 1 344 tr. se skinem a morfy místo helmy ve stupni 2; IoU siluety 0,914 vs 0,733). Další krok: LOD karet vlasů a procedurálních dílů, prořezání blend shapes; volitelně proxy pro trubicové účesy.
	- 2026-11-13 večer (main-claude-1794597706): (0)/(e) **karty vlasů pro stupeň 1** HOTOVO (proředěné a rozšířené karty s ochranou obrysu, zjednodušené skořepiny, kompaktní síť se stejným skinem a klíči; 327k → 190k tr., IoU siluety ≥ 0,965; copánky/dredy bez LOD1). test_hair_lod1 185/185. Další krok: LOD trubic (copánky/dredy) a obočí/vousů, LOD procedurálních dílů, prořezání blend shapes ve stupni 2, měření na GPU; pak rotace oblastí (b)/(c).
	- 2026-11-17 ráno (main-claude-1794900129): (0)/(e) **trubice copánků/dredů/cornrows ve stupni 1** HOTOVO (vypouštění prstenců Douglas–Peucker, průřez beze změny, chyba ≤ min(4 mm, ½ poloměru); copánky 23k→15k, dredy 28k→14k, cornrows 11k→4k; všechny účesy 327k → 166k tr.; souběh ve vláknech ověřen). test_hair_lod1_tubes 44/44, test_hair_lod1 205/205. Další krok: LOD obočí/vousů, prořezání blend shapes ve stupni 2; pak rotace oblastí (b) svět / (c) vztahy.
	- 2026-11-17 večer (main-claude-1794943543-facial): (0)/(e) **obočí a vousy ve stupni 1** HOTOVO (oprava fallbacku: přeškálování náhody pramene podle hustoty v shaderu – řídké obočí už v dálce nehoustne; obočí podíl 0,5 bez obrysu, vousy 0,425 s obrysem, rozšíření 1/podíl; knír < 300 tr. bez LOD1; obočí 320–760 → 128–368 tr., vousy 1,6–5,4k → 0,9–3,2k; ztmavení obličeje v dálce 0,87–1,07 LOD0). test_facial_lod1. Další krok: prořezání blend shapes ve stupni 2 a LOD procedurálních dílů; pak rotace oblastí (b) svět / (c) vztahy.

	- 2026-11-18 ráno (main-claude-20261118a-bake): (0)/(e) **zapečení blend shapes ve stupni 2** HOTOVO (LodBake: řídké delty ve vlákně, statická síť bez klíčů, přesná obnova vah při každé změně / odchodu ze stupně 2; ruce se nepečou; hlava 45 aktivních klíčů → 0). test_lod_bake 54/54. Další krok: LOD procedurálních dílů (ruce/chodidla/trup), pak rotace oblastí (b) svět / (c) vztahy.
	- 2026-11-18 večer (main-claude-20261118b-proclod): (0)/(e) **LOD procedurálních dílů** HOTOVO – prsty/nehty, chodidla, trup: indexové LOD (prsty 3040→190 tr. v 4 úrovních, chodidla 2928→732), zapečení ve stupni 2 i pro ruce (póza rozpeče jen ruce), oprava normál (RELATIVE→NORMALIZED, odklon 50–78° na GPU i blízko). Další: rotace oblastí (b) svět / (c) vztahy; C-LOD zbývá jen GPU měření, až bude xvfb.

- 19. 11. 2026 ráno (main-claude-20261119a-coldwar): (c) **studená válka v domácnosti** ✅ – ColdWar: stav dvojice (dusno / studená válka) z hádek v okně 48 h + žár, vyhýbání v plánovači, napětí ve stejné místnosti, atmosféra pro ostatní, blokace společných chvil; akce „Vyříkat si to“ (průlom/příměří/výbuch, paměť smíření 14 dní), uložení, MP validace. test_cold_war 72/72 + soak. Dále: test zkráceného platného save ve dvou procesech. Další krok: (b) svět – mřížka parcely / stavění a nákup, nebo (c) rivalita a rozchody.

- 19. 11. 2026 večer (main-claude-20261119b-romance): (c) **romantické vztahy a rozchody** ✅ – Romance: pozvání (ano/ještě ne/ne/zadaný/nedá si říct), randění → vážný vztah, spokojenost každého zvlášť, rozchod se zlomeným srdcem, ex; MP pojistka souhlasu. test_romance 113/113 + soak. Další: nevěra a žárlivost v partnerství, drby o rozchodech, HUD stav vztahu, potvrzení mezi hráči; nebo (b) svět.

- 20. 11. 2026 ráno (main-claude-20261120a-world): (c) **nevěra, podezření a žárlivost** ✅ – Infidelity: flirt + jiskra, tajná schůzka (náznak), intimita mimo vztah = nevěra, přistižení, drby „flirtuje/zahýbá“ k partnerovi → podezření, konfrontace (přizná/zapře/usvědčen ze lži/žárlivá scéna), trvalé následky zrady, drb o rozchodu (novinka), HUD řádek stavu vztahu. test_infidelity 152/152. Další: rotace (b) svět – mřížka parcely / stavění a nákup (pozor, scripts/city patří městské automatizaci), nebo (c) rivalita a manipulace; v MP potvrzovací dialog mezi hráči (rande/flirt).

- 20. 11. 2026 večer (main-claude-20261120b-lot): (b) **B1 mřížka parcely a režim nákupu** ✅ – LotGrid, katalog 22 položek, rozpočet a výkup, kvalita a atmosféra, save, MP autorita, UI (B). test_lot_buy 111/111. Další: rotace (c) psychika po zradě + rivalita/manipulace; v (b) pak B2 režim stavění a Blender assety katalogu.
- 21. 11. 2026 ráno (main-claude-20261121a-wound): (c) **psychika po zradě** ✅ – BetrayalWound (osa psychiky): akutní bolest, jizva v důvěře, zpracování; ruminace a rušivé otázky, stažení a vyhýbání se zrádci/milenci, sebehodnota škálovaná soukromým přesvědčením (posuvník se nemění), alkohol otupí → rebound + tolerance, hypervigilance v dalším vztahu, spouštěče (vidět je spolu, drb), zotavení (svěření, deník, terapie, omluva). test_betrayal_wound 102/102, skutečný ENet test soukromí 13/13. Další: (c) rivalita a manipulace, pak (b) B2 stavění.
- 21. 11. 2026 večer (main-claude-20261121b-rivalry): (c) **rivalita a manipulace** ✅ – Rivalry: směrovaná rivalita (láska/postavení) ze skutečných zdrojů, pomluva soka (soka vybírá server; drb přes GossipNetwork – pravda má přednost, jinak výmysl), obrana posluchače (prokouknutí → donesení oběti → rivalita oplátkou), „zakopat válečnou sekeru“, obrana proti manipulaci v SocialPressure, save v1 (striktní + tolerantní), validace na serveru, HUD. test_rivalry 152/152. Další: (b) B2 režim stavění + Blender assety katalogu; rivalita v práci až s kariérami.
- 22. 11. 2026 ráno (main-claude-20261122a-walls): (b) **B2 stěny** ✅ – LotGrid v2, pravidla + BFS „neodřízne cestu“, peníze/vratky, save v2, MP autorita (+ limit zedníka), uzly stěn, nástroj Zeď. test_lot_walls 128/128, regrese 8 sad PASS. Fallback prototypy build_wall_state/authority nahrazeny. Další: B3 hledání cesty a dveře.
- 22. 11. 2026 večer (main-claude-20261122b-nav): (b) **B3 navigace kolem zdí** ✅ – LotNav v SimAgent, reach_check při nákupu/přesunu, traps_sim. test_lot_nav 85/85, regrese 11 sad PASS. Další: rotace (c) nebo B4 dveře/okna.
- 23. 11. 2026 ráno (main-claude-20261123a-doors): (b) **B4a dveře a okna** ✅ – LotGrid v3 openings, průchod dveřmi v BFS/LotNav, seals_off/door_traps při zazdění, save v3, MP open/unopen, uzly s otvory, nástroj V/O; oprava BFS na hranici parcely. test_lot_doors 147/147, regrese 16 sad PASS. Další: rotace (c) – pomluva postavě jiného hráče / rivalita v práci.
- 23. 11. 2026 večer (main-claude-20261123b-slander): (c) **pomluva přes hranici hráčů** ✅ – posluchač-hráč rozhoduje sám (věřit / nevěřit / říct oběti, výchozí po 12 h), strop 3 pomluvy/den na oběť-hráče, SlanderPolicy + RPC verdiktu + HUD. test_slander_cross_player 97/97, regrese 10 sad PASS. Další: rotace (b) B4b Blender dveře/okna + zamykání dveří.
- 24. 11. 2026 ráno (main-claude-20261124a-locks): (b) **B4b-1 zamykání dveří** ✅ – LotGrid v4 zámky, navigace z pohledu postavy, lock_traps/lock_seals, pravidla klíčů na serveru (+ opuštěný zámek), důsledky zamčení venku v AI, kontrolka, UI L. test_door_locks 119/119, regrese 17 sad PASS. Další: rotace (c) – rivalita v práci / kariéry, nebo (b) B4b-2 Blender dveře + AI zamyká.
- 24. 11. 2026 večer (main-claude-20261124b-career): (c)+(g) **K1 kariéry a rivalita v práci** ✅ – Career + CareerHooks: rozvrh oborů, směna mimo parcelu (chodník, budík), kapacita z deprese/stresu/únavy/vyhoření, události v práci, absence a výtky, nemocenská (pochopení/stigma), vyhazov, hledání práce, souboj o povýšení (NPC i postava), intriky se stropem a odhalením → Rivalry, mzda do lot.funds, server validuje, save v1. test_career 146/146, regrese 15 sad PASS. Další: rotace (b) B4b-2 (Blender dveře/okna, AI zamyká sama) nebo (g) životní náklady a dluhy.
- 25. 11. 2026 ráno (main-claude-20261125a-bills): (g) **životní náklady a dluhy** ✅ – HouseholdBills + BillsHooks, 6 peněžních akcí se serverovou validací, eskalace s trvalými následky (proud, výzva, exekutor), banka/lichvář (tajný dluh, návštěva, odhalení), podpora, finanční stres a třenice „peníze“; test_bills 144/144.
- 25. 11. 2026 večer (main-claude-20261125b-privacy): (b) **B4b-2 soukromí za dveřmi + Blender dveře a okna** ✅ – DoorPrivacy/PrivacyHooks, LotGrid.enclosing_door (omezená výplň + cache), klepání v SimAgent._locked_out, save dynamics.privacy v1, Blender door_leaf/window_1000/window_1500; test_door_privacy 89/89, regrese 17 sad PASS.

- 26. 11. 2026 ráno (main-claude-20261126a-gambling): (g) **hazard se skutečnými penězi** ✅ – GamblingLedger + GamblingHooks, akce gamble napojená na rozpočet, confess_gambling, self_exclude; test_gambling 128/128, regrese PASS.

- 26. 11. 2026 večer (main-claude-20261126b-force): (b)/(c) **B4b-3 trucování a vyražení dveří** ✅ – DoorPrivacy v2 (sulk se sokem, paměť hádek, rozbité dveře, migrace v1), tah AI zalézt po hádce, vyražení hráčem (force) i AI (vzácně), následky pro oběť/svědky/aktéra/ColdWar, rozbité dveře nejdou zamknout, oprava z rozpočtu / zámečník jen s penězi; test_door_force 82/82, regrese 12 sad PASS. Zbývá z B4b: ořez stěn kamerou, vizuál a replikace rozbitých dveří, vloupání zvenku.
- 27. 11. 2026 ráno (main-claude-20261127a-hustle): (g) **K2 šedá ekonomika a drobná kriminalita** ✅ – Hustle + HustleHooks, 5 akcí, účet pokuta, revoke_benefits, postih z rejstříku; test_hustle 138/138, regrese PASS.
- 28. 11. 2026 ráno (main-claude-20261128a-moneygossip): (c)/(g) **drby z peněžních tajemství** ✅ – drby gambling / dirty_money / police ze svědectví odhalení, přiznání bez drbu, drb doma může tajemství provalit (rumor_tip); test_money_gossip 53/53.
- DALŠÍ (28. 11.): (g) drb „debt“ z návštěvy lichváře, skutečné vystěhování, relaps → citlivost okolí; (b) ořez stěn kamerou.
- (starší) DALŠÍ: rotace (f) zvuk – adaptivní hudba podle napětí domácnosti (dluhy, hádky, deprese) + zvuky odchodu a policejního dopisu; (g) později skutečné vystěhování a zastavárna/herna ve městě; (b) ořez stěn kamerou.

### 3. 12. 2026 ráno (main-claude-20261203a-trauma)
- (a) ✅ Trauma a spouštěče – viz výše. Další krok: rotace (d) multiplayer nebo (c) vztahy; v (a) později zúžené volby v dialozích pod úzkostí a spouštěče vázané na místa; render QA ořezu stěn, až poběží Blender.

### 3. 12. 2026 večer (main-claude-20261203b-pvp)
- (d) ✅ Souhlas s konflikty mezi hráči + pravidla serveru viditelná při vstupu – viz (d). Další krok: rotace (c) vztahy (potvrzovací dialog návrhů mezi hráči: rande/usmíření/flirt – navazuje na dnešní souhlas) nebo (b)/(e) render QA ořezu stěn, až poběží Blender; v (d) později pravidla v panelu Nastavení.

### 4. 12. 2026 ráno (main-claude-20261204a-proposals)
- (c)/(d) ✅ Potvrzovací dialog návrhů mezi hráči – viz (d). Další krok: rotace (a) jádro (zúžené volby v dialozích pod úzkostí / spouštěče vázané na místa) nebo (e)/(b) render QA ořezu stěn, až poběží Blender; v (d) později pravidla v panelu Nastavení a pvp v perzistenci držených postav (H4b).

### 4. 12. 2026 večer (main-claude-20261204b-strain)
- (a) ✅ Zúžené volby pod úzkostí – viz (a). Další krok: (a) spouštěče vázané na místa + terapeut/klinika; (b)/(e) render QA ořezu stěn, až poběží Blender; (d) pravidla serveru v panelu Nastavení; otevřené test_ocd_social_anxiety a test_multiplayer (předexistující).

### 5. 12. 2026 ráno (main-claude-20261205a-places)
- (a) ✅ Spouštěče vázané na místa – viz (a). Opraven předexistující test_ocd_social_anxiety (45/45). Další krok: rotace (b) svět – B5 detekce místností/podlahy (navazuje na Places) nebo (d) pravidla serveru v panelu Nastavení; (e)/(b) render QA ořezu stěn, až poběží Blender; terapeut/klinika s městem.

### 5. 12. 2026 večer (main-claude-20261205b-rooms)
- (b) ✅ B5b místnosti, denní světlo, atmosféra se stíněním zdí, natěsnání, info v režimu nákupu (test_room_atmosphere 80/80). Další: (d) pravidla serveru v Nastavení / (c) terapeut-klinika / B5 lampy + podlahy.

### 6. 12. 2026 ráno (main-claude-20261206a-therapy)
- (a) ✅ **Terapie jako proces** (Therapy + TherapyHooks, test_therapy 144/144): objednání přes pojišťovnu (čekání 14–35 dní, kurz 12 sezení, vyřazení po 2 absencích) nebo soukromě (900 kr, storno 450 kr), sezení mimo parcelu (veřejně „Vyřizuje něco ve městě“), terapeutický vztah s roztržkou a opravou, fit terapeuta a nápověda „zkusit jiného“, fokus podle stavu a domácí úkol, těžká sezení, klesající výnos, konec kurzu ≠ vyléčeno, „říct doma“ (opora × stigma), AI s vynecháváním při depresi. Další: ⬜ léky u psychiatra s vedlejšími účinky; ⬜ terapeut jako NPC/místo ve městě.

### 6. 12. 2026 večer (main-claude-20261206b-meds)
- (a) ✅ **Psychiatr a léky**: objednání, návštěva (veřejně neutrální), rozhodnutí podle stavu, nástup po týdnech, osobní odpověď a změna léku, vedlejší účinky a otupělost, pravidelnost, recept za doplatek, vysazení naráz × postupně, prášek na zklidnění s tolerancí/závislostí/odrazem a nebezpečím s alkoholem, AI. Terapie v2: omluva termínu. Další: rotace (d) pravidla serveru v Nastavení / (b) lampy, podlahy, tapety; psychiatr/klinika jako místo ve městě.

### 7. 12. 2026 ráno (main-claude-20261207a-rulespanel)
- (d) ✅ Pravidla serveru v panelu Nastavení + potvrzený stav PvP ochrany – viz (d). Další krok: rotace (b) lampy, podlahy, tapety (Blender) nebo (a) klinika jako místo ve městě; v (d) návrhy NPC hráčům.


### 7. 12. 2026 večer (main-claude-20261207b-lamps)
- (b) ✅ B5c umělé světlo – viz (b). Další krok: (b) podlahy a tapety + Blender modely svítidel, nebo (a) klinika jako místo ve městě.

### 8. 12. 2026 (interactive-claude-20261208-socdep, na přání uživatelky)
- (a) ✅ **Sociální deprivace** z dlouhodobé izolace – viz psychika výše a docs/mental-health.md. Další: místa ve městě pro kontakt (kavárna, klub, skupina), až bude město; vizuální QA soukromého řádku v HUD.

### 8. 12. 2026 odpoledne (main-claude-20261208b-qa665)
- QA ✅ nálezy ChatGPT #665: Pokračovat po návratu do menu (SavePaths – jedno pravidlo složky pro menu i svět), chyba při odchodu světa ze stromu (odpojení od GameClock), sed 0,50 m, test LOD bez čtení zdroje. test_menu_save_directory 31/31. Další: rotace (c)/(b); rozdělit test_household_resume.

### 8. 12. 2026 večer (main-claude-20261208c-disclosure)
- (c) ✅ **„Kdo co ví“ – coming out** (Disclosure + DisclosureHooks, test_disclosure 105/105): fasety jen z identity, graf kdo ví (self / doslech / výchozí), reakce přijetí / potřebuju čas / odmítnutí s pozdějším usazením a změknutím, postava jiného hráče jen vyslechne, vyzrazení jako zrada, zátěž skrývání, AI 1× za 3 dny jen k blízkým bez očekávaného odmítnutí, soukromé řádky, save v1. Další: rotace (b) podlahy/tapety + Blender svítidla, nebo (d)/(e).

### 9. 12. 2026 ráno (main-claude-20261209a-finishes)
- (b) ✅ **B5d podlahy a povrchy stěn** – viz (b). Další krok: rotace (d) multiplayer nebo (e) vizuál (vizuální QA povrchů v okně, Blender svítidla); v (c) přepínač obsahu „předsudky“ a ENet test coming outu.

### 9. 12. 2026 večer (main-claude-20261209b-npcprop)
- (d) ✅ **Návrhy NPC hráčům** – viz (d). Blender 503 → (e) odloženo. Další krok: rotace (e) vizuál (Blender svítidla, vizuální QA povrchů) až poběží Blender, jinak (a) klinika jako místo / (c) přepínač „předsudky“ + ENet test coming outu; z Grok #681 akce „vydrhnout plíseň“ s náklady a návratem vlhkosti.

### 10. 12. 2026 ráno (main-claude-20261210a-prejudice)
- (c) ✅ **Přepínač obsahu „Předsudky kvůli identitě“** (full / muted / off; Grok #676, otázka #675): ztlumeně bez odmítnutí (nejvýš „potřebuju čas“, vždy se usadí v přijetí), vyzrazení a zátěž skrývání poloviční; vypnuto = přijetí, bez vyzrazení a zátěže, nevyřešené reakce se usadí. Rozhoduje server, pravidla v2 klientům. První ENet test coming outu (dedikovaný server + 2 klienti). Blender opět 503 → (e) odloženo. Další: (e) vizuál až poběží Blender; jinak (a) klinika jako místo / (b) „vydrhnout plíseň“ / (c) „žít otevřeně“.

### 12. 12. 2026 večer (main-claude-20261212b-territory)
- (a) ✅ **Vlastní místa a zvyky** – viz (a) a docs/territory.md. ✅ MP: změna rychlosti spolehlivě s epochou (flaky pauza opravena). Další: (b) klinika jako místo / (e) vizuál s Blenderem / (g) zpětná vazba kapitol.

### 13. 12. 2026 ráno (main-claude-20261213a-clinic)
- (b) ✅ **Poliklinika Na Vinici** – krizové centrum nonstop, čekárna se setkáními, doporučení na terapii (docs/clinic.md).

### 13. 12. 2026 večer (main-claude-20261213b-echo)
- (g) ✅ **Ozvěna kapitol** – viz (g) a docs/chapter-echo.md. ✅ Otevřený nález soaku domácnosti uzavřen: osamění v nepřátelské domácnosti → planner dává přednost zprávě kamarádovi (SOCIAL_CRITICAL 25, ×2,2, rozhovory doma beze změny), ve spánku osamění neroste; test_household_dynamics poprvé celý 81/81. Blender 503 → (e) opět odloženo. Další: (e) vizuál polikliniky, až poběží Blender; (c) zneužití tajemství z čekárny v rivalitě; (g) comeback v kariéře a naučené mlčení po odbytí.

### 14. 12. 2026 ráno (main-claude-20261214a-clinicsecret)
- (c) ✅ **Tajemství z čekárny jako zbraň v rivalitě** – akce out_clinic, vzájemné rukojmí, reakce posluchače, oběť se dozví jen od posluchače, žádný drb ani dopad na terapii (docs/clinic-secret.md, test 120/120). Blender 503 → (e) opět odloženo. Další: (e) vizuál polikliniky; (g) comeback v kariéře / naučené mlčení; (c) „říct oběti“ pro posluchače-hráče.

### 14. 12. 2026 večer (main-claude-20261214b-silence)
- (g)/(a) ✅ **Naučené mlčení po odbytí** – vůči člověku / tématu / obecně, líný útlum, zúžená volba po opakovaném odbytí, cesty ven (vyslechnutí, omluva, nabídka, terapie, čas); docs/learned-silence.md, test 103/103. Blender 503 → (e) opět odloženo. Další: (e) vizuál polikliniky; (c) „říct oběti“ + útlum opakovaného vynášení (Grok #710); (g) comeback v kariéře.

### 15. 12. 2026 ráno (main-claude-20261215a-tellvictim)
- (g) ✅ **Comeback v kariéře** (15. 12. 2026 večer) – zádrhel a díra v životopise, kladná pověst z drbů, „Požádat o doporučení“ (ručitele vybírá server, postava jiného hráče rozhodne sama „Přimluvit se“), „Hledat práci a v pohovoru mlžit“ (prověrka jen v prvních 5 směnách), zkušební doba 10 směn s ručitelem, který nese riziko i zisk, comeback = úleva, pravdivý drb, vrácení dřívějšího zařazení (docs/career-comeback.md, test 145/145). Blender 503 → (e) opět odloženo. Další: (e) vizuál polikliniky; (b) další místo ve městě; (c) body Grok #716.
- (c) ✅ **Tajemství z čekárny v1.1** – „Říct to oběti“ pro posluchače včetně hráče (zastat se / věcně / s odstupem, server ověřuje), útlum opakovaného vynášení téhož soka (3 dny, posluchač snáz prokoukne, menší přiživení rivality i pokušení AI), odsouzení oběti vynášeči nic nepřinese (test_clinic_tell 82/82). Blender 503 → (e) opět odloženo. Další: (e) vizuál polikliniky; (g) comeback v kariéře; (b) další místo ve městě.

### 16. 12. 2026 večer (main-claude-20261216b-text)
- (c) ✅ **ClinicSecret v1.2 – zpráva oběti na dálku** (tell_victim_text; inbox se spánkem, snímek v2 + migrace, strop zpráv na pisatele, kontakt) + otestované Grok #716/3,4,5; (b) ✅ determinismus hospody (test_pub_determinism). Blender 503 → (e) opět odloženo. Další: body Grok #722 k hospodě; (e) interiér, až poběží Blender; (d) hráči z jiných domácností v hospodě.


### 2026-12-17 — (b) Hospoda v1.1 ✅
Body Grok #722 hotové (zavíračka, placení krátkých návštěv, série nealka, strop drbu, veřejný zákaz, snímek v2). Další rotace: (d) multiplayer – hosté z jiných domácností v hospodě; (e) interiér hospody (Blender, až bude dostupný).

### 2026-12-17 večer — (d)/(c) Štamgasti U Viaduktu ✅
Šest pojmenovaných lidí z jiných domácností s rozvrhem, vazbami, půjčkami, řečmi čtvrti a rivalitou (docs/pub-regulars.md, test 102/102). Další: (e) interiér hospody a 3D štamgasti (Blender); (a) tělo podle dlouhodobého chování (Grok #728/2); (c) štamgasti mimo hospodu.

### 2026-12-18 ráno — (e) Vizuál: svítidla z Blenderu ✅ (interaktivní běh `interactive-claude-20261218-blender`)
Blender znovu běží → dohnané odložené (e). ✅ **Modely svítidel** (holá žárovka na stojanu, stolní lampička, stojací lampa se stínidlem, LED stojací lampa; tools/blender/lamps_b5.py, assets/models/lamp_*.glb): reálná měřítka, PBR, emisní žárovka/stínidlo/difuzor, světlo v LightSocket, fallback na procedurální; pravidla světla beze změny (test_light_fixture_assets 116/116). ✅ **Rekvizity podniků** (čekárenská lavice, recepce, výčep, stůl, židle, půllitr; tools/blender/venue_props.py) + náhledové scény hospody a čekárny – zatím neumístěné (test_venue_props 68/68). ⬜ Otevřené: skutečný 3D interiér polikliniky/hospody (místa jsou mimo parcelu – potřebuje rozhodnutí, jak se do podniku „vstoupí“), 3D štamgasti, Blender assety ostatních stylů katalogu, autorská oprava vah rukávů kočičí mikiny v Blenderu (C5 – regenerace celého LSX šatníku, mimo rozsah), render QA ořezu stěn (B5a). Předexistující: test_wall_cutaway 120/124 (stejné 4 selhání i na původním kódu).

### 2026-12-18 ráno — (a) Tělo podle života (BodyDrift) ✅ (`main-claude-20261218a-body`)
- ✅ Svaly/tuk z dlouhodobého chování nad stavbou z editoru, kondice, set point, citlivá pravidla PPP, nastavení body_change, MP net_body, save. test_body_drift 62/62. Grok #728/2 vyřešen.
- ⬜ Fyzická práce jako pohyb; posilovna / sport / běh venku ve městě; stárnutí těla v čase hry.
