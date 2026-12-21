# Regional World Map & Spacious Strongholds Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Expand the zombie apocalypse simulator from an 88x60 single-town block into a 264x180 (4224x2880 px) multi-district regional map with spacious interiors (`>= 13x10`), seven stronghold types (including Transit Hub, Mega Supermarket, High-Walled Prison, and Remote Dairy Farm across a bridged river), local-biased AI pathing with goal caching, 0.20x camera zoom-out with landmark labels, and 1,000-population support.

**Architecture:** The world generator (`TownMap`) partitions a 264x180 grid into a west-shore city (NW prison fortress, central hospital/transit/police downtown, SW supermarket & residential blocks) separated from an east-shore rural farm district by a winding river crossed by two 4-tile-wide bridges. `BuildingZone` gains multi-orientation door vectors and safe `interior_tiles` lists so large buildings can place sparse non-blocking interior pillars/shelves without trapping agents, while `SurvivorFSM`/`ZombieFSM`/`AIScheduler` use local roaming, goal-tile path caching, and orientation-aware door helpers to keep 450–1,000 agents smooth in single-threaded Web export.

**Tech Stack:** Godot 4.8 (GDScript 2.0, `gl_compatibility`, `TileMapLayer`, `AStarGrid2D`, `Camera2D`), Python `fontTools` (`scripts/build_font_subset.py`), headless GDScript test runner (`tests/test_runner.tscn`).

