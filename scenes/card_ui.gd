class_name CardUI extends Control

## Single-card display component. Works with any [Card] runtime wrapper.
##
## Renders card name, type, stats, cooldown overlay, and weapon-mismatch
## indicator. Emits [signal card_hovered] for the character-display panel
## and [signal card_clicked] for hand → slot selection.
##
## Card type colours per GDD §2.7:
##   伤=red 破=orange 挡=blue 神=purple 武器=gold 轻功=cyan 内功=yellow

signal card_hovered(card: Card)
signal card_unhovered(card: Card)
signal card_clicked(card: Card)

# ——— colour constants (GDD §2.7) ———
const COLOR_WOUND   := Color(1.0, 0.2, 0.2)  # 伤 red
const COLOR_BREAK   := Color(1.0, 0.6, 0.0)  # 破 orange
const COLOR_BLOCK   := Color(0.2, 0.5, 1.0)  # 挡 blue
const COLOR_QI      := Color(0.6, 0.3, 1.0)  # 神 purple
const COLOR_WEAPON  := Color(0.9, 0.7, 0.1)  # 武器 gold
const COLOR_QINGGONG:= Color(0.1, 0.8, 0.7)  # 轻功 cyan
const COLOR_NEIGONG := Color(1.0, 0.8, 0.2)  # 内功 yellow

# ——— node references (set in scene) ———
@onready var card_bg: Panel        = $CardBG
@onready var type_badge: ColorRect = $TypeBadge
@onready var name_label: Label     = $NameLabel
@onready var damage_label: Label   = $DamageLabel
@onready var defense_label: Label  = $DefenseLabel
@onready var cost_label: Label     = $CostLabel
@onready var cd_overlay: ColorRect = $CDOverlay
@onready var cd_label: Label       = $CDLabel
@onready var banned_mark: Label    = $BannedMark  # "禁" indicator
@onready var select_border: Panel  = $SelectBorder
@onready var card_back: ColorRect  = $CardBack

# ——— state ———
var card: Card = null
var is_selected: bool = false
var equipped_weapon: WeaponCardData = null  # for weapon-mismatch check
var reveal_mode: String = "full"            # "back"/"glow"/"full"
var _glow_tween: Tween = null
var _scale_tween: Tween = null
var _fan_z: int = 0


func _ready() -> void:
	_connect_mouse_signals()
	_refresh_display()


# ——————————————————————————————
#  Public API
# ——————————————————————————————

## Bind a [Card] to this UI element and refresh visuals.
func set_card(p_card: Card) -> void:
	if card:
		_disconnect_card_signals()
	card = p_card
	_refresh_display()


## Set the player's equipped weapon for mismatch checking.
func set_equipped_weapon(weapon: WeaponCardData) -> void:
	equipped_weapon = weapon
	_refresh_display()


## Set selected highlight on/off.
## Uses a gold border — an independent visual channel from [method set_used],
## so a selected card can never be grayed out by the "used" state.
func set_selected(selected: bool) -> void:
	is_selected = selected
	if select_border:
		select_border.visible = selected
	_animate_scale(1.25 if selected else 1.0)


## 设置扇形 z 序（手牌扇形定位时调用）。
func set_fan_z(z: int) -> void:
	_fan_z = z
	z_index = z


func _animate_scale(target: float) -> void:
	if _scale_tween != null and _scale_tween.is_valid():
		_scale_tween.kill()
	_scale_tween = create_tween()
	_scale_tween.tween_property(self, "scale", Vector2(target, target), 0.15)


## Mark this card as already placed in a slot (grayed out, cannot be re-selected).
## Uses modulate only, so it never touches the selection border.
func set_used(used: bool) -> void:
	if used:
		modulate = Color(0.55, 0.55, 0.55, 0.9)
	else:
		modulate = Color.WHITE


## 设置揭示模式："full"（正面，现状）/ "back"（卡背）/ "glow"（卡背+类型光效）。
func set_reveal_mode(mode: String) -> void:
	reveal_mode = mode
	_refresh_display()


## 绝杀阶段克制提示高亮（绿色边框，独立于 selected 视觉）。
func set_counter_hint(active: bool) -> void:
	if select_border == null:
		return
	if active:
		select_border.visible = true
		select_border.modulate = Color(0.3, 1.0, 0.3, 1.0)
	else:
		select_border.visible = is_selected
		select_border.modulate = Color.WHITE


# ——————————————————————————————
#  Internal refresh
# ——————————————————————————————

