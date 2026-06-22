@tool
extends Control

# Tab 数据结构
class TabData:
	var csv_path: String = ""
	var database: CardDatabase
	var generator: CardGenerator
	var card_type: Script
	var filter_controls: Array[Control] = []
	var filter_state: Dictionary = {}

	func _init(p_type: Script, p_csv_path: String) -> void:
		card_type = p_type
		csv_path = p_csv_path
		database = CardDatabase.new()
		generator = CardGenerator.new(database)


var _tabs: Array[TabData] = []
var _pending_export_ids: Array[String] = []
var _pending_export_all: bool = false

@onready var tab_container: TabContainer = $TabContainer


func _ready() -> void:
	var fight_script := preload("res://addons/card_generator/core/fight_card_data.gd") as Script
	var neigong_script := preload("res://addons/card_generator/core/neigong_card_data.gd") as Script
	var wuqi_script := preload("res://addons/card_generator/core/weapon_card_data.gd") as Script

	_tabs.append(TabData.new(fight_script, "res://addons/card_wuxue.csv"))
	_tabs.append(TabData.new(neigong_script, "res://addons/card_neigong.csv"))
	_tabs.append(TabData.new(wuqi_script, "res://addons/card_wuqi.csv"))

	# 连接所有 Tab 的信号
	for i in _tabs.size():
		_connect_tab_signals(i)

	# 自动加载默认 CSV
	for i in _tabs.size():
		_load_tab_csv(i)

	tab_container.tab_changed.connect(_on_tab_changed)


func _get_tab_control(tab_idx: int) -> Control:
	return tab_container.get_tab_control(tab_idx)


func _connect_tab_signals(tab_idx: int) -> void:
	var tab_ctrl := _get_tab_control(tab_idx)

	var load_btn: Button = tab_ctrl.get_node("TopBar/LoadBtn")
	load_btn.pressed.connect(_on_load_csv.bind(tab_idx))

	var search_btn: Button = tab_ctrl.get_node("FilterRow/SearchBtn")
	search_btn.pressed.connect(_on_search.bind(tab_idx))

	var random_btn: Button = tab_ctrl.get_node("BottomBar/RandomBtn")
	random_btn.pressed.connect(_on_random.bind(tab_idx))

	var gen_sel_btn: Button = tab_ctrl.get_node("BottomBar/GenSelectedBtn")
	gen_sel_btn.pressed.connect(_on_generate_selected.bind(tab_idx))

	var gen_all_btn: Button = tab_ctrl.get_node("BottomBar/GenAllBtn")
	gen_all_btn.pressed.connect(_on_generate_all.bind(tab_idx))


func _load_tab_csv(tab_idx: int) -> void:
	var tab := _tabs[tab_idx]
	var tab_ctrl := _get_tab_control(tab_idx)
	var path_input: LineEdit = tab_ctrl.get_node("TopBar/PathInput")
	path_input.text = tab.csv_path

	if FileAccess.file_exists(tab.csv_path):
		tab.database.load_from_csv_with_type(tab.csv_path, tab.card_type)
		_rebuild_filter_controls(tab_idx)
		_refresh_tab_ui(tab_idx)


func _rebuild_filter_controls(tab_idx: int) -> void:
	var tab := _tabs[tab_idx]
	var tab_ctrl := _get_tab_control(tab_idx)
	var container: Container = tab_ctrl.get_node("FilterRow/FilterContainer")

	# 清除旧控件
	for c in tab.filter_controls:
		c.queue_free()
	tab.filter_controls.clear()

	var config: Array = tab.card_type.get("FILTER_CONFIG")
	if config == null:
		return

	for entry in config:
		var entry_type: String = entry.type
		var hint: String = entry.get("hint", "")

		match entry_type:
			"exact":
				if hint != "":
					var label := Label.new()
					label.text = entry.name + ":"
					container.add_child(label)
					tab.filter_controls.append(label)

					var opt := OptionButton.new()
					opt.add_item("全部", 0)
					var options := hint.split(",", false)
					for j in options.size():
						opt.add_item(options[j].strip_edges(), j + 1)
					container.add_child(opt)
					tab.filter_controls.append(opt)
				else:
					var label := Label.new()
					label.text = entry.name + ":"
					container.add_child(label)
					tab.filter_controls.append(label)

					var input := LineEdit.new()
					input.placeholder_text = entry.name + "..."
					input.custom_minimum_size = Vector2(80, 0)
					container.add_child(input)
					tab.filter_controls.append(input)
			"keyword":
				var label := Label.new()
				label.text = entry.name + ":"
				container.add_child(label)
				tab.filter_controls.append(label)

				var input := LineEdit.new()
				input.placeholder_text = entry.name + "..."
				input.custom_minimum_size = Vector2(80, 0)
				container.add_child(input)
				tab.filter_controls.append(input)
			"range_int":
				var label := Label.new()
				label.text = entry.name + ":"
				container.add_child(label)
				tab.filter_controls.append(label)

				var spin_min := SpinBox.new()
				spin_min.min_value = 0
				spin_min.max_value = 999
				spin_min.value = 0
				spin_min.custom_minimum_size = Vector2(60, 0)
				spin_min.tooltip_text = entry.name + " min"
				container.add_child(spin_min)
				tab.filter_controls.append(spin_min)

				var spin_max := SpinBox.new()
				spin_max.min_value = 0
				spin_max.max_value = 999
				spin_max.value = 0
				spin_max.custom_minimum_size = Vector2(60, 0)
				spin_max.tooltip_text = entry.name + " max"
				container.add_child(spin_max)
				tab.filter_controls.append(spin_max)
			"range_float_parse":
				var label := Label.new()
				label.text = entry.name + ":"
				container.add_child(label)
				tab.filter_controls.append(label)

				var input_min := LineEdit.new()
				input_min.placeholder_text = "min"
				input_min.custom_minimum_size = Vector2(50, 0)
				container.add_child(input_min)
				tab.filter_controls.append(input_min)

				var input_max := LineEdit.new()
				input_max.placeholder_text = "max"
				input_max.custom_minimum_size = Vector2(50, 0)
				container.add_child(input_max)
				tab.filter_controls.append(input_max)


