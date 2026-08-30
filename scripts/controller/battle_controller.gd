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
var insight_system: InsightSystem = InsightSystem.new()

# ——— battle state ———
var current_distance: int = 3        ## 敌我距离 (1-8)
var turn_number: int = 0
var is_first_turn: bool = true

# ——— current turn ———
var enemy_played_cards: Array[Card] = []
var player_played_cards: Array[Card] = []
var settlement_results: Array = []   ## Array[CounterSystem.SettlementResult]
var _qinggong_used_this_turn: bool = false  ## 每回合轻功使用次数限制（1次）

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
	insight_system.reset()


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
## [param initial_distance] — 初始距离（>0 时覆盖武器射程默认值）
## [param move_tendency] — Boss 移动倾向 "toward"/"away"/"none"/"auto"
## [param enemy_neigong_level] — 敌方内功等级（1-6；>0 时按 gradation 重设敌方内功/怒气上限/内力，HP 不变）
func confirm_equipment(weapon: WeaponCardData, neigong: NeigongCardData,
		qinggong: QinggongCardData, deck_cards: Array[Card],
		initial_distance: int = -1, move_tendency: String = "auto",
		enemy_neigong_level: int = -1) -> void:
	if weapon:
		player.equip_weapon(weapon)
		current_distance = initial_distance if initial_distance > 0 else weapon.attack_range
	if neigong:
		player.init_from_neigong(neigong)
	if qinggong:
		player.equip_qinggong(qinggong)

	# Initialize player deck & draw starting hand
	if deck_cards.size() > 0:
		player.init_deck(deck_cards)

	if enemy != null and move_tendency != "":
		enemy.move_tendency = move_tendency

	if enemy != null and enemy_neigong_level > 0:
		_apply_enemy_neigong_level(enemy_neigong_level)

	equipment_confirmed.emit()


## 按 gradation 从内功池找第一张对应内功（用于敌方等级覆盖）。
func _find_neigong_by_gradation(level: int) -> NeigongCardData:
	for data in DataLoader.get_cards_by_type("neigong"):
		var n: NeigongCardData = data as NeigongCardData
		if n != null and n.gradation == level:
			return n
	return null


## 重设敌方内功等级：怒气上限/内力随卡，HP 保持 test_boss 配置不变。
func _apply_enemy_neigong_level(level: int) -> void:
	var neigong: NeigongCardData = _find_neigong_by_gradation(level)
	if neigong == null:
		return
	enemy.equipped_neigong = neigong
	enemy.max_anger = max(10, 10 * neigong.gradation)
	enemy.draw_per_turn = DeckUtils.draw_per_turn_for_gradation(neigong.gradation)
	enemy.max_cards_per_turn = DeckUtils.cards_per_turn_for_gradation(neigong.gradation)
	enemy.inner = neigong.neili
	enemy.max_inner = max(neigong.neili, enemy.max_cards_per_turn)  ## 内力随内功等级


# ——————————————————————————————
#  Phase 1 — 回合刷新
# ——————————————————————————————

func _phase_1_refresh() -> void:
	turn_started.emit(turn_number)
	_qinggong_used_this_turn = false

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

	# 敌方 AI 出牌选择（扣资源/玩牌推迟到结算阶段逐卡执行）
	_log_hand_composition()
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
	# 每回合最多出 max_cards_per_turn 张牌（对应出牌槽数），防御性截断
	var to_play: Array[Card] = cards
	if to_play.size() > player.max_cards_per_turn:
		to_play = to_play.slice(0, player.max_cards_per_turn)

	# 只登记选中卡，不预扣资源/不玩牌：扣资源与玩牌（移手牌/冷却/弃置）推迟到结算阶段逐卡执行
	player_played_cards = to_play.duplicate()

	# Apply qinggong direction change（每回合最多用 1 次；无轻功卡时默认移动量 ±1）
	if qinggong_direction != "" and not _qinggong_used_this_turn:
		var delta: int = player.equipped_qinggong.range_change if player.equipped_qinggong != null else 1
		match qinggong_direction:
			"pull":
				current_distance = clampi(current_distance - delta, MIN_DISTANCE, MAX_DISTANCE)
			"push":
				current_distance = clampi(current_distance + delta, MIN_DISTANCE, MAX_DISTANCE)
		_qinggong_used_this_turn = true
		distance_changed.emit(current_distance)

	player_cards_confirmed.emit()


# ——————————————————————————————
#  Phase 4 — 结算
# ——————————————————————————————

