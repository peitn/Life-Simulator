# World building: lot grid and buy mode

Status: **B1 done (20 Nov 2026)** – lot grid, buy/sell/move, household budget, save, multiplayer authority,
buy-mode UI. Build mode currently covers walls (B2, 22 Nov 2026); doors, windows, floors and rooms are not implemented yet.

## Overview

| Piece | File | Role |
|---|---|---|
| `LotGrid` | `scripts/world/lot_grid.gd` | Pure data. Single source of truth for purchased items, their placement and the household budget. All placement rules live here. |
| `BuyCatalog` | `scripts/world/buy_catalog.gd` | 22 items in 9 categories (sleep, seating, kitchen, bathroom, electronics, hobby, decor, lighting, garden), with price, footprint, quality, appeal and placement constraints. `validate()` checks consistency. |
| `LotFurnisher` | `scripts/world/lot_furnisher.gd` | Builds nodes for purchased items. Items with an action tag become `SmartObject`s that the AI and the player can use immediately; decor is a plain node. Uses a Blender model when the catalog names one and `AssetLibrary` is enabled, otherwise primitives per `style`. |
| `WorldBuilder.describe_lot()` | `scripts/world/world_builder.gd` | Describes the starter lot for the grid: bounds, walls (including cut-away walls), door corridors, built-in kitchen counter and dining table, path to the street, garden bed, tree trunks, the eight-suite annex (not buildable yet) and the default furniture with its access points. |
| Buy mode UI | `scripts/ui/buy_mode.gd` | Key **B**. Budget, categories, item list with price, quality stars and appeal, a ghost that snaps to the grid (green/red with the reason), **R / Shift+R** rotate, click to place, click an item to select it, **Del/X** sell, **M** move, **Esc** close. Offline, time pauses while the panel is open. |

## Grid and rules

- Cell size 0.25 m over the lot rectangle (starter lot −12…12 × −12…12.75 m → 96 × 99 cells).
- Layers: static (walls and the like), solid (default furniture = −1, purchased items = uid), clear (access zones),
  floor (rugs) and inside (house interior).
- Rotation in 90° steps; the front of an item is local +Z.
- A placement is valid when:
  - the whole footprint lies inside the lot and on no static cell;
  - a solid item overlaps no other solid item and no other item's access zone (you cannot block the fridge door);
  - each of its own access points (0.5 × 0.5 m zone) lies on the lot, is not static, is not covered by another
    item, and can be reached from the item without crossing a wall (a sofa facing a wall is rejected);
  - rugs only collide with rugs and static cells, so furniture can stand on them;
  - `indoor` items lie fully inside the house, `outdoor` items fully outside.
- At most 64 purchased items per lot (keeps saves and network snapshots bounded).

## Money

- Household budget in whole crowns (`int`), starting at 15 000 kr. It never goes below zero; there is no credit
  yet (loans, debt and enforcement are planned together with the economy, see `docs/economy.md`).
- Selling within 24 game hours refunds the full price (a mistaken purchase). Afterwards the resale value is 55 %,
  falling linearly to 30 % over 180 days. If the clock was rewound, the item is treated as old (no full refund).
- A ledger keeps the last 64 transactions (buy, sell, move, restore refund).
- The prices and quality values are game-balance numbers, not calibrated to a real market.

## Effects on the simulation

- **Quality** (0.6–1.3) multiplies the positive comfort, energy and fun gains of actions on that object
  (`SimAgent._object_quality`). A bazaar mattress (0.7) restores energy noticeably slower than a good double bed
  (1.25). Default furniture has quality 1.0, so existing behaviour is unchanged.
- **Appeal** (−3…6 per item) adds up around a position (full weight up to 2 m, fading to zero at 5 m, capped
  at ±10). Once per game hour, on the authority, a character in a pleasant spot (≥ 5) gets the moodlet
  "Hezky zařízený domov", one in a grim corner (≤ −4) gets "Ponurý, zanedbaný kout". Walls do not block appeal yet.
  With no purchased items nothing is evaluated, so older saves and tests stay bit-identical.
- Items in use (reserved by a character, or the target of a queued player command) cannot be sold or moved.

## Saving

- `GameSave` writes a `lot` section (items, budget, next uid, ledger; the runtime revision counter is not saved,
  so save → load → save is bit-identical).
- Validation happens before the household is discarded: the snapshot is type- and range-checked, and the expected
  smart-object list is computed from a dry-run restore (`LotGrid.plan_restore`).
- Items that no longer fit the current lot (for example a rebuilt house) are dropped and refunded, at most at the
  catalog price (an edited save cannot mint money).
- Saves without the section load as the default lot. Server world persistence (H4b) uses the same format.

## Multiplayer

