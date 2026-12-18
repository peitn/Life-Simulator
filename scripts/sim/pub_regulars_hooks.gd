extends RefCounted
## PubRegularsHooks – adaptér mezi PubRegulars (čistá data v HouseholdDynamics.pub_regulars) a světem
## ((d)/(c) 17. 12. 2026 večer). Volá ho PubHooks na konci započítané návštěvy a v denním kroku. Jen autorita.
##
## Dopady:
##   * rozhovor s jedním štamgastem (vážený podle známosti): známost a vztah podle povahy; známý štamgast = skutečný
##     kontakt mimo domácnost (sociální deprivace „shared“, sociální potřeba) – osamělost se dá léčit i ve městě;
##   * Jarka: opora na nealku (žádný posměch, trocha mastery); kdo se opije, tomu jednou řekne, že takhle začínala i ona;
##   * Mirek: prosí o půjčku (rozhoduje povaha, vztah a rozpočet – nájem má přednost); vrátí… někdy, po 21 dnech odpis;
##   * Vlasta: opilost a hádky roznese po Podviaduktí (veřejný řádek na 3 dny); o kamarádech mlčí;
##   * Radek: s tím, koho má rád a komu je zle, tiše posedí; až věří, řekne, že mu pomohla terapie; hádku nesnáší;
##   * Tonda: posměch nealku, s opilou postavou se může slovně chytit (zákaz obou), runda z něj udělá kámoše;
##   * Helena: když je postavě zle a znají se, poslouchá; jednou vypráví o svém rozvodu.
## Témata závislostí vypnutá (k = 0): žádné řeči o pití, Tonda se nehádá, Mirek nemluví o automatech.

const Regs := preload("res://scripts/sim/pub_regulars.gd")
const Pub := preload("res://scripts/sim/pub.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")

const SOCIAL_GAIN := 6.0
const FIGHT_STRESS := 8.0
const FIGHT_REGARD := 8
const ROUND_REGARD := 4
const ROUND_REGARD_TONDA := 6
const JEER_REGARD := 3
const REFUSE_REGARD := 4
const REPAY_REGARD := 5
const WRITE_OFF_REGARD := 15
const RADEK_FIGHT_REGARD := 5


static func regs_of(world):
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	return d.get("pub_regulars") if d != null else null


static func _now(world) -> float:
	return float(world.clock.total_minutes)


## Seed přítomnosti: při prvním použití ze jmen domácnosti (FNV, seřazená) – jiný svět, jiné večery;
## uloží se, takže se po načtení ani po změně domácnosti nemění.
static func ensure_seed(world, r) -> void:
	if r == null or int(r.world_seed) != 0:
		return
	var names: Array = []
	for s in world.sims:
		# Jméno + vlastní seed postavy (audit #9): výchozí domácnost se stejnými jmény nemá v každé hře stejné večery.
		names.append("%s#%d" % [String(s.sim_name), int(s.get("_seed")) if s.get("_seed") != null else 0])
	names.sort()
	r.world_seed = maxi(Regs.fnv("lifesim|podviadukti|" + "|".join(names)) & 0x7FFFFFFF, 1)


static func _tw(s) -> Dictionary:
	var out := {}
	var prof = s.get("trait_profile")
	for id in ["optimista", "cynik", "impulzivni", "hravy", "pedant", "spolecensky", "samotar", "uzkostlivy", "knihomol",
			"vznetlivy", "brucoun"]:
		out[id] = clampf(float(Traits.weight(prof, id)), 0.0, 1.0) if prof != null else 0.0
	return out


static func _past(s) -> String:
	return BillsHooks._past_suffix(s)


## Kdo ze štamgastů byl v hospodě během návštěvy [since, now].
static func present(world, since: float, now: float) -> Array:
	var r = regs_of(world)
	if r == null:
		return []
	ensure_seed(world, r)
	return r.present_during(since, now)


## Je teď v hospodě štamgast, kterého má postava ráda? (AI chodí víc „za Jarkou“.)
static func liked_present(world, s) -> bool:
	var r = regs_of(world)
	if r == null or s == null:
		return false
	ensure_seed(world, r)
	var now := _now(world)
	var n := String(s.sim_name)
	for id in Regs.IDS:
		if r.friend(n, id) and r.present_at(id, now):
			return true
	return false


## Nealko (z PubHooks._sober): je u stolu Jarka? Pak se nikdo neposmívá a je to snazší.
static func sober_ally(present_ids: Array) -> bool:
	return present_ids.has("jarka")


