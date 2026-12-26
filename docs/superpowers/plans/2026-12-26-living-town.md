# 小鎮活起來（3a）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 預設沒有殭屍的小鎮裡，NPC 有家、會餓、會出遠門搬糧、耕作、修門、養傷，不出手也有事情在發生。

**Architecture:** 新模組 `modules/life/`：`TownLife` 保管每一戶的存糧與住戶並推進飢餓、傷勢、耕作、修門；`LifePlanner` 只負責替選項打分數；`LifeFSM` 負責把選定的事做完。`SurvivorFSM` 仍先處理殭屍與補給箱，沒事才交給 `LifeFSM`。3b 要換掉的兩條規則獨立放在 `TownCustoms`。

**Tech Stack:** Godot 4.8（GDScript、`gl_compatibility`）、Python 3（統計腳本、字型打包）、既有的 headless 測試

**Spec:** `docs/superpowers/specs/2026-12-26-living-town-design.md`

## Global Constraints

- 預設開局沒有殭屍；`initial_infected` 預設 0，範圍 0～10（滑桿）。
- 3a 的人不拿別人家的糧，不偷、不搶。不新增上帝能力。
- NPC 只能用自己或同住的人知道的事做決定。
- 所有數值集中在 `modules/life/life_rules.gd`。
- 沒有 `ctx["life"]` 時，`SurvivorFSM` 的生活行為必須和現在相同（既有測試依賴這點）；唯一例外是 Task 2 的逃跑選門。
- 亂數只能用 `ctx["rng"]`。同一種子、同樣操作，結果相同。
- Web 單執行緒；不新增每幀的全體兩兩掃描。衡量只在起床、做完一件事、計畫行不通時進行。
- 介面文字用繁體中文，每個字都要在 `assets/fonts/ui_tc.ttf` 內。
- 做完後不停下來，在同一分支接著做 `2026-12-26-human-hearts.md`（3b）；整體審查在 3b 做完後一次進行。
- 在分支 `feat/living-town` 上工作，不推送、不合併。不要把 `Godot.app/` 加進提交。提交訊息結尾加上 `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`。

**指令**（以下簡稱 `TEST`、`FONT`，都在專案根目錄執行）：

```bash
GODOT=./Godot.app/Contents/MacOS/Godot
"$GODOT" --headless --path . res://tests/test_runner.tscn                                  # TEST，約 2 秒
.tools/venv/bin/python scripts/build_font_subset.py --source .tools/NotoSansTC.ttf         # FONT
```

`TEST` 通過：最後一行是 `Results: <N> passed, 0 failed`，且輸出沒有 `SCRIPT ERROR`。新增 `class_name` 檔案或重新打包字型後，先執行 `"$GODOT" --headless --path . --import`。新增中文字的 Task，提交前要跑 `FONT`。

## Review Focus

1. **最後一隻殭屍死了，但還有被咬的人在走動**：不可以宣布「疫情肅清」。→ Task 1
2. **搬糧的人在路上被劈死或變殭屍**：家人要知道這批糧不會來了，否則永遠沒人再出門。→ Task 5
3. **修門修到一半，玩家破門或修門**：進度歸零，不可讓門一碰就好或多修一次。→ Task 3
4. **半夜在擠滿人的屋裡感染一個人**：屋裡的人逃出去，那一戶的名單正確，沒有錯誤。→ Task 5
5. **人口設到 1000，超過全鎮容量**：沒有家的人能露宿、找地方住，不出錯。→ Task 5

## File Structure

| 檔案 | 責任 |
|---|---|
| `modules/life/life_rules.gd`（新） | 所有數值常數 |
| `modules/life/household.gd`（新） | 一戶（一棟建築）的存糧、住戶、在途的糧、修門進度、已知情報 |
| `modules/life/town_customs.gd`（新） | 3b 會換掉的兩條規則：可以拿誰的糧、收不收人 |
| `modules/life/town_life.gd`（新） | 所有住戶；起床、進食、飢餓、傷勢、耕作、修門的推進；糧食帳 |
| `modules/life/life_planner.gd`（新） | 列出可行選項、打分數、選一個 |
| `modules/life/life_fsm.gd`（新） | 走路、裝卸糧、睡覺、借住、工作、搬家 |
| `tests/test_flee.gd`、`tests/test_life.gd`、`tests/test_life_fsm.gd`（新） | 加入 `test_runner.gd` 的 `SUITES` |
| `tests/survey.gd`、`tests/survey.tscn`、`scripts/run_survey.py`（新） | 多種子整局統計 |

---

### Task 1: 沒有殭屍的開局

