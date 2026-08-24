class_name BattleController extends Node

## Battle main controller — drives the 6-phase turn flow (GDD §1.3).
##
## Usage:
##   1. Instantiate (or autoload)
##   2. Call [method init_battle] with player / enemy / distance
##   3. Call [method start_battle] to begin the turn loop
##
## Signal flow:
##   equipment_phase_started → UI shows equipment picker
##     →  UI calls [method confirm_equipment]
##   player_response_phase_started → UI enables card slots
##     →  UI calls [method confirm_player_cards]
##   settlement_complete → UI reads [member settlement_results]
##   battle_ended → game transitions to map / game-over

# ——— signals ———
signal battle_started
signal equipment_phase_started
signal equipment_confirmed
signal turn_started(turn_number: int)
signal enemy_card_revealed(index: int, card: Card)
signal all_enemy_cards_revealed
signal player_response_phase_started
signal player_cards_confirmed
signal settlement_complete(results: Array)
signal animations_complete
signal distance_changed(new_distance: int)
signal battle_ended(winner: String)  # "player" / "enemy" / "escape"

# ——— references ———
var player: Player = null
var enemy: Enemy = null
var counter_system: CounterSystem = CounterSystem.new()

# ——— battle state ———
var current_distance: int = 3        ## 敌我距离 (1-8)
var turn_number: int = 0
var is_first_turn: bool = true

# ——— current turn ———
var enemy_played_cards: Array[Card] = []
var player_played_cards: Array[Card] = []
var settlement_results: Array = []   ## Array[CounterSystem.SettlementResult]

# ——— distance limits ———
const MIN_DISTANCE := 1
const MAX_DISTANCE := 8
const ESCAPE_DISTANCE := 9           ## >8 → 脱离战斗


# ——————————————————————————————
#  Initialization
# ——————————————————————————————

## Wire up player and enemy. Call before [method start_battle].
func init_battle(p_player: Player, p_enemy: Enemy, initial_distance: int = 3) -> void:
	player = p_player
	enemy = p_enemy
	current_distance = clampi(initial_distance, MIN_DISTANCE, MAX_DISTANCE)
	turn_number = 0
	is_first_turn = true
	enemy_played_cards.clear()
	player_played_cards.clear()
	settlement_results.clear()


# ——————————————————————————————
#  Main loop
# ——————————————————————————————

## Start the battle. Runs the turn loop until someone is dead or escapes.
func start_battle() -> void:
	battle_started.emit()

	while true:
		# ——— 阶段0：整备环节（仅第0回合）———
		if is_first_turn:
			await _phase_0_equipment()

		# ——— 阶段1：回合刷新 ———
		_phase_1_refresh()

		# Check win/loss before proceeding
		if _check_battle_end():
			return

		# ——— 阶段2：敌方出牌（逐张揭示）———
		await _phase_2_enemy_play()

		# ——— 阶段3：玩家响应 ———
		await _phase_3_player_response()

		# ——— 阶段4：结算 ———
		_phase_4_settlement()

		# Check win/loss after damage
		if _check_battle_end():
			return

		# ——— 阶段5：动画播放 ———
		await _phase_5_animation()

		# ——— 阶段6：回合结束 ———
		_phase_6_turn_end()

		# Check win/loss / escape after turn end
		if _check_battle_end():
			return

		turn_number += 1
		is_first_turn = false


# ——————————————————————————————
#  Phase 0 — 整备环节
# ——————————————————————————————

func _phase_0_equipment() -> void:
	equipment_phase_started.emit()
	await equipment_confirmed  # UI calls confirm_equipment() after player picks
	is_first_turn = false


## Called by the UI after the player finishes equipment selection.
func confirm_equipment(weapon: WeaponCardData, neigong: NeigongCardData,
		qinggong: QinggongCardData, deck_cards: Array[Card]) -> void:
	if weapon:
		player.equip_weapon(weapon)
		# Set initial distance based on weapon max range
		current_distance = weapon.attack_range
	if neigong:
		player.init_from_neigong(neigong)
	if qinggong:
		player.equip_qinggong(qinggong)

	# Initialize player deck & draw starting hand
	if deck_cards.size() > 0:
		player.init_deck(deck_cards)

	equipment_confirmed.emit()


