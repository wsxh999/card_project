extends Node

## Battle auto-starter — creates a test battle on scene load so the
## 6-phase turn loop can be exercised without a full game shell.
##
## Attach this script to a child node of the BattleScene root (sibling
## of BattleController and BattleUI).


func _ready() -> void:
	# 1. Create test Boss — 从 enemy_template.json 读取配置（固定出牌 pattern，卡组按 Boss 武器构建）
	var boss_cfg: Dictionary = _load_test_boss()
	if boss_cfg.is_empty():
		push_error("BattleStarter: no test_boss config in enemy_template.json")
		return
	var boss_neigong: NeigongCardData = _find_neigong_by_id(str(boss_cfg["neigong_id"]))
	var boss_weapon: WeaponCardData = _find_weapon_by_code(str(boss_cfg["weapon_code"]))
	if boss_neigong == null or boss_weapon == null:
		push_error("BattleStarter: boss neigong/weapon not found")
		return

	var enemy: Enemy = Enemy.new()
	enemy.init_from_template(
		int(boss_cfg["hp"]), int(boss_cfg["max_hp"]),
		int(boss_cfg["inner"]), int(boss_cfg["max_inner"]),
		_personality_from_string(str(boss_cfg["personality"])),
		boss_weapon, boss_neigong
	)
	# max_cards_per_turn 由 init_from_template 按内功 gradation 派生（不再写死配置值）
	enemy.scripted_pattern = _string_array(boss_cfg.get("pattern", []) as Array)
	enemy.init_deck(
		_build_deck(boss_weapon, Card.Owner.ENEMY),
		int(boss_cfg.get("initial_draw", -1)),
		int(boss_cfg.get("hand_limit", 0))
	)
	# 挡卡是固定资源：确保敌方手牌有 1 张挡卡（pattern 需要时能用）
	_ensure_block_in_hand(enemy.hand, enemy.deck)

	# 2. Create Player（装备/牌组在整备确认时设置）
	var player: Player = Player.new()

	# 3. Get BattleController (sibling node)
	var bc: BattleController = get_node("../BattleController") as BattleController
	if bc == null:
		push_error("BattleStarter: BattleController node not found (expected ../BattleController)")
		return

	# 4. Init battle（阶段0 整备环节；F5 由 BattleUI 显示面板，headless 自动确认）
	bc.init_battle(player, enemy, 3)

	# 5. Headless：自动整备确认 + 自动出牌
	if DisplayServer.get_name() == "headless":
		bc.equipment_phase_started.connect(_auto_confirm_equipment.bind(bc))
		bc.player_response_phase_started.connect(_auto_play_player.bind(bc, player))

	# 6. Start the turn loop
	bc.start_battle()


# ——————————————————————————————
#  Helpers
# ——————————————————————————————

## 按武器码从武器卡池查找第一把对应武器（如 sword_long → 普通木剑）。
func _find_weapon_by_code(code: String) -> WeaponCardData:
	for data in DataLoader.get_cards_by_type("wuqi"):
		var w: WeaponCardData = data as WeaponCardData
		if w != null and w.weapon == code:
			return w
	return null


## 按 card_id 从内功卡池查找（避免 get_card 跨库搜索产生误导性 not found 警告）。
func _find_neigong_by_id(card_id: String) -> NeigongCardData:
	for data in DataLoader.get_cards_by_type("neigong"):
		var n: NeigongCardData = data as NeigongCardData
		if n != null and n.card_id == card_id:
			return n
	return null


## 从 data/enemy_template.json 读取 test_boss 配置。
func _load_test_boss() -> Dictionary:
	var path: String = "res://data/enemy_template.json"
	if not FileAccess.file_exists(path):
		push_error("BattleStarter: enemy_template.json not found")
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("BattleStarter: cannot open enemy_template.json")
		return {}
	var text: String = file.get_as_text()
	file.close()
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		push_error("BattleStarter: enemy_template.json parse error: " + json.get_error_message())
		return {}
	var data: Variant = json.get_data()
	if data == null or not (data is Dictionary):
		push_error("BattleStarter: enemy_template.json is not a dictionary")
		return {}
	var dict: Dictionary = data as Dictionary
	if not dict.has("test_boss"):
		push_error("BattleStarter: no test_boss key in enemy_template.json")
		return {}
	return dict["test_boss"] as Dictionary


