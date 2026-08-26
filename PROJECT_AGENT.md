# 春秋 — 武学卡牌 Roguelike 项目文档（Agent 版）

> 本文档为 **AI 编码 Agent（Claude Code 等）** 快速了解项目而写。
> 阅读后你应能：理解项目目标、架构、各系统现状、开发约定，并直接开始协助开发。

---

## 1. 项目概述

| 项目 | 内容 |
|------|------|
| 游戏名 | **春秋** |
| 类型 | 武学卡牌 Roguelike（类杀戮尖塔） |
| 引擎 | Godot 4.6.2（GDScript） |
| 核心玩法 | 伤/破/挡/神 四元克制 + 看破系统 + 距离博弈 |
| 仓库 | https://github.com/wsxh999/chunqiu |
| 开发模式 | 独立开发者 + AI 辅助（详见 §6） |

**一句话**：玩家选门派 → 用武学卡组与 NPC 对战 → 通过看破系统逐渐摸清对方出牌模式 → 打出克制获胜 → 爬塔推进。

---

## 2. GDD 核心设计（详细见仓库外 GDD.md）

### 2.1 克制矩阵（伤破挡神）

| 玩家\敌方 | 伤 | 破 | 挡 | 神 |
|----------|-----|-----|-----|-----|
| **伤** | 1.0/1.0 | **2.0/0.0** | 0.5/1.0 | 1.0/1.0 |
| **破** | 0.0/2.0 | 1.0/1.0 | **2.0/0.0** | 1.0/1.0 |
| **挡** | 1.0/0.5 | 0.0/2.0 | 1.0/1.0 | 1.0/1.0 |
| **神** | 1.0/1.0 | 1.0/1.0 | 1.0/1.0 | 1.0/1.0 |

> 格式：玩家伤害系数 / 敌方伤害系数。神卡中立结算，不参与克制循环。
> 数据源：`data/counter_matrix.json`

### 2.2 看破系统（已实现，基础版）

三阶段渐进侦察：
- **试探阶段**：敌方卡牌完全不可见（卡背）
- **激斗阶段**：部分可见（类型光效暗示：伤=红光、破=金光、挡=蓝绿光、神=紫光）
- **绝杀阶段**：完全可见（正面全暴露 + 克制提示高亮）

看破值：打出克制获得，手牌少时获得多。阈值 30/80、上限 100，参数在 `data/insight_config.json` 可调。

> **已实现**：三阶段揭示（back/glow/full）+ 看破值累积 + 绝杀克制提示高亮。飞牌动画、难度档位、诡变型加成待后续。

### 2.3 战斗回合流（已实现）

```
回合开始
├── [0] 整备环节（仅第0回合）：选武器/内功/轻功
├── [1] 回合刷新：CD-1、DoT、回内+2、敌方AI选牌、敌方移动
├── [2] 敌方出牌：逐张揭示（0.5秒间隔）
├── [3] 玩家响应：选应牌入槽 + 轻功方向
├── [4] 结算：克制判定 → 伤害计算 → 怒气获取
├── [5] 动画播放（占位）
├── [6] 回合结束：弃牌、补牌、检查胜负
```

### 2.4 怒气系统（刚重做）

| 规则 | 值 |
|------|-----|
| 怒气不清空 | 无每回合衰减 |
| 怒气上限 | `max(10, 10 × gradation)`，初始 10 |
| 攻击方（伤卡/怒卡造成伤害） | +1 × attack_count（段数，默认 1） |
| 攻击方（破卡） | 0（即使造成伤害） |
| 受击方（无克制：伤/神对打） | +2 × attack_count |
| 受击方（被克制：如破被伤克） | 0 |
| 受击方（克制攻击方：如挡克伤） | +4 × attack_count |
| 距离无效 | 不触发任何怒气 |
| 怒卡消耗 | cost_a 字段（不用内力） |

### 2.5 其他系统速览

- **距离系统**：敌我距离 1-8 格，>8 脱离战斗，轻功卡改变距离
- **冷却系统**：卡牌 cd 字段，每回合 CD-1
- **武器兼容**：武学卡 weapon 字段 ≠ 装备武器 → 标记 [禁]
- **属性共鸣**：内功属性 == 武学属性 → 伤害加成（乾阳+15%伤害、坤阴+15%免伤+回内、混元-1消耗）
- **霸体**：invincible_state 字段（0/1/2），机制待激活