- Only the authority (offline game, host or dedicated server) changes the lot. Clients send
  `_c2s_lot(kind, args)`; the server checks the sender (must be a player with a character – spectators cannot spend
  the household budget), a per-player rate limit (4 burst, 1 per second), the request shape and all value ranges
  (coordinates inside the grid), then calls the same `LotGrid` rules.
- After every change the server sends the public snapshot (items with price and purchase time, budget; no ledger,
  no player names) to all players; a newly joined player gets it right after the welcome.
- Clients sanitise the snapshot (types, ranges, catalog ids, positions inside the grid) and rebuild their nodes.
  Smart objects are ordered as default furniture followed by purchased items by ascending uid, so object indices in
  player commands match on server and clients.
- The budget is shared by the household. Personal wallets will come with the economy.

## Walls (B2, 22 Nov 2026)

Walls are part of `LotGrid` (save format v2). A wall is a segment along cell **edges**: its end points are
integer lattice points `0..gw × 0..gh` (0.25 m steps). Walls do not fill cells; collisions with items are
computed against the edge.

Rules (`check_wall`, reason codes in `REASON_TEXT`):

- axis-aligned, 0.5–20 m (2–80 cells) per segment, inside the lot, at most 128 walls per lot;
- no overlap, duplicate or crossing with another wall; corners and T-junctions are allowed
  (geometry is decided by `build_wall_validation.gd`, checked against each nearby wall);
- not through static surroundings (both neighbouring cells static: house walls, built-in counter,
  door corridors, the path to the street) → `blocked`;
- not through an item (default furniture, purchased items and rugs occupy both sides of the edge) → `overlap`;
- not across an item's access: neither the segment from the item centre to its use point nor the
  0.5 × 0.5 m access zone around the use point → `blocks_access`;
- **no sealing off:** a breadth-first search over cells starts at the lot boundary (the street side);
  door corridors and the path are walkable "keep-out" areas (not buildable, but walkable), and items you
  step into (shower, treadmill) are enterable. Every use point that was reachable before the wall must stay
  reachable → otherwise `seals_off`.

Items in turn must not straddle a wall (`blocked`) and their access must not pass through a wall
(`access_blocked`).

Money: 60 kr per 0.25 m (240 kr/m). Demolishing within 24 game hours refunds the full price (a mistake);
afterwards it refunds nothing – rubble has no resale value. A rewound clock counts as an old wall.

Saving: `walls` + `next_wid` in the lot section (v2). A v1 save loads as a lot without walls. On restore,
walls come first; a wall that no longer fits the environment is dropped and refunded at most at its list
price, then items that would straddle a kept wall are dropped and refunded (same cap as in B1). The
reachability check is skipped while restoring (walls were valid when built; it would slow loading).

Nodes: `main.gd` builds one `StaticBody3D` per wall (box collider on layer 1, plaster body with a darker
skirting board; the plaster gets subtle noise roughness/normal only in visual runs). Walls are 2.7 m high
and 0.12 m thick, extended by half the thickness so corners close. They are procedural on purpose (any
length); a Blender trim/material pass is planned with the B2 asset step.

UI: in the furnishing panel (B) press **T** or "Stavět zeď": drag along the grid (the longer direction wins),
release to build; the ghost shows length and price or the reason. Click a wall to select it, Delete demolishes it.

Multiplayer: `wall` / `unwall` go through the same `_c2s_lot` path as buy/sell (player with a character,
shared lot rate limit) plus a stricter wall bucket (2 requests, 0.5/s) because of the reachability search.
The public snapshot carries walls; clients re-validate types, bounds, lengths and geometry before rebuilding.

## Pathfinding around built walls (B3, 22 Nov 2026)

`scripts/world/lot_nav.gd` (`LotNav`) keeps the old movement unless a **player-built wall** crosses the straight
line from a character to its target (walls are inflated by `CLEAR` = 0.1 m for this test). Then:

1. Start and goal snap to the nearest walkable cell whose centre is visible from the point across walls
   (search radius 2 m; points outside the lot are projected onto the grid edge).
2. `LotPathfinder` finds the shortest 4-neighbour route on the same walk graph that the reachability check uses
   (walls block edges; house walls, counters and furniture block cells; door corridors and step-in items are
   walkable).
3. The route is smoothed forward: from an anchor the walker goes to the farthest cell centre it can see (no wall
   within `CLEAR`, every sample on a walkable cell). Each frame the farthest visible corner of the next six is used.
4. The route is cached per character and rebuilt only when the lot revision or the goal cell changes (a moving
   social target inside one cell does not replan). A character that ends up on a corner with nothing visible
   ahead replans once.

`SimAgent._walk` asks `LotNav` first and then applies the existing dining-table detour to the current leg. Modes:

- `direct` – unchanged straight walk;
- `route` – walk to the returned corner;
- `none` – the target is cut off by walls: the action is aborted, the character gets a short moodlet, says a line
  and does not pick that object again for 120 game minutes (`nav_blocked`, max 32 entries, not saved);