func _refresh_display() -> void:
	if card == null:
		visible = false
		return
	visible = true

	var data: BaseCardData = card.data

	# Name
	if name_label:
		name_label.text = data.card_name

	# Type badge color
	var sub: String = card.get_sub_type()
	var bg_color: Color = _get_card_color(data, sub)
	if type_badge:
		type_badge.color = bg_color

	# Stats — varies by card type
	_update_stats(data, sub)

	# Cooldown overlay
	_update_cooldown_overlay()

	# Weapon mismatch
	_update_banned_mark()

	# 揭示模式（back/glow/full）
	_apply_reveal_mode(data, sub)


func _get_card_color(data: BaseCardData, sub_type: String) -> Color:
	if data is FightCardData:
		match sub_type:
			"伤": return COLOR_WOUND
			"破": return COLOR_BREAK
			"挡": return COLOR_BLOCK
			"神": return COLOR_QI
			_:    return COLOR_WOUND
	if data is WeaponCardData:
		return COLOR_WEAPON
	if data is QinggongCardData:
		return COLOR_QINGGONG
	if data is NeigongCardData:
		return COLOR_NEIGONG
	return Color.GRAY


func _update_stats(data: BaseCardData, _sub: String) -> void:
	if data is FightCardData:
		var fc: FightCardData = data as FightCardData
		if damage_label:
			damage_label.text = str(fc.damage)
		if defense_label:
			defense_label.text = str(fc.defense)
		if cost_label:
			if fc.cost_a > 0:
				cost_label.text = "怒%d" % fc.cost_a
			else:
				cost_label.text = "内%d" % fc.cost_n
	elif data is WeaponCardData:
		var wc: WeaponCardData = data as WeaponCardData
		if damage_label:
			damage_label.text = str(wc.damage)
		if defense_label:
			defense_label.text = ""
		if cost_label:
			cost_label.text = "CD%d" % wc.cd
	else:
		if damage_label:
			damage_label.text = ""
		if defense_label:
			defense_label.text = ""
		if cost_label:
			cost_label.text = ""


func _update_cooldown_overlay() -> void:
	if cd_overlay == null:
		return
	if card.current_cd > 0:
		cd_overlay.visible = true
		cd_overlay.modulate = Color(0.0, 0.0, 0.0, 0.5)
		if cd_label:
			cd_label.visible = true
			cd_label.text = str(card.current_cd)
	else:
		cd_overlay.visible = false
		if cd_label:
			cd_label.visible = false


func _update_banned_mark() -> void:
	if banned_mark == null:
		return
	if card.data is FightCardData:
		var fc: FightCardData = card.data as FightCardData
		if fc.weapon != "" and equipped_weapon != null and equipped_weapon.weapon != fc.weapon:
			banned_mark.visible = true
			banned_mark.text = "禁"
			return
	banned_mark.visible = false


# ——————————————————————————————
#  揭示模式（看破系统）
# ——————————————————————————————

func _apply_reveal_mode(data: BaseCardData, sub: String) -> void:
	var hidden: bool = reveal_mode != "full"

	if name_label:
		name_label.visible = not hidden
	if damage_label:
		damage_label.visible = not hidden
	if defense_label:
		defense_label.visible = not hidden
	if cost_label:
		cost_label.visible = not hidden
	if type_badge:
		type_badge.visible = not hidden
	if hidden and banned_mark:
		banned_mark.visible = false

	if card_back:
		card_back.visible = hidden
		if reveal_mode == "glow":
			card_back.color = _get_card_color(data, sub)
			card_back.modulate = Color(1.0, 1.0, 1.0, 0.75)
			_start_glow_pulse()
		else:
			card_back.color = Color(0.16, 0.17, 0.24, 1.0)
			card_back.modulate = Color.WHITE
			_stop_glow_pulse()


func _start_glow_pulse() -> void:
	_stop_glow_pulse()
	if card_back == null:
		return
	_glow_tween = create_tween()
	_glow_tween.set_loops()
	_glow_tween.tween_property(card_back, "modulate:a", 0.35, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_glow_tween.tween_property(card_back, "modulate:a", 0.85, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _stop_glow_pulse() -> void:
	if _glow_tween != null and _glow_tween.is_valid():
		_glow_tween.kill()
	_glow_tween = null


# ——————————————————————————————
#  Mouse signals
# ——————————————————————————————

func _connect_mouse_signals() -> void:
	if not mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.connect(_on_mouse_entered)
	if not mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.connect(_on_mouse_exited)
	if not gui_input.is_connected(_on_gui_input):
		gui_input.connect(_on_gui_input)


func _disconnect_card_signals() -> void:
	pass  # Card is a RefCounted; no signals to disconnect


func _on_mouse_entered() -> void:
	if card:
		card_hovered.emit(card)
	z_index = 1000
	_animate_scale(1.25)


func _on_mouse_exited() -> void:
	if card:
		card_unhovered.emit(card)
	z_index = _fan_z
	_animate_scale(1.25 if is_selected else 1.0)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if card:
			card_clicked.emit(card)
