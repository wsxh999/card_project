@tool
class_name CardDatabase extends Resource

@export var csv_paths: Array[String] = []
@export var cards: Array[BaseCardData] = []
@export var card_type: Script = null


func load_from_csv(path: String) -> int:
	if path in csv_paths:
		push_warning("CardDatabase: path already loaded, skipping: " + path)
		return 0

	if not FileAccess.file_exists(path):
		push_error("CardDatabase: file not found: " + path)
		return 0

	# 自动检测卡牌类型
	var detected := BaseCardData.detect_type(path)
	if detected == null:
		push_warning("CardDatabase: cannot auto-detect card type for: " + path + ". Use load_from_csv_with_type() to specify manually.")
		return 0

	# 首次加载：设定 card_type；后续加载：类型必须匹配
	if card_type == null:
		card_type = detected
	elif card_type != detected:
		push_warning("CardDatabase: CSV type mismatch. Expected " + str(card_type) + " but got " + str(detected) + " for " + path)
		return 0

	return _load_csv_file(path)


func load_from_csv_with_type(path: String, type_script: Script) -> int:
	if path in csv_paths:
		push_warning("CardDatabase: path already loaded, skipping: " + path)
		return 0

	if not FileAccess.file_exists(path):
		push_error("CardDatabase: file not found: " + path)
		return 0

	if card_type == null:
		card_type = type_script
	elif card_type != type_script:
		push_warning("CardDatabase: CSV type mismatch. Expected " + str(card_type) + " but got " + str(type_script) + " for " + path)
		return 0

	return _load_csv_file(path)


func _load_csv_file(path: String) -> int:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("CardDatabase: cannot open: " + path)
		return 0

	var text = file.get_as_text()
	file.close()

	# 去除 UTF-8 BOM（Excel 导出的 CSV 常见）
	if text.begins_with("﻿"):
		text = text.substr(1)

	var rows = _parse_csv_text(text)
	if rows.size() < 1:
		push_error("CardDatabase: CSV has no rows: " + path)
		return 0

	var header = rows[0]
	var col_map: Dictionary = {}
	for i in header.size():
		var col_name = header[i].strip_edges()
		if col_name != "":
			col_map[col_name] = i

	var loaded_count := 0
	for i in range(1, rows.size()):
		var row = rows[i]
		if row.size() == 0 or (row.size() == 1 and row[0].strip_edges() == ""):
			continue

		var card = _row_to_card(row, col_map)
		if card.card_id != "":
			cards.append(card)
			loaded_count += 1
		else:
			push_warning("CardDatabase: skipped invalid row " + str(i + 1) + " in " + path)

	csv_paths.append(path)
	print("CardDatabase: loaded " + str(loaded_count) + " cards from " + path)
	return loaded_count


func _row_to_card(row: Array, col_map: Dictionary) -> BaseCardData:
	var card: BaseCardData = card_type.new()

	for col_name in col_map.keys():
		var default_val = card.get(col_name)
		if default_val == null:
			continue  # 该类型无此属性，跳过
		if default_val is int:
			card.set(col_name, _get_int(row, col_map, col_name))
		elif default_val is float:
			var s = _get_str(row, col_map, col_name)
			if s == "/" or s == "" or s == "-":
				card.set(col_name, 0.0)
			else:
				card.set(col_name, float(s))
		else:
			card.set(col_name, _get_str(row, col_map, col_name))

	return card


