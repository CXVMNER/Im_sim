extends Control
## Minecraft-style melee indicator drawn under the crosshair dot.
## Ready: a small sword, grey out of reach and white when a swing would hit.
## Recovering: a bar that fills from left to right.
## Kill: the sword shows red for a moment.
## Gold: a swing now is a silent takedown.

const WHITE := Color(1, 1, 1, 0.95)
const GREY := Color(0.55, 0.55, 0.55, 0.8)
const RED := Color(1.0, 0.2, 0.15, 1.0)
const GOLD := Color(1.0, 0.8, 0.15, 1.0)
const KILL_TIME := 0.5
const SHADOW := Color(0, 0, 0, 0.55)
const BAR := Rect2(-16, 14, 32, 5)

var progress := 1.0
var in_range := false
var takedown := false
var _kill_time := 0.0
var _shape := _build_sword()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_state(new_progress: float, new_in_range: bool, new_takedown := false) -> void:
	# Snap the last sliver to "ready". A value like 0.9999999 would draw a full bar, and the
	# 1.0 that follows counts as "about equal", so the icon would never be redrawn
	if new_progress > 0.999:
		new_progress = 1.0
	if progress == new_progress and in_range == new_in_range and takedown == new_takedown:
		return
	progress = new_progress
	in_range = new_in_range
	takedown = new_takedown
	queue_redraw()

func flash_kill() -> void:
	_kill_time = KILL_TIME
	queue_redraw()

func _process(delta: float) -> void:
	if _kill_time > 0.0:
		_kill_time -= delta
		if _kill_time <= 0.0:
			queue_redraw()

func _draw() -> void:
	if _kill_time > 0.0:
		_sword(RED)
		return
	if progress < 1.0:
		draw_rect(BAR.grow(1.0), SHADOW)
		draw_rect(BAR, Color(0.3, 0.3, 0.3, 0.8))
		draw_rect(Rect2(BAR.position, Vector2(BAR.size.x * progress, BAR.size.y)), WHITE)
		return
	_sword(GOLD if takedown else WHITE if in_range else GREY)

func _sword(color: Color) -> void:
	for outline in _shape:
		draw_colored_polygon(outline, color)

## Merges blade, crossguard and grip into one outline, so a see-through colour
## doesn't look darker or brighter where the parts cross
func _build_sword() -> Array:
	var shape := _strip(Vector2(-3, 24), Vector2(9, 12), 3.0) # blade
	for part in [_strip(Vector2(-6, 19), Vector2(2, 27), 2.5), # crossguard
			_strip(Vector2(-9, 30), Vector2(-2.5, 23.5), 2.5)]: # grip
		var merged := Geometry2D.merge_polygons(shape, part)
		assert(merged.size() == 1, "sword parts must touch")
		shape = merged[0]
	return [shape]

func _strip(from: Vector2, to: Vector2, width: float) -> PackedVector2Array:
	var side := (to - from).orthogonal().normalized() * width * 0.5
	return PackedVector2Array([from + side, to + side, to - side, from - side])
