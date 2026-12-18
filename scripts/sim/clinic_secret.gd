extends RefCounted
## ClinicSecret – tajemství z čekárny polikliniky jako zbraň v rivalitě ((c) vztahy, 14. 12. 2026).
##
## Proč: kdo se potkal na poliklinice (Clinic.met), sdílí soukromé vědomí. Většina lidí mlčí – a nejen ze slušnosti:
## setkání je OBOUSTRANNÉ, takže kdo vynese, kam chodí ten druhý, prozrazuje tím i sebe. Mezi soky se ale najde
## někdo, kdo to stejně udělá. Tenhle modul to modeluje jako špinavou zbraň, která se vrací:
##
##   * KDO: jen proti SOKOVI (Rivalry), kterého jsem na klinice potkal(a); oběť vybírá autorita, ne klient.
##     Jen dospělí, jen se zapnutými tématy duševního zdraví u všech tří (vynášeč, posluchač, oběť).
##   * POSLUCHAČ: odsoudí vynášeče („tohle se nedělá“ – nejčastější u lidí s pochopením, vlastní zkušeností
##     s pomocí a vztahem k oběti), zůstane rozpačitý, nebo oběť odsoudí (stigma). Často si domyslí, že vynášeč
##     tam musel být taky (self-reveal). Posluchač jiného hráče (MP) jen „slyší“ – AI za něj nerozhoduje.
##   * OBĚŤ se to dozví, jen když jí to posluchač řekne (častěji ten, kdo se jí zastal). Pak ví, kdo to vynesl, a může
##     oplatit stejnou mincí – vzájemné rukojmí.
##   * ŽÁDNÝ drb: znalost zůstává u posluchače (psychika nikdy nejde do sítě drbů). Hledání pomoci se nikdy netrestá
##     (docházka na terapii/kliniku se nemění).
##
## Modul je ČISTÁ DATA (nezná uzly), deterministický: vlastní RNG se stavem v uložení. Dopady aplikuje ClinicSecretHooks.
## Čísla jsou herní balanc, ne klinická ani sociologická data.

## v2 (16. 12. 2026): schránka zpráv (inbox) pro „Napsat oběti“; v1 se načte a doplní prázdnou schránkou.
const VERSION := 2
const DAY := 1440.0
const MAX_NAME := 64
const MAX_KNOWN := 512
const MAX_OUTS := 256
const MAX_PEOPLE := 256
const MAX_TO := 8
const T_ABS := 1.0e10
const COUNT_MAX := 100000

## Jeden vynášeč nejvýš jednou za OUT_GAP minut (i hráč – server).
const OUT_GAP := 720.0
## Úvaha AI nejvýš jednou denně.
const AI_COOLDOWN := 1440.0
## AI: od jaké rivality o tom vůbec uvažuje a do jaké poctivosti (HEXACO 0..1) ji to láká.
const AI_HEAT := 0.5
const AI_HONESTY := 0.35
const AI_HONESTY_REVENGE := 0.5
const AI_P_MAX := 0.3

## Útlum opakovaného vynášení TÉHOŽ soka (review Grok #710, 15. 12. 2026): stejnou oběť stejný vynášeč nejdřív po
## VICTIM_GAP minutách; každé předchozí vynesení přidá posluchači REPEAT_CONDEMN šance vynášeče prokouknout
## („zase to vykládá“ – vypadá to jako tažení), nejvýš REPEAT_MAX krát. Rivalita se sama přiživuje i AI láká méně (1/(1+n)).
const VICTIM_GAP := 4320.0
const REPEAT_CONDEMN := 0.12
const REPEAT_MAX := 3
const CONDEMN_MAX := 0.9

## „Říct to oběti“ – posluchač (hlavně hráč) to oběti řekne sám, s tónem (15. 12. 2026): zastat se / věcně / s odstupem.
const TELL_TONES := ["defend", "neutral", "cold", "text"]
## Zpráva na dálku (16. 12. 2026, review Grok #716/1): oběť nemusí být na parcele – telefon je všude. Spí-li, zpráva čeká
## ve schránce a přečte si ji po probuzení; nepřečtená déle než INBOX_TTL propadne (posluchač to pak může zkusit znovu).
const MAX_INBOX := 64
## Jeden pisatel smí mít nepřečtené nejvýš tolik zpráv (audit Gemini 16. 12. #4: nezahltí sdílenou schránku a nevytlačí
## cizí zprávy).
const MAX_PENDING_PER_SENDER := 3
const INBOX_TTL := 4320.0

