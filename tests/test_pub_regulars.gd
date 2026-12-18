extends "res://tests/test_base.gd"
## Štamgasti U Viaduktu – lidé z jiných domácností Podviaduktí ((d)/(c) 17. 12. 2026 večer).
## Jednotky: obsazení (dospělí), deterministická přítomnost a její rozložení, vazby, výběr partnera, povaha, Mirkovy
## půjčky, Vlastiny řeči (TTL, strop, mlčení o kamarádech), Tonda, snímek + fuzz validace.
## Scéna: skutečný svět – návštěva s Jarkou na nealku (žádný posměch), známý štamgast = kontakt, Mirkova půjčka
## a její vrácení/odpis přes rozpočet, Vlastiny veřejné řeči (vidí ostatní, ne vlastník), hádka s Tondou (zákaz obou),
## vypnutá témata, soukromí HUD, save/load a determinismus dvou světů.
## Spuštění: godot_run scene=res://tests/test_pub_regulars.tscn
const Regs := preload("res://scripts/sim/pub_regulars.gd")
const RegHooks := preload("res://scripts/sim/pub_regulars_hooks.gd")
const Pub := preload("res://scripts/sim/pub.gd")
const PubHooks := preload("res://scripts/sim/pub_hooks.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const GameSave := preload("res://scripts/save/game_save.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const Main := preload("res://main.gd")
var clock: Node
var settings: Node


func _ready() -> void:
	watchdog_seconds = 115.0
	clock = get_node("/root/GameClock")
	clock.running = false
	settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units()
	_snapshot()
	await _scene()
	await _determinism()
	settings.reset()
	clock.running = false
	finish("test_pub_regulars")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


# ------------------------------------------------------------------ jednotky
func _units() -> void:
	section("Obsazení: šest dospělých z jiných domácností")
	var ids: Array = Regs.CAST.keys()
	ids.sort()
	check(ids == Regs.IDS and Regs.IDS.size() == 6, "IDS = seřazené klíče CAST")
	var adults := true
	for id in Regs.IDS:
		var c: Dictionary = Regs.CAST[id]
		adults = adults and int(c["age"]) >= 18 and String(c["desc"]) != "" and float(c["p"]) > 0.0 and float(c["p"]) < 1.0
	check(adults, "všichni 18+, s popisem a pravděpodobností příchodu")

	section("Deterministický hod a přítomnost")
	check(Regs.fnv("abc") == Regs.fnv("abc") and Regs.fnv("abc") != Regs.fnv("abd"), "FNV stabilní a citlivý")
	var lo := 1.0
	var hi := 0.0
	for d in 500:
		var x := Regs.det_roll(7, "jarka", d)
		lo = minf(lo, x)
		hi = maxf(hi, x)
	check(lo >= 0.0 and hi < 1.0 and lo < 0.05 and hi > 0.95, "hod v [0,1) a pokrývá rozsah (%.3f–%.3f)" % [lo, hi])
	var r := Regs.new()
	r.world_seed = 4242
	check(not r.present_at("mirek", T(2, 9)), "dopoledne (zavřeno) nikdo")
	check(not r.present_at("vlasta", T(2, 21)) and not r.present_at("jarka", T(7, 18)), "mimo rozvrh ne (Vlasta večer, Jarka v neděli)")
	check(not r.present_at("helena", T(2, 20)), "Helena jen v pátek a sobotu")
	# Tonda po půlnoci: sobota 1:00 patří k pátečnímu večeru (den 5 → index dne 4).
	var fri := Regs.det_roll(4242, "tonda", 4) < 0.7
	check(r.present_at("tonda", T(6, 1)) == fri and r.present_at("tonda", T(5, 22)) == fri, "Tonda po půlnoci = páteční večer")
	check(not r.present_at("tonda", T(5, 1)), "čtvrtek se zavírá o půlnoci – v pátek v 1:00 nikdo")
	check(not r.present_at("nikdo", T(5, 20)) and not r.present_at("mirek", NAN), "neznámé id / NaN = ne")
	var r2 := Regs.new()
	r2.world_seed = 4242
	var same := true
	for d in range(1, 60):
		for id in Regs.IDS:
			same = same and r.present_at(id, T(d, 19, 30)) == r2.present_at(id, T(d, 19, 30))
	check(same, "stejný seed = stejné večery (bez RNG)")
	var r3 := Regs.new()
	r3.world_seed = 99
	var diff := 0
	for d in range(1, 60):
		if r.present_at("mirek", T(d, 19)) != r3.present_at("mirek", T(d, 19)):
			diff += 1
	check(diff > 0, "jiný seed = jiné večery (%d rozdílných)" % diff)
	var cnt := {}
	for d in range(1, 701):
		for id in Regs.IDS:
			if r.present_at(id, T(d, 19, 30)):
				cnt[id] = int(cnt.get(id, 0)) + 1
	var exp := {"jarka": 600 * 0.7, "mirek": 700 * 0.8, "radek": 300 * 0.6, "tonda": 300 * 0.7, "helena": 200 * 0.65,
		"vlasta": 600 * 0.75}
	var ok := true
	for id in exp:
		ok = ok and absf(float(cnt.get(id, 0)) - float(exp[id])) <= 0.15 * float(exp[id])
	check(ok and not r.present_at("vlasta", T(2, 20, 0)), "rozložení příchodů odpovídá rozvrhu ±15 %% (%s)" % str(cnt))
	r.active = false
	check(r.present_during(T(2, 14), T(2, 23)).is_empty() and Regs.validate_snapshot(r.to_dict()) == "", "active = false: nikdo nepřijde (přepínač se neukládá)")
	r.active = true
	r.ban_npc("mirek", T(3, 12), 3)
	check(r.npc_banned("mirek", T(5, 12)) and not r.present_at("mirek", T(5, 19)) and not r.npc_banned("mirek", T(6, 12, 1)),
		"zákaz: 3 dny nikde")
	var during: Array = r.present_during(T(4, 17), T(4, 20))
	var manual: Array = []
	for id in Regs.IDS:
		var t := T(4, 17)
		while t <= T(4, 20):
			if r.present_at(id, t):
				manual.append(id)
				break
			t += 30.0
	check(during == manual, "present_during = vzorky po 30 min (%s)" % str(during))

	section("Vazby, výběr partnera, povaha")
	var b := Regs.new()
	var n := "Jana Nováková"
	b.talk_with(n, "jarka", 5, 1.0, 3)
	check(b.fam_of(n, "jarka") == Regs.TALK_FAM and b.regard_of(n, "jarka") == 5, "rozhovor: známost +6, vztah +5")
	b.talk_with(n, "jarka", 5, 0.0, 4)
	check(b.fam_of(n, "jarka") == Regs.TALK_FAM + 1, "i krátký rozhovor = aspoň +1")
	for i in 40:
		b.talk_with(n, "jarka", 50, 1.0, 5)
	check(b.fam_of(n, "jarka") == 100 and b.regard_of(n, "jarka") == 100, "strop 100")
	check(b.bond(n, "nikdo", true).is_empty() and b.bond("", "jarka", true).is_empty(), "neplatné id / jméno nevytvoří vazbu")
	b.adjust_regard(n, "tonda", -60)
	check(b.pick_partner(n, ["tonda"], 0.5) == "", "s tím, kdo ho nesnáší, si nikdo nepřisedne")
	check(b.pick_partner(n, ["jarka", "tonda"], 0.0) == "jarka" and b.pick_partner(n, [], 0.3) == "", "výběr / prázdno")
	var hits := 0
	for i in 100:
		if b.pick_partner(n, ["jarka", "mirek"], float(i) / 100.0) == "jarka":
			hits += 1
	check(hits >= 85, "známější štamgast je častější partner (%d/100)" % hits)
	check(Regs.compat("tonda", {"vznetlivy": 1.0}) < 0 and Regs.compat("tonda", {"hravy": 1.0}) > 0, "Tonda × vznětlivý = tření")
	check(Regs.compat("vlasta", {"samotar": 1.0}) < 0 and Regs.compat("radek", {"samotar": 1.0}) > Regs.compat("radek", {}),
		"Vlasta samotáře nebaví, Radek ano")
	check(Regs.compat("helena", {"cynik": 1.0}) > Regs.compat("helena", {}) and Regs.compat("jarka", {"x": NAN}) == 3,
		"Helena × cynik sedí; smetí se ignoruje")

	section("Mirek a půjčky")
	var m := Regs.new()
	m.world_seed = 31
	check(not m.can_ask_loan(n, 10), "neznámému nic neprosí")
	m.talk_with(n, "mirek", 10, 1.0, 1)
	for i in 4:
		m.talk_with(n, "mirek", 0, 1.0, 1)
	check(m.can_ask_loan(n, 10), "známému (známost 30) ano")
	var amts := {}
	for i in 60:
		amts[Regs.loan_amount(float(i) / 60.0)] = true
	var ak: Array = amts.keys()
	ak.sort()
	check(ak == [300, 400, 500, 600, 700, 800] and Regs.loan_amount(NAN) == 300, "částka 300–800 po stovkách")
	check(not Regs.lend_decision({"amount": 500, "funds": 1400, "regard": 100, "warm": 1.0, "roll": 0.0}),
		"kdo by neměl na nájem (méně než 3× částka), nepůjčí")
	check(Regs.lend_decision({"amount": 500, "funds": 5000, "regard": 80, "warm": 1.0, "roll": 0.1})
		and not Regs.lend_decision({"amount": 500, "funds": 5000, "regard": -80, "cold": 1.0, "roll": 0.1}), "vztah a povaha rozhodují")
	check(m.lend(n, 500, 10) and not m.lend(n, 300, 10) and m.loan_of(n) == 500 and not m.can_ask_loan(n, 30),
		"půjčka zapsána; druhá ani další prosba, dokud dluží")
	check(String(m.loan_tick(n, 11)["result"]) == "", "první dny nevrací nikdy")
	var res := ""
	var at := 0
	for d in range(12, 40):
		var x: Dictionary = m.loan_tick(n, d)
		if String(x["result"]) != "":
			res = String(x["result"])
			at = d
			check(int(x["amount"]) == 500, "vrácená / odepsaná částka 500")
			break
	check((res == "repaid" and at < 10 + Regs.LOAN_WRITE_OFF) or (res == "written_off" and at == 10 + Regs.LOAN_WRITE_OFF),
		"vyřešeno: %s v den %d" % [res, at])
	check(m.loan_of(n) == 0, "dluh smazán")
	var rep := 0
	var off := 0
	for s in 200:
		var mm := Regs.new()
		mm.world_seed = 1000 + s
		mm.bond(n, "mirek", true)
		mm.lend(n, 400, 0)
		for d in range(1, 30):
			var y: Dictionary = mm.loan_tick(n, d)
			if String(y["result"]) == "repaid":
				rep += 1
			elif String(y["result"]) == "written_off":
				off += 1
	check(rep + off == 200 and rep > 120 and off > 20, "Mirek vrátí asi 3 z 4 půjček (%d vráceno, %d odepsáno)" % [rep, off])

	section("Vlastiny řeči")
	var v := Regs.new()
	check(v.note_talk(n, "drunk", 5) and not v.note_talk(n, "rape", 5) and not v.note_talk("", "drunk", 5), "jen povolené druhy")
	v.note_talk(n, "drunk", 6)
	check(v.talk.size() == 1 and int(v.talk[0]["day"]) == 6, "stejná řeč se jen obnoví")
	check(v.talk_now(T(7, 12)).size() == 1 and v.talk_now(T(10, 0)).is_empty(), "platí 3 dny")
	for i in 40:
		v.note_talk("Člověk %d" % i, "fight", 7)
	check(v.talk.size() == Regs.TALK_MAX, "strop 32 řečí")
	v.prune_talk(T(20, 0))
	check(v.talk.is_empty(), "úklid starých řečí")
	for i in 3:
		v.talk_with(n, "vlasta", 15, 1.0, 1)
	for i in 5:
		v.talk_with(n, "vlasta", 0, 1.0, 1)
	check(v.vlasta_silent(n) and not v.vlasta_silent("Petr Novák"), "o kamarádech Vlasta mlčí")
	v.note_talk(n, "fight", 3)
	v.forget(n)
	check(v.bonds.is_empty() and v.talk.is_empty(), "forget smaže vazby i řeči")

	section("Tonda")
	check(Regs.tonda_fight_p(2, -100, 1.0, 1.0) == 0.0 and Regs.tonda_fight_p(5, -100, 1.0, 0.0) == 0.0, "střízlivý / vypnutá témata = nic")
	check(Regs.tonda_fight_p(5, 0, 0.0, 1.0) == 0.0 and Regs.tonda_fight_p(5, 0, 1.0, 1.0) > 0.0, "s neutrálním vztahem jen vznětlivý")
	check(Regs.tonda_fight_p(6, -100, 1.0, 1.0) <= 0.6 and Regs.tonda_fight_p(6, -100, 0.0, 1.0) > Regs.tonda_fight_p(3, -20, 0.0, 1.0),
		"strop 0,6; víc piv a víc zášti = víc")
	check(Regs.tonda_fight_p(5, -50, NAN, NAN) == 0.0, "NaN = nic")

	section("HUD")
	var h := Regs.new()
	for i in 3:
		h.talk_with(n, "helena", 20, 1.0, 1)
	h.talk_with(n, "mirek", -30, 1.0, 1)
	h.talk_with(n, "mirek", 0, 1.0, 1)
	h.talk_with(n, "mirek", 0, 1.0, 1)
	h.lend(n, 600, 2)
	var pl := "\n".join(h.private_lines(n, T(6, 12)))
	check(pl.find("Helena (kamarádka)") >= 0 and pl.find("Mirek (nemusíme se)") >= 0, "soukromě: kdo je kdo (%s)" % pl)
	check(pl.find("Mirek mi dluží 600 Kč (už 3 dny)") >= 0, "soukromě: dluh a stáří")
	h.ban_npc("tonda", T(6, 12), 3)
	var pub := "\n".join(h.public_npc_lines(T(7, 12)))
	check(pub == "Tonda má zákaz v hospodě U Viaduktu.", "veřejně jen zákaz štamgasta")


func _snapshot() -> void:
	section("Snímek a fuzz validace")
	var r := Regs.new()
	r.world_seed = 777
	r.talk_with("A B", "jarka", 12, 1.0, 3)
	r.lend("A B", 400, 3)
	r.set_flag("A B", "helena", Regs.FLAG_HELENA_STORY)
	r.note_talk("C D", "drunk", 4)
	r.ban_npc("tonda", T(4, 22), 3)
	var d: Dictionary = r.to_dict()
	check(Regs.validate_snapshot(d) == "", "platný snímek")
	var q := Regs.new()
	check(q.from_dict(JSON.parse_string(JSON.stringify(d))), "projde i přes JSON (inty jako floaty)")
	check(q.to_dict() == d, "round-trip beze ztráty")
	check(q.has_flag("A B", "helena", Regs.FLAG_HELENA_STORY) and q.loan_of("A B") == 400 and q.world_seed == 777, "příznaky, dluh, seed")
	check(Regs.new().from_dict({}) and Regs.new().to_dict()["npc"].size() == 6, "{} = čistý start")
	var muts := [
		["version", 2], ["seed", -1], ["seed", 1.5], ["extra", 1], ["bonds", []], ["talk", {}], ["npc", {}],
	]
	var all_bad := true
	for mu in muts:
		var x := d.duplicate(true)
		x[mu[0]] = mu[1]
		all_bad = all_bad and Regs.validate_snapshot(x) != ""
	var deep := [
		func(x): x["bonds"]["A B"]["jarka"]["fam"] = 101,
		func(x): x["bonds"]["A B"]["jarka"]["regard"] = -101,
		func(x): x["bonds"]["A B"]["jarka"]["loan"] = -1,
		func(x): x["bonds"]["A B"]["jarka"]["flags"] = 256,
		func(x): x["bonds"]["A B"]["jarka"]["last_day"] = NAN,
		func(x): x["bonds"]["A B"]["jarka"].erase("ask_day"),
		func(x): x["bonds"]["A B"]["jarka"]["hack"] = 1,
		func(x): x["bonds"]["A B"]["zloděj"] = x["bonds"]["A B"]["jarka"].duplicate(),
		func(x): x["bonds"]["x".repeat(65)] = {},
		func(x): x["npc"]["tonda"]["ban_until"] = INF,
		func(x): x["npc"].erase("tonda"),
		func(x): x["talk"].append({"name": "E", "kind": "murder", "day": 1}),
		func(x): x["talk"].append({"name": "E", "kind": "drunk", "day": 1.5}),
		func(x): x["talk"].append({"name": "", "kind": "drunk", "day": 1}),
		func(x): x["stats"]["talks"] = -3,
	]
	for f in deep:
		var x := d.duplicate(true)
		f.call(x)
		all_bad = all_bad and Regs.validate_snapshot(x) != ""
	check(all_bad, "všech %d poškozených snímků odmítnuto" % (muts.size() + deep.size()))
	var big := d.duplicate(true)
	for i in 40:
		big["talk"].append({"name": "N%d" % i, "kind": "drunk", "day": 1})
	check(Regs.validate_snapshot(big) == "size", "přes strop řečí odmítnuto")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var crashed := false
	for i in 300:
		var x := d.duplicate(true)
		var keys: Array = ["seed", "bonds", "npc", "talk", "stats", "version"]
		var junk: Array = [null, -1, 1e300, "x", [], {}, NAN, true, {"a": 1}]
		x[keys[rng.randi() % keys.size()]] = junk[rng.randi() % junk.size()]
		var e := Regs.validate_snapshot(x)
		var z := Regs.new()
		var okk := z.from_dict(x)
		if okk != (e == "") or (not okk and (not z.bonds.is_empty() or z.world_seed != 0)):
			crashed = true
	check(not crashed, "300 náhodných poškození: odmítnutí = čistý stav, nikdy částečný")
	var bad := Regs.new()
	bad.talk_with("Z", "jarka", 5, 1.0, 1)
	var bd := d.duplicate(true)
	bd["seed"] = "x"
	check(not bad.from_dict(bd) and bad.bonds.is_empty(), "neplatný snímek vymaže i předchozí stav")


# ------------------------------------------------------------------ scéna
func _world(seed_v: int) -> Node:
	clock.total_minutes = T(2, 17)
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "PubRegsWorld%d" % seed_v
	w.net_config = {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock, "careers": true, "bills": true}
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed_v * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	w.bills_ai = false
	w.gambling_ai = false
	w.hustle_ai = false
	w.pub_ai = false
	w.careers_enabled = false
	for s in w.sims:
		w.dynamics.bills.ai_day[String(s.sim_name)] = 2
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _home(sims: Array) -> void:
	for s in sims:
		if s.away:
			s._come_back()
		s.command({"id": "cancel"}, null)
		for k in s.needs.values:
			s.needs.values[k] = 85.0


## První den >= from, kdy je `id` v hospodě v hodinu `hour` (a nikdo z `absent`).
func _day_with(r, id: String, hour: int, from: int, absent: Array = []) -> int:
	for d in range(from, from + 400):
		if not r.present_at(id, T(d, hour)):
			continue
		var ok := true
		for a in absent:
			if r.present_at(String(a), T(d, hour)) or r.present_at(String(a), T(d, hour + 2)):
				ok = false
		if ok:
			return d
	return -1


func _visit(w, s, action_id: String, day: int, hour: int, planned: int, frac := 1.0) -> bool:
	clock.total_minutes = T(day, hour)
	if not bool(PubHooks.begin(w, s, action_id).get("ok", false)):
		return false
	w.dynamics.pub.recs[String(s.sim_name)]["planned"] = planned
	clock.total_minutes = T(day, hour) + 150.0
	PubHooks.finished(w, s, ActionLibrary.get_action(action_id), frac, frac < 1.0)
	return true


func _ledger(w, from: int, kind: String) -> int:
	var sum := 0
	for i in range(from, w.lot.ledger.size()):
		if String(w.lot.ledger[i]["kind"]) == kind:
			sum += int(w.lot.ledger[i]["amount"])
	return sum


func _scene() -> void:
	var w := _world(91)
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	check(jana != null and petr != null, "Jana a Petr")
	if jana == null or petr == null:
		return
	var r = w.dynamics.pub_regulars
	var p = w.dynamics.pub
	var jn := String(jana.sim_name)
	jana.by_player = true
	RegHooks.ensure_seed(w, r)
	check(r.world_seed > 0, "seed odvozen ze jmen domácnosti (%d)" % r.world_seed)

	section("Jarka u stolu: nealko bez posměchu")
	var st: Dictionary = jana.psy.subs._st("alcohol")
	st["craving"] = 0.9
	var dj := _day_with(r, "jarka", 18, 2, ["tonda"])
	check(dj > 0, "den s Jarkou (bez Tondy): %d" % dj)
	var jeers := 0
	var supports0: int = int(r.stats["jarka_support"])
	var day := dj
	for i in 6:
		_home([jana, petr])
		day = _day_with(r, "jarka", 18, day, ["tonda"])
		jana.mood.remove_moodlet("hospoda_posmech")
		if not _visit(w, jana, "pub_visit_sober", day, 18, 0):
			check(false, "nealko večer %d (den %d) nešel" % [i + 1, day])
		if jana.mood.has_moodlet("hospoda_posmech"):
			jeers += 1
		day += 1
	check(jeers == 0 and int(r.stats["jarka_support"]) - supports0 == 6, "6 večerů s Jarkou: posměch %d, opora %d×" % [jeers, int(r.stats["jarka_support"]) - supports0])
	check(r.fam_of(jn, "jarka") > 0 and r.regard_of(jn, "jarka") > 0, "Jarka a Jana se znají (známost %d, vztah %d)" % [r.fam_of(jn, "jarka"), r.regard_of(jn, "jarka")])
	st["craving"] = 0.0

	section("Známý štamgast = skutečný kontakt")
	r.bonds.erase(jn)
	var dm := _day_with(r, "mirek", 19, day, ["jarka", "tonda", "radek", "helena", "vlasta"])
	_home([jana, petr])
	jana.needs.values["social"] = 30.0
	RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 1, "share": 1.0, "k": 1.0, "present": ["mirek"], "now": T(dm, 21)})
	var gain_unknown: float = float(jana.needs.values["social"]) - 30.0
	var b: Dictionary = r.bond(jn, "mirek", true)
	b["fam"] = 50
	b["regard"] = 50
	b["ask_day"] = dm
	jana.needs.values["social"] = 30.0
	RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 1, "share": 1.0, "k": 1.0, "present": ["mirek"], "now": T(dm, 21)})
	var gain_known: float = float(jana.needs.values["social"]) - 30.0
	check(gain_unknown == 0.0 and gain_known >= RegHooks.SOCIAL_GAIN - 0.01, "cizí štamgast nic, známý +%.1f sociální" % gain_known)
	check(jana.mood.has_moodlet("hospoda_stamgast_mirek"), "nálada „Pokecal(a) jsem s Mirkem“")

	section("Mirek si půjčí – a vrátí, nebo ne")
	b["ask_day"] = -1000000
	b["regard"] = 100
	jana.trait_profile = {"optimista": 1.0}
	var led0: int = w.lot.ledger.size()
	var asked := false
	for i in 40:
		RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 1, "share": 1.0, "k": 1.0, "present": ["mirek"], "now": T(dm + i * 8, 21)})
		if r.loan_of(jn) > 0:
			asked = true
			break
		b["ask_day"] = -1000000
	var lent: int = -_ledger(w, led0, "pub_loan")
	check(asked and lent == r.loan_of(jn) and lent >= 300 and lent <= 800, "Jana půjčila %d Kč z rozpočtu parcely" % lent)
	check("\n".join(w.relationship_lines(jana)).find("Mirek mi dluží %d Kč" % lent) >= 0, "Jana to vidí v HUD")
	check("\n".join(w.relationship_lines(petr)).find("Mirek mi dluží") < 0, "Petr ne (soukromé)")
	var led1: int = w.lot.ledger.size()
	r.bond(jn, "mirek")["regard"] = 50
	var reg0: int = r.regard_of(jn, "mirek")
	var loan_day: int = int(r.bond(jn, "mirek")["loan_day"])
	var outcome := ""
	for d in range(loan_day + 1, loan_day + Regs.LOAN_WRITE_OFF + 2):
		clock.total_minutes = float(d) * 1440.0 + 20.0 * 60.0 + 5.0
		w.dynamics.pub.set_meta("tick_t", -1.0e12)
		PubHooks.tick(w)
		if r.loan_of(jn) == 0:
			outcome = "repaid" if _ledger(w, led1, "pub_loan") == lent else "written_off"
			break
	check(outcome != "", "půjčka vyřešena (%s) přes denní krok hospody" % outcome)
	if outcome == "repaid":
		check(r.regard_of(jn, "mirek") > reg0, "vrátil: vztah nahoru")
	else:
		check(r.regard_of(jn, "mirek") < reg0 and _ledger(w, led1, "pub_loan") == 0, "odepsáno: peníze pryč, vztah dolů")
	var forced := Regs.new()
	forced.world_seed = 3
	forced.lend("X", 500, 0)
	check(String(forced.loan_tick("X", Regs.LOAN_WRITE_OFF)["result"]) == "written_off", "po 21 dnech vždy odpis")

	section("Mirek: kdo nemá na nájem, nepůjčí")
	w.lot.adjust_funds(850 - int(w.lot.funds), clock.total_minutes, "test", "")
	r.bond(jn, "mirek")["loan"] = 0
	var led2: int = w.lot.ledger.size()
	for i in 20:
		r.bond(jn, "mirek")["ask_day"] = -1000000
		RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 1, "share": 1.0, "k": 1.0, "present": ["mirek"], "now": T(200 + i, 21)})
	check(_ledger(w, led2, "pub_loan") == 0 and r.loan_of(jn) == 0, "s 850 Kč v rozpočtu (< 3 × 300) nikdy")
	w.lot.adjust_funds(20000 - int(w.lot.funds), clock.total_minutes, "test", "")

	section("Vlasta: Podviaduktí ví (vlastník to ve veřejných řečech nevidí)")
	r.talk = []
	RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 5, "share": 1.0, "k": 1.0, "present": ["vlasta"], "now": T(300, 19)})
	clock.total_minutes = T(300, 21)
	var pl := "\n".join(w.relationship_lines(petr))
	check(pl.find("V Podviaduktí se povídá, že se Jana v hospodě pěkně zřídila.") >= 0, "Petr slyší řeči (ženský rod)")
	check("\n".join(w.relationship_lines(jana)).find("V Podviaduktí se povídá, že se Jana") < 0, "Jana sama sebe v řečech nevidí")
	clock.total_minutes = T(303, 21)
	check("\n".join(w.relationship_lines(petr)).find("Podviaduktí") < 0, "za 3 dny je po řečech")
	r.talk = []
	var vb: Dictionary = r.bond(jn, "vlasta", true)
	vb["fam"] = 60
	vb["regard"] = 60
	RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 6, "share": 1.0, "k": 1.0, "present": ["vlasta"], "now": T(304, 19)})
	check(r.talk.is_empty(), "o kamarádce Vlasta mlčí")
	vb["regard"] = 0
	RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 6, "share": 1.0, "k": 0.0, "present": ["vlasta"], "now": T(304, 19)})
	check(r.talk.is_empty(), "vypnutá témata závislostí: žádné řeči o pití")

	section("Tonda: hádka, zákaz obou, Radek odchází")
	var tb: Dictionary = r.bond(jn, "tonda", true)
	tb["regard"] = -80
	tb["fam"] = 40
	var fights0: int = int(r.stats["tonda_fights"])
	var fought := false
	for i in 60:
		r.npc["tonda"]["ban_until"] = -Regs.T_ABS
		p.recs.erase(jn)
		r.bond(jn, "tonda")["regard"] = -80
		RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 5, "share": 1.0, "k": 1.0, "present": ["tonda", "radek"],
			"now": T(310 + i, 22)})
		if int(r.stats["tonda_fights"]) > fights0:
			fought = true
			check(r.npc_banned("tonda", T(310 + i, 23)) and p.banned(jn, T(310 + i, 23)), "zákaz Tondy i Jany (5 piv)")
			check(not r.present_at("tonda", T(311 + i, 22)), "Tonda další den v hospodě není")
			clock.total_minutes = T(310 + i, 23)
			check("\n".join(w.relationship_lines(petr)).find("Tonda má zákaz v hospodě U Viaduktu.") >= 0, "veřejný řádek o Tondově zákazu")
			break
	check(fought, "hádka s Tondou nastala (opilá, zášť)")
	check(r.regard_of(jn, "radek") < 0, "Radek křik nesnáší (vztah %d)" % r.regard_of(jn, "radek"))
	var fk: int = int(r.stats["tonda_fights"])
	for i in 60:
		r.npc["tonda"]["ban_until"] = -Regs.T_ABS
		RegHooks.after_visit(w, jana, {"mode": "drink", "drinks": 6, "share": 1.0, "k": 0.0, "present": ["tonda"], "now": T(400 + i, 22)})
	check(int(r.stats["tonda_fights"]) == fk, "vypnutá témata: Tonda se nehádá nikdy")
	r.npc["tonda"]["ban_until"] = -Regs.T_ABS
	var t0: int = r.regard_of(jn, "tonda")
	RegHooks.after_visit(w, jana, {"mode": "round", "drinks": 0, "share": 1.0, "k": 1.0, "present": ["tonda", "jarka"], "now": T(470, 22)})
	check(r.regard_of(jn, "tonda") >= t0 + RegHooks.ROUND_REGARD_TONDA - 2, "runda: Tonda je hned kámoš (%d → %d)" % [t0, r.regard_of(jn, "tonda")])

	section("Radek: tiché posezení je jeho volba, příběh o cestě ven")
	r.bonds.erase(jn)
	jana.mental.stress = 70.0
	jana.mood.remove_moodlet("hospoda_radek")
	var rb: Dictionary = r.bond(jn, "radek", true)
	rb["regard"] = 0
	for i in 5:
		RegHooks._role_scene(w, jana, r, "radek", "drink", 1, 1.0, 1.0, 500 + i, {"uzkostlivy": 0.0})
	check(not jana.mood.has_moodlet("hospoda_radek"), "cizímu (vztah 0) si Radek nepřisedne")
	rb["regard"] = 20
	RegHooks._role_scene(w, jana, r, "radek", "drink", 1, 1.0, 1.0, 506, {"uzkostlivy": 0.0})
	check(jana.mood.has_moodlet("hospoda_radek"), "komu věří a komu je zle, s tím posedí")
	rb["fam"] = 50
	rb["regard"] = 40
	RegHooks._role_scene(w, jana, r, "radek", "drink", 1, 1.0, 1.0, 507, {"uzkostlivy": 0.0})
	RegHooks._role_scene(w, jana, r, "radek", "drink", 1, 1.0, 1.0, 508, {"uzkostlivy": 0.0})
	check(r.has_flag(jn, "radek", Regs.FLAG_RADEK_STORY), "příběh (terapie zabrala) řekne jednou")
	jana.mental.stress = 10.0

	section("Výkon")
	var us0 := Time.get_ticks_usec()
	for i in 200:
		r.present_during(T(600 + i, 17), T(600 + i, 19, 30))
	var per_presence := float(Time.get_ticks_usec() - us0) / 200.0
	us0 = Time.get_ticks_usec()
	for i in 200:
		RegHooks.after_visit(w, jana, {"mode": "sober", "drinks": 0, "share": 1.0, "k": 1.0, "present": ["jarka", "radek", "helena"], "now": T(600 + i, 21)})
	var per_visit := float(Time.get_ticks_usec() - us0) / 200.0
	check(per_presence < 1000.0 and per_visit < 2000.0, "přítomnost %.0f µs, dopady návštěvy %.0f µs" % [per_presence, per_visit])

	section("Celá návštěva přes PubHooks + AI tah „za Jarkou“")
	var dj2 := _day_with(r, "jarka", 18, 480, ["tonda"])
	_home([jana, petr])
	r.bonds.erase(jn)
	check(_visit(w, jana, "pub_visit", dj2, 18, 1), "Jana na pivo v den %d" % dj2)
	check(not r.bonds.get(jn, {}).is_empty(), "štamgasti si Janu zapamatovali (%s)" % str(r.bonds.get(jn, {}).keys()))
	var jb: Dictionary = r.bond(jn, "jarka", true)
	jb["fam"] = 80
	jb["regard"] = 80
	clock.total_minutes = T(dj2, 18)
	check(RegHooks.liked_present(w, jana) == r.present_at("jarka", T(dj2, 18)), "AI ví, že tam je oblíbená Jarka")
	var base := {"hour": 18, "lonely": 0.3, "stress": 0.0, "habit": 0.0, "craving": 0.0, "roll": 0.1, "roll2": 1.0}
	var hits_with := 0
	var hits_without := 0
	for i in 100:
		var pp := Pub.new()
		var inp := base.duplicate()
		inp["roll"] = float(i) / 100.0
		var inp2 := inp.duplicate()
		inp2["liked_regular"] = true
		if pp.ai_pub("A", inp, T(9, 18), {"age": 30, "funds": 5000}) != "":
			hits_without += 1
		var pq := Pub.new()
		if pq.ai_pub("A", inp2, T(9, 18), {"age": 30, "funds": 5000}) != "":
			hits_with += 1
	check(hits_with == hits_without + 8, "oblíbený štamgast: +8 p. b. šance jít do hospody (%d vs %d)" % [hits_with, hits_without])

	section("Uložení a načtení")
	jana.trait_profile = {}
	var cap: Dictionary = GameSave.capture(w, true)
	check(bool(cap.get("ok", false)), "capture ok")
	var data: Dictionary = cap.get("data", {})
	check(data["dynamics"].has("pub_regulars") and Regs.validate_snapshot(data["dynamics"]["pub_regulars"]) == "", "save obsahuje platné štamgasty")
	check(bool(GameSave.validate_data(data, w).get("ok", false)), "save projde validací")
	var before: Dictionary = r.to_dict()
	r.from_dict({})
	var ap: Dictionary = GameSave.apply(w, data, true)
	check(bool(ap.get("ok", false)) and w.dynamics.pub_regulars.to_dict() == before, "načtení obnoví vazby, dluhy, řeči i seed")
	var broken: Dictionary = data.duplicate(true)
	broken["dynamics"]["pub_regulars"]["bonds"][jn]["jarka"]["regard"] = 999
	check(String(GameSave.validate_data(broken, w).get("reason", "")) == "bad_pub_regulars", "poškozená sekce = save odmítnut")
	var old: Dictionary = data.duplicate(true)
	old["dynamics"].erase("pub_regulars")
	check(bool(GameSave.validate_data(old, w).get("ok", false)), "starší save bez sekce projde")
	w.queue_free()
	await get_tree().process_frame


