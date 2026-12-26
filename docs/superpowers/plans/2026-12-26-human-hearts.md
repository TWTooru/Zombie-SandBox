# 人心（3b）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 據點有頭目、會分糧與收留，也會有人偷、搶、趕人、推翻頭目；點一個人看得到他為什麼這樣做。

**Architecture:** 接在 3a 的 `modules/life/` 上。`Household` 多記頭目、仇、人情與見聞；`Leadership` 處理頭目的所有決定；`Thievery` 處理偷竊；`RaidBoard` 管搶劫從召集到回家；`Clash` 只算打鬥。`TownCustoms` 的兩條規則改由頭目決定，簽章不變。每日的事在 `TownLife.tick()` 的早上結算，打鬥每小時結算。

**Tech Stack:** Godot 4.8（GDScript、`gl_compatibility`）、Python 3、既有的 headless 測試

**Spec:** `docs/superpowers/specs/2026-12-26-human-hearts-design.md`（數值以規格為準，本計畫不重抄）

**前置：** `docs/superpowers/plans/2026-12-26-living-town.md` 全部完成，且它的「量測紀錄」已填好。

## Global Constraints

- 3a 的 Global Constraints 全部沿用，除了「不拿別人家的糧，不偷、不搶」這一條由本計畫取代。
- 3b 的數值全部放在 `modules/life/social_rules.gd`，名稱與值依規格第 4～8 節。
- 人只能用自己、同住的人知道的事做決定。沒被抓的小偷只有玩家看得到。
- 不建立人對人的關係表：每人只有最多 3 位親近的人、一個對頭目的不滿。
- 糧食總帳在每一種新行為之後都要平衡：`initial + farmed == eaten + lost + total_food`。
- `TEST`、`FONT`、`--import`、提交訊息結尾，都和 3a 計畫相同。

## Review Focus

1. **帶隊的頭目在半路被劈死、變殭屍**：隊伍解散回家，隔天早上據點有新頭目。→ Task 5
2. **到達前目標已經沒人住或沒糧**：直接拿剩下的，或空手回家並記得那裡沒糧，不能卡在門口。→ Task 5
3. **兩個據點同時互相搶劫**：守方只算在家的人，兩邊都能結束，糧食總量不變。→ Task 5
4. **被趕走的人正有在途的糧，或正是別人親近的人**：在途量清掉、親近名單不留下已死或失效的人。→ Task 3
5. **玩家正看著一個人的觀察卡時，他換了據點、當上頭目或變成殭屍**：卡片立即正確，不顯示舊原因。→ Task 6

## File Structure

| 檔案 | 責任 |
|---|---|
| `modules/life/social_rules.gd`（新） | 3b 所有數值常數 |
| `modules/life/leadership.gd`（新） | 頭目的產生、分糧、收留、給糧、求助、處罰、趕人、推翻、不滿 |
| `modules/life/thievery.gd`（新） | 誰會偷、被抓的機率、偷竊的結果 |
| `modules/life/clash.gd`（新） | 戰力、回合、勝負；不知道搶劫與糧食 |
| `modules/life/raid_board.gd`（新） | 選目標、召集、集合、打鬥、搬糧、解散 |
| `modules/life/reasons.gd`（新） | 把分數的組成轉成平常的話 |
| `household.gd`、`town_life.gd`、`town_customs.gd`、`life_planner.gd`、`life_fsm.gd`（改） | 接上以上模組 |
| `tests/test_hearts.gd`、`tests/test_raids.gd`（新） | 加入 `SUITES` |

---

### Task 1: 良心、頭目、分糧與不滿

**Files:**
- Create: `modules/life/social_rules.gd`、`modules/life/leadership.gd`、`tests/test_hearts.gd`
- Modify: `modules/agents/agent_stats.gd`、`modules/agents/agent.gd`、`modules/life/household.gd`、`modules/life/town_life.gd`

