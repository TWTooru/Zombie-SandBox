# 上帝之手 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 先補完大地圖，再加入八種可無限使用的上帝能力，讓玩家隨時改變處境，或完全不出手、純觀察。

**Architecture:** 能力邏輯集中在 `modules/god/`，由 `GodPowers` 透過 `TownMap`、`SoundManager`、`Agent`、`SupplyManager` 的公開介面作用，不依賴 UI，可單獨測試。`GodToolbar` 只負責選能力，`GodCursor` 只負責畫範圍，`MainSimulation` 負責接線。NPC 只新增一個「去拿補給」狀態，其餘反應沿用現有規則。

**Tech Stack:** Godot 4.8（GDScript、`gl_compatibility`）、Python 3 + `fontTools`（字型打包）、既有的 headless 測試（`tests/test_runner.tscn`）

**Spec:** `docs/superpowers/specs/2026-12-26-hand-of-god-design.md`

## Global Constraints

- 出手無限：不得加入神力條、冷卻、代價、任務或分數。
- 不得出現催促玩家救人的提示，也不得讓玩家替 NPC 做決定或直接移動 NPC。
- 能力只改變世界；NPC 的反應只能來自 NPC 規則，不得寫死。
- 場上存活的人（含轉化中）加殭屍上限 **1000**；補給箱上限 **40**。
- 所有介面文字用繁體中文，且每個字都要在 `assets/fonts/ui_tc.ttf` 內。
- Web 單執行緒、`gl_compatibility`、Nearest 過濾；不新增每幀的全體兩兩掃描。
- 沒有 `ctx["supplies"]` 時，`SurvivorFSM` 的行為必須和現在相同（既有測試依賴這點）。
- 在分支 `feat/hand-of-god` 上工作，不推送。提交訊息結尾加上 `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`。

**指令**（以下簡稱 `TEST`）：

```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
"$GODOT" --headless --path . res://tests/test_runner.tscn
```

通過的意思是：最後一行為 `Results: <N> passed, 0 failed`，且輸出沒有 `SCRIPT ERROR`。新增 `class_name` 檔案後，先執行一次 `"$GODOT" --headless --path . --import`。

## Review Focus

1. **暫停時落雷**：死者應立刻從畫面和人口數消失，不必等到恢復播放。→ Task 6
2. **暫停時在同一處連點聲響或落雷**：音源不會衰減，不得無限堆積拖慢之後的模擬。→ Task 5
3. **劈死正在查看或鏡頭跟隨的人**：觀察卡清空、鏡頭停在原地，不報錯。→ Task 6
4. **NPC 走向箱子途中，箱子被拿光、被擠掉或玩家重開**：NPC 重新決定，不得存取已釋放的物件。→ Task 4
5. **點到地圖外、水面或牆上**：補給與送人無效，不計入出手次數，也不把東西夾到地圖邊緣。→ Task 5

## File Structure

| 檔案 | 責任 |
|---|---|
| `modules/god/god_powers.gd`（新） | 能力的目標判定、施放、出手次數、日誌文字 |
| `modules/god/supply_drop.gd`（新） | 單一補給箱：種類、剩餘次數、誰用得上、使用效果、外觀 |
| `modules/god/supply_manager.gd`（新） | 所有補給箱的新增、上限、查詢、清除 |
| `modules/god/god_cursor.gd`（新） | 畫作用範圍圈與目標標記 |
| `modules/ui/god_toolbar.gd`（新） | 下方工具列 |
| `tests/test_god.gd`、`tests/test_supplies.gd`（新） | 能力與補給的測試，加入 `test_runner.gd` 的 `SUITES` |
| `tests/benchmark.gd`、`tests/benchmark.tscn`（新） | 效能量測 |
| `main/main_simulation.gd` 等既有檔案 | 只改接線與下列各 Task 指明的介面 |

---

### Task 1: 執行環境、測試基準與開源字型