**Files:**
- Modify: `modules/core/sim_config.gd`、`modules/ui/param_drawer.gd`、`modules/timeline/simulation_clock.gd`、`main/main_simulation.gd`、`tests/benchmark.gd`
- Test: `tests/test_core.gd`、`tests/test_timeline.gd`、`tests/test_integration.gd`

**Interfaces:**
- Produces:
  - `SimulationClock.outbreak_day: int`（0＝沒有爆發）、`note_outbreak() -> bool`（剛爆發時回傳 true）、`get_outbreak_age() -> int`（爆發當天為 1，沒有爆發為 0）
  - `check_end_condition(human_count, zombie_count, converting_count, events) -> StringName`：簽章不變，新增結果 `&"town_dead"`；第三個參數改傳「轉化中＋已感染」的人數
  - `get_population_counts()` 多一個鍵 `infected: int`（被咬但還在走動的人）

- [ ] **Step 1: 寫會失敗的測試。**

`test_core.gd`：`initial_infected` 的預設與重設改為 0；設為 0 後 `sanitize()` 仍為 0；設為 −3 時夾到 0。

`test_timeline.gd`，取代「Humans win path on fresh reset」一段：

```gdscript
clock.reset()
runner.assert_eq(clock.check_end_condition(5, 0, 0, bus), &"", "peace is not an eradication")
runner.assert_eq(clock.get_outbreak_age(), 0, "no outbreak yet")
runner.assert_true(clock.note_outbreak(), "first zombie starts the outbreak")
runner.assert_true(not clock.note_outbreak(), "an ongoing outbreak is not announced again")
runner.assert_eq(clock.get_outbreak_age(), 1, "outbreak day counts as day 1")
runner.assert_eq(clock.check_end_condition(5, 0, 1, bus), &"", "a bitten survivor delays humans_win")
runner.assert_eq(clock.check_end_condition(5, 0, 0, bus), &"humans_win", "outbreak ends with humans_win")
runner.assert_eq(clock.get_outbreak_age(), 0, "eradication clears the outbreak")
runner.assert_eq(clock.check_end_condition(0, 0, 0, bus), &"", "humans gone re-arms the outcome")
runner.assert_eq(clock.check_end_condition(0, 0, 0, bus), &"town_dead", "an empty town without zombies has its own outcome")
```

`test_integration.gd`：

| 測試標籤 | 斷言 |
|---|---|
| `default start is peaceful` | 預設參數：殭屍 0；日誌含 `對外道路全部中斷`、不含 `零號病人`；推進 20 天後橫幅為空、`evolution_manager.unlocked_tier == 0` |
| `infected start still announces patient zero` | `initial_infected = 1` 時日誌兩行都有，推進一步後 `clock.outbreak_day == 1` |
| `infecting a peaceful town starts the outbreak` | 第 20 天感染一人，推進 2 小時：日誌含 `爆發`，且 `get_outbreak_age()` 為 1 |
| `eradication resets evolution` | 爆發後把 `unlocked_tier` 設為 2、清掉所有殭屍與感染者並推進一步：橫幅含 `疫情肅清`，`unlocked_tier == 0` |

- [ ] **Step 2:** 執行 `TEST`，預期上述測試 FAIL。
- [ ] **Step 3: 實作。**
  - 滑桿範圍 0～10。
  - 重新啟用判定：上次結局是 `zombies_win` 或 `town_dead` 時，`human_count > 0` 就重新啟用；上次是 `humans_win` 時，`zombie_count > 0` 或 `human_count == 0` 就重新啟用。重新啟用的那次呼叫回傳 `&""`。
  - `step_frame()` 發現殭屍數大於 0 就呼叫 `note_outbreak()`，回傳 true 時寫日誌 `爆發：第一隻殭屍出現在%s附近`（地點用 `nearest_place_name()`）。
  - `_on_day_passed` 改傳 `get_outbreak_age()` 給 `evolution_manager.on_day_passed()`；為 0 時不呼叫。`humans_win` 時呼叫 `evolution_manager.reset()`。
  - 開場日誌固定為 `[Day 1 02:00] 對外道路全部中斷，不再有物資送進小鎮`；初始感染數大於 0 才加原本的零號病人那一行。
  - `town_dead` 橫幅：`第 %d 天，小鎮裡已經沒有人了（累積死亡 %d）`，後面照舊接出手統計。
  - `benchmark.gd` 明確設 `initial_infected = 1`，讓數字能和舊紀錄比較。
- [ ] **Step 4:** 執行 `FONT`、`--import`、`TEST`，預期全數通過。既有測試中原本依賴預設有殭屍的，在測試裡明確設 `initial_infected = 1`，不放寬斷言。
- [ ] **Step 5:** 提交：`feat(timeline,main): start without zombies and tie outcomes to outbreaks`

