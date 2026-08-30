class_name CounterSystem extends RefCounted

## Stateless counter-resolution engine (§1.3).
##
## Takes a pair of cards + current distance and produces a [SettlementResult]
## describing who dealt how much damage and why.
##
## The damage formula (GDD §1.3) is:
##   final = base_damage
##         × counter_mult  (0 / 0.5 / 1.0 / 2.0)
##         × distance_mult (0 or 1)
##         × defense_mult  ((100 - defense%) / 100)
##         − neigong_flat  (int(defense_nei / 100))
##         × buff_mult
##         × resonance_mult
##   minimum = 1


# ——————————————————————————————
#  SettlementResult
# ——————————————————————————————

class SettlementResult:
	var player_card: Card = null
	var enemy_card: Card = null
	var player_damage: float = 0.0    ## Damage the player deals to the enemy
	var enemy_damage: float = 0.0     ## Damage the enemy deals to the player
	var counter_level: int = 0        ## -2 (被完全克制) … +2 (完全克制)
	var is_distance_invalid: bool = false
	var result_type: String = ""      ## "counter_full", "counter_advantage", "neutral",
									  ## "counter_disadvantage", "counter_failed",
									  ## "distance_invalid", "qi_effect"
	var player_failed: String = ""      ## 玩家卡失效原因 "stun"/"resource"，空=正常
	var enemy_failed: String = ""       ## 敌方卡失效原因 "stun"/"resource"，空=正常
	var failed_player_card: Card = null ## 失效的玩家卡（player_card 已置 null，供日志）
	var failed_enemy_card: Card = null  ## 失效的敌方卡

	# ——— 资源快照（进入本对前 / 本对结束后）与本次费用 ———
	var player_inner_before: int = 0
	var player_inner_after: int = 0
	var player_anger_before: int = 0
	var player_anger_after: int = 0
	var enemy_inner_before: int = 0
	var enemy_inner_after: int = 0
	var enemy_anger_before: int = 0
	var enemy_anger_after: int = 0
	var player_inner_cost: int = 0
	var player_anger_cost: int = 0
	var enemy_inner_cost: int = 0
	var enemy_anger_cost: int = 0

	# ——— 破克挡事件（供 UI 日志输出"破防/僵直"）———
	var player_stunned: bool = false   ## 本对我方被破防，进入后续2招僵直（敌方破克我方挡）
	var enemy_stunned: bool = false    ## 本对敌方被破防，进入后续2招僵直（我方破克敌方挡）

	func get_player_damage_int() -> int:
		return max(int(player_damage), 0)

	func get_enemy_damage_int() -> int:
		return max(int(enemy_damage), 0)


# ——————————————————————————————
#  Public API
# ——————————————————————————————

## Resolve one card pair. Both [param player_card] and [param enemy_card] may
## be [code]null[/code] (one side didn't play).
func resolve_pair(player_card: Card, enemy_card: Card, distance: int,
		player: Player = null, _enemy: Enemy = null) -> SettlementResult:
	var result: SettlementResult = SettlementResult.new()
	result.player_card = player_card
	result.enemy_card = enemy_card

	# -- Neither side played? --
	if player_card == null and enemy_card == null:
		result.result_type = "neutral"
		return result

	# -- Only one side played: the other takes full damage --
	if player_card == null:
		result.enemy_damage = _calc_damage(
			enemy_card, null, distance, 1.0
		)
		result.counter_level = 0
		result.result_type = "neutral"
		return result

	if enemy_card == null:
		result.player_damage = _calc_damage(
			player_card, player, distance, 1.0
		)
		result.counter_level = 0
		result.result_type = "neutral"
		return result

	# -- Both sides: look up counter matrix --
	var p_sub: String = player_card.get_sub_type()
	var e_sub: String = enemy_card.get_sub_type()

	var counter: Dictionary = DataLoader.get_counter(p_sub, e_sub)
	var player_mult: float = counter.get("player_mult", 1.0)
	var enemy_mult: float = counter.get("enemy_mult", 1.0)

	# -- Distance check —
	#     距离无效（结算时）：卡牌攻击距离不包含当前距离 → 双方伤害归零
	var dist_invalid: bool = false
	if _is_attack_card(player_card) and _is_distance_out_of_range(player_card, enemy_card, distance):
		dist_invalid = true
		result.is_distance_invalid = true

	if dist_invalid:
		result.player_damage = 0.0
		result.enemy_damage = 0.0
		result.counter_level = 0
		result.result_type = "distance_invalid"
		return result

	# -- Calculate damage for both sides --
	result.player_damage = _calc_damage(
		player_card, player, distance, player_mult
	)
	result.enemy_damage = _calc_damage(
		enemy_card, null, distance, enemy_mult
	)

	# -- Determine counter level from multipliers --
	result.counter_level = _derive_counter_level(player_mult, enemy_mult)

	# -- Result type —
	if result.is_distance_invalid:
		result.result_type = "distance_invalid"
	elif player_card.get_sub_type() == "神" or enemy_card.get_sub_type() == "神":
		result.result_type = "qi_effect"
	else:
		match result.counter_level:
			2, -2: result.result_type = "counter_full" if result.counter_level > 0 else "counter_failed"
			1, -1: result.result_type = "counter_advantage" if result.counter_level > 0 else "counter_disadvantage"
			_: result.result_type = "neutral"

	return result


