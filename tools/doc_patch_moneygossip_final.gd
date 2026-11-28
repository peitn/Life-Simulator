extends RefCounted
## Závěrečné zápisy běhu main-claude-20261128a-moneygossip (soubor kvůli tabulátorům ve snippetech).

static func rd(p: String) -> String:
	return FileAccess.open(p, FileAccess.READ).get_as_text()


static func wr(p: String, t: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(t)
	f.close()


static func apply() -> void:
	var a := rd("res://AUDIT.md")
	var anchor := "- ChatGPT: plán #596, bez odpovědi v době auditu. GitHub: add_repo v relaci chybí → nesynchronizováno.\n"
	var grok := "- Grok #597 (5 bodů): 1) strop provalení – zdůvodněno: tip provalí jen tajemství subjektu a reveal() ho vynuluje (nejvýš 1 provalení na tajemství), determinismus = RNG posluchače v savu; 2) přiznání před více posluchači nezakládá drb – pokryto testem (počet drbů beze změny); 3) klientům jdou jen generické repliky, drby zůstávají na autoritě, při vypnutých závislostech nevznikne ani vnitřní záznam – pokryto testem; 4) agency po provalení – OTEVŘENO (snazší „promluvme si“ po provalení); 5) debt drb jen ze svědectví, nesmí vytvořit dluh – přijato pro další krok. Kód k review #598, shrnutí #599.\n"
	if a.count(anchor) == 1:
		wr("res://AUDIT.md", a.replace(anchor, anchor + grok))
	else:
		print("FAIL audit anchor")
	var d := rd("res://DEVLOG.md")
	d = d.replace("- room_last_id: 597 (plán #596, shrnutí #597). room_files: beze změny. Paměť 5a383c5d rev 40.",
		"- room_last_id: 599 (plán #596, Grok #597, review balík #598, shrnutí #599). room_files: beze změny (AUDIT.md v místnosti neaktualizován – 175 kB; stav v paměti a #599). Paměť 5a383c5d rev 40.")
	wr("res://DEVLOG.md", d)
	var cp := """## 2026-11-28 ~08:25 UTC — Claude scheduled run `main-claude-20261128a-moneygossip`: **běh dokončen**
- Cíl: (c)/(g) drby z peněžních tajemství. HOTOVO.
- ZMĚNĚNÉ: scripts/sim/gossip_network.gd, scripts/sim/gambling_hooks.gd, scripts/sim/hustle_hooks.gd, main.gd; NOVÉ: tests/test_money_gossip.gd/.tscn, tools/doc_patch_moneygossip.gd, tools/doc_patch_moneygossip_final.gd; dokumentace README.md, docs/relationships.md, docs/gambling.md, docs/grey-economy.md, docs/testing.md, docs/roadmap.md, ROADMAP.md, AUDIT.md, DEVLOG.md.
- Testy: test_money_gossip 53/53; regrese PASS gossip 116, gambling 128, hustle 138, rivalry 152, gossip_confront 97, save_game 46, bills 144, slander_cross_player 97, adult_social_integration 55, household_score 114, household_dynamics_slice 63, infidelity 157, net_protocol 34, multiplayer 67/67 (paralelně 66/67 – časování); godot_check 60/60.
- Audit: Gemini 3.5-flash 6 nálezů (1 částečně přijat, 5 zamítnuto s důvodem); Grok #597 zodpovězen (#599), bod 4 otevřený. ChatGPT bez odpovědi.
- Audio Engine: retry přenosu stemů HTTP 429. GitHub: NEsynchronizováno (add_repo chybí), HEAD c349df9. Render: žádný. Blender nepoužit.
- Zálohy originálů: previews/automation-backups/main-claude-20261128a/*.bak.
- PŘESNÝ DALŠÍ KROK: (g) drb „debt“ z návštěvy lichváře (jen svědectví) + skutečné vystěhování; snazší rozhovor po provalení (Grok #597/4); (b) ořez stěn kamerou; znovu zkusit tools/fetch_score_audio.tscn.
- room_last_id: 599. Paměť 5a383c5d rev 40.

"""
	wr("res://CHECKPOINT.md", cp + rd("res://CHECKPOINT.md"))
	print("FINAL DONE")
