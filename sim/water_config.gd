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
## Shallow water is see-through (ticket 54): ALPHA = clamp(1 − exp(−depth / visibility_m),
## alpha_min, 1). Ticket 72: 16 m and 0.2 (was 12 and 0.35) so the sand and reef show through.
@export var visibility_m: float = 16.0  # a region's water_palette may set its own
@export var alpha_min: float = 0.2
## Components relative to sea_dir: x = angle (rad), y = amplitude (m), z = wavelength (m).
@export var components: Array[Vector3] = [
	Vector3(0.0, 0.35, 34.0),
	Vector3(0.5, 0.20, 19.0),
	Vector3(-0.6, 0.12, 11.0),
	Vector3(1.1, 0.07, 9.0),
]

@export_group("Distance look (ticket 72)")
## Near grid: flat facets at least facet_full_px wide on screen stay flat (low-poly look);
## facets facet_smooth_px or smaller blend to the smooth wave normal (no per-pixel facet flicker).
@export var facet_full_px: float = 9.0
@export var facet_smooth_px: float = 4.0
## Facets squashed to facet_min_px (..+2) or thinner one way on screen also use the smooth normal
## (ticket 83: their edges drew the grid as a faint lattice toward the horizon in a calm).
@export var facet_min_px: float = 1.5
## Calm water (lagoons, shallows, light airs) keeps a readable low-poly facet pattern: the
## facets' tilt is multiplied by calm_facet_gain for shading only (never the heights), fading to
## x1 as the local summed wave amplitude goes from calm_amp_lo_m to calm_amp_hi_m.
@export var calm_facet_gain: float = 1.8
@export var calm_amp_lo_m: float = 0.05
@export var calm_amp_hi_m: float = 0.35
## A wave's normal fades out between these phase changes per pixel (rad): waves too short for
## the pixel footprint go flat instead of shimmering (mip-style).
@export var normal_aa_lo: float = 0.35
@export var normal_aa_hi: float = 1.2
## That fade also uses the footprint's larger extent, by this share (ticket 83: short crests
## running toward the camera stayed resolved far out and crossed into a lattice at the horizon).
@export var normal_aa_iso: float = 1.0
## Roughness and specular where the wave normals have faded (near: 0.4 and 0.3).
@export var rough_far: float = 0.75
@export var spec_far: float = 0.12
## Soft crest lightening (ticket 68) fades in with the sea: none below crest_min_m of summed
## wave amplitude, full from crest_full_m.
@export var crest_min_m: float = 0.15
@export var crest_full_m: float = 0.6
## Share of the boat's shadow the opaque sea shows (see-through shallows show none: the floor
## below takes it).
@export var shadow_strength: float = 0.6
## The sun's sheen: drawn on the smooth wave normal (soft glitter path, no white facets).
@export var sheen_strength: float = 0.25
@export var sheen_power: float = 90.0
## How much of the ripple detail (ticket 83) tilts the sheen's normal: above 1 the sun's glitter
## breaks into fine non-repeating sparkle instead of following the four waves' regular lattice
## (a top-down view at noon showed it as a blocky grid of pale patches, ticket 72).
@export var sheen_ripple: float = 0.5
## Horizon haze on top of the Environment's fog density: 0 at haze_start_m, haze_max at
## haze_end_m. The sea's fog and haze colour is the background colour x haze_dim.
@export var haze_start_m: float = 200.0
@export var haze_end_m: float = 4000.0
@export var haze_max: float = 0.6
@export var haze_dim: float = 0.9
## The sea's fog and haze thin with height above it (exponential, this scale height), integrated
## along the view ray: low views keep them, a high camera looking down sees through.
@export var fog_height_m: float = 8.0
## Large-scale tone variation (ticket 72, re-judge): two octaves of world-anchored value noise,
## tone_noise_m across, drifting with the swell, brighten and darken the sea by up to
## tone_noise_amp and gate the crest lightening, so the four Gerstner waves no longer read as a
## repeating grid of blotches from above or a checker in a calm.
@export var tone_noise_m: float = 90.0
@export var tone_noise_amp: float = 0.15
## Horizon haze band above the sea (HorizonHaze): the fog colour at this alpha at the horizon,
## fading out horizon_haze_deg above it; a cylinder of this radius around the camera (inside
## the camera's 4000 m far plane).
@export var horizon_haze_alpha: float = 0.6
@export var horizon_haze_deg: float = 3.0
@export var horizon_haze_radius_m: float = 3500.0

@export_group("Calm detail and cat's-paws (ticket 83)")
## Ripple detail, shading only: one tiling slope texture (SeaDetail) sampled once per layer at
## these tile sizes (m), non-commensurate so their sum never repeats, each along the wind turned
## by its detail_angle_deg offset, stretched detail_stretch times across it (crests across the
## wind) and drifting downwind at detail_drift_mps x its own factor. Layer i is drawn only when
## the ocean grid (graphics preset, ticket 52) has at least detail_layer_min_grid[i] cells a side.
@export var detail_tile_m: PackedFloat32Array = PackedFloat32Array([3.1, 7.9, 19.3])
@export var detail_angle_deg: PackedFloat32Array = PackedFloat32Array([-13.0, 9.0, 27.0])
@export var detail_weight: PackedFloat32Array = PackedFloat32Array([0.45, 0.35, 0.3])
@export var detail_layer_min_grid: PackedInt32Array = PackedInt32Array([0, 150, 200])
@export var detail_stretch: float = 2.0
@export var detail_drift_mps: float = 0.25
## Largest added slope at full strength. Strength: detail_calm in no wind, 1 from
## detail_light_air_mps of local wind, falling to detail_rough as the local summed wave amplitude
## grows from calm_amp_hi_m to detail_rough_amp_m (big waves smooth the ripples out).
@export var detail_slope: float = 0.12
@export var detail_calm: float = 0.5
@export var detail_light_air_mps: float = 4.0
@export var detail_rough: float = 0.35
@export var detail_rough_amp_m: float = 1.5
## A layer fades out as the pixel footprint grows from detail_fade_lo to detail_fade_hi of its
## tile (mip-style; no new shimmer toward the horizon).
@export var detail_fade_lo: float = 0.03
@export var detail_fade_hi: float = 0.12
## Gust cat's-paws: the local wind (Wind API) is sampled on a gust_cells square grid
## (gust_cells_low below 200 ocean grid cells) gust_field_m across, gust_samples_per_frame
## per frame, plus a gust_profile_n-sample gust profile along the wind. Where the local wind beats
## the base wind by catpaw_min_mps..catpaw_full_mps the water darkens by up to catpaw_dark, its
## ripples grow by catpaw_ripple and it reflects less sky (roughness + catpaw_rough), broken into
## patches catpaw_patch_m across that cover about catpaw_cover of a gust.
@export var gust_field_m: float = 1600.0
@export var gust_cells: int = 24
@export var gust_cells_low: int = 12
@export var gust_samples_per_frame: int = 24
@export var gust_profile_n: int = 128
@export var gust_min_base_mps: float = 0.5
@export var catpaw_min_mps: float = 0.3
@export var catpaw_full_mps: float = 2.0
@export var catpaw_dark: float = 0.2
@export var catpaw_ripple: float = 1.5
@export var catpaw_rough: float = 0.25
@export var catpaw_patch_m: float = 40.0
@export var catpaw_cover: float = 0.55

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