const OUTCOMES := ["condemned", "uneasy", "judged", "heard"]
const STAT_KEYS := ["outs", "condemned", "uneasy", "judged", "heard", "self_reveal", "reported", "retaliations", "ai_considered",
	"told", "texted", "text_lost"]

## "posluchač|oběť" -> {"by": kdo to řekl ("" = sám/sama vynášeč, self-reveal), "t": čas}
var known := {}
## "vynášeč>oběť" -> {"n": kolikrát, "t": naposledy, "to": [posluchači], "rep": [posluchači, kteří to oběti řekli]}
## (oběť v HUD vidí jen „rep“ – ne všechny, kterým to vynášeč řekl; audit Gemini 14. 12. #2)
var outs := {}
## "oběť>vynášeč" -> čas, kdy se oběť dozvěděla, že ji vynášeč vynesl
var exposed := {}
## vynášeč -> čas posledního vynesení (odstup)
var last_t := {}
## jméno -> čas poslední úvahy AI
var ai_t := {}
## "oběť|posluchač" -> {"by": vynášeč, "t": čas odeslání} – nepřečtené zprávy (oběť spala)
var inbox := {}
var stats := {}
var rng := RandomNumberGenerator.new()


func _init(seed: int = 0xC5EC) -> void:
	rng.seed = seed
	_reset_stats()


func _reset_stats() -> void:
	stats = {}
	for k in STAT_KEYS:
		stats[k] = 0


static func _name_ok(n) -> bool:
	return typeof(n) == TYPE_STRING and String(n) != "" and String(n).length() <= MAX_NAME \
		and not String(n).contains("|") and not String(n).contains(">")


static func kk(l: String, v: String) -> String:
	return l + "|" + v


static func ok(a: String, v: String) -> String:
	return a + ">" + v


func _bump(k: String) -> void:
	stats[k] = mini(int(stats.get(k, 0)) + 1, COUNT_MAX)


func roll() -> float:
	return rng.randf()


# ------------------------------------------------------------------ stav

## Ví `l`, že `v` chodí na polikliniku (od někoho jiného, nebo si to domyslel)?
func knows(l: String, v: String) -> bool:
	return known.has(kk(l, v))


## Ví oběť `v`, že ji `a` vynesl(a)? (= může oplatit, AI to láká)
func was_exposed_by(v: String, a: String) -> bool:
	return exposed.has(ok(v, a))


func times_outed(a: String, v: String) -> int:
	return int(outs.get(ok(a, v), {}).get("n", 0))


## Kód důvodu, proč `a` teď nemůže před `l` vynést `v` ("" = může).
## ctx: {"met": bool, "content": bool (témata duševního zdraví povolena u všech tří), "ages": {"a", "l", "v"}, "now"}.
## Pořadí důvodů je pevné, aby hláška byla vždy stejná.
func out_block(a: String, l: String, v: String, ctx: Dictionary) -> String:
	if not _name_ok(a) or not _name_ok(l) or a == l:
		return "self"
	var ages: Dictionary = ctx.get("ages", {})
	if int(ages.get("a", 18)) < 18 or int(ages.get("l", 18)) < 18 or (v != "" and int(ages.get("v", 18)) < 18):
		return "minor"
	if not bool(ctx.get("content", true)):
		return "content"
	if v == "" or not _name_ok(v) or v == a or v == l:
		return "no_rival"
	if not bool(ctx.get("met", false)):
		return "no_secret"
	if knows(l, v):
		return "already_knows"
	var now := float(ctx.get("now", 0.0))
	if not is_finite(now):
		return "self"
	var t := float(last_t.get(a, -T_ABS))
	if now - t < OUT_GAP and t <= now:
		return "not_now"
	# Stejného soka znovu až po odstupu (útlum farmění rivality – Grok #710).
	var tv := float(outs.get(ok(a, v), {}).get("t", -T_ABS))
	if now - tv < VICTIM_GAP and tv <= now:
		return "again"
	return ""


## Od koho `l` ví, že `v` chodí na polikliniku ("" = neví, nebo si to jen domyslel(a) – self-reveal se neříká dál).
func tell_source(l: String, v: String) -> String:
	return String(known.get(kk(l, v), {}).get("by", ""))


