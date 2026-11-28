extends Node
## Nástroj (běh 27. 11. 2026 večer): stáhne rendery z konektoru Audio Engine (Surge XT / FluidSynth GM / šablony),
## zpracuje je a uloží do res://audio/engine/ jako mono 22 050 Hz 16 bit:
## - stemy skladby „Tíha“ (score_bed / score_money / score_conflict / score_low / score_secret): přesně 32 s
##   (8 taktů po 4 dobách při 60 BPM), dozvuk za hranou smyčky se přičte na začátek (bezešvá smyčka),
##   normalizace na cílový vrchol, krátké vyhlazení švu;
## - sfx_letter (dopis do schránky: papír + klapka), sfx_door_leave (klíče, dveře, zabouchnutí, zámek),
##   sfx_door_return (odemknutí, dveře, zavření).
## Spuštění: godot_run scene=res://tools/fetch_score_audio.tscn. Soubory jsou verzované (nejdou přegenerovat
## bez konektoru); zdroj MIDI je v knihovně Audio Engine, projekt lifesim (midi/tiha_*.mid).
## Server občas vrací 429 (limit požadavků) – každé stažení se opakuje s rostoucí pauzou.

const BASE := "https://peiti-audio-mcp.hf.space/files/"
const OUT := "res://audio/engine/"
const SR_OUT := 22050
const LOOP_SECONDS := 32.0
const RETRIES := 6

## stem -> [zdroj, cílový vrchol]
const STEMS := {
	"score_bed": ["tiha_bed_mix-f682be.wav", 0.62],
	"score_money": ["tiha_money-a2a74b-2a2589.wav", 0.55],
	"score_conflict": ["tiha_conflict-676bcf-82f688.wav", 0.5],
	"score_low": ["tiha_low-d15c4c-bb1adb.wav", 0.55],
	"score_secret": ["tiha_secret-4bca94-25f4e7.wav", 0.42],
}
const RAW := {
	"leaves": "rustling_leaves-c0ef85.wav",
	"knock": "wood_knock-81e2b3.wav",
	"creak": "door_creak-e65819.wav",
	"chimes": "wind_chimes-8c5e5f.wav",
}

var report := {}


func _ready() -> void:
	var only: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	var raw := {}
	if only == "" or only == "sfx":
		for k in RAW:
			var r = await _fetch(RAW[k])
			if r == null:
				_finish(false)
				return
			raw[k] = r
		_write("sfx_letter", _letter(raw))
		_write("sfx_door_leave", _leave(raw))
		_write("sfx_door_return", _return(raw))
	for id in STEMS:
		if only != "" and only != id and only != "stems":
			continue
		var src = await _fetch(STEMS[id][0])
		if src == null:
			_finish(false)
			return
		var loop := make_loop(src, LOOP_SECONDS)
		_normalize(loop, float(STEMS[id][1]))
		_write(id, loop)
	_finish(true)


func _finish(ok: bool) -> void:
	print("FETCH_SCORE ", "OK" if ok else "FAIL", " ", JSON.stringify(report))
	get_tree().quit(0 if ok else 1)


func _fetch(file: String):
	for attempt in RETRIES:
		var h := HTTPRequest.new()
		h.timeout = 90.0
		add_child(h)
		var err := h.request(BASE + file, PackedStringArray(["User-Agent: Mozilla/5.0 (X11; Linux x86_64) lifesim-tools/1.0", "Accept: */*"]))
		if err != OK:
			push_error("request %s %d" % [file, err])
			h.queue_free()
			return null
		var r: Array = await h.request_completed
		h.queue_free()
		if int(r[0]) == HTTPRequest.RESULT_SUCCESS and int(r[1]) == 200:
			var dec := decode_wav(r[3])
			if dec.is_empty():
				push_error("decode " + file)
				return null
			return to_mono_22k(dec)
		print("retry %s (result %d http %d, pokus %d)" % [file, int(r[0]), int(r[1]), attempt + 1])
		await get_tree().create_timer(4.0 * (attempt + 1)).timeout
	push_error("download failed " + file)
	return null