---

### Task 2: 逃跑變聰明

**Files:**
- Modify: `modules/ai/survivor_fsm.gd`
- Test: `tests/test_flee.gd`（新，加入 `SUITES`）

**Interfaces:**
- Produces: `SurvivorFSM.is_door_reachable_first(agent: Agent, building: BuildingZone, zombies: Array[Agent], is_night: bool, zombie_speed_mult: float) -> bool`；`_flee_outdoors_away_from_threat()` 改收所有看得到的殭屍 `threats: Array[Agent]`，取代 `nearest_zombie`

- [ ] **Step 1: 寫會失敗的測試。** 用 `test_supplies.gd` 的場景建法。`house` 為任一間民宅，人站在門外 100 px 的路線上。

| 測試標籤 | 設定 | 斷言 |
|---|---|---|
| `zombie at the door rules it out` | 殭屍站在門外一格 | `is_door_reachable_first()` 為 false；`decide()` 後 `target_building != house` |
| `zombie on the way rules it out` | 殭屍在人與門中間，離人 40 px | 同上 |
| `zombie behind does not matter` | 殭屍在人的另一側 60 px | 為 true，`target_building == house` |
| `flees from the whole group` | 所有門都破壞；殭屍在左方 40 px 與上方 50 px | 路徑終點離兩隻殭屍都比現在遠 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 對每隻**沒有被牆擋住**的可見殭屍，符合任一條件就排除那扇門：
  1. 殭屍到門的直線距離 ÷ 殭屍速度 ≤ 人到門的直線距離 ÷ 人的速度。
  2. 人→門與人→殭屍的方向內積大於 0.5，而且殭屍比門近。

  戶外逃跑方向是每隻殭屍「遠離方向 ÷ 距離」的總和；候選方向與找落點的方式沿用現有做法，但只接受不會更靠近最近那隻殭屍的落點，都不行才用原本的最後手段。
- [ ] **Step 4:** 執行 `TEST`，預期全數通過（含既有 `test_ai.gd` 第 11、12、15 段）。
- [ ] **Step 5:** 提交：`feat(ai): flee to doors survivors can reach before the zombies`

---

### Task 3: 住處、糧食、飢餓、傷勢與修門

**Files:**
- Create: `modules/life/life_rules.gd`、`household.gd`、`town_customs.gd`、`town_life.gd`、`tests/test_life.gd`
- Modify: `modules/agents/agent.gd`、`modules/agents/agent_stats.gd`、`modules/world/town_map.gd`

**Interfaces:**
- Consumes: 無
- Produces:
  - `LifeRules` 常數：`TARGET_DAYS := 10.0`、`FARM_FOOD_PER_HOUR := 0.5`、`CARRY_MAX := 30.0`、`RESERVE_PER_RESIDENT := 5.0`、`HUNGRY := 2.0`、`WEAK := 5.0`、`STARVING := 8.0`、`STARVE_DAMAGE := 12.0`、`WOUNDED_HP := 60.0`、`SLOW_FACTOR := 0.7`、`HEAL_PER_DAY := 8.0`、`HOSPITAL_HEAL_PER_DAY := 25.0`、`ACCIDENT_CHANCE := 0.01`、`ACCIDENT_DAMAGE := 40.0`、`REPAIR_PER_HOUR := 30.0`、`WAKE_FROM := 5.0`、`WAKE_TO := 7.0`、`HOME_HOUR := 18`、`CAMP_HOUR := 21`、`NEAR_PX := 240.0`、`FORGET_DAYS := 10.0`，以及 `starting_food(building: BuildingZone, rng) -> float`（數值見規格第 4 節）
  - `AgentStats.hunger: float`、`carried_food: float`；`get_move_speed()` 在人類 `hunger >= 5` 或 `hp < 60` 時 ×0.7（不重複相乘）
  - `Agent.home: BuildingZone`、`next_wake: float`、`worked_today: bool`；`apply_bite_or_damage(..., cause: StringName = &"killed")` 多一個選填參數
  - `Household`：`building`、`food: float`、`residents: Array[Agent]`、`incoming: Dictionary`（`agent_id → 份數`）、`repair_progress: float`、`days_of_food() -> float`（含在途；沒有住戶時為 `INF`）、`guest_space() -> int`（容量 − 住戶數 − 屋內非住戶）
  - `TownCustoms.takeable(household: Household, agent: Agent) -> float`、`TownCustoms.accepts_newcomer(household: Household, agent: Agent) -> bool`（皆 static；3a 不看 `agent`，留給 3b 用）
  - `TownLife extends RefCounted`：`signal logged(key: String, text: String)`、`setup(town: TownMap, rng: RandomNumberGenerator) -> void`、`reset() -> void`、`household_of(building: BuildingZone) -> Household`、`settle(agent: Agent, building: BuildingZone) -> bool`、`leave_home(agent: Agent) -> void`、`forget(agent: Agent) -> void`、`nearest_with_space(pos: Vector2) -> BuildingZone`、`tick(agents: Array[Agent], day_float: float, hours: float, rng) -> void`、`total_food(agents) -> float`、`initial_food`／`farmed_food`／`eaten_food`／`lost_food: float`
  - `TownMap.farmland_rect: Rect2i`

