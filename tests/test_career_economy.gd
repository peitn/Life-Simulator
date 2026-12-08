extends "res://tests/test_base.gd"
## CareerEconomy (scripts/sim/career_economy.gd) + napojení v BillsHooks a main: kariéry → rozpočet domácnosti →
## JEDINÝ finanční tlak → stres/nálada. Ověřuje: příjem z kariéry zvedá rozpočet a snižuje tlak; vyhazov, nemocenská
## a výtky tlak zvyšují; žádný dvojí stres (jeden stresor „life“, jeden moodlet „penize“, ztlumený most fiktivní
## ekonomiky při zapnutých účtech); ohraničenost (fuzz); determinismus a čistota (nic se nemění, žádné RNG);
## save/load; výchozí vypnuto v izolovaných testech; HUD jen slovy; šedá ekonomika čte beze změny personal_strain.
## Spuštění: godot_run scene=res://tests/test_career_economy.tscn
const Bills := preload("res://scripts/sim/household_bills.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const Career := preload("res://scripts/sim/career.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const CareerEconomy := preload("res://scripts/sim/career_economy.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Main := preload("res://main.gd")
var clock: Node


class StubBridge:
	extends RefCounted
	var fx: Dictionary = {}
	var calls := 0
	func step_day(_day: int, _names: Array) -> Dictionary:
		calls += 1
		return fx


func _ready() -> void:
	watchdog_seconds = 115.0
	clock = get_node("/root/GameClock")
	clock.running = false
	var settings = get_node("/root/GameSettings")
	settings.persist = false
	settings.reset()
	_run.call_deferred()


func _run() -> void:
	_units_income()
	_units_job_loss()
	_units_bounds()
	_units_purity()
	_units_sources()
	await _scene()
	await _scene_defaults()
	await _scene_bridge_muted()
	clock.running = false
	finish("test_career_economy")


## Herní čas: den 1 = pondělí.
static func T(day: int, hour: int = 9, minute: int = 0) -> float:
	return float(day - 1) * 1440.0 + float(hour) * 60.0 + float(minute)


const ADULTS := ["A", "B", "C"]


## Čistá kariéra + účty pro jednotkové testy (den 2 = úterý, pracovní den kanceláře).
func _setup(employed: Array, track := "office") -> Array:
	var c := Career.new()
	var b := Bills.new()
	for n in ADULTS:
		c.ensure(n, [], 30, T(1))
	for n in employed:
		c.hire(n, track, 0, T(1))
	b.residents = ADULTS.size()
	b.last_day = 2
	b.first_day = 1
	return [c, b]


func _p(c, b, who: String, funds: int, day := 2) -> float:
	return CareerEconomy.pressure(who, day, funds, b, c, ADULTS)


func _units_income() -> void:
	section("Příjem z kariéry snižuje finanční tlak")
	var cost: int = Bills.new().weekly_cost(3)
	check(cost == Bills.RENT_WEEKLY + Bills.ENERGY_BASE + 3 * Bills.GROCERY_PER_ADULT_DAY * 7, "týdenní náklady 3 dospělých = %d kr" % cost)
	var none: Array = _setup([])
	var one: Array = _setup(["A"])
	var all: Array = _setup(ADULTS)
	var f := 6000
	var p0 := _p(none[0], none[1], "A", f)
	var p1 := _p(one[0], one[1], "A", f)
	var p3 := _p(all[0], all[1], "A", f)
	check(p0 > p1 and p1 >= p3, "bez práce > jeden výdělek ≥ všichni pracují (%.3f > %.3f ≥ %.3f)" % [p0, p1, p3])
	var bd: Dictionary = CareerEconomy.breakdown("A", 2, f, all[1], all[0], ADULTS)
	check(int(bd["income"]) == 3 * 5 * Career.shift_wage("office", 0) and float(bd["runway_weeks"]) < 0.0,
		"příjem = mzda × směny týdně × lidi, žádný schodek (%d kr)" % int(bd["income"]))
	check(is_equal_approx(p3, 0.0), "všichni pracují, bez dluhu → tlak 0")
	# Rezerva: víc peněz v rozpočtu = menší tlak (monotónně).
	var prev := 2.0
	var mono := true
	for k in 12:
		var pk := _p(none[0], none[1], "A", k * 2500)
		if pk > prev + 1e-9:
			mono = false
		prev = pk
	check(mono, "tlak s rostoucí rezervou neroste (bez práce)")
	check(_p(none[0], none[1], "A", 10000000) < 1e-9, "obrovská rezerva → bez výhledového tlaku")
	# Podpora z úřadu práce je příjem.
	var nb: Array = _setup([])
	var pa := _p(nb[0], nb[1], "A", f)
	nb[1].apply_benefits("A", false, T(2))
	check(_p(nb[0], nb[1], "A", f) < pa, "podpora snižuje tlak nezaměstnaného")


func _units_job_loss() -> void:
	section("Vyhazov, nemocenská a výtky zvyšují tlak")
	var s: Array = _setup(["A"])
	var c = s[0]
	var b = s[1]
	var f := 8000
	var before := _p(c, b, "A", f)
	var before_b := _p(c, b, "B", f)
	c.jobs["A"]["warnings"] = 2
	var warned := _p(c, b, "A", f)
	check(warned > before, "výtky (ohrožený jediný příjem) → vyšší tlak (%.3f → %.3f)" % [before, warned])
	c.jobs["A"]["warnings"] = 0
	var sick: Dictionary = c.call_in_sick("A", false, T(2, 8))
	check(bool(sick["ok"]), "nemocenská zavolána")
	var bd: Dictionary = CareerEconomy.breakdown("A", 2, f, b, c, ADULTS)
	check(int(bd["lost"]) == Career.shift_wage("office", 0), "ušlá mzda za den nemoci (%d kr)" % int(bd["lost"]))
	var after_sick := _p(c, b, "A", f)
	check(after_sick > before, "nemocenská → vyšší tlak (%.3f → %.3f)" % [before, after_sick])
	check(CareerEconomy.lost_wage(c, "A", 2 + int(CareerEconomy.BALANCE["lost_window_days"])) == 0, "ušlá mzda po týdnu vyprší")
	c.jobs["A"]["sick"] = []
	c._fire("A", 2)
	check(not c.has_job("A"), "vyhazov")
	var fired := _p(c, b, "A", f)
	check(fired > before + 0.05, "vyhozený: výhled tlačí (%.3f → %.3f)" % [before, fired])
	check(_p(c, b, "B", f) > before_b, "ztráta jediného příjmu tlačí celou domácnost")
	# Těsná domácnost: tlak přeleze práh denního stresu.
	check(_p(c, b, "A", 2500) >= BillsHooks.STRAIN_MIN, "bez práce a s malou rezervou ≥ práh stresu (%.3f)" % _p(c, b, "A", 2500))
	# Dluh a výhled se skládají sub-aditivně (jeden kanál).
	b.add_bill("rent", 3200, -20, -14)
	var debt: float = b.personal_strain("A", 2)
	var bd2: Dictionary = CareerEconomy.breakdown("A", 2, 0, b, c, ADULTS)
	check(debt > 0.0 and float(bd2["outlook"]) > 0.0, "dluh i výhled nenulové")
	check(float(bd2["pressure"]) >= debt and float(bd2["pressure"]) < debt + float(bd2["outlook"]) + 1e-9 and float(bd2["pressure"]) <= 1.0,
		"tlak = dluh ⊕ výhled (≥ dluh, < součet, ≤ 1): %.3f" % float(bd2["pressure"]))


func _units_bounds() -> void:
	section("Ohraničenost (fuzz 600 stavů)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var ok := true
	var cap := float(CareerEconomy.BALANCE["outlook_cap"])
	var detail := ""
	for i in 600:
		var s: Array = _setup([])
		var c = s[0]
		var b = s[1]
		for n in ADULTS:
			if rng.randf() < 0.5:
				c.hire(n, Career.TRACK_IDS[rng.randi_range(0, 4)], rng.randi_range(0, 4), T(1))
				c.jobs[n]["warnings"] = rng.randi_range(0, 3)
				for k in rng.randi_range(0, 6):
					(c.jobs[n]["sick"] as Array).append(rng.randi_range(-5, 12))
			elif rng.randf() < 0.4:
				b.apply_benefits(n, false, T(2))
		if rng.randf() < 0.5:
			b.add_bill(["rent", "energy", "groceries"][rng.randi_range(0, 2)], rng.randi_range(1, 50000), -30, rng.randi_range(-30, 10))
		var funds := rng.randi_range(0, 3) * rng.randi_range(0, 4000000)
		var day := rng.randi_range(1, 12)
		for n in ADULTS:
			var bd: Dictionary = CareerEconomy.breakdown(n, day, funds, b, c, ADULTS)
			var p := float(bd["pressure"])
			var o := float(bd["outlook"])
			if not (is_finite(p) and p >= 0.0 and p <= 1.0 and o >= 0.0 and o <= cap + 1e-9 and p + 1e-9 >= float(bd["debt"])):
				ok = false
				detail = str(bd)
	check(ok, "tlak ∈ [0,1], výhled ≤ strop %.2f, tlak ≥ dluh, vše konečné" % cap, detail)
	# Extrémní / nesmyslné vstupy.
	var s2: Array = _setup(["A"])
	check(is_finite(_p(s2[0], s2[1], "A", -50)) and _p(s2[0], s2[1], "A", -50) <= 1.0, "záporný rozpočet se bere jako 0")
	check(_p(s2[0], s2[1], "nikdo", 0) <= 1.0 and CareerEconomy.pressure("A", 2, 0, null, null, []) <= 1.0, "neznámá postava / chybějící systémy")


func _units_purity() -> void:
	section("Determinismus a čistota")
	var s: Array = _setup(["A", "B"])
	var c = s[0]
	var b = s[1]
	c.call_in_sick("B", false, T(2, 8))
	c.jobs["A"]["warnings"] = 1
	var cs := JSON.stringify(c.to_dict())
	var bs := JSON.stringify(b.to_dict())
	var r1 := JSON.stringify(CareerEconomy.breakdown("A", 2, 3000, b, c, ADULTS))
	var r2 := JSON.stringify(CareerEconomy.breakdown("A", 2, 3000, b, c, ADULTS))
	check(r1 == r2, "stejné vstupy → stejný výsledek")
	check(JSON.stringify(c.to_dict()) == cs and JSON.stringify(b.to_dict()) == bs, "výpočet nemění kariéru ani účty")
	# Kopie přes save formát dává totéž (výhled nemá vlastní stav → nic se neukládá navíc).
	var c2 := Career.new()
	c2.from_dict(JSON.parse_string(cs))
	var b2 := Bills.new()
	b2.from_dict(JSON.parse_string(bs))
	check(JSON.stringify(CareerEconomy.breakdown("A", 2, 3000, b2, c2, ADULTS)) == r1, "po round-tripu snímků stejný výhled")


func _units_sources() -> void:
	section("Zákonnost: žádné akce, šedá ekonomika beze změny")
	var code := ""
	for line in FileAccess.get_file_as_string("res://scripts/sim/career_economy.gd").split("\n"):
		if not line.strip_edges().begins_with("#"):
			code += line + "\n"
	var bad := false
	for w in ["command(", "start_action", "ai_choice", "hustle", "Hustle", "gambl", "rng", "randf", "randi", "on_stressor", "add_moodlet"]:
		if code.find(w) >= 0:
			bad = true
	check(not bad, "career_economy.gd nevybírá akce, nemá RNG, sám nestresuje a nesahá na hazard/šedou ekonomiku")
	for p in ["res://scripts/sim/hustle.gd", "res://scripts/sim/hustle_hooks.gd", "res://scripts/sim/gambling.gd", "res://scripts/sim/gambling_hooks.gd"]:
		var t := FileAccess.get_file_as_string(p)
		check(t.find("CareerEconomy") < 0 and t.find("career_economy") < 0 and t.find("pressure_of") < 0, "%s výhled nečte (brány beze změny)" % p.get_file())
	var s: Array = _setup([])
	var b = s[1]
	b.add_bill("energy", 900, -20, -12)
	var ps: float = b.personal_strain("A", 2)
	CareerEconomy.breakdown("A", 2, 0, b, s[0], ADULTS)
	check(b.personal_strain("A", 2) == ps, "personal_strain (vstup šedé ekonomiky) se propojením nemění")


# ------------------------------------------------------------------ scéna

func _world(seed: int, extra: Dictionary, dir := "") -> Node:
	clock.total_minutes = T(2, 9)   # úterý 9:00
	clock._last_day = clock.get_day()
	clock._last_hour = clock.get_hour()
	Main.household_override = []
	var w := Node3D.new()
	w.set_script(Main)
	w.name = "CareerEconomyWorld%d" % seed
	var cfg := {"mode": "offline", "audio": false, "hud": false, "camera": false, "visuals": false,
		"autosave": false, "autoload": false, "clock": clock}
	cfg.merge(extra, true)
	if dir != "":
		cfg["save_directory"] = dir
	w.net_config = cfg
	add_child(w)
	var n := 0
	for sim in w.sims:
		sim.rng.seed = seed * 7919 + n * 104729 + 13
		sim.think_cooldown = sim.rng.randf_range(0.0, 3.0)
		n += 1
	return w


func _find(w: Node, first: String) -> Node:
	for s in w.sims:
		if s.first_name() == first:
			return s
	return null


func _adults(w: Node) -> Array:
	var out: Array = []
	for s in w.sims:
		if int(s.romance_profile().get("age", 18)) >= 18:
			out.append(String(s.sim_name))
	return out


func _scene() -> void:
	section("Scéna: skutečná domácnost s propojením")
	var w := _world(43, {"careers": true, "bills": true, "career_economy": true}, "user://test-career-economy-%d" % OS.get_process_id())
	var jana = _find(w, "Jana")
	var petr = _find(w, "Petr")
	var eliska = _find(w, "Eliška")
	check(jana != null and petr != null and eliska != null, "Jana, Petr, Eliška")
	if jana == null or petr == null or eliska == null:
		return
	check(w.career_economy_enabled and BillsHooks.linked(w), "cfg career_economy=true zapne propojení")
	CareerHooks.tick(w)
	BillsHooks.tick(w)
	w.bills_ai = false
	w.careers_enabled = false   # nikdo neodchází do práce – test řídí stav přímo
	var c = w.dynamics.career
	var b = w.dynamics.bills
	for s in [jana, petr, eliska]:
		b.ai_day[String(s.sim_name)] = 2
		if not c.jobs.has(String(s.sim_name)):
			c.ensure(String(s.sim_name), [], 30, clock.total_minutes)
		c.quit(String(s.sim_name))
	var jn := String(jana.sim_name)
	var ad := _adults(w)
	var day: int = Bills.day_of(clock.total_minutes)

	section("Mzda jde do rozpočtu a snižuje tlak")
	w.lot.adjust_funds(-int(w.lot.funds) + 3000, clock.total_minutes, "test", "")
	c.hire(jn, "office", 0, clock.total_minutes)
	c.jobs[jn]["warnings"] = 1   # jediný příjem je ohrožený → výhled závisí na rezervě
	var p_before: float = BillsHooks.pressure_of(w, b, jn, day)
	var f0 := int(w.lot.funds)
	CareerHooks._apply_shift(w, jana, {"wage": Career.shift_wage("office", 0)}, clock.total_minutes)
	check(int(w.lot.funds) == f0 + Career.shift_wage("office", 0), "výplata v rozpočtu (%d → %d kr)" % [f0, int(w.lot.funds)])
	var p_after: float = BillsHooks.pressure_of(w, b, jn, day)
	check(p_after < p_before, "vyšší rozpočet → nižší tlak (%.3f → %.3f)" % [p_before, p_after])
	check(not w.lot.ledger.is_empty() and String(w.lot.ledger[-1]["kind"]) == "wage", "kniha parcely: záznam wage")

	section("Jeden kanál stresu")
	var mult: float = Traits.mult_param(jana.trait_profile, "stress_gain")
	c._fire(jn, day)
	var ctx_p: float = BillsHooks.pressure_of(w, b, jn, day)
	check(ctx_p >= BillsHooks.STRAIN_MIN, "po vyhazovu s malou rezervou tlak nad prahem (%.3f)" % ctx_p)
	for s in [jana, petr, eliska]:
		s.mental.stress = 10.0
		s.mental.take_stress_sources()
	BillsHooks._daily_psych(w, b, BillsHooks._live(w), day)
	var got := float(jana.mental.take_stress_sources().get("life", 0.0))
	check(absf(got - ctx_p * BillsHooks.STRAIN_STRESS * mult) < 1e-4, "denní stres = tlak × %.0f × povaha (jednou: %.3f)" % [BillsHooks.STRAIN_STRESS, got])
	check(jana.mood.has_moodlet("penize") and not jana.mood.has_moodlet("financni_starost"), "jeden moodlet „penize“, žádný druhý")
	var n_pen := 0
	for m in jana.mood.moodlets:
		if String(m.get("id", "")) == "penize":
			n_pen += 1
	check(n_pen == 1, "moodlet „penize“ právě jednou")
	# Bez propojení: stejná funkce, starý vzorec (personal_strain), bez výhledu.
	w.career_economy_enabled = false
	check(absf(BillsHooks.pressure_of(w, b, jn, day) - b.personal_strain(jn, day)) < 1e-12, "vypnuto → tlak = personal_strain (beze změny)")
	w.career_economy_enabled = true

	section("HUD jen slovy")
	var lines := "\n".join(w.relationship_lines(jana))
	var ol := ""
	for l in w.relationship_lines(jana):
		if String(l).begins_with("Výhled financí"):
			ol = String(l)
	check(ol != "", "řádek „Výhled financí“ v soukromém HUD", lines)
	var digits := false
	for ch in ol:
		if ch >= "0" and ch <= "9":
			digits = true
	check(not digits, "výhled bez čísel (%s)" % ol)

	section("Save / load")
	var snap := {}
	for n in ad:
		snap[n] = BillsHooks.pressure_of(w, b, String(n), day)
	var sv: Dictionary = w.save_game("manual")
	check(bool(sv.get("ok", false)), "uloženo")
	var cap: Dictionary = load("res://scripts/save/game_save.gd").capture(w)
	check(not JSON.stringify(cap.get("data", {}).keys()).contains("career_economy"), "save nemá žádnou novou sekci")
	c.hire(jn, "office", 4, clock.total_minutes)
	var ld: Dictionary = w.load_game("manual")
	check(bool(ld.get("ok", false)), "načteno")
	var same := true
	for n in ad:
		if absf(BillsHooks.pressure_of(w, w.dynamics.bills, String(n), day) - float(snap[n])) > 1e-12:
			same = false
	check(same and w.career_economy_enabled, "tlak po načtení shodný, propojení zůstává zapnuté")
	w.queue_free()
	await get_tree().process_frame


func _scene_defaults() -> void:
	section("Výchozí stav: izolované testy beze změny")
	var w := _world(44, {"careers": true, "bills": true})
	check(not w.career_economy_enabled and not BillsHooks.linked(w), "headless test s careers+bills: propojení vypnuté")
	w.queue_free()
	await get_tree().process_frame
	var w2 := _world(45, {"careers": true, "bills": false, "career_economy": true})
	check(not w2.career_economy_enabled, "bez účtů se propojení nezapne")
	w2.queue_free()
	await get_tree().process_frame


func _scene_bridge_muted() -> void:
	section("Most fiktivní ekonomiky se při herních účtech ztlumí")
	var w := _world(46, {"careers": true, "bills": true, "economy_psyche": true})
	check(w.dynamics.economy_bridge != null, "most vytvořený")
	w.careers_enabled = false
	w.bills_ai = false
	var before := JSON.stringify(w.dynamics.economy_bridge.to_dict()).md5_text()
	for i in 3 * 24 * 6:
		clock.advance(10.0)
	check(w.dynamics.economy_psyche_muted, "ztlumeno (účty počítají finanční stres)")
	check(JSON.stringify(w.dynamics.economy_bridge.to_dict()).md5_text() != before, "most dál běží jako pískoviště")
	var any := false
	for s in w.sims:
		if s.mood.has_moodlet("financni_starost"):
			any = true
	check(not any, "žádný moodlet „financni_starost“ (žádný druhý stresor)")
	# Kontrola, že ztlumení skutečně něco dělá: stub mostu s nenulovým vstupem.
	var stub := StubBridge.new()
	w.dynamics.economy_bridge = stub
	var s0 = w.sims[0]
	stub.fx = {String(s0.sim_name): {"stress": 5.0, "mood": -4.0, "mood_minutes": 600.0}}
	s0.mental.stress = 10.0
	w.dynamics.economy_psyche_muted = true
	w.dynamics._economy_day(w.sims, 50)
	check(stub.calls == 1 and absf(s0.mental.stress - 10.0) < 1e-9 and not s0.mood.has_moodlet("financni_starost"),
		"ztlumeno: most se posune, ale stres/nálada se neaplikují")
	w.dynamics.economy_psyche_muted = false
	w.dynamics._economy_day(w.sims, 51)
	check(s0.mental.stress > 10.0 and s0.mood.has_moodlet("financni_starost"), "kontrola: bez ztlumení by most přidal druhý stresor")
	w.queue_free()
	await get_tree().process_frame
