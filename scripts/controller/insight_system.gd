class_name InsightSystem extends RefCounted

## 看破系统纯逻辑（GDD §1.3.1）——三阶段侦察：
##   试探(PROBE) → 激斗(CLASH) → 绝杀(KILL)
## 不依赖场景，可脱离 SceneTree 单测。
##
## 参数从 data/insight_config.json 读取（构造时加载）。

signal insight_changed(value: int, stage: int)
signal stage_changed(stage: int)

enum Stage { PROBE, CLASH, KILL }

# ——— 状态 ———
var insight_value: int = 0
var stage: Stage = Stage.PROBE
var kill_window_left: int = 0

# ——— 配置（从 data/insight_config.json 读取）———
var threshold_probe_to_clash: int = 30
var threshold_clash_to_kill: int = 80
var max_insight: int = 100
var base_gain: int = 10
var hand_mod: int = 5
var kill_window_turns: int = 2
var difficulty_mult: float = 1.0
var neutral_gain_ratio: float = 0.25  ## 中性档 = 克制档 × 该比例
var probe_gain_multiplier: float = 1.5  ## 试探阶段看破加成倍率


func _init() -> void:
	_load_config()


func _load_config() -> void:
	var path: String = "res://data/insight_config.json"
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
	threshold_probe_to_clash = int(cfg.get("threshold_probe_to_clash", threshold_probe_to_clash))
	threshold_clash_to_kill = int(cfg.get("threshold_clash_to_kill", threshold_clash_to_kill))
	max_insight = int(cfg.get("max_insight", max_insight))
	base_gain = int(cfg.get("base_gain", base_gain))
	hand_mod = int(cfg.get("hand_mod", hand_mod))
	kill_window_turns = int(cfg.get("kill_window_turns", kill_window_turns))
	difficulty_mult = float(cfg.get("difficulty_mult", difficulty_mult))
	neutral_gain_ratio = float(cfg.get("neutral_gain_ratio", neutral_gain_ratio))
	probe_gain_multiplier = float(cfg.get("probe_gain_multiplier", probe_gain_multiplier))


## 增加看破值并检查阶段推进。
func add_insight(amount: int) -> void:
	if amount <= 0:
		return
	insight_value = clampi(insight_value + amount, 0, max_insight)
	_update_stage()
	insight_changed.emit(insight_value, stage)


## 回合结束：绝杀倒计时归零后重置回试探。
func tick_turn_end() -> void:
	if stage == Stage.KILL:
		kill_window_left -= 1
		if kill_window_left <= 0:
			_reset_to_probe()


## 重置为试探阶段（insight=0）。
func reset() -> void:
	_reset_to_probe()


func get_stage() -> int:
	return stage


func get_stage_name() -> String:
	match stage:
		Stage.PROBE:
			return "试探"
		Stage.CLASH:
			return "激斗"
		Stage.KILL:
			return "绝杀"
	return ""


## 揭示模式："back"(卡背) / "glow"(类型光效) / "full"(正面)。
func get_reveal_mode() -> String:
	match stage:
		Stage.PROBE:
			return "back"
		Stage.CLASH:
			return "glow"
		Stage.KILL:
			return "full"
	return "back"


# ——————————————————————————————
#  内部
# ——————————————————————————————

func _update_stage() -> void:
	var new_stage: Stage = Stage.PROBE
	if insight_value >= threshold_clash_to_kill:
		new_stage = Stage.KILL
	elif insight_value >= threshold_probe_to_clash:
		new_stage = Stage.CLASH

	if new_stage != stage:
		stage = new_stage
		if stage == Stage.KILL:
			kill_window_left = kill_window_turns
		stage_changed.emit(stage)


func _reset_to_probe() -> void:
	insight_value = 0
	stage = Stage.PROBE
	kill_window_left = 0
	stage_changed.emit(stage)
	insight_changed.emit(insight_value, stage)