---

## 3. 项目结构

```
card-project/ (GitHub: wsxh999/chunqiu)
├── project.godot              # Godot 4.6.2，窗口拉伸 canvas_items
├── addons/
│   ├── card_generator/        # CSV→卡牌资源插件（数据管理工具）
│   │   ├── core/              # BaseCardData + 5种卡牌类型 + CardDatabase
│   │   └── editor/            # 编辑器底部面板 UI
│   ├── card_wuxue.csv         # 武学卡（54张：伤/破/挡/神/怒卡）
│   ├── card_neigong.csv       # 内功卡（30张，gradation 1-3）
│   └── card_wuqi.csv          # 武器卡（15张）
├── data/
│   ├── counter_matrix.json    # 克制矩阵
│   ├── resonance.json         # 属性共鸣配置
│   └── enemy_template.json    # NPC 性格权重
├── scenes/
│   ├── battle.tscn            # 主战斗场景（F5 运行入口）
│   ├── battle_ui.gd           # 战斗 UI（944行，最复杂）
│   ├── battle_starter.gd      # 测试启动器（自动创建测试战斗）
│   ├── card_ui.gd/.tscn       # 单卡显示组件
│   └── card_slot.gd/.tscn     # 卡槽组件（含 CardUI 实例）
└── scripts/
    ├── model/                 # 数据模型（纯逻辑，RefCounted）
    │   ├── card.gd            # 运行时卡牌包装（冷却/可玩性检查）
    │   ├── player.gd          # 玩家状态（资源/手牌/装备/共鸣）
    │   └── enemy.gd           # 敌方状态 + AI 出牌/移动
    └── controller/
        ├── data_loader.gd     # autoload 单例：CSV+JSON 加载与查询
        ├── battle_controller.gd # 战斗主控（六阶段回合流）
        └── counter_system.gd  # 克制结算引擎（伤害公式）
```

---

## 4. 架构与数据流

### 4.1 分层设计（MVC）

```
battle.tscn
├── BattleController (Node)    ← 逻辑层：回合流、结算、信号发射
├── BattleUI (Control)         ← 视图层：显示 + 输入转发
└── BattleStarter (Node)       ← 测试启动：创建 Player/Enemy 并开战
```

- **模型层**（scripts/model/）：Player、Enemy、Card 都是 `RefCounted`（非 Node），纯数据+逻辑，可脱离场景单测
- **控制器**（scripts/controller/）：BattleController 是 Node，持有 player/enemy，发信号驱动 UI
- **视图层**（scenes/）：BattleUI 监听信号刷新画面，不包含游戏逻辑

### 4.2 信号通信（BattleController → BattleUI）

| 信号 | 触发时机 |
|------|---------|
| `equipment_phase_started` | 回合0 装备选择 |
| `enemy_card_revealed(i, card)` | 敌方逐张出牌 |
| `player_response_phase_started` | 玩家选牌 |
| `settlement_complete(results)` | 结算完成 |
| `distance_changed(new)` | 距离变化 |
| `battle_ended(winner)` | 胜负（player/enemy/escape） |

### 4.3 数据流

```
CSV (addons/*.csv) → DataLoader (autoload) → Card/Player/Enemy → CounterSystem → SettlementResult[] → BattleUI 显示
JSON (data/*.json) → DataLoader → 查询接口
```

### 4.4 伤害公式（counter_system.gd 已实现）

```
最终伤害 = 基础伤害 × 克制系数(0/0.5/1/2) × 距离修正(0或1)
          × 防御修正((100-defense%)/100) - 内功防御(int(defense_nei/100))
          × Buff修正 × 属性共鸣加成
最小伤害 = 1
```

---

## 5. 开发进度（截至 2026-08）

### ✅ 已完成

