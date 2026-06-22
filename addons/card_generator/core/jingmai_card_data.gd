@tool
class_name JingmaiCardData extends BaseCardData

# 特征列：CSV 表头包含这些字段则判定为经脉卡
static var SIGNATURE_COLUMNS: Array[String] = ["slot_effect"]

static var FILTER_CONFIG: Array[Dictionary] = [
	{name = "attribute",  field = "attribute",  type = "exact", hint = "乾阳,坤阴,混元"},
	{name = "gradation",  field = "gradation",  type = "range_int", hint = ""},
	{name = "card_name",  field = "card_name",  type = "keyword", hint = ""},
	{name = "effect",     field = "effect_description", type = "keyword", hint = ""},
]

# -- 经脉独有字段 --
@export var slot_effect: String = ""
@export var trigger_condition: String = ""