## 中文性格名 → Enemy.Personality 枚举。
func _personality_from_string(s: String) -> Enemy.Personality:
	match s:
		"攻击型":
			return Enemy.Personality.AGGRESSIVE
		"防守型":
			return Enemy.Personality.DEFENSIVE
		"诡变型":
			return Enemy.Personality.VOLATILE
		_:
			return Enemy.Personality.BALANCED


## Variant 数组 → Array[String]。
func _string_array(arr: Array) -> Array[String]:
	var result: Array[String] = []
	for v in arr:
		result.append(str(v))
	return result


## Headless 测试用：玩家自动选可打的牌并确认出牌。
func _auto_play_player(bc: BattleController, player: Player) -> void:
	# 延迟到下一帧再出牌：确保 _phase_3_player_response 已进入 await player_cards_confirmed，
	# 否则同步出牌会在 await 就绪前就 emit player_cards_confirmed，信号丢失导致阶段3死锁。
	await get_tree().process_frame
	var selected: Array[Card] = []
	var inner_budget: int = player.inner
	var anger_budget: int = player.anger
	for card in player.hand:
		if selected.size() >= player.max_cards_per_turn:
			break
		if not card.can_play(inner_budget, anger_budget, bc.current_distance, player.equipped_weapon):
			continue
		var fc: FightCardData = card.data as FightCardData
		if fc != null:
			if fc.cost_n > 0:
				inner_budget -= fc.cost_n
			if fc.cost_a > 0:
				anger_budget -= fc.cost_a
		selected.append(card)
	bc.confirm_player_cards(selected, "")


## Headless 测试用：自动选默认武器/内功并确认整备。
func _auto_confirm_equipment(bc: BattleController) -> void:
	# 延迟到下一帧：确保 _phase_0_equipment 已进入 await equipment_confirmed（否则信号先发丢失）
	await get_tree().process_frame
	var neigong_list: Array[BaseCardData] = DataLoader.get_cards_by_type("neigong")
	var default_neigong: NeigongCardData = neigong_list[0] as NeigongCardData
	var default_weapon: WeaponCardData = _find_weapon_by_code("sword_long")
	var deck: Array[Card] = _build_deck(default_weapon, Card.Owner.PLAYER)
	bc.confirm_equipment(
		default_weapon, default_neigong, null, deck,
		default_weapon.attack_range, "toward", 3
	)


func _build_deck(weapon: WeaponCardData, card_owner: Card.Owner) -> Array[Card]:
	var all_wuxue: Array[BaseCardData] = DataLoader.get_cards_by_type("wuxue")
	var deck: Array[Card] = []
	var best_block: FightCardData = null
	for data: BaseCardData in all_wuxue:
		var fc: FightCardData = data as FightCardData
		if fc == null:
			continue
		# Include if unrestricted (weapon=="") or matches the equipped weapon
		if fc.weapon == "" or (weapon and fc.weapon == weapon.weapon):
			# 挡卡是固定资源：只保留 1 张（gradation 最高的那张）
			if fc.sub_type == "挡":
				if best_block == null or fc.gradation > best_block.gradation:
					best_block = fc
				continue
			deck.append(Card.new(data, card_owner))
	if best_block != null:
		deck.append(Card.new(best_block, card_owner))
	deck.shuffle()
	return deck


## 挡卡是固定资源：确保手牌有 1 张挡卡（若未抽到则从牌堆取出放入手牌）。
func _ensure_block_in_hand(hand: Array[Card], deck: Array[Card]) -> void:
	for card in hand:
		if card.get_sub_type() == "挡":
			return
	for i in range(deck.size() - 1, -1, -1):
		if deck[i].get_sub_type() == "挡":
			hand.append(deck[i])
			deck.remove_at(i)
			return