## Kód důvodu, proč posluchač `l` teď nemůže oběti `v` říct, kdo ji vynesl ("" = může).
## ctx: {"content": bool (témata u obou), "ages": {"l", "v"}, "source_alive": bool (vynášeč je ve hře)}.
func tell_block(l: String, v: String, ctx: Dictionary) -> String:
	if not _name_ok(l) or not _name_ok(v) or l == v:
		return "self"
	var ages: Dictionary = ctx.get("ages", {})
	if int(ages.get("l", 18)) < 18 or int(ages.get("v", 18)) < 18:
		return "minor"
	if not bool(ctx.get("content", true)):
		return "content"
	var by := tell_source(l, v)
	if by == "" or by == v or by == l or not bool(ctx.get("source_alive", true)):
		return "nothing"
	if (outs.get(ok(by, v), {}).get("rep", []) as Array).has(l) or inbox.has(kk(v, l)):
		return "told"
	return ""


## Kolik nepřečtených zpráv má pisatel `l` ve schránce.
func pending_from(l: String) -> int:
	var n := 0
	for k in inbox:
		if String(k).ends_with("|" + l):
			n += 1
	return n


## Posluchač `l` řekne oběti `v`, kdo ji vynesl. Žádný hod – rozhodl(a) se hráč(ka). Oběť se dozví zdroj (exposed →
## může oplatit). Vrací {"by", "tone", "known_before", "queued"} nebo {} (blok se kontroluje předem, tell_block).
## deliver = false (jen tón "text", oběť spí): zpráva čeká ve schránce, oběť se to dozví až v take_inbox.
func tell(l: String, v: String, tone: String, now: float, deliver := true) -> Dictionary:
	if not _name_ok(l) or not _name_ok(v) or l == v or not TELL_TONES.has(tone) or not is_finite(now) or absf(now) > T_ABS:
		return {}
	if not deliver and tone != "text":
		return {}
	var by := tell_source(l, v)
	if by == "" or by == v or by == l or inbox.has(kk(v, l)):
		return {}
	var o := ok(by, v)
	if not outs.has(o):
		# Záznam vynesení mohl vypadnout z limitu – posluchač si to ale pamatuje; obnoví se minimální záznam.
		if outs.size() >= MAX_OUTS:
			_evict_oldest(outs)
		outs[o] = {"n": 1, "t": now, "to": [l], "rep": []}
	var rp: Array = outs[o]["rep"]
	if rp.has(l):
		return {}
	rp.append(l)
	while rp.size() > MAX_TO:
		rp.pop_front()
	if tone == "text":
		_bump("texted")
	if not deliver and pending_from(l) >= MAX_PENDING_PER_SENDER:
		rp.erase(l)
		return {}
	if not deliver:
		if inbox.size() >= MAX_INBOX:
			_drop_oldest_inbox()
		inbox[kk(v, l)] = {"by": by, "t": now}
		return {"by": by, "tone": tone, "known_before": exposed.has(ok(v, by)), "queued": true}
	var before := _expose(v, by, now)
	_bump("told")
	return {"by": by, "tone": tone, "known_before": before, "queued": false}


## Oběť ví, že ji `by` vynesl(a). Vrací, jestli to věděla už předtím.
func _expose(v: String, by: String, now: float) -> bool:
	var e := ok(v, by)
	var before := exposed.has(e)
	if not before and exposed.size() >= MAX_OUTS:
		_evict_oldest_t(exposed)
	exposed[e] = now
	return before


## Má oběť `v` nepřečtenou zprávu od `l`?
func pending(v: String, l: String) -> bool:
	return inbox.has(kk(v, l))


## Oběť `v` si přečte čekající zprávy (probudila se). Vrací [{"l", "by", "known_before", "t"}] v pevném pořadí;
## zpráva, jejíž vynášeč už není ve hře (`alive` Callable(jméno) -> bool), se zahodí.
func take_inbox(v: String, now: float, alive: Callable) -> Array:
	var out: Array = []
	if not _name_ok(v) or not is_finite(now):
		return out
	var ks: Array = inbox.keys()
	ks.sort()
	for k in ks:
		var p: PackedStringArray = String(k).split("|")
		if p.size() != 2 or p[0] != v:
			continue
		var e: Dictionary = inbox[k]
		inbox.erase(k)
		var by := String(e.get("by", ""))
		if by == "" or not bool(alive.call(by)):
			continue
		var before := _expose(v, by, now)
		_bump("told")
		out.append({"l": p[1], "by": by, "known_before": before, "t": float(e.get("t", now))})
	return out


