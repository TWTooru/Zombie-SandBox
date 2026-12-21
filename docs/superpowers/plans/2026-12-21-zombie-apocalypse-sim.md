# 2D 像素殭屍末日觀察模擬器 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 以 Godot 4（GDScript）打造一款可在瀏覽器即開即跑、具 2D 像素小人視覺、聲音引怪機制、100～1,000 天殭屍進化與即時圖表調參面板的純觀察殭屍末日群體模擬器。

**Architecture:** 全專案依職責拆分為 8 個低耦合模組（`core`, `world`, `sound`, `agents`, `ai`, `timeline`, `camera`, `ui`），透過 `SimConfig` 與 `SimEvents` 兩個 Autoload 解耦通訊。場上 50～500 名像素小人以輕量 `Node2D` 搭配 `SpatialGrid`（`64x64` px 空間雜湊）與 `AIScheduler`（6 組分幀排程 + `AStarGrid2D` 路徑快取）運作，不依賴重度剛體物理，確保單執行緒 `gl_compatibility` Web 匯出在 10x 高倍速下依然流暢。

**Tech Stack:** Godot 4.8 (`gl_compatibility` renderer, GDScript 2.0, Nearest pixel filtering, single-threaded HTML5/WebAssembly export), Python 3.13 (`fontTools` for lightweight Traditional Chinese UI font subsetting & `check_godot_project.py` static verification).

**Spec:** `docs/superpowers/specs/2026-12-21-zombie-apocalypse-sim-design.md`

## Global Constraints

- **Engine & Renderer:** Godot 4.8 (`C:\Users\user\Downloads\Godot_v4.8-stable_win64.exe.zip` 解壓至 `.tools/godot/`，使用 `Godot_v4.8-stable_win64_console.exe --headless` 執行匯入與測試)；`project.godot` 必須設定 `renderer/rendering_method="gl_compatibility"` 與 `textures/canvas_textures/default_texture_filter=0`（Nearest 像素銳利過濾）。
- **Web Export Compatibility:** `export_presets.cfg` 的 `"Web"` 預設必須設定 `variant/thread_support=false`（免 COOP/COEP `SharedArrayBuffer` 標頭）；執行期禁止寫入 `res://`；UI 必須內嵌繁體中文字型檔（`res://assets/fonts/ui_tc.ttf`），不可依賴系統字型。
- **Autoload vs `class_name` Rule:** `project.godot` 註冊兩個 Autoload：`SimConfig` (`res://modules/core/sim_config.gd`) 與 `SimEvents` (`res://modules/core/sim_events.gd`)；腳本內 `class_name` 必須命名為 `SimConfigNode` 與 `SimEventsBus`，避免 Godot 4 `Class hides an autoload singleton` 編譯錯誤。
- **Population & Timing Pins:** 人口滑桿範圍 `50..500`（預設 `250`），初始感染數 `1..10`（預設 `1`），武裝比例 `0.0..0.5`（預設 `0.15`）；`1x` 倍速下現實 `1.0` 秒 = 模擬 `1.0` 小時（`24.0` 秒 = `1` 天，開局時間 `Day 1, 02:00`）；倍速選項 `0.0` (暫停), `1.0`, `2.0`, `5.0`, `10.0`。
- **Visual & Anti-Goal Rules:** 角色必須以 `16x16` 2D 像素小人圖集呈現（平民、武裝者、普通殭屍、狂奔種 `RUNNER`、追蹤種 `STALKER`、重甲種 `BRUTE` `1.25x`），禁止以純幾何圓點替代；所有據點攻防與崩潰皆由規則湧現，禁止寫死劇本事件。

## Review Focus

1. **暫停狀態與極端開局參數 (`sim_speed == 0.0` 或 `initial_infected > initial_population`)**：`sim_speed == 0.0` 時時鐘推進量必為 `0.0` 且不發送任何小時/天數訊號、小人完全靜止，但鏡頭縮放平移仍可操作；`SimConfig.sanitize()` 必須將 `initial_population` 夾在 `[50, 500]` 且將 `initial_infected` 夾在 `[1, initial_population]`。（由 Task 1 `test_config_clamps_invalid_bounds` 與 Task 6 `test_paused_clock_emits_no_ticks` 驗證）
2. **10x 高倍速大時間步長穿牆或跳過進化天數 (`real_delta * sim_speed` 跨越多小時/多天)**：單幀跨越多個模擬小時或跨日時，時鐘必須逐小時遞增並依序觸發每個跨過的 `hour_passed`、`day_passed` 與 Day 15/45/100 進化門檻；小人單步位移必須分段限制在 `<= 8.0` px 並經 `NavigationGrid.clamp_to_walkable` 校驗，防止高速穿過未破門建築或外牆。（由 Task 2 `test_closed_door_blocks_zombie_clamp` 與 Task 6 `test_large_delta_does_not_skip_days_or_evolutions` 驗證）
3. **目標於半途死亡、釋放或已轉化為殭屍 (`!is_instance_valid` 或 `role == ZOMBIE`)**：當被追擊的人類已轉化為殭屍或節點被釋放時，殭屍與武裝者 AI 必須立即放棄該目標、不拋出 Freed Instance 錯誤，且 `ObserverCamera` 跟隨目標失效時自動解除鎖定。（由 Task 5 `test_zombie_drops_target_after_conversion` 與 Task 7 `test_camera_unlocks_when_followed_agent_freed` 驗證）
4. **中途重開一局殘留上一局狀態 (`simulation_reset_requested`)**：按下重開時，`SoundManager`、`SpatialGrid`、`AIScheduler`、`EvolutionManager` 已解鎖階段與 `PopulationChart` 歷史點必須完全清空，避免新一局 Day 1 的殭屍去追上一局殘留的槍聲或直接變成 Day 100 重甲巨屍。（由 Task 3 `test_sound_reset_clears_active_waves` 與 Task 9 `test_reset_clears_all_subsystems_cleanly` 驗證）
5. **武裝者彈藥耗盡與無限彈藥切換 (`ammo == 0` vs `infinite_ammo`)**：當 `ammo == 0` 且 `infinite_ammo == false` 時，武裝者不得再開出無傷害卻會引怪的空包槍聲，必須轉入 `FLEE_TO_SHELTER`（若躲入完好的 `ARMORY` 可隨時間補彈）；一旦即時開啟 `infinite_ammo == true` 則可立即恢復射擊且彈藥不扣成負數。（由 Task 5 `test_armed_ammo_depletion_flee_and_armory_reload` 驗證）

---

## File Structure

