extends GutTest
## Issue #58: every cue fires on its event (spec I29), the continuous layer targets follow the
## simulation, alarms duck Music and Ambience, passage mode keeps only Ambience, muting a bus
## mutes only that bus, the voice limit, captions, and the sound files themselves (seamless
## loops, peaks under -1 dBFS, every file credited).

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const LEVELS_PATH := "res://audio/levels.json"

var _p: BoatPhysics
var _d: AudioDirector
var _played: Array[StringName] = []
var _captions: Array[String] = []
var _saved_captions: bool = true


func before_each() -> void:
	_p = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_played.clear()
	_captions.clear()
	_saved_captions = Cues.captions_enabled
	Cues.captions_enabled = true
	Cues.played.connect(_on_played)
	Cues.caption_shown.connect(_on_caption)


func after_each() -> void:
	Cues.played.disconnect(_on_played)
	Cues.caption_shown.disconnect(_on_caption)
	Cues.captions_enabled = _saved_captions
	Cues.stop_all()
	Seabed.depth_override = Callable()
	_d = null


func _on_played(n: StringName) -> void:
	_played.append(n)


func _on_caption(text: String) -> void:
	_captions.append(text)


func _director() -> AudioDirector:
	_d = AudioDirector.new()
	_d.physics = _p
	add_child_autofree(_d)
	return _d


func _cue(n: StringName) -> CueDef:
	return Cues.table.get_cue(n)


# --- one-shots on their events ---


func test_crash_jibe_bangs_the_boom() -> void:
	_director()
	Events.crash_jibe.emit()
	assert_has(_played, &"boom_bang")


func test_engine_start_and_stop() -> void:
	var m := Motor.new()
	m.physics = _p
	add_child_autofree(m)
	var d: AudioDirector = AudioDirector.new()
	d.physics = _p
	d.motor = m
	_d = d
	add_child_autofree(d)
	m.cmd_toggle()
	assert_eq(m.state, Motor.State.STARTING)
	assert_has(_played, &"engine_start")
	m.tick(m.cfg.start_time_s + 0.1)
	assert_eq(m.state, Motor.State.RUNNING)
	m.cmd_toggle()
	assert_has(_played, &"engine_stop")


func test_anchor_drop_splashes_and_drag_alarm_beeps() -> void:
	Seabed.depth_override = func(_q: Vector2) -> float: return 6.0
	var a := Anchor.new()
	a.physics = _p
	add_child_autofree(a)
	var d: AudioDirector = AudioDirector.new()
	d.physics = _p
	d.anchor = a
	_d = d
	add_child_autofree(d)
	a.cmd_tap()
	assert_eq(a.state, Anchor.State.DROPPING)
	assert_has(_played, &"anchor_splash")
	a.alarm.emit(&"dragging")
	assert_has(_played, &"alarm_drag")
	assert_has(_captions, tr("CAPTION_DRAG"))


func test_hull_contact_hard_and_soft() -> void:
	_director()
	Events.hull_contact.emit(0.4, true, 0.0)
	Events.hull_contact.emit(0.1, false, 0.0)
	assert_eq(_played, [&"hull_bump_hard", &"hull_bump_soft"] as Array[StringName])


func test_grounding_on_sand_scrapes_and_on_coral_crunches() -> void:
	var g := Grounding.new(_p, BoatTypes.default_type().grounding)
	var d: AudioDirector = _director()
	d.grounding = g
	g.contact_kind = Seabed.Bottom.SAND
	Events.grounded.emit(0.5)
	assert_has(_played, &"ground_scrape")
	assert_has(_played, &"alarm_grounding")
	_played.clear()
	g.contact_kind = Seabed.Bottom.CORAL
	Events.grounded.emit(0.5)
	assert_has(_played, &"ground_crunch")
	assert_does_not_have(_played, &"ground_scrape")
	g.detach()


func test_shallow_alarm_beeps_with_a_caption() -> void:
	var sa := ShallowAlarm.new()
	var d: AudioDirector = AudioDirector.new()
	d.physics = _p
	d.shallow_alarm = sa
	_d = d
	add_child_autofree(d)
	Seabed.depth_override = func(_q: Vector2) -> float: return 2.5
	sa.tick(_p)
	assert_true(sa.under_keel_active)
	assert_has(_played, &"alarm_shallow")
	assert_has(_captions, tr("CAPTION_SHALLOW"))