## Nepřečtené zprávy starší než INBOX_TTL propadnou; posluchač to pak může zkusit znovu (zmizí z „rep“).
## Vrací počet propadlých.
func expire_inbox(now: float) -> int:
	if not is_finite(now):
		return 0
	var n := 0
	var ks: Array = inbox.keys()
	ks.sort()
	for k in ks:
		var t := float(inbox[k].get("t", now))
		if now - t <= INBOX_TTL or t > now:
			continue
		_drop_inbox(String(k))
		n += 1
	return n


## Zpráva se ztratí (propadla / vytlačila ji novější): posluchač to může zkusit znovu – zmizí z „rep“.
func _drop_inbox(k: String) -> void:
	if not inbox.has(k):
		return
	var p: PackedStringArray = k.split("|")
	var by := String(inbox[k].get("by", ""))
	inbox.erase(k)
	_bump("text_lost")
	if p.size() == 2 and outs.has(ok(by, p[0])):
		(outs[ok(by, p[0])]["rep"] as Array).erase(p[1])


func _drop_oldest_inbox() -> void:
	var worst := ""
	var wt := INF
	var ks: Array = inbox.keys()
	ks.sort()
	for k in ks:
		var tt := float(inbox[k].get("t", 0.0))
		if tt < wt:
			wt = tt
			worst = k
	if worst != "":
		_drop_inbox(worst)


static func block_text(code: String) -> String:
	match code:
		"self":
			return "Tohle nejde."
		"minor":
			return "Tohle řeší dospělí."
		"content":
			return "Témata duševního zdraví jsou v nastavení vypnutá."
		"no_rival":
			return "Nemáš tu soka, o kterém bys něco takového věděl(a)."
		"no_secret":
			return "O svém sokovi nic takového nevíš."
		"already_knows":
			return "Tohle už ví."
		"not_now":
			return "Na další takovou podpásovku je moc brzo."
		"again":
			return "Zase o tom samém člověku? Tohle by už každý poznal jako tažení."
		"nothing":
			return "Nic takového ti o tomhle člověku nikdo neřekl."
		"self_busy":
			return "Teď ne – nejdřív se musíš vrátit nebo probrat."
		"no_contact":
			return "Na toho člověka nemáš kontakt."
		"pending_cap":
			return "Pár zpráv ti ještě nikdo nepřečetl. Počkej."
		"told":
			return "Tohle už ten člověk ode tebe ví."
		"busy":
			return "Teď to nejde – není tu nebo spí."
	return "Tohle teď nejde."


# ------------------------------------------------------------------ reakce posluchače

static func _f(inp: Dictionary, k: String, lo: float, hi: float, def: float) -> float:
	var v = inp.get(k, def)
	if (typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT) or not is_finite(float(v)):
		return def
	return clampf(float(v), lo, hi)


## Pravděpodobnosti reakce posluchače. inp: {"stigma" 0..1, "care" 0..1, "rel_v" −100..100 (posluchač → oběť),
## "rel_a" (posluchač → vynášeč), "own" 0..1 (vlastní zkušenost s pomocí), "honesty" 0..1}.
## Vrací {"condemn", "judge"} (zbytek = rozpaky). I ten nejvíc stigmatizující posluchač má aspoň pětinovou šanci
## vynášeče prokouknout (condemn ≥ 0,2) a odsouzení oběti je vzácné (jen silné stigma bez péče a bez vlastní
## zkušenosti) a nepřesáhne 0,35 – realistické, ale ne norma (review Grok #705).
static func listener_p(inp: Dictionary) -> Dictionary:
	var stigma := _f(inp, "stigma", 0.0, 1.0, 0.3)
	var care := _f(inp, "care", 0.0, 1.0, 0.5)
	var rel_v := _f(inp, "rel_v", -100.0, 100.0, 0.0)
	var rel_a := _f(inp, "rel_a", -100.0, 100.0, 0.0)
	var own := _f(inp, "own", 0.0, 1.0, 0.0)
	var hon := _f(inp, "honesty", 0.0, 1.0, 0.5)
	var rep_n := _f(inp, "repeat", 0.0, float(REPEAT_MAX), 0.0)
	var condemn := clampf(0.22 + 0.4 * care + 0.3 * own + rel_v / 250.0 - rel_a / 400.0 + 0.15 * (hon - 0.5) - 0.35 * stigma
		+ REPEAT_CONDEMN * floorf(rep_n), 0.2, CONDEMN_MAX)
	var judge := clampf(0.02 + 0.4 * stigma - 0.3 * care - maxf(rel_v, 0.0) / 250.0 - 0.6 * own, 0.0, 0.35)
	judge = minf(judge, 1.0 - condemn)
	return {"condemn": condemn, "judge": judge}