- `.gitignore` — 忽略 `.godot/`, `.tools/`, `build/`。
- `project.godot` — Godot 4.8 專案設定（`gl_compatibility`、Nearest 貼圖過濾、視窗 `1280x720`、Autoload `SimConfig` 與 `SimEvents`、主場景 `res://main/main_simulation.tscn`）。
- `export_presets.cfg` — Web (HTML5) 單執行緒匯出預設檔。
- `modules/core/sim_config.gd` (`SimConfigNode`) — 集中存放所有開局與即時參數、邊界校驗 `sanitize()` 與重設預設值。
- `modules/core/sim_events.gd` (`SimEventsBus`) — 全域強型別訊號匯流排。
- `modules/world/spatial_grid.gd` (`SpatialGrid`) — `64x64` px 空間雜湊表，提供高速半徑與陣營過濾查詢。
- `modules/world/building_zone.gd` (`BuildingZone`) — 建築資料與門防禦邏輯（醫院、警局/槍店、民宅，含容納上限與破門判定）。
- `modules/world/navigation_grid.gd` (`NavigationGrid`) — 封裝 `AStarGrid2D`，處理道路權重、牆體阻擋與門開關對人類/殭屍的不同通行性。
- `modules/world/town_map.gd` (`TownMap`) — 建立城鎮 `TileMapLayer`、依 `map_seed` 生成連通街區與建築清單，提供出生點與最近避難所查詢。
- `modules/sound/sound_manager.gd` (`SoundManager`) — 管理槍聲、破門/慘叫、腳步聲的生成、衰減與最強可聽音源查詢。
- `modules/sound/sound_wave_renderer.gd` (`SoundWaveRenderer`) — 繪製像素風擴散音波圓環。
- `modules/agents/pixel_art_generator.gd` (`PixelArtGenerator`) — 程序化產生 `16x16` Nearest 像素角色圖集（四類角色與變種雙幀行走圖）與城鎮地形圖集。
- `modules/agents/agent_stats.gd` (`AgentStats`) — 個體屬性（`Role`, `Mutation`, 四維天賦 `fitness/nerve/skill/trust`, `hp`, `ammo`, 轉化計時與移動速度公式）。
- `modules/agents/agent_visual.gd` (`AgentVisual`) — 渲染像素小人、步伐跳動、槍口閃光彈道線、受擊閃白與轉化閃爍。
- `modules/agents/agent.gd` (`Agent`) — 場上小人 `Node2D` 實體，整合 `AgentStats`、`AgentVisual`、路徑點佇列與受傷/感染/轉化生命週期。
- `modules/ai/survivor_fsm.gd` (`SurvivorFSM`) — 倖存者決策（漫遊結伴、驚嚇尖叫逃往建築、室內躲藏與警局補彈、武裝拉打射擊）。
- `modules/ai/zombie_fsm.gd` (`ZombieFSM`) — 殭屍決策（漫遊、聽聲聚集、短距目視追擊、撞門、近戰咬傷感染）。
- `modules/ai/ai_scheduler.gd` (`AIScheduler`) — 6 Bucket 分幀決策排程器與分段防穿牆平滑位移。
- `modules/timeline/simulation_clock.gd` (`SimulationClock`) — 模擬時鐘、倍速控制、逐時訊號推進、里程碑與結局判定。
- `modules/timeline/day_night_cycle.gd` (`DayNightCycle`) — `CanvasModulate` 日夜色調切換與夜間視野/速度修正係數。
- `modules/timeline/evolution_manager.gd` (`EvolutionManager`) — Day 15 / 45 / 100+ 三階段變種解鎖與每百日長期體質強化。
- `modules/camera/observer_camera.gd` (`ObserverCamera`) — 滾輪縮放、滑鼠/鍵盤平移與安全點擊跟隨鏡頭。
- `modules/camera/debug_overlay.gd` (`DebugOverlay`) — 選取小人高亮圈、尋路路徑線與受損建築門血條繪製。
- `scripts/build_font_subset.py` & `assets/fonts/ui_tc.ttf` — 產出內嵌繁體中文 UI 所需字集之輕量 `.ttf` 字型。
- `modules/ui/ui_theme_builder.gd` (`UIThemeBuilder`) — 載入內嵌繁中字型並建立深色半透明觀察者 `Theme`。
- `modules/ui/top_bar_hud.gd` (`TopBarHUD`) — 頂部時間、日夜、人口計數、倍速按鈕、重開按鈕與結局橫幅。
- `modules/ui/param_drawer.gd` (`ParamDrawer`) — 左側可收合開局與即時參數滑桿抽屜。
- `modules/ui/population_chart.gd` (`PopulationChart`) — `Control._draw()` 雙色即時人口折線圖。
- `modules/ui/inspector_and_log.gd` (`InspectorAndLog`) — 右側個體觀察卡與滾動重大事件日誌。
- `main/main_simulation.gd` & `main/main_simulation.tscn` — 主模擬場景組裝、人口生成、左鍵點選小人與完整重開流程。
- `tests/test_runner.tscn`, `tests/test_runner.gd`, `tests/test_*.gd` — Headless 自動化測試套件（回傳真實 exit code `0` / `1`）。

---

### Task 1: Project Scaffolding, Headless Test Runner & Module 0 (`SimConfig` & `SimEvents`)

**Files:**
- Create: `.gitignore`
- Create: `project.godot`
- Create: `modules/core/sim_config.gd`
- Create: `modules/core/sim_events.gd`
- Create: `tests/test_runner.tscn`
- Create: `tests/test_runner.gd`
- Create: `tests/test_core.gd`

**Interfaces:**
- Produces:
  - Autoload `SimConfig` (`class_name SimConfigNode extends Node`):
    - `enum SpawnMode { HOSPITAL = 0, RANDOM = 1 }`
    - Startup vars: `initial_population: int = 250`, `initial_infected: int = 1`, `armed_ratio: float = 0.15`, `patient_zero_spawn: int = SpawnMode.HOSPITAL`, `map_seed: int = 20261221`
    - Live vars: `sim_speed: float = 1.0`, `infection_chance: float = 0.85`, `noise_multiplier: float = 1.0`, `weapon_accuracy_multiplier: float = 1.0`, `zombie_speed_multiplier: float = 1.0`, `evolution_rate: float = 1.0`, `infinite_ammo: bool = false`, `show_sound_waves: bool = true`, `show_debug_overlay: bool = true`
    - Methods: `sanitize() -> void`, `reset_to_defaults() -> void`
  - Autoload `SimEvents` (`class_name SimEventsBus extends Node`):
    - Signals: `simulation_reset_requested()`, `speed_changed(multiplier: float)`, `sound_emitted(world_pos: Vector2, radius: float, intensity: float, kind: StringName)`, `agent_spawned(agent: Node2D)`, `agent_infected(agent: Node2D)`, `agent_died(agent: Node2D, cause: StringName)`, `agent_converted(agent: Node2D, mutation: int)`, `building_breached(building_id: int, building_name: String)`, `hour_passed(day: int, hour: int)`, `day_passed(day: int)`, `evolution_triggered(tier: int, mutation_name: String, description: String)`, `agent_selected(agent: Node2D)`, `camera_follow_requested(agent: Node2D)`, `simulation_ended(outcome: StringName, summary: String)`

- [ ] **Step 1: Initialize Git, extract Godot 4.8 headless binary, and create project/test skeleton with failing `test_core.gd`**

Run in PowerShell to set up `.tools/godot` and git:
```powershell
git init
Expand-Archive -Path "C:\Users\user\Downloads\Godot_v4.8-stable_win64.exe.zip" -DestinationPath ".tools/godot" -Force
```
Create `.gitignore` (`.godot/`, `.tools/`, `build/`), `project.godot` (`config_version=5`, `renderer/rendering_method="gl_compatibility"`, `default_texture_filter=0`, viewport `1280x720`, `[autoload]` registering `SimConfig="*res://modules/core/sim_config.gd"` and `SimEvents="*res://modules/core/sim_events.gd"`), placeholder empty `modules/core/sim_config.gd` (`extends Node`) and `modules/core/sim_events.gd` (`extends Node`), `tests/test_runner.tscn` + `tests/test_runner.gd` (iterates registered suite scripts, counts `passed`/`failed`, guards runtime errors via `-> bool`, prints `Results: %d passed, %d failed`, calls `get_tree().quit(1 if failed > 0 else 0)`), and `tests/test_core.gd`:
```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var cfg := SimConfigNode.new()
	runner.assert_eq(cfg.initial_population, 250, "default population is 250")
	runner.assert_eq(cfg.initial_infected, 1, "default patient zero is 1")
	cfg.initial_population = 999
	cfg.initial_infected = 600
	cfg.armed_ratio = 0.9
	cfg.infection_chance = -0.5
	cfg.sanitize()
	runner.assert_eq(cfg.initial_population, 500, "population clamped to 500")
	runner.assert_eq(cfg.initial_infected, 500, "infected clamped to population")
	runner.assert_eq(cfg.armed_ratio, 0.5, "armed_ratio clamped to 0.5")
	runner.assert_eq(cfg.infection_chance, 0.0, "infection_chance clamped to 0.0")

	var received: Array = []
	SimEvents.speed_changed.connect(func(mult: float) -> void: received.append(mult), CONNECT_ONE_SHOT)
	SimEvents.speed_changed.emit(5.0)
	runner.assert_eq(received.size(), 1, "SimEvents autoload emits speed_changed")
	cfg.free()
	return true
```

- [ ] **Step 2: Run headless test runner to verify it fails**

Run:
```powershell
& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . --import
& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn
```
Expected: FAIL (non-zero exit code or compile error because `SimConfigNode` / signals are not implemented yet).