**Interfaces:**
- Consumes: 3a 的 `TownLife`、`Household`
- Produces:
  - `AgentStats.conscience: float`（在其他個性之後擲）、`standing: float`、`grievance: float`、`grievance_reason: StringName`（累計最多的原因：`&"hungry"`、`&"unfair"`、`&"exile"`、`&"strangers"`、`&"raid"`）
  - `Agent.close_ids: Array[int]`（最多 3）、`Agent.last_home_id: int`
  - `Household.leader: Agent`、`acting_leader() -> Agent`（在家的頭目，否則在家聲望最高者，沒人在家為 null）
  - `Leadership`（static）：`Policy { SHARE, WORKERS, CRONIES }`、`policy_of(leader: Agent) -> int`、`elect(household: Household) -> Agent`、`ration_for(household: Household, agent: Agent, uneaten: Array[Agent]) -> float`、`add_grievance(agent: Agent, amount: float, reason: StringName) -> void`
  - `TownLife.agent_by_id(id: int) -> Agent`（找不到或已死為 null）

- [ ] **Step 1: 寫會失敗的測試**（`tests/test_hearts.gd`，加入 `SUITES`）。

| 測試標籤 | 斷言 |
|---|---|
| `conscience is rolled` | 1000 人都在 0.2～1.0；同種子結果相同 |
| `most respected leads` | 聲望 20、12、8 三人：`elect()` 選 20 的；一人獨居沒有頭目 |
| `leader is replaced next morning` | 頭目死亡、變殭屍、搬走各一次：隔天早上 `leader` 是剩下聲望最高的人，所有住戶不滿歸零 |
| `popularity alone changes nothing` | 有人聲望超過頭目，過 3 天頭目不變 |
| `someone acts for an absent leader` | 頭目離家 1000 px：`acting_leader()` 為在家聲望最高者 |
| `policy follows conscience` | 0.6 → `SHARE`、0.59 與 0.4 → `WORKERS`、0.39 → `CRONIES` |
| `shared short rations` | 4 人、存糧 2、`SHARE`：每人 0.5 |
| `workers eat first` | 4 人中 2 人昨天有工作、存糧 3、`WORKERS`：工作的人各 1，其他各 0.5，不論起床順序 |
| `cronies eat first` | 頭目加 1 位親近的人、另 2 人、存糧 2.5、`CRONIES`：1、1、0.25、0.25，不論起床順序 |
| `plenty means equal` | 存糧足夠時三種分法每人都是 1 |
| `grievance adds up` | 信任 0.5、`hunger` 2.5 的人過一天 +6；信任 1.0 的人 +3；吃飽一天 −5，最低 0；上限 100 |
| `unfair share is remembered` | `CRONIES` 下分到較少的人 +10×(1.5−信任)，`grievance_reason == &"unfair"` |
| `respect for work` | 帶回 30 份 +6；耕作一天 +1；修門 60 點 +2；搬家後減半 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** `ration_for()`：`uneaten` 是今天還沒吃的在家住戶。優先的人拿 `min(1, 存糧 ÷ 未吃的優先人數)`；其他人拿 `min(1, max(0, 存糧 − 未吃的優先人數) ÷ 未吃的其他人數)`。`TownLife` 起床流程原本的平分改呼叫它；沒有頭目時等於 `SHARE`。「分到較少」等全戶都吃完才判定。早上的順序：補選頭目 → 進食 → 不滿。親近的人：開局每人從同住的人裡隨機挑最多 3 位，雙向加入且雙方都不超過 3 位。
- [ ] **Step 4:** `--import`、`TEST`，預期全數通過（3a 的 `short rations are shared evenly` 不改）。
- [ ] **Step 5:** 提交：`feat(life): give strongholds leaders who decide who eats first`

---

### Task 2: 收留、給糧、求助、仇與人情

