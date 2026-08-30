extends Node

## 战斗结算 headless 回归测试（阶段0）。
##
## 直接构造 Player/Enemy/BattleController 并调用 _phase_4_settlement()，
## 断言结算结果数量、伤害、逐招资源扣除、僵直、挡卡常驻、内功内力上限。
## 用法：
##   godot --headless --path . res://tests/battle_settlement_test.tscn
## 退出码 0=全部通过，1=存在失败。

var _passes: int = 0
var _failures: int = 0
var _controllers: Array = []  ## 测试中创建的 BattleController（退出前统一释放，避免资源泄漏告警）


func _ready() -> void:
	print("========== 战斗结算回归测试 ==========")
	_test_a_player10_enemy5()
	_test_b_resource_per_card()
	_test_c_stun_two_moves()
	_test_c_stun_enemy_breaks_player()
	_test_d_block_persistent()
	_test_neigong_level6_max_inner()
	_test_inner_drain_10_cards()
	print("========== 结果: %d 通过, %d 失败 ==========" % [_passes, _failures])
	for bc in _controllers:
		if is_instance_valid(bc):
			bc.free()
	_controllers.clear()
	get_tree().quit(1 if _failures > 0 else 0)


# ——————————————————————————————
#  断言工具
# ——————————————————————————————