## Šance, že posluchač to oběti řekne: kdo se jí zastal a má ji rád, skoro jistě; rozpačitý občas; kdo ji odsoudil,
## málokdy (ale řeči se nesou).
static func report_p(outcome: String, rel_v: float) -> float:
	var r := clampf(rel_v / 100.0, 0.0, 1.0) if is_finite(rel_v) else 0.0
	match outcome:
		"condemned":
			return clampf(0.35 + 0.5 * r, 0.0, 0.9)
		"uneasy":
			return clampf(0.12 + 0.25 * r, 0.0, 0.5)
		"judged":
			return 0.05
	return 0.0


## Šance, že si posluchač domyslí, že vynášeč tam byl taky („a co jsi tam dělal(a) ty?“).
const SELF_REVEAL_P := {"condemned": 0.6, "uneasy": 0.4, "judged": 0.35}


## Vynesení: `a` řekne posluchači `l`, že `v` chodí na polikliniku. inp = listener_p vstupy + {"heard_only": bool}.
## Hody: vždy tři (výsledek, self-reveal, nahlášení) – stejně dlouhá sekvence RNG bez ohledu na výsledek.
## Vrací {"outcome", "self_reveal", "reported", "p": {..}, "retaliation"} – blok se kontroluje předem (out_block).
func resolve(a: String, l: String, v: String, inp: Dictionary, now: float) -> Dictionary:
	if not _name_ok(a) or not _name_ok(l) or not _name_ok(v) or a == l or a == v or l == v or not is_finite(now):
		return {}
	var heard_only := bool(inp.get("heard_only", false))
	# Kolikrát už tenhle vynášeč tuhle oběť vynesl – posluchač to pozná jako tažení (útlum, Grok #710).
	var prior := times_outed(a, v)
	var inp2 := inp.duplicate()
	inp2["repeat"] = float(mini(prior, REPEAT_MAX))
	var p := listener_p(inp2)
	var r1 := roll()
	var r2 := roll()
	var r3 := roll()
	var outcome := "heard"
	if not heard_only:
		if r1 < float(p["condemn"]):
			outcome = "condemned"
		elif r1 < float(p["condemn"]) + float(p["judge"]):
			outcome = "judged"
		else:
			outcome = "uneasy"
	var self_rev := not heard_only and r2 < float(SELF_REVEAL_P.get(outcome, 0.0))
	var reported := not heard_only and r3 < report_p(outcome, _f(inp, "rel_v", -100.0, 100.0, 0.0))
	var retaliation := was_exposed_by(a, v)
	_learn(l, v, a, now)
	if self_rev:
		_learn(l, a, "", now)
		_bump("self_reveal")
	var o := ok(a, v)
	if not outs.has(o):
		if outs.size() >= MAX_OUTS:
			_evict_oldest(outs)
		outs[o] = {"n": 0, "t": now, "to": [], "rep": []}
	var rec: Dictionary = outs[o]
	rec["n"] = mini(int(rec["n"]) + 1, COUNT_MAX)
	rec["t"] = now
	var to: Array = rec["to"]
	if not to.has(l):
		to.append(l)
		while to.size() > MAX_TO:
			to.pop_front()
	if not last_t.has(a) and last_t.size() >= MAX_PEOPLE:
		_evict_oldest_t(last_t)
	last_t[a] = now
	if reported:
		var rp: Array = rec["rep"]
		if not rp.has(l):
			rp.append(l)
			while rp.size() > MAX_TO:
				rp.pop_front()
		var e := ok(v, a)
		if not exposed.has(e) and exposed.size() >= MAX_OUTS:
			_evict_oldest_t(exposed)
		exposed[e] = now
		_bump("reported")
	if retaliation:
		_bump("retaliations")
	_bump("outs")
	_bump(outcome)
	return {"outcome": outcome, "self_reveal": self_rev, "reported": reported, "p": p, "retaliation": retaliation,
		"repeat": prior}