**Files:**
- Modify: `scripts/build_font_subset.py`
- Replace: `assets/fonts/ui_tc.ttf`
- Create: `assets/fonts/OFL.txt`
- Test: `tests/test_ui.gd`

**Interfaces:**
- Produces: `python scripts/build_font_subset.py --source <ttf>`；`TEST` 可在這台 Mac 執行。

- [ ] **Step 1:** 建立分支：`git switch -c feat/hand-of-god`
- [ ] **Step 2:** `brew install --cask godot`，再執行 `"$GODOT" --version`。預期以 `4.8` 開頭。
- [ ] **Step 3:** 執行 `--import`，再執行 `TEST`，記下通過數作為基準。若有失敗，先停下來用 superpowers:systematic-debugging 處理，不要帶著紅燈往下做。
- [ ] **Step 4: 寫會失敗的測試**（`tests/test_ui.gd`）。新增 `func _missing_font_chars(font: Font) -> String`：遞迴讀取 `res://main` 與 `res://modules` 的所有 `.gd`，回傳其中碼位 ≥ 0x80 且 `font.has_char()` 為 false 的不重複字元。

```gdscript
runner.assert_eq(_missing_font_chars(theme.default_font), "", "embedded font covers every non-ASCII char in main/ and modules/")
```

- [ ] **Step 5:** 執行 `TEST`。預期 FAIL，列出「北南央橋獄監站販超車軍農」等字。
- [ ] **Step 6: 修改打包腳本。** 以必填參數 `--source` 取代寫死的 Windows 路徑。來源若為可變字型，先用 `fontTools.varLib.instancer.instantiateVariableFont(font, {"wght": 400})` 固定字重再取子集。其餘的取字與缺字檢查邏輯保留。檔頭說明改寫為 Noto Sans TC。
- [ ] **Step 7: 產生字型。** 工具放在已被 git 忽略的 `.tools/`：

```bash
python3 -m venv .tools/venv && .tools/venv/bin/pip install fonttools
curl -fL -o .tools/NotoSansTC.ttf "https://github.com/google/fonts/raw/main/ofl/notosanstc/NotoSansTC%5Bwght%5D.ttf"
curl -fL -o assets/fonts/OFL.txt "https://github.com/google/fonts/raw/main/ofl/notosanstc/OFL.txt"
.tools/venv/bin/python scripts/build_font_subset.py --source .tools/NotoSansTC.ttf
```

預期輸出包含 `0 missing`。若某個符號不在 Noto Sans TC 內，改用字型內有的符號，不要跳過檢查。

- [ ] **Step 8:** `--import` 後執行 `TEST`，預期全數通過。
- [ ] **Step 9:** 提交：`fix(ui): switch embedded font to Noto Sans TC and cover landmark names`

> 之後每個 Task 只要新增中文字，提交前都要重跑 Step 7 的最後一行；Step 4 的測試會擋下漏字。

---

### Task 2: 補完大地圖（既有計畫的 Task 5、6）

**Files:** 依 `docs/superpowers/plans/2026-12-21-regional-world-and-strongholds.md` 的 Task 5，另加：
- Create: `tests/benchmark.gd`、`tests/benchmark.tscn`

**Interfaces:**
- Produces: `ObserverCamera.MIN_ZOOM == 0.20`；開局縮放 `0.34`；`TownMap.landmarks` 名牌；人口滑桿 50–1000；八成以上的主要據點開局有人；`benchmark.tscn` 印出 `avg_ms=<x> p95_ms=<y>`。

- [ ] **Step 1:** 照既有計畫 Task 5 的 Step 1～3 執行，數值以該計畫為準。Windows 指令一律換成 `TEST`；Step 4 換成本計畫 Task 1 Step 7 的最後一行。
- [ ] **Step 2: 在 `tests/test_integration.gd` 補一個據點測試**，以預設參數建立 `MainSimulation` 後檢查：