## Dva nezávislé světy se stejným seedem: 20 večerů AI návštěv (vše přes PubHooks) → stejné vazby, půjčky, řeči.
func _determinism() -> void:
	section("Determinismus dvou světů")
	var snaps: Array = []
	for rep in 2:
		var w := _world(57)
		for s in w.sims:
			s.psy.subs._st("alcohol")["craving"] = 0.5
		var r = w.dynamics.pub_regulars
		RegHooks.ensure_seed(w, r)
		var sims: Array = w.sims.duplicate()
		for d in range(2, 22):
			_home(sims)
			var s = sims[d % sims.size()]
			_visit(w, s, "pub_round" if d % 5 == 0 else ("pub_visit_sober" if d % 3 == 0 else "pub_visit"), d, 19, 1 + d % 5)
			clock.total_minutes = T(d, 20, 5)
			w.dynamics.pub.set_meta("tick_t", -1.0e12)
			PubHooks.tick(w)
		snaps.append([r.to_dict(), int(w.lot.funds)])
		w.queue_free()
		await get_tree().process_frame
	check(snaps[0][0] == snaps[1][0] and snaps[0][1] == snaps[1][1], "stejný seed = stejné vazby, dluhy, řeči a rozpočet")
	check(int(snaps[0][0]["stats"]["talks"]) > 0, "štamgasti se opravdu bavili (%d rozhovorů)" % int(snaps[0][0]["stats"]["talks"]))


## Souhrn i do souboru (výstup nástroje se u dlouhých logů zkracuje).
func finish(test_name: String) -> void:
	var f := FileAccess.open("user://test_pub_regulars.log", FileAccess.WRITE)
	if f != null:
		f.store_string("%d prošlo, %d selhalo\n%s" % [_passed, _failed, "\n".join(_failures)])
		f.close()
	super.finish(test_name)
