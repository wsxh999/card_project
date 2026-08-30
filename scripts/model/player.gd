class_name Player extends RefCounted

## Player battle state — hand, deck, equipment, resources.
##
## Designed as a plain object (not a Node) so it can be instantiated
## freely in tests or AI simulation.

signal stat_changed
signal hand_changed
signal equipment_changed

# ——— resources ———
var hp: int = 100
var max_hp: int = 100
var inner: int = 3           ## 当前内力
var max_inner: int = 3        ## 最大内力（由内功决定）
var anger: int = 0            ## 怒气
var max_anger: int = 10       ## 怒气上限（初始 10，内功每增一级 +10）

# ——— card zones ———
var deck: Array[Card] = []       ## 抽牌堆
var hand: Array[Card] = []       ## 手牌
var discard: Array[Card] = []    ## 弃牌堆

# ——— equipment slots ———
var equipped_weapon: WeaponCardData = null
var equipped_neigong: NeigongCardData = null
var equipped_qinggong: QinggongCardData = null

# ——— meridian slots ———
var meridian_slots: Array[JingmaiCardData] = []
var max_meridian_slots: int = 1

# ——— hand / draw limits (affected by neigong cpsx) ———
var max_hand_size: int = 5
var max_cards_per_turn: int = 4  ## 每回合最多出牌数（对齐 UI 4 个出牌槽）
var draw_per_turn: int = 1       ## 每回合抽牌数（随内功 gradation）

# ——— status effects ———
## Each entry: { type: String, value: float, duration: int }
var status_effects: Array[Dictionary] = []


# ——————————————————————————————
#  Initialization
# ——————————————————————————————

func init_from_neigong(neigong: NeigongCardData) -> void:
	equip_neigong(neigong)
	hp = max_hp
	inner = max_inner
	anger = 0


## Equip / unequip helpers

func equip_weapon(weapon: WeaponCardData) -> void:
	equipped_weapon = weapon
	equipment_changed.emit()

func equip_neigong(neigong: NeigongCardData) -> void:
	equipped_neigong = neigong
	max_hp = 100 + neigong.health
	max_cards_per_turn = DeckUtils.cards_per_turn_for_gradation(neigong.gradation)
	draw_per_turn = DeckUtils.draw_per_turn_for_gradation(neigong.gradation)
	max_inner = max(neigong.neili, max_cards_per_turn)  ## 内力随内功等级：至少够出满卡
	max_anger = max(10, 10 * neigong.gradation)  ## 怒气上限与内功等级（gradation）挂钩
	max_hand_size = neigong.cpsx
	equipment_changed.emit()

func equip_qinggong(qinggong: QinggongCardData) -> void:
	equipped_qinggong = qinggong
	equipment_changed.emit()

func add_meridian(jingmai: JingmaiCardData) -> void:
	if meridian_slots.size() < max_meridian_slots:
		meridian_slots.append(jingmai)
		equipment_changed.emit()


# ——————————————————————————————
#  Deck / Hand management
# ——————————————————————————————

## Shuffle [param cards] into the deck and draw [param initial_draw] cards.
func init_deck(cards: Array[Card], initial_draw: int = -1) -> void:
	deck = cards.duplicate()
	deck.shuffle()
	hand.clear()
	discard.clear()
	var draw_n: int = initial_draw if initial_draw > 0 else min(max_hand_size, deck.size())
	draw_cards(draw_n)
	_ensure_block_card_in_hand()


## 挡卡是固定资源：确保手牌恒有 1 张挡卡（若初始抽牌未抽到，则从牌堆取出放入手牌）。
func _ensure_block_card_in_hand() -> void:
	for card in hand:
		if card.get_sub_type() == "挡":
			return  # 已有挡卡
	for i in range(deck.size() - 1, -1, -1):
		if deck[i].get_sub_type() == "挡":
			hand.append(deck[i])
			deck.remove_at(i)
			hand_changed.emit()
			return


func draw_cards(n: int) -> void:
	for _i in range(n):
		if deck.is_empty():
			_reshuffle_discard_into_deck()
		if deck.is_empty():
			break
		var card: Card = DeckUtils.draw_weighted(deck)
		if card != null:
			hand.append(card)
	hand_changed.emit()