```gdscript
var occupied := 0
var majors := 0
for b: BuildingZone in sim.town_map.buildings:
	if b.is_major_landmark():
		majors += 1
		if not b.occupants.is_empty():
			occupied += 1
runner.assert_true(float(occupied) / float(majors) >= 0.8, "most strongholds start inhabited")
```

- [ ] **Step 3:** 執行 `TEST`，預期全數通過。提交：`feat(camera,ui,main): add 0.20x zoom, landmark labels, 1000-pop slider, and regional spawning`
- [ ] **Step 4: 寫效能量測。** `benchmark.gd`：以預設種子、450 人、`sim_speed = 10` 建立 `main_simulation.tscn`，關閉它自己的 `_process`，連續呼叫 600 次 `step_frame(1.0 / 60.0)`，用 `Time.get_ticks_usec()` 計時，印出 `avg_ms`、`p95_ms` 後結束。
- [ ] **Step 5:** 執行三次 `"$GODOT" --headless --path . res://tests/benchmark.tscn`，把三次結果的中位數寫進本檔最後的「量測紀錄」。
- [ ] **Step 6:** 開啟遊戲（`"$GODOT" --path .`），截圖確認：看得到全圖、名牌清楚且沒有缺字方塊。
- [ ] **Step 7:** 提交：`test: add 450-agent 10x benchmark`

---

### Task 3: 世界不再停止、破門原因、修門與地點名稱

**Files:**
- Modify: `modules/timeline/simulation_clock.gd`、`modules/core/sim_events.gd`、`modules/world/building_zone.gd`、`modules/world/town_map.gd`、`main/main_simulation.gd`
- Test: `tests/test_timeline.gd`、`tests/test_world.gd`、`tests/test_integration.gd`

**Interfaces:**
- Produces:
  - `SimEvents.building_breached(building_id: int, building_name: String, cause: StringName)`，cause 為 `&"zombies"` 或 `&"god"`
  - `TownMap.damage_building_door(building: BuildingZone, amount: float, cause: StringName = &"zombies") -> bool`
  - `BuildingZone.repair_door() -> void`、`TownMap.repair_building_door(building: BuildingZone) -> void`
  - `TownMap.nearest_place_name(world_pos: Vector2) -> String`
  - `SimulationClock.ended` 的意思改為「這次結局已公布」，不再停止時間

- [ ] **Step 1: 寫會失敗的測試。**

`tests/test_timeline.gd`，取代原本的 `"ended clock advances 0 hours"`：

```gdscript
runner.assert_eq(clock.advance(1.0, 5.0, bus), 5.0, "world keeps running after an outcome")
runner.assert_eq(clock.check_end_condition(0, 10, 0, bus), &"", "same outcome is not announced twice")
runner.assert_eq(clock.check_end_condition(5, 10, 0, bus), &"", "both sides present re-arms the outcome")
runner.assert_eq(clock.ended, false, "outcome is re-armed")
runner.assert_eq(clock.check_end_condition(0, 10, 0, bus), &"zombies_win", "outcome is announced again")
```

`tests/test_world.gd`（既有的 `building_breached` 監聽改收三個參數），以一棟建築 `b` 測試：

```gdscript
town.damage_building_door(b, b.door_hp, &"god")
runner.assert_eq(breached_events[0][2], &"god", "breach reports its cause")
town.repair_building_door(b)
runner.assert_eq(b.door_hp, b.max_door_hp, "repair restores full door hp")
runner.assert_true(town.nav_grid.zombie_astar.is_point_solid(b.door_tile), "repaired door blocks zombies")
runner.assert_true(not town.nav_grid.human_astar.is_point_solid(b.door_tile), "repaired door admits humans")
var farm: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.FARM)[0]
runner.assert_eq(town.nearest_place_name(farm.world_rect.get_center()), "偏遠農場", "names the building under the point")
var house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
runner.assert_true(house.building_name.begins_with("民宅 "), "houses have Chinese names")
```

