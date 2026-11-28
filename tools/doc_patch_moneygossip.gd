extends RefCounted
## Jednorázová úprava dokumentace běhu main-claude-20261128a-moneygossip (soubor, ne godot_run_script snippet:
## obal snippetu vkládá tabulátory do víceřádkových řetězců).

static func rd(p: String) -> String:
	return FileAccess.open(p, FileAccess.READ).get_as_text()


static func wr(p: String, t: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(t)
	f.close()


static func rep(p: String, a: String, b: String) -> bool:
	var t := rd(p)
	if t.count(a) != 1:
		print("FAIL anchor ", p, " count=", t.count(a))
		return false
	wr(p, t.replace(a, b))
	return true


static func fix_checkpoint_tabs() -> void:
	var lines := rd("res://CHECKPOINT.md").split("\n")
	var out := PackedStringArray()
	var fixing := true
	for i in lines.size():
		var l := lines[i]
		if fixing and l.begins_with("\t## 2026-11-27 ~21:40"):
			out.append(l.substr(1))
			fixing = false
			continue
		if fixing and l.begins_with("\t"):
			out.append(l.substr(1))
		else:
			out.append(l)
	wr("res://CHECKPOINT.md", "\n".join(out))


static func apply() -> void:
	fix_checkpoint_tabs()
	var audit := """## 2026-11-28 ráno — (c)/(g) drby z peněžních tajemství (`main-claude-20261128a-moneygossip`)
Rozsah: ZMĚNĚNÉ scripts/sim/gossip_network.gd (KINDS gambling/dirty_money/police + MONEY_SECRET_KINDS), scripts/sim/gambling_hooks.gd (svědek v _on_learn, rumor_tip, TIP_CHANCE), scripts/sim/hustle_hooks.gd (svědek v _on_learn, rumor_tip, TIP_CHANCE), main.gd (_apply_gossip_event → rumor_tip s kontrolou obsahu); NOVÉ tests/test_money_gossip.gd/.tscn, tools/doc_patch_moneygossip.gd.

### a) Self-review
- Všechny změněné úseky znovu přečteny. Nové druhy jsou jen pravdivé (fab=false) – smyšlené pomluvy je nevybírají (test: 400 pokusů, 122 smyšlenek, 0 peněžních). Schéma savu GossipNetwork beze změny (v2), staré savy kompatibilní; neznámý druh i druh jiného typu validace odmítne.
- Přiznání drb nezakládá (svěřené tajemství) – přiznání dál bolí míň než odhalení, cesta ven zůstává výhodnější.
- Hazard je závislost: drb o sázkách nevznikne ani se nešíří při vypnutých závislostech; replika nahlas bez detailu („má doma problémy s penězma“); za drb o sázkách vypravěč nedostane „dobrý drb“ (content != ""). HUD subjektu bez čísel.
- rumor_tip: jen autorita (volá ho _apply_gossip_event z gossip_exchange s _gossip_authority()); RNG posluchače (v savu) → deterministické; brány: víra (NaN/≤0), sám sobě, subjekt pryč, posluchač mimo domov / spí, tajemství pod prahem. Opakovaný tip nic nezdvojí – reveal() vynuluje tajemství.
- Nalezeno při psaní dokumentace: snippet godot_run_script vložil tabulátory do víceřádkového zápisu CHECKPOINT.md → opraveno (úpravy dokumentace přes soubor tools/doc_patch_moneygossip.gd).
- Známé omezení: „doma“ = všichni dospělí na parcele (BillsHooks._adults_home); až přibudou NPC z města, omezit na členy domácnosti.

### b) Testy
- NOVÝ test_money_gossip 53/53 (katalog, svědectví a obsah, šíření, smyšlené, snapshot, přiznání, vypnuté závislosti, odhalení → svědci, brány tipu, rozložení 34 % při víře 0,6, provalení přes main._apply_gossip_event, podstrčená událost s vypnutými závislostmi, HUD, výkon ~5 µs).
- Regrese PASS: gossip 116, gambling 128, hustle 138, rivalry 152, gossip_confront 97, save_game 46, bills 144, slander_cross_player 97, adult_social_integration 55, household_score 114, household_dynamics_slice 63, infidelity 157, net_protocol 34, multiplayer 67/67 (1. paralelní běh 66/67 – známé časování „klientské hodiny převzaly pauzu“, samostatně 67/67); godot_check 60/60.

### c) Nezávislý audit
- Gemini 3.5-flash, 6 nálezů: #1 (rumor_tip neověřuje nastavení obsahu) ČÁSTEČNĚ PŘIJAT – share() citlivé drby už filtruje, ale doplněna obrana do hloubky v main (GossipNetwork.content_ok před tipem) + test. Zamítnuto s důvodem: #2 „kaskáda vysaje peníze“ – reveal nebere peníze, jen vynuluje tajemství, další tip nemá co provalit; nové svědectví posluchače je zamýšlené. #3 chybějící now – main.gossip_observe bere autoritativní clock.total_minutes. #4 _awake_home – svět = jedna parcela, posluchač je doma (zapsáno jako omezení). #5 HustleHooks používá vlastní hustle_of / Hustle.MIN_SECRET, ne ledger hazardu (nález z neviděného kódu). #6 duck typing `s.get("away")` je konvence projektu.
- ChatGPT: plán #596, bez odpovědi v době auditu. GitHub: add_repo v relaci chybí → nesynchronizováno.

"""
	rep("res://AUDIT.md", "# Life Simulator – quality audit\n\n", "# Life Simulator – quality audit\n\n" + audit)
	var dv := rd("res://DEVLOG.md")
	dv = dv.replace("\n- 2026-11-28 ~07:45 UTC `main-claude-20261128a-moneygossip`: implementace peněžních drbů + test_money_gossip 52/52 (checkpoint).\n", "\n")
	var dentry := """## 2026-11-28 ~08:20 UTC — Claude scheduled run `main-claude-20261128a-moneygossip`
- (c)/(g) **Drby z peněžních tajemství** (Grok #591/#594): GossipNetwork – nové pravdivé druhy `gambling` (content addiction, replika bez detailu), `dirty_money`, `police`; MONEY_SECRET_KINDS. Svědci = kdo se doma dozvěděl při odhalení prosázených peněz / kšeftu nebo dopisu z policie (GamblingHooks/HustleHooks._on_learn); přiznání drb nezakládá.
- rumor_tip (oba hooks): drb o sázkách / kšeftech / policii, který se donese dospělému doma, zatímco tajemství trvá → šance 0,5 × víra na okamžité provalení (RNG posluchače, jen autorita, respektuje nastavení obsahu). Posluchač si pamatuje, že to začalo drbem.
- Ověřeno: test_money_gossip 53/53; regrese PASS (gossip 116, gambling 128, hustle 138, rivalry 152, gossip_confront 97, save_game 46, bills 144, slander_cross_player 97, adult_social_integration 55, household_score 114, household_dynamics_slice 63, infidelity 157, net_protocol 34, multiplayer 67); godot_check 60/60. Gemini 3.5-flash 6 nálezů (1 částečně přijat – kontrola obsahu v main, 5 zamítnuto s důvodem, AUDIT.md).
- Audio Engine: retry tools/fetch_score_audio.tscn znovu HTTP 429 → stemy „Tíha“ zůstávají syntetická náhrada (TODO).
- GitHub: NEsynchronizováno – nástroj add_repo v plánované relaci chybí; HEAD c349df9. Render: žádný (bez 3D změny). Blender nepoužit.
- Známé problémy: „doma“ = všichni dospělí na parcele (až budou NPC z města, omezit na domácnost); multiplayer test má občasné časování.
- room_last_id: 597 (plán #596, shrnutí #597). room_files: beze změny. Paměť 5a383c5d rev 40.
- Návrh dalšího kroku: (g) drb „debt“ z návštěvy lichváře + skutečné vystěhování; relaps → citlivost okolí; (b) ořez stěn kamerou.

"""
	wr("res://DEVLOG.md", dentry + dv)
	rep("res://ROADMAP.md", "- DALŠÍ: rotace (f) zvuk – adaptivní hudba", "- 28. 11. 2026 ráno (main-claude-20261128a-moneygossip): (c)/(g) **drby z peněžních tajemství** ✅ – drby gambling / dirty_money / police ze svědectví odhalení, přiznání bez drbu, drb doma může tajemství provalit (rumor_tip); test_money_gossip 53/53.\n- DALŠÍ (28. 11.): (g) drb „debt“ z návštěvy lichváře, skutečné vystěhování, relaps → citlivost okolí; (b) ořez stěn kamerou.\n- (starší) DALŠÍ: rotace (f) zvuk – adaptivní hudba")
	wr("res://docs/roadmap.md", rd("res://docs/roadmap.md").rstrip("\n") + """

## Update 28 November 2026 (morning)
- (c)/(g) **Money-secret gossip** ✅: true rumours `gambling` (gated by the addiction content setting, no detail when said aloud), `dirty_money` and `police` are created by the household members who discovered hidden gambling losses, hidden gig income or a police letter. Confessions create no rumour. A money rumour that reaches an adult at home can expose a still-hidden secret immediately (chance 0.5 × belief). Test `test_money_gossip` 53/53.
- Next: a `debt` rumour from loan-shark visits, actual eviction, relapse and how others react to it; camera wall cut-away in (b).
""")
	wr("res://docs/relationships.md", rd("res://docs/relationships.md").rstrip("\n") + """

## Money-secret gossip (28 November 2026)

Three true rumour kinds connect gossip to the household's money secrets (`GossipNetwork.MONEY_SECRET_KINDS`):

| Kind | Created when | Content gate | Said aloud |
|---|---|---|---|
| `gambling` | someone at home discovers hidden gambling losses (`GamblingHooks._on_learn`) | addiction topic | "X apparently has big money problems at home" (no detail) |
| `dirty_money` | hidden gig income is found out (`HustleHooks._on_learn`, revealed) | none | "X apparently earns on the side, not honestly" |
| `police` | a police letter arrives (`HustleHooks._on_learn`, caught) | none | "X apparently has trouble with the police" |

- The witnesses are the adults who learned about it; they believe it fully and may pass it on like any other rumour.
- A confession creates no rumour: it was entrusted, so confessing stays the less damaging way out.
- These kinds can never be fabricated (`fab = false`); slander and invented rumours do not use them.
- When such a rumour reaches an adult who is at home and awake while the secret is still hidden, the secret can come out at once (`rumor_tip`, chance 0.5 × belief, the listener's own RNG, authority only, content setting respected). The result is the same as a normal discovery at home.
- Telling a gambling rumour gives the teller no "good gossip" mood bonus (sensitive content is never rewarded).
- Known limit: "at home" means all adults on the lot; once city NPCs exist this must be restricted to household members.
""")
	wr("res://docs/grey-economy.md", rd("res://docs/grey-economy.md").rstrip("\n") + """

## Gossip (28 November 2026)

Whoever finds out about hidden gig money becomes the witness of a true `dirty_money` rumour; a police letter creates a `police` rumour for everyone at home. A confession creates none. A rumour that reaches someone at home can expose hidden income immediately. See [relationships.md](relationships.md#money-secret-gossip-28-november-2026).
""")
	wr("res://docs/gambling.md", rd("res://docs/gambling.md").rstrip("\n") + """

## Gossip (28 November 2026)

A discovered gambling secret makes the people who found out witnesses of a true `gambling` rumour. It exists only while the addiction topic is enabled, says no detail when spoken aloud and never earns the teller a mood bonus. A confession creates no rumour. If the rumour reaches an adult at home while losses are still hidden, the losses can come out at once. See [relationships.md](relationships.md#money-secret-gossip-28-november-2026).
""")
	rep("res://docs/testing.md", "|---|---|---|\n| `test_household_score`", "|---|---|---|\n| `test_money_gossip` | Money-secret gossip: catalogue (true only, addiction gate, no detail aloud), witnesses and content setting, spreading, no fabricated money rumours, snapshot validation, confessions create no rumour, discovery → witnesses, `rumor_tip` gates and distribution (~30 % at belief 0.6), exposure through `main._apply_gossip_event`, injected event with addiction off, HUD without numbers, performance | 53/53 (28 Nov 2026) |\n| `test_household_score`")
	rep("res://README.md", "## Status\n\n", "## Status\n\n- **28 Nov 2026 (morning):** money-secret gossip (`tests/test_money_gossip.tscn` 53/53): discovered gambling losses, hidden gig income and police letters become true rumours told by those who found out (gambling only with the addiction topic on, no detail said aloud); confessions create none; a rumour reaching someone at home can expose a still-hidden secret.\n")
	rep("res://README.md", "(138 checks)\n", "(138 checks)\ngodot --headless --path . res://tests/test_money_gossip.tscn     # gossip about gambling, gigs and police letters (53 checks)\n")
	print("DOCS DONE")


static func finish_checkpoint(text: String) -> void:
	wr("res://CHECKPOINT.md", text + rd("res://CHECKPOINT.md"))