**Files:**
- Modify: `modules/life/town_customs.gd`、`leadership.gd`、`household.gd`、`life_planner.gd`、`life_fsm.gd`、`town_life.gd`
- Test: `tests/test_hearts.gd`

**Interfaces:**
- Consumes: Task 1
- Produces:
  - `Household.grudges`、`favours: Dictionary`（`building_id → 0～100`）、`banned: Dictionary`、`known_thieves: Dictionary`（`agent_id → 次數`）、`grudge_against(agent: Agent) -> float`（以 `home`，沒有就以 `last_home_id` 查）、`add_grudge(building_id: int, amount: float) -> void`、`add_favour(building_id: int, amount: float) -> void`
  - `Household.seen: Dictionary`（`building_id → {food: float, people: int, day: float}`）、`Agent.seen`（同格式，`share_news()` 一併合併）、`Household.believed_food(building_id: int, day_float: float) -> float`（沒看過或過期為 0）
  - `TownCustoms.takeable()`、`accepts_newcomer()` 簽章不變，內容改依規格第 5 節
  - `Leadership.aid_for(giver: Household, asker: Agent) -> float`
  - `LifePlanner.Task` 新增 `ASK_HELP`；狀態 `&"ASK_HELP"`

- [ ] **Step 1: 寫會失敗的測試。**

| 測試標籤 | 斷言 |
|---|---|
| `leader sets the admission bar` | 加入後每人 3 份：良心 0.7 收、0.5 不收；7 份：0.5 收、0.3 不收；9 份：0.3 收 |
| `old scores close the door` | 仇 30、在 `banned` 內，各為不收；抓過一次的小偷只有良心 0.7 以上收 |
| `farm wants hands` | 農場有空位、存糧 0：良心 0.5 收；良心 0.3 只收體能 0.5 以上 |
| `market owner may hoard` | 超市 3000 份、10 位住戶：頭目良心 0.5 可拿 2950，0.4 可拿 2850，有仇為 0；沒有住戶時為 3000 |
| `kind neighbour gives` | 對方每人 8 份、10 人、良心 0.6：給 20；每人 6 份、10 人：給 10；良心 0.4：0；良心 0.4 但欠人情 20：給 |
| `help is asked in person` | 家裡 0 糧、超市農場都撲空、看過鄰居：選 `ASK_HELP`，走到門口、帶糧回家，自家對對方人情為 30，帳目平衡 |
| `refusal is remembered` | 被拒後 10 天內不再選同一家 |
| `hard feelings fade` | 仇 60 過 10 天為 50；人情 30 過 10 天為 25；住戶走光後兩者清空 |
| `sightings come from people` | 沒人看過的據點 `believed_food()` 為 0；路過看到有人卸糧後為 30；11 天後為 0 |
| `strangers cost goodwill` | 每人存糧 4 天、良心 0.7 的頭目收一人：原住戶不滿 +5×(1.5−信任) |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 決定由 `acting_leader()` 做；沒人在家就不能收人、不給糧（農場、超市的外人取糧仍依頭目的規則）。`ASK_HELP` 起始分數 `45·缺 + 30·餓 + 10·trust − 5·遠`；可行條件依規格第 6 節。3a 的 `MOVE` 分數加 `0.3 × grievance`，不滿 80 以上時即使家裡有糧也可行。因不滿搬走的人記 `left_because = &"grievance"`（`Agent.left_because: StringName`，供 Task 7 統計，Task 3、5 也會寫入 `&"exiled"`、`&"killed_by_people"`）。
- [ ] **Step 4:** `FONT`、`--import`、`TEST`，預期全數通過。3a 測試裡與收留、取糧有關的，改為明確設定頭目良心 0.5，不放寬斷言。
- [ ] **Step 5:** 提交：`feat(life): let leaders admit, refuse, and help neighbours`

---

### Task 3: 趕人與推翻

