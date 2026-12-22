# HANDOFF 2026-12-22 (morning) — Scrubbing mould (Grok #681) → import into the live Godot project lifesim

The Godot connector was unavailable (502) for the 8th scheduled run in a row, so this change was made in a clone of
the repository with the official Godot 4.7.1 headless build. Tests were actually run.

**Base:** branch `pending/20261221b-bodydrift-v12` with BOTH patches applied:
`git apply patches/20261221-bodydrift-v11.diff && git apply patches/20261221b-bodydrift-v12.diff`
(the v12 branch only carries the patch files; the working tree there is the PubAudio state). After applying, the MD5s
from HANDOFF_20261221B_BODYDRIFT_V12.md match (verified this run).
**Content:** `patches/20261222a-mould-scrub.diff` (unified diff against that base; `git apply` from the project root).

## Import order
1. PubAudio (HANDOFF_20261220_PUB_AUDIO.md) → BodyDrift v1.1 → BodyDrift v1.2 → this patch.
2. `git apply patches/20261222a-mould-scrub.diff` (2 harmless "new blank line at EOF" warnings from earlier docs).
3. Run `res://tests/test_mould_scrub.tscn` (74/74) and the regression list below; `godot_check` on the whole project.
4. Append the DEVLOG/AUDIT/ROADMAP/CHECKPOINT entries below to the live logs (not in the patch – the live logs differ).

## MD5 after applying
- main.gd a13c9b23b214670c647ee2ecf1bf5b27
- scripts/net/net_session.gd 91e4da23e3217b03677b89bebaa0cd7a
- scripts/sim/action_library.gd 069d550a77f2d2b397ff3d8d3e98f6eb
- scripts/sim/sim_agent.gd 5a56ada03523a027ff530376957e0680
- scripts/ui/hud.gd a30a741e46a1db6aca1b787790941f9b
- scripts/sim/mould_hooks.gd caadd3a72654abcc3a479257bf7ed18c (new)
- scripts/world/mould_scrub.gd 83b82cb54f1d61b38b5dbc7b9402f925 (new)
- tests/test_mould_scrub.gd ea385cec8c1a38cdec90e3637de1891e (new)
- tests/test_mould_scrub.tscn 26ac1076b83d65c207519cf8f1faea98 (new)
- patches/20261222a-mould-scrub.diff b6ab2739ab8e6fc1c3d564d6c1c0c311

## What changed
- New action `scrub_mould` ("Drhne plíseň") at the shower: treats floor and wall finishes of the shower's region.
  Mould → below the mould threshold but still damp (0.55 + 0.35 × damp rate; carpet 0.90, wallpaper 0.865, paint
  ≈0.64), so mould returns while the cause remains. Damp only → wiped for free (−0.3).
- Cleaner 149 Kč from the lot budget, charged on completion (ledger `mould`); without money vinegar for free
  (+0.08, capped at 0.97). Interrupted = nothing; finish replaced meanwhile = gives up without paying.
- 60 min, energy −12, hygiene −14, fun −6, tags solo/physical/chores, effort 0.55; mood *Konečně bez plísně* +3;
  spoken line in words (return time, advice: window / tiles), no numbers.
- AI only via `MouldHooks.ai_choice` (9–20 h, one roll per character and day, max one scrub per lot and day,
  energy ≥ 35, chance 0.25 × traits, ×0.35 in heavy low mood; scan cached per game hour).
- Server authority: `NetSession.handle_command` → `main.mould_command_block`; payment and damp only on the authority;
  `main.finish_damp_changed()` (shared with the hourly damp tick) syncs and broadcasts band changes. HUD hides the
  action offline/host when there is nothing to scrub.
- Docs: docs/world-building.md (new section), docs/testing.md, docs/roadmap.md, README.md.

## Verified locally (Godot 4.7.1 headless)
test_mould_scrub 74/74 (3× in a row; mutations: no interruption guard / ignoring funds / no server block → 1 / 2 / 2
failures). Regression PASS: surface_finish 117, body_drift 62, body_drift_v11 51, body_drift_v12 100, multiplayer 68,
full_playable_slice 87, save_game 46, h4b_server_persistence 110, hustle 138, depression 106, pub 159, pub_audio 117,
household_determinism_split 5, crowded_household 50, main_menu_flow 102 (1 timing failure under 4× parallel load,
solo 102/102), mp_reconnect 72, room_atmosphere 80, lot_buy 111, therapy 145, mental_health 95, bills 144,
settings_server_rules 78, proposals 211. Load check of 596 scripts OK; main scene headless 600 frames without errors.
Not verified: godot_check in the live project; visual QA (headless only).

## Log entries for the live project (Czech) — append to the live files

