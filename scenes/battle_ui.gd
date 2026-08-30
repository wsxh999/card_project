class_name BattleUI extends Control

## Main battle UI — connects to [BattleController] signals and drives all
## on-screen battle presentation (GDD §1.3.2 layout).
##
## Layout (1280×720 viewport):
##   ┌──────────────────────────────────────────┐
##   │ Enemy bars │ Distance / Turn │ Player bars│ ← TopPanel HUD (0-110)
##   ├────────┬──────────────────────┬──────────┤
##   │ Char   │ Enemy slots (row 1)  │ Battle   │
##   │ info   │ Player slots (row 2) │ log      │
##   ├────────┴──────────────────────┴──────────┤
##   │  Hand area (scrollable)      │ 确认/轻功 │
##   └──────────────────────────────────────────┘
## Slot count is auto-detected from scene children.
##
## All game logic lives in BattleController; this file does display + input
## forwarding only.

# ——— signals (forwarded from card interactions) ———
signal card_hovered_for_display(card_data: BaseCardData, sub_type: String, weapon: String, invincible: int, attack_range: String)
signal card_placed_to_slot(slot: CardSlot, card: Card)
signal card_recalled_from_slot(slot: CardSlot, card: Card)

# ——————————————————————————————
#  BattleController reference
# ——————————————————————————————

@onready var battle_controller: BattleController = $"../BattleController"

# ——————————————————————————————
#  Resource bars
# ——————————————————————————————

@onready var enemy_hp_bar: ProgressBar     = $TopPanel/EnemyBars/HPBar
@onready var enemy_hp_label: Label         = $TopPanel/EnemyBars/HPBar/HPLabel
@onready var enemy_inner_label: Label      = $TopPanel/EnemyBars/InnerLabel
@onready var enemy_anger_label: Label      = $TopPanel/EnemyBars/AngerLabel

@onready var player_hp_bar: ProgressBar    = $TopPanel/PlayerBars/HPBar
@onready var player_hp_label: Label        = $TopPanel/PlayerBars/HPBar/HPLabel
@onready var player_inner_label: Label     = $TopPanel/PlayerBars/InnerLabel
@onready var player_anger_label: Label     = $TopPanel/PlayerBars/AngerLabel

@onready var distance_label: Label         = $TopPanel/DistanceLabel
@onready var insight_bar: ProgressBar      = $TopPanel/InsightBar
@onready var insight_label: Label          = $TopPanel/InsightLabel

# ——————————————————————————————
#  Card slots (auto-detected from scene children)
# ——————————————————————————————

@onready var enemy_slots: Array[CardSlot]  = []
@onready var player_slots: Array[CardSlot] = []

# ——————————————————————————————
#  Hand area
# ——————————————————————————————

@onready var hand_container: HBoxContainer = $HandArea/HandContainer
@onready var hand_scroll: ScrollContainer  = $HandArea

# ——————————————————————————————
#  Equipment panel (phase 0)
# ——————————————————————————————

@onready var equipment_panel: Panel        = $EquipmentPanel
@onready var equip_weapon_opts: OptionButton = $EquipmentPanel/VBox/WeaponOption
@onready var equip_neigong_opts: OptionButton = $EquipmentPanel/VBox/NeigongOption
@onready var equip_qinggong_opts: OptionButton = $EquipmentPanel/VBox/QinggongOption
@onready var equip_confirm_btn: Button     = $EquipmentPanel/VBox/ConfirmBtn
@onready var equip_distance_spin: SpinBox  = $EquipmentPanel/VBox/DistanceSpin
@onready var equip_move_tendency: OptionButton = $EquipmentPanel/VBox/MoveTendencyOption
@onready var equip_enemy_neigong_level: OptionButton = $EquipmentPanel/VBox/EnemyNeigongLevelOption

# ——————————————————————————————
#  Qinggong direction (phase 3)
# ——————————————————————————————

@onready var qinggong_panel: Panel         = $QinggongPanel
@onready var qinggong_pull_btn: Button     = $QinggongPanel/PullBtn
@onready var qinggong_push_btn: Button     = $QinggongPanel/PushBtn

# ——————————————————————————————
#  Confirm / controls (phase 3)
# ——————————————————————————————

@onready var confirm_cards_btn: Button     = $ControlsPanel/ConfirmBtn
@onready var controls_panel: Panel         = $ControlsPanel
@onready var turn_label: Label             = $TopPanel/TurnLabel

# ——————————————————————————————
#  Damage popup area
# ——————————————————————————————

@onready var popup_container: Control      = $PopupContainer

# ——————————————————————————————
#  Win / Loss overlay
# ——————————————————————————————

@onready var result_overlay: Panel         = $ResultOverlay
@onready var result_label: Label           = $ResultOverlay/ResultLabel
@onready var result_restart_btn: Button    = $ResultOverlay/RestartBtn

# ——————————————————————————————
#  Battle log / character display
# ——————————————————————————————

@onready var battle_log: RichTextLabel     = $BattleLog/LogText
@onready var character_detail: Label       = $CharacterDisplay/DetailLabel

# ——————————————————————————————
#  State
# ——————————————————————————————

var selected_qinggong_dir: String = ""        ## "pull" / "push" / ""
var selected_hand_card: Card = null           ## 当前选中的手牌（点牌选槽）
var available_weapons: Array[WeaponCardData] = []
var available_neigongs: Array[NeigongCardData] = []
var available_qinggongs: Array[QinggongCardData] = []
var chosen_weapon: WeaponCardData = null
var chosen_neigong: NeigongCardData = null
var chosen_qinggong: QinggongCardData = null
var _insight_at_turn_start: int = 0           ## 本回合开始时的看破值（用于汇总"看破 A→B"）