**Files:**
- Modify: `modules/life/leadership.gd`、`town_life.gd`、`household.gd`
- Create: `modules/life/clash.gd`
- Test: `tests/test_hearts.gd`

**Interfaces:**
- Consumes: Task 1、2
- Produces:
  - `Leadership.exile(household: Household, agent: Agent, life: TownLife) -> void`、`Leadership.try_exile_for_food(household, life, day_float) -> Agent`、`Leadership.try_overthrow(household, life, day_float, rng) -> StringName`（`&""`、`&"won"`、`&"lost"`）
  - `Clash.power(side: Array[Agent]) -> float`；`Clash.round(attackers: Array[Agent], defenders: Array[Agent], rng) -> Dictionary`（`hurt`、`killed: Array[Agent]`、`shots: Array[Dictionary]` 每筆 `from`、`to`）；`Clash.is_beaten(side: Array[Agent], starting: int) -> bool`（皆 static）
  - 死因 `&"killed_by_people"`；`TownLife` 新訊號 `shot_fired(shooter: Agent, target: Agent)`

- [ ] **Step 1: 寫會失敗的測試。**

| 測試標籤 | 斷言 |
|---|---|
| `lean times, hard leader` | 每人 1.5 份、良心 0.3：趕走聲望最低的非自己人；3 天內不再趕第二人；良心 0.5 不趕 |
| `exile leaves with little` | 被趕走的人 `home == null`、身上多 3 份（頭目良心 0.29 時為 0）、在 `banned` 內、`incoming` 沒有他；親近的人不滿 +40×(1.5−信任) |
| `stale friends are dropped` | 親近的人死亡、變殭屍後，`close_ids` 隔天不再有他，空位可由同住 5 天的人補上 |
| `only those at home are exiled` | 聲望最低者出門在外：改趕在家的下一位；沒有就不趕 |
| `majority topples the leader` | 5 位在家住戶中 3 位不滿 50 以上：`&"won"`，新頭目是支持者中聲望最高者；新頭目良心 0.6 舊頭目留下，0.4 則趕走 |
| `minority fails` | 5 位中 2 位：`&"lost"`；頭目良心 0.4 趕走帶頭者；0.6 時帶頭者離開，支持者跟著走且最多 3 位 |
| `calm people do not revolt` | 不滿 69 或膽量 0.59：推進 30 天沒有推翻；5 天內不發生第二次 |
| `power counts guns and wounds` | 體能、膽量皆 0.6、滿血：0.6；hp 50：0.3；有槍有子彈 ×2.5；有槍沒子彈不加成 |
| `healthy fists do not kill` | 3 對 3 徒手滿血，200 個種子打到分出勝負：沒有人死 |
| `guns can kill` | 6 把槍對 1 人滿血，200 個種子中至少一次死亡，死因 `&"killed_by_people"` |
| `beaten at half` | 4 人起，2 人 hp 在 40 以下：false；3 人：true |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 「過半」以在家住戶為分母，不含頭目，含帶頭的人。早上的順序接在不滿之後：推翻 → 趕人。`Clash.round()` 先替所有還能打的人擲骰、選目標，再同時套用傷害，避免先後手差別；傷害走 `apply_bite_or_damage(..., false, 0.0, rng, &"killed_by_people")`，不增加「擊殺」。落敗方帶頭者膽量 0.7 以上時打 2 回合，當場連續結算。
- [ ] **Step 4:** `FONT`、`--import`、`TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(life): exile the unwanted and topple bad leaders`

---

### Task 4: 偷竊

**Files:**
- Create: `modules/life/thievery.gd`
- Modify: `modules/life/life_planner.gd`、`life_fsm.gd`、`leadership.gd`、`town_life.gd`
- Test: `tests/test_hearts.gd`