- [ ] **Step 3: Implement `SimConfigNode` in `modules/core/sim_config.gd` and `SimEventsBus` in `modules/core/sim_events.gd`**

Implement all properties, signals, `reset_to_defaults()`, and `sanitize()` (`initial_population` clamped `50..500`, `initial_infected` clamped `1..initial_population`, `armed_ratio` clamped `0.0..0.5`, `infection_chance` clamped `0.0..1.0`, multipliers clamped `0.1..5.0`, `sim_speed` clamped `0.0..10.0`).

- [ ] **Step 4: Run headless test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: `Results: 6 passed, 0 failed` with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add .gitignore project.godot modules/core tests
git commit -m "feat(core): scaffold Godot 4 project, headless test runner, SimConfig and SimEvents"
```

---

### Task 2: Module 1 — World Map, Buildings, `NavigationGrid` & `SpatialGrid`

**Files:**
- Create: `modules/world/spatial_grid.gd`
- Create: `modules/world/building_zone.gd`
- Create: `modules/world/navigation_grid.gd`
- Create: `modules/world/town_map.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_world.gd`

**Interfaces:**
- Consumes: `SimConfigNode.SpawnMode`, `SimEvents.building_breached`
- Produces:
  - `class_name SpatialGrid extends RefCounted`:
    - `func _init(cell_size_px: float = 64.0) -> void`
    - `func insert(agent: Node2D, world_pos: Vector2) -> void`
    - `func move(agent: Node2D, new_world_pos: Vector2) -> void`
    - `func remove(agent: Node2D) -> void`
    - `func clear() -> void`
    - `func query_radius(world_pos: Vector2, radius: float, role_filter: int = -1) -> Array[Node2D]` (checks `is_instance_valid(a)` and, if `role_filter >= 0`, `a.get("stats").role == role_filter`)
  - `class_name BuildingZone extends RefCounted`:
    - `enum BuildingType { HOSPITAL = 0, ARMORY = 1, HOUSE = 2 }`
    - Fields: `building_id: int`, `building_name: String`, `building_type: int`, `tile_rect: Rect2i`, `world_rect: Rect2`, `door_tile: Vector2i`, `door_world_pos: Vector2`, `door_hp: float`, `max_door_hp: float`, `max_occupants: int`, `occupants: Array[Node2D]`
    - Methods: `is_breached() -> bool`, `can_enter() -> bool`, `enter(agent: Node2D) -> bool`, `leave(agent: Node2D) -> void`, `damage_door(amount: float) -> bool`, `random_interior_world_pos(rng: RandomNumberGenerator, tile_size: int = 16) -> Vector2`
  - `class_name NavigationGrid extends RefCounted`:
    - `func setup(width_tiles: int, height_tiles: int, tile_size_px: int = 16) -> void`
    - `func set_wall(tile: Vector2i, solid: bool) -> void`
    - `func set_road(tile: Vector2i) -> void`
    - `func set_door(tile: Vector2i, locked: bool) -> void` (maintains two `AStarGrid2D` instances: `human_astar` where doors are walkable weight `1.2`, and `zombie_astar` where locked doors are solid until unlocked/breached!)
    - `func world_to_tile(world_pos: Vector2) -> Vector2i` / `func tile_to_world(tile: Vector2i) -> Vector2`
    - `func find_world_path(from_world: Vector2, to_world: Vector2, is_zombie: bool) -> PackedVector2Array`
    - `func clamp_to_walkable(target_world: Vector2, prev_world: Vector2, is_zombie: bool) -> Vector2`
  - `class_name TownMap extends Node2D`:
    - Constants: `MAP_WIDTH_TILES = 88`, `MAP_HEIGHT_TILES = 60`, `TILE_SIZE = 16` (`1408x960` px)
    - Properties: `buildings: Array[BuildingZone]`, `nav_grid: NavigationGrid`, `tile_layer: TileMapLayer`
    - Methods: `generate_town(seed_value: int, tileset_texture: Texture2D = null) -> void`, `get_nearest_shelter(world_pos: Vector2) -> BuildingZone`, `get_buildings_by_type(btype: int) -> Array[BuildingZone]`, `damage_building_door(building: BuildingZone, amount: float) -> bool`, `random_road_or_open_pos(rng: RandomNumberGenerator) -> Vector2`

- [ ] **Step 1: Write the failing test in `tests/test_world.gd` and register it in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var grid := SpatialGrid.new(64.0)
	var a := Node2D.new()
	var b := Node2D.new()
	grid.insert(a, Vector2(30, 30))
	grid.insert(b, Vector2(300, 300))
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0).size(), 1, "spatial grid finds nearby only")
	grid.move(b, Vector2(45, 45))
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0).size(), 2, "spatial grid updates after move")

	var town := TownMap.new()
	town.generate_town(20261221)
	runner.assert_eq(town.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL).size(), 1, "town has 1 hospital")
	runner.assert_true(town.get_buildings_by_type(BuildingZone.BuildingType.ARMORY).size() >= 2, "town has >=2 armories")
	runner.assert_true(town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE).size() >= 10, "town has >=10 houses")

	var shelter := town.get_nearest_shelter(Vector2(200, 200))
	var outside := shelter.door_world_pos + Vector2(0, 16)
	var inside := shelter.random_interior_world_pos(RandomNumberGenerator.new())
	var human_path := town.nav_grid.find_world_path(outside, inside, false)
	var zombie_path := town.nav_grid.find_world_path(outside, inside, true)
	runner.assert_true(human_path.size() >= 2, "human can path through closed door into shelter")
	runner.assert_eq(zombie_path.size(), 0, "zombie blocked from pathing inside locked door")

	var clamped := town.nav_grid.clamp_to_walkable(shelter.door_world_pos, outside, true)
	runner.assert_eq(clamped, outside, "closed door blocks zombie clamp_to_walkable tunneling")

	var just_breached := town.damage_building_door(shelter, shelter.max_door_hp + 10.0)
	runner.assert_true(just_breached, "door breaches when damaged past max_door_hp")
	runner.assert_true(town.nav_grid.find_world_path(outside, inside, true).size() >= 2, "zombie paths inside after breach")

	a.free()
	b.free()
	town.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`SpatialGrid` / `TownMap` undefined).

- [ ] **Step 3: Implement `SpatialGrid`, `BuildingZone`, `NavigationGrid`, and `TownMap`**

- `NavigationGrid`: dual `AStarGrid2D` (`DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES`), road weight `0.75`, open ground `1.0`; `set_door(tile, locked)` sets `zombie_astar.set_point_solid(tile, locked)` while `human_astar` keeps `tile` non-solid. `clamp_to_walkable` clamps to map pixel bounds `[8, width*16-8] x [8, height*16-8]` and returns `prev_world` if `target_world` lands on a solid tile for that `is_zombie` role.
- `TownMap.generate_town`: builds an `88x60` tile town with outer perimeter walls, an avenue/street grid, 1 `HOSPITAL` (`max_door_hp = 220.0`, `max_occupants = 30`), 2 `ARMORY` buildings (`max_door_hp = 260.0`, `max_occupants = 16`), and 12–14 `HOUSE` shelters (`max_door_hp = 120.0`, `max_occupants = 10`), each enclosed by walls except a 1-tile `door_tile` facing a road. `damage_building_door` unlocks `door_tile` in `nav_grid` and emits `SimEvents.building_breached` on breach.

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add modules/world tests/test_world.gd tests/test_runner.gd
git commit -m "feat(world): add SpatialGrid, BuildingZone, dual-AStar NavigationGrid, and TownMap"
```

---

### Task 3: Module 2 — Sound Propagation & Wave Visualization (`SoundManager` & `SoundWaveRenderer`)

**Files:**
- Create: `modules/sound/sound_manager.gd`
- Create: `modules/sound/sound_wave_renderer.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_sound.gd`

