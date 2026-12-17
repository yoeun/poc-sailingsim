class_name ObjectivePill
extends HudBox
## The objective pill under the compass tape (#53, in the HUD's objective slot): while a
## destination is set, a purple chevron badge, the destination's name and under it the distance
## ("1.8 nm", one decimal; "340 m" under 0.2 nm) and the ETA in real minutes ("14 min") at the
## current VMG toward it (left out while the boat makes no way toward it). With no destination
## set, the nearest active contract's destination dock (#56: Economy.objective(), "1.8 nm
## · due Day 2, 18:00"); hidden with neither. Context banners (the shelter banner, later
## docking, anchoring and lesson banners) replace it while they show.

const H: float = 48.0
const TITLE_PX: float = 16.0
const SUB_PX: float = 12.0
const BADGE_R: float = 13.0
const PAD_L: float = 10.0
const PAD_R: float = 22.0
const GAP: float = 10.0

var title: String = ""
var sub: String = ""


## Whether the pill shows now (a destination is set).
func wanted() -> bool:
	if hud == null or hud.physics() == null:
		return false
	return hud.has_destination() or not _contract_objective().is_empty()


func _contract_objective() -> Dictionary:
	return Economy.main.objective() if Economy.main != null else {}


func box_size() -> Vector2:
	var tw: float = _text_max()
	var w: float = maxf(
		text_w(fit(title, &"bold", TITLE_PX, tw), &"bold", TITLE_PX),
		text_w(fit(sub, &"medium", SUB_PX, tw), &"medium", SUB_PX)
	)
	return Vector2(
		roundf(PAD_L + BADGE_R * 2.0 + GAP + w + PAD_R), maxf(H, px(TITLE_PX) + px(SUB_PX) + 16.0)
	)


## The widest the text may be inside max_w (#112).
func _text_max() -> float:
	return max_w - (PAD_L + BADGE_R * 2.0 + GAP + PAD_R) if max_w != INF else INF


func refresh() -> void:
	var ap: Autopilot = hud.autopilot() if hud != null else null
	var p: BoatPhysics = hud.physics() if hud != null else null
	var obj: Dictionary = {}
	if p != null and (ap == null or ap.destination_kind == &""):
		obj = _contract_objective()
	if not obj.is_empty():
		title = NavUtil.place_name(&"dock", obj["dock_id"])
		sub = (
			"%s · %s"
			% [
				distance_text(p.pos.distance_to(obj["position"])),
				tr("OBJ_CONTRACT_DUE") % Economy.deadline_text(float(obj["deadline"])),
			]
		)
	elif ap == null or p == null or ap.destination_kind == &"":
		title = ""
		sub = ""
	else:
		title = NavUtil.place_name(ap.destination_kind, ap.destination_id)
		var dist: float = p.pos.distance_to(ap.destination)
		var eta: float = NavUtil.eta_real_s(
			dist, NavUtil.vmg_to(p.pos, p.shown_world_velocity(), ap.destination)
		)
		sub = distance_text(dist)
		if NavUtil.eta_minutes(eta) >= 0:
			sub = "%s · %s" % [sub, eta_text(eta)]
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [title, sub]


## "1.8 nm", or "340 m" under 0.2 nm.
static func distance_text(m: float) -> String:
	return NavUtil.format_distance(m)


## "14 min" (real minutes, rounded up), "— min" with no VMG toward the destination.
func eta_text(eta_real: float) -> String:
	var m: int = NavUtil.eta_minutes(eta_real)
	return tr("OBJ_ETA_NONE") if m < 0 else tr("OBJ_ETA_MIN") % m


func _draw() -> void:
	draw_panel(Rect2(Vector2.ZERO, size), HudStyle.PANEL)
	var c := Vector2(PAD_L + BADGE_R, size.y * 0.5)
	ChartSymbols.dest_badge(self, c, BADGE_R, HudStyle.DEST)
	var x: float = PAD_L + BADGE_R * 2.0 + GAP
	var top: float = (size.y - px(TITLE_PX) - px(SUB_PX) - 4.0) * 0.5
	var b1: float = baseline(top, px(TITLE_PX), &"bold", TITLE_PX)
	var tw: float = _text_max()
	text(fit(title, &"bold", TITLE_PX, tw), Vector2(x, b1), &"bold", TITLE_PX, HudStyle.TEXT)
	var b2: float = baseline(top + px(TITLE_PX) + 4.0, px(SUB_PX), &"medium", SUB_PX)
	text(fit(sub, &"medium", SUB_PX, tw), Vector2(x, b2), &"medium", SUB_PX, HudStyle.MUTED)
