class_name ChartSpots
extends Resource
## Chart spots for the chart quiz pictures (ticket 63): { id, center: Vector2 (world x, z),
## m_per_px, mark: StringName (ringed in gold), mark_pos: Vector2, from: Vector2 (the red dot:
## "you are here" for bearing and distance questions) }. Positions are in the Calder Islands,
## where the C3 lesson sails.

@export var spots: Array[Dictionary] = []
