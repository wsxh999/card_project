# 战斗结算与 UI 联合修复 — 设计与实施计划

- 日期：2026-08-30
- 范围：战斗槽位布局、逐招结算、僵直计数、资源记录、战斗日志
- 禁止修改：project.godot 窗口 mode/stretch/aspect、CSV 卡牌数据、看破/怒气基础数值、挡卡"1张常驻不消耗"规则

## 1. 问题陈述

三处既有实现与规则不符：

1. **僵直按"回合"而非"招"计数**——`Player.apply_stun(2)` 写入 `duration=2`，只在 `tick_status_effects()`（每回合阶段1）递减，导致破克挡后的僵直持续整个后续回合，而非"后续 2 招"。用例 C/C' 已复现：第 N+3 对仍然僵直。
2. **战斗日志只记录双方都有牌的对**——`battle_ui.gd::_on_settlement_complete` 只在 `player_card` 与 `enemy_card` 都非空时调用 `_log_counter_line`，一方未出招、失效卡等场景没有完整日志。
3. **槽位未整体居中、间距为 0**——敌我 `HBoxContainer` 用左上锚点 + separation=0，敌方卡背贴在一起；两排第 1 槽没有共享同一条居中起点。

## 2. 现状核对结论（代码已确认）

- `battle_controller.gd::_phase_4_settlement` 已用 `max(玩家数, 敌方数)` 逐对结算，缺失方补 null → 用例 A 已通过（10 对、6-10 对伤害正确）。
- 逐卡扣资源 `_try_spend_card_cost` 已就位 → 用例 B 已通过（5 内力 3 张 2 费：第 3 张失效回手、内力保持 1、不为负）。
- 挡卡常驻（不入弃牌、不冷却）已实现 → 用例 D 已通过。
- 6 级内功 `max_inner = max(neili=8, cards_per_turn=10) = 10` → 内力核对已通过。
- **但** UI 层 `_on_confirm_cards` 仍一次性汇总校验总资源，会阻止"5 内力 3 张 2 费"的放置（与逐招结算目标冲突，需移除）。
- **但** 僵直仍是 `duration` 回合制 → 用例 C/C' 失败（本次要修）。
- **但** `SettlementResult` 无资源前后字段，UI 无法输出"内力 A→B、怒气 C→D"。
- **但** 日志与槽位居中缺失。

## 3. 关键决策

### 3.1 headless 测试方案
Godot `--script` 模式不加载 autoload（DataLoader 依赖），故采用**测试场景**：
`tests/battle_settlement_test.tscn` + `battle_settlement_test.gd`，直接构造 `Player/Enemy/BattleController` 并调用 `_phase_4_settlement()`（该方法同步、不依赖 SceneTree），断言 `settlement_results` 结构。日志"存在性"由结果数组长度 + stdout 逐对打印共同保证。

### 3.2 僵直 remaining_actions 语义
- 状态结构复用 `status_effects`，stun 条目改为 `{ "type": "stun", "remaining_actions": 2 }`（不再用 `duration`）。
- 结算每一对卡**前**检查：该方 `remaining_actions > 0` → 该方本次卡失效回手，`remaining_actions -= 1`；减到 0 立即清除。
- 递减只发生在"该方有卡被消耗"的那一对（无卡不消耗行动次数），等价于"后续 2 招失效"。
- `tick_status_effects()` 只 tick 带 `duration` 字段的效果（中毒等），跳过 stun——满足"不要把 stun 减少放到回合 tick"。
- 破克挡当前这一对仍正常结算，僵直只影响后续。

### 3.3 资源记录
`SettlementResult` 新增 `player/enemy` 的 `inner_before/after`、`anger_before/after`、`inner_cost/anger_cost`，供 UI 逐对输出资源变化。

## 4. 分阶段实施

| 阶段 | 文件 | 内容 |
|---|---|---|
| 0 | tests/（新增） | headless 回归用例 A/B/C/C'/D + 6级内功；已跑出 23 过 2 败 |
| 1 | scenes/battle.tscn | 敌我槽 anchor_left/right=0.5、offset ±639、separation=2、alignment=0 |
| 2 | battle_controller.gd | 保留 max()；补 `[结算] 玩家计划X张…实际结算Z对`；双方 null 记"双方未出招" |
| 3 | battle_controller.gd + counter_system.gd + battle_ui.gd | SettlementResult 资源字段；逐卡扣资源记录；移除 UI 汇总校验 |
| 4 | player.gd + enemy.gd + battle_controller.gd | 僵直改 remaining_actions（2 招） |
| 5 | battle_ui.gd | 每个 result 一条完整日志 + 回合汇总 |
| 6 | battle.tscn + battle_ui.gd | 顶部【敌方】/【我方】标记 + 内力核对 |

## 5. 待确认项
无阻塞性待确认——规则与字段名均已在任务书中给定。
