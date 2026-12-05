class_name WaterConfig
extends Resource
## Water tuning: Gerstner components, sea state response to wind, tuning knobs, and the
## wave backend and FFT ocean settings (ticket 45).

@export var steepness: float = 0.55
@export var ref_wind_mps: float = 7.0  # sea_scale 1.0 at this 10 m wind
@export var wind_exponent: float = 2.0  # sea_scale target = (tws / ref_wind) ^ wind_exponent
@export var sea_scale_min: float = 0.15
@export var sea_scale_max: float = 7.0
@export var amp_scale: float = 0.67  # tuning knob, range 0.4-1.2
@export var wavelength_scale: float = 0.8  # tuning knob, range 0.6-1.2
@export var sea_scale_tau_s: float = 120.0  # time constant toward the target
@export var sea_dir_turn_rate: float = deg_to_rad(2.0)  # rad/s
## Shallow water is see-through (ticket 54): ALPHA = clamp(1 − exp(−depth / visibility_m), 0.35, 1).
@export var visibility_m: float = 12.0  # tropical
## Components relative to sea_dir: x = angle (rad), y = amplitude (m), z = wavelength (m).
@export var components: Array[Vector3] = [
	Vector3(0.0, 0.35, 34.0),
	Vector3(0.5, 0.20, 19.0),
	Vector3(-0.6, 0.12, 11.0),
	Vector3(1.1, 0.07, 9.0),
]

@export_group("Backend (ticket 45)")
## &"gerstner" (ticket 02) or &"fft" (GodotOceanWaves). See plans/issues/ref/ocean_upgrade_report.md.
@export var backend: StringName = &"gerstner"

@export_group("FFT ocean (ticket 45)")
@export var fft_map_size: int = 256  # GPU FFT texels per side per cascade (power of two, <= 1024)
## Per cascade: tile length in peak wavelengths of the current wind bin (the tile follows the
## sea, so the peak always falls on the same few cells), displacement scale, normal scale.
## Cascade 0 carries the swell.
@export var fft_tile_per_peak: PackedFloat32Array = PackedFloat32Array([2.7, 0.93, 0.23])
@export var fft_displacement_scale: PackedFloat32Array = PackedFloat32Array([1.0, 0.35, 0.0])
@export var fft_normal_scale: PackedFloat32Array = PackedFloat32Array([1.0, 0.8, 0.4])
@export var fft_fetch_km: float = 100.0  # JONSWAP fetch: longer = longer waves for the same wind
@export var fft_depth_m: float = 200.0  # dispersion depth of the open-sea spectrum
@export var fft_swell: float = 0.8  # GodotOceanWaves swell (0..2): longer crests
@export var fft_spread: float = 0.0  # 0 = all waves along sea_dir, 1 = every direction
@export var fft_detail: float = 1.0  # 1 = keep the short waves
@export var fft_whitecap: float = 0.5  # foam where the surface folds past this
@export var fft_foam_amount: float = 5.0  # 0..10
## The spectrum's wind (m/s) snaps to the nearest of these; between snaps only the amplitude
## follows sea_scale, so the CPU spectrum is rebuilt only a few times per weather change.
@export var fft_wind_bins: PackedFloat32Array = PackedFloat32Array(
	[2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.5, 11.0, 13.0, 15.5, 18.5, 22.0, 26.0, 31.0]
)
@export var fft_cpu_components: int = 32  # largest spectrum cells the physics sums as waves
@export var fft_cpu_band: float = 3.0  # the CPU looks at cells up to this times the peak frequency
@export var fft_height_steps: int = 1  # fixed-point steps from p to its rest point
