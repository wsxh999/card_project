extends Node

## Battle auto-starter — creates a test battle on scene load so the
## 6-phase turn loop can be exercised without a full game shell.
##
## Attach this script to a child node of the BattleScene root (sibling
## of BattleController and BattleUI).


func _ready() -> void:
	# 1. Create Player — equip first neigong
	var neigong_list: Array[BaseCardData] = DataLoader.get_cards_by_type("neigong")
	if neigong_list.is_empty():
		push_error("BattleStarter: no neigong cards found in DataLoader")
		return
	var first_neigong: NeigongCardData = neigong_list[0] as NeigongCardData

	var player: Player = Player.new()
	player.init_from_neigong(first_neigong)

	# 2. Equip first weapon
	var wuqi_list: Array[BaseCardData] = DataLoader.get_cards_by_type("wuqi")
	if wuqi_list.is_empty():
		push_error("BattleStarter: no weapon cards found in DataLoader")
		return
	var first_weapon: WeaponCardData = wuqi_list[0] as WeaponCardData
	player.equip_weapon(first_weapon)

	# 3. Build player starter deck (wuxue cards matching weapon or unrestricted)
	var player_deck: Array[Card] = _build_deck(first_weapon, Card.Owner.PLAYER)
	player.init_deck(player_deck)

	# 4. Create Enemy — hp=80, personality=AGGRESSIVE
	var enemy: Enemy = Enemy.new()
	enemy.init_from_template(80, 80, 3, 3, Enemy.Personality.AGGRESSIVE, first_weapon)

	# 5. Build enemy deck (same weapon, ENEMY owner)
	var enemy_deck: Array[Card] = _build_deck(first_weapon, Card.Owner.ENEMY)
	enemy.init_deck(enemy_deck)

	# 6. Get BattleController (sibling node)
	var bc: BattleController = get_node("../BattleController") as BattleController
	if bc == null:
		push_error("BattleStarter: BattleController node not found (expected ../BattleController)")
		return

	# 7. Init battle with default distance 3
	bc.init_battle(player, enemy, 3)

	# 8. Simulate equipment confirmation (deck already drawn via init_deck)
	bc.confirm_equipment(player.equipped_weapon, player.equipped_neigong, null, [])

	# 9. Start the turn loop
	bc.start_battle()


# ——————————————————————————————
#  Deck builder
# ——————————————————————————————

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