**Spec:** [2026-12-21-regional-world-and-strongholds-design.md](file:///C:/Users/user/Desktop/SIM/docs/superpowers/specs/2026-12-21-regional-world-and-strongholds-design.md)

## Global Constraints

- Map dimensions: `264x180` tiles at `16x16` px (`4224x2880` px total).
- Minimum building dimensions: every `BuildingZone` outer `tile_rect` must be `>= 12x10` tiles (interior `>= 10x8` tiles); interior pillars/shelves must never block doorway access or render `interior_tiles` unreachable.
- Preserve existing `BuildingZone.BuildingType` (`HOSPITAL = 0`, `ARMORY = 1`, `HOUSE = 2`) and `SimConfigNode.SpawnMode` (`HOSPITAL = 0`, `RANDOM = 1`) integer values for backward compatibility.
- Maintain `gl_compatibility` Nearest-neighbor pixel rendering and single-threaded Web export compatibility; every Traditional Chinese string in `main/` and `modules/` must be covered by `assets/fonts/ui_tc.ttf` via `scripts/build_font_subset.py`.
- All existing and new tests in `tests/test_runner.tscn` must pass under `Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`.

## Review Focus

1. **Legacy 8-tile custom tileset passed to `TownMap.generate_town(seed, custom_128x16_tex)`:** Tile atlas lookup must safely wrap/clamp tile indices `8..15` against available atlas tiles so legacy tests or custom 8-tile textures never push Godot TileSet out-of-bounds errors.
2. **Non-south-facing doors (`door_outward != (0, 1)`):** Both `SurvivorFSM._flee_outdoors_away_from_threat` and `ZombieFSM._fallback_door_path` must step outside/inside along `door_outward` rather than hardcoding `+ Vector2i(0, 1)` or `+ Vector2(0, TILE_SIZE)`, preventing agents from walking into side/back walls when evacuating or attacking doors.
3. **Interior structural pillars/shelves blocking spawn or trapping agents:** `BuildingZone.random_interior_world_pos()` must sample only verified walkable `interior_tiles`, and `TownMap` must guarantee every interior floor tile is reachable from the door without cutting off rooms.
4. **Zombie path goal cache staleness across doors/breaches:** Goal-tile path caching in `ZombieFSM` must invalidate immediately when state changes, `path` is exhausted, or the target moves `> 2` tiles (Manhattan distance), so a zombie never keeps walking on a stale pre-breach or outdated chase path.
5. **Cross-river connectivity & headless `DebugOverlay` font rendering:** Both bridges must cleanly connect west-shore roads to east-shore roads across all tested seeds (`find_world_path` from hospital to farm succeeds), and `DebugOverlay` landmark label drawing must work safely even when `town_map` is null or outside a tree with a custom `Viewport` camera.

---

### Task 1: Expand Core Config & 16-Tile Pixel Tileset

**Files:**
- Modify: `modules/core/sim_config.gd`
- Modify: `modules/agents/pixel_art_generator.gd`
- Test: `tests/test_core.gd`
- Test: `tests/test_agents.gd`

**Interfaces:**
- Produces in `SimConfigNode` (`modules/core/sim_config.gd`):
  - `enum SpawnMode { HOSPITAL = 0, RANDOM = 1, TRANSIT_HUB = 2 }`
  - `const DEFAULT_INITIAL_POPULATION: int = 450`
  - `sanitize()` clamping `initial_population` to `[50, 1000]` and accepting `SpawnMode.TRANSIT_HUB`
- Produces in `PixelArtGenerator` (`modules/agents/pixel_art_generator.gd`):
  - `const TILE_COUNT: int = 16`
  - `static func create_town_tileset_texture() -> ImageTexture` (returns `256x16` RGBA8 texture with 16 tiles matching `TownMap` tile indices `0..15`)

- [ ] **Step 1: Update `tests/test_core.gd` and `tests/test_agents.gd` with failing assertions**

In `tests/test_core.gd`:
- Update default check: `runner.assert_eq(cfg.initial_population, 450, "default population is 450")` and reset check `runner.assert_eq(cfg.initial_population, 450, "reset restores population")`.
- Update upper clamp check: set `cfg.initial_population = 1500; cfg.initial_infected = 1200; cfg.sanitize()` and assert `cfg.initial_population == 1000` and `cfg.initial_infected == 1000`.
- Add `SpawnMode.TRANSIT_HUB` validity check: `cfg.patient_zero_spawn = SimConfigNode.SpawnMode.TRANSIT_HUB; cfg.sanitize(); runner.assert_eq(cfg.patient_zero_spawn, SimConfigNode.SpawnMode.TRANSIT_HUB, "sanitize preserves TRANSIT_HUB spawn mode")`.

In `tests/test_agents.gd`:
- Update atlas size check: `runner.assert_eq(tileset_tex.get_size(), Vector2(256, 16), "town tileset atlas is 256x16 (16 tiles of 16x16)")`.
- Add non-empty pixel check for tile indices `8..15`: verify every tile `0..15` has opaque pixels (`img.get_pixel(idx * 16 + 8, 8).a > 0.9`).

- [ ] **Step 2: Run tests to verify failure**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: FAIL on `default population is 450`, `population clamped to 1000`, `TRANSIT_HUB`, and `256x16`.

- [ ] **Step 3: Implement `SimConfigNode` updates in `modules/core/sim_config.gd`**

- Extend `enum SpawnMode { HOSPITAL = 0, RANDOM = 1, TRANSIT_HUB = 2 }`.
- Change `DEFAULT_INITIAL_POPULATION` to `450`.
- In `sanitize()`: clamp `initial_population = clampi(initial_population, 50, 1000)` and allow `SpawnMode.TRANSIT_HUB` alongside `HOSPITAL` and `RANDOM`.

- [ ] **Step 4: Implement 16-tile pixel art tileset in `modules/agents/pixel_art_generator.gd`**

- Change `TILE_COUNT` to `16`.
- Extend `_paint_town_tile(img, tile_idx, ox)` to paint indices `8..15` matching `TownMap.TILE_WATER` (deep blue water ripples), `TownMap.TILE_BRIDGE` (steel/stone deck + yellow/white lane markings + edge guardrails), `TownMap.TILE_SUPERMARKET_FLOOR` (bright clean checkerboard retail tiles), `TownMap.TILE_PRISON_WALL` (dark reinforced concrete wall with steel trim), `TownMap.TILE_PRISON_FLOOR` (cool dark concrete slabs), `TownMap.TILE_TRANSIT_FLOOR` (tiled concourse with platform safety stripe), `TownMap.TILE_FARM_FLOOR` (warm barn planks), and `TownMap.TILE_FARMLAND` (tilled soil & green crop rows).
- Note: Keep `TownMap.TILE_*` constants or mirror integer literals `8..15` matching Task 3 (`8=WATER, 9=BRIDGE, 10=SUPERMARKET_FLOOR, 11=PRISON_WALL, 12=PRISON_FLOOR, 13=TRANSIT_FLOOR, 14=FARM_FLOOR, 15=FARMLAND`) so Task 1 compiles cleanly even before Task 3 lands (use explicit integer match arms or `TownMap` constants after checking load order — since `TownMap` already exists, add the `TILE_*` constants to `TownMap` or match the integers cleanly; to avoid cross-task compile failure if Task 1 runs before Task 3, define the integer tile constants on `PixelArtGenerator` or add the `TILE_*` constants to `TownMap` in Task 3 and match `8..15` or `TownMap.TILE_*` cleanly — using `8, 9, 10, 11, 12, 13, 14, 15` with comments in `_paint_town_tile` guarantees Task 1 runs standalone!).

- [ ] **Step 5: Run tests to verify pass and commit**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: PASS (all suites pass; `test_world.gd` unchanged so far).

```bash
git add modules/core/sim_config.gd modules/agents/pixel_art_generator.gd tests/test_core.gd tests/test_agents.gd
git commit -m "feat(core,agents): expand population cap to 1000, add transit hub spawn, and paint 16-tile regional tileset"
```

---

### Task 2: Extend `BuildingZone` for Stronghold Types, Multi-Orientation Doors & Safe Interior Tiles

**Files:**
- Modify: `modules/world/building_zone.gd`
- Test: `tests/test_world.gd`

**Interfaces:**
- Produces in `BuildingZone` (`modules/world/building_zone.gd`):
  - `enum BuildingType { HOSPITAL = 0, ARMORY = 1, HOUSE = 2, TRANSIT_HUB = 3, SUPERMARKET = 4, PRISON = 5, FARM = 6 }`
  - `var door_outward: Vector2i = Vector2i(0, 1)`
  - `var interior_tiles: Array[Vector2i] = []`
  - `func get_outside_door_tile() -> Vector2i`
  - `func get_outside_door_world_pos(tile_size: int = 16) -> Vector2`
  - `func get_inside_door_world_pos(tile_size: int = 16) -> Vector2`
  - `func can_replenish_ammo() -> bool`
  - `func is_major_landmark() -> bool`
  - `func random_interior_world_pos(rng: RandomNumberGenerator, tile_size: int = 16) -> Vector2` (samples `interior_tiles` if non-empty, otherwise falls back to `tile_rect` inset)

- [ ] **Step 1: Add failing `BuildingZone` tests in `tests/test_world.gd`**

Add assertions to `tests/test_world.gd` verifying:
- `BuildingZone.BuildingType` has `TRANSIT_HUB = 3`, `SUPERMARKET = 4`, `PRISON = 5`, `FARM = 6`.
- A `BuildingZone` with `door_tile = Vector2i(10, 20)` and `door_outward = Vector2i(-1, 0)` (west-facing door) returns `get_outside_door_tile() == Vector2i(9, 20)`, `get_outside_door_world_pos(16) == Vector2(152.0, 328.0)`, and `get_inside_door_world_pos(16) == Vector2(184.0, 328.0)`.
- `can_replenish_ammo()` is `true` for `ARMORY` and `PRISON`, and `false` for `HOUSE`, `HOSPITAL`, `TRANSIT_HUB`, `SUPERMARKET`, `FARM`.
- `is_major_landmark()` is `false` for `HOUSE` and `true` for all 6 stronghold types.
- When `interior_tiles` is populated with `[Vector2i(12, 12)]`, `random_interior_world_pos(rng, 16)` returns `Vector2(200.0, 200.0)`.

- [ ] **Step 2: Run tests to verify failure**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: FAIL because new enum values, `door_outward`, `interior_tiles`, and helper methods do not exist yet.

- [ ] **Step 3: Implement `BuildingZone` extensions in `modules/world/building_zone.gd`**

Implement the enum values, properties, and methods listed in Interfaces:
- `get_outside_door_tile() -> Vector2i`: returns `door_tile + door_outward`.
- `get_outside_door_world_pos(tile_size: int = 16) -> Vector2`: center of `get_outside_door_tile()`.
- `get_inside_door_world_pos(tile_size: int = 16) -> Vector2`: center of `door_tile - door_outward`.
- `can_replenish_ammo() -> bool`: `building_type == BuildingType.ARMORY or building_type == BuildingType.PRISON`.
- `is_major_landmark() -> bool`: `building_type != BuildingType.HOUSE`.
- Update `random_interior_world_pos(rng, tile_size)`: if `not interior_tiles.is_empty()`, pick a random element from `interior_tiles` and return its world center `(Vector2(tile) + Vector2(0.5, 0.5)) * float(tile_size)`.

- [ ] **Step 4: Run tests to verify pass and commit**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: PASS.

```bash
git add modules/world/building_zone.gd tests/test_world.gd
git commit -m "feat(world): extend BuildingZone with stronghold types, door orientations, and interior tile sampling"
```

---

### Task 3: Build 264x180 Regional World Generator (`TownMap`)

**Files:**
- Modify: `modules/world/town_map.gd`
- Test: `tests/test_world.gd`

**Interfaces:**
- Consumes: `BuildingZone` extensions from Task 2, `PixelArtGenerator.create_town_tileset_texture()` 16-tile atlas from Task 1.
- Produces in `TownMap` (`modules/world/town_map.gd`):
  - `const MAP_WIDTH_TILES: int = 264`
  - `const MAP_HEIGHT_TILES: int = 180`
  - `const TILE_WATER: int = 8` through `const TILE_FARMLAND: int = 15`
  - `var landmarks: Array[Dictionary] = []` (entries `{ "name": String, "pos": Vector2, "kind": StringName }`)
  - `func generate_town(seed_value: int, tileset_texture: Texture2D = null) -> void`
  - `func random_nearby_walkable_pos(origin_world: Vector2, max_radius_px: float, rng: RandomNumberGenerator) -> Vector2`
  - Safe tile-atlas mapping when `tileset_texture` has fewer than 16 tiles (e.g. legacy 128x16 8-tile test texture).

- [ ] **Step 1: Update & expand `tests/test_world.gd` with failing tests for the 264x180 regional layout**

Update `tests/test_world.gd`:
- Update `_verify_all_buildings`:
  - Replace hardcoded `b.door_world_pos + Vector2(0, 16)` with `b.get_outside_door_world_pos(TownMap.TILE_SIZE)` so non-south doors are tested accurately.
  - Assert every building has `b.tile_rect.size.x >= 12 and b.tile_rect.size.y >= 10` (no cramped huts).
  - Assert `not b.interior_tiles.is_empty()` and every `b.interior_tiles` coordinate is non-solid for both `human_astar` and `zombie_astar`, and `b_inside` returned by `random_interior_world_pos()` is walkable in `nav_grid` and inside `b.world_rect`.
- Update `shelter` outside-door check (`outside := shelter.get_outside_door_world_pos(TownMap.TILE_SIZE)`).
- Replace `orphan_town.buildings.size() == 16` check with `orphan_town.buildings.size() >= 24` and assert `orphan_town.tile_layer.tile_set.get_source(0)` handles the `128x16` legacy 8-tile `custom_tex` without pushing errors.
- Add regional stronghold & river/bridge tests across seeds `[1, 2, 3, 4, 5, 20261221]`:
  - `TownMap.MAP_WIDTH_TILES == 264` and `TownMap.MAP_HEIGHT_TILES == 180`.
  - Exactly 1 `HOSPITAL`, `>= 2` `ARMORY`, 1 `TRANSIT_HUB`, 1 `SUPERMARKET`, 1 `PRISON`, 1 `FARM`, and `>= 18` `HOUSE`.
  - River connectivity: path from `HOSPITAL` outside door to `FARM` outside door succeeds (`find_world_path(...).size() >= 2`) across all tested seeds.
  - `town.landmarks` contains at least the 7 major strongholds + 2 bridges (`北側大橋`, `南側大橋`).
  - `random_nearby_walkable_pos(hospital_outside, 512.0, rng)` returns a walkable tile within `512.0 + 16.0` px of `hospital_outside`.

- [ ] **Step 2: Run tests to verify failure**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: FAIL on 264x180 dimensions, new building types, building minimum sizes, and `random_nearby_walkable_pos`.

- [ ] **Step 3: Implement the 264x180 regional generator in `modules/world/town_map.gd`**

Key details to implement cleanly:
1. **Map & tile constants**: `MAP_WIDTH_TILES = 264`, `MAP_HEIGHT_TILES = 180`, `TILE_WATER = 8`, `TILE_BRIDGE = 9`, `TILE_SUPERMARKET_FLOOR = 10`, `TILE_PRISON_WALL = 11`, `TILE_PRISON_FLOOR = 12`, `TILE_TRANSIT_FLOOR = 13`, `TILE_FARM_FLOOR = 14`, `TILE_FARMLAND = 15`.
2. **Legacy 8-tile texture safety**: In `_setup_tileset(tex)`, compute `_atlas_tile_count = maxi(1, int(tex.get_width() / TILE_SIZE))` (with `_atlas_cols = _atlas_tile_count`). Register `mini(16, _atlas_tile_count)` tiles in `TileSetAtlasSource`. In `_atlas_coords(tile_index)`, map indices `>= _atlas_tile_count` to an existing fallback index (`WATER->GRASS`, `BRIDGE->ROAD`, `PRISON_WALL->WALL`, `SUPERMARKET_FLOOR/TRANSIT_FLOOR->HOSPITAL_FLOOR`, `PRISON_FLOOR->ARMORY_FLOOR`, `FARM_FLOOR->HOUSE_FLOOR`, `FARMLAND->GRASS`) before computing coords.
3. **West-shore city street grid & 5x4 blocks (`x = 1..191`)**:
   - West-shore horizontal roads (4-tile main arteries + 2-tile secondary streets):
     - `y = 2..3` (perimeter road)
     - `y = 46..49` (North Main Artery -> connects across North Bridge!)
     - `y = 88..90` (Central Midtown Street)
     - `y = 128..131` (South Main Artery -> connects across South Bridge!)
     - `y = 175..176` (South perimeter road)
   - West-shore vertical roads:
     - `x = 2..3` (West perimeter road)
     - `x = 40..42`
     - `x = 78..81` (West Main Avenue)
     - `x = 118..121` (Downtown Avenue)
     - `x = 156..158`
     - `x = 188..190` (Riverside Drive)
   - This creates 5x4 = 20 spacious blocks (widths ~34–38 tiles, heights ~36–43 tiles!), each easily fitting large strongholds (`32x22` prison, `30x20` supermarket, `26x18` hospital, `24x14` transit hub, `20x14` armories) or 1–2 spacious apartment/house buildings (`13x10` to `18x14` tiles) with clean street margins.
4. **Winding River & Dual Bridges (`x ≈ 194..206`)**:
   - For each `y in 1..MAP_HEIGHT_TILES - 2`, compute `river_center_x(y) = 200 + roundi(sin(float(y) * 0.055 + phase) * 3.5)` using a seed-derived `phase`.
   - Paint `river_center - 2 .. river_center + 3` (6 tiles wide) as `TILE_WATER` (`nav_grid.set_wall(tile, true)`).
   - Along the two main arteries (`y = 46..49` for **北側大橋**, `y = 128..131` for **南側大橋**), carve `TILE_BRIDGE` (`nav_grid.set_road(tile)`) from `x = 188` to `x = 216`, guaranteeing a seamless 4-tile-wide bridge deck across the river at any phase!
5. **East-shore Rural District (`x = 210..262`)**:
   - Paint a north-south rural road (`x = 215..216`, `y = 24..156`) connecting both bridge landings, plus short spur roads extending east toward the farm and rural houses.
   - Place **偏遠農場** (`FARM`, `26x18`) in either the NE or SE east-shore quadrant (selected by `rng`) surrounded by a lush `TILE_FARMLAND` patch (walkable open terrain, weight `1.0`), and place 3–4 spacious rural farmhouses (`HOUSE`, `14x11`–`16x12`) in the remaining east-shore zones, connected via spur road or open grass/farmland.
6. **Landmark Placement in West City Blocks**:
   - `(col=0, row=0)`: **高牆監獄** (`PRISON`, `32x22`, `door_hp=780`, `max_occupants=60`, `TILE_PRISON_WALL` border, `TILE_PRISON_FLOOR` interior).
   - `(col=1 or 2, row=1)`: **中央醫院** (`HOSPITAL`, `26x18`, `door_hp=320`, `max_occupants=55`).
   - `(adjacent downtown col=2 or 1, row=1)`: **公車總站** (`TRANSIT_HUB`, `24x14`, `door_hp=200`, `max_occupants=45`).
   - `(col=1, row=2)` or `(col=3, row=0)`: **市區警局** (`ARMORY`, `20x14`, `door_hp=360`, `max_occupants=28`) and **南區軍械庫** (`ARMORY`, `20x14`, `door_hp=360`, `max_occupants=28`).
   - `(col=1 or 0, row=2 or 3)`: **大型量販超市** (`SUPERMARKET`, `30x20`, `door_hp=420`, `max_occupants=65`).
   - Remaining west-shore blocks: place 1–2 spacious `HOUSE` buildings (`13x10`–`18x14`, `door_hp=160..220`, `max_occupants=16..26`) per block with non-overlapping rects and doors facing the nearest adjacent road (`door_outward` = `(0, 1)`, `(0, -1)`, `(-1, 0)`, or `(1, 0)`).
7. **Interior Pillars/Shelves & `interior_tiles`**:
   - For buildings with `rect.size.x >= 16 and rect.size.y >= 16`, place sparse `1x1` interior pillars/shelves (every 5 tiles inside `[position + (3,3) .. end - (4,4)]`, never within 2 tiles of `door_tile - door_outward`) marked solid in `nav_grid` (`TILE_WALL` or `TILE_PRISON_WALL`).
   - Collect all non-solid interior floor tiles inside `rect` into `zone.interior_tiles` (and verify reachability from `zone.door_tile - zone.door_outward` via BFS over interior tiles).
8. **Landmarks & `random_nearby_walkable_pos`**:
   - Populate `landmarks` with every `is_major_landmark()` building (at `world_rect.position + Vector2(world_rect.size.x * 0.5, -10.0)`) plus `北側大橋` and `南側大橋`.
   - Implement `random_nearby_walkable_pos(origin_world, max_radius_px, rng)`: sample up to 16 random candidate tiles within `max_radius_px / TILE_SIZE` of `nav_grid.world_to_tile(origin_world)`, returning the first tile that is not solid in `zombie_astar` and not inside any building's `world_rect` (i.e. outdoor road/grass/farmland/bridge); fallback to `random_road_or_open_pos(rng)`.

- [ ] **Step 4: Run tests to verify pass and commit**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: PASS (note: check `test_ai.gd` if its hardcoded `road_y` / `408, 468, 628` test coordinates happened to hit a wall in the new 264x180 layout — if `test_ai.gd` fails only due to coordinate shift, fix it in Task 4 or keep a note; wait: let's check what is at `y = 28` in the new map: `(col=0..4)` at `y=28` is inside row 0 blocks, not a road! We will update `test_ai.gd` in Task 4 right away or keep `test_ai.gd` updated cleanly). Let's check: Task 3 runs `test_world.gd` and all suites, and Task 4 updates `test_ai.gd` + AI.

```bash
git add modules/world/town_map.gd tests/test_world.gd
git commit -m "feat(world): generate 264x180 regional map with river, bridges, and spacious strongholds"
```

---

### Task 4: Multi-Orientation Door AI, Goal-Tile Path Caching & Regional Sound Ranges

**Files:**
- Modify: `modules/agents/agent.gd`
- Modify: `modules/ai/ai_scheduler.gd`
- Modify: `modules/ai/survivor_fsm.gd`
- Modify: `modules/ai/zombie_fsm.gd`
- Modify: `modules/sound/sound_manager.gd`
- Test: `tests/test_sound.gd`
- Test: `tests/test_ai.gd`

**Interfaces:**
- Consumes: `BuildingZone.get_outside_door_tile()`, `get_outside_door_world_pos()`, `get_inside_door_world_pos()`, `can_replenish_ammo()`, and `TownMap.random_nearby_walkable_pos()` from Tasks 2–3.
- Produces:
  - `Agent` (`modules/agents/agent.gd`): `var cached_goal_tile: Vector2i = Vector2i(-1, -1)` and `var cached_goal_state: StringName = &""` (cleared in `setup()`).
  - `SoundManager.PRESETS` (`modules/sound/sound_manager.gd`): `gunshot` `460.0`, `breach` `220.0`, `scream` `220.0`, `footsteps` `100.0`.
  - `AIScheduler._tick_armory_reload`: reloads inside both `ARMORY` and `PRISON` (`building.can_replenish_ammo()`).
  - `ZombieFSM` goal-tile path cache: reuses existing path when `cached_goal_state` matches and `abs(new_goal_tile.x - cached_goal_tile.x) + abs(new_goal_tile.y - cached_goal_tile.y) <= 2` while `path_index < path.size()`.

- [ ] **Step 1: Update `tests/test_sound.gd` and `tests/test_ai.gd` with failing assertions**

In `tests/test_sound.gd`:
- Update preset radius assertions to `footsteps == 100.0`, `gunshot == 460.0`, `scaled_breach == 330.0` (`220.0 * 1.5`), and update distance checks (`Vector2(900, 100)` at `600px` from `Vector2(300, 100)`: heard by `1.7x` stalker [`460*1.7=782`], unheard by `1.0x` normal [`460`]; `Vector2(-300, 0)` heard by scaled breach [`330`]).

In `tests/test_ai.gd`:
- Derive `road_y` dynamically from a horizontal road on the 264x180 map (e.g., `town.nav_grid.tile_to_world(Vector2i(90, 47)).y`, `shooter` at `town.nav_grid.tile_to_world(Vector2i(90, 47))`, `near_z` `+60px` east, `far_z` `+240px` east — outside `72px` sight, inside `460px` gunshot).
- Replace hardcoded `door_world_pos + Vector2(0, 14)` / `+ Vector2(0, 16)` / `+ Vector2(0, 20)` with `building.get_outside_door_world_pos(TownMap.TILE_SIZE)` (and `- Vector2(building.door_outward) * 2.0` where testing closer approach) so tests work for any door orientation.
- Add test: `PRISON` replenishes armed survivor ammo (`prison.enter(shooter)` + `sched.step_simulation(0.5, 1.0, ctx)` increases `ammo`).
- Add test: Non-south door evacuation (`BuildingZone` with `door_outward = Vector2i(-1, 0)`): `SurvivorFSM._flee_outdoors_away_from_threat` paths to `get_outside_door_tile()` (`door_tile + Vector2i(-1, 0)`), not `door_tile + Vector2i(0, 1)`.
- Add test: Zombie path goal-tile cache: when `CHASE_PREY` runs twice with prey moved by `1` tile (`<= 2` Manhattan), `agent.path` keeps the cached waypoints without resetting `path_index`; when prey moves `4` tiles (`> 2` Manhattan), `cached_goal_tile` updates and `path_index` resets to `0`.

- [ ] **Step 2: Run tests to verify failure**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: FAIL on updated sound radii, prison reload, non-south door test, and path goal caching.

- [ ] **Step 3: Implement updates in `sound_manager.gd`, `agent.gd`, `ai_scheduler.gd`, `survivor_fsm.gd`, and `zombie_fsm.gd`**

- `modules/sound/sound_manager.gd`: Update `PRESETS` radii to `gunshot: 460.0`, `breach: 220.0`, `scream: 220.0`, `footsteps: 100.0`.
- `modules/agents/agent.gd`: Add `cached_goal_tile: Vector2i = Vector2i(-1, -1)` and `cached_goal_state: StringName = &""`, reset both in `setup()` and `tick_conversion()`.
- `modules/ai/ai_scheduler.gd`: In `_tick_armory_reload`, replace `building.building_type != BuildingZone.BuildingType.ARMORY` with `not building.can_replenish_ammo()`.
- `modules/ai/survivor_fsm.gd`:
  - Replace `active_building.building_type == BuildingZone.BuildingType.ARMORY` with `active_building.can_replenish_ammo()`.
  - In `_flee_outdoors_away_from_threat`, replace `inside_building.door_tile + Vector2i(0, 1)` with `inside_building.get_outside_door_tile()`.
  - In `_pick_wander_path`, replace full-map `town.random_road_or_open_pos(r)` with local-biased `town.random_nearby_walkable_pos(agent.position, 512.0 if r.randf() < 0.85 else 1100.0, r)`.
- `modules/ai/zombie_fsm.gd`:
  - In `_fallback_door_path`, use `b.get_outside_door_world_pos(TownMap.TILE_SIZE)` and `b.get_inside_door_world_pos(TownMap.TILE_SIZE)` instead of hardcoded `+ Vector2(0, TILE_SIZE)` / `- Vector2(0, TILE_SIZE)`.
  - In `_path_to` and `_path_to_sound`, add a shared helper `_path_to_cached(agent, target_pos, town, state_tag)`: if `town != null and town.nav_grid != null`, compute `goal_tile = town.nav_grid.world_to_tile(target_pos)`. If `agent.cached_goal_state == state_tag` and `not agent.path.is_empty()` and `agent.path_index < agent.path.size()` and `absi(goal_tile.x - agent.cached_goal_tile.x) + absi(goal_tile.y - agent.cached_goal_tile.y) <= 2`, return early (keep cached path). Otherwise compute path, update `agent.cached_goal_tile = goal_tile` and `agent.cached_goal_state = state_tag`. Clear `cached_goal_state` when switching to `BITE_INFECT`, `ATTACK_DOOR`, or `ROAM`.
  - In `ROAM`, use `town.random_nearby_walkable_pos(agent.position, 512.0 if r.randf() < 0.85 else 1100.0, r)`.

- [ ] **Step 4: Run tests to verify pass and commit**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: PASS.

```bash
git add modules/sound/sound_manager.gd modules/agents/agent.gd modules/ai/ai_scheduler.gd modules/ai/survivor_fsm.gd modules/ai/zombie_fsm.gd tests/test_sound.gd tests/test_ai.gd
git commit -m "feat(ai,sound): support multi-orientation doors, prison reload, local roaming, and path goal caching"
```

---

### Task 5: Wide-Area Camera, Landmark Labels, UI Controls, Regional Spawning & Embedded Font Sync

**Files:**
- Modify: `modules/camera/observer_camera.gd`
- Modify: `modules/camera/debug_overlay.gd`
- Modify: `modules/ui/param_drawer.gd`
- Modify: `main/main_simulation.gd`
- Modify: `scripts/build_font_subset.py` (add any missing explicit TC characters if needed and re-run to regenerate `assets/fonts/ui_tc.ttf`)
- Test: `tests/test_camera.gd`
- Test: `tests/test_ui.gd`
- Test: `tests/test_integration.gd`

**Interfaces:**
- Consumes: `TownMap.landmarks`, `TownMap.MAP_WIDTH_TILES`, `TownMap.MAP_HEIGHT_TILES`, `BuildingZone.BuildingType.*`, `BuildingZone.get_outside_door_world_pos()`, `SimConfigNode.SpawnMode.TRANSIT_HUB`.
- Produces:
  - `ObserverCamera` (`modules/camera/observer_camera.gd`): `MIN_ZOOM = 0.20`, `PAN_SPEED = 720.0`, default `world_bounds = Rect2(0.0, 0.0, 4224.0, 2880.0)`.
  - `DebugOverlay` (`modules/camera/debug_overlay.gd`): draws landmark nameplates for `town_map.landmarks` when `show_overlay == true`, scaling cleanly inversely with active camera zoom.
  - `ParamDrawer` (`modules/ui/param_drawer.gd`): population slider `50.0 .. 1000.0` (step `10.0`), spawn options `[HOSPITAL ("中央醫院"), RANDOM ("隨機地點"), TRANSIT_HUB ("公車總站")]`.
  - `MainSimulation` (`main/main_simulation.gd`): initial camera zoom `0.34`, outbreak start at `HOSPITAL` / `TRANSIT_HUB` / `RANDOM`, balanced regional population distribution across downtown, commercial supermarket, high-walled prison, armories, and east-shore dairy farm & rural houses.

- [ ] **Step 1: Update `tests/test_camera.gd`, `tests/test_ui.gd`, and `tests/test_integration.gd` with failing tests**

In `tests/test_camera.gd`:
- Update `world_bounds` test rect to `Rect2(0.0, 0.0, 4224.0, 2880.0)` and assert `is_equal_approx(ObserverCamera.MIN_ZOOM, 0.20)`.
- Ensure `DebugOverlay` draws landmarks cleanly (`overlay.town_map = town; overlay.show_overlay = true; await frame`) and handles `overlay.town_map == null` without errors.

In `tests/test_ui.gd`:
- Update `runner.assert_eq(SimConfig.initial_population, 1000, "TopBarHUD reset sanitizes SimConfig")` (when tested with `9999`).
- Verify `ParamDrawer` population slider max is `1000.0`, can set `SimConfig.initial_population = 750`, and `_spawn_option` supports selecting `TRANSIT_HUB` (item id `2`), updating `SimConfig.patient_zero_spawn == SimConfigNode.SpawnMode.TRANSIT_HUB`, and `sync_from_config()` selects `TRANSIT_HUB` back when set on `SimConfig`.
- Extend `required_ui_sample` with all new stronghold & bridge characters: `"中央醫院公車總站市區警局南區軍械庫大型量販超市高牆監獄偏遠農場北側大橋南側大橋隨機地點"`.

In `tests/test_integration.gd`:
- Verify default `MainSimulation` initial camera zoom is `0.34` and `camera.world_bounds == Rect2(0, 0, 4224, 2880)`.
- Verify `SpawnMode.TRANSIT_HUB` places initial infected inside/near `BuildingZone.BuildingType.TRANSIT_HUB`.
- Verify east-shore `FARM` / rural zone receives initial human survivors when `initial_population = 200` across default seed.

- [ ] **Step 2: Run tests to verify failure**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: FAIL on `MIN_ZOOM == 0.20`, `1000` UI cap, `TRANSIT_HUB` option, missing font glyphs (if any), and `0.34` initial zoom.

- [ ] **Step 3: Update `observer_camera.gd`, `debug_overlay.gd`, `param_drawer.gd`, and `main_simulation.gd`**

- `modules/camera/observer_camera.gd`: Set `MIN_ZOOM = 0.20`, `PAN_SPEED = 720.0`, `world_bounds = Rect2(0.0, 0.0, 4224.0, 2880.0)`.
- `modules/camera/debug_overlay.gd`: Cache `ResourceLoader.load(UIThemeBuilder.FONT_PATH) as Font` (fallback `ThemeDB.fallback_font`). In `_draw()`, when `show_overlay` and `town_map != null`, draw `_draw_landmarks()`: for each landmark dict in `town_map.landmarks`, compute inverse zoom scale `inv_scale = clampf(1.0 / cam_zoom, 0.65, 3.2)` from `get_viewport().get_camera_2d()` (defaulting to `1.0` if null), draw a compact dark semi-transparent pill box + crisp Traditional Chinese label using `draw_set_transform(pos, 0.0, Vector2(inv_scale, inv_scale))` and reset transform to `Transform2D.IDENTITY` afterward.
- `modules/ui/param_drawer.gd`:
  - Population slider range: `_add_slider_row("初始人口", 50.0, 1000.0, 10.0, _on_pop_changed)`.
  - `_spawn_option` items: `"中央醫院"` (`SimConfigNode.SpawnMode.HOSPITAL`), `"隨機地點"` (`SimConfigNode.SpawnMode.RANDOM`), `"公車總站"` (`SimConfigNode.SpawnMode.TRANSIT_HUB`).
  - In `sync_from_config()`, loop over `_spawn_option.item_count` to select the item whose `get_item_id(i) == cfg.patient_zero_spawn`.
- `main/main_simulation.gd`:
  - In `_build_subtree()`, set `camera.set_zoom_level(0.34)`.
  - In `start_new_simulation()`, log exact outbreak location (`中央醫院` / `公車總站` / `隨機街區`).
  - In `_spawn_initial_population(cfg)`:
    - Handle `SpawnMode.TRANSIT_HUB` (spawn inside `TRANSIT_HUB` building), `SpawnMode.HOSPITAL` (spawn inside `HOSPITAL`), and `SpawnMode.RANDOM`.
    - Distribute armed survivors across `ARMORY`, `PRISON`, `TRANSIT_HUB`/`SUPERMARKET` vicinity, and open roads.
    - Distribute civilians across `HOSPITAL`, `TRANSIT_HUB`, `SUPERMARKET`, `FARM` + east-shore rural houses (~12% on east shore so the remote farm starts inhabited), west-shore `HOUSE` buildings, and open roads.
    - Replace `armory.door_world_pos + Vector2(0, TILE_SIZE)` street check with `armory.get_outside_door_world_pos(TownMap.TILE_SIZE)` + slight random horizontal/perpendicular offset clamped by `nav_grid.clamp_to_walkable`.

- [ ] **Step 4: Regenerate embedded font subset (`assets/fonts/ui_tc.ttf`)**

Update `EXPLICIT_TC_CHARS` in `scripts/build_font_subset.py` if needed (it already scans `main/` and `modules/`, and adding explicit stronghold strings keeps it documented), then run:
Run: `python scripts/build_font_subset.py`
Expected: `Generated .../assets/fonts/ui_tc.ttf (... KB, ... requested codepoints, 0 missing)`

- [ ] **Step 5: Run full test suite & commit**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: `Results: <N> passed, 0 failed`

```bash
git add modules/camera/observer_camera.gd modules/camera/debug_overlay.gd modules/ui/param_drawer.gd main/main_simulation.gd scripts/build_font_subset.py assets/fonts/ui_tc.ttf tests/test_camera.gd tests/test_ui.gd tests/test_integration.gd
git commit -m "feat(camera,ui,main): add 0.20x zoom, landmark labels, 1000-pop slider, and regional spawning"
```

---

### Task 6: Runtime Performance & Visual Smoke Verification

**Files:**
- No new source files; verify `main_simulation.tscn` startup and high-population/high-speed stepping under headless Godot + optional Web export sanity check.

- [ ] **Step 1: Run headless full test suite**

Run: `.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . res://tests/test_runner.tscn`
Expected: `0 failed` with zero `ERROR:` / `SCRIPT ERROR:` lines in console output.

- [ ] **Step 2: Run 10-second 450-agent 10x speed benchmark via headless script**

Run a quick one-liner via `--headless --script` or inline Godot check that instantiates `main_simulation.tscn` at default `450` agents and steps `60` frames at `10x` speed, printing elapsed wall-clock ms and confirming no runtime errors and smooth frame budget.