## Create a CardUI node. Uses the card_ui scene if available, otherwise
## constructs a bare CardUI via script (useful before .tscn is authored).
func _create_card_ui_node() -> CardUI:
	if ResourceLoader.exists("res://scenes/card_ui.tscn"):
		var packed: PackedScene = load("res://scenes/card_ui.tscn") as PackedScene
		if packed:
			return packed.instantiate() as CardUI
	# Fallback: bare instance (no pre-built child nodes; labels created on the fly)
	var cui: CardUI = CardUI.new()
	cui.custom_minimum_size = Vector2(126, 176)
	return cui


# ——————————————————————————————
#  Lifecycle
# ——————————————————————————————

func _ready() -> void:
	_validate_references()
	_collect_slot_references()
	_connect_battle_signals()
	_connect_ui_signals()
	_load_available_equipment()
	_set_initial_visibility()


func _validate_references() -> void:
	if battle_controller == null:
		push_error("BattleUI: BattleController node not found (expected sibling)")


func _collect_slot_references() -> void:
	enemy_slots.clear()
	player_slots.clear()

	# ——— enemy slots: scan EnemySlots container children ———
	var enemy_container: Node = get_node_or_null("EnemySlots")
	if enemy_container:
		var i: int = 0
		for child in enemy_container.get_children():
			if child.name.begins_with("Slot"):
				var es: CardSlot = child as CardSlot
				if es:
					es.slot_index = i
					es.slot_type = CardSlot.SlotType.ENEMY
					if not es._slot_clicked.is_connected(_on_enemy_slot_clicked):
						es._slot_clicked.connect(_on_enemy_slot_clicked)
					enemy_slots.append(es)
					i += 1
	else:
		push_warning("BattleUI: EnemySlots container not found — enemy slots empty")

	# ——— player slots: scan PlayerSlots container children ———
	var player_container: Node = get_node_or_null("PlayerSlots")
	if player_container:
		var i: int = 0
		for child in player_container.get_children():
			if child.name.begins_with("Slot"):
				var ps: CardSlot = child as CardSlot
				if ps:
					ps.slot_index = i
					ps.slot_type = CardSlot.SlotType.PLAYER
					if not ps._slot_clicked.is_connected(_on_player_slot_clicked):
						ps._slot_clicked.connect(_on_player_slot_clicked)
					player_slots.append(ps)
					i += 1
	else:
		push_warning("BattleUI: PlayerSlots container not found — player slots empty")

	print("BattleUI: collected %d enemy slots, %d player slots" % [enemy_slots.size(), player_slots.size()])


func _set_initial_visibility() -> void:
	if equipment_panel:
		equipment_panel.visible = false
	if qinggong_panel:
		qinggong_panel.visible = false
	if controls_panel:
		controls_panel.visible = false
	if confirm_cards_btn:
		confirm_cards_btn.visible = false
	if result_overlay:
		result_overlay.visible = false


# ——————————————————————————————
#  Available equipment loading
# ——————————————————————————————

func _load_available_equipment() -> void:
	# Weapons
	var wuqi_raw: Array[BaseCardData] = DataLoader.get_cards_by_type("wuqi")
	available_weapons.assign(wuqi_raw.filter(func(c): return c is WeaponCardData))

	# Neigongs
	var neigong_raw: Array[BaseCardData] = DataLoader.get_cards_by_type("neigong")
	available_neigongs.assign(neigong_raw.filter(func(c): return c is NeigongCardData))

	# Qinggongs — placeholder: no CSV yet, create a default entry
	available_qinggongs.clear()
	_populate_equipment_dropdowns()


func _populate_equipment_dropdowns() -> void:
	if equip_weapon_opts:
		equip_weapon_opts.clear()
		for w in available_weapons:
			equip_weapon_opts.add_item(w.card_name)
		if available_weapons.size() > 0:
			equip_weapon_opts.select(0)
			chosen_weapon = available_weapons[0]
			if equip_distance_spin:
				equip_distance_spin.value = float(chosen_weapon.attack_range)

	if equip_neigong_opts:
		equip_neigong_opts.clear()
		for n in available_neigongs:
			equip_neigong_opts.add_item(n.card_name)
		if available_neigongs.size() > 0:
			equip_neigong_opts.select(0)
			chosen_neigong = available_neigongs[0]

	if equip_qinggong_opts:
		equip_qinggong_opts.clear()
		if available_qinggongs.size() > 0:
			for q in available_qinggongs:
				equip_qinggong_opts.add_item(q.card_name)
			equip_qinggong_opts.select(0)
			chosen_qinggong = available_qinggongs[0]
		else:
			equip_qinggong_opts.add_item("无轻功")
			equip_qinggong_opts.select(0)
			chosen_qinggong = null

	# Boss 移动倾向
	if equip_move_tendency:
		equip_move_tendency.clear()
		equip_move_tendency.add_item("靠近")
		equip_move_tendency.add_item("远离")
		equip_move_tendency.add_item("不动")
		equip_move_tendency.select(0)

	# 敌方内功等级（1-6 级，默认 3 级）
	if equip_enemy_neigong_level:
		equip_enemy_neigong_level.clear()
		for lv in range(1, 7):
			equip_enemy_neigong_level.add_item("%d级" % lv)
		equip_enemy_neigong_level.select(2)


# ——————————————————————————————
#  BattleController signal wiring
# ——————————————————————————————

