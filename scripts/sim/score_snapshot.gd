extends RefCounted
## Tlak domácnosti pro adaptivní hudbu („Tíha“, běh 27. 11. 2026 večer).
##
## Počítá JEN autorita (offline / server) z existujících systémů a vrací malý, kvantovaný slovník pro jednu postavu:
##   money    0..1  osobní finanční tlak (HouseholdBills.personal_strain: dluh po splatnosti, odpojený proud,
##                  výzva k vystěhování, prázdná spíž, exekutor, lichvář, zmeškané splátky)
##   conflict 0..1  nejhorší napětí s někým z domácnosti (ColdWar: stupeň 0..2 + horkost 0..1)
##   low      0..1  skleslost (deprese dep.burden, když je obsah duševního zdraví povolený) a špatná nálada
##   secret   0 / 1 postava teď nese tajemství (tajný dluh u lichváře, tajené prohry, tajný příjem z kšeftu,
##                  tajný románek, o kterém partner neví)
##   letters  int   počítadlo „dopisů domů“ (upomínka, výzva k vystěhování, dopis z policie) – jen pro zvukový cue
## Slovník je soukromý: v síti putuje jen vlastníkovi postavy uvnitř net_detail (_s2c_private), stejnou cestou
## jako soukromé řádky HUD. Hudba z něj nic nevyvozuje pro jiné hráče a nic neposílá zpět.
## Kvantizace po 0,05 drží net_detail stabilní (nový hash = nové odeslání jen při skutečné změně).

const QUANT := 0.05
const KEYS := ["money", "conflict", "low", "secret", "letters"]
## Nálada (−100..100): od −15 začíná „low“, plně kolem −60 (strop podílu nálady 0,6).
const MOOD_LOW_FROM := -15.0
const MOOD_LOW_FULL := -60.0
const MOOD_LOW_SHARE := 0.6
## Váha složek konfliktu: studená válka (stupeň 2) sama dá 0,9, horkost přidá zbytek.
const CONFLICT_STAGE_W := 0.45
const CONFLICT_HEAT_W := 0.4
const MAX_LETTERS := 1000000
## Samotné tajemství skladbu nespustí (0,3 < práh vstupu 0,35) – jen ji zabarví, když už hraje.
const SECRET_WEIGHT := 0.3
## Podíl deprese na vrstvě „low“ při ztlumeném režimu duševního zdraví.
const MUTED_SHARE := 0.6


static func q(v: float) -> float:
	if not is_finite(v):
		return 0.0
	return snappedf(clampf(v, 0.0, 1.0), QUANT)


static func empty() -> Dictionary:
	return {"money": 0.0, "conflict": 0.0, "low": 0.0, "secret": 0.0, "letters": 0}


## world = Main (autorita), s = SimAgent. Bez autority / bez dat vrací prázdný snapshot.
static func compute(world, s, letters: int = 0) -> Dictionary:
	var out := empty()
	if world == null or s == null or not is_instance_valid(s):
		return out
	var n := String(s.get("sim_name"))
	var dyn = world.get("dynamics")
	var clock = world.get("clock")
	var now := float(clock.total_minutes) if clock != null else 0.0
	# peníze
	if dyn != null and world.has_method("_bills_on") and world._bills_on() and dyn.get("bills") != null:
		var b = dyn.bills
		out["money"] = q(b.personal_strain(n, b.day_of(now)))
	# konflikt
	if dyn != null and dyn.get("cold_war") != null and world.has_method("get_sims"):
		var worst := 0.0
		for o in world.get_sims():
			if o == s or not is_instance_valid(o):
				continue
			var on := String(o.get("sim_name"))
			var st: int = int(dyn.cold_war.stage(n, on))
			var h: float = float(dyn.cold_war.heat(n, on))
			worst = maxf(worst, CONFLICT_STAGE_W * st + CONFLICT_HEAT_W * h)
		out["conflict"] = q(worst)
	# skleslost
	var low := 0.0
	if s.has_method("get_mood_value"):
		var mv := float(s.get_mood_value())
		if is_finite(mv):
			low = MOOD_LOW_SHARE * smoothstep(-MOOD_LOW_FROM, -MOOD_LOW_FULL, -mv)
	var mental = s.get("mental")
	var cfg: Dictionary = s.mental_cfg() if s.has_method("mental_cfg") else {}
	var mh_ok: bool = (not s.has_method("content_allowed") or s.content_allowed("mental_health")) \
		and bool(cfg.get("conditions", true))
	if mh_ok and mental != null and mental.get("dep") != null:
		var bur := float(mental.dep.burden)
		if is_finite(bur):
			# Ztlumený režim duševního zdraví: skleslost zní slaběji (jako ostatní prezentace).
			if not bool(cfg.get("episodes", true)):
				bur *= MUTED_SHARE
			low = maxf(low, bur)
	out["low"] = q(low)
	# tajemství
	out["secret"] = 1.0 if has_secret(dyn, n) else 0.0
	out["letters"] = clampi(letters, 0, MAX_LETTERS)
	return out


static func has_secret(dyn, n: String) -> bool:
	if dyn == null:
		return false
	if dyn.get("bills") != null and dyn.bills.has_secret(n):
		return true
	if dyn.get("gambling") != null and int(dyn.gambling.hidden_of(n)) > 0:
		return true
	if dyn.get("hustle") != null and int(dyn.hustle.hidden_of(n)) > 0:
		return true
	if dyn.get("infidelity") != null and dyn.infidelity.has_method("has_secret_affair") \
			and dyn.infidelity.has_secret_affair(n):
		return true
	return false


## Validace na klientu (data od serveru jsou důvěryhodnější než od klienta, ale i tak jen čísla v mezích).
static func sanitize(d) -> Dictionary:
	var out := empty()
	if typeof(d) != TYPE_DICTIONARY:
		return out
	for k in ["money", "conflict", "low", "secret"]:
		var v = d.get(k)
		if v is float or v is int:
			out[k] = q(float(v))
	var l = d.get("letters")
	if l is int or (l is float and is_finite(l)):
		out["letters"] = int(clampf(float(l), 0.0, float(MAX_LETTERS)))
	return out


## Celková „tíha“ 0..1 – co rozhoduje o vstupu/odchodu skladby.
static func weight(d: Dictionary) -> float:
	return maxf(maxf(float(d.get("money", 0.0)), float(d.get("conflict", 0.0))),
		maxf(float(d.get("low", 0.0)), SECRET_WEIGHT * float(d.get("secret", 0.0))))
