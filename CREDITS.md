# Credits

- [GUT](https://github.com/bitwes/Gut) (Godot Unit Test) by Butch Wesley and contributors, MIT licence. Used for tests, in `addons/gut/`.
- [Barlow and Barlow Semi Condensed](https://github.com/jpt/barlow) fonts by Jeremy Tribby (The Barlow Project Authors), SIL Open Font License 1.1, from Google Fonts. In `ui/fonts/` with the licence in `ui/fonts/OFL.txt` (HUD, #43).
- [GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves) by Ethan Truong (2Retr0), MIT licence. FFT ocean compute shaders and `render_context.gd` in `addons/ocean_waves/` (pinned commit in `PINNED.txt`, licence in `LICENSE`); `water/fft_ocean.gdshader` is adapted from its water shader (#5).
- [Animated Fish pack](https://quaternius.itch.io/lowpoly-animated-fish) by Quaternius, CC0. The manta in `assets/wildlife/` is simplified and recoloured from it (#115).

## Audio (#58)

Every sound in `audio/` is generated procedurally by `tools/audio/synth.py` (this project's own code, under the project licence, `LICENSE`); no recordings or third-party sounds are used. Regenerate with `tools/audio/.venv/bin/python tools/audio/synth.py`. Any recorded replacement must be CC0 or explicitly licensed and listed here with its source and licence.

- Sound effects, `audio/sfx/` (generated, synth.py): `alarm_drag.ogg`, `alarm_grounding.ogg`, `alarm_shallow.ogg`, `anchor_splash.ogg`, `boom_bang.ogg`, `bow_wave.ogg`, `chain_run.ogg`, `coin.ogg`, `crew_call.ogg`, `engine.ogg`, `engine_start.ogg`, `engine_stop.ogg`, `fire_crackle.ogg`, `furler_run.ogg`, `ground_crunch.ogg`, `ground_scrape.ogg`, `gull_1.ogg`, `gull_2.ogg`, `gull_3.ogg`, `horn_prolonged.ogg`, `horn_short.ogg`, `hull_bump_hard.ogg`, `hull_bump_soft.ogg`, `hull_rush.ogg`, `marine_splash.ogg`, `quiz_right.ogg`, `quiz_wrong.ogg`, `rain_deck.ogg`, `rain_sea.ogg`, `rigging_whistle.ogg`, `sail_flog_1.ogg`, `sail_flog_2.ogg`, `sail_flog_3.ogg`, `sail_luff.ogg`, `ship_horn_prolonged.ogg`, `squall_bell.ogg`, `surf.ogg`, `thunder_far.ogg`, `thunder_near.ogg`, `ui_back.ogg`, `ui_click.ogg`, `vhf_squelch.ogg`, `wake_fizz.ogg`, `water_slap.ogg`, `whale_blow.ogg`, `winch_click.ogg`, `wind_light.ogg`, `wind_strong.ogg`, `windlass.ogg`.
- Home screen soundtrack, `audio/music/menu_seaside_evening.ogg`: "Seaside Evening", Yoeun's own music, used with permission (#29), converted from the WAV to Ogg Vorbis.
- Music, `audio/music/` (generated placeholder pads, synth.py; to be replaced by licensed music Yoeun picks): `music_calm.ogg`, `music_tense.ogg`.