func _reshuffle_discard_into_deck() -> void:
	if discard.is_empty():
		return
	deck = discard.duplicate()
	discard.clear()
	deck.shuffle()


## Move [param card] from hand to discard and start its cooldown.
func play_card(card: Card) -> void:
	var idx: int = hand.find(card)
	if idx >= 0:
		hand.remove_at(idx)
		card.start_cooldown()
		discard.append(card)
		hand_changed.emit()


## Discard a card directly (no cooldown).
func discard_card(card: Card) -> void:
	var idx: int = hand.find(card)
	if idx >= 0:
		hand.remove_at(idx)
		discard.append(card)
		hand_changed.emit()


# ——————————————————————————————
#  Resource management
# ——————————————————————————————

## Spend inner energy. Returns false if insufficient.
func spend_inner(amount: int) -> bool:
	if inner < amount:
		return false
	inner -= amount
	stat_changed.emit()
	return true


## Spend anger. Returns false if insufficient.
func spend_anger(amount: int) -> bool:
	if anger < amount:
		return false
	anger -= amount
	stat_changed.emit()
	return true


## Gain anger (受击时调用). Capped at max_anger.
func gain_anger(amount: int) -> void:
	anger = min(anger + amount, max_anger)
	stat_changed.emit()


## Recover inner at turn start (default +2, +坤阴共鸣额外).
func regen_inner(extra: int = 0) -> void:
	inner = min(inner + 2 + extra, max_inner)
	stat_changed.emit()


## Take damage. Returns the actual HP lost.
func take_damage(amount: float) -> int:
	var actual: int = max(int(amount), 1)  # 最小伤害=1
	hp = max(hp - actual, 0)
	stat_changed.emit()
	return actual


## Heal HP.
func heal(amount: int) -> void:
	hp = min(hp + amount, max_hp)
	stat_changed.emit()


# ——————————————————————————————
#  Turn mechanics
# ——————————————————————————————

## Call at the start of each turn (阶段1).
func tick_cooldowns() -> void:
	# Tick all cards in all zones — a card in discard should still cool down
	for card in deck:
		card.tick_cooldown()
	for card in hand:
		card.tick_cooldown()
	for card in discard:
		card.tick_cooldown()


## Apply DoT effects at turn start.
func tick_status_effects() -> void:
	var to_remove: Array = []
	for eff in status_effects:
		# 僵直（stun）按"后续招数"结算，不在此递减（见 consume_stun_action）。
		if not eff.has("duration"):
			continue
		eff["duration"] = eff["duration"] - 1
		# 中毒等 DoT：每回合扣血
		if eff["type"] == "poison":
			take_damage(eff["value"])
		if eff["duration"] <= 0:
			to_remove.append(eff)
	for eff in to_remove:
		status_effects.erase(eff)
	if to_remove.size() > 0:
		stat_changed.emit()


## Add a status effect (e.g. poison).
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


## Check combat-end conditions.
func is_dead() -> bool:
	return hp <= 0


# ——————————————————————————————
#  Resonance helpers
# ——————————————————————————————

## Whether the neigong attribute matches a given wuxue attribute (共鸣).
func has_resonance(wuxue_attr: String) -> bool:
	if equipped_neigong == null:
		return false
	return equipped_neigong.attribute != "" and equipped_neigong.attribute == wuxue_attr


## Get the resonance multiplier for damage calculation.
func get_resonance_damage_mult(wuxue_attr: String) -> float:
	if not has_resonance(wuxue_attr):
		return 1.0
	var res_data: Dictionary = DataLoader.get_resonance(equipped_neigong.attribute, wuxue_attr)
	if res_data.is_empty():
		return 1.0
	return 1.0 + res_data.get("damage_bonus", 0.0)


## Get resonance inner regen bonus.
func get_resonance_inner_regen(wuxue_attr: String) -> int:
	if not has_resonance(wuxue_attr):
		return 0
	var res_data: Dictionary = DataLoader.get_resonance(equipped_neigong.attribute, wuxue_attr)
	return res_data.get("inner_regen", 0)
