@tool
class_name QinggongCardData extends BaseCardData

# 特征列：CSV 表头包含这些字段则判定为轻功卡
static var SIGNATURE_COLUMNS: Array[String] = ["range_change", "skill_type"]

static var FILTER_CONFIG: Array[Dictionary] = [
	{name = "attribute",  field = "attribute",  type = "exact", hint = "乾阳,坤阴,混元"},
	{name = "gradation",  field = "gradation",  type = "range_int", hint = ""},
	{name = "skill_type", field = "skill_type", type = "exact", hint = "闪避,冲刺,脱离,位移"},
	{name = "card_name",  field = "card_name",  type = "keyword", hint = ""},
	{name = "cost_n",     field = "cost_n",     type = "range_int", hint = ""},
	{name = "effect",     field = "effect_description", type = "keyword", hint = ""},
]

# -- 轻功独有字段 --
@export var range_change: int = 0
@export var skill_type: String = ""
@export var cost_n: int = 0
