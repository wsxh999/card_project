extends Node

## Battle auto-starter — creates a test battle on scene load so the
## 6-phase turn loop can be exercised without a full game shell.
##
## Attach this script to a child node of the BattleScene root (sibling
## of BattleController and BattleUI).


func _ready() -> void:
	# 1. Create Player — equip first neigong + sword_long 武器（有匹配武学卡，覆盖伤/破/挡/神）
	var neigong_list: Array[BaseCardData] = DataLoader.get_cards_by_type("neigong")
	if neigong_list.is_empty():
		push_error("BattleStarter: no neigong cards found in DataLoader")
		return
	var first_neigong: NeigongCardData = neigong_list[0] as NeigongCardData

	var first_weapon: WeaponCardData = _find_weapon_by_code("sword_long")
	if first_weapon == null:
		push_error("BattleStarter: sword_long weapon not found")
		return

	var player: Player = Player.new()
	player.init_from_neigong(first_neigong)
	player.equip_weapon(first_weapon)

	# 2. Build player starter deck (wuxue cards matching weapon or unrestricted)
	var player_deck: Array[Card] = _build_deck(first_weapon, Card.Owner.PLAYER)
	player.init_deck(player_deck)

	# 3. Create test Boss — 从 enemy_template.json 读取配置（固定出牌 pattern）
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
	enemy.max_cards_per_turn = int(boss_cfg["max_cards_per_turn"])
	enemy.scripted_pattern = _string_array(boss_cfg.get("pattern", []) as Array)

	var enemy_deck: Array[Card] = _build_deck(boss_weapon, Card.Owner.ENEMY)
	enemy.init_deck(enemy_deck)

	# 4. Get BattleController (sibling node)
	var bc: BattleController = get_node("../BattleController") as BattleController
	if bc == null:
		push_error("BattleStarter: BattleController node not found (expected ../BattleController)")
		return

	# 5. Init battle；跳过整备环节（测试启动器已手动装备），避免阶段0 await equipment_confirmed 死锁
	bc.init_battle(player, enemy, 3)
	bc.is_first_turn = false

	# 6. Headless 自动出牌（F5 实机时由 BattleUI 响应）
	if DisplayServer.get_name() == "headless":
		bc.player_response_phase_started.connect(_auto_play_player.bind(bc, player))

	# 7. Start the turn loop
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


func _build_deck(weapon: WeaponCardData, card_owner: Card.Owner) -> Array[Card]:
	var all_wuxue: Array[BaseCardData] = DataLoader.get_cards_by_type("wuxue")
	var deck: Array[Card] = []
	for data: BaseCardData in all_wuxue:
		var fc: FightCardData = data as FightCardData
		if fc == null:
			continue
		# Include if unrestricted (weapon=="") or matches the equipped weapon
		if fc.weapon == "" or (weapon and fc.weapon == weapon.weapon):
			deck.append(Card.new(data, card_owner))
	deck.shuffle()
	return deck
