@tool
class_name BaseCardData extends Resource

# -- 共享字段（武学和内功共有） --
@export var card_id: String = ""
@export var image_name: String = ""
@export var card_name: String = ""
@export var attribute: String = ""          # 乾阳/坤阴/混元
@export var gradation: int = 1
@export_multiline var effect_description: String = ""
@export var card_type: String = ""


# -- 类型注册与检测 --

const HEADER_READ_LIMIT_BYTES := 4096

static var _registered_types: Array[Script] = []

static func register_card_type(script: Script) -> void:
	if script not in _registered_types:
		_registered_types.append(script)

static func _ensure_types_registered() -> void:
	if _registered_types.is_empty():
		register_card_type(preload("res://addons/card_generator/core/fight_card_data.gd"))
		register_card_type(preload("res://addons/card_generator/core/neigong_card_data.gd"))
		register_card_type(preload("res://addons/card_generator/core/weapon_card_data.gd"))
		register_card_type(preload("res://addons/card_generator/core/qinggong_card_data.gd"))
		register_card_type(preload("res://addons/card_generator/core/jingmai_card_data.gd"))

static func detect_type(csv_path: String) -> Script:
	_ensure_types_registered()

	if not FileAccess.file_exists(csv_path):
		return null

	var file = FileAccess.open(csv_path, FileAccess.READ)
	if file == null:
		return null

	var text = file.get_as_text()
	file.close()

	# 去除 UTF-8 BOM（Excel 导出的 CSV 常见）
	if text.begins_with("﻿"):
		text = text.substr(1)

	var newline_idx = text.find("\n")
	if newline_idx == -1:
		push_warning("BaseCardData.detect_type: no newline found in " + csv_path)
		return null

	var header_line = text.substr(0, newline_idx)
	var headers: Array[String] = []
	for h in header_line.split(","):
		headers.append(h.strip_edges().strip_escapes().replace("\"", ""))

	var best_script: Script = null
	var best_ratio := 0.0
	var best_abs := 0

	for script in _registered_types:
		var sig_cols: Array = script.get("SIGNATURE_COLUMNS")
		if sig_cols == null or sig_cols.is_empty():
			continue
		var score := 0
		for col in sig_cols:
			if col in headers:
				score += 1
		var ratio := float(score) / float(sig_cols.size())
		if ratio > best_ratio or (ratio == best_ratio and score > best_abs):
			best_ratio = ratio
			best_abs = score
			best_script = script

	if best_ratio > 0.0:
		return best_script

	push_warning("BaseCardData.detect_type: no matching type for " + csv_path)
	return null
