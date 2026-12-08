class_name SeabedPatch
extends Resource
## A patch of finer seabed inside a region (ticket 43): dive sites, wrecks, harbour detail.
## Inside `rect` Seabed reads the patch's images (depth bilinear, bottom nearest) instead of the
## region's; the sea floor mesh builds the patch at 1 m spacing. tools/bake_region.gd writes
## the images: the island shapes sampled at px_m, blended into the region's images over
## BLEND_M at the edge (no seam), plus `coral_heads` extra coral heads.

@export var id: StringName
@export var rect: Rect2  # world x, z of the north-west corner and size, metres
@export var px_m: float = 0.5  # resolution
@export var depth_path: String  # 16-bit PNG, same datum as the region's depth image
@export var bottom_path: String  # 8-bit PNG, same codes
@export var kind: StringName = &"dive_site"  # dive_site, harbour_detail, wreck
## Bake only: extra coral heads scattered over the patch (seeded by the patch id).
@export var coral_heads: int = 0