func test_lightning_brings_thunder_after_its_delay() -> void:
	var l := Lightning.new()
	add_child_autofree(l)
	_director()
	l.strike(Vector2(343.0, 0.0))
	assert_does_not_have(_played, &"thunder", "not with the flash")
	for _i in 66:
		l.tick(DT)
	assert_has(_played, &"thunder", "about 1 s after a strike 343 m away")
	assert_has(_captions, tr("CAPTION_THUNDER"))


func test_payment_and_squall_warning() -> void:
	var sq := Squalls.new()
	var d: AudioDirector = AudioDirector.new()
	d.physics = _p
	d.squalls = sq
	_d = d
	add_child_autofree(d)
	Events.payment.emit(124.0)
	assert_has(_played, &"coin")
	sq.warned.emit(80)
	assert_has(_played, &"squall_bell")
	sq.free()


# --- continuous layers ---


func test_wind_crossfades_with_apparent_wind() -> void:
	var d: AudioDirector = _director()
	_p.aws = 5.0 * KN
	d.update_targets()
	assert_almost_eq(d.layer_volume_db(&"wind_light"), _cue(&"wind_light").volume_db, 1.0)
	assert_lt(d.layer_volume_db(&"wind_strong"), _cue(&"wind_strong").volume_db - 20.0)
	_p.aws = 30.0 * KN
	d.update_targets()
	assert_almost_eq(d.layer_volume_db(&"wind_strong"), _cue(&"wind_strong").volume_db, 0.01)
	assert_eq(d.layer_volume_db(&"wind_light"), AudioDirector.SILENT_DB)
	assert_almost_eq(
		d.layer_volume_db(&"rigging_whistle"), _cue(&"rigging_whistle").volume_db - 6.02, 0.1
	)


func test_bow_wave_follows_speed_through_water() -> void:
	var d: AudioDirector = _director()
	_p.stw = 0.0
	d.update_targets()
	assert_eq(d.layer_volume_db(&"bow_wave"), AudioDirector.SILENT_DB)
	_p.stw = 0.45 * KN
	d.update_targets()
	assert_eq(d.layer_volume_db(&"bow_wave"), AudioDirector.SILENT_DB, "silent under 0.5 kn")
	_p.stw = 7.0 * KN
	d.update_targets()
	assert_almost_eq(d.layer_volume_db(&"bow_wave"), _cue(&"bow_wave").volume_db, 0.01)
	_p.stw = 6.5 * KN  # #135: boosted to 13 kn shown, the hull rush grows 4 dB past its full
	_p.boost = 2.0
	d.update_targets()
	assert_almost_eq(d.layer_volume_db(&"hull_rush"), _cue(&"hull_rush").volume_db + 4.0, 0.05)
	_p.boost = 1.0


func test_engine_layer_off_and_running() -> void:
	var m := Motor.new()
	m.physics = _p
	add_child_autofree(m)
	var d: AudioDirector = AudioDirector.new()
	d.physics = _p
	d.motor = m
	_d = d
	add_child_autofree(d)
	d.update_targets()
	assert_eq(d.layer_volume_db(&"engine"), -80.0, "engine off")
	m.state = Motor.State.RUNNING
	m.throttle = 1.0
	d.update_targets()
	assert_almost_eq(d.layer_volume_db(&"engine"), _cue(&"engine").volume_db, 0.01)


func test_luffing_sail_flutters_and_flogs_in_strong_wind() -> void:
	var d: AudioDirector = _director()
	_p.aws = 20.0 * KN
	_p.main_aoa = deg_to_rad(30.0)
	_p.jib_aoa = deg_to_rad(30.0)
	d.update_targets()
	assert_eq(d.layer_volume_db(&"sail_luff_main"), AudioDirector.SILENT_DB, "a full sail is quiet")
	_p.main_aoa = 0.0
	d.update_targets()
	assert_almost_eq(d.layer_volume_db(&"sail_luff_main"), _cue(&"sail_luff_main").volume_db, 0.01)
	for _i in 60:
		d.tick(DT)
	assert_has(_played, &"sail_flog")
	assert_has(_captions, tr("CAPTION_FLOGGING"))