func _connect_battle_signals() -> void:
	var bc: BattleController = battle_controller
	if bc == null:
		return

	if not bc.battle_started.is_connected(_on_battle_started):
		bc.battle_started.connect(_on_battle_started)
	if not bc.equipment_phase_started.is_connected(_on_equipment_phase_started):
		bc.equipment_phase_started.connect(_on_equipment_phase_started)
	if not bc.turn_started.is_connected(_on_turn_started):
		bc.turn_started.connect(_on_turn_started)
	if not bc.enemy_card_revealed.is_connected(_on_enemy_card_revealed):
		bc.enemy_card_revealed.connect(_on_enemy_card_revealed)
	if not bc.all_enemy_cards_revealed.is_connected(_on_all_enemy_cards_revealed):
		bc.all_enemy_cards_revealed.connect(_on_all_enemy_cards_revealed)
	if not bc.player_response_phase_started.is_connected(_on_player_response_phase_started):
		bc.player_response_phase_started.connect(_on_player_response_phase_started)
	if not bc.settlement_complete.is_connected(_on_settlement_complete):
		bc.settlement_complete.connect(_on_settlement_complete)
	if not bc.battle_ended.is_connected(_on_battle_ended):
		bc.battle_ended.connect(_on_battle_ended)
	if not bc.distance_changed.is_connected(_on_distance_changed):
		bc.distance_changed.connect(_on_distance_changed)
	if bc.insight_system != null:
		if not bc.insight_system.insight_changed.is_connected(_on_insight_changed):
			bc.insight_system.insight_changed.connect(_on_insight_changed)
		if not bc.insight_system.stage_changed.is_connected(_on_stage_changed):
			bc.insight_system.stage_changed.connect(_on_stage_changed)


func _connect_ui_signals() -> void:
	# Equipment dropdowns
	if equip_weapon_opts and not equip_weapon_opts.item_selected.is_connected(_on_weapon_selected):
		equip_weapon_opts.item_selected.connect(_on_weapon_selected)
	if equip_neigong_opts and not equip_neigong_opts.item_selected.is_connected(_on_neigong_selected):
		equip_neigong_opts.item_selected.connect(_on_neigong_selected)
	if equip_qinggong_opts and not equip_qinggong_opts.item_selected.is_connected(_on_qinggong_selected):
		equip_qinggong_opts.item_selected.connect(_on_qinggong_selected)
	if equip_confirm_btn and not equip_confirm_btn.pressed.is_connected(_on_equip_confirm):
		equip_confirm_btn.pressed.connect(_on_equip_confirm)

	# Qinggong direction
	if qinggong_pull_btn and not qinggong_pull_btn.pressed.is_connected(_on_qinggong_pull):
		qinggong_pull_btn.pressed.connect(_on_qinggong_pull)
	if qinggong_push_btn and not qinggong_push_btn.pressed.is_connected(_on_qinggong_push):
		qinggong_push_btn.pressed.connect(_on_qinggong_push)

	# Confirm cards
	if confirm_cards_btn and not confirm_cards_btn.pressed.is_connected(_on_confirm_cards):
		confirm_cards_btn.pressed.connect(_on_confirm_cards)

	# Restart
	if result_restart_btn and not result_restart_btn.pressed.is_connected(_on_restart):
		result_restart_btn.pressed.connect(_on_restart)

	# Character display (card hover detail)
	if not card_hovered_for_display.is_connected(_on_card_hovered_for_display):
		card_hovered_for_display.connect(_on_card_hovered_for_display)


# ——————————————————————————————
#  Signal handlers — BattleController
# ——————————————————————————————

func _on_battle_started() -> void:
	_refresh_resource_bars()
	_log("战斗开始！")
	# 连接手牌变化信号：出牌/抽牌后手牌 UI 自动刷新（否则打出的牌会一直留在手牌区）
	if battle_controller and battle_controller.player:
		if not battle_controller.player.hand_changed.is_connected(_on_player_hand_changed):
			battle_controller.player.hand_changed.connect(_on_player_hand_changed)


func _on_player_hand_changed() -> void:
	_refresh_hand_display()
	_refresh_placed_card_states()


func _on_equipment_phase_started() -> void:
	if equipment_panel:
		equipment_panel.visible = true
		equipment_panel.modulate = Color.WHITE
	if hand_container:
		for child in hand_container.get_children():
			child.queue_free()


func _on_turn_started(turn: int) -> void:
	selected_qinggong_dir = ""
	if battle_controller.insight_system != null:
		_insight_at_turn_start = battle_controller.insight_system.insight_value
	_refresh_resource_bars()
	_refresh_hand_display()
	_update_slot_visibility()
	_clear_all_slots()
	if turn_label:
		turn_label.text = "回合 %d" % (turn + 1)
	if qinggong_panel:
		qinggong_panel.visible = false
	if controls_panel:
		controls_panel.visible = false
	if confirm_cards_btn:
		confirm_cards_btn.visible = false
	_log("\n[color=#ffe08a]—— 回合 %d ——[/color]" % (turn + 1))


func _on_enemy_card_revealed(index: int, card: Card) -> void:
	if index >= 0 and index < enemy_slots.size():
		enemy_slots[index].place_card(card)
		enemy_slots[index].set_reveal_mode(battle_controller.insight_system.get_reveal_mode())
	_log("[color=#ff6b6b]敌方出牌：%s[/color]" % card.data.card_name)


func _on_all_enemy_cards_revealed() -> void:
	pass  # All enemy cards are visible in slots now


func _on_player_response_phase_started() -> void:
	# Enable hand interaction
	_refresh_hand_display()

	# 绝杀阶段：手牌中克制敌方的卡高亮
	_apply_kill_hints()

	# 阶段3 总是显示轻功方向面板（无轻功卡时用默认移动量 ±1）
	if qinggong_panel:
		qinggong_panel.visible = true

	# Show confirm button
	if controls_panel:
		controls_panel.visible = true
	if confirm_cards_btn:
		confirm_cards_btn.visible = true