- [ ] **Step 1: 寫會失敗的測試**（`tests/test_life.gd`，加入 `SUITES`）。

```gdscript
# 住處與習俗
runner.assert_true(life.settle(a, house), "a survivor moves in")
runner.assert_eq(a.home, house, "home is remembered")
runner.assert_eq(TownCustoms.takeable(own, a), own.food, "own pantry is open")
runner.assert_eq(TownCustoms.takeable(neighbour_with_residents, a), 0.0, "neighbours' food is off limits")
runner.assert_eq(TownCustoms.takeable(vacant, a), vacant.food, "an empty house is fair game")
runner.assert_eq(TownCustoms.takeable(market_with_10_residents, a), 2950.0, "the market keeps 5 days per resident")
```

| 測試標籤 | 斷言 |
|---|---|
| `opening stock` | 民宅皆在 60～200；超市 3000；農場 400；醫院、總站、監獄、軍械庫各 200；同種子兩次結果相同 |
| `accepts newcomers` | 農場有空位為 true；空屋為 true；住戶加一後每人不足 5 份為 false；滿員為 false |
| `eats one ration at wake-up` | 推進一天：存糧少 1、`hunger` 由 1 變 0 |
| `short rations are shared evenly` | 4 人、存糧 2：每人 `hunger == 0.5`、存糧 0，不論起床順序 |
| `traveller eats from the pack` | 不在家附近、背 3 份：推進一天背 2 份、家裡不變 |
| `starves in about 16 days` | 滿血、沒有任何糧：第 15 天仍活著，第 17 天前死亡，死因 `&"starved"` |
| `starving bitten survivor turns` | 已感染者餓到 hp 歸零：`is_converting == true` |
| `fed wounds heal` | hp 50 吃飽一天為 58；在醫院為 75；`hunger >= 2` 時不回復 |
| `accidents never kill` | hp 10、`worked_today`、以必中的亂數推進：hp 為 1 |
| `weak and wounded walk slower` | 只虛弱、只受傷、兩者皆有，速度都是原本的 0.7 倍 |
| `farm work feeds the farm` | 1 人 `WORK_FARM` 狀態 12 小時：農場 +6；虛弱者 +3 |
| `breached door needs a full repair` | 門 180 hp 被破壞，1 人修 5 小時仍 `is_breached()`；滿 6 小時後 `door_hp == max_door_hp`，殭屍過不去 |
| `god resets repair progress` | 修 3 小時後 `damage_building_door(..., &"god")` 或 `repair_building_door()`：`repair_progress == 0` |
| `food books balance` | 20 人過 30 天（含死亡與耕作）：`initial + farmed == eaten + lost + total_food`，誤差小於 0.01 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL（類別不存在）。
- [ ] **Step 3: 實作。** 需要照做的規則：
  - `tick()` 對每個活人用 `next_wake` 判斷起床；起床時刻由 `agent_id` 換算到 05:00～07:00 之間的固定值。一次推進多天時逐日處理。
  - 起床順序：判定昨天的意外 → 進食 → 更新飢餓 → 回復或餓死扣血 → 清除 `worked_today`。
  - **在家**指人在家裡，或離家門 240 px 內。平分的份量＝存糧 ÷ 今天還沒吃的在家住戶數，最多 1。
  - 耕作與修門由 `tick()` 依角色狀態 `WORK_FARM`、`REPAIR_DOOR` 按小時累加，虛弱者減半。沒破的門直接加 `door_hp`；破門累加 `repair_progress`，滿了才呼叫 `town.repair_building_door()`。
  - `TownLife` 監聽 `SimEvents.building_breached` 清除進度；`TownMap.repair_building_door()` 發出新訊號 `door_repaired(building: BuildingZone)`，也清除進度。
  - `forget()`：移出住戶、清掉該人的在途量。死在家裡（或離家 240 px 內）時身上的糧歸還家裡，否則計入 `lost_food`。
  - 日誌由 `logged` 發出：`%s有 %d 人餓死`（同地點同一天共用一個 key）、`%s的存糧見底了`（由有到無時一次）、`%s的大門修好了`、`%s的住戶全部搬走了`。