## Dekóduje WAV (PCM 16/24 bit nebo float 32) → {"rate", "ch", "frames": PackedFloat32Array prokládané}.
static func decode_wav(b: PackedByteArray) -> Dictionary:
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF":
		return {}
	var fmt := 1
	var ch := 1
	var rate := 44100
	var bits := 16
	var data := PackedByteArray()
	var pos := 12
	while pos + 8 <= b.size():
		var id := b.slice(pos, pos + 4).get_string_from_ascii()
		var size := b.decode_u32(pos + 4)
		var body := pos + 8
		if id == "fmt ":
			fmt = b.decode_u16(body)
			ch = b.decode_u16(body + 2)
			rate = b.decode_u32(body + 4)
			bits = b.decode_u16(body + 14)
			if fmt == 0xFFFE and size >= 26:
				fmt = b.decode_u16(body + 24)
		elif id == "data":
			data = b.slice(body, mini(body + size, b.size()))
		pos = body + size + (size % 2)
	if ch < 1 or ch > 8:
		return {}
	var out := PackedFloat32Array()
	if fmt == 1 and bits == 16:
		out.resize(data.size() / 2)
		for i in out.size():
			out[i] = data.decode_s16(i * 2) / 32768.0
	elif fmt == 1 and bits == 24:
		out.resize(data.size() / 3)
		for i in out.size():
			var v := data[i * 3] | (data[i * 3 + 1] << 8) | (data[i * 3 + 2] << 16)
			if v & 0x800000:
				v -= 0x1000000
			out[i] = v / 8388608.0
	elif fmt == 3 and bits == 32:
		out = data.to_float32_array()
	else:
		return {}
	return {"rate": rate, "ch": ch, "frames": out}


## Smíchá kanály do mono a převzorkuje na 22 050 Hz (lineární interpolace po jednoduchém 3-bodovém vyhlazení).
static func to_mono_22k(d: Dictionary) -> PackedFloat32Array:
	var ch: int = int(d["ch"])
	var src: PackedFloat32Array = d["frames"]
	var n := src.size() / ch
	var mono := PackedFloat32Array()
	mono.resize(n)
	for i in n:
		var s := 0.0
		for c in ch:
			s += src[i * ch + c]
		mono[i] = s / ch
	var ratio := float(d["rate"]) / SR_OUT
	if absf(ratio - 1.0) < 0.0001:
		return mono
	if ratio > 1.0:
		var sm := PackedFloat32Array()
		sm.resize(n)
		for i in n:
			sm[i] = 0.25 * mono[maxi(i - 1, 0)] + 0.5 * mono[i] + 0.25 * mono[mini(i + 1, n - 1)]
		mono = sm
	var m := int(floor((n - 1) / ratio))
	var out := PackedFloat32Array()
	out.resize(m)
	for j in m:
		var x := j * ratio
		var i0 := int(x)
		var f := x - i0
		out[j] = mono[i0] * (1.0 - f) + mono[mini(i0 + 1, n - 1)] * f
	return out