static func sober_support(world, s, k: float) -> void:
	var r = regs_of(world)
	if r == null:
		return
	r.note("jarka_support")
	r.adjust_regard(String(s.sim_name), "jarka", 2)
	s.mental.mastery = clampf(float(s.mental.mastery) + 0.01 * clampf(k, 0.0, 1.0), 0.0, 1.0)
	s.add_joy_moodlet("hospoda_jarka", "Jarka: „První rok je nejhorší. Pak už je to jen těžký.“", "spokojeny", 3.0, 720.0)


## Posměch nealku, když u stolu sedí Tonda: jde za ním (vztah dolů – z toho roste rivalita).
static func jeer_by(world, s, present_ids: Array) -> String:
	var r = regs_of(world)
	if r == null or not present_ids.has("tonda"):
		return ""
	r.adjust_regard(String(s.sim_name), "tonda", -JEER_REGARD)
	return "tonda"


## Konec započítané návštěvy. info: {"mode", "drinks", "share", "closed", "k", "present" (ids), "fight" bool (hádka
## mezi postavami domácnosti), "now"}.
static func after_visit(world, s, info: Dictionary) -> void:
	var r = regs_of(world)
	if r == null or s == null:
		return
	var ids: Array = info.get("present", [])
	if ids.is_empty():
		return
	var n := String(s.sim_name)
	var now := float(info.get("now", _now(world)))
	var day := Regs.day_of(now)
	var mode := String(info.get("mode", ""))
	var drinks := int(info.get("drinks", 0))
	var share := clampf(float(info.get("share", 1.0)), 0.0, 1.0)
	var k := clampf(float(info.get("k", 0.0)), 0.0, 1.0)
	var closed := bool(info.get("closed", false))
	var tw := _tw(s)
	var p = world.get("dynamics").get("pub") if world.get("dynamics") != null else null
	# 1) Tonda: opilá postava a Tonda se nesnesou (jen se zapnutými tématy, ne o zavíračce).
	var tonda_fight := false
	if ids.has("tonda") and not closed and k > 0.0:
		var pf := Regs.tonda_fight_p(drinks, r.regard_of(n, "tonda"), float(tw["vznetlivy"]), k)
		if pf > 0.0 and s.rng.randf() < pf:
			tonda_fight = true
			_tonda_fight(world, s, r, p, drinks, k, now)
	# 2) Rozhovor s jedním štamgastem.
	var partner: String = r.pick_partner(n, ids, s.rng.randf())
	if partner == "tonda" and tonda_fight:
		partner = ""
	if partner != "":
		var noise := int(floorf(s.rng.randf() * 5.0)) - 2
		var delta := Regs.compat(partner, tw) + noise
		if partner == "jarka" and mode == "sober":
			delta += 2
		r.talk_with(n, partner, delta, share, day)
		if r.known(n, partner):
			s.needs.add("social", SOCIAL_GAIN * share)
			if s.has_method("socdep_contact"):
				s.socdep_contact("shared", null, 0.6)
			s.add_joy_moodlet("hospoda_stamgast_" + partner, s.gendered("Pokecal(a) jsem s %s" % String(Regs.CAST[partner]["ins"])),
				"stastny", 2.0, 600.0)
		_role_scene(world, s, r, partner, mode, drinks, k, share, day, tw)
	# 3) Mirek prosí o půjčku (sám od sebe, kdykoli tam je – nemusí být zrovna u stolu).
	if ids.has("mirek") and r.can_ask_loan(n, day) and s.rng.randf() < Regs.LOAN_ASK_P:
		_mirek_asks(world, s, r, k, day, tw, now)
	# 4) Vlasta: co viděla, ví zítra celé Podviaduktí (o kamarádech mlčí).
	if ids.has("vlasta") and k > 0.0 and not r.vlasta_silent(n):
		if tonda_fight or bool(info.get("fight", false)):
			r.note_talk(n, "fight", day)
		elif drinks >= Pub.DRINK_GOSSIP_MIN:
			r.note_talk(n, "drunk", day)
	# 5) Radek nesnáší křik.
	if ids.has("radek") and (tonda_fight or bool(info.get("fight", false))):
		r.adjust_regard(n, "radek", -RADEK_FIGHT_REGARD)
		s.remember(s.gendered("Radek se při té hádce zvedl a odešel. Ani se neohlédl."))
	# 6) Runda: štamgasti si to pamatují (Tonda nejvíc).
	if mode == "round":
		for id in ids:
			if id == "tonda" and tonda_fight:
				continue
			r.adjust_regard(n, String(id), ROUND_REGARD_TONDA if id == "tonda" else ROUND_REGARD)
			var b: Dictionary = r.bond(n, String(id), true)
			if not b.is_empty():
				b["fam"] = mini(int(b["fam"]) + 2, Regs.FAM_MAX)
	s._detail_dirty = true


