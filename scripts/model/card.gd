class_name Card extends RefCounted

## Runtime wrapper around [BaseCardData] that carries transient battle state:
## cooldown timer, ownership, and methods to check playability.

enum Owner {
	PLAYER = 0,
	ENEMY  = 1,
}

var data: BaseCardData          ## Immutable reference data from CSV
var current_cd: int = 0         ## Turns until this card can be used again
var owner: Owner = Owner.PLAYER


func _init(p_data: BaseCardData, p_owner: Owner = Owner.PLAYER) -> void:
	data = p_data
	owner = p_owner
	current_cd = 0


## Whether this card can be played given the current battle state.
## Checks: cooldown, cost (inner / anger), weapon compatibility, distance.
func can_play(current_inner: int, current_anger: int, distance: int, equipped_weapon: WeaponCardData = null) -> bool:
	# -- 1. cooldown --
	if current_cd > 0:
		return false

	# -- 2. resource cost --
	if not _check_cost(current_inner, current_anger):
		return false

	# -- 3. weapon compatibility (武学卡 weapon 字段 ≠ 玩家装备武器 → 禁用) --
	if not _check_weapon(equipped_weapon):
		return false

	# -- 4. distance check (伤/破 攻击卡超出武器射程不可用) --
	var sub: String = get_sub_type()
	if sub in ["伤", "破"]:
		if equipped_weapon != null and equipped_weapon.attack_range > 0:
			if distance > equipped_weapon.attack_range:
				return false

	return true


func _check_cost(current_inner: int, current_anger: int) -> bool:
	if data is FightCardData:
		var fc: FightCardData = data as FightCardData
		# 怒卡消耗 cost_a 怒气
		if fc.cost_a > 0 and current_anger < fc.cost_a:
			return false
		# 普通消耗 cost_n 内力
		if fc.cost_n > 0 and current_inner < fc.cost_n:
			return false
	if data is WeaponCardData:
		# 武器卡打出无消耗（或后续扩展）
		pass
	return true


func _check_weapon(equipped_weapon: WeaponCardData) -> bool:
	if data is FightCardData:
		var fc: FightCardData = data as FightCardData
		if fc.weapon == "":
			return true  # 不限武器
		if equipped_weapon == null:
			return false  # 需要武器但没有装备
		return equipped_weapon.weapon == fc.weapon
	return true  # 非武学卡不检查武器


## Returns the sub_type string (伤/破/挡/神) for fight cards, "" for others.
func get_sub_type() -> String:
	if data is FightCardData:
		return (data as FightCardData).sub_type
	return ""


## Parse the damage field into a float. Handles range strings like "5-8".
func get_damage_value() -> float:
	if data is FightCardData:
		return _parse_numeric((data as FightCardData).damage)
	if data is WeaponCardData:
		return float((data as WeaponCardData).damage)
	return 0.0


## Parse the defense field into a float.
func get_defense_value() -> float:
	if data is FightCardData:
		return _parse_numeric((data as FightCardData).defense)
	return 0.0


## Get the card's attack_range. For fight cards, parses the string field
## (may be "3" or "2-4"). For weapon cards, returns the int field directly.
func get_attack_range_max() -> int:
	if data is FightCardData:
		var s: String = (data as FightCardData).attack_range
		return _range_max(s)
	if data is WeaponCardData:
		return (data as WeaponCardData).attack_range
	return 0


## Get attack_count (default 1). Only fight cards have this.
func get_attack_count() -> int:
	if data is FightCardData:
		return (data as FightCardData).attack_count
	return 1


func get_invincible_state() -> int:
	if data is FightCardData:
		return (data as FightCardData).invincible_state
	return 0


func get_buff() -> int:
	if data is FightCardData:
		return (data as FightCardData).buff
	return 0


func get_debuff() -> int:
	if data is FightCardData:
		return (data as FightCardData).debuff
	return 0


func get_cd() -> int:
	if data is FightCardData:
		return (data as FightCardData).cd
	if data is WeaponCardData:
		return (data as WeaponCardData).cd
	return 0


## Start cooldown after this card is played.
func start_cooldown() -> void:
	current_cd = get_cd()


## Called at turn start — decrement cooldown by 1.
func tick_cooldown() -> void:
	if current_cd > 0:
		current_cd -= 1


# ——— internal helpers ———


static func _parse_numeric(s: String) -> float:
	if s == "/" or s == "" or s == "-":
		return 0.0
	# handle range: "5-8" → average
	var dash: int = s.find("-")
	if dash > 0:
		var lo: float = s.substr(0, dash).to_float()
		var hi: float = s.substr(dash + 1).to_float()
		return (lo + hi) / 2.0
	return s.to_float()


static func _range_max(s: String) -> int:
	if s == "/" or s == "" or s == "-":
		return 0
	var dash: int = s.find("-")
	if dash > 0:
		return int(s.substr(dash + 1))
	return int(s)
