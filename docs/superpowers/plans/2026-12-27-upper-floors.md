# 高樓層 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 大型建築有 2～3 層真的樓層：居民往樓上躲、殭屍爬樓梯追，玩家一鍵切換要看哪一層。

**Architecture:** 每層樓上是導航格裡、街道地圖下方的一塊獨立房間，彼此與街道相隔 12 格以上，所以看見、咬人、推擠自然不跨樓。`Agent` 記住自己在幾樓和「樓上座標→街道座標」的位移；`TownMap` 負責座標換算與跨樓路線；`AIScheduler` 負責走樓梯。畫面把樓上的人和地板畫回建築的位置。

**Tech Stack:** Godot 4.8（GDScript、`gl_compatibility`）、Python 3（統計、字型打包）、既有的 headless 測試

**Spec:** `docs/superpowers/specs/2026-12-27-upper-floors-design.md`

## Global Constraints

- 層數：中央醫院 3；市區警局、高牆監獄、大型量販超市 2；其他（含南區軍械庫、公車總站、農場、民宅）1。
- 上下一層 1.5 模擬秒，中途不改變主意；人和殭屍相同。聲音每差一層當作多 120 px。
- 每棟總容納人數、街道佈局、地圖編號對應的小鎮都不變；樓層不抽亂數。
- 所有人與大門、住家、旅程的距離一律用 `Agent.street_pos()`，不用樓上的實際座標。
- 平均每幀不超過 6.0 ms（450 人、10 倍速、`benchmark.tscn` 三次中位數）。
- 亂數只用 `ctx["rng"]`；同種子同操作結果相同；Web 單執行緒；不新增每幀全體兩兩掃描。
- 介面用繁體中文，每個字都要在 `assets/fonts/ui_tc.ttf` 內（目前缺「梯」「爬」）。
- 在 `feat/living-town` 工作，不推送、不合併；不要把 `Godot.app/` 加進提交。提交訊息結尾加 `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`。**使用者同意提交後才執行各 Task 的提交步驟。**

**指令**（專案根目錄）：

```bash
GODOT=./Godot.app/Contents/MacOS/Godot
"$GODOT" --headless --path . res://tests/test_runner.tscn                           # TEST
"$GODOT" --headless --path . res://tests/benchmark.tscn                             # BENCH，單獨跑、跑三次
python3 scripts/run_survey.py --godot "$GODOT" --seeds 24 --infected 1 --jobs 8     # OUTBREAK，約 5 分鐘
python3 scripts/run_survey.py --godot "$GODOT" --seeds 24 --infected 0 --jobs 8     # PEACE
.tools/venv/bin/python scripts/build_font_subset.py --source .tools/NotoSansTC.ttf  # FONT
```

`TEST` 通過：最後一行 `Results: <N> passed, 0 failed`，且沒有 `SCRIPT ERROR`。新增 `class_name` 檔案或重包字型後先執行 `"$GODOT" --headless --path . --import`。

## Review Focus

1. **人正在樓梯上時死亡、轉化、被落雷打中或玩家重開**：不留下半途的人，也不會到了樓上才復活。→ Task 3
2. **在樓上被感染，樓上的人全變成殭屍，而大門完好**：那群殭屍下得了樓，但出不了關著的大門。→ Task 4
3. **樓上的人要回家或搬糧，樓下全是殭屍**：待著，不在樓梯上來回。→ Task 5
4. **跟隨的人在樓上死掉，或看著 3 樓時重開**：畫面不停在空的樓層，回到可用狀態。→ Task 6
5. **點樓上空白處或看 3 樓時點警局**：沒有那層就作用在街道，不出錯、不選到隱形的人。→ Task 7

## File Structure

