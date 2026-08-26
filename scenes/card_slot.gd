class_name CardSlot extends Control

## A single card slot in the battle layout.
##
## Player slots (slot_type = PLAYER) are interactive: clicking them when
## a hand card is selected places that card into the slot.
##
## Enemy slots (slot_type = ENEMY) are read-only — the battle controller
## fills them during phase 2.

signal slot_filled(slot_index: int, card: Card)
signal slot_cleared(slot_index: int)

enum SlotType { PLAYER, ENEMY }

@export var slot_index: int = 0
@export var slot_type: SlotType = SlotType.PLAYER

# ——— child references ———
@onready var card_display: CardUI = $CardUI
@onready var empty_bg: ColorRect  = $EmptyBG
@onready var slot_label: Label    = $SlotLabel

var filled_card: Card = null


# ——————————————————————————————
#  Public API
# ——————————————————————————————

## Place a card into this slot.
func place_card(p_card: Card) -> void:
	filled_card = p_card
	if card_display:
		card_display.set_card(p_card)
		card_display.visible = true
	if empty_bg:
		empty_bg.visible = false
	if slot_label:
		slot_label.visible = false
	slot_filled.emit(slot_index, p_card)


## Remove the card from this slot.
func clear_slot() -> void:
	if filled_card:
		slot_cleared.emit(slot_index, filled_card)
	filled_card = null
	if card_display:
		card_display.visible = false
	if empty_bg:
		empty_bg.visible = true
	if slot_label:
		slot_label.visible = true


func has_card() -> bool:
	return filled_card != null


# ——————————————————————————————
#  Interaction
# ——————————————————————————————

func _ready() -> void:
	if slot_type == SlotType.PLAYER:
		if not gui_input.is_connected(_on_gui_input):
			gui_input.connect(_on_gui_input)
	_refresh_empty_state()


func _on_gui_input(event: InputEvent) -> void:
	if slot_type != SlotType.PLAYER:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# If this slot already has a card, clicking clears it
		if filled_card:
			clear_slot()
		else:
			# BattleUI handles the global card-selection state.
			# Signal upwards so BattleUI can place the currently selected card.
			_slot_clicked.emit(self)


## Signal emitted when a player slot is clicked (connected by BattleUI).
signal _slot_clicked(slot: CardSlot)


func _refresh_empty_state() -> void:
	if card_display:
		card_display.visible = filled_card != null
	if empty_bg:
		empty_bg.visible = filled_card == null
	if slot_label:
		slot_label.text = "应牌%d" % (slot_index + 1) if slot_type == SlotType.PLAYER else "敌牌%d" % (slot_index + 1)
		slot_label.visible = filled_card == null


## Set the equipped weapon on the card display (for mismatch "禁" mark).
func set_equipped_weapon(weapon: WeaponCardData) -> void:
	if card_display:
		card_display.set_equipped_weapon(weapon)


## 设置卡牌揭示模式（转发给 CardUI）。
func set_reveal_mode(mode: String) -> void:
	if card_display:
		card_display.set_reveal_mode(mode)