**Interfaces:**
- Consumes: Task 1～3
- Produces:
  - `Thievery`（static）：`tempted(agent: Agent) -> bool`、`catch_chance(people_home: int, skill: float) -> float`、`steal(agent: Agent, target: Household, life: TownLife, rng) -> StringName`（`&"empty"`、`&"unseen"`、`&"caught"`）
  - `Leadership.punish_thief(household: Household, thief: Agent, life: TownLife) -> StringName`（`&"forgiven"`、`&"half_rations"`、`&"exiled"`）；`Agent.half_rations_until: float`
  - `LifePlanner.Task.STEAL`；狀態 `&"STEAL"`

- [ ] **Step 1: 寫會失敗的測試。**

| 測試標籤 | 斷言 |
|---|---|
| `temptation follows conscience` | 良心 0.2：`hunger` 1.9 否、2 是；0.5：4.9 否、5 是；0.8：12 仍否 |
| `honest people starve honestly` | 良心 0.8、鄰居有糧、自家 0 糧：到餓死都沒有 `STEAL` 狀態 |
| `catch chance` | `catch_chance(5, 0.5)` 為 0.35；0 人在家、技巧 1.0 為 0.05；20 人、技巧 0.2 為 0.9 |
| `unseen theft has no culprit` | 拿走最多 10 份；對方 `grudges`、`known_thieves`、該人聲望都不變；日誌只有少了幾份 |
| `caught next door` | 糧歸還、hp −25（hp 10 時剩 1）、兩邊互相結仇 20、聲望 −20 |
| `caught at home` | 頭目良心 0.7／0.5／0.3：原諒／3 天半份／趕走；第二次各重一級 |
| `steals only at night` | 白天被誘惑也不出手；18:00 後才行動，之後回家睡覺 |
| `thief's target must be seen` | 沒看過的鄰居不會成為目標 |
| `books balance after theft` | 以上每種結果後總帳平衡 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** `STEAL` 起始分數 `40·餓 + 30·(1 − conscience) − 5·遠`，只在 18:00 後且 `tempted()` 時列入；偷自家優先於偷別家。偷到的糧先吃到滿一份，其餘留在身上，回家卸下。`ration_for()` 對 `half_rations_until` 未到期的人乘 0.5。頭目自己偷自家被抓時不處罰，改為所有在家住戶不滿 +10（`&"unfair"`）。
- [ ] **Step 4:** `FONT`、`--import`、`TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(life): hungry people with little conscience steal`

---

### Task 5: 搶劫

**Files:**
- Create: `modules/life/raid_board.gd`、`tests/test_raids.gd`
- Modify: `modules/life/town_life.gd`、`life_fsm.gd`、`modules/ai/survivor_fsm.gd`、`main/main_simulation.gd`
- Test: 另加 `tests/test_integration.gd`

**Interfaces:**
- Consumes: Task 1～4
- Produces:
  - `RaidBoard extends RefCounted`：`raids: Array[Raid]`、`considers(household: Household, day_float: float) -> BuildingZone`（要搶的目標，不搶為 null）、`muster(household: Household, target: BuildingZone, day_float: float) -> Raid`（人不夠為 null）、`will_join(agent: Agent) -> bool`、`tick(day_float: float, hours: float, rng) -> void`、`disband(raid: Raid) -> void`、`forget(agent: Agent) -> void`、`reset() -> void`
  - `RaidBoard.Raid`：`home`、`target: BuildingZone`、`party: Array[Agent]`、`captain: Agent`、`phase: int`（`GOING, WAITING, FIGHTING, RETURNING`）、`loot: float`、`rounds: int`
  - `TownLife.raid_board: RaidBoard`、`Household.last_raid_day: float`；`Agent.raid: RaidBoard.Raid`；狀態 `&"RAID"`、`&"FIGHT"`

- [ ] **Step 1: 寫會失敗的測試**（`tests/test_raids.gd`，加入 `SUITES`）。