- `escape` – the character itself is enclosed with no connection to the street (old save or a bug): it may walk
  out through the wall once, with a "walled in" moodlet, so it can never soft-lock.

Rules added to the lot:

- **Buying or moving an item** runs `reach_check` on a copy of the lot after the normal placement check: a use point
  that was reachable from the street must stay reachable (`blocks_path`), and the new item's own use points must
  be reachable (`access_unreachable`). Rugs never block. The check runs only for the transaction, not for the
  ghost preview, so the preview can be green and the purchase still refused with a reason.
- **Building a wall** is refused with `traps_sim` when it would cut off a character that was reachable from the
  street (`LotGrid.wall_traps`, called by `main.lot_apply_action` with the positions of all characters).

Pathfinding runs only where characters are simulated (offline or on the server); clients see the result through
the replicated positions.

## Doors and windows (B4a, 23 Nov 2026)

An opening is an attribute of a built wall, not a separate wall piece: `{oid, wid, kind, at, built_at, paid}` in
`LotGrid.openings` (save format v3). `at` is the offset in 0.25 m cells from the wall's normalised start point.

| kind | width | price | passable | sill / head | appeal |
|---|---|---|---|---|---|
| `door` | 1.0 m | 420 | yes | 0 / 2.05 m | 0 |
| `window` | 1.0 m | 360 | no | 0.9 / 2.1 m | +1.5 |
| `window_wide` | 1.5 m | 540 | no | 0.6 / 2.2 m | +2.5 |

Rules (`check_opening`): the wall exists; at least one cell of solid wall at both ends (`opening_edge`) and between
two openings (`opening_overlap`); no other wall may end inside the opening, edges included (`opening_junction`), and a
new wall may not end inside an existing opening (`wall_at_opening`); a door needs two free cell rows on both sides —
no furniture and no static obstacle except walk-through corridors (`door_blocked`); at most 64 openings per lot.
Furniture may not later be placed in that door clearance (`blocks_door`); rugs may.

Doors are passable: their edges are left open when wall edges are stamped, so the reachability BFS, the cell
pathfinder and `LotNav` (which now works with the solid wall segments from `LotGrid.wall_segments`) all route through
them. Windows stay solid for walking. A room can therefore be closed completely as long as a door is fitted before the
last wall goes up. Removing a door is treated like building a wall: it is refused if it would cut a reachable access
point off from the street (`seals_off`, `LotGrid.door_close_seals`) or shut a character in (`door_traps`,
`LotGrid.opening_traps`, called by `main.lot_apply_action`). Demolishing a wall removes its openings. Refunds follow the
wall rule: full price within 24 game hours, nothing afterwards (and nothing when the clock was rewound).

Saving: v3 adds `next_oid` and `openings`; v2 saves load with no openings. On restore, openings are re-checked after
the walls and before the items: invalid openings are dropped and refunded at most at the list price, and an item
standing in a door's clearance is dropped rather than the door. The public snapshot carries `open` rows; clients
re-check types, wall membership, end clearance, spacing and junctions and reject the whole snapshot otherwise.

Visuals (`main._build_wall_with_openings`): a wall with openings is built from solid plaster pieces with skirting,
headers, sills, frames, a glass pane with a mullion, a window board and a door leaf on a hinge
(`scripts/world/lot_door.gd`) that swings open while a character is within 1.4 m. Collision covers the solid pieces,
headers, sills and whole windows; the door span has none. The frames and leaves are procedural primitives for now.

A bug found by the B4 tests was fixed at the same time: the reachability BFS used to seed every walkable border cell
as "connected to the street", so a room built against the lot edge could never be closed. Border cells are now seeded
only through a border edge that no wall blocks (`LotGrid._street_open`).

## Tests

- `tests/test_lot_nav.tscn` (85 checks): walking around a wall end (route length within 12 % of the ideal,
  0.1 m clearance, never crossing), furniture on the way, full barrier (`none`), walled-in character (`escape`),
  route cache and moving goals, determinism, performance (maze plan ≈ 26 ms, cached step ≈ 0.1 ms), purchase and
  move reachability, `wall_traps`, and a real `SimAgent` in the starter world.
- `tests/test_lot_doors.tscn` (147 checks): opening rules, navigation through doors (BFS edges, cell path, `LotNav`
  never crossing a solid segment, windows solid, closed rooms, door closing vs. `seals_off` and trapped characters,
  rooms against the lot edge), door clearance vs. items, wall demolition and refunds, save v3, v2 migration,
  16 malformed variants and restore drops, public snapshot fuzz, performance, world nodes and collision, the door leaf
  opening near a character, disk save/load, `door_traps` through the world, the Door/Window UI and real ENet authority.
- `tests/test_lot_walls.tscn` (128 checks): wall rules, items vs. walls, refunds, save v2 and v1 migration,
  snapshot fuzzing, performance, wall nodes on the starter lot, the wall tool UI and real ENet authority.