| 檔案 | 責任 |
|---|---|
| `modules/world/spatial_grid.gd` | 加殭屍專用索引 |
| `modules/world/building_zone.gd` | 一棟建築的樓層：各層外框、樓梯、床位 |
| `modules/world/upper_floors.gd`（新，`UpperFloors`） | 替小鎮排出樓上房間、樓梯位置 |
| `modules/world/town_map.gd` | 座標換算 `floor_of`／`street_pos`／`place_at`、跨樓路線 `find_path`、各層圖層 |
| `modules/agents/agent.gd` | `floor_index`、`floor_offset`、`street_pos()`、走樓梯狀態、追趕對象 |
| `modules/ai/ai_scheduler.gd` | 走樓梯的推進 |
| `modules/ai/zombie_fsm.gd`、`survivor_fsm.gd` | 追上樓、逃上樓 |
| `modules/life/life_fsm.gd`、`household.gd`、`life_planner.gd`、`town_life.gd`、`raid_board.gd` | 睡樓上、躲著不下樓、距離改用街道座標 |
| `modules/sound/sound_manager.gd` | 聲音跨樓 |
| `modules/ui/floor_buttons.gd`（新，`FloorButtons`） | 樓層按鈕 |
| `main/main_simulation.gd`、`modules/camera/*`、`modules/god/*`、`modules/ui/inspector_and_log.gd` | 看哪一層、跟隨、點選、能力 |
| `tests/test_floors.gd`（新，加入 `SUITES`） | 樓層的測試 |

---

### Task 1: 效能先降到 6.0 以下

**Files:** Modify `modules/world/spatial_grid.gd`、`modules/ai/ai_scheduler.gd`；Test `tests/test_world.gd`

**Interfaces:** Produces：`SpatialGrid.query_radius(pos, radius, AgentStats.Role.ZOMBIE)` 簽章不變，改查殭屍索引；`insert`／`move`／`remove`／`clear` 同步維護索引

依據：2026-12-27 試做，三次中位數 6.43 → 5.76 ms。

- [ ] **Step 1:** 測試 `_test_zombie_index`：插入 200 個隨機位置、三成是殭屍的 `Agent`；50 個隨機圓的殭屍查詢，與「查全部再篩角色」得到相同的集合。接著：某人 `role` 改成 `ZOMBIE` 後呼叫 `move(agent, 原位置)` 就查得到；`remove` 後查不到；`clear` 後為空。
- [ ] **Step 2:** 執行 `TEST`，預期「原位置 move 後查得到」以外都通過；把索引查詢接上後該項必須由失敗變通過。
- [ ] **Step 3:** 實作索引（以格子為鍵，內容與 `_cells` 相同形式）；`AIScheduler` 在 `tick_conversion` 回傳 true 時呼叫 `grid.move(agent, agent.position)`。
- [ ] **Step 4:** `TEST` 通過；`BENCH` 中位數 ≤ 6.0。
- [ ] **Step 5:** `OUTBREAK`：比例 < 15%，全滅 ≤ 6 局。把結果記在本檔「量測紀錄」。
- [ ] **Step 6:** 提交 `perf(world): look zombies up in their own index`

### Task 2: 樓上的房間、樓梯與座標

**Files:** Create `modules/world/upper_floors.gd`、`tests/test_floors.gd`；Modify `building_zone.gd`、`town_map.gd`、`agent.gd`、`tests/test_runner.gd`

**Interfaces — Produces:**
- `BuildingZone`：`floor_count: int = 1`、`floor_rects: Array[Rect2]`（[0] 就是 `world_rect`）、`stairs: Array[Vector2i]`（每層一格，一層樓的建築為空）、`beds: Array[Vector2i]`（各層可站的格子輪流排列）、`contains(pos: Vector2) -> bool`（任何一層）、`floor_at(pos: Vector2) -> int`（不在裡面回 -1）。`interior_tiles`、`random_interior_world_pos()` 仍只含一樓
- `UpperFloors.build(town: TownMap) -> void`；常數 `GAP_TILES = 12`、`STAIR_DOOR_TILES = 6`
- `TownMap`：`floor_of(pos: Vector2) -> int`、`street_pos(pos: Vector2) -> Vector2`、`place_at(street: Vector2, floor_index: int) -> Vector2`（該處沒有那一層就原樣回傳）、`put_agent(agent: Agent, pos: Vector2) -> void`（設定位置、樓層、位移）、`find_path(from: Vector2, to: Vector2, is_zombie: bool) -> PackedVector2Array`
- `Agent`：`floor_index: int = 0`、`floor_offset: Vector2`（`position - floor_offset` 就是街道座標）、`street_pos() -> Vector2`