- [ ] **Step 4:** 執行 `FONT`、`--import`、`TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(life): add households, food, hunger, wounds, and door repair`

---

### Task 4: 替選項打分數

**Files:**
- Create: `modules/life/life_planner.gd`
- Modify: `modules/agents/agent.gd`、`modules/life/household.gd`
- Test: `tests/test_life.gd`

**Interfaces:**
- Consumes: Task 3 的 `TownLife`、`Household`、`TownCustoms`、`LifeRules`
- Produces:
  - `LifePlanner.Task { WANDER, FETCH_FOOD, FARM, REPAIR, REST, MOVE }`
  - `LifePlanner.choose(agent: Agent, life: TownLife, town: TownMap, day_float: float, rng: RandomNumberGenerator, danger_outside: bool) -> Dictionary`，鍵為 `task: int`、`target: BuildingZone`（可為 null）、`scores: Dictionary`（`Task → 分數`，3b 的觀察卡會用）
  - `LifePlanner.trip_days(from: Vector2, to: Vector2, stats: AgentStats) -> float`：直線距離 × 1.25 ÷（白天速度 × 16 小時）
  - `Agent.known_empty: Dictionary`、`Household.known_empty: Dictionary`（`building_id → 得知的 day_float`）、`Agent.known_places`／`Household.known_places: Dictionary`（`building_id → 看到時是否沒有住戶`）、`TownLife.share_news(agent: Agent) -> void`（人與家互相合併，取較新的）
  - `Agent.task: int`、`task_target: BuildingZone`

- [ ] **Step 1: 寫會失敗的測試。** 把亂數幅度參數設為 0 來比較。

| 測試標籤 | 斷言 |
|---|---|
| `full pantry stays home` | 每人 12 天的糧、健康、門完好：`WANDER` |
| `short pantry sends someone` | 每人 2 天：`FETCH_FOOD`，目標為超市或農場 |
| `enough people already out` | 其他人的 `incoming` 補足到 10 天：不是 `FETCH_FOOD` |
| `known empty place is skipped for 10 days` | 超市標記撲空：9 天後仍不選，11 天後可選 |
| `does not know a far empty market` | 超市實際存糧 0，但這家沒人去過：仍會選超市 |
| `vacant house must be seen first` | 近處空屋有糧但不在 `known_places`：不選；加入後會選 |
| `farm resident farms` | 農場住戶、健康、存糧足：`FARM`；別處住戶永遠不會是 `FARM` |
| `broken door comes first` | 家門破了、存糧足：`REPAIR`；已有 3 人在修則不是 |
| `wounded rest` | hp 40、家裡有糧：`REST`；1 天路程內的醫院有借住空位時，目標為醫院 |
| `nowhere to get food means moving` | 家裡 0 糧、超市與農場都標記撲空、農場有空位：`MOVE`，目標為農場 |
| `homeless look for a home` | `home == null`：`MOVE` |
| `danger keeps the fed indoors` | `danger_outside`：家裡有糧時只會是 `REST` 或 `WANDER`；家裡沒糧且 `hunger >= 2` 時可以是 `FETCH_FOOD` |
| `brave go further` | 其他條件相同，`nerve` 1.0 的 `FETCH_FOOD` 分數高於 0.2 的 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 起始公式如下，每項再加 0～10 的亂數；不可行的選項不列入。`缺 = clamp(1 − days_of_food/10, 0, 1)`，`餓 = clamp(hunger/5, 0, 1)`，`遠 = trip_days`。權重放在 `LifeRules`。

| 選項 | 分數 | 可行條件 |
|---|---|---|
| `FETCH_FOOD` | 40·缺 + 30·餓 + 15·nerve − 5·遠 | 有家、`10×住戶 − 存糧 − 在途 > 0`、有可拿且未知為空的地點、`hp ≥ 60` 或家裡沒糧；`danger_outside` 時還要家裡沒糧且 `hunger ≥ 2` |
| `FARM` | 45 + 15·fitness | 家在農場、沒有 `danger_outside`、`hp ≥ 60`、`hunger < 8` |
| `REPAIR` | 破門 70；受損 20·(1 − hp 比例) + 10·skill | 家門受損、沒有 `danger_outside`、已在修的人少於 3 |
| `REST` | 受傷 60；只虛弱 35 | 受傷或虛弱、家裡有糧 |
| `MOVE` | 無家 80；其他 50·餓 + 20·trust − 5·遠 | 無家，或家裡沒糧且沒有可行的 `FETCH_FOOD`；`danger_outside` 時還要 `hunger ≥ 2` |
| `WANDER` | 10 | 永遠可行 |

  搬糧目標取 `min(30, 認為可拿的量) − 5·遠` 最大者；人只知道超市與農場的開局存糧，以及 `known_places` 裡看到時沒有住戶的建築。搬家目標依序考慮農場、`known_places` 裡的空屋、`known_places` 裡的其他住家，排除 10 天內被拒絕過的。