static func _role_scene(world, s, r, id: String, mode: String, drinks: int, k: float, share: float, day: int, tw: Dictionary) -> void:
	var n := String(s.sim_name)
	match id:
		"radek":
			# Radek není „terapeutický nástroj“ (audit Gemini 17. 12. večer #2): tiché posezení je jeho volba – jen s tím,
			# koho má rád – a je vzájemné (vztah roste oběma směry přes talk_with). Svůj příběh řekne sám, až někomu věří:
			# bez detailů, o cestě ven, ne o ranách.
			if r.regard_of(n, "radek") >= 15 and (float(s.mental.stress) >= 45.0 or float(tw["uzkostlivy"]) >= 0.5):
				r.note("radek_calm")
				s.add_joy_moodlet("hospoda_radek", "Radek: „Já vím. Nemusíš nic říkat.“", "spokojeny", 3.0 * share + 1.0, 720.0)
			if r.fam_of(n, "radek") >= 50 and r.regard_of(n, "radek") >= Regs.FRIEND_REGARD \
					and not r.has_flag(n, "radek", Regs.FLAG_RADEK_STORY):
				r.set_flag(n, "radek", Regs.FLAG_RADEK_STORY)
				s.remember("Radek mi řekl, že po návratu z mise půl roku nespal. Pak šel k psycholožce. Prý to nebyla slabost – jen jediná věc, co zabrala.")
		"helena":
			var low := float(s.mental.stress) >= 40.0 or float(s.needs.values.get("social", 70.0)) < 40.0
			if r.fam_of(n, "helena") >= Regs.FRIEND_FAM and r.regard_of(n, "helena") >= 25 and low:
				r.note("helena_listen")
				if s.has_method("socdep_contact"):
					s.socdep_contact("shared", null, 0.8)
				s.add_joy_moodlet("hospoda_helena", "Helena: „Život je hnusnej. Dáme si ještě jedno a bude jen hnusnej.“",
					"spokojeny", 3.0, 720.0)
			if r.fam_of(n, "helena") >= 60 and not r.has_flag(n, "helena", Regs.FLAG_HELENA_STORY):
				r.set_flag(n, "helena", Regs.FLAG_HELENA_STORY)
				s.remember("Helena mi vyprávěla o rozvodu. Prý ani neví, kdy se přestali mít rádi – jen že to bylo dřív, než se přestali bavit.")
		"jarka":
			if k > 0.0 and drinks >= Pub.DRINK_GOSSIP_MIN and r.fam_of(n, "jarka") >= Regs.FRIEND_FAM \
					and not r.has_flag(n, "jarka", Regs.FLAG_JARKA_MIRROR):
				r.set_flag(n, "jarka", Regs.FLAG_JARKA_MIRROR)
				s.mood.add_moodlet("hospoda_jarka_zrcadlo", "Jarka se na mě dívala, jako by viděla sebe", "nesvuj", -2.0 * k, 1440.0)
				s.remember(s.gendered("Jarka se na mě dlouho dívala. Pak řekla, že přesně takhle začínala i ona."))
		"vlasta":
			s.needs.add("fun", 4.0 * share)
		"tonda":
			# Tondovy vtipy baví bez ohledu na to, co má kdo ve sklenici (audit #1: zábava nevázaná na pití).
			s.needs.add("fun", 5.0 * share)
		"mirek":
			pass


static func _tonda_fight(world, s, r, p, drinks: int, k: float, now: float) -> void:
	var n := String(s.sim_name)
	r.note("tonda_fights")
	r.adjust_regard(n, "tonda", -FIGHT_REGARD)
	s.mental.on_stressor("life", FIGHT_STRESS * k * Traits.mult_param(s.trait_profile, "stress_gain"), s.mental_cfg())
	s.say("Tondo, ty seš ale vůl. Celej večer kecáš a nic neřekneš.")
	s.mood.add_moodlet("hospoda_tonda", s.gendered("Pohádal(a) jsem se s Tondou"), "nastvany", -5.0, 1440.0)
	s.remember(s.gendered("V hospodě jsem se chytil(a) s Tondou. Řval na mě přes celej lokál, že jsem ožrala, co si na něco hraje."))
	r.ban_npc("tonda", now, Regs.TONDA_BAN_DAYS)
	if drinks >= Pub.THROWOUT_DRINKS and p != null:
		p.ban(n, "fight", now, Pub.BAN_FIGHT_DAYS)
		s.mood.add_moodlet("hospoda_vyhozen", s.gendered("Vyhodili mě z hospody. Ostuda"), "smutny", -8.0, 2880.0)
		s.remember(s.gendered("Hospodský vyhodil Tondu i mě. Pár dní tam nesmím."))