## 绝杀阶段：手牌中能克制敌方槽位卡的卡加绿色高亮。
func _apply_kill_hints() -> void:
	var ins: InsightSystem = battle_controller.insight_system
	var in_kill: bool = ins != null and ins.get_stage() == InsightSystem.Stage.KILL

	var enemy_subs: Array[String] = []
	for slot in enemy_slots:
		if slot.has_card():
			enemy_subs.append(slot.filled_card.get_sub_type())

	for child in hand_container.get_children():
		var cui: CardUI = child as CardUI
		if cui == null or cui.card == null:
			continue
		var counters: bool = false
		if in_kill:
			var sub: String = cui.card.get_sub_type()
			for es in enemy_subs:
				if CounterSystem.is_counter(sub, es):
					counters = true
					break
		cui.set_counter_hint(counters)


func _on_settlement_complete(results: Array) -> void:
	# results is Array[CounterSystem.SettlementResult]
	var player_total: int = 0
	var enemy_total: int = 0
	var player_success: int = 0
	var player_resource_fail: int = 0
	var player_stun_fail: int = 0
	var player_no_card: int = 0
	var enemy_success: int = 0
	var enemy_resource_fail: int = 0
	var enemy_stun_fail: int = 0
	var enemy_no_card: int = 0
	var counter_n: int = 0
	var countered_n: int = 0
	var neutral_n: int = 0

	for i in range(results.size()):
		var sr = results[i]
		if sr == null:
			continue
		var sr_typed: CounterSystem.SettlementResult = sr as CounterSystem.SettlementResult
		player_total += sr_typed.get_player_damage_int()
		enemy_total += sr_typed.get_enemy_damage_int()

		# 统计我方
		if sr_typed.player_card != null:
			player_success += 1
		elif sr_typed.player_failed == "resource":
			player_resource_fail += 1
		elif sr_typed.player_failed == "stun":
			player_stun_fail += 1
		else:
			player_no_card += 1

		# 统计敌方
		if sr_typed.enemy_card != null:
			enemy_success += 1
		elif sr_typed.enemy_failed == "resource":
			enemy_resource_fail += 1
		elif sr_typed.enemy_failed == "stun":
			enemy_stun_fail += 1
		else:
			enemy_no_card += 1

		# 克制统计（仅双方都有牌）
		if sr_typed.player_card != null and sr_typed.enemy_card != null:
			var status: String = _counter_status(sr_typed)
			if status == "counter":
				counter_n += 1
			elif status == "countered":
				countered_n += 1
			else:
				neutral_n += 1

		_show_damage_popup(i, sr_typed)
		_log_settlement_result(sr_typed, i)

	# ——— 回合汇总 ———
	_log("\n[color=#ffe08a]本回合共结算 %d 对：[/color]" % results.size())
	_log("我方成功出招 %d 张，资源不足失效 %d 张，僵直失效 %d 张，未出招 %d 对" % [
		player_success, player_resource_fail, player_stun_fail, player_no_card])
	_log("敌方成功出招 %d 张，资源不足失效 %d 张，僵直失效 %d 张，未出招 %d 对" % [
		enemy_success, enemy_resource_fail, enemy_stun_fail, enemy_no_card])
	_log("我方造成总伤害 [color=#ffd166]%d[/color]，敌方造成总伤害 [color=#ef476f]%d[/color]" % [
		player_total, enemy_total])
	_log("本回合克制 %d 次、被克制 %d 次、中性 %d 次" % [counter_n, countered_n, neutral_n])

	var ins: InsightSystem = battle_controller.insight_system
	if ins != null:
		_log("本回合看破值 %d→%d" % [_insight_at_turn_start, ins.insight_value])

	_refresh_resource_bars()

	# Flash slots with counter color coding
	_flash_counter_results(results)


## 逐对完整日志：每一对（含一方未出招/失效）都生成一条完整记录。
func _log_settlement_result(sr: CounterSystem.SettlementResult, i: int) -> void:
	var num: String = _circled(i + 1)
	var p_desc: String = _side_desc(sr.player_card, sr.player_failed, sr.failed_player_card)
	var e_desc: String = _side_desc(sr.enemy_card, sr.enemy_failed, sr.failed_enemy_card)

	_log("%s「我方」%s vs「敌方」%s" % [num, p_desc, e_desc])

	var relation: String = _counter_relation(sr)
	if relation != "":
		_log("  %s" % relation)

	_log("  我方造成伤害 %d，敌方造成伤害 %d" % [sr.get_player_damage_int(), sr.get_enemy_damage_int()])
	_log("  我方内力 %d→%d，怒气 %d→%d；敌方内力 %d→%d，怒气 %d→%d" % [
		sr.player_inner_before, sr.player_inner_after, sr.player_anger_before, sr.player_anger_after,
		sr.enemy_inner_before, sr.enemy_inner_after, sr.enemy_anger_before, sr.enemy_anger_after,
	])

	if sr.enemy_stunned:
		_log("  [color=#ffa07a]我方破防敌方，敌方后续2招僵直[/color]")
	if sr.player_stunned:
		_log("  [color=#ffa07a]敌方破防我方，我方后续2招僵直[/color]")


## 单侧描述：正常出牌 / 失效回手 / 未出招。
func _side_desc(card: Card, failed: String, failed_card: Card) -> String:
	if card != null:
		return "打出【%s(%s)】" % [card.data.card_name, card.get_sub_type()]
	if failed != "" and failed_card != null:
		var reason: String = "僵直" if failed == "stun" else "资源不足"
		return "「%s(%s)」因%s失效回手" % [failed_card.data.card_name, failed_card.get_sub_type(), reason]
	return "未出招"


