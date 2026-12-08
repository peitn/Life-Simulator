extends RefCounted
## C6b – scéna náhledu postavy: světelné předvolby, pózy, přiblížení a rozpočty času.
## Čistě prezentační data klienta. Nic odsud nikdy nesahá na CharacterData, koncept,
## uložení ani síť – náhled jen ukazuje stejnou postavu v jiném světle / póze / záběru.

## Světla. "studio" je historický výchozí stav náhledu (beze změny kvůli renderovým testům).
const LIGHT_IDS := ["studio", "day", "night", "interior"]
const LIGHT_LABELS := {
	"studio": "Studio (neutrální)",
	"day": "Den venku",
	"night": "Noc (lampa)",
	"interior": "Interiér (teplé světlo)",
}
const LIGHTS := {
	"studio": {
		"bg": Color(0.075, 0.09, 0.12), "ambient": Color(0.8, 0.85, 1.0), "ambient_energy": 0.65,
		"key_rot": Vector3(-35, -25, 0), "key_color": Color(1, 1, 1), "key_energy": 1.5,
		"lamp": false, "tonemap": Environment.TONE_MAPPER_LINEAR, "exposure": 1.0,
	},
	"day": {
		"bg": Color(0.56, 0.67, 0.80), "ambient": Color(0.74, 0.82, 0.96), "ambient_energy": 0.55,
		"key_rot": Vector3(-52, -32, 0), "key_color": Color(1.0, 0.95, 0.86), "key_energy": 2.1,
		"lamp": false, "tonemap": Environment.TONE_MAPPER_FILMIC, "exposure": 1.0,
	},
	"night": {
		"bg": Color(0.018, 0.022, 0.045), "ambient": Color(0.26, 0.31, 0.52), "ambient_energy": 0.22,
		"key_rot": Vector3(-62, 38, 0), "key_color": Color(0.60, 0.70, 1.0), "key_energy": 0.35,
		"lamp": true, "lamp_pos": Vector3(1.25, 2.05, 1.45), "lamp_color": Color(1.0, 0.70, 0.42),
		"lamp_energy": 1.5, "lamp_range": 5.5,
		"tonemap": Environment.TONE_MAPPER_FILMIC, "exposure": 1.15,
	},
	"interior": {
		"bg": Color(0.13, 0.105, 0.085), "ambient": Color(0.95, 0.84, 0.70), "ambient_energy": 0.38,
		"key_rot": Vector3(-72, 12, 0), "key_color": Color(1.0, 0.90, 0.78), "key_energy": 0.55,
		"lamp": true, "lamp_pos": Vector3(-0.95, 2.35, 1.25), "lamp_color": Color(1.0, 0.80, 0.58),
		"lamp_energy": 1.8, "lamp_range": 6.0,
		"tonemap": Environment.TONE_MAPPER_FILMIC, "exposure": 1.05,
	},
}

## Pózy náhledu. clip = klip CharacterAnims; animated = přehrává se v čase; prop = rekvizita v ruce.
const POSE_IDS := ["still", "idle", "walk", "phone", "read"]
const POSES := {
	"still": {"label": "Klidný postoj", "clip": "idle", "animated": false, "prop": ""},
	"idle": {"label": "Dýchání a přešlapování", "clip": "idle", "animated": true, "prop": ""},
	"walk": {"label": "Chůze na místě", "clip": "walk", "animated": true, "prop": ""},
	"phone": {"label": "Kouká do telefonu", "clip": "text", "animated": true, "prop": "phone"},
	"read": {"label": "Čte knihu", "clip": "read", "animated": true, "prop": "book"},
}

## Rozpočet času jedné změny posuvníku (show_draft → apply_look) po skupinách, v ms.
## Cíl je plynulé tažení (≤ 1 snímek při 60 FPS pro lehké skupiny); oblečení a vlasy
## smí stavět geometrii, proto mají volnější strop. Hlídá test_character_preview_stage.
const APPLY_BUDGET_MS := {
	"body": 16.0,
	"face": 16.0,
	"skin": 16.0,
	"eyes": 16.0,
	"makeup": 16.0,
	"hair": 33.0,
	"clothing": 50.0,
}

## Přiblížení: 0 = celá postava, 1 = obličej.
const ZOOM_MIN := 0.0
const ZOOM_MAX := 1.0


static func valid_light(id: String) -> bool:
	return LIGHTS.has(id)


static func valid_pose(id: String) -> bool:
	return POSES.has(id)


static func light(id: String) -> Dictionary:
	return LIGHTS.get(id, LIGHTS["studio"])


static func pose(id: String) -> Dictionary:
	return POSES.get(id, POSES["still"])


static func clamp_zoom(value: float) -> float:
	if not is_finite(value):
		return ZOOM_MIN
	return clampf(value, ZOOM_MIN, ZOOM_MAX)


## Velikost ortografické kamery a výška cíle pro plynulé přiblížení celá postava → obličej.
## Velikost se interpoluje logaritmicky (vnímané přiblížení je rovnoměrné), výška lineárně.
## Při zoom = 0 vrací přesně historický záběr celé postavy.
static func zoom_framing(height_m: float, zoom: float) -> Dictionary:
	var h := clampf(height_m if is_finite(height_m) else 1.8, 1.2, 2.3)
	var t := clamp_zoom(zoom)
	var ratio := h / 1.78
	var full_size := maxf(2.5, h * 1.4)
	var full_y := h * 0.52
	var face_size := 0.36 * ratio
	var face_y := 1.66 * ratio
	var size := exp(lerpf(log(full_size), log(face_size), t))
	var y := lerpf(full_y, face_y, t)
	return {"size": size, "y": y}


## Rozdělí změnu konceptu na skupiny vzhledu (pro rozpočet a diagnostiku).
static func changed_groups(before: Dictionary, after: Dictionary) -> Array:
	var out := []
	for key in APPLY_BUDGET_MS.keys():
		if before.get(key) != after.get(key):
			out.append(key)
	return out