`nav_grid` 高度變成街道 180 格加樓上房間；`MAP_HEIGHT_TILES` 仍是 180。所有「在地圖內」的檢查改用街道範圍。`find_path` 的跨樓路線是每層一段 A*，在樓梯格相接：前後兩點都是樓梯格、樓層差 1，代表走樓梯。同一層時結果和 `nav_grid.find_world_path` 完全相同。走法只用固定的樓梯點，樓梯到門口那段每棟快取一次。

- [ ] **Step 1:** `test_floors.gd`，每項都跑 24 個地圖編號（20261221 起）：
  - 層數符合 Global Constraints；`tile_kinds` 的街道部分與 `buildings` 的大門、外框和改動前相同（先用目前版本把 24 張地圖的雜湊寫進測試）
  - 每層的樓梯在同一相對位置，貼著牆，與大門內側相距 ≥ 6 格；每層的可站格都走得到樓梯，一樓也走得到大門
  - 任兩個不同房間、以及房間與街道，最近距離 > 150 px
  - `street_pos(place_at(p, f)) == p`；`floor_of(place_at(p, f)) == f`；街道上的點 `place_at` 原樣回傳
  - 從街道走到醫院 3 樓的路線恰有兩次換樓，每次兩點都是樓梯格；一樓的門鎖住時，殭屍版本回傳空路線
- [ ] **Step 2:** 執行 `TEST`，預期 `test_floors` 因缺少 `UpperFloors` 失敗。
- [ ] **Step 3:** 實作。樓上房間沿用一樓的外牆與柱子格，樓梯格不可以是柱子；樓上沒有大門缺口。樓梯選離大門最遠、符合條件、座標順序最前的一格。
- [ ] **Step 4:** `TEST` 全過。
- [ ] **Step 5:** 提交 `feat(world): give the big buildings upper floors`

### Task 3: 走樓梯，樓層之間互相隔開

**Files:** Modify `agent.gd`、`ai_scheduler.gd`、`sound_manager.gd`、`survivor_fsm.gd`、`zombie_fsm.gd`、`life_fsm.gd`、`main_simulation.gd`（路線一律改呼叫 `town.find_path`；`world_rect.has_point` 改成 `contains`）；Test `tests/test_floors.gd`

**Interfaces:**
- Consumes：Task 2 全部
- Produces：`Agent.climb_left: float`、`Agent.climb_to: Vector2`、`Agent.is_climbing() -> bool`；`AIScheduler.STAIR_SECONDS = 1.5`；`SoundManager.town: TownMap`、`SoundManager.FLOOR_PX = 120.0`

- [ ] **Step 1:** 測試：
  - 走到樓梯格後 1.4 秒仍在原層、1.6 秒在另一層，`floor_index` 與 `floor_offset` 正確；途中 `SurvivorFSM.decide` 不改變路線
  - 同一平面位置、上下樓的人與殭屍各跑 10 秒：沒有受傷、沒有開槍、位置不互推；落雷只打到同層
  - 一樓槍聲，平面距離 `d` 的二樓殭屍：`d + 120 <= 460` 聽得到，超過聽不到
  - **（Review Focus 1）** 走樓梯途中分別死亡、感染並轉化、`smite()`、重開：不再換樓、`is_climbing()` 為 false、`SpatialGrid` 位置與 `position` 一致
- [ ] **Step 2:** 執行 `TEST`，預期上述項目失敗。
- [ ] **Step 3:** 實作。`_move_agent_substepped` 走到樓梯格、而下一點在另一層時開始計時；計時結束呼叫 `town.put_agent` 並跳過那個路點。計時中不決策、不移動，但仍可被同層的殭屍咬。
- [ ] **Step 4:** `TEST` 全過；`BENCH` ≤ 6.0。
- [ ] **Step 5:** 提交 `feat(ai): climb stairs and keep floors apart`