func _phase_4_settlement() -> void:
	settlement_results.clear()
	var n: int = max(player_played_cards.size(), enemy_played_cards.size())

	print("[回合%d] 距离%d" % [turn_number + 1, current_distance])
	print("[结算] 玩家计划出%d张，敌方计划出%d张，实际结算%d对" % [
		player_played_cards.size(), enemy_played_cards.size(), n
	])

	for i in range(n):
		var pc: Card = player_played_cards[i] if i < player_played_cards.size() else null
		var ec: Card = enemy_played_cards[i] if i < enemy_played_cards.size() else null

		# 资源快照（进入本对前的内力/怒气，供 UI 日志）
		var p_inner_before: int = player.inner
		var p_anger_before: int = player.anger
		var e_inner_before: int = enemy.inner
		var e_anger_before: int = enemy.anger
		var p_inner_cost: int = 0
		var p_anger_cost: int = 0
		var e_inner_cost: int = 0
		var e_anger_cost: int = 0

		# a. 僵直检查：stun 剩余>0 → 本张卡失效回手（不扣资源）
		var pc_fail: String = ""
		var ec_fail: String = ""
		if pc != null and player.is_stunned():
			pc_fail = "stun"
			print("  [僵直] 玩家「%s」失效回手" % pc.data.card_name)
			player.consume_stun_action()
			pc = null
		if ec != null and enemy.is_stunned():
			ec_fail = "stun"
			print("  [僵直] 敌方「%s」失效回手" % ec.data.card_name)
			enemy.consume_stun_action()
			ec = null

		# b. 资源检查：本卡费用 > 当前剩余 → 失效回手；否则逐卡扣除并记录本次费用
		if pc != null:
			var pc_cost := _card_cost(pc)
			if _try_spend_card_cost(player, pc):
				p_inner_cost = pc_cost[0]
				p_anger_cost = pc_cost[1]
			else:
				pc_fail = "resource"
				print("  [资源] 玩家「%s」内力/怒气不足失效回手" % pc.data.card_name)
				pc = null
		if ec != null:
			var ec_cost := _card_cost(ec)
			if _try_spend_card_cost(enemy, ec):
				e_inner_cost = ec_cost[0]
				e_anger_cost = ec_cost[1]
			else:
				ec_fail = "resource"
				print("  [资源] 敌方「%s」内力/怒气不足失效回手" % ec.data.card_name)
				ec = null

		# c. 结算（判克制/伤害/怒气）
		if pc == null and ec == null:
			print("  [未出招] 双方均未出招")
		var sr: CounterSystem.SettlementResult = counter_system.resolve_pair(pc, ec, current_distance, player, enemy)
		sr.player_failed = pc_fail
		sr.enemy_failed = ec_fail
		if pc_fail != "":
			sr.failed_player_card = player_played_cards[i]
		if ec_fail != "":
			sr.failed_enemy_card = enemy_played_cards[i]

		# d. 破克挡 → 僵直（双方对称）
		if pc != null and ec != null:
			var p_sub: String = pc.get_sub_type()
			var e_sub: String = ec.get_sub_type()
			if p_sub == "破" and e_sub == "挡":
				enemy.apply_stun(2)
				sr.enemy_stunned = true
				print("  [破克挡] 敌方「%s(挡)」被玩家「%s(破)」克制 → 敌方僵直" % [ec.data.card_name, pc.data.card_name])
			elif p_sub == "挡" and e_sub == "破":
				player.apply_stun(2)
				sr.player_stunned = true
				print("  [破克挡] 玩家「%s(挡)」被敌方「%s(破)」克制 → 玩家僵直" % [pc.data.card_name, ec.data.card_name])

		# 伤害应用（逐卡）
		if sr.get_player_damage_int() > 0:
			enemy.take_damage(sr.get_player_damage_int())
		if sr.get_enemy_damage_int() > 0:
			player.take_damage(sr.get_enemy_damage_int())

		# 怒气获取（逐卡，与伤害系数无关；距离无效不触发）
		_apply_rage(sr)

		# e. 消耗/回手：成功卡 → play_card（移手牌/冷却/弃置）；失效卡留在手牌
		if pc != null and pc.get_sub_type() != "挡":
			player.play_card(pc)
		if ec != null and ec.get_sub_type() != "挡":
			enemy.play_card(ec)

		# 资源快照（本对结束后）写入结果，供 UI 输出「内力 A→B、怒气 C→D」
		sr.player_inner_before = p_inner_before
		sr.player_inner_after = player.inner
		sr.player_anger_before = p_anger_before
		sr.player_anger_after = player.anger
		sr.enemy_inner_before = e_inner_before
		sr.enemy_inner_after = enemy.inner
		sr.enemy_anger_before = e_anger_before
		sr.enemy_anger_after = enemy.anger
		sr.player_inner_cost = p_inner_cost
		sr.player_anger_cost = p_anger_cost
		sr.enemy_inner_cost = e_inner_cost
		sr.enemy_anger_cost = e_anger_cost
		settlement_results.append(sr)

		# Record enemy card types for AI memory (counter-prediction)
		if sr.player_card != null:
			enemy.last_player_card_types.append(sr.player_card.get_sub_type())
		while enemy.last_player_card_types.size() > 4:
			enemy.last_player_card_types.pop_front()

	# ——— 看破值累积：本回合玩家克制成功的牌数 × (base_gain × hand_mod / 出牌数) × 难度系数 ———
	_update_insight()

	settlement_complete.emit(settlement_results)