static func _mirek_asks(world, s, r, k: float, day: int, tw: Dictionary, now: float) -> void:
	var lot = world.get("lot")
	if lot == null:
		return
	var n := String(s.sim_name)
	var amount := Regs.loan_amount(s.rng.randf())
	var why := "„automat je nažhavenej, cítím to“" if k > 0.0 else "na nájem, prý jen do výplaty"
	var lend := Regs.lend_decision({"regard": r.regard_of(n, "mirek"), "funds": int(lot.funds), "amount": amount,
		"warm": maxf(float(tw["optimista"]), float(tw.get("spolecensky", 0.0))),
		"cold": maxf(float(tw["cynik"]), float(tw["brucoun"])), "roll": s.rng.randf()})
	r.note_ask(n, day)
	if lend and r.lend(n, amount, day):
		lot.adjust_funds(-amount, now, "pub_loan", n.substr(0, 40))
		r.adjust_regard(n, "mirek", 3)
		s.remember(s.gendered("Půjčil(a) jsem Mirkovi %d Kč – %s. Prý do týdne." % [amount, why]))
		s.say("No jo, tak jo. Ale do týdne, Mirku.")
		BillsHooks._broadcast_lot(world)
	else:
		r.refused(n, day)
		r.adjust_regard(n, "mirek", -REFUSE_REGARD)
		s.remember(s.gendered("Mirek si chtěl půjčit %d Kč – %s. Nepůjčil(a) jsem mu." % [amount, why]))
		s.say("Sorry, Mirku. Nemám.")


## Denní krok (z PubHooks.tick v době kontroly útrat): Mirkovy půjčky, úklid řečí.
static func day_tick(world) -> void:
	var r = regs_of(world)
	var lot = world.get("lot")
	if r == null:
		return
	var now := _now(world)
	r.prune_talk(now)
	if lot == null or r.bonds.is_empty():
		return
	ensure_seed(world, r)
	var day := Regs.day_of(now)
	var live := {}
	for x in BillsHooks._live(world):
		live[String(x.sim_name)] = x
	var names: Array = r.bonds.keys()
	names.sort()
	for n in names:
		if r.loan_of(String(n)) <= 0:
			continue
		var res: Dictionary = r.loan_tick(String(n), day)
		var s = live.get(String(n))
		match String(res["result"]):
			"repaid":
				lot.adjust_funds(int(res["amount"]), now, "pub_loan", String(n).substr(0, 40))
				r.adjust_regard(String(n), "mirek", REPAY_REGARD)
				if s != null:
					s.add_joy_moodlet("hospoda_mirek_vratil", "Mirek mi fakt vrátil prachy", "spokojeny", 3.0, 1440.0)
					s.remember("Mirek mi vrátil %d Kč. Kdo by to byl řekl." % int(res["amount"]))
					s._detail_dirty = true
				BillsHooks._broadcast_lot(world)
			"written_off":
				r.adjust_regard(String(n), "mirek", -WRITE_OFF_REGARD)
				if s != null:
					s.mood.add_moodlet("hospoda_mirek_dluh", "Mirek mi dluží a dělá, že mě nevidí", "nastvany", -3.0, 2880.0)
					s.remember(s.gendered("%d Kč, co jsem půjčil(a) Mirkovi, už neuvidím. Dělá, že mě nevidí." % int(res["amount"])))
					s._detail_dirty = true


# ------------------------------------------------------------------ HUD

static func private_lines(world, s) -> PackedStringArray:
	var r = regs_of(world)
	var out := PackedStringArray()
	if r == null or s == null:
		return out
	for line in r.private_lines(String(s.sim_name), _now(world)):
		out.append(line)
	return out


## Veřejné řeči Podviaduktí (Vlasta) o ostatních postavách a zákazy štamgastů. Hospoda je veřejné místo.
static func public_lines(world, viewer) -> PackedStringArray:
	var r = regs_of(world)
	var out := PackedStringArray()
	if r == null or viewer == null:
		return out
	var now := _now(world)
	var live := {}
	for x in BillsHooks._live(world):
		live[String(x.sim_name)] = x
	var seen := {}
	for e in r.talk_now(now):
		var x = live.get(String(e["name"]))
		if x == null or x == viewer or seen.has(String(e["name"])):
			continue
		seen[String(e["name"])] = true
		var who: String = x.first_name()
		var suf := _past(x)
		match String(e["kind"]):
			"drunk":
				out.append("V Podviaduktí se povídá, že se %s v hospodě pěkně zřídil%s." % [who, suf])
			"fight":
				out.append("V Podviaduktí se povídá, že se %s v hospodě pohádal%s před celým lokálem." % [who, suf])
	out.append_array(r.public_npc_lines(now))
	return out