| 系统 | 说明 |
|------|------|
| 数据框架 | 3 CSV + 3 JSON + DataLoader autoload |
| 卡牌插件 | 5 种卡牌类型（武学/内功/武器/轻功/经脉） |
| 战斗核心 | 六阶段回合流、克制结算、伤害公式 |
| 怒气系统 | 新规则（不清空、上限挂钩内功、攻击方/受击方分算、距离无效不触发） |
| 战斗 UI | 手牌区/卡槽/血条/装备面板/伤害弹字 |
| 交互修复 | 点击手牌直接入槽、多选出牌、资源校验 |
| 距离系统 | 1-8 格、脱离判定、轻功方向 |
| 看破系统（基础版） | 三阶段揭示（back/glow/full）+ 看破值累积 + 绝杀克制提示 |

### 🔲 未完成（开发路线）

| 系统 | 说明 | 优先级 |
|------|------|:---:|
| 看破系统（进阶） | 飞牌动画、难度档位、诡变型加成 | 🟡 中 |
| 角色显示区 | 卡牌悬停联动动画（GDD §1.3.2） | 🟡 中 |
| 动画系统 | 结算→动画映射、火柴人程序化动画 | 🟡 中 |
| 迷宫探索 | 随机地图、商店/事件/休息/精英 | 🟡 中 |
| 门派系统 | 6 门派 + 武学卡组配置 | 🟢 低 |
| 霸体机制 | invincible_state 激活 | 🟢 低 |
| 内功等级成长 | 升级、经脉槽扩展 | 🟢 低 |

---

## 6. 开发约定（重要！）

### 6.1 命名规范（以 CSV 实际数据为准）

| 项目 | 使用值 | 禁用值 |
|------|--------|--------|
| 属性 | `乾阳` `坤阴` `混元` | ~~乾/坤/太极~~ |
| 武器代码 | `stick_long` `sword_long` `thorn` `bare_hand` `hook` `poniard` `stick_short` `hidden` | ~~stick_l/sword~~ |
| 卡牌子类型 | `伤` `破` `挡` `神` | — |
| 卡牌类型值 | `wuxue` `neigong` `wuqi` | — |

### 6.2 代码规范

- GDScript 显式类型标注：**禁止 `var x :=`**（项目把 inference-on-variant 设为 Error）
- 整数除法显式：`int(float(x) / 2.0)` 而非 `x / 2`
- 未使用参数加下划线前缀：`_param`
- 文件路径用 `res://` 相对路径
- UI 层不写游戏逻辑，逻辑层不碰 UI

### 6.3 Godot 编辑器注意

- 主场景：`res://scenes/battle.tscn`（F5 运行）
- DataLoader 已在项目设置注册为 autoload（全局名 `DataLoader`）
- 卡槽数量动态：EnemySlots/PlayerSlots 下名字以 "Slot" 开头的子节点自动识别，加槽位=复制节点改名
- `.tscn` 场景文件的节点名必须与脚本 `@onready` 路径完全一致

### 6.4 本地环境注意

- `.mcp.json` / `.claude/` / `.codegraph/` 是**本机配置，不入库**（.gitignore 已配置）
- CodeGraph 不支持 GDScript，本项目用不上
- Godot 4.6.2 中文界面：项目设置 → 调试 → GDScript 高级设置里有警告级别开关

---

## 7. 开发工作流（本项目惯例）

```
1. 需求 → 写清改动目标（中文）
2. 只改相关文件，一次一类问题
3. 改完 Godot F5 运行验证
4. 验证通过 → git add/commit/push
5. 提交信息格式：类型+简述（如 "怒气系统重做：..."）
```

**当前提交历史**：
```
e4e1299 初始化：数据框架 + 战斗核心 + UI场景
9109378 修复：卡牌多选出牌 + GodotPrompter审查 + 窗口拉伸
780f6d6 怒气系统重做：不清空 + 上限挂钩内功等级 + 三路获取
```

---

## 8. 给合作开发者的提示

1. 克隆后先 `git pull` 确认最新
2. 本地 Godot 4.6.2 打开项目，插件自动加载
3. 自己的 CC 配置（API key 等）放自己机器，不入库
4. 有冲突时：先 `git pull` 再改，别 force push
5. 改场景节点时核对脚本 `@onready` 路径
6. 大改动前建议先本地验收再提交

---

*文档维护：随项目进度更新。有新系统完成或架构变更时补充本节。*