func test_winch_clicks_while_trimming() -> void:
	var d: AudioDirector = _director()
	_p.main_sheet = 0.5
	d.tick(DT)
	for i in 30:  # 0.5 s of trimming in
		_p.main_sheet -= 0.005
		d.tick(DT)
	var clicks: int = _played.count(&"winch_click")
	assert_between(clicks, 3, 5, "one click per 0.15 s")


# --- mix ---


func _amp_db(bus: StringName) -> float:
	var amp := AudioServer.get_bus_effect(AudioServer.get_bus_index(bus), 0) as AudioEffectAmplify
	return amp.volume_db


func test_alarm_ducks_music_and_ambience_then_restores() -> void:
	var d: AudioDirector = _director()
	Cues.play(&"alarm_shallow")
	d.tick(0.2)
	assert_almost_eq(d.mix_offset_db(&"Music"), -12.0, 0.01)
	assert_almost_eq(d.mix_offset_db(&"Ambience"), -6.0, 0.01)
	assert_almost_eq(_amp_db(&"Music"), -12.0, 0.01, "applied on the bus")
	assert_almost_eq(d.mix_offset_db(&"Boat"), 0.0, 0.01)
	Cues.stop_all()
	d.tick(0.2)
	assert_almost_eq(d.mix_offset_db(&"Music"), -12.0, 0.01, "held for the 0.3 s release")
	d.tick(0.2)
	d.tick(0.2)
	assert_almost_eq(d.mix_offset_db(&"Music"), 0.0, 0.01)
	assert_almost_eq(d.mix_offset_db(&"Ambience"), 0.0, 0.01)


func test_passage_mode_mutes_boat_and_music() -> void:
	var d: AudioDirector = _director()
	_p.aws = 10.0 * KN
	_p.stw = 6.0 * KN
	d.set_passage(true)
	d.tick(1.0)
	assert_eq(d.mix_offset_db(&"Boat"), -80.0)
	assert_eq(d.mix_offset_db(&"Music"), -80.0)
	assert_almost_eq(d.mix_offset_db(&"Ambience"), -10.0, 0.01)
	assert_gt(d.layer_volume_db(&"wind_light"), -40.0, "ambience still plays")
	assert_eq(d.layer_volume_db(&"bow_wave"), AudioDirector.SILENT_DB)
	assert_eq(d.layer_volume_db(&"music_calm"), AudioDirector.SILENT_DB)
	d.set_passage(false)
	d.tick(1.0)
	assert_almost_eq(d.mix_offset_db(&"Boat"), 0.0, 0.01)


func test_muting_a_bus_mutes_only_that_bus() -> void:
	var names: Array[StringName] = [&"Music", &"Ambience", &"Boat", &"UI", &"Alarms"]
	for n: StringName in names:
		var idx: int = AudioServer.get_bus_index(n)
		assert_gt(idx, 0, "bus %s exists" % n)
		assert_eq(AudioServer.get_bus_send(idx), &"Master")
	for n: StringName in names:
		var idx: int = AudioServer.get_bus_index(n)
		AudioServer.set_bus_mute(idx, true)
		for o: StringName in names:
			if o != n:
				assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index(o)))
		assert_false(AudioServer.is_bus_mute(0), "Master stays on")
		AudioServer.set_bus_mute(idx, false)


func test_master_has_compressor_and_limiter() -> void:
	var comp := AudioServer.get_bus_effect(0, 0) as AudioEffectCompressor
	var lim := AudioServer.get_bus_effect(0, 1) as AudioEffectHardLimiter
	assert_not_null(comp)
	assert_not_null(lim)
	assert_eq(comp.threshold, -6.0)
	assert_eq(comp.ratio, 4.0)
	assert_eq(lim.ceiling_db, -1.0)


# --- Cues ---


