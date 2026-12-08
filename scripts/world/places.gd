extends RefCounted
## Places – pojmenovaná místa parcely (5. 12. 2026).
##
## Proč: některé zkušenosti se nepamatují jen s člověkem nebo zvukem, ale s MÍSTEM – pokoj, kde
## někdo vyrazil dveře; ložnice, kde postava přistihla partnera. Simulace dosud znala jen souřadnice a
## objekty, ne „kde to je“. Tento modul převádí bod světa na stabilní klíč místa a lidské jméno.
##
## Klíče:
##   pevný dům (WorldBuilder._build_house): bathroom, kitchen, living, bedroom, front_room;
##   přístavba osmičlenné domácnosti (jen když je postavená): annex_corridor, annex_room_1..4;
##   venku: garden, street; mimo parcelu (práce, kšefty): away;
##   místnost postavená hráčem (stěny + dveře, LotGrid.enclosing_door): built:<oid dveří>.
## Půdorys domu je otevřený (kuchyně, obývák i ložnice nejsou oddělené stěnami), takže zóny jsou
## „kouty“ podle nábytku – stačí na paměť místa, ne na fyziku (ořez stěn řeší WallCutaway).
##
## Čisté funkce, bez stavu, bez náhody: stejný bod = stejný klíč na serveru i v testech.

const HOUSE_MIN := Vector2(-6.1, -4.6)
const HOUSE_MAX := Vector2(6.1, 4.6)
## Přístavba (WorldBuilder._build_eight_suite_rooms): pokoje 3,2 m široké od x = 6,3, dveře v z = 0,95.
const ANNEX_X0 := 6.3
const ANNEX_ROOM_W := 3.2
const ANNEX_ROOMS := 4
const ANNEX_Z_MIN := -1.95
const ANNEX_Z_DOOR := 0.95
const ANNEX_Z_MAX := 4.63
const STREET_Z := 13.5
const MAX_KEY := 32

const LABELS := {
	"bathroom": "koupelna",
	"kitchen": "kuchyně",
	"living": "obývák",
	"bedroom": "ložnice",
	"front_room": "pokoj u vchodu",
	"annex_corridor": "chodba v přístavbě",
	"annex_room_1": "první pokoj v přístavbě",
	"annex_room_2": "druhý pokoj v přístavbě",
	"annex_room_3": "třetí pokoj v přístavbě",
	"annex_room_4": "čtvrtý pokoj v přístavbě",
	"garden": "zahrada",
	"street": "ulice",
	"away": "",
}


## Pevná zóna bodu (bez postavených místností). annex = přístavba je postavená.
static func zone_at(p: Vector3, annex: bool) -> String:
	if not is_finite(p.x) or not is_finite(p.z):
		return ""
	var x := p.x
	var z := p.z
	if x >= HOUSE_MIN.x and x <= HOUSE_MAX.x and z >= HOUSE_MIN.y and z <= HOUSE_MAX.y:
		# Koupelna je jediná místnost oddělená příčkou (x −6,1…−3,5, z 1,5…4,6).
		if x <= -3.5 and z >= 1.5:
			return "bathroom"
		if z >= 1.2:
			return "bedroom" if x >= 1.5 else "front_room"
		return "kitchen" if x < -1.5 else "living"
	if annex and x > HOUSE_MAX.x and x <= ANNEX_X0 + ANNEX_ROOM_W * float(ANNEX_ROOMS) and z >= ANNEX_Z_MIN and z <= ANNEX_Z_MAX:
		if z < ANNEX_Z_DOOR or x < ANNEX_X0:
			return "annex_corridor"
		var n := clampi(int(floor((x - ANNEX_X0) / ANNEX_ROOM_W)), 0, ANNEX_ROOMS - 1)
		return "annex_room_%d" % (n + 1)
	return "street" if z >= STREET_Z else "garden"


## Klíč místa: pevná zóna; venku na zahradě případně místnost postavená hráčem (lot = LotGrid nebo null).
## away = postava je mimo parcelu (v práci, na kšeftu) – tam se místa nepamatují.
static func place_key(p: Vector3, annex: bool, lot, away: bool) -> String:
	if away:
		return "away"
	var z := zone_at(p, annex)
	if z == "garden" and lot != null and is_instance_valid(lot) and lot.has_method("enclosing_door"):
		var enc: Dictionary = lot.enclosing_door(Vector2(p.x, p.z))
		if not enc.is_empty():
			return "built:%d" % int(enc["oid"])
	return z


## Lidské jméno místa (pro soukromé věty vlastníka; slovy, bez číslic – soukromé UI psychiky čísla nemá).
## Neznámý klíč = "".
static func label(key: String) -> String:
	if key.begins_with("built:"):
		return "pokoj za dveřmi"
	return String(LABELS.get(key, ""))


## Platný klíč místa (pro validaci uložených dat): známá zóna nebo built:<číslo>.
static func valid_key(key) -> bool:
	if typeof(key) != TYPE_STRING:
		return false
	var k := String(key)
	if k == "":
		return true
	if k.length() > MAX_KEY:
		return false
	if k.begins_with("built:"):
		var rest := k.substr(6)
		return rest.is_valid_int() and int(rest) >= 0
	return LABELS.has(k)


## Místa, kde paměť místa dává smysl (ne ulice, ne mimo parcelu).
static func memorable(key: String) -> bool:
	return key != "" and key != "away" and key != "street" and valid_key(key)
