class_name DeckUtils extends RefCounted

## 发牌与出牌数配置工具（共享静态）。
## 从 data/battle_config.json 读取加权抽牌权重与可出牌数表；缺失/损坏回退默认。

static var _draw_weights: Dictionary = {}
static var _cards_per_turn: Dictionary = {}
static var _draw_per_turn: Dictionary = {}
static var _loaded: bool = false


## 按类别权重从牌堆加权随机取一张（不放回，直接移出 [param deck]）。
## 类别判定：sub_type=伤 且 cost_a>0 → "怒"，否则 sub_type。
## 权重 0 不抽；未知/全 0 → 回退均匀。
static func draw_weighted(deck: Array[Card]) -> Card:
	_ensure_loaded()
	if deck.is_empty():
		return null

	var total: float = 0.0
	var weights: Array[float] = []
	for card in deck:
		var w: float = float(_draw_weights.get(_category_of(card), 0.0))
		weights.append(w)
		total += w

	var picked: Card = null
	if total <= 0.0:
		# 全 0 回退均匀
		var idx: int = randi() % deck.size()
		picked = deck[idx]
		deck.remove_at(idx)
	else:
		var r: float = randf() * total
		var acc: float = 0.0
		var found: bool = false
		for i in range(deck.size()):
			acc += weights[i]
			if r <= acc:
				picked = deck[i]
				deck.remove_at(i)
				found = true
				break
		if not found:
			picked = deck[deck.size() - 1]
			deck.remove_at(deck.size() - 1)
	return picked


## 按内功等级查每回合可出牌数（缺失回退 2；上限 10）。
static func cards_per_turn_for_gradation(gradation: int) -> int:
	_ensure_loaded()
	var key: String = str(gradation)
	if _cards_per_turn.has(key):
		return clampi(int(_cards_per_turn[key]), 1, 10)
	return 2


## 按内功等级查每回合抽牌数（缺失回退 1）。
static func draw_per_turn_for_gradation(gradation: int) -> int:
	_ensure_loaded()
	var key: String = str(gradation)
	if _draw_per_turn.has(key):
		return clampi(int(_draw_per_turn[key]), 1, 10)
	return 1


static func _category_of(card: Card) -> String:
	if card.data is FightCardData:
		var fc: FightCardData = card.data as FightCardData
		if fc.sub_type == "伤" and fc.cost_a > 0:
			return "怒"
		return fc.sub_type
	return ""


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var path: String = "res://data/battle_config.json"
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var text: String = file.get_as_text()
	file.close()
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return
	var data: Variant = json.get_data()
	if data == null or not (data is Dictionary):
		return
	var cfg: Dictionary = data as Dictionary
	var dw: Variant = cfg.get("draw_weights", {})
	if dw is Dictionary:
		_draw_weights = dw as Dictionary
	var cpt: Variant = cfg.get("cards_per_turn_by_gradation", {})
	if cpt is Dictionary:
		_cards_per_turn = cpt as Dictionary
	var dpt: Variant = cfg.get("draw_per_turn_by_gradation", {})
	if dpt is Dictionary:
		_draw_per_turn = dpt as Dictionary