func _check(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		print("  [FAIL] %s" % label)


# ——————————————————————————————
#  构造工具
# ——————————————————————————————

func _make_fc(sub: String, cost_n: int = 1, cost_a: int = 0, dmg: String = "5",
		atk_count: int = 1, weapon: String = "") -> FightCardData:
	var fc := FightCardData.new()
	fc.card_name = "测试·" + sub
	fc.sub_type = sub
	fc.cost_n = cost_n
	fc.cost_a = cost_a
	fc.damage = dmg
	fc.defense = "0"
	fc.attack_count = atk_count
	fc.weapon = weapon
	fc.attack_range = "3"
	return fc


func _make_card(sub: String, card_owner: int, cost_n: int = 1, cost_a: int = 0,
		dmg: String = "5", atk_count: int = 1) -> Card:
	return Card.new(_make_fc(sub, cost_n, cost_a, dmg, atk_count), card_owner)


func _make_battle(player_cards: Array, enemy_cards: Array, distance: int = 3) -> BattleController:
	var player := Player.new()
	var enemy := Enemy.new()
	player.inner = 100
	player.max_inner = 100
	enemy.inner = 100
	enemy.max_inner = 100
	var bc := BattleController.new()
	bc.init_battle(player, enemy, distance)
	bc.player_played_cards.assign(player_cards)
	bc.enemy_played_cards.assign(enemy_cards)
	_controllers.append(bc)
	return bc


## 把卡塞进对应角色的手牌（供 play_card 移除 / 挡卡常驻断言用）。
func _put_in_hand(actor, cards: Array) -> void:
	for c in cards:
		actor.hand.append(c)


# ——————————————————————————————
#  用例A：玩家10张、敌方5张
# ——————————————————————————————

func _test_a_player10_enemy5() -> void:
	print("\n[用例A] 玩家10张 vs 敌方5张")
	var player_cards: Array = []
	var enemy_cards: Array = []
	for i in range(10):
		player_cards.append(_make_card("伤", Card.Owner.PLAYER, 1, 0, "5"))
	for i in range(5):
		enemy_cards.append(_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"))

	var bc := _make_battle(player_cards, enemy_cards)
	_put_in_hand(bc.player, player_cards)
	_put_in_hand(bc.enemy, enemy_cards)
	bc._phase_4_settlement()

	var rs: Array = bc.settlement_results
	_check(rs.size() == 10, "settlement_results.size() == 10（实际 %d）" % rs.size())

	var ok_front5: bool = true
	for i in range(5):
		var sr = rs[i] as CounterSystem.SettlementResult
		if sr.player_card == null or sr.enemy_card == null:
			ok_front5 = false
	_check(ok_front5, "第1-5对双方都有牌")

	var ok_back5_null: bool = true
	var ok_back5_dmg: bool = true
	for i in range(5, 10):
		var sr = rs[i] as CounterSystem.SettlementResult
		if sr.enemy_card != null:
			ok_back5_null = false
		if sr.player_card == null:
			ok_back5_null = false
		if sr.get_player_damage_int() <= 0:
			ok_back5_dmg = false
	_check(ok_back5_null, "第6-10对 enemy_card == null 且 player_card != null")
	_check(ok_back5_dmg, "第6-10对玩家伤害正常结算（>0）")


# ——————————————————————————————
#  用例B：资源逐招扣除（5内力 连续3张 2费）
# ——————————————————————————————

func _test_b_resource_per_card() -> void:
	print("\n[用例B] 5内力 连续3张 cost_n=2")
	var cards: Array = []
	for i in range(3):
		cards.append(_make_card("伤", Card.Owner.PLAYER, 2, 0, "5"))

	var bc := _make_battle(cards, [])
	bc.player.inner = 5
	_put_in_hand(bc.player, cards)
	bc._phase_4_settlement()

	var rs: Array = bc.settlement_results
	_check(rs.size() == 3, "结算3对（实际 %d）" % rs.size())
	_check(bc.player.inner == 1, "第3张失效后内力保持1（实际 %d）" % bc.player.inner)

	var r0 := rs[0] as CounterSystem.SettlementResult
	var r1 := rs[1] as CounterSystem.SettlementResult
	var r2 := rs[2] as CounterSystem.SettlementResult
	_check(r0.player_failed == "" and r0.get_player_damage_int() > 0, "第1张生效（5→3）")
	_check(r1.player_failed == "" and r1.get_player_damage_int() > 0, "第2张生效（3→1）")
	_check(r2.player_failed == "resource", "第3张资源不足失效（reason=resource）")
	_check(r2.player_card == null and r2.get_player_damage_int() == 0, "第3张不造成伤害")
	_check(bc.player.inner >= 0, "内力不为负（实际 %d）" % bc.player.inner)

	# 资源前后值写入 SettlementResult
	_check(r0.player_inner_before == 5 and r0.player_inner_after == 3 and r0.player_inner_cost == 2,
		"第1张资源字段 5→3 cost2（实际 %d→%d cost%d）" % [r0.player_inner_before, r0.player_inner_after, r0.player_inner_cost])
	_check(r1.player_inner_before == 3 and r1.player_inner_after == 1 and r1.player_inner_cost == 2,
		"第2张资源字段 3→1 cost2（实际 %d→%d cost%d）" % [r1.player_inner_before, r1.player_inner_after, r1.player_inner_cost])
	_check(r2.player_inner_before == 1 and r2.player_inner_after == 1 and r2.player_inner_cost == 0,
		"第3张资源字段 1→1 cost0（实际 %d→%d cost%d）" % [r2.player_inner_before, r2.player_inner_after, r2.player_inner_cost])


# ——————————————————————————————
#  用例C：破克挡后两招僵直
# ——————————————————————————————

func _test_c_stun_two_moves() -> void:
	print("\n[用例C] 玩家破 vs 敌方挡 → 敌方后续2招僵直")
	var player_cards: Array = [
		_make_card("破", Card.Owner.PLAYER, 1, 0, "5"),
		_make_card("破", Card.Owner.PLAYER, 1, 0, "5"),
		_make_card("破", Card.Owner.PLAYER, 1, 0, "5"),
		_make_card("破", Card.Owner.PLAYER, 1, 0, "5"),
	]
	var enemy_cards: Array = [
		_make_card("挡", Card.Owner.ENEMY, 0, 0, "0"),
		_make_card("破", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("破", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("破", Card.Owner.ENEMY, 1, 0, "5"),
	]
	var bc := _make_battle(player_cards, enemy_cards)
	_put_in_hand(bc.player, player_cards)
	_put_in_hand(bc.enemy, enemy_cards)
	bc._phase_4_settlement()

	var rs: Array = bc.settlement_results
	_check(rs.size() == 4, "结算4对（实际 %d）" % rs.size())
	var r0 := rs[0] as CounterSystem.SettlementResult
	var r1 := rs[1] as CounterSystem.SettlementResult
	var r2 := rs[2] as CounterSystem.SettlementResult
	var r3 := rs[3] as CounterSystem.SettlementResult
	_check(r0.enemy_failed == "" and r0.enemy_card != null, "第N对（破vs挡）正常结算")
	_check(r1.enemy_failed == "stun", "第N+1对敌方僵直失效")
	_check(r2.enemy_failed == "stun", "第N+2对敌方僵直失效")
	_check(r3.enemy_failed == "" and r3.enemy_card != null, "第N+3对敌方恢复正常")


func _test_c_stun_enemy_breaks_player() -> void:
	print("\n[用例C'] 敌方破 vs 玩家挡 → 玩家后续2招僵直")
	var player_cards: Array = [
		_make_card("挡", Card.Owner.PLAYER, 0, 0, "0"),
		_make_card("伤", Card.Owner.PLAYER, 1, 0, "5"),
		_make_card("伤", Card.Owner.PLAYER, 1, 0, "5"),
		_make_card("伤", Card.Owner.PLAYER, 1, 0, "5"),
	]
	var enemy_cards: Array = [
		_make_card("破", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"),
	]
	var bc := _make_battle(player_cards, enemy_cards)
	_put_in_hand(bc.player, player_cards)
	_put_in_hand(bc.enemy, enemy_cards)
	bc._phase_4_settlement()

	var rs: Array = bc.settlement_results
	var r0 := rs[0] as CounterSystem.SettlementResult
	var r1 := rs[1] as CounterSystem.SettlementResult
	var r2 := rs[2] as CounterSystem.SettlementResult
	var r3 := rs[3] as CounterSystem.SettlementResult
	_check(r0.player_failed == "" and r0.player_card != null, "第N对（敌破vs我挡）正常结算")
	_check(r1.player_failed == "stun", "第N+1对玩家僵直失效")
	_check(r2.player_failed == "stun", "第N+2对玩家僵直失效")
	_check(r3.player_failed == "" and r3.player_card != null, "第N+3对玩家恢复正常")


# ——————————————————————————————
#  用例D：挡卡常驻
# ——————————————————————————————

func _test_d_block_persistent() -> void:
	print("\n[用例D] 挡卡常驻：1张挡卡可多槽、结算后仍在手牌")
	var block: Card = _make_card("挡", Card.Owner.PLAYER, 0, 0, "0")
	var player_cards: Array = [block, block, block]
	var enemy_cards: Array = [
		_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"),
		_make_card("伤", Card.Owner.ENEMY, 1, 0, "5"),
	]
	var bc := _make_battle(player_cards, enemy_cards)
	bc.player.hand = [block]
	_put_in_hand(bc.enemy, enemy_cards)
	bc._phase_4_settlement()

	_check(bc.player.hand.size() == 1 and bc.player.hand.has(block), "结算后挡卡仍在手牌")
	_check(bc.player.discard.is_empty(), "挡卡未进入弃牌堆")
	_check(block.current_cd == 0, "挡卡未启动冷却")


# ——————————————————————————————
#  阶段6：6级内功 max_inner >= 10
# ——————————————————————————————

func _test_neigong_level6_max_inner() -> void:
	print("\n[内功] 6级内功 max_inner >= 10")
	var p := Player.new()
	var ng := NeigongCardData.new()
	ng.gradation = 6
	ng.neili = 8
	ng.health = 50
	ng.cpsx = 12
	p.equip_neigong(ng)
	_check(p.max_inner >= 10, "max_inner >= 10（实际 %d，出牌上限 %d）" % [p.max_inner, p.max_cards_per_turn])
	_check(p.max_cards_per_turn == 10, "6级出牌上限 == 10（实际 %d）" % p.max_cards_per_turn)


# ——————————————————————————————
#  阶段6：cards_per_turn=10 连续10张 cost_n=1 逐招扣除
# ——————————————————————————————

func _test_inner_drain_10_cards() -> void:
	print("\n[内力] cards_per_turn=10 连续10张 cost_n=1 逐招扣除")
	var cards: Array = []
	for i in range(10):
		cards.append(_make_card("伤", Card.Owner.PLAYER, 1, 0, "5"))
	var bc := _make_battle(cards, [])
	bc.player.inner = 10
	bc.player.max_inner = 10
	_put_in_hand(bc.player, cards)
	bc._phase_4_settlement()

	_check(bc.settlement_results.size() == 10, "结算10对")
	var all_ok: bool = true
	for r in bc.settlement_results:
		if (r as CounterSystem.SettlementResult).player_failed != "":
			all_ok = false
	_check(all_ok and bc.player.inner == 0, "10张全部生效，内力10→0（实际 %d）" % bc.player.inner)
	_check(bc.player.inner >= 0, "内力不为负")

	# 内力不足：8 内力 10 张 cost_n=1 → 后 2 张失效回手
	var cards2: Array = []
	for i in range(10):
		cards2.append(_make_card("伤", Card.Owner.PLAYER, 1, 0, "5"))
	var bc2 := _make_battle(cards2, [])
	bc2.player.inner = 8
	_put_in_hand(bc2.player, cards2)
	bc2._phase_4_settlement()
	var fails: int = 0
	for r in bc2.settlement_results:
		if (r as CounterSystem.SettlementResult).player_failed == "resource":
			fails += 1
	_check(fails == 2, "8内力时后2张失效（实际 %d 张失效）" % fails)
	_check(bc2.player.inner == 0, "内力保持0不为负（实际 %d）" % bc2.player.inner)
