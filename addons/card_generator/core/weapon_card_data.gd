@tool
class_name WeaponCardData extends BaseCardData

# 特征列：CSV 表头包含这些字段则判定为武器卡
static var SIGNATURE_COLUMNS: Array[String] = ["weapon", "attack_range"]

static var FILTER_CONFIG: Array[Dictionary] = [
	{name = "weapon", field = "weapon", type = "exact", hint = "bare_hand,sword_long,stick_long"},
	{name = "card_name", field = "card_name", type = "keyword", hint = ""},
	{name = "effect",  field = "effect_description", type = "keyword", hint = ""},
]

# -- 武器独有字段 --
@export var weapon: String = ""
@export var damage: int = 0
@export var defense: int = 0
@export var cd: int = 0
@export var attack_range: int = 0