`tests/test_integration.gd`：把所有人類的 `stats.hp` 設為 0，呼叫 `step_frame(0.1)` 兩次。確認 `hud.get_outcome_text()` 不為空，而且第二次呼叫後 `clock.get_day_float()` 仍在增加。

- [ ] **Step 2:** 執行 `TEST`，預期上述測試 FAIL。
- [ ] **Step 3: 實作。**
  - `advance()` 不再檢查 `ended`。`check_end_condition()` 在 `ended` 為真，且 `human_count > 0 and zombie_count > 0` 時，把 `ended` 設回 false 並回傳 `&""`。
  - `MainSimulation.step_frame()` 每次都呼叫 `check_end_condition()`（移除外層的 `if not clock.ended`），`is_sim_running` 不再看 `ended`。
  - `nearest_place_name()` 取距離最近的建築 `world_rect` 或 `kind == &"bridge"` 的地標；點在建築內時距離為 0。
  - 民宅名稱改為 `"民宅 %02d"`（兩處）。
  - `_on_building_breached` 在 cause 為 `&"god"` 時不寫日誌。
- [ ] **Step 4:** 重新打包字型，執行 `TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(world,timeline): keep world running after outcomes, add door repair and breach causes`

---

### Task 4: 補給箱與「去拿補給」

**Files:**
- Create: `modules/god/supply_drop.gd`、`modules/god/supply_manager.gd`、`tests/test_supplies.gd`
- Modify: `modules/agents/agent.gd`、`modules/ai/survivor_fsm.gd`、`modules/ui/inspector_and_log.gd`、`main/main_simulation.gd`、`tests/test_runner.gd`

**Interfaces:**
- Produces:
  - `class SupplyDrop extends Node2D`：`enum Kind { WEAPON = 0, MEDICINE = 1 }`、`const USES := 5`、`const BRAVE_NERVE := 0.5`、`var kind: int`、`var uses_left: int`、`setup(new_kind: int) -> void`、`is_useful_for(stats: AgentStats) -> bool`、`use_by(agent: Agent) -> bool`
  - `class SupplyManager extends Node2D`：`const MAX_DROPS := 40`、`var drops: Array[SupplyDrop]`、`add_drop(kind: int, world_pos: Vector2) -> SupplyDrop`、`nearest_useful(agent: Agent, radius: float) -> SupplyDrop`、`remove_drop(drop: SupplyDrop) -> void`、`clear() -> void`
  - `Agent.arm() -> void`（平民變武裝者、補滿彈藥、更新外觀）、`Agent.target_drop: SupplyDrop`
  - `SurvivorFSM.FETCH_RADIUS_PX := 240.0`、`PICKUP_RADIUS_PX := 16.0`、狀態 `&"FETCH_SUPPLY"`
  - `MainSimulation.supply_manager: SupplyManager`，並放進 `ctx["supplies"]`

- [ ] **Step 1: 寫會失敗的測試**（`tests/test_supplies.gd`，加入 `SUITES`）。沿用 `test_ai.gd` 的場景建法，讓角色站在格子 `(90, 47)` 的道路上，箱子放在右邊 100 px。

```gdscript
# 誰用得上
runner.assert_true(weapon.is_useful_for(brave_civilian.stats), "nerve 0.5 civilian wants a weapon")
runner.assert_true(not weapon.is_useful_for(timid_civilian.stats), "nerve 0.49 civilian does not")
runner.assert_true(not weapon.is_useful_for(full_ammo_guard.stats), "full-ammo guard does not")
runner.assert_true(medicine.is_useful_for(wounded.stats), "wounded survivor wants medicine")
runner.assert_true(not medicine.is_useful_for(healthy.stats), "healthy survivor does not")

# 使用效果
runner.assert_true(weapon.use_by(brave_civilian), "civilian takes a weapon")
runner.assert_eq(brave_civilian.stats.role, AgentStats.Role.ARMED, "civilian becomes armed")
runner.assert_eq(brave_civilian.stats.ammo, 24, "newly armed civilian has full ammo")
infected_wounded.stats.is_infected = true
medicine.use_by(infected_wounded)
runner.assert_eq(infected_wounded.stats.hp, infected_wounded.stats.max_hp, "medicine restores hp")
runner.assert_eq(infected_wounded.stats.is_infected, true, "medicine never cures a bite")
```

