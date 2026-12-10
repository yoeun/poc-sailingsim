class_name AudioCapture
extends Node
## Issue #58's audio check (ScenarioRunner --mode=audio): after the runner has fast-forwarded the
## scenario to audio_start_s, steps the World in real time (one 1/60 s step per physics tick,
## headless with the Dummy audio driver, which mixes in real time) and records the Master bus
## output (an AudioEffectRecord after the limiter) for audio_s seconds into out/<id>/audio.wav.
## tools/quality/audio_check.py measures its loudness and true peak.

var runner: ScenarioRunner
var seconds: float = 60.0
var path: String = ""

var _rec: AudioEffectRecord
var _ticks: int = 0
var _need: int = 0
var _done: bool = false


func _ready() -> void:
	_rec = AudioEffectRecord.new()
	_rec.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0, _rec)
	_rec.set_recording_active(true)
	_need = roundi(seconds * Engine.physics_ticks_per_second)


func _physics_process(_delta: float) -> void:
	if _done:
		return
	runner.call(&"_step")
	_ticks += 1
	if _ticks >= _need:
		_finish()


func _finish() -> void:
	_done = true
	_rec.set_recording_active(false)
	var wav: AudioStreamWAV = _rec.get_recording()
	var err: Error = ERR_CANT_CREATE
	if wav != null:
		err = wav.save_to_wav(path)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	var frames: int = 0
	if wav != null:
		frames = wav.data.size() / 4  # 16-bit stereo
	print(
		(
			"AUDIO recorded %.1f s (%d ticks) to %s: %s"
			% [float(frames) / AudioServer.get_mix_rate(), _ticks, path, error_string(err)]
		)
	)
	runner.call(&"_finish_audio", err == OK)
