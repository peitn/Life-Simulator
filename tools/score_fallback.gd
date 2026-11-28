extends RefCounted
## NÁHRADA (27. 11. 2026 večer): vlastní syntezátor projektu (scripts/audio/synth.gd) vyrenderuje skladbu „Tíha“
## a zvuky dopisu / odchodu / návratu ve STEJNÉ kompozici jako rendery z konektoru Audio Engine (stejné noty jako
## MIDI midi/tiha_*.mid v knihovně Audio Engine, projekt lifesim; surové rendery tamtéž v sounds/tiha/).
## Důvod: přenos WAV z Audio Engine do Godotu v tomto běhu selhal (HTTP 429 na
## https://peiti-audio-mcp.hf.space/files/… pro server Godotu, HTTPRequest i lib_add).
## TODO: v dalším běhu spustit tools/fetch_score_audio.tscn – přepíše tyto soubory rendery Surge XT / FluidSynth
## (stejné názvy, délky a smyčky).
## Spuštění: load("res://tools/score_fallback.gd").render_all() → slovník {id: {"err", "s"}}.

const Synth := preload("res://scripts/audio/synth.gd")
const OUT := "res://audio/engine/"
const SR := 22050
const LOOP_S := 32.0  # 8 taktů × 4 doby při 60 BPM = 1 doba / s

## [midi, začátek (doba = s), délka, velocity]
const BED_PAD := [
	[45, 0, 8, 60], [52, 0, 8, 56], [59, 0, 8, 50], [60, 0, 8, 54],
	[41, 8, 8, 60], [48, 8, 8, 56], [52, 8, 8, 52], [57, 8, 8, 54],
	[50, 16, 8, 60], [53, 16, 8, 56], [57, 16, 8, 52], [60, 16, 8, 52],
	[40, 24, 8, 60], [47, 24, 8, 56], [52, 24, 8, 52], [57, 24, 4, 52], [56, 28, 4, 50],
]
const BED_BASS := [[33, 0, 8, 70], [29, 8, 8, 70], [38, 16, 8, 68], [28, 24, 8, 72]]
## Základní tóny ostinata (A2, F2, D2, E2) po 8 dobách.
const ROOTS := [45, 41, 38, 40]
const CONFLICT := [[64, 1, 6, 58], [65, 3, 4, 50], [60, 9, 6, 58], [59, 11, 4, 50],
	[57, 17, 6, 58], [58, 19, 4, 50], [56, 25, 6, 58], [57, 27, 4, 50]]
const LOW := [[64, 0, 2, 48], [60, 3, 3, 48], [57, 9, 2, 48], [64, 12, 1.5, 48],
	[65, 17, 2, 48], [62, 20, 3, 48], [59, 26, 2, 48], [56, 29, 3, 48]]
const SECRET_SKIP := [5, 11, 18, 23, 29]
## id -> [vrchol, dozvuk]
const STEMS := {
	"score_bed": [0.62, 0.32], "score_money": [0.55, 0.12], "score_conflict": [0.5, 0.3],
	"score_low": [0.55, 0.4], "score_secret": [0.42, 0.2],
}
## id -> [délka s, vrchol]
const SFX := {"sfx_letter": [1.3, 0.6], "sfx_door_leave": [2.6, 0.6], "sfx_door_return": [2.2, 0.55]}


static func _v(vel: float) -> float:
	return vel / 127.0


static func render_all() -> Dictionary:
	var rep := {}
	for id in STEMS:
		var s := Synth.new(LOOP_S, SR, false, hash(id))
		_compose(id, s)
		if float(STEMS[id][1]) > 0.0:
			s.reverb(float(STEMS[id][1]))
		s.fix_seam()
		s.normalize(float(STEMS[id][0]))
		rep[id] = {"err": s.save(OUT + id + ".wav", true), "s": LOOP_S}
		_import_keep(id)
	for id in SFX:
		var seconds: float = SFX[id][0]
		# Delší buffer (dozvuk syntezátoru se ovíjí kolem konce), pak oříznutí s doznívajícím koncem.
		var s := Synth.new(seconds + 1.5, SR, false, hash(id))
		_compose(id, s)
		s.reverb(0.12)
		var n := int(seconds * SR)
		var fade := int(0.15 * SR)
		for i in range(n - fade, n):
			s.left[i] *= float(n - i) / fade
		s.left.resize(n)
		s.right.resize(n)
		s.length = n
		s.normalize(float(SFX[id][1]))
		rep[id] = {"err": s.save(OUT + id + ".wav", false), "s": seconds}
		_import_keep(id)
	return rep


static func _compose(id: String, s) -> void:
	match id:
		"score_bed":
			for n in BED_PAD:
				s.note("pad_dark", n[0], n[1], n[2], _v(n[3]), 0.0, 0.8)
			for n in BED_BASS:
				s.note("bass", n[0], n[1], n[2], _v(n[3]), 0.0, 0.6)
		"score_money":
			for b in 32:
				var r: int = ROOTS[b / 8]
				var v := 78 if b % 4 == 0 else (64 if b % 2 == 0 else 54)
				s.note("pluck_muted", r, b, 0.3, _v(v))
				if b % 4 == 3:
					s.note("pluck_muted", r, b + 0.5, 0.2, _v(46))
		"score_conflict":
			for n in CONFLICT:
				s.note("cello", n[0], n[1], n[2], _v(n[3]))
		"score_low":
			for n in LOW:
				s.note("felt", n[0], n[1], n[2] + 1.5, _v(n[3]))
		"score_secret":
			for b in 32:
				if b in SECRET_SKIP:
					continue
				s.note("bell", 88 if b % 3 else 87, b + 0.5, 0.25, _v(52 if b % 2 else 40))
				if b % 8 == 6:
					s.note("bell", 88, b + 0.75, 0.2, _v(34))
		"sfx_letter":
			for k in 5:
				s.drum("shaker", 0.04 * k, 0.35 + 0.08 * k)
			s.drum("brush", 0.3, 0.45)
			s.drum("kick", 0.5, 0.35)
			s.note("pluck_muted", 50, 0.5, 0.25, 0.7)
			s.note("pluck_muted", 55, 0.62, 0.2, 0.35)
		"sfx_door_leave":
			for k in 3:
				s.note("bell", 96 + k, 0.03 + 0.07 * k, 0.12, 0.18)
			s.note("cello", 38, 0.35, 1.0, 0.25)
			s.drum("kick", 1.5, 0.95)
			s.note("pluck_muted", 43, 1.5, 0.3, 0.9)
			s.note("pluck_muted", 67, 2.0, 0.1, 0.4)
			s.note("pluck_muted", 71, 2.12, 0.1, 0.3)
		"sfx_door_return":
			s.note("pluck_muted", 71, 0.0, 0.1, 0.35)
			s.note("pluck_muted", 67, 0.14, 0.1, 0.3)
			s.note("cello", 40, 0.3, 0.9, 0.22)
			s.drum("kick", 1.45, 0.6)
			s.note("pluck_muted", 45, 1.45, 0.25, 0.6)
			for k in 2:
				s.note("bell", 95 + k, 1.75 + 0.08 * k, 0.12, 0.14)


static func _import_keep(id: String) -> void:
	var f := FileAccess.open(OUT + id + ".wav.import", FileAccess.WRITE)
	f.store_string("[remap]\n\nimporter=\"keep\"\n")
	f.close()