# ——————————————————————————————
#  怒气获取（最终公式，与伤害系数无关）
# ——————————————————————————————

## 结算单个卡牌对的怒气：攻击方与受击方分开计算。
func _apply_rage(sr: CounterSystem.SettlementResult) -> void:
	if sr.is_distance_invalid:
		return

	var pc: Card = sr.player_card
	var ec: Card = sr.enemy_card
	var anger_before_p: int = player.anger
	var anger_before_e: int = enemy.anger

	# 攻击方：打出伤卡/怒卡(sub_type="伤")且造成伤害>0 → 1 × attack_count；破卡/挡/神不产生
	if pc != null and pc.get_sub_type() == "伤" and sr.get_player_damage_int() > 0:
		player.gain_anger(pc.get_attack_count())
	if ec != null and ec.get_sub_type() == "伤" and sr.get_enemy_damage_int() > 0:
		enemy.gain_anger(ec.get_attack_count())

	# 受击方：基础值(克制方向 4/2/0) × 攻击方出牌段数；仅在攻击方造成伤害时结算
	if sr.get_player_damage_int() > 0 and pc != null and ec != null:
		enemy.gain_anger(_defender_rage_base(ec.get_sub_type(), pc.get_sub_type()) * pc.get_attack_count())
	if sr.get_enemy_damage_int() > 0 and pc != null and ec != null:
		player.gain_anger(_defender_rage_base(pc.get_sub_type(), ec.get_sub_type()) * ec.get_attack_count())

	# 验证日志
	var p_name: String = pc.data.card_name if pc != null else "无"
	var e_name: String = ec.data.card_name if ec != null else "无"
	var p_sub: String = pc.get_sub_type() if pc != null else "-"
	var e_sub: String = ec.get_sub_type() if ec != null else "-"
	print("  「%s(%s)」vs「%s(%s)」| 克制%d | 玩家伤%d 敌方伤%d | 怒气 玩家%d→%d 敌方%d→%d" % [
		p_name, p_sub, e_name, e_sub, sr.counter_level,
		sr.get_player_damage_int(), sr.get_enemy_damage_int(),
		anger_before_p, player.anger, anger_before_e, enemy.anger
	])


## 受击方怒气基础值，只按克制方向（伤克破、破克挡、挡克伤），与伤害系数无关。
func _defender_rage_base(defender_sub: String, attacker_sub: String) -> int:
	if defender_sub == "神" or attacker_sub == "神":
		return 2
	if defender_sub == attacker_sub:
		return 2
	if CounterSystem.is_counter(attacker_sub, defender_sub):
		return 0
	if CounterSystem.is_counter(defender_sub, attacker_sub):
		return 4
	return 2


## 看破值累积：统计本回合玩家克制成功的牌数，换算看破增量并记录日志。
func _update_insight() -> void:
	# played_count = 实际打出（未失效回手）的玩家卡数
	var played_count: int = 0
	for result in settlement_results:
		var r: CounterSystem.SettlementResult = result as CounterSystem.SettlementResult
		if r.player_card != null:
			played_count += 1

	var counter_n: int = 0
	var neutral_n: int = 0
	var countered_n: int = 0
	var counter_gain: float = 0.0
	var neutral_gain: float = 0.0

	if played_count > 0:
		var base: float = float(insight_system.base_gain) * float(insight_system.hand_mod) / float(played_count) * insight_system.difficulty_mult
		for result in settlement_results:
			var sr: CounterSystem.SettlementResult = result as CounterSystem.SettlementResult
			if sr.player_card == null or sr.enemy_card == null:
				continue  # 一方无牌不计看破
			var p_sub: String = sr.player_card.get_sub_type()
			var e_sub: String = sr.enemy_card.get_sub_type()
			if CounterSystem.is_counter(p_sub, e_sub):
				counter_gain += base
				counter_n += 1
			elif CounterSystem.is_counter(e_sub, p_sub):
				countered_n += 1  # 被克 → 0
			else:
				neutral_gain += base * insight_system.neutral_gain_ratio
				neutral_n += 1

	if insight_system.get_stage() == InsightSystem.Stage.PROBE:
		counter_gain *= insight_system.probe_gain_multiplier
		neutral_gain *= insight_system.probe_gain_multiplier

	var gain: int = int(counter_gain + neutral_gain)
	if gain > 0:
		insight_system.add_insight(gain)

	print("[看破] 克制%d 中性%d 被克%d | 增益%d(克制%.1f+中性%.1f) | 值%d/%d 阶段%s 揭示%s" % [
		counter_n, neutral_n, countered_n, gain, counter_gain, neutral_gain,
		insight_system.insight_value, insight_system.max_insight,
		insight_system.get_stage_name(), insight_system.get_reveal_mode()
	])