**Interfaces:**
- Consumes: `SimEvents.sound_emitted`
- Produces:
  - `class_name SoundManager extends Node`:
    - Presets:
      - `&"gunshot"`: `base_radius = 320.0`, `intensity = 1.0`, `duration = 2.5`
      - `&"breach"`: `base_radius = 160.0`, `intensity = 0.7`, `duration = 2.0`
      - `&"scream"`: `base_radius = 160.0`, `intensity = 0.6`, `duration = 1.8`
      - `&"footsteps"`: `base_radius = 80.0`, `intensity = 0.3`, `duration = 1.4`
    - Methods:
      - `func emit_noise(world_pos: Vector2, kind: StringName, noise_mult: float = 1.0) -> Dictionary` (adds active sound entry, emits `SimEvents.sound_emitted`)
      - `func tick(sim_seconds_delta: float) -> void` (advances `elapsed`, removes entries where `elapsed >= duration`)
      - `func get_strongest_audible_sound(listener_pos: Vector2, hearing_mult: float = 1.0) -> Dictionary` (checks `dist <= sound.radius * hearing_mult`, scores by `intensity * (1.0 - elapsed / duration) * (1.0 - dist / max_dist)`, returns `{}` or `{"pos": Vector2, "score": float, "kind": StringName}`)
      - `func get_active_sounds() -> Array[Dictionary]`
      - `func clear() -> void`
  - `class_name SoundWaveRenderer extends Node2D`:
    - Properties: `sound_manager: SoundManager`, `enabled: bool = true`
    - Draws expanding ring `draw_arc` per active sound (`gunshot` orange-yellow `Color(1.0, 0.65, 0.15, alpha)`, `breach`/`scream` crimson `Color(0.95, 0.25, 0.25, alpha)`, `footsteps` pale white `Color(0.9, 0.9, 0.9, alpha * 0.5)`).

- [ ] **Step 1: Write the failing test in `tests/test_sound.gd` and register in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var sm := SoundManager.new()
	sm.emit_noise(Vector2(100, 100), &"footsteps", 1.0)
	sm.emit_noise(Vector2(300, 100), &"gunshot", 1.0)

	var heard := sm.get_strongest_audible_sound(Vector2(130, 100), 1.0)
	runner.assert_eq(heard.get("kind"), &"gunshot", "gunshot at 170px outweighs footsteps at 30px")

	var stalker_heard := sm.get_strongest_audible_sound(Vector2(800, 100), 1.7)
	runner.assert_eq(stalker_heard.get("kind"), &"gunshot", "1.7x stalker hearing reaches 500px gunshot")
	var normal_unheard := sm.get_strongest_audible_sound(Vector2(800, 100), 1.0)
	runner.assert_true(normal_unheard.is_empty(), "1.0x hearing ignores out-of-range 500px gunshot")

	sm.tick(3.0)
	runner.assert_eq(sm.get_active_sounds().size(), 0, "sounds decay and expire after duration")

	sm.emit_noise(Vector2(50, 50), &"gunshot", 1.0)
	sm.clear()
	runner.assert_eq(sm.get_active_sounds().size(), 0, "sound reset clears active waves immediately")
	sm.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`SoundManager` undefined).

- [ ] **Step 3: Implement `SoundManager` and `SoundWaveRenderer`**

Implement `modules/sound/sound_manager.gd` and `modules/sound/sound_wave_renderer.gd` matching the exact presets, scoring formula, and ring colors.

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add modules/sound tests/test_sound.gd tests/test_runner.gd
git commit -m "feat(sound): implement SoundManager propagation/decay and SoundWaveRenderer"
```

---

### Task 4: Module 3 — Pixel Art Generator, Agent Stats & Agent Entity

**Files:**
- Create: `modules/agents/pixel_art_generator.gd`
- Create: `modules/agents/agent_stats.gd`
- Create: `modules/agents/agent_visual.gd`
- Create: `modules/agents/agent.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_agents.gd`

**Interfaces:**
- Consumes: `SimEvents.agent_infected`, `SimEvents.agent_died`, `SimEvents.agent_converted`
- Produces:
  - `class_name PixelArtGenerator extends RefCounted`:
    - `static func get_character_frames(role: int, mutation: int) -> Array[ImageTexture]` (cached `16x16` pixel-art 2-frame walk cycle textures: distinct head, eyes, torso, legs, weapon pixel silhouette for `ARMED`, distinct zombie palettes for `NORMAL` gray-green, `RUNNER` crimson-lean, `STALKER` violet glowing eyes, `BRUTE` dark-red broad shoulders)
    - `static func create_town_tileset_texture() -> ImageTexture` (`16x16` pixel tiles for grass, asphalt road with lane dots, brick wall, hospital floor, armory floor, house wood floor, wooden door, broken door rubble)
  - `class_name AgentStats extends RefCounted`:
    - `enum Role { CIVILIAN = 0, ARMED = 1, ZOMBIE = 2 }`
    - `enum Mutation { NORMAL = 0, RUNNER = 1, STALKER = 2, BRUTE = 3 }`
    - Fields: `agent_id: int`, `display_name: String`, `role: int`, `mutation: int = Mutation.NORMAL`, `fitness: float`, `nerve: float`, `skill: float`, `trust: float`, `hp: float = 100.0`, `max_hp: float = 100.0`, `ammo: int = 0`, `max_ammo: int = 24`, `kills: int = 0`, `days_survived: int = 0`, `state_name: StringName = &"IDLE_WANDER"`, `is_infected: bool = false`, `is_converting: bool = false`, `conversion_hours_left: float = 0.0`, `long_term_scale: float = 1.0`
    - Methods:
      - `func roll_from_rng(id: int, initial_role: int, rng: RandomNumberGenerator) -> void` (traits clamped `[0.2, 1.0]`; `ARMED` gets `ammo = 24`, `ZOMBIE` gets `hp = 90.0`)
      - `func apply_mutation(new_mutation: int, stat_scale: float = 1.0) -> void` (`BRUTE`: `max_hp = 315.0 * stat_scale`, `hp = max_hp`; `RUNNER` / `STALKER`: `max_hp = 100.0 * stat_scale`)
      - `func get_move_speed(is_night: bool, zombie_speed_mult: float) -> float` (Human base `38.0 + 20.0 * fitness`; Zombie base `28.0 * zombie_speed_mult * long_term_scale`, `RUNNER` `1.6x`, `BRUTE` `0.85x`, night zombie `1.1x`)
      - `func get_door_damage() -> float` (base `18.0 * long_term_scale`, `BRUTE` `2.5x`)
      - `func get_hearing_multiplier() -> float` (`STALKER` `1.7`, others `1.0`)
      - `func get_sight_radius(is_night: bool) -> float` (Human `150.0` (`* 0.85` at night); Zombie `72.0`, `STALKER` `122.4`)
  - `class_name AgentVisual extends Node2D`:
    - Methods: `refresh_appearance(stats: AgentStats) -> void` (`BRUTE` `scale = Vector2(1.25, 1.25)`, others `Vector2.ONE`), `update_animation(real_delta: float, is_moving: bool, facing_x: float, is_converting: bool) -> void`, `flash_hit() -> void`, `show_shot_tracer(to_global_pos: Vector2) -> void`
  - `class_name Agent extends Node2D`:
    - Properties: `stats: AgentStats`, `visual: AgentVisual`, `path: PackedVector2Array`, `path_index: int = 0`, `current_building: RefCounted = null`, `attack_cooldown: float = 0.0`, `reload_accum: float = 0.0`
    - Methods: `setup(id: int, initial_role: int, rng: RandomNumberGenerator) -> void`, `apply_bite_or_damage(damage: float, from_zombie: bool, infection_chance: float, rng: RandomNumberGenerator) -> StringName` (returns `&"alive"`, `&"converting"`, or `&"dead"`), `tick_conversion(sim_hours_delta: float, spawn_mutation: int, long_term_scale: float) -> bool`

- [ ] **Step 1: Write the failing test in `tests/test_agents.gd` and register in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var frames := PixelArtGenerator.get_character_frames(AgentStats.Role.ARMED, AgentStats.Mutation.NORMAL)
	runner.assert_eq(frames.size(), 2, "pixel generator builds 2 walk frames")
	runner.assert_eq(frames[0].get_size(), Vector2(16, 16), "character sprite is 16x16 pixel art")

	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var agent := Agent.new()
	agent.setup(7, AgentStats.Role.ARMED, rng)
	runner.assert_eq(agent.stats.ammo, 24, "armed survivor starts with 24 ammo")
	runner.assert_true(agent.stats.fitness >= 0.2 and agent.stats.fitness <= 1.0, "fitness in [0.2, 1.0]")

	var res := agent.apply_bite_or_damage(35.0, true, 1.0, rng)
	runner.assert_eq(agent.stats.is_infected, true, "100% infection_chance infects bitten human")
	var res2 := agent.apply_bite_or_damage(100.0, true, 1.0, rng)
	runner.assert_eq(res2, &"converting", "infected lethal bite enters converting state")
	var turned := agent.tick_conversion(2.0, AgentStats.Mutation.RUNNER, 1.0)
	runner.assert_true(turned, "conversion finishes after 2 sim hours")
	runner.assert_eq(agent.stats.role, AgentStats.Role.ZOMBIE, "converted agent becomes ZOMBIE")
	runner.assert_eq(agent.stats.mutation, AgentStats.Mutation.RUNNER, "converted zombie inherits active mutation")

	agent.stats.apply_mutation(AgentStats.Mutation.BRUTE, 1.0)
	agent.visual.refresh_appearance(agent.stats)
	runner.assert_eq(agent.visual.scale, Vector2(1.25, 1.25), "BRUTE scales pixel sprite to 1.25x")
	agent.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`PixelArtGenerator` / `Agent` undefined).

- [ ] **Step 3: Implement `PixelArtGenerator`, `AgentStats`, `AgentVisual`, and `Agent`**

Implement the 4 files in `modules/agents/`. Ensure `ImageTexture.create_from_image(img)` sprites have clear pixel silhouettes (hair/helmet, skin, eyes, outfit color, legs offset between frame 0 and frame 1) and `Agent.apply_bite_or_damage` sets `conversion_hours_left = 1.5` when an infected human drops to `hp <= 0.0` (or converts after `1.5` sim hours of infection), emitting `SimEvents.agent_infected` once upon infection, `SimEvents.agent_converted` upon turning, or `SimEvents.agent_died` when killed permanently (e.g., zombie shot to `hp <= 0.0` or uninfected human killed).

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add modules/agents tests/test_agents.gd tests/test_runner.gd
git commit -m "feat(agents): add procedural 16x16 pixel art generator, AgentStats, AgentVisual, and Agent"
```