`tests/test_lot_buy.tscn` (111 checks): placement rules on the real starter lot, money and limits, resale, move,
appeal and moodlets, item quality during real sleep, performance (≈15 µs per placement check, ≈1 ms grid
rebuild), determinism, world integration, save round trip, old and corrupt saves, refund cap, 400-mutation snapshot
fuzz, forged network snapshots, real ENet server with two clients (authority, replication, late join, forged
requests, rate limit, index parity) and a headless buy-mode UI smoke test.

## Door locks (B4b, 24 November 2026)

Doors carry a lock (`LotGrid` format v4): `""` unlocked, `"*"` locked for everybody, or a character key (the
character's node name) – only that character can pass ("she locked herself in the bathroom"). Windows cannot be
locked. Locks cost nothing and are not written to the money ledger.

- **Per-character navigation.** `LotGrid.nav_viewer` selects whose point of view the door spans are computed from.
  `SimAgent._walk` sets it to its own key only for the duration of `LotNav.next_point` and resets it to `""`.
  For a character without the key, a locked door is a solid wall for the cell BFS, the pathfinder and the wall
  segments used for smoothing. Caches (wall segments, reachability) are keyed by a view key that collapses to the
  lock-free view whenever no lock applies to that character, so the common case shares one cache.
- **Building checks stay lock-free**, plus one extra check: building a wall or demolishing a door may not trap a
  character behind somebody else's lock (`traps_in_lock_views`, characters grouped by the set of locks that apply
  to them, one BFS pair per group).
- **Rules.** A lock may not trap a character without the key who can currently reach the street (`lock_traps`);
  locking for everybody may not cut off item use points (`lock_seals`). A personal lock *may* cut other people off
  from the bathroom or bedroom – that is the point (privacy, conflict). At most 16 locked doors per lot.
- **Consequences.** When a character cannot reach its target, `LotNav.lock_blocker` finds out whether a lock is the
  reason and whose. The character remembers the target as unreachable for two game hours (no endless banging),
  gets a mood penalty, records a "rejection" in social memory (interpreted through vigilance) and loses 2 points of
  relationship with the person who locked themselves in – at most once per 6 game hours per person. The person
  inside hears knocking if within 10 m. A character without a key who ends up inside a locked room (old save) uses
  the existing escape mode rather than being stuck.
- **Visuals.** `LotDoor` reads the lock from the lot on each poll: the leaf only opens for characters who may pass,
  and a small lamp by the handle shows the state (green unlocked, amber personal, red everybody).
- **UI.** In buy mode a selected door shows *Lock for me (L)*, *For everybody* (Shift+L) and *Unlock*.

AI characters do not lock doors on their own yet.

## Known limitations / next steps

- Purchased items use primitive geometry except the bed, sofa and fridge models; Blender assets for the other
  catalog styles are still to do (no render was made in this run).
- Floors, rooms, multiple storeys and buildable annex rooms.
- Walls do not shade appeal and windows add appeal regardless of daylight. The walk graph ends at the lot edge: a
  wall across the whole lot makes the other side unreachable instead of sending characters round by the street.
  Characters keep only 0.1 m from the wall axis, so a shoulder can visually touch a wall.
- Door frames, leaves and windows are procedural (Blender assets to do); AI does not lock doors by itself and there
  is no break-in or lock picking yet. Item placement
  treats a wall with a door as solid (a rug cannot run through a doorway). Floors/wallpapers and a cut-away camera.
- Credit, debt and personal wallets together with the economy; item wear, breakdowns and repairs.

## B4b-2: privacy behind doors and Blender door/window models (25 November 2026)

**Models.** The door leaf and the two window inserts are Blender assets (`tools/blender/openings_b4b.py`, Blender
library `lifesim-door-leaf`, `lifesim-window-1000`, `lifesim-window-1500`), exported as GLB to
`res://assets/models/door_leaf.glb`, `window_1000.glb` and `window_1500.glb`.

- Door leaf: oak stile-and-rail frame with two raised panels, lever handles on roses on both sides, a key
  escutcheon outside and a thumb turn inside, three hinges; 2,840 triangles. Hinge at x = 0, leaf toward +x
  (0.87 m), front face z = 0, back z = −0.04 m, height 1.978 m – the same envelope as the old procedural box, so
  `LotDoor` and its lock lamp are unchanged. The node keeps the name `Leaf`.
- Windows (1.0 × 1.2 m and 1.5 × 1.6 m): frame, mullion, two sashes with glazing beads, handles, an inner stone
  sill board and an outer tin sill; 2,164 triangles each. The glass is a separate mesh (`*_glass`) that gets the
  shared glass material and casts no shadow. The window still has one collision box over the whole opening.
- `main._opening_model` instantiates them through `AssetLibrary`; without the files (dedicated server, missing
  asset, `opening_models = false`) the old procedural boxes are built.