### Task 4: 殭屍追上樓

**Files:** Modify `agent.gd`、`zombie_fsm.gd`；Test `tests/test_floors.gd`

**Interfaces:** Produces：`Agent.prey: Agent`、`Agent.prey_lost: float`；`ZombieFSM.PREY_MEMORY_SEC = 5.0`、`ZombieFSM.WANDER_UPSTAIRS_CHANCE = 0.1`

- [ ] **Step 1:** 測試：
  - 殭屍追的人走樓梯上樓後，殭屍在 10 秒內到同一層；到達後看不到人就 `ROAM`
  - 追的人離開視線但沒有換樓，行為和現在相同
  - 樓上的槍聲讓門已破的一樓殭屍上樓；門關著時先破門
  - 固定亂數種子、一樓 200 次挑新目標：上樓 10～30 次
  - **（Review Focus 2）** 大門完好，二樓三隻殭屍聽到街上聲響：走到一樓門內並攻擊大門，不會穿出去
- [ ] **Step 2:** `TEST`，預期失敗。
- [ ] **Step 3:** 實作：看不到人而 `prey` 還活著、在同一棟的另一層、離開視線不到 5 秒，就用 `find_path` 走向樓梯另一端。
- [ ] **Step 4:** `TEST` 全過。
- [ ] **Step 5:** 提交 `feat(ai): zombies follow people upstairs`

### Task 5: 居民睡樓上、逃上樓、躲著不下來

**Files:** Modify `survivor_fsm.gd`、`life_fsm.gd`、`household.gd`、`life_planner.gd`、`town_life.gd`、`raid_board.gd`、`building_zone.gd`；Test `tests/test_floors.gd`、`tests/test_flee.gd`

**Interfaces:**
- Consumes：`find_path`、`street_pos()`、`contains`、`beds`
- Produces：`BuildingZone.enter(agent: Node2D, upstairs: bool = false) -> bool`（門破時只有 `upstairs` 能進）；`SurvivorFSM.stairs_way(agent: Agent, town: TownMap, building: BuildingZone, step: int) -> PackedVector2Array`（`step` 為 +1／-1，沒有就回空）；`LifeFSM.is_besieged(agent: Agent, grid: SpatialGrid) -> bool`（下面任何一層或大門 150 px 內有殭屍）

- [ ] **Step 1:** 測試（醫院與警局各一次）：
  - 門口有殭屍、樓梯暢通：冷靜的人走向樓梯，到達後 `SHELTERED`；門口暢通：往外逃
  - 門和樓梯都被擋：和現在一樣選牆角路線；膽小的人 40 次亂跑中有人選樓梯
  - 二樓出現殭屍時，三樓暢通就上三樓；在頂樓則往下
  - 大門被破時二樓的人不動；殭屍進到二樓才逃；二樓有人尖叫（220 px 內）而同層有殭屍時也會逃
  - 夜裡 `beds` 讓醫院三層都有人睡；破門後二樓的人仍可以睡，一樓的不行
  - 在二樓的人：`Household.is_home` 為 true、吃得到早餐、算在 `RaidBoard.defence` 內
  - 站在二樓與一樓同一平面位置，`LifePlanner.choose` 的分數完全相同
  - **（Review Focus 3）** 樓下有殭屍時跑 60 秒：走樓梯 0 次；餓到 `HUNGRY` 且家裡存糧低於 1、身上沒糧的人會下樓
- [ ] **Step 2:** `TEST`，預期失敗。
- [ ] **Step 3:** 實作。逃跑順序照規格第 6 節。比較路線時（`_play_out`），走到樓梯格算「站著 1.5 秒，沒被抓到就算逃離」；`is_route_safe` 只檢查到樓梯格為止。搶劫開打時，樓上的守衛先走到一樓大門內側，`FIGHT` 狀態只在有路線時移動。
- [ ] **Step 4:** `TEST` 全過；`BENCH` ≤ 6.0。
- [ ] **Step 5:** 提交 `feat(life,ai): sleep, flee, and hide upstairs`