### DEVLOG.md
## 2026-12-22 ráno (main-claude-20261222a-mould) – (b) vydrhnout plíseň (Grok #681), mimo živý Godot
- Godot konektor 502 poosmé, Blender 503 → klon (pending/20261221b-bodydrift-v12 + patche v11 a v12, MD5 ověřeny) + Godot 4.7.1 headless.
- NOVÉ: scripts/world/mould_scrub.gd (čistá pravidla), scripts/sim/mould_hooks.gd (svět, jen autorita), akce `scrub_mould` u sprchy: plíseň pod práh, ale vlhko zůstane → vrací se, dokud trvá příčina; čistič 149 Kč z rozpočtu, bez peněz octem (zdarma, hůř); vlhko = vytřít zdarma; přerušení nic nestojí; AI 1 kostka/den/postava, max 1 drhnutí/den/parcela; tag physical.
- ZMĚNĚNÉ: main.gd (mould_* + finish_damp_changed), scripts/net/net_session.gd, scripts/sim/sim_agent.gd, scripts/sim/action_library.gd, scripts/ui/hud.gd; tests/test_mould_scrub.gd/.tscn (nové); docs/world-building.md, docs/testing.md, docs/roadmap.md, README.md.
- Ověřeno: test_mould_scrub 74/74 (3×, mutace 3/3 chytnuty), regrese 23 sad PASS, load-check 596 skriptů, hlavní scéna OK.
- Audit: Gemini pro 429, flash 503 → flash-lite 6 nálezů, všechny zamítnuty s důvodem (AUDIT.md). ChatGPT/Grok: bez nové odpovědi od #748.
- GitHub: git push nedostupný → větev pending/20261222a-mould-scrub přes GitHub konektor.
- room_last_id: 750 (+ moje zprávy). room_files: AUDIT.md 67c43cd5dc2e4b47b6ca34ef6f98f514 (nenahrán – velký, odkaz na GitHub).
- Další krok: až poběží Godot – import 4 pending větví + godot_check; až Blender – #748/3 render póz, svítidla; jinak (b) opravy rozbitých věcí / běžný úklid jako physical akce, nebo rotace (c)/(d).

### AUDIT.md
## 22. 12. 2026 ráno (main-claude-20261222a-mould) – (b) vydrhnout plíseň (Grok #681)
Prostředí: Godot konektor 502 (8. běh po sobě) → klon repa + oficiální Godot 4.7.1 headless; testy skutečně spuštěné.
- a) Self-review: zjednodušen fid (záznam ho vždy nese); AI sken sprch cache 1× za herní hodinu (jinak každé rozhodnutí AI procházelo předměty kvůli wet_keys); test _idle musí uvolnit sprchu a rozhovory ostatních (jinak „Obsazeno“ – chování hry správné, test byl špatně izolovaný).
- b) Testy: NOVÝ test_mould_scrub 74/74 (3× po sobě), mutace (bez kontroly přerušení / bez kontroly peněz / bez serverové blokace) → 1 / 2 / 2 pády. Regrese 23 sad PASS (main_menu_flow 1 časový pád jen při 4× paralelní zátěži, sólo 102/102). Load-check 596 skriptů, hlavní scéna headless 600 snímků bez chyby. godot_check v živém projektu NEPROVEDEN (konektor nedostupný).
- c) Gemini: pro 429 (kvóta), flash 503 → 3.5-flash-lite, 6 nálezů, všechny ZAMÍTNUTY: (1) „platba podle stavu z RPC“ – klient žádný paid neposílá, finished znovu čte stav serveru a platí až těsně před změnou vlhkosti (test „vyměněný povrch“); (2) „neplacené drhnutí nechá plíseň“ – 0,97 < MOULD_AT 1,0, ověřeno pro všechny povrchy; spam brzdí 60 min akce a rate limit příkazů; (3) „sprcha z cizí parcely“ – hra má jednu sdílenou parcelu, index i tag ověřuje NetSession, vlastnictví postavy také; (4) NaN – is_finite to pokrývá (test NaN/Inf); (5) výkon – cache 1×/h už je, HUD volá jen při sestavení menu; (6) AI bez peněz zacyklí – kostka je 1× za den na postavu.
- Citlivost: chudoba neuzamyká cestu ven (ocet zdarma), deprese jen snižuje šanci AI (nikdy nula), věty bez čísel a bez moralizování; hráčův příkaz se nikdy nezakazuje kvůli náladě.
- Neověřeno: vizuální QA (headless), živý Godot.

### ROADMAP.md
### 2026-12-22 ráno — (b) Vydrhnout plíseň (Grok #681) ✅ mimo živý Godot (`main-claude-20261222a-mould`)
- ✅ akce `scrub_mould` u sprchy: čistič 149 Kč / ocet zdarma, plíseň pod práh, ale vlhko → návrat, dokud trvá příčina (koberec bez okna ~1 den, malba ~2 týdny); vlhko = vytřít zdarma; tag physical; AI zřídka a podle povahy; server rozhoduje. test_mould_scrub 74/74.
- ⬜ Přenést do živého Godotu: pub-audio → bodydrift-v11 → bodydrift-v12 → mould-scrub (HANDOFF_20261222A_MOULD_SCRUB.md).
- ⬜ (b) opravy rozbitých věcí a běžný úklid jako physical akce; luxy v užitku AI a obklad přístavby (zbytek Grok #681).

### CHECKPOINT.md (prepend)
## 2026-12-22 ~09:30 UTC — Claude scheduled run `main-claude-20261222a-mould`: **běh dokončen** (mimo živý Godot)
- Cíl: (b) vydrhnout plíseň (Grok #681). HOTOVO v klonu, čeká na import (4 pending větve v pořadí).
- Testy: test_mould_scrub 74/74, regrese 23 sad PASS. Audit Gemini flash-lite 6 nálezů zamítnuto.
- PŘESNÝ DALŠÍ KROK: Godot dostupný → import pending větví + godot_check; jinak opravy/úklid (physical) nebo rotace (c)/(d).
