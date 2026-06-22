extends Node

## DataLoader — autoload singleton for game data access
##
## Loads CSV card data via the card_generator addon and JSON config files.
## Provides a unified query API for the rest of the game.
##
## Usage:
##   DataLoader.get_card("wx_1_1_1")
##   DataLoader.get_cards_by_type("wuxue")
##   DataLoader.get_counter("伤", "破")

const CSV_WUXUE := "res://addons/card_wuxue.csv"
const CSV_NEIGONG := "res://addons/card_neigong.csv"
const CSV_WUQI := "res://addons/card_wuqi.csv"
const JSON_COUNTER_MATRIX := "res://data/counter_matrix.json"
const JSON_RESONANCE := "res://data/resonance.json"

var _wuxue_db: CardDatabase
var _neigong_db: CardDatabase
var _wuqi_db: CardDatabase

var counter_matrix: Dictionary = {}
var resonance: Dictionary = {}


func _ready() -> void:
	_load_all()


func _load_all() -> void:
	_load_csvs()
	_load_json_configs()
	print("DataLoader: initialized — %d wuxue, %d neigong, %d wuqi cards" % [
		_wuxue_db.cards.size() if _wuxue_db else 0,
		_neigong_db.cards.size() if _neigong_db else 0,
		_wuqi_db.cards.size() if _wuqi_db else 0,
	])


func _load_csvs() -> void:
	# 武学卡
	_wuxue_db = CardDatabase.new()
	_wuxue_db.load_from_csv_with_type(CSV_WUXUE,
		preload("res://addons/card_generator/core/fight_card_data.gd"))

	# 内功卡
	_neigong_db = CardDatabase.new()
	_neigong_db.load_from_csv_with_type(CSV_NEIGONG,
		preload("res://addons/card_generator/core/neigong_card_data.gd"))

	# 武器卡
	_wuqi_db = CardDatabase.new()
	_wuqi_db.load_from_csv_with_type(CSV_WUQI,
		preload("res://addons/card_generator/core/weapon_card_data.gd"))


func _load_json_configs() -> void:
	counter_matrix = _load_json(JSON_COUNTER_MATRIX)
	resonance = _load_json(JSON_RESONANCE)


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataLoader: JSON file not found: " + path)
		return {}

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("DataLoader: cannot open: " + path)
		return {}

	var text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	var err: Error = json.parse(text)
	if err != OK:
		push_error("DataLoader: JSON parse error in %s at line %d: %s" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return {}

	var data = json.get_data()
	if data == null:
		push_error("DataLoader: JSON data is null for: " + path)
		return {}

	return data


# ——————————————————————————————
#  Public query API
# ——————————————————————————————

## Return a card by its unique [param card_id], searching all loaded databases.
## Returns [code]null[/code] if not found.
func get_card(card_id: String) -> BaseCardData:
	var card: BaseCardData
	if _wuxue_db:
		card = _wuxue_db.find_by_id(card_id)
		if card != null:
			return card
	if _neigong_db:
		card = _neigong_db.find_by_id(card_id)
		if card != null:
			return card
	if _wuqi_db:
		card = _wuqi_db.find_by_id(card_id)
		if card != null:
			return card
	push_warning("DataLoader: card_id '%s' not found" % card_id)
	return null


## Return all cards of a given type.
## [param card_type] must be one of: "wuxue", "neigong", "wuqi".
func get_cards_by_type(card_type: String) -> Array[BaseCardData]:
	var results: Array[BaseCardData] = []
	match card_type:
		"wuxue":
			if _wuxue_db:
				results.append_array(_wuxue_db.cards)
		"neigong":
			if _neigong_db:
				results.append_array(_neigong_db.cards)
		"wuqi":
			if _wuqi_db:
				results.append_array(_wuqi_db.cards)
		_:
			push_warning("DataLoader: unknown card_type '%s'. Valid types: wuxue, neigong, wuqi" % card_type)
	return results


## Return the counter matrix entry for [param player_type] vs [param enemy_type].
## [param player_type] and [param enemy_type] are sub_type values: 伤, 破, 挡, 神.
## Returns a Dictionary with [code]player_mult[/code] and [code]enemy_mult[/code] (default 1.0 each).
func get_counter(player_type: String, enemy_type: String) -> Dictionary:
	var key: String = "%s_vs_%s" % [player_type, enemy_type]
	var matrix: Dictionary = counter_matrix.get("matrix", {})
	if matrix.has(key):
		return matrix[key].duplicate()
	push_warning("DataLoader: counter key '%s' not found in matrix — returning neutral" % key)
	return { "player_mult": 1.0, "enemy_mult": 1.0 }


## Return resonance data for a matching attribute pair (e.g. "乾阳_乾阳").
func get_resonance(neigong_attr: String, wuxue_attr: String) -> Dictionary:
	var key: String = "%s_%s" % [neigong_attr, wuxue_attr]
	var res_data: Dictionary = resonance.get("resonance", {})
	if res_data.has(key):
		return res_data[key].duplicate()
	return {}


## Check whether a resonance match exists between two attribute values.
func has_resonance(neigong_attr: String, wuxue_attr: String) -> bool:
	return neigong_attr != "" and neigong_attr == wuxue_attr