- Visual check: Cycles render of all three models in Blender, inspected before merging.

**Privacy locks.** `DoorPrivacy` (`scripts/sim/door_privacy.gd`, data in `HouseholdDynamics.privacy`, saved as
`dynamics.privacy` v1 with a strict snapshot check) and `PrivacyHooks` (`scripts/sim/privacy_hooks.gd`):

- An AI character locks the door of the room it is in when it starts showering, withdrawing into bed (`hide`) or
  sleeping in a bed / napping, using its personal lock. Only when `LotGrid.enclosing_door` finds a door that alone
  closes a small room around the character (at most `ROOM_MAX_CELLS` = 400 cells ≈ 25 m²; the smallest such room
  wins, so a bathroom door beats the flat's entrance; a room with two entrances has none). The lock goes through
  `lot_apply_action("lock")`, so `check_lock` still forbids shutting anyone else in, and clients receive the public
  lot snapshot.
- No automatic lock for a direct player command, for a character away at work, or for sleep while a romantic
  partner is at home (shared bedroom).
- The lock is released when the activity ends (including aborted actions), when the character leaves the lot or
  disappears, or after a safety limit (shower 90 min, withdrawal 4 h, sleep 12 h). If somebody else changed the
  lock in the meantime, the record is simply dropped – the automation never overrides a player's decision.
- `enclosing_door` runs a bounded flood fill per door (at most 401 cells) and caches results per lot revision and
  cell; about 15 ms with 30 doors on an uncached query.

**Knocking.** A character that runs into somebody's personal lock knocks (`SimAgent._locked_out` →
`main.privacy_knock`). The answer depends on why the door is locked: shower → "just a moment" (retry after 25 min,
no relationship cost); asleep → usually unheard, rarely woken up and grumpy; withdrawn into bed → opens with a
chance that grows with the relationship, loneliness and partnership (never for relationships ≤ −30); a manual
lock → AI never gives up the player's decision. Only a refusal costs the relationship (the existing B4b
consequences). One knock per pair per 30 minutes. In multiplayer, a player's character never answers by itself:
the owner gets a private HUD line and decides in buy mode. The locked character's HUD also shows who knocked.

## B4b-3: sulking behind locked doors and forcing doors (26 November 2026)

**Sulking.** An argument or insult between two characters is remembered by both for two hours
(`DoorPrivacy.note_conflict`, saved with the household). During that window the utility AI weights the coping
action *hide* by `1 + 2·urge`, where `urge = freshness × (0.4 + 0.6·anger/100)` (`PrivacyHooks.sulk_urge`). If the
character withdraws into a small room, the automatic privacy lock gets the reason `sulk` and remembers who the
argument was with (`from`). That person is let in only rarely (`sulk_open_chance`, at most 35 %, never at a
relationship of −30 or below); anyone else is answered as for a normal *wants to be alone* lock. The lock lasts while
the character stays in bed, with a three-hour safety limit.

