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

	# 3. Create Enemy — AGGRESSIVE（阶段3 将替换为固定出牌模式测试 Boss）
	var enemy: Enemy = Enemy.new()
	enemy.init_from_template(80, 80, 3, 3, Enemy.Personality.AGGRESSIVE, first_weapon)

	var enemy_deck: Array[Card] = _build_deck(first_weapon, Card.Owner.ENEMY)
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


## Headless 测试用：玩家自动选可打的牌并确认出牌。
func _auto_play_player(bc: BattleController, player: Player) -> void:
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
