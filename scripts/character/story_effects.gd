extends RefCounted
## StoryEffects – poctivé vysvětlení, co volby v sekcích Povaha a Příběh dělají ve hře DNES.
##
## Zásady (C7b, 28. 11. 2026):
##  - Popis vychází z dat, která simulace skutečně čte (Traits.DEFS, Career.PAST_WORK), takže se
##    změnou vyvážení rysů se změní i text – nic se nepíše „od oka“ podruhé.
##  - Co zatím žádný mechanický dopad nemá (rodina, dětství), to UI řekne otevřeně. Traumata mají od 3. 12. 2026
##    dopad přes TraumaMemory (spouštěče, napětí, vyhýbání, zotavení) – popis spouštěčů bere z jejích profilů.
##    Žádné sliby, žádné „bonusy“ za bolest.
##  - Texty jsou rodově neutrální (žádné „ho/mu/jeho“, žádný minulý čas s rodovou koncovkou):
##    povaha ani příběh se nikdy neváže na pohlaví, identitu nebo tělo.
##  - Traumata a těžké zkušenosti: jen pojmenování a dopad na příběh/vztahy, žádné detaily, žádné metody.

const TraumaMemory := preload("res://scripts/sim/trauma_memory.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Career := preload("res://scripts/sim/career.gd")
const Schema := preload("res://scripts/character/character_schema.gd")

## Krátká lidská charakteristika rysu (rodově neutrální). Mechaniku doplní mechanics().
const TRAIT_TEXT := {
	"lenoch": "Nejlíp je na gauči. Pohyb je spíš trest než radost.",
	"aktivni": "Bez pohybu to nejde – dlouhé sezení leze na nervy.",
	"pedant": "Pořádek a čistota jsou základ. Nepořádek ostatních dráždí.",
	"spolecensky": "Lidi dodávají energii. Samota rychle vysává.",
	"samotar": "Potřeba klidu a vlastního prostoru. Lidi jsou fajn – v menších dávkách.",
	"gurman": "Jídlo je zážitek, ne jen palivo.",
	"hravy": "Blbnutí, hry a legrace patří ke každému dni.",
	"knihomol": "Dobrá kniha je nejlepší společnost.",
	"optimista": "Sklenice je spíš poloplná. Špatné zprávy se snáz přežijí.",
	"brucoun": "Skoro všechno trochu štve a dá se to znát.",
	"zarlivy": "Když se blízcí baví s jinými, hryže to.",
	"vznetlivy": "Výbuch přijde dřív, než se to stihne rozmyslet. Pak to často mrzí.",
	"cynik": "Na všechno je jedovatá poznámka. Pomoc se přijímá těžko.",
	"impulzivni": "Nejdřív čin, pak myšlenka. Rychlá úleva má přednost.",
	"uzkostlivy": "Citlivější nervová soustava – rizika jsou vidět dřív a víc rozhodí.",
}

const NEED_LABELS := {
	"hunger": "hlad", "energy": "energie", "hygiene": "hygiena", "fun": "zábava",
	"social": "potřeba lidí", "comfort": "pohodlí",
}
const TAG_LABELS := {
	"rest": "odpočinek", "sleep": "spánek", "exercise": "pohyb", "hygiene": "hygiena",
	"social": "společnost", "solo": "činnosti o samotě", "quiet": "klid", "cooking": "vaření",
	"food": "jídlo", "fun": "zábava", "reading": "čtení", "coping_unhealthy": "rychlá nezdravá úleva",
}

const ASPIRATION_TEXT := {
	"rodina": "Mít kolem sebe blízké a pevné zázemí.",
	"kariera": "Posouvat se v práci a mít za sebou výsledky.",
	"penize": "Nemuset se bát konce měsíce.",
	"pratele": "Mít partu, na kterou je spolehnutí.",
	"tvorba": "Vytvořit něco vlastního, co zůstane.",
	"klid": "Žít bez zbytečného dramatu.",
	"uznani": "Uznání od druhých za to, co postava dělá.",
	"nezavislost": "Rozhodovat o vlastním životě bez závislosti na druhých.",
	"napravit": "Dát do pořádku to, co se kdysi pokazilo.",
}

const NOTE_ASPIRATION := "Ve hře zatím: součást příběhu postavy. Jako cíle, které ovlivní rozhodování, přibudou v kroku C7c."
const NOTE_STORY_ONLY := "Ve hře zatím: jen součást příběhu postavy (bez mechanického dopadu)."
const NOTE_TRAUMA := "Ve hře: vidíš ji jen ty – ostatní hráči ne. Podobné situace ji mohou připomenout: přijde vlna napětí, vtíravá vzpomínka bez podrobností nebo horší spánek a postava se jim může začít vyhýbat (vyhýbání strach udržuje). Pomáhá dechové cvičení, svěření, deník a odborná pomoc; stopa časem vždy slábne, dá se zpracovat a nikdy není bonusem ani trestem. S vypnutými tématy duševního zdraví se neprojevuje."
const TRAUMA_INTRO := "Volitelné. Nevyplněno = žádné. Těžké zkušenosti se tu jen pojmenují – bez podrobností. Dají se kdykoli změnit nebo odebrat."
const TRAUMA_OFF := "Témata duševního zdraví jsou v Nastavení vypnutá, proto se těžké zkušenosti nenabízejí (a postava žádné nemá)."
const TRAIT_BUDGET_TEXT := "Rozpočet: %d / %d bodů · výrazných rysů %d (%d–%d). Negativní rysy nic nestojí – dělají z postav lidi."


## Mechanika rysu vygenerovaná z Traits.DEFS (stejná data, jaká čte simulace).
static func mechanics(trait_id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d: Dictionary = Traits.DEFS.get(trait_id, {})
	if d.is_empty():
		return out
	var dec: Dictionary = d.get("decay", {})
	var faster := []
	var slower := []
	for k in dec:
		var m := float(dec[k])
		if m > 1.02:
			faster.append(String(NEED_LABELS.get(k, k)))
		elif m < 0.98:
			slower.append(String(NEED_LABELS.get(k, k)))
	if not faster.is_empty():
		out.append("rychleji ubývá: " + ", ".join(faster))
	if not slower.is_empty():
		out.append("pomaleji ubývá: " + ", ".join(slower))
	var tags: Dictionary = d.get("tags", {})
	var likes := []
	var avoids := []
	for k in tags:
		var m := float(tags[k])
		if m > 1.05:
			likes.append(String(TAG_LABELS.get(k, k)))
		elif m < 0.95:
			avoids.append(String(TAG_LABELS.get(k, k)))
	if not likes.is_empty():
		out.append("vyhledává: " + ", ".join(likes))
	if not avoids.is_empty():
		out.append("spíš se vyhýbá: " + ", ".join(avoids))
	var mb := float(d.get("mood_bias", 0.0))
	if mb > 0.0:
		out.append("lepší základní nálada")
	elif mb < 0.0:
		out.append("horší základní nálada")
	if float(d.get("negative_scale", 1.0)) < 1.0:
		out.append("nepříjemnosti dopadají slaběji")
	elif float(d.get("negative_scale", 1.0)) > 1.0:
		out.append("nepříjemnosti dopadají silněji")
	if float(d.get("stress_gain", 1.0)) > 1.0:
		out.append("stres naroste rychleji")
	if float(d.get("argue_bias", 0.0)) > 0.0:
		out.append("snáz se pohádá")
	var irr := float(d.get("irritability", 1.0))
	if irr > 1.0:
		out.append("hluk a nepořádek vadí víc")
	elif irr < 1.0:
		out.append("hluk a nepořádek vadí míň")
	var ch := float(d.get("chemistry", 0.0))
	if ch > 0.0:
		out.append("snáz si s lidmi sedne")
	elif ch < 0.0:
		out.append("s lidmi si sedne hůř")
	var fg := float(d.get("forgiveness", 0.0))
	if fg > 0.0:
		out.append("odpouští snáz")
	elif fg < 0.0:
		out.append("odpouští hůř")
	if float(d.get("support_accept", 1.0)) < 1.0:
		out.append("podporu přijímá hůř")
	if bool(d.get("jealous", false)):
		out.append("žárlí")
	if bool(d.get("impulsive", false)):
		out.append("jedná dřív, než zváží")
	if float(d.get("vulnerability", 0.0)) > 0.0:
		out.append("citlivější na úzkost")
	if float(d.get("dep_vuln", 0.0)) < 0.0:
		out.append("odolnější vůči skleslosti")
	var cr = d.get("craving", [])
	if typeof(cr) == TYPE_ARRAY and cr.size() >= 2:
		out.append("když dlouho chybí %s, znervózní" % String(TAG_LABELS.get(String(cr[0]), String(cr[0]))))
	return out


static func trait_label(trait_id: String) -> String:
	return String(Traits.DEFS.get(trait_id, {}).get("label", trait_id))


static func trait_cost(trait_id: String) -> int:
	return int(Schema.TRAIT_COST.get(trait_id, 99))


## Celé vysvětlení rysu: věta + mechanika + cena.
static func trait_text(trait_id: String) -> String:
	var mech := mechanics(trait_id)
	var cost := trait_cost(trait_id)
	var s := String(TRAIT_TEXT.get(trait_id, ""))
	if not mech.is_empty():
		s += " Ve hře: " + "; ".join(mech) + "."
	s += " Cena: %d %s." % [cost, _points(cost)]
	return s.strip_edges()


static func aspiration_text(id: String) -> String:
	return ("%s %s" % [String(ASPIRATION_TEXT.get(id, "")), NOTE_ASPIRATION]).strip_edges()


static func family_text(_id: String) -> String:
	return NOTE_STORY_ONLY


static func childhood_text(_id: String) -> String:
	return NOTE_STORY_ONLY


## Obor kariéry, ve kterém postava podle minulé práce začíná ("" = žádný).
static func career_track_for(past_work: Array) -> String:
	return Career.track_from_story(past_work)


static func past_work_text(id: String) -> String:
	var tr := Career.track_from_story([id])
	if tr == "":
		return "Ve hře zatím: jen součást příběhu – na žádný hratelný obor nenavazuje."
	var name := String(Career.TRACKS.get(tr, {}).get("name", tr))
	return "Ve hře: postava může začít v oboru „%s“ na nejnižší úrovni. Rozhoduje první zaškrtnutá práce, která na obor navazuje." % name


static func trauma_text(id: String) -> String:
	var label := String(Schema.TRAUMAS.get(id, {}).get("label", id))
	var cues := TraumaMemory.cue_summary(id)
	if cues == "":
		return "%s. %s" % [label, NOTE_TRAUMA]
	return "%s. Co ji může připomenout: %s. %s" % [label, cues, NOTE_TRAUMA]


static func _points(n: int) -> String:
	if n == 1:
		return "bod"
	if n >= 2 and n <= 4:
		return "body"
	return "bodů"