- [ ] **Step 4:** 執行 `TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(life): let each survivor weigh what to do next`

---

### Task 5: 把事情做完，接上主場景

**Files:**
- Create: `modules/life/life_fsm.gd`、`tests/test_life_fsm.gd`
- Modify: `modules/ai/survivor_fsm.gd`、`modules/ai/ai_scheduler.gd`、`main/main_simulation.gd`、`tests/test_runner.gd`
- Test: 另加 `tests/test_integration.gd`

**Interfaces:**
- Consumes: Task 3、4 的全部介面
- Produces:
  - `LifeFSM.act(agent: Agent, ctx: Dictionary) -> void`；`ctx` 新增 `"life": TownLife`、`"day_float": float`、`"hour": int`
  - 狀態：`&"SLEEP"`（在屋內）、`&"CAMP"`（露宿）、`&"GO_HOME"`、`&"TRAVEL"`（搬糧去程、搬家、就醫）、`&"HAUL"`（帶糧回家）、`&"WORK_FARM"`、`&"REPAIR_DOOR"`、`&"REST"`；閒晃沿用 `&"IDLE_WANDER"`
  - `MainSimulation.town_life: TownLife`

- [ ] **Step 1: 寫會失敗的測試**（`tests/test_life_fsm.gd`，加入 `SUITES`；沿用 `test_supplies.gd` 的場景建法，再加上 `TownLife`）。

| 測試標籤 | 斷言 |
|---|---|
| `sleeps at home at night` | 離家 200 px 的人從 18:00 推進到 23:00：`current_building == home`、狀態 `SLEEP`；隔天 07:30 前已離開 `SLEEP` |
| `fetches food and brings it home` | 家裡 0 糧、超市有糧：10 天內家裡存糧增加，`incoming` 清空，帳目仍平衡 |
| `leaves with a fair share only` | 4 人、存糧 8：第一個出門的人最多帶 2 份 |
| `traveller sleeps as a guest` | 21:00 在途中、240 px 內有借住空位：進入該建築，主人家存糧不變；沒有空位則 `CAMP` |
| `guests never take a resident's bed` | 容量 5、住戶 5 人都不在家：旅人不能借住 |
| `empty-handed trip is remembered` | 超市實際為空：回家後 `known_empty` 有超市，同住的人不再選它 |
| `news travels only with people` | 上一項的人回到家之前，同住的人仍可能選超市 |
| `moving in is decided at the door` | 目的地在途中住滿：不加入，重新衡量，沒有錯誤 |
| `zombie interrupts, then resumes` | 搬糧途中出現殭屍：狀態為逃跑、`carried_food` 不變；殭屍消失後繼續原本的任務 |
| `dead carrier frees the errand` | 搬糧的人死亡、變殭屍各一次：`incoming` 沒有他，同住的人可再選 `FETCH_FOOD` |
| `crate still comes first` | 起床後 240 px 內有用得上的補給箱：狀態 `FETCH_SUPPLY`，之後恢復任務 |

`tests/test_integration.gd`：