func _parse_csv_text(text: String) -> Array[Array]:
	var rows: Array[Array] = []
	var current_row: Array[String] = []
	var current_field := ""
	var in_quotes := false

	var i := 0
	while i < text.length():
		var ch = text[i]

		if in_quotes:
			if ch == "\"":
				if i + 1 < text.length() and text[i + 1] == "\"":
					current_field += "\""
					i += 2
					continue
				else:
					in_quotes = false
					i += 1
					continue
			else:
				current_field += ch
				i += 1
				continue

		if ch == "\"":
			in_quotes = true
			i += 1
			continue
		elif ch == ",":
			current_row.append(current_field)
			current_field = ""
			i += 1
			continue
		elif ch == "\r":
			if i + 1 < text.length() and text[i + 1] == "\n":
				i += 1
			current_row.append(current_field)
			current_field = ""
			if current_row.size() > 0:
				rows.append(current_row)
			current_row = []
			i += 1
			continue
		elif ch == "\n":
			current_row.append(current_field)
			current_field = ""
			if current_row.size() > 0:
				rows.append(current_row)
			current_row = []
			i += 1
			continue
		else:
			current_field += ch
			i += 1
			continue

	current_row.append(current_field)
	if current_row.size() > 0 and not (current_row.size() == 1 and current_row[0] == ""):
		rows.append(current_row)

	return rows


func _get_str(row: Array, col_map: Dictionary, col_name: String) -> String:
	var idx: int = col_map.get(col_name, -1)
	if idx < 0 or idx >= row.size():
		return ""
	return row[idx].strip_edges()


func _get_int(row: Array, col_map: Dictionary, col_name: String) -> int:
	var s = _get_str(row, col_map, col_name).strip_edges()
	if s == "/" or s == "" or s == "-":
		return 0
	if not s.is_valid_int():
		push_warning("CardDatabase: non-integer value '%s' for column '%s'" % [s, col_name])
		return 0
	return s.to_int()


func reload_all() -> int:
	var paths_to_reload := csv_paths.duplicate()
	cards.clear()
	csv_paths.clear()
	var total := 0
	for path in paths_to_reload:
		total += load_from_csv(path)
	return total


func find_by_id(card_id: String) -> BaseCardData:
	for card in cards:
		if card.card_id == card_id:
			return card
	push_warning("CardDatabase: card_id " + str(card_id) + " not found")
	return null


func filter(conditions: Dictionary = {}) -> Array[BaseCardData]:
	if conditions.has("card_ids") and conditions["card_ids"] is Array:
		var ids: Array = conditions["card_ids"]
		var remaining := conditions.duplicate()
		remaining.erase("card_ids")
		var result: Array[BaseCardData] = []
		for card in cards:
			if card.card_id in ids and _card_matches(card, remaining):
				result.append(card)
		return result

	var result: Array[BaseCardData] = []
	for card in cards:
		if not _card_matches(card, conditions):
			continue
		result.append(card)
	return result


func _card_matches(card: BaseCardData, cond: Dictionary) -> bool:
	var config: Array = card.get_script().get("FILTER_CONFIG")
	if config == null:
		return true

	for entry in config:
		var field: String = entry.field
		var match_type: String = entry.type

		match match_type:
			"exact":
				var value: String = cond.get(field, "")
				if value != "":
					var card_value: String = card.get(field)
					if card_value != value:
						return false

			"keyword":
				var kw: String = cond.get(field, "")
				if kw != "":
					var card_value: String = card.get(field)
					if card_value.findn(kw) == -1:
						return false

			"range_int":
				var r_min: int = cond.get(field + "_min", 0)
				var r_max: int = cond.get(field + "_max", -1)
				var card_val: int = card.get(field)
				if r_min > 0 and card_val < r_min:
					return false
				if r_max >= 0 and card_val > r_max:
					return false

			"range_float_parse":
				var min_str: String = cond.get(field + "_min", "")
				var max_str: String = cond.get(field + "_max", "")
				if min_str != "" or max_str != "":
					var card_str: String = card.get(field)
					var card_val := _parse_numeric(card_str)
					if min_str != "" and card_val < float(min_str):
						return false
					if max_str != "" and card_val > float(max_str):
						return false

	return true


func _parse_numeric(s: String) -> float:
	if s == "/" or s == "" or s == "-":
		return 0.0
	return float(s)


func random(count: int = 1, conditions: Dictionary = {}) -> Array[BaseCardData]:
	var pool := filter(conditions)
	if pool.size() == 0:
		push_warning("CardDatabase.random: no cards match conditions")
		return []

	pool.shuffle()

	var n := min(count, pool.size())
	var result: Array[BaseCardData] = []
	for i in n:
		result.append(pool[i])
	return result
