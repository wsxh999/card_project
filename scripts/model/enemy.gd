class_name Enemy extends RefCounted

## Enemy battle state — mirrors [Player] with additional AI personality.
##
## NPC 性格决定出牌策略（GDD §1.3.1）：
##   攻击型：60%伤 20%破 10%挡 10%神
##   防守型：40%挡 30%神 20%伤 10%破
##   均衡型：各25%均匀分布
##   诡变型：每回合随机切换倾向

signal stat_changed

# ——— personalities ———
enum Personality {
	AGGRESSIVE,   ## 攻击型
	DEFENSIVE,    ## 防守型
	BALANCED,     ## 均衡型
	VOLATILE,     ## 诡变型
}

# ——— resources ———
var hp: int = 50
var max_hp: int = 50
var inner: int = 3
var max_inner: int = 3
var anger: int = 0
var max_anger: int = 10       ## 怒气上限（初始 10，内功每增一级 +10）

# ——— card zones ———
var deck: Array[Card] = []
var hand: Array[Card] = []
var discard: Array[Card] = []

# ——— equipment ———
var equipped_weapon: WeaponCardData = null
var equipped_neigong: NeigongCardData = null
var equipped_qinggong: QinggongCardData = null

# ——— AI ———
var personality: Personality = Personality.BALANCED
## 移动倾向："toward"/"away"/"none"/"auto"（auto=按性格逻辑）
var move_tendency: String = "auto"
## Override personality weights at runtime (used by 诡变型).
var current_weights: Dictionary = {}

# ——— cards per turn ———
var max_cards_per_turn: int = 1
var _hand_limit: int = 0  ## 手牌上限（0=不限）
var draw_per_turn: int = 1  ## 每回合抽牌数（跟随内功 gradation）

# ——— scripted pattern（固定出牌模式，测试 Boss 用；空数组=走 AI 权重）———
var scripted_pattern: Array[String] = []
var _pattern_index: int = 0

# ——— status effects ———
var status_effects: Array[Dictionary] = []

# ——— AI memory (for counter-prediction) ———
var last_player_card_types: Array[String] = []


# ——————————————————————————————
#  Initialization
# ——————————————————————————————

func init_from_template(hp_val: int, max_hp_val: int, inner_val: int, max_inner_val: int,
		pers: Personality, weapon: WeaponCardData = null, neigong: NeigongCardData = null) -> void:
	hp = hp_val
	max_hp = max_hp_val
	inner = inner_val
	max_inner = max_inner_val
	personality = pers
	if weapon:
		equipped_weapon = weapon
	if neigong:
		equipped_neigong = neigong
		max_anger = max(10, 10 * neigong.gradation)  ## 怒气上限与内功等级（gradation）挂钩
		draw_per_turn = DeckUtils.draw_per_turn_for_gradation(neigong.gradation)
		max_cards_per_turn = DeckUtils.cards_per_turn_for_gradation(neigong.gradation)
		max_inner = max(neigong.neili, max_cards_per_turn)  ## 内力随内功等级：至少够出满卡


func init_deck(cards: Array[Card], initial_draw: int = -1, hand_limit: int = 0) -> void:
	deck = cards.duplicate()
	deck.shuffle()
	hand.clear()
	discard.clear()
	_hand_limit = hand_limit
	var draw_n: int = initial_draw if initial_draw > 0 else min(3, deck.size())
	draw_cards(draw_n)


# ——————————————————————————————
#  Deck / Hand
# ——————————————————————————————

func draw_cards(n: int) -> void:
	for _i in range(n):
		if _hand_limit > 0 and hand.size() >= _hand_limit:
			break
		if deck.is_empty():
			_reshuffle_discard_into_deck()
		if deck.is_empty():
			break
		var card: Card = DeckUtils.draw_weighted(deck)
		if card != null:
			hand.append(card)


func _reshuffle_discard_into_deck() -> void:
	if discard.is_empty():
		return
	deck = discard.duplicate()
	discard.clear()
	deck.shuffle()


func play_card(card: Card) -> void:
	var idx: int = hand.find(card)
	if idx >= 0:
		hand.remove_at(idx)
		card.start_cooldown()
		discard.append(card)


func spend_inner(amount: int) -> bool:
	if inner < amount:
		return false
	inner -= amount
	stat_changed.emit()
	return true


func spend_anger(amount: int) -> bool:
	if anger < amount:
		return false
	anger -= amount
	stat_changed.emit()
	return true


func gain_anger(amount: int) -> void:
	anger = min(anger + amount, max_anger)
	stat_changed.emit()


func regen_inner(extra: int = 0) -> void:
	inner = min(inner + 2 + extra, max_inner)
	stat_changed.emit()