func _learn(l: String, v: String, by: String, now: float) -> void:
	var k := kk(l, v)
	if known.has(k):
		return
	if known.size() >= MAX_KNOWN:
		_evict_oldest(known)
	known[k] = {"by": by, "t": now}


static func _evict_oldest(d: Dictionary) -> void:
	var worst := ""
	var wt := INF
	var ks: Array = d.keys()
	ks.sort()
	for k in ks:
		var t := float(d[k].get("t", 0.0))
		if t < wt:
			wt = t
			worst = k
	if worst != "":
		d.erase(worst)


static func _evict_oldest_t(d: Dictionary) -> void:
	var worst := ""
	var wt := INF
	var ks: Array = d.keys()
	ks.sort()
	for k in ks:
		if float(d[k]) < wt:
			wt = float(d[k])
			worst = k
	if worst != "":
		d.erase(worst)


# ------------------------------------------------------------------ AI

## Nejvýš jedna úvaha za den (rychlá cesta bez hodu, když brána nepustí).
func ai_gate(n: String, now: float) -> bool:
	if not _name_ok(n) or not is_finite(now):
		return false
	var t := float(ai_t.get(n, -T_ABS))
	if now - t < AI_COOLDOWN and t <= now:
		return false
	if not ai_t.has(n) and ai_t.size() >= MAX_PEOPLE:
		_evict_oldest_t(ai_t)
	ai_t[n] = now
	_bump("ai_considered")
	return true


## Šance, že AI vynese. inp: {"honesty" 0..1, "heat" 0..1 (rivalita vůči oběti), "fear_self" 0..1 (vlastní strach ze
## stigmatu – vždyť mě tam taky viděli), "vindictive_v" 0..1 (jak moc oběť oplácí), "revenge": bool (oběť už vynesla mě)}.
## Poctivá postava (≥ AI_HONESTY) to neudělá nikdy; z pomsty až do AI_HONESTY_REVENGE.
static func ai_p(inp: Dictionary) -> float:
	var hon := _f(inp, "honesty", 0.0, 1.0, 0.5)
	var heat := _f(inp, "heat", 0.0, 1.0, 0.0)
	var revenge := bool(inp.get("revenge", false))
	var limit := AI_HONESTY_REVENGE if revenge else AI_HONESTY
	if hon >= limit or (heat < AI_HEAT and not revenge):
		return 0.0
	var temptation := clampf((limit - hon) * 2.5, 0.0, 1.0) + (0.4 if revenge else 0.0)
	var p := 0.25 * temptation * maxf(heat, 0.5 if revenge else 0.0)
	p *= 1.0 - 0.6 * _f(inp, "fear_self", 0.0, 1.0, 0.0)
	# Vzájemné rukojmí: oběť mě tam viděla taky – čím pomstychtivější, tím víc mě to brzdí (u pomsty už méně).
	p *= 1.0 - (0.2 if revenge else 0.5) * _f(inp, "vindictive_v", 0.0, 1.0, 0.0)
	# Opakované vynášení téhož člověka láká čím dál míň (útlum, Grok #710).
	p /= 1.0 + _f(inp, "repeat", 0.0, 1000.0, 0.0)
	return clampf(p, 0.0, AI_P_MAX)


# ------------------------------------------------------------------ HUD (soukromé, s rodovými značkami (a))

