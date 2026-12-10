class_name SimSnapshot
extends RefCounted
## In-memory save of a running World for the headless runs (#44), now a thin wrapper over
## the save format (#57: SaveGame), so every snapshot test also tests saving and loading.
## restore() needs a World with the snapshot's region loaded (region_path) and its systems built.


static func capture(world: Node) -> Dictionary:
	return SaveGame.capture(world)


## Issue #74: the region file a World must load (World.region_path) before restore(d): the
## snapshot's region (RegionIndex.path_for), or "" for open water.
static func region_path(d: Dictionary) -> String:
	return SaveGame.region_path(d)


static func restore(world: Node, d: Dictionary) -> void:
	SaveGame.apply(world, d)
