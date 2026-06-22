@tool
extends EditorPlugin

const DOCK_SCENE_PATH := "res://addons/card_generator/editor/card_plugin_ui.tscn"
var dock: Control


func _enter_tree() -> void:
	var dock_scene := load(DOCK_SCENE_PATH) as PackedScene
	if dock_scene:
		dock = dock_scene.instantiate()
		add_control_to_bottom_panel(dock, "Card Generator")
	else:
		push_error("Card Generator plugin: failed to load dock scene")

	add_tool_menu_item("Card Generator: Batch Export All", _on_menu_batch_export)


func _exit_tree() -> void:
	if dock:
		remove_control_from_bottom_panel(dock)
		dock.queue_free()

	remove_tool_menu_item("Card Generator: Batch Export All")


func _on_menu_batch_export() -> void:
	if dock and dock.has_method("on_batch_export"):
		dock.on_batch_export()


func get_plugin_database() -> CardDatabase:
	if dock and dock.has_method("get_database"):
		return dock.get_database()
	return null