func _on_tab_changed(tab_idx: int) -> void:
	_rebuild_filter_controls(tab_idx)
	_refresh_tab_ui(tab_idx)


func _on_load_csv(tab_idx: int) -> void:
	var tab := _tabs[tab_idx]
	var tab_ctrl := _get_tab_control(tab_idx)
	var path_input: LineEdit = tab_ctrl.get_node("TopBar/PathInput")
	var path := path_input.text.strip_edges()
	if path == "":
		return

	tab.csv_path = path
	tab.database.csv_paths.clear()
	tab.database.cards.clear()
	tab.database.card_type = null

	var detected := BaseCardData.detect_type(path)
	if detected == null:
		_show_type_select_dialog(tab_idx, path)
		return

	tab.database.load_from_csv_with_type(path, detected)
	tab.card_type = detected
	_rebuild_filter_controls(tab_idx)
	_refresh_tab_ui(tab_idx)


func _on_search(tab_idx: int) -> void:
	var tab := _tabs[tab_idx]
	var cond := _build_conditions(tab_idx)
	var results := tab.database.filter(cond)
	_update_result_list(tab_idx, results)


func _on_random(tab_idx: int) -> void:
	var tab := _tabs[tab_idx]
	var tab_ctrl := _get_tab_control(tab_idx)
	var count_spin: SpinBox = tab_ctrl.get_node("BottomBar/RandomCount")
	var count := int(count_spin.value)

	var cond := _build_conditions(tab_idx)
	var results := tab.database.random(count, cond)
	_update_result_list(tab_idx, results)


func _on_generate_selected(tab_idx: int) -> void:
	var tab_ctrl := _get_tab_control(tab_idx)
	var result_list: ItemList = tab_ctrl.get_node("ResultList")
	var selected := result_list.get_selected_items()
	if selected.size() == 0:
		return
	_pending_export_ids.clear()
	for idx in selected:
		var card = result_list.get_item_metadata(idx) as BaseCardData
		if card:
			_pending_export_ids.append(card.card_id)
	_pending_export_all = false
	_show_export_dir_dialog(tab_idx)


func _on_generate_all(tab_idx: int) -> void:
	_pending_export_ids.clear()
	_pending_export_all = true
	_show_export_dir_dialog(tab_idx)


func on_batch_export() -> void:
	var current_idx := tab_container.current_tab
	_on_generate_all(current_idx)


func get_database() -> CardDatabase:
	var current_idx := tab_container.current_tab
	return _tabs[current_idx].database


# ------- 筛选条件构建（通用） -------