**Forcing a door.** A locked door can be forced by a character standing within 1.8 m of it (not their own personal
lock, not while asleep). Players do it from buy mode (*Force (K)*); the server validates the request like any lot
action (one integer argument, strict rate limit, the actor is the player's own character). AI characters force a door
only after being refused, with anger of at least 60, a relationship of at most 20, scaled by impulsivity and capped
at 50 %, at most once per game day (`DoorPrivacy.force_chance`, rolled with the character's own RNG).

Consequences: the door is unlocked and marked broken. The lock owner and anyone inside lose relationship with the
actor (−18 / −10), feel fear and loss of safety, take stress and a mood penalty, and the pair gets an `insult` entry in
the household tension model (ColdWar). Witnesses within 10 m hear it (−3). The actor's anger drops slightly, but
shame is always added (and guilt if they cared about the victim) – forcing a door is never a clean way to vent.

**Broken doors.** A broken door cannot be locked (`door_broken`, unlocking is always allowed) and AI characters do
not use it for privacy. Repair costs 1,800 kr from the household budget (*Repair* in buy mode, logged as
`door_repair`). After one game day a locksmith repairs it automatically, but only if the household can pay – a poor
household lives with the broken door.

**Saving.** `dynamics.privacy` is now version 2 (`locks[].from`, `conflicts`, `broken` as an array of records). Version 1
saves migrate automatically; the migrated snapshot is validated again. Invalid or future snapshots are discarded whole.

**Known limitations.** The broken state lives only on the authority: clients do not see it (the *Repair* button stays
enabled and the server decides), and there is no broken-door visual yet. Ownership checks for forcing doors on other
households' lots will be needed once the city has more lots. Wall cut-away by the camera is still to do.

## Wall cutaway (B5a, 2 Dec 2026)

`WallCutaway` (`scripts/world/wall_cutaway.gd`) lowers walls that would hide the selected character or the
camera's focus point. It is client-side presentation only: collision, `LotGrid`, navigation, networking and
saves do not change, and every player picks their own mode (`GameSettings.wall_mode`: `cut`, `down`, `full`;
key **C**; *Settings → House walls*).

Rule for the `cut` mode, in plan view: the wall lies between the camera and the focus, the sight line crosses the
wall's line within 2.2 m of the wall segment (2.7 m while already lowered), and the wall hides at least 0.4 m of
floor behind it as seen from the camera. A lowered wall stays down for 0.35 s after the condition ends and moves at
7.5 m/s, so it does not flicker while a character walks.

Lowering does not touch the wall's own meshes beyond their shadow mode: each visible piece switches to
*shadows only* (so lighting inside the house does not change), and a clone of the same mesh, squashed from its
bottom edge to the cut height, is shown instead. Thick pieces get a dark cap on top. Pieces entirely above the
cut (headers, window glass) disappear. Door leaves keep their clones as children, so they still swing.

Registered walls: the house walls and back windows (`WorldBuilder.cutaway_walls`), the hinged door modules, and
every wall node built from `LotGrid` (re-registered when a door or window is added, dropped when demolished).
The house's front and right walls are now full height; with the eight-bed annex the right wall stays low as the
view into the annex corridor. Known limits: a long wall is lowered as a whole; no render inspection yet.

## Rooms, daylight and room atmosphere (B5b, 5 Dec 2026)

Before B5b, item appeal leaked through walls (a garden statue improved the mood in the bathroom) and the house had no notion of daylight. B5b adds rooms as regions, a daylight factor per region and an hourly effect on characters.

**Rooms (`LotGrid.rooms_layout()`, `room_at()`, `room_record()`).** The lot is segmented by built walls with *all* doors treated as closed (locks and the navigation viewer are ignored). A connected area that cannot reach the street is a room; everything else is `0` (outside / open space, which also covers the open-plan fixed house). Static cells (house walls, trees, the counter) do not let the fill through, walkable keepout corridors do, so a room built against the house wall stays closed. Each window is assigned to the rooms on both sides: a window to the outside counts its full glass area, a window into another room counts half (borrowed light). The result is cached; because `revision` also changes with money, a cheap signature of walls and openings is checked first and the flood fill (≈10 ms on 80 × 80 cells) only reruns when the structure changes.

**Regions (`scripts/world/room_atmosphere.gd`, pure functions).** `region_at(p, annex, lot, away)` returns `{key, kind, label, area, df}`: a built room (`room:<cell>`), the open-plan house (`house`; kitchen, living room, bedroom and front room share one region but keep their own labels), the bathroom, the annex rooms and corridor, `outside` or `away`.

**Daylight.** `DF = clamp(effective glass area / floor area / 0.12, 0, 1)`; 0.12 is roughly windows at one eighth of the floor area, a common guideline for well-lit living rooms. Fixed values: the house (two 1.8 × 1.2 m windows on ~100 m²) DF ≈ 0.36, the bathroom 0 (no window), the annex rooms ≈ 0.5 and the corridor ≈ 0.8 (low partitions let light in from above). `sun(hour)` is 0 before 6:00 and after 20:00 and peaks at 13:00; light in a region = `DF × sun`, outside = `sun`.

**Hourly effect (authority only, `main.room_atmosphere_hour`).**
- Appeal is counted only from sources that "see" the character's region (items by the region of their centre, windows by the regions on both sides) – walls now block it. Only when something was bought or built, as before.
- Awake in daylight (light ≥ 0.55): moodlet *Denní světlo* (+1.5) and a small reduction of depressive burden (0.0006 per hour, never below the baseline 0.05).
- Three or more daytime hours in the dark (light < 0.12, e.g. a windowless bathroom): moodlet *Celý den v šeru* (−1.5 to −3) and a small increase of burden (0.0004 per hour), stopped at the content-settings cap (`Depression._cap`). Characters in a depressive episode react 1.5× more in both directions – a seasonal pattern, not a punishment, and the way out (going outside, a brighter room) is always available.
- The dark streak belongs to one day: it resets at night; naps, sleep and time away from the lot do not count.
- Crowding: three or more people with less than 3 m² each, or two people with less than 1.5 m² each, give *Jsme tu namačkaní* (up to −3.5). Only enclosed regions, never outside.
- The effect is on by default in the real game and on dedicated servers (`room_light`); isolated headless tests keep it off unless they opt in, so calibrated household soaks are unchanged.

**UI.** In buy mode the ghost of an item shows where it will stand: room, floor area, how bright it is and its (wall-aware) appeal, e.g. `obývák (otevřený dům) · 100 m² · středně světlá · atmosféra +3`. `main.room_info(p)` also works on clients from the public lot snapshot; it is informational only and never sent to the server.

**Multiplayer.** Only the authority applies moodlets and burden; clients compute the same rooms from the replicated lot (tested: authority and `public_snapshot` give identical room maps). Nothing new is replicated or accepted from clients.

**Known limitations.** Walls built inside the fixed house are recognised as rooms only if they close a space; the house's own fixed windows are not editable. Artificial light (lamps) does not count as daylight. The dark-hours streak is not saved (it restarts after loading, at most delaying the moodlet). Window orientation (north/south) and season are not modelled.

Tests: `tests/test_room_atmosphere.tscn` (80 checks: sun and regions, hourly effect, crowding, rooms and windows, wall-aware appeal, authority/client determinism, save round-trip, cache on money changes, world integration, performance).


### Artificial light (B5c, 7 Dec 2026)

`scripts/world/room_lighting.gd` (pure, deterministic) gives every bought light fitting a luminous flux (lm), power draw (W), colour temperature (K) and a kind (`shade`, `bare` bulb, `cool` LED). The buy catalogue now has four fittings: a lamp with a bare 60 W bulb (150 kr, appeal −1), a table lamp (450 lm, 6 W), the warm floor lamp (1,100 lm, 13 W) and a cool 5,000 K LED floor lamp (2,400 lm, 22 W). The catalogue validator checks the ranges.

- **Illuminance** of a region = Σ lm × 0.55 / floor area, counting only fittings in the same region (walls block light the same way they block appeal). The fixed house and annex have ceiling lights with fixed values (house 120 lx, bathroom 200 lx, annex room 100 lx). These are rough game estimates, not a lighting simulation.
- **Switching**: fittings in a region are on when it is dusk or night (sun < 0.25) and at least one awake character on the lot is in that region. Sleeping characters and empty rooms leave the lights off. "Forgotten lights" are not modelled yet.
- **No power** (the household's energy bill led to a disconnection, `HouseholdBills.power_off`): nothing lights up, not even the house's ceiling lights.
- **Evening effect** (authority only, hourly, awake characters on the lot when the sun is below 0.35): two or more hours below 25 lx give *Večer potmě* (−1 to −1.5), or *Bez proudu – večer potmě* (−2 to −2.5) when the power is cut; a bare bulb dominating the light gives a mild *Holá žárovka* (−0.5); warm light from bought lamps in a sensible range (30–400 lx) gives *Útulné večerní světlo* (+1). The default house with its ceiling lights is neutral. Artificial light never replaces daylight and never touches depressive burden.
- **Running cost**: lit bought fittings add weighted usage to the energy bill (`note_usage("light")`, 0.15 weighted minutes per minute per 100 W). A bare 60 W bulb five hours a day costs about 95 kr a week, the LED floor lamp about 20 kr – cheap to buy, expensive to run.
- **Visuals**: `DayNight.apply_lamps()` lights each lamp only when its `lamp_on` meta is set and the household has power; the light colour comes from the colour temperature and its strength from the flux; a bare bulb is a glowing sphere without a shade.
- **UI**: `room_info` adds an evening line (`večer útulně (~67 lx)`, `večer potmě`, `večer bez proudu`) to the buy-mode room description.
- **Built rooms are indoors**: `LotGrid.check` now treats cells inside a room closed by built walls as indoors for `indoor` items (beds, fridges, lamps can finally go into a self-built room). Outdoor items may still be placed in built rooms, because built rooms have no roof (a walled yard is also a "room") and older saves keep their benches.

**Multiplayer.** The server decides which lamps are lit and whether the household has power and sends `NetSession._s2c_lamps(uids, power_off)` to clients when it changes and to a player who joins. Clients validate the packet strictly (types, at most 64 unique positive ids) and only change visuals. A power cut is visible to everyone on the lot, just as a dark house is in reality; the reason (debt) and amounts are not sent.

**Known limitations.** No light switches or forgotten lights; no outdoor lighting; no ceiling fittings for built rooms (lamps stand on the floor); lux values are rough estimates; the evening streak is not saved.

Tests: `tests/test_room_lighting.tscn` (94 checks).

### Floors and wall finishes (B5d, 9 Dec 2026)

`scripts/world/surface_finish.gd` (pure catalogue and functions) adds floors and wall finishes that are bought for a whole **region** – a self-built room, the open-plan house, the bathroom or an annex room (`RoomAtmosphere` regions). Five floors (worn linoleum, "oak" laminate, contract carpet, ceramic tiles, oak boards) and six wall finishes (white paint, warm ochre, dark blue, vinyl floral wallpaper, ceramic wall tiles, wood panelling).

- **Data (LotGrid v5).** A finish record is `{fid, surface, id, cx, cz, built_at, paid, damp}`; `cx, cz` is an anchor cell. The region is resolved from the anchor when needed (`RoomAtmosphere.region_base`). If a rebuild splits a room, the finish stays in the part with the anchor; if two rooms merge, the newest finish (highest `fid`) applies and older ones stay stored ("dormant") and apply again if the room is split again. A new finish replaces every finish of the same kind in its region. Limit 64 finishes per lot. Saves from v4 load with no finishes; anchors that are no longer valid are dropped and refunded at most at the catalogue maximum, so an edited save cannot mint money.
- **Price** = price per m² × area, computed only by the authority: floor area of the region; wall area = perimeter × 2.6 m minus window glass for built rooms (cached per building signature), fixed estimates for the house (92 m²), bathroom (27 m²) and annex. Full refund within 24 game hours (a mistake), nothing afterwards. Stripping a finish is free and returns the room to the original plaster or floor.
- **Appeal.** Each finish adds a flat appeal to its own region only (walls still block appeal from other rooms): oak boards +3, wood panelling +2, most others +1, linoleum and white paint 0.
- **Light.** Wall reflectance changes how much light a room gets from lamps (utilisation factor ≈ 0.30 + 0.36 ρ, normalised to the default plaster): dark blue walls give about 70 % of the lux, white paint slightly more. Daylight changes less (internally reflected component only). Without a wall finish nothing changes.
- **Damp and mould.** In a wet region (the bathroom, or a room with a bought shower) a finish takes on damp at its own rate (carpet fastest, wallpaper and laminate fast, paint slowly, tiles never); a window slows it (ventilation). Carpet in a windowless bathroom goes mouldy after about ten days. Mould (−4 appeal, moodlet *Plíseň a zatuchlina* −2 for awake people in the room, *Je tu cítit vlhko* −0.75 before that) does not go away on its own; the way out is to strip the finish (free) or replace it. Dry regions dry out slowly unless mould has already formed. A freshly redone room gives *Nově předělaný pokoj* (+1.5) for two days.
- **Visuals** (`scripts/world/finish_visual.gd`, presentation only): floor meshes built from the region's cells just above the original floor; overlays on the inner faces of built walls (doors keep only the lintel, windows the sill and lintel) and of the fixed house and bathroom walls (with the two back windows cut out). Overlays are registered with `WallCutaway`, so they are cut together with the walls. In visual runs the materials get deterministic procedural textures and normal maps (planks, boards, tiles, carpet, speckle, floral wallpaper); damp darkens the material and mould adds dark blotches. The annex walls get no overlay yet (low partitions).
- **UI.** Buy mode has a *Povrchy* tool (key F): pick a floor or wall finish, hover a room to see region, area, price and refund for the replaced finish, click to apply, Shift+click to strip. The room description in buy mode lists finishes, notes walls that swallow or brighten light, and shows damp or mould.

**Multiplayer.** Clients send only `["finish", surface, id, cx, cz]` or `["unfinish", fid]`; `NetSession` checks types, catalogue ids, grid bounds, that the player has a character, and applies the strict building rate limit. The server computes the region, area, price and replaced finishes. Finishes (including damp) are part of the public lot snapshot, validated strictly on clients; damp is computed only by the authority and a new snapshot is sent only when a finish changes band (dry / damp / mould).

**Known limitations.** Damp is driven by the presence of a shower, not by individual showers; no cleaning action yet (only stripping or replacing); floors do not change footstep noise or night-time friction yet; annex walls have no visual overlay; wall areas of fixed regions are estimates; no visual QA in a real window yet.

Tests: `tests/test_surface_finish.tscn` (117 checks).

## B5: Blender light fixtures (18 December 2026)

The four catalog lamps (`lamp_bare_bulb`, `lamp_table`, `lamp_floor`, `lamp_led_cool`) now use Blender models
(`assets/models/lamp_*.glb`, source `tools/blender/lamps_b5.py`, details in
[asset-pipeline.md](asset-pipeline.md#light-fixtures-b5-18-dec-2026)). Real sizes match the catalog heights and stay
inside the 0.5 × 0.5 m footprint; 1,848–2,316 triangles each.

- `LotFurnisher.build_item` instantiates the model; `_setup_lamp_model` makes per-lamp emissive copies of the
  `<model>_glow` materials (bulb, shade, diffuser) and places the `OmniLight3D` in the model's `LightSocket`.
- Lighting rules are unchanged: lamps light only in an occupied room after dusk, a power cut means darkness, lux,
  moodlets, energy use and multiplayer state come from `RoomLighting` as before. `DayNight` dims all glow materials
  of a lamp (meta `shade` may be an array).
- Fallback: without the GLB, with a failed load or with `AssetLibrary` disabled (dedicated server) the procedural
  lamp is built exactly as in B5c.
- The buy-mode placement ghost stays the generic footprint box used for every item.

Still open in B5: Blender models for the other catalog styles, switches and forgotten lights, ceiling lights of
built rooms; venue interiors (props exist, see [asset-pipeline.md](asset-pipeline.md#venue-props-18-dec-2026)).