## 克制关系描述。
func _counter_relation(sr: CounterSystem.SettlementResult) -> String:
	if sr.is_distance_invalid:
		return "距离无效"
	if sr.player_card == null or sr.enemy_card == null:
		return "无对手出招，按正常伤害结算"
	var p_sub: String = sr.player_card.get_sub_type()
	var e_sub: String = sr.enemy_card.get_sub_type()
	if CounterSystem.is_counter(p_sub, e_sub):
		return "我方克制敌方（%s克%s）" % [p_sub, e_sub]
	if CounterSystem.is_counter(e_sub, p_sub):
		return "我方被敌方克制（%s克%s）" % [e_sub, p_sub]
	return "双方中性"


## 克制成败判定（用于日志）。
func _counter_status(sr: CounterSystem.SettlementResult) -> String:
	if sr.is_distance_invalid:
		return "invalid"
	var p_sub: String = sr.player_card.get_sub_type()
	var e_sub: String = sr.enemy_card.get_sub_type()
	if CounterSystem.is_counter(p_sub, e_sub):
		return "counter"
	if CounterSystem.is_counter(e_sub, p_sub):
		return "countered"
	return "neutral"


func _on_battle_ended(winner: String) -> void:
	if result_overlay:
		result_overlay.visible = true
	if result_label:
		match winner:
			"player":
				result_label.text = "胜利！"
				result_label.modulate = Color.GOLD
			"enemy":
				result_label.text = "败北…"
				result_label.modulate = Color.RED
			"escape":
				result_label.text = "脱离战斗"
				result_label.modulate = Color.CYAN
	if controls_panel:
		controls_panel.visible = false
	if confirm_cards_btn:
		confirm_cards_btn.visible = false
	if qinggong_panel:
		qinggong_panel.visible = false
	match winner:
		"player":
			_log("[color=#ffd166]🎉 胜利！[/color]")
		"enemy":
			_log("[color=#ef476f]💀 败北…[/color]")
		"escape":
			_log("[color=#4cc9f0]🏃 脱离战斗[/color]")


func _on_distance_changed(new_distance: int) -> void:
	_update_distance_label(new_distance)


func _on_insight_changed(_value: int, _stage: int) -> void:
	_refresh_insight_display()


func _on_stage_changed(stage: int) -> void:
	_refresh_insight_display()
	_announce_stage(stage)


func _refresh_insight_display() -> void:
	var ins: InsightSystem = battle_controller.insight_system
	if ins == null:
		return
	if insight_bar:
		insight_bar.max_value = ins.max_insight
		insight_bar.value = ins.insight_value
	if insight_label:
		insight_label.text = "看破 %d/%d · %s" % [ins.insight_value, ins.max_insight, ins.get_stage_name()]


func _announce_stage(stage: int) -> void:
	match stage:
		InsightSystem.Stage.CLASH:
			_log("[color=#ffe08a]看破推进——进入「激斗」阶段[/color]")
			_flash_insight(Color(1.0, 0.85, 0.3))
		InsightSystem.Stage.KILL:
			_log("[color=#ff6b6b]看破！进入「绝杀」阶段[/color]")
			_flash_insight(Color(1.0, 0.3, 0.3))


func _flash_insight(color: Color) -> void:
	if insight_label == null:
		return
	insight_label.modulate = color
	var tween: Tween = create_tween()
	tween.tween_property(insight_label, "modulate", Color.WHITE, 0.8)


# ——————————————————————————————
#  Signal handlers — UI controls
# ——————————————————————————————

func _on_weapon_selected(idx: int) -> void:
	if idx >= 0 and idx < available_weapons.size():
		chosen_weapon = available_weapons[idx]
		if equip_distance_spin:
			equip_distance_spin.value = float(chosen_weapon.attack_range)


func _on_neigong_selected(idx: int) -> void:
	if idx >= 0 and idx < available_neigongs.size():
		chosen_neigong = available_neigongs[idx]


func _on_qinggong_selected(idx: int) -> void:
	if idx >= 0 and idx < available_qinggongs.size():
		chosen_qinggong = available_qinggongs[idx]
	else:
		chosen_qinggong = null


func _on_equip_confirm() -> void:
	if equipment_panel:
		equipment_panel.visible = false

	# Build starter deck from wuxue cards matching the chosen weapon
	var deck_cards: Array[Card] = _build_starter_deck(chosen_weapon)

	var initial_distance: int = int(equip_distance_spin.value) if equip_distance_spin else -1
	var move_tendency: String = _move_tendency_string()
	var enemy_neigong_level: int = equip_enemy_neigong_level.selected + 1 if equip_enemy_neigong_level else -1

	battle_controller.confirm_equipment(
		chosen_weapon, chosen_neigong, chosen_qinggong, deck_cards,
		initial_distance, move_tendency, enemy_neigong_level
	)

	# 按可出牌数显隐出牌槽
	_update_slot_visibility()


## Boss 移动倾向下拉 → 倾向字符串。
func _move_tendency_string() -> String:
	if equip_move_tendency == null:
		return "auto"
	match equip_move_tendency.selected:
		0:
			return "toward"
		1:
			return "away"
		2:
			return "none"
		_:
			return "auto"


func _on_qinggong_pull() -> void:
	selected_qinggong_dir = "pull" if selected_qinggong_dir != "pull" else ""
	if qinggong_pull_btn:
		qinggong_pull_btn.modulate = Color.GREEN if selected_qinggong_dir == "pull" else Color.WHITE
	if qinggong_push_btn:
		qinggong_push_btn.modulate = Color.WHITE


func _on_qinggong_push() -> void:
	selected_qinggong_dir = "push" if selected_qinggong_dir != "push" else ""
	if qinggong_push_btn:
		qinggong_push_btn.modulate = Color.RED if selected_qinggong_dir == "push" else Color.WHITE
	if qinggong_pull_btn:
		qinggong_pull_btn.modulate = Color.WHITE