### Task 6: 切換要看的樓層

**Files:** Create `modules/ui/floor_buttons.gd`；Modify `town_map.gd`、`agent_visual.gd`、`main_simulation.gd`、`observer_camera.gd`、`debug_overlay.gd`、`sound_wave_renderer.gd`、`supply_drop.gd`、`top_bar_hud.gd`；Test `tests/test_floors.gd`、`tests/test_ui.gd`、`tests/test_integration.gd`

**Interfaces:** Produces：`FloorButtons.floor_chosen(floor_index: int)` 訊號、`FloorButtons.show_floor(floor_index: int)`；`MainSimulation.view_floor: int`、`MainSimulation.set_view_floor(floor_index: int, by_player: bool = true)`（0～2，其他值夾住；`by_player` 時解除跟隨）；`TownMap.show_floor(floor_index: int)`

- [ ] **Step 1:** 測試：
  - 按鈕、`E`、`Q` 改變 `view_floor`，超出範圍不動；數字鍵仍選上帝能力
  - 看 2 樓：二樓的人可見，畫在 `street_pos()`；一樓建築內的人隱藏；街上的人可見且變暗；沒有二樓的建築變暗、裡面的人仍可見
  - 跟隨的人上樓，`view_floor` 跟著變、鏡頭在他的街道位置；玩家手動切換會解除跟隨
  - 名牌：樓上 23 人時為「樓上 23 人」，另有 4 隻殭屍時為「樓上 23 人・殭屍 4」，沒有人時只有名稱
  - **（Review Focus 4）** 跟隨的人在樓上死亡：畫面留在該層、可以切換；看 3 樓時重開：回到 1 樓，跟隨已解除
- [ ] **Step 2:** `TEST`，預期失敗。
- [ ] **Step 3:** 實作。每個樓上樓層一個 `TileMapLayer`，畫在建築的街道位置；樓上房間的實際區域不畫。樓梯用新的圖塊，能往上與只能往下的圖案不同。跑 `FONT`。
- [ ] **Step 4:** `TEST` 全過；`BENCH` ≤ 6.0。
- [ ] **Step 5:** 提交 `feat(ui): look at one floor of the town at a time`

### Task 7: 點選、觀察卡與上帝能力

**Files:** Modify `main_simulation.gd`、`god_powers.gd`、`god_cursor.gd`、`inspector_and_log.gd`；Test `tests/test_god.gd`、`tests/test_integration.gd`

**Interfaces:** Consumes：`view_floor`、`place_at`、`street_pos`

- [ ] **Step 1:** 測試：
  - 看 2 樓點醫院裡的人，選到二樓的人，不會選到正下方的人；觀察卡有「2 樓」；建築卡有「1 樓 N 人・2 樓 N 人・3 樓 N 人」
  - 看 2 樓在醫院落雷：只有二樓的人死，日誌寫「中央醫院」；箱子和送來的人在二樓，二樓的人會去拿
  - 看 2 樓在街道、民宅用能力，效果和看 1 樓相同；修門、破門不受樓層影響
  - **（Review Focus 5）** 看 3 樓時點警局、點醫院柱子、點地圖外：不選到隱形的人，沒有錯誤；警局作用在一樓
- [ ] **Step 2:** `TEST`，預期失敗。
- [ ] **Step 3:** 實作：點擊先經過 `place_at(world_pos, view_floor)`，所有地名、大門判斷用 `street_pos`。跑 `FONT`。
- [ ] **Step 4:** `TEST` 全過。
- [ ] **Step 5:** 提交 `feat(god,ui): act on the floor in view`

### Task 8: 整局統計、調整與驗收

**Files:** Modify `tests/survey.gd`、`scripts/run_survey.py`、本檔「量測紀錄」