## namef: Callable(jméno) -> křestní jméno pro zobrazení.
func private_lines(n: String, namef: Callable) -> PackedStringArray:
	var out := PackedStringArray()
	if not _name_ok(n):
		return out
	var ks: Array = exposed.keys()
	ks.sort()
	for k in ks:
		var parts: PackedStringArray = String(k).split(">")
		if parts.size() == 2 and parts[0] == n:
			var who := String(namef.call(parts[1]))
			var to: Array = outs.get(ok(parts[1], n), {}).get("rep", [])
			var heard: PackedStringArray = []
			for l in to:
				heard.append(String(namef.call(String(l))))
			out.append("Za tím, že se ví, že chodím na polikliniku, stojí %s%s. Viděli jsme se tam oba." % [who,
				(" (řekli mi to: " + ", ".join(heard) + ")") if not heard.is_empty() else ""])
			if out.size() >= 2:
				break
	var mine := 0
	var ks2: Array = outs.keys()
	ks2.sort()
	for k in ks2:
		var p2: PackedStringArray = String(k).split(">")
		if p2.size() == 2 and p2[0] == n:
			mine += 1
			if mine == 1:
				out.append("Vynesl(a) jsem, že %s chodí na polikliniku. Ten člověk mě tam viděl taky." % String(namef.call(p2[1])))
	var knew := 0
	var ks3: Array = known.keys()
	ks3.sort()
	for k in ks3:
		var p3: PackedStringArray = String(k).split("|")
		if p3.size() == 2 and p3[0] == n and knew < 2:
			knew += 1
			var by := String(known[k].get("by", ""))
			var told := by != "" and (outs.get(ok(by, p3[1]), {}).get("rep", []) as Array).has(n)
			var unread := inbox.has(kk(p3[1], n))
			out.append("Vím, že %s chodí na polikliniku%s. %s" % [String(namef.call(p3[1])),
				(" (od: " + String(namef.call(by)) + ")") if by != "" else " (domyslel(a) jsem si to)",
				"Napsal(a) jsem tomu člověku, kdo to roznáší – zatím to nečetl(a)." if unread
				else ("Řekl(a) jsem tomu člověku, kdo to roznáší." if told else "Není to moje věc.")])
	return out


## Zapomenout člověka úplně (odchod ze hry / smazání postavy).
func forget(n: String) -> void:
	for d in [known, outs, exposed]:
		for k in (d as Dictionary).keys():
			var s := String(k)
			if s.begins_with(n + "|") or s.ends_with("|" + n) or s.begins_with(n + ">") or s.ends_with(">" + n):
				(d as Dictionary).erase(k)
	last_t.erase(n)
	ai_t.erase(n)
	for k in inbox.keys():
		var p: PackedStringArray = String(k).split("|")
		if (p.size() == 2 and (p[0] == n or p[1] == n)) or String(inbox[k].get("by", "")) == n:
			inbox.erase(k)


# ------------------------------------------------------------------ snímek

func to_dict() -> Dictionary:
	return {"v": VERSION, "known": known.duplicate(true), "outs": outs.duplicate(true), "exposed": exposed.duplicate(),
		"last_t": last_t.duplicate(), "ai_t": ai_t.duplicate(), "stats": stats.duplicate(), "rng": str(rng.state),
		"inbox": inbox.duplicate(true)}


static func _int_ok(v, lo: int, hi: int) -> bool:
	if typeof(v) == TYPE_FLOAT:
		if not is_finite(v) or v != floorf(v):
			return false
	elif typeof(v) != TYPE_INT:
		return false
	return int(v) >= lo and int(v) <= hi


static func _t_ok(v) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)) and absf(float(v)) <= T_ABS