func _on_confirm_cards() -> void:
	var cards_to_play: Array[Card] = []
	var played_names: PackedStringArray = []
	for slot in player_slots:
		if slot.has_card():
			cards_to_play.append(slot.filled_card)
			played_names.append(slot.filled_card.data.card_name)

	# 不在此处一次性汇总校验总资源：逐招资源扣除在结算阶段按卡顺序执行，
	# 资源不足的卡在结算时失效回手（见 battle_controller._phase_4_settlement）。
	battle_controller.confirm_player_cards(cards_to_play, selected_qinggong_dir)

	# Log played cards — 逐张带编号列出
	if played_names.size() > 0:
		var numbered: PackedStringArray = []
		for i in played_names.size():
			numbered.append("%s%s" % [_circled(i + 1), played_names[i]])
		_log("[color=#7be495]你出牌：%s[/color]" % " ".join(numbered))

	# 主动刷新手牌（打出的牌立即消失）并清空出牌槽
	_refresh_hand_display()
	_refresh_placed_card_states()
	_clear_all_slots()

	# Disable controls
	if controls_panel:
		controls_panel.visible = false
	if confirm_cards_btn:
		confirm_cards_btn.visible = false
	if qinggong_panel:
		qinggong_panel.visible = false


func _on_restart() -> void:
	get_tree().reload_current_scene()


# ——————————————————————————————
#  Battle log helpers
# ——————————————————————————————

func _log(msg: String) -> void:
	if battle_log:
		battle_log.append_text(msg + "\n")


func _clear_log() -> void:
	if battle_log:
		battle_log.clear()


## Circled number for log display (① ② ③ ④ …).
func _circled(n: int) -> String:
	match n:
		1: return "①"
		2: return "②"
		3: return "③"
		4: return "④"
		_: return "%d." % n


# ——————————————————————————————
#  Character display — card hover detail
# ——————————————————————————————

func _on_card_hovered_for_display(card_data: BaseCardData, sub_type: String, weapon: String, invincible: int, attack_range: String) -> void:
	if character_detail == null:
		return
	if card_data == null:
		character_detail.text = "悬停手牌查看卡牌详情"
		return
	var lines: PackedStringArray = []
	lines.append("【%s】" % card_data.card_name)
	if sub_type != "":
		lines.append("类型：%s" % sub_type)
	if weapon != "":
		lines.append("适用武器：%s" % weapon)
	if attack_range != "" and attack_range != "0":
		lines.append("攻击距离：%s" % attack_range)
	if invincible > 0:
		lines.append("霸体状态：%d" % invincible)
	var effect: String = card_data.effect_description
	if effect != "" and effect != "/":
		lines.append("效果：%s" % effect)
	character_detail.text = "\n".join(lines)


# ——————————————————————————————
#  Slot interaction (card placement)
# ——————————————————————————————

func _on_player_slot_clicked(slot: CardSlot) -> void:
	# 点已放牌的槽位 = 收回该牌
	if slot.has_card():
		_recall_from_slot(slot.filled_card)
		return

	# 点空槽位：若有选中手牌 → 放入该槽（不再自动填第一个空槽）
	if selected_hand_card != null:
		_place_selected_to_slot(slot)
	else:
		if character_detail:
			character_detail.text = "请先点选手牌，再点目标出牌槽"


func _on_enemy_slot_clicked(_slot: CardSlot) -> void:
	pass  # Enemy slots are read-only


# ——————————————————————————————
#  Hand display
# ——————————————————————————————

func _refresh_hand_display() -> void:
	if hand_container == null:
		return

	# 先 remove_child 立即移出界面（视觉不残留、不闪烁），再 queue_free 延迟到帧末安全释放。
	# 不能同步 free()：点击已入槽卡收回时，_refresh_hand_display 会在该卡正在发射
	# card_clicked 信号的过程中执行，Godot 锁定对象禁止同步释放（报 "free a locked object"）。
	for child in hand_container.get_children():
		hand_container.remove_child(child)
		child.queue_free()

	var player_ref: Player = battle_controller.player
	if player_ref == null:
		return

	var weapon: WeaponCardData = player_ref.equipped_weapon

	for card in player_ref.hand:
		var card_ui: CardUI = _create_card_ui(card, weapon)
		hand_container.add_child(card_ui)


func _create_card_ui(card: Card, weapon: WeaponCardData) -> CardUI:
	var card_ui: CardUI = _create_card_ui_node()

	card_ui.set_card(card)
	if weapon:
		card_ui.set_equipped_weapon(weapon)

	# Wire card_ui signals
	if not card_ui.card_clicked.is_connected(_on_hand_card_clicked):
		card_ui.card_clicked.connect(_on_hand_card_clicked)
	if not card_ui.card_hovered.is_connected(_on_hand_card_hovered):
		card_ui.card_hovered.connect(_on_hand_card_hovered)
	if not card_ui.card_unhovered.is_connected(_on_hand_card_unhovered):
		card_ui.card_unhovered.connect(_on_hand_card_unhovered)

	# Update cooldown display
	card_ui.set_card(card)  # re-triggers display refresh

	return card_ui


func _on_hand_card_clicked(p_card: Card) -> void:
	# 点已入槽的卡 = 收回
	if _is_card_placed(p_card):
		_recall_from_slot(p_card)
		if character_detail:
			character_detail.text = "「%s」已收回" % p_card.data.card_name
		return

	# 点同牌 = 取消选中；点另一张 = 切换选中
	if selected_hand_card == p_card:
		selected_hand_card = null
	else:
		selected_hand_card = p_card
	_refresh_hand_selection()