## 打印双方手牌构成与数值（验证加权抽牌/内功联动/敌方等级）。
func _log_hand_composition() -> void:
	print("[手牌] 玩家:%s | 敌方:%s" % [_comp_str(player.hand), _comp_str(enemy.hand)])
	print("[数值] 玩家出牌上限%d 抽%d 可打%d | 敌方怒气上限%d 内力%d/%d" % [
		player.max_cards_per_turn, player.draw_per_turn, _count_playable_player(),
		enemy.max_anger, enemy.inner, enemy.max_inner
	])


func _comp_str(hand: Array[Card]) -> String:
	var counts: Dictionary = { "伤": 0, "破": 0, "挡": 0, "神": 0, "怒": 0 }
	for card in hand:
		var cat: String = _cat_of(card)
		if counts.has(cat):
			counts[cat] = int(counts[cat]) + 1
	return "伤%d 破%d 挡%d 神%d 怒%d" % [counts["伤"], counts["破"], counts["挡"], counts["神"], counts["怒"]]


func _cat_of(card: Card) -> String:
	if card.data is FightCardData:
		var fc: FightCardData = card.data as FightCardData
		if fc.sub_type == "伤" and fc.cost_a > 0:
			return "怒"
		return fc.sub_type
	return ""


func _count_playable_player() -> int:
	var n: int = 0
	for card in player.hand:
		if card.can_play(player.inner, player.anger, current_distance, player.equipped_weapon):
			n += 1
	return n


## 卡牌资源费用，返回 [need_inner, need_anger]。
func _card_cost(card: Card) -> Array:
	var need_inner: int = 0
	var need_anger: int = 0
	if card != null and card.data is FightCardData:
		var fc: FightCardData = card.data as FightCardData
		if fc.cost_n > 0:
			need_inner = fc.cost_n
		if fc.cost_a > 0:
			need_anger = fc.cost_a
	return [need_inner, need_anger]


## 逐卡扣资源：本卡费用 > 当前剩余内力/怒气 → 返回 false（不扣）；否则扣除并返回 true。
## [param actor] 为 Player 或 Enemy（均有 inner/anger/spend_inner/spend_anger）。
func _try_spend_card_cost(actor, card: Card) -> bool:
	var cost := _card_cost(card)
	var need_inner: int = cost[0]
	var need_anger: int = cost[1]
	if need_inner > actor.inner or need_anger > actor.anger:
		return false
	if need_inner > 0:
		actor.spend_inner(need_inner)
	if need_anger > 0:
		actor.spend_anger(need_anger)
	return true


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

	# 看破绝杀倒计时
	insight_system.tick_turn_end()

	# Draw cards for next turn（抽牌数随内功等级）
	player.draw_cards(player.draw_per_turn)
	enemy.draw_cards(enemy.draw_per_turn)


# ——————————————————————————————
#  Distance system
# ——————————————————————————————

## NPC 根据移动倾向（或性格）每回合自动靠近/远离玩家（阶段1调用）。
func _enemy_auto_move() -> void:
	var move: int = _resolve_enemy_move()
	match move:
		Enemy.MoveDir.TOWARD:
			current_distance = clampi(current_distance - 1, MIN_DISTANCE, MAX_DISTANCE)
			distance_changed.emit(current_distance)
		Enemy.MoveDir.AWAY:
			current_distance = clampi(current_distance + 1, MIN_DISTANCE, MAX_DISTANCE)
			distance_changed.emit(current_distance)


## 按 enemy.move_tendency 决定移动方向；"auto" 时走性格逻辑。
func _resolve_enemy_move() -> int:
	match enemy.move_tendency:
		"toward":
			return Enemy.MoveDir.TOWARD
		"away":
			return Enemy.MoveDir.AWAY
		"none":
			return Enemy.MoveDir.NONE
		_:
			return enemy.decide_movement(current_distance)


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