func _build_conditions(tab_idx: int) -> Dictionary:
	var tab := _tabs[tab_idx]
	var config: Array = tab.card_type.get("FILTER_CONFIG")
	if config == null:
		return {}

	var cond := {}
	var ctrl_idx := 0

	for entry in config:
		var field: String = entry.field
		var entry_type: String = entry.type

		match entry_type:
			"exact":
				var hint_str: String = entry.get("hint", "")
				if hint_str != "":
					var opt: OptionButton = tab.filter_controls[ctrl_idx + 1] as OptionButton
					if opt.selected > 0:
						cond[field] = opt.get_item_text(opt.selected)
					ctrl_idx += 2
				else:
					var input: LineEdit = tab.filter_controls[ctrl_idx + 1] as LineEdit
					var txt := input.text.strip_edges()
					if txt != "":
						cond[field] = txt
					ctrl_idx += 2
			"keyword":
				var input: LineEdit = tab.filter_controls[ctrl_idx + 1] as LineEdit
				var kw := input.text.strip_edges()
				if kw != "":
					cond[field] = kw
				ctrl_idx += 2
			"range_int":
				var spin_min: SpinBox = tab.filter_controls[ctrl_idx + 1] as SpinBox
				var spin_max: SpinBox = tab.filter_controls[ctrl_idx + 2] as SpinBox
				var v_min := int(spin_min.value)
				var v_max := int(spin_max.value)
				if v_min > 0:
					cond[field + "_min"] = v_min
				if v_max > 0:
					cond[field + "_max"] = v_max
				ctrl_idx += 3
			"range_float_parse":
				var input_min: LineEdit = tab.filter_controls[ctrl_idx + 1] as LineEdit
				var input_max: LineEdit = tab.filter_controls[ctrl_idx + 2] as LineEdit
				var s_min := input_min.text.strip_edges()
				var s_max := input_max.text.strip_edges()
				if s_min != "":
					cond[field + "_min"] = s_min
				if s_max != "":
					cond[field + "_max"] = s_max
				ctrl_idx += 3

	return cond


# ------- UI 刷新 -------

func _refresh_tab_ui(tab_idx: int) -> void:
	var tab := _tabs[tab_idx]
	var tab_ctrl := _get_tab_control(tab_idx)
	var stats_label: Label = tab_ctrl.get_node("TopBar/StatsLabel")
	stats_label.text = "卡片数: " + str(tab.database.cards.size())
	_update_result_list(tab_idx, tab.database.cards)


func _update_result_list(tab_idx: int, card_list: Array) -> void:
	var tab_ctrl := _get_tab_control(tab_idx)
	var result_list: ItemList = tab_ctrl.get_node("ResultList")
	result_list.clear()
	for card in card_list:
		var c := card as BaseCardData
		if c == null:
			continue
		var label_text := "[" + str(c.card_id) + "] " + c.card_name + " | " + c.attribute + " Lv." + str(c.gradation)
		var idx := result_list.add_item(label_text)
		result_list.set_item_metadata(idx, c)
	var count_label: Label = tab_ctrl.get_node("BottomBar/CountLabel")
	count_label.text = "显示: " + str(card_list.size())


# ------- 导出弹窗 -------

func _show_export_dir_dialog(tab_idx: int) -> void:
	var dialog := EditorFileDialog.new()
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_DIR
	dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	dialog.title = "选择输出目录"
	dialog.dir_selected.connect(_on_export_dir_selected.bind(dialog, tab_idx))
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _on_export_dir_selected(dir: String, dialog: EditorFileDialog, tab_idx: int) -> void:
	dialog.queue_free()
	var tab := _tabs[tab_idx]
	if _pending_export_all:
		tab.generator.generate_all_resources(dir)
	elif _pending_export_ids.size() > 0:
		var db := CardDatabase.new()
		db.card_type = tab.card_type
		for card in tab.database.cards:
			db.cards.append(card)
		var g := CardGenerator.new(db)
		g.generate_resources({"card_ids": _pending_export_ids}, dir)


# ------- 类型选择弹窗 -------

func _show_type_select_dialog(tab_idx: int, path: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "无法自动识别卡牌类型"
	dialog.ok_button_text = "确认"
	dialog.size = Vector2(500, 300)

	var vbox := VBoxContainer.new()
	dialog.add_child(vbox)

	var info := Label.new()
	info.text = "文件: " + path + "\n无法自动识别卡牌类型，请从下方下拉菜单选择类型后点击确认。"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(info)

	var opt := OptionButton.new()
	var known_types: Array[Script] = [
		preload("res://addons/card_generator/core/fight_card_data.gd"),
		preload("res://addons/card_generator/core/neigong_card_data.gd"),
		preload("res://addons/card_generator/core/weapon_card_data.gd"),
	]
	for i in known_types.size():
		opt.add_item(known_types[i].get_global_name(), i)
	vbox.add_child(opt)

	dialog.confirmed.connect(func():
		var selected_script := known_types[opt.selected]
		var tab := _tabs[tab_idx]
		tab.card_type = selected_script
		tab.database.card_type = selected_script
		tab.database.load_from_csv_with_type(path, selected_script)
		_rebuild_filter_controls(tab_idx)
		_refresh_tab_ui(tab_idx)
		dialog.queue_free()
	)

	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()
