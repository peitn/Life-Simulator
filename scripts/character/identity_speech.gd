extends RefCounted
## IdentitySpeech v1 (C7c) – jak postavy mluví k sobě navzájem: oslovení jménem / přezdívkou a zájmena
## podle GRAMATICKÉHO RODU oslovované postavy. Nic tu nečte tělo, genderovou identitu ani orientaci –
## jen identity.first_name, identity.nickname a identity.grammar (volba hráče).
##
## Značky v šabloně repliky (ActionLibrary.LINES):
##   (a) {g} {a} {y}  – koncovky podle rodu MLUVČÍHO (jako dosud, Grammar.form)
##   {t}              – oslovení adresáta (přezdívka od blízkých, jinak křestní jméno; 1. pád)
##   {t:a} {t:y}      – koncovka příčestí / přídavného jména podle rodu ADRESÁTA (řekl{t:a} → řekla)
##   {t:on} {t:ho} {t:mu} {t:jeho} – zájmeno adresáta v 1. / 4. / 3. pádě / přivlastňovací
##
## Proč 1. pád místo 5. (vokativu): jména jsou multikulturní (validátor povoluje libovolné písmo) a spolehlivé
## skloňování cizích jmen neexistuje; „Jana, neřvi“ je v hovorové češtině běžné, „Jano“ u jména „Nguyễn“
## by nefungovalo. Rozhodnutí je zdokumentované v docs/character-creator.md.
##
## Pořadí nahrazování je bezpečnostní vlastnost: nejdřív rod mluvčího, pak značky adresáta, JMÉNO AŽ NAKONEC.
## Přezdívka je volný text (pole „text“ validátoru) – „Mar(a)“, „{t:on}“ nebo „[b]“ v ní se tak nikdy
## nevyhodnotí jako značka a nic nepřepíšou. Escapování BBCode řeší až vykreslení (display_safe).

const Grammar := preload("res://scripts/core/grammar_cs.gd")
const CV := preload("res://scripts/character/character_validator.gd")

const VERSION := 1
## Od jaké blízkosti (vztah −100..100 mluvčího k adresátovi) se používá přezdívka místo křestního jména.
const NICKNAME_CLOSENESS := 30.0
const MAX_NAME := 24
const MAX_NICK := 16
const ADDRESSEE_TOKENS := ["{t:a}", "{t:y}", "{t:on}", "{t:ho}", "{t:mu}", "{t:jeho}"]


## Jména z části identity (validovaná data, ale i tak se čistí – sem může přijít veřejný snapshot ze sítě).
## Vrací {"first": křestní jméno, "nick": přezdívka nebo ""}.
static func names_from_identity(ident) -> Dictionary:
	var out := {"first": "", "nick": ""}
	if typeof(ident) != TYPE_DICTIONARY:
		return out
	var fn = ident.get("first_name", "")
	if typeof(fn) == TYPE_STRING:
		out["first"] = CV.clean_name(fn, MAX_NAME)
	var nk = ident.get("nickname", "")
	if typeof(nk) == TYPE_STRING:
		out["nick"] = CV.clean_text(nk, MAX_NICK, false)
	return out


## Jak mluvčí oslovuje adresáta. `closeness` = vztah mluvčího k adresátovi (−100..100).
static func address_name(first: String, nick: String, closeness: float) -> String:
	if nick != "" and closeness >= NICKNAME_CLOSENESS:
		return nick
	return first


## Obsahuje šablona značky adresáta? (Takové repliky se losují jen se známým adresátem.)
static func has_addressee_tokens(text: String) -> bool:
	return text.find("{t}") >= 0 or text.find("{t:") >= 0


## Popis adresáta pro resolve(): {"name": oslovení, "grammar": rod}.
static func addressee(name: String, grammar) -> Dictionary:
	return {"name": name, "grammar": Grammar.norm(grammar)}


## Vyplní šablonu. `who` = addressee() nebo {} (bez adresáta se značky adresáta odstraní i s čárkami).
static func resolve(template: String, speaker_grammar, who: Dictionary) -> String:
	var s := Grammar.form(template, speaker_grammar)
	if who.is_empty():
		return strip_addressee(s)
	var g: String = Grammar.norm(who.get("grammar", "m"))
	s = s.replace("{t:a}", Grammar.past(g)).replace("{t:y}", Grammar.adj(g))
	s = s.replace("{t:on}", Grammar.pronoun(g)).replace("{t:ho}", Grammar.pronoun_acc(g))
	s = s.replace("{t:mu}", Grammar.pronoun_dat(g)).replace("{t:jeho}", Grammar.pronoun_poss(g))
	var nm := String(who.get("name", ""))
	if nm == "":
		return strip_addressee(s)
	# Jméno jako poslední krok – jeho obsah se už nikdy nezpracovává jako šablona.
	return s.replace("{t}", nm)


## Bez adresáta: „{t}, neřvi!“ → „Neřvi!“, „Dobře, {t}.“ → „Dobře.“, zbylé zájmenné značky pryč.
static func strip_addressee(s: String) -> String:
	var out := s
	for pat in [", {t},", ", {t}", "{t}, ", " {t}", "{t}"]:
		out = out.replace(pat, "," if pat == ", {t}," else "")
	for tok in ADDRESSEE_TOKENS:
		out = out.replace(tok, "")
	out = out.strip_edges()
	while out.find("  ") >= 0:
		out = out.replace("  ", " ")
	# Věta začínala oslovením – první písmeno zbytku zvětšit („neřvi“ → „Neřvi“, i s diakritikou).
	if out.length() > 0 and out.substr(0, 1) != out.substr(0, 1).to_upper():
		out = out.substr(0, 1).to_upper() + out.substr(1)
	return out