另外用這些名稱各寫一個情境，以 `sched.step_simulation(0.2, 0.0, ctx)` 推進：

| 測試標籤 | 設定 | 斷言 |
|---|---|---|
| `fetches and uses a nearby crate` | 膽大平民，無殭屍，最多 60 步 | 途中狀態曾為 `FETCH_SUPPLY`；最後 `role == ARMED`、`uses_left == 4` |
| `ignores crates beyond 240px` | 箱子在 260 px 外 | 狀態不是 `FETCH_SUPPLY` |
| `danger overrides crates` | 60 px 處有殭屍 | 平民狀態為 `FLEE_TO_SHELTER` |
| `empty crate disappears` | 用滿 5 次 | `drops.size() == 0` |
| `crate vanishing mid-walk is safe` | 進入 `FETCH_SUPPLY` 後呼叫 `clear()`，等一個 `process_frame`，再推進 10 步 | 狀態不是 `FETCH_SUPPLY`，沒有錯誤 |
| `41st crate evicts the oldest` | 新增 41 箱 | `drops.size() == 40`，第一箱不在其中 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL（類別不存在）。
- [ ] **Step 3: 實作。** 在 `SurvivorFSM.decide()` 中，檢查點放在「沒有可見威脅」且夜間逃跑分支之後、進入 `IDLE_WANDER` 之前：

  1. `target_drop` 用 `is_instance_valid()` 檢查，且仍在 `drops` 內、仍用得上，否則改找 `nearest_useful()`；沒有就設為 null，照原本流程走。
  2. 距離 ≤ 16 px 時呼叫 `use_by()`，用完由 `SupplyManager` 移除，清空路徑與 `target_drop`。
  3. 否則狀態設為 `FETCH_SUPPLY`。只有目標改變、先前不是這個狀態，或路徑走完時，才重新尋路。尋路結果為空就放棄這個箱子，照原本流程走。

  其他分支離開此狀態時，把 `target_drop` 設為 null。`setup()` 與 `tick_conversion()` 轉化時也要清除。箱子外觀用 `_draw()` 畫 12×10 px 木箱，武器為橘色標記，醫藥為白底紅十字。`STATE_LABELS` 加入 `&"FETCH_SUPPLY": "拿取補給"`。`start_new_simulation()` 要呼叫 `supply_manager.clear()`。
- [ ] **Step 4:** 重新打包字型，執行 `TEST`，預期全數通過（含所有既有 AI 測試）。
- [ ] **Step 5:** 提交：`feat(god,ai): add supply crates that survivors choose to fetch`

---

### Task 5: 能力邏輯 `GodPowers`

**Files:**
- Create: `modules/god/god_powers.gd`、`tests/test_god.gd`
- Modify: `modules/agents/agent.gd`、`modules/sound/sound_manager.gd`、`modules/sound/sound_wave_renderer.gd`、`tests/test_runner.gd`