# ——————————————————————————————
#  Phase 1 — 回合刷新
# ——————————————————————————————

func _phase_1_refresh() -> void:
	turn_started.emit(turn_number)

	# CD-1 for all cards in hand
	player.tick_cooldowns()
	enemy.tick_cooldowns()

	# DoT tick
	player.tick_status_effects()
	enemy.tick_status_effects()

	# 玩家回内 +2/回合（坤阴共鸣额外 +1）
	var extra_regen: int = 0
	if player.equipped_neigong != null and player.equipped_neigong.attribute == "坤阴":
		extra_regen = 1
	player.regen_inner(extra_regen)
	enemy.regen_inner(0)

	# 敌方 AI 出牌选择
	enemy_played_cards = enemy.choose_cards(current_distance)

	# 敌方根据 AI 类型移动
	_enemy_auto_move()

	# Clear previous turn state
	player_played_cards.clear()
	settlement_results.clear()


# ——————————————————————————————
#  Phase 2 — 敌方出牌（逐张揭示）
# ——————————————————————————————

func _phase_2_enemy_play() -> void:
	for i in range(enemy_played_cards.size()):
		enemy_card_revealed.emit(i, enemy_played_cards[i])
		await get_tree().create_timer(0.5).timeout
	all_enemy_cards_revealed.emit()


# ——————————————————————————————
#  Phase 3 — 玩家响应
# ——————————————————————————————

func _phase_3_player_response() -> void:
	player_response_phase_started.emit()
	await player_cards_confirmed  # UI calls confirm_player_cards() when done


## Called by the UI after the player selects response cards.
## [param cards] — the cards the player chose to play this turn.
## [param qinggong_direction] — "pull" (拉近) or "push" (拉远), or "" for none.
func confirm_player_cards(cards: Array[Card], qinggong_direction: String = "") -> void:
	# 每回合最多出 max_cards_per_turn 张牌（当前=4，对应4个槽位），防御性截断
	var to_play: Array[Card] = cards
	if to_play.size() > player.max_cards_per_turn:
		to_play = to_play.slice(0, player.max_cards_per_turn)

	# 防御性资源校验：多张牌总消耗不能超过当前值，否则取消出牌
	var need_inner: int = 0
	var need_anger: int = 0
	for card in to_play:
		if card.data is FightCardData:
			var fc: FightCardData = card.data as FightCardData
			if fc.cost_n > 0:
				need_inner += fc.cost_n
			if fc.cost_a > 0:
				need_anger += fc.cost_a
	if need_inner > player.inner or need_anger > player.anger:
		push_warning("BattleController.confirm_player_cards: 资源不足，取消出牌")
		return

	player_played_cards = to_play.duplicate()

	# Apply qinggong direction change
	if qinggong_direction != "" and player.equipped_qinggong != null:
		var delta: int = player.equipped_qinggong.range_change
		match qinggong_direction:
			"pull":
				current_distance = clampi(current_distance - delta, MIN_DISTANCE, MAX_DISTANCE)
			"push":
				current_distance = clampi(current_distance + delta, MIN_DISTANCE, MAX_DISTANCE)
		distance_changed.emit(current_distance)

	# Deduct resources for each played card
	for card in to_play:
		if card.data is FightCardData:
			var fc: FightCardData = card.data as FightCardData
			if fc.cost_n > 0:
				player.spend_inner(fc.cost_n)
			if fc.cost_a > 0:
				player.spend_anger(fc.cost_a)
		# Move card from hand to played
		player.play_card(card)

	player_cards_confirmed.emit()


# ——————————————————————————————
#  Phase 4 — 结算
# ——————————————————————————————