| 測試標籤 | 斷言 |
|---|---|
| `raids need want, nerve, and knowledge` | 每人 1 天、飢餓 2、良心 0.3、看過鄰居有 30 份：回傳鄰居；改成每人 3 天、良心 0.7 無仇、沒看過鄰居、看到的人數超過兩倍、5 天內搶過，各為 null |
| `old hatred overrides conscience` | 良心 0.75、飢餓 5、0 糧、對目標仇 60：會去 |
| `people may refuse` | 良心 0.7 拒絕；0.6 只有 `hunger >= 5` 肯去；0.4 答應；膽量 0.39、hp 59 不能去 |
| `too few, no raid` | 只有 2 人肯去：`muster()` 為 null，沒有人改變狀態 |
| `weak victims pay up` | 攻方戰力 1.5 倍以上、守方頭目膽量 0.5：交出一半，沒有人受傷 |
| `raid moves food` | 攻方必勝：目標少了、自家多了相同的量，不超過七成與每人 30 份；目標對自家仇 60；帳目平衡 |
| `defenders can hold` | 守方必勝：糧食不動、仇 30、隊伍回家且 `raid == null` |
| `a broken door helps raiders` | 同樣的雙方，門破時守方戰力是門好時的 1／1.3 |
| `leader's raid costs him` | 良心 0.6 以上的住戶不滿 +15×(1.5−信任)，原因 `&"raid"` |
| `captain dies on the way` | 半路劈死、變殭屍各一次：隊伍解散回家，隔天早上有新頭目 |
| `nobody home` | 到達前目標住戶全死：直接拿糧，不打；目標沒糧：空手回家，`seen` 更新為 0 |
| `mutual raids both end` | 兩據點同一天互搶：20 天內兩場都結束，帳目平衡 |
| `zombies break up the fight` | 打鬥中出現殭屍：雙方不再是 `FIGHT`，殭屍離開後隊伍回家 |
| `gunshots carry` | 開槍時 `shot_fired` 發出，主場景收到後有 `gunshot` 噪音，子彈少一發 |

`tests/test_integration.gd`：

| 測試標籤 | 斷言 |
|---|---|
| `restart mid-raid is safe` | 有搶劫進行中時重開：`raids` 為空、沒有人 `raid != null`，再推進 2 天沒有錯誤 |
| `striking a leader changes the leader` | 用「劈死」擊中頭目，推進 1 天：頭目換人 |
| `same seed, same feuds` | 同種子兩次推進 40 天：人口、總存糧、死因統計、搶劫次數完全相同 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 目標取 `min(30 × 可去人數, 認為有的糧) + 0.3·仇 − 10·遠` 最大者。集合點是目標門外那格 48 px 內。隊員把 `RAID` 當成已選定的任務，途中照 3a 的規則過夜；看到殭屍時沿用 3a 的中斷與恢復。`FIGHT` 狀態的人站著不動（`AIScheduler` 移動與走路動畫都視為靜止），每滿一小時由 `RaidBoard.tick()` 呼叫一次 `Clash.round()`。早上的順序接在趕人之後：考慮搶劫。`TownLife.forget()` 與 `exile()` 都要呼叫 `raid_board.forget()`。`MainSimulation` 收到 `shot_fired` 時呼叫 `sound_manager.emit_noise(..., &"gunshot", ...)` 與 `show_shot_tracer()`。
- [ ] **Step 4:** `FONT`、`--import`、`TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(life,main): desperate strongholds raid their neighbours`

---

### Task 6: 看得到為什麼

**Files:**
- Create: `modules/life/reasons.gd`
- Modify: `modules/life/life_planner.gd`、`leadership.gd`、`raid_board.gd`、`modules/ui/inspector_and_log.gd`、`modules/agents/agent_visual.gd`、`main/main_simulation.gd`
- Test: `tests/test_ui.gd`、`tests/test_hearts.gd`、`tests/test_integration.gd`