func take_damage(amount: float) -> int:
	var actual: int = max(int(amount), 1)
	hp = max(hp - actual, 0)
	stat_changed.emit()
	return actual


func heal(amount: int) -> void:
	hp = min(hp + amount, max_hp)
	stat_changed.emit()


func tick_cooldowns() -> void:
	for card in deck:
		card.tick_cooldown()
	for card in hand:
		card.tick_cooldown()
	for card in discard:
		card.tick_cooldown()


func tick_status_effects() -> void:
	var to_remove: Array = []
	for eff in status_effects:
		# 僵直（stun）按"后续招数"结算，不在此递减（见 consume_stun_action）。
		if not eff.has("duration"):
			continue
		eff["duration"] = eff["duration"] - 1
		if eff["type"] == "poison":
			take_damage(eff["value"])
		if eff["duration"] <= 0:
			to_remove.append(eff)
	for eff in to_remove:
		status_effects.erase(eff)


func add_status_effect(type: String, value: float, duration: int) -> void:
	status_effects.append({ "type": type, "value": value, "duration": duration })


## 是否处于僵直状态（stun 剩余行动次数 > 0）。
func is_stunned() -> bool:
	for eff in status_effects:
		if eff["type"] == "stun" and int(eff.get("remaining_actions", 0)) > 0:
			return true
	return false


## 施加僵直（覆盖旧僵直，避免叠加）。[param actions] 为后续失效的招数。
func apply_stun(actions: int) -> void:
	for i in range(status_effects.size() - 1, -1, -1):
		if status_effects[i]["type"] == "stun":
			status_effects.remove_at(i)
	status_effects.append({ "type": "stun", "value": 0, "remaining_actions": actions })
	stat_changed.emit()


## 消耗一次僵直行动（该方一张卡因僵直失效时调用）。减到 0 立即清除。
func consume_stun_action() -> void:
	for i in range(status_effects.size() - 1, -1, -1):
		if status_effects[i]["type"] == "stun":
			status_effects[i]["remaining_actions"] = int(status_effects[i].get("remaining_actions", 0)) - 1
			if int(status_effects[i]["remaining_actions"]) <= 0:
				status_effects.remove_at(i)
			stat_changed.emit()
			return


func is_dead() -> bool:
	return hp <= 0


# ——————————————————————————————
#  AI 出牌决策 (GDD §1.3.1 + §3.4)
# ——————————————————————————————

## Select cards to play this turn. Returns an array of selected [Card].
## [param distance] is the current player-enemy distance.
func choose_cards(distance: int) -> Array[Card]:
	# 固定出牌模式：按 pattern 轮转挑选，覆盖 AI 权重
	if not scripted_pattern.is_empty():
		return _choose_scripted(distance)

	var selected: Array[Card] = []
	var remaining_inner: int = inner
	var remaining_anger: int = anger

	# 诡变型：每回合随机切换权重
	if personality == Personality.VOLATILE:
		_generate_volatile_weights()

	# Score all playable cards
	var scored: Array[Dictionary] = []
	for card in hand:
		if not _ai_can_play(card, remaining_inner, remaining_anger, distance):
			continue
		var s: float = _score_card(card, distance)
		scored.append({ "card": card, "score": s })

	# Sort by score descending
	scored.sort_custom(func(a, b): return a["score"] > b["score"])

	# Pick top cards up to max_cards_per_turn
	for entry in scored:
		if selected.size() >= max_cards_per_turn:
			break
		var card: Card = entry["card"]
		# Deduct cost
		if card.data is FightCardData:
			var fc: FightCardData = card.data as FightCardData
			if fc.cost_n > 0 and remaining_inner >= fc.cost_n:
				remaining_inner -= fc.cost_n
			elif fc.cost_a > 0 and remaining_anger >= fc.cost_a:
				remaining_anger -= fc.cost_a
			else:
				continue
		selected.append(card)

	return selected


## 脚本化出牌：按 scripted_pattern 轮转，每步从手牌挑一张对应 sub_type 的可打牌；
## 手牌无该类型则跳过该步（pattern 继续轮转）。
func _choose_scripted(distance: int) -> Array[Card]:
	var selected: Array[Card] = []
	var remaining_inner: int = inner
	var remaining_anger: int = anger
	for _i in range(max_cards_per_turn):
		var target_sub: String = scripted_pattern[_pattern_index % scripted_pattern.size()]
		_pattern_index += 1
		var chosen: Card = _pick_card_of_type(target_sub, selected, remaining_inner, remaining_anger, distance)
		if chosen == null:
			continue
		var fc: FightCardData = chosen.data as FightCardData
		if fc != null:
			if fc.cost_n > 0:
				remaining_inner -= fc.cost_n
			if fc.cost_a > 0:
				remaining_anger -= fc.cost_a
		selected.append(chosen)
	return selected