---

### Task 5: Module 4 — Staggered AI Scheduler, Survivor FSM & Zombie FSM

**Files:**
- Create: `modules/ai/survivor_fsm.gd`
- Create: `modules/ai/zombie_fsm.gd`
- Create: `modules/ai/ai_scheduler.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_ai.gd`

**Interfaces:**
- Consumes: `Agent`, `AgentStats`, `TownMap`, `BuildingZone`, `SpatialGrid`, `SoundManager`, `SimConfigNode`
- Produces:
  - `class_name SurvivorFSM extends RefCounted`:
    - `static func decide(agent: Agent, ctx: Dictionary) -> void` (`ctx` keys: `town: TownMap`, `grid: SpatialGrid`, `sound: SoundManager`, `config: SimConfigNode`, `is_night: bool`, `rng: RandomNumberGenerator`)
  - `class_name ZombieFSM extends RefCounted`:
    - `static func decide(agent: Agent, ctx: Dictionary) -> void`
  - `class_name AIScheduler extends RefCounted`:
    - Constants: `BUCKET_COUNT = 6`, `DECISION_INTERVAL_SIM_SEC = 0.2`, `MAX_STEP_PX = 8.0`
    - Methods:
      - `func register_agent(agent: Agent) -> void`
      - `func unregister_agent(agent: Agent) -> void`
      - `func clear() -> void`
      - `func step_simulation(sim_seconds_delta: float, sim_hours_delta: float, ctx: Dictionary) -> Array[Agent]` (ticks attack cooldowns, conversion timers, staggered bucket FSM decisions, and sub-stepped `<= 8.0` px movement + `SpatialGrid.move` + `NavigationGrid.clamp_to_walkable`; returns array of dead agents to remove/free)

- [ ] **Step 1: Write the failing test in `tests/test_ai.gd` and register in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var cfg := SimConfigNode.new()
	var town := TownMap.new()
	town.generate_town(20261221)
	var grid := SpatialGrid.new(64.0)
	var sound := SoundManager.new()
	var sched := AIScheduler.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99

	# 1. Armed survivor shoots zombie -> emits gunshot -> zombie out of sight investigates gunshot
	var shooter := Agent.new()
	shooter.setup(1, AgentStats.Role.ARMED, rng)
	shooter.stats.nerve = 0.95
	shooter.stats.skill = 1.0
	shooter.position = Vector2(400, 400)
	var near_z := Agent.new()
	near_z.setup(2, AgentStats.Role.ZOMBIE, rng)
	near_z.position = Vector2(460, 400)
	var far_z := Agent.new()
	far_z.setup(3, AgentStats.Role.ZOMBIE, rng)
	far_z.position = Vector2(620, 400) # 220px away: outside 72px sight, inside 320px gunshot!

	for a: Agent in [shooter, near_z, far_z]:
		grid.insert(a, a.position)
		sched.register_agent(a)

	var ctx := {"town": town, "grid": grid, "sound": sound, "config": cfg, "is_night": false, "rng": rng, "active_mutation": AgentStats.Mutation.NORMAL, "long_term_scale": 1.0}
	for _i in range(6):
		sched.step_simulation(0.2, 0.2 / 3600.0, ctx)

	runner.assert_eq(shooter.stats.state_name, &"ENGAGE_COMBAT", "armed survivor engages nearby zombie")
	runner.assert_true(shooter.stats.ammo < 24, "shooting consumes ammo when infinite_ammo is false")
	runner.assert_eq(far_z.stats.state_name, &"INVESTIGATE_SOUND", "distant zombie investigates gunshot sound")

	# 2. Review Focus #5: ammo == 0 flees without firing; infinite_ammo restores combat; armory reloads
	sound.clear()
	shooter.stats.ammo = 0
	SurvivorFSM.decide(shooter, ctx)
	runner.assert_eq(shooter.stats.state_name, &"FLEE_TO_SHELTER", "0-ammo armed survivor flees to shelter")
	runner.assert_eq(sound.get_active_sounds().size(), 0, "0-ammo survivor emits no phantom gunshots")

	cfg.infinite_ammo = true
	shooter.attack_cooldown = 0.0
	SurvivorFSM.decide(shooter, ctx)
	runner.assert_eq(shooter.stats.state_name, &"ENGAGE_COMBAT", "infinite_ammo toggle immediately enables combat")
	runner.assert_eq(shooter.stats.ammo, 0, "infinite_ammo never decrements ammo negative")

	cfg.infinite_ammo = false
	var armory := town.get_buildings_by_type(BuildingZone.BuildingType.ARMORY)[0]
	armory.enter(shooter)
	shooter.current_building = armory
	shooter.position = armory.random_interior_world_pos(rng)
	grid.move(shooter, shooter.position)
	sched.step_simulation(0.5, 1.0, ctx) # 1.0 sim hour inside unbroken armory
	runner.assert_true(shooter.stats.ammo >= 2, "sheltering inside armory replenishes ammo")

	# 3. Review Focus #3: Zombie drops target immediately once victim converts to ZOMBIE
	var victim := Agent.new()
	victim.setup(4, AgentStats.Role.CIVILIAN, rng)
	victim.position = Vector2(470, 400)
	grid.insert(victim, victim.position)
	victim.stats.role = AgentStats.Role.ZOMBIE
	ZombieFSM.decide(near_z, ctx)
	runner.assert_true(near_z.stats.state_name != &"BITE_INFECT", "zombie does not bite already-converted zombie")

	for n: Node in [shooter, near_z, far_z, victim, sound, town, cfg]:
		n.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`SurvivorFSM` / `ZombieFSM` / `AIScheduler` undefined).

- [ ] **Step 3: Implement `SurvivorFSM`, `ZombieFSM`, and `AIScheduler`**

