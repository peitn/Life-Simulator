# Body drift – the body changes with how a character lives

Added 18 Dec 2026 (`scripts/sim/body_drift.gd`, test `tests/test_body_drift.tscn`).

## Idea

`CharacterData.body` (the character creator) stays the single source of truth for who the character *is*: their
build. `BodyDrift` adds game state on top of it – what life has done to that body. It is two small offsets, muscle and
body fat, in the same 0..1 units as the schema. The character data is never rewritten; the editor keeps showing the
character as created.

| Offset | Range |
|---|---|
| muscle | −0.06 … +0.18 |
| body fat | −0.08 … +0.20 |

Both offsets drift slowly back towards the character's own build (a set point), so changes are lasting but bounded,
and a normal life does not slowly turn everyone into the same body.

## Inputs (per in-game day, authority only, deterministic, no RNG)

| Input | Effect |
|---|---|
| Exercise (`exercise` tag, e.g. treadmill) | muscle up (slower with age and near the cap), fat down, fitness up |
| Walk (`go_walk`) | counts as ~⅓ of exercise |
| No movement | gained muscle fades; very slow loss below the build, faster after 50 |
| Eating when not hungry (meal **started** with hunger need > 80) | fat up |
| Alcohol (uses in the last 24 h), short sleep (< 6 h), long stress (awake average > 60) | fat up |
| Heavy drinking (≥ 4 drinks a day) | slightly slows muscle |

Fitness is a ~14-day moving average of activity and lowers energy decay by up to 8 %. Body fat has **no** gameplay
penalty.

## Sensitive content rules (eating disorders)

- Not eating never makes the body thinner. There is no input for skipped meals; fat goes down only through movement.
  Starving a character gives exactly the same body as eating normally, so there is nothing to "optimise".
- While a character has eating or body-image distress (`EatingDistress` active), body fat does not go down at all
  that day.
- No numbers (weight, calories, BMI) anywhere. The private HUD line talks only about fitness, never about the
  character being fat or thin. Body changes give no moodlet and no reward.
- Setting **"Tělo se mění podle života"** (`body_change`, default on) turns the whole system off; characters then look
  exactly as created. Switching it takes effect immediately. In multiplayer the server's setting decides.

## Visuals and multiplayer

- Public: only `net_body` (`Vector2i`, per mille, quantised to steps of 10) is in `NetSession.SYNC_PROPS`. Clients
  clamp it to the allowed range (`BodyDrift.clamp_public`). Causes (food, drinking, stress) stay private.
- `SimVisual.set_body_offset` → `BodyDrift.with_body(snapshot, offset)` → `AppearanceResolver` → the existing body
  blend shapes (`muscle_hi/lo`, `fat_hi/lo`). The look is rebuilt only when the quantised offset changes (at most
  once a day).
- Private: the fitness line `body` goes only to the owner in `net_detail`.

## Saving

Per-character state `body_drift` (v1) with strict validation (exact keys, ranges, NaN/Inf). Invalid data or an older
save means the default build (zero offset); the rest of the save still loads.

## Known limits

- Physical jobs do not count as exercise yet; there is no gym or outdoor sport in the city yet.
- Ageing of the body (beyond the age factor) is not modelled here.
- Visual check: Blender render of default / trained / sedentary-with-comfort-eating builds using the same blend shapes
  (https://huggingface.co/peiti/blender-renders-files/resolve/main/1797580069_c73da6.png). There was no in-game window
  render (headless).