**Interfaces:**
- Produces:
  - `LifePlanner.choose()` 回傳多一個鍵 `terms: Dictionary`（`Task → {原因鍵: 分數}`，各項相加等於該選項去掉亂數後的分數）
  - `Reasons.explain(terms: Dictionary, facts: Dictionary) -> PackedStringArray`（分數由大到小，只取正的，最多 3 個）
  - `Agent.reasons: PackedStringArray`；換任務、換據點、變殭屍時清空或重算
  - `AgentVisual.set_raiding(raiding: bool) -> void`

- [ ] **Step 1: 寫會失敗的測試。**

| 測試標籤 | 斷言 |
|---|---|
| `terms add up to the score` | 對每個可行選項：`terms` 總和等於亂數為 0 時的 `scores` |
| `top reasons come first` | 飢餓分數最大時，第一個原因是「餓了 N 天」 |
| `leader card` | 頭目的卡片含 `民宅 07 的頭目`、`帶 4 人去搶 民宅 12`、`家裡只剩 1 天的糧`、`良心低`、`和民宅 12 有仇` |
| `resident card shows the grudge` | 一般住戶卡片含 `對頭目不滿 62`、`分糧不公`、`良心:0.35` |
| `building card shows politics` | 含 `頭目 Maya Chen｜自己人先吃`、`對頭目不滿 9 / 13 人`、`和民宅 12 有仇`、`欠農場人情`；沒有頭目時顯示 `沒有頭目` |
| `card survives changes` | 顯示卡片時此人搬家、接任頭目、變殭屍：`step_frame()` 後內容正確，沒有舊原因 |
| `log tells the story` | 推翻、趕人、抓到小偷、搶劫、分糧各產生一行；同一次搶劫只有一行，含搶走份數與死傷；沒被抓的偷竊不寫出名字 |
| `cards fit the panel` | 1280×720 下最長的卡片不超出側欄，日誌至少 130 px 高 |

- [ ] **Step 2:** 執行 `TEST`，預期 FAIL。
- [ ] **Step 3: 實作。** 原因用平常的話，例如 `家裡只剩 1 天的糧`、`餓了 3 天`、`良心低`（低於 0.4）、`良心過不去`（0.7 以上而拒絕）、`膽子大`、`信得過別人`、`路途近`、`受了傷`、`家門破了`、`和…有仇`、`欠…人情`、`受不了頭目`。卡片版面依規格第 9 節，放不下時先縮短個性那一行，不刪原因。紅色標記為頭上 3×3 px，只在 `RAID`、`FIGHT` 時顯示。
- [ ] **Step 4:** `FONT`、`--import`、`TEST`，預期全數通過。
- [ ] **Step 5:** 提交：`feat(ui): show why people do what they do`

---

### Task 7: 整局統計、調整數值與驗證

**Files:**
- Modify: `tests/survey.gd`、`scripts/run_survey.py`、`modules/life/social_rules.gd`（只調數值）、本檔的「量測紀錄」

**Interfaces:**
- Consumes: 3a Task 7 的 `run_survey.py`；`Agent.left_because`、死因統計
- Produces: `run_survey.py` 多印每局的搶劫次數、有死人的搶劫次數、偷竊次數、推翻次數、趕走人數、撐過的據點數、垮掉的據點數，並標出是否達到規格第 10 節第 10～13 項

- [ ] **Step 1:** `survey.gd` 加上述欄位。據點判定依規格第 10 節第 12 項。用手工造出的 3 種據點歷史（撐過、餓光、內鬨垮掉）在 `test_hearts.gd` 驗證判定函式。
- [ ] **Step 2:** 執行 `--infected 0 --seeds 24 --days 100`，對照第 10～13 項。
- [ ] **Step 3:** 沒達標時只調 `SocialRules`，一次改一項並記錄。`LifeRules` 不動，以免破壞 3a 已達成的結果。同一項目五輪仍不達標，就把數據交給使用者決定，**不要改標準**。
- [ ] **Step 4:** 執行 `--infected 1`，只記錄全滅的中位數。
- [ ] **Step 5:** `benchmark.tscn` 依序跑三次取中位數，`avg_ms` ≤ 6.0。
- [ ] **Step 6:** 開啟遊戲看一局：各找一次頭目、小偷、搶劫，截圖確認觀察卡、紅色標記、槍線與日誌；劈死一位頭目看是否換人。確認沒有缺字與重疊。
- [ ] **Step 7:** `TEST` 全數通過後提交：`test(life): survey feuds and tune human hearts`