- `SurvivorFSM`:
  - Ignore converting/dead agents. Check nearby living zombies via `grid.query_radius(pos, sight_radius, AgentStats.Role.ZOMBIE)`.
  - If `ARMED` and (`ammo > 0` or `config.infinite_ammo`) and zombies in `140.0` px range and (`zombies_within_48px <= int(1 + agent.stats.nerve * 3)`): state `&"ENGAGE_COMBAT"`; if `attack_cooldown <= 0.0`, fire (`attack_cooldown = 0.75`, decrement `ammo` unless `config.infinite_ammo`, emit `&"gunshot"` with `config.noise_multiplier`, roll hit `clampf((0.38 + 0.5 * skill) * config.weapon_accuracy_multiplier * (0.85 if is_night else 1.0), 0.05, 0.98)` dealing `48.0` damage and incrementing `kills` on kill); kite away if nearest zombie `< 48.0` px.
  - Else if zombies visible: transition to `&"FLEE_TO_SHELTER"` (if transitioning from non-flee and `nerve < 0.45`, emit `&"scream"`); pick `town.get_nearest_shelter(pos)` and cache path to its interior; once inside `world_rect` and `shelter.enter(agent)` succeeds, set `current_building = shelter` and state `&"SHELTERED"`.
  - When `&"SHELTERED"`: if `current_building.is_breached()`, call `current_building.leave(agent)`, clear `current_building`, and flee/fight; else if `current_building.building_type == BuildingZone.BuildingType.ARMORY` and `role == ARMED`, replenish `2` ammo per `1.0` sim hour up to `max_ammo`.
  - When no threat (`&"IDLE_WANDER"`): leave shelter if daytime and safe, or if `trust >= 0.6` steer loosely toward nearby survivors within `120.0` px.
- `ZombieFSM`:
  - Query nearby humans (`CIVILIAN` and `ARMED` separately or unfiltered excluding `role == ZOMBIE` and `is_converting`, skipping humans inside an unbroken `current_building` unless zombie is also inside).
  - Priority: (1) Human within `16.0` px -> `&"BITE_INFECT"` (`attack_cooldown = 0.9`, deals `28.0` damage with `config.infection_chance`); (2) Visible human within `sight_radius` -> `&"CHASE_PREY"`; (3) Adjacent to unbroken `BuildingZone` door with occupants (or path blocked at door) -> `&"ATTACK_DOOR"` (`town.damage_building_door`, emits `&"breach"` on break); (4) `sound.get_strongest_audible_sound(pos, hearing_mult)` non-empty -> `&"INVESTIGATE_SOUND"`; (5) `&"ROAM"`.
- `AIScheduler`:
  - Bucket stagger (`current_bucket = (current_bucket + 1) % BUCKET_COUNT`), sub-stepped movement (`steps = maxi(1, ceili(step_dist / MAX_STEP_PX))`) with light soft-separation from immediate same-cell neighbors and `town.nav_grid.clamp_to_walkable`.

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add modules/ai tests/test_ai.gd tests/test_runner.gd
git commit -m "feat(ai): implement staggered AIScheduler, SurvivorFSM, and sound-driven ZombieFSM"
```

---

### Task 6: Module 5 — Simulation Clock, Day/Night Cycle & 1,000-Day Evolution

**Files:**
- Create: `modules/timeline/simulation_clock.gd`
- Create: `modules/timeline/day_night_cycle.gd`
- Create: `modules/timeline/evolution_manager.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_timeline.gd`

**Interfaces:**
- Consumes: `SimEvents.hour_passed`, `SimEvents.day_passed`, `SimEvents.evolution_triggered`, `SimEvents.simulation_ended`, `Agent`, `AgentStats`
- Produces:
  - `class_name SimulationClock extends RefCounted`:
    - Fields: `current_day: int = 1`, `current_hour: int = 2`, `accum_hours: float = 0.0`, `ended: bool = false`, `logged_milestones: Dictionary`
    - Methods: `reset() -> void`, `advance(real_delta: float, sim_speed: float, events: Node = null) -> float` (returns `sim_hours_delta`), `get_day_float() -> float`, `get_formatted_time() -> String` (`"Day %03d %02d:00"`), `check_end_condition(human_count: int, zombie_count: int, converting_count: int, events: Node = null) -> StringName`
  - `class_name DayNightCycle extends CanvasModulate`:
    - Static/instance methods: `static func is_night_hour(hour: int) -> bool` (`hour >= 18 or hour < 6`), `func update_for_time(hour: int, minute_frac: float = 0.0) -> void` (day `Color(1, 1, 1, 1)`, night `Color(0.62, 0.68, 0.88, 1)` so pixel art remains clearly observable)
  - `class_name EvolutionManager extends RefCounted`:
    - Fields: `unlocked_tier: int = 0`, `active_mutation_pool: Array[int] = [AgentStats.Mutation.NORMAL]`, `long_term_scale: float = 1.0`
    - Methods: `reset() -> void`, `on_day_passed(day: int, evolution_rate: float, zombies: Array[Agent], rng: RandomNumberGenerator, events: Node = null) -> void`, `pick_mutation_for_new_zombie(rng: RandomNumberGenerator) -> int`

- [ ] **Step 1: Write the failing test in `tests/test_timeline.gd` and register in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var bus := SimEventsBus.new()
	var clock := SimulationClock.new()
	var days_emitted: Array[int] = []
	bus.day_passed.connect(func(d: int) -> void: days_emitted.append(d))

	# Review Focus #1: Paused clock emits nothing
	var paused_delta := clock.advance(5.0, 0.0, bus)
	runner.assert_eq(paused_delta, 0.0, "paused clock advances 0 hours")
	runner.assert_eq(days_emitted.size(), 0, "paused clock emits no day_passed")

	# Review Focus #2: Large multi-day delta steps sequentially without skipping days or evolutions
	var evo := EvolutionManager.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var z := Agent.new()
	z.setup(1, AgentStats.Role.ZOMBIE, rng)
	var zombies: Array[Agent] = [z]
	var unlocked_tiers: Array[int] = []
	bus.evolution_triggered.connect(func(tier: int, _n: String, _d: String) -> void: unlocked_tiers.append(tier))
	bus.day_passed.connect(func(d: int) -> void: evo.on_day_passed(d, 1.0, zombies, rng, bus))

	clock.advance(24.0 * 11.0, 10.0, bus) # 2640 sim hours = 110 days in one giant jump!
	runner.assert_eq(clock.current_day, 111, "110 days from Day 1 reaches Day 111")
	runner.assert_eq(days_emitted.size(), 110, "every crossed day emitted sequentially")
	runner.assert_eq(unlocked_tiers, [1, 2, 3], "all 3 evolution tiers (Day 15, 45, 100) unlocked in order")
	runner.assert_true(evo.long_term_scale > 1.0, "Day 100+ grants long-term stat scaling")

	var outcome := clock.check_end_condition(0, 10, 0, bus)
	runner.assert_eq(outcome, &"zombies_win", "0 humans triggers zombies_win outcome")

	z.free()
	bus.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`SimulationClock` / `EvolutionManager` undefined).

- [ ] **Step 3: Implement `SimulationClock`, `DayNightCycle`, and `EvolutionManager`**

- `SimulationClock.advance`: if `sim_speed <= 0.0 or ended`, return `0.0`. Add `sim_hours = real_delta * sim_speed` to `accum_hours`, loop `while accum_hours >= 1.0:` decrementing `1.0`, incrementing `current_hour`, wrapping `24 -> 0` and incrementing `current_day` (emitting `day_passed(current_day)`), and emitting `hour_passed(current_day, current_hour)`.
- `EvolutionManager.on_day_passed`: `effective_day = float(day) * evolution_rate`. Unlock Tier 1 (`RUNNER`, `"狂奔變異 (Runner)"`) at `>= 15.0`, Tier 2 (`STALKER`, `"感官強化 (Stalker)"`) at `>= 45.0`, Tier 3 (`BRUTE`, `"重甲巨屍 (Brute)"`) at `>= 100.0` using independent `while`/`if` checks so even multi-tier jumps unlock `1 -> 2 -> 3` in exact order and mutate ~35% of living `NORMAL` zombies per newly unlocked tier; set `long_term_scale = 1.0 + 0.08 * floor(float(day) / 100.0)`.

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add modules/timeline tests/test_timeline.gd tests/test_runner.gd
git commit -m "feat(timeline): add SimulationClock, DayNightCycle, and 1000-day EvolutionManager"
```