## Explain why [param p_card] cannot be played right now (for player feedback).
func _get_unplayable_reason(p_card: Card) -> String:
	var player_ref: Player = battle_controller.player
	var weapon: WeaponCardData = player_ref.equipped_weapon
	if p_card.current_cd > 0:
		return "冷却中（还需 %d 回合）" % p_card.current_cd
	if p_card.data is FightCardData:
		var fc: FightCardData = p_card.data as FightCardData
		if fc.cost_a > 0 and player_ref.anger < fc.cost_a:
			return "怒气不足（需要 %d，当前 %d）" % [fc.cost_a, player_ref.anger]
		if fc.cost_n > 0 and player_ref.inner < fc.cost_n:
			return "内力不足（需要 %d，当前 %d）" % [fc.cost_n, player_ref.inner]
		if fc.weapon != "":
			if weapon == null:
				return "需要武器「%s」" % fc.weapon
			if weapon.weapon != fc.weapon:
				return "需要武器「%s」（当前 %s）" % [fc.weapon, weapon.weapon]
	return "超出攻击距离"


func _on_hand_card_hovered(p_card: Card) -> void:
	# Forward to character display panel (§1.3.2)
	var fc: FightCardData = p_card.data if p_card.data is FightCardData else null
	var sub_type: String = ""
	var weapon: String = ""
	var invincible: int = 0
	var atk_range: String = ""
	if fc:
		sub_type = fc.sub_type
		weapon = fc.weapon
		invincible = fc.invincible_state
		atk_range = fc.attack_range
	card_hovered_for_display.emit(fc, sub_type, weapon, invincible, atk_range)


func _on_hand_card_unhovered(_p_card: Card) -> void:
	card_hovered_for_display.emit(null, "", "", 0, "")


## Whether [param p_card] is currently placed in one of the player slots.
func _is_card_placed(p_card: Card) -> bool:
	# 挡卡是固定资源：恒视为"在手牌可再选"，可被放入多个出牌槽
	if p_card.get_sub_type() == "挡":
		return false
	for slot in player_slots:
		if slot.filled_card == p_card:
			return true
	return false


## Gray out hand cards that are already placed in a slot (cannot be re-selected).
func _refresh_placed_card_states() -> void:
	for child in hand_container.get_children():
		var cui: CardUI = child as CardUI
		if cui and cui.card:
			# 挡卡是固定资源，不置灰（可再次选用）
			if cui.card.get_sub_type() == "挡":
				cui.set_used(false)
			else:
				cui.set_used(_is_card_placed(cui.card))


## 把选中手牌放入指定槽（含 can_play 校验；放置后清选中并发出信号）。
func _place_selected_to_slot(slot: CardSlot) -> void:
	if selected_hand_card == null:
		return
	var card: Card = selected_hand_card
	var player_ref: Player = battle_controller.player
	var can_play: bool = card.can_play(
		player_ref.inner, player_ref.anger, battle_controller.current_distance, player_ref.equipped_weapon
	)
	if not can_play:
		if character_detail:
			character_detail.text = "「%s」无法出牌：%s" % [card.data.card_name, _get_unplayable_reason(card)]
		return

	slot.place_card(card)
	slot.set_equipped_weapon(player_ref.equipped_weapon)
	# 挡卡是固定资源：入槽后保持选中，便于快速再放入另一个槽
	if card.get_sub_type() != "挡":
		selected_hand_card = null
	_refresh_hand_selection()
	_refresh_placed_card_states()
	card_placed_to_slot.emit(slot, card)


## 从槽位收回卡牌（点已放槽/点已入槽的手牌），发出信号。
func _recall_from_slot(p_card: Card) -> void:
	for slot in player_slots:
		if slot.filled_card == p_card:
			slot.clear_slot()
			card_recalled_from_slot.emit(slot, p_card)
			break
	if selected_hand_card == p_card:
		selected_hand_card = null
	_refresh_hand_display()
	_refresh_placed_card_states()
	_refresh_hand_selection()


## 刷新手牌选中高亮（复用 CardUI.set_selected）。
func _refresh_hand_selection() -> void:
	for child in hand_container.get_children():
		var cui: CardUI = child as CardUI
		if cui and cui.card:
			cui.set_selected(cui.card == selected_hand_card)


# ——————————————————————————————
#  Resource bar updates
# ——————————————————————————————

func _refresh_resource_bars() -> void:
	var p: Player = battle_controller.player
	var e: Enemy = battle_controller.enemy
	if p == null or e == null:
		return

	# Player HP
	if player_hp_bar:
		player_hp_bar.max_value = p.max_hp
		player_hp_bar.value = p.hp
	if player_hp_label:
		player_hp_label.text = "HP %d / %d" % [p.hp, p.max_hp]
	if player_inner_label:
		player_inner_label.text = "内力 %d/%d" % [p.inner, p.max_inner]
	if player_anger_label:
		player_anger_label.text = "怒气 %d/%d" % [p.anger, p.max_anger]

	# Enemy HP
	if enemy_hp_bar:
		enemy_hp_bar.max_value = e.max_hp
		enemy_hp_bar.value = e.hp
	if enemy_hp_label:
		enemy_hp_label.text = "HP %d / %d" % [e.hp, e.max_hp]
	if enemy_inner_label:
		enemy_inner_label.text = "内力 %d/%d" % [e.inner, e.max_inner]
	if enemy_anger_label:
		enemy_anger_label.text = "怒气 %d/%d" % [e.anger, e.max_anger]

	# Distance
	_update_distance_label(battle_controller.current_distance)


func _update_distance_label(dist: int) -> void:
	if distance_label == null:
		return
	distance_label.text = "距离 %d" % dist
	# Distance color rules (GDD §1.3.2)
	match dist:
		1, 2, 3:
			distance_label.modulate = Color.WHITE        # 近战
			distance_label.add_theme_font_size_override("font_size", 14)
		4, 5, 6:
			distance_label.modulate = Color.WHITE        # 中距
			distance_label.add_theme_font_size_override("font_size", 18)
		_:
			distance_label.modulate = Color.GOLD         # 远距
			distance_label.add_theme_font_size_override("font_size", 24)