func _phase_4_settlement() -> void:
	settlement_results = counter_system.resolve_turn(
		player_played_cards, enemy_played_cards, current_distance, player, enemy
	)

	for result in settlement_results:
		var sr: CounterSystem.SettlementResult = result as CounterSystem.SettlementResult

		# Apply damage
		if sr.get_enemy_damage_int() > 0:
			enemy.take_damage(sr.get_enemy_damage_int())

		if sr.get_player_damage_int() > 0:
			player.take_damage(sr.get_player_damage_int())

		# ——— 怒气获取（距离无效 is_distance_invalid 的结算不触发任何怒气）———
		if not sr.is_distance_invalid:
			# 攻击方造成伤害 +1
			if sr.get_enemy_damage_int() > 0:
				player.gain_anger(1)   # 玩家打中敌方
			if sr.get_player_damage_int() > 0:
				enemy.gain_anger(1)    # 敌方打中玩家

			# 受击方 +2
			if sr.get_enemy_damage_int() > 0:
				enemy.gain_anger(2)    # 敌方受击
			if sr.get_player_damage_int() > 0:
				player.gain_anger(2)   # 玩家受击

			# 格挡成功 +4：本方打挡卡且对方打出攻击卡（伤/破）→ 本方格挡成功
			var p_sub: String = sr.player_card.get_sub_type() if sr.player_card != null else ""
			var e_sub: String = sr.enemy_card.get_sub_type() if sr.enemy_card != null else ""
			if p_sub == "挡" and e_sub in ["伤", "破"]:
				player.gain_anger(4)   # 玩家格挡成功
			elif e_sub == "挡" and p_sub in ["伤", "破"]:
				enemy.gain_anger(4)    # 敌方格挡成功

		# Record enemy card types for AI memory (counter-prediction)
		if sr.player_card != null:
			enemy.last_player_card_types.append(sr.player_card.get_sub_type())
		# Keep only last 4 types
		while enemy.last_player_card_types.size() > 4:
			enemy.last_player_card_types.pop_front()

	settlement_complete.emit(settlement_results)


# ——————————————————————————————
#  Phase 5 — 动画播放
# ——————————————————————————————

func _phase_5_animation() -> void:
	# Placeholder — emit results for the animation system to consume.
	# AnimationController will read settlement_results and drive
	# StickmanAnimStrategy / Skeletal2DAnimStrategy accordingly.
	animations_complete.emit()
	# In future: await animation_controller.all_animations_finished
	await get_tree().process_frame


# ——————————————————————————————
#  Phase 6 — 回合结束
# ——————————————————————————————

func _phase_6_turn_end() -> void:
	# 弃牌：played cards are already in player.discard / enemy.discard

	# 移除过期 Buff (status effects already ticked in phase 1)
	# Future: additional buff expiry

	# 怒气不再每回合衰减（怒气随战斗积累）

	# Draw cards for next turn
	player.draw_cards(1)
	enemy.draw_cards(1)


# ——————————————————————————————
#  Distance system
# ——————————————————————————————

## NPC 根据性格每回合自动靠近或远离玩家（阶段1调用）。
func _enemy_auto_move() -> void:
	var move: int = enemy.decide_movement(current_distance)
	match move:
		Enemy.MoveDir.TOWARD:
			current_distance = clampi(current_distance - 1, MIN_DISTANCE, MAX_DISTANCE)
			distance_changed.emit(current_distance)
		Enemy.MoveDir.AWAY:
			current_distance = clampi(current_distance + 1, MIN_DISTANCE, MAX_DISTANCE)
			distance_changed.emit(current_distance)


## 拉近距离（轻功/其他效果）。
func pull_distance(amount: int) -> void:
	current_distance = clampi(current_distance - amount, MIN_DISTANCE, MAX_DISTANCE)
	distance_changed.emit(current_distance)


## 拉远距离。
func push_distance(amount: int) -> void:
	current_distance = clampi(current_distance + amount, MIN_DISTANCE, MAX_DISTANCE)
	distance_changed.emit(current_distance)


# ——————————————————————————————
#  Win / Loss / Escape
# ——————————————————————————————

func _check_battle_end() -> bool:
	# 敌人死亡
	if enemy.is_dead():
		battle_ended.emit("player")
		return true

	# 玩家死亡
	if player.is_dead():
		battle_ended.emit("enemy")
		return true

	# 脱离战斗（距离 > 8）
	if current_distance > MAX_DISTANCE:
		battle_ended.emit("escape")
		return true

	return false