## Bezešvá smyčka: prvních `seconds` s; všechno za hranou (dozvuk) se přičte od začátku.
static func make_loop(src: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	var n := int(seconds * SR_OUT)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in mini(n, src.size()):
		out[i] = src[i]
	var i := n
	while i < src.size():
		out[(i - n) % n] += src[i]
		i += 1
	# 4 ms vyhlazení švu (konec → začátek), aby nevznikl skok vzorku.
	var w := int(0.004 * SR_OUT)
	var jump := out[0] - out[n - 1]
	for k in w:
		out[n - w + k] += jump * float(k + 1) / float(w + 1)
	return out


static func _normalize(a: PackedFloat32Array, target: float) -> void:
	var peak := 0.0
	for v in a:
		peak = maxf(peak, absf(v))
	if peak < 1.0e-6:
		return
	var g := target / peak
	for i in a.size():
		a[i] *= g


static func _clip(src: PackedFloat32Array, t0: float, t1: float, fade_in := 0.005, fade_out := 0.02) -> PackedFloat32Array:
	var a := mini(int(t0 * SR_OUT), src.size())
	var b := mini(int(t1 * SR_OUT), src.size())
	var out := src.slice(a, b)
	var fi := maxi(1, int(fade_in * SR_OUT))
	var fo := maxi(1, int(fade_out * SR_OUT))
	for k in mini(fi, out.size()):
		out[k] *= float(k) / fi
	for k in mini(fo, out.size()):
		out[out.size() - 1 - k] *= float(k) / fo
	return out


static func _norm_copy(src: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var c := src.duplicate()
	_normalize(c, peak)
	return c


static func _place(dst: PackedFloat32Array, clip: PackedFloat32Array, at: float, gain: float) -> void:
	var o := int(at * SR_OUT)
	for k in clip.size():
		if o + k < dst.size():
			dst[o + k] += clip[k] * gain


## Zpomalí/zrychlí klip (výška) lineární interpolací.
static func _repitch(src: PackedFloat32Array, factor: float) -> PackedFloat32Array:
	var m := int((src.size() - 1) / factor)
	var out := PackedFloat32Array()
	out.resize(maxi(m, 1))
	for j in m:
		var x := j * factor
		var i0 := int(x)
		var f := x - i0
		out[j] = src[i0] * (1.0 - f) + src[mini(i0 + 1, src.size() - 1)] * f
	return out


static func _buf(seconds: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(int(seconds * SR_OUT))
	return a


## Dopis do schránky: šustnutí papíru, klapka schránky (dutý ťuk), krátký dozvuk chodby.
static func _letter(raw: Dictionary) -> PackedFloat32Array:
	var out := _buf(1.3)
	var paper := _norm_copy(_clip(raw["leaves"], 1.0, 1.55, 0.06, 0.15), 1.0)
	_place(out, paper, 0.0, 0.45)
	var flap := _norm_copy(_clip(raw["knock"], 0.0, 0.25, 0.001, 0.05), 1.0)
	_place(out, flap, 0.5, 0.75)
	_place(out, _repitch(flap, 1.35), 0.62, 0.3)
	_reverb_tail(out, 0.11, 0.35)
	_normalize(out, 0.6)
	return out


## Odchod z domu: cinknutí klíčů, vrznutí dveří, zabouchnutí, otočení klíče.
static func _leave(raw: Dictionary) -> PackedFloat32Array:
	var out := _buf(2.6)
	var keys := _norm_copy(_clip(raw["chimes"], 0.0, 0.45, 0.002, 0.2), 1.0)
	_place(out, keys, 0.0, 0.22)
	var creak := _norm_copy(_clip(raw["creak"], 0.0, 1.1, 0.02, 0.25), 1.0)
	_place(out, creak, 0.35, 0.5)
	var knock := _norm_copy(_clip(raw["knock"], 0.0, 0.25, 0.001, 0.05), 1.0)
	_place(out, _repitch(knock, 0.7), 1.5, 0.95)   # těžké zabouchnutí (níž)
	_place(out, _repitch(knock, 1.6), 2.0, 0.35)   # cvaknutí zámku
	_place(out, _repitch(knock, 1.8), 2.12, 0.25)
	_reverb_tail(out, 0.09, 0.3)
	_normalize(out, 0.6)
	return out


## Návrat domů: zámek, vrznutí, zavření (měkčí než odchod).
static func _return(raw: Dictionary) -> PackedFloat32Array:
	var out := _buf(2.2)
	var knock := _norm_copy(_clip(raw["knock"], 0.0, 0.25, 0.001, 0.05), 1.0)
	_place(out, _repitch(knock, 1.7), 0.0, 0.3)
	_place(out, _repitch(knock, 1.5), 0.14, 0.25)
	var creak := _norm_copy(_clip(raw["creak"], 0.2, 1.2, 0.03, 0.25), 1.0)
	_place(out, creak, 0.3, 0.42)
	_place(out, _repitch(knock, 0.8), 1.45, 0.6)
	var keys := _norm_copy(_clip(raw["chimes"], 0.0, 0.3, 0.002, 0.15), 1.0)
	_place(out, keys, 1.75, 0.15)
	_reverb_tail(out, 0.09, 0.3)
	_normalize(out, 0.55)
	return out


## Jednoduchý hřebenový dozvuk (malá chodba).
static func _reverb_tail(a: PackedFloat32Array, wet: float, fb: float) -> void:
	for d in [0.031, 0.047, 0.067]:
		var dl := int(d * SR_OUT)
		var buf := a.duplicate()
		for i in range(dl, a.size()):
			buf[i] += buf[i - dl] * fb
		for i in a.size():
			a[i] += (buf[i] - a[i]) * wet


func _write(id: String, a: PackedFloat32Array) -> void:
	var pcm := PackedByteArray()
	pcm.resize(a.size() * 2)
	var peak := 0.0
	var clipped := 0
	for i in a.size():
		var v := a[i]
		if absf(v) > 0.999:
			clipped += 1
		peak = maxf(peak, absf(v))
		pcm.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	var h := PackedByteArray()
	h.resize(44)
	h.encode_u32(0, 0x46464952)  # RIFF
	h.encode_u32(4, 36 + pcm.size())
	h.encode_u32(8, 0x45564157)  # WAVE
	h.encode_u32(12, 0x20746d66) # fmt
	h.encode_u32(16, 16)
	h.encode_u16(20, 1)
	h.encode_u16(22, 1)
	h.encode_u32(24, SR_OUT)
	h.encode_u32(28, SR_OUT * 2)
	h.encode_u16(32, 2)
	h.encode_u16(34, 16)
	h.encode_u32(36, 0x61746164) # data
	h.encode_u32(40, pcm.size())
	var f := FileAccess.open(OUT + id + ".wav", FileAccess.WRITE)
	f.store_buffer(h + pcm)
	f.close()
	var imp := FileAccess.open(OUT + id + ".wav.import", FileAccess.WRITE)
	imp.store_string("[remap]\n\nimporter=\"keep\"\n")
	imp.close()
	report[id] = {"s": snappedf(a.size() / float(SR_OUT), 0.01), "peak": snappedf(peak, 0.001), "clip": clipped}