## 从手牌挑一张指定 sub_type 的可打牌（跳过已选中的牌）。
func _pick_card_of_type(sub: String, selected: Array[Card], current_inner: int, current_anger: int, distance: int) -> Card:
	for card in hand:
		if selected.has(card):
			continue
		if card.get_sub_type() != sub:
			continue
		if not _ai_can_play(card, current_inner, current_anger, distance):
			continue
		return card
	return null


func _ai_can_play(card: Card, current_inner: int, current_anger: int, distance: int) -> bool:
	return card.can_play(current_inner, current_anger, distance, equipped_weapon)


func _score_card(card: Card, distance: int) -> float:
	var score: float = 0.0
	var sub: String = card.get_sub_type()

	# 1. Base damage score
	score += card.get_damage_value() * 10.0

	# 2. Counter-prediction bonus（基于玩家上回合出牌类型推断）
	if last_player_card_types.size() > 0:
		var predicted: String = last_player_card_types[0]  # 简化：只取最常见的
		var counter_bonus: float = _predict_counter_multiplier(sub, predicted)
		score += counter_bonus * 50.0

	# 3. Distance suitability
	if equipped_weapon and equipped_weapon.attack_range > 0:
		if distance <= equipped_weapon.attack_range:
			score += 30.0
		else:
			score -= 100.0

	# 4. Survival priority (HP < 30% → prefer 挡/神)
	if hp < max_hp * 0.3:
		if sub in ["挡", "神"]:
			score += 40.0

	# 5. Personality weight multiplier (§3.4)
	score *= _personality_weight(sub)

	# 6. Random deviation (20% 随机)
	score += randf_range(-20.0, 20.0)

	return score


## Predict what card type the player might play, based on last observed types.
func _predict_counter_multiplier(my_type: String, enemy_type: String) -> float:
	# 查克制矩阵：my_type vs enemy_type = player_mult
	var result: Dictionary = DataLoader.get_counter(my_type, enemy_type)
	return result.get("player_mult", 1.0)


func _personality_weight(sub_type: String) -> float:
	match sub_type:
		"伤": return _get_weight("伤")
		"破": return _get_weight("破")
		"挡": return _get_weight("挡")
		"神": return _get_weight("神")
	return 1.0


func _get_weight(sub_type: String) -> float:
	if not current_weights.is_empty():
		return current_weights.get(sub_type, 0.25)
	match personality:
		Personality.AGGRESSIVE:
			return { "伤": 0.60, "破": 0.20, "挡": 0.10, "神": 0.10 }[sub_type]
		Personality.DEFENSIVE:
			return { "伤": 0.20, "破": 0.10, "挡": 0.40, "神": 0.30 }[sub_type]
		Personality.BALANCED:
			return 0.25
		_:
			return 0.25


func _generate_volatile_weights() -> void:
	# 诡变型：随机生成四维权重，归一化
	var raw: Dictionary = {
		"伤": randf_range(0.0, 1.0),
		"破": randf_range(0.0, 1.0),
		"挡": randf_range(0.0, 1.0),
		"神": randf_range(0.0, 1.0),
	}
	var total: float = raw["伤"] + raw["破"] + raw["挡"] + raw["神"]
	for key in raw:
		raw[key] = raw[key] / total
	current_weights = raw


# ——————————————————————————————
#  NPC 移动决策 (GDD §3.4)
# ——————————————————————————————

enum MoveDir { TOWARD, AWAY, NONE }

## Decide NPC movement direction based on weapon range and personality (GDD §2.6 + §3.4).
func decide_movement(current_distance: int) -> int:
	if equipped_weapon == null:
		return MoveDir.NONE

	var preferred: int = equipped_weapon.attack_range  # weapon max range → preferred distance

	# Base decision: move to stay in weapon range
	var base_dir: int = MoveDir.NONE
	if current_distance < preferred:
		base_dir = MoveDir.AWAY
	elif current_distance > preferred:
		base_dir = MoveDir.TOWARD

	# Personality tweak (GDD §2.6 NPC 轻功行为)
	match personality:
		Personality.AGGRESSIVE:
			# 激进型：倾向靠近
			return MoveDir.TOWARD
		Personality.DEFENSIVE:
			# 保守型：倾向远离
			return MoveDir.AWAY
		Personality.VOLATILE:
			# 游击型：随机靠近/远离
			return MoveDir.TOWARD if randf() < 0.5 else MoveDir.AWAY
		_:
			# 均衡型 / Boss型：base range decision + random drift
			if base_dir != MoveDir.NONE:
				return base_dir
			if randf() < 0.3:
				return MoveDir.TOWARD if randf() < 0.5 else MoveDir.AWAY
			return MoveDir.NONE
