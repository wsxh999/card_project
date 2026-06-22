@tool
class_name FightCardData extends BaseCardData

# 特征列：CSV 表头包含这些字段则判定为武学卡
static var SIGNATURE_COLUMNS: Array[String] = ["damage", "defense", "cost_n"]

static var FILTER_CONFIG: Array[Dictionary] = [
	{name = "attribute", field = "attribute", type = "exact", hint = "乾阳,坤阴,混元"},
	{name = "gradation", field = "gradation", type = "range_int", hint = ""},
	{name = "sub_type",   field = "sub_type",   type = "exact", hint = "伤,破,神,挡"},
	{name = "card_name",  field = "card_name",  type = "keyword", hint = ""},
	{name = "cost_n",     field = "cost_n",     type = "range_int", hint = ""},
	{name = "cost_a",     field = "cost_a",     type = "range_int", hint = ""},
	{name = "damage",     field = "damage",     type = "range_float_parse", hint = ""},
	{name = "weapon",     field = "weapon",     type = "exact", hint = "stick_long,sword_long,thorn"},
	{name = "effect",     field = "effect_description", type = "keyword", hint = ""},
]

# -- 武学独有字段 --
@export var sub_type: String = ""
@export var damage: String = "0"
@export var defense: String = "0"
@export var cost_n: int = 0
@export var cost_a: int = 0
@export var cd: int = 0
@export var attack_count: int = 1
@export var invincible_state: int = 0
@export var buff: int = 0
@export var debuff: int = 0
@export var weapon: String = ""
@export var attack_range: String = "0"
@export var distance_x: String = "0"
@export var distance_y: String = "0"
@export var target_scene: String = ""
@export var remark: String = ""