**Interfaces:**
- Consumes: Task 3 的門與地名介面、Task 4 的 `SupplyManager`
- Produces:
  - `enum GodPowers.Power { OBSERVE = 0, SOUND = 1, LIGHTNING = 2, WEAPON_DROP = 3, MEDICINE_DROP = 4, SEND_SURVIVORS = 5, INFECT = 6, REPAIR_DOOR = 7, BREAK_DOOR = 8 }`
  - 常數：`LIGHTNING_RADIUS_PX := 48.0`、`SURVIVORS_PER_CAST := 10`、`MAX_POPULATION := 1000`、`DOOR_PICK_PX := 24.0`
  - `setup(town: TownMap, grid: SpatialGrid, sound: SoundManager, supplies: SupplyManager, spawn_survivor: Callable, count_population: Callable) -> void`；`spawn_survivor(world_pos: Vector2, role: int) -> Agent`，`count_population() -> int`
  - `resolve_target(power: int, world_pos: Vector2, pick_radius: float, cfg: SimConfigNode) -> Dictionary`，鍵為 `valid: bool`、`pos: Vector2`、`radius: float`、`agent: Agent`、`building: BuildingZone`。游標與施放共用，確保看到的就是會發生的
  - `cast(power: int, world_pos: Vector2, pick_radius: float, cfg: SimConfigNode, time_text: String, rng: RandomNumberGenerator) -> Dictionary`，鍵為 `ok: bool`、`log_key: String`、`text: String`（空字串代表不寫日誌）
  - `var intervention_count: int`、`reset() -> void`
  - `Agent.smite() -> void`：清除感染與轉化、`hp = 0`、發出 `agent_died(self, &"lightning")`
  - `SoundManager.PRESETS`：`&"divine"`（700、強度 1.5、2.5 秒）、`&"thunder"`（460、強度 1.0、2.5 秒）

- [ ] **Step 1: 寫會失敗的測試**（`tests/test_god.gd`，加入 `SUITES`）。`spawn_survivor` 用測試內的簡單函式，建立 `Agent` 並放進 `grid`。

| 測試標籤 | 斷言 |
|---|---|
| `sound lures a distant zombie` | 600 px 外的殭屍 `decide()` 後為 `INVESTIGATE_SOUND`；`noise_multiplier = 2` 時 `resolve_target().radius == 1400` |
| `lightning kills everyone in 48px` | 47 px 的人與殭屍 `hp == 0`；49 px 的不受影響 |
| `lightning stops conversion` | 轉化中的人被劈後 `is_converting == false`，`tick_conversion(5.0, …)` 回傳 false |
| `lightning leaves doors alone` | 劈在門上，`door_hp` 不變 |
| `repeated casts while paused do not pile up` | 同一點施放 50 次聲響與 50 次落雷，`get_active_sounds().size() == 2` |
| `crates need walkable ground` | 水面、牆、`Vector2(-500, -500)` 都是 `ok == false`，`drops` 為空，`intervention_count == 0` |
| `sends ten survivors` | 一般地面多出 10 人，`armed_ratio = 0` 時全是平民 |
| `sending stops at 1000` | 目前 995 人時只多 5 人；1000 人時 `ok == false`，`text` 為 `"人數已達上限 1000，沒有人能再加入"` |
| `infect picks the nearest healthy human` | 最近的活人 `is_infected == true`、`hp` 不變；已感染者與殭屍不會被選中 |
| `repair pushes a zombie off the door tile` | 修門後該殭屍所在格為 `get_outside_door_tile()`，`path` 為空 |
| `repair ignores intact doors`、`break ignores broken doors` | `ok == false` |
| `break reports god as the cause` | `building_breached` 的 cause 為 `&"god"`，且有一個 `breach` 音源 |
| `same place and hour share one log line` | 同一 `time_text` 在同一地點落雷兩次，`log_key` 相同，第二次文字含兩次死亡總和與 `（2 次）`；`time_text` 改變後 `log_key` 不同 |
| `only effective casts are counted` | 有效 3 次、無效 2 次後，`intervention_count == 3`；`reset()` 後為 0 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 需要照做的規則：
  - 聲響與落雷只要在地圖範圍內就有效。補給與送人需該格在地圖內，且 `human_astar` 可走；**先檢查範圍再轉格子**，因為 `world_to_tile()` 會把界外座標夾回邊緣。
  - `SoundManager.emit_noise()`：`divine` 或 `thunder` 若在 32 px 內已有同類音源，就把它重設為剛發出，不新增。其他聲音不變。
  - 感染呼叫 `apply_bite_or_damage(0.0, true, 1.0, null)`；`rng` 傳 null 才保證必中。
  - 門取 `max(DOOR_PICK_PX, pick_radius)` 內最近的有效門。感染取 `pick_radius` 內最近的有效活人。
  - 送來的 10 人散布在 32 px 內，每個位置用 `clamp_to_walkable()` 限制；每人以 `cfg.armed_ratio` 的機率成為武裝者。
  - 破門後以 `cfg.noise_multiplier` 發出 `breach`。落雷發出 `thunder`。音波顏色：`divine` 淡藍、`thunder` 淡黃。
  - 日誌合併的累計存在 `GodPowers` 內，`time_text` 改變時清空。`log_key` 由時間、能力，以及地點名稱（感染則為 `agent_id`）組成。次數 > 1 時，結尾加 `（N 次）`。
  - 日誌文字：

