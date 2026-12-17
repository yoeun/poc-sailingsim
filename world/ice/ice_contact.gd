class_name IceContact
extends RefCounted
## The ice in ContactWorld.moving (#18): which contact pieces are there (those within contact_m of
## the player, in a canonical order), and taking them out again. Works on an IceField's own
## state, like IceAi, and keeps the field's file short.


## Each inner step, after the pieces have stepped (and before the boat's sub-steps): the contact
## pieces within contact_m of the player are the ice in ContactWorld.moving, and no others. Any
## such piece is near (it steps every inner step, so its position is current: a far piece cannot
## close 60 m in the second before its next step, and a jump promotes at once), so only the near
## list is scanned: no query array, no allocation while the set is unchanged. The order is
## canonical (the pieces' own saved life, then size), never the order of a hash or a list, so
## forces sum the same after a load. Entries of AI boats are never touched.
static func step(f: IceField) -> void:
	if not f.contact_on or not f._has_player():
		release(f)
		return
	var at: Vector2 = f._player_pos()
	var r2: float = f.config.contact_m * f.config.contact_m
	var fade: float = f.config.fade_s
	var cand: Array[IcePiece] = f._c.cand
	cand.clear()
	var members: int = 0  # how many of them are in the set already
	for p: IcePiece in f._c.near:
		if not p.dead and p.pos.distance_squared_to(at) <= r2 and not p.fading(fade):
			cand.append(p)
			if p.contact:
				members += 1
	var held: Array[IcePiece] = f._c.held
	if members == cand.size() and cand.size() == held.size():
		return  # the same pieces (in their canonical order, which only a change can upset)
	for k: int in range(1, cand.size()):  # insertion sort: a handful of pieces
		var p: IcePiece = cand[k]
		var j: int = k
		while j > 0 and before(p, cand[j - 1]):
			cand[j] = cand[j - 1]
			j -= 1
		cand[j] = p
	release(f)
	var h: float = 1.0 / maxf(f.boat.cfg.substep_hz, 1.0) if f.boat != null else 0.0
	for p: IcePiece in cand:
		if f.boat != null:
			p.substep_h = h  # the boat's sub-step, as AiBoat does
		p.contact = true
		ContactWorld.moving.append(p)
		held.append(p)


static func before(a: IcePiece, b: IcePiece) -> bool:
	if a.life_s != b.life_s:
		return a.life_s < b.life_s
	if a.diam0_m != b.diam0_m:
		return a.diam0_m < b.diam0_m
	if a.freeboard0_m != b.freeboard0_m:
		return a.freeboard0_m < b.freeboard0_m
	if a.yaw_own != b.yaw_own:
		return a.yaw_own < b.yaw_own
	if a.pos.x != b.pos.x:  # all of these are saved, so the order survives a load
		return a.pos.x < b.pos.x
	return a.pos.y < b.pos.y


## Takes the field's ice out of ContactWorld.moving (everything else there stays).
static func release(f: IceField) -> void:
	var held: Array[IcePiece] = f._c.held
	if held.is_empty():
		return
	for p: IcePiece in held:
		p.contact = false
		ContactWorld.moving.erase(p)
	held.clear()


## A piece that left the field: out of ContactWorld.moving at once, if it was in.
static func drop(f: IceField, p: IcePiece) -> void:
	if p.contact:
		p.contact = false
		ContactWorld.moving.erase(p)
		f._c.held.erase(p)