| 測試標籤 | 斷言 |
|---|---|
| `everyone starts with a home` | 預設參數：每個人都有 `home`，沒有一戶超過容量 |
| `night empties the streets` | 預設參數、第 2 天 23:00：狀態不是 `TRAVEL`／`HAUL`／`CAMP` 的人裡，九成以上在屋內 |
| `infecting a full house is safe` | 夜裡感染最擠那一戶的一人，推進 12 小時：沒有錯誤，該戶住戶名單只含活著的人類 |
| `a thousand people is safe` | 人口 1000、10 倍速推進 5 天：沒有錯誤，有人 `CAMP`，沒有一戶超過容量 |
| `sent survivors find homes` | 送 10 人，推進 10 天：至少 8 人有 `home` |
| `restart mid-journey is safe` | 第 5 天重開：無殘留的住戶、在途量與舊存糧，再推進 2 天沒有錯誤 |
| `same seed, same story` | 同種子兩次推進 15 天：人口、總存糧、死亡數完全相同 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 需要照做的規則：
  - `SurvivorFSM._decide_survivor()`：有 `ctx["life"]` 時，在威脅與補給箱都處理完之後呼叫 `LifeFSM.act()`，取代「白天離開掩體閒晃」與 `IDLE_WANDER`。在軍械庫或監獄補彈時照舊留在屋內。
  - `danger_outside`：在屋內時，家門 150 px 內有活殭屍，**不套用牆壁遮蔽**。
  - 到達地點＝離門外那格 20 px 內；在門口裝卸糧，不必進屋。只有睡覺、休養與借住才進屋，要用 `BuildingZone.enter()`。
  - 重新衡量的時機：起床、任務完成、目標不可行。逃跑結束後不重新衡量，繼續原任務。
  - 選定 `FETCH_FOOD` 時登記 `incoming`（預計裝的量 − 來回口糧）；卸糧、死亡、搬家、放棄時清除。出門口糧取「來回天數」與「存糧 ÷ 住戶數」較小者。
  - 白天工作到 18:00 回家；旅人走到 21:00。出門途中每次決策把 240 px 內的建築與當下有沒有住戶記進 `known_places`。
  - 家門破了而晚上進不了屋時，先找借住，沒有就 `CAMP`。
  - `MainSimulation`：開局先依規格第 4 節分配住處，再開始模擬；`step_frame()` 在 AI 之前呼叫 `town_life.tick()`；`_remove_dead()` 與轉化時呼叫 `forget()`；`logged` 接到 `upsert_log()`，開頭加 `[時間] `。
- [ ] **Step 4:** 執行 `FONT`、`--import`、`TEST`，預期全數通過（含所有既有 AI、補給、上帝能力測試）。
- [ ] **Step 5:** 提交：`feat(life,ai,main): survivors sleep, haul food, farm, repair, and move`

---

### Task 6: 介面

**Files:**
- Modify: `modules/ui/top_bar_hud.gd`、`modules/ui/inspector_and_log.gd`、`modules/agents/agent_visual.gd`、`main/main_simulation.gd`
- Test: `tests/test_ui.gd`、`tests/test_integration.gd`

**Interfaces:**
- Produces: `TopBarHUD.update_status(..., food_days: float = -1.0)`（負數不顯示）；`InspectorAndLog.life: TownLife`、`inspect_building(building: BuildingZone) -> void`；`AgentVisual.set_carrying(carrying: bool) -> void`

- [ ] **Step 1: 寫會失敗的測試。**

| 測試標籤 | 斷言 |
|---|---|
| `HUD shows days of food` | `food_days = 6.4` 時文字含 `存糧 6 天`；套用主題後上方列最小寬度 ≤ 1264 |
| `agent card shows errand and home` | 搬糧途中的人：卡片含 `出門搬糧 → 大型量販超市`、`家：民宅 07`、`背著 12 份`、`挨餓（2）`；超市名稱以地圖實際名稱為準 |
| `building card shows the pantry` | 卡片含建築名、`住戶 14 / 20（在家 9）`、`存糧 21 份（約 1.5 天）`、`大門 180 / 200` |
| `clicking a building inspects it` | 觀察模式點屋內空地：顯示建築卡；點到人仍顯示人；點空地清空卡片 |
| `card follows the pantry live` | 顯示建築卡時改變存糧，`step_frame()` 後數字更新 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 版面依規格第 7 節。飢餓文字：不到 2 為 `吃得飽`，2 起 `挨餓（N）`，5 起 `虛弱（N）`，8 起 `快餓死（N）`。背著糧時在小人背後畫 4×4 px 的棕色麻袋。觀察卡加高時，事件日誌在 1280×720 下至少還有 130 px 高。
- [ ] **Step 4:** 執行 `FONT`、`--import`、`TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(ui): show food, homes, and errands`

---

### Task 7: 整局統計、調整數值與驗證

**Files:**
- Create: `tests/survey.gd`、`tests/survey.tscn`、`scripts/run_survey.py`
- Modify: `modules/life/life_rules.gd`（只調數值）、本檔的「量測紀錄」

**Interfaces:**
- Produces: `python3 scripts/run_survey.py --godot <path> --seeds 24 --days 100 --infected 0`：同時執行「CPU 核心數 − 3」個 Godot 行程，印出每局一行與總結，並標出是否達到規格第 8 節第 10、11 項