| 能力 | 文字 |
|---|---|
| 聲響 | `神蹟：在%s附近發出巨響` |
| 落雷 | `神蹟：落雷擊中%s附近，%d 人、%d 隻殭屍死亡` |
| 武器箱／醫藥箱 | `神蹟：武器箱落在%s附近`／`神蹟：醫藥箱落在%s附近` |
| 送人來 | `神蹟：%d 名倖存者抵達%s附近` |
| 感染 | `神蹟：%s 遭到感染` |
| 修門／破門 | `神蹟：%s的大門被修復`／`神蹟：%s的大門被破壞` |

- [ ] **Step 4:** 重新打包字型，執行 `TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(god): add unlimited god powers`

---

### Task 6: 工具列、游標與主場景接線

**Files:**
- Create: `modules/ui/god_toolbar.gd`、`modules/god/god_cursor.gd`
- Modify: `main/main_simulation.gd`、`modules/ai/ai_scheduler.gd`、`modules/ui/inspector_and_log.gd`
- Test: `tests/test_ui.gd`、`tests/test_integration.gd`

**Interfaces:**
- Consumes: Task 5 的 `GodPowers`
- Produces:
  - `class GodToolbar extends PanelContainer`：`signal power_selected(power: int)`、`var selected: int`、`select(power: int) -> void`；按鈕依序為 `觀察 聲響 落雷 武器 醫藥 送人 感染 修門 破門`
  - `class GodCursor extends Node2D`：`show_target(power: int, target: Dictionary) -> void`、`hide_target() -> void`
  - `AIScheduler.collect_dead(grid: SpatialGrid) -> Array[Agent]`
  - `InspectorAndLog.upsert_log(key: String, entry: String) -> void`：已有同 key 的一行就改寫，否則新增
  - `MainSimulation.god_powers`、`god_toolbar`、`god_cursor`、`cast_at(world_pos: Vector2) -> void`、`get_pick_radius() -> float`

- [ ] **Step 1: 寫會失敗的測試。**

`tests/test_ui.gd`：工具列有 9 顆按鈕，`selected` 預設為 `OBSERVE`，`mouse_filter == MOUSE_FILTER_STOP`，套用深色主題後 `get_combined_minimum_size().x <= 700`（1280 寬時兩側面板之間約有 722 px）。`upsert_log("k", "a")` 後再 `upsert_log("k", "b")`，`get_log_count() == 1`。

`tests/test_integration.gd`：