# ——————————————————————————————
#  Slot management
# ——————————————————————————————

## 按可出牌数显隐前 N 个出牌槽（玩家/敌方，其余隐藏）。
func _update_slot_visibility() -> void:
	var player_max: int = 4
	if battle_controller.player != null:
		player_max = battle_controller.player.max_cards_per_turn
	for i in range(player_slots.size()):
		player_slots[i].visible = i < player_max

	var enemy_max: int = 4
	if battle_controller.enemy != null:
		enemy_max = battle_controller.enemy.max_cards_per_turn
	for i in range(enemy_slots.size()):
		enemy_slots[i].visible = i < enemy_max


func _clear_all_slots() -> void:
	for slot in enemy_slots:
		slot.clear_slot()
	for slot in player_slots:
		slot.clear_slot()


# ——————————————————————————————
#  Damage popups (§1.3.2 settlement display)
# ——————————————————————————————

func _show_damage_popup(slot_index: int, sr: CounterSystem.SettlementResult) -> void:
	if popup_container == null:
		return

	var enemy_dmg: int = sr.get_enemy_damage_int() if sr.has_method("get_enemy_damage_int") else 0
	var player_dmg: int = sr.get_player_damage_int() if sr.has_method("get_player_damage_int") else 0
	var counter_level: int = sr.counter_level if "counter_level" in sr else 0

	# Enemy damage popup (on enemy slot)
	if enemy_dmg > 0 and slot_index < enemy_slots.size():
		_spawn_floating_number(enemy_slots[slot_index].global_position, str(enemy_dmg), Color.RED)

	# Player damage popup (on player slot)
	if player_dmg > 0 and slot_index < player_slots.size():
		_spawn_floating_number(player_slots[slot_index].global_position, str(player_dmg), Color.RED)

	# Counter result text
	var counter_text: String = ""
	var counter_color: Color = Color.WHITE
	match counter_level:
		2:
			counter_text = "克制！"
			counter_color = Color.GREEN
		-2:
			counter_text = "被克制！"
			counter_color = Color.RED
		1:
			counter_text = "优势"
			counter_color = Color.LIME
		-1:
			counter_text = "劣势"
			counter_color = Color.ORANGE

	if counter_text != "" and slot_index < player_slots.size():
		_spawn_floating_text(player_slots[slot_index].global_position, counter_text, counter_color)


func _spawn_floating_number(pos: Vector2, text: String, color: Color) -> void:
	var label: Label = Label.new()
	label.text = text
	label.modulate = color
	label.add_theme_font_size_override("font_size", 28)
	label.position = pos - Vector2(0, 40)
	popup_container.add_child(label)

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", pos.y - 100, 1.0) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 1.0) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_callback(label.queue_free).set_delay(1.0)


func _spawn_floating_text(pos: Vector2, text: String, color: Color) -> void:
	var label: Label = Label.new()
	label.text = text
	label.modulate = color
	label.add_theme_font_size_override("font_size", 20)
	label.position = pos - Vector2(0, 60)
	popup_container.add_child(label)

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", pos.y - 130, 1.5) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 1.5) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_callback(label.queue_free).set_delay(1.5)


# ——————————————————————————————
#  Counter result flash
# ——————————————————————————————

func _flash_counter_results(results: Array) -> void:
	for i in range(results.size()):
		var sr = results[i]
		if sr == null:
			continue
		var sr_typed: CounterSystem.SettlementResult = sr as CounterSystem.SettlementResult
		var cl: int = sr_typed.counter_level if "counter_level" in sr_typed else 0
		var flash_color: Color = Color.WHITE
		match cl:
			2, 1: flash_color = Color(0.2, 1.0, 0.2, 0.3)  # green tint for advantage
			-2, -1: flash_color = Color(1.0, 0.2, 0.2, 0.3)  # red tint for disadvantage

		if i < player_slots.size():
			_flash_slot(player_slots[i], flash_color)
		if i < enemy_slots.size():
			_flash_slot(enemy_slots[i], flash_color)


func _flash_slot(slot: CardSlot, color: Color) -> void:
	# Kill any prior tween on this slot to avoid competing tweeners (§tween-animation checklist)
	if slot.has_meta("flash_tween"):
		var old: Tween = slot.get_meta("flash_tween") as Tween
		if old and old.is_valid():
			old.kill()
	# Reset to base color before starting new flash sequence
	slot.modulate = Color.WHITE
	var tween: Tween = create_tween()
	slot.set_meta("flash_tween", tween)
	tween.tween_property(slot, "modulate", color, 0.15) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, "modulate", Color.WHITE, 0.3) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func(): slot.remove_meta("flash_tween"))


# ——————————————————————————————
#  Starter deck builder
# ——————————————————————————————

## Build a starter deck: all wuxue cards that either have no weapon requirement
## or match [param weapon]. Returns [Array[Card]].
func _build_starter_deck(weapon: WeaponCardData) -> Array[Card]:
	var all_wuxue: Array[BaseCardData] = DataLoader.get_cards_by_type("wuxue")
	var deck: Array[Card] = []
	var best_block: FightCardData = null
	for data in all_wuxue:
		var fc: FightCardData = data as FightCardData
		if fc == null:
			continue
		if fc.weapon == "" or (weapon and fc.weapon == weapon.weapon):
			# 挡卡是固定资源：只保留 1 张（gradation 最高的那张）
			if fc.sub_type == "挡":
				if best_block == null or fc.gradation > best_block.gradation:
					best_block = fc
				continue
			deck.append(Card.new(data, Card.Owner.PLAYER))
	if best_block != null:
		deck.append(Card.new(best_block, Card.Owner.PLAYER))
	# Shuffle and return
	deck.shuffle()
	return deck