## 量測紀錄

| 項目 | 3a 完成時 | 3b 完成時 | 整體審查修正後 |
|---|---|---|---|
| 滅亡局數／第 100 天存活（最少～中位～最多） | 0／130～176～213 | 0／94～138～165 | 0／94～153.5～178 |
| 每局搶劫、偷竊、推翻、趕走（中位數） | — | 14.5、391、2、67 | 16.5、386.5、2、67 |
| 有死人的搶劫 | — | 24%（84/344） | 21%（84/394） |
| 死於人禍佔全部死亡 | — | 1.9%（144/7637，**未達 3%**） | 2.4%（171/7228，**未達 3%**） |
| 同時有「撐過」與「垮掉」據點的局數 | — | 20/24 | **15/24（未達 20）** |
| 初始感染 1：全滅的中位數 | 66.0 天 | 61.5 天 | 71.0 天 |
| benchmark `avg_ms`／`p95_ms` | 5.956／9.667 | 5.726／8.977 | 5.768／8.997 |

修正後第 10 項與搶劫出人命比例達標；**第 11 項未達**（1.89，要 2）、**第 12 項未達**、**人禍死亡未達**。

第 12 項的 20/24 是在審查找到的那些缺陷存在時量到的。一次拿掉一項會改變行為的修正重跑，結果是 13～17 局，沒有任何一項拿掉後回到 20：搬家帶糧 14、餓了回家養傷 17、在門口露宿 13、被趕走不能借住 14、隊長遲到 15（與全部修正相同）。這個數字對任何小改動都很敏感，調整輪次（下表）裡的鄰近設定本來就落在 9～17。

使用者 2026-12-26 決定：**接受第 12 項 15/24**，保留修正，不重新調數值。

數值調整（24×100、初始感染 0，每列只改一項，往下累積；最後採用第 4 列）：

| 輪 | 改動 | 11 最少～最多 | 12 局數 | 13 有死人的搶劫 | 13 人禍死亡 |
|---|---|---|---|---|---|
| 1 | 規格原值 | 93～181 | 9 | 25% | 2.2% |
| 2 | `LEAVE_GRIEVANCE` 80→60 | 85～163 | 16 | 23% | 2.1% |
| 3 | `LEAVE_GRIEVANCE` 60→50 | 94～176 | 16 | 25% | 2.0% |
| 4 | `LEAVE` 回 60；`EXILE_BELOW_DAYS` 2→3 | 94～165 | **20** | 24% | 1.9% |
| 5 | `FIST_DAMAGE` 15→20 | 99～180 | 14 | 31% | 2.8% |
| 6 | `RAID_EVERY_DAYS` 5→3 | 91～175 | 13 | 31% | 2.8% |
| 7 | `RAID_BELOW_DAYS` 3→4 | 106～166 | 11 | 31% | 3.4% |
| 8 | `EXILE_EVERY_DAYS` 3→2 | 100～178 | 17 | 30% | 3.4% |
| 9 | `EXILE_BELOW_DAYS` 3→4 | 106～178 | 16 | 34% | 3.4% |

效能：3b 一度是 6.53 ms。`SpatialGrid.query_radius` 不再每格配置陣列、紅色標記只在搶劫時計算後降到 5.73，遊戲行為不變（整局統計逐位元相同）。