| 測試標籤 | 斷言 |
|---|---|
| `lightning works while paused` | `sim_speed = 0`，選落雷，對一名平民呼叫 `cast_at()`，不呼叫 `step_frame`：該人已不在 `sim.agents`，`dead_count == 1` |
| `smiting the watched agent is safe` | 先選取並跟隨該人再劈死，等一個 `process_frame` 後 `step_frame(0.1)`：觀察卡標題為 `尚未選取個體`，`camera.followed_agent == null`，沒有錯誤 |
| `observe mode only inspects` | 選 `OBSERVE` 時 `cast_at()` 不改變人口與 `intervention_count` |
| `number keys and Esc switch tools` | 送出 `KEY_3` 事件後 `selected == LIGHTNING`；`KEY_ESCAPE` 後為 `OBSERVE` |
| `outcome reports interventions` | 無出手時橫幅含 `你從未出手`；出手 2 次時含 `你出手 2 次` |
| `sent survivors shelter indoors` | 對完好、尚餘 3 個空位的建築內送人，`occupants.size()` 不超過 `max_occupants`，多出的人狀態不是 `SHELTERED` |
| `revival after extinction` | 人類全滅且公布結局後送人，再次全滅時，橫幅會再出現 |
| `reset clears god state` | 有箱子、有出手、選著落雷時重開：`drops` 為空、`intervention_count == 0`、`selected == OBSERVE` |
| `pick radius is 14 screen px` | 縮放 0.20 時 `get_pick_radius() == 70`；3.2 時為 8（小人半寬，作為下限） |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。**
  - 工具列固定在下方中央，`offset_bottom = -8`，樣式沿用 `UIThemeBuilder`，按鈕 `focus_mode = FOCUS_NONE`，提示文字顯示對應數字鍵。
  - `_unhandled_input`：左鍵在 `OBSERVE` 時選人，否則呼叫 `cast_at()`，能力保持選取。`KEY_1`～`KEY_9` 對應 `Power` 0～8，忽略按住不放的重複事件。
  - `cast_at()`：施放後立刻呼叫 `collect_dead()`，並走與 `step_frame()` 相同的移除流程（抽成 `_remove_dead(dead: Array[Agent]) -> void`），再更新 HUD。`text` 不為空就 `upsert_log()`，開頭加 `[時間] `。
  - `spawn_survivor` 沿用 `_spawn_single_agent()` 加 `_register_indoor_spawn()`；編號改用成員變數 `_next_agent_id`，重開時歸 1。
  - `count_population` 計算所有存活與轉化中的個體。
  - 游標在 `_process` 中以 `resolve_target()` 更新，暫停時仍有效（`PROCESS_MODE_ALWAYS`）。`OBSERVE` 或滑鼠在介面上時隱藏。有效為亮色圈，無效為灰圈；有 `agent` 或 `building` 時，在該處加小圈標記。
- [ ] **Step 4:** 重新打包字型，執行 `TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(ui,main): add god toolbar, target cursor, and wiring`

---

### Task 7: 效能、實際遊玩與網頁版驗證

**Files:**
- Modify: 本檔的「量測紀錄」；必要時只調整設計第 4 節的數值常數

- [ ] **Step 1:** `TEST` 全數通過。
- [ ] **Step 2:** 執行三次 `benchmark.tscn`，中位數記入下表。`avg_ms` 或 `p95_ms` 比 Task 2 增加超過 10% 時，先找出原因再繼續。
- [ ] **Step 3:** 開啟遊戲實際操作九個工具，各截一張圖。確認工具列沒有蓋住兩側面板、範圍圈清楚、日誌讀得懂。
- [ ] **Step 4:** 完全不出手，以 10 倍速跑一局，記下結局在第幾天，以及過程中有沒有錯誤。這是第 3 塊（NPC）需要的基準。
- [ ] **Step 5:** 安裝 Godot 4.8 的 Web 匯出範本，匯出到 `build/web/`，用 `python3 -m http.server -d build/web 8060` 開啟，確認能玩、中文沒有缺字。
- [ ] **Step 6:** 提交：`docs: record hand-of-god verification`

## 量測紀錄

| 時點 | avg_ms | p95_ms | 備註 |
|---|---|---|---|
| Task 2 完成 | 4.900 | 7.035 | 450 人、10 倍速、600 幀，headless，三次中位數 |
| Task 7 完成 | 5.046 | 7.276 | 同上；比 Task 2 多約 3% |
| 不出手的一局 | — | — | 結局在第 22 天（殭屍勝，累積死亡 145），10 倍速、預設參數，無錯誤 |

網頁版（Task 7 Step 5）：未驗證。匯出範本下載不穩定，使用者決定跳過；`build/web/` 沒有重新匯出。