**Interfaces:** Produces：`SURVEY` JSON 新增 `fled_upstairs`、`fled_upstairs_lived`、`fled_upstairs_died`（以 `FLEE_TO_SHELTER` 狀態上樓的人次；隔天同一時間還活著；24 小時內在樓上死亡或被感染）

- [ ] **Step 1:** 加入統計；`run_survey.py` 的 `check_outbreak` 印出並判定：比例 < 15%、全滅 ≤ 6／24、第 30 天有殭屍 ≥ 8／24、`lived` 與 `died` 各 ≥ 15%。
- [ ] **Step 2:** `OUTBREAK`、`PEACE`。`PEACE` 沿用 3b 第 10、11、13 項，第 12 項 ≥ 15／24。
- [ ] **Step 3:** 沒達標時一次改一個數值（樓梯秒數以外），用小樣本比較、用 24 局 × 100 天驗收，記下每輪。五輪仍不達標就停下來把數據交給使用者，**不要改標準**。
- [ ] **Step 4:** `BENCH` 三次中位數 ≤ 6.0；同一地圖編號跑兩次 `survey.tscn` 輸出相同。
- [ ] **Step 5:** 實際開啟遊戲：開始、切到 2 樓與 3 樓、在醫院感染一人、跟隨一個逃上樓的人。三層各截圖，確認沒有缺字、按鈕沒有重疊。
- [ ] **Step 6:** 整體審查一次，修正後重跑 `TEST`、`BENCH`；提交 `test(world): survey the upper floors`

## 量測紀錄

24 個種子 × 100 天。

| 項目 | 樓層之前 | 之後（含下表第 2 輪的改動） |
|---|---|---|
| benchmark `avg_ms` | 6.54（2026-12-27） | 4.66（三次中位數） |
| 逃跑時正朝咬他的殭屍跑 | 13%（238/1789） | 13%（499/3973） |
| 全滅／第 30 天仍有殭屍 | 0／24、15／24 | 3／24、23／24 |
| 逃上樓：活到隔天／死在樓上 | — | 76%（1608/2102）／16%（328/2102） |
| 和平 10：存活局數／第 100 天 60～300 人 | 24、24 | 24、24 |
| 和平 11：存活最少～最多（要 2 倍） | 94～178（**未達**） | 110～194（**未達**） |
| 和平 12（不低於 15/24） | 15/24 | 18/24 |
| 和平 13：有死人的搶劫／人禍死亡 | 21%／2%（**未達 3%**） | 22%／2%（**未達 3%**） |

數值調整（初始感染 0；每列只改一項，彼此不累積）：

| 輪 | 改動 | 11 最少～最多 | 12 局數 | 13 有死人的搶劫 | 13 人禍死亡 |
|---|---|---|---|---|---|
| 0 | 不改 | 115～187 | 14 | 19% | 1.7% |
| 1 | 樓梯改放在離大門最近（仍至少 6 格） | 107～181 | 9 | 24% | 2.2% |
| 2 | `LEAVE_GRIEVANCE` 60→50 | 110～194 | 18 | 22% | 1.6% |
| 3 | `EXILE_EVERY_DAYS` 3→2 | 114～189 | 19 | 18% | 1.5% |
| 4 | `FIST_DAMAGE` 15→20 | 104～174 | 12 | 27% | 2.3% |
| 5 | `RAID_EVERY_DAYS` 5→4 | 115～193 | 13 | 18% | 1.7% |

第 2、3 輪另外跑了初始感染 1，全部達標：

| 輪 | 朝殭屍跑 | 全滅 | 第 30 天有殭屍 | 活到隔天／死在樓上 |
|---|---|---|---|---|
| 2 | 13% | 3/24 | 23/24 | 76%／16% |
| 3 | 14% | 2/24 | 20/24 | 74%／17% |

使用者 2026-12-27 決定採用**第 2 輪**：`LEAVE_GRIEVANCE` 60→50。第 11 項與人禍死亡在樓層之前就未達標，這次仍未達標。