- [ ] **Step 1:** 寫 `survey.gd`：參數為種子、天數、初始感染數；10 倍速、每步 1/60 秒，不出手推進，最後印一行 JSON：每天的人類、殭屍、總存糧；第一個餓死的日子；結局與日期；死因統計；逃跑時被咬的次數，以及其中「前進方向與咬人殭屍方向的內積大於 0.3」的次數。輸出含 `SCRIPT ERROR` 時，`run_survey.py` 以失敗結束。
- [ ] **Step 2:** 執行 `--infected 0`。達標條件：24 局都沒有滅亡；至少 20 局第 100 天有 100～300 人；每局第一個餓死的人在第 15～40 天。
- [ ] **Step 3:** 執行 `--infected 1`。達標條件：人類全滅日期的中位數（撐過 100 天的局以 100 計）晚於第 26 天；逃跑時正朝咬他的殭屍跑的比例低於 15%。
- [ ] **Step 4:** 沒達標時只調 `LifeRules` 的數值，一次改一項，並在下表記錄改了什麼、為什麼。同一項目調整五輪仍不達標，就停下來把數據交給使用者決定，**不要改標準**。
- [ ] **Step 5:** 效能：`benchmark.tscn` 連跑三次取中位數（依序跑，不要和其他工作同時跑）。`avg_ms` 要 ≤ 6.0；另外記錄 `initial_infected = 0` 的數字。超過時先量出是哪一段變慢再修。
- [ ] **Step 6:** 開啟遊戲實際看一局：第 1 天夜裡、第 10 天、第 40 天各截一張圖，點一個搬糧的人和一間民宅。再感染一人，看爆發是否正常。確認文字沒有缺字、工具列與側欄沒有重疊。
- [ ] **Step 7:** `TEST` 全數通過後提交：`test(life): add whole-game survey and tune food`

## 量測紀錄

| 項目 | 之前 | 之後 |
|---|---|---|
| 初始感染 1、不出手：全滅的中位數 | 第 26 天（24 局中 21 局全滅） | 第 66 天（24 局中 17 局全滅） |
| 逃跑時正朝咬他的殭屍跑 | 46%（7 局） | 35%（24 局）**未達 < 15%** |
| 不出手、無殭屍：第 100 天存活 | — | 中位數 176（130～213），0 局滅亡 |
| 第一個人餓死 | — | 第 20～33 天 |
| benchmark `avg_ms`／`p95_ms` | 5.046／7.276 | 5.956／9.667（五次中位數）；初始感染 0：5.019／7.046 |

數值調整：無，`LifeRules` 用原值就通過第 10 項。

逃跑那一項：同一把尺（7 局）量改版前是 50%（看下一個路點）、39%（看路徑終點），改版後 34%、31%。
做過的改動：只挑得及進門的屋子、整條路線避開殭屍、不先退回格子中心。讓逃跑中的人更常重新決定反而變差（49%），已撤回。

### 逃跑再修正（2026-12-27）

同一組 24 局、100 天、初始感染 1：

| 項目 | 修正前 | 只有聰明選路 | 最後：反應因人而異 |
|---|---|---|---|
| 逃跑時正朝咬他的殭屍跑（比例） | 34%（2362/6924） | 25%（34/135） | **13%（238/1789）達標** |
| 同上，每局次數 | 98.4 | 1.4 | 9.9 |
| 逃跑時被咬，每局次數 | 288.5 | 5.6 | 74.5 |
| 全滅的局數 | 18/24 | 0/24 | 0/24 |
| 第 30 天還有殭屍的局數 | 19/24 | 1/24 | 15/24 |
| 第 100 天人類（中位數） | 0 | 162 | 154（90～206） |
| benchmark `avg_ms`／`p95_ms` | 5.78／9.05 | 6.04／10.59 | 6.54／9.21（標準 6.0，**超過 9%**） |

無殭屍的局結果和修改前逐字相同。

診斷：57% 是屋內的人不看殭屍、直衝大門；28% 是沒有安全路線時硬選第一個方向。

留下的改動：
- 膽量 0.5 以上：沒有安全路線時，模擬殭屍一路追來再比較各條路；附近有殭屍而且眼前的路不再安全時多看兩次；聽得到 48px 內牆後的殭屍；走投無路時往後退。
- 膽量低於 0.5（約四成的人）：先嚇得動不了 1～4 秒，之後亂跑或縮到牆角，但不朝近處的殭屍起步。使用者 2026-12-27 選的方向，因為只有聰明選路時疫情擴散不起來。

試過沒用、已撤回：記住被牆擋住的殭屍、不輕易改變路線（每局被咬變成約 3 倍）、每 0.2 秒就重看一次。
慌張門檻 0.6：21%，9/24 全滅，太致命。8～12 局的小樣本會在 12%～21% 之間跳，只能用來比較，驗收一定要跑滿 24 局 × 100 天。