---

### Task 7: Module 6 — Observer Camera & Visual Debug Overlay

**Files:**
- Create: `modules/camera/observer_camera.gd`
- Create: `modules/camera/debug_overlay.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_camera.gd`

**Interfaces:**
- Consumes: `Agent`, `TownMap`, `SimEvents.camera_follow_requested`
- Produces:
  - `class_name ObserverCamera extends Camera2D`:
    - Constants: `MIN_ZOOM = 0.45`, `MAX_ZOOM = 3.2`, `PAN_SPEED = 520.0`
    - Properties: `followed_agent: Node2D = null`, `world_bounds: Rect2 = Rect2(0, 0, 1408, 960)`
    - Methods: `set_zoom_level(new_zoom: float) -> void`, `pan_by_screen_delta(screen_delta: Vector2) -> void`, `follow_agent(agent: Node2D) -> void`, `clear_follow() -> void`, `step_camera(real_delta: float, key_dir: Vector2 = Vector2.ZERO) -> void`
  - `class_name DebugOverlay extends Node2D`:
    - Properties: `selected_agent: Node2D = null`, `town_map: TownMap = null`, `show_overlay: bool = true`
    - Draws selection circle, cached A* waypoints line, weapon/sight circle for `selected_agent` (guarded by `is_instance_valid(selected_agent)`), and door HP progress bars above damaged `BuildingZone` doors.

- [ ] **Step 1: Write the failing test in `tests/test_camera.gd` and register in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var cam := ObserverCamera.new()
	cam.set_zoom_level(99.0)
	runner.assert_eq(cam.zoom.x, ObserverCamera.MAX_ZOOM, "camera clamps max zoom")
	cam.set_zoom_level(0.05)
	runner.assert_eq(cam.zoom.x, ObserverCamera.MIN_ZOOM, "camera clamps min zoom")

	var target := Node2D.new()
	target.position = Vector2(512, 384)
	cam.follow_agent(target)
	cam.step_camera(0.1)
	runner.assert_eq(cam.position, Vector2(512, 384), "camera tracks followed agent")

	# Review Focus #3: Freed followed agent safely unlocks without script error
	target.free()
	cam.step_camera(0.1)
	runner.assert_eq(cam.followed_agent, null, "camera unlocks cleanly when followed agent is freed")

	# Manual pan also works while paused and clears follow
	var target2 := Node2D.new()
	target2.position = Vector2(300, 300)
	cam.follow_agent(target2)
	cam.step_camera(0.1, Vector2.RIGHT)
	runner.assert_eq(cam.followed_agent, null, "manual keyboard pan breaks follow lock")

	target2.free()
	cam.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`ObserverCamera` undefined).

- [ ] **Step 3: Implement `ObserverCamera` and `DebugOverlay`**

Implement `modules/camera/observer_camera.gd` (`_unhandled_input` handling `MOUSE_BUTTON_WHEEL_UP/DOWN` zoom and `MOUSE_BUTTON_RIGHT`/`MOUSE_BUTTON_MIDDLE` drag pan, `_process` reading WASD/`ui_*` directional input and calling `step_camera`, clamping `position` to `world_bounds`) and `modules/camera/debug_overlay.gd`.

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add modules/camera tests/test_camera.gd tests/test_runner.gd
git commit -m "feat(camera): add ObserverCamera with zoom/pan/safe-follow and DebugOverlay"
```

---

### Task 8: Module 7 — Embedded CJK Font, UI Dashboard, Live Population Chart & Event Log

**Files:**
- Create: `scripts/build_font_subset.py`
- Create: `assets/fonts/ui_tc.ttf` (generated by script)
- Create: `modules/ui/ui_theme_builder.gd`
- Create: `modules/ui/top_bar_hud.gd`
- Create: `modules/ui/param_drawer.gd`
- Create: `modules/ui/population_chart.gd`
- Create: `modules/ui/inspector_and_log.gd`
- Modify: `tests/test_runner.gd`
- Test: `tests/test_ui.gd`

**Interfaces:**
- Consumes: `SimConfig`, `SimEvents`, `Agent`, `AgentStats`
- Produces:
  - `class_name UIThemeBuilder extends RefCounted`:
    - `static func build_dark_theme() -> Theme` (loads `res://assets/fonts/ui_tc.ttf`, configures crisp font sizes & semi-transparent dark `StyleBoxFlat` panels)
  - `class_name TopBarHUD extends PanelContainer`:
    - Methods: `update_status(time_text: String, is_night: bool, total_humans: int, armed_count: int, zombie_count: int, dead_count: int) -> void`, `show_outcome_banner(summary: String) -> void`, `hide_outcome_banner() -> void`, `get_outcome_text() -> String`
  - `class_name ParamDrawer extends PanelContainer`:
    - Binds sliders/toggles directly to `SimConfig` (`initial_population`, `initial_infected`, `patient_zero_spawn`, `armed_ratio`, `infection_chance`, `noise_multiplier`, `weapon_accuracy_multiplier`, `zombie_speed_multiplier`, `evolution_rate`, `show_sound_waves`, `infinite_ammo`, plus collapse toggle button `⚙ 參數面板`)
  - `class_name PopulationChart extends Control`:
    - Fields: `samples: Array[Dictionary]` (`{"day": float, "humans": int, "zombies": int}`)
    - Methods: `record_sample(day_float: float, humans: int, zombies: int) -> void`, `clear() -> void`
  - `class_name InspectorAndLog extends VBoxContainer`:
    - Methods: `inspect_agent(agent: Node2D) -> void`, `refresh_inspected_agent() -> void`, `append_log(entry: String) -> void`, `clear_log() -> void`, `get_log_count() -> int`, `get_inspector_title() -> String`

- [ ] **Step 1: Generate subsetted Traditional Chinese font `assets/fonts/ui_tc.ttf` and write failing test `tests/test_ui.gd`**