func test_voice_limit_drops_the_quietest() -> void:
	for i in Cues.MAX_VOICES + 8:
		Cues.play(&"ui_click", Vector3.INF, -30.0)
	assert_eq(Cues.voice_count(), Cues.MAX_VOICES)
	_played.clear()
	Cues.play(&"ui_click", Vector3.INF, -40.0)
	assert_eq(_played.size(), 0, "a quieter new cue is dropped")
	Cues.play(&"boom_bang")
	assert_eq(_played, [&"boom_bang"] as Array[StringName], "a louder one replaces the quietest")
	assert_eq(Cues.voice_count(), Cues.MAX_VOICES)


func test_captions_can_be_turned_off() -> void:
	Cues.play(&"thunder")
	assert_eq(_captions, [tr("CAPTION_THUNDER")] as Array[String])
	Cues.set_caption_enabled(false)
	Cues.play(&"thunder")
	assert_eq(_captions.size(), 1)


func test_caption_line_keeps_two_lines_for_two_and_a_half_seconds() -> void:
	var c := Captions.new()
	add_child_autofree(c)
	c.show_caption("[Thunder]")
	c.show_caption("[Shallow alarm]")
	c.show_caption("[Sails flogging]")
	assert_eq(c.lines, ["[Shallow alarm]", "[Sails flogging]"] as Array[String])
	c.advance(2.4)
	assert_eq(c.lines.size(), 2)
	c.advance(0.2)
	assert_eq(c.lines.size(), 0)


func test_every_cue_and_layer_has_a_playable_stream() -> void:
	for c: CueDef in Cues.table.cues:
		assert_false(c.streams.is_empty(), "%s has streams" % c.name)
		assert_gt(AudioServer.get_bus_index(c.bus), 0, "%s bus %s" % [c.name, c.bus])
		for s: AudioStream in c.streams:
			assert_not_null(s, "%s stream loads" % c.name)
	for layer: StringName in AudioDirector.LAYERS:
		var c: CueDef = _cue(layer)
		assert_not_null(c, "layer %s in the cue table" % layer)
		if c != null:
			var s := c.streams[0] as AudioStreamOggVorbis
			assert_true(s != null and s.loop, "layer %s loops" % layer)


# --- files ---


func _levels() -> Dictionary:
	var f := FileAccess.open(LEVELS_PATH, FileAccess.READ)
	assert_not_null(f, "levels.json (tools/audio/synth.py) exists")
	if f == null:
		return {}
	return JSON.parse_string(f.get_as_text()) as Dictionary


func _audio_files() -> Array[String]:
	var out: Array[String] = []
	for dir: String in ["audio/sfx", "audio/music"]:
		for fn: String in DirAccess.get_files_at("res://" + dir):
			if fn.ends_with(".ogg"):
				out.append(dir + "/" + fn)
	return out


## Every loop's first and last 10 ms differ by under 0.02 (level and the seam step); every file
## peaks under -1 dBFS. synth.py measured the decoded files; their md5s tie the numbers to them.
func test_loops_are_seamless_and_nothing_peaks_over_minus_one() -> void:
	var lv: Dictionary = _levels()
	var files: Array[String] = _audio_files()
	assert_gt(files.size(), 30)
	for rel: String in files:
		assert_true(lv.has(rel), "%s measured in levels.json" % rel)
		if not lv.has(rel):
			continue
		var e: Dictionary = lv[rel]
		assert_eq(
			FileAccess.get_md5("res://" + rel), str(e["md5"]), "%s unchanged since measured" % rel
		)
		assert_lt(float(e["peak_dbfs"]), -1.0, "%s peak" % rel)
		if bool(e["loop"]):
			var de: float = absf(float(e["edge_rms_first"]) - float(e["edge_rms_last"]))
			assert_lt(de, 0.02, "%s edge level" % rel)
			assert_lt(float(e["seam_step"]), 0.02, "%s seam step" % rel)


func test_every_audio_file_is_credited() -> void:
	var f := FileAccess.open("res://CREDITS.md", FileAccess.READ)
	var credits: String = f.get_as_text()
	for rel: String in _audio_files():
		assert_true(credits.contains(rel.get_file()), "%s in CREDITS.md" % rel)