## Resolve a full turn's worth of card pairs. Pads the shorter array with nulls.
func resolve_turn(player_cards: Array[Card], enemy_cards: Array[Card], distance: int,
		player: Player = null, enemy: Enemy = null) -> Array[SettlementResult]:
	var results: Array[SettlementResult] = []
	var n: int = max(player_cards.size(), enemy_cards.size())

	for i in range(n):
		var pc: Card = player_cards[i] if i < player_cards.size() else null
		var ec: Card = enemy_cards[i] if i < enemy_cards.size() else null
		results.append(resolve_pair(pc, ec, distance, player, enemy))

	return results


# ——————————————————————————————
#  Damage formula (§1.3)
# ——————————————————————————————

func _calc_damage(card: Card, attacker, distance: int,
		attack_mult: float) -> float:
	var base: float = card.get_damage_value()
	if base <= 0.0:
		return 0.0

	if attack_mult <= 0.0:
		return 0.0  # 被克制方攻击完全无效（0系数），不触发最小伤害

	var mult: float = attack_mult              # 克制系数
	mult *= _distance_mult(card, distance)     # 距离修正
	mult *= _defense_mult(card)                # 防御修正

	var dmg: float = base * mult

	# 内功防御减免 (flat subtraction)
	dmg -= _neigong_defense_reduction(attacker)

	# Buff / Debuff
	dmg *= _buff_mult(attacker, card)

	# 属性共鸣加成
	dmg *= _resonance_mult(attacker, card)

	# Minimum damage = 1
	if dmg < 1.0 and base > 0.0:
		dmg = 1.0

	return dmg


func _distance_mult(card: Card, distance: int) -> float:
	# 神卡和挡卡不检查距离
	var sub: String = card.get_sub_type()
	if sub in ["挡", "神", ""]:
		return 1.0
	# 攻击卡：检查距离是否在武器射程内
	var max_range: int = card.get_attack_range_max()
	if max_range > 0 and distance > max_range:
		return 0.0
	return 1.0


func _defense_mult(card: Card) -> float:
	var def: float = card.get_defense_value()
	if def <= 0.0:
		return 1.0
	return (100.0 - def) / 100.0


func _neigong_defense_reduction(attacker) -> float:
	# Only relevant when the target has neigong equipment.
	# attacker must be a Player with equipped_neigong.
	if attacker != null and attacker is Player:
		var p: Player = attacker as Player
		if p.equipped_neigong != null:
			return float(p.equipped_neigong.defense_nei) / 100.0
	return 0.0


func _buff_mult(attacker, card: Card) -> float:
	if attacker == null:
		return 1.0
	# Collect buff/debuff values
	var buff: int = card.get_buff()
	var debuff: int = card.get_debuff()
	var total: float = 1.0
	if buff > 0:
		total += buff * 0.1  # buff值 → 10% per point
	if debuff > 0:
		total -= debuff * 0.1
	return max(total, 0.1)


func _resonance_mult(attacker, card: Card) -> float:
	if attacker == null:
		return 1.0
	if card.data is FightCardData:
		var fc: FightCardData = card.data as FightCardData
		if attacker is Player:
			var p: Player = attacker as Player
			return p.get_resonance_damage_mult(fc.attribute)
	return 1.0


# ——————————————————————————————
#  Helpers
# ——————————————————————————————

func _is_attack_card(card: Card) -> bool:
	return card.get_sub_type() in ["伤", "破"]


func _is_distance_out_of_range(player_card: Card, enemy_card: Card, distance: int) -> bool:
	var max_range: int = player_card.get_attack_range_max()
	if max_range <= 0:
		return false
	# Also check enemy card's range
	var e_max_range: int = enemy_card.get_attack_range_max()
	var effective_max: int = max_range
	if e_max_range > 0:
		effective_max = min(max_range, e_max_range)
	return distance > effective_max


func _should_apply_defense(card: Card) -> bool:
	var sub: String = card.get_sub_type()
	return sub in ["伤", "破"]  # Only attack cards are affected by defense


func _derive_counter_level(player_mult: float, enemy_mult: float) -> int:
	if player_mult == 2.0 and enemy_mult == 0.0:
		return 2
	if player_mult == 0.0 and enemy_mult == 2.0:
		return -2
	if player_mult == 1.0 and enemy_mult == 0.5:
		return 1
	if player_mult == 0.5 and enemy_mult == 1.0:
		return -1
	return 0


# ——————————————————————————————
#  克制方向（共享）
# ——————————————————————————————

## 判断 [param a_sub] 是否克制 [param b_sub]（伤克破、破克挡、挡克伤；神不参与克制）。
static func is_counter(a_sub: String, b_sub: String) -> bool:
	var counters: Dictionary = { "伤": "破", "破": "挡", "挡": "伤" }
	return counters.get(a_sub, "") == b_sub