Write `scripts/build_font_subset.py` using Python `fontTools` (`TTCollection` + `Subsetter`) to extract ASCII (`U+0020..007E`), common symbols (`☀🌙⏸▶⏩🔄⚙📈📜`), and Traditional Chinese characters needed by the UI & common CJK range into `assets/fonts/ui_tc.ttf` (< 500 KB), run it, and run `--import` once so Godot imports `ui_tc.ttf`. Then create `tests/test_ui.gd`:
```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	var theme := UIThemeBuilder.build_dark_theme()
	runner.assert_true(theme.default_font != null, "embedded Traditional Chinese font loads into Theme")

	var chart := PopulationChart.new()
	chart.record_sample(1.0, 249, 1)
	chart.record_sample(10.0, 120, 130)
	runner.assert_eq(chart.samples.size(), 2, "chart records population samples")
	chart.clear()
	runner.assert_eq(chart.samples.size(), 0, "chart clears on reset")

	var hud := TopBarHUD.new()
	runner.add_child(hud)
	hud.update_status("Day 015 08:00", false, 180, 25, 60, 10)
	hud.show_outcome_banner("人類撐過了 42 天")
	runner.assert_true(hud.get_outcome_text().contains("42"), "HUD displays outcome summary")

	var panel := InspectorAndLog.new()
	runner.add_child(panel)
	panel.append_log("[Day 1] 醫院出現零號病人")
	runner.assert_eq(panel.get_log_count(), 1, "event log records milestone")

	var rng := RandomNumberGenerator.new()
	var ag := Agent.new()
	ag.setup(17, AgentStats.Role.ARMED, rng)
	panel.inspect_agent(ag)
	runner.assert_true(panel.get_inspector_title().contains("#017"), "inspector displays selected agent #017")
	ag.free()
	panel.refresh_inspected_agent() # must not error after agent freed!

	chart.free()
	hud.free()
	panel.free()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`UIThemeBuilder` / UI controls undefined).

- [ ] **Step 3: Implement `UIThemeBuilder`, `TopBarHUD`, `ParamDrawer`, `PopulationChart`, and `InspectorAndLog`**

Build all 5 scripts in `modules/ui/` using Godot `Control` containers (`HBoxContainer`, `VBoxContainer`, `PanelContainer`, `HSlider`, `CheckBox`) with `mouse_filter = Control.MOUSE_FILTER_STOP` on panels (so dragging sliders doesn't pan/click the world beneath) and `MOUSE_FILTER_IGNORE` on empty root layout spacers. `TopBarHUD` speed buttons set `SimConfig.sim_speed` (`0.0`, `1.0`, `2.0`, `5.0`, `10.0`) and emit `SimEvents.speed_changed`; reset button calls `SimConfig.sanitize()` and emits `SimEvents.simulation_reset_requested`.

- [ ] **Step 4: Run test runner to verify it passes**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: PASS with exit code `0`.

- [ ] **Step 5: Commit**

```powershell
git add scripts/build_font_subset.py assets/fonts/ui_tc.ttf modules/ui tests/test_ui.gd tests/test_runner.gd
git commit -m "feat(ui): embed Traditional Chinese font and build HUD, parameter drawer, live chart, and inspector"
```

---

### Task 9: Main Simulation Assembly, Multi-Day Integration Test & Web Export Preset

**Files:**
- Create: `main/main_simulation.gd`
- Create: `main/main_simulation.tscn`
- Create: `export_presets.cfg`
- Modify: `project.godot` (set `run/main_scene="res://main/main_simulation.tscn"`)
- Modify: `tests/test_runner.gd`
- Test: `tests/test_integration.gd`

**Interfaces:**
- Consumes: All 8 modules (`SimConfig`, `SimEvents`, `TownMap`, `SpatialGrid`, `SoundManager`, `SoundWaveRenderer`, `PixelArtGenerator`, `Agent`, `AgentStats`, `AIScheduler`, `SimulationClock`, `DayNightCycle`, `EvolutionManager`, `ObserverCamera`, `DebugOverlay`, `UIThemeBuilder`, `TopBarHUD`, `ParamDrawer`, `PopulationChart`, `InspectorAndLog`)
- Produces:
  - `class_name MainSimulation extends Node2D` (`res://main/main_simulation.tscn`):
    - Properties: `town_map: TownMap`, `spatial_grid: SpatialGrid`, `sound_manager: SoundManager`, `ai_scheduler: AIScheduler`, `clock: SimulationClock`, `evolution_manager: EvolutionManager`, `agents: Array[Agent]`, `chart: PopulationChart`, `hud: TopBarHUD`, `inspector_and_log: InspectorAndLog`
    - Methods: `start_new_simulation() -> void`, `step_frame(real_delta: float) -> void`, `get_population_counts() -> Dictionary` (`{"humans": int, "armed": int, "zombies": int, "dead": int, "converting": int}`), `pick_agent_at_world_pos(world_pos: Vector2) -> Agent`

- [ ] **Step 1: Write the failing integration test in `tests/test_integration.gd` and register in `tests/test_runner.gd`**

```gdscript
extends RefCounted

func run(runner: Node) -> bool:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 80
	SimConfig.initial_infected = 2
	SimConfig.armed_ratio = 0.2
	SimConfig.sim_speed = 5.0

	var packed: PackedScene = load("res://main/main_simulation.tscn")
	runner.assert_true(packed != null, "main_simulation.tscn loads cleanly")
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)

	var counts0 := sim.get_population_counts()
	runner.assert_eq(counts0["humans"] + counts0["zombies"], 80, "spawns exact initial_population")
	runner.assert_eq(counts0["zombies"], 2, "spawns exact initial_infected")

	# Simulate 40 seconds of 5x gameplay (~200 sim hours = >8 days)
	for _i in range(400):
		sim.step_frame(0.1)

	runner.assert_true(sim.clock.current_day >= 8, "simulation advances past Day 8 autonomously")
	runner.assert_true(sim.chart.samples.size() >= 8, "chart records multi-day population curve")

	# Click selection via spatial grid
	var any_agent: Agent = sim.agents[0]
	var picked := sim.pick_agent_at_world_pos(any_agent.position)
	runner.assert_true(picked != null, "world click picks pixel agent")

	# Review Focus #4: Mid-run reset clears all subsystems (sounds, evolution tiers, chart, dead count)
	sim.sound_manager.emit_noise(Vector2(200, 200), &"gunshot", 1.0)
	sim.evolution_manager.unlocked_tier = 3
	SimConfig.initial_population = 60
	SimConfig.initial_infected = 1
	SimEvents.simulation_reset_requested.emit()

	var counts_reset := sim.get_population_counts()
	runner.assert_eq(counts_reset["humans"] + counts_reset["zombies"], 60, "reset respawns updated population")
	runner.assert_eq(counts_reset["zombies"], 1, "reset restores single patient zero")
	runner.assert_eq(sim.sound_manager.get_active_sounds().size(), 0, "reset leaves zero stale sounds")
	runner.assert_eq(sim.evolution_manager.unlocked_tier, 0, "reset clears unlocked evolution tiers")
	runner.assert_eq(sim.clock.current_day, 1, "reset rewinds clock to Day 1")

	sim.free()
	SimConfig.reset_to_defaults()
	return true
```

- [ ] **Step 2: Run test runner to verify it fails**

Run: `& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn`
Expected: FAIL (`res://main/main_simulation.tscn` missing).

- [ ] **Step 3: Implement `MainSimulation`, `main_simulation.tscn`, `export_presets.cfg`, and set `run/main_scene` in `project.godot`**

- `MainSimulation`:
  - Instantiates world subtree (`TownMap`, `AgentsContainer`, `SoundManager`, `SoundWaveRenderer`, `DebugOverlay`, `DayNightCycle`, `ObserverCamera`) and `CanvasLayer` UI subtree (`UIThemeBuilder.build_dark_theme()`, `TopBarHUD` anchored top full-width, `ParamDrawer` anchored left, `InspectorAndLog` + `PopulationChart` anchored right).
  - `start_new_simulation()` clears existing agents, `spatial_grid`, `ai_scheduler`, `sound_manager`, `clock`, `evolution_manager`, `chart`, and `inspector_and_log`; regenerates `TownMap` with `PixelArtGenerator.create_town_tileset_texture()`; spawns `initial_infected` in `HOSPITAL` (or random road if `SpawnMode.RANDOM`), `roundi((pop - infected) * armed_ratio)` `ARMED` survivors biased 60% near `ARMORY` and 40% across town, and remaining `CIVILIAN` survivors across hospital/houses/roads; logs `[Day 1 02:00] 爆發開始：出現零號病人！` and records initial chart sample.
  - Connects `SimEvents.hour_passed` (every 4 hours records `PopulationChart` sample and updates `DayNightCycle`), `SimEvents.day_passed` (increments living survivor `days_survived`, invokes `EvolutionManager.on_day_passed`, logs Day 100 / 500 / 1000 milestones), `SimEvents.building_breached`, `SimEvents.evolution_triggered`, and `SimEvents.simulation_reset_requested`.
  - `_unhandled_input` handles left-click (`MOUSE_BUTTON_LEFT`) calling `pick_agent_at_world_pos(get_global_mouse_position())` -> emits `SimEvents.agent_selected`.
- `export_presets.cfg`: configure `[preset.0]` named `"Web"`, `platform="Web"`, `runnable=true`, `export_path="build/web/index.html"`, `variant/thread_support=false`, `html/canvas_resize_policy=2`.

- [ ] **Step 4: Run full headless test suite, Godot project reference checker, and headless smoke run**

Run:
```powershell
& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . --import
& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/test_runner.tscn
python "C:\Users\user\.gemini\config\skills\godot-nodes-scenes\scripts\check_godot_project.py" . --json
& ".\.tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path . --quit-after 120
```
Expected:
- `test_runner.tscn` prints `0 failed` and exits `0`.
- `check_godot_project.py` exits `0` with zero `ERROR` entries.
- Main scene smoke test runs 120 frames headlessly and exits `0` cleanly with no script errors.

- [ ] **Step 5: Commit**

```powershell
git add project.godot export_presets.cfg main tests/test_integration.gd tests/test_runner.gd
git commit -m "feat(main): assemble MainSimulation scene, integration tests, and single-threaded Web export preset"
```
