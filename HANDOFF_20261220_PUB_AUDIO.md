# Handoff 20. 12. 2026 večer – PubAudio (rotace (f) zvuk), čeká na přenos do živého projektu lifesim

Godot konektor (zdroj pravdy) byl v tomto běhu nedostupný (502, 5. běh po sobě) a Blender 503.
Práce proto proběhla v klonu GitHub repozitáře (základ main = 8df925c, stav 18. 12. ráno – BodyDrift v1)
s lokálním **Godot 4.7.1-stable headless** – testy jsou skutečně spuštěné, ne odhadnuté.

## Co přenést do živého projektu (soubory z této větve, beze změn)
```
b3a13c4b5125d90074f9f281ee4041ef  scripts/audio/pub_audio.gd
009c709ca952e27d4d1d5f4264aa61f4  scripts/audio/pub_audio_rig.gd
eb28f5fa23a5c57c43c28dfc563bf4ff  tests/test_pub_audio.gd
77a7cfbc0563ae399009332512e7034b  tests/test_pub_audio.tscn
0cffe8da836b6d2801dee292015f0261  docs/audio.md
d64669a1d21df23e4bd1a0a20879c3ae  docs/testing.md  (jen lokálně; řádek viz konec souboru)
```
- NOVÉ: scripts/audio/pub_audio.gd (čistá pravidla), scripts/audio/pub_audio_rig.gd (uzel), tests/test_pub_audio.gd/.tscn.
- ZMĚNĚNÉ: docs/audio.md (+ sekce „Pub sound rules“ na konci), docs/testing.md (+ 1 řádek za test_pub).
  Pokud se docs v živém projektu mezitím změnily, přidat jen tyto dvě části, ne přepisovat soubory.
- Do DEVLOG/AUDIT/CHECKPOINT/ROADMAP v živém projektu dopsat záznam „20. 12. večer“ (text níže).

## Ověřeno (lokální Godot 4.7.1, headless)
- test_pub_audio **117/117** (vč. mutačního testu: vypnutí oprav z Gemini review → 3 testy selžou, po vrácení projdou).
- Regrese PASS: test_pub 159, test_pub_regulars 102, test_pub_v11 64, test_pub_determinism 8, test_psyche_sound 91,
  test_audio_engine_sfx 220, test_audio_tone 222 (po `tools/build_audio.gd`; bez vygenerovaných WAV v klonu 36 pádů
  „soubor existuje“ – prostředí, ne regrese), test_body_drift 62, test_settings_server_rules 78.
- Kontrola všech 590 skriptů (load + can_instantiate) 0 chyb; hlavní scéna headless 600 snímků bez SCRIPT ERROR.

## Zvuky (Audio Engine, knihovna lifesim) – viz notes/PUB_AUDIO.md tamtéž
Nové: sounds/pub/slot_power_down.wav, slot_power_up.wav, slot_fault_buzz.wav (+ MIDI vrstvy, 5 presetů,
generátor scripts/pub_slot_state_gen.py). Do res://assets/audio/pub/<cue>.wav|ogg je zatím nikdo nestáhl
(z cloudového prostředí je hf.space blokovaný proxy) – udělat přes Godot při importu.

## Text pro DEVLOG (živý projekt)
20. 12. 2026 večer (main-claude-20261220b-pubaudio) – Godot 502 (5. běh), Blender 503. (f) PubAudio: stav automatu
active/broken/powered_off jako čistá funkce herního času (late join zdarma, bez sítě a savu), přechodové zvuky
power_down/power_up (Grok #744/3), bzukot rozbitého automatu při probliknutí, výhra nikdy hlasitější než spin a nesahá
na hrací skříňku (#744/1), vypnutá témata závislostí = automat tmavý a tichý, hrací skříňka s pozicí z herního času,
srovnání při začátku poslechu a po návratu k normálnímu tempu (#744/4–5), plynulé mizení 9–14 m (#744/2), sběrnice
PubJukebox → SFX. test_pub_audio 117/117. Gemini review (3.5-flash-lite; flash/pro vyčerpané): 5 nálezů – 2 přijaty
(srovnání po zrychleném tempu, reset při znovuvložení uzlu), 3 zamítnuty s testem/zdůvodněním. Determinismus
generátorů MIDI ověřen (2× běh = bajtově shodné). Další krok: přenést tuto větev do živého projektu, import WAV
+ Blender kitu, scéna interiéru s PubAudioRig.

## Řádek do docs/testing.md (soubor je pro konektor příliš velký, ve větvi chybí – vložit za řádek test_pub.tscn)
- `tests/test_pub_audio.tscn` – pub sound rules (20 Dec 2026): slot machine state from game time (closed = off, broken for a whole business day, Friday night belongs to Friday), failure distribution, content settings (addiction off = dark and silent, runtime toggle plays nothing), glow (off never lit, rare flicker), transition sounds and silent time skips, allowed cues per state, attract pause, win never louder than spin and never touching the jukebox, jukebox loop position and resync across the loop end, late join and return to normal speed, smooth distance fade, bus routing into SFX without gain, fuzz, performance (117 checks).
