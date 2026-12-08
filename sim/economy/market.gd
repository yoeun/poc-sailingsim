class_name Market
extends RefCounted
## One island market (ticket 24, spec I7): per good a role, a target stock, the stock now and a
## local base price. price = local_base × (1 + price_slope × (target − stock)), clamped to
## price_clamp × local_base; buying takes 1 stock per unit, selling adds 1; the stock drifts back
## toward its target by stock_recover_per_game_h of the gap per game hour.

const PRODUCE: StringName = &"produce"
const CONSUME: StringName = &"consume"
const STOCK: StringName = &"stock"  # neither (ice everywhere): base price
const ICE: StringName = &"ice"

var id: StringName
var cfg: EconomyConfig
## good_id -> { "role": &"produce" | &"consume" | &"stock", "target": int, "stock": float,
## "local_base": float }
var entries: Dictionary = {}


## A market from its definition ({ id, produces, consumes }); targets seeded from `seed_value`.
static func create(
	def: Dictionary, goods: Dictionary, config: EconomyConfig, seed_value: int
) -> Market:
	var m := Market.new()
	m.id = StringName(str(def.get("id", "")))
	m.cfg = config
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for gid: Variant in def.get("produces", []):
		m._add(goods, StringName(str(gid)), PRODUCE, rng)
	for gid: Variant in def.get("consumes", []):
		m._add(goods, StringName(str(gid)), CONSUME, rng)
	if not m.entries.has(ICE) and goods.has(ICE):
		m._add(goods, ICE, STOCK, rng)
	return m


func _add(goods: Dictionary, gid: StringName, role: StringName, rng: RandomNumberGenerator) -> void:
	var g: Good = goods.get(gid) as Good
	if g == null or entries.has(gid):
		return
	var factor: float = 1.0
	var target: int = cfg.ice_target
	match role:
		PRODUCE:
			factor = cfg.produce_factor
			target = rng.randi_range(cfg.produce_target.x, cfg.produce_target.y)
		CONSUME:
			factor = cfg.consume_factor
			target = rng.randi_range(cfg.consume_target.x, cfg.consume_target.y)
	entries[gid] = {
		"role": role, "target": target, "stock": float(target), "local_base": g.base_price * factor
	}


func has_good(good_id: StringName) -> bool:
	return entries.has(good_id)


func good_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: Variant in entries:
		out.append(k as StringName)
	return out


func role(good_id: StringName) -> StringName:
	return entries[good_id]["role"] if entries.has(good_id) else &""


func local_base(good_id: StringName) -> float:
	return float(entries[good_id]["local_base"]) if entries.has(good_id) else 0.0


func stock(good_id: StringName) -> float:
	return float(entries[good_id]["stock"]) if entries.has(good_id) else 0.0


## What the player pays for one unit now.
func price(good_id: StringName) -> float:
	if not entries.has(good_id):
		return 0.0
	var e: Dictionary = entries[good_id]
	var base: float = float(e["local_base"])
	var p: float = base * (1.0 + cfg.price_slope * (float(e["target"]) - float(e["stock"])))
	return clampf(p, base * cfg.price_clamp.x, base * cfg.price_clamp.y)


## What the market pays for one unit now (price × sell_spread).
func sell_price(good_id: StringName) -> float:
	return price(good_id) * cfg.sell_spread


## Takes n units of stock (never below 0).
func take(good_id: StringName, n: float) -> void:
	if entries.has(good_id):
		entries[good_id]["stock"] = maxf(0.0, float(entries[good_id]["stock"]) - n)


func put(good_id: StringName, n: float) -> void:
	if entries.has(good_id):
		entries[good_id]["stock"] = float(entries[good_id]["stock"]) + n


## Each game hour the stock closes stock_recover_per_game_h of its gap to the target.
func tick_game_hours(h: float) -> void:
	if h <= 0.0:
		return
	var k: float = 1.0 - pow(1.0 - cfg.stock_recover_per_game_h, h)
	for gid: Variant in entries:
		var e: Dictionary = entries[gid]
		var s: float = float(e["stock"])
		e["stock"] = s + (float(e["target"]) - s) * k


## Stock per good (the rest comes from the definitions and the seed).
func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for gid: Variant in entries:
		out[String(gid)] = {"stock": entries[gid]["stock"], "target": entries[gid]["target"]}
	return out


func from_dict(d: Dictionary) -> void:
	for k: Variant in d:
		var gid := StringName(str(k))
		if entries.has(gid) and d[k] is Dictionary:
			var e: Dictionary = d[k]
			entries[gid]["stock"] = float(e.get("stock", entries[gid]["stock"]))
			entries[gid]["target"] = int(e.get("target", entries[gid]["target"]))
