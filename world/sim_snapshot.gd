class_name SimSnapshot
extends RefCounted
## In-memory save of a running World for the headless runs (ticket 12), now a thin wrapper over
## the save format (ticket 25: SaveGame), so every snapshot test also tests saving and loading.
## restore() needs a World with the snapshot's region loaded (region_path) and its systems built.


static func capture(world: Node) -> Dictionary:
	return SaveGame.capture(world)


## Ticket 44: the region file a World must load (World.region_path) before restore(d): the
## snapshot's region (RegionIndex.path_for), or "" for open water.
static func region_path(d: Dictionary) -> String:
	return SaveGame.region_path(d)


static func restore(world: Node, d: Dictionary) -> void:
	SaveGame.apply(world, d)
