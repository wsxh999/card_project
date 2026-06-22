@tool
class_name CardGenerator extends RefCounted

var database: CardDatabase


func _init(db: CardDatabase) -> void:
	database = db


# ------- Runtime API -------

func get_card(card_id: String) -> BaseCardData:
	return database.find_by_id(card_id)


func get_random(conditions: Dictionary = {}) -> BaseCardData:
	var results := database.random(1, conditions)
	if results.size() > 0:
		return results[0]
	return null


func get_random_many(count: int, conditions: Dictionary = {}) -> Array[BaseCardData]:
	return database.random(count, conditions)


func query(conditions: Dictionary) -> Array[BaseCardData]:
	return database.filter(conditions)


# ------- Editor batch generation -------

func generate_resources(conditions: Dictionary, output_dir: String) -> int:
	var cards_to_save := database.filter(conditions)
	if cards_to_save.size() == 0:
		push_warning("CardGenerator: no cards match conditions, nothing to save")
		return 0

	DirAccess.make_dir_recursive_absolute(output_dir)

	var count := 0
	for card in cards_to_save:
		var file_name := "card_" + str(card.card_id) + ".tres"
		var file_path := output_dir.path_join(file_name)
		var err := ResourceSaver.save(card, file_path)
		if err != OK:
			push_error("CardGenerator: failed to save " + file_path + " (error " + str(err) + ")")
		else:
			count += 1

	print("CardGenerator: saved " + str(count) + " card resources to " + output_dir)
	return count


func generate_all_resources(output_dir: String) -> int:
	return generate_resources({}, output_dir)
