@tool
class_name NeigongCardData extends BaseCardData

# 特征列：CSV 表头包含这些字段则判定为内功卡
static var SIGNATURE_COLUMNS: Array[String] = ["neili", "health", "cpsx"]

static var FILTER_CONFIG: Array[Dictionary] = [
	{name = "attribute",    field = "attribute",    type = "exact", hint = "乾阳,坤阴,混元"},
	{name = "gradation",    field = "gradation",    type = "range_int", hint = ""},
	{name = "level",        field = "level",        type = "exact", hint = "初窥门径,登堂入室,独霸一方,名震江湖,超凡入圣,唯我独尊"},
	{name = "health",       field = "health",       type = "range_int", hint = ""},
	{name = "neili",        field = "neili",        type = "range_int", hint = ""},
	{name = "cpsx",         field = "cpsx",         type = "range_int", hint = ""},
	{name = "defense_nei",  field = "defense_nei",  type = "range_int", hint = ""},
	{name = "parry",        field = "parry",        type = "range_int", hint = ""},
	{name = "card_name",    field = "card_name",    type = "keyword", hint = ""},
	{name = "effect",       field = "effect_description", type = "keyword", hint = ""},
]

# -- 内功独有字段 --
@export var health: int = 0
@export var neili: int = 0
@export var cpsx: int = 0
@export var defense_nei: int = 0
@export var parry: int = 0
@export var level: String = ""