static func _keys_exact(d, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _pair_ok(k, sep: String) -> bool:
	if typeof(k) != TYPE_STRING:
		return false
	var p: PackedStringArray = String(k).split(sep)
	return p.size() == 2 and _name_ok(p[0]) and _name_ok(p[1]) and p[0] != p[1]


static func _time_map_ok(d, limit: int, pair_sep: String) -> bool:
	if typeof(d) != TYPE_DICTIONARY or d.size() > limit:
		return false
	for k in d:
		if pair_sep != "":
			if not _pair_ok(k, pair_sep):
				return false
		elif not _name_ok(k):
			return false
		if not _t_ok(d[k]):
			return false
	return true


const KEYS_V1 := ["v", "known", "outs", "exposed", "last_t", "ai_t", "stats", "rng"]


## Striktní kontrola snímku (v1 i v2). "" = v pořádku, jinak důvod.
static func validate_snapshot(d) -> String:
	if typeof(d) != TYPE_DICTIONARY or not d.has("v"):
		return "klíče"
	if not _int_ok(d["v"], 1, VERSION):
		return "verze"
	var keys: Array = KEYS_V1.duplicate()
	if int(d["v"]) >= 2:
		keys.append("inbox")
	if not _keys_exact(d, keys):
		return "klíče"
	if d.has("inbox"):
		if typeof(d["inbox"]) != TYPE_DICTIONARY or d["inbox"].size() > MAX_INBOX:
			return "inbox"
		for k in d["inbox"]:
			var e = d["inbox"][k]
			if not _pair_ok(k, "|") or not _keys_exact(e, ["by", "t"]) or not _t_ok(e["t"]) or not _name_ok(e["by"]):
				return "inbox"
			var p: PackedStringArray = String(k).split("|")
			if String(e["by"]) == p[0] or String(e["by"]) == p[1]:
				return "inbox"
	if typeof(d["known"]) != TYPE_DICTIONARY or d["known"].size() > MAX_KNOWN:
		return "known"
	for k in d["known"]:
		var e = d["known"][k]
		if not _pair_ok(k, "|") or not _keys_exact(e, ["by", "t"]) or not _t_ok(e["t"]):
			return "known"
		if typeof(e["by"]) != TYPE_STRING or (String(e["by"]) != "" and not _name_ok(e["by"])):
			return "known"
	if typeof(d["outs"]) != TYPE_DICTIONARY or d["outs"].size() > MAX_OUTS:
		return "outs"
	for k in d["outs"]:
		var r = d["outs"][k]
		if not _pair_ok(k, ">") or not _keys_exact(r, ["n", "t", "to", "rep"]) or not _int_ok(r["n"], 1, COUNT_MAX) or not _t_ok(r["t"]):
			return "outs"
		for lk in ["to", "rep"]:
			if typeof(r[lk]) != TYPE_ARRAY or r[lk].size() > MAX_TO:
				return "outs"
			for l in r[lk]:
				if not _name_ok(l):
					return "outs"
	if not _time_map_ok(d["exposed"], MAX_OUTS, ">"):
		return "exposed"
	if not _time_map_ok(d["last_t"], MAX_PEOPLE, ""):
		return "last_t"
	if not _time_map_ok(d["ai_t"], MAX_PEOPLE, ""):
		return "ai_t"
	if typeof(d["stats"]) != TYPE_DICTIONARY:
		return "stats"
	for k in d["stats"]:
		if not STAT_KEYS.has(k) or not _int_ok(d["stats"][k], 0, COUNT_MAX):
			return "stats"
	if typeof(d["rng"]) != TYPE_STRING or not String(d["rng"]).is_valid_int():
		return "rng"
	return ""


## Striktní načtení: nevalidní snímek se odmítne celý (stav beze změny) a vrátí false. {} = čistý start (starší save).
func from_dict(d) -> bool:
	if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).is_empty():
		known = {}
		outs = {}
		exposed = {}
		last_t = {}
		ai_t = {}
		inbox = {}
		_reset_stats()
		return true
	if validate_snapshot(d) != "":
		push_warning("ClinicSecret: neplatný snímek (%s) – ignoruji." % validate_snapshot(d))
		return false
	known = {}
	for k in d["known"]:
		known[String(k)] = {"by": String(d["known"][k]["by"]), "t": float(d["known"][k]["t"])}
	outs = {}
	for k in d["outs"]:
		var to: Array = []
		for l in d["outs"][k]["to"]:
			to.append(String(l))
		var rp: Array = []
		for l in d["outs"][k]["rep"]:
			rp.append(String(l))
		outs[String(k)] = {"n": int(d["outs"][k]["n"]), "t": float(d["outs"][k]["t"]), "to": to, "rep": rp}
	exposed = {}
	for k in d["exposed"]:
		exposed[String(k)] = float(d["exposed"][k])
	last_t = {}
	for k in d["last_t"]:
		last_t[String(k)] = float(d["last_t"][k])
	ai_t = {}
	for k in d["ai_t"]:
		ai_t[String(k)] = float(d["ai_t"][k])
	_reset_stats()
	for k in d["stats"]:
		stats[String(k)] = int(d["stats"][k])
	# Migrace v1 → v2: schránka zpráv začne prázdná.
	inbox = {}
	if d.has("inbox"):
		for k in d["inbox"]:
			inbox[String(k)] = {"by": String(d["inbox"][k]["by"]), "t": float(d["inbox"][k]["t"])}
	rng.state = int(String(d["rng"]))
	return true
