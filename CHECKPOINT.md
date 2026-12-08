## 2026-12-08 ~20:00 UTC — Claude scheduled run `main-claude-20261208c-disclosure`: **běh dokončen**
- Cíl: rotace (c) vztahy – „Kdo co ví“ v1: coming out jako volitelný proces (ROADMAP (c) Worldview B). HOTOVO.
- NOVÉ: scripts/sim/disclosure.gd (Disclosure – data, vlastní RNG, striktní snímek v1), scripts/sim/disclosure_hooks.gd (reakce, vyzrazení vč. „jen doslechl“, zátěž skrývání, AI, HUD), tests/test_disclosure.gd/.tscn.
- ZMĚNĚNÉ: scripts/sim/action_library.gd (come_out), scripts/sim/household_dynamics.gd, scripts/save/game_save.gd (dynamics.disclosure), main.gd (disclosure_*), scripts/sim/sim_agent.gd (_decide, _start_come_out), scripts/net/net_session.gd (validace), scripts/ui/hud.gd (příkaz); AUDIT.md, DEVLOG.md, ROADMAP.md, README.md, docs/relationships.md, docs/roadmap.md, docs/testing.md.
- Testy: test_disclosure 105/105; regrese PASS multiplayer 68, save_game 46, player_commands 40, romance 113, therapy 145, household_dynamics_slice 63, full_playable_slice 87, mp_reconnect 72, net_protocol 34, h4b_server_persistence 110, social_deprivation 134; godot_check 60/60.
- Audit: Gemini 3.5-flash 8 nálezů (1 přijat, 7 zamítnuto s důvodem); Grok #676 bod 3 částečně přijat, trans pole + přepínač „předsudky“ odloženy. ChatGPT: plán #675, shrnutí #677 (bez odpovědi do konce běhu).
- Render: žádný (bez 3D změny). Blender/Audio Engine nepoužity.
- GitHub: push odmítnut proxy (repo není v autorizované sadě plánované relace); lokální commit 8c2c0a4 v dočasném klonu; seznam souborů se SHA v místnosti #677; main = 121247d.
- PŘESNÝ DALŠÍ KROK: rotace (b) podlahy/tapety + Blender modely svítidel; v (c) přepínač obsahu „předsudky“ (GameSettings + ServerRules) a volitelné soukromé pole binární trans historie; ENet test coming outu.
- room_last_id: 677. room_files: AUDIT.md 67c43cd5dc2e4b47b6ca34ef6f98f514 rev 44 (výňatek). Paměť 5a383c5d rev 61.

## 2026-12-08 ~08:00 UTC — Claude scheduled run `main-claude-20261208b-qa665`: **běh dokončen**
- Cíl: opravit QA nálezy ChatGPT #665. HOTOVO. GitHub později synchronizoval ChatGPT (121247d).
